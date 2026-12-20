extends Camera2D
## 平滑跟随目标的 2D 摄像机。
## 平滑本身交给 Camera2D 自带的 position_smoothing（在场景里已开启），
## 脚本只负责每帧把摄像机放到目标位置 —— 逻辑最少，最不容易出问题。
## P20 双人模式：跟两人中点，自动缩放保证两人都在画面内。

## 要跟随的节点路径；留空时自动查找场景里第一个 "player" 组节点。
@export var target_path: NodePath = ^"../World/Player"

## P20 缩放下限（最远拉远）。
const ZOOM_MIN: float = 0.5
## P20 缩放上限（最近拉近）。
const ZOOM_MAX: float = 1.0
## P20 视口边距（缩放计算时多留一点空间）。
const ZOOM_MARGIN: float = 80.0

var _target: Node2D
var _target2: Node2D = null
var _coop: bool = false


func _ready() -> void:
	_target = _resolve_target()
	_coop = Game.is_coop()
	if _coop:
		_target2 = _find_player2()
		# 开场直接贴住两人中点。
		if _target != null and _target2 != null:
			global_position = (_target.global_position + _target2.global_position) / 2.0
			reset_smoothing()
		else:
			if _target != null:
				global_position = _target.global_position
				reset_smoothing()
		return

	if _target != null:
		# 开场直接贴住目标，避免镜头从 (0,0) 慢慢飞过来。
		global_position = _target.global_position
		reset_smoothing()


func _process(_delta: float) -> void:
	if _coop:
		_track_coop()
		return

	if not is_instance_valid(_target):
		_target = _resolve_target()
		if _target == null:
			return
		# 目标刚找到 / 被替换：直接对齐并清掉平滑残留。
		global_position = _target.global_position
		reset_smoothing()
		return

	global_position = _target.global_position


## P20 双人模式：跟中点 + 自动缩放。
func _track_coop() -> void:
	if not is_instance_valid(_target):
		_target = _resolve_target()
	if _target2 == null or not is_instance_valid(_target2):
		_target2 = _find_player2()

	if _target == null or _target2 == null:
		# 退化为单人跟踪
		if _target != null:
			global_position = _target.global_position
		return

	# 中点
	global_position = (_target.global_position + _target2.global_position) / 2.0

	# 自动缩放：分轴计算，保证两玩家始终在画面内（留边距）。
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var dx: float = absf(_target.global_position.x - _target2.global_position.x)
	var dy: float = absf(_target.global_position.y - _target2.global_position.y)
	var needed_w: float = dx + ZOOM_MARGIN * 2.0
	var needed_h: float = dy + ZOOM_MARGIN * 2.0

	var zoom_x: float = viewport_size.x / maxf(needed_w, 1.0)
	var zoom_y: float = viewport_size.y / maxf(needed_h, 1.0)
	var z: float = clampf(minf(zoom_x, zoom_y), ZOOM_MIN, ZOOM_MAX)
	zoom = Vector2(z, z)


## P20：在 player 组中找不是 1P 的那个。
func _find_player2() -> Node2D:
	var players: Array = get_tree().get_nodes_in_group(&"player")
	for p in players:
		if is_instance_valid(p) and p != _target:
			return p as Node2D
	return null


func _resolve_target() -> Node2D:
	if not target_path.is_empty():
		var node: Node = get_node_or_null(target_path)
		if node is Node2D:
			return node as Node2D

	# 没配置路径时兜底：找场景里的玩家。
	return get_tree().get_first_node_in_group(&"player") as Node2D
