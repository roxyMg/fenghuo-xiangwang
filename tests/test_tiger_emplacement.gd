extends SceneTree
## Ignition, scatter geometry, real obstruction and equipment-only damage.

const TIGER_SCENE = preload("res://scenes/buildings/tiger_emplacement.tscn")
const CARRIER_SCENE = preload("res://scenes/actors/enemies/assault_carrier.tscn")
const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_scatter_and_reload()
	_check_freeze_and_destruction()
	_check_equipment_snapshot()
	await _check_visibility_and_priority()
	await _check_boat_shots()
	print("Tiger emplacement checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var session := GameSession.new()
	holder.add_child(session)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-512, -512, 1024, 1024)
	holder.add_child(map)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(10, 10)
	map.add_child(core)
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, map, core, holder)
	var tiger := TIGER_SCENE.instantiate() as TigerEmplacement
	holder.add_child(tiger)
	tiger.set_physics_process(false)
	tiger.bind(wave, session)
	tiger.set_connected(true)
	session.start_night()
	wave._pending_routes.clear()
	return {"holder":holder, "session":session, "map":map, "core":core,
		"wave":wave, "tiger":tiger}


func _enemy(f: Dictionary, point: Vector2) -> RouteEnemy:
	var enemy := RouteEnemy.new()
	enemy.max_health = 100
	f.holder.add_child(enemy)
	enemy.global_position = point
	enemy.set_physics_process(false)
	f.wave._enemies.append(enemy)
	return enemy


func _check_scatter_and_reload() -> void:
	var f := _fixture()
	var tiger: TigerEmplacement = f.tiger
	var first := _enemy(f, Vector2(80, 0))
	var second := _enemy(f, Vector2(100, 30))
	var side := _enemy(f, Vector2(90, 100))
	var rear := _enemy(f, Vector2(-120, 0))
	var far := _enemy(f, Vector2(200, 0))
	_check(tiger.health == 90 and tiger.footprint_size == Vector2i(1, 2)
		and tiger.get_occupied_cells() == [tiger.grid_cell, tiger.grid_cell + Vector2i.DOWN] and tiger.network_role == "terminal",
		"the independent cannon reserves one column of two cells and receives signal without forwarding it")
	tiger._physics_process(0.01)
	_check(first.health == 100 and second.health == 100
		and tiger.get_combat_status().begins_with("点火"),
		"acquiring an enemy begins a visible ignition rather than instantly dealing scatter damage")
	tiger._physics_process(DefenseRules.TIGER_IGNITION_SECONDS + 0.01)
	_check(first.health == 92 and second.health == 92 and side.health == 100
		and rear.health == 100 and far.health == 100,
		"one cannon blast damages every in-range enemy in its locked forward cone only once")
	var cooldown := tiger._cooldown
	tiger._physics_process(0.2)
	_check(first.health == 92 and tiger._cooldown < cooldown
		and tiger.get_combat_status().begins_with("装填"),
		"the cannon reloads after its blast and cannot damage the group again during that interval")
	tiger.set_connected(false)
	_check(is_equal_approx(tiger.effective_range, DefenseRules.TIGER_RANGE * 0.5)
		and is_equal_approx(tiger.effective_interval, DefenseRules.TIGER_INTERVAL / 0.3),
		"an isolated cannon uses the existing terminal fallback range and firing cadence")
	f.holder.free()


func _check_freeze_and_destruction() -> void:
	var f := _fixture()
	var tiger: TigerEmplacement = f.tiger
	var enemy := _enemy(f, Vector2(80, 0))
	tiger._physics_process(0.01)
	var remaining := tiger._ignition_remaining
	tiger.set_simulation_enabled(false)
	tiger._physics_process(10.0)
	_check(tiger._ignition_remaining == remaining and enemy.health == 100,
		"reference inspection freezes ignition and does not silently fire the cannon")
	tiger.set_simulation_enabled(true)
	tiger._physics_process(remaining + 0.01)
	var cooldown := tiger._cooldown
	var smoke := tiger._smoke_remaining
	f.session.report_core_destroyed()
	tiger._physics_process(10.0)
	_check(enemy.health == 92 and tiger._cooldown == cooldown and tiger._smoke_remaining == smoke,
		"resuming finishes the same shot while the finished run freezes reload and effects")
	f.holder.free()
	f = _fixture()
	tiger = f.tiger
	enemy = _enemy(f, Vector2(80, 0))
	tiger._physics_process(0.01)
	tiger.take_damage(1000)
	tiger._physics_process(10.0)
	_check(enemy.health == 100 and not tiger.is_operational,
		"destroying a cannon during ignition prevents its pending shot")
	f.holder.free()


