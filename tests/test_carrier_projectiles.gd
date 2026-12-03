extends "res://tests/test_sword_raider.gd"
## Boat protection must still leave the actual boat hittable across water.

const BOAT_SCENE = preload("res://scenes/actors/enemies/assault_carrier.tscn")
const BOAT_PRESET = preload("res://data/enemies/boat_squad.tres")
const GROUND_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")


func _run() -> void:
	var f := _fixture(false)
	var template = GROUND_SCENE.instantiate()
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = (template.get_node("Ground") as TileMapLayer).tile_set
	var atlas := ground.tile_set.get_source(0) as TileSetAtlasSource
	var coordinates: Dictionary = {}
	for index in atlas.get_tiles_count():
		var cell := atlas.get_tile_id(index)
		coordinates[str(atlas.get_tile_data(cell, 0).get_custom_data("terrain"))] = cell
	f.map.add_child(ground)
	for y in range(-5,5):
		for x in range(-5,5):
			ground.set_cell(Vector2i(x,y),0,coordinates["plain"])
	for x in range(-2,1):
		ground.set_cell(Vector2i(x,0),0,coordinates["water"])
	template.free()
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(f.session,f.map,f.core,f.fixture)
	wave._pending_routes.clear()
	wave._night_active = false
	var boat := BOAT_SCENE.instantiate() as AssaultCarrier
	f.fixture.add_child(boat)
	boat.set_physics_process(false)
	boat.configure_assault(PackedVector2Array([Vector2(16,16),Vector2(28,16)]),f.core,BOAT_PRESET)
	wave._enemies.append(boat)
	var bow := Combatant.new()
	f.fixture.add_child(bow)
	bow.set_physics_process(false)
	bow.global_position = Vector2(-112,16)
	bow.bind(wave,f.session)
	await physics_frame
	await physics_frame
	var before := boat.health
	_check(bow.fire_at(boat.global_position) and boat.health==before-4
		and wave.get_enemies().size()==1,
		"a real bow damages the only boat target across native water tiles without exposing passengers")
	bow._physics_process(0.6)
	before = boat.health
	_check(bow.auto_attack()==boat and boat.health==before-4,
		"automatic mobile bow fire can also acquire the waterborne transport")
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(4,40)
	shape.shape = rectangle
	wall.add_child(shape)
	f.map.add_child(wall)
	wall.position = Vector2(-88,16)
	await physics_frame
	await physics_frame
	bow._physics_process(0.6)
	before = boat.health
	bow.fire_at(boat.global_position)
	_check(boat.health==before,"allowing shots over water never ignores a real wall before the boat")
	wall.queue_free()
	ground.set_cell(Vector2i(-2,0),0,coordinates["ridge"])
	await process_frame
	await physics_frame
	await physics_frame
	bow._physics_process(0.6)
	bow.fire_at(boat.global_position)
	_check(boat.health==before,"ridge terrain still stops a boat shot after water body filtering")
	ground.set_cell(Vector2i(-2,0),0,coordinates["water"])
	wave._enemies.erase(boat)
	boat.queue_free()
	var route := _route(PackedVector2Array([Vector2(16,16),Vector2(112,16)]))
	f.fixture.add_child(route)
	wave._spawn_enemy(route)
	var ordinary := wave.get_enemies()[0]
	ordinary.set_simulation_enabled(false)
	await physics_frame
	await physics_frame
	bow._physics_process(0.6)
	before = ordinary.health
	bow.fire_at(ordinary.global_position)
	_check(ordinary.health==before,"ordinary land targets retain the existing water-cover rule")
	ordinary.set_meta("assault_entry_state","disembarking")
	bow._physics_process(0.6)
	bow.fire_at(ordinary.global_position)
	_check(ordinary.health==before-4,"already released disembarking soldiers are individually hittable across water")
	ordinary.set_meta("assault_entry_state","climbing")
	bow._physics_process(0.6)
	before = ordinary.health
	bow.fire_at(ordinary.global_position)
	_check(ordinary.health==before-4,"exposed soldiers climbing over the moat remain individually hittable")
	f.fixture.free()
	await process_frame
	print("Carrier projectile checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
