extends Node
## 玩家技能管理（挂在 Player 下）：持有技能列表 + 各自冷却计时，冷却结束自动施放。
##
## P8 起支持 5 个主动技能：
##   - 爆裂火球：自动索敌发射投射物（对象池 64 个）
##   - 缠绕毒藤：每 4 秒在敌群最密集处种下持续伤害 / 减速区域；持有木时另有被动回血
##   - 寒冰环  ：以玩家为中心扩散的冰环，命中造成伤害并减速
##   - 飞剑    ：自动锁定最近敌人，穿透多个目标；Lv3/Lv5 增加飞剑数量
##   - 地刺岩阵：在玩家周围随机刺出地刺，造成伤害并击退；持有土时玩家减伤
##
## 技能位上限 4（当前 5 个技能，任意组合最多持有 4 个）。
## 所有数值都来自 data/skills.gd，本脚本不写死任何技能数值。
##
## 全局乘区（属性卡）：
##   damage_multiplier   —— 全伤害 +8%：所有技能在施放时统一乘一次
##   cooldown_multiplier —— 冷却 −5%：所有技能开始冷却时统一乘一次
## 禁止在单个技能分支里直接改数值；新技能也要走 _scaled_config / _start_cooldown。
##
## 对象池：火球 64 个、飞剑 24 把；毒藤 / 冰环 / 地刺各复用一个实例。
## 运行期绝不 instantiate / queue_free（和敌人池一个套路）。
##
## P11 相生融合：
##   - 五个相生对（木火 / 火土 / 土金 / 金水 / 水木）双方都 ≥Lv.3 时，
##     自动获得对应融合技能；融合不占技能位，原技能保留。
##   - 融合独立冷却，自动施放；解锁瞬间发 fusion_triggered 给 HUD 闪提示字。

const Skills = preload("res://data/skills.gd")
## P17 五行属性表（技能 / 融合 id → 属性；伤害倍率在 Enemy.take_damage 里结算）。
const Elements = preload("res://data/elements.gd")
const PROJECTILE_SCENE: PackedScene = preload("res://projectile.tscn")
const VINES_SCENE: PackedScene = preload("res://vines.tscn")
const FROST_RING_SCENE: PackedScene = preload("res://frost_ring.tscn")
const SWORD_SCENE: PackedScene = preload("res://sword_projectile.tscn")
const EARTH_SPIKES_SCENE: PackedScene = preload("res://earth_spikes.tscn")
const WILDFIRE_SCENE: PackedScene = preload("res://wildfire.tscn")
const LAVA_ERUPTION_SCENE: PackedScene = preload("res://lava_eruption.tscn")
const HEALING_SPRING_SCENE: PackedScene = preload("res://healing_spring.tscn")

## P11：融合技能解锁时发出，HUD 在屏幕中央显示「融合！XXX」。
signal fusion_triggered(display_name: String)

## 投射物预生成数量。
const PROJECTILE_POOL_SIZE: int = 64
## 飞剑预生成数量（一次最多 3 把，飞行时间很短，24 把足够轮转）。
const SWORD_POOL_SIZE: int = 24

## 火球技能等级（1~5）。
@export_range(1, 5, 1) var fireball_level: int = 1
## 木系技能等级（技能未解锁时该值只用于编辑器调试）。
@export_range(1, 5, 1) var wood_level: int = 1
## 水系技能等级（技能未解锁时该值只用于编辑器调试）。
@export_range(1, 5, 1) var frost_level: int = 1
## 金系技能等级（技能未解锁时该值只用于编辑器调试）。
@export_range(1, 5, 1) var metal_level: int = 1
## 土系技能等级（技能未解锁时该值只用于编辑器调试）。
@export_range(1, 5, 1) var earth_level: int = 1
## 投射物 / 技能特效挂到哪个节点下（默认 ../.. 即 World，让它们用世界坐标并参与 y 排序）。
@export var projectile_container_path: NodePath = ^"../.."

## 全伤害倍率（属性卡「全伤害 +8%」按乘算叠加）。所有技能施放时统一应用。
var damage_multiplier: float = 1.0
## 冷却倍率（属性卡「冷却 −5%」按乘算叠加）。所有技能开始冷却时统一应用。
var cooldown_multiplier: float = 1.0

## 技能列表。每个技能一个字典，字段：
##   id            技能 id（Skills.FIREBALL_ID 等）
##   name          显示名
##   level         当前等级
##   config        该等级的数值（从 data/skills.gd 拷出来的副本）
##   cooldown      冷却总时长（秒）
##   cooldown_left 距离下次可开火还剩多少秒（0 = 就绪）
var _skills: Array[Dictionary] = []

## P11 已解锁的融合技能。字段与主动技能类似，但不占技能位：
##   id / name / config / cooldown / cooldown_left
var _fusions: Array[Dictionary] = []
## 每个融合技能本次对局已成功施放次数（自检 / 调试用）。
var _fusion_cast_counts: Dictionary = {}

