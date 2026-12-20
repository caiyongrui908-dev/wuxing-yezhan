extends Node
## P18 随机奇遇：标记刷出 / 触发 / 暂停弹面板 / 应用效果。
##
## 流程：
##   到点（4:00 / 8:00 / 12:00 ±30s，之后无尽每 4 分钟）→ 在玩家 400~600px 外
##   生成一个奇遇标记（光柱 + 图标）→ HUD 边缘箭头指向它 → 玩家走进 40px
##   范围 → 标记消失、暂停整棵树 → 弹出三选一面板（encounter_panel.gd，
##   process_mode = ALWAYS）→ 选完 / 离开后解除暂停。
##
## BOSS 战期间（Spawner 的 BOSS 存活）跳过当次刷新；数值全部来自 data/encounters.gd。

const Encounters = preload("res://data/encounters.gd")
const Elements = preload("res://data/elements.gd")
const MarkerScript = preload("res://encounter_marker.gd")
const PanelScript = preload("res://encounter_panel.gd")

@export var world_path: NodePath = ^"../World"
@export var player_path: NodePath = ^"../World/Player"
@export var spawner_path: NodePath = ^"../Spawner"

var _world: Node2D = null
var _player: Node2D = null
var _spawner: Node = null
var _panel: CanvasLayer = null
var _rng := RandomNumberGenerator.new()

## 当前标记 / 剩余存在时间。
var _marker: Node2D = null
var _marker_life: float = 0.0

## 刷新计划（已加随机抖动的绝对时间点）。
var _schedule: Array[float] = []
var _schedule_index: int = 0
var _next_time: float = 0.0

## 当前面板对应的奇遇类型与卡片数据。
var _active_type: StringName = &""
var _active_cards: Array[Dictionary] = []
## P20：触发本次奇遇的玩家（效果归他）。
var _triggering_player: Node2D = null

## 调试键 Y：轮流刷三种奇遇。
var _debug_cycle: int = 0

## 是否已经开始无尽模式（进入瞬间把刷新计划改成「每 4 分钟」）。
var _endless_started: bool = false

## 本次对局已刷出的奇遇数量（自检 / 调试用）。
var spawned_count: int = 0
## 本次对局已触发的奇遇数量（自检 / 调试用）。
var triggered_count: int = 0


func _ready() -> void:
	_world = get_node_or_null(world_path) as Node2D
	_player = get_node_or_null(player_path) as Node2D
	_spawner = get_node_or_null(spawner_path)
	_rng.randomize()
	_build_schedule()

	_panel = PanelScript.new()
	_panel.name = "EncounterPanel"
	add_child(_panel)
	_panel.choice_made.connect(_on_choice_made)
	_panel.cancelled.connect(_on_cancelled)

	if _world == null or _player == null:
		push_error("[Encounter] 找不到 World / Player，奇遇系统停用")
		set_process(false)


## 按 4:00 / 8:00 / 12:00 生成带 ±30 秒抖动的刷新时间表。
func _build_schedule() -> void:
	_schedule.clear()
	for base in Encounters.ENCOUNTER_TIMES:
		_schedule.append(float(base) + _rng.randf_range(-Encounters.TIME_JITTER, Encounters.TIME_JITTER))
	_schedule.sort()
	_schedule_index = 0
	_next_time = _schedule[0] if not _schedule.is_empty() else Encounters.ENDLESS_INTERVAL


func _process(delta: float) -> void:
	if Game.instance == null or Game.instance.is_over:
		return

	# 无尽模式开始的瞬间：从此刻起每 4 分钟继续刷（不沿用 BOSS 战前的旧时间轴）。
	if Game.is_endless_mode() and not _endless_started:
		_endless_started = true
		_schedule_index = _schedule.size()
		_next_time = Game.get_elapsed() + Encounters.ENDLESS_INTERVAL
		print("[Encounter] 无尽模式：下一次奇遇安排在 %s（每 4 分钟）"
			% Game.format_time(_next_time))

	_tick_marker(delta)

	if Game.get_elapsed() < _next_time:
		return
	# 上一个标记还在地上：等它消失 / 被触发后再补刷，避免同时两个标记。
	if _marker != null:
		return
	# BOSS 战期间不刷奇遇（本次直接跳过，时间轴继续往后排）。
	if _is_boss_fight():
		_advance_schedule()
		return

	_spawn_marker(_pick_random_type())
	_advance_schedule()


