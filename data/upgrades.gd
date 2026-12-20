extends RefCounted
## P19 局外成长配置表（纯数据，不含任何玩法逻辑）。
##
## 四项永久强化，每项 5 级，价格每级递增。
## 由 save_manager.gd 读写等级，menu.gd 显示修炼界面，game.gd 开局应用。
##
## 用法：
##   const Upgrades = preload("res://data/upgrades.gd")
##   var cfg: Dictionary = Upgrades.config("sword_qi")
##   var price: int = Upgrades.price_for_level(next_level)

enum ID {
	SWORD_QI,   ## 剑气：攻击力 +5%/级
	PHYSIQUE,   ## 体魄：生命上限 +10/级
	GALE,       ## 疾风：移速 +3%/级
	WISDOM,     ## 悟性：经验获取 +5%/级
}

const ID_SWORD_QI: StringName = &"sword_qi"
const ID_PHYSIQUE: StringName = &"physique"
const ID_GALE: StringName = &"gale"
const ID_WISDOM: StringName = &"wisdom"

const MAX_LEVEL: int = 5
const ALL_IDS: Array[StringName] = [ID_SWORD_QI, ID_PHYSIQUE, ID_GALE, ID_WISDOM]

## 每级价格（Lv.0→1 看 prices[0]，Lv.4→5 看 prices[4]）。
const PRICES: Array[int] = [50, 100, 200, 350, 550]


## 单项强化配置。
static func config(id: StringName) -> Dictionary:
	match id:
		ID_SWORD_QI:
			return {
				"id": ID_SWORD_QI,
				"name": "剑气",
				"desc": "攻击力 +5%/级",
				"effect_per_level": 0.05,  # 乘法叠加
			}
		ID_PHYSIQUE:
			return {
				"id": ID_PHYSIQUE,
				"name": "体魄",
				"desc": "生命上限 +10/级",
				"effect_per_level": 10.0,
			}
		ID_GALE:
			return {
				"id": ID_GALE,
				"name": "疾风",
				"desc": "移速 +3%/级",
				"effect_per_level": 0.03,  # 乘法叠加
			}
		ID_WISDOM:
			return {
				"id": ID_WISDOM,
				"name": "悟性",
				"desc": "经验获取 +5%/级",
				"effect_per_level": 0.05,  # 乘法叠加
			}
	return {}


## level 从 0 开始，升到 level+1 所需灵石。
static func price_for_level(level: int) -> int:
	if level < 0 or level >= PRICES.size():
		return -1
	return PRICES[level]


## 总共有多少级价格（=5）。
static func price_count() -> int:
	return PRICES.size()