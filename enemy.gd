extends Node2D
class_name Enemy
## 「夜魇」：暗紫色夜行生物。
## 由 spawner 从对象池里取出复用，因此所有状态都要在 spawn() 里重置干净。
## 行为：朝玩家追击；碰到玩家时造成接触伤害（每个敌人各自 0.8s 冷却）。
##
## P9 三档敌人：
##   普通夜魇 —— 基础数值（yeyan-sprite.png，显示高 60px）
##   疾行魇   —— 第 3 分钟起混入：移速 ×1.6、HP ×0.6（jixing-sprite.png，显示高 60px）
##   精英魇将 —— 每 2 分钟刷 1 只：HP ×25、移速 ×0.8、接触伤害 ×2（yanjiang-sprite.png，显示高 132px）
##   夜魇王   —— P12 15:00 BOSS，具体数值 / 行为在 boss.gd；接触伤害由 BOSS 自己结算。
## 体型缩放同时影响技能命中半径和接触判定，避免视觉变大但判定没变。
##
## P10 打击感（纯表现，不改任何数值）：
##   受击 → Sprite modulate 闪白 0.06 秒 + 伤害飘字（精英字号更大）
##   死亡 → 小粒子爆裂，粒子颜色 = 当前敌人类型色

## 死亡时发出，交给对象池回收。
signal died(enemy: Enemy)

## 掉落池：普通怪掉 1 颗小宝石；精英掉 5 点大宝石 + 回血包。
const GemPoolScript = preload("res://gem_pool.gd")
const HealPackPoolScript = preload("res://heal_pack_pool.gd")
## P10 反馈池：伤害飘字 / 死亡粒子（均为预生成对象池）。
const DamageNumberPoolScript = preload("res://damage_number_pool.gd")
const DeathBurstPoolScript = preload("res://death_burst_pool.gd")
## P16 夜相变化配置（刷怪时乘倍率）。
const NightPhases = preload("res://data/night_phases.gd")
## P17 五行相克配置（属性 / 颜色 / 相克表 / 倍率都在 data/elements.gd）。
const Elements = preload("res://data/elements.gd")

## 三档敌人的精灵贴图（预加载，拆引用透明底 PNG）。
const YEYAN_TEXTURE = preload("res://assets/yeyan-sprite.png")
const JIXING_TEXTURE = preload("res://assets/jixing-sprite.png")
const YANJIANG_TEXTURE = preload("res://assets/yanjiang-sprite.png")

enum Kind {
	NORMAL,  ## 普通夜魇
	SWIFT,   ## 疾行魇
	ELITE,   ## 精英魇将
	BOSS,    ## 夜魇王（P12，仅由 Spawner 在 15:00 生成，不进对象池）
}

## P15 精英词缀。
enum Affix {
	NONE,    ## 无词缀（普通怪 / 疾行魇）
	SPEED,   ## 疾风（青）：移速 +40%
	TANK,    ## 厚甲（金）：生命值 +60%
	EXPLODE, ## 爆裂（红）：死后 0.8s 红圈预警，120px 爆炸，伤害 = 精英接触伤害 ×2 = 32
	SPLIT,   ## 分裂（紫）：死后立刻生成 2 只普通夜魇
}

const AFFIX_NAMES := {
	Affix.SPEED: "疾风",
	Affix.TANK: "厚甲",
	Affix.EXPLODE: "爆裂",
	Affix.SPLIT: "分裂",
}

const AFFIX_COLORS := {
	Affix.SPEED: Color(0.0, 0.85, 0.95, 1.0),   # 青
	Affix.TANK: Color(1.0, 0.82, 0.22, 1.0),     # 金
	Affix.EXPLODE: Color(1.0, 0.20, 0.15, 1.0),  # 红
	Affix.SPLIT: Color(0.65, 0.30, 0.95, 1.0),   # 紫
}

## 精英词缀容器——值对象枚举 → 常量，方便子类 / 自检直接取。
const AFFIX_SPEED: int = Affix.SPEED
const AFFIX_TANK: int = Affix.TANK
const AFFIX_EXPLODE: int = Affix.EXPLODE
const AFFIX_SPLIT: int = Affix.SPLIT

