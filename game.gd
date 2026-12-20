extends Node
class_name Game
## 全局游戏状态（挂在 Main 根节点上）。
## - elapsed：游戏已进行秒数，每帧累计
## - kills  ：击杀数，由敌人死亡时累加
## - level / exp：等级与经验，拾取经验宝石时累加，需求 = 8 + (level-1)×6
## 其他脚本通过 Game.get_elapsed() / get_kills() / get_level() / get_exp() 读取，
## Game.register_kill() / register_gem_pickup() 记账。
## 玩家死亡后由本节点负责：暂停整棵树 + 弹出结算面板。
## 升级时由本节点负责：暂停整棵树 + 弹出三选一面板（卡池生成 / 效果应用都在本脚本）。

## 技能数值表（升级卡的文案与生效数值都从这里取）。
const Skills = preload("res://data/skills.gd")
## P12 最高纪录存档。
const SaveManager = preload("res://save_manager.gd")
## P16 夜相变化配置。
const NightPhases = preload("res://data/night_phases.gd")
## P18 随机奇遇配置（商人花费 / 祭坛叠加倍率等）。
const Encounters = preload("res://data/encounters.gd")
## P19 局外成长配置（四项强化、价格）。
const Upgrades = preload("res://data/upgrades.gd")



## 升级卡种类。技能卡带 skill_id，属性卡用独立 id。
const UPGRADE_SKILL_UPGRADE: StringName = &"skill_upgrade"
const UPGRADE_NEW_SKILL: StringName = &"new_skill"
const UPGRADE_MOVE_SPEED: StringName = &"move_speed"
const UPGRADE_MAX_HP: StringName = &"max_hp"
## P8 属性卡：吸附半径 +25% / 全伤害 +8% / 冷却 −5%。
const UPGRADE_PICKUP_RADIUS: StringName = &"pickup_radius"
const UPGRADE_ALL_DAMAGE: StringName = &"all_damage"
const UPGRADE_COOLDOWN: StringName = &"cooldown"
## 兼容旧接口：火球升级卡 id。
const UPGRADE_FIREBALL: StringName = &"fireball"

## 卡池权重（数值越大越容易抽到）：
##   新技能解锁卡  8（仅技能位未满且未持有时进池）
##   已有技能升级卡 10（仅未满级时进池）
##   属性卡        10（可重复出现，是卡池不足时的兜底）
const NEW_SKILL_CARD_WEIGHT: int = 8
const SKILL_UPGRADE_CARD_WEIGHT: int = 10
const ATTRIBUTE_CARD_WEIGHT: int = 10

## 每次升级弹几张卡。
const UPGRADE_CARD_COUNT: int = 3
## 移速卡加成倍率（+6%）。
const UPGRADE_MOVE_SPEED_MULT: float = 1.06
## 生命上限卡：上限 +15，同时回复 15。
const UPGRADE_MAX_HP_BONUS: float = 15.0
## 吸附半径卡：经验宝石吸附半径 ×1.25。
const UPGRADE_PICKUP_RADIUS_MULT: float = 1.25
## 全伤害卡：所有技能伤害 ×1.08。
const UPGRADE_ALL_DAMAGE_MULT: float = 1.08
## 冷却卡：所有技能冷却 ×0.95。
const UPGRADE_COOLDOWN_MULT: float = 0.95


## 当前运行的 Game 实例；Main 进入场景树时自动赋值。
static var instance: Game = null

## P20 双人模式：主菜单设此标志后，开局生成 2P。
static var coop_mode: bool = false

## 游戏已进行秒数。
var elapsed: float = 0.0
## 击杀数。
var kills: int = 0

## 当前等级（从 1 开始）。
var level: int = 1
## 当前等级内已积累的经验（升级时会扣除对应需求，溢出部分保留）。
var exp: int = 0
## P18 五行祭坛叠加：Element → 已叠层数。每层让该属性技能伤害 +30%。
var element_damage_stacks: Dictionary = {}

## 击杀数变化时发出，HUD 等可以监听。
signal kills_changed(total: int)
## 经验 / 等级变化时发出（level, 当前等级内经验, 升下一级所需经验），HUD 等可以监听。
signal exp_changed(level: int, exp: int, required: int)
## 升级时发出（三选一升级界面接这个信号）。连续升级会连续发出多次。
signal leveled_up(new_level: int)
## 本局结束（玩家死亡）时发出。
signal game_over
## BOSS 被击杀、进入胜利结算时发出。
signal victory
## P16 夜相变化：换相时发出（new_index, phase_name）。
signal night_phase_changed(new_index: int, phase_name: String)

## 结算面板节点路径（相对本节点）。
@export var death_screen_path: NodePath = ^"DeathScreen"
## 升级三选一面板节点路径（相对本节点）。
@export var upgrade_panel_path: NodePath = ^"UpgradePanel"

## 本局是否已经结束（防止重复结算）。
var is_over: bool = false
## 本次结束是否是 BOSS 击杀后的胜利结算（区别于玩家死亡）。
var is_victory: bool = false
## 是否已经进入无尽模式（BOSS 击杀后点「无尽模式」）。
var is_endless: bool = false
## 本局 BOSS 是否已被击杀。
var boss_defeated: bool = false

## P12 存档路径。自检会改成临时路径，正常游戏用 user://save.cfg。
var save_path: String = SaveManager.SAVE_PATH
## 自动保存间隔（秒）：长局中途退出也能保留最长存活 / 最高等级。
const AUTO_SAVE_INTERVAL: float = 10.0
var _auto_save_left: float = AUTO_SAVE_INTERVAL

## P16 夜相：当前相索引（0–3），换相渐变计时。
var _phase_index: int = 0
var _phase_prev_index: int = 0
var _phase_transition_t: float = 1.0  ## 0→1，换相后从 0 开始 lerp 氛围色
## P16 氛围：CanvasModulate 节点（代码创建，作用于 World 默认画布）。
var _canvas_modulate: CanvasModulate = null

