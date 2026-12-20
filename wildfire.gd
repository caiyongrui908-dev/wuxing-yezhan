extends Node2D
## P11「燎原火海」地面区域（木 + 火融合，由 SkillManager 复用一个实例）。
##
## - 在敌群最密集处生成，持续 config.duration 秒
## - 每 config.tick_interval 秒对半径内所有存活敌人造成 tick_damage
## - 所有数值来自 data/skills.gd，本脚本不写死任何技能数值
## - 结束时 despawn() 隐藏自己，等下一次复用（运行期不 queue_free）

## 区域结束、可以再次施放时发出。
signal finished(fire_sea: Node2D)

## 是否正在生效。
var is_active: bool = false

var _radius: float = 0.0
var _tick_damage: float = 0.0
var _tick_interval: float = 0.5
var _duration: float = 3.0
## P17 本片火海携带的两个五行属性（木 + 火）。
var _elements: Array = []

## 剩余存在时间 / 距离下一跳还剩多少秒。
var _life_left: float = 0.0
var _tick_left: float = 0.0
## 动画相位 / 已结算的跳数（自检用）。
var _phase: float = 0.0
var _ticks_applied: int = 0


func _ready() -> void:
	z_index = -2
	despawn()


## 激活：center 为最密怪群中心的世界坐标；elements 为本片火海的五行属性（木 + 火）。
func activate(center: Vector2, config: Dictionary, elements: Array = []) -> void:
	global_position = center
	_radius = maxf(float(config.get("radius", 110.0)), 1.0)
	_tick_damage = maxf(float(config.get("tick_damage", 0.0)), 0.0)
	_tick_interval = maxf(float(config.get("tick_interval", 0.5)), 0.05)
	_duration = maxf(float(config.get("duration", 3.0)), _tick_interval)
	_elements = elements.duplicate()

	_life_left = _duration
	# 与毒藤一致：0 / 0.5 / ... 先落第一跳，避免火海铺下后要等半秒才出伤害。
	_tick_left = 0.0
	_phase = 0.0
	_ticks_applied = 0
	is_active = true
	visible = true
	set_physics_process(true)
	queue_redraw()


## 复位：清掉上一片火海的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_radius = 0.0
	_tick_damage = 0.0
	_tick_interval = 0.5
	_duration = 3.0
	_elements.clear()
	_life_left = 0.0
	_tick_left = 0.0
	_phase = 0.0
	_ticks_applied = 0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	_life_left -= delta
	_phase += delta

	# 先判断结束再结算跳伤：duration=3 / interval=0.5 → 0 ~ 2.5 共 6 跳，
	# 不会在 3.0s 结束时多补一跳。
	if _life_left <= 0.0:
		despawn()
		finished.emit(self)
		return

	_tick_left -= delta
	if _tick_left <= 0.0:
		_apply_tick()
		_tick_left += _tick_interval

	queue_redraw()


## 一跳：半径内所有存活敌人掉血。
func _apply_tick() -> void:
	_ticks_applied += 1
	var radius_sq := _radius * _radius
	var origin := global_position

	# 先复制再遍历：take_damage 可能击杀敌人并触发对象池换位删除。
	var targets: Array = get_tree().get_nodes_in_group(&"enemy").duplicate()
	for enemy in targets:
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node == null:
			continue
		if origin.distance_squared_to(node.global_position) > radius_sq:
			continue
		enemy.take_damage(_tick_damage, _elements)


## 当前火海半径（自检 / 调试用）。
func get_radius() -> float:
	return _radius


## 已结算的跳数（自检 / 调试用）。
func get_tick_count() -> int:
	return _ticks_applied


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var pulse := 0.5 + 0.5 * sin(_phase * 8.0)
	var r := maxf(_radius, 1.0)

	# 焦黑地面 + 内外两层火光
	draw_circle(Vector2.ZERO, r, Color(0.28, 0.06, 0.02, 0.24))
	draw_circle(Vector2.ZERO, r * 0.82, Color(0.92, 0.25, 0.04, 0.12 + 0.05 * pulse))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 72, Color(1.0, 0.45, 0.10, 0.70 + 0.20 * pulse), 3.0, true)
	draw_arc(Vector2.ZERO, r * 0.72, 0.0, TAU, 56, Color(1.0, 0.72, 0.18, 0.30), 2.0, true)

	# 12 簇跳动火舌
	for i in 12:
		var angle := TAU * float(i) / 12.0 + _phase * 0.55
		var distance := r * (0.26 + 0.58 * fmod(float(i) * 0.37, 1.0))
		var base := Vector2.from_angle(angle) * distance
		var flame_h := 14.0 + 12.0 * (0.5 + 0.5 * sin(_phase * 6.0 + float(i) * 1.7))
		var half_w := 7.0 + 3.0 * pulse
		var tip := base + Vector2(0.0, -flame_h)
		draw_colored_polygon(
			PackedVector2Array([
				tip,
				base + Vector2(-half_w, 3.0),
				base + Vector2(0.0, 7.0),
				base + Vector2(half_w, 3.0),
			]),
			Color(1.0, 0.42 + 0.16 * pulse, 0.08, 0.62)
		)
		draw_circle(base + Vector2(0.0, -flame_h * 0.35), half_w * 0.52, Color(1.0, 0.86, 0.32, 0.55))