const AFFIX_SPEED_MULT: float = 1.40   ## 疾风移速倍率
const AFFIX_TANK_HP_MULT: float = 1.60 ## 厚甲血量倍率
const AFFIX_EXPLODE_RADIUS: float = 120.0
const AFFIX_EXPLODE_DELAY: float = 0.8
## 爆裂伤害 = 精英接触伤害 ×2（16 × 2 = 32）。
const AFFIX_EXPLODE_DAMAGE_MULT: float = 2.0

const BASE_HP: float = 12.0
## 每过一分钟，HP 系数增加量（系数 = 1 + 0.35 × elapsed/60）。
const HP_GROWTH_PER_MINUTE: float = 0.35
const SPEED_MIN: float = 90.0
const SPEED_MAX: float = 120.0

## 疾行魇倍率。
const SWIFT_HP_MULT: float = 0.6
const SWIFT_SPEED_MULT: float = 1.6

## 精英魇将倍率 / 掉落。
const ELITE_HP_MULT: float = 25.0
const ELITE_SPEED_MULT: float = 0.8
const ELITE_GEM_VALUE: int = 5

## 精灵显示高度（px）。
const NORMAL_DISPLAY_HEIGHT: float = 60.0
const SWIFT_DISPLAY_HEIGHT: float = 60.0
const ELITE_DISPLAY_HEIGHT: float = 132.0

## 上下漂浮动画参数。
const FLOAT_AMPLITUDE: float = 3.0
const FLOAT_SPEED: float = 3.0

## 普通夜魇接触伤害：碰到玩家扣多少血。写死 8，不随时间成长。
const CONTACT_DAMAGE: float = 8.0
## 精英魇将接触伤害倍率：普通魇的 2 倍（8 → 16）。
const ELITE_CONTACT_DAMAGE_MULT: float = 2.0
## 同一个敌人两次接触伤害之间的冷却（秒），在各自身上计时。
const DAMAGE_COOLDOWN: float = 0.8
## 身体半径（像素）：接触判定与技能命中距离都会用到。
const RADIUS: float = 16.0
## 玩家碰撞半径（接触判定 = 本值 + 当前敌人实例半径）。
const PLAYER_RADIUS: float = 18.0
## 普通怪接触判定距离 = 玩家半径 18 + 敌人半径 16（保留给旧调用方 / 自检）。
const CONTACT_RADIUS: float = PLAYER_RADIUS + RADIUS
## 击退速度衰减（px/s²）：土·地刺岩阵把敌人推开后逐渐恢复追击。
const KNOCKBACK_DECELERATION: float = 1800.0

## P10：受击闪白持续时间（秒）与闪白颜色。
const HIT_FLASH_DURATION: float = 0.06
const HIT_FLASH_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)
## 伤害飘字相对身体顶部的额外偏移（px）。
const DAMAGE_NUMBER_OFFSET: float = 10.0

## 当前生命值。
var hp: float = 0.0
## 生成时定下的最大生命值。
var max_hp: float = 0.0
## 移动速度（px/s），每次生成在 90~120 之间随机后再乘类型倍率。
var move_speed: float = SPEED_MIN
## 当前敌人类型（普通 / 疾行 / 精英）。
var kind: Kind = Kind.NORMAL
## P17 当前敌人携带的五行属性；精英与夜魇王为 NONE（无属性，不吃相克修正）。
var element: int = Elements.Element.NONE
## 是否处于存活状态（池里未激活的敌人为 false）。
var is_alive: bool = false

@onready var _sprite: Sprite2D = $Sprite
@onready var _affix_label: Label = $AffixLabel
## 五行属性小字（夜魇王场景没有这个节点，用 get_node_or_null 容错）。
@onready var _element_label: Label = get_node_or_null(^"ElementLabel") as Label

## 由 Spawner 每物理帧写入的分离推力（px/s），用完后清零。
var separation_push: Vector2 = Vector2.ZERO

