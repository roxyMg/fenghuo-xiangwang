extends "res://tests/test_sword_raider.gd"
## Elite swordsmen commit to a readable lunge with a real recovery opening.

const ELITE_SCENE = preload("res://scenes/actors/enemies/elite_swordsman.tscn")
const COMPACT_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")

class ObstacleProvider extends Node:
	var wood: Barricade

	func get_blocking_barricade(start: Vector2, finish: Vector2,
			clearance: float = 9.0) -> Barricade:
		if is_instance_valid(wood) and wood.segment_hit_fraction(start, finish, clearance) >= 0.0:
			return wood
		return null


func _run() -> void:
	await _check_identity_and_commitment()
	await _check_dodge_and_single_target()
	await _check_phase_freezing()
	await _check_invalid_targets()
	await _check_lunge_cover()
	await _check_route_return_and_structure()
	await _check_real_composition_and_health()
	print("Elite swordsman checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _elite_fixture() -> Dictionary:
	var fixture := _fixture(false)
	var enemy := ELITE_SCENE.instantiate() as EliteSwordsman
	fixture.fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(fixture.route, fixture.core)
	enemy.bind_combat_context(fixture.map, fixture.provider)
	fixture["enemy"] = enemy
	return fixture


func _until_phase(enemy: EliteSwordsman, phase: String) -> bool:
	for _tick in range(160):
		if enemy.attack_phase == phase:
			return true
		if enemy.is_dead or enemy.is_queued_for_deletion():
			return false
		enemy._physics_process(0.01)
	return enemy.attack_phase == phase


func _bank_route(fixture: Dictionary) -> void:
	var route := _route(PackedVector2Array([Vector2(-96, 0), Vector2(-96, 160)]))
	fixture.fixture.add_child(route)
	fixture.enemy.configure(route, fixture.core)


func _check_identity_and_commitment() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	var ordinary := SWORD_SCENE.instantiate() as SwordRaider
	f.fixture.add_child(ordinary)
	ordinary.set_physics_process(false)
	_check(elite.enemy_kind == "elite_swordsman" and elite.display_name == "善刀突击者"
		and elite.body_color != ordinary.body_color and elite.health == 24
		and ordinary.health == 12 and ordinary.enemy_kind == "sword_raider",
		"the elite has a separate identity, orange-gold colour and durability while ordinary swordsmen stay unchanged")
	var target := _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	var anchor := elite.route_anchor
	_step(elite, 0.1)
	_check(elite.attack_phase == "windup" and elite.global_position == anchor
		and target.health == target.max_health,
		"an elite visibly prepares a lunge without moving or dealing immediate damage")
	_step(elite, 0.3)
	_check(elite.attack_phase == "windup" and target.health == target.max_health,
		"the committed elite attack gives a longer readable response window than the ordinary swing")
	var entered_lunge := _until_phase(elite, "lunge")
	var before_lunge := elite.global_position
	_step(elite, 0.025)
	_check(entered_lunge and elite.global_position.distance_to(before_lunge) > 0.0
		and elite.global_position.distance_to(before_lunge) <= elite.charge_speed * 0.025 + 0.01,
		"the lunge advances by swept movement rather than teleporting to its target")
	var entered_recovery := _until_phase(elite, "recover")
	_check(entered_recovery and target.health == target.max_health - elite.melee_damage
		and elite.charge_distance <= elite.charge_max_distance + 0.01,
		"one completed capped lunge delivers exactly one configured ten-point hit")
	var resting := elite.global_position
	_step(elite, 0.3)
	var before_counterattack := elite.health
	elite.take_damage(4)
	_check(elite.attack_phase == "recover" and elite.global_position == resting
		and target.health == target.max_health - elite.melee_damage
		and elite.health == before_counterattack - 4,
		"recovery keeps the elite stationary and vulnerable without repeating its impact")
	f.fixture.free()


func _check_dodge_and_single_target() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	var original := _target(f, "player", Vector2(-36, 0)) as PlayerController
	var bystander := _target(f, "player", Vector2(-35, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	var direction := elite.locked_direction
	original.position += Vector2(0, 64)
	var recovered := _until_phase(elite, "recover")
	_check(recovered and elite.locked_direction.is_equal_approx(direction)
		and absf(elite.global_position.y) < 0.01 and original.health == original.max_health,
		"sideways movement escapes a lunge whose direction remains committed to the original tell")
	_check(bystander.health == bystander.max_health,
		"an avoided attack cannot retarget a different unit standing in the old lunge lane")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	original = _target(f, "player", Vector2(-76, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	_check(elite.attack_phase == "windup" and original.health == original.max_health,
		"even a point-blank elite strike has a tell instead of instant contact damage")
	_until_phase(elite, "recover")
	_check(original.health == original.max_health - elite.melee_damage,
		"the close-range strong cut still applies only one hit")
	f.fixture.free()


func _check_phase_freezing() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	var target := _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	var before_timer := elite.windup_remaining
	var before_direction := elite.locked_direction
	elite.set_simulation_enabled(false)
	elite.bind_combat_context(f.map, f.provider)
	_step(elite, 2.0)
	_check(elite.attack_phase == "windup" and elite.windup_remaining == before_timer
		and elite.locked_direction == before_direction,
		"H-style suspension and context rebinding retain the same elite windup and committed direction")
	elite.set_simulation_enabled(true)
	_until_phase(elite, "lunge")
	_step(elite, 0.025)
	var before_position := elite.global_position
	var before_distance := elite.charge_distance
	elite.set_simulation_enabled(false)
	_step(elite, 2.0)
	_check(elite.attack_phase == "lunge" and elite.global_position == before_position
		and elite.charge_distance == before_distance and target.health == target.max_health,
		"suspension freezes a lunge in flight without movement or hidden impact")
	elite.set_simulation_enabled(true)
	_until_phase(elite, "recover")
	var before_recovery := elite.recovery_remaining
	before_position = elite.global_position
	elite.set_simulation_enabled(false)
	_step(elite, 2.0)
	_check(elite.attack_phase == "recover" and elite.recovery_remaining == before_recovery
		and elite.global_position == before_position,
		"the counterattack opening does not expire while the map is suspended")
	f.fixture.free()


func _check_invalid_targets() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	var target := _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	elite.take_damage(elite.health)
	elite._physics_process(1.0)
	_check(elite.is_dead and target.health == target.max_health,
		"killing the elite during preparation cancels the pending lunge damage")
	await process_frame
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_until_phase(elite, "lunge")
	_step(elite, 0.025)
	var position_before_death := elite.global_position
	elite.take_damage(elite.health)
	elite._physics_process(1.0)
	_check(elite.is_dead and elite.global_position == position_before_death
		and target.health == target.max_health,
		"an elite killed in mid-lunge cannot continue moving or apply its deferred impact")
	await process_frame
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_until_phase(elite, "lunge")
	target.queue_free()
	f.provider.targets.clear()
	await process_frame
	_step(elite, 0.5)
	_check(elite.attack_phase == "none" and elite.melee_target == null,
		"a target freed during the lunge cancels its retained attack without an invalid-object reference")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	target.take_damage(target.health)
	var events: Array[int] = []
	target.health_changed.connect(func(value: int, _maximum: int): events.append(value))
	_step(elite, 1.0)
	_check(events.is_empty(), "a dead target cannot receive a delayed elite hit")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	var civilian := _target(f, "villager", Vector2(-36, 0)) as Villager
	civilian.bind_navigation(f.map, civilian.position)
	await physics_frame
	_step(elite, 0.1)
	civilian.set_night_shelter(true)
	_step(elite, 1.0)
	_check(civilian.is_hidden and civilian.health == civilian.max_health,
		"a civilian entering shelter during the tell cancels the elite's target eligibility")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	civilian = _target(f, "villager", Vector2(-36, 0)) as Villager
	await physics_frame
	_step(elite, 0.1)
	var path := _route(PackedVector2Array([Vector2(-36, 0), Vector2(-35, 0)]))
	f.fixture.add_child(path)
	civilian.configure(path, "Test", "Test village", 1)
	civilian.set_simulation_enabled(true)
	civilian.start_evacuation()
	civilian._physics_process(1.0)
	civilian.set_simulation_enabled(false)
	_step(elite, 1.0)
	_check(civilian.is_rescued and civilian.health == civilian.max_health,
		"a civilian reaching refuge before impact remains protected from the committed attack")
	f.fixture.free()


func _check_lunge_cover() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	_bank_route(f)
	var target := _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_step(elite, 0.1)
	_wall(f.map, Rect2(-72, -40, 6, 80))
	await physics_frame
	await physics_frame
	_step(elite, 1.0)
	_check(target.health == target.max_health and elite.global_position.x <= -81.0,
		"a wall introduced after preparation begins blocks both the lunge and its damage")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	_bank_route(f)
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	_wall(f.map, Rect2(-78, -100, 32, 200))
	await physics_frame
	await physics_frame
	_step(elite, 1.0)
	_check(target.health == target.max_health and elite.global_position.x <= -87.0,
		"a canal-width obstruction cannot be crossed to start or complete an elite attack")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	_bank_route(f)
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	await physics_frame
	_until_phase(elite, "lunge")
	_wall(f.map, Rect2(-72, -40, 6, 80))
	await physics_frame
	await physics_frame
	_step(elite, 0.4)
	_check(target.health == target.max_health and elite.global_position.x <= -81.0,
		"a swept lunge also respects a new obstacle appearing while it is in flight")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	_bank_route(f)
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	var markers := Node2D.new()
	markers.name = "Markers"
	f.map.add_child(markers)
	var marker := Marker2D.new()
	marker.name = "GateEast"
	marker.position = Vector2(-64, 0)
	markers.add_child(marker)
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	var gates := GateManager.new()
	f.fixture.add_child(gates)
	gates.set_physics_process(false)
	gates.bind(f.session, f.map, wave, f.fixture)
	elite.bind_gate_manager(gates)
	var gate := gates.get_gate("GateEast")
	gate.set_open(true)
	await physics_frame
	await physics_frame
	_step(elite, 0.1)
	gate.set_open(false)
	await physics_frame
	await physics_frame
	_step(elite, 0.8)
	_check(target.health == target.max_health and elite.global_position.x <= -81.0,
		"closing a real gate after the tell prevents a lunge through the door")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	_bank_route(f)
	target = _target(f, "player", Vector2(-36, 0)) as PlayerController
	var obstacles := ObstacleProvider.new()
	f.fixture.add_child(obstacles)
	elite.bind_build_manager(obstacles)
	await physics_frame
	_step(elite, 0.1)
	var wood := Barricade.new()
	wood.position = Vector2(-60, 0)
	f.fixture.add_child(wood)
	wood.set_physics_process(false)
	obstacles.wood = wood
	await physics_frame
	await physics_frame
	_step(elite, 0.8)
	_check(target.health == target.max_health and elite.global_position.x <= -82.9,
		"a real wooden obstacle blocks the committed elite strike instead of being phased through")
	f.fixture.free()


func _check_route_return_and_structure() -> void:
	var f := _elite_fixture()
	var elite: EliteSwordsman = f.enemy
	var target := _target(f, "player", Vector2(-40, 40)) as PlayerController
	await physics_frame
	var anchor := elite.route_anchor
	var progress := elite.progress
	_until_phase(elite, "recover")
	_check(elite.global_position.distance_to(anchor) > 1.0 and elite.route_anchor == anchor
		and elite.progress == progress
		and elite.global_position.distance_to(anchor) <= elite.chase_leash + 0.01,
		"lunge movement preserves its original route anchor and progress inside the pursuit leash")
	target.position = Vector2(300, 200)
	_step(elite, 2.0)
	_check(absf(elite.global_position.y) < 0.1 and elite.progress > progress,
		"after recovery and losing its target the elite follows its trail back before resuming the route")
	f.fixture.free()

	f = _elite_fixture()
	elite = f.enemy
	var core_point: Vector2 = f.map.cell_to_world(f.core.grid_cell)
	var core_path := _route(PackedVector2Array([Vector2(-96, 0), core_point]))
	f.fixture.add_child(core_path)
	elite.configure(core_path, f.core)
	elite.speed = 2000.0
	await physics_frame
	_step(elite, 0.65)
	_check(f.core.health == f.core.max_health - elite.core_damage
		and elite.core_damage == 8 and elite.charge_distance == 0.0,
		"core siege retains the ordinary eight-point structure strike instead of gaining a lunge multiplier")
	f.fixture.free()


func _check_real_composition_and_health() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := COMPACT_SCENE.instantiate() as YongchangGraybox
	fixture.add_child(level)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, level.get_refuge_core(), fixture)
	var expected_total := [3, 6, 4]
	var expected_elite := [0, 1, 1]
	var default_health := true
	var ordinary_first := true
	for night in range(1, 4):
		session.start_night()
		wave._physics_process(100.0)
		var enemies := wave.get_enemies()
		var kinds := wave.get_night_enemy_composition(night)
		_check(wave.living_count == expected_total[night - 1]
			and wave.elite_living_count == expected_elite[night - 1]
			and kinds["total"] == wave.living_count and kinds["elite"] == wave.elite_living_count,
			"night %d replaces only the configured few ordinary soldiers without increasing its wave size" % night)
		ordinary_first = ordinary_first and enemies[0].get("enemy_kind") == "sword_raider"
		for enemy in enemies:
			enemy.set_physics_process(false)
			var intended := 24 if enemy.get("enemy_kind") == "elite_swordsman" else 12
			if enemy.get("enemy_kind") == "spearman":
				intended = 22
			default_health = default_health and enemy.health == intended and enemy.max_health == intended
		for enemy in enemies:
			enemy.take_damage(enemy.health)
		session.advance_day()
	_check(default_health and ordinary_first,
		"natural mixed waves keep the first soldier ordinary and use each enemy kind's intended health")
	fixture.free()

	var f := _fixture(false)
	wave = WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session, f.map, f.core, f.fixture)
	wave._spawn_enemy(f.route, "elite_swordsman")
	var elite := wave.get_enemies()[-1] as EliteSwordsman
	elite.set_physics_process(false)
	_check(elite.health == 24, "an explicit elite spawn also uses the default type health")
	wave.set_enemy_max_health(37)
	wave._spawn_enemy(f.route)
	wave._spawn_enemy(f.route, "elite_swordsman")
	var all_overridden := true
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)
		all_overridden = all_overridden and enemy.health == 37 and enemy.max_health == 37
	_check(all_overridden,
		"the developer health control overrides existing and future ordinary and elite actors with an absolute value")
	wave.set_enemy_max_health(12)
	wave._spawn_enemy(f.route, "elite_swordsman")
	_check(wave.get_enemies()[-1].max_health == 12,
		"explicitly applying twelve hit points remains an override rather than restoring the elite default")
	f.fixture.free()

	f = _fixture(false)
	wave = WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session, f.map, f.core, f.fixture)
	wave._spawn_enemy(f.route, "elite_swordsman")
	_check(wave.get_enemies()[-1].max_health == 24,
		"a fresh run discards the developer override and restores the elite type's health")
	f.fixture.free()
