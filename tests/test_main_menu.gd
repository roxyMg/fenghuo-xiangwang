extends SceneTree
## The front end owns no run; leaving and starting again rebuilds the real gameplay scene.

const MENU_SCENE_PATH := "res://scenes/ui/main_menu.tscn"
const GAME_SCENE_PATH := "res://scenes/dev/yongchang_map_lab.tscn"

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
	root.size = Vector2i(1280, 720)
	var menu = load(MENU_SCENE_PATH).instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	await process_frame
	_check(ProjectSettings.get_setting("application/run/main_scene") == MENU_SCENE_PATH,
		"F5 starts the new main menu rather than loading a live run first")
	_check(_session_count(root) == 0 and not paused,
		"the menu and its decorations instantiate no gameplay session")
	_check(not menu.start_button.disabled and not menu.tutorial_button.disabled
		and not menu.quit_button.disabled and root.gui_get_focus_owner() == menu.start_button,
		"all three main actions are available with keyboard focus on Start")
	menu.tutorial_button.pressed.emit()
	await process_frame
	await process_frame
	var guide = menu.tutorial_guide
	_check(guide.is_visible_in_tree() and menu.modal_backdrop.visible
		and menu.start_button.disabled and menu.tutorial_button.disabled and menu.quit_button.disabled
		and _session_count(root) == 0,
		"the tutorial opens as a modal outside gameplay with no run advancing behind it")
	var first_open_fits := true
	var scrolling_keeps_bounds := true
	for page in range(guide.tabs.tab_count):
		guide.tabs.current_tab = page
		for _frame in range(6):
			await process_frame
		first_open_fits = first_open_fits and _fits(guide) and _fits(guide.close_button)
		var page_scroll := guide.scroll_container as ScrollContainer
		var page_bar := page_scroll.get_v_scroll_bar()
		if page_bar.max_value > page_bar.page:
			var card_size: Vector2 = guide.size
			page_scroll.scroll_vertical = ceili(page_bar.max_value)
			await process_frame
			await process_frame
			scrolling_keeps_bounds = scrolling_keeps_bounds and page_scroll.scroll_vertical > 0 \
				and guide.size.is_equal_approx(card_size) and _fits(guide) and _fits(guide.close_button)
	_check(first_open_fits,
		"every first-open tutorial page keeps its card and close action in view before any window resize")
	_check(scrolling_keeps_bounds,
		"scrolling overflowing first-open pages exposes their text without enlarging the tutorial card")
	guide.tabs.current_tab = 0
	for _frame in range(6):
		await process_frame
	menu.start_game()
	await process_frame
	_check(current_scene == menu and not menu.is_starting,
		"a start request cannot launch a run behind the open tutorial")
	root.size = Vector2i(900, 600)
	await process_frame
	await process_frame
	_check(_fits(menu.get_node("MenuCard")) and _fits(guide),
		"menu and tutorial remain within the smaller supported viewport")
	var scroll: ScrollContainer = guide.scroll_container
	var bar := scroll.get_v_scroll_bar()
	scroll.scroll_vertical = ceili(bar.max_value)
	await process_frame
	_check(scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED
		and (bar.max_value <= bar.page or scroll.scroll_vertical > 0),
		"tutorial overflow can be scrolled to expose its later instructions")
	guide.close_button.pressed.emit()
	await process_frame
	_check(not guide.visible and not menu.modal_backdrop.visible
		and not menu.start_button.disabled and root.gui_get_focus_owner() == menu.tutorial_button,
		"closing the guide restores the menu and focus to its tutorial action")
	await _key(KEY_F3)
	_check(guide.is_visible_in_tree(), "the menu's F3 shortcut opens the same external guide")
	await _key(KEY_ESCAPE)
	_check(not guide.visible and not menu.start_button.disabled,
		"Escape closes the tutorial without exiting or starting gameplay")
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	menu.start_button.pressed.emit()
	var transition_started: bool = menu.is_starting
	menu.start_game()
	_check(transition_started and menu.is_starting,
		"repeated Start requests share one guarded scene transition")
	var lab = await _wait_for_scene(GAME_SCENE_PATH)
	_check(is_instance_valid(lab) and lab.scene_file_path == GAME_SCENE_PATH
		and lab.get_node_or_null("Interface/ReviewUI/Tutorial") == null
		and lab.get_node_or_null("Interface/ReviewUI/Footer/TutorialToggle") == null
		and not lab.end_panel.visible,
		"Start enters the real map directly without an embedded or automatic tutorial")
	if not is_instance_valid(lab) or lab.scene_file_path != GAME_SCENE_PATH:
		_finish()
		return
	_check(not is_instance_valid(menu) and _session_count(root) == 1
		and lab.session.day == 1 and lab.session.materials == 24,
		"the former menu is freed and exactly one fresh day-one session exists")
	lab.wave.set_physics_process(false)
	var original_id: int = lab.get_instance_id()
	var original_session: int = lab.session.get_instance_id()
	lab.session.try_spend_materials(3)
	await _key(KEY_ESCAPE)
	_check(lab.selected_followers.is_empty() and not paused and not lab.pause_panel.visible,
		"Escape first clears the current selection without pausing the map")
	await _key(KEY_ESCAPE)
	_check(paused and lab.pause_panel.visible,
		"an idle Escape opens the independent pause menu and pauses the scene tree")
	var before: Vector2 = lab.player.global_position
	var money: int = lab.session.materials
	await _held_key(KEY_D, 0.06)
	_check(lab.player.global_position == before and lab.session.materials == money,
		"movement input during pause cannot move the player or alter the run")
	lab.pause_panel.resume_button.pressed.emit()
	await process_frame
	_check(not paused and not lab.pause_panel.visible
		and lab.get_instance_id() == original_id and lab.session.materials == money,
		"the real Resume action continues the same run with its resources intact")
	lab.set_ui_hidden(true)
	await _key(KEY_ESCAPE)
	_check(paused and lab.pause_panel.visible and lab.pause_panel.resume_button.is_visible_in_tree(),
		"Escape can still pause and expose navigation when F1 has hidden the gameplay interface")
	lab.pause_panel.menu_button.pressed.emit()
	menu = await _wait_for_scene(MENU_SCENE_PATH)
	_check(is_instance_valid(menu) and menu.scene_file_path == MENU_SCENE_PATH and not paused
		and not is_instance_valid(lab) and _session_count(root) == 0,
		"Return to Main Menu frees the prior run and clears the global pause state")
	if not is_instance_valid(menu) or menu.scene_file_path != MENU_SCENE_PATH:
		_finish()
		return
	menu.start_button.pressed.emit()
	lab = await _wait_for_scene(GAME_SCENE_PATH)
	_check(is_instance_valid(lab) and lab.scene_file_path == GAME_SCENE_PATH
		and lab.session.get_instance_id() != original_session
		and lab.session.day == 1 and lab.session.materials == 24
		and lab.followers.size() == 2 and lab.evacuation_manager.rescued_count == 0
		and not lab.ui_hidden and not paused,
		"starting after returning creates a clean run with no spent resources, rescue state or hidden UI")
	if not is_instance_valid(lab) or lab.scene_file_path != GAME_SCENE_PATH:
		_finish()
		return
	lab.session.report_core_destroyed()
	var outcome_menu := lab.end_panel.find_child("EndMainMenu", true, false) as Button
	_check(lab.end_panel.visible and outcome_menu != null,
		"the result offers a real Return to Main Menu action")
	if outcome_menu != null:
		outcome_menu.pressed.emit()
		menu = await _wait_for_scene(MENU_SCENE_PATH)
		_check(is_instance_valid(menu) and menu.scene_file_path == MENU_SCENE_PATH
			and _session_count(root) == 0 and not paused,
			"returning from an outcome also releases the finished session")
	await _check_player_interface()
	_finish()


