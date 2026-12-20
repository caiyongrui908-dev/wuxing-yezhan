extends SceneTree
## P10 打击感自检 + 可选 300 怪帧率实测。
##
## 用法：
##   功能自检（无渲染）：
##     godot --headless --path <项目> --script res://p10_self_check.gd
##   功能 + 实际渲染帧率：
##     godot --path <项目> --script res://p10_self_check.gd -- --perf
##   只跑 300 怪帧率实测：
##     godot --path <项目> --script res://p10_self_check.gd -- --perf-only
##   300 怪瓶颈诊断（密集 / 网格 × AI / 分离 / 冻结）：
##     godot --path <项目> --script res://p10_self_check.gd -- --perf-diag
##
## 自检只读 / 触发既有接口，不修改任何玩法数值。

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
	print("========== P10 打击感自检 ==========")

	var main_scene: PackedScene = load("res://main.tscn")
	var main = main_scene.instantiate()
	root.add_child(main)

	# 等两帧：三个反馈池都在 _ready 里 call_deferred 建池。
	await process_frame
	await process_frame

	var world: Node2D = main.get_node("World")
	var player = main.get_node("World/Player")
	var hud = main.get_node("HUD")
	var spawner = main.get_node("Spawner")
	var number_pool = main.get_node("DamageNumberPool")
	var burst_pool = main.get_node("DeathBurstPool")
	var ring_pool = main.get_node("ImpactRingPool")

	# 关掉自动刷怪，避免自检期间混入额外敌人；保留物理帧用于后面的性能测试。
	spawner.set_process(false)
	hud.set_process(false)

	_check(number_pool.get_pool_size() == 192, "伤害飘字池预生成 192 个")
	_check(burst_pool.get_pool_size() == 96, "死亡粒子池预生成 96 个")
	_check(ring_pool.get_pool_size() == 24, "冲击波圈池预生成 24 个")
	_check(hud.get_node_or_null("DamageFlash") != null, "HUD 存在全屏 DamageFlash")

	var args := OS.get_cmdline_user_args()
	if args.has("--perf-only"):
		await _run_perf(spawner, player, hud, main)
		print("========== P10 性能测试结果：%d 失败 ==========" % _failures.size())
		quit(0 if _failures.is_empty() else 1)
		return
	if args.has("--perf-diag"):
		await _run_perf_diag(spawner, player, hud, main)
		quit(0)
		return

	# ---------------------------------------------------------------- 受击闪白
	var normal: Enemy = spawner._take_from_pool()
	normal.set_physics_process(false)
	normal.spawn(player.global_position + Vector2(90.0, 0.0), player, Enemy.Kind.NORMAL)
	normal.take_damage(3.0)

	_check(normal.is_hit_flash_active(), "普通怪受伤后进入 0.06s 闪白")
	_check(normal.modulate.is_equal_approx(Enemy.HIT_FLASH_COLOR), "闪白时 sprite modulate 变纯白")
	_check(number_pool.get_active_count() == 1, "受伤生成 1 条伤害飘字")

	var number = number_pool.get_active_numbers().back()
	_check(number.get_display_text() == "3", "飘字文本 = 伤害值 3")
	_check(number.get_font_size() == 18, "普通怪飘字字号 18")
	_check(number.global_position.y < normal.global_position.y, "飘字出生在敌人上方")

	var start_y: float = number.global_position.y
	number._process(0.1)
	_check(number.global_position.y < start_y, "飘字随时间向上移动")

	normal._tick_hit_flash(0.061)
	_check(not normal.is_hit_flash_active(), "0.06s 后闪白结束")
	_check(normal.modulate.is_equal_approx(Color.WHITE), "闪白结束 modulate 恢复白色")

	number._process(0.61)
	_check(number_pool.get_active_count() == 0, "飘字 0.6s 后自动回池")

	# ---------------------------------------------------------------- 精英飘字
	var elite: Enemy = spawner._take_from_pool()
	elite.set_physics_process(false)
	elite.spawn(player.global_position + Vector2(-90.0, 0.0), player, Enemy.Kind.ELITE)
	elite.take_damage(5.0)

	var elite_number = number_pool.get_active_numbers().back()
	_check(elite_number.is_elite_number(), "精英伤害飘字标记为精英")
	_check(elite_number.get_font_size() == 28, "精英飘字字号放大到 28")
	elite_number._process(0.61)

	# ---------------------------------------------------------------- 死亡爆裂
	var expected_burst_color: Color = elite.get_effect_color()
	var kills_before: int = Game.get_kills()
	elite.hp = 1.0
	elite.take_damage(1.0)

	_check(not elite.is_alive, "精英 HP 归零后死亡")
	_check(Game.get_kills() == kills_before + 1, "死亡正常计入击杀")
	_check(burst_pool.get_active_count() == 1, "死亡生成 1 个粒子爆裂")

	var burst = burst_pool.get_active_bursts().back()
	_check(burst.get_burst_color().is_equal_approx(expected_burst_color), "爆裂颜色 = 精英类型色")
	_check(burst.get_particle_count() == 18, "精英爆裂 18 颗粒子")
	burst._process(0.5)
	_check(burst_pool.get_active_count() == 0, "爆裂 0.36s 后自动回池")

	# 清掉普通怪，保持后面性能测试从 0 只开始。
	normal.hp = 1.0
	normal.take_damage(1.0)
	_check(spawner.get_alive_count() == 0, "测试敌人已全部回收")


	# ---------------------------------------------------------------- 玩家红闪
	player._invincible_left = 0.0
	player.hp = player.max_hp
	player.take_damage(8.0)

	var flash_rect: ColorRect = hud.get_node("DamageFlash")
	var flash_material := flash_rect.material as ShaderMaterial
	_check(hud.get_damage_flash_intensity() >= 0.999, "玩家受击红闪瞬间拉满")
	_check(flash_rect.visible, "玩家受击时全屏红闪可见")
	_check(float(flash_material.get_shader_parameter("intensity")) >= 0.999, "红闪 shader 强度 = 1")

	hud._tick_damage_flash(0.075)
	_check(absf(hud.get_damage_flash_intensity() - 0.5) < 0.02, "0.075s 后红闪淡到 50%")
	hud._tick_damage_flash(0.08)
	_check(hud.get_damage_flash_intensity() <= 0.001, "0.15s 后红闪强度归零")
	_check(not flash_rect.visible, "红闪结束后 ColorRect 自动隐藏")

	# ---------------------------------------------------------------- 火球冲击波
	var projectile = load("res://projectile.tscn").instantiate()
	world.add_child(projectile)
	projectile.launch(player.global_position, Vector2.RIGHT, 1.0, 80.0)
	projectile._explode()
	_check(ring_pool.get_active_count() == 1, "火球爆炸生成 1 圈描边冲击波")

	var fire_ring = ring_pool.get_active_rings().back()
	_check(fire_ring.get_max_radius() >= 86.0, "火球冲击波半径跟随爆炸半径")
	fire_ring._process(0.21)
	_check(ring_pool.get_active_count() == 0, "火球冲击波 0.2s 后自动回池")
	projectile.despawn()
	projectile.queue_free()

	# ---------------------------------------------------------------- 冰环冲击波
	var frost = load("res://frost_ring.tscn").instantiate()
	world.add_child(frost)
	frost.activate(player.global_position, {
		"radius": 70.0,
		"damage": 0.0,
		"slow": 0.0,
		"slow_duration": 0.0,
		"expand_duration": 0.35,
	})
	_check(ring_pool.get_active_count() == 1, "寒冰环施放生成 1 圈描边冲击波")

	var frost_ring = ring_pool.get_active_rings().back()
	_check(absf(frost_ring.get_max_radius() - 73.5) < 0.01, "冰环冲击波半径 = 冰环半径 ×1.05")
	frost_ring._process(0.21)
	_check(ring_pool.get_active_count() == 0, "冰环冲击波 0.2s 后自动回池")
	frost.despawn()
	frost.queue_free()

	# ---------------------------------------------------------------- 帧率实测
	if args.has("--perf"):
		await _run_perf(spawner, player, hud, main)

	# ---------------------------------------------------------------- 汇总
	await process_frame
	print("========== P10 自检结果：%d 失败 ==========" % _failures.size())
	for failure in _failures:
		print("  FAILED: ", failure)
	quit(0 if _failures.is_empty() else 1)