## 玩家节点（本节点的父节点）。
var _player: Node2D = null

## 投射物池：全部 / 空闲（都是 projectile.tscn 的实例，逻辑按鸭子类型调用）。
var _projectiles: Array = []
var _free_projectiles: Array = []
## 飞剑池：全部 / 空闲。
var _swords: Array = []
var _free_swords: Array = []
## 池是否已经建好（建池被推迟到本帧末尾，见 _ready 注释）。
var _pool_ready: bool = false

## 毒藤 / 冰环 / 地刺各复用一个实例（冷却时间都长于特效时长，不会重叠）。
## 不写 Node2D 静态类型：这些脚本没有 class_name，按鸭子类型调用 activate / despawn。
var _vines_fx = null
var _frost_fx = null
var _earth_fx = null
## P11 融合特效：火海 / 熔岩 / 回春圈各复用一个实例。
var _wildfire_fx = null
var _lava_fx = null
var _healing_fx = null
## 技能特效是否已经建好。
var _effects_ready: bool = false


func _ready() -> void:
	_player = get_parent() as Node2D
	if _player == null:
		push_error("[SkillManager] 必须挂在玩家节点下（父节点需为 Node2D）")
		set_process(false)
		return

	var container := _resolve_projectile_container()
	if container == null:
		set_process(false)
		return

	_init_skills()

	# 建池必须推迟到本帧末尾：_ready 触发时祖先节点还处于「正在设置子节点」状态，
	# 此时往 World 里 add_child 会被引擎拒绝（Parent node is busy setting up children）。
	_build_projectile_pool.call_deferred(container)
	_build_skill_effects.call_deferred(container)


## 初始化技能列表：开局只有火球；其他技能通过升级卡 add_skill() 解锁。
func _init_skills() -> void:
	_append_skill(Skills.FIREBALL_ID, clampi(fireball_level, 1, Skills.FIREBALL_MAX_LEVEL))

	_refresh_fusions()


## 按 id 新建一个技能条目（数值整份从 data/skills.gd 拷贝）。
func _append_skill(skill_id: StringName, level_value: int) -> void:
	if not Skills.is_valid_skill(skill_id):
		push_warning("[SkillManager] 未知技能 id：%s" % String(skill_id))
		return
	if has_skill(skill_id):
		return
	if _skills.size() >= Skills.MAX_SKILL_SLOTS:
		push_warning("[SkillManager] 技能位已满（%d），无法加入 %s" % [Skills.MAX_SKILL_SLOTS, String(skill_id)])
		return

	var level := clampi(level_value, 1, Skills.skill_max_level(skill_id))
	var config: Dictionary = Skills.skill_config(skill_id, level).duplicate(true)
	_skills.append({
		"id": skill_id,
		"name": Skills.skill_name(skill_id),
		"level": level,
		"config": config,
		"cooldown": float(config["cooldown"]),
		"cooldown_left": 0.0,
	})
	_refresh_earth_passive()
	_refresh_fusions()


# -------------------------------------------------------------------- 冷却 / 开火

func _process(delta: float) -> void:
	if not _pool_ready or not _effects_ready:
		return
	if _is_player_dead():
		return

	for skill in _skills:
		_tick_skill(skill, delta)

	for fusion in _fusions:
		_tick_fusion(fusion, delta)

	_apply_wood_regen(delta)


## 木·缠绕毒藤的元素被动：只要持有木技能，每秒回复 0.3×等级 HP。
## 与是否站在毒藤范围内无关；回血数值由当前木等级从 data/skills.gd 读取。
func _apply_wood_regen(delta: float) -> void:
	var wood := _find_skill(Skills.WOOD_VINES_ID)
	if wood.is_empty():
		return

	var config: Dictionary = wood["config"]
	var regen := float(config.get("regen_per_sec", 0.0))
	if regen <= 0.0:
		return

	if _player.has_method(&"heal"):
		# 用 call() 走动态派发：_player 的静态类型是 Node2D，heal() 在 player.gd 上。
		_player.call(&"heal", regen * delta)


## 土·地刺岩阵的元素被动：持有土技能时，玩家受到的伤害 ×(1 − 3%×等级)。
## 实际扣血只在 player.take_damage() 里结算一次；这里只负责把倍率刷给玩家。
## 技能解锁 / 升级 / 重载时调用，不需要每帧重复设置。
func _refresh_earth_passive() -> void:
	if _player == null:
		return

	var reduction := 0.0
	var earth := _find_skill(Skills.EARTH_SPIKES_ID)
	if not earth.is_empty():
		var config: Dictionary = earth["config"]
		reduction = float(config.get("damage_reduction", 0.03 * float(earth["level"])))

	var multiplier := 1.0 - clampf(reduction, 0.0, 0.95)
	if _player.has_method(&"set_damage_taken_multiplier"):
		_player.call(&"set_damage_taken_multiplier", multiplier)


