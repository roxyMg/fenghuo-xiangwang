extends SceneTree
## Transaction, routing and session regressions for the first combat prototype.

const MAP_SCENE_PATH := "res://scenes/dev/yongchang_map_lab.tscn"

class BuildTestMap extends YongchangGraybox:
	func is_buildable(cell: Vector2i) -> bool:
		return Rect2i(-30, -30, 100, 100).has_point(cell) and cell != Vector2i(4, 8)

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_build_transactions_and_network()
	_check_enemy_route_and_core()
	_check_wave_completion()
	await _check_real_wave_plans()
	await _check_entry_integration()
	print("Combat prototype checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_build_transactions_and_network() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var level := BuildTestMap.new()
	level.layout_kind = "compact"
	level.fortress_bounds = Rect2(0, 0, 160, 320)
	fixture.add_child(level)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(4, 8)
	level.add_child(core)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, core, wave, fixture)
	var initial_materials := session.materials
	_check(not manager.try_place(Vector2i(4, 8), "arrow")
		and not manager.try_place(Vector2i(-999, -999), "signal")
		and not manager.try_place(Vector2i(2, 2), "unknown")
		and session.materials == initial_materials and manager.get_buildings().is_empty(),
		"invalid ground, off-map and unknown purchases leave money and occupancy unchanged")
	_check(manager.try_place(Vector2i(12, 8), "signal") and session.materials == 97,
		"a signal relay charges its cost exactly once")
	var relay: DefenseBuilding = manager.get_buildings()[0]
	_check(relay.is_connected,
		"an exterior relay receives from the actual city edge despite the core node at origin")
	_check(not manager.try_place(Vector2i(12, 8), "arrow") and session.materials == 97,
		"an occupied cell rejects another purchase without charging")
	_check(manager.try_place(Vector2i(20, 8), "signal"), "a second relay can be placed")
	var downstream_relay: DefenseBuilding = manager.get_buildings()[1]
	_check(manager.try_place(Vector2i(26, 8), "arrow"), "an arrow terminal can be placed")
	var terminal: DefenseBuilding = manager.get_buildings()[2]
	_check(downstream_relay.is_connected and terminal.is_connected,
		"BFS crosses two relays and reaches a terminal exactly six cells away")
	_check(manager.try_place(Vector2i(32, 8), "arrow"), "a remote arrow can be placed")
	var remote: DefenseBuilding = manager.get_buildings()[3]
	_check(not remote.is_connected,
		"an arrow terminal cannot relay a signal to another terminal")
	var full_range := terminal.effective_range
	var full_interval := terminal.effective_interval
	var destruction_events: Array[int] = []
	relay.destroyed.connect(func(_building: DefenseBuilding): destruction_events.append(1))
	_check(relay.take_damage(1000) and not relay.take_damage(1)
		and destruction_events.size() == 1,
		"relay destruction reports once and rejects later damage")
	_check(not downstream_relay.is_connected and not terminal.is_connected
		and is_equal_approx(terminal.effective_range, full_range * 0.5)
		and is_equal_approx(terminal.effective_interval, full_interval / 0.3),
		"breaking the upstream relay immediately applies the specified fallback defense")
	_check(manager.try_place(Vector2i(12, 8), "signal") and terminal.is_connected,
		"a destroyed relay releases its cell and replacement reconnects the chain")
	for index in range(3):
		manager.rebuild_network()
	_check(is_equal_approx(terminal.effective_range, full_range)
		and is_equal_approx(terminal.effective_interval, full_interval),
		"reconnection and repeated BFS derive original stats without multiplying them again")
	manager.set_simulation_enabled(false)
	var before_rejected_purchase := session.materials
	_check(not manager.try_place(Vector2i(3, 3), "signal")
		and session.materials == before_rejected_purchase,
		"suspended comparison mode cannot purchase buildings")
	manager.set_simulation_enabled(true)
	session.start_night()
	_check(not manager.try_place(Vector2i(3, 3), "signal")
		and session.materials == before_rejected_purchase,
		"permanent construction is rejected at night without spending")
	session.report_night_cleared()
	session.advance_day()
	session.try_spend_materials(session.materials)
	_check(not manager.try_place(Vector2i(3, 3), "arrow") and session.materials == 0,
		"insufficient materials cannot create a building or negative balance")
	fixture.free()


