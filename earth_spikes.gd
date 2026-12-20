extends Node2D
## 「土·地刺岩阵」地面特效（由 SkillManager 复用一个实例，不运行期 instantiate）。
##
## - 以玩家为中心，在 min_radius ~ radius 的环带里随机刺出 spike_count 根地刺
## - 每根地刺命中范围内的敌人：造成一次伤害并沿远离玩家的方向击退
## - 同一敌人每次岩阵只结算一次，避免多根地刺重叠时瞬间秒杀
## - 所有数值都来自 data/skills.gd，本脚本不写死任何技能数值

## 结束、可以再次施放时发出。
signal finished(spikes: Node2D)

## 是否正在生效。
var is_active: bool = false

var _radius: float = 0.0
var _min_radius: float = 0.0
var _spike_radius: float = 0.0
var _spike_count: int = 0
var _damage: float = 0.0
var _knockback_speed: float = 0.0
var _duration: float = 0.55

## P17 本次岩阵携带的五行属性（土）。
var _elements: Array = []

## 本次岩阵的随机落点（本地坐标）/ 每根地刺的出现延迟 / 视觉高度。
var _spike_positions: Array[Vector2] = []
var _spike_delays: Array[float] = []
var _spike_heights: Array[float] = []

## 本次岩阵已经命中过的敌人 instance id。
var _hit_ids: Dictionary = {}
var _hit_count: int = 0

var _elapsed: float = 0.0


func _ready() -> void:
	z_index = -1
	despawn()


## 激活：center 为玩家施放时的世界坐标；elements 为本次岩阵的五行属性。
func activate(
	center: Vector2,
	config: Dictionary,
	_player_node: Node2D = null,
	elements: Array = []
) -> void:
	global_position = center
	_radius = maxf(float(config.get("radius", 0.0)), 1.0)
	_min_radius = clampf(float(config.get("min_radius", 0.0)), 0.0, _radius)
	_spike_radius = maxf(float(config.get("spike_radius", 30.0)), 1.0)
	_spike_count = maxi(int(config.get("spike_count", 1)), 1)
	_damage = maxf(float(config.get("damage", 0.0)), 0.0)
	_knockback_speed = maxf(float(config.get("knockback_speed", 0.0)), 0.0)
	_duration = maxf(float(config.get("duration", 0.55)), 0.15)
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


## 复位：清掉上一座岩阵的所有状态（不 queue_free）。
func despawn() -> void:
	is_active = false
	_radius = 0.0
	_min_radius = 0.0
	_spike_radius = 0.0
	_spike_count = 0
	_damage = 0.0
	_knockback_speed = 0.0
	_duration = 0.55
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


## 随机落点：角度均匀铺开再加抖动，距离在环带内随机，避免全部挤在一侧。
func _generate_spikes() -> void:
	for i in _spike_count:
		var base_angle := TAU * float(i) / float(_spike_count)
		var angle := base_angle + randf_range(-0.32, 0.32)
		var distance := randf_range(_min_radius, _radius)
		_spike_positions.append(Vector2.from_angle(angle) * distance)
		_spike_delays.append(float(i) * 0.025)
		_spike_heights.append(randf_range(26.0, 40.0))


## 每根地刺对范围内敌人结算一次：伤害 + 远离玩家方向的击退。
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

			# 命中距离跟随敌人体型（普通 1 / 疾行 0.7 / 精英 2.2）。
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


## 本次岩阵命中的敌人数量（自检 / 调试用）。
func get_hit_count() -> int:
	return _hit_count


## 本次岩阵的随机落点（本地坐标，自检 / 调试用）。
func get_spike_positions() -> Array[Vector2]:
	return _spike_positions


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_active:
		return

	var fade := clampf((_duration - _elapsed) / 0.18, 0.0, 1.0)

	# 地面冲击环
	draw_circle(Vector2.ZERO, _radius, Color(0.48, 0.32, 0.12, 0.05 * fade))
	draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 64, Color(0.72, 0.52, 0.22, 0.22 * fade), 2.0, true)

	for i in _spike_positions.size():
		var delay: float = _spike_delays[i] if i < _spike_delays.size() else 0.0
		var grow := clampf((_elapsed - delay) / 0.14, 0.0, 1.0)
		if grow <= 0.0:
			continue

		var base: Vector2 = _spike_positions[i]
		var height: float = _spike_heights[i] * grow * (0.85 + 0.15 * fade)
		var half_width := _spike_radius * 0.42

		# 地面裂纹
		draw_circle(base, _spike_radius * 0.72, Color(0.34, 0.22, 0.08, 0.20 * fade))
		draw_arc(base, _spike_radius * 0.72, 0.0, TAU, 20, Color(0.62, 0.42, 0.16, 0.35 * fade), 1.5, true)

		# 主岩刺 + 左右小刺
		var tip := base + Vector2(0.0, -height)
		draw_colored_polygon(
			PackedVector2Array([
				tip,
				base + Vector2(-half_width, 0.0),
				base + Vector2(half_width, 0.0),
			]),
			Color(0.62, 0.43, 0.19, 0.95 * fade)
		)
		draw_colored_polygon(
			PackedVector2Array([
				tip + Vector2(-3.0, 4.0),
				base + Vector2(-half_width, 0.0),
				base + Vector2(-2.0, -2.0),
			]),
			Color(0.83, 0.64, 0.32, 0.55 * fade)
		)

		var side_base := base + Vector2(half_width * 1.15, 2.0)
		var side_tip := side_base + Vector2(5.0, -height * 0.48)
		draw_colored_polygon(
			PackedVector2Array([
				side_tip,
				side_base + Vector2(-4.0, 2.0),
				side_base + Vector2(4.0, 2.0),
			]),
			Color(0.54, 0.36, 0.15, 0.85 * fade)
		)

		# 岩尖高光
		draw_line(tip, base + Vector2(-half_width * 0.35, -2.0), Color(1.0, 0.82, 0.48, 0.65 * fade), 1.4, true)