## 由 Spawner 每物理帧累加的分离位置修正（px），在自身物理帧统一应用一次。
## 分离时不再逐对写 global_position，避免上万次变换写把帧率拖垮。
var separation_offset: Vector2 = Vector2.ZERO

## 土·地刺岩阵的击退速度（px/s），每物理帧按 KNOCKBACK_DECELERATION 衰减到 0。
var _knockback_velocity: Vector2 = Vector2.ZERO

var _target: Node2D = null
## 距离下次可以对玩家造成接触伤害还剩多少秒。
var _damage_left: float = 0.0
## 当前减速比例（0 = 不减速，0.30 = 移速 ×0.70）。
var _slow_factor: float = 0.0
## 距离减速结束还剩多少秒。
var _slow_left: float = 0.0
## P11 寒锋剑雨的冰冻剩余时间（秒）；> 0 时移动速度视为 0。
var _freeze_left: float = 0.0
## 受击闪白剩余时间（秒）。
var _hit_flash_left: float = 0.0

## Sprite 的基础 scale（不含漂浮动画），由 _apply_kind_visuals 根据贴图尺寸计算。
var _base_scale: Vector2 = Vector2.ONE
## Sprite 的基础 offset（底部中心对齐），由 _apply_kind_visuals 计算。
var _base_offset: Vector2 = Vector2.ZERO
## 不受击时的基础 modulate（默认白；子类可覆盖为狂暴红等）。
var _base_modulate: Color = Color.WHITE
## 漂浮动画相位累计时间（秒）。
var _float_time: float = 0.0
## P15 精英词缀：当前词缀类型。
var _affix: Affix = Affix.NONE
## 爆裂倒计时（秒）；> 0 时处于「已死、正在预警」状态。
var _explode_timer: float = 0.0
## P16 夜相：本实例刷出时的接触伤害倍率（不追溯修改在场怪）。
var _phase_contact_mult: float = 1.0


func _ready() -> void:
	# 加入 "enemy" 组：技能索敌 / 爆炸范围判定都按组查询，
	# 池里休眠的敌人也留在组里，查询方用 is_alive 过滤。
	add_to_group(&"enemy")
	# 池里的敌人默认处于休眠状态。
	set_physics_process(false)
	visible = false


## 从池里取出并激活。enemy_kind 决定普通 / 疾行 / 精英三档数值。
func spawn(spawn_position: Vector2, target: Node2D, enemy_kind: Kind = Kind.NORMAL) -> void:
	global_position = spawn_position
	_target = target
	kind = enemy_kind

	move_speed = randf_range(SPEED_MIN, SPEED_MAX)

	var hp_mult := 1.0
	var collision_scale := 1.0
	match kind:
		Kind.SWIFT:
			move_speed *= SWIFT_SPEED_MULT
			hp_mult = SWIFT_HP_MULT
			collision_scale = 0.7
		Kind.ELITE:
			move_speed *= ELITE_SPEED_MULT
			hp_mult = ELITE_HP_MULT
			collision_scale = 2.2

	# HP 系数随时间成长：1 + 0.35 ×（分钟数），再乘类型倍率。
	var minutes := Game.get_elapsed() / 60.0
	max_hp = BASE_HP * (1.0 + HP_GROWTH_PER_MINUTE * minutes) * hp_mult
	hp = max_hp

	# P16 夜相修正：作用于本只怪（在场怪不追溯）。
	_phase_contact_mult = NightPhases.enemy_contact_mult(Game.get_elapsed())
	move_speed *= NightPhases.enemy_speed_mult(Game.get_elapsed())
	max_hp *= NightPhases.enemy_hp_mult(Game.get_elapsed())
	hp = max_hp

	# 碰撞体缩放（不影响精灵视觉大小）：radius = RADIUS * scale.x
	scale = Vector2.ONE * collision_scale
	_apply_kind_visuals()

	# P15 精英词缀：随机带 1 个
	_affix = _pick_random_affix() if kind == Kind.ELITE else Affix.NONE
	if _affix != Affix.NONE:
		_apply_affix_stats()
	_apply_affix_visuals()

	# P17 五行属性：普通 / 疾行五种等概率随机；精英 / 夜魇王无属性。
	if kind == Kind.NORMAL or kind == Kind.SWIFT:
		element = Elements.random_element()
	else:
		element = Elements.Element.NONE
	_apply_element_visuals()

	separation_push = Vector2.ZERO
	separation_offset = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	_damage_left = 0.0
	_slow_factor = 0.0
	_slow_left = 0.0
	_freeze_left = 0.0
	_hit_flash_left = 0.0
	_float_time = randf() * TAU  # 随机相位，避免所有敌人同步起伏
	is_alive = true
	visible = true
	set_physics_process(true)
	queue_redraw()


