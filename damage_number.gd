extends Node2D
## 伤害飘字：从受击位置向上飘 0.6 秒并淡出。
## 由 damage_number_pool 预生成 / 复用，运行期不 instantiate。
## 普通伤害是小号暖白字；精英魇将的伤害数字更大、金色。
##
## 文字用 CanvasItem 的 draw_string 直接绘制，不创建 Label 子节点，
## 同屏大量伤害数字时开销更低。

## 本轮飘字播放完、可以回池时发出。
signal finished(number)

## 总时长（秒）：0.6 秒内上飘并淡出。
const LIFETIME: float = 0.6
## 向上飘动的总距离（像素）。
const RISE_HEIGHT: float = 54.0

## 普通 / 精英字号与描边宽度。
const NORMAL_FONT_SIZE: int = 18
const ELITE_FONT_SIZE: int = 28
const NORMAL_OUTLINE_SIZE: int = 4
const ELITE_OUTLINE_SIZE: int = 6

## 普通 / 精英文字颜色。
const NORMAL_COLOR: Color = Color(1.0, 0.96, 0.84, 1.0)
const ELITE_COLOR: Color = Color(1.0, 0.82, 0.26, 1.0)
const OUTLINE_COLOR: Color = Color(0.06, 0.02, 0.08, 1.0)

## 是否处于激活状态（池里未使用时为 false）。
var is_active: bool = false

var _text: String = ""
var _elapsed: float = 0.0
var _elite: bool = false
var _font_size: int = NORMAL_FONT_SIZE
var _origin: Vector2 = Vector2.ZERO
var _drift: Vector2 = Vector2.ZERO
var _font: Font = null


func _ready() -> void:
	_font = ThemeDB.fallback_font
	set_process(false)
	visible = false


## 从池里取出并显示：world_position 为起始世界坐标，amount 为伤害值。
func spawn(world_position: Vector2, amount: float, elite: bool = false) -> void:
	_origin = world_position
	global_position = world_position
	_text = str(maxi(roundi(amount), 1))
	_elite = elite
	_font_size = ELITE_FONT_SIZE if elite else NORMAL_FONT_SIZE
	# 轻微随机水平漂移，连续跳字不会完全叠成一根柱子
	_drift = Vector2(randf_range(-14.0, 14.0), 0.0)
	_elapsed = 0.0
	is_active = true
	visible = true
	set_process(true)
	queue_redraw()


## 回收到池里（不 queue_free）。
func despawn() -> void:
	is_active = false
	_text = ""
	_elapsed = 0.0
	_elite = false
	_font_size = NORMAL_FONT_SIZE
	_drift = Vector2.ZERO
	visible = false
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_active:
		return

	_elapsed += delta
	var t := clampf(_elapsed / LIFETIME, 0.0, 1.0)
	global_position = _origin + Vector2(_drift.x * t, -RISE_HEIGHT * t)
	queue_redraw()

	if _elapsed >= LIFETIME:
		_finish()


func _finish() -> void:
	if not is_active:
		return
	is_active = false
	visible = false
	set_process(false)
	queue_redraw()
	finished.emit(self)


## 绘制：先画深色描边再画正文，保证在深色地面上也清晰。
func _draw() -> void:
	if not is_active or _font == null:
		return

	var t := clampf(_elapsed / LIFETIME, 0.0, 1.0)
	# 前 30% 保持清晰，之后平滑淡出
	var alpha := 1.0 - smoothstep(0.30, 1.0, t)
	var color := ELITE_COLOR if _elite else NORMAL_COLOR
	var outline_size := ELITE_OUTLINE_SIZE if _elite else NORMAL_OUTLINE_SIZE
	var origin := Vector2(-60.0, 0.0)

	draw_string_outline(
		_font, origin, _text, HORIZONTAL_ALIGNMENT_CENTER, 120.0,
		_font_size, outline_size,
		Color(OUTLINE_COLOR.r, OUTLINE_COLOR.g, OUTLINE_COLOR.b, OUTLINE_COLOR.a * alpha)
	)
	draw_string(
		_font, origin, _text, HORIZONTAL_ALIGNMENT_CENTER, 120.0,
		_font_size, Color(color.r, color.g, color.b, color.a * alpha)
	)


# ------------------------------------------------------------------ 自检查询

## 当前显示的数字文本。
func get_display_text() -> String:
	return _text


## 当前字号（精英更大）。
func get_font_size() -> int:
	return _font_size


## 是否是精英伤害数字。
func is_elite_number() -> bool:
	return _elite


## 已播放时长（秒）。
func get_elapsed() -> float:
	return _elapsed
