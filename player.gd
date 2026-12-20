extends CharacterBody2D
## P13 小道士造型玩家（精灵图版）。
## - 视觉：Sprite2D 使用 daoshi-sprite.png（Q版二头身、极简脸蛋+发髻横簪、深青墨色道袍+袖筒+裤腿鞋）
## - 脚底光晕：颜色随已学元素混合变化
## - 动画：移动浮动+倾斜+精灵弹性缩放；静止呼吸浮动
## - 受击闪白/无敌闪烁通过 modulate 实现（原逻辑不变）
## - 所有玩法逻辑（生命/受伤/护盾/移速/吸附/减伤）与原版完全一致
## - 碰撞体半径保持 18 不变

## 生命值变化时发出（HUD 目前直接读 hp）。
signal health_changed(hp: float, max_hp: float)
## 实际受到伤害时发出（HUD 用它做屏幕红闪）。
signal damaged(amount: float)
## 护盾值变化时发出（金钟罩），HUD 用它刷新盾条。
signal shield_changed(shield: float, max_shield: float)
## 生命归零时发出，game.gd 监听后弹结算面板。
signal died
## P14 冲刺冷却变化 / 大招能量变化（HUD 用）。
signal dash_changed(cooldown_left: float, cooldown_max: float)
signal ultimate_changed(energy: int, max_energy: int)

const Skills = preload("res://data/skills.gd")
const ImpactRingPoolScript = preload("res://impact_ring_pool.gd")

## P13 五行颜色：金/木/水/火/土，光晕用。
const COLOR_METAL: Color = Color(1.0, 0.84, 0.20, 1.0)
const COLOR_WOOD: Color = Color(0.30, 0.78, 0.36, 1.0)
const COLOR_WATER: Color = Color(0.20, 0.56, 0.96, 1.0)
const COLOR_FIRE: Color = Color(0.94, 0.22, 0.18, 1.0)
const COLOR_EARTH: Color = Color(0.64, 0.42, 0.22, 1.0)

## 脚底光晕。
const HALO_RADIUS: float = 28.0
const HALO_CENTER_Y: float = 34.0

## P14 冲刺：Shift 键，位移 180px / 0.15s，CD 2.5s，期间无敌。
const DASH_DISTANCE: float = 180.0
const DASH_DURATION: float = 0.15
const DASH_COOLDOWN: float = 2.5
## P14 大招「五行爆发」：空格键，击杀 50 只充能，全屏冲击波。
const ULTIMATE_MAX_ENERGY: int = 50
const ULTIMATE_BASE_DAMAGE: float = 30.0
const ULTIMATE_DAMAGE_MULT: float = 20.0
const ULTIMATE_RADIUS: float = 450.0
const ULTIMATE_KNOCKBACK_SPEED: float = 600.0

## P20 双人复活：倒地后另一人靠近此距离（px）内开始读条。
const REVIVE_RANGE: float = 60.0
## P20 复活读条时间（秒）。
const REVIVE_TIME: float = 3.0
## 生命上限。
@export var max_hp: float = 100.0
## 每次受伤后的无敌时间（秒）。
@export var invincible_time: float = 0.5
## 移动速度（像素 / 秒）。
@export var move_speed: float = 200.0
## 转向平滑速度。
@export var turn_speed: float = 16.0

## 当前生命值。
var hp: float = 0.0
var is_dead: bool = false

## P20 玩家编号：1=1P（WASD），2=2P（方向键）。
var player_index: int = 1

## P20 倒地等待复活（双人模式）。倒地期间不移动、不受伤害、不被敌人索敌。
var is_down: bool = false
## P20 正在被另一玩家复活：进度 0..1，0 表示未在复活中。
var _revive_progress: float = 0.0

## 吸附半径倍率。
var pickup_radius_multiplier: float = 1.0
## 受伤倍率（土被动）。
var damage_taken_multiplier: float = 1.0