## 是否正在等玩家选升级卡（此时游戏处于暂停状态）。
var is_choosing_upgrade: bool = false

## 还没处理完的升级次数：连升两级会排队，选完一张立刻弹下一张。
var _pending_upgrades: int = 0
## 当前面板上的选项（下标与卡片槽位一一对应）。
var _current_options: Array[Dictionary] = []

var _death_screen: Node = null
var _upgrade_panel: Node = null
var _player: Node = null
## P20 2P 玩家引用（双人模式时有效）。
var _player2: Node = null
var _spawner: Node = null

## P20 升级时当前选卡者：0=1P，1=2P（单人模式始终为 0）。
var _upgrade_chooser: int = 0

## P19：本局结算获得的灵石（传给结算界面显示）。
var _spirit_earned: int = 0


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_death_screen = get_node_or_null(death_screen_path)
	_upgrade_panel = get_node_or_null(upgrade_panel_path)
	_spawner = get_node_or_null(^"Spawner")

	# P16 夜相氛围：CanvasModulate 只作用于默认画布（World），不影响 HUD / 主菜单。
	_canvas_modulate = CanvasModulate.new()
	_canvas_modulate.name = "NightPhaseModulate"
	_canvas_modulate.color = NightPhases.atmosphere_color(0.0)
	add_child(_canvas_modulate)

	# 玩家死亡 → 结束本局（用信号连接，不硬编码节点路径）
	var player := _resolve_player()
	if player != null and player.has_signal(&"died"):
		player.died.connect(_on_player_died)

	# 升级 → 暂停 + 弹三选一
	leveled_up.connect(_on_leveled_up)
	if _upgrade_panel != null and _upgrade_panel.has_signal(&"card_chosen"):
		_upgrade_panel.card_chosen.connect(_on_upgrade_card_chosen)

	# P12 BOSS 击杀 → 胜利结算；结算面板按钮 → 无尽 / 主菜单。
	if _spawner != null and _spawner.has_signal(&"boss_defeated"):
		_spawner.boss_defeated.connect(_on_boss_defeated)

	if _death_screen != null:
		if _death_screen.has_signal(&"endless_requested"):
			_death_screen.endless_requested.connect(_on_endless_requested)
		if _death_screen.has_signal(&"menu_requested"):
			_death_screen.menu_requested.connect(_on_menu_requested)

	# P19：开局应用永久强化
	_apply_permanent_upgrades()

	# P20 双人模式：生成 2P。
	if coop_mode:
		_spawn_player2()


func _process(delta: float) -> void:
	if is_over:
		return
	elapsed += delta

	# P16 夜相变化检测
	_tick_night_phase()
	if _canvas_modulate != null:
		_canvas_modulate.color = get_atmosphere_color()

	# 每 10 秒把当前成绩写进纪录（只在刷新纪录时真正落盘）。
	_auto_save_left -= delta
	if _auto_save_left <= 0.0:
		_auto_save_left += AUTO_SAVE_INTERVAL
		_save_current_record()


## 调试按键（仅 debug 构建生效，release 导出自动失效）。
func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	match event.keycode:
		KEY_B:
			_debug_spawn_boss()
			get_viewport().set_input_as_handled()
		KEY_N:
			_debug_toggle_invincible()
			get_viewport().set_input_as_handled()
		KEY_K:
			_debug_damage_boss()
			get_viewport().set_input_as_handled()
		KEY_T:
			_debug_skip_to_next_phase()
			get_viewport().set_input_as_handled()
		KEY_Y:
			_debug_spawn_encounter()
			get_viewport().set_input_as_handled()
		KEY_U:
			_debug_add_spirit_stones()
			get_viewport().set_input_as_handled()


func _debug_spawn_boss() -> void:
	var spawner := get_node_or_null(^"Spawner")
	if spawner == null or not spawner.has_method(&"spawn_boss"):
		return
	if is_over:
		return
	spawner.call(&"spawn_boss")


var _debug_invincible: bool = false

func _debug_toggle_invincible() -> void:
	var player := _resolve_player()
	if player == null:
		return

	_debug_invincible = not _debug_invincible
	if _debug_invincible:
		player.set(&"_invincible_left", 1.0e12)
	else:
		player.set(&"_invincible_left", 0.0)
		player.set(&"modulate", Color.WHITE)
	print("[Debug] 无敌=%s" % ("开" if _debug_invincible else "关"))


func _debug_damage_boss() -> void:
	var spawner := get_node_or_null(^"Spawner")
	if spawner == null or not spawner.has_method(&"get_boss"):
		return
	var boss: Node2D = spawner.call(&"get_boss")
	if boss == null or not is_instance_valid(boss) or not (&"hp" in boss):
		return
	var max_hp: float = float(boss.get(&"max_hp"))
	boss.call(&"take_damage", max_hp * 0.30)
	print("[Debug] BOSS 受到 %.0f 点伤害（最大血量 30%%）" % [max_hp * 0.30])


## 调试：把局内计时跳到下一相开始前 5 秒
## （子时→3:40 / 丑时→7:25 / 寅时→11:10 / 卯时→14:55）。
## 只改 elapsed 这一个值，不碰 Spawner 的任何计时状态：
## 普通刷怪累计器、精英 next_elite_time、BOSS 固定 900 秒都按原计划继续。
func _debug_skip_to_next_phase() -> void:
	if is_over:
		return

	var idx: int = NightPhases.phase_index(elapsed)
	var boundary: float
	if idx + 1 < NightPhases.PHASE_COUNT:
		boundary = float(NightPhases.configs[idx + 1]["start"])
	else:
		# 最后一相（卯时）没有「下一相」，跳到夜魇王 15:00 登场前 5 秒。
		boundary = float(NightPhases.configs[idx]["end"])

	var target := boundary - 5.0
	if target <= elapsed + 0.001:
		# 已经在下一相开始前的最后 5 秒内，不做回跳，免得计时倒退。
		print("[Debug] 已在下一相开始前 5 秒内（%s），不跳" % format_time(elapsed))
		return

	elapsed = target
	print("[Debug] 计时跳到 %s（下一相 %s 开始前 5 秒）"
		% [format_time(elapsed), format_time(boundary)])


