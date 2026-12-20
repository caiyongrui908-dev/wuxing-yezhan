extends Node2D
## 通用「快速扩散描边圆」：火球爆炸 / 寒冰环施放时各调用一次。
## 由 impact_ring_pool 预生成 / 复用，运行期不 instantiate。
##
## 纯表现：不参与伤害、命中、减速等任何玩法结算。

## 播放完毕、可以回池时发出。
signal finished(ring)

## 默认动画时长（秒）：快速扩散后淡出。
const DEFAULT_DURATION: float = 0.20
## 起始半径 / 结束半径相对最终半径的比例（略微超出，形成冲击波感）。
const START_RATIO: float = 0.18
const END_RATIO: float = 1.12

## 是否处于激活状态（池里未使用时为 false）。
var is_active: bool = false

var _elapsed: float = 0.0
var _duration: float = DEFAULT_DURATION
var _max_radius: float = 1.0
var _width: float = 3.0
var _color: Color = Color.WHITE


func _ready() -> void:
	set_process(false)
	visible = false


## 播放一圈扩散描边。
func play(
	world_position: Vector2,
	color: Color,
	max_radius: float,
	duration: float = DEFAULT_DURATION,
	width: float = 3.0
) -> void:
	global_position = world_position
	_color = color
	_max_radius = maxf(max_radius, 1.0)
	_duration = maxf(duration, 0.01)
	_width = maxf(width, 0.5)
	_elapsed = 0.0
	is_active = true
	visible = true
	set_process(true)
	queue_redraw()


## 回收到池里（不 queue_free）。
func despawn() -> void:
	is_active = false
	_elapsed = 0.0
	_duration = DEFAULT_DURATION
	_max_radius = 1.0
	_width = 3.0
	_color = Color.WHITE
	visible = false
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_active:
		return

	_elapsed += delta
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
	if not is_active:
		return

	var t := clampf(_elapsed / _duration, 0.0, 1.0)
	var radius := _max_radius * lerpf(START_RATIO, END_RATIO, t)
	var alpha := 1.0 - t
	var segments := 64

	# 外发光 + 明亮描边，确保在深色地面 / 怪堆里都能看见
	draw_arc(
		Vector2.ZERO, radius, 0.0, TAU, segments,
		Color(_color.r, _color.g, _color.b, 0.22 * alpha), _width * 3.0, true
	)
	draw_arc(
		Vector2.ZERO, radius, 0.0, TAU, segments,
		Color(_color.r, _color.g, _color.b, 0.95 * alpha), _width, true
	)

	# P13 火花粒子：沿扩散环撒 8 颗小光点
	var spark_count := 8
	for i in spark_count:
		var angle := TAU * float(i) / float(spark_count) + _elapsed * 5.0
		var spark_r := radius * (0.7 + 0.3 * sin(float(i) * 1.7))
		var spark_pos := Vector2.from_angle(angle) * spark_r
		var spark_size := 2.0 * (1.0 - t)
		draw_circle(spark_pos, spark_size, Color(_color.r, _color.g, _color.b, 0.85 * alpha))
		# 微方向尾迹
		var tail := spark_pos + Vector2.from_angle(angle + PI * 0.5) * spark_size * 3.0
		draw_line(spark_pos, tail, Color(_color.r, _color.g, _color.b, 0.35 * alpha), 1.0, true)


# ------------------------------------------------------------------ 自检查询

func get_max_radius() -> float:
	return _max_radius


func get_elapsed() -> float:
	return _elapsed