## 金钟罩护盾。
var shield_hp: float = 0.0
var shield_max: float = 0.0
var shield_time_left: float = 0.0
var _shield_phase: float = 0.0

@onready var _visuals: Node2D = $Visuals
@onready var _sprite: Sprite2D = $Visuals/Sprite
@onready var _skill_manager: Node = $SkillManager

## 移动方向（弧度 + 强度）。
var _facing_angle: float = 0.0
var _input_strength: float = 0.0
## 无敌帧剩余时间。
var _invincible_left: float = 0.0
## 动画相位。
var _anim_phase: float = 0.0
## 精灵基础缩放（取自场景 player.tscn，动画只在其基础上做轻微弹性）。
var _sprite_base_scale: Vector2 = Vector2.ONE

## P14 冲刺状态。
var _dash_cooldown_left: float = 0.0
var _is_dashing: bool = false
var _dash_time_left: float = 0.0
var _dash_dir: Vector2 = Vector2.ZERO
var _dash_trail: Array[Vector2] = []
## P14 大招能量。
var _ultimate_energy: int = 0
## P14 大招释放后短暂屏幕闪白计时。
var _ultimate_flash_left: float = 0.0
## P20 双人绳索：相机 zoom≥0.5 保证两人都在画面内的最大允许距离。
const MAX_PLAYER_SEPARATION: float = 2000.0


func _ready() -> void:
	add_to_group(&"player")
	hp = max_hp
	health_changed.emit(hp, max_hp)
	_input_strength = 0.0
	_anim_phase = 0.0
	_sprite_base_scale = _sprite.scale

	# P20：应用 player_index 对应的外观差异。
	_apply_player_index_visuals()


## P20：由 game.gd 在生成 2P 时调用，设置编号并刷新外观。
func set_player_index(idx: int) -> void:
	player_index = clamp(idx, 1, 2)
	_apply_player_index_visuals()


## P20：根据 player_index 调整外观（2P 蓝调 + 头顶标签）。
func _apply_player_index_visuals() -> void:
	if player_index == 1:
		return  # 1P 保持原样

	# 2P：精灵泛蓝 + 头顶 "2P" 标签
	if is_instance_valid(_sprite):
		_sprite.modulate = Color(0.72, 0.78, 1.0, 1.0)

	# 创建头顶 "2P" 标签
	var label: Label = _get_or_create_player_label()
	label.text = "2P"
	label.add_theme_color_override(&"font_color", Color(0.55, 0.75, 1.0, 1.0))
	label.add_theme_color_override(&"font_outline_color", Color(0.02, 0.04, 0.10, 0.9))
	label.visible = true