## 调试：立刻在玩家附近刷一个奇遇标记（三种类型轮流，方便逐个测试）。
func _debug_spawn_encounter() -> void:
	var manager := get_node_or_null(^"EncounterManager")
	if manager == null or not manager.has_method(&"debug_spawn_next"):
		return
	manager.call(&"debug_spawn_next")


## 记录一次击杀。
func add_kill() -> void:
	kills += 1
	kills_changed.emit(kills)

	# P14：击杀通知玩家攒大招能量
	var player := _resolve_player()
	if player != null and player.has_method(&"add_ultimate_energy"):
		player.add_ultimate_energy(1)
	# P20：双人模式 2P 也攒能量
	if coop_mode and _player2 != null and is_instance_valid(_player2) and _player2.has_method(&"add_ultimate_energy"):
		_player2.add_ultimate_energy(1)


# ------------------------------------------------------------------ P16 夜相变化

## 每帧检测换相并推进氛围色渐变。
func _tick_night_phase() -> void:
	var new_idx: int = NightPhases.phase_index(elapsed)
	if new_idx != _phase_index:
		var cfg: Dictionary = NightPhases.configs[new_idx]
		_phase_prev_index = _phase_index
		_phase_index = new_idx
		_phase_transition_t = 0.0
		night_phase_changed.emit(new_idx, String(cfg["name"]))
	_phase_transition_t = minf(_phase_transition_t + get_process_delta_time() / 3.0, 1.0)


## 当前相索引（0–3）。
func get_phase_index() -> int:
	return _phase_index


## 全部相名（供 HUD 小字读取）。
func get_phase_names() -> Array:
	var names: Array = []
	for cfg in NightPhases.configs:
		names.append(String(cfg["name"]))
	return names


## 当前氛围色（两相之间线性过渡）。
func get_atmosphere_color() -> Color:
	return NightPhases.lerp_atmosphere(_phase_prev_index, _phase_index, _phase_transition_t)


## 升到 level 级需要多少经验：8 + (level - 1) × 6（Lv1→2 需 8，Lv2→3 需 14，Lv3→4 需 20 …）。
static func exp_required_for(level_value: int) -> int:
	return 8 + (maxi(level_value, 1) - 1) * 6


## 当前等级升下一级所需经验。
func get_required_exp() -> int:
	return exp_required_for(level)


## 加经验：达到需求就升级（扣掉需求、溢出保留），一次加太多可以连升多级。
## 每升一级发一次 leveled_up —— 升级面板据此暂停游戏弹三选一，连升就连弹。
func add_exp(amount: int) -> void:
	if amount <= 0:
		return

	# P19：悟性永久强化倍率
	var player := _resolve_player()
	if player != null and player.has_method(&"get_permanent_exp_mult"):
		amount = maxi(int(ceil(float(amount) * float(player.get_permanent_exp_mult()))), 1)

	exp += amount

	var gained := 0
	while exp >= get_required_exp():
		exp -= get_required_exp()
		level += 1
		gained += 1
		SoundManager.play("level_up")
		leveled_up.emit(level)

	if gained > 0:
		print("[Game] 升级！Lv.%d（本次连升 %d 级，当前经验 %d / %d，击杀 %d，本局 %.1f 秒）"
			% [level, gained, exp, get_required_exp(), kills, elapsed])

	exp_changed.emit(level, exp, get_required_exp())


## P18 奇遇·神秘商人：花费当前等级内的经验（不降级）。经验不够返回 false。
func spend_exp(amount: int) -> bool:
	var cost := maxi(amount, 0)
	if cost <= 0:
		return true
	if exp < cost:
		return false

	exp -= cost
	exp_changed.emit(level, exp, get_required_exp())
	return true


## P18 奇遇·五行祭坛：给某个属性的技能伤害叠一层（+30%）。
func add_element_damage_stack(element: int) -> void:
	element_damage_stacks[element] = int(element_damage_stacks.get(element, 0)) + 1


## P18 某技能当前吃到的祭坛伤害倍率：取技能携带属性里叠得最高的一支。
## 无叠加 / 无属性 / Game 不存在时返回 1.0。
static func get_element_damage_multiplier(elements: Array) -> float:
	if instance == null:
		return 1.0
	return Encounters.element_damage_multiplier(instance.element_damage_stacks, elements)


## 玩家死亡：记录成绩 + 暂停游戏 + 弹结算面板。
func _on_player_died() -> void:
	if is_over:
		return

	# P20 双人模式：检查是否两人都倒地。
	if coop_mode:
		if not _both_players_down():
			# 只有一人倒地，等待复活，不结账。
			return
		# 两人都死 → 结账。

	is_over = true
	is_victory = false
	_save_current_record()
	# P19：死亡结算发灵石
	_award_spirit_stones(0)
	game_over.emit()

	# 暂停：敌人 / 刷怪 / 计时全部停住（结算面板的 process_mode = ALWAYS，按钮仍可点）
	get_tree().paused = true

	if _death_screen != null and _death_screen.has_method(&"show_result"):
		_death_screen.show_result(elapsed, level, kills, _spirit_earned)


