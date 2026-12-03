extends SceneTree
## Daytime scouting depends on connected front-line outposts and exterior route coverage.

const SCOUT_SCRIPT = preload("res://scripts/systems/scout_intel.gd")

class IntelTestMap extends YongchangGraybox:
	func is_buildable(cell: Vector2i) -> bool:
		return Rect2i(-20, -20, 80, 80).has_point(cell)

class IntelTestManager extends BuildManager:
	var records: Array[DefenseBuilding] = []

	func get_buildings() -> Array[DefenseBuilding]:
		return records.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_scouting_rules()
	_check_real_map_routes()
	print("Scout intelligence checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_scouting_rules() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := IntelTestMap.new()
	level.layout_kind = "compact"
	level.fortress_bounds = Rect2(0, 0, 320, 320)
	fixture.add_child(level)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	_add_route(routes, "EastRoad", [Vector2(1000, 400), Vector2(160, 400),
		Vector2(160, 160)], "enemy", [1])
	_add_route(routes, "SecondNight", [Vector2(1000, 400), Vector2(160, 400)], "enemy", [2])
	_add_route(routes, "InteriorTail", [Vector2(1000, -128), Vector2(160, -128),
		Vector2(160, 176), Vector2(304, 176)], "enemy", [1])
	_add_route(routes, "FarRoad", [Vector2(1000, 900), Vector2(640, 900)], "enemy", [1])
	var test_route := _add_route(routes, "CoverageOnly", [Vector2(1000, 400),
		Vector2(160, 400)], "enemy", [1])
	test_route.set_meta("spawn_enabled", false)
	_add_route(routes, "Villagers", [Vector2(1000, 400), Vector2(160, 400)], "villager", [1])
	var manager := IntelTestManager.new()
	fixture.add_child(manager)
	var intel := SCOUT_SCRIPT.new()
	intel.reconnaissance_radius = 64.0
	fixture.add_child(intel)
	var events: Array[int] = []
	intel.intel_changed.connect(func(): events.append(1))
	intel.bind(session, level, manager)
	_check(intel.get_revealed_route_ids().is_empty(), "an empty map reveals no attack routes")
	var ordinary := _add_building(fixture, manager, "signal", Vector2(368, 368), true)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(ordinary).contains("不提供"),
		"ordinary signal relays do not gain scouting merely by being forward and connected")
	var outpost := _add_building(fixture, manager, "outpost", Vector2(176, 176), true)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(outpost).contains("城外前沿"),
		"an indoor outpost cannot scout through a nearby interior route tail")
	outpost.global_position = Vector2(368, 368)
	outpost.set_connected(false)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(outpost).contains("未接通"),
		"an unconnected front-line outpost cannot return route intelligence")
	outpost.set_connected(true)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids() == ["EastRoad"],
		"a connected outpost reveals only the current night's enabled enemy route")
	_check(outpost.global_position.distance_to(Vector2(1000, 400)) > 64.0
		and intel.can_preview_route("EastRoad"),
		"scouting detects a nearby route segment even when its spawn is far away")
	_check(not intel.can_preview_route("SecondNight") and not intel.can_preview_route("CoverageOnly")
		and not intel.can_preview_route("Villagers") and not intel.can_preview_route("FarRoad"),
		"other nights, validation paths, villagers and distant routes remain hidden")
	var snapshot: Array[String] = intel.get_revealed_route_ids()
	snapshot.clear()
	_check(intel.can_preview_route("EastRoad"), "the revealed route list is a read-only snapshot")
	_check(intel.get_outpost_status(outpost).contains("1 条"),
		"the outpost reports the number of routes that it actually covers")
	outpost.global_position = Vector2(368, 464)
	manager.network_changed.emit()
	_check(intel.can_preview_route("EastRoad"), "the reconnaissance radius includes its exact boundary")
	outpost.global_position.y += 0.1
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty(), "a segment outside the radius is not revealed")
	outpost.global_position = Vector2(368, 176)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty(),
		"being near an indoor final segment does not expose an unseen exterior approach")
	outpost.global_position = Vector2(5000, 5000)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(outpost).contains("合法"),
		"out-of-map placement cannot supply intelligence")
	level.position = Vector2(90, -40)
	level.rotation = 0.3
	level.scale = Vector2.ONE * 1.25
	outpost.global_position = level.to_global(Vector2(368, 368))
	manager.network_changed.emit()
	_check(intel.can_preview_route("EastRoad"),
		"front-line bounds and coverage survive translated, rotated and scaled maps")
	intel.set_simulation_enabled(false)
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(outpost).contains("暂停"),
		"reference inspection suspends daytime intelligence")
	intel.set_simulation_enabled(true)
	_check(intel.can_preview_route("EastRoad"), "returning to gameplay recomputes the same outpost")
	outpost.set_connected(false)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty(), "breaking the signal chain immediately removes live intelligence")
	outpost.set_connected(true)
	manager.network_changed.emit()
	_check(intel.can_preview_route("EastRoad"), "restoring the signal chain restores scouting")
	outpost.health = 0
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty()
		and intel.get_outpost_status(outpost).contains("已毁"),
		"a destroyed outpost supplies no intelligence")
	outpost.health = outpost.max_health
	manager.network_changed.emit()
	var reference := IntelTestMap.new()
	reference.layout_kind = "historical"
	fixture.add_child(reference)
	intel.set_level(reference)
	_check(intel.get_revealed_route_ids().is_empty(), "reference map coordinates cannot reveal gameplay routes")
	intel.set_level(level)
	_check(intel.can_preview_route("EastRoad"), "returning to the gameplay map restores the current day")
	_check(session.phase == GameSession.Phase.PREPARATION and session.day == 1
		and session.materials == 12,
		"scouting never changes phase, night number or materials")
	session.start_night()
	_check(intel.get_revealed_route_ids().is_empty(), "night hides the daytime planning overlay")
	session.report_night_cleared()
	session.advance_day()
	_check(intel.get_revealed_route_ids() == ["SecondNight"],
		"the next preparation day recomputes routes rather than leaking the previous night")
	var replacement := IntelTestManager.new()
	fixture.add_child(replacement)
	intel.bind(session, level, replacement)
	var after_bind := events.size()
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty() and events.size() == after_bind,
		"rebinding disconnects the former network without retaining its outposts")
	fixture.free()


