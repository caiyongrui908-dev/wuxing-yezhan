extends CanvasLayer
## 结算面板：同时服务于「玩家死亡」与「BOSS 击杀胜利」。
##
## - 死亡：显示存活时间 / 等级 / 击杀数 + 「重新开始」「返回主菜单」
## - 胜利：显示用时 / 等级 / 击杀数 + 「无尽模式」「返回主菜单」
##
## 节点的 process_mode 设为 ALWAYS（在场景里设），这样 get_tree().paused = true 之后按钮依然能点。
## 按钮本身不直接改 Game 状态，只发信号，由 game.gd 统一处理暂停 / 无尽 / 场景切换。

signal endless_requested
signal menu_requested

@onready var _title_label: Label = $Root/Panel/Margin/VBox/TitleLabel
@onready var _time_label: Label = $Root/Panel/Margin/VBox/TimeLabel
@onready var _level_label: Label = $Root/Panel/Margin/VBox/LevelLabel
@onready var _kills_label: Label = $Root/Panel/Margin/VBox/KillsLabel
@onready var _restart_button: Button = $Root/Panel/Margin/VBox/RestartButton
@onready var _endless_button: Button = $Root/Panel/Margin/VBox/EndlessButton
@onready var _menu_button: Button = $Root/Panel/Margin/VBox/MenuButton
@onready var _spirit_label: Label = $Root/Panel/Margin/VBox/SpiritLabel

## 面板是否已经弹出。
var is_shown: bool = false
## 当前显示的是否是胜利结算。
var _victory: bool = false


func _ready() -> void:
	visible = false
	is_shown = false
	_victory = false
	_restart_button.pressed.connect(_on_restart_pressed)
	_endless_button.pressed.connect(_on_endless_pressed)
	_menu_button.pressed.connect(_on_menu_pressed)


## 玩家死亡结算（game.gd 调用）。
func show_result(elapsed: float, level_value: int, kills: int, spirit_earned: int = 0) -> void:
	_victory = false
	if Game.is_coop():
		_title_label.text = "全军覆没"
	else:
		_title_label.text = "游戏结束"
	_title_label.add_theme_color_override("font_color", Color(0.95, 0.45, 0.42, 1.0))
	_title_label.add_theme_font_size_override("font_size", 42)
	_time_label.text = "存活时间    %s" % Game.format_time(elapsed)
	_time_label.add_theme_font_size_override("font_size", 30)
	_level_label.text = "等级    Lv.%d" % level_value
	_level_label.add_theme_font_size_override("font_size", 34)
	_kills_label.text = "击杀数    %d" % kills
	_kills_label.add_theme_font_size_override("font_size", 30)
	_update_spirit_label(spirit_earned)
	_restart_button.visible = true
	_endless_button.visible = false
	_menu_button.visible = true
	is_shown = true
	visible = true
	_restart_button.grab_focus()


## BOSS 击杀胜利结算（game.gd 调用）。
func show_victory(elapsed: float, level_value: int, kills: int, spirit_earned: int = 0) -> void:
	_victory = true
	_title_label.text = "胜利！"
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.32, 1.0))
	_title_label.add_theme_font_size_override("font_size", 48)
	_time_label.text = "用时    %s" % Game.format_time(elapsed)
	_time_label.add_theme_font_size_override("font_size", 30)
	_level_label.text = "等级    Lv.%d" % level_value
	_level_label.add_theme_font_size_override("font_size", 34)
	_kills_label.text = "击杀数    %d" % kills
	_kills_label.add_theme_font_size_override("font_size", 30)
	_update_spirit_label(spirit_earned)
	_restart_button.visible = false
	_endless_button.visible = true
	_menu_button.visible = true
	is_shown = true
	visible = true
	_endless_button.grab_focus()


func hide_panel() -> void:
	is_shown = false
	visible = false


func _on_restart_pressed() -> void:
	SoundManager.play("click")
	# 先解除暂停，再重载当前场景 → 全新一局（Game / 刷怪 / HUD 全部重建）
	get_tree().paused = false
	var err := get_tree().reload_current_scene()
	if err != OK:
		push_error("[DeathScreen] 重新开始失败，错误码 %d" % err)


func _on_endless_pressed() -> void:
	SoundManager.play("click")
	endless_requested.emit()


func _on_menu_pressed() -> void:
	SoundManager.play("click")
	menu_requested.emit()


# ------------------------------------------------------------------ 自检查询

func is_victory_result() -> bool:
	return _victory


func get_title_text() -> String:
	return _title_label.text


func get_time_text() -> String:
	return _time_label.text


func get_level_text() -> String:
	return _level_label.text


func get_kills_text() -> String:
	return _kills_label.text


func is_endless_button_visible() -> bool:
	return _endless_button.visible


func is_restart_button_visible() -> bool:
	return _restart_button.visible


# ------------------------------------------------------------------ P19 灵石显示

func _update_spirit_label(spirit_earned: int) -> void:
	var total := 0
	# 从存档读当前余额
	if Engine.get_main_loop() != null:
		var save_path := "user://save.cfg"
		var cfg := ConfigFile.new()
		if cfg.load(save_path) == OK:
			total = maxi(int(cfg.get_value("growth", "spirit_stones", 0)), 0)

	_spirit_label.text = "灵石 +%d（余额 %d）" % [maxi(spirit_earned, 0), total]

