extends SceneTree
## Geometry checks for the gameplay layout, including useful lateral firing arcs.

const MAP_PATH := "res://scenes/levels/yongchang_compact_graybox.tscn"
const LAYOUT_PATH := "res://data/maps/yongchang_compact_layout.json"
const ACTOR_CLEARANCE := 7.2
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load(MAP_PATH) as PackedScene
	_check(scene != null, "the compact map is baked and loadable")
	if scene == null:
		_finish()
		return
	var level := scene.instantiate() as YongchangGraybox
	root.add_child(level)
	await process_frame
	var file := FileAccess.open(LAYOUT_PATH, FileAccess.READ)
	var layout: Dictionary = JSON.parse_string(file.get_as_text())
	_check(level.layout_kind == "compact" and level.pixels_per_metre == 0,
		"gameplay compression is not presented as a fixed historical metre scale")
	_check(level.fortress_bounds.size.is_equal_approx(Vector2(768, 1280)),
		"the fortress uses the agreed 24 by 40 gameplay grid")
	_check(level.map_bounds.has_point(level.get_marker("PlayerSpawn").position),
		"the spawn is inside the compact map bounds")
	_check(not level.is_buildable(Vector2i(-999, -999)), "off-map building is refused")
	_check(not level.is_walkable(level.to_global(level.map_bounds.end + Vector2.ONE)),
		"the compact map's own bounds reject off-map movement")
	_check_grid(level)
	_check_static_geometry(level, layout)
	_check_road_merging(layout)
	_check_baked_road_surface(level, layout)
	_check_villages(level, layout)
	_check_refuge(level, layout)
	_check_routes(level)
	_check_platforms(level)
	_check_graph(level)
	level.free()
	_finish()


func _check_road_merging(layout: Dictionary) -> void:
	var segments: Array[PackedVector2Array] = []
	for road in layout["roads"]:
		var points: Array = road["points"]
		for index in range(points.size() - 1):
			segments.append(PackedVector2Array([
				Vector2(points[index][0], points[index][1]),
				Vector2(points[index + 1][0], points[index + 1][1])]))
	var no_shared_segments := true
	for first in range(segments.size()):
		var a := segments[first][0]
		var b := segments[first][1]
		var direction := (b - a).normalized()
		for second in range(first + 1, segments.size()):
			var c := segments[second][0]
			var d := segments[second][1]
			if absf(direction.cross(d - c)) > 0.001 \
					or absf(direction.cross(c - a)) > 0.001:
				continue
			var low := minf(direction.dot(c - a), direction.dot(d - a))
			var high := maxf(direction.dot(c - a), direction.dot(d - a))
			if minf(a.distance_to(b), high) - maxf(0.0, low) > 0.001:
				no_shared_segments = false
	_check(no_shared_segments, "road geometry has no positive-length shared centreline segments")


