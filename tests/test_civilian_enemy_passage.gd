extends SceneTree
## Civilians never become route obstacles; only real wood may stop an enemy.

const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")
const CIVILIAN_SCENE = preload("res://scenes/actors/villager.tscn")

class PassageWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_actual_route_overlap()
	_check_night_gate_overlap()
	print("Civilian enemy passage checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_actual_route_overlap() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := MAP_SCENE.instantiate() as YongchangGraybox
	fixture.add_child(level)
	var core := level.get_refuge_core()
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := PassageWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var gates := GateManager.new()
	fixture.add_child(gates)
	gates.set_physics_process(false)
	gates.bind(session, level, wave, fixture)
	var civilians: Array[Villager] = []
	for index in range(12):
		var civilian := CIVILIAN_SCENE.instantiate() as Villager
		fixture.add_child(civilian)
		civilian.set_physics_process(false)
		civilians.append(civilian)
	var route_count := 0
	for child in level.get_node("Routes").get_children():
		if not child is Path2D or child.get_meta("kind", "") != "enemy" \
				or not bool(child.get_meta("spawn_enabled", true)):
			continue
		var route := child as Path2D
		route_count += 1
		var enemy := RouteEnemy.new()
		fixture.add_child(enemy)
		enemy.set_physics_process(false)
		_check(enemy.configure(route, core), "%s configures its actual independent route" % route.name)
		gates.bind_enemy(enemy)
		var midpoint := route.curve.sample_baked(route.curve.get_baked_length() * 0.5)
		for civilian in civilians:
			civilian.global_position = route.to_global(midpoint)
		var limit := ceili(enemy.route_length / enemy.speed / 0.5) + 4
		for _step in range(limit):
			enemy._physics_process(0.5)
			if enemy.has_reached_endpoint:
				break
		_check(enemy.has_reached_endpoint and is_equal_approx(enemy.progress, enemy.route_length),
			"%s passes twelve overlapping tagged civilians and reaches its original endpoint" % route.name)
		var endpoint := enemy.global_position
		if route.name in ["CoastalRaid", "EastProbe"]:
			enemy._physics_process(10.0)
			_check(enemy.global_position == endpoint and core.health == core.max_health,
				"%s deliberately holds its non-core endpoint rather than being blocked by civilians" % route.name)
		enemy.free()
	_check(route_count > 0, "the regression exercises real enabled enemy routes from the compact map")
	fixture.free()


func _check_night_gate_overlap() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := MAP_SCENE.instantiate() as YongchangGraybox
	fixture.add_child(level)
	var core := level.get_refuge_core()
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := PassageWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var gates := GateManager.new()
	fixture.add_child(gates)
	gates.set_physics_process(false)
	gates.bind(session, level, wave, fixture)
	var gate := gates.get_gate("GateNorth")
	var outside := gate.global_position + Vector2(0, -80)
	var inside := gate.global_position + Vector2(0, 80)
	var route := Path2D.new()
	route.name = "NorthDoorPassage"
	route.curve = Curve2D.new()
	route.curve.add_point(outside)
	route.curve.add_point(inside)
	fixture.add_child(route)
	var civilian := CIVILIAN_SCENE.instantiate() as Villager
	fixture.add_child(civilian)
	civilian.set_physics_process(false)
	civilian.global_position = outside
	var enemy := RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(route, core)
	gates.bind_enemy(enemy)
	wave.targets.append(enemy)
	session.start_night()
	gates._physics_process(0.1)
	_check(gate.is_blocking, "a real night threat closes the actual north gate")
	enemy._physics_process(1.0)
	var stopped := enemy.global_position
	civilian.global_position = stopped
	enemy._physics_process(0.1)
	_check(gate.health == gate.max_health - enemy.core_damage and enemy.global_position == stopped,
		"an enemy overlapping a civilian at a closed gate damages the wood instead of stalling")
	for _attack in range(16):
		gates._physics_process(1.1)
		enemy._physics_process(1.1)
	enemy._physics_process(2.0)
	_check(gate.is_destroyed and enemy.has_reached_endpoint and enemy.global_position == inside,
		"the enemy breaks the real gate and continues while the waiting civilian stays in its path")
	wave.targets.clear()
	enemy.free()
	# A fresh run retains the same north-door geometry with a real temporary opening.
	session.reset_run()
	gates.bind(session, level, wave, fixture)
	gate = gates.get_gate("GateNorth")
	session.start_night()
	civilian.global_position = gate.global_position + Vector2(0, -24)
	_check(gates.request_civilian_passage(civilian, civilian.global_position,
		gate.global_position + Vector2(0, -8)) and gate.is_open,
		"a nearby civilian obtains an unthreatened real doorway opening")
	civilian.global_position = gate.global_position
	enemy = RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(route, core)
	gates.bind_enemy(enemy)
	wave.targets.append(enemy)
	gates._physics_process(0.1)
	enemy._physics_process(2.0)
	_check(enemy.has_reached_endpoint and gate.is_open and gate.health == gate.max_health,
		"an enemy shares the genuinely open doorway with its civilian occupant without body blocking")
	civilian.global_position = inside
	gates._physics_process(0.1)
	_check(not gate.is_open and gate.health == gate.max_health,
		"the occupied opening closes after clearance without trapping the enemy behind a civilian")
	fixture.free()


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
