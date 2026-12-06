extends SceneTree

const SessionScript = preload("res://scripts/core/game_session.gd")
const RefugeScript = preload("res://scripts/levels/refuge_core.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := SessionScript.new()
	root.add_child(session)
	_check(session.day == 1 and session.materials == 24, "first day starts with initial materials")
	_check(not session.advance_day(), "cannot skip daytime")
	_check(not session.report_night_cleared(), "cannot clear a night before it begins")
	_check(not session.try_spend_materials(-2), "negative spending cannot mint materials")
	_check(not session.try_spend_materials(25), "overspending is refused")
	_check(session.try_spend_materials(3) and session.materials == 21, "valid spending is deducted once")
	_check(session.start_night(), "night starts")
	_check(not session.start_night(), "night cannot start twice")
	_check(session.report_night_cleared(), "cleared night enters dawn")
	_check(not session.try_spend_materials(1), "settlement cannot spend materials")
	_check(session.advance_day(), "dawn advances")
	_check(session.day == 2 and session.materials == 33, "daily income is paid once")
	_check(not session.advance_day() and session.materials == 33, "repeated settlement cannot duplicate income")
	for night in range(2, 6):
		_check(session.start_night(), "night %d starts" % night)
		_check(session.report_night_cleared(), "night %d clears" % night)
		_check(session.advance_day(), "night %d settles" % night)
	_check(session.phase == SessionScript.Phase.FINISHED and session.day == 5, "fifth night ends the flow")
	_check(not session.start_night() and not session.advance_day(), "finished flow cannot advance")
	_check(session.failure_reason.is_empty() and not session.report_core_destroyed(),
		"normal fifth-night completion has no failure reason and cannot be overwritten")
	session.reset_run()
	_check(session.day == 1 and session.materials == 24 and session.phase == SessionScript.Phase.PREPARATION, "restart clears run state")
	_check_refuge_loss(session)
	_check_lumber_income(session)
	session.free()
	print("GameSession checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_refuge_loss(session: GameSession) -> void:
	var core := RefugeScript.new()
	root.add_child(core)
	var health_events: Array[Vector2i] = []
	var destruction_events: Array[bool] = []
	var finished_events: Array[int] = []
	core.health_changed.connect(func(current: int, maximum: int):
		health_events.append(Vector2i(current, maximum)))
	core.destroyed.connect(func():
		destruction_events.append(true)
		session.report_core_destroyed())
	session.phase_changed.connect(func(phase: int, day: int):
		if phase == SessionScript.Phase.FINISHED:
			finished_events.append(day))
	_check(core.health == core.max_health and core.is_operational and not core.is_destroyed,
		"the refuge starts operational with one full durability pool")
	_check(not core.take_damage(0) and not core.take_damage(-10)
		and core.health == core.max_health and health_events.is_empty(),
		"zero and negative damage cannot alter or heal the refuge")
	_check(core.take_damage(25) and core.health == 75 and core.is_operational,
		"positive damage reduces the single refuge durability pool")
	_check(health_events == [Vector2i(75, 100)] and destruction_events.is_empty(),
		"nonlethal damage only reports the durability change")
	root.remove_child(core)
	root.add_child(core)
	_check(core.health == 75 and core.is_operational,
		"reparenting a refuge for map comparison does not heal its existing damage")
	session.start_night()
	var materials_before := session.materials
	_check(core.take_damage(200) and core.health == 0 and core.is_destroyed
		and not core.is_operational, "overkill destroys the refuge and clamps durability to zero")
	_check(health_events == [Vector2i(75, 100), Vector2i(0, 100)]
		and destruction_events.size() == 1,
		"the lethal hit emits its durability change and one destruction event")
	_check(session.phase == SessionScript.Phase.FINISHED
		and session.failure_reason == SessionScript.FAILURE_CORE_DESTROYED,
		"refuge destruction immediately ends the active run as fortress loss")
	_check(not core.take_damage(1) and not session.report_core_destroyed()
		and destruction_events.size() == 1 and finished_events == [1]
		and health_events.size() == 2,
		"repeated damage and destruction reports cannot settle the same loss twice")
	_check(not session.start_night() and not session.report_night_cleared()
		and not session.advance_day() and not session.try_spend_materials(1)
		and session.day == 1 and session.materials == materials_before,
		"a lost run cannot clear, advance, spend or grant daily income")
	session.reset_run()
	_check(session.failure_reason.is_empty() and session.day == 1
		and session.phase == SessionScript.Phase.PREPARATION and session.materials == 24,
		"reset removes the old loss reason and restores session state")
	core.free()
	var fresh_core := RefugeScript.new()
	root.add_child(fresh_core)
	_check(fresh_core.health == fresh_core.max_health and fresh_core.is_operational,
		"a newly created refuge has fresh durability after the old instance is removed")
	fresh_core.free()


func _check_lumber_income(session: GameSession) -> void:
	session.reset_run()
	_check(not session.grant_lumber_delivery(101,1,2), "a rescue cannot produce lumber on its rescue day")
	session.start_night()
	_check(not session.grant_lumber_delivery(101,1,2), "nighttime cannot pay a lumber return")
	session.report_night_cleared()
	session.advance_day()
	var reserve := session.materials
	_check(not session.grant_lumber_delivery(0,1,2)
		and not session.grant_lumber_delivery(101,0,2)
		and not session.grant_lumber_delivery(101,1,0),
		"invalid worker, rescue day or nonpositive lumber income is refused")
	_check(session.grant_lumber_delivery(101,1,2) and session.materials == reserve+2
		and session.lumber_income_today == 2 and session.lumber_total_income == 2,
		"a completed return from yesterday's rescued worker grants real materials once")
	_check(not session.grant_lumber_delivery(101,1,2) and session.materials == reserve+2,
		"duplicate arrival callbacks cannot pay one worker twice in a day")
	_check(not session.grant_lumber_delivery(102,2,2), "a civilian rescued this morning waits until tomorrow")
	session.set_unlimited_materials(true)
	_check(session.grant_lumber_delivery(103,1,2) and session.materials == reserve+4,
		"development unlimited spending does not discard a real lumber delivery")
	session.start_night()
	session.report_night_cleared()
	_check(not session.grant_lumber_delivery(104,1,2), "dawn settlement cannot mint an unfinished work trip")
	session.advance_day()
	_check(session.lumber_income_today == 0 and session.lumber_total_income == 4
		and session.grant_lumber_delivery(101,1,2),
		"the next day resets the daily total and permits a new trip by the same worker")
	session.report_core_destroyed()
	_check(not session.grant_lumber_delivery(105,1,2), "a finished run rejects a late lumber callback")
	session.reset_run()
	_check(session.lumber_income_today == 0 and session.lumber_total_income == 0
		and session.materials == session.rules.initial_materials,
		"reset clears lumber income and its per-worker daily ledger")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
