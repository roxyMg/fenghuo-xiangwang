extends "res://tests/test_sword_raider.gd"
## Enemy arrows and matchlock balls commit to a visible line, not a homing hit.

const ARCHER_SCENE = preload("res://scenes/actors/enemies/archer.tscn")
const GUNNER_SCENE = preload("res://scenes/actors/enemies/matchlock_gunner.tscn")
const GROUND_TEMPLATE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")
const INFANTRY_SCENE = preload("res://scenes/actors/ground_soldier.tscn")

class WoodProvider extends Node:
	var wood: Barricade

	func get_blocking_barricade(start: Vector2, finish: Vector2,
			clearance: float = 9.0) -> Barricade:
		if is_instance_valid(wood) and wood.segment_hit_fraction(start, finish, clearance) >= 0.0:
			return wood
		return null


func _run() -> void:
	for kind in ["archer", "matchlock_gunner"]:
		await _check_ranged_cycle(kind)
		await _check_committed_line(kind)
		await _check_cancellation(kind)
		await _check_terrain_cover(kind)
	await _check_dynamic_blockers()
	await _check_shield_and_route()
	await _check_core_approach_interception()
	await _check_core_and_reconfiguration()
	print("Ranged raider checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _ranged_fixture(kind: String = "archer") -> Dictionary:
	var f := _fixture(false)
	# ProjectileVisibility deliberately treats empty Ground as outside. The old
	# melee fixture has no tiles, so ranged rules need a real, entirely dry floor.
	_install_ground(f)
	var scene: PackedScene = ARCHER_SCENE if kind == "archer" else GUNNER_SCENE
	var enemy := scene.instantiate() as RangedRaider
	f.fixture.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.configure(f.route, f.core)
	enemy.bind_combat_context(f.map, f.provider)
	f["enemy"] = enemy
	return f


func _ranged_step(enemy: RangedRaider, duration: float) -> void:
	var remaining := duration
	while remaining > 0.00001 and is_instance_valid(enemy) \
			and not enemy.is_queued_for_deletion():
		var delta := minf(1.0 / 120.0, remaining)
		enemy._physics_process(delta)
		remaining -= delta


func _until_shots(enemy: RangedRaider, count: int) -> bool:
	for _tick in 650:
		if enemy.shot_count >= count:
			return true
		if enemy.is_dead or enemy.is_queued_for_deletion():
			return false
		enemy._physics_process(0.01)
	return enemy.shot_count >= count


func _finish_projectile(enemy: RangedRaider) -> void:
	for _tick in 300:
		if not enemy.projectile_active:
			return
		enemy._physics_process(0.005)


func _check_ranged_cycle(kind: String) -> void:
	var f := _ranged_fixture(kind)
	var enemy: RangedRaider = f.enemy
	var is_bow := kind == "archer"
	_check(enemy.enemy_kind == kind and enemy.health == (16 if is_bow else 18)
		and enemy.ranged_damage == (6 if is_bow else 14)
		and enemy.ranged_range == (176.0 if is_bow else 208.0)
		and enemy.body_color != Color("d55349"),
		"%s has its own colour, durability and weapon damage/range" % kind)
	var target := _target(f, "player", Vector2(24,0)) as PlayerController
	await physics_frame
	var origin := enemy.global_position
	_ranged_step(enemy, 0.1)
	_check(enemy.attack_phase == "aim" and enemy.global_position == origin
		and target.health == target.max_health and enemy.shot_count == 0,
		"%s stops beyond melee reach and gives a visible harmless aiming tell" % kind)
	var aim := enemy.aim_remaining
	var point := enemy.locked_aim_point
	enemy.set_simulation_enabled(false)
	enemy.bind_combat_context(f.map, f.provider)
	_ranged_step(enemy, 5.0)
	_check(enemy.aim_remaining == aim and enemy.locked_aim_point == point
		and enemy.shot_count == 0 and enemy.global_position == origin,
		"%s H suspension and map rebinding preserve its same locked aim" % kind)
	enemy.set_simulation_enabled(true)
	var fired := _until_shots(enemy, 1)
	var projectile := enemy.projectile_position
	var reload := enemy.reload_remaining
	enemy.set_simulation_enabled(false)
	_ranged_step(enemy, 4.0)
	_check(fired and enemy.projectile_active and enemy.projectile_position == projectile
		and enemy.reload_remaining == reload and target.health == target.max_health,
		"%s creates a travelling shot and freezes its flight/reload in H without immediate damage" % kind)
	enemy.set_simulation_enabled(true)
	_finish_projectile(enemy)
	var health := target.health
	_check(health == target.max_health - enemy.ranged_damage and enemy.shot_count == 1,
		"one %s projectile applies one real weapon hit to the actual health owner" % kind)
	reload = enemy.reload_remaining
	origin = enemy.global_position
	enemy.set_simulation_enabled(false)
	_ranged_step(enemy, 4.0)
	var held_reload := enemy.reload_remaining == reload and enemy.global_position == origin \
		and target.health == health
	enemy.set_simulation_enabled(true)
	_ranged_step(enemy, minf(0.3, reload * 0.5))
	_check(held_reload and enemy.shot_count == 1 and enemy.global_position == origin
		and target.health == health,
		"%s H preserves its stationary reload opening and resuming cannot fire again early" % kind)
	_check(_until_shots(enemy, 2), "%s resumes fire only after reloading and a fresh tell" % kind)
	f.fixture.free()
	await process_frame


func _check_committed_line(kind: String) -> void:
	var f := _ranged_fixture(kind)
	var enemy: RangedRaider = f.enemy
	var target := _target(f, "player", Vector2(24,0)) as PlayerController
	await physics_frame
	_ranged_step(enemy, 0.05)
	var direction := enemy.locked_direction
	var point := enemy.locked_aim_point
	target.global_position += Vector2(0,64)
	var fired := _until_shots(enemy, 1)
	_finish_projectile(enemy)
	_check(fired and target.health == target.max_health and enemy.locked_direction == direction
		and enemy.locked_aim_point == point,
		"lateral movement dodges the %s's original locked line without its shot tracking the target" % kind)
	f.fixture.free()
	await process_frame

	f = _ranged_fixture(kind)
	enemy = f.enemy
	target = _target(f, "player", Vector2(24,0)) as PlayerController
	var front := _target(f, "follower", Vector2(200,200)) as Follower
	await physics_frame
	_until_shots(enemy, 1)
	front.global_position = Vector2(-32,0)
	_finish_projectile(enemy)
	_check(front.health == front.max_health - enemy.ranged_damage
		and target.health == target.max_health,
		"a %s shot stops on the first exposed unit entering its line without piercing a second" % kind)
	f.fixture.free()
	await process_frame


func _check_cancellation(kind: String) -> void:
	for phase in ["aim", "projectile"]:
		var f := _ranged_fixture(kind)
		var enemy: RangedRaider = f.enemy
		var target := _target(f, "player", Vector2(24,0)) as PlayerController
		await physics_frame
		var prepared := false
		if phase == "aim":
			_ranged_step(enemy, 0.05)
			prepared = enemy.attack_phase == "aim"
		else:
			prepared = _until_shots(enemy, 1) and enemy.projectile_active
		enemy.take_damage(enemy.health)
		enemy._physics_process(5.0)
		_check(prepared and enemy.is_dead and not enemy.projectile_active
			and target.health == target.max_health,
			"killing the %s during %s cancels its pending damage" % [kind,phase])
		await process_frame
		f.fixture.free()
		await process_frame

	var f := _ranged_fixture(kind)
	var enemy: RangedRaider = f.enemy
	enemy.speed = 0.0
	var civilian := _target(f, "villager", Vector2(24,0)) as Villager
	civilian.bind_navigation(f.map, civilian.position)
	await physics_frame
	_ranged_step(enemy, 0.05)
	var acquired := enemy.attack_phase == "aim"
	civilian.set_night_shelter(true)
	_ranged_step(enemy, 2.0)
	_check(acquired and civilian.is_hidden and civilian.health == civilian.max_health,
		"a civilian entering night shelter is excluded from the %s's pending shot" % kind)
	f.fixture.free()
	await process_frame

	f = _ranged_fixture(kind)
	enemy = f.enemy
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(24,0)) as PlayerController
	await physics_frame
	_ranged_step(enemy, 0.05)
	acquired = enemy.attack_phase == "aim"
	target.queue_free()
	await process_frame
	_ranged_step(enemy, 2.0)
	_check(acquired and enemy.shot_count == 0 and not enemy.projectile_active,
		"a freed target cannot leave the %s firing at an invalid node" % kind)
	f.fixture.free()
	await process_frame