## P20：检查是否两个玩家都处于倒地状态。
func _both_players_down() -> bool:
	var p1_down := false
	var p2_down := false

	if _player != null and is_instance_valid(_player):
		p1_down = bool(_player.get("is_down")) if "is_down" in _player else bool(_player.get("is_dead"))
	else:
		p1_down = true  # 不存在视为倒地

	if _player2 != null and is_instance_valid(_player2):
		p2_down = bool(_player2.get("is_down")) if "is_down" in _player2 else bool(_player2.get("is_dead"))
	else:
		return false  # 单人模式，2P 不存在不算倒地，走正常死亡流程

	return p1_down and p2_down


## P12：BOSS 被击杀 → 胜利结算（用时 / 等级 / 击杀数）。
func _on_boss_defeated() -> void:
	if is_over:
		return

	is_over = true
	is_victory = true
	boss_defeated = true
	_save_current_record()
	# P19：胜利结算发灵石 + 通关奖励 100
	_award_spirit_stones(100)
	SoundManager.play("victory")
	victory.emit()

	# 与死亡结算一致：暂停整棵树，结算面板 process_mode = ALWAYS 仍可点。
	get_tree().paused = true

	if _death_screen != null and _death_screen.has_method(&"show_victory"):
		_death_screen.show_victory(elapsed, level, kills, _spirit_earned)


## 点击「无尽模式」：收起胜利面板、解除暂停，刷怪曲线继续但不再生成 BOSS。
func start_endless_mode() -> bool:
	if not is_victory:
		return false

	is_victory = false
	is_over = false
	is_endless = true

	if _death_screen != null and _death_screen.has_method(&"hide_panel"):
		_death_screen.hide_panel()
	if _spawner != null and _spawner.has_method(&"enter_endless"):
		_spawner.enter_endless()

	get_tree().paused = false
	print("[Game] 进入无尽模式（当前 %s，Lv.%d，击杀 %d）"
		% [format_time(elapsed), level, kills])
	return true


func _on_endless_requested() -> void:
	start_endless_mode()


func _on_menu_requested() -> void:
	return_to_main_menu()


## 返回主菜单：先解除暂停，再切换场景。
func return_to_main_menu() -> bool:
	_save_current_record()
	get_tree().paused = false
	var err := get_tree().change_scene_to_file("res://menu.tscn")
	if err != OK:
		push_error("[Game] 返回主菜单失败，错误码 %d" % err)
		return false
	return true


## 把当前成绩写入最高纪录（只升不降）。
func _save_current_record() -> Dictionary:
	return SaveManager.record_run(elapsed, level, save_path)


# ------------------------------------------------------------------ P19 局外成长

## 开局时读取永久强化等级并应用到玩家。
func _apply_permanent_upgrades() -> void:
	var player := _resolve_player()
	if player == null:
		return

	var levels := SaveManager.load_upgrade_levels(save_path)

	# 剑气：攻击力倍率
	var sword_lv := int(levels["sword_qi"])
	if sword_lv > 0 and player.has_method(&"apply_permanent_attack_mult"):
		player.apply_permanent_attack_mult(1.0 + float(sword_lv) * Upgrades.config(Upgrades.ID_SWORD_QI)["effect_per_level"])

	# 体魄：生命上限
	var physique_lv := int(levels["physique"])
	if physique_lv > 0 and player.has_method(&"apply_permanent_max_hp"):
		player.apply_permanent_max_hp(float(physique_lv) * 10.0)

	# 疾风：移速
	var gale_lv := int(levels["gale"])
	if gale_lv > 0 and player.has_method(&"apply_permanent_move_speed"):
		player.apply_permanent_move_speed(1.0 + float(gale_lv) * Upgrades.config(Upgrades.ID_GALE)["effect_per_level"])

	# 悟性：经验获取
	var wisdom_lv := int(levels["wisdom"])
	if wisdom_lv > 0 and player.has_method(&"apply_permanent_exp_mult"):
		player.apply_permanent_exp_mult(1.0 + float(wisdom_lv) * Upgrades.config(Upgrades.ID_WISDOM)["effect_per_level"])


## 根据存活分钟和击杀数计算灵石并写入存档。
func _award_spirit_stones(bonus: int) -> void:
	var minutes := int(maxf(elapsed, 0.0) / 60.0)
	var spirit := minutes * 10 + kills / 10 + bonus
	_spirit_earned = maxi(spirit, 0)

	var total := SaveManager.load_spirit_stones(save_path) + _spirit_earned
	SaveManager.save_spirit_stones(total, save_path)

	print("[Game] 灵石 +%d（存活 %d 分钟 + 击杀 %d + 奖励 %d）→ 余额 %d"
		% [_spirit_earned, minutes, kills, bonus, total])


## debug 键 U：+500 灵石（仅 debug 构建）。
func _debug_add_spirit_stones() -> void:
	var total := SaveManager.load_spirit_stones(save_path) + 500
	SaveManager.save_spirit_stones(total, save_path)
	print("[Debug] 灵石 +500，当前余额 %d" % total)


# ------------------------------------------------------------------ 升级三选一

## 升级信号：先把升级次数入队，再（当前没有面板时）立刻弹第一张。
func _on_leveled_up(_new_level: int) -> void:
	# 等级刷新时立刻落盘一次，避免玩家在自动保存间隔内退出导致最高等级丢失。
	_save_current_record()
	_pending_upgrades += 1
	# P20 双人模式：每发升级信号时，选卡权在 1P。多次连续升级时保持当前的 chooser。
	_open_next_upgrade()


## 弹出下一张升级面板：暂停游戏 + 出 3 张卡（连升时会被连续调用）。
func _open_next_upgrade() -> void:
	if is_over or is_choosing_upgrade or _pending_upgrades <= 0:
		return

	var options := build_upgrade_options()
	if options.is_empty() or _upgrade_panel == null or not _upgrade_panel.has_method(&"show_cards"):
		# 没有可选项 / 没有面板：清空排队，别把游戏卡死在暂停状态
		push_warning("[Game] 没有可用的升级面板或升级卡，跳过本次三选一")
		_pending_upgrades = 0
		return

	_current_options = options
	is_choosing_upgrade = true
	get_tree().paused = true

	# P20 双人模式：标题标明谁在选。
	var title := "升级！Lv.%d" % level
	if coop_mode:
		title += "（%s 选卡）" % ("1P" if _upgrade_chooser == 0 else "2P")
	_upgrade_panel.show_cards(title, options)