## 冷却倒计时；到点后按技能 id 分派。
func _tick_skill(skill: Dictionary, delta: float) -> void:
	var left: float = skill["cooldown_left"]
	if left > 0.0:
		left = maxf(left - delta, 0.0)
		skill["cooldown_left"] = left
		if left > 0.0:
			return

	match skill["id"]:
		Skills.FIREBALL_ID:
			_try_cast_fireball(skill)
		Skills.WOOD_VINES_ID:
			_try_cast_wood_vines(skill)
		Skills.FROST_RING_ID:
			_try_cast_frost_ring(skill)
		Skills.METAL_SWORD_ID:
			_try_cast_metal_sword(skill)
		Skills.EARTH_SPIKES_ID:
			_try_cast_earth_spikes(skill)
		_:
			pass


## 统一的冷却入口：基础冷却 × 全局冷却倍率。禁止技能分支直接写 cooldown_left。
func _start_cooldown(skill: Dictionary) -> void:
	skill["cooldown_left"] = _effective_cooldown(float(skill["cooldown"]))


## 基础冷却（秒）→ 实际冷却（秒）。
func _effective_cooldown(base_cooldown: float) -> float:
	return maxf(base_cooldown * maxf(cooldown_multiplier, 0.05), 0.05)


## 统一的伤害入口：所有技能的伤害字段在施放前都拷一份配置并乘一次全局伤害倍率。
## 支持 damage（单体/范围伤害）与 tick_damage（持续伤害）两种字段。
## P18：传 skill_id 时再乘「五行祭坛」对该属性的叠加倍率（融合按最高的一支算）。
func _scaled_config(config: Dictionary, skill_id: StringName = &"") -> Dictionary:
	var scaled: Dictionary = config.duplicate(true)
	var mult := maxf(damage_multiplier, 0.0)
	if skill_id != &"":
		mult *= Game.get_element_damage_multiplier(Elements.for_skill(skill_id))
	if scaled.has("damage"):
		scaled["damage"] = float(scaled["damage"]) * mult
	if scaled.has("tick_damage"):
		scaled["tick_damage"] = float(scaled["tick_damage"]) * mult
	return scaled


# ------------------------------------------------------------- P11 相生融合

## 检查所有相生对：双方都 ≥ FUSION_LEVEL_REQUIRED 且尚未解锁时，
## 自动加入融合技能并发出 fusion_triggered（不消耗技能位，原技能保留）。
## 升级 / 解锁技能后都会调用；已解锁的不会重复触发。
func _refresh_fusions() -> void:
	for fusion_id in Skills.FUSION_IDS:
		if has_fusion(fusion_id):
			continue

		var members: Array = Skills.FUSION_MEMBERS.get(fusion_id, [])
		if members.size() < 2:
			continue
		if get_skill_level(members[0]) < Skills.FUSION_LEVEL_REQUIRED:
			continue
		if get_skill_level(members[1]) < Skills.FUSION_LEVEL_REQUIRED:
			continue

		var config: Dictionary = Skills.fusion_config(fusion_id)
		if config.is_empty():
			push_warning("[SkillManager] 融合 %s 没有配置数值" % String(fusion_id))
			continue

		var display_name := Skills.fusion_name(fusion_id)
		_fusions.append({
			"id": fusion_id,
			"name": display_name,
			"config": config.duplicate(true),
			"cooldown": float(config.get("cooldown", 10.0)),
			"cooldown_left": 0.0,
		})
		_fusion_cast_counts[fusion_id] = 0
		print("[SkillManager] 相生融合解锁：%s（%s + %s 均 ≥ Lv.%d）"
			% [display_name, Skills.skill_name(members[0]), Skills.skill_name(members[1]), Skills.FUSION_LEVEL_REQUIRED])
		fusion_triggered.emit(display_name)


## 融合独立冷却：到点后尝试施放；没有合适目标时保持就绪，下一帧继续尝试。
func _tick_fusion(fusion: Dictionary, delta: float) -> void:
	var left := float(fusion.get("cooldown_left", 0.0))
	if left > 0.0:
		left = maxf(left - delta, 0.0)
		fusion["cooldown_left"] = left
		if left > 0.0:
			return

	_cast_fusion(fusion)


## 按融合 id 分派施放。返回是否真的放出去了（没目标 / 特效占用中返回 false）。
func _cast_fusion(fusion: Dictionary) -> bool:
	var fusion_id: StringName = fusion.get("id", &"")
	var config: Dictionary = fusion.get("config", {})
	var cast := false

	match fusion_id:
		Skills.FUSION_FIRE_SEA_ID:
			cast = _cast_fire_sea(config)
		Skills.FUSION_LAVA_ID:
			cast = _cast_lava_eruption(config)
		Skills.FUSION_SHIELD_ID:
			cast = _cast_golden_bell(config)
		Skills.FUSION_SWORD_RAIN_ID:
			cast = _cast_sword_rain_fusion(config)
		Skills.FUSION_REJUVENATION_ID:
			cast = _cast_rejuvenation(config)
		_:
			push_warning("[SkillManager] 未知融合 id：%s" % String(fusion_id))

	if not cast:
		return false

	fusion["cooldown_left"] = maxf(float(fusion.get("cooldown", 10.0)), 0.05)
	_fusion_cast_counts[fusion_id] = int(_fusion_cast_counts.get(fusion_id, 0)) + 1
	SoundManager.play("skill_fusion")
	return true


