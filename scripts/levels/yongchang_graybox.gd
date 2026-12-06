@tool
class_name YongchangGraybox
extends Node2D
## Static, baked geography. Gameplay systems consume this small map interface.
## Coordinates passed to world_to_cell/cell_to_world are global world positions.

const CELL_SIZE: int = 32
const PIXELS_PER_METRE: float = 4.0
const MAP_BOUNDS := Rect2(-1600, -800, 5504, 4640)
const FORTRESS_BOUNDS := Rect2(0, 0, 1796, 3028)
const COMPACT_ART_BOUNDS := Rect2(-768, -640, 3840, 2688)
const COMPACT_ART_LAYERS := {
	"Terrain": preload("res://assets/art/terrain/yongchang_surface_01/ground_mud_banks.png"),
	"RoadsAndBridges": preload("res://assets/art/terrain/yongchang_surface_01/roads_and_bridges_painted.png"),
	"Fortifications": preload("res://assets/art/buildings/yongchang_fortifications_01/fortifications_roofed_outer.png"),
	"Buildings": preload("res://assets/art/buildings/yongchang_buildings_04/housing_and_refuge_overlay.png"),
}
const SCENERY_ART = preload("res://scripts/levels/scenery_art.gd")

@export var layout_kind: String = "historical"
@export var map_bounds: Rect2 = MAP_BOUNDS
@export var fortress_bounds: Rect2 = FORTRESS_BOUNDS
@export var pixels_per_metre: float = PIXELS_PER_METRE

var _wall_platforms_initialized: bool = false
var _fixed_occupied_initialized: bool = false
var _fixed_occupied: Dictionary = {}
var _mask_sync_pending: bool = false


func _ready() -> void:
	if layout_kind != "compact":
		return
	var ground := get_node_or_null("Ground") as TileMapLayer
	if ground != null:
		ground.changed.connect(_queue_mask_sync)
		_queue_mask_sync()
		if not Engine.is_editor_hint():
			_apply_compact_art(ground)


func _apply_compact_art(ground: TileMapLayer) -> void:
	if map_bounds != COMPACT_ART_BOUNDS:
		return
	for texture: Texture2D in COMPACT_ART_LAYERS.values():
		if texture.get_size() != COMPACT_ART_BOUNDS.size:
			push_warning("Compact art cannot align with the map: " + texture.resource_path)
			return

	var art := Node2D.new()
	art.name = "ConfirmedMapArt"
	art.position = COMPACT_ART_BOUNDS.position
	art.z_index = -4
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(art)
	for layer_name: String in COMPACT_ART_LAYERS:
		var sprite := Sprite2D.new()
		sprite.name = layer_name
		sprite.texture = COMPACT_ART_LAYERS[layer_name]
		sprite.centered = false
		art.add_child(sprite)

	# The baked Ground and geometry still supply terrain, collisions and anchors.
	var ground_tint := ground.self_modulate
	ground_tint.a = 0.0
	ground.self_modulate = ground_tint
	for path: String in ["Fortifications", "Details", "RefugeCore/Ground",
			"RefugeCore/Structures", "RefugeCore/Details"]:
		var graybox := get_node_or_null(path) as Node2D
		if graybox != null:
			graybox.hide()
	for village in $Villages.get_children():
		var structures := village.get_node_or_null("Structures") as Node2D
		if structures != null:
			structures.hide()
		var props := village.get_node_or_null("Props") as Node2D
		if props != null:
			_hide_replaced_ground_props(props)
	var landscape := get_node_or_null("Landscape") as Node2D
	if landscape != null:
		_hide_replaced_ground_props(landscape)
	SCENERY_ART.apply(self)


func _hide_replaced_ground_props(container: Node2D) -> void:
	for prop in container.get_children():
		if prop is Node2D and prop.get_meta("kind", "") in ["salt", "vegetables"]:
			prop.hide()


func world_to_cell(world_position: Vector2) -> Vector2i:
	return Vector2i((to_local(world_position) / CELL_SIZE).floor())


