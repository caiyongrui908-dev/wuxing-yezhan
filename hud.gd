extends CanvasLayer
## HUD：顶部全宽经验条 + 左上角血条 / 等级 + 技能栏 + 右上角读数（时间 / 击杀），
## 左下角小字显示场上敌人数量。只读，不改游戏状态。

## 技能显示名 / 技能位上限从数据表取，不在 HUD 里写死。
const Skills = preload("res://data/skills.gd")

## P10：玩家受击屏幕红闪时长（秒）与全屏 ColorRect 的 shader 强度上限。
const DAMAGE_FLASH_DURATION: float = 0.15
const DAMAGE_FLASH_MAX_INTENSITY: float = 1.0

## P11：融合提示字总时长 / 淡入 / 淡出（秒）。
const FUSION_BANNER_DURATION: float = 1.55
const FUSION_BANNER_FADE_IN: float = 0.18
const FUSION_BANNER_FADE_OUT: float = 0.38
## P13 BOSS 出场警告：15:00 前 3 秒屏幕边缘红光闪烁 + 大字。
const BOSS_WARNING_START: float = 897.0
const BOSS_WARNING_DURATION: float = 3.0
const BOSS_WARNING_FLASH_INTERVAL: float = 0.28

## P16 夜相换相大字：停留 2.5 秒后淡出。
const PHASE_BANNER_HOLD: float = 2.0
const PHASE_BANNER_FADE: float = 0.5
const PHASE_BANNER_TOTAL: float = 2.5

@onready var _exp_bar: ProgressBar = $ExpBar
@onready var _exp_label: Label = $ExpBar/Value
@onready var _health_bar: ProgressBar = $Health
@onready var _health_label: Label = $Health/Value
@onready var _shield_bar: ProgressBar = $Shield
@onready var _shield_label: Label = $Shield/Value
@onready var _boss_name_label: Label = $BossName
@onready var _boss_bar: ProgressBar = $BossBar
@onready var _boss_value_label: Label = $BossBar/Value
@onready var _level_label: Label = $LevelLabel
@onready var _skill_label: Label = $SkillLabel
@onready var _fusion_label: Label = $FusionLabel
@onready var _stats_label: Label = $StatsLabel
@onready var _enemy_label: Label = $EnemyLabel
@onready var _damage_flash: ColorRect = $DamageFlash
@onready var _fusion_banner: Label = $FusionBanner
@onready var _boss_warning_label: Label = $BossWarningLabel
@onready var _dash_bar: ProgressBar = $DashBar
@onready var _ultimate_bar: ProgressBar = $UltimateBar

## P16 夜相：当前相小字 + 换相大字（代码创建，不依赖 .tscn）。
var _phase_label: Label = null
var _phase_banner: Label = null
var _phase_banner_left: float = 0.0

var _player: Node = null
## P20 2P 引用（双人模式）。
var _player2: Node = null
## P20 2P 血条（代码创建，双人模式才可见）。
var _health2_bar: ProgressBar = null
var _health2_label: Label = null
var _spawner: Node = null
var _skill_manager: Node = null
var _boss: Node = null

var _damage_flash_left: float = 0.0
var _damage_flash_material: ShaderMaterial = null
var _fusion_signal_source: Node = null
var _fusion_banner_left: float = 0.0
var _boss_warning_triggered: bool = false


