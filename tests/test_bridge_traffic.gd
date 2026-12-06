extends SceneTree
## Real friendly collisions must not strand follow orders across a narrow channel.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _wall(parent: Node2D, rect: Rect2) -> void:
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


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-256, -256, 512, 512)
	holder.add_child(map)
	var session := GameSession.new()
	holder.add_child(session)
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	var commander := load("res://scenes/actors/player.tscn").instantiate() as PlayerController
	holder.add_child(commander)
	commander.set_physics_process(false)
	commander.global_position = Vector2(0, 150)
	commander.movement_bounds = map.map_bounds
	var followers: Array[Follower] = []
	for index in range(2):
		var follower := load("res://scenes/actors/follower.tscn").instantiate() as Follower
		holder.add_child(follower)
		follower.set_physics_process(false)
		follower.bind(commander, wave, session, index)
		follower.bind_navigation(map)
		followers.append(follower)
	var spacing := AllySpacingManager.new()
	holder.add_child(spacing)
	spacing.set_physics_process(false)
	spacing.bind(session, map, null, null, commander, followers)
	return {"holder":holder, "map":map, "session":session, "commander":commander,
		"followers":followers, "spacing":spacing}


func _step(fixture: Dictionary, frames: int) -> void:
	for tick in range(frames):
		for follower in fixture.followers:
			follower._physics_process(1.0 / 60.0)
		fixture.spacing._physics_process(1.0 / 60.0)
		await physics_frame


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(2))
	var f := _fixture()
	_wall(f.map, Rect2(-112, -120, 224, 104))
	_wall(f.map, Rect2(-112, 16, 224, 104))
	var moving: Follower = f.followers[0]
	var guard: Follower = f.followers[1]
	moving.global_position = Vector2(-70, 0)
	guard.global_position = Vector2.ZERO
	await physics_frame
	await physics_frame
	_check(guard.command_guard(Vector2.ZERO) and moving.command_guard(Vector2(70, 0)),
		"a guard and a crossing ally accept distinct valid orders on a one-cell bridge")
	await _step(f, 300)
	_check(moving.has_reached_guard_position and moving.global_position.x > 65.0,
		"a stationary friendly in the bridge center yields enough for the ordered ally to pass")
	_check(guard.order_mode == Follower.OrderMode.GUARD and guard.has_reached_guard_position
		and guard.global_position.length() <= 12.0
		and TacticalNavigation.segment_clear(f.map, guard.global_position, guard.global_position, 6.0),
		"yielding keeps the guard close to its post and on the dry bridge")
	_check(moving.global_position.distance_to(guard.global_position) > 11.9,
		"bridge traffic preserves the small friendly body collisions")
	moving.global_position = Vector2(-70, 0)
	guard.global_position = Vector2(70, 0)
	await physics_frame
	moving.command_guard(Vector2(70, 0))
	guard.command_guard(Vector2(-70, 0))
	await _step(f, 300)
	_check(moving.has_reached_guard_position and guard.has_reached_guard_position,
		"opposing marching allies can pass each other on the same one-cell bridge")
	moving.global_position = Vector2(150, 150)
	guard.global_position = Vector2.ZERO
	guard.command_guard(Vector2.ZERO)
	f.commander.global_position = Vector2(-70, 0)
	await physics_frame
	var crossed_every_time := true
	for crossing in range(6):
		var rightward := crossing % 2 == 0
		var action := "move_right" if rightward else "move_left"
		Input.action_press(action)
		for tick in range(100):
			f.commander._physics_process(1.0 / 60.0)
			guard._physics_process(1.0 / 60.0)
			f.spacing._physics_process(1.0 / 60.0)
			await physics_frame
			if (rightward and f.commander.global_position.x > 70.0) \
					or (not rightward and f.commander.global_position.x < -70.0):
				break
		Input.action_release(action)
		crossed_every_time = crossed_every_time and (
			f.commander.global_position.x > 70.0 if rightward else f.commander.global_position.x < -70.0)
	_check(crossed_every_time, "the actual player movement input passes the idle guard in both directions")
	_check(guard.global_position.length() <= 12.0 and guard.has_reached_guard_position,
		"six passages cannot accumulate guard drift beyond one friendly body diameter")
	f.holder.free()
	await physics_frame
	f = _fixture()
	_wall(f.map, Rect2(-16, -120, 32, 104))
	_wall(f.map, Rect2(-16, 16, 32, 104))
	f.commander.global_position = Vector2(-24, 70)
	var follower: Follower = f.followers[1]
	f.followers[0].global_position = Vector2(150, 150)
	follower.global_position = Vector2(24, 70)
	await physics_frame
	await physics_frame
	_check(follower.command_follow(), "a detached follower finds the legal bridge around the channel")
	_check(follower.global_position.distance_to(f.commander.global_position) < follower.following_distance * 2.0
		and not TacticalNavigation.segment_clear(f.map, follower.global_position,
			f.commander.global_position, 6.0),
		"the opposite banks are within follow distance but have no direct traversable line")
	await _step(f, 300)
	_check(follower.global_position.x < -22.0 and not follower.is_order_blocked,
		"a follow order crosses the bridge instead of settling forever on the opposite bank")
	f.holder.free()
	await process_frame
	print("Bridge traffic checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)
