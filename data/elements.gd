extends RefCounted
## P17 五行相克配置表（纯数据 + 纯函数，不含任何场景 / 节点逻辑）。
##
## 属性分配：普通 / 疾行敌人出生时五种属性等概率随机；
##          精英魇将与夜魇王无属性（不吃相克修正），BOSS 召唤的小怪正常随机。
## 相克关系：金克木、木克土、土克水、水克火、火克金。
## 伤害修正只在 Enemy.take_damage() 一处结算（见 enemy.gd）：
##   技能属性克制敌人属性 → ×1.8
##   被敌人属性克制       → ×0.6
##   无关系 / 同属性 / 任一方无属性 → ×1.0
## 融合技能带两个属性，分别判定后取对玩家最有利（倍率最大）的一个。
## 五行爆发（空格大招）无属性，不参与本表修正；冲刺无伤害。

enum Element {
	NONE = 0,  ## 无属性（精英 / 夜魇王 / 五行爆发）
	METAL = 1, ## 金
	WOOD = 2,  ## 木
	WATER = 3, ## 水
	FIRE = 4,  ## 火
	EARTH = 5, ## 土
}

## 五种属性的数量（NONE 不计）。
const ELEMENT_COUNT: int = 5

## 属性显示名（敌人头顶小字用）。
const NAMES := {
	Element.METAL: "金",
	Element.WOOD: "木",
	Element.WATER: "水",
	Element.FIRE: "火",
	Element.EARTH: "土",
}

## 属性显示色：金=白金色、木=绿色、水=蓝色、火=红色、土=黄色。
const COLORS := {
	Element.METAL: Color(0.95, 0.95, 0.80, 1.0),
	Element.WOOD: Color(0.42, 0.95, 0.45, 1.0),
	Element.WATER: Color(0.38, 0.70, 1.00, 1.0),
	Element.FIRE: Color(1.00, 0.36, 0.28, 1.0),
	Element.EARTH: Color(1.00, 0.86, 0.32, 1.0),
}

## 相克表：key 克 value（金克木、木克土、土克水、水克火、火克金）。
const COUNTERS := {
	Element.METAL: Element.WOOD,
	Element.WOOD: Element.EARTH,
	Element.EARTH: Element.WATER,
	Element.WATER: Element.FIRE,
	Element.FIRE: Element.METAL,
}

## 伤害修正倍率。
const ADVANTAGE_MULT: float = 1.8
const DISADVANTAGE_MULT: float = 0.6
const NEUTRAL_MULT: float = 1.0

## 技能 / 融合 id → 携带的属性（融合带两个）。
## 只在这里维护属性归属；技能施放时由 SkillManager 按 id 取出并传给特效 / 投射物。
const SKILL_ELEMENTS := {
	&"fireball": [Element.FIRE],
	&"wood_vines": [Element.WOOD],
	&"frost_ring": [Element.WATER],
	&"metal_sword": [Element.METAL],
	&"earth_spikes": [Element.EARTH],
	&"fusion_fire_sea": [Element.WOOD, Element.FIRE],
	&"fusion_lava": [Element.FIRE, Element.EARTH],
	&"fusion_sword_rain": [Element.METAL, Element.WATER],
	&"fusion_golden_bell": [],
	&"fusion_rejuvenation": [],
}


## 等概率随机一种五行属性（金 / 木 / 水 / 火 / 土）。
static func random_element() -> int:
	return randi_range(Element.METAL, Element.EARTH)


## 属性显示名；无属性返回空串。
static func name_of(element: int) -> String:
	return String(NAMES.get(element, ""))


## 属性显示色；无属性返回白色。
static func color_of(element: int) -> Color:
	return COLORS.get(element, Color.WHITE)


## 某属性克制的属性；无属性 / 未知返回 NONE。
static func counter_of(element: int) -> int:
	return int(COUNTERS.get(element, Element.NONE))


## 单属性对单属性的伤害倍率。
static func multiplier(attacker: int, defender: int) -> float:
	if attacker == Element.NONE or defender == Element.NONE:
		return NEUTRAL_MULT
	if attacker == defender:
		return NEUTRAL_MULT
	if counter_of(attacker) == defender:
		return ADVANTAGE_MULT
	if counter_of(defender) == attacker:
		return DISADVANTAGE_MULT
	return NEUTRAL_MULT


## 多属性（融合技能）取对玩家最有利的倍率：克制 > 无关 > 被克制。
## 空数组（无属性技能 / 五行爆发）返回 1.0。
static func best_multiplier(attackers: Array, defender: int) -> float:
	if attackers.is_empty():
		return NEUTRAL_MULT
	# 从 -1 起算，保证单属性技能被克制时也能取到 0.6（不会被默认的 1.0 盖掉）。
	var best := -1.0
	for element in attackers:
		best = maxf(best, multiplier(int(element), defender))
	return best


## 技能 / 融合 id → 属性数组；未知 id 返回空数组（视为无属性）。
static func for_skill(skill_id: StringName) -> Array:
	return SKILL_ELEMENTS.get(skill_id, [])
