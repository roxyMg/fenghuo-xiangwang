extends SceneTree
## Ordinary swordsmen must telegraph real melee, respect cover and leave by their route.

const SWORD_SCENE = preload("res://scenes/actors/enemies/sword_raider.tscn")
const ENTRY_SCENE = preload("res://scenes/dev/yongchang_map_lab.tscn")

class TargetProvider extends Node:
	var targets: Array[Node2D] = []
	var enabled: bool = true

	func get_melee_targets() -> Array[Node2D]:
		return targets.duplicate()

	func is_melee_target_available(target: Node2D) -> bool:
		if not enabled or not is_instance_valid(target) \
				or target.is_queued_for_deletion() or not targets.has(target):
			return false
		if target is Villager:
			return not target.is_dead and not target.is_hidden and not target.is_rescued
		if target is PlayerController:
			return not target.is_dead
		if target is DefenseBuilding:
			return target.is_operational
		return false

	func get_melee_target_priority(target: Node2D) -> int:
		return 0 if target is PlayerController else 1

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_windup_and_cancellation()
	await _check_targets_and_priority()
	await _check_cover_and_chase()
	await _check_gate_and_core()
	await _check_withdrawal_and_clear()
	await _check_entry_integration()
	print("Sword raider checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture(make_enemy: bool = true) -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-320, -320, 640, 640)
	fixture.add_child(map)
	var session := GameSession.new()
	fixture.add_child(session)
	session.start_night()
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(7, 6)
	map.add_child(core)
	var routes := Node2D.new()
	routes.name = "Routes"
	map.add_child(routes)
	var route := _route(PackedVector2Array([Vector2(-96, 0), Vector2(96, 0)]))
	routes.add_child(route)
	var provider := TargetProvider.new()
	fixture.add_child(provider)
	var enemy: SwordRaider = null
	if make_enemy:
		enemy = SWORD_SCENE.instantiate() as SwordRaider
		fixture.add_child(enemy)
		enemy.set_physics_process(false)
		enemy.configure(route, core)
		enemy.bind_combat_context(map, provider)
	return {"fixture":fixture, "map":map, "session":session, "core":core,
		"route":route, "provider":provider, "enemy":enemy}


func _route(points: PackedVector2Array) -> Path2D:
	var route := Path2D.new()
	route.name = "SwordTestRoute"
	route.curve = Curve2D.new()
	for point in points:
		route.curve.add_point(point)
	route.set_meta("kind", "enemy")
	route.set_meta("nights", PackedInt32Array([1]))
	return route


func _target(fixture: Dictionary, kind: String, point: Vector2) -> Node2D:
	var target: Node2D
	match kind:
		"follower":
			target = Follower.new()
		"villager":
			target = Villager.new()
		"tower":
			target = DefenseBuilding.new()
		_:
			target = PlayerController.new()
	target.position = point
	fixture.fixture.add_child(target)
	target.set_physics_process(false)
	target.call("set_simulation_enabled", false)
	fixture.provider.targets.append(target)
	return target


func _step(enemy: SwordRaider, duration: float) -> void:
	var remaining := duration
	while remaining > 0.00001 and is_instance_valid(enemy) \
			and not enemy.is_queued_for_deletion():
		var delta := minf(0.025, remaining)
		enemy._physics_process(delta)
		remaining -= delta


func _wall(map: Node2D, rect: Rect2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	collision.shape = shape
	collision.position = rect.get_center()
	body.add_child(collision)
	map.add_child(body)
	return body


func _check_windup_and_cancellation() -> void:
	var f := _fixture()
	var enemy: SwordRaider = f.enemy
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(-76, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.1)
	_check(enemy.is_winding_up and target.health == target.max_health,
		"a nearby swordsman visibly winds up before dealing any damage")
	var held_time := enemy.windup_remaining
	var held_position := enemy.global_position
	enemy.set_simulation_enabled(false)
	_step(enemy, 5.0)
	_check(enemy.windup_remaining == held_time and enemy.global_position == held_position
		and target.health == target.max_health,
		"comparison suspension freezes an in-flight attack without consuming its windup")
	enemy.set_simulation_enabled(true)
	_step(enemy, held_time + 0.05)
	_check(target.health == target.max_health - enemy.melee_damage,
		"resuming the same windup delivers exactly one configured melee hit")
	_step(enemy, 0.15)
	_check(target.health == target.max_health - enemy.melee_damage,
		"recovery prevents a second hit on subsequent frames of the same swing")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-76, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.05)
	target.position = Vector2(160, 0)
	_step(enemy, 0.6)
	_check(target.health == target.max_health,
		"leaving melee range during the tell avoids the hit rather than taking remote damage")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-76, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.05)
	target.take_damage(target.health)
	var health_events: Array[int] = []
	target.health_changed.connect(func(current: int, _maximum: int): health_events.append(current))
	_step(enemy, 1.0)
	_check(target.is_dead and health_events.is_empty(),
		"a target dying during the windup is dropped without a post-death damage event")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-76, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.05)
	enemy.take_damage(enemy.health)
	enemy._physics_process(2.0)
	_check(enemy.is_dead and target.health == target.max_health,
		"killing the swordsman during its tell cancels the pending strike")
	await process_frame
	f.fixture.free()


