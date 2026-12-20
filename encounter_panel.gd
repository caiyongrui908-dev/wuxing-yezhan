extends CanvasLayer
## P18 奇遇面板：和升级三选一面板同一套配色 / 字体 / 卡片样式，
## 复用「暂停整棵树 + 面板 process_mode = ALWAYS」的暂停方式。
##
## 全部节点在这里用代码搭（数量随奇遇类型变化：3~5 张卡），不需要额外 .tscn。
## 本脚本只管显示与回传选择，数值和效果应用在 encounter_manager.gd。

## 玩家选了第 index 张卡。
signal choice_made(index: int)
## 玩家点了「离开」或按 Esc。
signal cancelled

const CARD_MIN := Vector2(178, 230)

var _root: Control
var _panel: PanelContainer
var _title: Label
var _hint: Label
var _cards_box: HBoxContainer
var _leave_button: Button
var _font: SystemFont

var _cards: Array[Button] = []
var _titles: Array[Label] = []
var _descs: Array[Label] = []
var _icons: Array[ColorRect] = []

var _normal_style: StyleBoxFlat
var _hover_style: StyleBoxFlat
var _pressed_style: StyleBoxFlat
var _focus_style: StyleBoxFlat
var _disabled_style: StyleBoxFlat

var is_shown: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	visible = false
	is_shown = false
	_build()


# ------------------------------------------------------------------ 构建 UI

func _build() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(
		["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Noto Sans CJK SC"]
	)
	_font.allow_system_fallback = true

	_normal_style = _make_style(Color(0.07, 0.11, 0.12, 1.0), Color(0.2, 0.45, 0.48, 1.0))
	_hover_style = _make_style(Color(0.12, 0.2, 0.21, 1.0), Color(0.38, 0.88, 0.92, 1.0))
	_pressed_style = _make_style(Color(0.17, 0.28, 0.29, 1.0), Color(0.55, 0.98, 1.0, 1.0))
	_focus_style = _make_style(Color(0, 0, 0, 0), Color(0.98, 0.86, 0.45, 1.0), 3)
	_disabled_style = _make_style(Color(0.05, 0.07, 0.08, 0.9), Color(0.22, 0.26, 0.28, 1.0))

	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var shade := ColorRect.new()
	shade.name = "Shade"
	shade.color = Color(0, 0, 0, 0.62)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(shade)

	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -500.0
	_panel.offset_top = -238.0
	_panel.offset_right = 500.0
	_panel.offset_bottom = 238.0
	_panel.add_theme_stylebox_override(&"panel", _make_style(
		Color(0.03, 0.055, 0.065, 0.97), Color(0.24, 0.72, 0.75, 0.95), 14, 2
	))
	_root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 26)
	margin.add_theme_constant_override(&"margin_top", 22)
	margin.add_theme_constant_override(&"margin_right", 26)
	margin.add_theme_constant_override(&"margin_bottom", 22)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	margin.add_child(vbox)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override(&"font", _font)
	_title.add_theme_font_size_override(&"font_size", 32)
	_title.add_theme_color_override(&"font_color", Color(0.98, 0.86, 0.45, 1.0))
	_title.add_theme_color_override(&"font_outline_color", Color(0.04, 0.03, 0.01, 0.9))
	_title.add_theme_constant_override(&"outline_size", 6)
	vbox.add_child(_title)

	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_override(&"font", _font)
	_hint.add_theme_font_size_override(&"font_size", 15)
	_hint.add_theme_color_override(&"font_color", Color(0.62, 0.78, 0.76, 1.0))
	vbox.add_child(_hint)

	_cards_box = HBoxContainer.new()
	_cards_box.add_theme_constant_override(&"separation", 14)
	_cards_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_cards_box)

	for i in 5:
		_build_card(i)

	_leave_button = Button.new()
	_leave_button.text = "离开（不选）"
	_leave_button.custom_minimum_size = Vector2(220, 42)
	_leave_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_leave_button.focus_mode = Control.FOCUS_ALL
	_leave_button.add_theme_font_override(&"font", _font)
	_leave_button.add_theme_font_size_override(&"font_size", 17)
	_leave_button.add_theme_stylebox_override(&"normal", _normal_style)
	_leave_button.add_theme_stylebox_override(&"hover", _hover_style)
	_leave_button.add_theme_stylebox_override(&"pressed", _pressed_style)
	_leave_button.add_theme_stylebox_override(&"focus", _focus_style)
	_leave_button.pressed.connect(_on_leave_pressed)
	vbox.add_child(_leave_button)


