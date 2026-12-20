extends Enemy
## P12「夜魇王」BOSS。
##
## 生成：Spawner 在游戏时间 15:00（900 秒）生成，只生成一次，不进普通敌人对象池。
## 数值：
##   HP       = Enemy.BASE_HP × (150 + 分钟数 × 10)
##              15:00 时 = 12 × (150 + 15 × 10) = 3600
##   碰撞体型 ×3.5（影响技能命中半径 / 接触判定）
##   移速     70 px/s（规格未指定，取低于普通魇的压迫速度）
##   接触伤害 20（规格未指定，取高于精英的贴脸威胁）
##   精灵显示高 210px（yanwang-sprite.png，167×320 → scale 0.65625）
## 三技能：
##   1) 每 5 秒召唤 6 只普通小怪（召唤请求交给 Spawner 的对象池）
##   2) 血量每跨过一个 25% 阈值（75% / 50% / 25%）放一轮 24 发全屏弹幕环
##   3) 30% 血狂暴：移速 / 攻速 ×1.3，sprite modulate 变红
##
## 继承 Enemy 后自动获得 enemy 组、is_alive、take_damage、get_radius、apply_slow、
## apply_freeze、apply_knockback 等接口，因此现有五系技能与融合无需改动即可命中 BOSS。

signal defeated(boss: Node2D)

const BossDeathBurstPoolScript = preload("res://death_burst_pool.gd")

## BOSS 精灵贴图。
const YANWANG_TEXTURE = preload("res://assets/yanwang-sprite.png")

const DISPLAY_NAME: String = "夜魇王"
const BOSS_SCALE: float = 3.5

## 精灵显示高度与漂浮动画。
const BOSS_DISPLAY_HEIGHT: float = 210.0
const BOSS_FLOAT_AMPLITUDE: float = 4.0
const BOSS_FLOAT_SPEED: float = 2.5

## HP 公式：BASE_HP × (HP_BASE_MULTIPLIER + 分钟数 × HP_PER_MINUTE_MULTIPLIER)。
const HP_BASE_MULTIPLIER: float = 150.0
const HP_PER_MINUTE_MULTIPLIER: float = 10.0

## 基础移动速度 / 接触伤害 / 接触冷却。
const BASE_MOVE_SPEED: float = 70.0
const BOSS_CONTACT_DAMAGE: float = 20.0
const CONTACT_COOLDOWN: float = 0.8

## 技能 1：每 5 秒召唤 6 只小怪。
const SUMMON_INTERVAL: float = 5.0
const SUMMON_COUNT: int = 6
const SUMMON_RADIUS_MIN: float = 90.0
const SUMMON_RADIUS_MAX: float = 160.0

## 技能 2：每损失 25% 血放一轮弹幕环。
const BARRAGE_THRESHOLD_STEP: float = 0.25
const BARRAGE_BULLET_COUNT: int = 24
const BARRAGE_BULLET_SPEED: float = 120.0
const BARRAGE_BULLET_DAMAGE: float = 10.0

## 技能 3：30% 血狂暴。
const ENRAGE_THRESHOLD: float = 0.30
const ENRAGE_SPEED_MULT: float = 1.3
const ENRAGE_ATTACK_SPEED_MULT: float = 1.3

## BOSS 光环颜色（_draw 用）。
const BOSS_AURA_COLOR: Color = Color(0.72, 0.08, 0.14, 0.22)
const ENRAGED_AURA_COLOR: Color = Color(1.0, 0.10, 0.08, 0.30)

## modulate 颜色：狂暴时精灵整体泛红；受击闪白时覆盖。
const NORMAL_MODULATE: Color = Color(1.0, 1.0, 1.0, 1.0)
const ENRAGED_MODULATE: Color = Color(1.0, 0.58, 0.52, 1.0)

## 距离下次召唤还剩多少秒 / 距离下次接触伤害还剩多少秒。
var _summon_left: float = SUMMON_INTERVAL
var _contact_left: float = 0.0

## 已经放出的弹幕环数量（0~3）。
var _barrage_fired: int = 0
## 是否已经进入狂暴。
var _enraged: bool = false
## 本局召唤次数 / 弹幕环次数（自检 / 调试用）。
var _summon_count: int = 0
var _barrage_count: int = 0

