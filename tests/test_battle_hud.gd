extends SceneTree
## Exercise the real map's bottom controls and bound its actually visible world.

const MAP_SCENE = preload("res://scenes/dev/yongchang_map_lab.tscn")
const BUILD_INDICES := [0, 1, 4, 6, 8]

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
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	await _check_upgrade_actions()
	var lab = MAP_SCENE.instantiate()
	root.add_child(lab)
	current_scene = lab
	await _settle()
	await physics_frame
	lab.set_process(false)
	_freeze_actors(lab)
	var hud = lab.battle_hud
	var frame: Rect2 = lab.map_rect()
	_check(frame.position == Vector2.ZERO and is_equal_approx(frame.size.x, 1280.0)
		and is_equal_approx(frame.end.y, 720.0 - hud.hud_height()),
		"the playable map uses the full width above one bottom HUD")
	_check(not lab.get_node("Interface/ReviewUI/TopBar").is_visible_in_tree()
		and not lab.get_node("Interface/ReviewUI/Sidebar").is_visible_in_tree(),
		"the former top and side panels are not permanent map obstructions")
	_check(_build_controls_fit(lab),
		"all five construction choices remain visible and inside the bottom region")
	var commands_fit := _bottom_control(lab, lab.session_panel.next_button)
	for button in lab.order_buttons:
		commands_fit = commands_fit and _bottom_control(lab, button)
	_check(commands_fit,
		"the phase action and individual/group unit commands share the bottom interface")
	var blockers: Array = hud.get_input_blockers()
	var blocked_bottom := false
	for blocker in blockers:
		if is_instance_valid(blocker) and blocker.is_visible_in_tree() \
				and blocker.get_global_rect().has_point(lab.build_buttons[0].get_global_rect().get_center()):
			blocked_bottom = true
	_check(blocked_bottom and not lab._is_map_input_point(lab.build_buttons[0].get_global_rect().get_center()),
		"the actual construction controls belong to the HUD's map-input exclusion")

	var build_cell := Vector2i.MAX
	for y in range(8, 34):
		for x in range(7, 21):
			if lab.build_manager.can_place(Vector2i(x, y), "arrow"):
				build_cell = Vector2i(x, y)
				break
		if build_cell != Vector2i.MAX:
			break
	if build_cell == Vector2i.MAX:
		_check(false, "a legitimate construction site is available for the bottom HUD")
		_finish(lab)
		return
	var site: Vector2 = lab.level.cell_to_world(build_cell)
	lab.camera.zoom = Vector2.ONE
	lab._center_on(site)
	await _settle()
	var material_before: int = lab.session.materials
	lab.build_buttons[0].pressed.emit()
	_check(lab.build_kind == "arrow" and lab.build_buttons[0].button_pressed,
		"the real bottom arrow-tower action selects the existing construction tool")
	_click(lab, lab.get_canvas_transform() * site)
	_check(lab.build_manager.get_buildings().size() == 1
		and lab.build_manager.get_buildings()[0].grid_cell == build_cell
		and lab.session.materials == material_before - 5,
		"a map press after choosing the bottom card builds at the clicked cell and pays five materials")
	_click(lab, lab.build_buttons[0].get_global_rect().get_center())
	_check(lab.build_manager.get_buildings().size() == 1
		and lab.session.materials == material_before - 5 and not lab.selection_drag_active,
		"clicking the HUD while a tool is active cannot place a second structure underneath it")
	lab.build_buttons[2].pressed.emit()
	_key(lab, KEY_Q)
	_key(lab, KEY_V)
	_check(lab.selected_followers.size() == 2
		and lab.followers[0].order_mode == Follower.OrderMode.FOLLOW
		and lab.followers[1].order_mode == Follower.OrderMode.FOLLOW,
		"Q and V still address the existing command roster through the new layout")
	_key(lab, KEY_B)
	var guard_pending: bool = lab.guard_order_pending and not lab.selection_drag_active
	_key(lab, KEY_ESCAPE)
	_check(guard_pending and not lab.guard_order_pending and not paused,
		"B still arms a guard target and Escape cancels that tool before pausing")
	_key(lab, KEY_N)
	var escort_pending: bool = lab.escort_order_pending and not lab.selection_drag_active
	_key(lab, KEY_ESCAPE)
	_check(escort_pending and not lab.escort_order_pending and not paused,
		"N still arms an escort rally target and Escape cancels it without changing unit orders")

	hud.view_toggle_button.pressed.emit()
	await _settle()
	var drawer: Control = hud.view_drawer
	var drawer_overlap := drawer.get_global_rect().intersection(lab.map_rect())
	var drawer_point := drawer_overlap.get_center()
	_check(drawer.is_visible_in_tree() and drawer_overlap.has_area() \
		and not lab._is_map_input_point(drawer_point),
		"the optional view drawer opens from the bottom bar and blocks world input over itself")
	var selection_before: Array = lab.selected_followers.duplicate()
	_drag(lab, drawer_point, drawer_point + Vector2(18, 12))
	_check(not lab.selection_drag_active and lab.selected_followers == selection_before
		and lab.build_kind.is_empty(),
		"a gesture started on the expanded view controls cannot select or command the world")
	hud.view_toggle_button.pressed.emit()
	await _settle()

	var views_inside := true
	for view in range(8):
		lab.set_view(view)
		views_inside = views_inside and _camera_inside(lab)
	_check(views_inside, "all authored gameplay view presets keep every visible map corner inside the map")
	var extremes_inside := true
	lab.camera.zoom = Vector2.ONE
	for target in [Vector2(-100000, -100000), Vector2(100000, -100000),
			Vector2(-100000, 100000), Vector2(100000, 100000)]:
		lab._center_on(target)
		extremes_inside = extremes_inside and _camera_inside(lab)
	_check(extremes_inside, "requests to inspect beyond any map corner stop at the actual map boundary")
	for _step in range(30):
		_wheel(lab, MOUSE_BUTTON_WHEEL_DOWN)
	_check(_camera_inside(lab) and lab.camera.zoom.x > 0.0,
		"repeated zooming out stops before the visible world can exceed map dimensions")
	var drag_inside := true
	for relative in [Vector2(100000, 100000), Vector2(-100000, 100000),
			Vector2(100000, -100000), Vector2(-100000, -100000)]:
		_pan(lab, relative)
		drag_inside = drag_inside and _camera_inside(lab)
	_check(drag_inside, "large middle-button drags in all directions remain within the map")
	lab.camera.zoom = Vector2.ONE
	lab._center_on(lab.level.to_global(lab.level.map_bounds.get_center()))
	var before_arrow: Vector2 = lab.camera.global_position
	var arrow := InputEventKey.new()
	arrow.physical_keycode = KEY_RIGHT
	arrow.keycode = KEY_RIGHT
	arrow.pressed = true
	Input.parse_input_event(arrow)
	await process_frame
	lab._process(20.0)
	arrow = arrow.duplicate()
	arrow.pressed = false
	Input.parse_input_event(arrow)
	await process_frame
	_check(_camera_inside(lab) and lab.camera.global_position.x > before_arrow.x,
		"held direction-key panning moves the camera but cannot expose space beyond the map")
	lab.player.global_position = lab.level.to_global(lab.level.map_bounds.position + Vector2(8, 8))
	lab.follow_player = true
	lab._process(0.1)
	lab.follow_player = false
	_check(_camera_inside(lab), "following a commander at the boundary keeps the viewport on the map")
	lab.set_ui_hidden(true)
	_check(lab.map_rect() == lab.get_viewport_rect() and _camera_inside(lab),
		"F1's enlarged full-map viewport receives its own safe position and minimum zoom")
	lab.set_ui_hidden(false)
	_check(_camera_inside(lab) and lab.map_rect().end.y < lab.get_viewport_rect().end.y,
		"restoring the HUD restores the map input area without revealing a map edge")

	root.size = Vector2i(900, 600)
	await _settle()
	lab._on_resize()
	await _settle()
	_check(_build_controls_fit(lab),
		"a genuinely smaller logical viewport retains all five bottom construction actions")
	_check(_camera_inside(lab), "resizing the viewport reapplies the camera boundary")
	var day_before: int = lab.session.day
	var money_before: int = lab.session.materials
	_key(lab, KEY_H)
	await _settle()
	_check(lab.level.layout_kind != "compact" and _camera_inside(lab),
		"historical-map comparison uses that map's own boundary instead of the former one")
	_key(lab, KEY_H)
	await _settle()
	_check(lab.level.layout_kind == "compact" and _camera_inside(lab)
		and lab.session.day == day_before and lab.session.materials == money_before,
		"returning to the compact map restores its boundary without changing session values")

	_freeze_actors(lab)
	lab.session.start_night()
	lab.player._combat._physics_process(2.0)
	var night_selection: Array = lab.selected_followers.duplicate()
	_click(lab, lab.build_buttons[0].get_global_rect().get_center())
	_check(is_zero_approx(lab.player._combat._cooldown)
		and lab.selected_followers == night_selection and not lab.selection_drag_active,
		"a night HUD click cannot shoot, start a marquee or change the selected roster")
	var night_disabled := true
	for index in BUILD_INDICES:
		night_disabled = night_disabled and lab.build_buttons[index].disabled
	_check(night_disabled, "the new construction row preserves the daytime-only build rule")
	lab.selected_followers.clear()
	lab._refresh_follower_orders()
	_key(lab, KEY_ESCAPE)
	var pause_open: bool = paused and lab.pause_panel.visible
	lab.pause_panel.resume_button.pressed.emit()
	_check(pause_open and not paused and not lab.pause_panel.visible,
		"the unified HUD leaves the existing idle-Escape pause and Resume flow available")
	_finish(lab)


