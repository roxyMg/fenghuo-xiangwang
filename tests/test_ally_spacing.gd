extends SceneTree
## Exercise real tiny CharacterBody2D contacts and terrain-safe command destinations.

const SPACING_SCRIPT = preload("res://scripts/systems/ally_spacing.gd")
const PLAYER_SCENE = preload("res://scenes/actors/player.tscn")
const FOLLOWER_SCENE = preload("res://scenes/actors/follower.tscn")
const SOLDIER_SCENE = preload("res://scenes/actors/ground_soldier.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _wall(parent: Node2D, point: Vector2, size: Vector2) -> StaticBody2D:
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = point
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	wall.add_child(collision)
	parent.add_child(wall)
	return wall


func _run() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-256,-256,512,512)
	fixture.add_child(map)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var commander := PLAYER_SCENE.instantiate() as PlayerController
	commander.scale = Vector2.ONE * 0.65
	fixture.add_child(commander)
	commander.set_physics_process(false)
	commander.global_position = Vector2(-96,96)
	var first := FOLLOWER_SCENE.instantiate() as Follower
	first.scale = Vector2.ONE * 0.65
	fixture.add_child(first)
	first.set_physics_process(false)
	first.bind(commander,wave,session,0)
	first.bind_navigation(map)
	var second := SOLDIER_SCENE.instantiate() as GroundSoldier
	fixture.add_child(second)
	second.set_physics_process(false)
	second.bind(commander,wave,session,1)
	second.bind_navigation(map)
	var untouched := PLAYER_SCENE.instantiate() as PlayerController
	fixture.add_child(untouched)
	untouched.set_physics_process(false)
	untouched.global_position = Vector2(160,160)
	var spacing := SPACING_SCRIPT.new() as AllySpacingManager
	fixture.add_child(spacing)
	spacing.set_physics_process(false)
	spacing.bind(session,map,null,null,commander,[first,second])
	await physics_frame
	var first_shape := first.get_node("CollisionShape2D") as CollisionShape2D
	var second_shape := second.get_node("CollisionShape2D") as CollisionShape2D
	_check(first.collision_mask == 3 and second.collision_mask == 3
		and first.collision_layer == 2 and second.collision_layer == 2,
		"only registered allies opt into friendly contacts while retaining terrain collision")
	_check(is_equal_approx(first_shape.shape.radius * first.scale.x,6.0)
		and is_equal_approx(second_shape.shape.radius,6.0),
		"followers and barracks soldiers receive the same small six-world-unit radius")
	_check(first_shape.shape != second_shape.shape
		and untouched.collision_mask == 1 and untouched.get_node("CollisionShape2D").shape.radius == 11.0,
		"per-run shapes do not modify a shared packed scene or unrelated actor")
	_check(not spacing.add_actor(first),"recruit registration is idempotent")
	commander.global_position = Vector2(-40,0)
	first.global_position = Vector2.ZERO
	second.global_position = Vector2(100,100)
	await physics_frame
	commander.move_and_collide(Vector2(80,0))
	_check(commander.global_position.x <= -11.9,
		"a real movement sweep stops the commander before crossing another friendly body")
	commander.global_position = Vector2(-96,96)
	first.global_position = Vector2.ZERO
	second.global_position = Vector2.ZERO
	first.command_guard(Vector2.ZERO)
	second.command_guard(Vector2.ZERO)
	await physics_frame
	for tick in range(40):
		spacing._physics_process(1.0/60.0)
		await physics_frame
	_check(first.global_position.distance_to(second.global_position) >= 11.9,
		"two legacy idle units at exactly the same point physically separate")
	_check(first.has_reached_guard_position and second.has_reached_guard_position
		and first.global_position.distance_to(first.guard_position) <= 1.0
		and second.global_position.distance_to(second.guard_position) <= 1.0,
		"separating an idle guard also keeps its valid held point instead of causing a return loop")
	var before := second.global_position
	for tick in range(10):
		spacing._physics_process(1.0/60.0)
	_check(second.global_position.distance_to(before) < 0.1,
		"settled separated guards remain stable without ongoing drift")
	var destinations := spacing.formation_destinations([first,second],Vector2(80,0))
	_check(destinations.size()==2 and destinations[0].is_finite() and destinations[1].is_finite()
		and destinations[0].distance_to(destinations[1]) >= 14.9,
		"a multi-unit command receives distinct reachable nearby destinations")
	first.command_guard(destinations[0])
	var claimed := spacing.find_free_destination(second,destinations[0])
	_check(claimed.is_finite() and claimed.distance_to(destinations[0]) >= 14.9,
		"a single later command respects another unit's claimed destination before it arrives")
	var wall := _wall(map,Vector2(0,96),Vector2(16,80))
	await physics_frame
	var near_wall := spacing.find_free_destination(first,Vector2(0,96))
	_check(near_wall.is_finite()
		and not Rect2(-8,56,16,80).grow(5.9).has_point(near_wall),
		"formation search excludes wall volume and returns a dry nearby alternative")
	var wide_wall := _wall(map,Vector2(0,-96),Vector2(140,140))
	await physics_frame
	_check(not spacing.find_free_destination(first,Vector2(0,-96)).is_finite(),
		"a completely blocked command region fails without inventing a destination in a structure")
	wall.queue_free()
	wide_wall.queue_free()
	await physics_frame
	first.global_position=Vector2(40,40)
	second.global_position=Vector2(40,40)
	first.command_guard(first.global_position)
	second.command_guard(second.global_position)
	spacing.set_simulation_enabled(false)
	spacing._physics_process(1.0)
	_check(first.global_position==Vector2(40,40) and second.global_position==Vector2(40,40),
		"H suspension freezes local separation as well as ordinary movement")
	spacing.set_simulation_enabled(true)
	second.take_damage(10000)
	spacing._physics_process(1.0)
	_check(first.global_position==Vector2(40,40),
		"a zero-health ally cannot push a surviving guard during retreat")
	second.set_max_health(second.max_health,true)
	second.hide()
	spacing._physics_process(1.0)
	_check(first.global_position==Vector2(40,40),"a hidden ally is excluded from local contacts")
	second.show()
	map.layout_kind="historical"
	spacing._physics_process(1.0)
	_check(first.global_position==Vector2(40,40) and second.global_position==Vector2(40,40),
		"the historical reference surface cannot resolve compact-map contacts")
	map.layout_kind="compact"
	session.report_core_destroyed()
	spacing._physics_process(1.0)
	_check(first.global_position==Vector2(40,40) and second.global_position==Vector2(40,40),
		"terminal results cannot continue pushing units after simulation ends")
	fixture.free()
	await process_frame
	print("Ally spacing checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