## 回收到池里（不 queue_free）。体型 / 颜色 / 类型全部复位，避免下只怪继承精英外观。
func despawn() -> void:
	is_alive = false
	kind = Kind.NORMAL
	scale = Vector2.ONE
	_apply_kind_visuals()
	separation_push = Vector2.ZERO
	separation_offset = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	_damage_left = 0.0
	_slow_factor = 0.0
	_slow_left = 0.0
	_freeze_left = 0.0
	_hit_flash_left = 0.0
	_affix = Affix.NONE
	element = Elements.Element.NONE
	_apply_element_visuals()
	_explode_timer = 0.0
	_phase_contact_mult = 1.0
	_target = null
	visible = false
	set_physics_process(false)
	queue_redraw()


## 按当前类型切换精灵贴图并计算 scale / offset（底部中心对齐）。
## 精灵视觉缩放完全由贴图原始尺寸与目标显示高度决定，不参与碰撞。
func _apply_kind_visuals() -> void:
	if not is_instance_valid(_sprite):
		return

	var tex: Texture2D = null
	var display_height: float = NORMAL_DISPLAY_HEIGHT

	match kind:
		Kind.SWIFT:
			tex = JIXING_TEXTURE
			display_height = SWIFT_DISPLAY_HEIGHT
		Kind.ELITE:
			tex = YANJIANG_TEXTURE
			display_height = ELITE_DISPLAY_HEIGHT
		_:
			tex = YEYAN_TEXTURE
			display_height = NORMAL_DISPLAY_HEIGHT

	_sprite.texture = tex
	if tex != null:
		var tex_h := float(tex.get_height())
		if tex_h > 0.0:
			var s := display_height / tex_h
			_base_scale = Vector2(s, s)
			_base_offset = Vector2(0.0, display_height / 2.0)
			_sprite.scale = _base_scale
			_sprite.offset = _base_offset
		else:
			_base_scale = Vector2.ONE
			_base_offset = Vector2.ZERO
	else:
		_base_scale = Vector2.ONE
		_base_offset = Vector2.ZERO

	modulate = Color.WHITE  # 复位 modulate


## 当前敌人类型。
func get_kind() -> Kind:
	return kind


func is_swift() -> bool:
	return kind == Kind.SWIFT


func is_elite() -> bool:
	return kind == Kind.ELITE


## 当前是否为夜魇王（P12）。
func is_boss() -> bool:
	return kind == Kind.BOSS


## 当前实例的接触伤害：普通 / 疾行 8，精英 16（再乘 P16 夜相接触倍率）。
## 夜魇王有自己的接触伤害，不读这个值。
func get_contact_damage() -> float:
	var base := CONTACT_DAMAGE
	if kind == Kind.ELITE:
		base = CONTACT_DAMAGE * ELITE_CONTACT_DAMAGE_MULT
	return base * _phase_contact_mult


## 当前体型倍率（普通 1 / 疾行 0.7 / 精英 2.2）—— 用于死亡爆裂粒子缩放。
func get_visual_scale() -> float:
	return scale.x


## 当前实例身体半径：基础 16px × 碰撞体型倍率。技能命中判定读取这个值。
func get_radius() -> float:
	return RADIUS * scale.x


## 当前实例接触判定距离：玩家半径 18 + 当前身体半径。
func get_contact_radius() -> float:
	return PLAYER_RADIUS + get_radius()


