extends RefCounted
## 技能数值表（纯数据，不含任何玩法逻辑）。
##
## 约定：
## - 「爆裂火球」Lv1~Lv5 的数值全部集中在下面的 FIREBALL_LEVELS 字典里；
##   skill_manager.gd / projectile.gd 只读取，不允许再写死任何技能数值。
## - 表中每一级都直接写出最终值（而不是让逻辑脚本去逐级累加），
##   策划改某一级时只动这一处，也不会因为遍历顺序算错。
## - 脚本里故意不写 class_name：用 preload 引用就不依赖全局类缓存，
##   新加的文件在编辑器还没重建缓存时也能直接跑。
##
## 成长规则（P4 需求）：
##   Lv1：伤害 18、冷却 1.1s、爆炸半径 55px、火球数 1
##   每级：伤害 +8、冷却 −0.07s
##   Lv3：火球数 +1（永久增益，Lv4 / Lv5 继续保留）
##   Lv5：爆炸半径 +25
##
## 用法：
##   const Skills = preload("res://data/skills.gd")
##   var cfg: Dictionary = Skills.fireball(1)

## 火球技能 id（SkillManager 内部按 id 分发，以后加技能只加分支）。
const FIREBALL_ID: StringName = &"fireball"
## 火球技能显示名。
const FIREBALL_NAME: String = "爆裂火球"
## 火球最高等级。
const FIREBALL_MAX_LEVEL: int = 5

# ------------------------------------------------------------ 木 / 水（P7）

## 木系技能 id / 显示名 / 最高等级。
const WOOD_VINES_ID: StringName = &"wood_vines"
const WOOD_VINES_NAME: String = "缠绕毒藤"
const WOOD_VINES_MAX_LEVEL: int = 5

## 水系技能 id / 显示名 / 最高等级。
const FROST_RING_ID: StringName = &"frost_ring"
const FROST_RING_NAME: String = "寒冰环"
const FROST_RING_MAX_LEVEL: int = 5

# ------------------------------------------------------------ 金 / 土（P8）

## 金系技能 id / 显示名 / 最高等级。
const METAL_SWORD_ID: StringName = &"metal_sword"
const METAL_SWORD_NAME: String = "飞剑"
const METAL_SWORD_MAX_LEVEL: int = 5

## 土系技能 id / 显示名 / 最高等级。
const EARTH_SPIKES_ID: StringName = &"earth_spikes"
const EARTH_SPIKES_NAME: String = "地刺岩阵"
const EARTH_SPIKES_MAX_LEVEL: int = 5

## 玩家最多同时持有的主动技能数（技能位上限）。
const MAX_SKILL_SLOTS: int = 4

## 木·缠绕毒藤落点搜索范围（px）：只在这附近的敌人里找最密集的一群，
## 避免把毒藤种到屏幕外。这是索敌范围，不是伤害半径。
const WOOD_VINES_CAST_RANGE: float = 560.0

## 木·缠绕毒藤：每 4 秒在敌群最密集处种下一片毒藤，持续 3 秒。
## 固定字段：
##   radius          作用半径（px）
##   tick_damage     每跳伤害
##   tick_interval   跳伤害间隔（秒）
##   duration        毒藤存在时长（秒）
##   slow            减速比例（0.30 = 敌人移速 ×0.70）
##   regen_per_sec   持有木技能时每秒回复的生命（= 0.3 × 等级）
##   cooldown        施放间隔（秒）
const WOOD_VINES_LEVELS: Dictionary = {
	1: {"radius": 70.0, "tick_damage": 5.0, "tick_interval": 0.5, "duration": 3.0, "slow": 0.30, "regen_per_sec": 0.3, "cooldown": 4.0},
	2: {"radius": 80.0, "tick_damage": 7.0, "tick_interval": 0.5, "duration": 3.0, "slow": 0.33, "regen_per_sec": 0.6, "cooldown": 4.0},
	3: {"radius": 90.0, "tick_damage": 9.0, "tick_interval": 0.5, "duration": 3.0, "slow": 0.36, "regen_per_sec": 0.9, "cooldown": 4.0},
	4: {"radius": 100.0, "tick_damage": 11.0, "tick_interval": 0.5, "duration": 3.0, "slow": 0.39, "regen_per_sec": 1.2, "cooldown": 4.0},
	5: {"radius": 110.0, "tick_damage": 13.0, "tick_interval": 0.5, "duration": 3.0, "slow": 0.42, "regen_per_sec": 1.5, "cooldown": 4.0},
}

