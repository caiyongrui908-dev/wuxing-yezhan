extends Node2D
## P11「熔岩喷发」地面特效（火 + 土融合，由 SkillManager 复用一个实例）。
##
## - 以玩家为中心，在 cast_range 内随机喷出 spike_count 根熔岩柱
## - 每根熔岩柱对范围内的敌人造成一次高额伤害，并沿远离玩家的方向击退
## - 同一敌人每次喷发只结算一次，避免多根重叠造成瞬间秒杀
## - 所有数值来自 data/skills.gd，本脚本不写死任何技能数值

## 结束、可以再次施放时发出。
signal finished(eruption: Node2D)

## 是否正在生效。
var is_active: bool = false

var _radius: float = 220.0
var _min_radius: float = 60.0
var _spike_radius: float = 42.0
var _spike_count: int = 5
var _damage: float = 0.0
var _knockback_speed: float = 0.0
var _duration: float = 0.65
## P17 本波熔岩柱携带的两个五行属性（火 + 土）。
var _elements: Array = []

## 本次熔岩柱的随机落点（本地坐标）/ 出现延迟 / 柱高。
var _spike_positions: Array[Vector2] = []
var _spike_delays: Array[float] = []
var _spike_heights: Array[float] = []

## 已经命中过的敌人 instance id。
var _hit_ids: Dictionary = {}
var _hit_count: int = 0
var _elapsed: float = 0.0


func _ready() -> void:
	z_index = -1
	despawn()


## 激活：center 为玩家施放时的世界坐标；elements 为本波熔岩的五行属性（火 + 土）。
func activate(center: Vector2, config: Dictionary, elements: Array = []) -> void:
	global_position = center
	_radius = maxf(float(config.get("cast_range", 220.0)), 1.0)
	_min_radius = clampf(float(config.get("min_radius", 0.0)), 0.0, _radius)
	_spike_radius = maxf(float(config.get("spike_radius", 42.0)), 1.0)
	_spike_count = maxi(int(config.get("spike_count", 5)), 1)
	_damage = maxf(float(config.get("damage", 0.0)), 0.0)
	_knockback_speed = maxf(float(config.get("knockback_speed", 0.0)), 0.0)
	_duration = maxf(float(config.get("duration", 0.65)), 0.15)
	_elements = elements.duplicate()

	_spike_positions.clear()
	_spike_delays.clear()
	_spike_heights.clear()
	_hit_ids.clear()
	_hit_count = 0
	_elapsed = 0.0

	_generate_spikes()
	_apply_hits()

	is_active = true
	visible = true
	set_physics_process(true)
	queue_redraw()


## 复位：清掉上一轮喷发的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_radius = 220.0
	_min_radius = 60.0
	_spike_radius = 42.0
	_spike_count = 5
	_damage = 0.0
	_knockback_speed = 0.0
	_duration = 0.65
	_elements.clear()
	_spike_positions.clear()
	_spike_delays.clear()
	_spike_heights.clear()
	_hit_ids.clear()
	_hit_count = 0
	_elapsed = 0.0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	_elapsed += delta
	queue_redraw()

	if _elapsed >= _duration:
		despawn()
		finished.emit(self)


## 随机 5 处落点：角度均匀铺开再加抖动，距离在环带内随机。
func _generate_spikes() -> void:
	for i in _spike_count:
		var base_angle := TAU * float(i) / float(_spike_count)
		var angle := base_angle + randf_range(-0.38, 0.38)
		var distance := randf_range(_min_radius, _radius)
		_spike_positions.append(Vector2.from_angle(angle) * distance)
		_spike_delays.append(float(i) * 0.035)
		_spike_heights.append(randf_range(44.0, 66.0))


## 每根熔岩柱对范围内敌人结算一次：高额伤害 + 远离玩家方向的击退。
func _apply_hits() -> void:
	var targets: Array = get_tree().get_nodes_in_group(&"enemy").duplicate()

	for spike_local in _spike_positions:
		var spike_world := global_position + spike_local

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

			var enemy_radius := Enemy.RADIUS
			if enemy.has_method(&"get_radius"):
				enemy_radius = float(enemy.get_radius())
			var hit_radius := _spike_radius + enemy_radius
			if spike_world.distance_squared_to(node.global_position) > hit_radius * hit_radius:
				continue

			_hit_ids[id] = true
			_hit_count += 1
			enemy.take_damage(_damage, _elements)

			var push_dir := node.global_position - global_position
			if push_dir.length_squared() < 0.0001:
				push_dir = spike_local
			if enemy.has_method(&"apply_knockback"):
				enemy.apply_knockback(push_dir, _knockback_speed)


## 本轮命中的敌人数量（自检 / 调试用）。
func get_hit_count() -> int:
	return _hit_count


## 本轮落点（本地坐标，自检 / 调试用）。
func get_spike_positions() -> Array[Vector2]:
	return _spike_positions


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var fade := clampf((_duration - _elapsed) / 0.20, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_elapsed * 22.0)

	# 地面熔岩圈
	draw_circle(Vector2.ZERO, _radius, Color(0.30, 0.05, 0.01, 0.055 * fade))
	draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 64, Color(1.0, 0.30, 0.04, 0.22 * fade), 2.0, true)

	for i in _spike_positions.size():
		var delay: float = _spike_delays[i] if i < _spike_delays.size() else 0.0
		var grow := clampf((_elapsed - delay) / 0.12, 0.0, 1.0)
		if grow <= 0.0:
			continue

		var base: Vector2 = _spike_positions[i]
		var height: float = _spike_heights[i] * grow * (0.88 + 0.12 * fade)
		var half_width := _spike_radius * 0.46

		# 地面裂口 + 冲击环
		draw_circle(base, _spike_radius * 0.78, Color(0.18, 0.03, 0.01, 0.42 * fade))
		draw_arc(base, _spike_radius * 0.82, 0.0, TAU, 28, Color(1.0, 0.36, 0.05, 0.65 * fade), 2.0, true)

		# 熔岩柱主体（橙红 + 亮黄核心）
		var tip := base + Vector2(0.0, -height)
		draw_colored_polygon(
			PackedVector2Array([
				tip,
				base + Vector2(-half_width, 2.0),
				base + Vector2(0.0, 8.0),
				base + Vector2(half_width, 2.0),
			]),
			Color(0.95, 0.22, 0.03, 0.88 * fade)
		)
		draw_colored_polygon(
			PackedVector2Array([
				tip + Vector2(0.0, 6.0),
				base + Vector2(-half_width * 0.38, 2.0),
				base + Vector2(0.0, 6.0),
				base + Vector2(half_width * 0.38, 2.0),
			]),
			Color(1.0, 0.86, 0.22, 0.78 * fade)
		)

		# 飞散的熔岩火星
		for spark in 3:
			var spark_angle := -PI * 0.5 + randf_range(-0.9, 0.9)
			var spark_dir := Vector2.from_angle(spark_angle)
			var spark_pos := base + spark_dir * (height * (0.45 + 0.18 * float(spark)) + 6.0 * pulse)
			draw_circle(spark_pos, 2.4, Color(1.0, 0.72, 0.16, 0.80 * fade))
