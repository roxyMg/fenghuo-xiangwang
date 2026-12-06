extends SceneTree
## Route obstacles must really block, take damage, and release both people and space.

class ObstacleTestMap extends YongchangGraybox:
	func is_buildable(cell: Vector2i) -> bool:
		return Rect2i(-8, -8, 32, 32).has_point(cell) and cell.y != 0

	func terrain_at(cell: Vector2i) -> String:
		return "road" if Rect2i(-8, -8, 32, 32).has_point(cell) and cell.y == 0 else "plain"

	func is_walkable(world_position: Vector2) -> bool:
		return Rect2(-256, -256, 1024, 1024).has_point(to_local(world_position))

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_purchase_and_physics()
	await _check_route_damage_and_resume()
	_check_real_map_placement()
	print("Roadblock checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var level := ObstacleTestMap.new()
	level.layout_kind = "compact"
	fixture.add_child(level)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(20, 20)
	level.add_child(core)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, core, wave, fixture)
	return {"fixture":fixture, "session":session, "level":level, "core":core,
		"wave":wave, "manager":manager}


func _check_purchase_and_physics() -> void:
	var f := _fixture()
	var fixture: Node2D = f.fixture
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	var level: YongchangGraybox = f.level
	_check(not manager.try_place(Vector2i(1, 0), "arrow")
		and manager.try_place(Vector2i(1, 0), "barricade") and session.materials == 97,
		"a road accepts a three-material obstacle while keeping ordinary towers off it")
	var barricade := manager.get_barricades()[0]
	_check(barricade.health == 48 and barricade.max_health == 48
		and barricade.network_role == "none" and not barricade.is_connected,
		"wood starts with independent 48 durability and has no signal role")
	_check(manager.get_buildings().size() == 1 and manager.get_defenses().is_empty()
		and manager.get_source_positions().size() == 1,
		"obstacles occupy purchased space without becoming defense, reception or scout facilities")
	_check(not manager.try_place(Vector2i(1, 0), "barricade")
		and not manager.try_place(Vector2i(1, 0), "signal") and session.materials == 97,
		"any existing obstacle rejects another purchase without charging")
	_check(manager.try_place(Vector2i(3, 0), "barricade"), "a separate obstacle can be placed")
	var second := manager.get_barricades()[1]
	_check(manager.get_blocking_barricade(Vector2(-32, 16), Vector2(160, 16)) == barricade
		and manager.get_blocking_barricade(Vector2(160, 16), Vector2(-32, 16)) == second,
		"segment queries select the first crossed obstacle in either direction")
	_check(manager.get_blocking_barricade(Vector2(-32, 60), Vector2(160, 60)) == null,
		"a route alongside wood is not spuriously blocked")
	_check(is_equal_approx(barricade.segment_hit_fraction(Vector2(-32, 16), Vector2(160, 16), 9),
		57.0 / 192.0), "swept intersections stop the enemy radius outside the timber")
	manager.set_simulation_enabled(false)
	_check(not barricade.is_blocking
		and manager.get_blocking_barricade(Vector2(-32, 16), Vector2(160, 16)) == null
		and not manager.try_remove(Vector2i(1, 0))
		and not manager.try_place(Vector2i(6, 0), "barricade"),
		"comparison mode suspends obstacles and rejects purchase or demolition")
	manager.set_simulation_enabled(true)
	_check(barricade.is_blocking and barricade.health == 48,
		"returning from comparison resumes the same undamaged obstacle")
	var actor := CharacterBody2D.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	var collision := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 11
	collision.shape = circle
	actor.add_child(collision)
	actor.position = Vector2(0, 16)
	fixture.add_child(actor)
	await physics_frame
	await physics_frame
	_check(actor.test_move(actor.global_transform, Vector2(70, 0)),
		"a real CharacterBody2D physically collides with the wooden obstacle")
	var before := session.materials
	_check(manager.try_remove(Vector2i(1, 0)) and not manager.try_remove(Vector2i(1, 0))
		and not barricade.is_blocking and session.materials == before + 2,
		"day demolition is once-only, releases blocking immediately, and refunds two materials")
	await physics_frame
	await physics_frame
	_check(not actor.test_move(actor.global_transform, Vector2(70, 0)),
		"demolishing the wood removes its actual physics body")
	actor.position = level.cell_to_world(Vector2i(6, 0))
	await physics_frame
	_check(not manager.try_place(Vector2i(6, 0), "barricade") and session.materials == before + 2,
		"construction cannot embed an already present allied physical actor")
	actor.queue_free()
	_check(manager.try_place(Vector2i(5, 1), "arrow")
		and manager.can_remove(Vector2i(5, 1))
		and manager.get_remove_refund(Vector2i(5, 1)) == 3,
		"day demolition also accepts a purchased tower and previews its three-material refund")
	var civilian := Node2D.new()
	civilian.position = level.cell_to_world(Vector2i(5, 0))
	fixture.add_child(civilian)
	civilian.add_to_group("damageable_villagers")
	_check(not manager.can_place(Vector2i(5, 0), "barricade"),
		"construction cannot embed a living civilian route actor")
	civilian.free()
	session.start_night()
	_check(not manager.try_place(Vector2i(7, 0), "barricade")
		and not manager.try_remove(Vector2i(3, 0)) and second.health == 48,
		"nighttime construction and demolition leave surviving wood untouched")
	session.report_night_cleared()
	session.advance_day()
	var events: Array[int] = []
	second.destroyed.connect(func(_building: DefenseBuilding): events.append(1))
	_check(not second.take_damage(0) and not second.take_damage(-1) and second.health == 48,
		"nonpositive damage cannot damage or destroy wood")
	_check(second.take_damage(100) and not second.take_damage(1) and events.size() == 1
		and manager.get_barricades().is_empty(),
		"lethal damage emits destruction once and immediately releases occupancy")
	_check(manager.try_place(Vector2i(3, 0), "barricade"),
		"a destroyed obstacle cell can be reused in the same frame")
	var old := manager.get_barricades()[0]
	manager.bind(session, level, f.core, f.wave, fixture)
	_check(manager.get_buildings().is_empty() and not old.is_blocking
		and old.is_queued_for_deletion(), "rebinding clears obstacle instances and collisions with other purchases")
	fixture.free()


