extends Node2D
## 「爆裂火球」投射物（对象池复用，由 SkillManager 预生成 64 个）。
##
## - 直线飞行：速度 / 最大射程 / 命中半径等全部来自 data/skills.gd，本脚本不写死数值
## - 命中敌人或飞满射程 → 以当前落点为中心爆炸：
##     半径内所有存活敌人调用 take_damage(伤害)
## - 爆炸表现：橙红色圆圈在 0.15s 内快速扩散并淡出
##
## 所有状态都在 despawn() 里重置干净，保证从池里取出时不带上一发的残留。

const Skills = preload("res://data/skills.gd")
## P10：火球爆炸时额外播放一圈快速扩散的描边圆（纯表现）。
const ImpactRingPoolScript = preload("res://impact_ring_pool.gd")

## 爆炸动画播完、可以回池时发出（SkillManager 监听后回收）。
signal finished(projectile: Node2D)

enum State {
	IDLE,      ## 在池里休眠
	FLYING,    ## 直线飞行
	BLASTING,  ## 爆炸扩散中
}

## 当前状态。
var state: State = State.IDLE

## 飞行方向（单位向量）。
var _direction: Vector2 = Vector2.RIGHT
## 已经飞过的距离（px）。
var _travelled: float = 0.0
## 本发爆炸伤害。
var _damage: float = 0.0
## 本发爆炸半径（px）。
var _blast_radius: float = 0.0
## P17 本发火球携带的五行属性（由 SkillManager 从 data/elements.gd 取出传入）。
var _elements: Array = []
## 爆炸动画剩余时间（秒）。
var _blast_left: float = 0.0


func _ready() -> void:
	despawn()


## 从池里取出并发射。
## spawn_position：出膛点（世界坐标）；direction：飞行方向（内部归一化）；
## damage：爆炸伤害；blast_radius：爆炸半径（px）；elements：命中时的技能属性。
func launch(
	spawn_position: Vector2,
	direction: Vector2,
	damage: float,
	blast_radius: float,
	elements: Array = []
) -> void:
	global_position = spawn_position
	_direction = direction.normalized()
	if _direction.is_zero_approx():
		_direction = Vector2.RIGHT

	_damage = maxf(damage, 0.0)
	_blast_radius = maxf(blast_radius, 1.0)
	_elements = elements.duplicate()
	_travelled = 0.0
	_blast_left = 0.0

	state = State.FLYING
	visible = true
	set_physics_process(true)
	queue_redraw()


