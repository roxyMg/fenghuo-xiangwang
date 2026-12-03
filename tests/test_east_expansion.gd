extends SceneTree
## The new eastern field extends approach time without moving the established fort.

const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")
const LAYOUT_PATH := "res://data/maps/yongchang_compact_layout.json"
const VILLAGE_PATHS := {
	"North": [Vector2(384, -384), Vector2(384, -192), Vector2(384, 128)],
	"South": [Vector2(704, 1792), Vector2(704, 1632), Vector2(704, 1472), Vector2(384, 1472), Vector2(384, 1152)],
	"NorthEast": [Vector2(1056, -192), Vector2(384, -192), Vector2(384, 128)],
	"SouthEast": [Vector2(1280, 1152), Vector2(1248, 1152), Vector2(1248, 960), Vector2(896, 960), Vector2(896, 824), Vector2(896, 640), Vector2(720, 640)],
}
const OLD_ROUTE_LENGTHS := {"CoastalRaid":2016.0, "EastProbe":1160.0,
	"EastAssault":2528.0, "SouthAssault":3296.0}
const ROUTE_TAILS := {
	"CoastalRaid": [Vector2(1248, 960), Vector2(1248, 448), Vector2(1248, -192), Vector2(1056, -192)],
	"EastProbe": [Vector2(1248, 960), Vector2(896, 960), Vector2(896, 824)],
	"EastAssault": [Vector2(1248, 960), Vector2(896, 960), Vector2(896, 800), Vector2(896, 640), Vector2(720, 640), Vector2(640, 640), Vector2(384, 640), Vector2(112, 640), Vector2(112, 448), Vector2(112, 320), Vector2(112, 272), Vector2(144, 272)],
	"SouthAssault": [Vector2(1248, 1216), Vector2(1248, 1472), Vector2(384, 1472), Vector2(384, 1152), Vector2(384, 640), Vector2(112, 640), Vector2(112, 448), Vector2(112, 320), Vector2(112, 272), Vector2(144, 272)],
}

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var level := MAP_SCENE.instantiate() as YongchangGraybox
	root.add_child(level)
	await process_frame
	await physics_frame
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_PATH))
	_check_extents_and_old_landmarks(level)
	_check_old_village_routes(level)
	_check_extended_enemy_routes(level)
	_check_eastern_terrain(level, layout)
	_check_canal_water_system(level, layout)
	level.free()
	print("Eastern expansion checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_extents_and_old_landmarks(level: YongchangGraybox) -> void:
	_check(level.map_bounds.is_equal_approx(Rect2(-768, -640, 3840, 2688))
		and level.get_node("TerrainMask").get_used_cells().size() == 120 * 84,
		"only the eastern boundary expands by 32 cells to a complete 120 by 84 grid")
	_check(level.fortress_bounds.is_equal_approx(Rect2(0, 0, 768, 1280)),
		"the existing compact fortress is not stretched with the new countryside")
	var gates := {"GateNorth":Vector2(384, 0), "GateSouth":Vector2(384, 1280),
		"GateEast":Vector2(768, 640), "GateWest":Vector2(0, 640),
		"GateEastOuter":Vector2(896, 800)}
	var unchanged_gates := true
	for identifier: String in gates:
		var marker := level.get_marker(identifier)
		unchanged_gates = unchanged_gates and marker != null \
			and marker.position.is_equal_approx(gates[identifier])
	_check(unchanged_gates, "all five established land-gate positions remain unchanged")
	_check(level.get_marker("Core").position.is_equal_approx(Vector2(144, 272))
		and level.get_refuge_core().grid_cell == Vector2i(4, 8)
		and level.get_platforms().size() == 12,
		"the refuge source and twelve staffed bastions retain their existing identities")
	_check(level.get_marker("WallApproachSouthTarget").position.is_equal_approx(Vector2(921, 942)),
		"the earlier manual southern validation-target adjustment survives rebaking")
	_check(_ground_kind(level, Vector2(704, 1584)) == "bridge"
		and _has_clearance(level, Vector2(704, 1584)),
		"the southern village's evacuation crossing remains visible bridge tiles with clear passage")


func _check_old_village_routes(level: YongchangGraybox) -> void:
	for village_id: String in VILLAGE_PATHS:
		var village := level.get_node_or_null("Villages/" + village_id) as Node2D
		var expected: Array = VILLAGE_PATHS[village_id]
		var retained: bool = village != null and village.get_meta("capacity", 0) == 3
		if retained:
			var route := level.get_route(str(village.get_meta("route", "")))
			retained = route != null and _curve_points(route) == PackedVector2Array(expected) \
				and (village.get_meta("assembly") as Vector2).is_equal_approx(expected[0]) \
				and (village.get_meta("entry") as Vector2).is_equal_approx(expected[-1])
		_check(retained, "the existing village assembly, original path and interior entry are retained: " + village_id)


func _check_extended_enemy_routes(level: YongchangGraybox) -> void:
	var before_gate_times: Dictionary = {}
	for route_id: String in ROUTE_TAILS:
		var route := level.get_route(route_id)
		var points := _curve_points(route)
		var tail := PackedVector2Array(ROUTE_TAILS[route_id])
		var tail_index := points.find(tail[0])
		_check(points.size() > tail.size() and is_equal_approx(points[0].x, 2944.0)
			and tail_index > 0 and points.slice(tail_index) == tail,
			"an extended approach keeps every point after the old eastern junction: " + route_id)
		var extra := route.curve.get_baked_length() - float(OLD_ROUTE_LENGTHS[route_id])
		_check(extra >= 1023.9 and extra < 2048.0,
			"the added field yields at least 11 seconds of extra travel without excessive detour: %s (+%.1f units / %.1f s)" % [route_id, extra, extra / 90.0])
		var open_start := _has_clearance(level, points[0])
		_check(open_start and level.map_bounds.has_point(points[0]),
			"the moved spawn is inside the map on clear traversable land: " + route_id)
		var approach_length := 0.0
		for index in range(maxi(0, tail_index)):
			approach_length += points[index].distance_to(points[index + 1])
		before_gate_times[route_id] = approach_length / 90.0
	print("Eastern approach to old junction, seconds at speed 90: ", before_gate_times)


func _check_eastern_terrain(level: YongchangGraybox, layout: Dictionary) -> void:
	var wet_samples := {"FrontierCanalWest":Vector2(1904, 600),
		"FrontierCanalEast":Vector2(2464, 600), "EstuaryWater":Vector2(2208, 1888)}
	for identifier: String in wet_samples:
		var point: Vector2 = wet_samples[identifier]
		_check(_ground_kind(level, point) == "water"
			and not level.is_walkable(level.to_global(point))
			and not level.is_buildable(level.world_to_cell(level.to_global(point))),
			"visible eastern water is a real movement and construction obstacle: " + identifier)
	_check(_water_connects(layout, "SouthFishingBend", "EstuaryWater")
		and _water_connects(layout, "EastDrain", "EstuaryWater"),
		"the existing southern village river and east drain both connect to the new estuary")
	var dry_shore := Vector2(1744, 1680)
	_check(_has_clearance(level, dry_shore)
		and level.is_buildable(level.world_to_cell(level.to_global(dry_shore))),
		"the estuary landing provides traversable buildable dry-bank retreat ground")
	var clear_crossings := true
	for side in ["West", "East"]:
		for lane in ["North", "Main", "South"]:
			var name: String = "Frontier" + side + lane
			var point := _bridge_center(layout, name)
			clear_crossings = clear_crossings and point.is_finite()
			if point.is_finite():
				clear_crossings = clear_crossings and _ground_kind(level, point) == "bridge" \
					and _has_clearance(level, point)
	_check(clear_crossings, "all three approach lanes cross both canals over real clear bridges")
	_check_building_ground(level, layout)
	var trees := 0
	var matching_trees := true
	var dock: Dictionary = {}
	for raw in layout.get("props", []):
		var prop: Dictionary = raw
		if str(prop.get("kind", "")) == "tree":
			trees += 1
			var rect := _rect(prop["rect"])
			var point := rect.get_center()
			var node := level.get_node_or_null("Landscape/" + str(prop["name"]))
			matching_trees = matching_trees and bool(prop.get("blocking", false)) \
				and node != null and not level.is_walkable(level.to_global(point)) \
				and not level.is_buildable(level.world_to_cell(level.to_global(point)))
		if str(prop.get("name", "")) == "EstuaryDock":
			dock = prop
	_check(trees > 0 and matching_trees,
		"the sparse northern tree props match their real collision and forbidden building cells")
	var dock_is_dry := false
	if not dock.is_empty():
		var node := level.get_node_or_null("Landscape/EstuaryDock")
		var rect := _rect(dock["rect"])
		dock_is_dry = node != null and not bool(dock.get("blocking", false))
		# A decorative landing no longer invents a reserved terrain category.
		dock_is_dry = dock_is_dry and _ground_kind(level, rect.get_center()) not in ["water", "bridge"]
		for point in [rect.position + Vector2.ONE * 2.0, rect.get_center(), rect.end - Vector2.ONE * 2.0]:
			dock_is_dry = dock_is_dry and level.is_walkable(level.to_global(point))
		for raw in layout["bridges"]:
			if str(raw["name"]) == "EstuaryDock":
				dock_is_dry = false
	_check(dock_is_dry and not level.is_walkable(level.to_global(Vector2(2208, 1888))),
		"the estuary's dry-bank wooden landing does not silently turn adjacent water into a bridge")
	var ground := level.get_node_or_null("Ground") as TileMapLayer
	var salt_pans := 0
	var northern_salt := true
	if ground != null:
		for cell: Vector2i in ground.get_used_cells():
			var tile: TileData = ground.get_cell_tile_data(cell)
			if tile != null and str(tile.get_custom_data("style")) == "salt_pan":
				salt_pans += 1
				northern_salt = northern_salt and Vector2(cell).y * 32 + 16 < 160
	_check(salt_pans > 0 and northern_salt,
		"northern salt pans are editable ground tiles with their own style rather than blended polygons")


func _check_building_ground(level: YongchangGraybox, layout: Dictionary) -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, level.get_refuge_core(), wave, fixture)
	var dry_sites := true
	for identifier in ["FrontierInnerBridgehead", "FrontierMiddleSignal", "FrontierOuterBridgehead"]:
		var marker := level.get_marker(identifier)
		dry_sites = dry_sites and marker != null
		if marker != null:
			var cell := level.world_to_cell(marker.global_position)
			dry_sites = dry_sites and _has_clearance(level, marker.position) \
				and manager.can_place(cell, "signal") and manager.can_place(cell, "arrow")
	_check(dry_sites, "the new bridgeheads and middle junction retain real tower and relay construction sites")
	var road_points := [Vector2(2208, 960), Vector2(2592, 832)]
	var roads_accept_wood := true
	for point in road_points:
		var cell := level.world_to_cell(level.to_global(point))
		roads_accept_wood = roads_accept_wood and level.terrain_at(cell) == "road" \
			and manager.can_place(cell, "barricade") and not manager.can_place(cell, "arrow")
	_check(roads_accept_wood,
		"the forward roads accept timber obstacles while keeping ordinary towers off travel lanes")
	var bridge_center := _bridge_center(layout, "FrontierEastMain")
	_check(bridge_center.is_finite() and _ground_kind(level, bridge_center) == "bridge"
		and not manager.can_place(level.world_to_cell(level.to_global(bridge_center)), "barricade"),
		"wood cannot be bought directly on the new main bridge")
	manager.set_simulation_enabled(false)
	fixture.free()