func _ready() -> void:
	_spawner = get_node_or_null(^"../Spawner")
	_resolve_player()

	_damage_flash_material = _damage_flash.material as ShaderMaterial
	_damage_flash.visible = false
	_set_damage_flash_intensity(0.0)

	# 监听玩家血量信号：死亡瞬间（暂停前）血条也能立刻归零，不会停在残血
	if _player != null and _player.has_signal(&"health_changed"):
		_player.health_changed.connect(_on_health_changed)

	# P10：只有真正掉血才红闪；玩家死亡时立刻收起，避免暂停后停在红屏。
	if _player != null and _player.has_signal(&"damaged"):
		_player.damaged.connect(_on_player_damaged)
	if _player != null and _player.has_signal(&"died"):
		_player.died.connect(_on_player_died)
	# P11：金钟罩盾条。
	if _player != null and _player.has_signal(&"shield_changed"):
		_player.shield_changed.connect(_on_shield_changed)

	# P14：冲刺冷却 / 大招能量。
	if _player != null and _player.has_signal(&"dash_changed"):
		_player.dash_changed.connect(_on_dash_changed)
	if _player != null and _player.has_signal(&"ultimate_changed"):
		_player.ultimate_changed.connect(_on_ultimate_changed)

	# P11：融合解锁提示字。
	_connect_fusion_signal(_resolve_skill_manager())

	# 监听经验信号：升级面板会立刻暂停整棵树，_process 停了也能第一时间刷新经验条 / 等级
	if Game.instance != null:
		Game.instance.exp_changed.connect(_on_exp_changed)
		# P16 夜相换相大字。
		Game.instance.night_phase_changed.connect(_on_night_phase_changed)

	_setup_phase_ui()

	# P20 双人模式：更新操作提示文字。
	if Game.is_coop():
		var info: Label = get_node_or_null(^"InfoLabel") as Label
		if info != null:
			info.text = "1P: WASD 移动 · Shift 冲刺 · 空格 五行爆发　　2P: 方向键移动 · 右Shift 冲刺 · 回车 五行爆发"

	_update_health()
	_update_shield()
	_update_boss()
	_update_progress()
	_update_skills()
	_update_fusions()
	_update_stats()

	# P20 双人模式：创建 2P 血条。
	if Game.is_coop():
		_create_health_bar_2p()


func _process(delta: float) -> void:
	_tick_damage_flash(delta)
	_tick_fusion_banner(delta)
	_tick_boss_warning(delta)
	_tick_phase_banner(delta)
	_update_health()
	_update_shield()
	_update_boss()
	_update_progress()
	_update_skills()
	_update_fusions()
	_update_stats()
	_update_dash()
	_update_ultimate()


## 血条 + 数值：每帧直接读玩家 hp，永远和真实血量一致。
func _update_health() -> void:
	_resolve_player()

	if _player == null or not ("hp" in _player) or not ("max_hp" in _player):
		_apply_health(0.0, 100.0)
		_health_label.text = "-- / --"
		return

	_apply_health(_player.hp, _player.max_hp)


func _on_health_changed(hp: float, max_hp: float) -> void:
	_apply_health(hp, max_hp)


func _apply_health(hp: float, max_hp: float) -> void:
	if max_hp <= 0.0:
		return

	_health_bar.max_value = max_hp
	_health_bar.value = hp
	_health_label.text = "%d / %d" % [ceili(hp), int(max_hp)]

	# P20 双人模式：同时更新 2P 血条。
	if Game.is_coop():
		_update_health_2p()


# ------------------------------------------------------------------ P20 2P 血条

## 代码创建 2P 血条（紧贴 1P 血条下方）。
func _create_health_bar_2p() -> void:
	if _health2_bar != null:
		return

	# 复用 _health_bar 的样式
	_health2_bar = ProgressBar.new()
	_health2_bar.name = "Health2"
	_health2_bar.offset_left = 24.0
	_health2_bar.offset_top = 58.0
	_health2_bar.offset_right = 304.0
	_health2_bar.offset_bottom = 86.0
	_health2_bar.show_percentage = false
	_health2_bar.add_theme_stylebox_override(&"background", _health_bar.get_theme_stylebox(&"background"))
	_health2_bar.add_theme_stylebox_override(&"fill", _health_bar.get_theme_stylebox(&"fill"))
	add_child(_health2_bar)

	_health2_label = Label.new()
	_health2_label.name = "Health2Value"
	_health2_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_health2_label.add_theme_font_override(&"font", _health_label.get_theme_font(&"font"))
	_health2_label.add_theme_font_size_override(&"font_size", 14)
	_health2_label.add_theme_color_override(&"font_color", Color(0.72, 0.82, 1.0, 1.0))
	_health2_label.add_theme_color_override(&"font_outline_color", Color(0.04, 0.04, 0.12, 0.9))
	_health2_label.add_theme_constant_override(&"outline_size", 5)
	_health2_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_health2_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_health2_label.text = "2P 100 / 100"
	_health2_bar.add_child(_health2_label)

	_update_health_2p()


