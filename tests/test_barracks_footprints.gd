extends SceneTree
## Multi-cell purchases, real passive collision and a finite squad share one run.

class BarracksTestMap extends YongchangGraybox:
	var terrain_overrides: Dictionary = {}
	var occupied: Dictionary = {}

	func terrain_at(cell: Vector2i) -> String:
		if not Rect2i(-8, -8, 32, 32).has_point(cell):
			return "outside"
		return terrain_overrides.get(cell, "plain")

	func is_fixed_occupied(cell: Vector2i) -> bool:
		return occupied.has(cell)

	func is_buildable(cell: Vector2i) -> bool:
		return terrain_at(cell) == "plain" and not is_fixed_occupied(cell)

	func is_walkable(point: Vector2) -> bool:
		return map_bounds.has_point(to_local(point)) \
			and terrain_at(world_to_cell(point)) != "water"

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_footprints_and_release()
	await _check_production_and_exit()
	print("Barracks footprint checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var level := BarracksTestMap.new()
	level.layout_kind = "compact"
	level.map_bounds = Rect2(-256, -256, 1024, 1024)
	fixture.add_child(level)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	fixture.add_child(session)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(-5, -5)
	level.add_child(core)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, fixture)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, level, core, wave, fixture)
	wave.bind_build_manager(manager)
	var player := load("res://scenes/actors/player.tscn").instantiate() as PlayerController
	fixture.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(600, 600)
	return {"fixture": fixture, "level": level, "session": session, "core": core,
		"wave": wave, "manager": manager, "player": player}


func _check_footprints_and_release() -> void:
	var f := _fixture()
	var manager: BuildManager = f.manager
	var level: BarracksTestMap = f.level
	var session: GameSession = f.session
	var anchor := Vector2i(4, 4)
	var singles := true
	for kind: String in ["arrow", "signal", "barricade"]:
		singles = singles and manager.get_footprint_size(kind) == Vector2i.ONE \
			and manager.get_footprint_cells(anchor, kind) == [anchor]
	_check(singles and manager.get_footprint_size("barracks") == Vector2i(3, 3)
		and manager.get_footprint_size("tiger") == Vector2i(1, 2)
		and manager.get_footprint_size("outpost") == Vector2i.ZERO,
		"single-cell purchases remain compact, tiger declares one-by-two, barracks three-by-three and outpost is removed")
	_check(manager.get_footprint_cells(anchor, "barracks").size() == 9
		and manager.get_footprint_rect(anchor, "barracks") == Rect2(128, 128, 96, 96)
		and manager.get_footprint_cells(anchor, "unknown").is_empty(),
		"preview cells and world bounds cover the entire anchored purchase without inventing unknown kinds")
	var cannon_anchor := Vector2i(-2, 1)
	var cannon_cells := manager.get_footprint_cells(cannon_anchor, "tiger")
	level.occupied[cannon_anchor + Vector2i.RIGHT] = true
	level.terrain_overrides[cannon_anchor + Vector2i.DOWN] = "water"
	_check(not manager.can_place(cannon_anchor, "tiger"), "water in the southern cannon cell blocks placement")
	level.terrain_overrides.clear()
	_check(cannon_cells == [cannon_anchor, cannon_anchor + Vector2i.DOWN]
		and manager.get_footprint_rect(cannon_anchor, "tiger") == Rect2(-64, 32, 32, 64)
		and manager.try_place(cannon_anchor, "tiger"),
		"the narrow cannon fits beside an occupied eastern cell at its preview footprint")
	var cannon := manager.get_building_at(cannon_anchor) as TigerEmplacement
	_check(cannon != null and cannon.global_position == Vector2(-48, 64)
		and manager.get_building_at(cannon_anchor + Vector2i.DOWN) == cannon
		and manager.get_building_at(cannon_anchor + Vector2i.RIGHT) == null,
		"both preview cells identify the centred cannon and the eastern column remains free")
	if cannon != null:
		cannon.take_damage(10000)
	await process_frame
	level.occupied.clear()
	level.terrain_overrides[anchor + Vector2i(2, 2)] = "water"
	_check(not manager.try_place(anchor, "barracks") and session.materials == 92
		and manager.get_buildings().is_empty(),
		"water in the far corner rejects the whole purchase without payment or a partial building")
	level.terrain_overrides.clear()
	level.occupied[anchor + Vector2i(1, 1)] = true
	_check(not manager.try_place(anchor, "barracks") and session.materials == 92,
		"a non-anchor fixed facility cell prevents a large purchase")
	level.occupied.clear()
	_check(not manager.try_place(Vector2i(23, 23), "barracks") and session.materials == 92,
		"a footprint crossing the world boundary fails before spending")
	manager.try_place(anchor + Vector2i(2, 2), "arrow")
	var previous := session.materials
	_check(not manager.try_place(anchor, "barracks") and session.materials == previous,
		"a previously purchased tower in the far corner also rejects overlap atomically")
	manager.get_buildings()[0].take_damage(10000)
	await process_frame
	_check(manager.try_place(anchor, "barracks") and session.materials == previous - 8,
		"a valid entire footprint charges eight materials for its building and one initial squad")
	var barracks := manager.get_building_at(anchor) as Barracks
	barracks.set_physics_process(false)
	var full_reservation := barracks != null
	for cell in manager.get_footprint_cells(anchor, "barracks"):
		full_reservation = full_reservation and manager.get_building_at(cell) == barracks \
			and not manager.can_place(cell, "signal")
	_check(full_reservation and barracks.get_occupied_cells().size() == 9
		and barracks.global_position == Vector2(176, 176),
		"all nine reserved cells identify the same centred building and reject later one-cell purchases")
	_check(barracks.health == 100 and barracks.network_role == "none"
		and manager.get_defenses().is_empty() and manager.get_barricades().is_empty()
		and manager.get_barracks().size() == 1 and manager.can_remove(anchor),
		"the passive barracks is neither relay nor turret and permits deliberate daylight demolition")
	await physics_frame
	await physics_frame
	var actor := CharacterBody2D.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 11.0
	collision.shape = shape
	actor.add_child(collision)
	f.fixture.add_child(actor)
	actor.global_position = Vector2(100, 176)
	var hit := actor.move_and_collide(Vector2(100, 0))
	_check(hit != null and actor.global_position.x <= 119.1
		and manager.get_blocking_barricade(Vector2(100, 176), Vector2(260, 176)) == barracks,
		"the declared three-cell building blocks real ally collision and copied-route obstacle sweeps")
	manager.set_simulation_enabled(false)
	await physics_frame
	await physics_frame
	actor.global_position = Vector2(100, 176)
	_check(actor.move_and_collide(Vector2(160, 0)) == null
		and manager.get_blocking_barricade(Vector2(100, 176), Vector2(260, 176)) == null,
		"H-style suspension disables both the physical body and logical blocker")
	manager.set_simulation_enabled(true)
	barracks.take_damage(10000)
	var released := true
	for cell in manager.get_footprint_cells(anchor, "barracks"):
		released = released and manager.get_building_at(cell) == null
	_check(released and manager.get_buildings().is_empty(),
		"destruction releases every reserved cell immediately instead of leaving eight ghost cells")
	f.fixture.free()
	await process_frame


