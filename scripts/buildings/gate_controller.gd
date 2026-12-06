class_name GateController
extends StaticBody2D
## One existing land-gate opening with independent durability and passability.

signal state_changed
signal health_changed(current: int, maximum: int)
signal destroyed(gate: GateController)

@export_range(1, 10000, 1) var max_health: int = 120
@export var opening_width: float = 64.0
@export var gate_thickness: float = 16.0

var gate_id: String = ""
var display_name: String = "城门"
var health: int:
	get:
		return _health
var is_open: bool:
	get:
		return _is_open
var is_destroyed: bool:
	get:
		return _health <= 0
var is_operational: bool:
	get:
		return not is_destroyed
var is_blocking: bool:
	get:
		return _simulation_enabled and not _is_open and not is_destroyed

var _health: int = 120
var _is_open: bool = true
var _simulation_enabled: bool = true
var _uses_painted_gatehouse: bool = false
var _local_bounds := Rect2(-8, -32, 16, 64)
var _collision: CollisionShape2D


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	z_index = 9
	_health = maxi(1, max_health)
	_collision = CollisionShape2D.new()
	_collision.name = "GateCollision"
	_collision.disabled = true
	var shape := RectangleShape2D.new()
	shape.size = _local_bounds.size
	_collision.shape = shape
	add_child(_collision)
	queue_redraw()


## Copy a static marker, keeping no references to a map replaced during H review.
func configure(marker: Marker2D, map: YongchangGraybox) -> void:
	gate_id = str(marker.name)
	display_name = str(marker.get_meta("label", gate_id))
	global_transform = marker.global_transform
	_uses_painted_gatehouse = map.has_node("ConfirmedMapArt")
	var vertical := gate_id in ["GateEast", "GateWest"]
	var size := Vector2(gate_thickness, opening_width) if vertical \
		else Vector2(opening_width, gate_thickness)
	_local_bounds = Rect2(-size * 0.5, size)
	(_collision.shape as RectangleShape2D).size = size
	queue_redraw()


## Destroyed gates remain passable; no opening request heals or reconstructs them.
func set_open(value: bool) -> bool:
	if is_destroyed:
		return false
	if _is_open == value:
		return true
	_is_open = value
	_sync_collision()
	state_changed.emit()
	queue_redraw()
	return true


func take_damage(amount: int) -> bool:
	if amount <= 0 or is_destroyed:
		return false
	_health = maxi(0, _health - amount)
	if is_destroyed:
		_is_open = true
		_sync_collision()
	health_changed.emit(_health, max_health)
	if is_destroyed:
		destroyed.emit(self)
	state_changed.emit()
	queue_redraw()
	return true


func restore_health() -> bool:
	if is_destroyed or is_queued_for_deletion() or _health >= max_health:
		return false
	_health = max_health
	health_changed.emit(_health, max_health)
	queue_redraw()
	return true


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value
	_sync_collision()


## Earliest segment entry (0..1), or -1. Padding leaves round actors outside wood.
## The optional state bypass is for night alert detection before closing the gate.
func segment_hit_fraction(start: Vector2, end: Vector2, padding: float = 0.0,
		require_closed: bool = true) -> float:
	if not _simulation_enabled or is_destroyed or (require_closed and _is_open):
		return -1.0
	var local_start := to_local(start)
	var local_end := to_local(end)
	var segment := local_end - local_start
	var bounds := _local_bounds.grow(maxf(0.0, padding))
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
		_collision.set_deferred("disabled", not _simulation_enabled or _is_open or is_destroyed)


func _draw() -> void:
	var vertical := _local_bounds.size.y > _local_bounds.size.x
	var colour := Color("9b6543") if not is_destroyed else Color("685c4b")
	var painted_outer_gate := _uses_painted_gatehouse and gate_id == "GateEastOuter"
	# The confirmed gatehouse already includes the sides of an open passage.
	if _uses_painted_gatehouse and _is_open and _health == max_health:
		return
	if painted_outer_gate:
		if not _is_open:
			_draw_outer_gate_leaves()
	elif _is_open:
		if not _uses_painted_gatehouse or is_destroyed:
			var leaf := _local_bounds.size
			if vertical:
				leaf.y = 12.0
			else:
				leaf.x = 12.0
			draw_rect(Rect2(_local_bounds.position, leaf), colour)
			draw_rect(Rect2(_local_bounds.end - leaf, leaf), colour)
	else:
		draw_rect(_local_bounds, colour)
		draw_rect(_local_bounds, Color("e1b76a"), false, 2.0)
		if vertical:
			draw_line(Vector2(0, -opening_width * 0.5),
				Vector2(0, opening_width * 0.5), Color("3f342b"), 2.0)
		else:
			draw_line(Vector2(-opening_width * 0.5, 0),
				Vector2(opening_width * 0.5, 0), Color("3f342b"), 2.0)
	var bar := Vector2(-24, -opening_width * 0.5 - 12) if vertical \
		else Vector2(-24, -gate_thickness * 0.5 - 12)
	if painted_outer_gate:
		bar.y = -66.0
	draw_rect(Rect2(bar, Vector2(48, 4)), Color("403d30"))
	draw_rect(Rect2(bar, Vector2(48.0 * _health / maxi(1, max_health), 4)),
		Color("c8d289") if _is_open else Color("e0b570"))


func _draw_outer_gate_leaves() -> void:
	# Close the visible arch between the painted timber posts.
	var opening_top := PackedVector2Array([
		Vector2(-23, 8), Vector2(-17, 4), Vector2(-11, 2), Vector2(0, 1),
		Vector2(11, 2), Vector2(17, 4), Vector2(23, 8),
	])
	var leaves := opening_top.duplicate()
	leaves.append(Vector2(23, 26))
	leaves.append(Vector2(-23, 26))
	draw_colored_polygon(leaves, Color("71543d"))
	for x: float in [-18.0, -12.0, -6.0, 6.0, 12.0, 18.0]:
		var top := 2.0 + 7.0 * pow(absf(x) / 23.0, 3.0)
		draw_line(Vector2(x, top), Vector2(x, 26), Color("504030"), 1.0)
	draw_polyline(opening_top, Color("443a31"), 1.5, true)
	draw_line(Vector2(-22, 19), Vector2(22, 19), Color("957252"), 1.25)
	draw_line(Vector2(0, 2), Vector2(0, 26), Color("40352a"), 1.5)
