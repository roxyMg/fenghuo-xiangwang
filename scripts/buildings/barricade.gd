class_name Barricade
extends DefenseBuilding
## One-cell wooden obstacle. Both physical allies and copied-route actors stop here.

const HALF_SIZE: float = 14.0

var is_blocking: bool:
	get:
		return is_operational and _simulation_enabled and not is_queued_for_deletion()

var _body: StaticBody2D
var _collision: CollisionShape2D
var _road_art_offset := Vector2.ZERO
var _road_art_angle := 0.0
var _art_width := 0.0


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


## Align only the painted barrier to a straight road's cross-section.
func align_art_to_road(map: YongchangGraybox) -> void:
	if map.terrain_at(grid_cell) != "road":
		return
	var across_x := _road_span(map, Vector2i.RIGHT)
	var across_y := _road_span(map, Vector2i.DOWN)
	var horizontal_width := across_x.x + across_x.y
	var vertical_width := across_y.x + across_y.y
	if horizontal_width == vertical_width:
		return
	var is_east_west_road := horizontal_width > vertical_width
	var cross_section := across_y if is_east_west_road else across_x
	var direction := Vector2.DOWN if is_east_west_road else Vector2.RIGHT
	_road_art_angle = PI * 0.5 if is_east_west_road else 0.0
	_road_art_offset = direction * (cross_section.y - cross_section.x) * YongchangGraybox.CELL_SIZE * 0.5
	_art_width = (1 + cross_section.x + cross_section.y) * YongchangGraybox.CELL_SIZE + 4.0
	queue_redraw()


func _road_span(map: YongchangGraybox, direction: Vector2i) -> Vector2i:
	var span := Vector2i.ZERO
	while map.terrain_at(grid_cell - direction * (span.x + 1)) == "road":
		span.x += 1
	while map.terrain_at(grid_cell + direction * (span.y + 1)) == "road":
		span.y += 1
	return span


func _draw_deployable_art(art: Array) -> void:
	if _art_width <= 0.0:
		super._draw_deployable_art(art)
		return
	var base: Rect2 = art[2]
	var size := base.size * (_art_width / base.size.x)
	draw_set_transform(_road_art_offset, _road_art_angle)
	draw_texture_rect_region(art[0], Rect2(-size * 0.5, size), art[1])
	draw_set_transform(Vector2.ZERO)


func _draw_deployable_status() -> void:
	var origin := Vector2(-15, -21) + _road_art_offset
	if _road_art_angle != 0.0:
		origin.y = _road_art_offset.y - _art_width * 0.5 - 8.0
	draw_rect(Rect2(origin, Vector2(30, 4)), Color("403d30"))
	draw_rect(Rect2(origin, Vector2(30.0 * health / maxi(1, max_health), 4)),
		Color("d9b46e"))