func _check_baked_road_surface(level: YongchangGraybox, layout: Dictionary) -> void:
	var footprints: Array[Rect2] = []
	var x_cuts: Dictionary = {}
	var y_cuts: Dictionary = {}
	for road: Dictionary in layout["roads"]:
		var raw: Array = road["points"]
		var half: float = float(road["width"]) * 0.5
		for index in range(raw.size() - 1):
			var first := Vector2(raw[index][0], raw[index][1])
			var second := Vector2(raw[index + 1][0], raw[index + 1][1])
			var start := first.min(second) - Vector2.ONE * half
			var rect := Rect2(start, (second - first).abs() + Vector2.ONE * half * 2.0)
			footprints.append(rect)
			x_cuts[rect.position.x] = true
			x_cuts[rect.end.x] = true
			y_cuts[rect.position.y] = true
			y_cuts[rect.end.y] = true
	var polygons: Array[PackedVector2Array] = []
	var polygon_bounds: Array[Rect2] = []
	var outlines: Array[Line2D] = []
	for child in level.get_node("Roads").get_children():
		if child is Polygon2D and bool(child.get_meta("road_surface", false)):
			var polygon := PackedVector2Array()
			for point: Vector2 in child.polygon:
				polygon.append(level.to_local(child.to_global(point)))
			polygons.append(polygon)
			polygon_bounds.append(_road_polygon_bounds(polygon))
		elif child is Line2D and bool(child.get_meta("road_outline", false)):
			outlines.append(child)
	_check(not polygons.is_empty() and not outlines.is_empty(),
		"roads bake as a unified surface with explicit exterior outlines")
	var actual_area := 0.0
	var no_overlap := true
	for first in range(polygons.size()):
		actual_area += _road_polygon_area(polygons[first])
		for second in range(first):
			if not polygon_bounds[first].intersects(polygon_bounds[second]):
				continue
			for intersection: PackedVector2Array in Geometry2D.intersect_polygons(polygons[first], polygons[second]):
				if _road_polygon_area(intersection) > 0.01:
					no_overlap = false
	_check(no_overlap, "baked road surfaces have no positive-area overlap at crossings or bends")
	var sorted_x: Array = x_cuts.keys()
	var sorted_y: Array = y_cuts.keys()
	sorted_x.sort()
	sorted_y.sort()
	var expected_area := _road_union_area(footprints, sorted_y)
	_check(absf(actual_area - expected_area) <= 0.1,
		"unified road area matches the authored footprint union without losing widths or filling fields: %.1f / %.1f"
		% [actual_area, expected_area])
	var only_authored_ground := true
	for index in range(polygons.size()):
		var bounds := polygon_bounds[index]
		for xi in range(sorted_x.size() - 1):
			var x: float = (float(sorted_x[xi]) + float(sorted_x[xi + 1])) * 0.5
			if x < bounds.position.x or x > bounds.end.x:
				continue
			for yi in range(sorted_y.size() - 1):
				var y: float = (float(sorted_y[yi]) + float(sorted_y[yi + 1])) * 0.5
				if y < bounds.position.y or y > bounds.end.y:
					continue
				var point := Vector2(x, y)
				if Geometry2D.is_point_in_polygon(point, polygons[index]) \
						and not _point_in_road_rects(point, footprints):
					only_authored_ground = false
	_check(only_authored_ground,
		"surface pieces cover only authored roads and preserve irregular interior holes")
	var retained_field_holes := true
	for point in [Vector2(640, 208), Vector2(2048, 672)]:
		retained_field_holes = retained_field_holes and not _point_in_road_rects(point, footprints)
		for polygon in polygons:
			retained_field_holes = retained_field_holes \
				and not Geometry2D.is_point_in_polygon(point, polygon)
	_check(retained_field_holes,
		"both an inner-fort field and a new eastern field remain holes inside surrounding roads")
	var no_internal_outline := true
	for outline in outlines:
		for index in range(outline.points.size() - 1):
			var first := level.to_local(outline.to_global(outline.points[index]))
			var second := level.to_local(outline.to_global(outline.points[index + 1]))
			var normal := first.direction_to(second).orthogonal() * 0.25
			var middle := (first + second) * 0.5
			if _point_in_road_rects(middle + normal, footprints) \
					== _point_in_road_rects(middle - normal, footprints):
				no_internal_outline = false
	_check(no_internal_outline, "road outlines separate road from non-road instead of drawing seams inside intersections")


func _road_polygon_area(points: PackedVector2Array) -> float:
	var twice := 0.0
	for index in range(points.size()):
		twice += points[index].cross(points[(index + 1) % points.size()])
	return absf(twice) * 0.5


func _road_polygon_bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var result := Rect2(points[0], Vector2.ZERO)
	for point in points:
		result = result.expand(point)
	return result


func _point_in_road_rects(point: Vector2, rects: Array[Rect2]) -> bool:
	for rect in rects:
		if rect.has_point(point):
			return true
	return false


## Integrate horizontal interval lengths over authored y strips; independent of
## the baked polygon decomposition and its surface-area metadata.
func _road_union_area(rects: Array[Rect2], y_cuts: Array) -> float:
	var area := 0.0
	for index in range(y_cuts.size() - 1):
		var top: float = y_cuts[index]
		var bottom: float = y_cuts[index + 1]
		var middle := (top + bottom) * 0.5
		var intervals: Array[Vector2] = []
		for rect in rects:
			if middle >= rect.position.y and middle < rect.end.y:
				intervals.append(Vector2(rect.position.x, rect.end.x))
		intervals.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var previous_end := -INF
		var width := 0.0
		for interval in intervals:
			width += maxf(0.0, interval.y - maxf(previous_end, interval.x))
			previous_end = maxf(previous_end, interval.y)
		area += width * (bottom - top)
	return area


