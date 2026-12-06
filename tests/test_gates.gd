extends SceneTree
## Gate durability, real physical blocking and enemy route continuation regressions.

class GateTestWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_runtime_gates()
	_check_enemy_health()
	print("Gate checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_runtime_gates() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := YongchangGraybox.new()
	fixture.add_child(level)
	var markers := Node2D.new()
	markers.name = "Markers"
	level.add_child(markers)
	for entry in [["GateEast", Vector2(768, 640)], ["GateNorth", Vector2(384, 0)],
			["GateSouth", Vector2(384, 1280)], ["GateWest", Vector2(0, 640)],
			["GateEastOuter", Vector2(896, 800)]]:
		var marker := Marker2D.new()
		marker.name = entry[0]
		marker.position = entry[1]
		markers.add_child(marker)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(4, 8)
	fixture.add_child(core)
	var wave := GateTestWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := GateManager.new()
	fixture.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session, level, wave, fixture)
	var all_open := manager.get_gates().size() == 5
	for gate in manager.get_gates():
		all_open = all_open and gate.is_open and gate.health == 120
	_check(all_open, "all four city gates and the barbican outer gate start open at full health")
	_check(manager.get_gate("UnknownGate") == null,
		"water sluices and the outer barbican are not silently added as extra main gates")
	var east := manager.get_gate("GateEast")
	var north := manager.get_gate("GateNorth")
	var south := manager.get_gate("GateSouth")
	var west := manager.get_gate("GateWest")
	_check(not east.take_damage(0) and not east.take_damage(-3) and east.health == 120,
		"non-positive damage never changes a gate")
	_check(session.start_night(), "the bound session enters the night")
	manager._physics_process(0.1)
	_check(east.is_open and north.is_open and south.is_open and west.is_open,
		"night alone does not close unattacked gates")
	var enemy := RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(900, 640)
	wave.targets.append(enemy)
	manager.bind_enemy(enemy)
	manager._physics_process(0.1)
	_check(not east.is_open and north.is_open and south.is_open and west.is_open,
		"only the attacked local gate closes when a real enemy enters its alert range")
	await process_frame
	await physics_frame
	var body := CharacterBody2D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 7.0
	collision.shape = shape
	body.add_child(collision)
	fixture.add_child(body)
	body.global_position = Vector2(840, 640)
	await physics_frame
	body.move_and_collide(Vector2(-160, 0))
	_check(body.global_position.x >= 782.0,
		"a real CharacterBody2D cannot pass through the closed wooden gate")
	_check(east.set_open(true), "a live gate exposes an explicit opening request")
	await process_frame
	await physics_frame
	body.global_position = Vector2(840, 640)
	body.move_and_collide(Vector2(-160, 0))
	_check(body.global_position.x < 760.0, "opening a gate actually restores physical passage")
	body.free()
	west.set_open(false)
	var first := manager.get_blocking_gate(Vector2(900, 640), Vector2(-100, 640))
	_check(first == east,
		"a long movement crosses the east gate before any later west gate")
	_check(not east.is_open, "a large crossing frame also triggers the night gate alert")
	var route := Path2D.new()
	route.name = "ThroughEastGate"
	route.curve = Curve2D.new()
	route.curve.add_point(Vector2(900, 640))
	route.curve.add_point(Vector2(640, 640))
	fixture.add_child(route)
	enemy.configure(route, core)
	enemy.speed = 100.0
	manager.bind_enemy(enemy)
	enemy._physics_process(10.0)
	var stopped := enemy.global_position
	_check(is_equal_approx(stopped.x, 786.0) and not enemy.has_reached_endpoint,
		"a large enemy step stops its whole red body outside the closed east gate")
	_check(core.health == 100 and east.health == 120,
		"reaching a closed gate does not remotely damage the core or skip an attack interval")
	enemy._physics_process(0.1)
	_check(east.health == 112 and enemy.global_position == stopped and core.health == 100,
		"a blocked enemy attacks the gate in place instead of moving through it")
	manager.set_simulation_enabled(false)
	enemy.set_simulation_enabled(false)
	var frozen_health := east.health
	enemy._physics_process(10.0)
	_check(east.health == frozen_health and enemy.global_position == stopped and not east.is_blocking,
		"reference suspension freezes enemy attacks and disables old-map gate collision")
	manager.set_simulation_enabled(true)
	enemy.set_simulation_enabled(true)
	_check(not east.is_open and east.is_blocking and east.health == frozen_health,
		"returning restores the same closed gate and durability")
	var destructions: Array[int] = []
	east.destroyed.connect(func(_gate: GateController): destructions.append(1))
	for _attack in range(14):
		enemy._physics_process(1.1)
	_check(east.is_destroyed and east.health == 0 and east.is_open and destructions == [1],
		"repeated gate attacks destroy it once and make the breach passable")
	_check(not east.take_damage(1) and not east.set_open(false) and destructions == [1],
		"a destroyed gate cannot take repeated damage or be reclosed")
	enemy._physics_process(10.0)
	_check(enemy.has_reached_endpoint and enemy.global_position.is_equal_approx(Vector2(640, 640)),
		"after breaking a gate the enemy resumes its original route without teleporting")
	north.take_damage(17)
	north.set_open(false)
	west.set_open(false)
	session.report_night_cleared()
	session.advance_day()
	_check(north.is_open and north.health == 103 and west.is_open and east.is_destroyed,
		"daytime reopens surviving gates without healing damage or resurrecting breaches")
	var old_id := east.get_instance_id()
	level.free()
	_check(manager.get_gate("GateEast").get_instance_id() == old_id and east.is_destroyed,
		"gate state survives removal of the static map that supplied its marker")
	fixture.free()


func _check_enemy_health() -> void:
	var enemy := RouteEnemy.new()
	root.add_child(enemy)
	enemy.set_physics_process(false)
	_check(not enemy.set_max_health(0) and not enemy.set_max_health(-2)
		and enemy.max_health == 12 and enemy.health == 12,
		"invalid health edits leave the live enemy unchanged")
	_check(enemy.set_max_health(24) and enemy.health == 24 and enemy.max_health == 24,
		"the enemy health tuning entry refills the new maximum when requested")
	enemy.take_damage(4)
	_check(enemy.set_max_health(30, false) and enemy.health == 20,
		"raising the maximum without refill preserves damage")
	_check(enemy.set_max_health(10, false) and enemy.health == 10,
		"lowering the maximum clamps current health")
	enemy.take_damage(100)
	_check(not enemy.set_max_health(30) and enemy.is_dead,
		"health tuning cannot resurrect a defeated enemy")
	enemy.free()


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
