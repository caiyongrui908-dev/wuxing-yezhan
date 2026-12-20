extends Control
## P12 主菜单：显示最高纪录（最长存活 / 最高等级），开始游戏或退出。
##
## 纪录由 save_manager.gd 读写 user://save.cfg；本场景每次进入都会重新读盘，
## 因此从结算面板「返回主菜单」后能立刻看到本局刷新的纪录，重启游戏也保留。
##
## 「玩法说明」面板（HelpOverlay）有两个入口：
##   1. 主菜单「玩法说明」按钮 —— 随时查看，按钮为「返回主菜单」；
##   2. 首次点「开始游戏」 —— 先看说明，按钮为「知道了，开始」。
## 首次开局看过之后，save.cfg 的 ui/intro_seen 置为 true，之后直接开局。

const SaveManager = preload("res://save_manager.gd")
const Upgrades = preload("res://data/upgrades.gd")

## 存档路径。自检会改成临时文件，正常游戏用 user://save.cfg。
var save_path: String = SaveManager.SAVE_PATH

## 当前说明面板是否由「开始游戏」触发（true 时关闭面板 = 真正开局）。
var _start_after_help: bool = false

## P20 双人模式开关。
var _coop_mode: bool = false

@onready var _best_time_label: Label = $Root/Panel/Margin/VBox/BestTimeLabel
@onready var _best_level_label: Label = $Root/Panel/Margin/VBox/BestLevelLabel
@onready var _start_button: Button = $Root/Panel/Margin/VBox/StartButton
@onready var _help_button: Button = $Root/Panel/Margin/VBox/HelpButton
@onready var _quit_button: Button = $Root/Panel/Margin/VBox/QuitButton
## P20 双人模式按钮（代码创建）。
var _coop_button: Button = null
@onready var _help_overlay: Control = $HelpOverlay
@onready var _help_close_button: Button = $HelpOverlay/Panel/Margin/VBox/HelpCloseButton

## P19 修炼界面。
@onready var _train_button: Button = $Root/Panel/Margin/VBox/TrainButton
@onready var _train_overlay: Control = $TrainOverlay
@onready var _train_balance: Label = $TrainOverlay/Panel/Margin/VBox/BalanceLabel
@onready var _train_close: Button = $TrainOverlay/Panel/Margin/VBox/TrainCloseButton
@onready var _buy_sword: Button = $TrainOverlay/Panel/Margin/VBox/SwordBuy
@onready var _buy_physique: Button = $TrainOverlay/Panel/Margin/VBox/PhysiqueBuy
@onready var _buy_gale: Button = $TrainOverlay/Panel/Margin/VBox/GaleBuy
@onready var _buy_wisdom: Button = $TrainOverlay/Panel/Margin/VBox/WisdomBuy
@onready var _row_sword: Label = $TrainOverlay/Panel/Margin/VBox/SwordRow
@onready var _row_physique: Label = $TrainOverlay/Panel/Margin/VBox/PhysiqueRow
@onready var _row_gale: Label = $TrainOverlay/Panel/Margin/VBox/GaleRow
@onready var _row_wisdom: Label = $TrainOverlay/Panel/Margin/VBox/WisdomRow