func _check_route_damage_and_resume() -> void:
	var f := _fixture()
	var fixture: Node2D = f.fixture
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	_check(manager.try_place(Vector2i(1, 0), "barricade"), "route fixture places an obstacle")
	var barricade := manager.get_barricades()[0]
	var route := Path2D.new()
	route.curve = Curve2D.new()
	route.curve.add_point(Vector2(-32, 16))
	route.curve.add_point(Vector2(160, 16))
	route.name = "ObstacleRoute"
	fixture.add_child(route)
	var enemy := RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(route, f.core)
	enemy.bind_build_manager(manager)
	enemy._advance_along_route(1000.0)
	_check(enemy.global_position.is_equal_approx(Vector2(25, 16))
		and not enemy.has_reached_endpoint and is_equal_approx(enemy.progress, 57.0),
		"a large movement budget stops at the first wood instead of skipping through it")
	var position_before := enemy.global_position
	enemy._physics_process(0.1)
	_check(barricade.health == 40 and enemy.global_position == position_before,
		"a stopped enemy attacks obstacle durability instead of advancing along its route")
	enemy._physics_process(0.2)
	_check(barricade.health == 40, "attack cooldown prevents damage every rendered frame")
	enemy.set_simulation_enabled(false)
	manager.set_simulation_enabled(false)
	enemy._physics_process(20.0)
	_check(barricade.health == 40 and enemy.global_position == position_before,
		"comparison pauses both obstacle damage and enemy movement")
	enemy.set_simulation_enabled(true)
	manager.set_simulation_enabled(true)
	enemy._physics_process(0.7)
	_check(barricade.health == 40, "resuming comparison retains the partial attack cooldown")
	enemy._physics_process(0.11)
	_check(barricade.health == 32, "the retained cooldown expires normally after resuming")
	for _index in range(4):
		enemy._physics_process(1.0)
	_check(not barricade.is_blocking and manager.get_barricades().is_empty()
		and not enemy.has_reached_endpoint,
		"six default attacks break a 48-durability obstacle without completing its route early")
	enemy._physics_process(2.0)
	_check(enemy.has_reached_endpoint and enemy.global_position == Vector2(160, 16)
		and enemy.route_id == "ObstacleRoute" and enemy.progress == enemy.route_length,
		"after destruction the enemy resumes the exact original route to its endpoint")
	var wave: WaveManager = f.wave
	wave.bind(session, f.level, f.core, fixture)
	wave.bind_build_manager(manager)
	wave._spawn_enemy(route)
	var spawned := wave.get_enemies()[0]
	_check(spawned._build_manager == manager,
		"the wave injects obstacle queries into subsequently spawned enemies")
	spawned.bind_build_manager(null)
	wave.bind_build_manager(manager)
	_check(spawned._build_manager == manager,
		"rebinding a wave also updates currently living enemies")
	fixture.free()
	await process_frame


func _check_real_map_placement() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() \
		as YongchangGraybox
	fixture.add_child(level)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, level.get_refuge_core(), wave, fixture)
	_check(manager.can_place(Vector2i(28, 30), "barricade")
		and not manager.can_place(Vector2i(28, 30), "arrow"),
		"the actual enemy approach road supports wood while rejecting an arrow tower")
	_check(not manager.can_place(Vector2i(28, 25), "barricade")
		and not manager.can_place(Vector2i(23, 20), "barricade")
		and not manager.can_place(Vector2i(12, -1), "barricade"),
		"barbican, inner east and north gate openings cannot be sealed by construction")
	_check(not manager.can_place(Vector2i(3, 13), "barricade")
		and not manager.can_place(Vector2i(21, 49), "barricade"),
		"the refuge bridge and the southern village bridge reject wood")
	_check(not manager.can_place(Vector2i(12, -12), "barricade")
		and not manager.can_place(Vector2i(3, 7), "barricade")
		and not manager.can_place(Vector2i(10, 0), "barricade")
		and not manager.can_place(Vector2i(6, 8), "barricade"),
		"village assemblies, the refuge courtyard, walls and water remain protected")
	_check(level.terrain_at(Vector2i(3, 7)) == "road"
		and level.is_fixed_occupied(Vector2i(3, 7))
		and not level.is_buildable(Vector2i(3, 7))
		and not manager.can_place(Vector2i(3, 7), "barricade"),
		"road terrain under a fixed courtyard cannot bypass facility occupancy for wood")
	_check(not manager.can_place(Vector2i(999, 999), "barricade"),
		"off-map wood placement remains invalid")
	fixture.free()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)
