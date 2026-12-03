extends SceneTree
## Checks presentation against real session transitions and the existing civilian ledger.

const MAP_SCENE = preload("res://scenes/dev/yongchang_map_lab.tscn")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var lab: Node2D = await _new_lab()
	_check(lab.tutorial_panel.visible and not lab.end_panel.visible,
		"the entry opens the guide and keeps the outcome hidden")
	_check(lab.level.layout_kind == "compact" and lab.level.get_node_or_null("ArtOverlay") == null,
		"tutorial integration does not load the rejected map art")
	_check(lab.player.get_node_or_null("BodySprite") == null,
		"tutorial integration leaves the current player presentation alone")
	lab.get_node("Interface/ReviewUI/Tutorial/Content/TutorialClose").pressed.emit()
	_check(not lab.tutorial_panel.visible, "the real guide close control works")
	await _key(KEY_F3)
	_check(lab.tutorial_panel.is_visible_in_tree() and not lab.ui_hidden,
		"F3 opens the operation guide")
	await _key(KEY_F1)
	_check(lab.ui_hidden and not lab.tutorial_panel.is_visible_in_tree(),
		"F1 retains its existing whole-interface hide action")
	await _key(KEY_F3)
	_check(not lab.ui_hidden and lab.tutorial_panel.is_visible_in_tree(),
		"F3 can restore hidden UI to show the guide")
	await _key(KEY_ESCAPE)
	_check(not lab.tutorial_panel.visible, "Escape dismisses the guide")
	lab.get_node("Interface/ReviewUI/Footer/TutorialToggle").pressed.emit()
	_check(lab.tutorial_panel.visible, "the footer opens the same guide")
	var day: int = lab.session.day
	var materials: int = lab.session.materials
	lab.set_ui_hidden(true)
	lab.combat_debug_panel.show()
	lab.session.report_core_destroyed()
	_check(lab.end_panel.is_visible_in_tree() and not lab.ui_hidden,
		"loss restores hidden UI and shows the result")
	_check(not lab.tutorial_panel.visible and not lab.combat_debug_panel.visible,
		"loss closes the guide and developer controls")
	_check(lab.end_title.text.begins_with("失守") and lab.end_stats.text.contains("第 1 日失守"),
		"early loss is not described as a completed night or victory")
	_check(lab.end_stats.text.contains("未收容 12") and lab.end_stats.text.contains("损失 0"),
		"unrescued living people stay distinct from losses")
	_check(lab.session.day == day and lab.session.materials == materials,
		"the result view does not change run accounting")
	var original_id: int = lab.get_instance_id()
	lab.get_node("Interface/ReviewUI/EndScreen/Panel/Content/EndRestart").pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	lab = current_scene
	_check(lab.get_instance_id() != original_id and not lab.end_panel.visible,
		"the result restart creates a new scene without the old outcome")
	_check(lab.session.day == 1 and lab.session.materials == 12
		and lab.session.phase == GameSession.Phase.PREPARATION
		and lab.evacuation_manager.rescued_count == 0,
		"result restart clears both session state and the civilian ledger")
	_dispose(lab)
	await _check_completed_run(8, 1, "胜利")
	await _check_completed_run(7, 2, "守城完成")
	print("Tutorial/outcome checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _new_lab() -> Node2D:
	var lab := MAP_SCENE.instantiate() as Node2D
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await process_frame
	# This test drives the session API, not enemy-clear conditions (covered elsewhere).
	lab.wave.set_physics_process(false)
	lab.evacuation_manager.set_physics_process(false)
	for villager in lab.evacuation_manager.get_villagers():
		villager.set_physics_process(false)
	return lab


func _check_completed_run(rescued: int, losses: int, title: String) -> void:
	var lab: Node2D = await _new_lab()
	var people: Array = lab.evacuation_manager.get_villagers()
	# Let real route completion update the ledger; geometry/gates are covered separately.
	for index in range(rescued):
		var person: Villager = people[index]
		person.bind_gate_manager(null)
		person.bind_build_manager(null)
		person.bind_navigation(null)
		_check(person.start_evacuation(), "outcome fixture starts an existing civilian route")
		person._physics_process(1000.0)
	_check(lab.evacuation_manager.rescued_count == rescued,
		"real civilian route completions reach the bound result ledger")
	for index in range(rescued, rescued + losses):
		people[index].take_damage(100000)
	_check(lab.evacuation_manager.lost_count == losses, "civilian losses reach the same ledger")
	for night in range(lab.session.rules.total_nights):
		lab.session.start_night()
		lab.session.report_night_cleared()
		lab.session.advance_day()
	_check(lab.session.phase == GameSession.Phase.FINISHED and lab.end_panel.is_visible_in_tree(),
		"finishing the actual five-night session opens the outcome")
	_check(lab.end_title.text.begins_with(title), "the rescue threshold selects " + title)
	_check(lab.end_stats.text.contains("收容 %d / 12" % rescued)
		and lab.end_stats.text.contains("损失 %d" % losses)
		and lab.end_stats.text.contains("未收容 %d" % (12 - rescued - losses)),
		"the outcome displays separate rescue, loss and pending totals")
	await _key(KEY_F3)
	_check(not lab.tutorial_panel.visible, "the guide cannot cover a finished-run result")
	_dispose(lab)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame


func _dispose(lab: Node) -> void:
	current_scene = null
	lab.free()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
