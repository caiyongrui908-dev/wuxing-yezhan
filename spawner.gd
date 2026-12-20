extends Node
## 刷怪器 + 敌人对象池（挂在 Main/Spawner 上）。
##
## 1) 对象池：_ready 时一次性预生成 POOL_SIZE 个敌人挂到 World 下，
##    之后只做「取出 / 回收」，运行期绝不 instantiate / queue_free。
## 2) 刷怪：在玩家周围 SPAWN_RADIUS_MIN~MAX 的圆环上随机点出生，
##    间隔随游戏分钟数衰减：1.0 × 0.88^分钟，下限 0.15 秒。
## 3) 上限：同屏存活敌人不超过 MAX_ALIVE，达上限暂停生成。
## 4) 分离：均匀网格分桶，只和本格 + 邻格结算；位置 / 半径先缓存，
##    结果批量写回，避免逐对写 Node2D 变换导致掉帧。
## 5) 类型：第 3 分钟起 10% 混入疾行魇；第 3 分钟起每 2 分钟独立刷 1 只精英魇将。
## 6) BOSS：15:00 清场并生成「夜魇王」，BOSS 存活期间暂停普通 / 精英刷怪；
##    BOSS 自带每 5 秒 6 只小怪的召唤，走同一对象池。
## 7) 无尽：BOSS 击杀后由 Game 切到无尽模式，普通刷怪按原曲线继续，不再生成 BOSS。

## BOSS 生成时发出（Game / HUD 可监听）。
signal boss_spawned(boss: Node2D)
## BOSS 被击杀时发出（Game 据此进入胜利结算）。
signal boss_defeated

## P12 BOSS 场景。
const BOSS_SCENE: PackedScene = preload("res://boss.tscn")
## BOSS 固定在第 15 分钟（900 秒）生成。
const BOSS_SPAWN_TIME: float = 900.0

const POOL_SIZE: int = 320
const MAX_ALIVE: int = 300

const SPAWN_RADIUS_MIN: float = 700.0
const SPAWN_RADIUS_MAX: float = 800.0

const BASE_INTERVAL: float = 1.0
const INTERVAL_DECAY: float = 0.88
const MIN_INTERVAL: float = 0.15

## 疾行魇：第 3 分钟（180 秒）起，每次普通刷怪有 10% 概率替换成疾行魇。
const SWIFT_UNLOCK_TIME: float = 180.0
const SWIFT_CHANCE: float = 0.10

## 精英魇将：第 3 分钟（180 秒）首次刷出，之后每 120 秒 1 只。
const ELITE_FIRST_SPAWN_TIME: float = 180.0
const ELITE_SPAWN_INTERVAL: float = 120.0

## 分离参数：敌人圆心间距小于这个值时互相推开（保证不会完全叠在一起）。
const SEPARATION_RADIUS: float = 36.0
## 每个敌人每帧最多被推开多少像素，防止大面积重叠时一帧炸开；
## 两两结算时单对位移也受这个上限约束。
const MAX_PAIR_CORRECTION: float = 3.0
## 速度弹簧系数：每 1px 重叠产生多少 px/s 的外推速度，用来对抗向心挤压。
const SEPARATION_SPRING: float = 80.0
## 单个敌人每帧的分离速度上限。
const MAX_SEPARATION_SPEED: float = 220.0
## 网格单元边长。必须 >= 场上最大两个敌人的半径之和（精英 35.2+35.2=70.4），
## 否则跨格的精英可能漏掉邻格检查。
const CELL_SIZE: float = SEPARATION_RADIUS * 2.0

@export var enemy_scene: PackedScene = preload("res://enemy.tscn")
@export var world_path: NodePath = ^"../World"
@export var player_path: NodePath = ^"../World/Player"

var _world: Node2D = null
var _player: Node2D = null

var _pool: Array[Enemy] = []      # 全部敌人（含休眠的）
var _free: Array[Enemy] = []      # 空闲可复用
var _active: Array[Enemy] = []    # 当前存活

var _spawn_accumulator: float = 0.0
## 下一只精英魇将的刷新时间（游戏秒）。首次 180 秒，之后每次 +120 秒。
var _next_elite_time: float = ELITE_FIRST_SPAWN_TIME
## 本局已刷出的精英数量（自检 / 调试用）。
var _elite_spawn_count: int = 0
var _grid: Dictionary = {}        # Vector2i -> Array[int]（_active 的下标）

## P12 BOSS / 无尽模式状态。
var _boss: Node2D = null
var _boss_spawned: bool = false
var _boss_active: bool = false
var _boss_defeated: bool = false
var _endless: bool = false