func _check_real_map_routes() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() \
		as YongchangGraybox
	fixture.add_child(level)
	var session := GameSession.new()
	fixture.add_child(session)
	var manager := IntelTestManager.new()
	fixture.add_child(manager)
	var intel := SCOUT_SCRIPT.new()
	fixture.add_child(intel)
	intel.bind(session, level, manager)
	var site := Vector2.ZERO
	var found := false
	var junction := level.get_route("CoastalRaid").to_global(Vector2(1248, 960))
	for cell in level.get_node("TerrainMask").get_used_cells():
		if not level.is_buildable(cell):
			continue
		var candidate := level.cell_to_world(cell)
		if not level.fortress_bounds.has_point(level.to_local(candidate)) \
				and candidate.distance_to(junction) <= 128.0:
			site = candidate
			found = true
			break
	_check(found, "the actual coast road has legal nearby front-line outpost ground")
	var outpost := _add_building(fixture, manager, "outpost", site, true)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids() == ["CoastalRaid"],
		"the real first-day outpost reveals CoastalRaid without later-night or validation paths")
	outpost.set_connected(false)
	manager.network_changed.emit()
	_check(intel.get_revealed_route_ids().is_empty(),
		"the real map's pre-night route is withdrawn when its outpost loses the signal")
	fixture.free()


func _add_building(parent: Node2D, manager: IntelTestManager, kind: String,
		position: Vector2, connected: bool) -> DefenseBuilding:
	var building := DefenseBuilding.new()
	building.tower_kind = kind
	parent.add_child(building)
	building.global_position = position
	building.set_connected(connected)
	manager.records.append(building)
	return building


func _add_route(parent: Node2D, label: String, points: Array[Vector2],
		kind: String, nights: Array[int]) -> Path2D:
	var path := Path2D.new()
	path.name = label
	path.curve = Curve2D.new()
	path.curve.bake_interval = 8.0
	for point in points:
		path.curve.add_point(point)
	path.set_meta("kind", kind)
	path.set_meta("nights", nights)
	parent.add_child(path)
	return path


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