func _freeze_actors(lab) -> void:
	lab.wave.set_physics_process(false)
	lab.lumber_manager.set_physics_process(false)
	lab.ally_recovery.set_physics_process(false)
	lab.ally_spacing.set_physics_process(false)
	lab.evacuation_manager.set_physics_process(false)
	lab.player.set_physics_process(false)
	lab.player._combat.set_physics_process(false)
	for follower in lab.followers:
		follower.set_physics_process(false)
		follower._combat.set_physics_process(false)
	for villager in lab.evacuation_manager.get_villagers():
		villager.set_physics_process(false)


func _camera_inside(lab) -> bool:
	var local_bounds: Rect2 = lab.level.map_bounds
	var global_start: Vector2 = lab.level.to_global(local_bounds.position)
	var global_end: Vector2 = lab.level.to_global(local_bounds.end)
	var bounds := Rect2(global_start, global_end - global_start).abs().grow(0.5)
	var visible: Rect2 = lab.map_rect()
	var inverse: Transform2D = lab.get_canvas_transform().affine_inverse()
	for screen in [visible.position, Vector2(visible.end.x, visible.position.y),
			Vector2(visible.position.x, visible.end.y), visible.end]:
		if not bounds.has_point(inverse * screen):
			return false
	return lab.camera.zoom.is_finite() and lab.camera.global_position.is_finite()