func _check_canal_water_system(level: YongchangGraybox, layout: Dictionary) -> void:
	for canal in ["FrontierCanalWest", "FrontierCanalEast"]:
		_check(_water_connects(layout, "EastDrain", canal,
			["FrontierReturnCollector", "FrontierWestTail", "FrontierEastTail"]),
			"the canal receives upstream water from the established east drain: " + canal)
		_check(_water_connects(layout, canal, "EstuaryWater", ["FrontierSupplyCanal"]),
			"the canal has a downstream return to the estuary independent of its intake: " + canal)
	var added_water: Array[PackedVector2Array] = []
	var all_visible := true
	var ground := level.get_node_or_null("Ground") as TileMapLayer
	for raw in layout["surfaces"]:
		var entry: Dictionary = raw
		if str(entry["name"]) not in ["FrontierSupplyCanal", "FrontierWestTail",
				"FrontierEastTail", "FrontierReturnCollector"]:
			continue
		var polygon := _json_points(entry["points"])
		added_water.append(polygon)
		var feature_tiles := 0
		if ground != null:
			for cell: Vector2i in ground.get_used_cells():
				var point := Vector2(cell) * 32 + Vector2(16, 16)
				if Geometry2D.is_point_in_polygon(point, polygon):
					feature_tiles += 1
					all_visible = all_visible and _ground_kind(level, point) in ["water", "bridge"]
		all_visible = all_visible and feature_tiles > 0
	_check(added_water.size() == 4 and all_visible,
		"the feeder, canal tails and downstream collector exist as visible water or bridge cells")
	var all_crossings_bridged := true
	var all_crossings_clear := true
	var crossing_count := 0
	for road: Dictionary in layout["roads"]:
		var raw: Array = road["points"]
		for index in range(raw.size() - 1):
			var first := Vector2(raw[index][0], raw[index][1])
			var second := Vector2(raw[index + 1][0], raw[index + 1][1])
			var steps := maxi(1, ceili(first.distance_to(second) / 4.0))
			for step in range(steps + 1):
				var point := first.lerp(second, float(step) / steps)
				for water in added_water:
					if Geometry2D.is_point_in_polygon(point, water):
						crossing_count += 1
						all_crossings_bridged = all_crossings_bridged and _ground_kind(level, point) == "bridge"
						all_crossings_clear = all_crossings_clear and _has_clearance(level, point)
	_check(crossing_count > 0 and all_crossings_bridged,
		"roads crossing the connected feeder or collector use actual visible bridge tiles")
	_check(crossing_count > 0 and all_crossings_clear,
		"those river crossings retain physical actor clearance across the entire route")
	var landing := Vector2(1664, 1584)
	_check(_ground_kind(level, landing) == "bridge" and _has_clearance(level, landing),
		"the downstream collector has a clear tiled crossing on the existing landing road")