## 水·寒冰环：以玩家为中心向外扩散的冰环，扫过的敌人受到伤害并减速。
## 固定字段：
##   radius          最终半径（px）
##   damage          命中伤害（每个敌人每次冰环只结算一次）
##   slow            减速比例（0.35 = 敌人移速 ×0.65）
##   slow_duration   减速持续（秒）
##   cooldown        施放间隔（秒）
##   expand_duration 冰环从 0 扩散到最终半径的时长（秒）
const FROST_RING_LEVELS: Dictionary = {
	1: {"radius": 110.0, "damage": 15.0, "slow": 0.35, "slow_duration": 2.0, "cooldown": 3.20, "expand_duration": 0.35},
	2: {"radius": 125.0, "damage": 20.0, "slow": 0.40, "slow_duration": 2.0, "cooldown": 3.05, "expand_duration": 0.35},
	3: {"radius": 140.0, "damage": 25.0, "slow": 0.45, "slow_duration": 2.0, "cooldown": 2.90, "expand_duration": 0.35},
	4: {"radius": 155.0, "damage": 30.0, "slow": 0.50, "slow_duration": 2.0, "cooldown": 2.75, "expand_duration": 0.35},
	5: {"radius": 170.0, "damage": 35.0, "slow": 0.55, "slow_duration": 2.0, "cooldown": 2.60, "expand_duration": 0.35},
}

## 金·飞剑：自动锁定最近的敌人，飞剑命中后可以继续穿透后面的敌人。
## 固定字段：
##   damage      单把飞剑命中伤害
##   cooldown    施放间隔（秒）
##   sword_count 每次放出的飞剑数量
##   pierce      额外穿透数量（1 = 命中第一个后还能再穿 1 个，共 2 个目标）
const METAL_SWORD_LEVELS: Dictionary = {
	1: {"damage": 14.0, "cooldown": 1.20, "sword_count": 1, "pierce": 1},
	2: {"damage": 18.0, "cooldown": 1.12, "sword_count": 1, "pierce": 3},
	3: {"damage": 22.0, "cooldown": 1.04, "sword_count": 2, "pierce": 3},
	4: {"damage": 26.0, "cooldown": 0.96, "sword_count": 2, "pierce": 3},
	5: {"damage": 30.0, "cooldown": 0.88, "sword_count": 3, "pierce": 3},
}

## 土·地刺岩阵：在玩家周围随机位置刺出地刺，命中造成伤害并击退。
## 固定字段：
##   radius           地刺随机落点距玩家的最大距离（px）
##   min_radius       地刺随机落点距玩家的最小距离（px）
##   spike_radius     单根地刺的命中半径（px）
##   spike_count      每次刺出的地刺数量
##   damage           单根地刺伤害
##   knockback_speed  击退初速度（px/s）
##   duration         地刺视觉存在时长（秒）
##   cooldown         施放间隔（秒）
##   damage_reduction 持有土技能时的受伤减免（0.03 = 3%）
const EARTH_SPIKES_LEVELS: Dictionary = {
	1: {"radius": 180.0, "min_radius": 45.0, "spike_radius": 34.0, "spike_count": 5, "damage": 18.0, "knockback_speed": 300.0, "duration": 0.55, "cooldown": 3.40, "damage_reduction": 0.03},
	2: {"radius": 190.0, "min_radius": 45.0, "spike_radius": 34.0, "spike_count": 6, "damage": 22.0, "knockback_speed": 330.0, "duration": 0.55, "cooldown": 3.25, "damage_reduction": 0.06},
	3: {"radius": 200.0, "min_radius": 45.0, "spike_radius": 34.0, "spike_count": 7, "damage": 26.0, "knockback_speed": 360.0, "duration": 0.55, "cooldown": 3.10, "damage_reduction": 0.09},
	4: {"radius": 210.0, "min_radius": 45.0, "spike_radius": 34.0, "spike_count": 8, "damage": 30.0, "knockback_speed": 390.0, "duration": 0.55, "cooldown": 2.95, "damage_reduction": 0.12},
	5: {"radius": 220.0, "min_radius": 45.0, "spike_radius": 34.0, "spike_count": 9, "damage": 34.0, "knockback_speed": 420.0, "duration": 0.55, "cooldown": 2.80, "damage_reduction": 0.15},
}