func _bottom_control(lab, control: Control) -> bool:
	return control.is_visible_in_tree() and control.get_global_rect().position.y \
		>= lab.map_rect().end.y - 0.5 \
		and lab.get_viewport_rect().grow(1.0).encloses(control.get_global_rect())


func _check_upgrade_actions() -> void:
	var lab = MAP_SCENE.instantiate()
	root.add_child(lab)
	await _settle()
	lab.wave.set_physics_process(false)
	lab.defense_command.set_physics_process(false)
	var hud = lab.battle_hud
	hud.refuge_button.pressed.emit()
	_check(lab.selected_structure == lab.refuge_core and hud.upgrade_button.visible
		and not hud.upgrade_button.disabled,
		"selecting the refuge exposes its upgrade immediately without waiting for inspection polling")
	hud.upgrade_button.pressed.emit()
	_check(lab.refuge_core.focus_unlocked and lab.session.materials == 14
		and hud.focus_button.visible and hud.focus_button.disabled,
		"the real upgrade action pays ten materials and exposes the daytime-disabled skill")
	hud.phase_button.pressed.emit()
	_check(lab.session.phase == GameSession.Phase.NIGHT
		and lab.selected_structure == lab.refuge_core and hud.focus_button.visible
		and not hud.focus_button.disabled,
		"starting a night retains the inspected refuge and immediately enables its unlocked skill")
	hud.focus_button.pressed.emit()
	_key(lab, KEY_ESCAPE)
	_check(not lab.focus_order_pending and not lab.defense_command.focus_active
		and lab.defense_command.focus_cooldown_left == 0.0 and not paused,
		"Escape cancels the targeted order before it consumes cooldown or opens pause")
	lab.free()
	await process_frame


func _build_controls_fit(lab) -> bool:
	for index in BUILD_INDICES:
		if not _bottom_control(lab, lab.build_buttons[index]):
			return false
	return true


func _click(lab, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	lab._unhandled_input(event)
	event = event.duplicate()
	event.pressed = false
	lab._input(event)


func _drag(lab, start: Vector2, finish: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = start
	lab._unhandled_input(event)
	var motion := InputEventMouseMotion.new()
	motion.position = finish
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	lab._input(motion)
	event = event.duplicate()
	event.pressed = false
	event.position = finish
	lab._input(event)


func _pan(lab, relative: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_MIDDLE
	event.pressed = true
	event.position = lab.map_rect().get_center()
	lab._unhandled_input(event)
	var motion := InputEventMouseMotion.new()
	motion.position = event.position
	motion.relative = relative
	motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	lab._unhandled_input(motion)
	event = event.duplicate()
	event.pressed = false
	lab._unhandled_input(event)


func _wheel(lab, button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = lab.map_rect().get_center()
	lab._unhandled_input(event)


func _key(lab, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	if code == KEY_F1:
		lab._input(event)
	else:
		lab._unhandled_input(event)


func _settle() -> void:
	for _frame in range(4):
		await process_frame


func _finish(lab) -> void:
	paused = false
	current_scene = null
	lab.free()
	print("Battle HUD checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)
