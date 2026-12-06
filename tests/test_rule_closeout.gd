extends SceneTree
## Actual entry integration for rescued-work income and persistent allied returns.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _step_recovery(manager: AllyRecoveryManager, seconds: float) -> void:
	for _tick in ceili(seconds / 0.05):
		manager._physics_process(0.05)


func _run() -> void:
	var lab = load("res://scenes/dev/yongchang_map_lab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	await physics_frame
	await physics_frame
	var recovery: AllyRecoveryManager = lab.ally_recovery
	var lumber: LumberManager = lab.lumber_manager
	recovery.set_physics_process(false)
	lumber.set_physics_process(false)
	lab.wave.set_physics_process(false)
	lab.player.set_physics_process(false)
	for ally in lab.followers:
		ally.set_physics_process(false)
	var muster: Vector2 = lab.level.to_global(Vector2(896,944))
	_check(lab.player.global_position.is_equal_approx(muster)
		and lab.level.get_marker("PlayerSpawn").global_position == lab.player.global_position,
		"the actual F5 player and runtime marker start in front of the barbican outer gate")
	_check(recovery.recovery_delay == lab.session.rules.ally_recovery_seconds
		and lumber.materials_per_worker == lab.session.rules.lumber_materials_per_worker,
		"the entry reads recovery and production tuning from the shared configuration resource")
	var all_beds_reachable := true
	for person in lab.evacuation_manager.get_villagers():
		var home: Vector2 = person._points[-1] + person._arrival_offset
		all_beds_reachable = all_beds_reachable and lumber._build_outbound_path(home).size() > 1
	_check(all_beds_reachable, "all twelve actual refuge bed positions can reach the authored mountain work route")
	var commander_id: int = lab.player.get_instance_id()
	lab.player.take_damage(lab.player.health)
	_step_recovery(recovery,0.6)
	_check(recovery.is_recovering(lab.player) and lab.player.modulate.a < 1.0
		and lab.player.collision_layer == 0 and lab.player.is_dead,
		"real player death begins a non-solid fading retreat rather than permanent loss")
	var held_position: Vector2 = lab.followers[0].global_position
	var home_key := InputEventKey.new()
	home_key.keycode = KEY_HOME
	home_key.physical_keycode = KEY_HOME
	home_key.pressed = true
	lab._unhandled_input(home_key)
	_check(lab.followers[0].global_position == held_position,
		"Home during commander recovery cannot teleport living followers to the hidden leader")
	var remaining := recovery.get_remaining(lab.player)
	lab._on_reference_toggled(true)
	recovery._physics_process(20)
	_check(is_equal_approx(recovery.get_remaining(lab.player),remaining),
		"the actual H reference switch freezes the live recovery timer")
	lab._on_reference_toggled(false)
	await physics_frame
	await physics_frame
	_step_recovery(recovery,31.0)
	_check(lab.player.get_instance_id() == commander_id and not lab.player.is_dead
		and lab.player.health == lab.player.max_health and lab.player.visible
		and lab.player.global_position.distance_to(muster) < 160,
		"the same player returns at a legal muster point with full health after H resumes")
	var follower: Follower = lab.followers[0]
	var follower_id := follower.get_instance_id()
	follower.take_damage(follower.health)
	_step_recovery(recovery,31.0)
	_check(follower.get_instance_id() == follower_id and follower.health == follower.max_health
		and lab.followers.size() == 2,
		"an original follower recovers without adding a free recruit or replacing its identity")
	lab.player.take_damage(lab.player.health)
	_step_recovery(recovery,2.0)
	lab.combat_debug_panel.refill_button.pressed.emit()
	_step_recovery(recovery,35.0)
	_check(not recovery.is_recovering(lab.player) and lab.player.visible
		and is_equal_approx(lab.player.modulate.a,1.0),
		"F2 explicitly revives the player without a stale timer hiding it afterwards")
	var villager: Villager = lab.evacuation_manager.get_villagers()[0]
	villager.set_physics_process(false)
	villager.bind_gate_manager(null)
	villager.bind_build_manager(null)
	villager.start_evacuation()
	villager._advance_along_route(100000.0)
	var records: Array[Dictionary] = lab.evacuation_manager.get_rescued_records()
	_check(villager.is_rescued and records.size() == 1 and records[0].rescued_day == 1,
		"arrival at the actual refuge records the rescue day only once")
	lumber._physics_process(0.1)
	_check(lumber.get_workers().is_empty() and lab.session.lumber_income_today == 0,
		"a newly rescued civilian cannot earn extra materials on the rescue day")
	lab.session.start_night()
	lab.session.report_night_cleared()
	lab.session.advance_day()
	await physics_frame
	await physics_frame
	var materials: int = lab.session.materials
	lumber._physics_process(0.05)
	_check(lumber.get_workers().size() == 1 and not villager.visible
		and lab.evacuation_manager.rescued_count == 1,
		"next morning creates one work presentation while the rescued identity stays safely counted")
	var workers := lumber.get_workers()
	if not workers.is_empty():
		for _tick in range(2000):
			lumber._physics_process(0.05)
			if lumber.get_workers().is_empty():
				break
	_check(lab.session.materials == materials+4 and lab.session.lumber_income_today == 4
		and villager.visible and lab.evacuation_manager.rescued_count == 1
		and not villager.is_in_group("damageable_villagers"),
		"a full real-map round trip deposits four materials without rescuing or exposing the civilian again")
	lab._refresh_combat_status()
	_check(lab.lumber_label.text.contains("今日+4") and lumber.get_workers().is_empty(),
		"the entry displays earned materials and does not restart the same worker today")
	lab.session.report_core_destroyed()
	follower.take_damage(follower.health)
	_step_recovery(recovery,60.0)
	_check(follower.is_dead and lumber.get_workers().is_empty(),
		"the actual terminal session cannot restart recovery or resource production")
	lab.free()
	await process_frame
	print("Rule closeout checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