func _check_grid(level: YongchangGraybox) -> void:
	level.position = Vector2(71, -43)
	level.scale = Vector2(1.25, 1.25)
	var round_trips: bool = true
	for cell in [Vector2i(-8, -8), Vector2i.ZERO, Vector2i(16, 30), Vector2i(40, 48)]:
		if level.world_to_cell(level.cell_to_world(cell)) != cell:
			round_trips = false
	_check(round_trips, "grid conversion survives translated and scaled map instances")
	level.position = Vector2.ZERO
	level.scale = Vector2.ONE
	var buildable_count: int = 0
	var excluded_types: bool = true
	for cell in level.get_node("TerrainMask").get_used_cells():
		if level.is_buildable(cell):
			buildable_count += 1
			if level.terrain_at(cell) not in ["plain", "field"]:
				excluded_types = false
	_check(buildable_count > 0 and excluded_types,
		"buildable land exists without admitting roads, water, walls or platforms")


func _check_static_geometry(level: YongchangGraybox, layout: Dictionary) -> void:
	var all_segments_block: bool = true
	var segments_are_short: bool = true
	for raw in layout["walls"]:
		var entry: Dictionary = raw
		var rect := _rect(entry["rect"])
		if not str(entry["name"]).begins_with("Barbican"):
			segments_are_short = segments_are_short and maxf(rect.size.x, rect.size.y) <= 128
		if level.is_walkable(level.to_global(rect.get_center())):
			all_segments_block = false
	_check(segments_are_short, "ordinary wall modules are no longer than four grid cells")
	_check(all_segments_block, "segmentation does not turn wall modules into walkable gaps")
	var actual_towers: int = 0
	for node in level.get_node("Fortifications").get_children():
		if node is Polygon2D and node.has_meta("evidence"):
			if str(node.name).begins_with("Bastion_"):
				actual_towers += 1
	_check(actual_towers == 12, "the baked scene retains twelve physical bastion shapes")
	for gate in ["GateEast", "GateNorth", "GateSouth", "GateWest", "WicketNorth", "WicketSouth"]:
		_check(level.is_walkable(level.get_marker(gate).global_position),
			"land gate aperture remains passable: " + gate)
	for gate in ["WaterNorthUpper", "WaterNorthLower", "WaterSouthUpper", "WaterSouthLower"]:
		_check(not level.is_walkable(level.get_marker(gate).global_position),
			"sluice keeps land units out: " + gate)
	var bad_bridges: Array[String] = []
	for raw in layout["bridges"]:
		var entry: Dictionary = raw
		if not level.is_walkable(level.to_global(_rect(entry["rect"]).get_center())):
			bad_bridges.append(entry["name"])
	_check(bad_bridges.is_empty(), "bridge surfaces match physical crossings: " + str(bad_bridges))
	var water_blocks: bool = false
	var ridge_blocks: bool = false
	for raw in layout["surfaces"]:
		var entry: Dictionary = raw
		if entry["kind"] not in ["water", "ridge"]:
			continue
		for point in entry["points"]:
			var sample := Vector2(point[0], point[1])
			if not level.is_walkable(level.to_global(sample)):
				if entry["kind"] == "water": water_blocks = true
				if entry["kind"] == "ridge": ridge_blocks = true
	_check(water_blocks and ridge_blocks, "water and the western ridge still obstruct passage")