func _build_card(index: int) -> void:
	var button := Button.new()
	button.name = "Card%d" % (index + 1)
	button.custom_minimum_size = CARD_MIN
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override(&"font", _font)
	button.add_theme_stylebox_override(&"normal", _normal_style)
	button.add_theme_stylebox_override(&"hover", _hover_style)
	button.add_theme_stylebox_override(&"pressed", _pressed_style)
	button.add_theme_stylebox_override(&"focus", _focus_style)
	button.add_theme_stylebox_override(&"disabled", _disabled_style)
	_cards_box.add_child(button)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override(&"margin_left", 12)
	margin.add_theme_constant_override(&"margin_top", 14)
	margin.add_theme_constant_override(&"margin_right", 12)
	margin.add_theme_constant_override(&"margin_bottom", 14)
	button.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override(&"separation", 8)
	margin.add_child(vbox)

	var icon := ColorRect.new()
	icon.custom_minimum_size = Vector2(40, 9)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.color = Color(0.3, 0.3, 0.3, 1.0)
	vbox.add_child(icon)

	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_override(&"font", _font)
	title.add_theme_font_size_override(&"font_size", 19)
	title.add_theme_color_override(&"font_color", Color(0.55, 0.95, 0.98, 1.0))
	title.add_theme_color_override(&"font_outline_color", Color(0.02, 0.06, 0.07, 0.9))
	title.add_theme_constant_override(&"outline_size", 4)
	vbox.add_child(title)

	var desc := Label.new()
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc.add_theme_font_override(&"font", _font)
	desc.add_theme_font_size_override(&"font_size", 14)
	desc.add_theme_color_override(&"font_color", Color(0.87, 0.94, 0.9, 1.0))
	vbox.add_child(desc)

	button.pressed.connect(_on_card_pressed.bind(index))
	_cards.append(button)
	_titles.append(title)
	_descs.append(desc)
	_icons.append(icon)


func _make_style(bg: Color, border: Color, border_width: int = 2, radius: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	return style


# ------------------------------------------------------------------ 显示 / 回传

## 弹出面板。cards 每项字段：
##   title / desc / enabled(bool) / color(Color，图标色)
func show_encounter(title: String, hint: String, cards: Array[Dictionary]) -> void:
	_title.text = title
	_hint.text = hint

	for i in _cards.size():
		var button: Button = _cards[i]
		if i >= cards.size():
			button.visible = false
			continue

		var card: Dictionary = cards[i]
		var enabled := bool(card.get("enabled", true))
		button.visible = true
		button.disabled = not enabled
		_titles[i].text = String(card.get("title", ""))
		_descs[i].text = String(card.get("desc", ""))
		_icons[i].color = card.get("color", Color(0.45, 0.45, 0.45, 1.0))
		_titles[i].add_theme_color_override(
			&"font_color",
			Color(0.55, 0.95, 0.98, 1.0) if enabled else Color(0.45, 0.5, 0.5, 1.0)
		)
		_descs[i].add_theme_color_override(
			&"font_color",
			Color(0.87, 0.94, 0.9, 1.0) if enabled else Color(0.45, 0.5, 0.5, 1.0)
		)

	# 焦点给第一张可选的卡；全灰时给「离开」，避免卡死。
	var focused := false
	for i in cards.size():
		if i < _cards.size() and not _cards[i].disabled:
			_cards[i].grab_focus()
			focused = true
			break
	if not focused:
		_leave_button.grab_focus()

	is_shown = true
	visible = true


func hide_panel() -> void:
	is_shown = false
	visible = false


func _on_card_pressed(index: int) -> void:
	if not is_shown:
		return
	if index < 0 or index >= _cards.size() or not _cards[index].visible or _cards[index].disabled:
		return

	is_shown = false
	SoundManager.play("click")
	choice_made.emit(index)


func _on_leave_pressed() -> void:
	if not is_shown:
		return
	is_shown = false
	SoundManager.play("click")
	cancelled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_shown:
		return

	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_leave_pressed()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		var index := -1
		match key:
			KEY_1, KEY_KP_1: index = 0
			KEY_2, KEY_KP_2: index = 1
			KEY_3, KEY_KP_3: index = 2
			KEY_4, KEY_KP_4: index = 3
			KEY_5, KEY_KP_5: index = 4
		if index >= 0:
			get_viewport().set_input_as_handled()
			_on_card_pressed(index)


# ------------------------------------------------------------------ 自检查询

## 当前卡片数量（面板未显示返回 0）。
func get_card_count() -> int:
	if not is_shown:
		return 0
	var count := 0
	for button in _cards:
		if button.visible:
			count += 1
	return count


## 第 index 张卡的标题 / 描述 / 是否可选（自检用）。
func get_card_info(index: int) -> Dictionary:
	if index < 0 or index >= _cards.size():
		return {}
	return {
		"title": _titles[index].text,
		"desc": _descs[index].text,
		"enabled": not _cards[index].disabled,
	}
