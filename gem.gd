extends Node2D
## 经验宝石「青珀」：青色小菱形，代表 1 点经验；
## 精英魇将掉落的大宝石放大并改成金色，一颗代表 5 点经验。
## 由 gem_pool 从对象池里取出复用，因此所有状态都要在 spawn() 里重置干净。
##
## 行为：
##   静止   —— 玩家距离 > ATTRACT_RADIUS 时躺在地上不动。
##   吸附   —— 玩家进入 ATTRACT_RADIUS 后开始飞向玩家，速度随时间递增。
##   拾取   —— 飞到玩家身上（<= PICKUP_DISTANCE）时发出 collected，交给宝石池回收。

## 被玩家拾取时发出，交给对象池回收 + 记经验。
signal collected(gem)

## 一颗小宝石代表的经验值。
const EXP_VALUE: int = 1
## 大宝石代表的经验值（精英魇将掉落）。
const BIG_EXP_VALUE: int = 5
## 大宝石外观放大倍率（仍然是菱形，只是更大）。
const BIG_SCALE: float = 1.85
## 小 / 大宝石颜色。
const NORMAL_GLOW_COLOR: Color = Color(0.28, 0.9, 0.95, 0.22)
const NORMAL_SHAPE_COLOR: Color = Color(0.45, 0.98, 0.98, 1.0)
const BIG_GLOW_COLOR: Color = Color(1.0, 0.78, 0.24, 0.34)
const BIG_SHAPE_COLOR: Color = Color(1.0, 0.90, 0.42, 1.0)
## 拾取判定距离（像素）：飞进玩家身体就算吃到。
const PICKUP_DISTANCE: float = 16.0
## 吸附半径（像素）：玩家进入这个范围，宝石才开始飞向玩家。
const ATTRACT_RADIUS: float = 60.0
## 刚开始吸附时的初速度（px/s）。
const ATTRACT_START_SPEED: float = 260.0
## 吸附过程中的加速度（px/s²）—— 越飞越快。
const ATTRACT_ACCEL: float = 1500.0
## 吸附速度上限（px/s），防止高速掠过玩家时判定失效。
const ATTRACT_MAX_SPEED: float = 1200.0

## 是否处于激活状态（池里未使用的宝石为 false）。
var is_active: bool = false
## 这颗宝石代表的经验值（普通 1 / 大宝石 5）。
var exp_value: int = EXP_VALUE

var _target: Node2D = null
## 是否已经开始吸附（一旦开始就一直飞，不会因为超出半径而停）。
var _attracting: bool = false
## 当前吸附速度（px/s）。
var _speed: float = ATTRACT_START_SPEED

@onready var _glow: Polygon2D = $Glow
@onready var _shape: Polygon2D = $Shape


func _ready() -> void:
	# 加入 "gem" 组：方便调试 / 自检统计场上宝石（宝石本身不查询任何东西）。
	add_to_group(&"gem")
	# 池里的宝石默认休眠：不处理、不显示。
	set_process(false)
	visible = false


## 从池里取出并激活到指定位置。value > 1 时显示为金色大宝石。
func spawn(gem_position: Vector2, target: Node2D, value: int = EXP_VALUE) -> void:
	global_position = gem_position
	_target = target
	_attracting = false
	_speed = ATTRACT_START_SPEED
	exp_value = maxi(value, EXP_VALUE)
	is_active = true
	visible = true
	_apply_value_visuals()
	set_process(true)


## 回收到池里（不 queue_free）。
func despawn() -> void:
	is_active = false
	exp_value = EXP_VALUE
	_target = null
	_attracting = false
	_speed = ATTRACT_START_SPEED
	scale = Vector2.ONE
	_apply_value_visuals()
	visible = false
	set_process(false)


## 小宝石保持青色；大宝石放大并改成金色，让精英掉落一眼可辨。
func _apply_value_visuals() -> void:
	var is_big := exp_value > EXP_VALUE
	scale = Vector2.ONE * (BIG_SCALE if is_big else 1.0)
	if is_instance_valid(_glow):
		_glow.color = BIG_GLOW_COLOR if is_big else NORMAL_GLOW_COLOR
	if is_instance_valid(_shape):
		_shape.color = BIG_SHAPE_COLOR if is_big else NORMAL_SHAPE_COLOR


## 这颗宝石代表的经验值（宝石池拾取时读取）。
func get_exp_value() -> int:
	return exp_value


## 是否是大宝石（自检 / 调试用）。
func is_big_gem() -> bool:
	return exp_value > EXP_VALUE


func _process(delta: float) -> void:
	if not is_active:
		return

	var target := _resolve_target()
	if target == null:
		return

	var to_target := target.global_position - global_position
	var dist := to_target.length()

	# 还没进吸附半径：静静躺在地上（位置完全不动）
	# 吸附半径 = 基础值 × 玩家属性卡倍率，卡牌效果对所有已掉落宝石即时生效。
	if not _attracting:
		if dist > _attract_radius_for(target):
			return
		_attracting = true
		_speed = ATTRACT_START_SPEED
		# 本帧先只切状态，位置下一帧再动，避免「刚进半径就瞬移」
		return

	if dist <= PICKUP_DISTANCE:
		_collect()
		return

	_speed = minf(_speed + ATTRACT_ACCEL * delta, ATTRACT_MAX_SPEED)

	# 本帧位移已经越过玩家 → 直接判定拾取，避免飞过头
	var step := _speed * delta
	if step >= dist:
		_collect()
		return

	global_position += to_target / dist * step

	if global_position.distance_squared_to(target.global_position) <= PICKUP_DISTANCE * PICKUP_DISTANCE:
		_collect()


## 当前玩家的吸附半径（基础 60px × 属性卡倍率）。
## 目标不是玩家 / 没有该接口时退回基础值，保证宝石逻辑独立可测。
func _attract_radius_for(target: Node2D) -> float:
	var mult := 1.0
	if target != null and target.has_method(&"get_pickup_radius_multiplier"):
		mult = float(target.call(&"get_pickup_radius_multiplier"))
	return ATTRACT_RADIUS * maxf(mult, 0.0)


## 拾取：交给宝石池（池子负责 despawn + 记经验）。
func _collect() -> void:
	if not is_active:
		return
	SoundManager.play("gem_pickup")
	collected.emit(self)


func _resolve_target() -> Node2D:
	if is_instance_valid(_target):
		return _target

	# P20 双人模式：飞向最近的玩家。
	if Game.is_coop():
		_target = _find_nearest_player()
		return _target

	_target = get_tree().get_first_node_in_group(&"player") as Node2D
	return _target


## P20：找最近的存活玩家（宝石磁吸目标）。
func _find_nearest_player() -> Node2D:
	var players := get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_dist := INF
	for p in players:
		if not is_instance_valid(p):
			continue
		if bool(p.get("is_down")) or bool(p.get("is_dead")):
			continue
		var d2 := global_position.distance_squared_to(p.global_position)
		if d2 < best_dist:
			best_dist = d2
			best = p as Node2D
	return best