## 木 + 火「燎原火海」：在最密怪群中心铺一片持续燃烧的火海。
func _cast_fire_sea(config: Dictionary) -> bool:
	if _wildfire_fx == null or bool(_wildfire_fx.is_active):
		return false

	var cluster := _find_densest_cluster(float(config.get("radius", 110.0)))
	if cluster.is_empty():
		return false

	_wildfire_fx.activate(
		cluster["center"],
		_scaled_config(config, Skills.FUSION_FIRE_SEA_ID),
		Elements.for_skill(Skills.FUSION_FIRE_SEA_ID)
	)
	return true


## 火 + 土「熔岩喷发」：以玩家为中心随机喷出 5 根熔岩柱（高伤 + 击退）。
func _cast_lava_eruption(config: Dictionary) -> bool:
	if _lava_fx == null or bool(_lava_fx.is_active):
		return false

	var reach := float(config.get("cast_range", 220.0)) + float(config.get("spike_radius", 42.0))
	if _find_nearest_enemy(reach) == null:
		return false

	_lava_fx.activate(
		_player.global_position,
		_scaled_config(config, Skills.FUSION_LAVA_ID),
		Elements.for_skill(Skills.FUSION_LAVA_ID)
	)
	return true


## 土 + 金「金钟罩」：获得生命上限 25% 的护盾，持续 5 秒。无需敌人也能施放。
func _cast_golden_bell(config: Dictionary) -> bool:
	if not _player.has_method(&"apply_shield"):
		return false

	var max_hp := 100.0
	if "max_hp" in _player:
		max_hp = float(_player.max_hp)
	var shield := max_hp * clampf(float(config.get("shield_ratio", 0.25)), 0.0, 1.0)
	if shield <= 0.0:
		return false

	_player.call(&"apply_shield", shield, float(config.get("duration", 5.0)))
	return true


## 金 + 水「寒锋剑雨」：朝最密方向扇形射出 8 把穿透飞剑（命中冰冻 1 秒）。
func _cast_sword_rain_fusion(config: Dictionary) -> bool:
	var cluster := _find_densest_cluster(float(config.get("cast_range", Skills.WOOD_VINES_CAST_RANGE)))
	if cluster.is_empty():
		return false

	_cast_sword_rain(cluster["center"], _scaled_config(config, Skills.FUSION_SWORD_RAIN_ID))
	return true


## 扇形剑雨：每把剑按 fan_angle 均分，朝目标方向左右展开。
func _cast_sword_rain(target_position: Vector2, config: Dictionary) -> void:
	var origin := _player.global_position
	var aim := target_position - origin
	var base_angle := aim.angle() if aim.length_squared() > 0.0001 else 0.0
	var count := maxi(int(config.get("sword_count", 8)), 1)
	var fan := maxf(float(config.get("fan_angle", PI / 3.0)), 0.0)
	var step := fan / float(maxi(count - 1, 1))
	var first := -fan * 0.5

	for i in count:
		var direction := Vector2.from_angle(base_angle + first + step * float(i))
		var spawn_position := origin + direction * Skills.METAL_SWORD_MUZZLE_OFFSET
		_launch_sword(
			spawn_position,
			direction,
			config,
			Elements.for_skill(Skills.FUSION_SWORD_RAIN_ID)
		)


## 水 + 木「回春活水」：立刻回复 6 HP，脚下留下 4 秒回复圈（圈内每秒 +2）。
func _cast_rejuvenation(config: Dictionary) -> bool:
	if _healing_fx == null or bool(_healing_fx.is_active):
		return false

	_healing_fx.activate(
		_player.global_position,
		_scaled_config(config, Skills.FUSION_REJUVENATION_ID),
		_player
	)
	return true



## 冷却好了：找射程内最近的存活敌人，朝它的方向放一组火球。
## 射程内没有敌人就保持「就绪」状态（不空放、也不刷新冷却），敌人一进射程立刻开火。
func _try_cast_fireball(skill: Dictionary) -> void:
	var target := _find_nearest_enemy(Skills.FIREBALL_MAX_RANGE)
	if target == null:
		return

	_cast_fireballs(target.global_position, _scaled_config(skill["config"], Skills.FIREBALL_ID))
	_start_cooldown(skill)


