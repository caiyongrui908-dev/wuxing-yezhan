extends Node
## 伤害飘字对象池（挂在 Main/DamageNumberPool 上）。
##
## 预生成 POOL_SIZE 个飘字挂到 World 下，之后只做取出 / 回收。
## 敌人每次受到伤害时由 enemy.gd 调用静态入口 spawn_at()。

const NUMBER_SCENE: PackedScene = preload("res://damage_number.tscn")

## 预生成数量：覆盖 0.6 秒生命周期内的高频跳字，避免同一帧大量新建节点。
const POOL_SIZE: int = 192

## 当前运行的对象池实例（enemy.gd 通过静态入口调用）。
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
		push_error("[DamageNumberPool] 找不到 World 节点，无法建池")
		return
	# 与宝石池一致：推迟到本帧末尾，避开祖先节点 setup 阶段。
	_build_pool.call_deferred()


func _build_pool() -> void:
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		push_error("[DamageNumberPool] 飘字容器不在场景树里，池建不起来")
		return

	for i in POOL_SIZE:
		var number := NUMBER_SCENE.instantiate()
		_world.add_child(number)
		number.finished.connect(_on_number_finished)
		number.despawn()
		_pool.append(number)
		_free.append(number)

	_pool_ready = true


## 在 world_position 显示一次伤害飘字。
func spawn_number(world_position: Vector2, amount: float, elite: bool = false) -> void:
	if not _pool_ready:
		return

	if _free.is_empty():
		if not _warned_exhausted:
			push_warning("[DamageNumberPool] 飘字池已用尽（%d 个），本次跳过" % POOL_SIZE)
			_warned_exhausted = true
		return

	var number = _free.pop_back()
	_active.append(number)
	number.spawn(world_position, amount, elite)


func _on_number_finished(number) -> void:
	if number == null:
		return

	number.despawn()

	var idx := _active.find(number)
	if idx != -1:
		_active[idx] = _active[_active.size() - 1]
		_active.pop_back()

	if not _free.has(number):
		_free.append(number)

	_warned_exhausted = false


# ------------------------------------------------------------------ 对外查询

func get_active_count() -> int:
	return _active.size()


func get_pool_size() -> int:
	return _pool.size()


func get_free_count() -> int:
	return _free.size()


## 当前场上的飘字列表（自检 / 调试用，返回副本）。
func get_active_numbers() -> Array:
	return _active.duplicate()


## 在 world_position 显示一次伤害飘字（静态入口，供 enemy.gd 调用）。
static func spawn_at(world_position: Vector2, amount: float, elite: bool = false) -> void:
	if instance != null:
		instance.spawn_number(world_position, amount, elite)