## Spawner 引用 / 弹幕池引用（setup 时由外部注入或懒加载）。
var _spawner: Node = null
var _bullet_pool: Node = null

func _ready() -> void:
	super._ready()
	add_to_group(&"boss")


## 按「15:00 时的分钟数」计算 BOSS 最大生命。
static func calculate_max_hp(minutes: float) -> float:
	var safe_minutes := maxf(minutes, 0.0)
	return Enemy.BASE_HP * (HP_BASE_MULTIPLIER + safe_minutes * HP_PER_MINUTE_MULTIPLIER)


## 由 Spawner 调用：从池外实例激活 BOSS。
## elapsed_seconds 是本局已进行秒数（15:00 → 900）。
func setup(spawn_position: Vector2, player: Node2D, elapsed_seconds: float) -> void:
	var minutes := maxf(elapsed_seconds, 0.0) / 60.0

	# 先走一遍 Enemy.spawn 的状态重置（清减速 / 冰冻 / 击退 / 闪白等），再覆盖 BOSS 数值。
	spawn(spawn_position, player, Kind.BOSS)
	kind = Kind.BOSS
	max_hp = calculate_max_hp(minutes)
	hp = max_hp
	move_speed = BASE_MOVE_SPEED
	scale = Vector2.ONE * BOSS_SCALE

	_summon_left = SUMMON_INTERVAL
	_contact_left = 0.0
	_barrage_fired = 0
	_enraged = false
	_summon_count = 0
	_barrage_count = 0
	_spawner = null
	_bullet_pool = null
	_float_time = 0.0

	_apply_kind_visuals()
	visible = true
	is_alive = true
	set_physics_process(true)
	queue_redraw()
	print("[Boss] 夜魇王登场：HP %d，体型 ×%.1f，精灵高 %.0fpx，时间 %s"
		% [roundi(max_hp), BOSS_SCALE, BOSS_DISPLAY_HEIGHT, Game.format_time(elapsed_seconds)])


# -------------------------------------------------------------------- 三技能

## 技能 1：立即召唤一轮小怪；返回实际召唤数量。
func cast_summon() -> int:
	var spawner := _resolve_spawner()
	if spawner == null or not spawner.has_method(&"spawn_boss_minions"):
		push_warning("[Boss] 找不到 Spawner，无法召唤小怪")
		return 0

	var spawned := int(spawner.call(
		&"spawn_boss_minions",
		global_position,
		SUMMON_COUNT,
		SUMMON_RADIUS_MIN,
		SUMMON_RADIUS_MAX
	))
	if spawned > 0:
		_summon_count += 1
		print("[Boss] 召唤 %d 只小怪（第 %d 次）" % [spawned, _summon_count])
	return spawned


## 技能 2：立即放出一轮 24 发弹幕环；返回实际发射数量。
func fire_barrage() -> int:
	var pool := _resolve_bullet_pool()
	if pool == null or not pool.has_method(&"fire_ring"):
		push_warning("[Boss] 找不到 BossBulletPool，弹幕环未发射")
		return 0

	var spawned := int(pool.call(
		&"fire_ring",
		global_position,
		BARRAGE_BULLET_COUNT,
		BARRAGE_BULLET_SPEED,
		BARRAGE_BULLET_DAMAGE
	))
	if spawned > 0:
		_barrage_count += 1
		print("[Boss] 弹幕环：%d 发，速度 %.0f（第 %d 轮）"
			% [spawned, BARRAGE_BULLET_SPEED, _barrage_count])
	return spawned


## 技能 3：进入狂暴（只触发一次）。
func enter_enrage() -> void:
	if _enraged or not is_alive:
		return
	_enraged = true
	move_speed *= ENRAGE_SPEED_MULT
	# 攻速 ×1.3 → 召唤间隔缩短；若当前计时比新间隔长，立刻压到新间隔。
	_summon_left = minf(_summon_left, get_summon_interval())
	_apply_kind_visuals()
	queue_redraw()
	print("[Boss] 狂暴！移速 / 攻速 ×%.1f" % ENRAGE_ATTACK_SPEED_MULT)


