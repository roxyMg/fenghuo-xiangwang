extends SceneTree
## Infantry must hold limited engagements without becoming new archers or walls.

const SOLDIER_SCENE = preload("res://scenes/actors/ground_soldier.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_melee_and_freeze()
	await _check_shield_direction()
	await _check_capacity_and_orders()
	print("Ground soldier checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture(kind: String = "shield") -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-256, -256, 512, 512)
	holder.add_child(map)
	var session := GameSession.new()
	holder.add_child(session)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(6, 6)
	map.add_child(core)
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, map, core, holder)
	var leader := PlayerController.new()
	leader.position = Vector2(192, 160)
	leader.movement_bounds = map.map_bounds
	holder.add_child(leader)
	leader.set_physics_process(false)
	var soldier := SOLDIER_SCENE.instantiate() as GroundSoldier
	soldier.unit_kind = kind
	holder.add_child(soldier)
	soldier.set_physics_process(false)
	soldier.bind(leader, wave, session, 0)
	soldier.bind_navigation(map)
	soldier.global_position = Vector2.ZERO
	soldier.command_guard(Vector2.ZERO)
	wave.bind_combat_targets(leader, [soldier], null)
	return {"holder": holder, "map": map, "session": session, "core": core,
		"wave": wave, "leader": leader, "soldier": soldier}


func _enemy(f: Dictionary, position: Vector2) -> SwordRaider:
	var route := Path2D.new()
	route.curve = Curve2D.new()
	route.curve.add_point(position)
	route.curve.add_point(position + Vector2(120, 0))
	f.holder.add_child(route)
	f.wave._spawn_enemy(route)
	var enemy: SwordRaider = f.wave.get_enemies()[-1]
	enemy.set_physics_process(false)
	route.queue_free()
	return enemy


func _step(soldier: GroundSoldier, duration: float) -> void:
	var remaining := duration
	while remaining > 0.00001:
		var delta := minf(0.01, remaining)
		soldier._physics_process(delta)
		remaining -= delta


func _check_melee_and_freeze() -> void:
	var f := _fixture()
	var shield: GroundSoldier = f.soldier
	_check(shield.health == 80 and shield.melee_damage == 4 and shield.melee_range == 28
		and not shield._combat._simulation_enabled and not shield.attack_at(Vector2(100, 0)),
		"the shield infantry owns eighty health and a melee weapon instead of the inherited bow")
	var enemy := _enemy(f, Vector2(20, 0))
	await physics_frame
	_step(shield, 1.0)
	_check(enemy.health == enemy.max_health and not shield.can_intercept(),
		"daytime infantry neither attack enemies nor begin an interception")
	f.session.start_night()
	enemy = _enemy(f, Vector2(20, 0))
	_step(shield, 0.01)
	_check(shield.is_winding_up and enemy.health == enemy.max_health,
		"a shield soldier visibly prepares a nearby melee strike without immediate damage")
	var timer := shield.windup_remaining
	var guard := shield.global_position
	var assigned := shield.current_intercept_count
	shield.set_simulation_enabled(false)
	shield.bind_navigation(f.map)
	_step(shield, 2.0)
	_check(shield.windup_remaining == timer and shield.global_position == guard
		and shield.current_intercept_count == assigned and enemy.health == enemy.max_health,
		"H-style suspension freezes the same windup, guard point and engagement slots")
	shield.set_simulation_enabled(true)
	_step(shield, 0.36)
	_check(enemy.health == enemy.max_health - 4,
		"resuming infantry completes exactly one four-point shield strike")
	_step(shield, 0.2)
	_check(enemy.health == enemy.max_health - 4 and shield.global_position == guard,
		"a stationary guard never pursues or repeatedly damages during the same strike")
	f.holder.free()

	f = _fixture("spear")
	var spear: GroundSoldier = f.soldier
	f.session.start_night()
	enemy = _enemy(f, Vector2(50, 0))
	await physics_frame
	_step(spear, 0.01)
	_check(spear.health == 44 and spear.is_winding_up and not spear.can_intercept(),
		"the forty-four-health rear spearman reaches a target fifty units away without taking shield slots")
	_step(spear, 0.41)
	_check(enemy.health == enemy.max_health - 6 and spear.global_position == Vector2.ZERO,
		"the rear spearman deals one six-point thrust while holding its guard position")
	f.holder.free()

	f = _fixture("spear")
	spear = f.soldier
	f.session.start_night()
	enemy = _enemy(f, Vector2(50, 0))
	await physics_frame
	_step(spear, 0.01)
	enemy.global_position = Vector2(120, 0)
	_step(spear, 0.5)
	_check(enemy.health == enemy.max_health and not spear.is_winding_up,
		"moving beyond actual spear reach cancels the prepared strike instead of receiving remote damage")
	f.holder.free()


func _check_shield_direction() -> void:
	var f := _fixture()
	var shield: GroundSoldier = f.soldier
	f.session.start_night()
	var enemy := _enemy(f, Vector2(24, 0))
	await physics_frame
	_step(shield, 0.01)
	shield.take_melee_damage(10, enemy)
	_check(shield.health == 74,
		"a raised shield reduces an attributed frontal melee hit by forty percent")
	enemy.global_position = Vector2(-24, 0)
	shield.take_melee_damage(10, enemy)
	_check(shield.health == 64,
		"an attacker behind the shield deals the full ten-point hit")
	shield.take_damage(10)
	_check(shield.health == 54,
		"unattributed damage does not silently gain directional shield reduction")
	shield.command_follow()
	shield.take_melee_damage(10, enemy)
	_check(shield.health == 44,
		"a shield ordered to move loses its raised-guard damage reduction")
	f.holder.free()


func _check_capacity_and_orders() -> void:
	var f := _fixture()
	var shield: GroundSoldier = f.soldier
	var enemies: Array[SwordRaider] = []
	f.session.start_night()
	for x in [20.0, 22.0, 24.0]:
		enemies.append(_enemy(f, Vector2(x, 0)))
	await physics_frame
	_step(shield, 0.01)
	var assigned := 0
	for enemy in enemies:
		if enemy.get_interceptor() == shield:
			assigned += 1
	_check(assigned == 2 and shield.current_intercept_count == 2
		and enemies[2].get_interceptor() == null,
		"one shield holds only its two closest enemies and leaves overflow able to break through")
	_check(not shield.command_guard(Vector2(1000, 1000))
		and shield.current_intercept_count == 2,
		"an unreachable guard command preserves the original order and its live interceptions")
	_check(shield.command_guard(Vector2(-64, 0)) and shield.current_intercept_count == 0
		and enemies[0].get_interceptor() == null and enemies[1].get_interceptor() == null,
		"leaving a guard point releases both enemies immediately rather than leaving an invisible wall")
	shield.command_guard(Vector2.ZERO)
	_step(shield, 0.2)
	_check(shield.current_intercept_count == 2, "returning to a guard point may claim free slots again")
	shield.command_follow()
	_check(shield.current_intercept_count == 0 and enemies[0].get_interceptor() == null,
		"switching to follow releases the former road interception immediately")
	shield.command_guard(Vector2.ZERO)
	_step(shield, 0.2)
	shield.take_damage(shield.health)
	_step(shield, 1.0)
	_check(shield.is_dead and shield.current_intercept_count == 0
		and enemies[0].get_interceptor() == null and enemies[1].get_interceptor() == null,
		"a dead shield cancels its unfinished attack and releases every occupied slot")
	f.holder.free()


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)
