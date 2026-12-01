extends SceneTree
## Safe civilian passages must not bypass enemy alerts or leave night gates open.

class CivilianTestWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

class CivilianTestActor extends Node2D:
	var is_dead: bool = false
	var is_rescued: bool = false

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_passages()
	print("Civilian gate checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_passages() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := YongchangGraybox.new()
	fixture.add_child(level)
	var markers := Node2D.new()
	markers.name = "Markers"
	level.add_child(markers)
	var marker := Marker2D.new()
	marker.name = "GateEast"
	marker.position = Vector2(768, 640)
	markers.add_child(marker)
	var wave := CivilianTestWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := GateManager.new()
	fixture.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session, level, wave, fixture)
	var gate := manager.get_gate("GateEast")
	var civilian := CivilianTestActor.new()
	fixture.add_child(civilian)
	civilian.position = Vector2(790, 640)
	var second := CivilianTestActor.new()
	fixture.add_child(second)
	second.position = Vector2(795, 640)
	_check(manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
		and gate.is_open and manager._civilian_passages.is_empty(),
		"daylight passage uses the already open gate without creating a night lease")
	gate.set_open(false)
	_check(manager.get_civilian_blocking_gate(Vector2(790, 640), Vector2(740, 640)) == gate
		and not gate.is_open,
		"civilian passability queries never open a gate or raise an enemy alert")
	session.start_night()
	_check(not manager.request_civilian_passage(civilian,
		Vector2(1000, 640), Vector2(740, 640)) and not gate.is_open,
		"a large distant movement cannot remotely open a closed gate")
	_check(manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
		and gate.is_open,
		"a nearby civilian opens an unthreatened night gate for a short passage")
	_check(manager.get_civilian_blocking_gate(Vector2(790, 640), Vector2(740, 640)) == null,
		"the civilian query reports the actual newly open passage")
	_check(manager.get_blocking_gate(Vector2(850, 640), Vector2(740, 640)) == null
		and gate.is_open,
		"an unthreatened active passage is a real opening rather than a civilian-only bypass")
	_check(manager.request_civilian_passage(second,
		Vector2(1200, 900), Vector2(1201, 900)),
		"movement away from a gate needs no opening lease")
	var remaining: float = manager._civilian_passages[gate.gate_id][civilian.get_instance_id()]["remaining"]
	manager.set_simulation_enabled(false)
	manager._physics_process(20.0)
	_check(gate.is_open and not gate.is_blocking
		and manager._civilian_passages[gate.gate_id][civilian.get_instance_id()]["remaining"] == remaining
		and not manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640)),
		"reference inspection freezes leases and denies new civilian movement requests")
	manager.set_simulation_enabled(true)
	manager._physics_process(0.1)
	_check(gate.is_open, "the same passage resumes with its remaining lease after reference inspection")
	manager._physics_process(1.0)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"an unused lease expires and recloses its night gate")
	manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
	civilian.position = gate.position
	manager._physics_process(2.0)
	_check(gate.is_open, "lease timeout never closes a gate on a civilian already in its doorway")
	var enemy := RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.position = Vector2(850, 640)
	wave.targets.append(enemy)
	manager._physics_process(0.1)
	_check(gate.is_open, "an arriving threat defers closure until the doorway occupant can leave")
	_check(manager.get_blocking_gate(Vector2(850, 640), Vector2(740, 640)) == null,
		"enemies share the temporarily open doorway while civilians are still inside it")
	_check(not manager.request_civilian_passage(second, second.position, Vector2(778, 640))
		and gate.is_open,
		"an enemy alert denies a new arrival while preserving an existing occupant's escape")
	_check(manager.request_civilian_passage(civilian, civilian.position, Vector2(740, 640)),
		"the already protected occupant may leave the gate under threat")
	civilian.position = Vector2(740, 640)
	manager._physics_process(0.01)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"the threatened gate closes immediately after the last civilian clears its doorway")
	second.position = Vector2(784, 640)
	_check(not manager.request_civilian_passage(second, second.position, Vector2(780, 640))
		and not gate.is_open,
		"waiting exactly at the expanded collision boundary cannot masquerade as an occupant")
	wave.targets.clear()
	enemy.free()
	civilian.position = Vector2(790, 640)
	second.position = Vector2(795, 640)
	manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
	manager.request_civilian_passage(second, second.position, Vector2(778, 640))
	civilian.position = gate.position
	manager._physics_process(0.05)
	civilian.position = Vector2(740, 640)
	manager.release_civilian_passage(civilian)
	_check(gate.is_open,
		"releasing the first traveller preserves a second civilian's active approach")
	second.position = Vector2(740, 640)
	manager._physics_process(0.01)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"a large civilian step across the entire door releases the opening once clear")
	civilian.position = Vector2(790, 640)
	manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
	civilian.is_dead = true
	manager._physics_process(0.01)
	_check(not gate.is_open and manager._civilian_passages.is_empty()
		and not manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640)),
		"a lost civilian loses its lease and cannot request another passage")
	civilian.is_dead = false
	manager.request_civilian_passage(civilian, civilian.position, Vector2(778, 640))
	civilian.free()
	manager._physics_process(0.01)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"weak passage references discard removed civilian actors without retaining a gate opening")
	second.position = Vector2(790, 640)
	manager.request_civilian_passage(second, second.position, Vector2(778, 640))
	second.is_rescued = true
	manager._physics_process(0.01)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"a rescued civilian is excluded from active passage leases")
	second.is_rescued = false
	manager.request_civilian_passage(second, second.position, Vector2(778, 640))
	manager.release_civilian_passage(second)
	_check(not gate.is_open and manager._civilian_passages.is_empty(),
		"explicit rescue/removal cleanup recloses a now empty temporary passage")
	manager.request_civilian_passage(second, second.position, Vector2(778, 640))
	enemy = RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.position = Vector2(850, 640)
	wave.targets.append(enemy)
	_check(manager.get_blocking_gate(Vector2(850, 640), Vector2(740, 640)) == gate
		and not gate.is_open,
		"enemy movement can reclose an opening before a queued civilian enters the doorway")
	gate.take_damage(1000)
	manager._physics_process(0.01)
	_check(manager.request_civilian_passage(second, second.position, Vector2(740, 640))
		and gate.is_destroyed and manager._civilian_passages.is_empty(),
		"a destroyed gate is already passable and needs no civilian lease")
	session.report_night_cleared()
	session.advance_day()
	_check(gate.is_open and gate.is_destroyed and manager._civilian_opened_gates.is_empty(),
		"daylight clears temporary passage bookkeeping without repairing a destroyed gate")
	manager.bind(session, level, wave, fixture)
	_check(manager.get_gate("GateEast") != gate and manager._civilian_passages.is_empty()
		and manager.get_gate("GateEast").is_open,
		"rebinding reconstructs gate instances without inheriting old passage leases")
	fixture.free()


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
