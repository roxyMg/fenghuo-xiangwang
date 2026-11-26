@tool
class_name YongchangGraybox
extends Node2D
## Static, baked geography. Gameplay systems consume this small map interface.
## Coordinates passed to world_to_cell/cell_to_world are global world positions.

const CELL_SIZE: int = 32
const PIXELS_PER_METRE: float = 4.0
const MAP_BOUNDS := Rect2(-1600, -800, 5504, 4640)
const FORTRESS_BOUNDS := Rect2(0, 0, 1796, 3028)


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
	if not MAP_BOUNDS.has_point(point):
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


func route_is_available(route_id: String, night: int) -> bool:
	var path: Path2D = get_route(route_id)
	return path != null and night in path.get_meta("nights", [])


func set_mask_visible(enabled: bool) -> void:
	$TerrainMask.visible = enabled
