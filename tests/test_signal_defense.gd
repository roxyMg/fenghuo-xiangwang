extends SceneTree
## Signal feedback and fixed-terminal integration, including actual attack cadence.

class SignalTestMap extends YongchangGraybox:
	func is_buildable(cell: Vector2i) -> bool:
		return Rect2i(-30, -30, 100, 100).has_point(cell) and cell != Vector2i(4, 8)

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_signal_and_fixed_terminals()
	_check_real_map_registration()
	print("Signal defense checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_signal_and_fixed_terminals() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var level := SignalTestMap.new()
	level.layout_kind = "compact"
	level.fortress_bounds = Rect2(0, 0, 160, 320)
	fixture.add_child(level)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(4, 8)
	level.add_child(core)
	var folder := Node2D.new()
	folder.name = "Platforms"
	level.add_child(folder)
	_add_platform(folder, "First", Vector2(592, 272))
	_add_platform(folder, "Second", Vector2(784, 272))
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, core, wave, fixture)
	var fixed_batteries := manager.get_platform_batteries()
	for battery in fixed_batteries:
		battery.set_physics_process(false)
	_check(fixed_batteries.size() == 2 and manager.get_buildings().is_empty()
		and session.materials == 100,
		"fixed emplacements register without charging money or occupying ground towers")
	_check(manager.get_source_positions() == [Vector2(144, 272)],
		"binding an empty network immediately exposes the flag cell as its effective source")
	var sources := manager.get_source_positions()
	sources.clear()
	_check(manager.get_source_positions().size() == 1,
		"source queries cannot mutate the manager's network state")
	_check(manager.can_connect_at(Vector2(80, 100), "terminal")
		and not manager.can_connect_at(Vector2(161, 100), "terminal")
		and not manager.can_connect_at(Vector2(80, 100), "none")
		and manager.can_connect_at(Vector2(416, 100), "relay")
		and not manager.can_connect_at(Vector2(416.1, 100), "relay"),
		"placement previews share the live city rule and exact eight-cell exterior relay boundary")
	_check(fixed_batteries[0].is_connected and fixed_batteries[1].is_connected,
		"fixed city garrisons receive the enclosure's default signal without relay purchases")
	_check(not manager.try_place(Vector2i(2, 2), "signal") and session.materials == 100,
		"an indoor signal relay is rejected without spending because the city is supplied already")
	manager.try_place(Vector2i(18, 8), "arrow")
	manager.try_place(Vector2i(24, 8), "arrow")
	var batteries: Array[DefenseBuilding] = [manager.get_building_at(Vector2i(18, 8)),
		manager.get_building_at(Vector2i(24, 8))]
	for terminal in batteries:
		terminal.set_physics_process(false)
	_check(not batteries[0].is_connected and not batteries[1].is_connected,
		"outdoor arrow terminals start disconnected even when their city garrisons are supplied")
	_check(manager.try_place(Vector2i(12, 8), "signal"),
		"a first relay can be placed within eight cells of the city boundary")
	var relay := manager.get_building_at(Vector2i(12, 8))
	relay.set_physics_process(false)
	_check(relay.is_connected and batteries[0].is_connected and not batteries[1].is_connected,
		"a real relay extends signal six cells to a outdoor tower without terminal forwarding")
	_check(manager.get_source_positions().size() == 2 and manager.get_network_links().size() == 2,
		"network feedback includes both the live relay source and its outdoor-terminal link")
	manager.set_simulation_enabled(false)
	_check(not batteries[0]._simulation_enabled and not relay._simulation_enabled,
		"comparison freeze suspends both purchased relays and fixed batteries")
	manager.set_simulation_enabled(true)
	_check(manager.try_place(Vector2i(20, 8), "signal") and batteries[1].is_connected,
		"a second real relay reconnects the distant outdoor terminal")
	var enemy := RouteEnemy.new()
	enemy.max_health = 100
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = batteries[0].global_position + Vector2(160, 0)
	wave._enemies.append(enemy)
	session.start_night()
	batteries[0]._physics_process(0.01)
	_check(enemy.health == 96,
		"signal connection permits a outdoor tower to shoot a target beyond fallback range")
	var shot_health := enemy.health
	relay._physics_process(10.0)
	_check(enemy.health == shot_health,
		"a signal relay provides communication and never deals weapon damage")
	var full_interval := batteries[0].effective_interval
	var initial_cooldown := batteries[0]._cooldown
	relay.take_damage(1000)
	_check(not batteries[0].is_connected and not batteries[1].is_connected
		and manager.get_source_positions().size() == 1,
		"breaking the upstream relay removes downstream outdoor terminals and relay sources")
	_check(is_equal_approx(batteries[0]._cooldown,
		initial_cooldown * batteries[0].effective_interval / full_interval),
		"a signal-speed change preserves fractional progress through the current shot")
	batteries[0]._physics_process(4.0)
	_check(enemy.health == shot_health,
		"a disconnected battery cannot shoot a target beyond its reduced radius")
	session.report_night_cleared()
	session.advance_day()
	_check(manager.try_place(Vector2i(12, 8), "signal") and batteries[0].is_connected
		and batteries[1].is_connected,
		"replacing the upstream relay restores both outdoor terminals")
	session.start_night()
	batteries[0]._physics_process(0.01)
	_check(enemy.health == shot_health - 4,
		"the restored outdoor terminal actually resumes full-range fire")
	core.take_damage(1000)
	_check(manager.get_source_positions().is_empty()
		and not batteries[0].is_connected and not batteries[1].is_connected
		and not fixed_batteries[0].is_connected and not fixed_batteries[1].is_connected
		and not manager.can_connect_at(Vector2(80, 100), "terminal"),
		"core destruction removes the effective source and disconnects every terminal")
	manager.bind(session, level, core, wave, fixture)
	_check(manager.get_platform_batteries().size() == 2
		and manager.get_buildings().is_empty() and batteries[0].is_queued_for_deletion(),
		"rebinding replaces previous run defenses instead of registering duplicates")
	fixture.free()