func _ready() -> void:
	add_to_group(&"spawner")
	_world = get_node_or_null(world_path) as Node2D
	_player = get_node_or_null(player_path) as Node2D
	if _world == null:
		push_error("[Spawner] 找不到 World 节点，无法建池")
		set_process(false)
		set_physics_process(false)
		return

	_build_pool()


# ------------------------------------------------------------------ 对象池

func _build_pool() -> void:
	for i in POOL_SIZE:
		var enemy: Enemy = enemy_scene.instantiate()
		_world.add_child(enemy)
		enemy.died.connect(_on_enemy_died)
		enemy.despawn()
		_pool.append(enemy)
		_free.append(enemy)


func _take_from_pool() -> Enemy:
	if _free.is_empty():
		return null
	var enemy: Enemy = _free.pop_back()
	_active.append(enemy)
	return enemy


func _recycle(enemy: Enemy) -> void:
	enemy.despawn()

	# swap-remove：O(1) 移除，不需要保持顺序
	var idx := _active.find(enemy)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	_free.append(enemy)


# -------------------------------------------------------------------- 刷怪

func _process(delta: float) -> void:
	# BOSS 优先：15:00 到点后先清场并生成 BOSS；BOSS 存活期间不再刷普通怪 / 精英。
	_tick_boss_spawn()
	if _boss_active:
		return

	# 精英计时独立于普通刷怪间隔：3:00 / 5:00 / 7:00… 各刷 1 只。
	_tick_elite_spawn()

	var interval := current_spawn_interval()
	_spawn_accumulator += delta

	var guard := 0
	while _spawn_accumulator >= interval:
		# 达到同屏上限 / 池空 → 暂停生成，并把累积量封顶在 1 个间隔内
		if _active.size() >= MAX_ALIVE or _free.is_empty():
			_spawn_accumulator = minf(_spawn_accumulator, interval)
			break
		_spawn_accumulator -= interval
		_spawn_one()
		guard += 1
		if guard >= 32:
			break


## 15:00 到点生成 BOSS；只生成一次。未到点 / 已生成 / 无尽模式时直接返回。
func _tick_boss_spawn() -> void:
	if _boss_spawned or _endless:
		return
	if Game.get_elapsed() + 0.0001 < BOSS_SPAWN_TIME:
		return
	if spawn_boss():
		# BOSS 登场清掉场上的普通怪，给召唤物留出对象池容量，也让 BOSS 战更清晰。
		_clear_active_enemies()


## 立即生成 BOSS；成功返回 true。失败时下一帧继续尝试，保证 15:00 不漏刷。
func spawn_boss() -> bool:
	if _boss_spawned or _endless:
		return false

	var player := _resolve_player()
	if player == null or _world == null:
		return false

	var boss := BOSS_SCENE.instantiate() as Node2D
	if boss == null:
		push_error("[Spawner] BOSS 场景实例化失败")
		return false

	_world.add_child(boss)
	if not boss.has_method(&"setup"):
		push_error("[Spawner] boss.tscn 缺少 setup()")
		boss.queue_free()
		return false

	boss.call(&"setup", _random_spawn_position(player), player, Game.get_elapsed())
	if boss.has_signal(&"defeated"):
		boss.connect(&"defeated", _on_boss_defeated)

	_boss = boss
	_boss_spawned = true
	_boss_active = true
	SoundManager.play("boss_spawn")
	print("[Spawner] BOSS 准时刷新：%s（%s）"
		% [boss.get_display_name() if boss.has_method(&"get_display_name") else "夜魇王",
			Game.format_time(Game.get_elapsed())])
	boss_spawned.emit(boss)
	return true


## 场上普通怪全部回收（不记击杀、不掉落），用于 BOSS 登场清场。
func _clear_active_enemies() -> void:
	var targets := _active.duplicate()
	for enemy in targets:
		if is_instance_valid(enemy):
			_recycle(enemy)
	print("[Spawner] BOSS 登场，清空场上 %d 只普通怪" % targets.size())


## BOSS 召唤：在 center 周围环形刷 count 只普通小怪；返回实际生成数量。
func spawn_boss_minions(
	center: Vector2,
	count: int,
	radius_min: float = 90.0,
	radius_max: float = 160.0
) -> int:
	var player := _resolve_player()
	if player == null:
		return 0

	var spawned := 0
	for i in maxi(count, 0):
		if _active.size() >= MAX_ALIVE or _free.is_empty():
			break

		var enemy := _take_from_pool()
		if enemy == null:
			break

		var angle := randf() * TAU
		var distance := randf_range(minf(radius_min, radius_max), maxf(radius_min, radius_max))
		var offset := Vector2.from_angle(angle) * distance
		enemy.spawn(center + offset, player, Enemy.Kind.NORMAL)
		spawned += 1

	return spawned


