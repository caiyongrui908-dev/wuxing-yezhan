extends Node2D
## 「缠绕毒藤」地面区域（由 SkillManager 复用一个实例，不运行期 instantiate）。
##
## - 在敌群最密集处生成，持续 config.duration 秒
## - 每 config.tick_interval 秒对半径内所有存活敌人造成 tick_damage 并施加减速
## - 持有木技能时的被动回血由 SkillManager 统一处理（不在毒藤范围内也会回血）
## - 所有数值都来自 data/skills.gd，本脚本不写死任何技能数值
##
## 结束时不 queue_free，只 despawn() 隐藏自己，等下一次施放复用。

## 区域结束、可以再次施放时发出（SkillManager 主要靠 is_active 判断）。
signal finished(vines: Node2D)

## 是否正在生效。
var is_active: bool = false

## 本片毒藤的数值（从 data/skills.gd 拷出来的副本）。
var _config: Dictionary = {}
var _radius: float = 0.0
var _tick_damage: float = 0.0
var _tick_interval: float = 0.5
var _duration: float = 3.0
var _slow: float = 0.0
## P17 本片毒藤携带的五行属性（木）。
var _elements: Array = []

## 剩余存在时间 / 距离下一跳还剩多少秒。
var _life_left: float = 0.0
var _tick_left: float = 0.0
## 动画相位（让藤蔓轻微摆动）。
var _phase: float = 0.0


func _ready() -> void:
	z_index = -2
	despawn()


## 从池 / 复用实例里激活。
## 第三个参数保留给旧调用点；持有时回血已移到 SkillManager 的被动逻辑，这里不再使用。
## 第四个参数为本片毒藤的五行属性（伤害修正由 Enemy.take_damage 结算）。
func activate(
	center: Vector2,
	config: Dictionary,
	_player_node: Node2D = null,
	elements: Array = []
) -> void:
	global_position = center
	_config = config.duplicate(true)
	_radius = maxf(float(_config.get("radius", 0.0)), 1.0)
	_tick_damage = maxf(float(_config.get("tick_damage", 0.0)), 0.0)
	_tick_interval = maxf(float(_config.get("tick_interval", 0.5)), 0.05)
	_duration = maxf(float(_config.get("duration", 3.0)), _tick_interval)
	_slow = clampf(float(_config.get("slow", 0.0)), 0.0, 0.95)
	_elements = elements.duplicate()

	_life_left = _duration
	_tick_left = 0.0
	_phase = 0.0
	is_active = true
	visible = true
	set_physics_process(true)
	queue_redraw()


## 结束 / 复位：清掉上一片毒藤的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_config = {}
	_radius = 0.0
	_tick_damage = 0.0
	_slow = 0.0
	_elements.clear()
	_life_left = 0.0
	_tick_left = 0.0
	_phase = 0.0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	_life_left -= delta
	_phase += delta

	# 先判断结束再结算跳伤：duration=3s / interval=0.5s → 0/0.5/1/1.5/2/2.5 共 6 跳，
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


## 一跳：范围内敌人掉血 + 减速。
func _apply_tick() -> void:
	var radius_sq := _radius * _radius
	var origin := global_position

	# 先复制再遍历：take_damage 可能击杀敌人并触发对象池换位删除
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
		# 减速比跳间隔稍长一点，保证敌人在区域内持续被减速
		if enemy.has_method(&"apply_slow"):
			enemy.apply_slow(_slow, _tick_interval + 0.15)


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var pulse := 0.5 + 0.5 * sin(_phase * 5.0)
	var outer := Color(0.18, 0.62, 0.22, 0.16 + 0.05 * pulse)
	var ring := Color(0.30, 0.88, 0.34, 0.55 + 0.20 * pulse)
	var vine := Color(0.16, 0.50, 0.18, 0.85)
	var thorn := Color(0.55, 0.90, 0.38, 0.95)

	draw_circle(Vector2.ZERO, _radius, outer)
	draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 64, ring, 2.5, true)
	draw_arc(Vector2.ZERO, _radius * 0.72, 0.0, TAU, 48, Color(0.22, 0.70, 0.26, 0.28), 1.5, true)

	# 8 条从中心蜿蜒向外生长的藤蔓
	for i in 8:
		var angle := TAU * float(i) / 8.0 + 0.35
		var dir := Vector2.from_angle(angle)
		var side := dir.orthogonal()
		var points := PackedVector2Array()
		for step in 9:
			var t := float(step) / 8.0
			var wobble := sin(t * PI * 3.0 + _phase * 3.0 + float(i)) * 5.0 * (1.0 - t)
			points.append(dir * (_radius * 0.10 + t * _radius * 0.88) + side * wobble)
		draw_polyline(points, vine, 2.0, true)

		var tip: Vector2 = points[points.size() - 1]
		draw_circle(tip, 3.2, thorn)
		draw_circle(tip + side * 4.0, 1.6, Color(0.70, 1.0, 0.45, 0.75))

	# 中心毒雾核心
	draw_circle(Vector2.ZERO, _radius * 0.18, Color(0.35, 0.95, 0.30, 0.16 + 0.08 * pulse))
	draw_circle(Vector2.ZERO, _radius * 0.10, Color(0.60, 1.0, 0.42, 0.22))