func _check_player_interface() -> void:
	var map_scene := load(GAME_SCENE_PATH) as PackedScene
	var lab := map_scene.instantiate() as Node2D
	# Exercise the export assembly with the editor executable used by check.ps1.
	lab.developer_tools_enabled = false
	root.add_child(lab)
	await process_frame
	var hud: BattleHud = lab.battle_hud
	var totals: Array[int] = []
	for night in range(1, 6):
		totals.append(lab.wave.get_night_enemy_composition(night).total)
	_check(totals == [11, 14, 30, 60, 80] and lab.session.materials == 24,
		"player assembly starts with doubled materials and the saved five-night profile")
	_check(lab.session_panel == null and lab.combat_debug_panel == null and lab.wave_editor_panel == null,
		"player assembly does not instantiate developer panels")
	hud.view_toggle_button.pressed.emit()
	_check(hud.view_drawer.visible and lab.get_build_control("debug") == null and lab.night_preview == null
		and not lab.reference_check.is_visible_in_tree() and lab.route_check.is_visible_in_tree(),
		"the player drawer keeps route inspection without developer controls")
	await _key(KEY_F2)
	await _key(KEY_F4)
	await _key(KEY_H)
	_check(not paused and lab.level.layout_kind == "compact" and not lab.selected_followers.is_empty(),
		"developer hotkeys cannot pause, change layout or clear selection in the player assembly")
	var session: GameSession = lab.session
	var start_available := not hud.phase_button.disabled and hud.phase_button.text == "开始夜晚"
	hud.phase_button.pressed.emit()
	_check(start_available and session.phase == GameSession.Phase.NIGHT and hud.phase_button.disabled,
		"the player phase button starts a real night without the debug panel")
	session.report_night_cleared()
	var dawn_available := not hud.phase_button.disabled and hud.phase_button.text == "确认黎明结算"
	hud.phase_button.pressed.emit()
	_check(dawn_available and session.phase == GameSession.Phase.PREPARATION and session.day == 2,
		"the player phase button confirms dawn and starts day two")
	lab.refuge_core.take_damage(lab.refuge_core.health)
	_check(lab.end_panel.visible and lab.end_title.text.begins_with("失守")
		and lab.end_panel.find_child("EndRestart", true, false) != null,
		"core defeat shows the result and restart action without a debug panel")
	lab.free()


func _session_count(node: Node) -> int:
	var result := 1 if node is GameSession else 0
	for child in node.get_children():
		result += _session_count(child)
	return result


func _fits(control: Control) -> bool:
	return root.get_visible_rect().grow(1.0).encloses(control.get_global_rect())


func _wait_for_scene(path: String) -> Node:
	for _frame in range(8):
		await process_frame
		if is_instance_valid(current_scene) and current_scene.scene_file_path == path:
			await process_frame
			return current_scene
	return current_scene


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame


func _held_key(code: Key, duration: float) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await create_timer(duration, true).timeout
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame


func _finish() -> void:
	paused = false
	if is_instance_valid(current_scene):
		var scene := current_scene
		current_scene = null
		scene.free()
	print("Main menu checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)