## P20：创建或获取头顶标签（复用）。
func _get_or_create_player_label() -> Label:
	var label: Label = get_node_or_null(^"PlayerLabel") as Label
	if label != null:
		return label
	label = Label.new()
	label.name = "PlayerLabel"
	label.position = Vector2(-20.0, -80.0)
	label.size = Vector2(40.0, 24.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", 18)
	label.add_theme_constant_override(&"outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label


func _process(delta: float) -> void:
	_tick_invincible(delta)
	_tick_shield(delta)
	# P20 倒地时不减冷却（不能动，保持冷却现状）。
	if not is_down:
		_tick_dash_cooldown(delta)
	_tick_animation(delta)
	_tick_ultimate_flash(delta)
	if not is_down and not is_dead:
		_check_ultimate_input()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	# P20 倒地状态：不能移动/冲刺，但物理帧继续运行（等待复活）。
	if is_down:
		velocity = Vector2.ZERO
		move_and_slide()
		return

	# P14：冲刺期间直接位移，跳过常规移动
	if _is_dashing:
		_dash_time_left -= delta
		if _dash_time_left <= 0.0:
			_end_dash()
		else:
			var dash_speed: float = DASH_DISTANCE / DASH_DURATION
			global_position += _dash_dir * dash_speed * delta
			# 残影记录
			if Engine.get_process_frames() % 2 == 0:
				_dash_trail.push_front(global_position)
				if _dash_trail.size() > 4:
					_dash_trail.pop_back()
		# P20：冲刺中也可以复活队友（保持进度）。
		_tick_revive(delta)
		return

	# P14：检测 Shift 冲刺输入
	if _is_dash_key_pressed():
		_try_start_dash()

	var input_dir: Vector2 = _read_move_input()
	_input_strength = input_dir.length()
	velocity = input_dir * move_speed
	move_and_slide()

	# P20 绳索：双人模式下限制两人距离不超过 MAX_PLAYER_SEPARATION，
	# 保证相机 zoom≥0.5 时两人始终在画面内。
	if Game.is_coop():
		var other: Node2D = _find_other_player()
		if other != null:
			var to_other: Vector2 = other.global_position - global_position
			var sep: float = to_other.length()
			if sep > MAX_PLAYER_SEPARATION:
				global_position = other.global_position - to_other.normalized() * MAX_PLAYER_SEPARATION

	if not input_dir.is_zero_approx():
		_facing_angle = input_dir.angle()

	# P20：检测附近倒地队友，累积复活进度。
	_tick_revive(delta)


# ------------------------------------------------------------------ P20 双人复活

## 本帧检测是否有倒地队友在附近，累积复活进度。
func _tick_revive(delta: float) -> void:
	if not Game.is_coop():
		return

	var downed: Node2D = _find_nearby_downed_player()
	if downed == null:
		# 没有倒地队友在范围内 → 重置所有倒地者的进度。
		_reset_all_revive_progress()
		return

	# 有倒地队友在范围内：推进进度。
	var progress: float = float(downed.get("_revive_progress")) + delta / REVIVE_TIME
	if progress >= 1.0:
		# 复活！
		_revive_player(downed)
		return

	downed.set("_revive_progress", progress)
	downed.call(&"queue_redraw")


## 遍历所有 player 组成员，找离自己最近的倒地队友（在 REVIVE_RANGE 内）。
func _find_nearby_downed_player() -> Node2D:
	var players: Array = get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_dist: float = REVIVE_RANGE * REVIVE_RANGE

	for p in players:
		if not is_instance_valid(p) or p == self:
			continue
		if not bool(p.get("is_down")):
			continue
		var d2: float = global_position.distance_squared_to(p.global_position)
		if d2 < best_dist:
			best_dist = d2
			best = p as Node2D

	return best


## 重置所有倒地队友的复活进度。
func _reset_all_revive_progress() -> void:
	var players: Array = get_tree().get_nodes_in_group(&"player")
	for p in players:
		if is_instance_valid(p) and bool(p.get("is_down")):
			if float(p.get("_revive_progress")) > 0.0:
				p.set("_revive_progress", 0.0)
				p.call(&"queue_redraw")


## 复活指定玩家：半血恢复。
func _revive_player(downed: Node2D) -> void:
	downed.set("is_down", false)
	downed.set("_revive_progress", 0.0)
	var max_hp_val: float = float(downed.get("max_hp"))
	var half_hp: float = maxf(max_hp_val * 0.5, 1.0)
	downed.set("hp", half_hp)
	downed.set("modulate", Color(1.0, 1.0, 1.0, 1.0))
	if downed.has_method(&"set_physics_process"):
		downed.set_physics_process(true)
	if downed.has_signal(&"health_changed"):
		downed.health_changed.emit(half_hp, max_hp_val)
	downed.call(&"queue_redraw")
	print("[Player] P%d 被复活！HP %.0f / %.0f" % [int(downed.get("player_index")), half_hp, max_hp_val])

## 尝试开始冲刺：检查冷却与方向。
func _try_start_dash() -> void:
	if _is_dashing or _dash_cooldown_left > 0.0:
		return

	var dir: Vector2 = _read_move_input()
	if dir.is_zero_approx():
		# 没有当前输入 → 用上一次移动方向
		dir = Vector2.from_angle(_facing_angle)
	if dir.is_zero_approx():
		return

	_is_dashing = true
	_dash_time_left = DASH_DURATION
	_dash_dir = dir.normalized()
	_dash_trail.clear()
	# 冲刺期间无敌（复用现有无敌帧机制）
	_invincible_left = maxf(_invincible_left, DASH_DURATION + 0.08)
	modulate.a = 1.0  # 冲刺时不闪
	SoundManager.play("dash")


## P20：是否按下本玩家的冲刺键。
## 1P=左Shift（physical_keycode KEY_SHIFT），2P=右Shift 或 小键盘0。
## is_physical_key_pressed(KEY_SHIFT) 只检测左Shift物理位置；
## is_key_pressed(KEY_SHIFT) and not 左Shift物理按下 = 右Shift。
func _is_dash_key_pressed() -> bool:
	if player_index == 2:
		var right_shift: bool = Input.is_key_pressed(KEY_SHIFT) and not Input.is_physical_key_pressed(KEY_SHIFT)
		return right_shift or Input.is_physical_key_pressed(KEY_KP_0)
	return Input.is_physical_key_pressed(KEY_SHIFT)


## P20：是否按下本玩家的大招键（1P=空格, 2P=回车）。
func _is_ultimate_key_pressed() -> bool:
	if player_index == 2:
		return Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER)
	return Input.is_physical_key_pressed(KEY_SPACE)


func _end_dash() -> void:
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_cooldown_left = DASH_COOLDOWN
	_dash_trail.clear()
	dash_changed.emit(_dash_cooldown_left, DASH_COOLDOWN)


## 每帧递减冷却。
func _tick_dash_cooldown(delta: float) -> void:
	if _is_dashing:
		dash_changed.emit(0.0, DASH_COOLDOWN)
		return
	if _dash_cooldown_left > 0.0:
		_dash_cooldown_left = maxf(_dash_cooldown_left - delta, 0.0)
		dash_changed.emit(_dash_cooldown_left, DASH_COOLDOWN)


# ------------------------------------------------------------------ P14 大招「五行爆发」

## 击杀怪物时由 Game 调用，累加能量。
func add_ultimate_energy(amount: int) -> void:
	if is_dead or is_down:
		return
	_ultimate_energy = mini(_ultimate_energy + amount, ULTIMATE_MAX_ENERGY)
	ultimate_changed.emit(_ultimate_energy, ULTIMATE_MAX_ENERGY)


## 检测空格键：能量攒满时释放。
func _check_ultimate_input() -> void:
	if _ultimate_energy < ULTIMATE_MAX_ENERGY:
		return
	# P20：2P 用回车键。
	if not _is_ultimate_key_pressed():
		return
	_activate_ultimate()


func _activate_ultimate() -> void:
	_ultimate_energy = 0
	ultimate_changed.emit(0, ULTIMATE_MAX_ENERGY)
	SoundManager.play("ult")

	# 伤害 = 基础攻击力 × 全局伤害倍率 × 20
	var mult: float = 1.0
	var sm: Node = _resolve_skill_manager()
	if sm != null and sm.has_method(&"get_damage_multiplier"):
		mult = float(sm.get_damage_multiplier())
	var damage: float = ULTIMATE_BASE_DAMAGE * mult * ULTIMATE_DAMAGE_MULT

	# 遍历所有敌人
	var enemies: Array = get_tree().get_nodes_in_group(&"enemy")
	var boss: Node = get_tree().get_first_node_in_group(&"boss")
	var hit_count: int = 0
	for e in enemies:
		if not is_instance_valid(e) or not bool(e.get("is_alive")):
			continue
		if global_position.distance_squared_to(e.global_position) > ULTIMATE_RADIUS * ULTIMATE_RADIUS:
			continue
		# 造成伤害
		if e.has_method(&"take_damage"):
			e.take_damage(damage)
			hit_count += 1
		# 只对普通敌人击退（精英和 BOSS 不击退）
		var e_kind = e.get("kind")
		if e_kind != null and int(e_kind) == 2:  # Kind.ELITE = 2
			continue
		if boss != null and e == boss:
			continue
		if e.has_method(&"apply_knockback"):
			var kb_dir: Vector2 = (e.global_position - global_position).normalized()
			if not kb_dir.is_zero_approx():
				e.apply_knockback(kb_dir, ULTIMATE_KNOCKBACK_SPEED)

	# 视觉：冲击波扩散环 + 屏幕闪白
	ImpactRingPoolScript.spawn_at(
		global_position,
		Color(1.0, 0.94, 0.35, 1.0),
		ULTIMATE_RADIUS,
		0.45,
		4.5
	)
	# 屏幕闪光：0.08 秒白光后自动恢复
	_ultimate_flash_left = 0.08
	modulate = Color(1.6, 1.6, 1.6, 1.0)

	print("[Player] 五行爆发！伤害 %.0f，命中 %d 个敌人" % [damage, hit_count])


## P14 大招闪白计时。
func _tick_ultimate_flash(delta: float) -> void:
	if _ultimate_flash_left <= 0.0:
		return
	_ultimate_flash_left -= delta
	if _ultimate_flash_left <= 0.0:
		modulate = Color(1.0, 1.0, 1.0, 1.0)


# ------------------------------------------------------------------ 动画

func _tick_animation(delta: float) -> void:
	_anim_phase += delta
	var moving: bool = _input_strength > 0.05

	if moving:
		# 移动：上下浮动 bob + 左右轻微摆动 + 朝移动方向倾斜
		var bob: float = sin(_anim_phase * 10.0) * 3.0
		var sway: float = sin(_anim_phase * 6.0) * 0.05
		var tilt: float = -velocity.x / move_speed * 0.10
		_visuals.position.y = bob
		_visuals.rotation = sway + tilt
		# 精灵轻微压扁/拉伸模拟步伐弹性
		_sprite.scale.y = _sprite_base_scale.y + sin(_anim_phase * 14.0) * 0.008
	else:
		# 静止：极轻微呼吸浮动
		var breathe: float = sin(_anim_phase * 1.5) * 0.8
		_visuals.position.y = breathe
		_visuals.rotation = 0.0
		_sprite.scale.y = _sprite_base_scale.y + sin(_anim_phase * 2.0) * 0.004


# ------------------------------------------------------------------ 生命 / 受伤（原版逻辑不变）

func take_damage(amount: float) -> bool:
	if is_dead or amount <= 0.0:
		return false

	# P20 倒地状态下不再受伤（敌人也不会攻击倒地者）。
	if is_down:
		return false

	if _invincible_left > 0.0:
		return false

	var final_amount: float = amount * clampf(damage_taken_multiplier, 0.0, 1.0)
	if final_amount <= 0.0:
		return false

	var remaining: float = final_amount
	if shield_hp > 0.0:
		var absorbed: float = minf(shield_hp, remaining)
		shield_hp -= absorbed
		remaining -= absorbed

		if shield_hp <= 0.0001:
			_end_shield()
		else:
			shield_changed.emit(shield_hp, shield_max)
			queue_redraw()

		if remaining <= 0.0001:
			_invincible_left = invincible_time
			return true

	hp = maxf(hp - remaining, 0.0)
	health_changed.emit(hp, max_hp)
	damaged.emit(remaining)
	SoundManager.play("player_hurt")

	if hp <= 0.0:
		_die()
	else:
		_invincible_left = invincible_time

	return true


func is_invincible() -> bool:
	return _invincible_left > 0.0


func get_hp_ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)


