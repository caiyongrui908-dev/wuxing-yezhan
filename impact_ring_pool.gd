extends Node
## 冲击波描边圈对象池（挂在 Main/ImpactRingPool 上）。
##
## 火球爆炸、寒冰环施放时通过静态入口 spawn_at() 取一个圈播放，
## 播完自动回池；运行期不 instantiate / queue_free。

const RING_SCENE: PackedScene = preload("res://impact_ring.tscn")

## 0.2 秒动画，24 个足够覆盖所有技能同时施放。
const POOL_SIZE: int = 24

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
		push_error("[ImpactRingPool] 找不到 World 节点，无法建池")
		return
	_build_pool.call_deferred()


func _build_pool() -> void:
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		push_error("[ImpactRingPool] 圈特效容器不在场景树里，池建不起来")
		return

	for i in POOL_SIZE:
		var ring := RING_SCENE.instantiate()
		_world.add_child(ring)
		ring.finished.connect(_on_ring_finished)
		ring.despawn()
		_pool.append(ring)
		_free.append(ring)

	_pool_ready = true


## 播放一圈扩散描边；color / radius / duration / width 都由调用方决定。
func spawn_ring(
	world_position: Vector2,
	color: Color,
	max_radius: float,
	duration: float = 0.20,
	width: float = 3.0
) -> void:
	if not _pool_ready:
		return

	if _free.is_empty():
		if not _warned_exhausted:
			push_warning("[ImpactRingPool] 圈特效池已用尽（%d 个），本次跳过" % POOL_SIZE)
			_warned_exhausted = true
		return

	var ring = _free.pop_back()
	_active.append(ring)
	ring.play(world_position, color, max_radius, duration, width)


func _on_ring_finished(ring) -> void:
	if ring == null:
		return

	ring.despawn()

	var idx := _active.find(ring)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	if not _free.has(ring):
		_free.append(ring)

	_warned_exhausted = false


# ------------------------------------------------------------------ 对外查询

func get_active_count() -> int:
	return _active.size()


func get_pool_size() -> int:
	return _pool.size()


func get_free_count() -> int:
	return _free.size()


## 当前场上圈特效列表（自检 / 调试用，返回副本）。
func get_active_rings() -> Array:
	return _active.duplicate()


## 静态入口：火球爆炸 / 寒冰环施放时调用。
static func spawn_at(
	world_position: Vector2,
	color: Color,
	max_radius: float,
	duration: float = 0.20,
	width: float = 3.0
) -> void:
	if instance != null:
		instance.spawn_ring(world_position, color, max_radius, duration, width)