func _check_production_and_exit() -> void:
	var f := _fixture()
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	var anchor := Vector2i(4, 4)
	manager.try_place(anchor, "barracks")
	var barracks := manager.get_building_at(anchor) as Barracks
	barracks.set_physics_process(false)
	var spawned: Array[Follower] = []
	barracks.soldier_spawned.connect(func(soldier: Follower):
		soldier.set_physics_process(false)
		spawned.append(soldier))
	_check(barracks.bind_garrison_context(f.player, f.wave, session, f.level, null,
		manager, f.fixture, 2), "the current run binds one finite paid-for squad")
	# Cell (7,5) lies just outside the centre of the only east-facing exit.
	manager.try_place(Vector2i(7, 5), "barricade")
	await physics_frame
	await physics_frame
	barracks._physics_process(1.0)
	_check(spawned.is_empty() and barracks.pending_count == 3 and barracks.is_exit_blocked,
		"a real wooden obstacle at the exit defers production without consuming a soldier")
	manager.try_remove(Vector2i(7, 5))
	await process_frame
	await physics_frame
	barracks._physics_process(0.81)
	_check(spawned.size() == 1 and spawned[0].get("unit_kind") == "shield"
		and spawned[0].has_reached_guard_position
		and spawned[0].global_position.distance_to(barracks.get_spawn_exit()) <= 50,
		"clearing the exit produces the shield at a safe local guard point rather than at the commander")
	barracks._physics_process(0.4)
	barracks.set_simulation_enabled(false)
	barracks.set_level(f.level)
	barracks._physics_process(4.0)
	_check(spawned.size() == 1 and barracks.pending_count == 2,
		"H freezes the pending production timer while navigation is rebound")
	barracks.set_simulation_enabled(true)
	await physics_frame
	await physics_frame
	barracks._physics_process(0.41)
	_check(spawned.size() == 2 and spawned[1].get("unit_kind") == "spear",
		"the retained half-finished timer resumes into the first spear without restarting the squad")
	session.start_night()
	barracks._physics_process(5.0)
	_check(spawned.size() == 2 and barracks.pending_count == 1,
		"night combat preserves the paid-for remainder instead of generating reinforcements")
	session.report_night_cleared()
	await physics_frame
	await physics_frame
	barracks._physics_process(0.81)
	_check(spawned.size() == 3 and spawned[2].get("unit_kind") == "spear"
		and barracks.pending_count == 0 and session.materials == 91,
		"dawn completes exactly one shield and two spears without extra purchase charges")
	barracks.bind_garrison_context(f.player, f.wave, session, f.level, null,
		manager, f.fixture, 2)
	spawned[1].take_damage(10000)
	barracks._physics_process(10.0)
	_check(barracks.produced_count == 3 and spawned.size() == 3,
		"rebinding or a squad casualty cannot generate free replacement soldiers")
	barracks.take_damage(10000)
	_check(is_instance_valid(spawned[0]) and not spawned[0].is_dead,
		"destroying the origin barracks leaves its already deployed soldiers in the battle")
	f.fixture.free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
	print("PASS " if condition else "FAIL ", message)
