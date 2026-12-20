extends Node2D
## 敌人死亡时的小粒子爆裂：粒子颜色 = 敌人类型色。
## 由 death_burst_pool 预生成 / 复用，运行期不 instantiate。
##
## 使用固定长度的 Packed 数组 + draw_circle，不依赖 GPUParticles，
## 在低配机器 / 同屏大量击杀时仍然稳定。

## 播放完毕、可以回池时发出。
signal finished(burst)

## 粒子存活时间（秒）。
const LIFETIME: float = 0.36
## 普通 / 精英粒子数量。
const NORMAL_PARTICLE_COUNT: int = 14
const ELITE_PARTICLE_COUNT: int = 22
## 粒子数组上限。
const MAX_PARTICLES: int = 24
## 重力与空气阻力（让爆裂先向外、再略微下落）。
const GRAVITY: float = 420.0
const DRAG: float = 3.2

## 是否处于激活状态（池里未使用时为 false）。
var is_active: bool = false

var _elapsed: float = 0.0
var _duration: float = LIFETIME
var _color: Color = Color.WHITE
var _particle_count: int = 0
var _base_radius: float = 2.0

var _positions: PackedVector2Array = PackedVector2Array()
var _velocities: PackedVector2Array = PackedVector2Array()
var _radii: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	_positions.resize(MAX_PARTICLES)
	_velocities.resize(MAX_PARTICLES)
	_radii.resize(MAX_PARTICLES)
	set_process(false)
	visible = false


## 从池里取出并播放：size_mult 为敌人体型倍率（精英更大 / 粒子更多）。
func spawn(world_position: Vector2, color: Color, size_mult: float = 1.0) -> void:
	global_position = world_position
	_color = color
	_elapsed = 0.0
	_duration = LIFETIME
	_particle_count = ELITE_PARTICLE_COUNT if size_mult >= 1.5 else NORMAL_PARTICLE_COUNT
	_base_radius = clampf(1.8 * sqrt(maxf(size_mult, 0.1)), 1.4, 4.4)

	for i in _particle_count:
		var direction := Vector2.from_angle(randf() * TAU)
		var speed := randf_range(85.0, 220.0) * clampf(sqrt(size_mult), 0.6, 1.6)
		_positions[i] = Vector2.ZERO
		_velocities[i] = direction * speed + Vector2(0.0, -42.0)
		_radii[i] = _base_radius * randf_range(0.6, 1.4)

	is_active = true
	visible = true
	set_process(true)
	queue_redraw()


## 回收到池里（不 queue_free）。
func despawn() -> void:
	is_active = false
	_elapsed = 0.0
	_duration = LIFETIME
	_color = Color.WHITE
	_particle_count = 0
	_base_radius = 2.0
	visible = false
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_active:
		return

	_elapsed += delta
	var damping := exp(-DRAG * delta)

	for i in _particle_count:
		_velocities[i] = _velocities[i] * damping + Vector2(0.0, GRAVITY * delta)
		_positions[i] += _velocities[i] * delta

	queue_redraw()

	if _elapsed >= _duration:
		_finish()


func _finish() -> void:
	if not is_active:
		return
	is_active = false
	visible = false
	set_process(false)
	queue_redraw()
	finished.emit(self)


func _draw() -> void:
	if not is_active or _particle_count <= 0:
		return

	var t := clampf(_elapsed / _duration, 0.0, 1.0)
	var alpha := pow(1.0 - t, 1.6)
	var shrink := 1.0 - t * 0.35

	for i in _particle_count:
		var color := Color(_color.r, _color.g, _color.b, alpha)
		draw_circle(_positions[i], maxf(_radii[i] * shrink, 0.4), color)
		# 短拖尾：粒子飞得越快，尾巴越长
		var tail = _positions[i] - _velocities[i] * 0.018
		draw_line(_positions[i], tail, Color(_color.r, _color.g, _color.b, alpha * 0.42), 1.2, true)

	# P13 中心闪光：消散瞬间亮一下
	if t < 0.15:
		var flash_alpha := 1.0 - t / 0.15
		draw_circle(Vector2.ZERO, 8.0 * flash_alpha, Color(_color.r, _color.g, _color.b, 0.7 * flash_alpha))


# ------------------------------------------------------------------ 自检查询

func get_particle_count() -> int:
	return _particle_count


func get_burst_color() -> Color:
	return _color


func get_elapsed() -> float:
	return _elapsed
