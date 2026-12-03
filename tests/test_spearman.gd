extends "res://tests/test_elite_swordsman.gd"
## Low health grants one committed spear charge, never a death-triggered attack.

const SPEAR_SCENE = preload("res://scenes/actors/enemies/spearman.tscn")


func _run() -> void:
	await _check_spear_basics()
	await _check_health_threshold_and_reset()
	await _check_charge_hit_and_dodge()
	await _check_low_health_interrupts_swing()
	await _check_spear_suspension()
	await _check_charge_target_eligibility()
	await _check_spear_obstacles()
	await _check_spear_route_return()
	await _check_spear_wave_integration()
	print("Spearman checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _spear_fixture() -> Dictionary:
	var fixture := _fixture(false)
	var enemy := SPEAR_SCENE.instantiate() as Spearman
	fixture.fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(fixture.route, fixture.core)
	enemy.bind_combat_context(fixture.map, fixture.provider)
	fixture["enemy"] = enemy
	return fixture


func _until_spear_phase(enemy: Spearman, phase: String) -> bool:
	for _tick in range(200):
		if enemy.attack_phase == phase:
			return true
		if enemy.is_dead or enemy.is_queued_for_deletion():
			return false
		enemy._physics_process(0.01)
	return enemy.attack_phase == phase


func _arm_charge(enemy: Spearman) -> void:
	enemy.take_damage(enemy.health - floori(enemy.max_health * 0.15))
	enemy._physics_process(0.01)


func _check_spear_basics() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	var ordinary := SWORD_SCENE.instantiate() as SwordRaider
	f.fixture.add_child(ordinary)
	ordinary.set_physics_process(false)
	_check(enemy.enemy_kind == "spearman" and enemy.display_name == "长枪手"
		and enemy.health == 22 and enemy.melee_damage == 8 and enemy.melee_range == 48.0
		and enemy.body_color != ordinary.body_color and ordinary.health == 12,
		"spearmen have their own coloured long-spear identity and leave ordinary soldier defaults intact")
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(-56, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.1)
	_check(enemy.is_winding_up and enemy.attack_phase == "none"
		and target.health == target.max_health and not enemy.charge_used,
		"a healthy spearman can reach forty units but still telegraphs a normal thrust")
	_step(enemy, 0.5)
	_check(target.health == target.max_health - 8 and not enemy.charge_pending
		and not enemy.charge_used and enemy.global_position == enemy.route_anchor,
		"normal long-reach attacks deal eight damage without spending or starting the low-health charge")
	f.fixture.free()


func _check_health_threshold_and_reset() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	enemy.speed = 0.0
	enemy.take_damage(18)
	_step(enemy, 0.1)
	_check(enemy.health == 4 and not enemy.charge_pending and not enemy.charge_used,
		"four hit points above the threshold does not prematurely trigger the last-fifteen-percent action")
	enemy.take_damage(1)
	_check(enemy.health == 3 and enemy.charge_pending and not enemy.charge_used
		and enemy.attack_phase == "none",
		"surviving damage to exactly fifteen percent queues a charge without moving during the damage call")
	var origin := enemy.global_position
	enemy._physics_process(0.01)
	_check(enemy.attack_phase == "windup" and enemy.charge_used and not enemy.charge_pending
		and enemy.global_position == origin and enemy.locked_direction == Vector2.RIGHT,
		"without a target the queued charge starts once toward the current route-facing direction")
	_step(enemy, 0.3)
	_check(enemy.attack_phase == "windup" and enemy.global_position == origin,
		"the desperate charge gives a stationary seven-tenths-second warning")
	var entered_lunge := _until_spear_phase(enemy, "lunge")
	enemy._physics_process(0.025)
	_check(entered_lunge and enemy.global_position.x > origin.x
		and enemy.global_position.distance_to(origin) <= 280.0 * 0.025 + 0.01,
		"the no-target forward charge advances at the configured speed rather than teleporting")
	_until_spear_phase(enemy, "recover")
	_check(is_equal_approx(enemy.charge_distance, 96.0) and enemy.route_anchor == origin
		and is_zero_approx(enemy.progress),
		"an unobstructed desperate charge caps at ninety-six units without changing the authored route progress")
	_step(enemy, 1.0)
	enemy.set_max_health(22, true)
	enemy.take_damage(19)
	_step(enemy, 0.1)
	_check(enemy.charge_used and not enemy.charge_pending and enemy.attack_phase == "none",
		"healing and losing health again cannot grant a second charge to the same living actor")
	var fresh := enemy.configure(f.route, f.core)
	_check(fresh and enemy.health == 22 and not enemy.charge_used and not enemy.charge_pending
		and enemy.attack_phase == "none",
		"a successful fresh configure resets the per-actor charge and health together")
	enemy.set_max_health(100, true)
	_check(enemy.health == 100 and not enemy.charge_pending and not enemy.charge_used,
		"applying a developer maximum-health refill never counts as low-health damage")
	enemy.take_damage(84)
	var not_early := not enemy.charge_pending
	enemy.take_damage(1)
	_check(not_early and enemy.health == 15 and enemy.charge_pending,
		"the fifteen-percent threshold follows the current developer maximum rather than a fixed three hit points")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	for _hit in range(4):
		enemy.take_damage(4)
	var above_threshold := enemy.health == 6 and not enemy.charge_pending
	enemy.take_damage(4)
	_check(above_threshold and enemy.health == 2 and enemy.charge_pending,
		"the real allied four-damage sequence leaves a living default spearman able to trigger its charge")
	f.fixture.free()

	for lethal_stage in ["fresh", "pending", "windup", "lunge"]:
		f = _spear_fixture()
		enemy = f.enemy
		if lethal_stage != "fresh":
			enemy.take_damage(19)
		if lethal_stage in ["windup", "lunge"]:
			enemy._physics_process(0.01)
		if lethal_stage == "lunge":
			_until_spear_phase(enemy, "lunge")
		var before := enemy.global_position
		enemy.take_damage(enemy.health)
		enemy._physics_process(2.0)
		_check(enemy.is_dead and enemy.attack_phase == "none" and not enemy.charge_pending
			and enemy.global_position == before,
			"lethal damage at the %s stage cannot start or continue a post-death charge" % lethal_stage)
		await process_frame
		f.fixture.free()


func _check_charge_hit_and_dodge() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	enemy.speed = 0.0
	var first := _target(f, "player", Vector2(-16, 0)) as PlayerController
	var second := _target(f, "player", Vector2(0, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.01)
	_arm_charge(enemy)
	_check(enemy.attack_phase == "windup" and first.health == first.max_health,
		"taking threshold damage interrupts pursuit with a visible charge warning and no immediate hit")
	_until_spear_phase(enemy, "lunge")
	enemy._physics_process(0.5)
	_check(enemy.attack_phase == "recover" and first.health == first.max_health - 14
		and second.health == second.max_health and enemy.charge_distance <= 96.01,
		"a large-frame swept spear charge hits the first legal unit once and stops before a second unit")
	var stopped := enemy.global_position
	_step(enemy, 0.3)
	enemy.take_damage(1)
	_check(enemy.global_position == stopped and enemy.attack_phase == "recover"
		and first.health == first.max_health - 14 and enemy.health == 2,
		"charge recovery is stationary, vulnerable to counterattack and cannot repeat its fourteen-point impact")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	first = _target(f, "player", Vector2(-16, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.01)
	_arm_charge(enemy)
	var direction := enemy.locked_direction
	first.position += Vector2(0, 64)
	_until_spear_phase(enemy, "recover")
	_check(enemy.locked_direction == direction and absf(enemy.global_position.y) < 0.01
		and first.health == first.max_health,
		"sideways dodging escapes the narrow spear lane without steering the locked charge after the player")
	f.fixture.free()


func _check_spear_suspension() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	enemy.take_damage(19)
	var original := enemy.global_position
	enemy.set_simulation_enabled(false)
	_step(enemy, 2.0)
	_check(enemy.charge_pending and not enemy.charge_used and enemy.global_position == original,
		"suspension retains an unconsumed damage-triggered charge until simulation actually resumes")
	enemy.set_simulation_enabled(true)
	enemy._physics_process(0.01)
	for phase in ["windup", "lunge", "recover"]:
		_until_spear_phase(enemy, phase)
		if phase == "lunge":
			enemy._physics_process(0.025)
		var before := [enemy.global_position, enemy.windup_remaining, enemy.charge_distance,
			enemy.recovery_remaining, enemy.locked_direction]
		enemy.set_simulation_enabled(false)
		enemy.bind_combat_context(f.map, f.provider)
		_step(enemy, 3.0)
		_check(enemy.attack_phase == phase and before == [enemy.global_position,
			enemy.windup_remaining, enemy.charge_distance, enemy.recovery_remaining,
			enemy.locked_direction],
			"H-style map rebinding freezes and preserves the same spear %s state" % phase)
		enemy.set_simulation_enabled(true)
	f.fixture.free()


func _check_low_health_interrupts_swing() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(-56, 0)) as PlayerController
	await physics_frame
	_step(enemy, 0.1)
	var normal_windup_started := enemy.is_winding_up and enemy.attack_phase == "none"
	_arm_charge(enemy)
	var replaced_windup := enemy.attack_phase == "windup" \
		and enemy.windup_remaining >= enemy.charge_windup - 0.01
	_until_spear_phase(enemy, "recover")
	_step(enemy, enemy.recovery_remaining + 0.05)
	_check(normal_windup_started and replaced_windup
		and target.health == target.max_health - enemy.charge_damage,
		"threshold damage replaces an unfinished normal thrust with one fourteen-point charge and never replays its old eight-point attack after recovery")
	f.fixture.free()


func _check_charge_target_eligibility() -> void:
	for invalidation in ["dead", "hidden", "rescued", "freed"]:
		var f := _spear_fixture()
		var enemy: Spearman = f.enemy
		enemy.speed = 0.0
		var target := _target(f, "villager" if invalidation in ["hidden", "rescued"]
			else "player", Vector2(-16, 0))
		if target is Villager:
			target.bind_navigation(f.map, target.position)
		await physics_frame
		_step(enemy, 0.01)
		_arm_charge(enemy)
		var initial_health := int(target.get("health"))
		var hits: Array[int] = []
		if invalidation == "dead":
			target.call("take_damage", initial_health)
			target.connect("health_changed", func(value: int, _maximum: int): hits.append(value))
		elif invalidation == "hidden":
			(target as Villager).set_night_shelter(true)
		elif invalidation == "rescued":
			var path := _route(PackedVector2Array([Vector2(-16, 0), Vector2(-15, 0)]))
			f.fixture.add_child(path)
			var civilian := target as Villager
			civilian.configure(path, "Test", "Test village", 1)
			civilian.set_simulation_enabled(true)
			civilian.start_evacuation()
			civilian._physics_process(1.0)
			civilian.set_simulation_enabled(false)
		else:
			target.queue_free()
			f.provider.targets.clear()
			await process_frame
		var finished := _until_spear_phase(enemy, "recover")
		var protected: bool = not is_instance_valid(target) or (hits.is_empty()
			and (invalidation == "dead" or int(target.get("health")) == initial_health))
		_check(finished and protected,
			"a %s target cannot receive charge damage and does not invalidate the independent forward movement" % invalidation)
		f.fixture.free()


func _check_spear_obstacles() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	var target := _target(f, "player", Vector2(-16, 0)) as PlayerController
	enemy.speed = 0.0
	await physics_frame
	_step(enemy, 0.01)
	_arm_charge(enemy)
	_until_spear_phase(enemy, "lunge")
	_wall(f.map, Rect2(-72, -40, 6, 80))
	await physics_frame
	await physics_frame
	_until_spear_phase(enemy, "recover")
	_check(enemy.global_position.x <= -81.0 and target.health == target.max_health,
		"a real wall introduced in flight blocks the charge body and its extended spear tip")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-16, 0)) as PlayerController
	var template := COMPACT_SCENE.instantiate() as YongchangGraybox
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = (template.get_node("Ground") as TileMapLayer).tile_set
	var atlas := ground.tile_set.get_source(0) as TileSetAtlasSource
	var water_coords := Vector2i(-1, -1)
	for index in atlas.get_tiles_count():
		var coordinates := atlas.get_tile_id(index)
		var tile := atlas.get_tile_data(coordinates, 0)
		if str(tile.get_custom_data("terrain")) == "water":
			water_coords = coordinates
			break
	template.free()
	ground.set_cell(Vector2i(-2, -1), 0, water_coords)
	ground.set_cell(Vector2i(-2, 0), 0, water_coords)
	f.map.add_child(ground)
	await process_frame
	await physics_frame
	await physics_frame
	_arm_charge(enemy)
	_until_spear_phase(enemy, "recover")
	_check(water_coords != Vector2i(-1, -1) and enemy.global_position.x <= -73.0
		and target.health == target.max_health,
		"the production Ground water tile's native collision prevents a desperate charge across a canal")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-16, 0)) as PlayerController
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
	enemy.bind_gate_manager(gates)
	var gate := gates.get_gate("GateEast")
	gate.set_open(true)
	await physics_frame
	await physics_frame
	_step(enemy, 0.01)
	_arm_charge(enemy)
	gate.set_open(false)
	await physics_frame
	await physics_frame
	_until_spear_phase(enemy, "recover")
	_check(enemy.global_position.x <= -81.0 and target.health == target.max_health
		and gate.health == gate.max_health,
		"closing a real gate during the tell stops the charge without damaging the target or multiplying siege damage")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	enemy.speed = 0.0
	target = _target(f, "player", Vector2(-16, 0)) as PlayerController
	var obstacles := ObstacleProvider.new()
	f.fixture.add_child(obstacles)
	enemy.bind_build_manager(obstacles)
	await physics_frame
	_step(enemy, 0.01)
	_arm_charge(enemy)
	var wood := Barricade.new()
	wood.position = Vector2(-60, 0)
	f.fixture.add_child(wood)
	wood.set_physics_process(false)
	obstacles.wood = wood
	await physics_frame
	await physics_frame
	_until_spear_phase(enemy, "recover")
	_check(enemy.global_position.x <= -82.9 and target.health == target.max_health
		and wood.health == wood.max_health,
		"a newly placed wooden roadblock stops the charge instead of allowing a spear hit through it")
	f.fixture.free()