func _on_boss_defeated(_boss_node: Node2D) -> void:
	if not _boss_active:
		return
	_boss_active = false
	_boss_defeated = true
	print("[Spawner] BOSS 已击杀，等待胜利结算 / 无尽模式")
	boss_defeated.emit()


## 胜利面板点「无尽模式」：恢复普通刷怪，不再生成 BOSS。
func enter_endless() -> void:
	_endless = true
	_boss_spawned = true
	_boss_active = false
	# BOSS 战期间不累计普通刷怪进度，避免继续瞬间补刷一大波。
	_spawn_accumulator = 0.0
	# 15:00 原本轮到精英；进入无尽后顺延一轮，避免刚继续就贴脸刷精英。
	_next_elite_time = maxf(_next_elite_time, Game.get_elapsed() + ELITE_SPAWN_INTERVAL)
	print("[Spawner] 进入无尽模式：刷怪曲线继续，不再生成 BOSS")


## 当前生成间隔（秒）：第 1 分钟 1.0s，之后每过一分钟 ×0.88，下限 0.15s。
func current_spawn_interval() -> float:
	var minutes := floorf(Game.get_elapsed() / 60.0)
	var interval := BASE_INTERVAL * pow(INTERVAL_DECAY, minutes)
	return maxf(interval, MIN_INTERVAL)


## 精英魇将计时：游戏时间到达 180 / 300 / 420… 秒时刷 1 只。
## 如果对象池暂时没有空闲敌人，本帧不推进计时，下一帧继续尝试，保证「准时」不漏刷。
func _tick_elite_spawn() -> void:
	var elapsed := Game.get_elapsed()
	while elapsed + 0.0001 >= _next_elite_time:
		if not _spawn_elite():
			return
		_next_elite_time += ELITE_SPAWN_INTERVAL


## 刷 1 只精英魇将；成功返回 true。
func _spawn_elite() -> bool:
	var player := _resolve_player()
	if player == null:
		return false

	var enemy := _take_from_pool()
	if enemy == null:
		return false

	enemy.spawn(_random_spawn_position(player), player, Enemy.Kind.ELITE)
	_elite_spawn_count += 1
	print("[Spawner] 精英魇将刷新：第 %d 只（本局 %s）"
		% [_elite_spawn_count, Game.format_time(Game.get_elapsed())])
	return true


## 按当前游戏时间决定本次普通刷怪的类型：3 分钟后 10% 概率为疾行魇。
## roll 参数用于自检注入固定随机值；<0 时使用真实随机。
func pick_spawn_kind(roll: float = -1.0) -> Enemy.Kind:
	if Game.get_elapsed() < SWIFT_UNLOCK_TIME:
		return Enemy.Kind.NORMAL

	var value := roll if roll >= 0.0 else randf()
	return Enemy.Kind.SWIFT if value < SWIFT_CHANCE else Enemy.Kind.NORMAL


func _spawn_one() -> void:
	var player := _resolve_player()
	if player == null:
		return

	var enemy := _take_from_pool()
	if enemy == null:
		return

	enemy.spawn(_random_spawn_position(player), player, pick_spawn_kind())


## P15 分裂词缀：在指定世界坐标立即生成一只普通夜魇（走对象池）。
func spawn_normal_at(pos: Vector2) -> void:
	var player := _resolve_player()
	if player == null:
		return
	var enemy := _take_from_pool()
	if enemy == null:
		return
	enemy.spawn(pos, player, Enemy.Kind.NORMAL)


## 玩家周围 700~800 px 圆环上的随机点（超出相机视野，从屏幕外刷出）。
func _random_spawn_position(player: Node2D) -> Vector2:
	var angle := randf() * TAU
	var distance := randf_range(SPAWN_RADIUS_MIN, SPAWN_RADIUS_MAX)
	return player.global_position + Vector2(cos(angle), sin(angle)) * distance


func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	_player = get_tree().get_first_node_in_group(&"player") as Node2D
	return _player


func _on_enemy_died(enemy: Enemy) -> void:
	_recycle(enemy)


# -------------------------------------------------------------------- 分离

func _physics_process(_delta: float) -> void:
	_update_separation()