# ------------------------------------------------------------------ 升级加成（原版不变）

func multiply_move_speed(mult: float) -> void:
	if mult <= 0.0:
		return
	move_speed *= mult


func multiply_pickup_radius(mult: float) -> void:
	if mult <= 0.0:
		return
	pickup_radius_multiplier *= mult


func get_pickup_radius_multiplier() -> float:
	return pickup_radius_multiplier


func set_damage_taken_multiplier(mult: float) -> void:
	damage_taken_multiplier = clampf(mult, 0.05, 1.0)


func get_damage_taken_multiplier() -> float:
	return damage_taken_multiplier


# ------------------------------------------------------------------ 金钟罩护盾（原版不变）

func apply_shield(amount: float, duration: float) -> void:
	if is_dead or amount <= 0.0 or duration <= 0.0:
		return
	shield_max = amount
	shield_hp = amount
	shield_time_left = duration
	_shield_phase = 0.0
	shield_changed.emit(shield_hp, shield_max)
	queue_redraw()


func has_shield() -> bool:
	return shield_hp > 0.0


func get_shield_hp() -> float:
	return shield_hp


func get_shield_max() -> float:
	return shield_max


func get_shield_time_left() -> float:
	return shield_time_left


func _end_shield() -> void:
	if shield_hp <= 0.0 and shield_max <= 0.0:
		return
	shield_hp = 0.0
	shield_max = 0.0
	shield_time_left = 0.0
	shield_changed.emit(0.0, 0.0)
	queue_redraw()


