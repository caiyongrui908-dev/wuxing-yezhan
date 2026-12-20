extends Node2D
## 「寒冰环」扩散特效（由 SkillManager 复用一个实例，不运行期 instantiate）。
##
## - 以施放瞬间的玩家位置为中心，从 0 扩散到 config.radius
## - 冰环扫过的每个敌人只结算一次：造成 damage 并施加减速
## - 扩散结束后再淡出 0.18 秒回池
## - 所有数值都来自 data/skills.gd，本脚本不写死任何技能数值

## 冰环完全结束、可以再次施放时发出。
signal finished(ring: Node2D)

## P10：施放时额外播放一圈快速扩散的描边圆（纯表现）。
const ImpactRingPoolScript = preload("res://impact_ring_pool.gd")

## 是否正在生效。
var is_active: bool = false

var _max_radius: float = 0.0
var _damage: float = 0.0
var _slow: float = 0.0
var _slow_duration: float = 0.0
var _expand_duration: float = 0.35
## P17 本次冰环携带的五行属性（水）。
var _elements: Array = []

## 当前半径 / 扩散已进行时间。
var _radius: float = 0.0
var _elapsed: float = 0.0
## 扩散完成后的淡出剩余时间。
var _fade_left: float = 0.0
var _expanding: bool = true

## 本次冰环已经命中过的敌人 instance id（每次敌人只吃一次伤害）。
var _hit_ids: Dictionary = {}


func _ready() -> void:
	z_index = -2
	despawn()


## 激活：center 为施放时玩家所在的世界坐标；elements 为本次冰环的五行属性。
func activate(center: Vector2, config: Dictionary, elements: Array = []) -> void:
	global_position = center
	_max_radius = maxf(float(config.get("radius", 0.0)), 1.0)
	_damage = maxf(float(config.get("damage", 0.0)), 0.0)
	_slow = clampf(float(config.get("slow", 0.0)), 0.0, 0.95)
	_slow_duration = maxf(float(config.get("slow_duration", 0.0)), 0.0)
	_expand_duration = maxf(float(config.get("expand_duration", 0.35)), 0.01)
	_elements = elements.duplicate()

	_radius = 0.0
	_elapsed = 0.0
	_fade_left = 0.0
	_expanding = true
	_hit_ids.clear()
	is_active = true
	visible = true
	set_physics_process(true)
	# P10：在冰环扩散之上叠一圈更快的青色描边冲击波。
	ImpactRingPoolScript.spawn_at(
		center, Color(0.58, 0.92, 1.0, 1.0), _max_radius * 1.05, 0.20, 3.0
	)
	queue_redraw()


## 复位：清掉上一发冰环的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_max_radius = 0.0
	_damage = 0.0
	_slow = 0.0
	_slow_duration = 0.0
	_elements.clear()
	_radius = 0.0
	_elapsed = 0.0
	_fade_left = 0.0
	_expanding = true
	_hit_ids.clear()
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	if _expanding:
		_elapsed += delta
		var t := clampf(_elapsed / _expand_duration, 0.0, 1.0)
		_radius = _max_radius * t
		_apply_hits()

		if t >= 1.0:
			# 最后再扫一次满半径，确保边缘敌人不会因为帧步长被漏掉
			_radius = _max_radius
			_apply_hits()
			_expanding = false
			_fade_left = 0.18
	else:
		_fade_left = maxf(_fade_left - delta, 0.0)
		if _fade_left <= 0.0:
			despawn()
			finished.emit(self)
			return

	queue_redraw()


## 冰环扫到的敌人：每个 instance id 只结算一次。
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
		var hit_radius := _radius + enemy_radius
		if origin.distance_squared_to(node.global_position) > hit_radius * hit_radius:
			continue

		_hit_ids[id] = true
		enemy.take_damage(_damage, _elements)
		if enemy.has_method(&"apply_slow"):
			enemy.apply_slow(_slow, _slow_duration)


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var fade := 1.0
	if not _expanding:
		fade = clampf(_fade_left / 0.18, 0.0, 1.0)

	var r := maxf(_radius, 1.0)
	var fill := Color(0.20, 0.62, 0.98, 0.07 * fade)
	var glow := Color(0.38, 0.80, 1.00, 0.28 * fade)
	var ring := Color(0.62, 0.92, 1.00, 0.95 * fade)
	var core := Color(0.82, 0.97, 1.00, 0.70 * fade)

	draw_circle(Vector2.ZERO, r, fill)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 80, glow, 8.0, true)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 80, ring, 3.0, true)
	draw_arc(Vector2.ZERO, maxf(r - 6.0, 1.0), 0.0, TAU, 64, Color(0.75, 0.95, 1.0, 0.35 * fade), 1.5, true)

	# 8 枚沿环分布的冰晶
	for i in 8:
		var angle := TAU * float(i) / 8.0 + _elapsed * 1.5
		var dir := Vector2.from_angle(angle)
		var center := dir * r
		var side := dir.orthogonal()
		var tip := center + dir * 9.0
		var left := center + side * 4.0
		var right := center - side * 4.0
		draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(0.78, 0.96, 1.0, core.a))
