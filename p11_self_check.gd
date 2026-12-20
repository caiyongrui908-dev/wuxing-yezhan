extends SceneTree
## P11 相生融合自检（只读 / 调用既有接口，不改任何玩法数值）。
##
## 用法：
##   godot --headless --path <项目> --script res://p11_self_check.gd
##
## 覆盖：五个融合配置、双方 ≥Lv.3 自动解锁、不占技能位、原技能保留、
## 升级卡「融」角标时机、五个融合实际施放 / 特效 / 金钟罩盾条 / 剑雨冰冻。

const Skills = preload("res://data/skills.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if ok:
		print("[PASS] ", label)
	else:
		_failures.append(label)
		push_error("[FAIL] " + label)


func _run() -> void:
	print("========== P11 相生融合自检 ==========")
	_check_fusion_data()

	var main_scene: PackedScene = load("res://main.tscn")
	var main = main_scene.instantiate()
	root.add_child(main)

	# 等两帧：SkillManager 的投射物池 / 特效池在 _ready 里 call_deferred 建好。
	await process_frame
	await process_frame

	var player = main.get_node("World/Player")
	var manager = player.get_node("SkillManager")
	var hud = main.get_node("HUD")
	var spawner = main.get_node("Spawner")

	# 关掉自动刷怪，只留自检自己放的一只高血量靶子。
	spawner.set_process(false)
	spawner.set_physics_process(false)

	# 回春活水需要缺口才能验证回复；先压到 50 HP。
	player.hp = 50.0
	player.health_changed.emit(player.hp, player.max_hp)

	_check(manager.is_effects_ready(), "P11 融合特效池已就绪")
	_check(manager.get_max_skill_slots() == 4, "技能位上限仍为 4")
	_check(manager.get_skill_count() == 1, "开局只有火球 1 个技能")

	# ---------------------------------------------------------- 4 技能解锁 3 融合
	_check(manager.add_skill(Skills.WOOD_VINES_ID), "解锁木·缠绕毒藤")
	_check(manager.add_skill(Skills.EARTH_SPIKES_ID), "解锁土·地刺岩阵")
	_check(manager.add_skill(Skills.METAL_SWORD_ID), "解锁金·飞剑")
	_check(manager.get_skill_count() == 4, "4 个技能位已满")
	_check(not manager.add_skill(Skills.FROST_RING_ID), "技能位满时无法再加寒冰环")

	manager.set_skill_level(Skills.FIREBALL_ID, 3)
	manager.set_skill_level(Skills.WOOD_VINES_ID, 3)
	manager.set_skill_level(Skills.EARTH_SPIKES_ID, 3)
	manager.set_skill_level(Skills.METAL_SWORD_ID, 3)

	_check(manager.has_fusion(Skills.FUSION_FIRE_SEA_ID), "火+木 ≥Lv.3 自动解锁燎原火海")
	_check(manager.has_fusion(Skills.FUSION_LAVA_ID), "火+土 ≥Lv.3 自动解锁熔岩喷发")
	_check(manager.has_fusion(Skills.FUSION_SHIELD_ID), "土+金 ≥Lv.3 自动解锁金钟罩")
	_check(manager.get_fusion_count() == 3, "3 个融合已解锁")
	_check(manager.get_skill_count() == 4, "融合不占技能位：仍是 4 个主动技能")
	_check(manager.has_skill(Skills.FIREBALL_ID), "融合后原技能火球保留")
	_check(manager.has_skill(Skills.WOOD_VINES_ID), "融合后原技能毒藤保留")
	_check(hud.get_fusion_banner_text() == "融合！金钟罩", "中央提示字显示「融合！金钟罩」")
	_check(hud.is_fusion_banner_visible(), "中央融合提示字正在显示")

	# ---------------------------------------------------------- 「融」角标时机
	# 先清掉已解锁融合，构造「火球 Lv2 + 毒藤 Lv3」的未融合状态。
	manager._fusions.clear()
	manager._fusion_cast_counts.clear()
	manager.set_skill_level(Skills.FIREBALL_ID, 2)

	_check(not main._has_fusion_hint(Skills.FIREBALL_ID, 1), "新解锁 Lv.1 卡不打「融」角标")
	_check(not main._has_fusion_hint(Skills.FIREBALL_ID, 2), "Lv1→Lv2 升级卡不打「融」角标")
	_check(main._has_fusion_hint(Skills.FIREBALL_ID, 3), "Lv2→Lv3 且伙伴 Lv3 打「融」角标")
	_check(not main._has_fusion_hint(Skills.WOOD_VINES_ID, 3), "伙伴未到 Lv3 时不打「融」角标")

	# 升回 Lv3：重新解锁 3 个融合（火+木 / 火+土 / 土+金）。
	manager.set_skill_level(Skills.FIREBALL_ID, 3)
	_check(manager.get_fusion_count() == 3, "升回 Lv3 后重新解锁 3 个融合")

	# ---------------------------------------------------------- 补第 5 个技能
	# 自检里直接腾出火球位（正常玩法不能移除技能），再走公开的 add_skill。
	for i in range(manager._skills.size() - 1, -1, -1):
		if manager._skills[i]["id"] == Skills.FIREBALL_ID:
			manager._skills.remove_at(i)
	_check(manager.add_skill(Skills.FROST_RING_ID), "空出技能位后解锁寒冰环")
	manager.set_skill_level(Skills.FROST_RING_ID, 3)
	manager.set_skill_level(Skills.METAL_SWORD_ID, 3)
	manager.set_skill_level(Skills.WOOD_VINES_ID, 3)

	_check(manager.has_fusion(Skills.FUSION_SWORD_RAIN_ID), "金+水 ≥Lv.3 自动解锁寒锋剑雨")
	_check(manager.has_fusion(Skills.FUSION_REJUVENATION_ID), "水+木 ≥Lv.3 自动解锁回春活水")
	_check(manager.get_fusion_count() == 5, "五个融合全部解锁")
	_check(manager.get_skill_count() == 4, "五个融合仍只占 4 个主动技能位")
	_check(manager.get_fusion_names().size() == 5, "HUD 融合栏可读到 5 个名称")

	# ---------------------------------------------------------- 实际施放
	var enemy: Enemy = spawner._take_from_pool()
	enemy.set_physics_process(false)
	enemy.spawn(player.global_position + Vector2(100.0, 0.0), player, Enemy.Kind.NORMAL)
	enemy.max_hp = 100000.0
	enemy.hp = enemy.max_hp

	await create_timer(0.35).timeout

	var fusion_ids: Array = [
		Skills.FUSION_FIRE_SEA_ID,
		Skills.FUSION_LAVA_ID,
		Skills.FUSION_SHIELD_ID,
		Skills.FUSION_SWORD_RAIN_ID,
		Skills.FUSION_REJUVENATION_ID,
	]
	for fusion_id in fusion_ids:
		_check(manager.get_fusion_cast_count(fusion_id) >= 1,
			"%s 已自动施放" % Skills.fusion_name(fusion_id))
		_check(manager.is_fusion_effect_active(fusion_id),
			"%s 特效正在生效" % Skills.fusion_name(fusion_id))

	_check(hud.is_shield_bar_visible(), "金钟罩触发 HUD 护盾条")
	_check(enemy.is_frozen(), "寒锋剑雨命中后敌人进入冰冻")
	_check(player.hp >= 56.0, "回春活水施放瞬间回复 6 HP（50 → ≥56）")
	_check(hud.get_fusion_banner_text() == "融合！回春活水", "中央提示字最终显示「融合！回春活水」")

	print("========== P11 自检结果：%d 失败 ==========" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


## 纯数据检查：五个融合 id / 名称 / 相生对 / 数值齐全。
func _check_fusion_data() -> void:
	_check(Skills.FUSION_IDS.size() == 5, "配置表定义了 5 个融合")
	_check(Skills.FUSION_LEVEL_REQUIRED == 3, "融合门槛为双方 Lv.3")

	var expected := {
		Skills.FUSION_FIRE_SEA_ID: ["燎原火海", Skills.WOOD_VINES_ID, Skills.FIREBALL_ID],
		Skills.FUSION_LAVA_ID: ["熔岩喷发", Skills.FIREBALL_ID, Skills.EARTH_SPIKES_ID],
		Skills.FUSION_SHIELD_ID: ["金钟罩", Skills.EARTH_SPIKES_ID, Skills.METAL_SWORD_ID],
		Skills.FUSION_SWORD_RAIN_ID: ["寒锋剑雨", Skills.METAL_SWORD_ID, Skills.FROST_RING_ID],
		Skills.FUSION_REJUVENATION_ID: ["回春活水", Skills.FROST_RING_ID, Skills.WOOD_VINES_ID],
	}
	for fusion_id in expected:
		var row: Array = expected[fusion_id]
		_check(Skills.fusion_name(fusion_id) == row[0], "%s 名称正确" % row[0])
		var members: Array = Skills.FUSION_MEMBERS.get(fusion_id, [])
		_check(members.size() == 2 and members.has(row[1]) and members.has(row[2]),
			"%s 相生对正确" % row[0])
		var config: Dictionary = Skills.fusion_config(fusion_id)
		_check(not config.is_empty() and config.has("cooldown"),
			"%s 有独立冷却配置" % row[0])