func _tick_shield(delta: float) -> void:
	if shield_hp <= 0.0:
		return
	shield_time_left = maxf(shield_time_left - delta, 0.0)
	_shield_phase += delta
	queue_redraw()
	if shield_time_left <= 0.0:
		_end_shield()


# ------------------------------------------------------------------ 绘制：光晕 + 护盾环

func _draw() -> void:
	_draw_dash_trail()
	# P20 倒地时画复活进度条，不画光晕。
	if is_down:
		_draw_revive_bar()
		return
	_draw_halo()
	_draw_shield()


## P20 倒地复活进度条：在头顶画一个白色进度环。
func _draw_revive_bar() -> void:
	if _revive_progress <= 0.0:
		return
	var bar_y: float = -HALO_CENTER_Y - 10.0
	var bar_width: float = 40.0
	var bar_height: float = 6.0

	# 背景条
	draw_rect(Rect2(-bar_width / 2.0, bar_y, bar_width, bar_height),
		Color(0.15, 0.15, 0.15, 0.8), true)
	# 进度条（白色→绿色渐变）
	var progress_color: Color = Color(0.3, 0.92, 0.5, 0.9)
	draw_rect(Rect2(-bar_width / 2.0, bar_y, bar_width * _revive_progress, bar_height),
		progress_color, true)
	# 边框
	draw_rect(Rect2(-bar_width / 2.0, bar_y, bar_width, bar_height),
		Color(1.0, 1.0, 1.0, 0.6), false)


