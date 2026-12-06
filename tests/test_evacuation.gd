extends SceneTree
## Civilian identity, exclusive terminal states, reception and cached evacuation paths.

class ReceptionBuildings extends BuildManager:
	var records: Array[DefenseBuilding] = []

	func get_defenses() -> Array[DefenseBuilding]:
		return records.duplicate()

class PassageGates extends GateManager:
	var allow_passage: bool = true
	var releases: int = 0

	func request_civilian_passage(_civilian: Node2D, _start: Vector2, _end: Vector2) -> bool:
		return allow_passage

	func release_civilian_passage(_civilian: Node2D) -> void:
		releases += 1

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_civilian_actor()
	_check_refuge_continuation()
	_check_reception_and_counts()
	_check_terminal_and_rebind()
	print("Evacuation checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_civilian_actor() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var route := _route("Corner", PackedVector2Array([
		Vector2.ZERO, Vector2(100, 0), Vector2(100, 100)]))
	route.position = Vector2(44, 172)
	fixture.add_child(route)
	var gates := PassageGates.new()
	fixture.add_child(gates)
	var civilian := Villager.new()
	civilian.speed = 100.0
	fixture.add_child(civilian)
	civilian.set_physics_process(false)
	_check(civilian.configure(route, "North", "北村", 1),
		"a civilian copies a valid world-space evacuation route")
	civilian.bind_gate_manager(gates)
	_check(civilian.global_position == Vector2(44, 172)
		and civilian.is_in_group("villagers") and civilian.is_in_group("damageable_villagers")
		and civilian.faction == "civilian" and civilian.target_tag == "villager",
		"civilian targeting is distinct from military allies and starts damageable")
	_check(not civilian.configure(route, "Other", "Other", 0) and civilian.village_id == "North",
		"a repeated configure cannot replace identity or resurrect an existing civilian")
	_check(civilian.start_evacuation(0.2) and not civilian.start_evacuation(),
		"a village member starts exactly once with its assigned departure delay")
	civilian._physics_process(0.1)
	_check(civilian.progress == 0.0, "the civilian respects its departure delay")
	civilian._physics_process(1.6)
	_check(civilian.global_position.is_equal_approx(Vector2(144, 222)),
		"large physics steps follow the corner instead of cutting diagonally")
	var frozen := civilian.global_position
	civilian.set_simulation_enabled(false)
	civilian._physics_process(100.0)
	_check(civilian.global_position == frozen and not civilian.is_rescued,
		"reference suspension preserves the civilian's route position")
	civilian.set_simulation_enabled(true)
	gates.allow_passage = false
	civilian._physics_process(0.2)
	_check(civilian.is_waiting_at_gate and civilian.global_position == frozen,
		"a denied civilian gate request cannot move through a closed gate")
	var rescue_events: Array[int] = []
	var loss_events: Array[int] = []
	civilian.rescued.connect(func(_person: Villager): rescue_events.append(1))
	civilian.lost.connect(func(_person: Villager): loss_events.append(1))
	gates.allow_passage = true
	civilian._physics_process(100.0)
	civilian._physics_process(100.0)
	_check(civilian.is_rescued and rescue_events == [1] and loss_events.is_empty(),
		"safe passage resumes evacuation and settles rescue exactly once")
	_check(not civilian.is_in_group("damageable_villagers") and civilian.is_in_group("villagers")
		and not civilian.take_damage(1000) and civilian.health == civilian.max_health,
		"a rescued civilian retains identity but cannot be damaged or targeted")
	_check(gates.releases > 0, "terminal civilians release any temporary gate passage")
	var casualty := Villager.new()
	fixture.add_child(casualty)
	casualty.set_physics_process(false)
	casualty.configure(route, "South", "南村", 1)
	var deaths: Array[int] = []
	var losses: Array[int] = []
	casualty.died.connect(func(_person: Villager): deaths.append(1))
	casualty.lost.connect(func(_person: Villager): losses.append(1))
	_check(not casualty.take_damage(0) and not casualty.take_damage(-3)
		and casualty.health == casualty.max_health,
		"invalid civilian damage leaves health and terminal state unchanged")
	_check(casualty.take_damage(7) and casualty.health == casualty.max_health - 7,
		"the future raider damage interface applies ordinary non-lethal damage")
	_check(casualty.take_damage(1000) and not casualty.take_damage(1)
		and casualty.is_dead and deaths == [1] and losses == [1],
		"civilian death and loss occur once and reject subsequent damage")
	_check(not casualty.is_in_group("damageable_villagers") and casualty.is_in_group("villagers")
		and not casualty.start_evacuation(),
		"a dead civilian never starts or returns to the attackable target group")
	var cached := Villager.new()
	fixture.add_child(cached)
	cached.set_physics_process(false)
	cached.configure(route, "Cached", "Cached", 1)
	route.free()
	cached.start_evacuation()
	cached._physics_process(100.0)
	_check(cached.is_rescued, "cached global paths survive removal of the source map route")
	fixture.free()


