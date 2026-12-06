extends "res://tests/test_sword_raider.gd"
## Real infantry and wave targets must hold enemies without becoming static walls.

const INFANTRY_SCENE = preload("res://scenes/actors/ground_soldier.tscn")


func _run() -> void:
	await _check_capacity_and_release()
	await _check_guard_and_damage()
	await _check_charge_contacts()
	await _check_target_and_suspend_boundaries()
	await _check_infantry_combat()
	await _check_three_person_support()
	await _check_rear_spear_cover()
	print("Ground interception checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _ground_fixture(kind: String = "sword_raider", guard: Vector2 = Vector2(-72, 0),
		commander: Vector2 = Vector2(200, 200)) -> Dictionary:
	var f := _fixture(false)
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session, f.map, f.core, f.fixture)
	wave._pending_routes.clear()
	wave._night_active = false
	var player := PlayerController.new()
	f.fixture.add_child(player)
	player.set_physics_process(false)
	player.movement_bounds = f.map.map_bounds
	player.global_position = commander
	var shield := INFANTRY_SCENE.instantiate() as GroundSoldier
	shield.unit_kind = "shield"
	f.fixture.add_child(shield)
	shield.set_physics_process(false)
	shield.bind(player, wave, f.session, 0)
	shield.bind_navigation(f.map)
	shield.global_position = guard
	shield.command_guard(guard)
	wave.bind_combat_targets(player, [shield], null)
	wave._spawn_enemy(f.route, kind)
	var enemy := wave.get_enemies()[-1] as SwordRaider
	enemy.set_physics_process(false)
	f["wave"] = wave
	f["player"] = player
	f["shield"] = shield
	f["enemy"] = enemy
	return f


func _extra_enemy(f: Dictionary, kind: String = "sword_raider") -> SwordRaider:
	f.wave._spawn_enemy(f.route, kind)
	var enemy := f.wave.get_enemies()[-1] as SwordRaider
	enemy.set_physics_process(false)
	return enemy


func _infantry_step(soldier: GroundSoldier, duration: float) -> void:
	var left := duration
	while left > 0.00001:
		var tick := minf(0.025, left)
		soldier._physics_process(tick)
		left -= tick


func _charge_phase(enemy: SwordRaider, expected: String) -> bool:
	for _tick in range(180):
		if str(enemy.get("attack_phase")) == expected:
			return true
		enemy._physics_process(0.01)
	return false


func _check_capacity_and_release() -> void:
	var f := _ground_fixture()
	var shield: GroundSoldier = f.shield
	var first: SwordRaider = f.enemy
	var second := _extra_enemy(f)
	var third := _extra_enemy(f)
	_check(first.bind_interceptor(shield) and second.bind_interceptor(shield)
		and not third.bind_interceptor(shield) and shield.current_intercept_count == 2,
		"a real guard shield owns at most two enemy claims and refuses an excess attacker")
	var progress := first.progress
	var anchor := first.route_anchor
	var health := shield.health
	_step(first, 0.6)
	_check(first.get_interceptor() == shield and first.progress == progress
		and first.route_anchor == anchor and shield.health == health - 4,
		"an intercepted swordsman stops route progress and delivers one reduced frontal hit")
	_step(third, 0.1)
	_check(third.get_interceptor() == null and third.progress > 0.0,
		"an over-capacity enemy can continue its route instead of being held by an unlimited shield")
	first.take_damage(first.health)
	_check(shield.current_intercept_count == 1 and second.get_interceptor() == shield,
		"an enemy death frees exactly its own slot while the other claim remains")
	_check(shield.command_follow() and shield.current_intercept_count == 0
		and second.get_interceptor() == null,
		"switching the shield to follow immediately releases all held enemies")
	_infantry_step(shield, 0.8)
	_step(second, 0.1)
	_check(second.progress > 0.0,
		"after a guard walks away the surviving enemy resumes its saved independent route")
	f.fixture.free()
	await process_frame


func _check_guard_and_damage() -> void:
	var f := _ground_fixture()
	var enemy: SwordRaider = f.enemy
	var shield: GroundSoldier = f.shield
	shield.command_follow()
	_check(not enemy.bind_interceptor(shield), "a following shield cannot claim a stationary interception")
	shield.command_guard(shield.global_position)
	_check(enemy.bind_interceptor(shield), "a shield reaching its actual guard point can acquire an enemy")
	shield.command_guard(shield.global_position + Vector2(0, 64))
	_check(enemy.get_interceptor() == null and not enemy.bind_interceptor(shield),
		"a new distant guard order releases the old contact before the soldier arrives")
	shield.command_guard(shield.global_position)
	enemy.bind_interceptor(shield)
	shield.take_damage(shield.health)
	_check(enemy.get_interceptor() == null and shield.current_intercept_count == 0,
		"a shield death immediately clears its route holds without requiring another scan")
	_step(enemy, 0.1)
	_check(enemy.progress > 0.0, "the route does not remain permanently locked by a dead shield")
	f.fixture.free()
	await process_frame