## P14 冲刺白色残影：在近期位置画半透明白色圆。
func _draw_dash_trail() -> void:
	if not _is_dashing or _dash_trail.is_empty():
		return
	for i in _dash_trail.size():
		var pos: Vector2 = _dash_trail[i] - global_position
		var alpha: float = 0.28 - 0.06 * float(i)
		if alpha <= 0.0:
			continue
		draw_circle(pos, 14.0 - float(i) * 1.5, Color(1.0, 1.0, 1.0, alpha))
		draw_circle(pos, 8.0 - float(i), Color(1.0, 1.0, 1.0, alpha * 0.6))


## 返回已学技能 id 集合（查 SkillManager）。
func _get_learned_elements() -> Dictionary:
	var result: Dictionary = {}
	var sm: Node = _resolve_skill_manager()
	if sm == null or not sm.has_method(&"has_skill"):
		return result

	var all_ids: Array = [
		Skills.FIREBALL_ID,
		Skills.WOOD_VINES_ID,
		Skills.FROST_RING_ID,
		Skills.METAL_SWORD_ID,
		Skills.EARTH_SPIKES_ID,
	]
	for sid in all_ids:
		if sm.has_skill(sid):
			result[sid] = true
	return result


## 返回已学元素的混合色（各通道累加）。
func _get_element_blend() -> Color:
	var col: Color = Color(0, 0, 0, 0)
	var learned: Dictionary = _get_learned_elements()

	if learned.has(Skills.FIREBALL_ID):
		col += Color(COLOR_FIRE.r, COLOR_FIRE.g, COLOR_FIRE.b, 0)
	if learned.has(Skills.WOOD_VINES_ID):
		col += Color(COLOR_WOOD.r, COLOR_WOOD.g, COLOR_WOOD.b, 0)
	if learned.has(Skills.FROST_RING_ID):
		col += Color(COLOR_WATER.r, COLOR_WATER.g, COLOR_WATER.b, 0)
	if learned.has(Skills.METAL_SWORD_ID):
		col += Color(COLOR_METAL.r, COLOR_METAL.g, COLOR_METAL.b, 0)
	if learned.has(Skills.EARTH_SPIKES_ID):
		col += Color(COLOR_EARTH.r, COLOR_EARTH.g, COLOR_EARTH.b, 0)
	return col