## 玩家选了第 index 张卡：应用效果 → 收起面板 → 还有排队就继续弹，否则恢复游戏。
func _on_upgrade_card_chosen(index: int) -> void:
	if not is_choosing_upgrade:
		return
	if index < 0 or index >= _current_options.size():
		return

	var option: Dictionary = _current_options[index]
	is_choosing_upgrade = false
	_current_options = []
	_pending_upgrades = maxi(_pending_upgrades - 1, 0)

	apply_upgrade(option)

	if _upgrade_panel != null and _upgrade_panel.has_method(&"hide_panel"):
		_upgrade_panel.hide_panel()

	# P20 双人模式：选完一张后切换选卡权。
	if coop_mode:
		_upgrade_chooser = 1 - _upgrade_chooser

	if _pending_upgrades > 0 and not is_over:
		_open_next_upgrade()      # 连升：游戏保持暂停，立刻弹下一张
		return

	if not is_over:
		get_tree().paused = false


## 生成当前可用的升级卡（加权卡池，3 张不重复）：
##   - 已有技能升级卡（未满级）：权重 10
##   - 新技能解锁卡（未持有且技能位 < 4）：权重 8
##   - 属性卡（移速 / 生命 / 吸附 / 全伤害 / 冷却）：权重 10
## 可选项不足 3 张时（技能全满级 + 属性卡抽完）用属性卡补齐 —— 属性卡允许重复。
func build_upgrade_options() -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	# P20：双人模式用当前选卡者的技能管理器来生成卡池。
	var manager := _get_chooser_skill_manager() if coop_mode else _resolve_skill_manager()

	if manager != null:
		var max_slots := int(manager.get_max_skill_slots())
		var owned_count := int(manager.get_skill_count())

		for skill_id in Skills.SKILL_IDS:
			if manager.has_skill(skill_id):
				var upgrade := _make_skill_upgrade_option(skill_id)
				if not upgrade.is_empty():
					upgrade["weight"] = SKILL_UPGRADE_CARD_WEIGHT
					pool.append(upgrade)
			elif owned_count < max_slots:
				var unlock := _make_new_skill_option(skill_id)
				if not unlock.is_empty():
					unlock["weight"] = NEW_SKILL_CARD_WEIGHT
					pool.append(unlock)

	# 属性卡也参与加权抽样：否则技能卡凑满 3 张时，属性卡永远只是「兜底」，
	# 权重 10 形同虚设。属性卡允许重复，技能卡不允许。
	var attributes: Array[Dictionary] = [
		_make_move_speed_option(),
		_make_max_hp_option(),
		_make_pickup_radius_option(),
		_make_all_damage_option(),
		_make_cooldown_option(),
	]
	for option in attributes:
		option["weight"] = ATTRIBUTE_CARD_WEIGHT
	pool.append_array(attributes)
	pool.shuffle()

	if pool.is_empty():
		return []

	var options: Array[Dictionary] = _weighted_sample(pool, UPGRADE_CARD_COUNT)

	# 可选项不足 3 张 → 用属性卡补齐（技能卡绝不重复）
	var filler := 0
	while options.size() < UPGRADE_CARD_COUNT and not attributes.is_empty():
		var source: Dictionary = attributes[filler % attributes.size()]
		options.append(source.duplicate(true))
		filler += 1

	options.shuffle()
	return options


## 按权重不放回抽样：每张卡被抽中的概率 = 权重 / 剩余总权重。
func _weighted_sample(pool: Array[Dictionary], count: int) -> Array[Dictionary]:
	var remaining: Array[Dictionary] = []
	remaining.assign(pool)
	var picked: Array[Dictionary] = []

	while picked.size() < count and not remaining.is_empty():
		var total := 0
		for option in remaining:
			total += maxi(int(option.get("weight", 1)), 1)

		var roll := randi_range(1, total)
		var index := remaining.size() - 1
		for i in remaining.size():
			roll -= maxi(int(remaining[i].get("weight", 1)), 1)
			if roll <= 0:
				index = i
				break

		picked.append(remaining[index])
		remaining.remove_at(index)

	return picked


## 已有技能升级卡：逐项对比「当前级 → 下一级」的数值，全部来自 data/skills.gd。
func _make_skill_upgrade_option(skill_id: StringName) -> Dictionary:
	var manager := _resolve_skill_manager()
	if manager == null:
		return {}

	var current := int(manager.get_skill_level(skill_id))
	var max_level := Skills.skill_max_level(skill_id)
	if current <= 0 or current >= max_level:
		return {}

	var next_level := current + 1
	var from: Dictionary = Skills.skill_config(skill_id, current)
	var to: Dictionary = Skills.skill_config(skill_id, next_level)
	var lines := _skill_change_lines(skill_id, from, to)
	if lines.is_empty():
		lines.append("技能数值提升")

	return {
		"kind": UPGRADE_SKILL_UPGRADE,
		"id": StringName("upgrade_%s" % String(skill_id)),
		"skill_id": skill_id,
		"title": "%s Lv.%d → Lv.%d" % [Skills.skill_name(skill_id), current, next_level],
		"desc": "\n".join(lines),
		"target_level": next_level,
		"fusion_hint": _has_fusion_hint(skill_id, next_level),
	}