## 朝 target_position 发射一整组火球（火球数 > 1 时按 Skills.FIREBALL_SPREAD 扇形展开）。
func _cast_fireballs(target_position: Vector2, config: Dictionary) -> void:
	var origin := _player.global_position
	var aim := target_position - origin
	var base_angle := aim.angle() if aim.length_squared() > 0.0001 else 0.0

	SoundManager.play("fireball")

	var count := maxi(int(config["projectile_count"]), 1)
	var step := Skills.FIREBALL_SPREAD
	var first := -step * float(count - 1) * 0.5

	for i in count:
		var direction := Vector2.from_angle(base_angle + first + step * float(i))
		var spawn_position := origin + direction * Skills.FIREBALL_MUZZLE_OFFSET
		_launch_projectile(
			spawn_position,
			direction,
			config,
			Elements.for_skill(Skills.FIREBALL_ID)
		)


func _launch_projectile(
	spawn_position: Vector2,
	direction: Vector2,
	config: Dictionary,
	elements: Array = []
) -> void:
	var projectile = _take_projectile()
	if projectile == null:
		push_warning("[SkillManager] 火球池已用尽（%d 个），本发跳过" % PROJECTILE_POOL_SIZE)
		return

	projectile.launch(
		spawn_position,
		direction,
		float(config["damage"]),
		float(config["explosion_radius"]),
		elements
	)


# --------------------------------------------------------------- 木 / 水 施放

## 木·缠绕毒藤：在敌群最密集处种一片毒藤。
## 场上没有敌人时保持「就绪」，敌人一出现立刻施放。
func _try_cast_wood_vines(skill: Dictionary) -> void:
	if _vines_fx == null or bool(_vines_fx.is_active):
		return

	var radius := float(skill["config"]["radius"])
	var cluster := _find_densest_cluster(radius)
	if cluster.is_empty():
		return

	_vines_fx.activate(
		cluster["center"],
		_scaled_config(skill["config"], Skills.WOOD_VINES_ID),
		_player,
		Elements.for_skill(Skills.WOOD_VINES_ID)
	)
	SoundManager.play("skill_wood")
	_start_cooldown(skill)


## 水·寒冰环：以玩家为中心扩散。
## 最终半径内没有敌人时不空放，保持就绪。
func _try_cast_frost_ring(skill: Dictionary) -> void:
	if _frost_fx == null or bool(_frost_fx.is_active):
		return

	var radius := float(skill["config"]["radius"])
	if _find_nearest_enemy(radius) == null:
		return

	_frost_fx.activate(
		_player.global_position,
		_scaled_config(skill["config"], Skills.FROST_RING_ID),
		Elements.for_skill(Skills.FROST_RING_ID)
	)
	SoundManager.play("skill_water")
	_start_cooldown(skill)


## 金·飞剑：自动锁定最近的敌人，每次飞剑数按等级表。
## 多把飞剑时优先分配给最近的若干个不同目标；目标不足则重复瞄准最近的敌人。
func _try_cast_metal_sword(skill: Dictionary) -> void:
	var config: Dictionary = skill["config"]
	var count := maxi(int(config.get("sword_count", 1)), 1)
	var targets := _nearest_enemies(Skills.METAL_SWORD_MAX_RANGE, count)
	if targets.is_empty():
		return

	_cast_swords(targets, _scaled_config(config, Skills.METAL_SWORD_ID))
	SoundManager.play("skill_metal")
	_start_cooldown(skill)


## 朝 targets 中的敌人各发射一把飞剑（多出的飞剑重复瞄准最近目标）。
func _cast_swords(targets: Array, config: Dictionary) -> void:
	var origin := _player.global_position
	var count := maxi(int(config.get("sword_count", targets.size())), 1)

	for i in count:
		var target := targets[i % targets.size()] as Node2D
		if target == null:
			continue

		var aim := target.global_position - origin
		if aim.length_squared() < 0.0001:
			continue
		var direction := aim.normalized()
		var spawn_position := origin + direction * Skills.METAL_SWORD_MUZZLE_OFFSET
		_launch_sword(
			spawn_position,
			direction,
			config,
			Elements.for_skill(Skills.METAL_SWORD_ID)
		)


func _launch_sword(
	spawn_position: Vector2,
	direction: Vector2,
	config: Dictionary,
	elements: Array = []
) -> void:
	var sword = _take_sword()
	if sword == null:
		push_warning("[SkillManager] 飞剑池已用尽（%d 把），本发跳过" % SWORD_POOL_SIZE)
		return

	sword.launch(
		spawn_position,
		direction,
		float(config["damage"]),
		Skills.METAL_SWORD_SPEED,
		Skills.METAL_SWORD_MAX_RANGE,
		int(config["pierce"]),
		float(config.get("freeze_duration", 0.0)),
		elements
	)


## 土·地刺岩阵：在玩家周围随机刺出地刺，命中造成伤害并击退。
## 施放范围内没有敌人时不空放；持有土的减伤由 _refresh_earth_passive() 统一刷新。
func _try_cast_earth_spikes(skill: Dictionary) -> void:
	if _earth_fx == null or bool(_earth_fx.is_active):
		return

	var config: Dictionary = skill["config"]
	var cast_range := float(config["radius"]) + float(config["spike_radius"])
	if _find_nearest_enemy(cast_range) == null:
		return

	_earth_fx.activate(
		_player.global_position,
		_scaled_config(config, Skills.EARTH_SPIKES_ID),
		_player,
		Elements.for_skill(Skills.EARTH_SPIKES_ID)
	)
	SoundManager.play("skill_earth")
	_start_cooldown(skill)


