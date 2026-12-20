extends Node2D
## P18 奇遇方向箭头：挂在 HUD（CanvasLayer）下，屏幕边缘指向当前奇遇标记。
## 没有标记时隐藏；颜色取标记类型色。

const Encounters = preload("res://data/encounters.gd")

## 箭头距屏幕边缘的留白（px）。
const EDGE_MARGIN: float = 54.0


func _ready() -> void:
	visible = false
	z_index = 100


func _process(_delta: float) -> void:
	var marker = get_tree().get_first_node_in_group(&"encounter_marker")
	if marker == null or not is_instance_valid(marker):
		visible = false
		return

	var player = get_tree().get_first_node_in_group(&"player")
	if player == null or not is_instance_valid(player):
		visible = false
		return

	var direction: Vector2 = (marker as Node2D).global_position - (player as Node2D).global_position
	if direction.length_squared() < 1.0:
		direction = Vector2.RIGHT
	direction = direction.normalized()

	var viewport_size := get_viewport_rect().size
	var center := viewport_size * 0.5
	var half := center - Vector2(EDGE_MARGIN, EDGE_MARGIN)
	var tx := half.x / absf(direction.x) if absf(direction.x) > 0.0001 else INF
	var ty := half.y / absf(direction.y) if absf(direction.y) > 0.0001 else INF
	position = center + direction * minf(tx, ty)
	rotation = direction.angle()
	modulate = Encounters.COLORS.get(marker.encounter_type, Color.WHITE)
	visible = true
	queue_redraw()


func _draw() -> void:
	# 箭头指向 +X（rotation 负责转向）。
	var tri := PackedVector2Array([
		Vector2(20.0, 0.0),
		Vector2(-11.0, -10.0),
		Vector2(-11.0, 10.0),
	])
	draw_colored_polygon(tri, Color(1.0, 1.0, 1.0, 0.95))
	draw_polyline(
		PackedVector2Array([Vector2(20.0, 0.0), Vector2(-11.0, -10.0), Vector2(-11.0, 10.0), Vector2(20.0, 0.0)]),
		Color(0.0, 0.0, 0.0, 0.55),
		1.5,
		true
	)