## 同屏 300 怪帧率实测：禁用垂直同步，测 3 秒平均帧率。
func _run_perf(spawner, player, hud, main) -> void:
	print("---------- 300 怪帧率实测 ----------")
	_prepare_perf(player, main)

	for i in 300:
		spawner._spawn_one()

	var enemies: Array = spawner._active
	for i in enemies.size():
		var angle := randf() * TAU
		var radius := randf_range(70.0, 260.0)
		enemies[i].global_position = player.global_position + Vector2.from_angle(angle) * radius
		enemies[i].hp = 1.0e9
		enemies[i].max_hp = 1.0e9

	hud.set_process(true)
	await process_frame
	_check(spawner.get_alive_count() == 300, "性能测试场上正好 300 只敌人")

	var avg_fps := await _measure_fps(3.0)
	print("[PERF] 同屏 300 怪：%.1f FPS（Engine 上报 %.1f）"
		% [avg_fps, Engine.get_frames_per_second()])
	print("[PERF] 渲染后端：%s | 显示服务器：%s | 视口：%s"
		% [RenderingServer.get_video_adapter_name(), DisplayServer.get_name(),
		str(root.get_visible_rect().size)])

	_check(spawner.get_alive_count() == 300, "3 秒压测期间敌人数量保持 300")
	_check(avg_fps >= 50.0, "同屏 300 怪平均帧率 ≥ 50 FPS")