## 在玩家 WOOD_VINES_CAST_RANGE 内找最密集的一群敌人，返回 {"center": Vector2}。
## 密度 = 以某个敌人为圆心、radius 内的存活敌人数；落点取这一群敌人的重心。
## 找不到敌人时返回空字典。
func _find_densest_cluster(radius: float) -> Dictionary:
	var candidates := _alive_enemies()
	if candidates.is_empty():
		return {}

	var origin := _player.global_position
	var range_sq := Skills.WOOD_VINES_CAST_RANGE * Skills.WOOD_VINES_CAST_RANGE
	var radius_sq := maxf(radius, 1.0) * maxf(radius, 1.0)

	var best_count := 0
	var best_center := Vector2.ZERO
	var best_player_dist := INF

	for candidate in candidates:
		if origin.distance_squared_to(candidate.global_position) > range_sq:
			continue

		var count := 0
		var sum := Vector2.ZERO
		for other in candidates:
			if candidate.global_position.distance_squared_to(other.global_position) <= radius_sq:
				count += 1
				sum += other.global_position

		var player_dist := origin.distance_squared_to(candidate.global_position)
		if count > best_count or (count == best_count and player_dist < best_player_dist):
			best_count = count
			best_center = sum / float(maxi(count, 1))
			best_player_dist = player_dist

	if best_count <= 0:
		return {}
	return {"center": best_center}


## 所有存活的敌人节点（池里休眠的已过滤）。
func _alive_enemies() -> Array:
	var result: Array = []
	for enemy in _enemy_nodes():
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node != null:
			result.append(node)
	return result


## 找 max_distance 内最近的存活敌人；找不到返回 null。
func _find_nearest_enemy(max_distance: float) -> Node2D:
	var origin := _player.global_position
	var best: Node2D = null
	var best_sq := max_distance * max_distance

	for enemy in _enemy_nodes():
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue

		var node := enemy as Node2D
		if node == null:
			continue

		var d_sq := origin.distance_squared_to(node.global_position)
		if d_sq <= best_sq:
			best_sq = d_sq
			best = node

	return best


## 找 max_distance 内最近的 limit 个存活敌人（按距离升序）；不足时返回已有的。
func _nearest_enemies(max_distance: float, limit: int) -> Array:
	var origin := _player.global_position
	var max_sq := max_distance * max_distance
	var found: Array = []

	for enemy in _enemy_nodes():
		if not is_instance_valid(enemy) or not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node == null:
			continue
		if origin.distance_squared_to(node.global_position) > max_sq:
			continue
		found.append({"node": node, "dist_sq": origin.distance_squared_to(node.global_position)})

	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)

	var result: Array = []
	for i in mini(limit, found.size()):
		result.append(found[i]["node"])
	return result


## 场景里所有敌人（"enemy" 组，含池里休眠的，调用方自己用 is_alive 过滤）。
func _enemy_nodes() -> Array:
	var nodes: Array = get_tree().get_nodes_in_group(&"enemy")
	return nodes


func _is_player_dead() -> bool:
	if ("is_down" in _player) and bool(_player.is_down):
		return true
	return ("is_dead" in _player) and bool(_player.is_dead)


# ------------------------------------------------------------------ 投射物对象池

func _resolve_projectile_container() -> Node2D:
	if not projectile_container_path.is_empty():
		var node := get_node_or_null(projectile_container_path)
		if node is Node2D:
			return node as Node2D

	# 兜底：玩家的父节点（main.tscn 里就是 World），保证火球用世界坐标
	var parent := _player.get_parent()
	if parent is Node2D:
		return parent as Node2D

	push_error("[SkillManager] 找不到可用的投射物容器节点")
	return null


func _build_projectile_pool(container: Node2D) -> void:
	if not is_instance_valid(container) or not container.is_inside_tree():
		push_error("[SkillManager] 投射物容器不在场景树里，火球池建不起来")
		return

	for i in PROJECTILE_POOL_SIZE:
		var projectile := PROJECTILE_SCENE.instantiate()
		container.add_child(projectile)
		projectile.connect(&"finished", _recycle_projectile)
		projectile.despawn()
		_projectiles.append(projectile)
		_free_projectiles.append(projectile)

	for i in SWORD_POOL_SIZE:
		var sword := SWORD_SCENE.instantiate()
		container.add_child(sword)
		sword.connect(&"finished", _recycle_sword)
		sword.despawn()
		_swords.append(sword)
		_free_swords.append(sword)

	_pool_ready = true


