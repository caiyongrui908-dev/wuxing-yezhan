extends RefCounted
## P16 夜相变化配置表。
## 一局 15 分钟按游戏内计时分四相，修正值全部汇总在这里。
## 通过 const NightPhases = preload("res://data/night_phases.gd") 引用其静态方法。

enum Phase {
	ZI = 0,   ## 子时·初夜 0:00–3:45
	CHOU = 1, ## 丑时·深夜 3:45–7:30
	YIN = 2,  ## 寅时·夜最深 7:30–11:15
	MAO = 3,  ## 卯时·破晓前 11:15–15:00
}

const PHASE_COUNT: int = 4

## 各相配置：起止秒数、显示名、敌人修正、经验倍率、氛围色。
static var configs: Array[Dictionary] = [
	{
		"id": Phase.ZI,
		"name": "子时 · 初夜",
		"start": 0.0,
		"end": 225.0,
		"enemy_speed_mult": 1.00,
		"enemy_hp_mult": 1.00,
		"enemy_contact_mult": 1.00,
		"exp_mult": 1.00,
		"atmosphere": Color(1.00, 1.00, 1.00, 1.0),
	},
	{
		"id": Phase.CHOU,
		"name": "丑时 · 深夜",
		"start": 225.0,
		"end": 450.0,
		"enemy_speed_mult": 1.10,
		"enemy_hp_mult": 1.00,
		"enemy_contact_mult": 1.00,
		"exp_mult": 1.20,
		"atmosphere": Color(0.68, 0.76, 1.00, 1.0),
	},
	{
		"id": Phase.YIN,
		"name": "寅时 · 夜最深",
		"start": 450.0,
		"end": 675.0,
		"enemy_speed_mult": 1.15,
		"enemy_hp_mult": 1.25,
		"enemy_contact_mult": 1.00,
		"exp_mult": 1.40,
		"atmosphere": Color(0.42, 0.46, 0.62, 1.0),
	},
	{
		"id": Phase.MAO,
		"name": "卯时 · 破晓前",
		"start": 675.0,
		"end": 900.0,
		"enemy_speed_mult": 1.00,
		"enemy_hp_mult": 1.00,
		"enemy_contact_mult": 1.30,
		"exp_mult": 1.60,
		"atmosphere": Color(1.15, 1.02, 0.82, 1.0),
	},
]


## 根据游戏秒数返回当前相索引（0–3）；越界时返回最后一相。
static func phase_index(elapsed: float) -> int:
	for i in configs.size():
		var cfg: Dictionary = configs[i]
		if elapsed < float(cfg["end"]):
			return i
	return configs.size() - 1


## 返回当前相的完整配置字典。
static func current(elapsed: float) -> Dictionary:
	return configs[phase_index(elapsed)]


## 快捷取值。
static func exp_mult(elapsed: float) -> float:
	return float(current(elapsed)["exp_mult"])


static func enemy_speed_mult(elapsed: float) -> float:
	return float(current(elapsed)["enemy_speed_mult"])


static func enemy_hp_mult(elapsed: float) -> float:
	return float(current(elapsed)["enemy_hp_mult"])


static func enemy_contact_mult(elapsed: float) -> float:
	return float(current(elapsed)["enemy_contact_mult"])


static func atmosphere_color(elapsed: float) -> Color:
	var c: Color = current(elapsed)["atmosphere"]
	return c


## 两相之间的氛围色线性插值（用于 CanvasModulate 平滑过渡）。
static func lerp_atmosphere(from_idx: int, to_idx: int, t: float) -> Color:
	var a: int = clampi(from_idx, 0, configs.size() - 1)
	var b: int = clampi(to_idx, 0, configs.size() - 1)
	if a == b:
		return configs[a]["atmosphere"]
	var from_c: Color = configs[a]["atmosphere"]
	var to_c: Color = configs[b]["atmosphere"]
	return from_c.lerp(to_c, clampf(t, 0.0, 1.0))