func cell_to_world(cell: Vector2i) -> Vector2:
	return to_global(Vector2(cell) * CELL_SIZE + Vector2.ONE * CELL_SIZE * 0.5)


func is_buildable(cell: Vector2i) -> bool:
	if layout_kind == "compact":
		return terrain_at(cell) in ["plain", "field"] and not is_fixed_occupied(cell)
	var tile: TileData = $TerrainMask.get_cell_tile_data(cell)
	return tile != null and bool(tile.get_custom_data("buildable"))


func terrain_at(cell: Vector2i) -> String:
	if layout_kind == "compact":
		if not map_bounds.has_point(Vector2(cell) * CELL_SIZE + Vector2.ONE * CELL_SIZE * 0.5):
			return "outside"
		var ground := get_node_or_null("Ground") as TileMapLayer
		if ground == null or ground.tile_set == null \
				or ground.tile_set.get_custom_data_layer_by_name("terrain") < 0:
			return "outside"
		var ground_tile := ground.get_cell_tile_data(cell)
		return str(ground_tile.get_custom_data("terrain")) if ground_tile != null else "outside"
	var tile: TileData = $TerrainMask.get_cell_tile_data(cell)
	return str(tile.get_custom_data("terrain")) if tile != null else "outside"


## Static facility footprints are independent of the ground painted beneath them.
## Layout metadata is immutable during a run; cache its flat cell list once.
func is_fixed_occupied(cell: Vector2i) -> bool:
	if not _fixed_occupied_initialized:
		_fixed_occupied_initialized = true
		var cells: PackedInt32Array = get_meta("blocked_cells", PackedInt32Array())
		for index in range(0, cells.size() - 1, 2):
			_fixed_occupied[Vector2i(cells[index], cells[index + 1])] = true
	return _fixed_occupied.has(cell)


func is_walkable(world_position: Vector2) -> bool:
	# Compact ground uses the same whole-cell obstacles as its TileSet physics.
	# Walls, houses, trees and sluices retain their precise collision polygons.
	var point := to_local(world_position)
	if not map_bounds.has_point(point):
		return false
	if layout_kind == "compact" \
			and terrain_at(world_to_cell(world_position)) in ["water", "ridge", "outside"]:
		return false
	for child in $Collisions.get_children():
		if child is CollisionPolygon2D:
			if Geometry2D.is_point_in_polygon(point, child.polygon):
				return false
	return true


func _queue_mask_sync() -> void:
	if _mask_sync_pending:
		return
	_mask_sync_pending = true
	_sync_mask_to_ground.call_deferred()


## TerrainMask is a debug projection. Ground edits never read rules back from it.
## Coalesce paint-stroke changes instead of scanning the map during every query.
func _sync_mask_to_ground() -> void:
	_mask_sync_pending = false
	var ground := get_node_or_null("Ground") as TileMapLayer
	var mask := get_node_or_null("TerrainMask") as TileMapLayer
	var kinds: PackedStringArray = get_meta("terrain_kinds", PackedStringArray())
	if ground == null or mask == null or mask.tile_set == null or kinds.is_empty():
		return
	var present: Dictionary = {}
	for cell: Vector2i in ground.get_used_cells():
		var kind := terrain_at(cell)
		var kind_index := kinds.find(kind)
		if kind_index < 0:
			continue
		present[cell] = true
		var coords := Vector2i(kind_index, 0)
		var alternative: int = 1 if kind in ["plain", "field"] \
			and is_fixed_occupied(cell) else 0
		if mask.get_cell_source_id(cell) != 0 or mask.get_cell_atlas_coords(cell) != coords \
				or mask.get_cell_alternative_tile(cell) != alternative:
			mask.set_cell(cell, 0, coords, alternative)
	for cell: Vector2i in mask.get_used_cells():
		if not present.has(cell):
			mask.erase_cell(cell)


func get_marker(marker_name: String) -> Marker2D:
	return get_node_or_null("Markers/" + marker_name) as Marker2D