func _update_health_2p() -> void:
	if _health2_bar == null:
		return

	if _player2 == null or not is_instance_valid(_player2):
		_player2 = _find_player2()

	if _player2 == null or not ("hp" in _player2) or not ("max_hp" in _player2):
		_health2_bar.visible = false
		return

	var hp_val := float(_player2.hp)
	var max_val := float(_player2.max_hp)
	if max_val <= 0.0:
		_health2_bar.visible = false
		return

	_health2_bar.visible = true
	_health2_bar.max_value = max_val
	_health2_bar.value = hp_val
	_health2_label.text = "2P %d / %d" % [ceili(hp_val), int(max_val)]


## P20：在 player 组中找不是 1P 的那个。
func _find_player2() -> Node:
	var players := get_tree().get_nodes_in_group(&"player")
	for p in players:
		if is_instance_valid(p) and p != _player:
			return p
	return null


# ------------------------------------------------------------------ 金钟罩盾条

## 有盾才显示；盾条数值直接读玩家，护盾被打空 / 到期会自动隐藏。
func _update_shield() -> void:
	_resolve_player()
	if _player == null or not _player.has_method(&"get_shield_max"):
		_shield_bar.visible = false
		return

	var shield := float(_player.call(&"get_shield_hp"))
	var max_shield := float(_player.call(&"get_shield_max"))
	if shield <= 0.0 or max_shield <= 0.0:
		_shield_bar.visible = false
		return

	_shield_bar.visible = true
	_shield_bar.max_value = max_shield
	_shield_bar.value = shield
	_shield_label.text = "护盾 %d / %d" % [ceili(shield), ceili(max_shield)]


## 玩家护盾变化（金钟罩获得 / 被打 / 到期）时立刻刷新，不依赖本轮 _process。
func _on_shield_changed(_shield: float, _max_shield: float) -> void:
	_update_shield()


# ------------------------------------------------------------------ BOSS 血条

## BOSS 存活时显示顶部血条；未生成 / 已击杀时整组隐藏。
func _update_boss() -> void:
	if _boss == null or not is_instance_valid(_boss) or not bool(_boss.get("is_alive")):
		_boss = get_tree().get_first_node_in_group(&"boss")
	if _boss == null or not is_instance_valid(_boss) or not bool(_boss.get("is_alive")):
		_boss_name_label.visible = false
		_boss_bar.visible = false
		return

	var max_hp := float(_boss.get("max_hp"))
	var hp := float(_boss.get("hp"))
	_boss_name_label.visible = true
	_boss_bar.visible = true
	_boss_bar.max_value = maxf(max_hp, 1.0)
	_boss_bar.value = clampf(hp, 0.0, maxf(max_hp, 1.0))
	_boss_value_label.text = "%d / %d" % [ceili(hp), int(max_hp)]


## BOSS 血条是否可见 / 当前数值（自检 / 调试用）。
func is_boss_bar_visible() -> bool:
	return _boss_bar.visible


func get_boss_bar_value() -> float:
	return _boss_bar.value


func get_boss_bar_max_value() -> float:
	return _boss_bar.max_value


# ------------------------------------------------------------------ 受击红闪

## 玩家真正掉血：立刻把边缘红闪拉满，之后逐帧淡出。
func _on_player_damaged(_amount: float) -> void:
	_damage_flash_left = DAMAGE_FLASH_DURATION
	_damage_flash.visible = true
	_set_damage_flash_intensity(DAMAGE_FLASH_MAX_INTENSITY)


## 0.15 秒线性淡出；归零后隐藏整块 ColorRect，平时不产生绘制开销。
func _tick_damage_flash(delta: float) -> void:
	if _damage_flash_left <= 0.0:
		return

	_damage_flash_left = maxf(_damage_flash_left - delta, 0.0)
	var ratio := _damage_flash_left / DAMAGE_FLASH_DURATION
	_set_damage_flash_intensity(ratio)

	if _damage_flash_left <= 0.0:
		_damage_flash.visible = false


## 玩家死亡瞬间（暂停前）收起红闪，避免结算界面下面压着一层红屏。
func _on_player_died() -> void:
	_damage_flash_left = 0.0
	_set_damage_flash_intensity(0.0)
	_damage_flash.visible = false


func _set_damage_flash_intensity(intensity: float) -> void:
	if _damage_flash_material != null:
		_damage_flash_material.set_shader_parameter(
			"intensity", clampf(intensity, 0.0, DAMAGE_FLASH_MAX_INTENSITY)
		)