func _install_ground(f: Dictionary) -> Dictionary:
	var ground := f.map.get_node_or_null("Ground") as TileMapLayer
	var needs_floor := ground == null
	if needs_floor:
		var template := GROUND_TEMPLATE.instantiate()
		ground = TileMapLayer.new()
		ground.name = "Ground"
		ground.tile_set = (template.get_node("Ground") as TileMapLayer).tile_set
		f.map.add_child(ground)
		template.free()
	var atlas := ground.tile_set.get_source(0) as TileSetAtlasSource
	var coordinates: Dictionary = {}
	for index in atlas.get_tiles_count():
		var cell := atlas.get_tile_id(index)
		coordinates[str(atlas.get_tile_data(cell,0).get_custom_data("terrain"))] = cell
	if needs_floor:
		for y in range(-10,10):
			for x in range(-10,10):
				ground.set_cell(Vector2i(x,y),0,coordinates["plain"])
	return {"ground":ground, "coordinates":coordinates}


func _check_terrain_cover(kind: String) -> void:
	var f := _ranged_fixture(kind)
	var enemy: RangedRaider = f.enemy
	enemy.speed = 0.0
	var target := _target(f, "player", Vector2(24,0)) as PlayerController
	await physics_frame
	_until_shots(enemy, 1)
	_wall(f.map, Rect2(-40,-40,8,80))
	await physics_frame
	await physics_frame
	_finish_projectile(enemy)
	_check(target.health == target.max_health,
		"a new solid wall stops an already flying %s projectile before the target" % kind)
	f.fixture.free()
	await process_frame

	f = _ranged_fixture(kind)
	enemy = f.enemy
	enemy.speed = 0.0
	var terrain := _install_ground(f)
	var ground: TileMapLayer = terrain.ground
	ground.set_cell(Vector2i(-2,0),0,terrain.coordinates["water"])
	target = _target(f, "player", Vector2(24,16)) as PlayerController
	var route := _route(PackedVector2Array([Vector2(-96,16),Vector2(96,16)]))
	f.fixture.add_child(route)
	enemy.configure(route,f.core)
	await physics_frame
	await physics_frame
	_until_shots(enemy, 1)
	_finish_projectile(enemy)
	_check(target.health == target.max_health - enemy.ranged_damage
		and enemy.global_position.is_equal_approx(Vector2(-96,16)),
		"%s can acquire and hit across a real water tile without walking into it" % kind)
	ground.set_cell(Vector2i(-2,0),0,terrain.coordinates["ridge"])
	await physics_frame
	await physics_frame
	var health := target.health
	_ranged_step(enemy, 5.0)
	_check(target.health == health,
		"allowing %s shots over water never bypasses actual ridge tiles" % kind)
	f.fixture.free()
	await process_frame