## 新技能解锁卡：显示 Lv.1 的核心数值。
func _make_new_skill_option(skill_id: StringName) -> Dictionary:
	var config: Dictionary = Skills.skill_config(skill_id, 1)
	if config.is_empty():
		return {}

	var desc := ""
	match skill_id:
		Skills.WOOD_VINES_ID:
			desc = "在敌群最密集处种下毒藤，持续 %.0f 秒\n半径 %d，每 %.1f 秒造成 %d 伤害\n减速 %d%%，持有木时每秒回血 %.1f" % [
				float(config["duration"]),
				int(config["radius"]),
				float(config["tick_interval"]),
				int(config["tick_damage"]),
				roundi(float(config["slow"]) * 100.0),
				float(config["regen_per_sec"]),
			]
		Skills.FROST_RING_ID:
			desc = "以自身为中心扩散冰环\n半径 %d，伤害 %d，减速 %d%%\n冷却 %.2f 秒" % [
				int(config["radius"]),
				int(config["damage"]),
				roundi(float(config["slow"]) * 100.0),
				float(config["cooldown"]),
			]
		Skills.METAL_SWORD_ID:
			desc = "自动锁定最近敌人发射飞剑\n伤害 %d，%d 把飞剑，穿透 %d 个目标\n冷却 %.2f 秒" % [
				int(config["damage"]),
				int(config["sword_count"]),
				int(config["pierce"]) + 1,
				float(config["cooldown"]),
			]
		Skills.EARTH_SPIKES_ID:
			desc = "在周围刺出 %d 根地刺\n伤害 %d，击退 %d，受伤减免 %d%%\n冷却 %.2f 秒" % [
				int(config["spike_count"]),
				int(config["damage"]),
				int(config["knockback_speed"]),
				roundi(float(config["damage_reduction"]) * 100.0),
				float(config["cooldown"]),
			]
		_:
			desc = "解锁新的主动技能（Lv.1）"

	return {
		"kind": UPGRADE_NEW_SKILL,
		"id": StringName("new_%s" % String(skill_id)),
		"skill_id": skill_id,
		"title": "解锁 %s Lv.1" % Skills.skill_name(skill_id),
		"desc": desc,
		"fusion_hint": _has_fusion_hint(skill_id, 1),
	}


## 相生融合提示：只有「这张卡会把技能升到 ≥Lv.3」、相生伙伴已 ≥Lv.3、
## 且对应融合还没解锁时，才打金色「融」角标。
## target_level 是选卡后该技能的等级：新技能解锁卡为 1，升级卡为下一级。
func _has_fusion_hint(skill_id: StringName, target_level: int) -> bool:
	if target_level < Skills.FUSION_LEVEL_REQUIRED:
		return false

	var manager := _resolve_skill_manager()
	if manager == null:
		return false

	for partner in Skills.fusion_partner_ids(skill_id):
		if int(manager.get_skill_level(partner)) < Skills.FUSION_LEVEL_REQUIRED:
			continue
		var fusion_id := Skills.fusion_id_for_members(skill_id, partner)
		if fusion_id == &"":
			continue
		if manager.has_method(&"has_fusion") and bool(manager.has_fusion(fusion_id)):
			continue
		return true
	return false


## 两个等级的数值差异 → 卡面文案。字段名按技能类型分别处理。
func _skill_change_lines(skill_id: StringName, from: Dictionary, to: Dictionary) -> PackedStringArray:
	# 先用普通 Array 收集（引用传递，辅助函数 append 能改到本体），最后再转 PackedStringArray
	var lines: Array[String] = []

	match skill_id:
		Skills.FIREBALL_ID:
			_add_change_line(lines, from, to, "damage", "伤害", 0)
			_add_change_line(lines, from, to, "cooldown", "冷却", 2, "s")
			_add_change_line(lines, from, to, "projectile_count", "火球数", 0)
			_add_change_line(lines, from, to, "explosion_radius", "爆炸半径", 0)
		Skills.WOOD_VINES_ID:
			_add_change_line(lines, from, to, "radius", "作用半径", 0)
			_add_change_line(lines, from, to, "tick_damage", "每跳伤害", 0)
			_add_change_line(lines, from, to, "slow", "减速", 0, "%", 100.0)
			_add_change_line(lines, from, to, "regen_per_sec", "每秒回复", 1)
			_add_change_line(lines, from, to, "cooldown", "冷却", 2, "s")
		Skills.FROST_RING_ID:
			_add_change_line(lines, from, to, "radius", "作用半径", 0)
			_add_change_line(lines, from, to, "damage", "伤害", 0)
			_add_change_line(lines, from, to, "slow", "减速", 0, "%", 100.0)
			_add_change_line(lines, from, to, "cooldown", "冷却", 2, "s")
		Skills.METAL_SWORD_ID:
			_add_change_line(lines, from, to, "damage", "伤害", 0)
			_add_change_line(lines, from, to, "sword_count", "飞剑数", 0)
			_add_change_line(lines, from, to, "pierce", "穿透", 0)
			_add_change_line(lines, from, to, "cooldown", "冷却", 2, "s")
		Skills.EARTH_SPIKES_ID:
			_add_change_line(lines, from, to, "radius", "作用半径", 0)
			_add_change_line(lines, from, to, "spike_count", "地刺数", 0)
			_add_change_line(lines, from, to, "damage", "伤害", 0)
			_add_change_line(lines, from, to, "knockback_speed", "击退", 0)
			_add_change_line(lines, from, to, "damage_reduction", "受伤减免", 0, "%", 100.0)
			_add_change_line(lines, from, to, "cooldown", "冷却", 2, "s")

	return PackedStringArray(lines)