func get_route(route_id: String) -> Path2D:
	return get_node_or_null("Routes/" + route_id) as Path2D


func get_refuge_core() -> RefugeCore:
	# Only the compact gameplay map includes the refuge facility.
	return get_node_or_null("RefugeCore") as RefugeCore


func route_is_available(route_id: String, night: int) -> bool:
	var path: Path2D = get_route(route_id)
	return path != null and night in path.get_meta("nights", [])


func set_mask_visible(enabled: bool) -> void:
	# Native set_cell/erase_cell do not emit changed in this engine version.
	# Reproject when G is opened; actual gameplay always reads Ground directly.
	if enabled and layout_kind == "compact":
		_sync_mask_to_ground()
	$TerrainMask.visible = enabled


func get_platforms() -> Array[Marker2D]:
	_ensure_wall_platforms()
	var result: Array[Marker2D] = []
	var folder := get_node_or_null("Platforms")
	if folder != null:
		for child in folder.get_children():
			if child is Marker2D:
				result.append(child)
	return result


## The baked map already has twelve bastions but only four eastern firing markers.
## Derive the remaining emplacements from their existing polygons; do not rebake
## or serialize these runtime markers, and never invent a new wall or bastion.
func _ensure_wall_platforms() -> void:
	if _wall_platforms_initialized or layout_kind != "compact" or Engine.is_editor_hint():
		return
	var folder := get_node_or_null("Platforms")
	var fortifications := get_node_or_null("Fortifications")
	if folder == null or fortifications == null:
		return
	_wall_platforms_initialized = true
	var sides := {
		"North": {"facing": Vector2.UP, "label": "北墙"},
		"South": {"facing": Vector2.DOWN, "label": "南墙"},
		"West": {"facing": Vector2.LEFT, "label": "西墙"},
	}
	for child in fortifications.get_children():
		var bastion := child as Polygon2D
		if bastion == null or not bastion.has_meta("height_m"):
			continue
		var tower_id := str(bastion.name)
		for side: String in sides:
			var prefix := "Bastion_" + side + "_"
			if not tower_id.begins_with(prefix):
				continue
			var number := tower_id.trim_prefix(prefix)
			if not number.is_valid_int():
				continue
			var platform_id := side + number
			if folder.has_node(platform_id) or bastion.polygon.is_empty():
				continue
			var footprint := Rect2(to_local(bastion.to_global(bastion.polygon[0])), Vector2.ZERO)
			for point: Vector2 in bastion.polygon:
				footprint = footprint.expand(to_local(bastion.to_global(point)))
			var marker := Marker2D.new()
			marker.name = platform_id
			marker.position = footprint.get_center()
			marker.set_meta("facing", sides[side]["facing"])
			marker.set_meta("range", 160.0)
			marker.set_meta("half_angle_degrees", 60.0)
			marker.set_meta("footprint", footprint)
			marker.set_meta("label", "%s第%d敌台驻军" % [sides[side]["label"], int(number)])
			marker.set_meta("basis", bastion.get_meta("evidence", "design"))
			marker.set_meta("tower_name", tower_id)
			marker.set_meta("runtime_derived", true)
			marker.set_meta("detail", "既有突出敌台的固定弓弩驻军，360°索敌；传警连接影响射程和攻速。")
			folder.add_child(marker)
			break


func platform_covers(platform_id: String, world_position: Vector2) -> bool:
	# Geometric preview only; combat must separately check targets and occlusion.
	_ensure_wall_platforms()
	var platform := get_node_or_null("Platforms/" + platform_id) as Marker2D
	if platform == null:
		return false
	var delta := to_local(world_position) - platform.position
	var reach: float = platform.get_meta("range", 0.0)
	if delta.length() > reach:
		return false
	if delta.is_zero_approx():
		return true
	var facing: Vector2 = platform.get_meta("facing", Vector2.RIGHT)
	var half_angle: float = platform.get_meta("half_angle_degrees", 60.0)
	return facing.normalized().dot(delta.normalized()) >= cos(deg_to_rad(half_angle)) - 0.00001
