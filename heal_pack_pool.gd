extends Node
## 回血包对象池（挂在 Main/HealPackPool 上）。
##
## 精英魇将死亡时由 enemy.gd 调用静态入口 spawn_at()，在死亡位置附近掉 1 个绿色十字。
## 和宝石池一样：_ready 后延迟一次性预生成，之后只做取出 / 回收，运行期不 instantiate。

const HEAL_PACK_SCENE: PackedScene = preload("res://heal_pack.tscn")

## 预生成数量。精英每 2 分钟 1 只、回血包 30 秒消失，16 个足够覆盖极端情况。
const POOL_SIZE: int = 16

## 当前运行的回血包池实例（enemy.gd 通过静态入口调用）。
static var instance = null

@export var world_path: NodePath = ^"../World"
@export var player_path: NodePath = ^"../World/Player"

var _world: Node2D = null
var _player: Node2D = null

var _pool: Array = []
var _free: Array = []
var _active: Array = []
var _pool_ready: bool = false
var _warned_exhausted: bool = false


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_world = get_node_or_null(world_path) as Node2D
	_player = get_node_or_null(player_path) as Node2D
	if _world == null:
		push_error("[HealPackPool] 找不到 World 节点，无法建池")
		return

	# 与 GemPool / Spawner 一致：推迟到本帧末尾，避免祖先节点正处于 setup 状态。
	_build_pool.call_deferred()


# ------------------------------------------------------------------ 对象池

func _build_pool() -> void:
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		push_error("[HealPackPool] 回血包容器不在场景树里，池建不起来")
		return

	for i in POOL_SIZE:
		var pack := HEAL_PACK_SCENE.instantiate()
		_world.add_child(pack)
		pack.collected.connect(_on_pack_collected)
		pack.expired.connect(_on_pack_expired)
		pack.despawn()
		_pool.append(pack)
		_free.append(pack)

	_pool_ready = true


## 在 position 掉 1 个回血包（精英死亡时调用；池没建好 / 用尽就跳过）。
func spawn_pack(position: Vector2) -> void:
	if not _pool_ready:
		return

	if _free.is_empty():
		if not _warned_exhausted:
			push_warning("[HealPackPool] 回血包池已用尽（%d 个），掉落被跳过" % POOL_SIZE)
			_warned_exhausted = true
		return

	var pack = _free.pop_back()
	_active.append(pack)
	pack.spawn(position, _resolve_player())


func _on_pack_collected(pack) -> void:
	_recycle(pack)


func _on_pack_expired(pack) -> void:
	_recycle(pack)


## 回池 + 从场上列表移除（swap-remove，O(1)）。
func _recycle(pack) -> void:
	if pack == null:
		return

	pack.despawn()

	var idx := _active.find(pack)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	if not _free.has(pack):
		_free.append(pack)

	_warned_exhausted = false


func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	_player = get_tree().get_first_node_in_group(&"player") as Node2D
	return _player


# ------------------------------------------------------------------ 对外查询

## 场上还没被捡走 / 没超时的回血包数量（HUD / 自检用）。
func get_active_count() -> int:
	return _active.size()


## 池子总容量（预生成数量）。
func get_pool_size() -> int:
	return _pool.size()


## 当前空闲可复用的回血包数量。
func get_free_count() -> int:
	return _free.size()


## 场上回血包列表（自检 / 调试用，返回副本）。
func get_active_packs() -> Array:
	return _active.duplicate()


## 在 position 掉 1 个回血包（静态入口，供 enemy.gd 调用；池不存在时安全忽略）。
static func spawn_at(position: Vector2) -> void:
	if instance != null:
		instance.spawn_pack(position)
