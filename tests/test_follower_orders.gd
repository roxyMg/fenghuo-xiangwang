extends SceneTree
## RTS commands must move through terrain, keep guard fire, and preserve orders.

const FOLLOWER_SCENE = preload("res://scenes/actors/follower.tscn")
const PLAYER_SCENE = preload("res://scenes/actors/player.tscn")
const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")

class OrderTestWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_commands_and_motion()
	await _check_closed_corridor()
	await _check_real_map()
	print("Follower order checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.map_bounds = Rect2(-256, -256, 512, 512)
	fixture.add_child(map)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := OrderTestWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var leader := PLAYER_SCENE.instantiate() as PlayerController
	leader.scale = Vector2.ONE * 0.65
	leader.position = Vector2(-100, -60)
	leader.movement_bounds = map.map_bounds
	fixture.add_child(leader)
	leader.set_physics_process(false)
	leader.bind_combat(wave, session)
	var follower := FOLLOWER_SCENE.instantiate() as Follower
	follower.scale = leader.scale
	fixture.add_child(follower)
	follower.bind(leader, wave, session, 0)
	follower.bind_navigation(map)
	follower.set_physics_process(false)
	return {"fixture":fixture, "map":map, "session":session,
		"wave":wave, "leader":leader, "follower":follower}


func _wall(parent: Node2D, rect: Rect2) -> StaticBody2D:
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	collision.shape = shape
	collision.position = rect.get_center()
	wall.add_child(collision)
	parent.add_child(wall)
	return wall


func _check_commands_and_motion() -> void:
	var f := _fixture()
	var follower: Follower = f.follower
	var leader: PlayerController = f.leader
	var map: Node2D = f.map
	_wall(map, Rect2(-12, -128, 24, 240))
	follower.global_position = Vector2(-96, 0)
	await physics_frame
	await physics_frame
	var goal := Vector2(96, 0)
	var path: PackedVector2Array = NAVIGATION.find_path(map, follower.global_position, goal)
	_check(path.size() > 2 and path[0] == follower.global_position and path[-1] == goal,
		"a guard route detours around the wall and retains its exact destination")
	var all_clear := true
	for index in range(1, path.size()):
		all_clear = all_clear and NAVIGATION.segment_clear(map, path[index - 1], path[index])
	_check(all_clear, "every simplified path segment has full moving-circle clearance")
	_check(not NAVIGATION.segment_clear(map, Vector2(-96, 0), goal),
		"the blocked direct line is not used as a shortcut")
	_check(follower.command_guard(goal) and follower.order_mode == Follower.OrderMode.GUARD,
		"a reachable guard command is accepted and exposed")
	var before := follower.global_position
	_check(before != goal and not follower.has_reached_guard_position,
		"accepting a guard command does not teleport or report premature arrival")
	var prior_goal := follower.guard_position
	_check(not follower.command_guard(Vector2.ZERO) and follower.guard_position == prior_goal,
		"a point inside the wall is rejected without replacing a valid order")
	_check(not follower.command_guard(Vector2.INF)
		and not follower.command_guard(Vector2(999, 999)),
		"non-finite and out-of-map guard points are rejected")
	follower.set_simulation_enabled(false)
	follower._physics_process(1.0)
	_check(follower.global_position == before and follower.order_mode == Follower.OrderMode.GUARD,
		"reference suspension preserves the guard order and path without moving")
	_check(not follower.command_guard(Vector2(100, 100)) and not follower.command_follow(),
		"commands cannot alter a suspended simulation")
	follower.set_simulation_enabled(true)
	var crossed_wall := false
	for _tick in range(200):
		follower._physics_process(1.0 / 60.0)
		crossed_wall = crossed_wall or Rect2(-12, -128, 24, 240).has_point(follower.global_position)
		await physics_frame
		if follower.has_reached_guard_position:
			break
	_check(follower.has_reached_guard_position and follower.global_position.distance_to(goal) <= 1.0,
		"the real CharacterBody walks around the wall to the commanded guard point")
	_check(not crossed_wall, "guard motion never crosses the wall interior")
	var held := follower.global_position
	leader.global_position += Vector2(40, 0)
	for _tick in range(5):
		follower._physics_process(1.0 / 60.0)
		await physics_frame
	_check(follower.global_position == held, "a stationed follower stays put when the commander moves")
	var target := RouteEnemy.new()
	f.fixture.add_child(target)
	target.set_physics_process(false)
	target.global_position = held + Vector2(30, 0)
	f.wave.targets.append(target)
	f.session.start_night()
	follower._physics_process(1.0 / 60.0)
	_check(target.health < target.max_health and follower.global_position == held,
		"stationed followers still auto-fire at nearby enemies")
	_check(follower.command_follow() and follower.order_mode == Follower.OrderMode.FOLLOW,
		"follow replaces a guard order with a walking rejoin")
	_check(follower.global_position == held, "return-to-follow never teleports to the commander")
	for _tick in range(200):
		follower._physics_process(1.0 / 60.0)
		await physics_frame
		if follower.global_position.distance_to(leader.global_position) <= follower.following_distance + 2:
			break
	_check(follower.global_position.distance_to(leader.global_position) <= follower.following_distance + 2,
		"a detached guard rejoins the commander through a clear route")
	follower.reset_following()
	_check(follower.order_mode == Follower.OrderMode.FOLLOW
		and not follower.has_reached_guard_position,
		"explicit Home reset restores the default follow order")
	follower.take_damage(999)
	_check(not follower.command_guard(goal) and not follower.command_follow(),
		"an incapacitated follower rejects commands")
	f.fixture.queue_free()
	await process_frame


func _check_closed_corridor() -> void:
	var f := _fixture()
	var follower: Follower = f.follower
	var map: Node2D = f.map
	_wall(map, Rect2(-16, -256, 32, 224))
	_wall(map, Rect2(-16, 32, 32, 224))
	var marker := Marker2D.new()
	marker.name = "GateEast"
	map.add_child(marker)
	var gate := GateController.new()
	f.fixture.add_child(gate)
	gate.configure(marker, map)
	follower.global_position = Vector2(-96, 0)
	await physics_frame
	gate.set_open(false)
	await physics_frame
	await physics_frame
	_check(not follower.command_guard(Vector2(96, 0)),
		"a closed gate sealing the only corridor makes the destination unreachable")
	gate.set_open(true)
	await physics_frame
	await physics_frame
	_check(follower.command_guard(Vector2(96, 0)),
		"opening that gate makes the guard command reachable")
	gate.set_open(false)
	await physics_frame
	for _tick in range(55):
		follower._physics_process(1.0 / 60.0)
		await physics_frame
	_check(follower.global_position.x < -16.0 and not follower.has_reached_guard_position,
		"a gate closing after the order prevents passage without losing the target")
	gate.set_open(true)
	await physics_frame
	for _tick in range(140):
		follower._physics_process(1.0 / 60.0)
		await physics_frame
		if follower.has_reached_guard_position:
			break
	_check(follower.has_reached_guard_position,
		"a waiting guard path retries and continues when its gate opens")
	f.fixture.queue_free()
	await process_frame


func _check_real_map() -> void:
	var map := MAP_SCENE.instantiate() as YongchangGraybox
	root.add_child(map)
	await physics_frame
	await physics_frame
	var start := Vector2(112, 464)
	var goal := Vector2(112, 272)
	var path: PackedVector2Array = NAVIGATION.find_path(map, start, goal, 7.15)
	_check(not path.is_empty() and path[-1] == goal,
		"the actual refuge bridge and courtyard admit a commanded guard route")
	var north_approach: PackedVector2Array = NAVIGATION.find_path(map, Vector2(384, 128),
		Vector2(384, -192), 7.15)
	_check(not north_approach.is_empty(), "the actual north gate admits a path through its narrow opening")
	_check(NAVIGATION.find_path(map, start, Vector2(112, 136), 7.15).is_empty(),
		"the actual ancestral hall building rejects a guard point inside its wall")
	map.queue_free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