func _check_real_map_registration() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() \
		as YongchangGraybox
	fixture.add_child(level)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, level.get_refuge_core(), wave, fixture)
	_check(manager.get_platform_batteries().size() == 12
		and manager.get_defenses().size() == 12 and manager.get_buildings().is_empty()
		and session.materials == 24,
		"the real compact map assembles all twelve outdoor towers and retains initial resources")
	var are_positions_exact := true
	for battery in manager.get_platform_batteries():
		var marker := level.get_node("Platforms/" + battery.platform_id) as Marker2D
		are_positions_exact = are_positions_exact \
			and battery.global_position.is_equal_approx(marker.global_position)
	_check(are_positions_exact,
		"each live gun uses the baked platform's world position")
	var all_connected := true
	for battery in manager.get_platform_batteries():
		all_connected = all_connected and battery.is_connected
	_check(all_connected, "all twelve city and projecting barbican batteries start fully signalled")
	_check(manager.get_city_signal_regions() == [Rect2(0, 0, 768, 1280), Rect2(768, 480, 256, 320)]
		and manager.is_in_city(Vector2(1000, 640))
		and not manager.is_in_city(Vector2(900, 900))
		and not manager.is_in_city(Vector2(900, 300)),
		"city signal covers the actual barbican without filling the exterior north or south corners")
	_check(manager.is_in_city(Vector2(768, 1280))
		and manager.is_in_city(Vector2(1024, 800)),
		"city boundary points remain part of the supplied enclosure")
	var reserve := session.materials
	_check(not manager.try_place(Vector2i(9, 8), "signal")
		and not manager.try_place(Vector2i(29, 19), "signal")
		and not manager.try_place(Vector2i(36, 28), "outpost")
		and session.materials == reserve,
		"both main-city and barbican signal purchases and the removed outpost are rejected atomically")
	_check(manager.try_place(Vector2i(36, 28), "signal")
		and manager.get_building_at(Vector2i(36, 28)).is_connected,
		"a real exterior signal relay receives from the nearby barbican boundary")
	level.position = Vector2(90, -40)
	level.rotation = 0.3
	level.scale = Vector2.ONE * 1.25
	_check(manager.is_in_city(level.to_global(Vector2(1000, 640)))
		and not manager.is_in_city(level.to_global(Vector2(900, 900))),
		"transformed maps preserve the union of city regions rather than expanding its world bounding box")
	fixture.free()


func _add_platform(parent: Node2D, label: String, position: Vector2) -> void:
	var marker := Marker2D.new()
	marker.name = label
	marker.position = position
	marker.set_meta("facing", Vector2.RIGHT)
	marker.set_meta("range", 160.0)
	marker.set_meta("half_angle_degrees", 60.0)
	marker.set_meta("label", label)
	parent.add_child(marker)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
