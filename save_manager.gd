extends RefCounted
## P12 最高纪录存档（纯数据，不依赖场景树）。
##
## 存档位置：user://save.cfg（Windows 下为 %APPDATA%\Godot\app_userdata\五行夜战\save.cfg）。
## 记录两项互不影响的最高值：
##   best_time  —— 最长存活时间（秒，float）
##   best_level —— 最高等级（int）
##
## 所有读写函数都允许传入自定义 path，方便自检使用临时文件，不污染玩家真实存档。

const SAVE_PATH: String = "user://save.cfg"
const SECTION: String = "records"
const KEY_BEST_TIME: String = "best_time"
const KEY_BEST_LEVEL: String = "best_level"
## 首次开局玩法说明标记（与纪录同一文件、独立小节，互不影响）。
const META_SECTION: String = "ui"
const KEY_INTRO_SEEN: String = "intro_seen"

## P19 局外成长：灵石余额 + 四项强化等级。
const GROWTH_SECTION: String = "growth"
const KEY_SPIRIT_STONES: String = "spirit_stones"
const KEY_UPGRADE_SWORD_QI: String = "upgrade_sword_qi"
const KEY_UPGRADE_PHYSIQUE: String = "upgrade_physique"
const KEY_UPGRADE_GALE: String = "upgrade_gale"
const KEY_UPGRADE_WISDOM: String = "upgrade_wisdom"


## 读取「首次开局玩法说明已看过」标记；文件不存在 / 损坏时视为未看过。
static func load_intro_seen(path: String = SAVE_PATH) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return false
	return bool(cfg.get_value(META_SECTION, KEY_INTRO_SEEN, false))


## 写入标记：先读回整个文件再加字段，保留已有的纪录小节。
static func save_intro_seen(path: String = SAVE_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)  # 文件不存在 / 损坏时从头写，不影响调用方
	cfg.set_value(META_SECTION, KEY_INTRO_SEEN, true)
	return cfg.save(path)



## 读取纪录；文件不存在 / 损坏时返回 0 秒、0 级（不报错，保证主菜单总能打开）。
static func load_records(path: String = SAVE_PATH) -> Dictionary:
	var cfg := ConfigFile.new()
	var best_time := 0.0
	var best_level := 0

	if cfg.load(path) == OK:
		best_time = maxf(float(cfg.get_value(SECTION, KEY_BEST_TIME, 0.0)), 0.0)
		best_level = maxi(int(cfg.get_value(SECTION, KEY_BEST_LEVEL, 0)), 0)

	return {
		"best_time": best_time,
		"best_level": best_level,
	}


## 写入纪录；返回 Godot 错误码（OK = 0）。
static func save_records(best_time: float, best_level: int, path: String = SAVE_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)  # 先读回已有内容，避免覆盖 ui 小节里的首次开局标记
	cfg.set_value(SECTION, KEY_BEST_TIME, maxf(best_time, 0.0))
	cfg.set_value(SECTION, KEY_BEST_LEVEL, maxi(best_level, 0))
	return cfg.save(path)


## 记录一局成绩：只升不降。时间 / 等级各自比较，任一刷新就落盘。
## 返回更新后的纪录字典。
static func record_run(elapsed: float, level_value: int, path: String = SAVE_PATH) -> Dictionary:
	var records := load_records(path)
	var best_time := float(records["best_time"])
	var best_level := int(records["best_level"])

	var new_time := maxf(best_time, maxf(elapsed, 0.0))
	var new_level := maxi(best_level, maxi(level_value, 0))
	if is_equal_approx(new_time, best_time) and new_level == best_level:
		return records

	var err := save_records(new_time, new_level, path)
	if err != OK:
		push_warning("[SaveManager] 保存纪录失败：%s（错误码 %d）" % [path, err])

	return {
		"best_time": new_time,
		"best_level": new_level,
	}


## 把秒数格式化成「分:秒」，例如 83.4 → "01:23"。
static func format_time(seconds: float) -> String:
	var total := int(maxf(seconds, 0.0))
	return "%02d:%02d" % [total / 60, total % 60]


# ------------------------------------------------------------------ P19 局外成长

## 读取灵石余额。
static func load_spirit_stones(path: String = SAVE_PATH) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return 0
	return maxi(int(cfg.get_value(GROWTH_SECTION, KEY_SPIRIT_STONES, 0)), 0)


## 写入灵石余额（保留已有章节）。
static func save_spirit_stones(amount: int, path: String = SAVE_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value(GROWTH_SECTION, KEY_SPIRIT_STONES, maxi(amount, 0))
	return cfg.save(path)


## 读取单项强化等级（0~5）。
static func load_upgrade_level(upgrade_key: String, path: String = SAVE_PATH) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return 0
	return clampi(int(cfg.get_value(GROWTH_SECTION, upgrade_key, 0)), 0, 5)


## 写入单项强化等级。
static func save_upgrade_level(upgrade_key: String, level: int, path: String = SAVE_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value(GROWTH_SECTION, upgrade_key, clampi(level, 0, 5))
	return cfg.save(path)


## 一次读取全部四项强化等级。
static func load_upgrade_levels(path: String = SAVE_PATH) -> Dictionary:
	return {
		"sword_qi": load_upgrade_level(KEY_UPGRADE_SWORD_QI, path),
		"physique": load_upgrade_level(KEY_UPGRADE_PHYSIQUE, path),
		"gale":     load_upgrade_level(KEY_UPGRADE_GALE, path),
		"wisdom":   load_upgrade_level(KEY_UPGRADE_WISDOM, path),
	}


## 购买一级强化：扣灵石 + 写等级。返回 OK / 错误码。
static func purchase_upgrade(upgrade_key: String, price: int, path: String = SAVE_PATH) -> Error:
	var stones := load_spirit_stones(path)
	if stones < price:
		return ERR_CANT_ACQUIRE_RESOURCE

	var level := load_upgrade_level(upgrade_key, path)
	if level >= 5:
		return ERR_ALREADY_IN_USE

	var err := save_spirit_stones(stones - price, path)
	if err != OK:
		return err
	return save_upgrade_level(upgrade_key, level + 1, path)
