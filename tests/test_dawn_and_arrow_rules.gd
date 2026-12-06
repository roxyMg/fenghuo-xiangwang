extends "res://tests/test_defense_command.gd"
## Night-end restoration and ranged-first arrow targeting use real run instances.


func _run() -> void:
	create_timer(40.0).timeout.connect(func() -> void:
		push_error("Dawn/arrow checks timed out")
		quit(1))
	await _check_arrow_priority()
	await _check_dawn_health()
	print("Dawn and arrow checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_arrow_priority() -> void:
	var f := await _fixture()
	var manager: BuildManager = f.manager
	var wave: FocusTestWave = f.wave
	var cell := Vector2i.MAX
	for y in range(4, 38):
		for x in range(6, 32):
			var candidate := Vector2i(x, y)
			if manager.is_in_city(f.level.cell_to_world(candidate)) and manager.can_place(candidate, "arrow"):
				cell = candidate
				break
		if cell != Vector2i.MAX:
			break
	manager.try_place(cell, "arrow")
	var tower := manager.get_building_at(cell)
	_check(tower != null and tower.is_connected and is_equal_approx(tower.effective_range, 256.0),
		"a connected purchased arrow tower reaches eight cells beyond matchlock range")
	var targets: Array[RouteEnemy] = []
	for kind in ["sword_raider", "archer", "matchlock_gunner"]:
		var enemy := load("res://scenes/actors/enemies/" + kind + ".tscn").instantiate() as RouteEnemy
		f.holder.add_child(enemy)
		enemy.set_physics_process(false)
		targets.append(enemy)
	targets[0].global_position = tower.global_position + Vector2(40, 0)
	targets[1].global_position = tower.global_position + Vector2(190, 0)
	targets[2].global_position = tower.global_position + Vector2(220, 0)
	wave.targets.assign(targets)
	f.session.start_night()
	_check(tower.get_attack_target() == targets[1], "ranged archers are preferred to a closer swordsman")
	targets[1].global_position += Vector2(100, 0)
	_check(tower.get_attack_target() == targets[2], "an in-range matchlock is preferred and out-of-range archers are excluded")
	wave.set_focus_area(targets[0].global_position, 16.0)
	_check(tower.get_attack_target() == targets[0], "the player's explicit focus order retains priority")
	wave.clear_focus_area()
	tower.set_connected(false)
	_check(is_equal_approx(tower.effective_range, 128.0) and tower.get_attack_target() == targets[0],
		"disconnection keeps the existing half-range rule and a legal nearby fallback")
	f.holder.free()
	await process_frame


func _check_dawn_health() -> void:
	var f := await _fixture()
	var session: GameSession = f.session
	var manager: BuildManager = f.manager
	session.set_unlimited_materials(true)
	for kind in ["arrow", "signal", "tiger", "barricade", "barracks"]:
		var placed := false
		for y in range(2, 44):
			for x in range(2, 44):
				if manager.try_place(Vector2i(x, y), kind):
					placed = true
					break
			if placed:
				break
		_check(placed, kind + " is present for night-end repair")
	var player := load("res://scenes/actors/player.tscn").instantiate() as PlayerController
	f.holder.add_child(player)
	player.set_physics_process(false)
	var allies: Array = []
	for index in range(3):
		var actor := load("res://scenes/actors/ground_soldier.tscn").instantiate() as GroundSoldier
		f.holder.add_child(actor)
		actor.set_physics_process(false)
		allies.append(actor)
	player.take_damage(21)
	allies[0].take_damage(12)
	allies[1].take_damage(10000)
	allies[2].take_damage(9)
	var gates := GateManager.new()
	f.holder.add_child(gates)
	gates.bind(session, f.level, f.wave, f.holder)
	gates.get_gates()[0].take_damage(20)
	gates.get_gates()[1].take_damage(10000)
	f.core.take_damage(19)
	for building in manager.get_buildings():
		building.take_damage(8)
	for battery in manager.get_platform_batteries():
		battery.take_damage(4)
	var recovery := DawnRecovery.new()
	f.holder.add_child(recovery)
	recovery.bind(session, manager, gates, f.core, player, allies)
	session.start_night()
	_check(player.health < player.max_health and f.core.health < f.core.max_health,
		"starting a night does not grant the night-end restoration early")
	session.report_night_cleared()
	_check(player.health == player.max_health and allies[0].health == allies[0].max_health
		and allies[2].health == allies[2].max_health,
		"dawn fills the player and all living allied soldier health pools")
	_check(allies[1].is_dead and gates.get_gates()[1].is_destroyed,
		"fallen allies and destroyed gates are not silently rebuilt")
	var repaired := true
	for building in manager.get_buildings():
		repaired = repaired and building.health == building.max_health
	for battery in manager.get_platform_batteries():
		repaired = repaired and battery.health == battery.max_health
	_check(repaired and f.core.health == f.core.max_health
		and gates.get_gates()[0].health == gates.get_gates()[0].max_health,
		"dawn repairs all intact deployed buildings, fixed batteries, refuge and gates")
	player.take_damage(5)
	session.phase_changed.emit(GameSession.Phase.DAWN, session.day)
	recovery.bind(session, manager, gates, f.core, player, allies)
	recovery.set_simulation_enabled(true)
	_check(player.health == player.max_health - 5, "duplicate events and rebinding cannot heal twice in the same dawn")
	session.advance_day()
	session.start_night()
	session.report_night_cleared()
	_check(player.health == player.max_health, "the following completed night grants one fresh restoration")
	f.holder.free()
	await process_frame
