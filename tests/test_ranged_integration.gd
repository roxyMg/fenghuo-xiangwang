extends SceneTree
## Developer spawning exercises the real entry without revising formal waves.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _run() -> void:
	var lab := load("res://scenes/dev/yongchang_map_lab.tscn").instantiate() as Node2D
	root.add_child(lab)
	await process_frame
	await physics_frame
	await physics_frame
	var wave: WaveManager = lab.wave
	var session: GameSession = lab.session
	var panel: CombatDebugPanel = lab.combat_debug_panel
	wave.set_physics_process(false)
	_check(not wave.spawn_developer_enemy("archer") and wave.living_count == 0,
		"daytime developer requests cannot introduce active ranged enemies")
	var totals: Array[int] = []
	for night in range(1,6):
		totals.append(wave.get_night_enemy_composition(night).total)
	_check(totals == [3,6,4,8,12], "formal five-night headcounts retain the previous approved configuration")
	var ordinary_crew: Array[String] = ["sword_raider","sword_raider","sword_raider","sword_raider","elite_swordsman","spearman"]
	_check(WaveManager.BOAT_DEFINITION.passenger_kinds == ordinary_crew
		and WaveManager.LADDER_DEFINITION.passenger_kinds == ordinary_crew,
		"boat and ladder presets retain their existing six-person compositions")
	_check(not panel.archer_button.disabled and not panel.matchlock_button.disabled,
		"the existing F2 panel exposes both explicit ranged reinforcement actions")
	session.start_night()
	var queued := wave.pending_count
	panel.archer_button.pressed.emit()
	panel.matchlock_button.pressed.emit()
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)
	_check(wave.archer_living_count == 1 and wave.matchlock_living_count == 1
		and wave.pending_count == queued and wave.living_count == 2,
		"F2 adds exactly one of each new enemy without rewriting the formal queue")
	var correct_route := true
	var correct_health := true
	for enemy in wave.get_enemies():
		correct_route = correct_route and enemy.route_id == "EastAssault"
		correct_health = correct_health and enemy.health == (16 if enemy.enemy_kind == "archer" else 18)
	_check(correct_route and correct_health, "both new kinds use the authored eastern route and their own default health")
	for enemy in wave.get_enemies():
		var description: String = lab.describe_enemy(enemy)
		_check(description.contains("射击%d伤" % enemy.get("ranged_damage"))
			and description.contains("射程%d" % int(enemy.get("ranged_range")))
			and not description.contains("近战伤害"),
			"%s inspection reports ranged damage and range instead of backup-knife damage" % enemy.enemy_kind)
	_check(not wave.spawn_developer_enemy("sword_raider") and not wave.spawn_developer_enemy("missing"),
		"the developer ranged request rejects unsupported kinds without partial targets")
	wave.set_simulation_enabled(false)
	_check(not wave.spawn_developer_enemy("archer") and wave.living_count == 2,
		"H-style suspension refuses extra spawns while preserving current instances")
	wave.set_simulation_enabled(true)
	panel.enemy_health_spin.value = 37
	panel.apply_button.pressed.emit()
	panel.archer_button.pressed.emit()
	var overridden := wave.living_count == 3
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)
		overridden = overridden and enemy.health == 37 and enemy.max_health == 37
	_check(overridden, "F2 absolute health overrides reach existing and future ranged enemies")
	var future := AssaultSquadDefinition.new()
	future.passenger_kinds = ["archer", "matchlock_gunner"]
	_check(wave._valid_definition(future), "ranged IDs are available for later transport configuration without editing today's presets")
	wave._pending_routes.clear()
	var enemies := wave.get_enemies()
	for index in enemies.size():
		enemies[index].take_damage(10000)
		if index < enemies.size()-1:
			_check(session.phase == GameSession.Phase.NIGHT,
				"a surviving developer reinforcement prevents premature dawn")
	_check(wave.living_count == 0 and session.phase == GameSession.Phase.DAWN,
		"the night clears only after the final added ranged enemy is resolved")
	lab.free()
	await process_frame
	print("Ranged integration checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
