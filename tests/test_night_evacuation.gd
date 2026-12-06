extends SceneTree
## Sheltered civilians emerge only to living soldiers and follow their real trail.

class ReceptionBuildings extends BuildManager:
	var records: Array[DefenseBuilding] = []
	func get_defenses() -> Array[DefenseBuilding]:
		return records.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_shelter_and_real_escort()
	_check_delayed_departure_corner()
	await _check_real_map()
	print("Night evacuation checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_shelter_and_real_escort() -> void:
	var setup := _fixture()
	var manager: EvacuationManager = setup.manager
	var player: PlayerController = setup.player
	var follower: PlayerController = setup.follower
	var session: GameSession = setup.session
	var first: Villager = manager.get_villagers()[1]
	var home := first.global_position
	var relay := DefenseBuilding.new()
	setup.fixture.add_child(relay)
	relay.set_physics_process(false)
	relay.tower_kind = "signal"
	relay.global_position = home
	relay.set_connected(true)
	setup.buildings.records.append(relay)
	session.start_night()
	_check(manager.get_counts().hidden == 12 and manager.waiting_count == 0
		and manager.get_attackable_villagers().is_empty(),
		"all twelve unreceived people shelter at dusk despite connected village buildings")
	_check(first.is_hidden and not first.visible and first.is_in_group("villagers")
		and not first.is_in_group("damageable_villagers") and not first.take_damage(5),
		"a hidden villager retains identity but is neither visible nor damageable inside the house")
	player.global_position = Vector2.ZERO
	manager.refresh_reception()
	_check(manager.get_counts().escorting == 3 and manager.get_counts().hidden == 9
		and first.escort_leader == player and first.visible,
		"a nearby live commander calls only that village outside and becomes its actual escort")
	_check(first.is_in_group("damageable_villagers")
		and manager.get_attackable_villagers().size() == 3,
		"people outside regain the independent civilian attack tag")
	for person in manager.get_villagers():
		if person.village_id == "Village0":
			person._physics_process(1.0)
	_check(first.global_position.distance_to(home) < 1.0,
		"an escort standing still does not launch villagers along the old evacuation route")
	player.global_position = Vector2(100, 0)
	first._physics_process(1.0)
	_check(first.global_position.x > 20.0 and first.global_position.y == 0.0
		and first.global_position.x < player.global_position.x,
		"the civilian follows the commander's changed direction at its own speed and spacing")
	var before_turn := first.global_position
	player.global_position = Vector2(100, 100)
	first._physics_process(0.2)
	_check(first.global_position.y == 0.0 and first.global_position.x > before_turn.x,
		"a turned escort preserves the earlier trail corner instead of cutting diagonally")
	var paused := first.global_position
	manager.set_simulation_enabled(false)
	first._physics_process(10.0)
	_check(first.global_position == paused and first.escort_leader == player,
		"comparison suspension preserves trail position and escort identity")
	manager.set_simulation_enabled(true)
	player.take_damage(100000)
	first._physics_process(0.2)
	_check(first.state == Villager.State.ESCORT_WAITING and first.global_position == paused
		and not first.is_dead,
		"loss of the escort pauses the civilian safely without marking a death or rescue")
	follower.global_position = first.global_position
	manager.refresh_reception()
	_check(first.escort_leader == follower and first.state == Villager.State.ESCORTING,
		"a nearby living follower can take over an abandoned escort")
	follower.global_position += Vector2(600, 0)
	first._physics_process(0.2)
	_check(first.state == Villager.State.ESCORT_WAITING and first.global_position == paused,
		"a leader teleport never teleports or drags its civilians through the map")
	follower.global_position = first.global_position
	manager.refresh_reception()
	session.report_night_cleared()
	_check(first.state == Villager.State.EVACUATING and not first.is_escorting
		and manager.get_counts().hidden == 0,
		"dawn reconnects escorted people to the refuge route and unshelters untouched villages")
	var untouched: Villager = _people(manager, "Village1")[0]
	_check(untouched.is_working and not untouched.has_departed and manager.waiting_count == 9,
		"dawn restores untouched households to village work instead of automatically receiving them")
	first._physics_process(100.0)
	_check(first.is_rescued and manager.rescued_count == 1
		and not first.is_in_group("damageable_villagers"),
		"the day continuation still settles only at the civilian's final refuge seat")
	var sum := 0
	for key in ["waiting", "active", "gate_waiting", "road_waiting", "hidden",
			"escorting", "escort_waiting", "rescued", "lost"]:
		sum += int(manager.get_counts()[key])
	_check(sum == manager.get_counts().total,
		"hidden and escort categories remain exclusive in the population ledger")
	setup.fixture.free()


func _check_delayed_departure_corner() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var outside := _route("Outside", PackedVector2Array([Vector2.ZERO, Vector2(1000, 1000)]))
	fixture.add_child(outside)
	var person := Villager.new()
	fixture.add_child(person)
	person.set_physics_process(false)
	person.configure(outside, "Corner", "Corner", 1)
	person.set_night_shelter(true)
	var leader := PlayerController.new()
	fixture.add_child(leader)
	leader.set_physics_process(false)
	person.start_escort(leader, 0, 0.7)
	leader.global_position = Vector2(100, 0)
	person._physics_process(0.2)
	leader.global_position = Vector2(100, 100)
	person._physics_process(0.2)
	person._physics_process(0.7)
	_check(person.global_position.x > 0.0 and is_zero_approx(person.global_position.y),
		"staggered villagers record the escort's corners during departure delay")
	fixture.free()


func _check_real_map() -> void:
	var scene := load("res://scenes/dev/yongchang_map_lab.tscn") as PackedScene
	var lab := scene.instantiate() as Node2D
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await physics_frame
	lab.wave.set_physics_process(false)
	lab.player.set_physics_process(false)
	for follower in lab.followers:
		follower.set_physics_process(false)
		follower.global_position = Vector2(112, 272)
	lab.player.global_position = Vector2(112, 272)
	var manager: EvacuationManager = lab.evacuation_manager
	manager.set_physics_process(false)
	for person in manager.get_villagers():
		person.set_physics_process(false)
	await _check_day_labor(lab, manager)
	_check_salt_work_return(lab, manager)
	lab.session.start_night()
	_check(manager.get_counts().hidden == 12,
		"the actual four-village F5 world shelters its twelve unreceived civilians at night")
	var north := _people(manager, "North")
	var assembly: Vector2 = lab.level.get_node("Villages/North").get_meta("assembly")
	lab.player.global_position = lab.level.to_global(assembly)
	manager.refresh_reception()
	_check(north[0].escort_leader == lab.player and manager.get_counts().escorting == 3,
		"the actual north village can emerge from houses to its legal assembly point")
	lab.player.global_position += Vector2(0, 80)
	north[0]._physics_process(0.6)
	_check(north[0].global_position.y > lab.level.to_global(assembly).y and not north[0].is_rescued,
		"a real-map escort moves behind the commander without passing houses or counting early")
	var saved := north[0].global_position
	var identity := north[0].get_instance_id()
	lab.reference_check.button_pressed = true
	north[0]._physics_process(20.0)
	_check(north[0].global_position == saved,
		"H comparison pauses the actual nighttime escort")
	lab.reference_check.button_pressed = false
	_check(north[0].get_instance_id() == identity and north[0].escort_leader == lab.player,
		"returning from H updates navigation without replacing the escort or its leader")
	# Isolate the short final courtyard approach and let its complete path run.
	var route := _route("NearRefuge", PackedVector2Array([Vector2(112, 336), Vector2(112, 272)]))
	var continuation := _route("Interior", PackedVector2Array([Vector2(112, 272), Vector2(112, 260)]))
	lab.add_child(route)
	lab.add_child(continuation)
	var person := Villager.new()
	lab.combat_world.add_child(person)
	person.set_physics_process(false)
	person.configure(route, "Probe", "Probe", 1, continuation, Vector2(96, 208))
	person.bind_navigation(lab.level)
	person.bind_gate_manager(lab.gate_manager)
	person.bind_build_manager(lab.build_manager)
	person.set_night_shelter(true)
	lab.player.global_position = Vector2(112, 320)
	var called := person.start_escort(lab.player)
	lab.player.global_position = Vector2(112, 272)
	for step in range(100):
		person._physics_process(0.05)
	_check(called and person.is_rescued and person.global_position == Vector2(96, 208),
		"a night escort at the refuge courtyard completes its assigned bed independently")
	lab.free()


func _check_day_labor(lab: Node2D, manager: EvacuationManager) -> void:
	var everyone_working := true
	for person in manager.get_villagers():
		everyone_working = everyone_working and person.is_working \
			and person.state == Villager.State.WAITING and not person.has_departed
	_check(everyone_working and manager.waiting_count == 12,
		"the real four villages assign every unreceived civilian a valid daytime labor route")
	var moved: Dictionary = {}
	var safe_and_local := true
	for _tick in range(60):
		for person in manager.get_villagers():
			var before := person.global_position
			person._physics_process(0.1)
			if before.distance_to(person.global_position) > 0.01:
				moved[person.get_instance_id()] = true
			var village: Node2D = lab.level.get_node("Villages/" + person.village_id)
			var assembly: Vector2 = lab.level.to_global(village.get_meta("assembly"))
			safe_and_local = safe_and_local \
				and person.global_position.distance_to(assembly) <= 256.0 \
				and TacticalNavigation.segment_clear(lab.level, before, person.global_position,
					6.0, lab.gate_manager, lab.build_manager)
	_check(not moved.is_empty() and safe_and_local,
		"daytime labor really moves villagers locally without crossing houses, water or other obstacles")
	_check(manager.waiting_count == 12 and manager.rescued_count == 0,
		"ordinary daytime work never counts as departing or reaching the refuge")
	var saved: Array[Vector2] = []
	var pauses: Array[float] = []
	var clocks: Array[float] = []
	for person in manager.get_villagers():
		saved.append(person.global_position)
		pauses.append(person._labor_pause)
		clocks.append(person._labor_clock)
	lab.reference_check.button_pressed = true
	for person in manager.get_villagers():
		person._physics_process(50.0)
	var frozen := true
	for index in range(saved.size()):
		var person := manager.get_villagers()[index]
		frozen = frozen and person.global_position == saved[index] \
			and person._labor_pause == pauses[index] and person._labor_clock == clocks[index]
	_check(frozen, "H comparison freezes daytime labor movement, rest timers and work animations")
	lab.reference_check.button_pressed = false
	var restored := true
	for index in range(saved.size()):
		restored = restored and manager.get_villagers()[index].global_position == saved[index] \
			and manager.get_villagers()[index].is_working
	_check(restored and manager.get_villagers().size() == 12,
		"returning from H retains the same work positions rather than resetting or receiving villagers")
	await process_frame
	await physics_frame


func _check_salt_work_return(lab: Node2D, manager: EvacuationManager) -> void:
	var salt_workers := _people(manager, "NorthEast")
	var reached: Dictionary = {}
	var returned: Dictionary = {}
	var safe := true
	for _tick in range(500):
		for worker in salt_workers:
			var before := worker.global_position
			worker._physics_process(0.2)
			safe = safe and TacticalNavigation.segment_clear(lab.level, before,
				worker.global_position, 6.0, lab.gate_manager, lab.build_manager)
			var local_point: Vector2 = lab.level.to_local(worker.global_position)
			if local_point.x >= 1696.0:
				reached[worker.get_instance_id()] = true
			if reached.has(worker.get_instance_id()) and local_point.x < 1260.0:
				returned[worker.get_instance_id()] = true
	_check(salt_workers.size() == 3 and reached.size() == 3 and returned.size() == 3 and safe,
		"all three salt workers actually cross upstream, reach the pans and return along the same safe path")
	_check(manager.waiting_count == 12 and manager.rescued_count == 0
		and salt_workers[0].is_working and not salt_workers[0].has_departed,
		"salt-field work keeps population and evacuation bookkeeping unchanged")


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := YongchangGraybox.new()
	fixture.add_child(level)
	var villages := Node2D.new()
	villages.name = "Villages"
	level.add_child(villages)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	var entry := Vector2(1000, 1000)
	routes.add_child(_route("RefugeFromNorth", PackedVector2Array([entry, Vector2(1000, 1300)])))
	var core := RefugeCore.new()
	core.name = "RefugeCore"
	level.add_child(core)
	var ground := Node2D.new()
	ground.name = "Ground"
	core.add_child(ground)
	for slot in range(12):
		var bed := Polygon2D.new()
		bed.name = "Bedroll%d" % (slot + 1)
		var centre := Vector2(1100 + slot * 12, 1300)
		bed.polygon = PackedVector2Array([centre + Vector2(-3,-3), centre + Vector2(3,-3),
			centre + Vector2(3,3), centre + Vector2(-3,3)])
		ground.add_child(bed)
	for index in range(4):
		var source := Node2D.new()
		source.name = "Village%d" % index
		source.set_meta("capacity", 3)
		source.set_meta("assembly", Vector2(index * 300, 0))
		source.set_meta("route", "Route%d" % index)
		villages.add_child(source)
		routes.add_child(_route("Route%d" % index,
			PackedVector2Array([Vector2(index * 300, 0), entry])))
	var player := PlayerController.new()
	fixture.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(-1000, -1000)
	var follower := PlayerController.new()
	fixture.add_child(follower)
	follower.set_physics_process(false)
	follower.global_position = Vector2(-1000, -1000)
	var buildings := ReceptionBuildings.new()
	fixture.add_child(buildings)
	var manager := EvacuationManager.new()
	fixture.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session, level, buildings, null, player, [follower], fixture)
	for person in manager.get_villagers():
		person.set_physics_process(false)
	return {"fixture":fixture, "session":session, "manager":manager,
		"player":player, "follower":follower, "buildings":buildings}


func _people(manager: EvacuationManager, village: String) -> Array[Villager]:
	var result: Array[Villager] = []
	for person in manager.get_villagers():
		if person.village_id == village:
			result.append(person)
	return result


func _route(label: String, points: PackedVector2Array) -> Path2D:
	var path := Path2D.new()
	path.name = label
	path.curve = Curve2D.new()
	for point in points:
		path.curve.add_point(point)
	return path


func _check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(description)