func _check_enemy_route_and_core() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(4, 8)
	fixture.add_child(core)
	var route := _make_route("BentCoreRoute", PackedVector2Array([
		Vector2.ZERO, Vector2(100, 0), Vector2(100, 100)]), [1])
	route.position = Vector2(44, 172)
	fixture.add_child(route)
	var enemy := RouteEnemy.new()
	enemy.speed = 100.0
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	_check(enemy.configure(route, core), "an enemy accepts a valid transformed route")
	enemy._physics_process(1.5)
	_check(enemy.global_position.is_equal_approx(Vector2(144, 222)),
		"a large movement step consumes the corner instead of cutting diagonally")
	var frozen_position := enemy.global_position
	enemy.set_simulation_enabled(false)
	enemy._physics_process(10.0)
	_check(enemy.global_position == frozen_position and core.health == core.max_health,
		"a suspended route enemy neither moves nor attacks")
	enemy.set_simulation_enabled(true)
	enemy._physics_process(0.6)
	enemy._physics_process(1.1)
	var health_after_first_attack := core.health
	enemy._physics_process(1.1)
	_check(enemy.has_reached_endpoint and health_after_first_attack < core.max_health
		and core.health < health_after_first_attack and not enemy.is_dead,
		"an enemy at the real flag remains alive and repeatedly damages the core")
	var death_events: Array[int] = []
	enemy.died.connect(func(_enemy: RouteEnemy): death_events.append(1))
	_check(not enemy.take_damage(0) and not enemy.take_damage(-2),
		"zero and negative enemy damage cannot alter health")
	_check(enemy.take_damage(1000) and enemy.is_dead and enemy.health == 0
		and not enemy.take_damage(1) and death_events.size() == 1,
		"enemy overkill clamps health and emits death exactly once")
	var health_after_death := core.health
	enemy._physics_process(10.0)
	_check(core.health == health_after_death, "a killed enemy cannot damage the core again")
	var village_route := _make_route("VillageRoute", PackedVector2Array([
		Vector2(500, 100), Vector2(600, 100)]), [1])
	fixture.add_child(village_route)
	var raider := RouteEnemy.new()
	fixture.add_child(raider)
	raider.set_physics_process(false)
	raider.configure(village_route, core)
	raider._physics_process(10.0)
	raider._physics_process(3.0)
	_check(core.health == health_after_death,
		"a coastal raid ending away from the flag cannot remotely damage the core")
	fixture.free()