func _check_equipment_snapshot() -> void:
	var f := _fixture()
	var carrier := CARRIER_SCENE.instantiate() as AssaultCarrier
	f.holder.add_child(carrier)
	carrier.set_physics_process(false)
	var definition := AssaultSquadDefinition.new()
	definition.carrier_kind = "ladder"
	definition.max_health = DefenseRules.TIGER_DAMAGE
	carrier.configure_assault(PackedVector2Array([Vector2(80, 0), Vector2(120, 0)]),
		f.core, definition)
	f.wave._enemies.append(carrier)
	var released: Array[RouteEnemy] = []
	carrier.squad_released.connect(func(actor: RouteEnemy, reason: String) -> void:
		if reason == "destroyed":
			for index in (actor as AssaultCarrier).passenger_count:
				released.append(_enemy(f, Vector2(90 + index, 0))))
	_check(f.wave.get_enemies().size() == 1 and carrier.passenger_count == 6,
		"a protected ladder exposes only its equipment health before its squad is released")
	f.tiger._physics_process(0.01)
	f.tiger._physics_process(DefenseRules.TIGER_IGNITION_SECONDS + 0.01)
	var intact := released.size() == 6
	for enemy in released:
		intact = intact and enemy.health == 100
	_check(carrier.is_dead and intact,
		"breaking a ladder releases six ordinary actors without hitting the newly released group in the same blast")
	f.holder.free()


func _wall(f: Dictionary, point: Vector2) -> StaticBody2D:
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(4, 60)
	collision.shape = shape
	wall.add_child(collision)
	f.map.add_child(wall)
	wall.position = point
	return wall


func _check_visibility_and_priority() -> void:
	var f := _fixture()
	var tiger: TigerEmplacement = f.tiger
	var near := _enemy(f, Vector2(50, -60))
	var blocked := _enemy(f, Vector2(100, 0))
	var priority := _enemy(f, Vector2(100, 100))
	_check(f.wave.set_focus_area(Vector2(100, 50), 70)
		and tiger.get_attack_target() == blocked,
		"a legal marked enemy takes priority over a nearer enemy outside the ordered area")
	var wall := _wall(f, Vector2(40, 0))
	await physics_frame
	await physics_frame
	_check(tiger.get_attack_target() == priority,
		"a blocked first marked target does not hide the next visible marked target")
	f.wave.clear_focus_area()
	_check(tiger.get_attack_target() == near,
		"without an active mark the cannon returns to the nearest visible ordinary enemy")
	wall.free()
	near.global_position = Vector2(300, 0)
	priority.global_position = Vector2(300, 100)
	await physics_frame
	await physics_frame
	tiger._physics_process(0.01)
	_wall(f, Vector2(40, 0))
	await physics_frame
	await physics_frame
	tiger._physics_process(DefenseRules.TIGER_IGNITION_SECONDS + 0.01)
	_check(blocked.health == 100 and tiger._cooldown > 0.0,
		"the blast rechecks real obstruction at impact when a wall appears during ignition")
	f.holder.free()
	await process_frame


func _check_boat_shots() -> void:
	var f := _fixture()
	var template := MAP_SCENE.instantiate()
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = (template.get_node("Ground") as TileMapLayer).tile_set
	var atlas := ground.tile_set.get_source(0) as TileSetAtlasSource
	var coordinates: Dictionary = {}
	for index in atlas.get_tiles_count():
		var cell := atlas.get_tile_id(index)
		coordinates[str(atlas.get_tile_data(cell, 0).get_custom_data("terrain"))] = cell
	f.map.add_child(ground)
	for y in range(-5, 5):
		for x in range(-5, 5):
			ground.set_cell(Vector2i(x, y), 0, coordinates["plain"])
	for x in range(-2, 1):
		ground.set_cell(Vector2i(x, 0), 0, coordinates["water"])
	template.free()
	var carrier := CARRIER_SCENE.instantiate() as AssaultCarrier
	f.holder.add_child(carrier)
	carrier.set_physics_process(false)
	carrier.configure_assault(PackedVector2Array([Vector2(16, 16), Vector2(28, 16)]),
		f.core, AssaultSquadDefinition.new())
	f.wave._enemies.append(carrier)
	f.tiger.global_position = Vector2(-112, 16)
	await physics_frame
	await physics_frame
	var health := carrier.health
	f.tiger._physics_process(0.01)
	f.tiger._physics_process(DefenseRules.TIGER_IGNITION_SECONDS + 0.01)
	_check(carrier.health == health - DefenseRules.TIGER_DAMAGE
		and carrier.passenger_count == 6 and f.wave.get_enemies().size() == 1,
		"the cannon can hit a waterborne boat while all six protected passengers remain off the target list")
	_wall(f, Vector2(-88, 16))
	await physics_frame
	await physics_frame
	_check(f.tiger.get_attack_target() == null,
		"permitting fire over water still leaves a real wall able to block the boat")
	f.holder.free()
	await process_frame


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)
