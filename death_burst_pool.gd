extends Node
## 死亡粒子爆裂对象池（挂在 Main/DeathBurstPool 上）。
##
## 预生成 POOL_SIZE 个爆裂挂到 World 下，敌人死亡时由 enemy.gd 调用 spawn_at()。

const BURST_SCENE: PackedScene = preload("res://death_burst.tscn")

## 0.36 秒生命周期，96 个足以覆盖高频清怪。
const POOL_SIZE: int = 96

static var instance = null

@export var world_path: NodePath = ^"../World"

var _world: Node2D = null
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
	if _world == null:
		push_error("[DeathBurstPool] 找不到 World 节点，无法建池")
		return
	_build_pool.call_deferred()


func _build_pool() -> void:
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		push_error("[DeathBurstPool] 粒子容器不在场景树里，池建不起来")
		return

	for i in POOL_SIZE:
		var burst := BURST_SCENE.instantiate()
		_world.add_child(burst)
		burst.finished.connect(_on_burst_finished)
		burst.despawn()
		_pool.append(burst)
		_free.append(burst)

	_pool_ready = true


## 在 world_position 播放一次死亡爆裂。
func spawn_burst(world_position: Vector2, color: Color, size_mult: float = 1.0) -> void:
	if not _pool_ready:
		return

	if _free.is_empty():
		if not _warned_exhausted:
			push_warning("[DeathBurstPool] 粒子池已用尽（%d 个），本次跳过" % POOL_SIZE)
			_warned_exhausted = true
		return

	var burst = _free.pop_back()
	_active.append(burst)
	burst.spawn(world_position, color, size_mult)


func _on_burst_finished(burst) -> void:
	if burst == null:
		return

	burst.despawn()

	var idx := _active.find(burst)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	if not _free.has(burst):
		_free.append(burst)

	_warned_exhausted = false


# ------------------------------------------------------------------ 对外查询

func get_active_count() -> int:
	return _active.size()


func get_pool_size() -> int:
	return _pool.size()


func get_free_count() -> int:
	return _free.size()


## 当前场上爆裂列表（自检 / 调试用，返回副本）。
func get_active_bursts() -> Array:
	return _active.duplicate()


## 静态入口：敌人死亡时调用。
static func spawn_at(world_position: Vector2, color: Color, size_mult: float = 1.0) -> void:
	if instance != null:
		instance.spawn_burst(world_position, color, size_mult)
