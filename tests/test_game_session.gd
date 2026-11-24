extends SceneTree

const SessionScript = preload("res://scripts/core/game_session.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := SessionScript.new()
	root.add_child(session)
	_check(session.day == 1 and session.materials == 12, "first day starts with initial materials")
	_check(not session.advance_day(), "cannot skip daytime")
	_check(not session.report_night_cleared(), "cannot clear a night before it begins")
	_check(not session.try_spend_materials(-2), "negative spending cannot mint materials")
	_check(not session.try_spend_materials(13), "overspending is refused")
	_check(session.try_spend_materials(3) and session.materials == 9, "valid spending is deducted once")
	_check(session.start_night(), "night starts")
	_check(not session.start_night(), "night cannot start twice")
	_check(session.report_night_cleared(), "cleared night enters dawn")
	_check(not session.try_spend_materials(1), "settlement cannot spend materials")
	_check(session.advance_day(), "dawn advances")
	_check(session.day == 2 and session.materials == 15, "daily income is paid once")
	_check(not session.advance_day() and session.materials == 15, "repeated settlement cannot duplicate income")
	for night in range(2, 6):
		_check(session.start_night(), "night %d starts" % night)
		_check(session.report_night_cleared(), "night %d clears" % night)
		_check(session.advance_day(), "night %d settles" % night)
	_check(session.phase == SessionScript.Phase.FINISHED and session.day == 5, "fifth night ends the flow")
	_check(not session.start_night() and not session.advance_day(), "finished flow cannot advance")
	session.reset_run()
	_check(session.day == 1 and session.materials == 12 and session.phase == SessionScript.Phase.PREPARATION, "restart clears run state")
	session.free()
	print("GameSession checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