func _check_wave_completion() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := BuildTestMap.new()
	level.layout_kind = "compact"
	fixture.add_child(level)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	routes.add_child(_make_route("NightOne", PackedVector2Array([
		Vector2(500, 100), Vector2(600, 100)]), [1]))
	routes.add_child(_make_route("NightFive", PackedVector2Array([
		Vector2(500, 500), Vector2(600, 500)]), [5]))
	var fire_test := _make_route("CoverageOnly", PackedVector2Array([
		Vector2(500, 500), Vector2(600, 500)]), [1])
	fire_test.set_meta("spawn_enabled", false)
	routes.add_child(fire_test)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(4, 8)
	fixture.add_child(core)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, fixture)
	_check(wave._cached_routes.size() == 2,
		"explicitly disabled test paths are excluded without relying on their names")
	var player := PlayerController.new()
	fixture.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(450, 100)
	player.bind_combat(wave, session)
	var follower := Follower.new()
	fixture.add_child(follower)
	follower.set_physics_process(false)
	follower.bind(player, wave, session, 0)
	var player_weapon := player.get_node("Weapon") as Combatant
	var follower_weapon := follower.get_node("Weapon") as Combatant
	_check(player_weapon.attack_damage == follower_weapon.attack_damage
		and player_weapon.attack_range == follower_weapon.attack_range
		and player_weapon.attack_interval == follower_weapon.attack_interval,
		"the commander and mobile followers share the same weapon rules")
	_check(not player.attack_at(Vector2(500, 100)),
		"the commander cannot shoot during daytime preparation")
	var clear_events: Array[int] = []
	wave.night_cleared.connect(func(): clear_events.append(session.day))
	session.start_night()
	wave._physics_process(0.01)
	_check(wave.living_count > 0 and wave.pending_count > 0,
		"starting a real night creates enemies while retaining the pending queue")
	var first_enemy: RouteEnemy = wave.get_enemies()[0]
	var initial_health := first_enemy.health
	_check(player.attack_at(first_enemy.global_position)
		and first_enemy.health == initial_health - player_weapon.attack_damage,
		"a commander's aimed arrow damages a real registered enemy")
	_check(not player.attack_at(first_enemy.global_position)
		and first_enemy.health == initial_health - player_weapon.attack_damage,
		"weapon cooldown rejects a repeated immediate attack")
	follower._physics_process(1.0 / 60.0)
	_check(first_enemy.health == initial_health - player_weapon.attack_damage * 2,
		"a mobile follower automatically attacks a nearby enemy with the shared weapon")
	player.set_simulation_enabled(false)
	player_weapon._physics_process(10.0)
	_check(not player.attack_at(first_enemy.global_position),
		"reference suspension also prevents commander firing after cooldown time")
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)
		enemy.take_damage(1000)
	_check(session.phase == GameSession.Phase.NIGHT and clear_events.is_empty(),
		"killing the first group cannot clear a night while spawns are pending")
	for index in range(30):
		if session.phase != GameSession.Phase.NIGHT:
			break
		wave._physics_process(2.0)
		for enemy in wave.get_enemies():
			enemy.set_physics_process(false)
			enemy.take_damage(1000)
	_check(wave.pending_count == 0 and wave.living_count == 0
		and session.phase == GameSession.Phase.DAWN and clear_events == [1],
		"only an exhausted queue with zero survivors automatically clears the real night once")
	wave._physics_process(100.0)
	_check(clear_events == [1], "a cleared wave cannot report the same night again")
	fixture.free()


func _check_real_wave_plans() -> void:
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	root.add_child(level)
	await physics_frame
	await physics_frame
	var expected := [3, 6, 4, 3, 2]
	var people := [3, 6, 4, 8, 12]
	for night in range(1, 6):
		var fixture := Node2D.new()
		root.add_child(fixture)
		var session := GameSession.new()
		fixture.add_child(session)
		for _day in range(1, night):
			session.start_night()
			session.report_night_cleared()
			session.advance_day()
		var wave := WaveManager.new()
		fixture.add_child(wave)
		wave.bind(session, level, level.get_refuge_core(), fixture)
		wave.set_physics_process(false)
		session.start_night()
		_check(wave.pending_count == expected[night - 1]
			and wave.get_night_enemy_composition(night).total == people[night - 1],
			"real night %d separates queued targets from passengers and excludes coverage-test spawns" % night)
		wave._physics_process(100.0)
		var only_live_routes := true
		for enemy in wave.get_enemies():
			if enemy.route_id.begins_with("WallApproach"):
				only_live_routes = false
		_check(only_live_routes and wave.living_count == expected[night - 1],
			"real night %d generates only its enabled attack routes" % night)
		fixture.free()
	level.free()