## 每次受到伤害后检查：弹幕阈值（75% / 50% / 25%）与 30% 狂暴。
func _check_health_events() -> void:
	if not is_alive or max_hp <= 0.0:
		return

	var ratio := hp / max_hp

	# 一次大伤害可能跨过多个阈值：每跨一个就补放一轮，最多 3 轮。
	while _barrage_fired < 3:
		var threshold := 1.0 - BARRAGE_THRESHOLD_STEP * float(_barrage_fired + 1)
		if ratio > threshold + 0.0001:
			break
		_barrage_fired += 1
		fire_barrage()

	if not _enraged and ratio <= ENRAGE_THRESHOLD + 0.0001:
		enter_enrage()


# -------------------------------------------------------------------- 生存 / AI

## 受到伤害。夜魇王无属性：elements 传进来也只按 ×1.0 结算（不吃相克修正）。
func take_damage(amount: float, elements: Array = []) -> void:
	if not is_alive or amount <= 0.0:
		return

	var was_alive := is_alive
	super.take_damage(amount, elements)
	if was_alive and is_alive:
		_check_health_events()


func _physics_process(delta: float) -> void:
	if not is_alive:
		return

	_tick_hit_flash(delta)
	_tick_freeze(delta)
	_tick_slow(delta)
	_tick_float(delta)

	var target := _resolve_target()
	if target == null:
		return

	var to_target := target.global_position - global_position
	var move_velocity := Vector2.ZERO
	if not is_frozen() and to_target.length_squared() > 0.01:
		move_velocity = to_target.normalized() * get_effective_move_speed()

	global_position += (move_velocity + _knockback_velocity) * delta
	_knockback_velocity = _knockback_velocity.move_toward(
		Vector2.ZERO, Enemy.KNOCKBACK_DECELERATION * delta
	)

	_tick_contact(target, delta)

	# 冰冻期间暂停召唤计时，让「寒锋剑雨」的冰冻对 BOSS 也有实际价值。
	if not is_frozen():
		_summon_left -= delta
		if _summon_left <= 0.0:
			cast_summon()
			_summon_left += get_summon_interval()


## 上下漂浮动画：sin 波叠加到 sprite offset.y，幅度 4px。
func _tick_float(delta: float) -> void:
	if not is_instance_valid(_sprite):
		return
	_float_time += delta
	var float_y := sin(_float_time * BOSS_FLOAT_SPEED) * BOSS_FLOAT_AMPLITUDE
	_sprite.offset = _base_offset + Vector2(0.0, float_y)


func _tick_contact(target: Node2D, delta: float) -> void:
	if _contact_left > 0.0:
		_contact_left = maxf(_contact_left - delta, 0.0)
		if _contact_left > 0.0:
			return

	var contact_radius := get_contact_radius()
	if global_position.distance_squared_to(target.global_position) > contact_radius * contact_radius:
		return
	if not target.has_method(&"take_damage"):
		return

	target.call(&"take_damage", BOSS_CONTACT_DAMAGE)
	_contact_left = CONTACT_COOLDOWN / get_attack_speed_multiplier()


func _die() -> void:
	if not is_alive:
		return

	is_alive = false
	hp = 0.0
	var burst_color := get_effect_color()
	BossDeathBurstPoolScript.spawn_at(global_position, burst_color, BOSS_SCALE)
	Game.register_kill()

	var pool := _resolve_bullet_pool()
	if pool != null and pool.has_method(&"clear_all"):
		pool.call(&"clear_all")

	visible = false
	set_physics_process(false)
	queue_redraw()
	print("[Boss] 夜魇王被击杀（用时 %s，击杀 %d）"
		% [Game.format_time(Game.get_elapsed()), Game.get_kills()])
	defeated.emit(self)


## 按当前状态设置精灵贴图、scale、offset 与 modulate。
## 狂暴时 modulate 泛红；受击闪白会临时覆盖。
func _apply_kind_visuals() -> void:
	if not is_instance_valid(_sprite):
		return

	_sprite.texture = YANWANG_TEXTURE
	var tex_h := float(YANWANG_TEXTURE.get_height())
	if tex_h > 0.0:
		var s := BOSS_DISPLAY_HEIGHT / tex_h
		_base_scale = Vector2(s, s)
		_base_offset = Vector2(0.0, BOSS_DISPLAY_HEIGHT / 2.0)
		_sprite.scale = _base_scale
		_sprite.offset = _base_offset

	# 基础 modulate：狂暴红 / 普通白
	_base_modulate = ENRAGED_MODULATE if _enraged else NORMAL_MODULATE
	modulate = _base_modulate