func _check_targets_and_priority() -> void:
	for kind in ["player", "follower", "villager", "tower"]:
		var f := _fixture()
		var enemy: SwordRaider = f.enemy
		enemy.speed = 0.0
		var target := _target(f, kind, Vector2(-76, 0))
		var initial := int(target.get("health"))
		await physics_frame
		_step(enemy, 0.65)
		_check(int(target.get("health")) == initial - enemy.melee_damage,
			"a legal single melee swing damages the actual %s health owner" % kind)
		f.fixture.free()

	var f := _fixture()
	var enemy: SwordRaider = f.enemy
	enemy.speed = 0.0
	var civilian := _target(f, "villager", Vector2(-80, 0)) as Villager
	var soldier := _target(f, "player", Vector2(-74, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.65)
	_check(soldier.health == soldier.max_health - enemy.melee_damage
		and civilian.health == civilian.max_health,
		"an ordinary swordsman engages the nearby defender ahead of a closer civilian")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	civilian = _target(f, "villager", Vector2(-76, 0)) as Villager
	civilian.bind_navigation(f.map, civilian.position)
	await physics_frame
	_step(enemy, 0.05)
	civilian.set_night_shelter(true)
	_step(enemy, 0.7)
	_check(civilian.is_hidden and civilian.health == civilian.max_health,
		"sheltering after target acquisition invalidates a pending civilian hit")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	civilian = _target(f, "villager", Vector2(-76, 0)) as Villager
	var refuge_path := _route(PackedVector2Array([Vector2(-76, 0), Vector2(-75, 0)]))
	f.fixture.add_child(refuge_path)
	civilian.configure(refuge_path, "Test", "Test village", 1)
	civilian.set_simulation_enabled(true)
	civilian.start_evacuation()
	civilian._physics_process(1.0)
	civilian.set_simulation_enabled(false)
	await physics_frame
	_step(enemy, 0.8)
	_check(civilian.is_rescued and civilian.health == civilian.max_health,
		"a civilian already settled in refuge is never eligible for melee")
	f.fixture.free()


func _check_cover_and_chase() -> void:
	var f := _fixture()
	var enemy: SwordRaider = f.enemy
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(-72, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.05)
	_wall(f.map, Rect2(-85, -40, 2, 80))
	await physics_frame
	await physics_frame
	_step(enemy, 0.7)
	_check(target.health == target.max_health,
		"a solid obstruction introduced during a windup blocks its impact")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	target = _target(f, "player", Vector2(-32, 0)) as PlayerController
	var bank_path := _route(PackedVector2Array([Vector2(-96, 0), Vector2(-96, 160)]))
	f.fixture.add_child(bank_path)
	enemy.configure(bank_path, f.core)
	_wall(f.map, Rect2(-78, -100, 32, 200))
	await physics_frame
	await physics_frame
	_step(enemy, 0.7)
	_check(enemy.global_position.x <= -87.0 and target.health == target.max_health,
		"local pursuit cannot cross a canal-width solid barrier to reach a nearby defender")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	target = _target(f, "player", Vector2(-56, 40)) as PlayerController
	await physics_frame
	var anchor := enemy.route_anchor
	var initial_progress := enemy.progress
	_step(enemy, 0.1)
	_check(enemy.global_position.distance_to(anchor) > 0.1
		and enemy.progress == initial_progress and enemy.route_anchor == anchor,
		"short pursuit leaves the road physically while retaining its exact route anchor and progress")
	var before_return := enemy.global_position
	target.position = Vector2(300, 0)
	_step(enemy, 0.025)
	_check(enemy.global_position.distance_to(before_return) <= enemy.speed * 0.025 + 0.01,
		"losing a distant target returns by movement instead of teleporting to the road")
	_step(enemy, 0.8)
	_check(absf(enemy.global_position.y) < 0.1 and enemy.progress > initial_progress,
		"after returning to the saved anchor the same independent route resumes")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	target = _target(f, "player", Vector2(-56, 40)) as PlayerController
	await physics_frame
	_step(enemy, 0.1)
	target.queue_free()
	f.provider.targets.clear()
	await process_frame
	_step(enemy, 0.8)
	_check(absf(enemy.global_position.y) < 0.1 and enemy.progress > 0.0,
		"a target freed between ticks still causes a return along the pursuit trail before advancing")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	target = _target(f, "player", Vector2(-40, 20)) as PlayerController
	await physics_frame
	var saw_chase := false
	var leash_broken := false
	for _tick in range(60):
		target.position = enemy.global_position + Vector2(64, 0)
		enemy._physics_process(0.025)
		if enemy.combat_state == "chase":
			saw_chase = true
			leash_broken = leash_broken \
				or enemy.global_position.distance_to(enemy.route_anchor) > enemy.chase_leash + 0.1
	_check(saw_chase and not leash_broken,
		"a moving bait target cannot pull a swordsman beyond the configured route leash")
	f.fixture.free()


func _check_gate_and_core() -> void:
	var f := _fixture()
	var enemy: SwordRaider = f.enemy
	var markers := Node2D.new()
	markers.name = "Markers"
	f.map.add_child(markers)
	var marker := Marker2D.new()
	marker.name = "GateEast"
	markers.add_child(marker)
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	var gates := GateManager.new()
	f.fixture.add_child(gates)
	gates.set_physics_process(false)
	gates.bind(f.session, f.map, wave, f.fixture)
	var gate := gates.get_gate("GateEast")
	gate.set_open(false)
	enemy.bind_gate_manager(gates)
	await physics_frame
	await physics_frame
	_step(enemy, 1.7)
	_check(gate.health == gate.max_health - enemy.core_damage
		and enemy.global_position.x <= -17.9,
		"the new swordsman stops at a closed gate and delivers one telegraphed siege hit")
	var blocked_progress := enemy.progress
	gate.take_damage(gate.health)
	await physics_frame
	_step(enemy, 0.8)
	_check(enemy.progress > blocked_progress and enemy.global_position.x > 0.0,
		"a destroyed gate releases the swordsman onto its original route")
	f.fixture.free()

	f = _fixture()
	enemy = f.enemy
	var core_point: Vector2 = f.map.cell_to_world(f.core.grid_cell)
	var path := _route(PackedVector2Array([Vector2(-96, 0), core_point]))
	f.fixture.add_child(path)
	enemy.configure(path, f.core)
	enemy.speed = 2000.0
	await physics_frame
	_step(enemy, 0.35)
	_check(f.core.health == f.core.max_health and enemy.has_reached_endpoint,
		"reaching the core begins the same visible tell rather than applying immediate damage")
	_step(enemy, 0.3)
	_check(f.core.health == f.core.max_health - enemy.core_damage,
		"a core-assault swordsman retains its configured eight-point siege attack")
	f.fixture.free()


func _check_withdrawal_and_clear() -> void:
	var f := _fixture()
	var enemy: SwordRaider = f.enemy
	var path := _route(PackedVector2Array([
		Vector2(-96, 0), Vector2.ZERO, Vector2(0, 80)]))
	f.fixture.add_child(path)
	enemy.configure(path, f.core)
	enemy.speed = 160.0
	enemy.endpoint_hold_duration = 0.2
	var exits: Array[int] = []
	var deaths: Array[int] = []
	enemy.withdrew.connect(func(_actor: RouteEnemy): exits.append(1))
	enemy.died.connect(func(_actor: RouteEnemy): deaths.append(1))
	await physics_frame
	_step(enemy, 1.125)
	_check(enemy.has_reached_endpoint and enemy.global_position == Vector2(0, 80),
		"a non-core raid first reaches its authored endpoint without skipping the corner")
	enemy.set_simulation_enabled(false)
	_step(enemy, 10.0)
	_check(not enemy.is_withdrawing and exits.is_empty(),
		"H suspension does not secretly consume the endpoint holding interval")
	enemy.set_simulation_enabled(true)
	_step(enemy, 0.25)
	_check(enemy.is_withdrawing and not enemy.is_queued_for_deletion(),
		"an unengaged endpoint becomes a visible withdrawal instead of an endless stationary enemy")
	var stayed_on_route := true
	for _tick in range(300):
		if enemy.is_queued_for_deletion() or not exits.is_empty():
			break
		enemy._physics_process(0.025)
		var p := enemy.global_position
		stayed_on_route = stayed_on_route and (absf(p.x) < 0.01 \
			or (absf(p.y) < 0.01 and p.x <= 0.01))
	_check(stayed_on_route and enemy.global_position.is_equal_approx(Vector2(-96, 0))
		and exits.size() == 1 and deaths.is_empty() and f.core.health == f.core.max_health,
		"withdrawal follows the reverse bends to spawn, emits once and never counts as a kill or core hit")
	await process_frame
	f.fixture.free()

	f = _fixture(false)
	var wave := WaveManager.new()
	wave.enemies_per_route = 1
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session, f.map, f.core, f.fixture)
	wave.bind_combat_targets(null, [], null)
	wave._physics_process(0.01)
	var raiders := wave.get_enemies()
	_check(raiders.size() == 1 and raiders[0] is SwordRaider,
		"the real wave prefab creates the ordinary swordsman rather than the legacy path-only actor")
	if not raiders.is_empty() and raiders[0] is SwordRaider:
		enemy = raiders[0] as SwordRaider
		enemy.set_physics_process(false)
		enemy.speed = 400.0
		enemy.endpoint_hold_duration = 0.1
		_step(enemy, 2.0)
		await process_frame
		_check(wave.living_count == 0 and wave.pending_count == 0
			and wave.withdrawn_count == 1 and f.session.phase == GameSession.Phase.DAWN
			and f.core.health == f.core.max_health,
			"a genuine unengaged raid can withdraw and clear the night without fake deaths or core damage")
	f.fixture.free()