func _check_charge_contacts() -> void:
	var f := _ground_fixture("elite_swordsman", Vector2(-60, 14), Vector2(-36, 0))
	var elite := f.enemy as EliteSwordsman
	var shield: GroundSoldier = f.shield
	shield.command_follow()
	# Move the shield out of the original acquisition scan, then into the locked line.
	shield.global_position = Vector2(100, 100)
	_step(elite, 0.01)
	var direction := elite.locked_direction
	shield.global_position = Vector2(-60, 14)
	shield.command_guard(shield.global_position)
	var health := shield.health
	_check(_charge_phase(elite, "lunge"), "the real elite commits to its original target before shield contact")
	elite._physics_process(0.3)
	_check(elite.attack_phase == "recover" and elite.get_interceptor() == shield
		and elite.global_position.x < shield.global_position.x
		and elite.global_position.distance_to(shield.global_position) >= 23.99
		and shield.health == health - 6 and f.player.health == f.player.max_health,
		"a swept elite charge stops on the new shield and deals one real protected hit instead of passing through")
	_check(elite.locked_direction == direction and absf(elite.global_position.y) < 0.001,
		"intercepting a committed elite never steers its locked charge toward the off-axis shield")
	_step(elite, 0.4)
	_check(shield.health == health - 6, "the elite impact cannot repeat during its recovery opening")
	f.fixture.free()
	await process_frame

	f = _ground_fixture("spearman", Vector2(-48, 20), Vector2(200, 200))
	var spear := f.enemy as Spearman
	shield = f.shield
	health = shield.health
	spear.take_damage(20)
	_check(_charge_phase(spear, "lunge"), "a wounded production spearman still gives its complete charge tell")
	spear._physics_process(0.8)
	_check(spear.attack_phase == "recover" and spear.charge_used
		and spear.get_interceptor() == shield and shield.health == health - 9
		and spear.global_position.x < shield.global_position.x
		and spear.global_position.distance_to(shield.global_position) >= 23.99,
		"a large-frame spear charge catches shield body contact beyond its narrow tip lane and applies one fourteen-point strike")
	var position := spear.global_position
	_step(spear, 0.3)
	_check(spear.global_position == position and shield.health == health - 9,
		"a stopped spear charge keeps its stationary recovery and never adds a second impact")
	f.fixture.free()
	await process_frame


func _check_target_and_suspend_boundaries() -> void:
	var f := _ground_fixture()
	var enemy: SwordRaider = f.enemy
	var shield: GroundSoldier = f.shield
	enemy.bind_interceptor(shield)
	_step(enemy, 0.1)
	var windup := enemy.windup_remaining
	var position := enemy.global_position
	var health := shield.health
	enemy.set_simulation_enabled(false)
	shield.set_simulation_enabled(false)
	enemy.bind_combat_context(f.map, f.wave)
	_step(enemy, 2.0)
	_check(enemy.get_interceptor() == shield and shield.current_intercept_count == 1
		and enemy.windup_remaining == windup and enemy.global_position == position
		and shield.health == health,
		"H-style suspension preserves the same claim, windup and health instead of releasing or consuming it")
	shield.set_simulation_enabled(true)
	enemy.set_simulation_enabled(true)
	_wall(f.map, Rect2(-86, -25, 4, 50))
	await physics_frame
	_step(enemy, 0.5)
	_check(enemy.get_interceptor() == null and shield.current_intercept_count == 0
		and shield.health == health,
		"new terrain cover releases the shield claim and invalidates its pending melee hit")
	f.fixture.free()
	await process_frame

	f = _ground_fixture()
	enemy = f.enemy
	shield = f.shield
	enemy.bind_interceptor(shield)
	shield.queue_free()
	await process_frame
	_step(enemy, 0.1)
	_check(enemy.get_interceptor() == null and enemy.progress > 0.0,
		"a freed infantry node cannot leave an invalid target or a permanent route hold")
	f.fixture.free()
	await process_frame