func _check_spear_route_return() -> void:
	var f := _spear_fixture()
	var enemy: Spearman = f.enemy
	var target := _target(f, "player", Vector2(-40, 40)) as PlayerController
	await physics_frame
	_step(enemy, 0.01)
	var anchor := enemy.route_anchor
	var progress := enemy.progress
	_arm_charge(enemy)
	_until_spear_phase(enemy, "recover")
	_check(enemy.global_position.distance_to(anchor) > 1.0 and enemy.route_anchor == anchor
		and enemy.progress == progress
		and enemy.global_position.distance_to(anchor) <= enemy.chase_leash + 0.01,
		"off-road charge movement retains the exact route anchor and progress within the pursuit leash")
	target.position = Vector2(300, 200)
	_step(enemy, 0.95)
	var before_return := enemy.global_position
	_step(enemy, 0.025)
	_check(enemy.global_position.distance_to(before_return) <= enemy.speed * 0.025 + 0.01,
		"the charge returns by physical movement rather than snapping back to the saved road position")
	_step(enemy, 2.0)
	_check(absf(enemy.global_position.y) < 0.1 and enemy.progress > progress,
		"after recovery the charge trail returns to the authored route before normal progress resumes")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	target = _target(f, "player", Vector2(-56, 56)) as PlayerController
	await physics_frame
	_step(enemy, 0.3)
	var outer_position := enemy.global_position
	target.position = Vector2(300, 200)
	_step(enemy, 0.1)
	var interrupted_position := enemy.global_position
	_check(enemy.combat_state == "return" and interrupted_position.y > 0.0
		and interrupted_position.y < outer_position.y - 1.0,
		"the interrupted-return fixture has genuinely retraced part of an off-road engagement")
	_arm_charge(enemy)
	_until_spear_phase(enemy, "recover")
	_step(enemy, 0.95)
	var maximum_return_y := enemy.global_position.y
	for _tick in range(180):
		enemy._physics_process(0.025)
		maximum_return_y = maxf(maximum_return_y, enemy.global_position.y)
		if enemy.progress > 0.0:
			break
	_check(enemy.progress > 0.0 and maximum_return_y <= interrupted_position.y + 0.1,
		"charging during a return discards the already-retraced outer trail instead of revisiting the old detour")
	f.fixture.free()

	f = _spear_fixture()
	enemy = f.enemy
	var core_point: Vector2 = f.map.cell_to_world(f.core.grid_cell)
	var path := _route(PackedVector2Array([Vector2(-96, 0), core_point]))
	f.fixture.add_child(path)
	enemy.configure(path, f.core)
	enemy.speed = 2000.0
	await physics_frame
	_step(enemy, 0.75)
	_check(f.core.health == f.core.max_health - 8 and not enemy.charge_used
		and enemy.charge_distance == 0.0,
		"healthy spearmen preserve the eight-point normal siege attack without adding an unsolicited charge")
	f.fixture.free()