func _make_gate(f: Dictionary) -> GateController:
	var markers := Node2D.new()
	markers.name = "Markers"
	f.map.add_child(markers)
	var marker := Marker2D.new()
	marker.name = "GateEast"
	marker.position = Vector2(-32,0)
	markers.add_child(marker)
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	var gates := GateManager.new()
	f.fixture.add_child(gates)
	gates.set_physics_process(false)
	gates.bind(f.session,f.map,wave,f.fixture)
	f.enemy.bind_gate_manager(gates)
	return gates.get_gate("GateEast")


func _check_dynamic_blockers() -> void:
	var f := _ranged_fixture("matchlock_gunner")
	var enemy: RangedRaider = f.enemy
	enemy.speed = 0.0
	var target := _target(f,"player",Vector2(24,0)) as PlayerController
	var gate := _make_gate(f)
	gate.set_open(true)
	await physics_frame
	await physics_frame
	_until_shots(enemy,1)
	gate.set_open(false)
	await physics_frame
	await physics_frame
	_finish_projectile(enemy)
	_check(gate.is_blocking and target.health == target.max_health,
		"a real gate closing after discharge blocks the matchlock ball")
	f.fixture.free()
	await process_frame

	f = _ranged_fixture("archer")
	enemy = f.enemy
	target = _target(f,"player",Vector2(24,0)) as PlayerController
	var provider := WoodProvider.new()
	f.fixture.add_child(provider)
	enemy.bind_build_manager(provider)
	var wood := Barricade.new()
	wood.position = Vector2(-32,0)
	f.fixture.add_child(wood)
	wood.set_physics_process(false)
	provider.wood = wood
	await physics_frame
	await physics_frame
	_ranged_step(enemy,2.0)
	_check(wood.health < wood.max_health and target.health == target.max_health
		and enemy.global_position.x < -48.0,
		"an archer stops to break actual road-blocking wood instead of shooting or walking through it")
	f.fixture.free()
	await process_frame