## 字段有变化时追加一行「标签 旧 → 新」；decimals 为小数位，scale 用于百分比换算。
func _add_change_line(
	lines: Array[String],
	from: Dictionary,
	to: Dictionary,
	field: String,
	label: String,
	decimals: int,
	suffix: String = "",
	scale: float = 1.0
) -> void:
	if not from.has(field) or not to.has(field):
		return

	var old_value := float(from[field]) * scale
	var new_value := float(to[field]) * scale
	if is_equal_approx(old_value, new_value):
		return

	var old_text := str(roundi(old_value))
	var new_text := str(roundi(new_value))
	if decimals > 0:
		var number_format := "%." + str(decimals) + "f"
		old_text = number_format % old_value
		new_text = number_format % new_value

	lines.append("%s %s → %s%s" % [label, old_text, new_text, suffix])


## 移速卡：move_speed × 1.06。
func _make_move_speed_option() -> Dictionary:
	var player := _resolve_player()
	var speed := float(player.move_speed) if player != null and ("move_speed" in player) else 0.0
	var next_speed := speed * UPGRADE_MOVE_SPEED_MULT
	return {
		"id": UPGRADE_MOVE_SPEED,
		"title": "移速 +6%",
		"desc": "移速 %d → %d（+6%%）" % [roundi(speed), roundi(next_speed)],
		"mult": UPGRADE_MOVE_SPEED_MULT,
	}


## 生命上限卡：上限 +15，并立刻回复 15 点。
func _make_max_hp_option() -> Dictionary:
	var player := _resolve_player()
	var max_hp := float(player.max_hp) if player != null and ("max_hp" in player) else 0.0
	var next_max := max_hp + UPGRADE_MAX_HP_BONUS
	return {
		"id": UPGRADE_MAX_HP,
		"title": "生命上限 +15",
		"desc": "生命上限 %d → %d\n并回复 %d 点生命" % [roundi(max_hp), roundi(next_max), int(UPGRADE_MAX_HP_BONUS)],
		"bonus": UPGRADE_MAX_HP_BONUS,
	}


## 吸附半径卡：经验宝石吸附半径 ×1.25（乘算叠加）。
func _make_pickup_radius_option() -> Dictionary:
	var player := _resolve_player()
	var current := 1.0
	if player != null and player.has_method(&"get_pickup_radius_multiplier"):
		current = float(player.get_pickup_radius_multiplier())
	var next := current * UPGRADE_PICKUP_RADIUS_MULT
	return {
		"id": UPGRADE_PICKUP_RADIUS,
		"title": "吸附半径 +25%",
		"desc": "经验宝石吸附半径 ×%.2f → ×%.2f" % [current, next],
		"mult": UPGRADE_PICKUP_RADIUS_MULT,
	}


## 全伤害卡：所有技能伤害 ×1.08（乘算叠加，施放时统一结算）。
func _make_all_damage_option() -> Dictionary:
	var manager := _resolve_skill_manager()
	var current := 1.0
	if manager != null and manager.has_method(&"get_damage_multiplier"):
		current = float(manager.get_damage_multiplier())
	var next := current * UPGRADE_ALL_DAMAGE_MULT
	return {
		"id": UPGRADE_ALL_DAMAGE,
		"title": "全伤害 +8%",
		"desc": "所有技能伤害 ×%.2f → ×%.2f" % [current, next],
		"mult": UPGRADE_ALL_DAMAGE_MULT,
	}


## 冷却卡：所有技能冷却 ×0.95（乘算叠加，开始冷却时统一结算）。
func _make_cooldown_option() -> Dictionary:
	var manager := _resolve_skill_manager()
	var current := 1.0
	if manager != null and manager.has_method(&"get_cooldown_multiplier"):
		current = float(manager.get_cooldown_multiplier())
	var next := current * UPGRADE_COOLDOWN_MULT
	return {
		"id": UPGRADE_COOLDOWN,
		"title": "冷却 −5%",
		"desc": "所有技能冷却 ×%.2f → ×%.2f" % [current, next],
		"mult": UPGRADE_COOLDOWN_MULT,
	}


## 应用一张升级卡的效果，返回是否真的生效。
func apply_upgrade(option: Dictionary) -> bool:
	var id: StringName = option.get("id", &"")
	var kind: StringName = option.get("kind", &"")
	var skill_id: StringName = option.get("skill_id", &"")
	# P20：双人模式选卡效果应用到当前选卡者。
	var player := _get_chooser_player() if coop_mode else _resolve_player()
	var manager := _get_chooser_skill_manager() if coop_mode else _resolve_skill_manager()
	var ok := false

	if kind == UPGRADE_SKILL_UPGRADE:
		ok = manager != null and manager.has_method(&"upgrade_skill") and bool(manager.upgrade_skill(skill_id))
	elif kind == UPGRADE_NEW_SKILL:
		ok = manager != null and manager.has_method(&"add_skill") and bool(manager.add_skill(skill_id))
	elif id == UPGRADE_FIREBALL:
		# 兼容旧卡池：只有 id 的火球升级卡
		ok = manager != null and manager.has_method(&"upgrade_fireball") and bool(manager.upgrade_fireball())
	elif id == UPGRADE_MOVE_SPEED:
		ok = player != null and player.has_method(&"multiply_move_speed")
		if ok:
			player.multiply_move_speed(float(option.get("mult", UPGRADE_MOVE_SPEED_MULT)))
	elif id == UPGRADE_MAX_HP:
		ok = player != null and player.has_method(&"add_max_hp")
		if ok:
			var bonus := float(option.get("bonus", UPGRADE_MAX_HP_BONUS))
			player.add_max_hp(bonus, bonus)
	elif id == UPGRADE_PICKUP_RADIUS:
		ok = player != null and player.has_method(&"multiply_pickup_radius")
		if ok:
			player.multiply_pickup_radius(float(option.get("mult", UPGRADE_PICKUP_RADIUS_MULT)))
	elif id == UPGRADE_ALL_DAMAGE:
		ok = manager != null and manager.has_method(&"multiply_damage_multiplier")
		if ok:
			manager.multiply_damage_multiplier(float(option.get("mult", UPGRADE_ALL_DAMAGE_MULT)))
	elif id == UPGRADE_COOLDOWN:
		ok = manager != null and manager.has_method(&"multiply_cooldown_multiplier")
		if ok:
			manager.multiply_cooldown_multiplier(float(option.get("mult", UPGRADE_COOLDOWN_MULT)))

	if not ok:
		push_warning("[Game] 升级卡「%s」没有生效（id=%s）" % [String(option.get("title", "?")), String(id)])
		return false

	print("[Game] 选了升级卡：%s（%s）"
		% [String(option.get("title", "")), String(option.get("desc", "")).replace("\n", "，")])
	return true