## 施加减速：factor 为减速比例（0.30 = 移速 ×0.70），duration 为持续秒数。
## 同时存在多个减速时取「最强的那一个」，并刷新到更长的剩余时间。
func apply_slow(factor: float, duration: float) -> void:
	if not is_alive or factor <= 0.0 or duration <= 0.0:
		return

	var new_factor := clampf(factor, 0.0, 0.95)
	if new_factor > _slow_factor + 0.0001:
		_slow_factor = new_factor
		_slow_left = duration
	elif is_equal_approx(new_factor, _slow_factor):
		_slow_left = maxf(_slow_left, duration)


## P11 寒锋剑雨：完全冰冻 duration 秒。多个冰冻取更长的剩余时间。
func apply_freeze(duration: float) -> void:
	if not is_alive or duration <= 0.0:
		return
	_freeze_left = maxf(_freeze_left, duration)


## 当前是否被冰冻（自检 / 调试用）。
func is_frozen() -> bool:
	return _freeze_left > 0.0


## 冰冻剩余时间（秒，自检 / 调试用）。
func get_freeze_time_left() -> float:
	return _freeze_left


## 施加击退：direction 为推开方向，speed 为初速度（px/s）。
## 击退与追击同时存在，速度按 KNOCKBACK_DECELERATION 衰减。
func apply_knockback(direction: Vector2, speed: float) -> void:
	if not is_alive or speed <= 0.0:
		return
	var dir := direction.normalized()
	if dir.is_zero_approx():
		return
	_knockback_velocity = dir * speed


## 当前击退速度（自检 / 调试用）。
func get_knockback_velocity() -> Vector2:
	return _knockback_velocity


## 当前减速比例（0 = 未减速）。
func get_slow_factor() -> float:
	return _slow_factor


## 减速剩余时间（秒）。
func get_slow_time_left() -> float:
	return _slow_left


## 当前实际移动速度（含减速 / 冰冻），供调试 / 自检读取。
func get_effective_move_speed() -> float:
	if _freeze_left > 0.0:
		return 0.0
	return move_speed * (1.0 - _slow_factor)


## 当前类型对应的表现色：普通紫 / 疾行红紫 / 精英金。
## 死亡粒子用它上色；不要读当前 sprite 颜色。
func get_effect_color() -> Color:
	match kind:
		Kind.SWIFT:
			return Color(0.96, 0.32, 0.62, 1.0)
		Kind.ELITE:
			return Color(1.0, 0.78, 0.22, 1.0)
		_:
			return Color(0.62, 0.24, 0.78, 1.0)


## 在身体上方生成一条伤害飘字；精英字号更大。
func _spawn_damage_number(amount: float) -> void:
	var offset := Vector2(0.0, -(get_radius() + DAMAGE_NUMBER_OFFSET))
	DamageNumberPoolScript.spawn_at(global_position + offset, amount, is_elite())


## 开始 0.06 秒闪白：sprite modulate → 纯白。
func _start_hit_flash() -> void:
	_hit_flash_left = HIT_FLASH_DURATION
	modulate = HIT_FLASH_COLOR


## 闪白倒计时；结束后恢复 modulate 为白色（即原色）。
func _tick_hit_flash(delta: float) -> void:
	if _hit_flash_left <= 0.0:
		return

	_hit_flash_left = maxf(_hit_flash_left - delta, 0.0)
	if _hit_flash_left <= 0.0:
		modulate = Color.WHITE


## 是否正在闪白（自检 / 调试用）。
func is_hit_flash_active() -> bool:
	return _hit_flash_left > 0.0


## 闪白剩余时间（秒，自检用）。
func get_hit_flash_time_left() -> float:
	return _hit_flash_left


