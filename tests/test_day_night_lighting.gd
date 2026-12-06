extends SceneTree
## Visual time follows the real session without owning gameplay or UI state.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	holder.add_child(level)
	await physics_frame
	await physics_frame
	var session := GameSession.new()
	holder.add_child(session)
	var core := level.get_refuge_core()
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, holder)
	var manager := BuildManager.new()
	holder.add_child(manager)
	manager.bind(session, level, core, wave, holder)
	for battery in manager.get_platform_batteries():
		battery.set_physics_process(false)
	var tint := CanvasModulate.new()
	holder.add_child(tint)
	var camera := Camera2D.new()
	holder.add_child(camera)
	camera.global_position = core.global_position
	camera.force_update_scroll()
	var lighting := DayNightLighting.new()
	holder.add_child(lighting)
	lighting.bind(session, tint, level, manager, core, camera)
	lighting.set_process(false)
	var interface := CanvasLayer.new()
	holder.add_child(interface)
	var panel := Control.new()
	interface.add_child(panel)
	return {"holder":holder, "level":level, "session":session, "core":core,
		"wave":wave, "manager":manager, "tint":tint, "camera":camera,
		"lighting":lighting, "panel":panel}


func _run() -> void:
	await _check_transitions()
	await _check_sources_and_rebinding()
	print("Day/night lighting checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_transitions() -> void:
	var f := await _fixture()
	var session: GameSession = f.session
	var tint: CanvasModulate = f.tint
	var lighting: DayNightLighting = f.lighting
	var duration := lighting.transition_seconds
	var panel: Control = f.panel
	var panel_color := panel.modulate
	var phase_events: Array[int] = []
	var material_events: Array[int] = []
	session.phase_changed.connect(func(phase: int, _day: int): phase_events.append(phase))
	session.materials_changed.connect(func(amount: int): material_events.append(amount))
	var initial_rules := [session.rules.initial_materials, session.rules.daily_materials,
		session.rules.total_nights]
	var initial_income := session.rules.daily_materials
	_check(tint.color.is_equal_approx(Color.WHITE) and is_zero_approx(lighting.night_amount)
		and not lighting.is_transitioning, "a newly bound preparation starts immediately in daylight")

	session.start_night()
	_check(tint.color.is_equal_approx(Color.WHITE) and lighting.is_transitioning
		and lighting.get_ambient_target().is_equal_approx(DayNightLighting.NIGHT_COLOR),
		"night changes the destination without snapping the current world color")
	lighting._process(duration * 0.35)
	_check(tint.color.r > tint.color.b and not tint.color.is_equal_approx(Color.WHITE)
		and lighting.night_amount > 0.0 and lighting.night_amount < 1.0
		and lighting.is_transitioning, "sunset passes through warm twilight while lamps fade in")
	lighting._process(duration)
	_check(tint.color.is_equal_approx(DayNightLighting.NIGHT_COLOR)
		and tint.color.b > tint.color.r and is_equal_approx(lighting.night_amount, 1.0)
		and not lighting.is_transitioning, "a completed transition reaches cool night and full lamp brightness")
	_check(_all_lamps_at(lighting, 1.0) and lighting.get_local_light_count() > 0
		and lighting.get_local_light_count() <= 12
		and _active_lights(lighting) == lighting.get_local_light_count(),
		"all lamp sources glow while at most twelve real local lights are enabled")
	_check(panel.get_canvas() != tint.get_canvas() and panel.modulate == panel_color,
		"world ambient light leaves the separate interface canvas unchanged")

	session.report_night_cleared()
	var held_color := tint.color
	var held_amount := lighting.night_amount
	var held_energy := lighting.get_lamps()[0].point_light.energy
	paused = true
	lighting._process(duration)
	_check(tint.color == held_color and lighting.night_amount == held_amount
		and lighting.get_lamps()[0].point_light.energy == held_energy,
		"tree pause freezes ambient transition and local lamp animation")
	paused = false
	lighting.set_simulation_enabled(false)
	var reference := YongchangGraybox.new()
	reference.layout_kind = "historical"
	f.holder.add_child(reference)
	lighting.set_level(reference)
	lighting._process(duration)
	_check(tint.color == held_color and lighting.night_amount == held_amount
		and lighting.get_lamps().is_empty(),
		"reference comparison removes compact-map lamps without consuming transition time")
	lighting.set_level(f.level)
	lighting.set_simulation_enabled(true)
	_check(tint.color == held_color and lighting.night_amount == held_amount
		and lighting.get_lamps().size() == 39,
		"leaving reference comparison restores one set of lamps at the held lighting state")
	_check(lighting.get_ambient_target().is_equal_approx(DayNightLighting.DAWN_COLOR)
		and lighting.is_transitioning, "clearing a night requests a gradual warm dawn")
	lighting._process(duration)
	_check(tint.color.is_equal_approx(DayNightLighting.DAWN_COLOR)
		and is_zero_approx(lighting.night_amount) and _all_lamps_at(lighting, 0.0)
		and lighting.get_local_light_count() == 0,
		"dawn fades every lamp out and reaches its warm ambient destination")
	session.advance_day()
	lighting._process(duration)
	_check(tint.color.is_equal_approx(Color.WHITE) and not lighting.is_transitioning,
		"the next preparation returns smoothly to neutral daylight")

	session.start_night()
	lighting._process(duration * 0.3)
	held_color = tint.color
	held_amount = lighting.night_amount
	session.report_night_cleared()
	_check(tint.color == held_color and lighting.night_amount == held_amount
		and lighting.get_ambient_target().is_equal_approx(DayNightLighting.DAWN_COLOR),
		"an early clear reverses the transition from its current value without a flash")
	lighting._process(duration * 0.1)
	held_color = tint.color
	held_amount = lighting.night_amount
	held_energy = lighting.get_lamps()[0].point_light.energy
	session.report_core_destroyed()
	lighting._process(duration * 2.0)
	_check(tint.color == held_color and lighting.night_amount == held_amount
		and lighting.get_lamps()[0].point_light.energy == held_energy,
		"finishing during a transition preserves the result-screen atmosphere and lamp frame")
	_check(session.phase == GameSession.Phase.FINISHED and session.day == 2
		and session.materials == 24 + initial_income and material_events == [24 + initial_income]
		and phase_events == [GameSession.Phase.NIGHT, GameSession.Phase.DAWN,
			GameSession.Phase.PREPARATION, GameSession.Phase.NIGHT,
			GameSession.Phase.DAWN, GameSession.Phase.FINISHED]
		and [session.rules.initial_materials, session.rules.daily_materials,
			session.rules.total_nights] == initial_rules,
		"advancing visual time neither writes session resources nor emits extra gameplay changes")
	f.holder.free()


func _check_sources_and_rebinding() -> void:
	var f := await _fixture()
	var lighting: DayNightLighting = f.lighting
	var session: GameSession = f.session
	var manager: BuildManager = f.manager
	var tint: CanvasModulate = f.tint
	var static_count := lighting.get_lamps().size()
	_check(tint.color.is_equal_approx(Color.WHITE) and is_zero_approx(lighting.night_amount),
		"a fresh run does not inherit the previous run's frozen night")
	_check(static_count == 39 and _all_lamps_at(lighting, 0.0)
		and lighting.get_local_light_count() == 0,
		"the compact map registers twelve platforms and all twenty-seven painted building lamps")
	var inner_houses: Array[String] = ["InnerEastLaneNorth", "InnerEastLaneSouth",
		"InnerEastCentral", "InnerWestCentral", "InnerSouthWest", "InnerSouthEast"]
	var registered_inner_houses: Array[String] = []
	for lamp in lighting.get_lamps():
		if lamp.lamp_kind == "house" and str(lamp.name) in inner_houses:
			registered_inner_houses.append(str(lamp.name))
	_check(registered_inner_houses.size() == inner_houses.size(),
		"all six painted inner-city houses have their own named window lamp")
	var placed := manager.try_place(Vector2i(36, 28), "signal")
	var relay := manager.get_building_at(Vector2i(36, 28))
	_check(placed and relay != null and lighting.get_lamps().size() == static_count + 1
		and _lamp_count(lighting, "beacon") == 1,
		"placing a real signal tower registers one night beacon through the network event")
	if relay != null:
		var connected_before: bool = relay.is_connected
		var range_before: float = relay.effective_range
		var interval_before: float = relay.effective_interval
		session.start_night()
		lighting._process(lighting.transition_seconds)
		_check(_all_lamps_at(lighting, 1.0) and relay.is_connected == connected_before
			and relay.effective_range == range_before and relay.effective_interval == interval_before,
			"a lit beacon preserves the signal tower's connectivity and combat properties")
		relay.take_damage(10000)
		_check(lighting.get_lamps().size() == static_count and _lamp_count(lighting, "beacon") == 0,
			"destroying the signal tower removes its lamp immediately")
	else:
		_check(false, "a lit beacon preserves the signal tower's connectivity and combat properties")
		_check(false, "destroying the signal tower removes its lamp immediately")

	lighting.bind(session, tint, f.level, manager, f.core, f.camera)
	lighting.bind(session, tint, f.level, manager, f.core, f.camera)
	var controller_id := lighting.get_instance_id()
	_check(lighting.get_lamps().size() == static_count
		and _connections_to(session, "phase_changed", controller_id) == 1
		and _connections_to(manager, "network_changed", controller_id) == 1,
		"repeated binding creates neither duplicate lamp sources nor duplicate subscriptions")
	var other := await _fixture()
	var replacement: DayNightLighting = other.lighting
	replacement.free()
	lighting.bind(other.session, other.tint, other.level, other.manager, other.core, other.camera)
	var new_count := lighting.get_lamps().size()
	session.report_night_cleared()
	manager.network_changed.emit()
	_check(_connections_to(session, "phase_changed", controller_id) == 0
		and _connections_to(manager, "network_changed", controller_id) == 0
		and lighting.get_lamps().size() == new_count
		and lighting.get_ambient_target().is_equal_approx(Color.WHITE),
		"rebinding ignores events from the old session and old build manager")
	other.session.start_night()
	lighting._process(lighting.transition_seconds)
	_check(other.tint.color.is_equal_approx(DayNightLighting.NIGHT_COLOR)
		and lighting.get_lamps().size() == new_count,
		"the replacement session still drives the rebound controller and its map lamps")
	lighting.free()
	_check(_connections_to(other.session, "phase_changed", controller_id) == 0
		and _connections_to(other.manager, "network_changed", controller_id) == 0,
		"freeing the controller removes its external session and network subscriptions")
	f.holder.free()
	other.holder.free()


func _all_lamps_at(lighting: DayNightLighting, amount: float) -> bool:
	var lamps := lighting.get_lamps()
	if lamps.is_empty():
		return false
	for lamp in lamps:
		if not is_instance_valid(lamp.point_light) or not is_equal_approx(lamp.night_amount, amount):
			return false
	return true


func _active_lights(lighting: DayNightLighting) -> int:
	var count := 0
	for lamp in lighting.get_lamps():
		if lamp.point_light.enabled:
			count += 1
	return count


func _lamp_count(lighting: DayNightLighting, kind: String) -> int:
	var count := 0
	for lamp in lighting.get_lamps():
		if lamp.lamp_kind == kind:
			count += 1
	return count


func _connections_to(source: Object, signal_name: String, target_id: int) -> int:
	var count := 0
	for connection in source.get_signal_connection_list(signal_name):
		var callback: Callable = connection.callable
		if callback.get_object_id() == target_id:
			count += 1
	return count