## 当前红闪强度 0~1（自检 / 调试用）。
func get_damage_flash_intensity() -> float:
	return clampf(_damage_flash_left / DAMAGE_FLASH_DURATION, 0.0, 1.0)


## 顶部经验条 + 血条下方等级：每帧直接读 Game 的等级 / 经验，永远和真实进度一致。
func _update_progress() -> void:
	var level := Game.get_level()
	var required := maxi(Game.get_exp_required(), 1)
	var exp := Game.get_exp()

	_exp_bar.max_value = required
	_exp_bar.value = exp
	_exp_label.text = "经验 %d / %d" % [exp, required]
	_level_label.text = "Lv.%d" % level


## 经验 / 等级变化信号：暂停状态下也能立刻刷新（信号是同步调用，不依赖 _process）。
func _on_exp_changed(_level: int, _exp: int, _required: int) -> void:
	_update_progress()


## 技能栏：固定显示 MAX_SKILL_SLOTS 个位置，已解锁的写「名字 Lv.N」，其余写「空」。
## 升级面板 / 新技能解锁后每帧自动刷新，不需要额外信号。
func _update_skills() -> void:
	var manager := _resolve_skill_manager()
	var slots := Skills.MAX_SKILL_SLOTS
	var ids: Array = []

	if manager != null:
		if manager.has_method(&"get_max_skill_slots"):
			slots = int(manager.get_max_skill_slots())
		if manager.has_method(&"get_skill_ids"):
			ids = manager.get_skill_ids()

	var parts := PackedStringArray()
	for i in slots:
		if i >= ids.size():
			parts.append("空")
			continue

		var skill_id: StringName = ids[i]
		var level := 0
		if manager != null and manager.has_method(&"get_skill_level"):
			level = int(manager.get_skill_level(skill_id))
		parts.append("%s Lv.%d" % [Skills.skill_name(skill_id), level])

	_skill_label.text = "技能 %d/%d　%s" % [ids.size(), slots, "　".join(parts)]


## 融合栏：已解锁融合显示成金色一行；没有融合时隐藏。
func _update_fusions() -> void:
	var manager := _resolve_skill_manager()
	_connect_fusion_signal(manager)

	if manager == null or not manager.has_method(&"get_fusion_names"):
		_fusion_label.visible = false
		return

	var names: Array = manager.get_fusion_names()
	if names.is_empty():
		_fusion_label.visible = false
		return

	_fusion_label.visible = true
	_fusion_label.text = "融合　%s" % "　".join(names)


## 连接 SkillManager.fusion_triggered；只连一次，节点换掉时重新连。
func _connect_fusion_signal(manager: Node) -> void:
	if manager == _fusion_signal_source:
		return

	if _fusion_signal_source != null and is_instance_valid(_fusion_signal_source):
		if _fusion_signal_source.has_signal(&"fusion_triggered"):
			_fusion_signal_source.fusion_triggered.disconnect(_on_fusion_triggered)

	_fusion_signal_source = null
	if manager == null or not manager.has_signal(&"fusion_triggered"):
		return

	manager.fusion_triggered.connect(_on_fusion_triggered)
	_fusion_signal_source = manager


## 融合解锁：屏幕中央闪一行「融合！XXX」，淡入 → 停留 → 淡出。
func _on_fusion_triggered(display_name: String) -> void:
	_fusion_banner.text = "融合！%s" % display_name
	_fusion_banner.visible = true
	_fusion_banner.modulate.a = 0.0
	_fusion_banner_left = FUSION_BANNER_DURATION


func _tick_fusion_banner(delta: float) -> void:
	if _fusion_banner_left <= 0.0:
		return

	_fusion_banner_left = maxf(_fusion_banner_left - delta, 0.0)
	var elapsed := FUSION_BANNER_DURATION - _fusion_banner_left
	var alpha := 1.0
	if elapsed < FUSION_BANNER_FADE_IN:
		alpha = elapsed / FUSION_BANNER_FADE_IN
	if _fusion_banner_left < FUSION_BANNER_FADE_OUT:
		alpha = minf(alpha, _fusion_banner_left / FUSION_BANNER_FADE_OUT)

	_fusion_banner.modulate.a = clampf(alpha, 0.0, 1.0)
	if _fusion_banner_left <= 0.0:
		_fusion_banner.visible = false