func _check_spear_wave_integration() -> void:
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
	var totals := [3, 6, 4]
	var spears := [0, 0, 1]
	var elites := [0, 1, 1]
	var defaults_match := true
	for night in range(1, 4):
		session.start_night()
		wave._physics_process(100.0)
		var composition := wave.get_night_enemy_composition(night)
		var actors := wave.get_enemies()
		_check(actors.size() == totals[night - 1] and wave.spearman_living_count == spears[night - 1]
			and wave.elite_living_count == elites[night - 1]
			and composition["spearman"] == spears[night - 1]
			and composition["ordinary"] + composition["elite"] + composition["spearman"]
				== composition["total"] and actors[0].get("enemy_kind") == "sword_raider",
			"night %d mixes the intended spearmen into existing later slots without adding enemies or replacing its ordinary first wave" % night)
		for actor in actors:
			actor.set_physics_process(false)
			var kind := str(actor.get("enemy_kind"))
			var maximum := 22 if kind == "spearman" else (24 if kind == "elite_swordsman" else 12)
			defaults_match = defaults_match and actor.health == maximum and actor.max_health == maximum
		for actor in actors:
			actor.take_damage(actor.health)
		session.advance_day()
	_check(defaults_match,
		"natural mixed waves retain independent ordinary, elite and spearman health defaults")
	fixture.free()

	var f := _fixture(false)
	wave = WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session, f.map, f.core, f.fixture)
	wave._spawn_enemy(f.route, "spearman")
	var spear := wave.get_enemies()[-1] as Spearman
	spear.set_physics_process(false)
	_check(spear.health == 22 and not spear.charge_pending and not spear.charge_used,
		"a real explicit spearman spawn starts at its own default health with an unused charge")
	wave.set_enemy_max_health(100)
	wave._spawn_enemy(f.route, "spearman")
	wave._spawn_enemy(f.route, "elite_swordsman")
	wave._spawn_enemy(f.route)
	var overridden := true
	for actor in wave.get_enemies():
		actor.set_physics_process(false)
		overridden = overridden and actor.health == 100 and actor.max_health == 100
	_check(overridden and not spear.charge_pending,
		"developer health applies the same absolute refill to all current and future enemy types without arming a charge")
	spear.take_damage(85)
	_check(spear.health == 15 and spear.charge_pending,
		"a production spearman under the developer override still triggers from its current fifteen-percent health")
	wave.set_enemy_max_health(12)
	wave._spawn_enemy(f.route, "spearman")
	_check(wave.get_enemies()[-1].max_health == 12,
		"explicitly applying twelve remains an absolute spear override instead of silently restoring twenty-two")
	f.fixture.free()
