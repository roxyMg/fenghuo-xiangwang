extends SceneTree
## Every paid deployable can be reclaimed once without changing fixed defenses.

class DemolitionMap extends YongchangGraybox:
	func is_buildable(cell: Vector2i) -> bool:
		return Rect2i(0, 0, 28, 28).has_point(cell)

	func is_fixed_occupied(_cell: Vector2i) -> bool:
		return false

	func terrain_at(cell: Vector2i) -> String:
		return "plain" if is_buildable(cell) else "outside"

	func is_walkable(point: Vector2) -> bool:
		return map_bounds.has_point(to_local(point))

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_paid_buildings()
	await _check_restrictions_and_unlimited()
	await _check_barracks_lifetime()
	print("Building demolition checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var level := DemolitionMap.new()
	level.layout_kind = "compact"
	level.map_bounds = Rect2(-256, -256, 1280, 1280)
	level.fortress_bounds = Rect2(-192, -192, 64, 64)
	holder.add_child(level)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(-5, -5)
	level.add_child(core)
	var session := GameSession.new()
	session.rules = SessionRules.new()
	session.rules.initial_materials = 100
	holder.add_child(session)
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, holder)
	var manager := BuildManager.new()
	holder.add_child(manager)
	manager.bind(session, level, core, wave, holder)
	return {"holder":holder, "level":level, "core":core, "session":session,
		"wave":wave, "manager":manager}


func _check_paid_buildings() -> void:
	var f := _fixture()
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	var anchor := Vector2i(3, 3)
	var expected_refunds := {"arrow":3, "signal":2, "tiger":5, "barricade":2, "barracks":5}
	for kind: String in expected_refunds:
		var reserve := session.materials
		var cost: int = BuildManager.COSTS[kind]
		var placed := manager.try_place(anchor, kind)
		var building := manager.get_building_at(anchor)
		var size := manager.get_footprint_size(kind)
		var far_cell := anchor + size - Vector2i.ONE
		_check(placed and building != null and manager.can_remove(far_cell)
			and manager.get_remove_refund(far_cell) == expected_refunds[kind],
			"%s previews its rounded sixty-percent refund from any occupied cell" % kind)
		_check(manager.try_remove(far_cell) and not manager.try_remove(anchor)
			and manager.get_building_at(anchor) == null and manager.get_building_at(far_cell) == null
			and session.materials == reserve - cost + int(expected_refunds[kind]),
			"%s demolition releases every cell and returns the paid refund exactly once" % kind)
		await physics_frame
		await physics_frame
	_check(not manager.can_remove(Vector2i(-5, -5))
		and not manager.try_remove(Vector2i(-5, -5))
		and not manager.can_remove(Vector2i(999, 999)),
		"the refuge and empty or out-of-map cells are not player purchases")
	manager.try_place(anchor, "arrow")
	var destroyed := manager.get_building_at(anchor)
	var reserve := session.materials
	destroyed.take_damage(10000)
	_check(not manager.can_remove(anchor) and not manager.try_remove(anchor)
		and manager.get_remove_refund(anchor) == 0 and session.materials == reserve,
		"combat destruction gives no refund and cannot be claimed afterwards")
	manager.try_place(anchor, "signal")
	var relay := manager.get_building_at(anchor)
	relay.take_damage(10)
	var sources_before := manager.get_source_positions().size()
	reserve = session.materials
	var repeated_results: Array[bool] = []
	var listener := func(_amount: int): repeated_results.append(manager.try_remove(anchor))
	session.materials_changed.connect(listener)
	var removed := manager.try_remove(anchor)
	session.materials_changed.disconnect(listener)
	_check(removed and session.materials == reserve + 2 and repeated_results == [false]
		and manager.get_buildings().is_empty()
		and manager.get_source_positions().size() <= sources_before,
		"a damaged surviving relay refunds once and resource callbacks cannot reclaim it again")
	f.holder.free()
	await process_frame


