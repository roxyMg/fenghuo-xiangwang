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
	get: return _health
var is_open: bool:
	get: return _is_open
var is_destroyed: bool:
	get: return _health <= 0
var is_operational: bool:
	get: return not is_destroyed
var is_blocking: bool:
	get: return _simulation_enabled and not _is_open and not is_destroyed

var _health: int = 120
var _is_open: bool = true
var _simulation_enabled: bool = true
var _local_bounds := Rect2(-8, -32, 16, 64)
var _collision: CollisionShape2D
var _floor_sprite: Sprite2D
var _upper_sprite: Sprite2D

## Generated three-layer gate art per gate id; the west gate mirrors the east one.
## The art block is centred on the gate opening, scaled so its 48-unit passage
## matches this gate's opening_width.
const ART := {
	"GateSouth": {"base": "res://assets/art/buildings/gate_south"},
	"GateNorth": {"base": "res://assets/art/buildings/gate_north"},
	"GateEast": {"base": "res://assets/art/buildings/gate_side"},
	"GateWest": {"base": "res://assets/art/buildings/gate_side", "flip": true},
	"GateEastOuter": {"base": "res://assets/art/buildings/wallgate_south"},
}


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
func configure(marker: Marker2D, _map: YongchangGraybox) -> void:
	gate_id = str(marker.name)
	display_name = str(marker.get_meta("label", gate_id))
	global_transform = marker.global_transform
	var vertical := gate_id in ["GateEast", "GateWest"]
	var size := Vector2(gate_thickness, opening_width) if vertical \
		else Vector2(opening_width, gate_thickness)
	_local_bounds = Rect2(-size * 0.5, size)
	(_collision.shape as RectangleShape2D).size = size
	_build_art()
	queue_redraw()


func _build_art() -> void:
	if not ART.has(gate_id) or _floor_sprite != null:
		return
	var spec: Dictionary = ART[gate_id]
	var upper_texture: Texture2D = load(spec["base"] + "_upper.png")
	var canvas := upper_texture.get_size()
	# The art's passage is 48 logical units wide; scale it to this gate's opening.
	var k := opening_width / 48.0 * 0.25
	_floor_sprite = Sprite2D.new()
	_floor_sprite.name = "ArtFloor"
	_floor_sprite.centered = false
	_floor_sprite.offset = -canvas * 0.5
	_floor_sprite.scale = Vector2.ONE * k
	# Below actors: the gate node sits at z 9, so the floor lands at z -1.
	_floor_sprite.z_index = -10
	_floor_sprite.flip_h = spec.get("flip", false)
	add_child(_floor_sprite)
	_upper_sprite = Sprite2D.new()
	_upper_sprite.name = "ArtUpper"
	_upper_sprite.texture = upper_texture
	_upper_sprite.centered = false
	_upper_sprite.offset = -canvas * 0.5
	_upper_sprite.scale = Vector2.ONE * k
	# Above actors, so anyone in the passage is seen under the gatehouse.
	_upper_sprite.z_index = 10
	_upper_sprite.flip_h = spec.get("flip", false)
	add_child(_upper_sprite)
	_update_art()


func _update_art() -> void:
	if _floor_sprite == null:
		return
	var spec: Dictionary = ART[gate_id]
	var state := "open" if _is_open or is_destroyed else "closed"
	_floor_sprite.texture = load(spec["base"] + "_floor_%s.png" % state)
	var shade := Color("8a8272") if is_destroyed else Color.WHITE
	_floor_sprite.modulate = shade
	_upper_sprite.modulate = shade


## Destroyed gates remain passable; no opening request heals or reconstructs them.
func set_open(value: bool) -> bool:
	if is_destroyed:
		return false
	if _is_open == value:
		return true
	_is_open = value
	_sync_collision()
	_update_art()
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
		_update_art()
	health_changed.emit(_health, max_health)
	if is_destroyed:
		destroyed.emit(self)
	state_changed.emit()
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
	# Door leaves come from the generated art layers; only the durability bar is drawn here.
	var vertical := _local_bounds.size.y > _local_bounds.size.x
	var bar := Vector2(-24, -opening_width * 0.5 - 12) if vertical \
		else Vector2(-24, -gate_thickness * 0.5 - 12)
	draw_rect(Rect2(bar, Vector2(48, 4)), Color("403d30"))
	draw_rect(Rect2(bar, Vector2(48.0 * _health / maxi(1, max_health), 4)),
		Color("c8d289") if _is_open else Color("e0b570"))
