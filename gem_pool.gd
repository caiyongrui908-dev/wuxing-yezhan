extends Node
## 经验宝石对象池（挂在 Main/GemPool 上）。
##
## 1) 对象池：_ready 时延迟一次性预生成 POOL_SIZE 颗宝石挂到 World 下，
##    之后只做「取出 / 回收」，运行期绝不 instantiate / queue_free（和敌人池一个套路）。
## 2) 掉落：普通敌人死亡时由 enemy.gd 调用静态入口 spawn_at() 在死亡位置掉 1 颗；
##    精英魇将通过 value=5 掉 1 颗 5 点大宝石（同一对象池，只改经验和外观）。
## 3) 拾取：宝石自己飞到玩家身上后发出 collected，本节点负责回收 + 通知 Game 加经验。

const GEM_SCENE: PackedScene = preload("res://gem.tscn")
const GemScript = preload("res://gem.gd")
## P16 夜相配置。
const NightPhases = preload("res://data/night_phases.gd")

## 预生成数量。
const POOL_SIZE: int = 512

## 当前运行的宝石池实例；Main 进入场景树时自动赋值（enemy.gd 通过静态入口调用）。
static var instance = null

@export var world_path: NodePath = ^"../World"
@export var player_path: NodePath = ^"../World/Player"

var _world: Node2D = null
var _player: Node2D = null

var _pool: Array = []      # 全部宝石（含休眠的）
var _free: Array = []      # 空闲可复用
var _active: Array = []    # 当前场上的宝石

## 池是否已经建好（建池被推迟到本帧末尾，见 _ready 注释）。
var _pool_ready: bool = false
## 池满的警告只打一次，避免每死一个怪刷一行。
var _warned_exhausted: bool = false

## P16 夜相：经验倍率的累加小数余量（避免每次四舍五入丢经验）。
var _exp_remainder: float = 0.0


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_world = get_node_or_null(world_path) as Node2D
	_player = get_node_or_null(player_path) as Node2D
	if _world == null:
		push_error("[GemPool] 找不到 World 节点，无法建池")
		return

	# 建池必须推迟到本帧末尾：_ready 触发时祖先节点还处于「正在设置子节点」状态，
	# 此时往 World 里 add_child 会被引擎拒绝（Parent node is busy setting up children）。
	_build_pool.call_deferred()


# ------------------------------------------------------------------ 对象池

func _build_pool() -> void:
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		push_error("[GemPool] 宝石容器不在场景树里，宝石池建不起来")
		return

	for i in POOL_SIZE:
		var gem := GEM_SCENE.instantiate()
		_world.add_child(gem)
		gem.collected.connect(_on_gem_collected)
		gem.despawn()
		_pool.append(gem)
		_free.append(gem)

	_pool_ready = true


## 在 position 掉 1 颗经验宝石（敌人死亡时调用；池没建好 / 已用尽就跳过）。
## value > 1 时为大宝石（例如精英魇将的 5 点宝石）。
func spawn_gem(position: Vector2, value: int = GemScript.EXP_VALUE) -> void:
	if not _pool_ready:
		return

	if _free.is_empty():
		if not _warned_exhausted:
			push_warning("[GemPool] 宝石池已用尽（%d 颗），掉落被跳过" % POOL_SIZE)
			_warned_exhausted = true
		return

	var gem = _free.pop_back()
	_active.append(gem)
	gem.spawn(position, _resolve_player(), value)


## 宝石被拾取 → 回池 + 记经验（运行期不销毁）。
func _on_gem_collected(gem) -> void:
	if gem == null:
		return

	# 必须先读经验值再 despawn()：despawn 会把大宝石的 exp_value 重置成 1。
	var exp_amount := GemScript.EXP_VALUE
	if gem.has_method(&"get_exp_value"):
		exp_amount = int(gem.get_exp_value())

	gem.despawn()

	# swap-remove：O(1) 移除，不需要保持顺序
	var idx := _active.find(gem)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	if not _free.has(gem):
		_free.append(gem)

	_warned_exhausted = false

	# P16 夜相经验倍率：乘倍率并累加小数余量，避免频繁四舍五入丢经验。
	var mult: float = NightPhases.exp_mult(Game.get_elapsed())
	var total: float = float(exp_amount) * mult + _exp_remainder
	var whole: int = int(floor(total))
	_exp_remainder = total - float(whole)
	Game.register_gem_pickup(maxi(whole, 0))


func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	_player = get_tree().get_first_node_in_group(&"player") as Node2D
	return _player


# ------------------------------------------------------------------ 对外查询

## 场上还没被捡走的宝石数量（HUD / 自检用）。
func get_active_count() -> int:
	return _active.size()


## 池子总容量（预生成数量）。
func get_pool_size() -> int:
	return _pool.size()


## 当前空闲可复用的宝石数量。
func get_free_count() -> int:
	return _free.size()


## 在 position 掉 1 颗宝石（静态入口，供 enemy.gd 调用；池不存在时安全忽略）。
## value > 1 时掉 5 点大宝石。
static func spawn_at(position: Vector2, value: int = GemScript.EXP_VALUE) -> void:
	if instance != null:
		instance.spawn_gem(position, value)