## 标记存在时间倒计时；顺便做触发判定。
func _tick_marker(delta: float) -> void:
	if _marker == null:
		return

	_marker_life -= delta
	if _marker_life <= 0.0:
		print("[Encounter] 标记超时消失（%s）" % Encounters.DISPLAY_NAMES.get(_active_marker_type(), "奇遇"))
		_remove_marker()
		return

	# P20 双人模式：任一玩家触发即可。
	var trigger_player := _find_nearest_player_to_marker()
	if trigger_player != null:
		var distance := trigger_player.global_position.distance_to(_marker.global_position)
		if distance <= Encounters.TRIGGER_RADIUS:
			_trigger(_active_marker_type())


## P20：找离标记最近的存活玩家（用于双人模式触发判定）。
func _find_nearest_player_to_marker() -> Node2D:
	if _marker == null or not is_instance_valid(_marker):
		return _player if _player != null and is_instance_valid(_player) else null

	var players := get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_dist := Encounters.TRIGGER_RADIUS * Encounters.TRIGGER_RADIUS + 1.0

	for p in players:
		if not is_instance_valid(p):
			continue
		if bool(p.get("is_down")) or bool(p.get("is_dead")):
			continue
		var d2 := _marker.global_position.distance_squared_to(p.global_position)
		if d2 < best_dist:
			best_dist = d2
			best = p as Node2D

	return best if best != null else (_player if _player != null and is_instance_valid(_player) else null)


## 当前标记的类型（标记被回收后返回空）。
func _active_marker_type() -> StringName:
	if _marker != null and is_instance_valid(_marker):
		return StringName(_marker.get("encounter_type"))
	return &""


func _is_boss_fight() -> bool:
	if _spawner == null:
		return false
	if _spawner.has_method(&"is_boss_active") and bool(_spawner.call(&"is_boss_active")):
		return true
	return false


func _pick_random_type() -> StringName:
	return Encounters.TYPES[_rng.randi_range(0, Encounters.TYPES.size() - 1)]


## 排定下一次：三个固定点用完后，按无尽间隔（240 秒）继续。
func _advance_schedule() -> void:
	_schedule_index += 1
	if _schedule_index < _schedule.size():
		_next_time = _schedule[_schedule_index]
	else:
		_next_time += Encounters.ENDLESS_INTERVAL


# ------------------------------------------------------------------ 标记

## 在玩家周围随机方向 400~600px 处生成标记（会替换旧标记）。
func _spawn_marker(type_id: StringName) -> void:
	_remove_marker()

	var angle := _rng.randf() * TAU
	var distance := _rng.randf_range(Encounters.MARKER_DIST_MIN, Encounters.MARKER_DIST_MAX)
	var marker: Node2D = MarkerScript.new()
	marker.name = "EncounterMarker"
	marker.position = _player.global_position + Vector2.from_angle(angle) * distance
	marker.call(&"setup", type_id)
	_world.add_child(marker)

	_marker = marker
	_marker_life = Encounters.MARKER_LIFETIME
	spawned_count += 1
	print("[Encounter] 刷出奇遇：%s（%.0fpx 外，%s 后消失，%s 触发）"
		% [Encounters.DISPLAY_NAMES.get(type_id, "奇遇"), distance,
			Game.format_time(Encounters.MARKER_LIFETIME), "玩家走进即"])


func _remove_marker() -> void:
	if _marker != null:
		if is_instance_valid(_marker):
			# 先从树上摘下来再 queue_free：否则同一帧再生成同名标记会被自动改名。
			var parent := _marker.get_parent()
			if parent != null:
				parent.remove_child(_marker)
			_marker.queue_free()
		_marker = null
	_marker_life = 0.0


# ------------------------------------------------------------------ 触发 / 面板

## 玩家踩中标记：标记消失 → 暂停整棵树 → 弹面板。
func _trigger(type_id: StringName) -> void:
	_remove_marker()
	_active_type = type_id
	_active_cards = _build_cards(type_id)
	triggered_count += 1
	# P20：记录触发者（效果归他）。
	_triggering_player = _find_nearest_player_to_marker()

	get_tree().paused = true
	_panel.call(
		&"show_encounter",
		"奇遇 · %s" % Encounters.DISPLAY_NAMES.get(type_id, ""),
		_hint_for(type_id),
		_active_cards
	)
	print("[Encounter] 触发奇遇：%s（游戏暂停，等待选择）" % Encounters.DISPLAY_NAMES.get(type_id, ""))