## 受到伤害；HP <= 0 时死亡。
## P10：每次有效伤害都会触发闪白 + 伤害飘字；致死伤害也会先跳字，再爆裂。
## P17：这里是全项目唯一的伤害结算层 —— 按「技能属性 vs 本怪属性」乘相克倍率，
##       伤害飘字显示的是修正后的数值。elements 为空 / 任一方无属性 / 同属性 / 无关系
##       时倍率为 ×1.0；融合技能传两个属性，取对玩家最有利（克制优先）的那个倍率。
func take_damage(amount: float, elements: Array = []) -> void:
	if not is_alive or amount <= 0.0:
		return

	var final_amount := amount * Elements.best_multiplier(elements, element)
	if final_amount <= 0.0:
		return

	hp -= final_amount
	_spawn_damage_number(final_amount)

	if hp <= 0.0:
		hp = 0.0
		_die()
		return

	_start_hit_flash()


func _die() -> void:
	if not is_alive:
		return

	var burst_color := get_effect_color()
	var burst_scale := get_visual_scale()

	# P15 爆裂词缀：先进入预警状态，0.8s 后爆炸再回收。
	if _affix == Affix.EXPLODE:
		is_alive = false
		visible = false
		_explode_timer = AFFIX_EXPLODE_DELAY
		# 死亡爆裂照常播放（表现），但不立刻回收。
		DeathBurstPoolScript.spawn_at(global_position, burst_color, burst_scale)
		Game.register_kill()
		SoundManager.play("enemy_die")
		queue_redraw()
		return

	# P15 分裂词缀：死亡瞬间生成 2 只普通夜魇。
	if _affix == Affix.SPLIT:
		var spawner := get_tree().get_first_node_in_group(&"spawner")
		if spawner != null and spawner.has_method(&"spawn_normal_at"):
			for _i in 2:
				spawner.call(&"spawn_normal_at", global_position)

	is_alive = false
	# 先播放死亡爆裂，再把敌人交还对象池；爆裂节点在 World 下独立存活。
	DeathBurstPoolScript.spawn_at(global_position, burst_color, burst_scale)
	Game.register_kill()
	SoundManager.play("enemy_die")

	# 普通 / 疾行：1 颗 1 点小宝石；精英：1 颗 5 点大宝石 + 回血包。
	# 回血包向右偏 18px，避免和大宝石完全重叠、看不见绿色十字。
	if kind == Kind.ELITE:
		GemPoolScript.spawn_at(global_position, ELITE_GEM_VALUE)
		HealPackPoolScript.spawn_at(global_position + Vector2(18.0, 0.0))
	else:
		GemPoolScript.spawn_at(global_position)

	died.emit(self)


## P13 敌人类型描边 / 特效（在精灵之上绘制）。
## 疾行魇画速度弧线；精英魇将画金色光环；普通夜魇画隐约暗紫外环。
func _draw() -> void:
	# P15 爆裂词缀预警圈（在 is_alive=false 后仍绘制）
	if _explode_timer > 0.0:
		_draw_explode_warning()
		return

	if not is_alive:
		return

	match kind:
		Kind.SWIFT:
			# 疾行魇：两道红色运动弧线
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.015)
			for i in 2:
				var angle := TAU * float(i) / 2.0 + Time.get_ticks_msec() * 0.003
				draw_arc(Vector2.ZERO, RADIUS * 0.85, angle, angle + PI * 0.6,
					16, Color(1.0, 0.28, 0.42, 0.45 * pulse), 2.5, false)
		Kind.ELITE:
			# 精英魇将：金色双环 + 外圈刺状装饰
			draw_circle(Vector2.ZERO, RADIUS * 1.24, Color(1.0, 0.78, 0.22, 1.0))
			draw_circle(Vector2.ZERO, RADIUS * 1.13, Color(1.0, 0.92, 0.55, 0.65))
			draw_arc(Vector2.ZERO, RADIUS * 1.36, 0.0, TAU, 32, Color(1.0, 0.84, 0.32, 0.55), 2.5, true)
			# 8 根外刺
			for i in 8:
				var a := TAU * float(i) / 8.0
				var inner := Vector2.from_angle(a) * RADIUS * 1.18
				var outer := Vector2.from_angle(a) * RADIUS * 1.50
				draw_line(inner, outer, Color(1.0, 0.78, 0.22, 0.60), 2.0, true)
		Kind.NORMAL:
			# 普通夜魇：隐约的暗紫外环
			var pulse := 0.4 + 0.2 * sin(Time.get_ticks_msec() * 0.008)
			draw_arc(Vector2.ZERO, RADIUS * 1.15, 0.0, TAU, 24,
				Color(0.55, 0.22, 0.75, 0.25 * pulse), 1.5, true)