func _check_villages(level: YongchangGraybox, layout: Dictionary) -> void:
	var villages: Array = layout.get("villages", [])
	var village_root := level.get_node_or_null("Villages")
	_check(villages.size() == 4 and village_root != null,
		"four exterior villages are baked into the gameplay map")
	if village_root == null:
		return
	var names: Array[String] = []
	var total_capacity: int = 0
	var eastern_capacity: int = 0
	for raw in villages:
		var entry: Dictionary = raw
		var village_name := str(entry["name"])
		names.append(village_name)
		var village := village_root.get_node_or_null(NodePath(village_name)) as Node2D
		_check(village != null, "the village has an editable native scene group: " + village_name)
		if village == null:
			continue
		var capacity: int = village.get_meta("capacity", 0)
		total_capacity += capacity
		if village_name in ["NorthEast", "SouthEast"]:
			eastern_capacity += capacity
		_check(capacity == 3 and village.get_meta("basis", "") == "design",
			"three civilians are reserved without claiming a surveyed village site: " + village_name)
		var assembly: Vector2 = village.get_meta("assembly", Vector2.INF)
		var signal_site: Vector2 = village.get_meta("signal_site", Vector2.INF)
		var exterior_side: bool = false
		match village_name:
			"North": exterior_side = assembly.y < level.fortress_bounds.position.y
			"South": exterior_side = assembly.y > level.fortress_bounds.end.y
			"NorthEast": exterior_side = assembly.x > level.fortress_bounds.end.x \
				and assembly.y < level.fortress_bounds.get_center().y
			"SouthEast": exterior_side = assembly.x > level.fortress_bounds.end.x \
				and assembly.y > level.fortress_bounds.get_center().y
		_check(exterior_side, "the village occupies its intended exterior side: " + village_name)
		_check(_has_actor_clearance(level, assembly),
			"the village assembly point is open to civilian-sized actors: " + village_name)
		_check(_has_actor_clearance(level, signal_site)
			and level.is_buildable(level.world_to_cell(level.to_global(signal_site))),
			"the signal reservation is accessible and on a buildable cell: " + village_name)
		var house_count: int = 0
		var bad_structures: Array[String] = []
		for structure_raw in layout.get("structures", []):
			var structure: Dictionary = structure_raw
			if str(structure["village"]) != village_name:
				continue
			house_count += 1
			var footprint := _rect(structure["rect"])
			var center := level.to_global(footprint.get_center())
			var shape := village.find_child(str(structure["name"]), true, false) as Polygon2D
			if level.is_walkable(center) or level.is_buildable(level.world_to_cell(center)):
				bad_structures.append(str(structure["name"]))
			elif shape == null:
				bad_structures.append(str(structure["name"]))
			else:
				var baked_footprint: Rect2 = shape.get_meta("footprint", Rect2())
				if not baked_footprint.is_equal_approx(footprint):
					bad_structures.append(str(structure["name"]))
		_check(house_count >= 3 and house_count <= 5 and bad_structures.is_empty(),
			"village houses have matching native footprints, collision and forbidden building cells: %s %s"
			% [village_name, str(bad_structures)])
		var route_name := str(village.get_meta("route", ""))
		var path := level.get_route(route_name)
		var safe_entry: Vector2 = village.get_meta("entry", Vector2.INF)
		var connects_to_safety: bool = false
		if path != null and path.curve != null and path.curve.point_count >= 2:
			connects_to_safety = path.curve.get_point_position(0).is_equal_approx(assembly) \
				and path.curve.get_point_position(path.curve.point_count - 1).is_equal_approx(safe_entry) \
				and level.fortress_bounds.has_point(safe_entry) \
				and path.get_meta("kind", "") == "villager"
		_check(connects_to_safety, "the evacuation path connects assembly to an interior entry: " + village_name)
	names.sort()
	_check(names == ["North", "NorthEast", "South", "SouthEast"],
		"one northern, one southern and two eastern villages are retained")
	_check(total_capacity == 12 and eastern_capacity == 6,
		"the two nearby eastern villages alone cannot meet the eight-person rescue target")