## 脚底光晕：颜色按已学元素混合，一个没学时为白色微光。
func _draw_halo() -> void:
	var blend: Color = _get_element_blend()
	var alpha: float
	var color: Color
	if blend == Color(0, 0, 0, 0):
		color = Color(0.6, 0.6, 0.7, 1.0)
		alpha = 0.12
	else:
		var norm: Color = blend / maxf(blend.r + blend.g + blend.b, 0.001)
		color = Color(norm.r, norm.g, norm.b, 1.0)
		alpha = 0.22

	draw_circle(Vector2(0.0, HALO_CENTER_Y), HALO_RADIUS, Color(color, alpha * 0.18))
	draw_circle(Vector2(0.0, HALO_CENTER_Y), HALO_RADIUS * 0.55, Color(color, alpha * 0.35))
	draw_arc(Vector2(0.0, HALO_CENTER_Y), HALO_RADIUS, 0.0, TAU, 48,
		Color(color, alpha), 2.0, true)


## 金钟罩护盾环（原版逻辑，环绕角色）。
func _draw_shield() -> void:
	if shield_hp <= 0.0:
		return

	var ratio: float = clampf(shield_hp / maxf(shield_max, 0.001), 0.0, 1.0)
	var pulse: float = 0.5 + 0.5 * sin(_shield_phase * 7.0)
	var radius: float = 32.0 + 2.0 * pulse
	var alpha: float = 0.42 + 0.22 * ratio + 0.10 * pulse

	draw_circle(Vector2.ZERO, radius - 2.0, Color(1.0, 0.82, 0.28, 0.07 + 0.04 * pulse))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(1.0, 0.86, 0.36, alpha), 3.0, true)
	draw_arc(Vector2.ZERO, radius - 5.0, 0.0, TAU, 40, Color(1.0, 0.96, 0.68, alpha * 0.65), 1.4, true)

	for i in 6:
		var angle: float = TAU * float(i) / 6.0 + _shield_phase * 1.2
		draw_circle(Vector2.from_angle(angle) * radius, 2.4, Color(1.0, 0.92, 0.55, 0.70))


# ------------------------------------------------------------------ 生命 / 死亡（原版不变）

func add_max_hp(amount: float, heal: float = 0.0) -> void:
	if amount <= 0.0:
		return
	max_hp += amount
	hp = clampf(hp + maxf(heal, 0.0), 0.0, max_hp)
	health_changed.emit(hp, max_hp)


func heal(amount: float) -> float:
	if is_dead or amount <= 0.0:
		return 0.0
	var before: float = hp
	hp = minf(hp + amount, max_hp)
	var healed: float = hp - before
	if healed > 0.0:
		health_changed.emit(hp, max_hp)
	return healed


