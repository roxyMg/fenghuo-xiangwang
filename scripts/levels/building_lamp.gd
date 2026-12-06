class_name BuildingLamp
extends Node2D
## A cosmetic lamp: the shared day/night controller owns its clock and light budget.

const TEXTURE_SIZE: int = 256
const LIGHT_COLOR := Color("ffc07a")

static var _radial_texture: GradientTexture2D
static var _emissive_material: CanvasItemMaterial

var point_light: PointLight2D
var lamp_kind: String = "house"
var night_amount: float = 0.0
var light_radius: float:
	get:
		return _radius

var _glow: Sprite2D
var _radius: float = 90.0
var _base_energy: float = 0.65
var _ground_offset := Vector2.ZERO
var _local_light_active: bool = false
var _flicker: float = 1.0
var _phase_offset: float = 0.0


func _ready() -> void:
	_ensure_nodes()
	_apply_appearance()


## The node origin is the visible flame/window; ground_offset locates its light pool.
## Radius and energy are copied per instance; shared texture/material stay immutable.
func configure(kind: String, radius: float = 90.0, energy: float = 0.65,
		ground_offset: Vector2 = Vector2.ZERO) -> void:
	lamp_kind = kind if kind in ["platform", "house", "refuge", "beacon", "window"] else "house"
	_radius = clampf(radius, 12.0, 320.0) if is_finite(radius) else 90.0
	_base_energy = clampf(energy, 0.0, 4.0) if is_finite(energy) else 0.65
	_ground_offset = ground_offset if ground_offset.is_finite() else Vector2.ZERO
	_ensure_nodes()
	point_light.position = _ground_offset
	point_light.texture_scale = _radius * 2.0 / TEXTURE_SIZE
	_glow.scale = Vector2.ONE * minf(_radius * 1.1, 100.0) / TEXTURE_SIZE
	_apply_appearance()


## Caller supplies one shared visual time, so pause/H can freeze every lamp together.
func set_night_amount(amount: float, clock_seconds: float) -> void:
	_ensure_nodes()
	night_amount = clampf(amount, 0.0, 1.0) if is_finite(amount) else 0.0
	var clock := clock_seconds if is_finite(clock_seconds) else 0.0
	_flicker = 1.0 + sin(clock * 1.7 + _phase_offset) * 0.025 \
		+ sin(clock * 2.9 + _phase_offset * 0.73) * 0.012
	_apply_appearance()


## Only selected nearby lamps use a real PointLight2D; every lamp keeps its glow.
func set_local_light_active(active: bool) -> void:
	_local_light_active = active
	_ensure_nodes()
	_update_point_light()


func _ensure_nodes() -> void:
	if is_instance_valid(point_light):
		return
	_phase_offset = float(get_instance_id() % 97) * 0.071
	material = _get_emissive_material()
	_glow = Sprite2D.new()
	_glow.name = "SoftGlow"
	_glow.texture = _get_radial_texture()
	_glow.material = _get_emissive_material()
	_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_glow.scale = Vector2.ONE * minf(_radius * 1.1, 100.0) / TEXTURE_SIZE
	add_child(_glow)
	point_light = PointLight2D.new()
	point_light.name = "LocalLight"
	point_light.enabled = false
	point_light.shadow_enabled = false
	point_light.color = LIGHT_COLOR
	point_light.texture = _get_radial_texture()
	point_light.texture_scale = _radius * 2.0 / TEXTURE_SIZE
	point_light.position = _ground_offset
	# The HUD uses its own CanvasLayer; these lamps belong to the world only.
	point_light.range_layer_min = 0
	point_light.range_layer_max = 0
	add_child(point_light)
	visible = false
	set_process(false)
	set_physics_process(false)


func _apply_appearance() -> void:
	visible = night_amount > 0.001
	_glow.self_modulate = Color(1.0, 0.52, 0.20, night_amount * _flicker * 0.075)
	_update_point_light()
	queue_redraw()


func _update_point_light() -> void:
	point_light.energy = _base_energy * night_amount * _flicker
	point_light.enabled = _local_light_active and night_amount > 0.001 and _base_energy > 0.0


func _draw() -> void:
	if night_amount <= 0.001:
		return
	var amber := Color(1.0, 0.55, 0.16, night_amount * 0.80)
	var core := Color(1.0, 0.79, 0.39, night_amount * 0.90)
	if lamp_kind in ["house", "window"]:
		draw_rect(Rect2(-3.0, -1.8, 6.0, 3.6), amber)
		draw_rect(Rect2(-1.7, -1.2, 3.4, 2.4), core)
	else:
		var radius := 2.2 if lamp_kind == "beacon" else 1.7
		draw_circle(Vector2.ZERO, radius * _flicker, amber)
		draw_circle(Vector2(0, -0.7), radius * 0.55, core)
		if lamp_kind == "beacon":
			draw_line(Vector2(-2.4, 2.0), Vector2(2.4, 2.0), amber, 1.0)


static func _get_radial_texture() -> GradientTexture2D:
	if _radial_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.28, 0.7, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.75),
			Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
		_radial_texture = GradientTexture2D.new()
		_radial_texture.width = TEXTURE_SIZE
		_radial_texture.height = TEXTURE_SIZE
		_radial_texture.fill = GradientTexture2D.FILL_RADIAL
		_radial_texture.fill_from = Vector2(0.5, 0.5)
		_radial_texture.fill_to = Vector2(1.0, 0.5)
		_radial_texture.gradient = gradient
	return _radial_texture


static func _get_emissive_material() -> CanvasItemMaterial:
	if _emissive_material == null:
		_emissive_material = CanvasItemMaterial.new()
		_emissive_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_emissive_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _emissive_material