## 融合提示字当前文本（自检 / 调试用）。
func get_fusion_banner_text() -> String:
	return _fusion_banner.text


## 融合提示字是否正在显示（自检 / 调试用）。
func is_fusion_banner_visible() -> bool:
	return _fusion_banner.visible and _fusion_banner_left > 0.0


# ------------------------------------------------------------------ BOSS 出场警告

## P13：15:00 前三秒屏幕边缘红光闪烁 + 大字「夜魇王降临」。
func _tick_boss_warning(_delta: float) -> void:
	if _boss_warning_triggered:
		return

	var elapsed := Game.get_elapsed()
	if elapsed < BOSS_WARNING_START:
		return
	if elapsed >= BOSS_WARNING_START + BOSS_WARNING_DURATION:
		# 警告结束：收掉闪烁和文字
		_boss_warning_label.visible = false
		_set_damage_flash_intensity(0.0)
		_damage_flash.visible = false
		_boss_warning_triggered = true
		return

	# 警告进行中：大字淡入 → 闪烁
	var warn_t := (elapsed - BOSS_WARNING_START) / BOSS_WARNING_DURATION
	_boss_warning_label.visible = true
	_boss_warning_label.modulate.a = clampf(warn_t * 3.0, 0.0, 1.0)

	# 边缘红光闪烁
	var flash_phase := fmod(elapsed, BOSS_WARNING_FLASH_INTERVAL * 2.0)
	var flash_intensity := 0.75
	if flash_phase > BOSS_WARNING_FLASH_INTERVAL:
		flash_intensity = 0.12
	_damage_flash.visible = true
	_set_damage_flash_intensity(flash_intensity)


## 盾条当前是否可见 / 数值（自检 / 调试用）。
func is_shield_bar_visible() -> bool:
	return _shield_bar.visible


func get_shield_bar_value() -> float:
	return _shield_bar.value


## 右上角：存活时间 + 击杀数。左下角：场上敌人数量。
func _update_stats() -> void:
	_stats_label.text = "时间 %s    击杀 %d" % [Game.format_time(Game.get_elapsed()), Game.get_kills()]
	_enemy_label.text = "场上敌人 %d" % _alive_count()


func _resolve_player() -> void:
	if _player != null and is_instance_valid(_player):
		return
	_player = get_tree().get_first_node_in_group(&"player")


## 玩家身上的技能管理器（缓存，玩家重载后重新找）。
func _resolve_skill_manager() -> Node:
	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		_skill_manager = null
		return null
	if _skill_manager != null and is_instance_valid(_skill_manager) and _skill_manager.get_parent() == player:
		return _skill_manager
	_skill_manager = player.get_node_or_null(^"SkillManager")
	return _skill_manager


func _alive_count() -> int:
	if _spawner != null and _spawner.has_method(&"get_alive_count"):
		return _spawner.get_alive_count()
	return 0


# ------------------------------------------------------------------ P14 冲刺冷却条

func _on_dash_changed(cooldown_left: float, cooldown_max: float) -> void:
	_update_dash()


func _update_dash() -> void:
	_resolve_player()
	if _player == null:
		_dash_bar.value = 0.0
		return

	var left: float
	var max_cd: float
	if _player.has_method(&"get_dash_cooldown_left"):
		left = float(_player.get_dash_cooldown_left())
		max_cd = float(_player.get_dash_cooldown_max())
	else:
		return

	_dash_bar.max_value = maxf(max_cd, 0.01)
	_dash_bar.value = maxf(max_cd - left, 0.0)


# ------------------------------------------------------------------ P14 大招能量条

func _on_ultimate_changed(_energy: int, _max_energy: int) -> void:
	_update_ultimate()


func _update_ultimate() -> void:
	_resolve_player()
	if _player == null:
		_ultimate_bar.value = 0.0
		return

	var energy: int
	var max_e: int
	if _player.has_method(&"get_ultimate_energy"):
		energy = int(_player.get_ultimate_energy())
		max_e = int(_player.get_ultimate_max_energy())
	else:
		return

	_ultimate_bar.max_value = maxf(max_e, 1.0)
	_ultimate_bar.value = energy
	# 攒满时发光提示：状态条颜色变亮
	var full := energy >= max_e
	if full:
		_ultimate_bar.modulate = Color(1.3, 1.2, 0.7, 1.0)
	else:
		_ultimate_bar.modulate = Color(1.0, 1.0, 1.0, 1.0)