func _ground_kind(level: YongchangGraybox, point: Vector2) -> String:
	var ground := level.get_node_or_null("Ground") as TileMapLayer
	if ground == null:
		return "outside"
	var tile := ground.get_cell_tile_data(level.world_to_cell(level.to_global(point)))
	return str(tile.get_custom_data("terrain")) if tile != null else "outside"


func _bridge_center(layout: Dictionary, name: String) -> Vector2:
	for raw in layout["bridges"]:
		var bridge: Dictionary = raw
		if str(bridge["name"]) == name:
			return _rect(bridge["rect"]).get_center()
	return Vector2.INF


func _water_connects(layout: Dictionary, start_name: String, end_name: String,
		excluded: Array[String] = []) -> bool:
	var waters: Dictionary = {}
	for raw in layout["surfaces"]:
		var entry: Dictionary = raw
		if entry["kind"] == "water" and str(entry["name"]) not in excluded:
			waters[str(entry["name"])] = _json_points(entry["points"])
	if not waters.has(start_name) or not waters.has(end_name):
		return false
	var visited: Dictionary = {start_name:true}
	var queue: Array[String] = [start_name]
	while not queue.is_empty():
		var current: String = queue.pop_front()
		if current == end_name:
			return true
		for candidate: String in waters:
			if not visited.has(candidate) and _polygons_touch(waters[current], waters[candidate]):
				visited[candidate] = true
				queue.append(candidate)
	return false


