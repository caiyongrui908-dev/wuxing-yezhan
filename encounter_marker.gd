extends Node2D
## P18 奇遇标记：地面光圈 + 竖直光柱 + 头顶图标，玩家走进范围由 EncounterManager 触发。
##
## 只负责画自己；存在时长 / 触发判定 / 刷出位置全部由 encounter_manager.gd 管理。

const Encounters = preload("res://data/encounters.gd")

## 奇遇类型（Encounters.MERCHANT / ALTAR / CHEST）。
var encounter_type: StringName = &""

var _phase: float = 0.0
var _icon: Label = null


func _ready() -> void:
	add_to_group(&"encounter_marker")
	z_index = -3
	_build_icon()


func setup(type_id: StringName) -> void:
	encounter_type = type_id
	_phase = 0.0
	if _icon == null:
		_build_icon()
	_icon.text = String(Encounters.ICONS.get(encounter_type, "?"))
	_icon.add_theme_color_override(&"font_color", Encounters.COLORS.get(encounter_type, Color.WHITE))
	queue_redraw()


func _process(delta: float) -> void:
	_phase += delta
	queue_redraw()


## 头顶图标：用 Label 画「商 / 祭 / 宝」，颜色随类型，带描边保证在星空上也看得清。
func _build_icon() -> void:
	if _icon != null:
		return
	_icon = Label.new()
	_icon.name = "Icon"
	_icon.position = Vector2(-40.0, -104.0)
	_icon.size = Vector2(80.0, 40.0)
	_icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_icon.add_theme_font_size_override(&"font_size", 26)
	_icon.add_theme_color_override(&"font_outline_color", Color(0.02, 0.02, 0.05, 0.95))
	_icon.add_theme_constant_override(&"outline_size", 6)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)


func _draw() -> void:
	var color: Color = Encounters.COLORS.get(encounter_type, Color.WHITE)
	var pulse := 0.5 + 0.5 * sin(_phase * 3.0)

	# 地面光圈：内圈亮、外圈随呼吸扩散。
	draw_circle(Vector2.ZERO, 28.0, Color(color.r, color.g, color.b, 0.10 + 0.10 * pulse))
	draw_arc(Vector2.ZERO, 28.0, 0.0, TAU, 40, Color(color.r, color.g, color.b, 0.85), 2.2, true)
	draw_arc(Vector2.ZERO, 36.0 + 7.0 * pulse, 0.0, TAU, 48, Color(color.r, color.g, color.b, 0.22), 2.0, true)

	# 光柱：从地面向上堆 6 层渐变梯形，越往上越淡越宽。
	for i in 6:
		var t := float(i) / 6.0
		var bottom := -92.0 * (t + 1.0 / 6.0)
		var top := -92.0 * t
		var half_bottom := 16.0 + 10.0 * (t + 1.0 / 6.0)
		var half_top := 16.0 + 10.0 * t
		var alpha := (1.0 - t) * 0.10 * (0.65 + 0.35 * pulse)
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(-half_bottom, bottom),
				Vector2(half_bottom, bottom),
				Vector2(half_top, top),
				Vector2(-half_top, top),
			]),
			Color(color.r, color.g, color.b, alpha)
		)

	# 中央亮线 + 上升小光点。
	draw_line(Vector2(0.0, -94.0), Vector2(0.0, 0.0), Color(color.r, color.g, color.b, 0.16 + 0.10 * pulse), 3.0)
	var rise := fmod(_phase * 46.0, 86.0)
	draw_circle(Vector2(0.0, -8.0 - rise), 3.2, Color(color.r, color.g, color.b, 0.9 - rise / 96.0))