func _ready() -> void:
	get_tree().paused = false
	_refresh_records()
	_help_overlay.visible = false
	_start_after_help = false
	_start_button.pressed.connect(_on_start_pressed)
	_help_button.pressed.connect(_on_help_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_help_close_button.pressed.connect(_on_help_close_pressed)
	_train_button.pressed.connect(_on_train_pressed)
	_train_close.pressed.connect(_on_train_close_pressed)
	_buy_sword.pressed.connect(func(): _on_buy_upgrade(Upgrades.ID_SWORD_QI))
	_buy_physique.pressed.connect(func(): _on_buy_upgrade(Upgrades.ID_PHYSIQUE))
	_buy_gale.pressed.connect(func(): _on_buy_upgrade(Upgrades.ID_GALE))
	_buy_wisdom.pressed.connect(func(): _on_buy_upgrade(Upgrades.ID_WISDOM))
	# P20：创建双人模式开关按钮。
	_create_coop_button()
	_start_button.grab_focus()


## P20：在 VBox 中「开始游戏」和「玩法说明」之间插入双人模式按钮。
func _create_coop_button() -> void:
	_coop_button = Button.new()
	_coop_button.name = "CoopButton"
	_coop_button.custom_minimum_size = Vector2(0, 50)
	_coop_button.add_theme_font_override(&"font", _start_button.get_theme_font(&"font"))
	_coop_button.add_theme_font_size_override(&"font_size", 20)
	_coop_button.add_theme_stylebox_override(&"normal", _start_button.get_theme_stylebox(&"normal"))
	_coop_button.add_theme_stylebox_override(&"hover", _start_button.get_theme_stylebox(&"hover"))
	_coop_button.add_theme_stylebox_override(&"pressed", _start_button.get_theme_stylebox(&"pressed"))
	_coop_button.pressed.connect(_on_coop_toggled)
	_refresh_coop_button()

	# 插到「开始游戏」和「玩法说明」之间。
	var vbox: VBoxContainer = _start_button.get_parent() as VBoxContainer
	if vbox != null:
		# 找到开始按钮的 index，在它后面插入。
		var idx := _start_button.get_index()
		vbox.add_child(_coop_button)
		vbox.move_child(_coop_button, idx + 1)


func _refresh_coop_button() -> void:
	if _coop_button == null:
		return
	_coop_button.text = "双人模式：开" if _coop_mode else "双人模式：关"


func _on_coop_toggled() -> void:
	SoundManager.play("click")
	_coop_mode = not _coop_mode
	_refresh_coop_button()


func _refresh_records() -> Dictionary:
	var records := SaveManager.load_records(save_path)
	_best_time_label.text = "最长存活    %s" % SaveManager.format_time(float(records["best_time"]))
	_best_level_label.text = "最高等级    Lv.%d" % maxi(int(records["best_level"]), 1)
	return records


func _on_start_pressed() -> void:
	SoundManager.play("click")
	if SaveManager.load_intro_seen(save_path):
		_begin_game()
		return
	# 第一次开局：先看玩法说明，点「知道了，开始」才进游戏。
	_open_help(true)


func _on_help_pressed() -> void:
	SoundManager.play("click")
	_open_help(false)


func _on_quit_pressed() -> void:
	SoundManager.play("click")
	get_tree().quit()


## 打开说明面板。starting 为 true 表示这是首次开局的拦截，关闭面板即开局。
func _open_help(starting: bool) -> void:
	_start_after_help = starting
	_help_close_button.text = "知道了，开始" if starting else "返回主菜单"
	_help_overlay.visible = true
	_help_close_button.grab_focus()


func _close_help() -> void:
	_start_after_help = false
	_help_overlay.visible = false
	_start_button.grab_focus()


func _on_help_close_pressed() -> void:
	SoundManager.play("click")
	if _start_after_help:
		_mark_intro_seen()
		_help_overlay.visible = false
		_start_after_help = false
		_begin_game()
	else:
		_close_help()


## 记下「已看过首次开局说明」；写盘失败只提示，不阻止开局。
func _mark_intro_seen() -> void:
	var err := SaveManager.save_intro_seen(save_path)
	if err != OK:
		push_warning("[Menu] 写入玩法说明标记失败：%s（错误码 %d）" % [save_path, err])


func _begin_game() -> void:
	get_tree().paused = false
	# P20：传递双人模式标志到 Game。
	Game.coop_mode = _coop_mode
	var err := get_tree().change_scene_to_file("res://main.tscn")
	if err != OK:
		push_error("[Menu] 开始游戏失败，错误码 %d" % err)


## 说明面板打开时按 Esc / 手柄 B 关闭（首次开局那一档等同「返回主菜单」，不会误开局）。
func _unhandled_input(event: InputEvent) -> void:
	if _help_overlay.visible and event.is_action_pressed("ui_cancel"):
		_close_help()
		get_viewport().set_input_as_handled()
	if _train_overlay.visible and event.is_action_pressed("ui_cancel"):
		_on_train_close_pressed()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ 自检查询

func get_best_time_text() -> String:
	return _best_time_label.text


func get_best_level_text() -> String:
	return _best_level_label.text


func is_help_visible() -> bool:
	return _help_overlay.visible


func get_help_close_text() -> String:
	return _help_close_button.text


# ------------------------------------------------------------------ P19 修炼界面

func _on_train_pressed() -> void:
	SoundManager.play("click")
	_refresh_training()
	_train_overlay.visible = true
	_train_close.grab_focus()


func _on_train_close_pressed() -> void:
	SoundManager.play("click")
	_train_overlay.visible = false
	_start_button.grab_focus()


func _refresh_training() -> void:
	var stones := SaveManager.load_spirit_stones(save_path)
	var levels := SaveManager.load_upgrade_levels(save_path)

	_train_balance.text = "灵石余额：%d" % stones

	_update_upgrade_row(_row_sword, _buy_sword, Upgrades.ID_SWORD_QI, stones, int(levels["sword_qi"]))
	_update_upgrade_row(_row_physique, _buy_physique, Upgrades.ID_PHYSIQUE, stones, int(levels["physique"]))
	_update_upgrade_row(_row_gale, _buy_gale, Upgrades.ID_GALE, stones, int(levels["gale"]))
	_update_upgrade_row(_row_wisdom, _buy_wisdom, Upgrades.ID_WISDOM, stones, int(levels["wisdom"]))


func _update_upgrade_row(row: Label, buy: Button, id: StringName, stones: int, level: int) -> void:
	var cfg := Upgrades.config(id)
	var name := str(cfg.get("name", "?"))
	var desc := str(cfg.get("desc", ""))
	if level >= Upgrades.MAX_LEVEL:
		row.text = "%s  Lv.%d/5    %s（已圆满）" % [name, level, desc]
		buy.text = "已圆满"
		buy.disabled = true
	else:
		var price := Upgrades.price_for_level(level)
		row.text = "%s  Lv.%d/5    %s" % [name, level, desc]
		buy.text = "升级（%d 灵石）" % price
		buy.disabled = stones < price


func _on_buy_upgrade(id: StringName) -> void:
	SoundManager.play("click")
	var key: String
	match id:
		Upgrades.ID_SWORD_QI:
			key = SaveManager.KEY_UPGRADE_SWORD_QI
		Upgrades.ID_PHYSIQUE:
			key = SaveManager.KEY_UPGRADE_PHYSIQUE
		Upgrades.ID_GALE:
			key = SaveManager.KEY_UPGRADE_GALE
		Upgrades.ID_WISDOM:
			key = SaveManager.KEY_UPGRADE_WISDOM
		_:
			return

	var level := SaveManager.load_upgrade_level(key, save_path)
	if level >= Upgrades.MAX_LEVEL:
		return

	var price := Upgrades.price_for_level(level)
	var err := SaveManager.purchase_upgrade(key, price, save_path)
	if err == OK:
		print("[Menu] 修炼 %s → Lv.%d" % [Upgrades.config(id)["name"], level + 1])
	_refresh_training()