func _polygons_touch(first: PackedVector2Array, second: PackedVector2Array) -> bool:
	for intersection: PackedVector2Array in Geometry2D.intersect_polygons(first, second):
		if _polygon_area(intersection) > 0.01:
			return true
	for first_index in range(first.size()):
		var a := first[first_index]
		var b := first[(first_index + 1) % first.size()]
		var direction := a.direction_to(b)
		if direction == Vector2.ZERO:
			continue
		for second_index in range(second.size()):
			var c := second[second_index]
			var d := second[(second_index + 1) % second.size()]
			if absf(direction.cross(d - c)) > 0.001 \
					or absf(direction.cross(c - a)) > 0.001:
				continue
			var low := minf(direction.dot(c - a), direction.dot(d - a))
			var high := maxf(direction.dot(c - a), direction.dot(d - a))
			if minf(a.distance_to(b), high) - maxf(0.0, low) > 0.5:
				return true
	return false


func _polygon_area(points: PackedVector2Array) -> float:
	var twice := 0.0
	for index in range(points.size()):
		twice += points[index].cross(points[(index + 1) % points.size()])
	return absf(twice) * 0.5


func _json_points(raw: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in raw:
		points.append(Vector2(point[0], point[1]))
	return points


func _rect(raw: Array) -> Rect2:
	return Rect2(raw[0], raw[1], raw[2], raw[3])


func _curve_points(route: Path2D) -> PackedVector2Array:
	var points := PackedVector2Array()
	if route != null and route.curve != null:
		for index in range(route.curve.point_count):
			points.append(route.curve.get_point_position(index))
	return points


func _polygon_rect(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var result := Rect2(points[0], Vector2.ZERO)
	for point in points:
		result = result.expand(point)
	return result


func _has_clearance(level: YongchangGraybox, point: Vector2) -> bool:
	for offset in [Vector2.ZERO, Vector2(7.2, 0), Vector2(-7.2, 0), Vector2(0, 7.2), Vector2(0, -7.2)]:
		if not level.is_walkable(level.to_global(point + offset)):
			return false
	return true


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
