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
	_check_ground_tiles(level, layout)
	_check_villages(level, layout)
	_check_refuge(level, layout)
	_check_routes(level)
	_check_platforms(level)
	_check_graph(level)
	_check_salt_field_access(level)
	await _check_ground_editing(level, layout)
	level.free()
	_finish()


func _check_salt_field_access(level: YongchangGraybox) -> void:
	_check(_ground_kind(level, Vector2(1504, 256)) == "water"
		and not level.is_walkable(Vector2(1504, 256)),
		"the removed northern road bridge is visible water with matching collision")
	var old_banks_have_road := false
	for point in [Vector2(1408, 256), Vector2(1600, 256)]:
		old_banks_have_road = old_banks_have_road or _ground_kind(level, point) in ["road", "bridge"]
	_check(not old_banks_have_road, "the old crossing loses its connecting road on both banks")
	_check(level.get_route("NorthAssault") == null and level.get_marker("EnemySpawnNorth") == null,
		"the removed northern crossing is no longer a formal enemy spawn or attack route")
	_check(_ground_kind(level, Vector2(1504, -192)) == "bridge"
		and TacticalNavigation.segment_clear(level, Vector2(1248, -192), Vector2(1840, -192), 7.2),
		"the upstream salt-field work path crosses actual bridge tiles with actor clearance")
	_check(not level.is_walkable(Vector2(1504, -240))
		and not level.is_walkable(Vector2(1504, -144)),
		"the tile-aligned work bridge leaves the canal blocked beyond both banks")
	_check(level.get_node("Villages/NorthEast").get_meta("day_work_paths", []).size() == 3,
		"the salt village provides three work destinations without adding new villagers")


func _check_ground_tiles(level: YongchangGraybox, layout: Dictionary) -> void:
	var ground := level.get_node_or_null("Ground") as TileMapLayer
	_check(ground != null and ground.visible and ground.tile_set != null
		and ground.tile_set.tile_size == Vector2i(32, 32),
		"the editable visible ground is one native TileMapLayer with 32-unit tiles")
	if ground == null or ground.tile_set == null:
		return
	var types: Array = layout.get("ground_types", [])
	var raw: Array = layout.get("ground_tiles", [])
	var expected: Dictionary = {}
	var valid_serialization: bool = not types.is_empty() and raw.size() % 3 == 0
	for index in range(0, raw.size() - 2, 3):
		var cell := Vector2i(raw[index], raw[index + 1])
		var tile_id: int = int(raw[index + 2])
		if expected.has(cell) or tile_id < 0 or tile_id >= types.size():
			valid_serialization = false
		expected[cell] = tile_id
	var required_cells := roundi(level.map_bounds.size.x / 32) * roundi(level.map_bounds.size.y / 32)
	_check(valid_serialization and expected.size() == required_cells
		and ground.get_used_cells().size() == required_cells,
		"serialized and baked ground cover the map exactly once without blended duplicate cells")
	var matching_types := true
	var matching_barriers := true
	var clear_bridges := true
	var real_bridges := 0
	var actual_reservations := false
	var blocked: Dictionary = {}
	var raw_blocked: Array = layout.get("blocked_cells", [])
	var valid_blocked: bool = raw_blocked.size() % 2 == 0
	for index in range(0, raw_blocked.size() - 1, 2):
		var cell := Vector2i(raw_blocked[index], raw_blocked[index + 1])
		if blocked.has(cell) or not expected.has(cell):
			valid_blocked = false
		blocked[cell] = true
	var occupied_ground := 0
	var matching_physics: bool = ground.tile_set.get_physics_layers_count() == 1
	if matching_physics:
		matching_physics = ground.tile_set.get_physics_layer_collision_layer(0) == 1
	for cell: Vector2i in ground.get_used_cells():
		var tile: TileData = ground.get_cell_tile_data(cell)
		if tile == null or not expected.has(cell):
			matching_types = false
			continue
		var tile_id: int = int(expected[cell])
		if tile_id < 0 or tile_id >= types.size():
			matching_types = false
			continue
		var definition: Dictionary = types[tile_id]
		var kind := str(tile.get_custom_data("terrain"))
		matching_types = matching_types and kind == str(definition["kind"]) \
			and str(tile.get_custom_data("style")) == str(definition.get("style", "")) \
			and level.terrain_at(cell) == kind \
			and level.map_bounds.has_point(Vector2(cell) * 32 + Vector2(16, 16))
		if ground.tile_set.get_physics_layers_count() == 1:
			var expected_polygons: int = 1 if kind in ["water", "ridge"] else 0
			matching_physics = matching_physics \
				and tile.get_collision_polygons_count(0) == expected_polygons
		actual_reservations = actual_reservations or kind == "reserved" or level.terrain_at(cell) == "reserved"
		var center := Vector2(cell) * 32 + Vector2(16, 16)
		if kind in ["water", "ridge"]:
			matching_barriers = matching_barriers and not level.is_walkable(level.to_global(center))
		elif kind == "bridge":
			real_bridges += 1
			if not blocked.has(cell):
				clear_bridges = clear_bridges and _has_actor_clearance(level, center)
		if blocked.has(cell):
			valid_blocked = valid_blocked and not level.is_buildable(cell)
			if kind in ["plain", "field"]:
				occupied_ground += 1
	_check(matching_types, "each visible tile exposes exactly the authored ground kind and style")
	_check(matching_barriers, "every visible water or ridge tile also blocks its physical cell center")
	_check(matching_physics,
		"water and ridge tiles carry native whole-cell physics while other ground stays clear")
	_check(real_bridges > 0 and clear_bridges,
		"bridge tiles are traversable across their clear cell centers with actor clearance")
	_check(not actual_reservations and layout.get("reserved_rects", []).is_empty(),
		"the compact map has no facility-or-assembly reservation masquerading as a land type")
	_check(valid_blocked and occupied_ground > 0,
		"fixed facility occupancy forbids construction without replacing the visible ground kind")
	var legacy_ground_shapes := false
	for folder_name in ["Terrain", "Water", "Roads", "Bridges"]:
		var folder := level.get_node_or_null(folder_name)
		if folder != null:
			for child in folder.get_children():
				legacy_ground_shapes = legacy_ground_shapes or child is Polygon2D or child is Line2D
	_check(not legacy_ground_shapes,
		"ground tiles replace the old overlapping surface polygons rather than hiding duplicate scenery")
	_check(_ground_kind(level, Vector2(640, 208)) == "field"
		and _ground_kind(level, Vector2(2048, 672)) == "field",
		"the interior and eastern crop patches remain distinct cells inside the surrounding roads")