# ------------------------------------------------------------------ P16 夜相 UI

## 代码创建相名小字与换相大字，不依赖 .tscn 改动。
func _setup_phase_ui() -> void:
	# 当前相小字：顶部居中偏下（经验条 / 大招条下方）。
	_phase_label = Label.new()
	_phase_label.name = "PhaseLabel"
	_phase_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_label.anchor_left = 0.5
	_phase_label.anchor_right = 0.5
	_phase_label.offset_left = -220.0
	_phase_label.offset_right = 220.0
	_phase_label.offset_top = 34.0
	_phase_label.offset_bottom = 56.0
	_phase_label.add_theme_font_size_override(&"font_size", 16)
	_phase_label.add_theme_color_override(&"font_color", Color(0.72, 0.82, 0.95, 0.9))
	_phase_label.add_theme_color_override(&"font_outline_color", Color(0.02, 0.04, 0.10, 0.9))
	_phase_label.add_theme_constant_override(&"outline_size", 4)
	add_child(_phase_label)

	# 换相大字：屏幕中央偏下，淡出，不挡操作。
	_phase_banner = Label.new()
	_phase_banner.name = "PhaseBanner"
	_phase_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phase_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_phase_banner.anchor_left = 0.5
	_phase_banner.anchor_right = 0.5
	_phase_banner.anchor_top = 0.5
	_phase_banner.anchor_bottom = 0.5
	_phase_banner.offset_left = -420.0
	_phase_banner.offset_right = 420.0
	_phase_banner.offset_top = 70.0
	_phase_banner.offset_bottom = 140.0
	_phase_banner.add_theme_font_size_override(&"font_size", 40)
	_phase_banner.add_theme_color_override(&"font_color", Color(0.86, 0.92, 1.0, 1.0))
	_phase_banner.add_theme_color_override(&"font_outline_color", Color(0.02, 0.03, 0.08, 0.98))
	_phase_banner.add_theme_constant_override(&"outline_size", 9)
	_phase_banner.visible = false
	add_child(_phase_banner)

	_update_phase_label()
	# 开局也播一次当前相大字，让玩家知道从「子时」开始。
	if Game.instance != null:
		var names: Array = Game.instance.get_phase_names()
		var idx: int = Game.instance.get_phase_index()
		if idx >= 0 and idx < names.size():
			_phase_banner.text = String(names[idx])
			_phase_banner.modulate.a = 1.0
			_phase_banner.visible = true
			_phase_banner_left = PHASE_BANNER_TOTAL


## 换相：刷新小字 + 弹出中央大字（停留 2.5 秒淡出）。
func _on_night_phase_changed(_new_index: int, phase_name: String) -> void:
	_update_phase_label()
	if _phase_banner != null:
		_phase_banner.text = phase_name
		_phase_banner.modulate.a = 1.0
		_phase_banner.visible = true
	_phase_banner_left = PHASE_BANNER_TOTAL


## 每帧：刷新当前相小字；推进大字淡出。
func _tick_phase_banner(delta: float) -> void:
	_update_phase_label()
	if _phase_banner_left <= 0.0 or _phase_banner == null:
		return
	_phase_banner_left -= delta
	if _phase_banner_left <= 0.0:
		_phase_banner.visible = false
		return
	var t := PHASE_BANNER_TOTAL - _phase_banner_left
	if t > PHASE_BANNER_HOLD:
		var fade_k := (t - PHASE_BANNER_HOLD) / PHASE_BANNER_FADE
		_phase_banner.modulate.a = clampf(1.0 - fade_k, 0.0, 1.0)


## 小字显示当前相名（Game 不存在时隐藏）。
func _update_phase_label() -> void:
	if _phase_label == null:
		return
	if Game.instance == null:
		_phase_label.text = ""
		return
	var idx: int = Game.instance.get_phase_index()
	var names: Array = Game.instance.get_phase_names()
	if idx >= 0 and idx < names.size():
		_phase_label.text = String(names[idx])
	else:
		_phase_label.text = ""