func _physics_process(delta: float) -> void:
	# P15 爆裂词缀：预警倒计时（在 is_alive=false 之后继续跑）。
	if _explode_timer > 0.0:
		_tick_explode(delta)
		return

	if not is_alive:
		return

	# 闪白计时放在索敌之前：没有目标 / 玩家死亡时也能按时恢复原色。
	_tick_hit_flash(delta)
	# 冰冻计时同样放在索敌之前，保证没有目标时也会按时解冻。
	_tick_freeze(delta)
	# 漂浮动画：在基础 offset 上叠加 sin 波，贴合飘着移动的感觉。
	_tick_float(delta)

	var target := _resolve_target()
	if target == null:
		# 没有目标也要消费掉池里写入的分离状态，避免淡出期间累积到下一帧突然弹开。
		global_position += separation_offset + separation_push * delta
		separation_offset = Vector2.ZERO
		separation_push = Vector2.ZERO
		return

	_tick_slow(delta)
	if is_frozen():
		_knockback_velocity = Vector2.ZERO

	var to_target := target.global_position - global_position
	var move_velocity := Vector2.ZERO
	if to_target.length_squared() > 0.01:
		# 每帧朝玩家移动（分离推力由 Spawner 统一计算并写入）
		move_velocity = to_target.normalized() * get_effective_move_speed()

	global_position += (move_velocity + separation_push + _knockback_velocity) * delta
	# 分离修正统一在这里应用一次（Spawner 只累加，不逐对写位置）。
	global_position += separation_offset
	separation_offset = Vector2.ZERO
	separation_push = Vector2.ZERO
	_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, KNOCKBACK_DECELERATION * delta)

	_tick_contact_damage(target, delta)


## 上下漂浮动画：sin 波叠加到 sprite offset.y，幅度 3px，缓慢柔和。
func _tick_float(delta: float) -> void:
	if not is_instance_valid(_sprite):
		return
	_float_time += delta
	var float_y := sin(_float_time * FLOAT_SPEED) * FLOAT_AMPLITUDE
	_sprite.offset = _base_offset + Vector2(0.0, float_y)


## 冰冻倒计时：到点后恢复移动。
func _tick_freeze(delta: float) -> void:
	if _freeze_left <= 0.0:
		return
	_freeze_left = maxf(_freeze_left - delta, 0.0)


## 减速倒计时：到点后恢复原速。
func _tick_slow(delta: float) -> void:
	if _slow_left <= 0.0:
		return

	_slow_left = maxf(_slow_left - delta, 0.0)
	if _slow_left <= 0.0:
		_slow_factor = 0.0


## 接触伤害：普通 / 疾行 8 点，精英 16 点，每个敌人各自 0.8s 冷却。
## 玩家自己的无敌帧由 player.take_damage() 负责忽略，这里只管「出手」。
func _tick_contact_damage(target: Node2D, delta: float) -> void:
	if _damage_left > 0.0:
		_damage_left = maxf(_damage_left - delta, 0.0)
		if _damage_left > 0.0:
			return

	# 用平方距离比较，避免每帧开方；体型越大接触判定越远。
	var contact_radius := get_contact_radius()
	if global_position.distance_squared_to(target.global_position) > contact_radius * contact_radius:
		return

	if not target.has_method(&"take_damage"):
		return

	target.take_damage(get_contact_damage())
	_damage_left = DAMAGE_COOLDOWN


# ------------------------------------------------------------------ P15 精英词缀

## 从四个词缀中等概率随机选一个。
func _pick_random_affix() -> Affix:
	var roll := randi_range(0, 3)
	match roll:
		0: return Affix.SPEED
		1: return Affix.TANK
		2: return Affix.EXPLODE
		_: return Affix.SPLIT