# ------------------------------------------------------------ 相生融合（P11）

## 相生对双方都达到这个等级时，自动获得对应的融合技能（不占技能位）。
const FUSION_LEVEL_REQUIRED: int = 3

## 五个融合技能 id / 显示名。
const FUSION_FIRE_SEA_ID: StringName = &"fusion_fire_sea"
const FUSION_LAVA_ID: StringName = &"fusion_lava"
const FUSION_SHIELD_ID: StringName = &"fusion_golden_bell"
const FUSION_SWORD_RAIN_ID: StringName = &"fusion_sword_rain"
const FUSION_REJUVENATION_ID: StringName = &"fusion_rejuvenation"

const FUSION_FIRE_SEA_NAME: String = "燎原火海"
const FUSION_LAVA_NAME: String = "熔岩喷发"
const FUSION_SHIELD_NAME: String = "金钟罩"
const FUSION_SWORD_RAIN_NAME: String = "寒锋剑雨"
const FUSION_REJUVENATION_NAME: String = "回春活水"

## 融合技能遍历顺序（提示字 / HUD 展示都按这个顺序，结果可复现）。
const FUSION_IDS: Array = [
	FUSION_FIRE_SEA_ID,
	FUSION_LAVA_ID,
	FUSION_SHIELD_ID,
	FUSION_SWORD_RAIN_ID,
	FUSION_REJUVENATION_ID,
]

## 融合 id -> 显示名。
const FUSION_NAMES: Dictionary = {
	FUSION_FIRE_SEA_ID: FUSION_FIRE_SEA_NAME,
	FUSION_LAVA_ID: FUSION_LAVA_NAME,
	FUSION_SHIELD_ID: FUSION_SHIELD_NAME,
	FUSION_SWORD_RAIN_ID: FUSION_SWORD_RAIN_NAME,
	FUSION_REJUVENATION_ID: FUSION_REJUVENATION_NAME,
}

## 融合 id -> 组成它的两个相生技能。两个技能都 ≥ FUSION_LEVEL_REQUIRED 时解锁。
const FUSION_MEMBERS: Dictionary = {
	FUSION_FIRE_SEA_ID: [WOOD_VINES_ID, FIREBALL_ID],
	FUSION_LAVA_ID: [FIREBALL_ID, EARTH_SPIKES_ID],
	FUSION_SHIELD_ID: [EARTH_SPIKES_ID, METAL_SWORD_ID],
	FUSION_SWORD_RAIN_ID: [METAL_SWORD_ID, FROST_RING_ID],
	FUSION_REJUVENATION_ID: [FROST_RING_ID, WOOD_VINES_ID],
}