## 毒藤 / 冰环 / 地刺各建一个复用实例（特效时长都短于冷却，不需要多份）。
func _build_skill_effects(container: Node2D) -> void:
	if not is_instance_valid(container) or not container.is_inside_tree():
		push_error("[SkillManager] 特效容器不在场景树里，木 / 水 / 土技能特效建不起来")
		return

	_vines_fx = VINES_SCENE.instantiate() as Node2D
	container.add_child(_vines_fx)
	_vines_fx.despawn()

	_frost_fx = FROST_RING_SCENE.instantiate() as Node2D
	container.add_child(_frost_fx)
	_frost_fx.despawn()

	_earth_fx = EARTH_SPIKES_SCENE.instantiate() as Node2D
	container.add_child(_earth_fx)
	_earth_fx.despawn()

	# P11 融合特效
	_wildfire_fx = WILDFIRE_SCENE.instantiate() as Node2D
	container.add_child(_wildfire_fx)
	_wildfire_fx.despawn()

	_lava_fx = LAVA_ERUPTION_SCENE.instantiate() as Node2D
	container.add_child(_lava_fx)
	_lava_fx.despawn()

	_healing_fx = HEALING_SPRING_SCENE.instantiate() as Node2D
	container.add_child(_healing_fx)
	_healing_fx.despawn()

	_effects_ready = true


func _take_projectile():
	if _free_projectiles.is_empty():
		return null
	return _free_projectiles.pop_back()


## 火球爆炸动画播完 → 回池（运行期不销毁）。
func _recycle_projectile(projectile) -> void:
	if projectile == null:
		return

	projectile.despawn()
	if not _free_projectiles.has(projectile):
		_free_projectiles.append(projectile)


func _take_sword():
	if _free_swords.is_empty():
		return null
	return _free_swords.pop_back()


## 飞剑飞完射程 / 穿透次数用完 → 回池（运行期不销毁）。
func _recycle_sword(sword) -> void:
	if sword == null:
		return

	sword.despawn()
	if not _free_swords.has(sword):
		_free_swords.append(sword)


# ---------------------------------------------------------------------- 对外查询

## 技能列表（只读，HUD / 调试用，别在外部改里面的字典）。
func get_skills() -> Array[Dictionary]:
	return _skills


## 技能位上限（当前规则 4）。
func get_max_skill_slots() -> int:
	return Skills.MAX_SKILL_SLOTS


## 已持有技能数。
func get_skill_count() -> int:
	return _skills.size()


## 是否已持有某个技能。
func has_skill(skill_id: StringName) -> bool:
	return not _find_skill(skill_id).is_empty()


## 某个技能的当前等级；未持有返回 0。
func get_skill_level(skill_id: StringName) -> int:
	var skill := _find_skill(skill_id)
	return int(skill["level"]) if not skill.is_empty() else 0


## 当前持有的技能 id 列表（复制一份，外部改不到内部）。
func get_skill_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for skill in _skills:
		ids.append(skill["id"])
	return ids


# ---------------------------------------------------------------- 融合查询

## 已解锁的融合技能（只读，HUD / 自检用）。
func get_fusions() -> Array[Dictionary]:
	return _fusions


## 已解锁融合数量。
func get_fusion_count() -> int:
	return _fusions.size()


## 已解锁融合的技能 id 列表。
func get_fusion_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for fusion in _fusions:
		ids.append(fusion["id"])
	return ids


## 已解锁融合的显示名（HUD 融合栏用）。
func get_fusion_names() -> Array[String]:
	var names: Array[String] = []
	for fusion in _fusions:
		names.append(String(fusion["name"]))
	return names


## 是否已解锁某个融合。
func has_fusion(fusion_id: StringName) -> bool:
	return not _find_fusion(fusion_id).is_empty()


## 融合距离下次自动施放还剩多少秒；未解锁返回 0。
func get_fusion_cooldown_remaining(fusion_id: StringName) -> float:
	var fusion := _find_fusion(fusion_id)
	return maxf(float(fusion["cooldown_left"]), 0.0) if not fusion.is_empty() else 0.0


## 某个融合本次对局成功施放的次数（自检 / 调试用）。
func get_fusion_cast_count(fusion_id: StringName) -> int:
	return int(_fusion_cast_counts.get(fusion_id, 0))


## 融合特效当前是否正在生效（自检 / 调试用；剑雨为瞬时技能）。
func is_fusion_effect_active(fusion_id: StringName) -> bool:
	match fusion_id:
		Skills.FUSION_FIRE_SEA_ID:
			return _wildfire_fx != null and bool(_wildfire_fx.is_active)
		Skills.FUSION_LAVA_ID:
			return _lava_fx != null and bool(_lava_fx.is_active)
		Skills.FUSION_SHIELD_ID:
			return _player != null and _player.has_method(&"has_shield") and bool(_player.call(&"has_shield"))
		Skills.FUSION_SWORD_RAIN_ID:
			return get_sword_busy_count() > 0
		Skills.FUSION_REJUVENATION_ID:
			return _healing_fx != null and bool(_healing_fx.is_active)
	return false


func _find_fusion(fusion_id: StringName) -> Dictionary:
	for fusion in _fusions:
		if fusion["id"] == fusion_id:
			return fusion
	return {}