## 均匀网格分离：每个敌人只和自己所在格 + 周围 8 格里的敌人结算，且每对只算一次。
## 位置修正 + 速度弹簧双重作用：人挤人时也能维持 SEPARATION_RADIUS 左右的实际间距。
## 性能：位置 / 半径先缓存进 Packed 数组，内层循环不碰 Node2D 属性；
## 结果也先写在数组里，最后每个敌人只写一次，避免上万次变换通知。
func _update_separation() -> void:
	var count := _active.size()
	if count <= 1:
		return

	var positions := PackedVector2Array()
	var radii := PackedFloat32Array()
	var offsets := PackedVector2Array()
	var pushes := PackedVector2Array()
	positions.resize(count)
	radii.resize(count)
	offsets.resize(count)
	pushes.resize(count)

	# 1) 建格（同时缓存位置 / 半径，避免内层循环反复读 Node2D 变换）
	_grid.clear()
	for i in count:
		var enemy: Enemy = _active[i]
		var pos := enemy.global_position
		positions[i] = pos
		radii[i] = enemy.get_radius()
		var key := _cell_of(pos)
		if _grid.has(key):
			(_grid[key] as Array).append(i)
		else:
			_grid[key] = [i]

	# 2) 近邻两两推开（j > i 保证每对只处理一次，各退一半）
	#    a) 位置修正：直接顶开，保证不会完全重叠
	#    b) 速度弹簧：持续对抗「所有人朝同一点挤」的向心压力
	for i in count:
		var base := _cell_of(positions[i])
		var acc_offset := offsets[i]
		var acc_push := pushes[i]
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var key := base + Vector2i(dx, dy)
				if not _grid.has(key):
					continue
				for j in (_grid[key] as Array):
					if j <= i:
						continue

					# 普通怪沿用 36px；精英 2.2 倍体型需要更大的安全间距。
					var pair_radius := maxf(SEPARATION_RADIUS, radii[i] + radii[j])
					var radius_sq := pair_radius * pair_radius
					var diff := positions[i] - positions[j]
					var d_sq := diff.length_squared()
					if d_sq >= radius_sq or d_sq < 0.0001:
						continue

					var dist := sqrt(d_sq)
					var overlap := pair_radius - dist
					var axis := diff / dist

					var shift := minf(overlap, MAX_PAIR_CORRECTION) * 0.5
					var offset := axis * shift
					acc_offset += offset
					offsets[j] -= offset

					var push := axis * (overlap * SEPARATION_SPRING)
					acc_push += push
					pushes[j] -= push
		offsets[i] = acc_offset
		pushes[i] = acc_push

	# 3) 限制分离速度，避免人被弹飞；位置修正也做同样的单帧上限。
	#    每个敌人只在这里写一次分离状态，下一物理帧由 enemy 统一应用。
	var max_sq := MAX_SEPARATION_SPEED * MAX_SEPARATION_SPEED
	var max_offset_sq := MAX_PAIR_CORRECTION * MAX_PAIR_CORRECTION
	for i in count:
		var enemy: Enemy = _active[i]
		var push := pushes[i]
		if push.length_squared() > max_sq:
			push = push.normalized() * MAX_SEPARATION_SPEED
		enemy.separation_push = push

		var offset := offsets[i]
		if offset.length_squared() > max_offset_sq:
			offset = offset.normalized() * MAX_PAIR_CORRECTION
		enemy.separation_offset = offset


func _cell_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / CELL_SIZE), floori(pos.y / CELL_SIZE))


# ------------------------------------------------------------------ 对外查询

## 当前存活敌人数（HUD / 调试用）。
func get_alive_count() -> int:
	return _active.size()


## 当前场上存活的精英魇将数量（爆裂词缀预警中的已死精英不计入）。
func count_active_elites() -> int:
	var n := 0
	for enemy in _active:
		if enemy.is_alive and enemy.is_elite():
			n += 1
	return n


## 池子总容量。
func get_pool_size() -> int:
	return _pool.size()


## 下一只精英魇将的刷新时间（游戏秒，自检 / 调试用）。
func get_next_elite_spawn_time() -> float:
	return _next_elite_time


## 本局已刷出的精英魇将数量。
func get_elite_spawn_count() -> int:
	return _elite_spawn_count


## 当前疾行魇混入概率：3 分钟前 0，之后 10%。
func get_swift_chance() -> float:
	return SWIFT_CHANCE if Game.get_elapsed() >= SWIFT_UNLOCK_TIME else 0.0


## BOSS 固定刷新时间（游戏秒）。
func get_boss_spawn_time() -> float:
	return BOSS_SPAWN_TIME


## 当前 BOSS 节点；未生成 / 已释放时返回 null。
func get_boss() -> Node2D:
	if _boss != null and is_instance_valid(_boss):
		return _boss
	return null


func has_boss() -> bool:
	return get_boss() != null


func is_boss_active() -> bool:
	return _boss_active


func is_boss_defeated() -> bool:
	return _boss_defeated


func is_endless_mode() -> bool:
	return _endless