func _check_ground_editing(level: YongchangGraybox, layout: Dictionary) -> void:
	var ground := level.get_node("Ground") as TileMapLayer
	var mask := level.get_node("TerrainMask") as TileMapLayer
	var cell := Vector2i(92, -5)
	var center := level.to_local(level.cell_to_world(cell))
	var original_source := ground.get_cell_source_id(cell)
	var original_coords := ground.get_cell_atlas_coords(cell)
	var original_alternative := ground.get_cell_alternative_tile(cell)
	var type_ids: Dictionary = {}
	var types: Array = layout["ground_types"]
	for index in types.size():
		var definition: Dictionary = types[index]
		if str(definition.get("style", "")).is_empty():
			type_ids[str(definition["kind"])] = index
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, level.get_refuge_core(), wave, fixture)
	var actor := CharacterBody2D.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	var collision := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 4
	collision.shape = circle
	actor.add_child(collision)
	actor.position = level.to_global(center - Vector2(24, 0))
	fixture.add_child(actor)
	await physics_frame
	await physics_frame
	_check(level.terrain_at(cell) == "plain" and level.is_buildable(cell)
		and manager.can_place(cell, "arrow") and manager.can_place(cell, "barricade")
		and not actor.test_move(actor.global_transform, Vector2(48, 0)),
		"the editing fixture starts as clear purchasable ground without a physical obstacle")
	ground.set_cell(cell, 0, Vector2i(int(type_ids["water"]), 0))
	await process_frame
	await physics_frame
	await physics_frame
	level.set_mask_visible(true)
	var tile := mask.get_cell_tile_data(cell)
	_check(level.terrain_at(cell) == "water"
		and not level.is_walkable(level.cell_to_world(cell)) and not level.is_buildable(cell)
		and not manager.can_place(cell, "arrow") and not manager.can_place(cell, "barricade")
		and tile != null and str(tile.get_custom_data("terrain")) == "water"
		and not bool(tile.get_custom_data("buildable")),
		"painting water changes gameplay immediately and opening G reflects that ground")
	_check(actor.test_move(actor.global_transform, Vector2(48, 0)),
		"painting water adds an actual native physics obstacle without rebaking the scene")
	ground.set_cell(cell, 0, Vector2i(int(type_ids["bridge"]), 0))
	await process_frame
	await physics_frame
	await physics_frame
	level.set_mask_visible(true)
	tile = mask.get_cell_tile_data(cell)
	_check(level.terrain_at(cell) == "bridge" and level.is_walkable(level.cell_to_world(cell))
		and not level.is_buildable(cell) and not manager.can_place(cell, "barricade")
		and tile != null and str(tile.get_custom_data("terrain")) == "bridge"
		and not actor.test_move(actor.global_transform, Vector2(48, 0)),
		"replacing water with a bridge releases native physics while keeping construction off it")
	ground.set_cell(cell, 0, Vector2i(int(type_ids["road"]), 0))
	await process_frame
	_check(level.terrain_at(cell) == "road" and level.is_walkable(level.cell_to_world(cell))
		and not level.is_buildable(cell) and manager.can_place(cell, "barricade")
		and not manager.can_place(cell, "arrow"),
		"painting road applies its real road construction rules without editing a second layer")
	ground.erase_cell(cell)
	await process_frame
	await process_frame
	await process_frame
	level.set_mask_visible(true)
	_check(level.terrain_at(cell) == "outside" and not level.is_walkable(level.cell_to_world(cell))
		and not level.is_buildable(cell) and mask.get_cell_tile_data(cell) == null,
		"erasing ground removes the stale debug cell and rejects empty ground queries")
	ground.set_cell(cell, original_source, original_coords, original_alternative)
	await process_frame
	await physics_frame
	await physics_frame
	_check(level.terrain_at(cell) == "plain" and level.is_buildable(cell)
		and manager.can_place(cell, "arrow")
		and not actor.test_move(actor.global_transform, Vector2(48, 0)),
		"restoring the painted cell restores placement and clears its temporary physical obstacle")
	var occupied_cell := Vector2i(3, 7)
	var occupied_source := ground.get_cell_source_id(occupied_cell)
	var occupied_coords := ground.get_cell_atlas_coords(occupied_cell)
	var occupied_alternative := ground.get_cell_alternative_tile(occupied_cell)
	ground.set_cell(occupied_cell, 0, Vector2i(int(type_ids["plain"]), 0))
	await process_frame
	await process_frame
	await process_frame
	level.set_mask_visible(true)
	tile = mask.get_cell_tile_data(occupied_cell)
	_check(level.terrain_at(occupied_cell) == "plain" and level.is_fixed_occupied(occupied_cell)
		and not level.is_buildable(occupied_cell)
		and not manager.can_place(occupied_cell, "arrow")
		and not manager.can_place(occupied_cell, "barricade")
		and tile != null and str(tile.get_custom_data("terrain")) == "plain"
		and not bool(tile.get_custom_data("buildable")),
		"repainting a facility keeps its real ground identity and independent fixed occupancy")
	ground.set_cell(occupied_cell, occupied_source, occupied_coords, occupied_alternative)
	await process_frame
	level.set_mask_visible(false)
	fixture.free()


func _ground_kind(level: YongchangGraybox, local_point: Vector2) -> String:
	var ground := level.get_node_or_null("Ground") as TileMapLayer
	if ground == null:
		return "outside"
	var tile := ground.get_cell_tile_data(level.world_to_cell(level.to_global(local_point)))
	return str(tile.get_custom_data("terrain")) if tile != null else "outside"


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
				if entry["kind"] == "water":
					water_blocks = true
				if entry["kind"] == "ridge":
					ridge_blocks = true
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
			"North":
				exterior_side = assembly.y < level.fortress_bounds.position.y
			"South":
				exterior_side = assembly.y > level.fortress_bounds.end.y
			"NorthEast":
				exterior_side = assembly.x > level.fortress_bounds.end.x \
					and assembly.y < level.fortress_bounds.get_center().y
			"SouthEast":
				exterior_side = assembly.x > level.fortress_bounds.end.x \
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
	for route_id in ["EastAssault", "SouthAssault", "RerouteEastToSouth", "WestInfiltration"]:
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
		and not level.route_is_available("NorthAssault", 5),
		"night progression retains east and south pressure without the removed northern attack")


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
