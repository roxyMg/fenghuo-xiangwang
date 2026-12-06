extends SceneTree
## Recruitment must reach the real selection, combat and evacuation providers.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _run() -> void:
	var lab = load("res://scenes/dev/yongchang_map_lab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	await physics_frame
	_check(lab.followers.size() == 2 and lab.build_buttons.size() == 9,
		"F5 retains the two original followers and adds one barracks construction control")
	var anchor := Vector2i.MAX
	for y in range(8, 34):
		for x in range(7, 21):
			if lab.build_manager.can_place(Vector2i(x,y),"barracks"):
				anchor = Vector2i(x,y)
				break
		if anchor != Vector2i.MAX:
			break
	_check(anchor != Vector2i.MAX, "the authored castle has a legal nine-cell barracks site")
	if anchor == Vector2i.MAX:
		lab.free()
		quit(1)
		return
	var before: Array = lab.evacuation_manager.get_villagers()
	_check(lab.build_manager.try_place(anchor,"barracks") and lab.session.materials == 16,
		"the real construction signal binds a paid barracks through the existing entry")
	var barracks = lab.build_manager.get_building_at(anchor + Vector2i(2,2))
	barracks.set_physics_process(false)
	await physics_frame
	await physics_frame
	for _soldier in range(3):
		barracks._physics_process(0.81)
		await physics_frame
		await physics_frame
	var squad: Array = barracks.get_soldiers()
	_check(squad.size() == 3 and lab.followers.size() == 5,
		"all three recruited infantry enter the actual command roster without replacing the bow followers")
	_check(lab.evacuation_manager.get_villagers() == before
		and lab.evacuation_manager._followers.size() == 5,
		"new soldiers join the escort provider without respawning or resetting the twelve civilians")
	lab._select_garrison()
	_check(lab.selected_followers == [2,3,4] and lab.garrison_button.text.contains("3人"),
		"the garrison control selects exactly the recruited squad and displays its living count")
	lab._select_followers(-1)
	_check(lab.selected_followers.size() == 5,
		"the existing Q/all selection includes both bow followers and the new ground soldiers")
	lab.wave.set_physics_process(false)
	lab.session.start_night()
	var targets: Array = lab.wave.get_melee_targets()
	var registered := squad.size() == 3
	for soldier in squad:
		registered = registered and targets.has(soldier)
	_check(registered, "real night enemies can target every recruited infantry health owner")
	var queue: int = barracks.produced_count
	lab._on_reference_toggled(true)
	barracks._physics_process(2.0)
	_check(barracks.produced_count == queue and lab.followers.size() == 5,
		"H reference inspection preserves the squad and one-time recruitment state")
	lab._on_reference_toggled(false)
	_check(lab.followers.size() == 5 and lab.evacuation_manager.get_villagers() == before,
		"returning from H rebinds the same infantry and civilians to the replacement map")
	if not squad.is_empty():
		squad[0].take_damage(10000)
	lab._refresh_follower_orders()
	_check(lab.garrison_button.text.contains("2人"),
		"the real squad selector updates after a recruited soldier dies")
	lab.free()
	await process_frame
	print("Barracks integration checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