func _die() -> void:
	if is_dead:
		return

	# P20 双人模式：倒地等待复活，不直接死亡。
	if Game.is_coop():
		if is_down:
			return
		is_down = true
		_revive_progress = 0.0
		# 清除冲刺 / 无敌状态
		_is_dashing = false
		_dash_time_left = 0.0
		_invincible_left = 0.0
		_end_shield()
		modulate.a = 0.5  # 半透明表示倒地
		velocity = Vector2.ZERO
		set_physics_process(true)  # 仍需物理帧跑复活检测
		health_changed.emit(0.0, max_hp)
		print("[Player] P%d 倒地，等待队友复活" % player_index)
		# 发信号给 game.gd 检测两人是否都倒地。
		died.emit()
		return

	is_dead = true
	_invincible_left = 0.0
	_end_shield()
	modulate.a = 1.0
	velocity = Vector2.ZERO
	set_physics_process(false)
	died.emit()


func _tick_invincible(delta: float) -> void:
	if _invincible_left <= 0.0:
		return
	_invincible_left = maxf(_invincible_left - delta, 0.0)
	if _invincible_left <= 0.0:
		modulate.a = 1.0
		return
	modulate.a = 0.3 if fmod(_invincible_left, 0.08) < 0.04 else 1.0


# ------------------------------------------------------------------ 移动输入（原版不变）

## P20 绳索：在 player 组中找另一个玩家。
func _find_other_player() -> Node2D:
	var players: Array = get_tree().get_nodes_in_group(&"player")
	for p in players:
		if is_instance_valid(p) and p != self:
			return p as Node2D
	return null


func _read_move_input() -> Vector2:
	# P20 双人模式：1P 只能用 WASD，2P 只能用方向键，输入完全隔离。
	if Game.is_coop():
		if player_index == 2:
			return _read_move_input_2p()
		return _read_move_input_1p()

	# 单人模式：WASD 和方向键都能移动，保持不变。
	if InputMap.has_action(&"move_left"):
		return Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")

	var dir: Vector2 = Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	return dir.normalized() if dir.length_squared() > 1.0 else dir


## P20 2P：方向键移动。
func _read_move_input_2p() -> Vector2:
	var dir: Vector2 = Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	return dir.normalized() if dir.length_squared() > 1.0 else dir


## P20 1P（双人模式）：只响应 WASD，不响应方向键。
func _read_move_input_1p() -> Vector2:
	var dir: Vector2 = Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		dir.y += 1.0
	return dir.normalized() if dir.length_squared() > 1.0 else dir


func _resolve_skill_manager() -> Node:
	if _skill_manager != null and is_instance_valid(_skill_manager):
		return _skill_manager
	_skill_manager = get_node_or_null(^"SkillManager")
	return _skill_manager


# ------------------------------------------------------------------ P14 公共查询

func get_dash_cooldown_left() -> float:
	return _dash_cooldown_left


func get_dash_cooldown_max() -> float:
	return DASH_COOLDOWN


func get_ultimate_energy() -> int:
	return _ultimate_energy


func get_ultimate_max_energy() -> int:
	return ULTIMATE_MAX_ENERGY


# ------------------------------------------------------------------ P19 局外成长

## 永久强化乘数（由 game.gd 开局时调用设置）。
var _permanent_attack_mult: float = 1.0
var _permanent_exp_mult: float = 1.0


## 剑气：攻击力倍率（叠加到 skill_manager）。
func apply_permanent_attack_mult(mult: float) -> void:
	_permanent_attack_mult = mult
	var sm: Node = _resolve_skill_manager()
	if sm != null and sm.has_method(&"multiply_damage_multiplier"):
		sm.multiply_damage_multiplier(mult)


## 体魄：生命上限 + 立刻回复等量。
func apply_permanent_max_hp(bonus: float) -> void:
	add_max_hp(bonus, bonus)


## 疾风：移速倍率（与局内乘算叠加）。
func apply_permanent_move_speed(mult: float) -> void:
	multiply_move_speed(mult)


## 悟性：经验获取倍率（由 game.gd 在 add_exp 时读取）。
func apply_permanent_exp_mult(mult: float) -> void:
	_permanent_exp_mult = mult


func get_permanent_exp_mult() -> float:
	return _permanent_exp_mult