extends SceneTree
## Safe identities earn only after a real next-day mountain round trip.

class RescuedProvider extends Node:
	signal counters_changed
	var records: Array[Dictionary] = []

	func get_rescued_records() -> Array[Dictionary]:
		return records.duplicate(true)

class WoodProvider extends Node:
	var wood: Barricade

	func get_blocking_barricade(start: Vector2, finish: Vector2,
			clearance: float = 9.0) -> Barricade:
		if is_instance_valid(wood) and wood.segment_hit_fraction(start, finish, clearance) >= 0.0:
			return wood
		return null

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
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	fixture.add_child(level)
	var session := GameSession.new()
	fixture.add_child(session)
	var source := Node2D.new()
	source.position = Vector2(112,272)
	fixture.add_child(source)
	var provider := RescuedProvider.new()
	provider.records = [{"worker_id":source.get_instance_id(), "rescued_day":1,
		"villager":source, "home":source.global_position}]
	fixture.add_child(provider)
	var manager := LumberManager.new()
	fixture.add_child(manager)
	manager.set_physics_process(false)
	await physics_frame
	await physics_frame
	manager.bind(session,level,provider,fixture)
	return {"fixture":fixture, "map":level, "session":session, "source":source,
		"provider":provider, "manager":manager}


func _next_day(session: GameSession) -> void:
	session.start_night()
	session.report_night_cleared()
	session.advance_day()


func _step(manager: LumberManager, duration: float) -> void:
	var remaining := duration
	while remaining > 0.00001:
		var delta := minf(0.05, remaining)
		manager._physics_process(delta)
		remaining -= delta


func _until_state(manager: LumberManager, state: String, timeout: float = 40.0) -> bool:
	var remaining := timeout
	while remaining > 0.00001:
		var workers := manager.get_workers()
		if workers.size() == 1 and workers[0].trip_state == state:
			return true
		manager._physics_process(0.05)
		remaining -= 0.05
	return false


