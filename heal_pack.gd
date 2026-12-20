extends Node2D
## 精英魇将掉落的回血包：绿色十字。
##
## - 落地后原地等待，玩家走到 PICKUP_RADIUS 内自动拾取，回复 20 HP
## - 30 秒内没人捡就消失（由 heal_pack_pool 回收，不 queue_free）
## - 所有状态都在 spawn() 里重置，保证对象池复用时不带上一包的残留

## 被玩家拾取（或超时消失）时发出，交给回血包池回收。
signal collected(pack)
signal expired(pack)

## 拾取一次回复的生命值。
const HEAL_AMOUNT: float = 20.0
## 无人拾取时的存在时间（秒）。
const LIFETIME: float = 30.0
## 拾取判定距离（像素）。
const PICKUP_RADIUS: float = 26.0

## 绿色十字配色。
const GLOW_COLOR: Color = Color(0.20, 1.0, 0.42, 0.12)
const OUTLINE_COLOR: Color = Color(0.05, 0.30, 0.12, 0.95)
const CROSS_COLOR: Color = Color(0.30, 0.95, 0.42, 1.0)
const CROSS_HIGHLIGHT: Color = Color(0.72, 1.0, 0.76, 1.0)

## 是否处于激活状态（池里未使用时为 false）。
var is_active: bool = false
## 最近一次实际回复量（自检 / 调试用）。
var last_healed: float = 0.0

var _target: Node2D = null
## 剩余存在时间（秒）。
var _life_left: float = LIFETIME
## 动画相位（呼吸光效）。
var _phase: float = 0.0


func _ready() -> void:
	add_to_group(&"heal_pack")
	set_process(false)
	visible = false


## 从池里取出并放到指定位置。
func spawn(pack_position: Vector2, target: Node2D) -> void:
	global_position = pack_position
	_target = target
	_life_left = LIFETIME
	_phase = 0.0
	last_healed = 0.0
	is_active = true
	visible = true
	set_process(true)
	queue_redraw()


## 回收到池里（不 queue_free）。
func despawn() -> void:
	is_active = false
	_target = null
	_life_left = LIFETIME
	_phase = 0.0
	last_healed = 0.0
	visible = false
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_active:
		return

	_life_left = maxf(_life_left - delta, 0.0)
	_phase += delta
	queue_redraw()

	if _life_left <= 0.0:
		_expire()
		return

	var target := _resolve_target()
	if target == null:
		return
	if global_position.distance_squared_to(target.global_position) > PICKUP_RADIUS * PICKUP_RADIUS:
		return

	_collect(target)


## 玩家拾取：回复生命后通知对象池回收。即使满血也会消耗掉回血包。
func _collect(target: Node2D) -> void:
	if not is_active:
		return

	last_healed = 0.0
	if target.has_method(&"heal"):
		last_healed = float(target.heal(HEAL_AMOUNT))

	# 先停用再发信号：即使没有对象池监听，也不会同一帧反复触发。
	is_active = false
	visible = false
	set_process(false)
	collected.emit(self)


## 30 秒未拾取：通知对象池回收。
func _expire() -> void:
	if not is_active:
		return

	is_active = false
	visible = false
	set_process(false)
	expired.emit(self)


func _resolve_target() -> Node2D:
	if is_instance_valid(_target):
		return _target

	# P20 双人模式：飞向最近的玩家。
	if Game.is_coop():
		var players := get_tree().get_nodes_in_group(&"player")
		var best: Node2D = null
		var best_dist := INF
		for p in players:
			if not is_instance_valid(p):
				continue
			if bool(p.get("is_down")) or bool(p.get("is_dead")):
				continue
			var d2 := global_position.distance_squared_to(p.global_position)
			if d2 < best_dist:
				best_dist = d2
				best = p as Node2D
		_target = best
		return _target

	_target = get_tree().get_first_node_in_group(&"player") as Node2D
	return _target


# ------------------------------------------------------------------------ 查询

func get_heal_amount() -> float:
	return HEAL_AMOUNT


func get_lifetime_left() -> float:
	return _life_left


func get_pickup_radius() -> float:
	return PICKUP_RADIUS


func get_last_healed() -> float:
	return last_healed


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var pulse := 0.5 + 0.5 * sin(_phase * 4.0)
	var life_ratio := clampf(_life_left / LIFETIME, 0.0, 1.0)

	# 地面光晕 + 呼吸光圈
	draw_circle(Vector2.ZERO, 19.0, Color(0.02, 0.12, 0.04, 0.35))
	draw_circle(Vector2.ZERO, 15.0 + pulse * 2.0, Color(GLOW_COLOR.r, GLOW_COLOR.g, GLOW_COLOR.b, 0.10 + pulse * 0.08))

	# 绿色十字：深色描边 + 明亮主体 + 左上高光
	draw_rect(Rect2(-12.0, -5.0, 24.0, 10.0), OUTLINE_COLOR)
	draw_rect(Rect2(-5.0, -12.0, 10.0, 24.0), OUTLINE_COLOR)
	draw_rect(Rect2(-10.0, -3.5, 20.0, 7.0), CROSS_COLOR)
	draw_rect(Rect2(-3.5, -10.0, 7.0, 20.0), CROSS_COLOR)
	draw_rect(Rect2(-8.0, -2.0, 12.0, 2.5), CROSS_HIGHLIGHT)
	draw_rect(Rect2(-2.0, -8.0, 2.5, 12.0), CROSS_HIGHLIGHT)

	# 剩余时间环：30 秒内逐渐缩短，最后 5 秒变暗提醒。
	var ring_color := Color(0.45, 1.0, 0.55, 0.55)
	if _life_left <= 5.0:
		ring_color = Color(1.0, 0.42, 0.25, 0.85)
	if life_ratio > 0.0:
		draw_arc(
			Vector2.ZERO,
			18.0,
			-PI * 0.5,
			-PI * 0.5 + TAU * life_ratio,
			32,
			ring_color,
			2.0,
			true
		)