## 解锁一个新技能（1 级）。已持有 / 技能位已满 / 未知 id 时返回 false。
func add_skill(skill_id: StringName) -> bool:
	if not Skills.is_valid_skill(skill_id):
		return false
	if has_skill(skill_id):
		return false
	if _skills.size() >= Skills.MAX_SKILL_SLOTS:
		return false

	_append_skill(skill_id, 1)
	return true


## 技能升一级（升级面板选卡时调用）。未持有 / 已满级返回 false。
func upgrade_skill(skill_id: StringName) -> bool:
	var skill := _find_skill(skill_id)
	if skill.is_empty():
		return false

	var current: int = skill["level"]
	if current >= Skills.skill_max_level(skill_id):
		return false

	_set_skill_level(skill, current + 1)
	return true


## 直接设置某个技能的等级（夹到 1~最高级）；未持有则忽略。
func set_skill_level(skill_id: StringName, new_level: int) -> void:
	var skill := _find_skill(skill_id)
	if skill.is_empty():
		return
	_set_skill_level(skill, clampi(new_level, 1, Skills.skill_max_level(skill_id)))


## 兼容 P4~P6 的旧接口：当前火球等级（没有火球技能时返回 0）。
func get_fireball_level() -> int:
	return get_skill_level(Skills.FIREBALL_ID)


## 兼容 P4~P6 的旧接口：火球升一级。
func upgrade_fireball() -> bool:
	return upgrade_skill(Skills.FIREBALL_ID)


## 兼容 P4~P6 的旧接口：直接设置火球等级。
func set_fireball_level(new_level: int) -> void:
	set_skill_level(Skills.FIREBALL_ID, new_level)


func _find_skill(skill_id: StringName) -> Dictionary:
	for skill in _skills:
		if skill["id"] == skill_id:
			return skill
	return {}


## 换级：数值整份替换成新等级的配置，冷却不刷新，只夹到新的上限内。
func _set_skill_level(skill: Dictionary, new_level: int) -> void:
	var skill_id: StringName = skill["id"]
	var config: Dictionary = Skills.skill_config(skill_id, new_level).duplicate(true)

	skill["level"] = new_level
	skill["config"] = config
	skill["cooldown"] = float(config["cooldown"])
	skill["cooldown_left"] = minf(float(skill["cooldown_left"]), float(skill["cooldown"]))

	# 保持导出值 = 实际等级，编辑器里看到的数值和战斗中一致
	match skill_id:
		Skills.FIREBALL_ID:
			fireball_level = new_level
		Skills.WOOD_VINES_ID:
			wood_level = new_level
		Skills.FROST_RING_ID:
			frost_level = new_level
		Skills.METAL_SWORD_ID:
			metal_level = new_level
		Skills.EARTH_SPIKES_ID:
			earth_level = new_level

	_refresh_earth_passive()
	_refresh_fusions()


# ------------------------------------------------------------------ 属性卡乘区

## 全伤害倍率（当前值，HUD / 自检用）。
func get_damage_multiplier() -> float:
	return damage_multiplier


## 属性卡「全伤害 +8%」：按乘算叠加。
func multiply_damage_multiplier(mult: float) -> void:
	if mult <= 0.0:
		return
	damage_multiplier *= mult


## 冷却倍率（当前值，HUD / 自检用）。
func get_cooldown_multiplier() -> float:
	return cooldown_multiplier


## 属性卡「冷却 −5%」：按乘算叠加。
func multiply_cooldown_multiplier(mult: float) -> void:
	if mult <= 0.0:
		return
	cooldown_multiplier *= mult


## 某个技能距离下次施放还剩多少秒；未持有返回 0。
func get_skill_cooldown_remaining(skill_id: StringName) -> float:
	var skill := _find_skill(skill_id)
	return maxf(float(skill["cooldown_left"]), 0.0) if not skill.is_empty() else 0.0


## 某个技能应用全局冷却倍率后的实际冷却（秒）；未持有返回 0。
func get_skill_effective_cooldown(skill_id: StringName) -> float:
	var skill := _find_skill(skill_id)
	return _effective_cooldown(float(skill["cooldown"])) if not skill.is_empty() else 0.0


# -------------------------------------------------------------------- 池 / 自检

## 投射物池容量（预生成数量）。
func get_projectile_pool_size() -> int:
	return _projectiles.size()


## 当前在飞 / 正在爆炸的投射物数量。
func get_projectile_busy_count() -> int:
	return _projectiles.size() - _free_projectiles.size()


## 飞剑池容量（预生成数量）。
func get_sword_pool_size() -> int:
	return _swords.size()


## 当前在飞的飞剑数量。
func get_sword_busy_count() -> int:
	return _swords.size() - _free_swords.size()


## 当前地刺特效是否生效（自检 / 调试用）。
func is_earth_active() -> bool:
	return _earth_fx != null and bool(_earth_fx.is_active)


## 技能特效是否已经建好（自检 / 调试用）。
func is_effects_ready() -> bool:
	return _effects_ready