## 覆盖 Enemy 的受击闪白：使用 modulate 实现。
func _start_hit_flash() -> void:
	_hit_flash_left = Enemy.HIT_FLASH_DURATION
	modulate = Enemy.HIT_FLASH_COLOR


## 闪白倒计时：结束后恢复到基础 modulate（普通白或狂暴红）。
func _tick_hit_flash(delta: float) -> void:
	if _hit_flash_left <= 0.0:
		return

	_hit_flash_left = maxf(_hit_flash_left - delta, 0.0)
	if _hit_flash_left <= 0.0:
		modulate = _base_modulate


func get_effect_color() -> Color:
	if _enraged:
		return Color(1.0, 0.12, 0.10, 1.0)
	return Color(0.95, 0.18, 0.20, 1.0)


func get_contact_damage() -> float:
	return BOSS_CONTACT_DAMAGE


func get_display_name() -> String:
	return DISPLAY_NAME


func get_hp_ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)


func is_enraged() -> bool:
	return _enraged


func get_attack_speed_multiplier() -> float:
	return ENRAGE_ATTACK_SPEED_MULT if _enraged else 1.0


func get_summon_interval() -> float:
	return SUMMON_INTERVAL / get_attack_speed_multiplier()


func get_next_summon_time_left() -> float:
	return _summon_left


func get_summon_count() -> int:
	return _summon_count


func get_barrage_count() -> int:
	return _barrage_count


func get_barrage_fired() -> int:
	return _barrage_fired


func _resolve_target() -> Node2D:
	# P20 双人模式：找最近的存活玩家。
	if Game.is_coop():
		return _find_nearest_alive_player()
	if is_instance_valid(_target):
		return _target
	_target = get_tree().get_first_node_in_group(&"player") as Node2D
	return _target


## P20：在 player 组中找最近的、未倒地的玩家。
func _find_nearest_alive_player() -> Node2D:
	var players := get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_dist := INF

	for p in players:
		if not is_instance_valid(p):
			continue
		if bool(p.get("is_down")):
			continue
		if bool(p.get("is_dead")):
			continue
		var d2 := global_position.distance_squared_to(p.global_position)
		if d2 < best_dist:
			best_dist = d2
			best = p as Node2D

	return best


func _resolve_spawner() -> Node:
	if _spawner != null and is_instance_valid(_spawner):
		return _spawner
	_spawner = get_tree().get_first_node_in_group(&"spawner")
	return _spawner


func _resolve_bullet_pool() -> Node:
	if _bullet_pool != null and is_instance_valid(_bullet_pool):
		return _bullet_pool
	_bullet_pool = get_tree().get_first_node_in_group(&"boss_bullet_pool")
	return _bullet_pool


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	if not is_alive:
		return

	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	var aura := ENRAGED_AURA_COLOR if _enraged else BOSS_AURA_COLOR
	draw_circle(Vector2.ZERO, RADIUS * 1.55, Color(aura, aura.a * (0.70 + 0.30 * pulse)))
	draw_arc(Vector2.ZERO, RADIUS * 1.42, 0.0, TAU, 48, Color(aura, 0.70), 3.0, true)
	draw_arc(Vector2.ZERO, RADIUS * 1.28, -0.5, 2.4, 28, Color(aura, 0.55), 2.0, true)

	# P13 发光红眼：两只高位斜眼，狂暴时更大更亮
	var eye_spacing := 5.5
	var eye_y := -6.5
	var eye_r := 3.2 if _enraged else 2.6
	var eye_pulse := 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.012 + 1.7)
	var eye_color := Color(1.0, 0.08, 0.06, 0.95 * eye_pulse)
	var eye_glow := Color(1.0, 0.15, 0.08, 0.35 * eye_pulse)
	var pupil_color := Color(0.05, 0.0, 0.0, 1.0)

	for sx in [-1.0, 1.0]:
		var eye_center := Vector2(sx * eye_spacing, eye_y)
		# 外发光
		draw_circle(eye_center, eye_r * 1.9, eye_glow)
		# 虹膜
		draw_circle(eye_center, eye_r, eye_color)
		# 竖瞳（狭缝）
		draw_rect(Rect2(eye_center.x - 0.6, eye_center.y - eye_r * 0.7,
			1.2, eye_r * 1.4), pupil_color)