func _check_restrictions_and_unlimited() -> void:
	var f := _fixture()
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	var anchor := Vector2i(3, 3)
	manager.try_place(anchor, "arrow")
	var building := manager.get_building_at(anchor)
	var reserve := session.materials
	session.start_night()
	_check(not manager.can_remove(anchor) and not manager.try_remove(anchor)
		and not session.try_refund_demolition(3) and session.materials == reserve
		and building.is_operational, "night rejects both removal and late resource refunds")
	session.report_night_cleared()
	_check(not manager.try_remove(anchor) and not session.try_refund_demolition(3)
		and session.materials == reserve, "dawn cannot refund or remove a surviving building")
	session.advance_day()
	reserve = session.materials
	manager.set_simulation_enabled(false)
	_check(not manager.try_remove(anchor) and session.materials == reserve,
		"suspended comparison cannot demolish a live compact-map purchase")
	manager.set_simulation_enabled(true)
	f.level.layout_kind = "historical"
	_check(not manager.try_remove(anchor) and session.materials == reserve,
		"reference geometry rejects demolition even before simulation is suspended")
	f.level.layout_kind = "compact"
	_check(not session.try_refund_demolition(-1) and session.try_refund_demolition(0)
		and session.materials == reserve, "negative refunds fail while a free removal grants no resources")
	_check(manager.try_remove(anchor) and session.materials == reserve + 3,
		"the original paid purchase can be reclaimed after daytime resumes")
	session.set_unlimited_materials(true)
	reserve = session.materials
	manager.try_place(anchor, "tiger")
	session.set_unlimited_materials(false)
	_check(manager.can_remove(anchor) and manager.get_remove_refund(anchor) == 0
		and manager.try_remove(anchor) and session.materials == reserve,
		"an unlimited-mode free building cannot mint finite reserves when that mode is disabled")
	manager.try_place(anchor, "arrow")
	reserve = session.materials
	session.set_unlimited_materials(true)
	_check(manager.get_remove_refund(anchor) == 3 and manager.try_remove(anchor)
		and session.materials == reserve + 3,
		"enabling developer unlimited mode preserves the refund for a previously paid building")
	session.set_unlimited_materials(false)
	manager.try_place(anchor, "signal")
	reserve = session.materials
	session.report_core_destroyed()
	_check(not manager.try_remove(anchor) and not session.try_refund_demolition(2)
		and session.materials == reserve, "a finished run rejects every demolition and refund")
	f.holder.free()
	await process_frame


func _check_barracks_lifetime() -> void:
	var f := _fixture()
	var manager: BuildManager = f.manager
	var session: GameSession = f.session
	var anchor := Vector2i(4, 4)
	var player := load("res://scenes/actors/player.tscn").instantiate() as PlayerController
	f.holder.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(700, 700)
	manager.try_place(anchor, "barracks")
	var barracks := manager.get_building_at(anchor) as Barracks
	barracks.set_physics_process(false)
	barracks.bind_garrison_context(player, f.wave, session, f.level, null, manager, f.holder, 2)
	var soldiers: Array[Follower] = []
	barracks.soldier_spawned.connect(func(soldier: Follower):
		soldier.set_physics_process(false)
		soldiers.append(soldier))
	await physics_frame
	await physics_frame
	barracks._physics_process(0.81)
	_check(soldiers.size() == 1 and barracks.pending_count == 2,
		"the real paid barracks can have one deployed soldier and two pending recruits")
	var actor := CharacterBody2D.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 6.0
	collision.shape = shape
	actor.add_child(collision)
	f.holder.add_child(actor)
	actor.global_position = barracks.global_position + Vector2(-80, 0)
	await physics_frame
	await physics_frame
	_check(actor.test_move(actor.global_transform, Vector2(160, 0)),
		"the barracks has a real blocking body before deliberate demolition")
	var reserve := session.materials
	_check(manager.try_remove(anchor + Vector2i(2, 2)) and session.materials == reserve + 5
		and not barracks.is_blocking and manager.get_barracks().is_empty(),
		"demolishing from the far barracks corner cancels production and returns five materials")
	await physics_frame
	await physics_frame
	_check(not actor.test_move(actor.global_transform, Vector2(160, 0))
		and soldiers.size() == 1 and is_instance_valid(soldiers[0]) and not soldiers[0].is_dead,
		"the barracks body disappears while its already deployed soldier remains independent")
	f.holder.free()
	await process_frame


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)