func _check_refuge(level: YongchangGraybox, layout: Dictionary) -> void:
	var core := level.get_node_or_null("RefugeCore") as RefugeCore
	_check(core != null, "the refuge and flag platform share one native core component")
	if core == null:
		return
	var config: Dictionary = layout.get("refuge_core", {})
	var compound: Rect2 = core.get_meta("bounds", Rect2())
	_check(compound.has_area() and level.fortress_bounds.encloses(compound)
		and compound.get_center().x < level.fortress_bounds.get_center().x
		and compound.get_center().y < level.fortress_bounds.get_center().y,
		"the refuge occupies the northwestern interior instead of the east-gate approach")
	_check(core.network_role == "source" and core.get_meta("capacity", 0) == 12
		and core.get_meta("basis", "") == "design"
		and core.get_meta("destruction_result", "") == "core_destroyed",
		"one designed refuge provides the source role, shelter capacity and loss contract")
	var flag: Vector2 = core.get_meta("flag", Vector2.INF)
	var entrance: Vector2 = core.get_meta("entrance", Vector2.INF)
	var arrival: Vector2 = core.get_meta("arrival", Vector2.INF)
	var marker := level.get_marker("Core")
	_check(marker != null and core.grid_cell == level.world_to_cell(marker.global_position),
		"the main signal source uses the flag platform's shared grid cell")
	_check(marker != null and marker.position.is_equal_approx(flag)
		and str(marker.get_meta("label", "")).contains("宗祠避难院"),
		"the shared Core marker identifies the refuge's flag platform")
	_check(_has_actor_clearance(level, entrance) and _has_actor_clearance(level, arrival)
		and _has_actor_clearance(level, flag),
		"the courtyard entrance, reception point and flag platform remain accessible")
	var buildable_courtyard: bool = false
	for cy in range(floori(compound.position.y / 32), ceili(compound.end.y / 32)):
		for cx in range(floori(compound.position.x / 32), ceili(compound.end.x / 32)):
			if level.is_buildable(Vector2i(cx, cy)):
				buildable_courtyard = true
	_check(not buildable_courtyard,
		"new construction cannot occupy the shelter buildings or reception courtyard")
	var blocked_structures: bool = not config.get("structures", []).is_empty()
	for raw in config.get("structures", []):
		var structure: Dictionary = raw
		var footprint := _rect(structure["rect"])
		var shape := core.find_child(str(structure["name"]), true, false) as Polygon2D
		if shape == null or level.is_walkable(level.to_global(footprint.get_center())):
			blocked_structures = false
	_check(blocked_structures, "the refuge hall and side rooms are native physical obstacles")
	var walls_block: bool = not config.get("walls", []).is_empty()
	for raw in config.get("walls", []):
		var wall: Dictionary = raw
		if level.is_walkable(level.to_global(_rect(wall["rect"]).get_center())):
			walls_block = false
	_check(walls_block, "the refuge enclosure blocks movement while its entrance stays open")
	for pair in [["RefugeFromEast", "EntryPoint"], ["RefugeFromNorth", "EntryNorth"],
			["RefugeFromSouth", "EntrySouth"]]:
		var path := level.get_route(pair[0])
		var entry_marker := level.get_marker(pair[1])
		var reception_only: bool = false
		if path != null and path.curve != null and path.curve.point_count >= 2 and entry_marker != null:
			reception_only = path.curve.get_point_position(0).is_equal_approx(entry_marker.position) \
				and path.curve.get_point_position(path.curve.point_count - 1).is_equal_approx(arrival) \
				and path.get_meta("kind", "") == "refuge" \
				and path.has_meta("counts_as_rescue") and not bool(path.get_meta("counts_as_rescue"))
		_check(reception_only,
			"the post-entry path reaches shelter without counting a second rescue: " + str(pair[0]))
		var graph_reaches_core: bool = false
		if reception_only:
			var graph: Dictionary = level.get_meta("route_graph", {})
			var graph_distance := _shortest_graph_distance(graph, entry_marker.position, flag)
			graph_reaches_core = graph_distance <= path.curve.get_baked_length() + arrival.distance_to(flag) + 1.0
		_check(graph_reaches_core,
			"the road graph reaches the same core without a post-entry detour: " + str(pair[0]))
	for route_id in ["EastAssault", "NorthAssault", "SouthAssault", "RerouteEastToSouth", "WestInfiltration"]:
		var path := level.get_route(route_id)
		var reaches_core: bool = path != null and path.curve != null and path.curve.point_count > 0
		if reaches_core:
			reaches_core = path.curve.get_point_position(path.curve.point_count - 1).is_equal_approx(flag)
		_check(reaches_core, "an interior pursuit reaches the shared refuge core: " + route_id)


func _has_actor_clearance(level: YongchangGraybox, point: Vector2) -> bool:
	if not point.is_finite():
		return false
	for delta in [Vector2.ZERO, Vector2(ACTOR_CLEARANCE, 0), Vector2(-ACTOR_CLEARANCE, 0),
		Vector2(0, ACTOR_CLEARANCE), Vector2(0, -ACTOR_CLEARANCE)]:
		if not level.is_walkable(level.to_global(point + delta)):
			return false
	return true


