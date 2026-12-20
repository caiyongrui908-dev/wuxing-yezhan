extends RefCounted
## P18 随机奇遇配置表（纯数据 + 纯函数）。
##
## 规则摘要：
##   - 每局约 4:00 / 8:00 / 12:00 各刷 1 次奇遇，时间点 ±30 秒随机；
##   - 标记在玩家周围 400~600px 生成，存在 60 秒，走进 40px 内触发；
##   - BOSS 战期间不刷；无尽模式起每 4 分钟继续刷；
##   - 触发后暂停游戏，弹三选一面板（复用升级面板的暂停与样式）。

## 三种奇遇 id。
const MERCHANT: StringName = &"merchant"
const ALTAR: StringName = &"altar"
const CHEST: StringName = &"chest"

## 奇遇类型列表（随机出现其中一种；调试键按这个顺序轮流）。
const TYPES: Array[StringName] = [MERCHANT, ALTAR, CHEST]

const DISPLAY_NAMES := {
	MERCHANT: "神秘商人",
	ALTAR: "五行祭坛",
	CHEST: "夜魇宝箱",
}

## 标记 / 箭头颜色。
const COLORS := {
	MERCHANT: Color(1.00, 0.84, 0.30, 1.0),
	ALTAR: Color(0.45, 0.88, 1.00, 1.0),
	CHEST: Color(1.00, 0.62, 0.28, 1.0),
}

## 标记图标字（Label 渲染，随类型换色）。
const ICONS := {
	MERCHANT: "商",
	ALTAR: "祭",
	CHEST: "宝",
}

## 一局固定三个刷新时间点（秒）：4:00 / 8:00 / 12:00。
const ENCOUNTER_TIMES: Array[float] = [240.0, 480.0, 720.0]
## 每个时间点前后随机偏移（秒）。
const TIME_JITTER: float = 30.0
## 无尽模式（以及排定时间用完之后）的刷新间隔（秒）。
const ENDLESS_INTERVAL: float = 240.0

## 标记存在时间（秒）。
const MARKER_LIFETIME: float = 60.0
## 标记生成距离玩家的范围（px）。
const MARKER_DIST_MIN: float = 400.0
const MARKER_DIST_MAX: float = 600.0
## 玩家进入这个距离（px）触发奇遇。
const TRIGGER_RADIUS: float = 40.0

# ------------------------------------------------------------ 神秘商人

## 购买一次强化需要的当前等级经验。
const MERCHANT_COST_EXP: int = 30
## 攻击力强化：所有技能伤害 ×1.15。
const MERCHANT_ATTACK_BONUS: float = 0.15
## 移速强化：移速 ×1.10。
const MERCHANT_MOVE_BONUS: float = 0.10
## 生命强化：上限 +20，并回满生命。
const MERCHANT_MAX_HP_BONUS: float = 20.0

# ------------------------------------------------------------ 五行祭坛

## 每选一次某属性，该属性技能伤害 +30%（可叠加，线性相加）。
const ALTAR_DAMAGE_BONUS_PER_STACK: float = 0.30

# ------------------------------------------------------------ 夜魇宝箱

## 打开宝箱获得的经验 = 当前等级升 2 级所需。
const CHEST_LEVEL_COUNT: int = 2
## 打开宝箱同时刷出的普通怪数量。
const CHEST_ENEMY_COUNT: int = 20
## 刷怪环带（距玩家，px）。
const CHEST_ENEMY_RADIUS_MIN: float = 110.0
const CHEST_ENEMY_RADIUS_MAX: float = 220.0


## 某属性技能当前的伤害倍率：取技能携带属性里叠加层数最高的那一支。
## stacks 形如 {Element: 层数}；无叠加时返回 1.0。
static func element_damage_multiplier(stacks: Dictionary, elements: Array) -> float:
	var best := 0
	for element in elements:
		best = maxi(best, int(stacks.get(int(element), 0)))
	return 1.0 + ALTAR_DAMAGE_BONUS_PER_STACK * float(best)