## 融合技能数值（固定值，不随组件技能等级成长；伤害仍吃「全伤害」乘区）。
## 字段约定：
##   cooldown         自动施放间隔（秒）
##   radius           作用半径（px）
##   duration         持续时长（秒）
##   tick_interval    持续伤害 / 回复的跳间隔（秒）
##   tick_damage      每跳伤害
##   damage           单次伤害
##   cast_range       索敌 / 随机落点范围（px）
##   min_radius       随机落点距玩家的最小距离（px）
##   spike_count      熔岩柱数量
##   spike_radius     单根熔岩柱命中半径（px）
##   knockback_speed  击退初速度（px/s）
##   shield_ratio     护盾量 = 玩家生命上限 × 该比例
##   sword_count      剑雨飞剑数
##   pierce           额外穿透数量
##   fan_angle        扇形总张角（弧度）
##   freeze_duration  命中冰冻时长（秒）
##   heal_amount      施放瞬间回复量
##   heal_per_sec     站在圈内每秒回复量
const FUSION_CONFIGS: Dictionary = {
	FUSION_FIRE_SEA_ID: {
		"cooldown": 8.0,
		"radius": 110.0,
		"duration": 3.0,
		"tick_interval": 0.5,
		"tick_damage": 16.0,
		"cast_range": WOOD_VINES_CAST_RANGE,
	},
	FUSION_LAVA_ID: {
		"cooldown": 7.0,
		"cast_range": 220.0,
		"min_radius": 60.0,
		"spike_count": 5,
		"spike_radius": 42.0,
		"damage": 55.0,
		"knockback_speed": 440.0,
		"duration": 0.65,
	},
	FUSION_SHIELD_ID: {
		"cooldown": 12.0,
		"shield_ratio": 0.25,
		"duration": 5.0,
	},
	FUSION_SWORD_RAIN_ID: {
		"cooldown": 6.0,
		"sword_count": 8,
		"damage": 30.0,
		"pierce": 4,
		"fan_angle": PI / 3.0,
		"freeze_duration": 1.0,
	},
	FUSION_REJUVENATION_ID: {
		"cooldown": 10.0,
		"heal_amount": 6.0,
		"radius": 90.0,
		"duration": 4.0,
		"tick_interval": 1.0,
		"heal_per_sec": 2.0,
	},
}


## 融合 id -> 显示名；未知 id 返回空串。
static func fusion_name(fusion_id: StringName) -> String:
	return String(FUSION_NAMES.get(fusion_id, ""))


## 融合 id -> 固定数值；未知 id 返回空字典。请勿原地修改返回的字典。
static func fusion_config(fusion_id: StringName) -> Dictionary:
	return FUSION_CONFIGS.get(fusion_id, {})


## 判断融合 id 是否已实现。
static func is_valid_fusion(fusion_id: StringName) -> bool:
	return FUSION_CONFIGS.has(fusion_id)


## 返回包含 skill_id 的所有相生对（每个元素是另一个成员的技能 id）。
## 火 / 水 / 木 / 金 / 土都在五行循环里各连接两条相生关系。
static func fusion_partner_ids(skill_id: StringName) -> Array:
	var partners: Array = []
	for fusion_id in FUSION_IDS:
		var members: Array = FUSION_MEMBERS[fusion_id]
		if not members.has(skill_id):
			continue
		for member in members:
			if member != skill_id and not partners.has(member):
				partners.append(member)
	return partners


## 两个技能组成的融合 id；不构成相生对时返回 &""。
static func fusion_id_for_members(skill_a: StringName, skill_b: StringName) -> StringName:
	for fusion_id in FUSION_IDS:
		var members: Array = FUSION_MEMBERS[fusion_id]
		if members.has(skill_a) and members.has(skill_b):
			return fusion_id
	return &""


# ------------------------------------------------------------ 飞剑飞行参数

## 飞剑飞行速度（px/s）。
const METAL_SWORD_SPEED: float = 760.0
## 飞剑最大射程（px）。
const METAL_SWORD_MAX_RANGE: float = 650.0
## 飞剑自身判定半径（px）：命中距离 = 本值 + 敌人半径。
const METAL_SWORD_HIT_RADIUS: float = 11.0
## 飞剑出膛点偏移（px）。
const METAL_SWORD_MUZZLE_OFFSET: float = 22.0

## 等级 -> 数值。固定字段：
##   damage           单发爆炸伤害
##   cooldown         冷却（秒）
##   explosion_radius 爆炸半径（px）
##   projectile_count 每次发射的火球数
## 注意：这是全项目共享的表，读出来请勿原地修改（需要改请先 duplicate）。
const FIREBALL_LEVELS: Dictionary = {
	1: {"damage": 18.0, "cooldown": 1.10, "explosion_radius": 55.0, "projectile_count": 1},
	2: {"damage": 26.0, "cooldown": 1.03, "explosion_radius": 55.0, "projectile_count": 1},
	3: {"damage": 34.0, "cooldown": 0.96, "explosion_radius": 55.0, "projectile_count": 2},
	4: {"damage": 42.0, "cooldown": 0.89, "explosion_radius": 55.0, "projectile_count": 2},
	5: {"damage": 50.0, "cooldown": 0.82, "explosion_radius": 80.0, "projectile_count": 2},
}