## 应用词缀数值加成（在 spawn() 的基础数值计算之后调用）。
func _apply_affix_stats() -> void:
	match _affix:
		Affix.SPEED:
			move_speed *= AFFIX_SPEED_MULT
		Affix.TANK:
			max_hp *= AFFIX_TANK_HP_MULT
			hp = max_hp


## 更新头顶词缀标签与 sprite 染色。
func _apply_affix_visuals() -> void:
	if not is_instance_valid(_affix_label):
		return

	if _affix == Affix.NONE:
		_affix_label.visible = false
		return

	var name_str: String = AFFIX_NAMES.get(_affix, "")
	var color: Color = AFFIX_COLORS.get(_affix, Color.WHITE)

	_affix_label.text = name_str
	_affix_label.add_theme_color_override(&"font_color", color)
	_affix_label.visible = true

	# 精英精灵染色：在基础 modulate 上混合词缀色（50% 原色 + 50% 词缀色）
	if is_instance_valid(_sprite):
		_sprite.modulate = color.lerp(Color.WHITE, 0.50)


# ---------------------------------------------------------------- P17 五行属性

## 更新头顶五行属性小字（无属性 / 没有该节点时隐藏）。
func _apply_element_visuals() -> void:
	if not is_instance_valid(_element_label):
		return

	if element == Elements.Element.NONE:
		_element_label.visible = false
		return

	_element_label.text = Elements.name_of(element)
	_element_label.add_theme_color_override(&"font_color", Elements.color_of(element))
	_element_label.visible = true


## 当前敌人属性（自检 / 调试用）；NONE = 无属性。
func get_element() -> int:
	return element


## 当前敌人属性显示名（无属性返回空串）。
func get_element_name() -> String:
	return Elements.name_of(element)


## 爆裂词缀：预警倒计时，到点后检查玩家距离并造成范围伤害。
func _tick_explode(delta: float) -> void:
	_explode_timer -= delta
	if _explode_timer <= 0.0:
		_deal_explode_damage()
		# 回收回池
		died.emit(self)
		return
	queue_redraw()


## 对预警圈内的玩家造成爆裂伤害。
func _deal_explode_damage() -> void:
	var player := _find_nearest_alive_player()
	if player == null or not is_instance_valid(player):
		return
	if global_position.distance_squared_to(player.global_position) > AFFIX_EXPLODE_RADIUS * AFFIX_EXPLODE_RADIUS:
		return
	if not player.has_method(&"take_damage"):
		return
	var dmg := get_contact_damage() * AFFIX_EXPLODE_DAMAGE_MULT
	player.call(&"take_damage", dmg)


## 绘制爆炸预警圈（由 _draw() 在 explode 倒计时期间调用）。
func _draw_explode_warning() -> void:
	var t := 1.0 - (_explode_timer / AFFIX_EXPLODE_DELAY)
	var alpha := 0.25 + 0.45 * sin(t * 12.0)  # 闪烁
	var radius := AFFIX_EXPLODE_RADIUS * (0.60 + 0.40 * t)  # 逐渐扩大
	draw_circle(Vector2.ZERO, radius, Color(1.0, 0.15, 0.08, alpha))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(1.0, 0.25, 0.10, alpha * 1.3), 3.0, true)


func _resolve_target() -> Node2D:
	# P20 双人模式：每帧重新索敌，跳过倒地/死亡玩家（与 boss.gd 一致）。
	if Game.is_coop():
		return _find_nearest_alive_player()
	if is_instance_valid(_target):
		return _target
	_target = _find_nearest_alive_player()
	return _target


## P20：在 player 组中找最近的未倒地玩家。
func _find_nearest_alive_player() -> Node2D:
	var players := get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_dist := INF

	for p in players:
		if not is_instance_valid(p):
			continue
		# 跳过倒地玩家（不可被索敌）。
		if bool(p.get("is_down")):
			continue
		if bool(p.get("is_dead")):
			continue
		var d2 := global_position.distance_squared_to(p.global_position)
		if d2 < best_dist:
			best_dist = d2
			best = p as Node2D

	return best