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
	var batteries := manager.get_platform_batteries()
	for battery in batteries:
		battery.set_physics_process(false)
	_check(batteries.size() == 2 and manager.get_buildings().is_empty()
		and session.materials == 100,
		"fixed emplacements register without charging money or occupying ground towers")
	_check(manager.get_source_positions() == [Vector2(144, 272)],
		"binding an empty network immediately exposes the flag cell as its effective source")
	var sources := manager.get_source_positions()
	sources.clear()
	_check(manager.get_source_positions().size() == 1,
		"source queries cannot mutate the manager's network state")
	_check(not batteries[0].is_connected and not batteries[1].is_connected,
		"fixed terminals beyond six cells start in explicit fallback defense")
	_check(manager.try_place(Vector2i(12, 8), "signal"),
		"a first relay can be placed exactly eight cells from the source")
	var relay := manager.get_buildings()[0]
	relay.set_physics_process(false)
	_check(relay.is_connected and batteries[0].is_connected and not batteries[1].is_connected,
		"a real relay extends signal six cells to a fixed gun without terminal forwarding")
	_check(manager.get_source_positions().size() == 2 and manager.get_network_links().size() == 2,
		"network feedback includes both the live relay source and its fixed-terminal link")
	manager.set_simulation_enabled(false)
	_check(not batteries[0]._simulation_enabled and not relay._simulation_enabled,
		"comparison freeze suspends both purchased relays and fixed batteries")
	manager.set_simulation_enabled(true)
	_check(manager.try_place(Vector2i(20, 8), "signal") and batteries[1].is_connected,
		"a second real relay reconnects the distant fixed terminal")
	var enemy := RouteEnemy.new()
	enemy.max_health = 100
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(740, 272)
	wave._enemies.append(enemy)
	session.start_night()
	batteries[0]._physics_process(0.01)
	_check(enemy.health == 96,
		"signal connection permits a fixed gun to shoot a target beyond fallback range")
	var shot_health := enemy.health
	relay._physics_process(10.0)
	_check(enemy.health == shot_health,
		"a signal relay provides communication and never deals weapon damage")
	var full_interval := batteries[0].effective_interval
	var initial_cooldown := batteries[0]._cooldown
	relay.take_damage(1000)
	_check(not batteries[0].is_connected and not batteries[1].is_connected
		and manager.get_source_positions().size() == 1,
		"breaking the upstream relay removes downstream fixed terminals and relay sources")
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
		"replacing the upstream relay restores both fixed terminals")
	session.start_night()
	batteries[0]._physics_process(0.01)
	_check(enemy.health == shot_health - 4,
		"the restored fixed terminal actually resumes full-range fire")
	core.take_damage(1000)
	_check(manager.get_source_positions().is_empty()
		and not batteries[0].is_connected and not batteries[1].is_connected,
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
		and session.materials == 12,
		"the real compact map assembles all twelve fixed guns and retains initial resources")
	var are_positions_exact := true
	for battery in manager.get_platform_batteries():
		var marker := level.get_node("Platforms/" + battery.platform_id) as Marker2D
		are_positions_exact = are_positions_exact \
			and battery.global_position.is_equal_approx(marker.global_position)
	_check(are_positions_exact,
		"each live gun uses the baked platform's world position")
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
