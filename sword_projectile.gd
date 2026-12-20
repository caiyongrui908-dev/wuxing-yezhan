extends Node2D
## 「飞剑」投射物（对象池复用，由 SkillManager 预生成）。
##
## - 直线飞行，命中敌人后继续穿透（每个敌人每把剑只结算一次）
## - 穿透次数 / 速度 / 射程 / 判定半径全部来自 data/skills.gd
## - 飞满射程或穿透次数用完 → 隐藏回池，运行期不 queue_free

## 回池时发出（SkillManager 监听后回收）。
signal finished(sword: Node2D)

const Skills = preload("res://data/skills.gd")

## 是否处于激活状态。
var is_active: bool = false

var _direction: Vector2 = Vector2.RIGHT
var _speed: float = 0.0
var _max_range: float = 0.0
var _travelled: float = 0.0
var _damage: float = 0.0
## P11 寒锋剑雨：命中后附加的冰冻时长（秒）；普通飞剑为 0。
var _freeze_duration: float = 0.0

## 本把飞剑携带的五行属性（普通飞剑 = 金；寒锋剑雨 = 金 + 水）。
var _elements: Array = []
## 还能命中多少个敌人（1 + pierce）。
var _hits_left: int = 0
## 本把飞剑已经命中过的敌人 instance id。
var _hit_ids: Dictionary = {}

## 尾迹点（本地坐标，只用于绘制）。
var _trail: Array[Vector2] = []


func _ready() -> void:
	despawn()


## 从池里取出并发射。pierce 为额外穿透数量；freeze_duration > 0 时命中附加冰冻；
## elements 为本把剑携带的五行属性（伤害修正由 Enemy.take_damage 结算）。
func launch(
	spawn_position: Vector2,
	direction: Vector2,
	damage: float,
	speed: float,
	max_range: float,
	pierce: int,
	freeze_duration: float = 0.0,
	elements: Array = []
) -> void:
	global_position = spawn_position
	_direction = direction.normalized()
	if _direction.is_zero_approx():
		_direction = Vector2.RIGHT

	_speed = maxf(speed, 1.0)
	_max_range = maxf(max_range, 1.0)
	_travelled = 0.0
	_damage = maxf(damage, 0.0)
	_elements = elements.duplicate()
	_hits_left = 1 + maxi(pierce, 0)
	_freeze_duration = maxf(freeze_duration, 0.0)
	_hit_ids.clear()
	_trail.clear()

	rotation = _direction.angle()
	is_active = true
	visible = true
	set_physics_process(true)
	queue_redraw()


## 回池：清掉上一把剑的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_direction = Vector2.RIGHT
	_speed = 0.0
	_max_range = 0.0
	_travelled = 0.0
	_damage = 0.0
	_elements.clear()
	_hits_left = 0
	_freeze_duration = 0.0
	_hit_ids.clear()
	_trail.clear()
	rotation = 0.0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	var step := _speed * delta
	var remaining := _max_range - _travelled
	if step >= remaining:
		step = maxf(remaining, 0.0)

	global_position += _direction * step
	_travelled += step

	# 尾迹：记录剑尖后方两个点，最多 6 个，纯表现。
	_trail.push_front(Vector2(-18.0, 0.0))
	if _trail.size() > 6:
		_trail.pop_back()

	_apply_hits()
	if not is_active:
		return

	if _travelled >= _max_range - 0.01:
		_finish()


## 命中判定：半径内每个存活敌人只结算一次；穿透次数用完后立即结束。
func _apply_hits() -> void:
	var origin := global_position

	var targets: Array = get_tree().get_nodes_in_group(&"enemy").duplicate()
	for enemy in targets:
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node == null:
			continue

		var id: int = enemy.get_instance_id()
		if _hit_ids.has(id):
			continue

		# 命中距离跟随敌人体型（普通 1 / 疾行 0.7 / 精英 2.2）。
		var enemy_radius := Enemy.RADIUS
		if enemy.has_method(&"get_radius"):
			enemy_radius = float(enemy.get_radius())
		var hit_distance := Skills.METAL_SWORD_HIT_RADIUS + enemy_radius
		if origin.distance_squared_to(node.global_position) > hit_distance * hit_distance:
			continue

		_hit_ids[id] = true
		enemy.take_damage(_damage, _elements)
		if _freeze_duration > 0.0 and enemy.has_method(&"apply_freeze"):
			enemy.apply_freeze(_freeze_duration)
		_hits_left -= 1
		if _hits_left <= 0:
			_finish()
			return

	queue_redraw()


func _finish() -> void:
	if not is_active:
		return
	despawn()
	finished.emit(self)


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	# 金色飞行尾迹
	if _trail.size() >= 2:
		draw_polyline(PackedVector2Array(_trail), Color(1.0, 0.78, 0.22, 0.20), 5.0, true)

	# 剑身沿 +X 方向，rotation 已经指向飞行方向。
	var blade := PackedVector2Array([
		Vector2(19.0, 0.0),
		Vector2(5.0, -3.8),
		Vector2(-10.0, -2.6),
		Vector2(-12.0, 0.0),
		Vector2(-10.0, 2.6),
		Vector2(5.0, 3.8),
	])
	draw_colored_polygon(blade, Color(1.0, 0.86, 0.36, 1.0))
	draw_polyline(blade, Color(1.0, 0.98, 0.72, 0.95), 1.4, true)

	# 剑格 + 剑柄
	draw_line(Vector2(-8.0, -6.0), Vector2(-8.0, 6.0), Color(0.95, 0.70, 0.20, 1.0), 2.6, true)
	draw_line(Vector2(-13.0, 0.0), Vector2(-8.0, 0.0), Color(0.58, 0.34, 0.10, 1.0), 3.0, true)

	# 剑尖高光 + 外发光
	draw_circle(Vector2(17.0, 0.0), 3.4, Color(1.0, 0.96, 0.65, 0.85))
	draw_circle(Vector2.ZERO, 15.0, Color(1.0, 0.78, 0.20, 0.10))
