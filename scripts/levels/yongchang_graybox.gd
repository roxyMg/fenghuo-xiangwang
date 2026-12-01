@tool
class_name YongchangGraybox
extends Node2D
## Static, baked geography. Gameplay systems consume this small map interface.
## Coordinates passed to world_to_cell/cell_to_world are global world positions.

const CELL_SIZE: int = 32
const PIXELS_PER_METRE: float = 4.0
const MAP_BOUNDS := Rect2(-1600, -800, 5504, 4640)
const FORTRESS_BOUNDS := Rect2(0, 0, 1796, 3028)

@export var layout_kind: String = "historical"
@export var map_bounds: Rect2 = MAP_BOUNDS
@export var fortress_bounds: Rect2 = FORTRESS_BOUNDS
@export var pixels_per_metre: float = PIXELS_PER_METRE

var _wall_platforms_initialized: bool = false


func world_to_cell(world_position: Vector2) -> Vector2i:
	return Vector2i((to_local(world_position) / CELL_SIZE).floor())


func cell_to_world(cell: Vector2i) -> Vector2:
	return to_global(Vector2(cell) * CELL_SIZE + Vector2.ONE * CELL_SIZE * 0.5)


func is_buildable(cell: Vector2i) -> bool:
	var tile: TileData = $TerrainMask.get_cell_tile_data(cell)
	return tile != null and bool(tile.get_custom_data("buildable"))


func terrain_at(cell: Vector2i) -> String:
	var tile: TileData = $TerrainMask.get_cell_tile_data(cell)
	return str(tile.get_custom_data("terrain")) if tile != null else "outside"


func is_walkable(world_position: Vector2) -> bool:
	# Precise polygons are authoritative for passage; a 32-unit mask is too coarse
	# for a 4m wall or a bridge. The same polygons provide physics collisions.
	var point := to_local(world_position)
	if not map_bounds.has_point(point):
		return false
	for child in $Collisions.get_children():
		if child is CollisionPolygon2D:
			if Geometry2D.is_point_in_polygon(point, child.polygon):
				return false
	return true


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