func _check_entry_integration() -> void:
	var lab := ENTRY_SCENE.instantiate()
	root.add_child(lab)
	await process_frame
	await physics_frame
	lab.wave.set_physics_process(false)
	lab.player.set_simulation_enabled(false)
	for follower in lab.followers:
		follower.set_simulation_enabled(false)
	for battery in lab.build_manager.get_platform_batteries():
		battery.set_simulation_enabled(false)
	lab.session.start_night()
	var hidden_civilian: Villager = null
	for civilian: Villager in lab.evacuation_manager.get_villagers():
		if civilian.is_hidden:
			hidden_civilian = civilian
			break
	_check(hidden_civilian != null and not lab.wave.is_melee_target_available(hidden_civilian),
		"the real provider rejects a sheltered civilian without searching an incompatible typed building array")
	lab.wave._physics_process(0.01)
	var enemies: Array[RouteEnemy] = lab.wave.get_enemies()
	_check(not enemies.is_empty() and enemies[0] is SwordRaider,
		"F5 binds its real first-night wave to the new enemy scene")
	if not enemies.is_empty() and enemies[0] is SwordRaider:
		var enemy := enemies[0] as SwordRaider
		enemy.set_physics_process(false)
		lab.player.global_position = enemy.global_position + Vector2(20, 0)
		var initial_health: int = lab.player.health
		await physics_frame
		_step(enemy, 0.65)
		_check(lab.player.health == initial_health - enemy.melee_damage,
			"the production provider connects a real nearby player to an actual enemy melee hit")
		var before: Vector2 = enemy.global_position
		var before_health: int = lab.player.health
		var before_timer: float = enemy.windup_remaining
		lab.reference_check.button_pressed = true
		await process_frame
		enemy._physics_process(10.0)
		_check(enemy.global_position == before and lab.player.health == before_health
			and enemy.windup_remaining == before_timer,
			"the actual reference-map toggle freezes the same enemy and its current combat action")
		lab.reference_check.button_pressed = false
		await process_frame
		_step(enemy, 1.5)
		_check(lab.player.health < before_health,
			"returning from H rebinds navigation and resumes the retained combat target")
	lab.free()


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)