## 玩家节点（带缓存，场景重载后自动重新找）。
func _resolve_player() -> Node:
	if _player != null and is_instance_valid(_player):
		return _player
	_player = get_tree().get_first_node_in_group(&"player")
	return _player


## P20：返回当前升级选卡者对应的玩家节点（单人模式返回 1P）。
func _get_chooser_player() -> Node:
	if not coop_mode or _upgrade_chooser == 0:
		return _resolve_player()
	if _player2 != null and is_instance_valid(_player2):
		return _player2
	return _resolve_player()


## P20：返回当前升级选卡者对应的 SkillManager。
func _get_chooser_skill_manager() -> Node:
	var p := _get_chooser_player()
	if p == null:
		return null
	return p.get_node_or_null(^"SkillManager")


## 玩家的 SkillManager（火球等级的持有者）。单人模式返回 1P，双人升级场景用 _get_chooser_skill_manager。
func _resolve_skill_manager() -> Node:
	var player := _resolve_player()
	if player == null:
		return null
	return player.get_node_or_null(^"SkillManager")


## P20 双人模式：在 1P 右侧生成 2P。
func _spawn_player2() -> void:
	var world := get_node_or_null(^"World") as Node2D
	if world == null:
		push_error("[Game] 双人模式找不到 World 节点")
		return

	var scene := load("res://player.tscn") as PackedScene
	if scene == null:
		return

	var p2: Node2D = scene.instantiate()
	p2.name = "Player2"
	p2.position = Vector2(60.0, 0.0)  # 1P 右侧 60px
	p2.add_to_group(&"player")
	world.add_child(p2)
	_player2 = p2

	# 设置 2P 索引与外观
	if p2.has_method(&"set_player_index"):
		p2.set_player_index(2)

	# 2P 的信号连接
	if p2.has_signal(&"died"):
		p2.died.connect(_on_player_died)

	# P19：2P 也享受永久强化
	var sword_lv := int(SaveManager.load_upgrade_level("sword_qi", save_path))
	if sword_lv > 0 and p2.has_method(&"apply_permanent_attack_mult"):
		p2.apply_permanent_attack_mult(1.0 + float(sword_lv) * Upgrades.config(Upgrades.ID_SWORD_QI)["effect_per_level"])
	var physique_lv := int(SaveManager.load_upgrade_level("physique", save_path))
	if physique_lv > 0 and p2.has_method(&"apply_permanent_max_hp"):
		p2.apply_permanent_max_hp(float(physique_lv) * 10.0)
	var gale_lv := int(SaveManager.load_upgrade_level("gale", save_path))
	if gale_lv > 0 and p2.has_method(&"apply_permanent_move_speed"):
		p2.apply_permanent_move_speed(1.0 + float(gale_lv) * Upgrades.config(Upgrades.ID_GALE)["effect_per_level"])
	var wisdom_lv := int(SaveManager.load_upgrade_level("wisdom", save_path))
	if wisdom_lv > 0 and p2.has_method(&"apply_permanent_exp_mult"):
		p2.apply_permanent_exp_mult(1.0 + float(wisdom_lv) * Upgrades.config(Upgrades.ID_WISDOM)["effect_per_level"])

	print("[Game] 双人模式：2P 已生成于 (60, 0)")


# ---------------------------------------------------------------- 静态快捷读取

## 已进行秒数（Game 不存在时返回 0，保证任何场景下都不会崩）。
static func get_elapsed() -> float:
	return instance.elapsed if instance != null else 0.0


## 当前击杀数。
static func get_kills() -> int:
	return instance.kills if instance != null else 0


## 本局是否已结束。
static func is_game_over() -> bool:
	return instance.is_over if instance != null else false


## P20 当前是否为双人模式。
static func is_coop() -> bool:
	return coop_mode


## 当前结束界面是否为胜利结算。
static func is_victory_screen() -> bool:
	return instance.is_victory if instance != null else false


## 当前是否处于无尽模式。
static func is_endless_mode() -> bool:
	return instance.is_endless if instance != null else false


## 是否正在等玩家选升级卡（此时 get_tree().paused == true）。
static func is_upgrade_open() -> bool:
	return instance.is_choosing_upgrade if instance != null else false


## 还有几次升级待选（连升两级时 > 1）。
static func get_pending_upgrades() -> int:
	return instance._pending_upgrades if instance != null else 0


## 记一次击杀（供敌人死亡时调用）。
static func register_kill() -> void:
	if instance != null:
		instance.add_kill()


## 当前等级（Game 不存在时返回 1）。
static func get_level() -> int:
	return instance.level if instance != null else 1


## 当前等级内已积累的经验。
static func get_exp() -> int:
	return instance.exp if instance != null else 0


## 当前等级升下一级所需经验。
static func get_exp_required() -> int:
	return instance.get_required_exp() if instance != null else exp_required_for(1)


## 拾取经验宝石（宝石池在拾取时调用）。
static func register_gem_pickup(amount: int = 1) -> void:
	if instance != null:
		instance.add_exp(amount)


## 把秒数格式化成「分:秒」，例如 83.4 → "01:23"。
static func format_time(seconds: float) -> String:
	var total := int(maxf(seconds, 0.0))
	return "%02d:%02d" % [total / 60, total % 60]