func _check_refuge_continuation() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var outside := _route("Village", PackedVector2Array([Vector2.ZERO, Vector2(100, 0)]))
	var interior := _route("Refuge", PackedVector2Array([
		Vector2(100, 0), Vector2(100, 100), Vector2(50, 100)]))
	fixture.add_child(outside)
	fixture.add_child(interior)
	var civilian := Villager.new()
	civilian.speed = 100.0
	fixture.add_child(civilian)
	civilian.set_physics_process(false)
	_check(civilian.configure(outside, "North", "North", 1, interior, Vector2(40, 50)),
		"a village route joins its matching interior path and assigned refuge bedroll")
	outside.free()
	interior.free()
	civilian.start_evacuation()
	civilian._physics_process(1.0)
	_check(civilian.global_position.is_equal_approx(Vector2(100, 0))
		and not civilian.is_rescued and civilian.is_in_group("damageable_villagers"),
		"passing the old gate-inside endpoint does not settle rescue or remove vulnerability")
	civilian._physics_process(1.0)
	_check(civilian.global_position.is_equal_approx(Vector2(100, 100))
		and not civilian.is_rescued,
		"the interior path follows its actual corner without teleporting into the refuge")
	var arrived: Array[int] = []
	civilian.rescued.connect(func(_person: Villager): arrived.append(1))
	civilian._physics_process(100.0)
	civilian._physics_process(100.0)
	_check(civilian.global_position.is_equal_approx(Vector2(40, 50))
		and civilian.is_rescued and arrived == [1]
		and not civilian.is_in_group("damageable_villagers"),
		"only reaching the assigned refuge bedroll settles rescue once, with cached paths")
	fixture.free()