func _check_routes(level: YongchangGraybox) -> void:
	for child in level.get_node("Routes").get_children():
		var path := child as Path2D
		var blocked := PackedVector2Array()
		var length := path.curve.get_baked_length()
		for offset in range(0, ceili(length) + 1, 4):
			var sample := path.curve.sample_baked(minf(offset, length))
			for delta in [Vector2.ZERO, Vector2(ACTOR_CLEARANCE, 0),
				Vector2(-ACTOR_CLEARANCE, 0), Vector2(0, ACTOR_CLEARANCE),
				Vector2(0, -ACTOR_CLEARANCE)]:
				if not level.is_walkable(level.to_global(sample + delta)):
					blocked.append(sample)
					break
		_check(blocked.is_empty(), "%s keeps actor clearance; blocked samples: %s" % [
			path.name, str(blocked.slice(0, 2))])
	_check(level.route_is_available("CoastalRaid", 1)
		and not level.route_is_available("EastAssault", 1),
		"early raids stay outside instead of becoming an immediate gate siege")
	_check(level.route_is_available("EastAssault", 3)
		and level.route_is_available("SouthAssault", 4)
		and level.route_is_available("NorthAssault", 5),
		"night progression retains east, double-front and multiple-front pressure")


func _check_platforms(level: YongchangGraybox) -> void:
	var platforms: Array[Marker2D] = level.get_platforms()
	_check(platforms.size() == 12, "all twelve existing bastions have fixed deployment points")
	for platform in platforms:
		var facing: Vector2 = platform.get_meta("facing")
		var reach: float = platform.get_meta("range")
		facing = facing.normalized()
		var origin: Vector2 = platform.position
		_check(level.platform_covers(platform.name,
			level.to_global(origin + facing * reach * 0.5)),
			"the forward firing cone covers an in-range target: " + str(platform.name))
		_check(not level.platform_covers(platform.name,
			level.to_global(origin - facing * reach * 0.5))
			and not level.platform_covers(platform.name,
				level.to_global(origin + facing * (reach + 8))),
			"rear and out-of-range targets are excluded: " + str(platform.name))
		_check(not level.is_buildable(level.world_to_cell(platform.global_position)),
			"fixed deployment points do not become ordinary ground building cells: " + str(platform.name))
	var covered_approaches: int = 0
	var approach_count: int = 0
	for child in level.get_node("Routes").get_children():
		var path := child as Path2D
		if not str(path.name).begins_with("WallApproach"):
			continue
		approach_count += 1
		_check(not bool(path.get_meta("spawn_enabled", true)) \
			and path.get_meta("purpose", "") == "fire_test",
			"side-fire validation paths are explicitly excluded from real spawns: " + str(path.name))
		var covered: bool = false
		var length := path.curve.get_baked_length()
		for offset in range(0, ceili(length) + 1, 8):
			var sample := path.curve.sample_baked(minf(offset, length))
			if not level.is_walkable(level.to_global(sample)):
				continue
			for platform in platforms:
				if level.platform_covers(platform.name, level.to_global(sample)):
					covered = true
		if covered and not str(path.name).begins_with("WallApproachBarbican"):
			covered_approaches += 1
	_check(approach_count == 4 and covered_approaches == 2,
		"north and south wall positions retain their land-side validation coverage")
	var assault := level.get_route("EastAssault")
	for platform_id in ["BarbicanNorth", "BarbicanSouth"]:
		var covers_assault := false
		var length := assault.curve.get_baked_length()
		for offset in range(0, ceili(length) + 1, 2):
			var sample := assault.to_global(assault.curve.sample_baked(minf(offset, length)))
			if level.platform_covers(platform_id, sample):
				covers_assault = true
				break
		_check(covers_assault,
			"a barbican garrison covers the real assault route: " + platform_id)
	_check(not level.platform_covers("missing", Vector2.ZERO), "an unknown platform is safe")
	if not platforms.is_empty():
		var platform: Marker2D = platforms[0]
		var facing: Vector2 = platform.get_meta("facing")
		var target := platform.position + facing.normalized() * 40
		level.position = Vector2(71, -43)
		level.scale = Vector2.ONE * 1.5
		_check(level.platform_covers(platform.name, level.to_global(target)),
			"firing-cone queries use world coordinates on transformed map instances")
		level.position = Vector2.ZERO
		level.scale = Vector2.ONE


