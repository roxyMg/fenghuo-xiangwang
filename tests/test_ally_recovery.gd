extends SceneTree
## Retreat keeps each recruited actor and waits for a legal, distinct return spot.

const RECOVERY_SCRIPT = preload("res://scripts/systems/ally_recovery_manager.gd")
const SOLDIER_SCENE = preload("res://scenes/actors/ground_soldier.tscn")
const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _fixture() -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-320,-320,640,640)
	fixture.add_child(map)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var player := PlayerController.new()
	player.collision_layer = 2
	player.collision_mask = 1
	fixture.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector2(-96,0)
	var followers: Array[Follower] = []
	for index in 2:
		var follower := Follower.new()
		follower.collision_layer = 2
		follower.collision_mask = 1
		fixture.add_child(follower)
		follower.set_physics_process(false)
		follower.bind(player,wave,session,index)
		follower.bind_navigation(map)
		followers.append(follower)
	var manager := RECOVERY_SCRIPT.new() as AllyRecoveryManager
	fixture.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session,map,null,null,player,followers,Vector2(96,96))
	return {"fixture":fixture,"map":map,"session":session,"wave":wave,
		"player":player,"followers":followers,"manager":manager}


func _step(manager: AllyRecoveryManager, seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.00001:
		var delta := minf(0.02, remaining)
		manager._physics_process(delta)
		remaining -= delta


func _wall(f: Dictionary, centre: Vector2, size: Vector2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = centre
	body.collision_layer = 1
	body.collision_mask = 0
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = size
	collision.shape = rectangle
	body.add_child(collision)
	f.map.add_child(body)
	return body


func _run() -> void:
	await _check_lifecycle_and_developer_revive()
	await _check_blocked_retreat_and_return()
	await _check_followers_and_recruits()
	await _check_terminal_and_reference()
	await _check_real_barbican_return()
	print("Ally recovery checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)


func _check_lifecycle_and_developer_revive() -> void:
	var f := _fixture()
	var manager: AllyRecoveryManager = f.manager
	var player: PlayerController = f.player
	manager.recovery_delay = 1.0
	manager.retreat_duration = 0.2
	manager.fade_in_duration = 0.1
	player.set_max_health(155,true)
	var identity := player.get_instance_id()
	var origin := player.global_position
	player.take_damage(155)
	_check(player.is_dead and manager.pending_count == 1 and not player.take_damage(1)
		and player.collision_layer == 0 and player.collision_mask == 0,
		"zero health starts one protected retreat and removes the body's collision immediately")
	_step(manager,0.1)
	_check(absf(player.global_position.x-origin.x)>0.1 and player.global_position.y==origin.y
		and player.modulate.a > 0.0 and player.modulate.a < 1.0,
		"a dead actor gradually fades while moving in one random horizontal direction")
	_step(manager,0.12)
	_check(not player.visible and player.is_dead and manager.get_remaining(player)>0,
		"finishing the short retreat hides the same dead actor during its recovery delay")
	manager.set_simulation_enabled(false)
	var remaining := manager.get_remaining(player)
	var alpha := player.modulate.a
	_step(manager,4.0)
	_check(manager.get_remaining(player)==remaining and player.modulate.a==alpha
		and not player.visible, "reference suspension consumes neither recovery time nor fade")
	manager.set_level(f.map)
	manager.set_simulation_enabled(true)
	_step(manager,0.82)
	_check(player.visible and player.is_dead and manager.is_recovering(player)
		and player.global_position.distance_to(Vector2(96,96))<0.1,
		"after the built-in delay the actor reappears at the designated assembly point")
	_check(not player.take_damage(1) and player.health==0,
		"the returning fade remains at zero health and cannot fight or receive damage")
	_step(manager,0.15)
	_check(player.health==155 and player.max_health==155 and player.get_instance_id()==identity
		and manager.pending_count==0 and player.modulate.a==1.0
		and player.collision_layer==2 and player.collision_mask==1,
		"return completion restores full current maximum health, body settings and the original instance")
	player.take_damage(155)
	player.take_damage(155)
	_step(manager,0.3)
	_check(manager.pending_count==1 and not player.visible,
		"a later defeat starts one new recovery rather than duplicate timers")
	player.set_max_health(222,true)
	_check(manager.pending_count==0 and player.visible and player.modulate.a==1.0
		and player.health==222 and player.collision_layer==2,
		"F2's explicit live refill cancels a hidden recovery and restores the actor synchronously")
	_step(manager,3.0)
	_check(not player.is_dead and player.visible and manager.pending_count==0,
		"a cancelled recovery cannot later hide or overwrite the developer-revived actor")
	f.fixture.free()
	await process_frame


func _check_blocked_retreat_and_return() -> void:
	var f := _fixture()
	var manager: AllyRecoveryManager = f.manager
	var player: PlayerController = f.player
	manager.recovery_delay = 0.3
	manager.retreat_duration = 0.1
	manager.fade_in_duration = 0.1
	_wall(f,player.global_position+Vector2(-22,0),Vector2(8,80))
	_wall(f,player.global_position+Vector2(22,0),Vector2(8,80))
	var blocked := _wall(f,Vector2(110,120),Vector2(280,280))
	await physics_frame
	await physics_frame
	var original := player.global_position
	player.take_damage(player.health)
	_step(manager,0.2)
	_check(player.global_position==original and not player.visible,
		"nearby walls stop the sideways retreat while the fade can still finish")
	_step(manager,0.4)
	_check(player.is_dead and not player.visible and manager.get_status(player).contains("受阻"),
		"a fully blocked assembly area keeps the actor waiting instead of reviving inside an obstacle")
	blocked.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	_step(manager,0.7)
	_check(not player.is_dead and player.visible
		and TacticalNavigation.segment_clear(f.map,player.global_position,player.global_position,13.0),
		"removing the obstruction permits one safe return without restarting the defeat timer")
	f.fixture.free()
	await process_frame


func _check_followers_and_recruits() -> void:
	var f := _fixture()
	var manager: AllyRecoveryManager = f.manager
	var player: PlayerController = f.player
	var first: Follower = f.followers[0]
	var second: Follower = f.followers[1]
	manager.retreat_duration = 0.1
	manager.fade_in_duration = 0.1
	manager.recovery_delay = 3.0
	player.take_damage(player.health)
	_check(first.order_mode==Follower.OrderMode.GUARD and second.order_mode==Follower.OrderMode.GUARD,
		"followers hold their present ground instead of following a hidden retreating commander")
	manager.recovery_delay = 0.4
	first.take_damage(first.health)
	second.take_damage(second.health)
	_step(manager,0.8)
	_check(not first.is_dead and not second.is_dead and player.is_dead
		and first.order_mode==Follower.OrderMode.GUARD and second.order_mode==Follower.OrderMode.GUARD
		and first.global_position.distance_to(second.global_position)>=27.9,
		"followers may return first to distinct safe slots and guard until their commander recovers")
	var returned := first.global_position
	var user_order := Vector2(-160,128)
	var accepted := second.command_guard(user_order)
	_step(manager,2.6)
	_check(not player.is_dead and first.order_mode==Follower.OrderMode.FOLLOW
		and first.global_position==returned and first.global_position!=player.global_position,
		"a recovered commander's waiting follower rejoins by navigation without teleporting to the leader")
	_check(accepted and second.order_mode==Follower.OrderMode.GUARD and second.guard_position==user_order,
		"a new player-issued guard order overrides automatic post-recovery following")
	var recruit := SOLDIER_SCENE.instantiate() as GroundSoldier
	f.fixture.add_child(recruit)
	recruit.set_physics_process(false)
	recruit.bind(player,f.wave,f.session,2)
	recruit.bind_navigation(f.map)
	var identity := recruit.get_instance_id()
	_check(manager.add_actor(recruit) and not manager.add_actor(recruit),
		"a barracks soldier is registered once without creating a new recruit")
	recruit.take_damage(recruit.health)
	_step(manager,0.8)
	_check(not recruit.is_dead and recruit.health==80 and recruit.get_instance_id()==identity,
		"the original shield recruit returns at full eighty health without consuming another recruitment")
	f.fixture.free()
	await process_frame


func _check_terminal_and_reference() -> void:
	var f := _fixture()
	var manager: AllyRecoveryManager = f.manager
	var player: PlayerController = f.player
	manager.recovery_delay = 1.0
	manager.retreat_duration = 0.1
	player.take_damage(player.health)
	_step(manager,0.2)
	f.session.start_night()
	f.session.report_night_cleared()
	f.session.advance_day()
	_step(manager,0.2)
	_check(manager.is_recovering(player) and manager.get_remaining(player)<0.7,
		"normal night, dawn and next-day changes preserve the same elapsed recovery")
	var reference := YongchangGraybox.new()
	f.fixture.add_child(reference)
	manager.set_level(reference)
	var remaining := manager.get_remaining(player)
	_step(manager,5.0)
	_check(manager.get_remaining(player)==remaining,
		"a historical reference surface cannot advance recovery even before the UI toggle is applied")
	manager.set_level(f.map)
	f.session.report_core_destroyed()
	_step(manager,50.0)
	_check(player.is_dead and not player.visible and manager.get_remaining(player)==remaining,
		"the final result freezes pending recovery and cannot resurrect actors after defeat")
	f.fixture.free()
	await process_frame


func _check_real_barbican_return() -> void:
	var f := _fixture()
	var level := MAP_SCENE.instantiate() as YongchangGraybox
	f.fixture.add_child(level)
	await physics_frame
	await physics_frame
	var manager: AllyRecoveryManager = f.manager
	var player: PlayerController = f.player
	var first: Follower = f.followers[0]
	var second: Follower = f.followers[1]
	first.bind_navigation(level)
	second.bind_navigation(level)
	manager.set_level(level)
	manager.set_spawn_point(level.to_global(Vector2(896,944)))
	manager.recovery_delay = 0.2
	manager.retreat_duration = 0.05
	manager.fade_in_duration = 0.1
	player.global_position = level.to_global(Vector2(1248,960))
	player.take_damage(player.health)
	first.take_damage(first.health)
	second.take_damage(second.health)
	_step(manager,0.7)
	var safe := true
	var positions: Array[Vector2] = []
	for actor in [player,first,second]:
		safe = safe and not actor.is_dead \
			and TacticalNavigation.segment_clear(level,actor.global_position,actor.global_position,13.0) \
			and actor.global_position.distance_to(level.to_global(Vector2(896,944)))<130
		positions.append(actor.global_position)
	_check(safe and positions[0]!=positions[1] and positions[1]!=positions[2],
		"the real compact map admits three separate dry return spots south of the barbican gate")
	f.fixture.free()
	await process_frame