func _hint_for(type_id: StringName) -> String:
	match type_id:
		Encounters.MERCHANT:
			return "花费 %d 点经验购买一项强化（当前经验 %d）" % [
				Encounters.MERCHANT_COST_EXP, int(Game.get_exp())
			]
		Encounters.ALTAR:
			return "选择一项五行属性：本局该类技能伤害 +%d%%，可叠加" % roundi(
				Encounters.ALTAR_DAMAGE_BONUS_PER_STACK * 100.0
			)
		Encounters.CHEST:
			return "宝箱一开，夜魇必至"
	return ""


func _build_cards(type_id: StringName) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []

	match type_id:
		Encounters.MERCHANT:
			var affordable := int(Game.get_exp()) >= Encounters.MERCHANT_COST_EXP
			var suffix := "" if affordable else "\n（经验不足）"
			cards.append({
				"title": "攻击力 +15%",
				"desc": "所有技能伤害 ×%.2f%s" % [1.0 + Encounters.MERCHANT_ATTACK_BONUS, suffix],
				"enabled": affordable,
				"color": Color(1.0, 0.55, 0.35, 1.0),
			})
			cards.append({
				"title": "移速 +10%",
				"desc": "移动速度 ×%.2f%s" % [1.0 + Encounters.MERCHANT_MOVE_BONUS, suffix],
				"enabled": affordable,
				"color": Color(0.45, 0.9, 0.5, 1.0),
			})
			cards.append({
				"title": "生命上限 +%d" % int(Encounters.MERCHANT_MAX_HP_BONUS),
				"desc": "上限 +%d，并回满生命%s" % [int(Encounters.MERCHANT_MAX_HP_BONUS), suffix],
				"enabled": affordable,
				"color": Color(0.95, 0.42, 0.42, 1.0),
			})
		Encounters.ALTAR:
			for element in [Elements.Element.METAL, Elements.Element.WOOD, Elements.Element.WATER,
					Elements.Element.FIRE, Elements.Element.EARTH]:
				var stacks := _element_stacks(element)
				cards.append({
					"title": "%s系法术" % Elements.name_of(element),
					"desc": "该属性技能伤害 +%d%%\n（当前已叠 %d 层，共 +%d%%）" % [
						roundi(Encounters.ALTAR_DAMAGE_BONUS_PER_STACK * 100.0),
						stacks,
						roundi(Encounters.ALTAR_DAMAGE_BONUS_PER_STACK * 100.0 * stacks),
					],
					"enabled": true,
					"color": Elements.color_of(element),
				})
		Encounters.CHEST:
			cards.append({
				"title": "打开宝箱",
				"desc": "获得相当于升 %d 级的经验\n并涌出 %d 只夜魇" % [
					Encounters.CHEST_LEVEL_COUNT, Encounters.CHEST_ENEMY_COUNT
				],
				"enabled": true,
				"color": Color(1.0, 0.62, 0.28, 1.0),
			})

	return cards


func _element_stacks(element: int) -> int:
	if Game.instance == null:
		return 0
	return int(Game.instance.element_damage_stacks.get(element, 0))


# ------------------------------------------------------------------ 选择结算

func _on_choice_made(index: int) -> void:
	if index < 0 or index >= _active_cards.size():
		return
	if not bool(_active_cards[index].get("enabled", true)):
		return

	match _active_type:
		Encounters.MERCHANT:
			_apply_merchant(index)
		Encounters.ALTAR:
			_apply_altar(index)
		Encounters.CHEST:
			_apply_chest()

	_panel.hide_panel()
	_resume_after_panel()


func _on_cancelled() -> void:
	_panel.hide_panel()
	print("[Encounter] 玩家离开了奇遇面板")
	_resume_after_panel()


## 结算完成：解除暂停。若宝箱经验触发了升级面板，则把暂停交给升级面板接管。
func _resume_after_panel() -> void:
	if Game.instance != null and Game.instance.is_choosing_upgrade:
		return
	get_tree().paused = false


