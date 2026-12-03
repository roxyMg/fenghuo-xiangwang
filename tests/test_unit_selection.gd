extends SceneTree
## Exercise the F5 entry's press/motion/release routing with its real command roster.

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
	lab.tutorial_panel.hide()
	lab.wave.set_physics_process(false)
	lab.lumber_manager.set_physics_process(false)
	lab.ally_recovery.set_physics_process(false)
	var anchor := Vector2i.MAX
	for y in range(8, 34):
		for x in range(7, 21):
			if lab.build_manager.can_place(Vector2i(x, y), "barracks"):
				anchor = Vector2i(x, y)
				break
		if anchor != Vector2i.MAX:
			break
	if anchor == Vector2i.MAX or not lab.build_manager.try_place(anchor, "barracks"):
		_check(false, "the real F5 entry can recruit the selection fixture")
		lab.free()
		quit(1)
		return
	var barracks = lab.build_manager.get_building_at(anchor + Vector2i(2, 2))
	barracks.set_physics_process(false)
	await physics_frame
	await physics_frame
	for _soldier in range(3):
		barracks._physics_process(0.81)
		await physics_frame
		await physics_frame
	_check(lab.followers.size() == 5, "two followers and the real three-man garrison share the command roster")
	if lab.followers.size() != 5:
		lab.free()
		quit(1)
		return
	lab.player.set_physics_process(false)
	lab.player._combat.set_physics_process(false)
	for follower in lab.followers:
		follower.set_physics_process(false)
		follower._combat.set_physics_process(false)
	lab.follow_player = false
	lab.camera.zoom = Vector2.ONE
	lab._center_on(Vector2(2208, 960))
	lab.camera.force_update_scroll()
	lab.player.global_position = Vector2(2096, 960)
	var positions := [Vector2(2152, 928), Vector2(2208, 928), Vector2(2264, 928),
		Vector2(2152, 992), Vector2(2208, 992)]
	for index in range(5):
		lab.followers[index].global_position = positions[index]
	await process_frame
	var points: Array[Vector2] = []
	var orders: Array = []
	for follower in lab.followers:
		points.append(follower.get_global_transform_with_canvas().origin)
		orders.append([follower.order_mode, follower.guard_position])
	var first_row_start: Vector2 = points[0] - Vector2(12, 12)
	var first_row_end: Vector2 = points[2] + Vector2(12, 12)
	var all_start: Vector2 = first_row_start
	var all_end: Vector2 = points[2] + Vector2(12, 76)
	var empty: Vector2 = first_row_start - Vector2(50, 35)

	_seed(lab, [0, 1])
	_click(lab, points[0])
	_check(_selected(lab, [1]), "clicking an already selected ally removes only that ally")
	_click(lab, points[2])
	_check(_selected(lab, [2]), "an unselected ally replaces the previous selection without Shift")
	_click(lab, points[1], true)
	_click(lab, points[2], true)
	_check(_selected(lab, [1]), "Shift-click adds unselected allies and removes selected allies")
	_click(lab, points[1])
	_check(lab.selected_followers.is_empty(), "clicking the last selected ally clears selection")
	lab.order_buttons[1].pressed.emit()
	lab.order_buttons[1].pressed.emit()
	_check(lab.selected_followers.is_empty(), "the individual follower button also toggles its selection off")
	lab.garrison_button.pressed.emit()
	_check(_selected(lab, [2, 3, 4]), "the garrison button selects the three real recruited soldiers")
	_click(lab, points[0], true)
	lab.garrison_button.pressed.emit()
	_check(_selected(lab, [0]), "toggling a fully selected garrison removes it and preserves other allies")
	_key(lab, KEY_Q)
	_key(lab, KEY_Q)
	_check(_selected(lab, [0, 1, 2, 3, 4]), "Q remains an idempotent select-all command")

	_seed(lab, [4])
	_press(lab, first_row_start)
	_check(not lab.selection_drag_active and _selected(lab, [4]), "pressing alone neither starts a visible marquee nor changes selection")
	_motion(lab, first_row_start + Vector2(6, 0))
	_check(lab.selection_drag_active, "six screen pixels starts the marquee")
	_motion(lab, first_row_end)
	_check(lab.selection_rect.is_equal_approx(Rect2(first_row_start, first_row_end - first_row_start)),
		"the visible marquee tracks the pointer in screen coordinates")
	_release(lab, first_row_end)
	_check(not lab.selection_drag_active and _selected(lab, [0, 1, 2]), "a forward marquee replaces the selection with enclosed allies")
	_drag(lab, first_row_end, first_row_start)
	_check(_selected(lab, [0, 1, 2]), "a reverse-direction marquee selects the same allies")
	_seed(lab, [0, 4])
	_drag(lab, first_row_start, first_row_end, true)
	_check(_selected(lab, [0, 1, 2, 4]), "Shift-marquee appends allies without toggling existing members off")
	_drag(lab, points[0], first_row_end)
	_check(_selected(lab, [0, 1, 2]), "a marquee may begin directly on a friendly unit")
	_drag(lab, empty, empty + Vector2(20, 15))
	_check(lab.selected_followers.is_empty(), "an empty ordinary marquee clears selection")
	_press(lab, points[1])
	_motion(lab, points[1] + Vector2(3, 0))
	_release(lab, points[1] + Vector2(3, 0))
	_check(_selected(lab, [1]), "movement below the threshold remains a point selection")

	var enemy := RouteEnemy.new()
	lab.combat_world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = positions[1] + Vector2(20, 0)
	var villager: Villager = lab.evacuation_manager.get_villagers()[0]
	villager.set_physics_process(false)
	villager.global_position = positions[1] - Vector2(20, 0)
	_drag(lab, all_start - Vector2(70, 0), all_end)
	_check(_selected(lab, [0, 1, 2, 3, 4]) and lab.followers.size() == 5,
		"a box containing the player, an enemy and a villager selects only the allied combat roster")
	lab.followers[4].hide()
	_drag(lab, all_start, all_end)
	_check(_selected(lab, [0, 1, 2, 3]), "hidden allies are excluded from marquee selection")
	_key(lab, KEY_Q)
	_check(_selected(lab, [0, 1, 2, 3]), "Q applies the same visible-ally eligibility rule")
	lab.followers[4].show()
	var orders_unchanged := true
	for index in range(5):
		orders_unchanged = orders_unchanged and orders[index] == [
			lab.followers[index].order_mode, lab.followers[index].guard_position]
	_check(orders_unchanged, "point, button and marquee selection preserve follow/guard orders")

	lab.session.start_night()
	_press(lab, empty)
	_check(is_zero_approx(lab.player._combat._cooldown), "night mouse-down does not fire before a click can become a drag")
	_motion(lab, all_end)
	_release(lab, all_end)
	_check(is_zero_approx(lab.player._combat._cooldown), "a completed night marquee never fires the player's weapon")
	_click(lab, empty)
	_check(lab.player._combat._cooldown > 0.0, "a short empty-ground night click still fires on release")
	lab.player._combat._physics_process(1.0)
	var inspection: Control = lab.detail_label.get_parent()
	var ui_point := inspection.get_global_rect().get_center()
	_seed(lab, [1])
	_drag(lab, ui_point, empty)
	_check(_selected(lab, [1]) and not lab.selection_drag_active
		and is_zero_approx(lab.player._combat._cooldown), "the inspection panel cannot initiate map selection or shooting")
	_drag(lab, lab.evacuation_panel.get_global_rect().get_center(), empty)
	_check(_selected(lab, [1]) and is_zero_approx(lab.player._combat._cooldown),
		"the civilian panel cannot initiate map selection or shooting")
	_press(lab, all_start)
	_motion(lab, Vector2(-100, -100))
	_check(lab.selection_drag_active and lab.selection_rect.position == lab.map_rect().position,
		"dragging outside the map clamps the visible box to the map boundary")
	_release(lab, Vector2(-100, -100))
	_check(not lab.selection_drag_active and lab.build_kind.is_empty()
		and is_zero_approx(lab.player._combat._cooldown), "an out-of-map release completes selection without activating UI or shooting")

	_seed(lab, [0])
	_press(lab, all_start)
	_motion(lab, all_end)
	_key(lab, KEY_ESCAPE)
	_release(lab, all_end)
	_check(not lab.selection_drag_active and lab.selected_followers.is_empty()
		and is_zero_approx(lab.player._combat._cooldown), "Escape cancels a drag and clears normal selection without a deferred shot")
	_press(lab, all_start)
	_motion(lab, all_end)
	_key(lab, KEY_F1)
	_release(lab, all_end)
	_check(lab.ui_hidden and not lab.selection_drag_active
		and is_zero_approx(lab.player._combat._cooldown), "F1 cancels a gesture before changing map layout")
	_press(lab, Vector2(12, 12))
	_motion(lab, Vector2(40, 40))
	_check(lab.selection_drag_active and lab.selection_rect.position == Vector2(12, 12),
		"hidden UI permits marquee selection across the full viewport")
	_release(lab, Vector2(40, 40))
	_key(lab, KEY_F1)
	_press(lab, empty)
	_motion(lab, empty + Vector2(20, 20))
	_key(lab, KEY_H)
	_release(lab, empty + Vector2(20, 20))
	_check(lab.level.layout_kind != "compact" and not lab.selection_drag_active,
		"H reference-map switching cancels the current gesture")
	_key(lab, KEY_H)
	lab.camera.zoom = Vector2.ONE
	lab._center_on(Vector2(2208, 960))
	lab.camera.force_update_scroll()
	lab.player._combat.set_physics_process(false)
	lab.player._combat._physics_process(1.0)
	lab._select_build("demolish")
	_drag(lab, empty, empty + Vector2(20, 20))
	_check(not lab.selection_drag_active and lab.build_kind == "demolish"
		and is_zero_approx(lab.player._combat._cooldown), "a construction tool retains click priority over selection")
	_key(lab, KEY_ESCAPE)
	_seed(lab, [0])
	lab._prepare_guard_order()
	_press(lab, empty)
	_motion(lab, empty + Vector2(20, 20))
	_check(not lab.selection_drag_active and not lab.guard_order_pending,
		"B target placement retains click priority and does not begin a marquee")
	_release(lab, empty + Vector2(20, 20))
	lab.followers[4].take_damage(10000)
	_drag(lab, all_start, all_end)
	_check(lab.ally_recovery.is_recovering(lab.followers[4])
		and _selected(lab, [0, 1, 2, 3]), "a downed ally in retreat is excluded even while its body remains visible")
	lab.free()
	await process_frame
	print("Unit selection checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _seed(lab, indices: Array) -> void:
	lab.selected_followers.clear()
	for index in indices:
		lab.selected_followers.append(index)
	lab._refresh_follower_orders()


func _selected(lab, expected: Array) -> bool:
	var actual: Array = lab.selected_followers.duplicate()
	actual.sort()
	var sorted: Array = expected.duplicate()
	sorted.sort()
	return actual == sorted


func _press(lab, point: Vector2, additive: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	event.global_position = point
	event.shift_pressed = additive
	lab._unhandled_input(event)


func _motion(lab, point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	lab._input(event)


func _release(lab, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	lab._input(event)


func _click(lab, point: Vector2, additive: bool = false) -> void:
	_press(lab, point, additive)
	_release(lab, point)


func _drag(lab, start: Vector2, end: Vector2, additive: bool = false) -> void:
	_press(lab, start, additive)
	_motion(lab, end)
	_release(lab, end)


func _key(lab, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = true
	if keycode in [KEY_F1, KEY_F3] or (keycode == KEY_ESCAPE and lab.selection_drag_active):
		lab._input(event)
	else:
		lab._unhandled_input(event)
