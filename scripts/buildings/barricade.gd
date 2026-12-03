class_name Barricade
extends DefenseBuilding
## One-cell wooden obstacle. Both physical allies and copied-route actors stop here.

const HALF_SIZE: float = 14.0

var is_blocking: bool:
	get: return is_operational and _simulation_enabled and not is_queued_for_deletion()

var _body: StaticBody2D
var _collision: CollisionShape2D


func _init() -> void:
	tower_kind = "barricade"


func _ready() -> void:
	super._ready()
	is_connected = false
	_body = StaticBody2D.new()
	_body.name = "WoodenObstacle"
	_body.collision_layer = 1
	_body.collision_mask = 0
	_collision = CollisionShape2D.new()
	_collision.name = "ObstacleCollision"
	var shape := RectangleShape2D.new()
	shape.size = get_obstacle_bounds().size
	_collision.shape = shape
	_body.add_child(_collision)
	add_child(_body)
	_sync_collision()


func set_simulation_enabled(value: bool) -> void:
	super.set_simulation_enabled(value)
	_sync_collision()


func take_damage(amount: int) -> bool:
	var accepted := super.take_damage(amount)
	if not is_operational:
		_sync_collision()
	return accepted


## Local physical bounds; larger passively blocking buildings share this sweep.
func get_obstacle_bounds() -> Rect2:
	return Rect2(-Vector2.ONE * HALF_SIZE, Vector2.ONE * HALF_SIZE * 2.0)


## Earliest world-segment intersection, padded for the moving actor's radius.
## Returns -1 when passable or missed; never mutates health or route state.
func segment_hit_fraction(start: Vector2, end: Vector2, padding: float = 0.0) -> float:
	if not is_blocking:
		return -1.0
	var local_start := to_local(start)
	var segment := to_local(end) - local_start
	var bounds := get_obstacle_bounds().grow(maxf(0.0, padding))
	var lower := 0.0
	var upper := 1.0
	for axis in range(2):
		if is_zero_approx(segment[axis]):
			if local_start[axis] < bounds.position[axis] \
					or local_start[axis] > bounds.end[axis]:
				return -1.0
			continue
		var first: float = (bounds.position[axis] - local_start[axis]) / segment[axis]
		var second: float = (bounds.end[axis] - local_start[axis]) / segment[axis]
		lower = maxf(lower, minf(first, second))
		upper = minf(upper, maxf(first, second))
		if lower > upper:
			return -1.0
	return lower


func _sync_collision() -> void:
	if is_instance_valid(_collision):
		_collision.set_deferred("disabled", not is_blocking)


func _draw() -> void:
	draw_rect(Rect2(-16, -12, 32, 28), Color(0.04, 0.03, 0.02, 0.35))
	var wood := Color("bc9261")
	var edge := Color("463a2c")
	for x in [-9.0, 9.0]:
		draw_line(Vector2(x - 6, -13), Vector2(x + 6, 13), edge, 6.0)
		draw_line(Vector2(x - 6, -13), Vector2(x + 6, 13), wood, 3.0)
		draw_line(Vector2(x + 6, -13), Vector2(x - 6, 13), edge, 6.0)
		draw_line(Vector2(x + 6, -13), Vector2(x - 6, 13), wood, 3.0)
	draw_line(Vector2(-15, 0), Vector2(15, 0), Color("785435"), 4.0)
	draw_rect(Rect2(-15, -21, 30, 4), Color("403d30"))
	draw_rect(Rect2(-15, -21, 30.0 * health / maxi(1, max_health), 4),
		Color("d9b46e"))