func _check_infantry_combat() -> void:
	var f := _ground_fixture()
	var enemy: SwordRaider = f.enemy
	var shield: GroundSoldier = f.shield
	_infantry_step(shield, 0.5)
	_check(enemy.get_interceptor() == shield and shield.current_intercept_count == 1
		and enemy.health == enemy.max_health - shield.melee_damage,
		"a real shield scan acquires a nearby enemy and delivers one telegraphed infantry strike")
	_check(not shield.attack_at(enemy.global_position) and not shield._combat._simulation_enabled,
		"ground infantry never keep the inherited automatic bow active")
	var spear := INFANTRY_SCENE.instantiate() as GroundSoldier
	spear.unit_kind = "spear"
	f.fixture.add_child(spear)
	spear.set_physics_process(false)
	spear.bind(f.player, f.wave, f.session, 1)
	spear.bind_navigation(f.map)
	spear.global_position = Vector2(-40, 0)
	spear.command_guard(spear.global_position)
	f.wave.bind_combat_targets(f.player, [shield, spear], null)
	var old_health := enemy.health
	_infantry_step(spear, 0.5)
	_check(spear.max_health == 44 and spear.melee_range == 96.0
		and enemy.health == old_health - 6 and spear.current_intercept_count == 0,
		"a real spear infantryman attacks behind the front line with longer reach and no shield capacity")
	var civilian := Villager.new()
	f.fixture.add_child(civilian)
	civilian.set_physics_process(false)
	civilian.global_position = shield.global_position
	_check((shield.collision_mask & shield.collision_layer) == 0
		and civilian.find_children("*", "CollisionObject2D", true, false).is_empty(),
		"infantry route holds use enemy assignments while civilians and friendly bodies remain passable")
	f.fixture.free()
	await process_frame


func _rear_spear(f: Dictionary, point: Vector2, slot: int) -> GroundSoldier:
	var soldier := INFANTRY_SCENE.instantiate() as GroundSoldier
	soldier.unit_kind = "spear"
	f.fixture.add_child(soldier)
	soldier.set_physics_process(false)
	soldier.bind(f.player, f.wave, f.session, slot)
	soldier.bind_navigation(f.map)
	soldier.global_position = point
	soldier.command_guard(point)
	return soldier


func _check_three_person_support() -> void:
	for rear in [Vector2(-36, 18), Vector2(-51, 33)]:
		var f := _ground_fixture("spearman", Vector2.ZERO)
		var enemy: SwordRaider = f.enemy
		var shield: GroundSoldier = f.shield
		enemy.global_position = Vector2(34, 0)
		var upper := _rear_spear(f, Vector2(rear.x, -rear.y), 1)
		var lower := _rear_spear(f, rear, 2)
		f.wave.bind_combat_targets(f.player, [shield, upper, lower], null)
		_infantry_step(shield, 0.01)
		_check(enemy.get_interceptor() == shield and shield.current_intercept_count == 1
			and upper.current_intercept_count == 0 and lower.current_intercept_count == 0,
			"the live front shield retains its enemy while both rear spears keep independent slots: "
				+ str(rear))
		var health := enemy.health
		_infantry_step(upper, 0.5)
		var first_hit := enemy.health
		_infantry_step(lower, 0.5)
		_check(first_hit == health - 6 and enemy.health == health - 12
			and upper.global_position == Vector2(rear.x, -rear.y)
			and lower.global_position == rear and shield.global_position == Vector2.ZERO
			and enemy.get_interceptor() == shield,
			"both real rear spears complete a thrust without leaving their guarded formation: " + str(rear))
		f.fixture.free()
		await process_frame


func _check_rear_spear_cover() -> void:
	var f := _ground_fixture("spearman", Vector2.ZERO)
	var enemy: SwordRaider = f.enemy
	var shield: GroundSoldier = f.shield
	enemy.global_position = Vector2(34, 0)
	var spear := _rear_spear(f, Vector2(-51, -33), 1)
	f.wave.bind_combat_targets(f.player, [shield, spear], null)
	var wall := _wall(f.map, Rect2(-20, -26, 4, 12))
	await physics_frame
	_infantry_step(shield, 0.01)
	var health := enemy.health
	_infantry_step(spear, 0.5)
	var held_behind_cover := enemy.health == health and not spear.is_winding_up
	wall.free()
	await physics_frame
	_infantry_step(spear, 0.5)
	_check(held_behind_cover and enemy.health == health - 6
		and enemy.get_interceptor() == shield and shield.current_intercept_count == 1,
		"real cover blocks a thrust inside the extended reach and clearing it restores rear support")
	f.fixture.free()
	await process_frame
