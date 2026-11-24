extends CharacterBody2D
## Placeholder movement. Combat and interaction will be added in milestone M2.

@export var speed: float = 180.0
@export var movement_bounds: Rect2 = Rect2(64, 176, 800, 448)


func _physics_process(_delta: float) -> void:
	velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * speed
	move_and_slide()
	position = position.clamp(movement_bounds.position, movement_bounds.end)


func _draw() -> void:
	draw_circle(Vector2(0, 5), 14.0, Color(0, 0, 0, 0.3))
	draw_circle(Vector2.ZERO, 11.0, Color("ecd59a"))
	draw_circle(Vector2.ZERO, 11.0, Color("faf0ca"), false, 2.0)
	draw_line(Vector2(0, -11), Vector2(0, -18), Color("faf0ca"), 3.0)