func _check_entry_integration() -> void:
	var packed := load(MAP_SCENE_PATH) as PackedScene
	var lab := packed.instantiate() as Node2D
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await process_frame
	var session: GameSession = lab.session
	var wave: WaveManager = lab.wave
	_check(lab.build_manager.get_platform_batteries().size() == 12 and session.materials == 24,
		"all twelve existing wall platforms have garrisons without charging construction")
	_check(lab.build_manager.get_source_positions().size() == 1,
		"the refuge signal source is registered before the first tower is built")
	var old_battery_id: int = lab.build_manager.get_platform_batteries()[0].get_instance_id()
	_check(lab.followers.size() == 2 and lab.followers[0] is Follower
		and lab.followers[1] is Follower,
		"the F5 entry assembles two mobile followers alongside the commander")
	var build_cell := Vector2i(45, 28)
	var site: Vector2 = lab.level.cell_to_world(build_cell)
	lab.camera.zoom = Vector2.ONE
	lab._center_on(site)
	lab._select_build("arrow")
	var click := InputEventMouseButton.new()
	click.position = lab.get_canvas_transform() * site
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	lab._unhandled_input(click)
	_check(lab.build_manager.get_buildings().size() == 1
		and lab.build_manager.get_buildings()[0].grid_cell == build_cell
		and session.materials == 19,
		"map construction uses the click event coordinates after camera movement")
	lab._select_build("")
	var preview: OptionButton = lab.night_preview
	preview.select(5)
	preview.item_selected.emit(5)
	_check(wave.living_count == 0 and wave.pending_count == 0 and session.day == 1,
		"fixed fifth-night inspection cannot create an enemy wave or advance the day")
	session.start_night()
	wave.set_physics_process(false)
	wave._physics_process(0.01)
	_check(wave.living_count > 0, "the real first night creates a playable enemy")
	if wave.living_count > 0:
		var enemy: RouteEnemy = wave.get_enemies()[0]
		enemy.set_physics_process(false)
		var enemy_id := enemy.get_instance_id()
		var before_position := enemy.global_position
		var before_pending := wave.pending_count
		var before_core_health: int = lab.refuge_core.health
		lab.reference_check.button_pressed = true
		wave._physics_process(10.0)
		enemy._physics_process(10.0)
		_check(wave.pending_count == before_pending and enemy.global_position == before_position
			and lab.refuge_core.health == before_core_health,
			"reference comparison freezes the pending queue, route movement and core damage")
		lab.reference_check.button_pressed = false
		_check(is_instance_valid(enemy) and enemy.get_instance_id() == enemy_id
			and enemy.global_position == before_position and session.phase == GameSession.Phase.NIGHT,
			"returning to gameplay resumes the existing wave without replacing or teleporting it")
		_check(lab.build_manager.get_platform_batteries()[0].get_instance_id() == old_battery_id,
			"map comparison preserves the same fixed garrison instance")
		_check(lab.preview_night == 5 and session.day == 1,
			"the real wave leaves the independent route preview unchanged")
	var old_wave_id := wave.get_instance_id()
	var old_follower_id: int = lab.followers[0].get_instance_id()
	lab._on_restart_requested()
	await process_frame
	await process_frame
	var fresh: Node2D = current_scene
	_check(fresh != lab and fresh.session.phase == GameSession.Phase.PREPARATION
		and fresh.session.day == 1 and fresh.session.materials == 24,
		"restart constructs a new preparation session with the initial resources")
	_check(fresh.wave.get_instance_id() != old_wave_id
		and fresh.followers[0].get_instance_id() != old_follower_id
		and fresh.wave.living_count == 0 and fresh.wave.pending_count == 0
		and fresh.build_manager.get_buildings().is_empty(),
		"restart replaces followers, enemies and buildings without carrying old run references")
	_check(fresh.build_manager.get_platform_batteries().size() == 12
		and fresh.build_manager.get_platform_batteries()[0].get_instance_id() != old_battery_id,
		"restart recreates all twelve fixed garrisons without old references")
	fresh.free()


func _make_route(route_name: String, points: PackedVector2Array, nights: Array) -> Path2D:
	var route := Path2D.new()
	route.name = route_name
	route.curve = Curve2D.new()
	for point in points:
		route.curve.add_point(point)
	route.set_meta("kind", "enemy")
	route.set_meta("nights", nights)
	return route


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