# ------------------------------------------------------------ 火球飞行 / 表现参数

## 飞行速度（px/s）。
const FIREBALL_SPEED: float = 520.0
## 最大射程（px）：飞满这个距离还没命中，就在当前落点爆炸。
const FIREBALL_MAX_RANGE: float = 700.0
## 火球自身判定半径（px）：命中距离 = 本值 + 敌人半径。
const FIREBALL_HIT_RADIUS: float = 12.0
## 出膛点偏移（px）：从玩家中心朝目标方向偏出这么远，避免火球贴脸出生。
const FIREBALL_MUZZLE_OFFSET: float = 24.0
## 多火球时的相邻夹角（弧度，12°）：按瞄准方向左右对称扇形展开。
const FIREBALL_SPREAD: float = PI / 15.0
## 爆炸圆圈动画时长（秒）：从 35% 扩散到 100% 半径并淡出。
const EXPLOSION_DURATION: float = 0.15


## 取某一等级的火球数值；等级超出 1~FIREBALL_MAX_LEVEL 时自动夹取。
static func fireball(level: int) -> Dictionary:
	return FIREBALL_LEVELS[clampi(level, 1, FIREBALL_MAX_LEVEL)]


# ------------------------------------------------------------ 技能总表 / 查询接口

## 所有主动技能的 id（卡池按这个顺序遍历，保证结果可复现）。
const SKILL_IDS: Array = [FIREBALL_ID, WOOD_VINES_ID, FROST_RING_ID, METAL_SWORD_ID, EARTH_SPIKES_ID]
## 技能 id -> 显示名。
const SKILL_NAMES: Dictionary = {
	FIREBALL_ID: FIREBALL_NAME,
	WOOD_VINES_ID: WOOD_VINES_NAME,
	FROST_RING_ID: FROST_RING_NAME,
	METAL_SWORD_ID: METAL_SWORD_NAME,
	EARTH_SPIKES_ID: EARTH_SPIKES_NAME,
}
## 技能 id -> 最高等级。
const SKILL_MAX_LEVELS: Dictionary = {
	FIREBALL_ID: FIREBALL_MAX_LEVEL,
	WOOD_VINES_ID: WOOD_VINES_MAX_LEVEL,
	FROST_RING_ID: FROST_RING_MAX_LEVEL,
	METAL_SWORD_ID: METAL_SWORD_MAX_LEVEL,
	EARTH_SPIKES_ID: EARTH_SPIKES_MAX_LEVEL,
}
## 技能 id -> 等级数值表。放在 FIREBALL_LEVELS 之后声明，避免常量前向引用。
const SKILL_LEVELS: Dictionary = {
	FIREBALL_ID: FIREBALL_LEVELS,
	WOOD_VINES_ID: WOOD_VINES_LEVELS,
	FROST_RING_ID: FROST_RING_LEVELS,
	METAL_SWORD_ID: METAL_SWORD_LEVELS,
	EARTH_SPIKES_ID: EARTH_SPIKES_LEVELS,
}


## 是否为已实现的主动技能 id。
static func is_valid_skill(skill_id: StringName) -> bool:
	return SKILL_LEVELS.has(skill_id)


## 技能显示名；未知 id 返回空串。
static func skill_name(skill_id: StringName) -> String:
	return String(SKILL_NAMES.get(skill_id, ""))


## 技能最高等级；未知 id 返回 0。
static func skill_max_level(skill_id: StringName) -> int:
	return int(SKILL_MAX_LEVELS.get(skill_id, 0))


## 取某个技能某一等级的数值（自动夹到 1~最高级）。返回值是共享表里的字典，请勿原地修改。
static func skill_config(skill_id: StringName, level: int) -> Dictionary:
	if not SKILL_LEVELS.has(skill_id):
		return {}
	var max_level := skill_max_level(skill_id)
	var table: Dictionary = SKILL_LEVELS[skill_id]
	return table[clampi(level, 1, max_level)]
