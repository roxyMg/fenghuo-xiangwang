class_name FoundationGround
extends Node2D
## A development grid, not the final historical map or a buildability mask.

const AREA := Rect2(48, 160, 832, 480)
const CELL_SIZE := 32
var night: bool = false


func set_night(enabled: bool) -> void:
	night = enabled
	queue_redraw()


func _draw() -> void:
	var ground_color := Color("172e36") if night else Color("2d4039")
	draw_rect(AREA, ground_color)
	for column in range(27):
		var x: float = AREA.position.x + column * CELL_SIZE
		draw_line(Vector2(x, AREA.position.y), Vector2(x, AREA.end.y), Color(0.8, 0.9, 0.8, 0.08))
	for row in range(16):
		var y: float = AREA.position.y + row * CELL_SIZE
		draw_line(Vector2(AREA.position.x, y), Vector2(AREA.end.x, y), Color(0.8, 0.9, 0.8, 0.08))
	draw_rect(AREA, Color("7b8c7c"), false, 2.0)
