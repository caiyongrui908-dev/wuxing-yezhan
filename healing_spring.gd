extends Node2D
## P11「回春活水」脚下回复圈（水 + 木融合，由 SkillManager 复用一个实例）。
##
## - 施放瞬间立刻回复 heal_amount 点生命（由 SkillManager 调用 activate 时结算）
## - 在施放位置留下半径 radius 的回复圈，持续 duration 秒
## - 每 tick_interval 秒检查一次玩家：站在圈内则回复 heal_per_sec
## - 所有数值来自 data/skills.gd，本脚本不写死任何技能数值

## 回复圈结束、可以再次施放时发出。
signal finished(spring: Node2D)

## 是否正在生效。
var is_active: bool = false

var _radius: float = 90.0
var _duration: float = 4.0
var _tick_interval: float = 1.0
var _heal_per_sec: float = 2.0
var _heal_amount: float = 6.0

var _life_left: float = 0.0
var _tick_left: float = 0.0
var _phase: float = 0.0
var _player: Node2D = null
## 本次回复圈累计实际回复量（自检 / 调试用）。
var _heal_applied: float = 0.0
var _tick_count: int = 0


func _ready() -> void:
	z_index = -2
	despawn()


## 激活：center 为施放时玩家脚下的世界坐标；player_node 用于圈内回血判定。
func activate(center: Vector2, config: Dictionary, player_node: Node2D = null) -> void:
	global_position = center
	_radius = maxf(float(config.get("radius", 90.0)), 1.0)
	_duration = maxf(float(config.get("duration", 4.0)), 0.1)
	_tick_interval = maxf(float(config.get("tick_interval", 1.0)), 0.05)
	_heal_per_sec = maxf(float(config.get("heal_per_sec", 0.0)), 0.0)
	_heal_amount = maxf(float(config.get("heal_amount", 0.0)), 0.0)
	_player = player_node

	_life_left = _duration
	_tick_left = _tick_interval
	_phase = 0.0
	_heal_applied = 0.0
	_tick_count = 0
	is_active = true
	visible = true
	set_physics_process(true)
	queue_redraw()

	# 施放瞬间的 6 点回复。
	_heal_player(_heal_amount)


## 复位：清掉上一圈的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_radius = 90.0
	_duration = 4.0
	_tick_interval = 1.0
	_heal_per_sec = 0.0
	_heal_amount = 0.0
	_life_left = 0.0
	_tick_left = 0.0
	_phase = 0.0
	_player = null
	_heal_applied = 0.0
	_tick_count = 0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	_life_left -= delta
	_phase += delta

	_tick_left -= delta
	if _tick_left <= 0.0:
		_apply_heal_tick()
		_tick_left += _tick_interval

	queue_redraw()

	if _life_left <= 0.0:
		despawn()
		finished.emit(self)


## 每 tick_interval 秒结算一次：玩家还在圈内才回血。
func _apply_heal_tick() -> void:
	_tick_count += 1
	# P20 双人模式：回圈内所有玩家。
	if Game.is_coop():
		_heal_all_players_in_range()
		return

	_resolve_player()
	if _player == null or not is_instance_valid(_player):
		return
	if ("is_dead" in _player) and bool(_player.is_dead):
		return
	# 把玩家自身半径算进去：贴着圈边也算站圈内。
	var reach := _radius + 18.0
	if global_position.distance_squared_to(_player.global_position) > reach * reach:
		return
	_heal_player(_heal_per_sec)


## P20：遍历所有玩家，圈内的每人回复 _heal_per_sec。
func _heal_all_players_in_range() -> void:
	var players := get_tree().get_nodes_in_group(&"player")
	var reach := _radius + 18.0
	for p in players:
		if not is_instance_valid(p):
			continue
		if bool(p.get("is_dead")) or bool(p.get("is_down")):
			continue
		if global_position.distance_squared_to(p.global_position) > reach * reach:
			continue
		if p.has_method(&"heal"):
			var healed := float(p.call(&"heal", _heal_per_sec))
			_heal_applied += maxf(healed, 0.0)


func _heal_player(amount: float) -> void:
	if amount <= 0.0:
		return
	_resolve_player()
	if _player == null or not is_instance_valid(_player):
		return
	if not _player.has_method(&"heal"):
		return
	var healed := float(_player.call(&"heal", amount))
	_heal_applied += maxf(healed, 0.0)


func _resolve_player() -> void:
	if _player != null and is_instance_valid(_player):
		return
	_player = get_tree().get_first_node_in_group(&"player") as Node2D


## 本次回复圈累计实际回复量（自检 / 调试用）。
func get_heal_applied() -> float:
	return _heal_applied


## 已结算的圈内跳数（自检 / 调试用）。
func get_tick_count() -> int:
	return _tick_count


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var pulse := 0.5 + 0.5 * sin(_phase * 5.0)
	var r := maxf(_radius, 1.0)

	draw_circle(Vector2.ZERO, r, Color(0.08, 0.48, 0.55, 0.10 + 0.04 * pulse))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 72, Color(0.34, 0.94, 0.72, 0.62 + 0.18 * pulse), 2.5, true)
	draw_arc(Vector2.ZERO, r * 0.72, 0.0, TAU, 56, Color(0.30, 0.82, 1.0, 0.32), 1.5, true)

	# 8 股旋转水纹 + 上升气泡
	for i in 8:
		var angle := TAU * float(i) / 8.0 + _phase * 0.8
		var dir := Vector2.from_angle(angle)
		var start := dir * (r * 0.24)
		var end := dir * (r * 0.92)
		draw_line(start, end, Color(0.42, 0.96, 0.82, 0.34), 2.0, true)
		var bubble_t := fmod(_phase * 0.45 + float(i) * 0.23, 1.0)
		var bubble_pos := dir * lerpf(r * 0.32, r * 0.88, bubble_t)
		draw_circle(bubble_pos, 3.0 + 1.5 * pulse, Color(0.64, 1.0, 0.88, 0.58))

	# 中心生命光核
	draw_circle(Vector2.ZERO, r * 0.20, Color(0.42, 1.0, 0.72, 0.16 + 0.06 * pulse))
	draw_circle(Vector2.ZERO, r * 0.10, Color(0.78, 1.0, 0.90, 0.35))