## 压测环境：关掉自动战斗 / 掉落拾取，避免升级暂停和敌人被技能清掉。
## 只保留敌人 AI、分离、HUD 与 P10 反馈的持续渲染开销。
func _prepare_perf(player, main) -> void:
	paused = false
	if Game.instance != null:
		Game.instance.is_choosing_upgrade = false
		Game.instance._pending_upgrades = 0
		Game.instance.set_process(false)

	var skill_manager = player.get_node_or_null("SkillManager")
	if skill_manager != null:
		skill_manager.set_process(false)
		skill_manager.set_physics_process(false)

	var gem_pool = main.get_node("GemPool")
	for gem in gem_pool._active.duplicate():
		gem.despawn()

	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	# 玩家设为打不死，避免测试期间触发结算暂停，干扰帧率。
	player.max_hp = 1.0e9
	player.hp = 1.0e9
	player._invincible_left = 1.0e12
	player.is_dead = false


## 统计一段真实时间内 SceneTree 实际处理的帧数。
func _measure_fps(seconds: float) -> float:
	var start_us := Time.get_ticks_usec()
	var frames := 0
	while Time.get_ticks_usec() - start_us < int(seconds * 1_000_000.0):
		await process_frame
		frames += 1
	var elapsed := float(Time.get_ticks_usec() - start_us) / 1_000_000.0
	return float(frames) / maxf(elapsed, 0.0001)


## 诊断：区分「密集敌人 AI/分离」与「纯渲染」的瓶颈。
func _run_perf_diag(spawner, player, hud, main) -> void:
	print("---------- 300 怪瓶颈诊断 ----------")
	_prepare_perf(player, main)
	for i in 300:
		spawner._spawn_one()
	var enemies: Array = spawner._active
	for enemy in enemies:
		enemy.hp = 1.0e9
		enemy.max_hp = 1.0e9

	var center: Vector2 = player.global_position
	var cluster_positions: Array[Vector2] = []
	for i in enemies.size():
		var angle := randf() * TAU
		var radius := randf_range(70.0, 260.0)
		cluster_positions.append(center + Vector2.from_angle(angle) * radius)

	var grid_positions: Array[Vector2] = []
	for i in enemies.size():
		var col := i % 20
		var row := i / 20
		grid_positions.append(center + Vector2((col - 9.5) * 40.0, (row - 7.5) * 40.0))

	# 1) 密集 + AI
	for i in enemies.size():
		enemies[i].global_position = cluster_positions[i]
		enemies[i].set_physics_process(true)
	spawner.set_physics_process(true)
	print("[DIAG] 密集 + AI：%.1f FPS" % [await _measure_fps(2.0)])

	# 1b) 密集 + AI，不做分离
	spawner.set_physics_process(false)
	print("[DIAG] 密集 + AI（无分离）：%.1f FPS" % [await _measure_fps(2.0)])

	# 1c) 密集 + 只做分离，不跑 AI
	for i in enemies.size():
		enemies[i].global_position = cluster_positions[i]
		enemies[i].set_physics_process(false)
	spawner.set_physics_process(true)
	print("[DIAG] 密集 + 只分离：%.1f FPS" % [await _measure_fps(2.0)])

	# 2) 网格 + AI
	for i in enemies.size():
		enemies[i].global_position = grid_positions[i]
	print("[DIAG] 网格 + AI：%.1f FPS" % [await _measure_fps(2.0)])

	# 3) 密集 + 冻结（只画）
	for i in enemies.size():
		enemies[i].global_position = cluster_positions[i]
		enemies[i].set_physics_process(false)
	spawner.set_physics_process(false)
	print("[DIAG] 密集 + 冻结：%.1f FPS" % [await _measure_fps(2.0)])

	# 4) 网格 + 冻结（只画）
	for i in enemies.size():
		enemies[i].global_position = grid_positions[i]
	print("[DIAG] 网格 + 冻结：%.1f FPS" % [await _measure_fps(2.0)])
	print("[DIAG] 视口：%s | 适配器：%s"
		% [str(root.get_visible_rect().size), RenderingServer.get_video_adapter_name()])