func _check_reception_and_counts() -> void:
	var setup := _fixture()
	var fixture: Node2D = setup["fixture"]
	var manager: EvacuationManager = setup["manager"]
	var player: PlayerController = setup["player"]
	var follower: PlayerController = setup["follower"]
	var buildings: ReceptionBuildings = setup["buildings"]
	var level: YongchangGraybox = setup["level"]
	var session: GameSession = setup["session"]
	var counts := manager.get_counts()
	_check(counts == {"waiting":12, "active":0, "gate_waiting":0, "road_waiting":0,
		"hidden":0, "escorting":0, "escort_waiting":0,
		"rescued":0, "lost":0, "total":12},
		"four villages start with three unreceived civilians each and no early rescue")
	_check(manager.get_village_summaries().size() == 4
		and manager.get_attackable_villagers().size() == 12,
		"all four villages and all exposed daytime civilian targets are registered")
	var initial_positions: Array[Vector2] = []
	for person in manager.get_villagers():
		if person.village_id == "Village0":
			initial_positions.append(person.global_position)
	_check(initial_positions.size() == 3 and initial_positions[0] != initial_positions[1]
		and initial_positions[1] != initial_positions[2],
		"unreceived village members occupy separate positions")
	var activations: Array[String] = []
	manager.village_activated.connect(func(id: String): activations.append(id))
	player.global_position = level.to_global(Vector2(1000, 0)) + Vector2(96, 0)
	manager.refresh_reception()
	_check(manager.waiting_count == 12 and manager.active_count == 0 and activations.is_empty(),
		"a living commander at the village cannot receive civilians during daytime")
	follower.global_position = level.to_global(Vector2(1300, 0))
	manager.refresh_reception()
	_check(manager.waiting_count == 12 and activations.is_empty(),
		"a nearby living follower cannot start daytime reception either")
	var relay := DefenseBuilding.new()
	fixture.add_child(relay)
	relay.set_physics_process(false)
	relay.tower_kind = "signal"
	relay.global_position = level.to_global(Vector2(1600, 0))
	relay.set_connected(true)
	buildings.records.append(relay)
	buildings.network_changed.emit()
	_check(manager.waiting_count == 12 and manager.rescued_count == 0 and activations.is_empty(),
		"a connected working building cannot trigger daytime reception through a network event")
	var summary := manager.get_village_summaries()
	summary[0]["activated"] = true
	counts["waiting"] = -999
	_check(not manager.get_village_summaries()[0]["activated"] and manager.waiting_count == 12,
		"HUD snapshots cannot change the population or manufacture a village activation")
	var first := manager.get_villagers()[0]
	manager.set_simulation_enabled(false)
	var before_pause := first.global_position
	first._physics_process(100.0)
	manager.refresh_reception()
	_check(manager.waiting_count == 12 and first.global_position == before_pause,
		"comparison mode freezes unreceived people without starting daytime evacuation")
	manager.set_simulation_enabled(true)
	_check(manager.waiting_count == 12 and activations.is_empty(),
		"resuming the comparison cannot re-enable obsolete daytime reception")
	player.global_position = Vector2(-1000, -1000)
	follower.global_position = Vector2(-1000, -1000)
	session.start_night()
	_check(manager.get_counts()["hidden"] == 12 and manager.get_attackable_villagers().is_empty(),
		"the night phase shelters all unreceived villagers despite the connected building")
	player.global_position = level.to_global(Vector2(1000, 0)) + Vector2(96, 0)
	manager.refresh_reception()
	_check(manager.get_counts()["escorting"] == 3 and manager.get_counts()["hidden"] == 9
		and activations == ["Village0"],
		"at night a live commander at the three-grid boundary can call one whole household")
	first._physics_process(0.3)
	_check(first.is_escorting and first.escort_leader == player and first.progress > 0.0,
		"the called civilian follows its real leader rather than starting autonomous daytime evacuation")
	follower.global_position = level.to_global(Vector2(1300, 0))
	follower.take_damage(10000)
	manager.refresh_reception()
	_check(manager.get_counts()["escorting"] == 3,
		"a fallen ally cannot call a second household out at night")
	follower.set_max_health(100, true)
	manager.refresh_reception()
	_check(manager.get_counts()["escorting"] == 6 and manager.get_counts()["hidden"] == 6,
		"a living follower receives a second village only after night begins")
	buildings.network_changed.emit()
	_check(manager.get_counts()["hidden"] == 6,
		"the remaining households stay sheltered even beside connected night buildings")
	player.global_position = Vector2(-1000, -1000)
	follower.global_position = Vector2(-1000, -1000)
	session.report_night_cleared()
	# Explicit actor starts below isolate cached-route and terminal accounting rules;
	# they are not evidence of public daytime recruitment, which was rejected above.
	for person in manager.get_villagers():
		if person.state == Villager.State.WAITING:
			person.start_evacuation()
		person._physics_process(100.0)
	var settled_positions: Array[Vector2] = []
	for person in manager.get_villagers():
		if person.global_position not in settled_positions:
			settled_positions.append(person.global_position)
	_check(settled_positions.size() == 12,
		"isolated actor routes still terminate at twelve separate refuge bedrolls")
	_check(manager.rescued_count == 12 and manager.get_attackable_villagers().is_empty()
		and manager.get_counts()["total"] == 12,
		"all twelve terminal arrivals count once and leave the target snapshot")
	for person in manager.get_villagers():
		person._physics_process(100.0)
	_check(manager.rescued_count == 12 and manager.lost_count == 0,
		"later physics updates cannot double count rescue or change survivors to losses")
	fixture.free()