func _run() -> void:
	await _check_round_trip_and_daily_budget()
	await _check_overnight_and_suspension()
	await _check_blockers_and_cleanup()
	print("Lumber manager checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)


func _check_round_trip_and_daily_budget() -> void:
	var f := await _fixture()
	var manager: LumberManager = f.manager
	var session: GameSession = f.session
	_step(manager,2.0)
	_check(manager.get_workers().is_empty() and f.source.visible,
		"rescued civilians cannot work during the same day they reach the refuge")
	_next_day(session)
	var starting_materials := session.materials
	_step(manager,0.05)
	var workers := manager.get_workers()
	_check(workers.size() == 1 and not f.source.visible,
		"the next preparation sends one presentation worker while retaining the safe identity")
	if workers.is_empty():
		f.fixture.free()
		await process_frame
		return
	var worker := workers[0]
	var path := worker.get_trip_points()
	var legal := true
	for index in range(1,path.size()):
		legal = legal and TacticalNavigation.segment_clear(f.map,path[index-1],path[index],LumberWorker.CLEARANCE)
	_check(legal and path.has(Vector2(0,352)) and path.has(Vector2(-400,640))
		and path[-1].is_equal_approx(Vector2(-448,640)),
		"the cached route uses the real north wicket and collector bridge to the western mountain slope")
	_check(not worker.is_in_group("villagers") and not worker.is_in_group("damageable_villagers")
		and not worker.has_method("take_damage"),
		"work presentation never creates a second rescuable or attackable civilian")
	_check(session.materials == starting_materials,
		"dispatch and travel give no advance payment")
	_check(_until_state(manager,"fading_out") and worker.visible
		and worker.global_position.is_equal_approx(Vector2(-448,640)),
		"the worker first reaches the real mountain exit before fading out")
	_step(manager,0.2)
	_check(worker.modulate.a > 0.0 and worker.modulate.a < 1.0,
		"departure opacity fades progressively instead of snapping away")
	_check(_until_state(manager,"away") and not worker.visible and worker.away_remaining > 11.8,
		"the worker disappears only after its fade and begins the full off-map work interval")
	_step(manager,5.0)
	_check(worker.trip_state == "away" and session.materials == starting_materials,
		"time spent chopping off-map does not itself grant materials")
	_check(_until_state(manager,"fading_in") and worker.carrying_lumber,
		"after chopping the worker reappears carrying a wood bundle")
	_step(manager,0.2)
	_check(worker.visible and worker.modulate.a > 0.0 and worker.modulate.a < 1.0,
		"return opacity fades in progressively at the same mountain exit")
	_step(manager,40.0)
	_check(manager.get_workers().is_empty() and f.source.visible
		and session.materials == starting_materials + 4,
		"only a complete return to the refuge grants the default four materials and restores its resident")
	_check(manager.get_counts().delivered_today == 1 and manager.get_counts().earned_today == 4,
		"the work HUD counts one actual delivered load rather than dispatches")
	_step(manager,100.0)
	_check(manager.get_workers().is_empty() and session.materials == starting_materials + 4,
		"the same civilian cannot loop for unlimited income within one day")
	_next_day(session)
	var third_day_materials := session.materials
	_step(manager,70.0)
	_check(session.materials == third_day_materials + 4 and manager.get_counts().delivered_today == 1,
		"a later day permits one fresh trip for the same rescued identity")
	f.fixture.free()
	await process_frame


func _check_overnight_and_suspension() -> void:
	var f := await _fixture()
	var manager: LumberManager = f.manager
	var session: GameSession = f.session
	_next_day(session)
	manager._physics_process(0.05)
	var worker := manager.get_workers()[0]
	var origin := worker.global_position
	manager.set_simulation_enabled(false)
	_step(manager,30.0)
	_check(worker.global_position == origin and not worker.visible,
		"H suspension freezes the same worker and hides the presentation")
	manager.set_level(f.map)
	manager.set_simulation_enabled(true)
	_check(manager.get_workers()[0] == worker and worker.visible and worker.global_position == origin,
		"map rebinding resumes the same route without resetting or duplicating work")
	var before := session.materials
	session.start_night()
	_step(manager,100.0)
	_check(worker.global_position == origin and not worker.visible and session.materials == before,
		"starting night early hides and freezes incomplete work without granting night income")
	session.report_night_cleared()
	_step(manager,100.0)
	_check(worker.global_position == origin and session.materials == before,
		"the dawn report cannot pay or advance a preparation-only work trip")
	session.advance_day()
	before = session.materials
	_step(manager,70.0)
	_check(session.materials == before + 4 and manager.get_counts().delivered_today == 1,
		"the following preparation completes the interrupted walk and work before one delivery")
	_step(manager,100.0)
	_check(session.materials == before + 4 and manager.get_workers().is_empty(),
		"a delayed former-day load consumes today's allowance instead of enabling a second trip")
	_next_day(session)
	manager._physics_process(0.05)
	worker = manager.get_workers()[0]
	origin = worker.global_position
	session.report_core_destroyed()
	_step(manager,100.0)
	_check(worker.global_position == origin and not worker.visible,
		"a finished run freezes work and prevents late delivery")
	f.fixture.free()
	await process_frame


func _check_blockers_and_cleanup() -> void:
	var f := await _fixture()
	var manager: LumberManager = f.manager
	_next_day(f.session)
	manager._physics_process(0.05)
	var worker := manager.get_workers()[0]
	var wood := Barricade.new()
	wood.position = Vector2(-16,352)
	f.fixture.add_child(wood)
	wood.set_physics_process(false)
	var provider := WoodProvider.new()
	provider.wood = wood
	f.fixture.add_child(provider)
	manager._obstacles = provider
	await physics_frame
	await physics_frame
	var before: int = f.session.materials
	_step(manager,70.0)
	_check(worker.is_blocked and worker.global_position.x > -16 and f.session.materials == before,
		"a newly built physical roadblock stops the real worker instead of being crossed for income")
	wood.take_damage(wood.health)
	await physics_frame
	await physics_frame
	_step(manager,70.0)
	_check(manager.get_workers().is_empty() and f.session.materials == before + 4,
		"clearing the road lets the same worker finish and deliver once")
	_next_day(f.session)
	manager._physics_process(0.05)
	_check(not f.source.visible and manager.get_workers().size() == 1,
		"a subsequent day's worker uses the original safe identity")
	manager.bind(f.session,f.map,f.provider,f.fixture)
	_check(f.source.visible and manager.get_workers().is_empty(),
		"rebinding clears presentation workers and restores the original resident's visibility")
	f.fixture.free()
	await process_frame
