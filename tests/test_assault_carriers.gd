extends SceneTree
## Resolve equipment and its protected crew atomically in the real night registry.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _fixture(night: int = 1) -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	fixture.add_child(level)
	await physics_frame
	await physics_frame
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, level.get_refuge_core(), fixture)
	for _day in range(1,night):
		session.start_night()
		wave._clear_night()
		session.report_night_cleared()
		session.advance_day()
	session.start_night()
	return {"fixture":fixture, "level":level, "session":session, "wave":wave}


func _freeze_actors(wave: WaveManager) -> void:
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)


func _finish_transport(carrier: AssaultCarrier) -> void:
	carrier._physics_process(1000.0)
	carrier._physics_process(3.0)


func _run() -> void:
	await _check_budgets_and_sinking()
	await _check_atomic_landing_and_freeze()
	await _check_broken_ladder_and_climb()
	await _check_blocked_landing_and_registry()
	await _check_branch_selection()
	print("Assault carrier checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)


func _check_budgets_and_sinking() -> void:
	var f := await _fixture(4)
	var wave: WaveManager = f.wave
	var composition := wave.get_night_enemy_composition(4)
	_check(composition.total == 8 and composition.foot == 2
		and composition.boat_groups == 1 and composition.carried == 6,
		"night four replaces six existing soldiers with one protected six-man boat and keeps eight people total")
	wave._physics_process(100.0)
	_freeze_actors(wave)
	_check(wave.living_count == 3 and wave.carrier_living_count == 1
		and wave.passenger_pending_count == 6 and wave.get_enemies()[0] is SwordRaider,
		"two foot soldiers and one equipment target are registered without spawning hidden crew")
	var boat := wave.get_carriers()[0]
	_check(boat.health == 72 and boat.get_passenger_kinds().size() == 6,
		"the natural boat keeps its own equipment health and copied six-man preset")
	boat.take_damage(10000)
	_check(wave.drowned_count == 6 and wave.living_count == 2
		and wave.carrier_living_count == 0 and wave.passenger_pending_count == 0,
		"sinking a boat removes all six protected passengers without creating disposable enemy instances")
	boat.take_damage(10000)
	_check(wave.drowned_count == 6 and f.session.phase == GameSession.Phase.NIGHT,
		"repeated damage cannot count drowned crew twice or end a night with surviving foot soldiers")
	for enemy in wave.get_enemies():
		enemy.take_damage(enemy.health)
	_check(f.session.phase == GameSession.Phase.DAWN,
		"the actual night clears only after the sunk group and the remaining foot soldiers are resolved")
	f.fixture.free()
	await process_frame
	f = await _fixture(5)
	wave = f.wave
	composition = wave.get_night_enemy_composition(5)
	wave._physics_process(100.0)
	_freeze_actors(wave)
	_check(composition.total == 12 and composition.boat_groups == 1
		and composition.ladder_groups == 1 and wave.living_count == 2
		and wave.passenger_pending_count == 12,
		"night five contains one six-man boat and one six-man ladder group, counting passengers rather than targets")
	f.fixture.free()
	await process_frame


func _check_atomic_landing_and_freeze() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	wave._pending_routes.clear()
	_check(wave.spawn_assault_group("boat"), "F2's explicit boat request joins the real active night")
	var boat := wave.get_carriers()[0]
	_freeze_actors(wave)
	boat._physics_process(1000.0)
	_check(boat.attack_phase == "deploying" and wave.living_count == 1,
		"arrival retains a distinct equipment-only deployment phase with no targetable passengers")
	var premature_clear := [false]
	wave.night_cleared.connect(func(): premature_clear[0] = true)
	boat._physics_process(3.0)
	_freeze_actors(wave)
	_check(wave.living_count == 6 and wave.get_carriers().is_empty()
		and not premature_clear[0] and f.session.phase == GameSession.Phase.NIGHT,
		"normal landing registers all six soldiers before removing their carrier, with no false dawn gap")
	var enemies := wave.get_enemies()
	_check(enemies[0].health == 12 and enemies[4].health == 24 and enemies[5].health == 22,
		"exposed crew instantiate the existing ordinary, elite and spear scenes at full independent health")
	var original := enemies[1].health
	enemies[0].take_damage(4)
	_check(enemies[0].health == 8 and enemies[1].health == original,
		"damage after landing affects only the selected exposed soldier rather than the former equipment pool")
	var position := enemies[1].global_position
	wave.set_simulation_enabled(false)
	wave._physics_process(4.0)
	_check(enemies[1].global_position == position and enemies[1].has_meta("assault_entry_state"),
		"H-style suspension retains the same individually damageable disembark animation")
	wave.set_simulation_enabled(true)
	wave._physics_process(3.0)
	var landed := true
	var positions: Array[Vector2] = []
	for enemy in enemies:
		landed = landed and not enemy.has_meta("assault_entry_state") \
			and f.level.terrain_at(f.level.world_to_cell(enemy.global_position)) != "water"
		positions.append(enemy.global_position)
	_check(landed and positions[0] != positions[1],
		"six visible disembarks finish at separate legal dry points before ordinary combat resumes")
	f.fixture.free()
	await process_frame


func _check_broken_ladder_and_climb() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	wave._pending_routes.clear()
	_check(wave.spawn_assault_group("ladder"), "an explicit six-man ladder request has a valid eastern approach")
	var ladder := wave.get_carriers()[0]
	_freeze_actors(wave)
	ladder.take_damage(10000)
	_freeze_actors(wave)
	var uses_gate := wave.living_count == 6
	var scattered: Array[Vector2] = []
	var gate: Vector2 = f.level.to_global(Vector2(896,800))
	for enemy in wave.get_enemies():
		scattered.append(enemy.global_position)
		var nearest := INF
		for point in enemy._points:
			nearest = minf(nearest, point.distance_to(gate))
		uses_gate = uses_gate and nearest < 4.1
	_check(uses_gate and wave.drowned_count == 0,
		"breaking a carried ladder exposes six living soldiers on a real gate route without granting its wall crossing")
	var unique_positions := {}
	for position in scattered:
		unique_positions[position] = true
	_check(unique_positions.size() == 6,
		"a broken ladder immediately displays six separate bodies before staggered ground combat starts")
	f.fixture.free()
	await process_frame
	f = await _fixture()
	wave = f.wave
	wave._pending_routes.clear()
	wave.spawn_assault_group("ladder")
	ladder = wave.get_carriers()[0]
	_freeze_actors(wave)
	_finish_transport(ladder)
	_freeze_actors(wave)
	var climbing := wave.living_count == 6
	for enemy in wave.get_enemies():
		climbing = climbing and enemy.get_meta("assault_entry_state", "") == "climbing"
	_check(climbing, "a completed ladder exposes six soldiers in a visible dedicated wall-climbing transition")
	_check(wave._ladder_spans.size() == 1,
		"the painted ladder remains over the moat while exposed soldiers climb")
	wave.set_simulation_enabled(false)
	var remaining: float = wave._ladder_spans[0]["remaining"]
	wave._physics_process(3.0)
	_check(is_equal_approx(wave._ladder_spans[0]["remaining"], remaining),
		"H freezes the deployed ladder together with its climbing soldiers")
	wave.set_simulation_enabled(true)
	wave._physics_process(3.0)
	var inside := true
	for enemy in wave.get_enemies():
		inside = inside and enemy.global_position.x < 1016 and not enemy.has_meta("assault_entry_state")
	_check(inside and wave._ladder_spans.is_empty(),
		"the climb finishes at legal inner positions and clears its temporary ladder")
	f.fixture.free()
	await process_frame


func _check_branch_selection() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	wave._pending_routes.clear()
	for kind in ["boat", "ladder"]:
		var labels: Array[String] = []
		for _index in 3:
			wave.spawn_assault_group(kind)
			_freeze_actors(wave)
			var carriers := wave.get_carriers()
			var carrier := carriers[-1]
			labels.append(carrier.get_meta("assault_route_label"))
		_check(labels[0] != labels[1] and labels[0] == labels[2],
			"%s groups each select one complete branch and alternate without cloning passengers" % kind)
	f.fixture.free()
	await process_frame


func _check_blocked_landing_and_registry() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	wave._pending_routes.clear()
	wave.spawn_assault_group("boat")
	var boat := wave.get_carriers()[0]
	_freeze_actors(wave)
	boat._physics_process(1000.0)
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(220,220)
	collision.shape = rectangle
	wall.add_child(collision)
	f.level.add_child(wall)
	wall.global_position = f.level.to_global(AssaultRoutePlanner.BOAT_SHORE)
	await physics_frame
	await physics_frame
	boat._physics_process(3.0)
	_check(not boat.has_released and not boat.is_dead and wave.living_count == 1,
		"a newly blocked landing keeps the equipment target and all six protected passengers available for retry")
	wall.queue_free()
	await physics_frame
	await physics_frame
	boat._physics_process(3.0)
	_freeze_actors(wave)
	_check(wave.living_count == 6 and wave.get_carriers().is_empty(),
		"clearing the landing releases the full squad once instead of leaving an invulnerable exhausted carrier")
	_check(wave.register_enemy_scene("future_raider", WaveManager.ENEMY_SCENE)
		and not wave.register_enemy_scene("future_raider", WaveManager.ELITE_SCENE),
		"future enemy IDs can be registered per run without silently replacing an existing kind")
	var bad := AssaultSquadDefinition.new()
	bad.passenger_kinds = ["missing_kind"]
	_check(not wave._valid_definition(bad), "an unresolved passenger type rejects its whole preset rather than dropping a squad member")
	wave.set_enemy_max_health(35,true)
	_check(wave.spawn_assault_group("ladder"), "a developer health override still permits a valid full ladder group")
	var ladder := wave.get_carriers()[0]
	_freeze_actors(wave)
	_check(ladder.health == 35, "the active developer absolute health setting reaches newly spawned equipment")
	ladder.take_damage(10000)
	_freeze_actors(wave)
	var overridden := true
	for enemy in wave.get_enemies():
		overridden = overridden and enemy.health == 35
	_check(overridden, "the same per-run override reaches future exposed soldiers without sharing their health pool")
	f.fixture.free()
	await process_frame