func _check_terminal_and_rebind() -> void:
	var setup := _fixture()
	var fixture: Node2D = setup["fixture"]
	var manager: EvacuationManager = setup["manager"]
	var session: GameSession = setup["session"]
	var level: YongchangGraybox = setup["level"]
	var buildings: ReceptionBuildings = setup["buildings"]
	var player: PlayerController = setup["player"]
	var follower: PlayerController = setup["follower"]
	var first := manager.get_villagers()[0]
	first.take_damage(1000)
	_check(manager.lost_count == 1 and manager.waiting_count == 11
		and manager.get_attackable_villagers().size() == 11,
		"an unreceived civilian death changes only the manager's exclusive loss count")
	var removed := manager.get_villagers()[1]
	removed.free()
	_check(manager.lost_count == 2 and manager.get_counts()["total"] == 12
		and manager.get_villagers().size() == 11,
		"unexpected civilian deletion removes its live reference without erasing population history")
	session.start_night()
	session.report_night_cleared()
	session.advance_day()
	_check(manager.lost_count == 2 and manager.get_counts()["total"] == 12
		and manager.waiting_count == 10,
		"day transitions retain unreceived civilians and previous losses")
	session.report_core_destroyed()
	player.global_position = level.to_global(Vector2(1300, 0))
	manager.refresh_reception()
	_check(manager.waiting_count == 10 and manager.active_count == 0,
		"finished sessions stop receiving and do not silently mark waiting people dead")
	session.reset_run()
	player.global_position = Vector2(-1000, -1000)
	manager.bind(session, level, buildings, null, player, [follower], fixture)
	_check(manager.get_counts()["total"] == 12 and manager.waiting_count == 12
		and manager.lost_count == 0 and manager.rescued_count == 0,
		"rebinding for a new run recreates the population without old terminal records")
	_check(first.is_queued_for_deletion(), "rebinding releases the former civilian instances")
	fixture.free()


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := YongchangGraybox.new()
	level.position = Vector2(71, -43)
	level.scale = Vector2.ONE * 1.25
	fixture.add_child(level)
	var villages := Node2D.new()
	villages.name = "Villages"
	level.add_child(villages)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	var refuge_entry := Vector2(1000, 300)
	routes.add_child(_route("RefugeFromNorth", PackedVector2Array([
		refuge_entry, Vector2(1000, 500), Vector2(100, 500)])))
	var core := RefugeCore.new()
	core.name = "RefugeCore"
	level.add_child(core)
	var ground := Node2D.new()
	ground.name = "Ground"
	core.add_child(ground)
	for slot in range(12):
		var bedroll := Polygon2D.new()
		bedroll.name = "Bedroll%d" % (slot + 1)
		var centre := Vector2(84 + (slot % 2) * 32, 400 + floori(float(slot) / 2.0) * 12)
		bedroll.polygon = PackedVector2Array([
			centre + Vector2(-6, -3), centre + Vector2(6, -3),
			centre + Vector2(6, 3), centre + Vector2(-6, 3)])
		ground.add_child(bedroll)
	for index in range(4):
		var assembly := Vector2(1000 + index * 300, 0)
		var source := Node2D.new()
		source.name = "Village%d" % index
		source.set_meta("label", "Village %d" % index)
		source.set_meta("capacity", 3)
		source.set_meta("assembly", assembly)
		source.set_meta("route", "Route%d" % index)
		villages.add_child(source)
		routes.add_child(_route("Route%d" % index,
			PackedVector2Array([assembly, assembly + Vector2(0, 200), refuge_entry])))
	var buildings := ReceptionBuildings.new()
	fixture.add_child(buildings)
	var player := PlayerController.new()
	fixture.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(-1000, -1000)
	var follower := PlayerController.new()
	fixture.add_child(follower)
	follower.set_physics_process(false)
	follower.global_position = Vector2(-1000, -1000)
	var manager := EvacuationManager.new()
	fixture.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session, level, buildings, null, player, [follower], fixture)
	for civilian in manager.get_villagers():
		civilian.set_physics_process(false)
	return {"fixture":fixture, "session":session, "level":level, "buildings":buildings,
		"player":player, "follower":follower, "manager":manager}


func _route(label: String, points: PackedVector2Array) -> Path2D:
	var route := Path2D.new()
	route.name = label
	route.curve = Curve2D.new()
	route.curve.bake_interval = 8.0
	for point in points:
		route.curve.add_point(point)
	return route


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
