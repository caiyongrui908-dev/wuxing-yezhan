extends CanvasLayer
## 升级三选一面板（M1 卡池简化版）。
##
## 只做两件事：把 game.gd 生成的卡片画出来、把玩家的选择回传（card_chosen）。
## 卡池内容、数值变化文案、效果应用全在 game.gd，本脚本不碰任何游戏数值。
##
## 面板节点的 process_mode 在场景里设为 ALWAYS：
## 弹出时 game.gd 会 get_tree().paused = true，面板与卡片按钮依然能响应鼠标 / 键盘。
##
## 操作：鼠标点击卡片，或按 1 / 2 / 3；也可 Tab / 方向键切换焦点后回车。

## 玩家选了第 index 张卡（从 0 开始）。game.gd 收到后应用效果并收起面板。
signal card_chosen(index: int)

## P13 五行颜色：金=金黄、木=绿、水=蓝、火=红、土=棕。
const COLOR_METAL: Color = Color(1, 0.84, 0.2, 1)
const COLOR_WOOD: Color = Color(0.3, 0.78, 0.36, 1)
const COLOR_WATER: Color = Color(0.2, 0.56, 0.96, 1)
const COLOR_FIRE: Color = Color(0.94, 0.22, 0.18, 1)
const COLOR_EARTH: Color = Color(0.64, 0.42, 0.22, 1)
## 属性卡兜底色。
const COLOR_ATTRIBUTE: Color = Color(0.45, 0.45, 0.45, 1)

@onready var _title_label: Label = $Root/Panel/Margin/VBox/TitleLabel
@onready var _hint_label: Label = $Root/Panel/Margin/VBox/HintLabel

var _cards: Array[Button] = []
var _fusion_badges: Array[Label] = []
var _icons: Array[ColorRect] = []

var is_shown: bool = false


func _ready() -> void:
	visible = false
	is_shown = false

	_cards.append($Root/Panel/Margin/VBox/Cards/Card1 as Button)
	_cards.append($Root/Panel/Margin/VBox/Cards/Card2 as Button)
	_cards.append($Root/Panel/Margin/VBox/Cards/Card3 as Button)

	_fusion_badges.append($Root/Panel/Margin/VBox/Cards/Card1/FusionBadge as Label)
	_fusion_badges.append($Root/Panel/Margin/VBox/Cards/Card2/FusionBadge as Label)
	_fusion_badges.append($Root/Panel/Margin/VBox/Cards/Card3/FusionBadge as Label)

	_icons.append($Root/Panel/Margin/VBox/Cards/Card1/Margin/VBox/Icon as ColorRect)
	_icons.append($Root/Panel/Margin/VBox/Cards/Card2/Margin/VBox/Icon as ColorRect)
	_icons.append($Root/Panel/Margin/VBox/Cards/Card3/Margin/VBox/Icon as ColorRect)

	for i in _cards.size():
		_cards[i].pressed.connect(_on_card_pressed.bind(i))


## 弹出面板：title 是标题（例如「升级！Lv.3」），cards 每张含 title / desc 两个文本字段。
func show_cards(title: String, cards: Array[Dictionary]) -> void:
	if cards.is_empty():
		push_warning("[UpgradePanel] 没有可选项，面板不弹出")
		return

	_title_label.text = title
	_hint_label.text = "点击卡片，或按 1 / 2 / 3 选择"

	for i in _cards.size():
		var button: Button = _cards[i]
		_set_fusion_badge_visible(i, false)
		if i >= cards.size():
			button.visible = false
			continue

		var card: Dictionary = cards[i]
		button.visible = true
		button.disabled = false
		_card_label(i, &"Title").text = String(card.get("title", ""))
		_card_label(i, &"Desc").text = String(card.get("desc", ""))
		_set_fusion_badge_visible(i, bool(card.get("fusion_hint", false)))
		# P13 技能色块图标：按五行颜色着色
		_set_icon_color(i, card)

	is_shown = true
	visible = true

	# 键盘玩家可以直接回车选第一张；Tab / 方向键在卡片间切换
	for i in cards.size():
		if _cards[i].visible:
			_cards[i].grab_focus()
			break


## 收起面板（选完卡后由 game.gd 调用）。
func hide_panel() -> void:
	is_shown = false
	visible = false


## 当前显示的卡片数量。
func get_card_count() -> int:
	if not is_shown:
		return 0
	var count := 0
	for button in _cards:
		if button.visible:
			count += 1
	return count


## 第 index 张卡上当前显示的文本（自检 / 调试用）。
func get_card_text(index: int) -> Dictionary:
	if index < 0 or index >= _cards.size():
		return {}
	return {
		"title": _card_label(index, &"Title").text,
		"desc": _card_label(index, &"Desc").text,
	}


## 第 index 张卡右上角的「融」角标是否显示（自检 / 调试用）。
func is_fusion_badge_visible(index: int) -> bool:
	if index < 0 or index >= _fusion_badges.size():
		return false
	return _fusion_badges[index].visible


func _set_fusion_badge_visible(index: int, shown: bool) -> void:
	if index < 0 or index >= _fusion_badges.size():
		return
	_fusion_badges[index].visible = shown


## P13 按卡片技能 ID 着色技能色块图标。
func _set_icon_color(index: int, card: Dictionary) -> void:
	if index < 0 or index >= _icons.size():
		return
	var icon: ColorRect = _icons[index]
	var skill_id: StringName = card.get("skill_id", &"")
	var kind: StringName = card.get("kind", &"")

	if kind == &"skill_upgrade" or kind == &"new_skill":
		match skill_id:
			&"metal_sword":  icon.color = COLOR_METAL
			&"wood_vines":   icon.color = COLOR_WOOD
			&"frost_ring":   icon.color = COLOR_WATER
			&"fireball":      icon.color = COLOR_FIRE
			&"earth_spikes":  icon.color = COLOR_EARTH
			_:               icon.color = COLOR_ATTRIBUTE
	else:
		icon.color = COLOR_ATTRIBUTE


# ------------------------------------------------------------------ 输入 / 回传

func _unhandled_input(event: InputEvent) -> void:
	if not is_shown:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var index := _index_for_key((event as InputEventKey).keycode)
		if index >= 0 and index < _cards.size() and _cards[index].visible:
			get_viewport().set_input_as_handled()
			_on_card_pressed(index)


func _on_card_pressed(index: int) -> void:
	if not is_shown:
		return
	if index < 0 or index >= _cards.size() or not _cards[index].visible:
		return

	# 立刻落下 is_shown：双击同一张卡 / 连按同一个键时只算一次选择
	is_shown = false
	SoundManager.play("click")
	card_chosen.emit(index)


func _index_for_key(keycode: int) -> int:
	match keycode:
		KEY_1, KEY_KP_1:
			return 0
		KEY_2, KEY_KP_2:
			return 1
		KEY_3, KEY_KP_3:
			return 2
	return -1


func _card_label(index: int, label_name: StringName) -> Label:
	return _cards[index].get_node(^"Margin/VBox").get_node(NodePath(String(label_name))) as Label
