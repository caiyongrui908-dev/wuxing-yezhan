extends Node2D
## P12「夜魇王」全屏弹幕环对象池。
##
## - BOSS 血量每跨过一个 25% 阈值，调用 fire_ring() 从 BOSS 当前位置放出 24 发弹幕
## - 24 发沿圆周均分、直线飞行（速度 120 px/s），不追踪玩家 → 玩家可以从弹幕缝隙躲开
## - 预生成 POOL_SIZE 发，运行期只激活 / 回收，不 instantiate / queue_free
## - 命中玩家走 player.take_damage()，玩家的无敌帧 / 护盾 / 土减伤照常生效

const DEFAULT_BULLET_COUNT: int = 24
const BULLET_SPEED: float = 120.0
const BULLET_DAMAGE: float = 10.0
const BULLET_LIFETIME: float = 8.0
const BULLET_RADIUS: float = 7.0
const PLAYER_RADIUS: float = 18.0
## 96 = 最多同时保留 4 轮完整弹幕环（BOSS 连续跨多个阈值也不会丢弹）。
const POOL_SIZE: int = 96

var _bullets: Array[Dictionary] = []
var _player: Node2D = null
## 本局已经放出的弹幕环数量（自检 / 调试用）。
var _ring_count: int = 0


func _ready() -> void:
	add_to_group(&"boss_bullet_pool")
	z_index = 4
	_build_pool()
	set_process(false)
	queue_redraw()


func _build_pool() -> void:
	_bullets.clear()
	for i in POOL_SIZE:
		_bullets.append({
			"active": false,
			"position": Vector2.ZERO,
			"velocity": Vector2.ZERO,
			"life": 0.0,
			"damage": BULLET_DAMAGE,
			"radius": BULLET_RADIUS,
		})


## 从 center 放出一圈均分弹幕；返回实际激活数量。
func fire_ring(
	center: Vector2,
	count: int = DEFAULT_BULLET_COUNT,
	speed: float = BULLET_SPEED,
	damage: float = BULLET_DAMAGE
) -> int:
	var bullet_count := maxi(count, 1)
	var move_speed := maxf(speed, 1.0)
	var spawned := 0

	for i in bullet_count:
		var bullet := _take_free_bullet()
		if bullet.is_empty():
			break

		var angle := TAU * float(i) / float(bullet_count)
		bullet["active"] = true
		bullet["position"] = center
		bullet["velocity"] = Vector2.from_angle(angle) * move_speed
		bullet["life"] = BULLET_LIFETIME
		bullet["damage"] = maxf(damage, 0.0)
		spawned += 1

	if spawned > 0:
		_ring_count += 1
		set_process(true)
		queue_redraw()

	return spawned


func _take_free_bullet() -> Dictionary:
	for bullet in _bullets:
		if not bool(bullet["active"]):
			return bullet
	return {}


func _process(delta: float) -> void:
	_resolve_player()

	var active_count := 0
	for bullet in _bullets:
		if not bool(bullet["active"]):
			continue

		var pos: Vector2 = bullet["position"] + (bullet["velocity"] as Vector2) * delta
		var life := float(bullet["life"]) - delta
		bullet["position"] = pos
		bullet["life"] = life

		if life <= 0.0:
			bullet["active"] = false
			continue

		if _player != null and is_instance_valid(_player):
			if not (("is_dead" in _player) and bool(_player.is_dead)):
				var hit_radius := float(bullet["radius"]) + PLAYER_RADIUS
				if pos.distance_squared_to(_player.global_position) <= hit_radius * hit_radius:
					if _player.has_method(&"take_damage"):
						_player.call(&"take_damage", float(bullet["damage"]))
					bullet["active"] = false
					continue

		active_count += 1

	if active_count == 0:
		set_process(false)

	queue_redraw()


## 清空所有弹幕（BOSS 死亡 / 进入无尽模式时调用）。
func clear_all() -> void:
	for bullet in _bullets:
		bullet["active"] = false
	set_process(false)
	queue_redraw()


func _resolve_player() -> void:
	if _player != null and is_instance_valid(_player):
		return
	_player = get_tree().get_first_node_in_group(&"player") as Node2D


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	for bullet in _bullets:
		if not bool(bullet["active"]):
			continue
		var pos: Vector2 = bullet["position"]
		draw_circle(pos, 12.0, Color(0.95, 0.18, 0.42, 0.14))
		draw_circle(pos, 8.0, Color(0.98, 0.24, 0.34, 0.72))
		draw_circle(pos, 4.0, Color(1.0, 0.76, 0.72, 0.95))


# ------------------------------------------------------------------ 自检查询

func get_active_count() -> int:
	var count := 0
	for bullet in _bullets:
		if bool(bullet["active"]):
			count += 1
	return count


func get_pool_size() -> int:
	return _bullets.size()


func get_ring_count() -> int:
	return _ring_count


func get_bullet_speed() -> float:
	return BULLET_SPEED


func get_active_positions() -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for bullet in _bullets:
		if bool(bullet["active"]):
			positions.append(bullet["position"])
	return positions


func get_active_velocities() -> Array[Vector2]:
	var velocities: Array[Vector2] = []
	for bullet in _bullets:
		if bool(bullet["active"]):
			velocities.append(bullet["velocity"])
	return velocities