## 回池：清掉上一发的所有残留状态（不 queue_free）。
func despawn() -> void:
	state = State.IDLE
	_direction = Vector2.RIGHT
	_travelled = 0.0
	_damage = 0.0
	_blast_radius = 0.0
	_elements.clear()
	_blast_left = 0.0
	visible = false
	set_physics_process(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	match state:
		State.FLYING:
			_update_flying(delta)
		State.BLASTING:
			_update_blasting(delta)


# -------------------------------------------------------------------- 飞行 / 爆炸

func _update_flying(delta: float) -> void:
	var step := Skills.FIREBALL_SPEED * delta
	var remaining := Skills.FIREBALL_MAX_RANGE - _travelled
	if step >= remaining:
		step = maxf(remaining, 0.0)

	global_position += _direction * step
	_travelled += step

	# 520px/s、物理帧 60Hz → 每帧约 8.7px，不会跳过半径 16 的敌人，直接按帧末位置判定
	if _find_hit_enemy() != null:
		_explode()
		return

	# 到射程尽头还没命中 → 在落点爆炸（溅射照样结算）
	if _travelled >= Skills.FIREBALL_MAX_RANGE - 0.01:
		_explode()


func _update_blasting(delta: float) -> void:
	_blast_left = maxf(_blast_left - delta, 0.0)
	queue_redraw()

	if _blast_left <= 0.0:
		despawn()
		finished.emit(self)


## 在当前落点爆炸：先结算伤害，再播扩散圈。
func _explode() -> void:
	state = State.BLASTING
	_blast_left = Skills.EXPLOSION_DURATION
	_apply_blast_damage()
	# P10：在原有爆炸圈之外再加一圈更快的描边冲击波，强化命中反馈。
	ImpactRingPoolScript.spawn_at(
		global_position, Color(1.0, 0.58, 0.18, 1.0), _blast_radius * 1.08, 0.20, 3.0
	)
	queue_redraw()


## 爆炸半径内所有存活敌人吃伤害。
func _apply_blast_damage() -> void:
	var radius_sq := _blast_radius * _blast_radius
	var origin := global_position

	# 先复制一份再遍历：take_damage 可能打死敌人 → 刷怪器会就地（换位删除）回收，
	# 直接遍历原数组会漏怪 / 越界。
	var targets: Array = _enemy_nodes().duplicate()

	for enemy in targets:
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node == null:
			continue
		if origin.distance_squared_to(node.global_position) <= radius_sq:
			enemy.take_damage(_damage, _elements)


## 返回与火球重叠的存活敌人；没命中返回 null。
func _find_hit_enemy() -> Node2D:
	var origin := global_position

	for enemy in _enemy_nodes():
		if not is_instance_valid(enemy):
			continue
		if not enemy.is_alive:
			continue
		var node := enemy as Node2D
		if node == null:
			continue

		# 命中距离跟随敌人体型：疾行魇 0.7 倍、精英 2.2 倍。
		var enemy_radius := Enemy.RADIUS
		if enemy.has_method(&"get_radius"):
			enemy_radius = float(enemy.get_radius())
		var hit_distance := Skills.FIREBALL_HIT_RADIUS + enemy_radius
		if origin.distance_squared_to(node.global_position) <= hit_distance * hit_distance:
			return node

	return null


## 场景里所有敌人（"enemy" 组，含池里休眠的，调用方自己用 is_alive 过滤）。
func _enemy_nodes() -> Array:
	var nodes: Array = get_tree().get_nodes_in_group(&"enemy")
	return nodes


# ------------------------------------------------------------------------ 绘制

func _draw() -> void:
	match state:
		State.FLYING:
			_draw_fireball()
		State.BLASTING:
			_draw_explosion()


## 火球：两段朝后拖的尾迹 + 外发光 + 橙红球体 + 明亮核心。
func _draw_fireball() -> void:
	var r := Skills.FIREBALL_HIT_RADIUS
	var back := -_direction

	draw_circle(back * (r * 2.2), r * 0.75, Color(1.0, 0.35, 0.08, 0.16))
	draw_circle(back * (r * 1.2), r * 0.95, Color(1.0, 0.42, 0.10, 0.30))
	draw_circle(Vector2.ZERO, r * 1.35, Color(1.0, 0.45, 0.12, 0.28))
	draw_circle(Vector2.ZERO, r, Color(1.0, 0.52, 0.16, 0.95))
	draw_circle(Vector2.ZERO, r * 0.55, Color(1.0, 0.90, 0.55, 1.0))


## 爆炸：橙红色圆圈从 35% 扩散到 100% 半径，同时整体淡出。
func _draw_explosion() -> void:
	var t := 1.0 - _blast_left / Skills.EXPLOSION_DURATION
	t = clampf(t, 0.0, 1.0)

	var fade := 1.0 - t
	var radius := _blast_radius * lerpf(0.35, 1.0, t)

	draw_circle(Vector2.ZERO, radius, Color(1.0, 0.42, 0.10, 0.28 * fade))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(1.0, 0.60, 0.22, 0.95 * fade), 3.0, true)
	draw_arc(Vector2.ZERO, radius * 0.60, 0.0, TAU, 48, Color(1.0, 0.85, 0.50, 0.50 * fade), 2.0, true)
