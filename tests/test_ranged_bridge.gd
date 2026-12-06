extends "res://tests/test_ranged_raiders.gd"
## A shooter must not repeatedly chase an unreachable target from a bridge mouth.


func _run() -> void:
	for kind in ["archer", "matchlock_gunner"]:
		await _check_bridge_target(kind)
		await _check_dry_approach(kind)
	print("Ranged bridge checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_bridge_target(kind: String) -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	var map := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	holder.add_child(map)
	var provider := TargetProvider.new()
	holder.add_child(provider)
	var route := _route(PackedVector2Array([Vector2(1920, 960), Vector2(1600, 960)]))
	holder.add_child(route)
	var scene: PackedScene = ARCHER_SCENE if kind == "archer" else GUNNER_SCENE
	var enemy := scene.instantiate() as RangedRaider
	holder.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.endpoint_hold_duration = 1000.0
	enemy.configure(route, map.get_refuge_core())
	enemy.bind_combat_context(map, provider)
	var target := load("res://scenes/actors/player.tscn").instantiate() as PlayerController
	holder.add_child(target)
	target.set_physics_process(false)
	target.set_process(false)
	target.global_position = Vector2(1840, 772) if kind == "archer" else Vector2(1824, 744)
	provider.targets.append(target)
	await physics_frame
	await physics_frame
	_check(map.is_walkable(target.global_position) and enemy._shot_clear(enemy.global_position, target.global_position)
		and enemy.global_position.distance_to(target.global_position) > enemy.ranged_range,
		"%s sees a real dry target across the bridge corner beyond firing range" % kind)
	_ranged_step(enemy, 12.0)
	print(kind, " bridge state: ", enemy.global_position, " anchor=", enemy.route_anchor,
		" progress=", enemy.progress, " shots=", enemy.shot_count, " state=", enemy.combat_state)
	_check(enemy.global_position.x < 1856.0 or enemy.shot_count > 0,
		"%s advances over the bridge or reaches a legal firing point instead of looping at its mouth" % kind)
	_check(TacticalNavigation.segment_clear(map, enemy.global_position, enemy.global_position, enemy.collision_clearance),
		"%s remains on terrain with full body clearance" % kind)
	provider.targets.clear()
	_ranged_step(enemy, 8.0)
	_check(enemy.has_reached_endpoint and enemy.global_position.distance_to(Vector2(1600, 960)) < 1.0,
		"%s returns to its unchanged route and completes the bridge after losing its target" % kind)
	holder.free()
	await process_frame


func _check_dry_approach(kind: String) -> void:
	var f := _ranged_fixture(kind)
	var enemy: RangedRaider = f.enemy
	var target := _target(f, "player", Vector2(104, 0) if kind == "archer" else Vector2(136, 0)) as PlayerController
	await physics_frame
	await physics_frame
	enemy._physics_process(1.0)
	var gap := enemy.global_position.distance_to(target.global_position)
	_check(gap <= enemy.ranged_range and gap >= enemy.ranged_range - 1.1,
		"%s stops at its legal firing distance during a long movement step" % kind)
	_until_shots(enemy, 1)
	_finish_projectile(enemy)
	_check(enemy.shot_count == 1 and target.health == target.max_health - enemy.ranged_damage,
		"%s still approaches and shoots a reachable target on dry land" % kind)
	f.fixture.free()
	await process_frame