func _check_shield_and_route() -> void:
	var f := _ranged_fixture("matchlock_gunner")
	var enemy: RangedRaider = f.enemy
	var player := _target(f,"player",Vector2(200,200)) as PlayerController
	var wave := WaveManager.new()
	f.fixture.add_child(wave)
	wave.set_physics_process(false)
	var shield := INFANTRY_SCENE.instantiate() as GroundSoldier
	f.fixture.add_child(shield)
	shield.set_physics_process(false)
	shield.bind(player,wave,f.session,0)
	shield.bind_navigation(f.map)
	shield.global_position = Vector2(-72,0)
	shield.command_guard(shield.global_position)
	f.provider.targets.append(shield)
	await physics_frame
	var progress := enemy.progress
	var held := enemy.bind_interceptor(shield)
	_ranged_step(enemy,0.8)
	_check(held and enemy.get_interceptor() == shield and enemy.progress == progress
		and enemy.shot_count == 0 and shield.health < shield.max_health,
		"a close guard shield holds the gunner in short-weapon melee without backpedalling or firing through it")
	shield.command_follow()
	f.provider.enabled = false
	_ranged_step(enemy,0.5)
	_check(enemy.get_interceptor() == null and enemy.progress > progress,
		"releasing a ranged enemy's shield hold resumes its saved independent route")
	f.fixture.free()
	await process_frame

	f = _ranged_fixture("archer")
	enemy = f.enemy
	enemy.alert_radius = 208.0
	enemy.chase_leash = 240.0
	var target := _target(f,"player",Vector2(64,96)) as PlayerController
	await physics_frame
	var anchor := enemy.route_anchor
	progress = enemy.progress
	_until_shots(enemy,1)
	_check(enemy.route_anchor == anchor and enemy.progress == progress
		and enemy.global_position.distance_to(anchor) <= enemy.chase_leash,
		"an off-road archer engagement preserves its route anchor and bounded pursuit")
	target.global_position = Vector2(300,300)
	_ranged_step(enemy,4.5)
	_check(absf(enemy.global_position.y) < 0.1 and enemy.progress > progress,
		"after losing the target a ranged enemy returns to its trail before advancing the route")
	f.fixture.free()
	await process_frame


func _check_core_approach_interception() -> void:
	for kind in ["archer", "matchlock_gunner"]:
		var f := _ranged_fixture(kind)
		var enemy: RangedRaider = f.enemy
		var flag: Vector2 = f.map.cell_to_world(f.core.grid_cell)
		var start := flag - Vector2(128,0)
		var route := _route(PackedVector2Array([start,flag]))
		f.fixture.add_child(route)
		enemy.configure(route,f.core)
		var player := _target(f,"player",Vector2(-200,-200)) as PlayerController
		var wave := WaveManager.new()
		f.fixture.add_child(wave)
		wave.set_physics_process(false)
		var shield := INFANTRY_SCENE.instantiate() as GroundSoldier
		f.fixture.add_child(shield)
		shield.set_physics_process(false)
		shield.bind(player,wave,f.session,0)
		shield.bind_navigation(f.map)
		shield.global_position = start + Vector2(24,0)
		shield.command_guard(shield.global_position)
		f.provider.targets.append(shield)
		await physics_frame
		var held := enemy.bind_interceptor(shield)
		_check(held and enemy.get_interceptor() == shield and shield.current_intercept_count == 1,
			"a nearby guard shield can claim the %s even when its route already authorizes a core shot" % kind)
		_ranged_step(enemy,0.8)
		_check(enemy.get_interceptor() == shield and enemy.progress == 0.0
			and shield.health == shield.max_health - 3 and enemy.shot_count == 0
			and f.core.health == f.core.max_health,
			"the intercepted core-bound %s uses one protected short-knife hit instead of firing at the core" % kind)
		f.fixture.free()
		await process_frame


func _check_core_and_reconfiguration() -> void:
	var f := _ranged_fixture("matchlock_gunner")
	var enemy: RangedRaider = f.enemy
	var flag: Vector2 = f.map.cell_to_world(f.core.grid_cell)
	var route := _route(PackedVector2Array([flag-Vector2(128,0),flag]))
	f.fixture.add_child(route)
	enemy.configure(route,f.core)
	await physics_frame
	_until_shots(enemy,1)
	var distance := enemy.global_position.distance_to(flag)
	_finish_projectile(enemy)
	_check(distance > enemy.melee_range and f.core.health == f.core.max_health - enemy.ranged_damage,
		"a core-bound gunner uses actual ranged damage against the grid flag rather than a hidden melee hit")
	var reset := enemy.configure(f.route,f.core)
	_check(reset and enemy.shot_count == 0 and not enemy.projectile_active
		and enemy.aim_remaining == 0.0 and enemy.reload_remaining == 0.0,
		"configuring a fresh ranged actor resets its shot, projectile and reload state")
	f.fixture.free()
	await process_frame