func _check_graph(level: YongchangGraybox) -> void:
	var graph: Dictionary = level.get_meta("route_graph")
	var broken_edges: Array = []
	for edge in graph["edges"]:
		var start := Vector2(graph["nodes"][edge[0]][0], graph["nodes"][edge[0]][1])
		var end := Vector2(graph["nodes"][edge[1]][0], graph["nodes"][edge[1]][1])
		for i in range(ceili(start.distance_to(end) / 8.0) + 1):
			if not level.is_walkable(level.to_global(start.move_toward(end, i * 8.0))):
				broken_edges.append(edge)
				break
	_check(broken_edges.is_empty(), "route graph edges stay on land or bridges: " + str(broken_edges))
	for village in level.get_node("Villages").get_children():
		var assembly: Vector2 = village.get_meta("assembly")
		var safe_entry: Vector2 = village.get_meta("entry")
		var path := level.get_route(str(village.get_meta("route")))
		if path == null or path.curve == null:
			continue # The village checks already report the missing path.
		var route_length := path.curve.get_baked_length()
		var graph_length := _shortest_graph_distance(graph, assembly, safe_entry)
		_check(graph_length <= route_length + 1.0,
			"road-graph evacuation does not detour beyond its native path: %s (%s / %s)"
			% [village.name, str(graph_length), str(route_length)])
	# These two village branches lie on pre-existing enemy approach roads. Walking
	# past a branch and doubling back would reveal a visually connected but unsplit edge.
	for pair in [["north_turn", "village_NorthEast_0"], ["south_turn", "village_South_2"]]:
		var nodes: Dictionary = graph["nodes"]
		var graph_distance: float = INF
		var road_distance: float = 0.0
		if nodes.has(pair[0]) and nodes.has(pair[1]):
			var start := Vector2(nodes[pair[0]][0], nodes[pair[0]][1])
			var branch := Vector2(nodes[pair[1]][0], nodes[pair[1]][1])
			road_distance = start.distance_to(branch)
			graph_distance = _shortest_graph_distance(graph, start, branch)
		_check(graph_distance <= road_distance + 1.0,
			"an existing approach road connects to its village branch without doubling back: %s (%s / %s)"
			% [str(pair), str(graph_distance), str(road_distance)])


func _shortest_graph_distance(graph: Dictionary, start: Vector2, end: Vector2) -> float:
	# Treat road links as undirected and compare real walking distances, not hop counts.
	var nodes: Dictionary = graph["nodes"]
	var start_id: String = ""
	var end_id: String = ""
	for node_id in nodes:
		var raw: Array = nodes[node_id]
		var point := Vector2(raw[0], raw[1])
		if point.is_equal_approx(start):
			start_id = str(node_id)
		if point.is_equal_approx(end):
			end_id = str(node_id)
	if start_id.is_empty() or end_id.is_empty():
		return INF
	var distances: Dictionary = {start_id: 0.0}
	var visited: Dictionary = {}
	var frontier: Array[String] = [start_id]
	while not frontier.is_empty():
		var nearest: int = 0
		for index in range(1, frontier.size()):
			if distances[frontier[index]] < distances[frontier[nearest]]:
				nearest = index
		var current: String = frontier.pop_at(nearest)
		var distance: float = distances[current]
		if current == end_id:
			return distance
		visited[current] = true
		var current_point := Vector2(nodes[current][0], nodes[current][1])
		for raw in graph["edges"]:
			var edge: Array = raw
			var neighbor: String = ""
			if str(edge[0]) == current:
				neighbor = str(edge[1])
			elif str(edge[1]) == current:
				neighbor = str(edge[0])
			if neighbor.is_empty() or visited.has(neighbor):
				continue
			var target := Vector2(nodes[neighbor][0], nodes[neighbor][1])
			var candidate := distance + current_point.distance_to(target)
			if candidate < float(distances.get(neighbor, INF)):
				distances[neighbor] = candidate
				if neighbor not in frontier:
					frontier.append(neighbor)
	return INF


func _rect(array: Array) -> Rect2:
	return Rect2(array[0], array[1], array[2], array[3])


func _finish() -> void:
	print("Yongchang compact map checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