func _apply_merchant(index: int) -> void:
	if not Game.instance.spend_exp(Encounters.MERCHANT_COST_EXP):
		return

	match index:
		0:
			var manager := _skill_manager()
			if manager != null and manager.has_method(&"multiply_damage_multiplier"):
				manager.call(&"multiply_damage_multiplier", 1.0 + Encounters.MERCHANT_ATTACK_BONUS)
			print("[Encounter] 商人：攻击力 +%d%%" % roundi(Encounters.MERCHANT_ATTACK_BONUS * 100.0))
		1:
			var p := _triggering_player if _triggering_player != null else _player
			if p != null and p.has_method(&"multiply_move_speed"):
				p.call(&"multiply_move_speed", 1.0 + Encounters.MERCHANT_MOVE_BONUS)
			print("[Encounter] 商人：移速 +%d%%" % roundi(Encounters.MERCHANT_MOVE_BONUS * 100.0))
		2:
			var p := _triggering_player if _triggering_player != null else _player
			if p != null:
				if p.has_method(&"add_max_hp"):
					p.call(&"add_max_hp", Encounters.MERCHANT_MAX_HP_BONUS, 0.0)
				if p.has_method(&"heal"):
					p.call(&"heal", 1.0e9)
			print("[Encounter] 商人：生命上限 +%d 并回满" % int(Encounters.MERCHANT_MAX_HP_BONUS))


func _apply_altar(index: int) -> void:
	var elements := [
		Elements.Element.METAL, Elements.Element.WOOD, Elements.Element.WATER,
		Elements.Element.FIRE, Elements.Element.EARTH,
	]
	if index < 0 or index >= elements.size():
		return
	var element: int = elements[index]
	Game.instance.add_element_damage_stack(element)
	print("[Encounter] 祭坛：%s系技能伤害 +%d%%（累计 %d 层）" % [
		Elements.name_of(element),
		roundi(Encounters.ALTAR_DAMAGE_BONUS_PER_STACK * 100.0),
		int(Game.instance.element_damage_stacks.get(element, 0)),
	])


func _apply_chest() -> void:
	var game := Game.instance
	var level: int = game.level
	var total_exp := 0
	for i in Encounters.CHEST_LEVEL_COUNT:
		total_exp += Game.exp_required_for(level + i)

	# P20：宝箱怪围触发者。
	_spawn_chest_enemies()
	game.add_exp(total_exp)
	print("[Encounter] 宝箱：获得 %d 经验（=升 %d 级），刷出 %d 只夜魇"
		% [total_exp, Encounters.CHEST_LEVEL_COUNT, Encounters.CHEST_ENEMY_COUNT])


## 在触发玩家周围刷 20 只普通夜魇围攻。
func _spawn_chest_enemies() -> void:
	if _spawner == null or not _spawner.has_method(&"spawn_normal_at"):
		return

	var center := _triggering_player if _triggering_player != null else _player
	if center == null or not is_instance_valid(center):
		return

	for i in Encounters.CHEST_ENEMY_COUNT:
		var angle := _rng.randf() * TAU
		var distance := _rng.randf_range(Encounters.CHEST_ENEMY_RADIUS_MIN, Encounters.CHEST_ENEMY_RADIUS_MAX)
		var position := center.global_position + Vector2.from_angle(angle) * distance
		_spawner.call(&"spawn_normal_at", position)


func _skill_manager() -> Node:
	var p := _triggering_player if _triggering_player != null else _player
	if p == null:
		return null
	return p.get_node_or_null(^"SkillManager")


# ------------------------------------------------------------------ 调试 / 自检

## 调试键 Y：立刻在玩家附近刷一个标记，三种类型轮流（方便逐个测试）。
func debug_spawn_next() -> void:
	if Game.instance == null or Game.instance.is_over:
		return
	var type_id: StringName = Encounters.TYPES[_debug_cycle % Encounters.TYPES.size()]
	_debug_cycle += 1
	_spawn_marker(type_id)
	print("[Encounter][Debug] 手动刷出：%s" % Encounters.DISPLAY_NAMES.get(type_id, ""))


## 当前是否有标记 / 标记类型（自检用）。
func has_marker() -> bool:
	return _marker != null and is_instance_valid(_marker)


func get_marker_type() -> StringName:
	return _active_marker_type()


## 当前标记剩余存在时间（秒，自检用）。
func get_marker_life_left() -> float:
	return _marker_life


## 下一次排定刷新时间（游戏秒，自检用）。
func get_next_spawn_time() -> float:
	return _next_time
