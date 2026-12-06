extends SceneTree
## Checks geometry and the shared Level interface, not cosmetic node placement.

const MapScene = preload("res://scenes/levels/yongchang_graybox.tscn")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var level: Node2D = MapScene.instantiate()
	root.add_child(level)
	await process_frame
	_check(level.get_node("TerrainMask").get_used_cells().size() == 24940, "complete terrain mask")
	# Coordinates are global, including when a level instance is translated/scaled.
	level.position = Vector2(71, -43)
	level.scale = Vector2(1.25, 1.25)
	for cell in [Vector2i(-49, -24), Vector2i(0, 0), Vector2i(16, 30), Vector2i(121, 118)]:
		_check(level.world_to_cell(level.cell_to_world(cell)) == cell, "grid round trip " + str(cell))
	level.position = Vector2.ZERO
	level.scale = Vector2.ONE
	_check(not level.is_buildable(Vector2i(-999, -999)), "off-map cells cannot build")
	var valid_count: int = 0
	for cell in level.get_node("TerrainMask").get_used_cells():
		if level.is_buildable(cell):
			valid_count += 1
			if level.terrain_at(cell) not in ["plain", "field"]:
				_check(false, "buildable cell overlaps excluded terrain " + str(cell))
	_check(valid_count > 1000, "there is useful buildable land")
	for p in [Vector2(610, 900), Vector2(-52, 1000), Vector2(0, 1000),
		Vector2(1796, 1000), Vector2(2738, 1200), Vector2(-1400, 1000)]:
		_check(not level.is_walkable(p), "water/wall/ridge blocks " + str(p))
	for p in [Vector2(896, -52), Vector2(896, 3080), Vector2(-52, 1504),
		Vector2(1892, 1700), Vector2(2756, 1864), Vector2(618, 1504)]:
		_check(level.is_walkable(p), "physical bridge is passable " + str(p))
	for gate in ["GateEast", "GateNorth", "GateSouth", "GateWest", "WicketNorth", "WicketSouth"]:
		_check(level.is_walkable(level.get_marker(gate).position), "gate aperture is open " + gate)
	for gate in ["WaterNorthUpper", "WaterNorthLower", "WaterSouthUpper", "WaterSouthLower"]:
		_check(not level.is_walkable(level.get_marker(gate).position), "sluice blocks land units " + gate)
	for raw in level.get_node("Routes").get_children():
		var path: Path2D = raw
		var bad: Array[Vector2] = []
		var length: float = path.curve.get_baked_length()
		for offset in range(0, ceili(length) + 1, 4):
			var p := path.curve.sample_baked(minf(offset, length))
			# Clearance samples represent the existing player at 0.65 scale.
			for clearance in [Vector2.ZERO, Vector2(7.2, 0), Vector2(-7.2, 0), Vector2(0, 7.2), Vector2(0, -7.2)]:
				if not level.is_walkable(p + clearance):
					bad.append(p)
					break
		_check(bad.is_empty(), "%s maintains land/bridge clearance; blocked sample: %s" % [path.name, str(bad.slice(0, 2))])
	_check(not level.route_is_available("EastAssault", 1), "night one does not besiege the gate")
	_check(level.route_is_available("CoastalRaid", 1), "night one is an outside raid")
	_check(level.route_is_available("EastAssault", 3), "night three attacks east")
	_check(level.route_is_available("SouthAssault", 4), "night four has two fronts")
	_check(level.route_is_available("NorthAssault", 5), "night five has multiple fronts")
	_check(level.get_route("missing") == null, "unknown route is safe")
	# Every graph edge is backed by traversable geometry, including alternative roads.
	var graph: Dictionary = level.get_meta("route_graph")
	for edge in graph["edges"]:
		var start := Vector2(graph["nodes"][edge[0]][0], graph["nodes"][edge[0]][1])
		var end := Vector2(graph["nodes"][edge[1]][0], graph["nodes"][edge[1]][1])
		var passed: bool = true
		for i in range(ceili(start.distance_to(end) / 8.0) + 1):
			var p := start.move_toward(end, i * 8.0)
			if not level.is_walkable(p):
				passed = false
		_check(passed, "route graph edge " + str(edge))
	print("Yongchang map checks: %d, failures: %d; buildable cells: %d" % [checks, failures, valid_count])
	level.free()
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
