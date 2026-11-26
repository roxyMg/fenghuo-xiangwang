extends SceneTree
## Checks the map/session connection and real scene restart, not cosmetic layout.

const MAP_SCENE_PATH := "res://scenes/dev/yongchang_map_lab.tscn"
const MapScene = preload(MAP_SCENE_PATH)
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(ProjectSettings.get_setting("application/run/main_scene", "") == MAP_SCENE_PATH,
		"the map lab is the default entry")
	var lab: Node2D = MapScene.instantiate()
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await process_frame
	var session: GameSession = lab.get_node("GameSession")
	var panel: SessionDebugPanel = lab.session_panel
	var preview: OptionButton = lab.night_preview
	var world_tint: CanvasModulate = lab.get_node("WorldTint")
	var overlay: Control = lab.get_node("Interface/MapOverlay")
	var camera: Camera2D = lab.get_node("MapCamera")
	var player: CharacterBody2D = lab.get_node("Player")
	var initial_player_position: Vector2 = player.position
	var initial_camera_position: Vector2 = camera.position
	var initial_camera_zoom: Vector2 = camera.zoom
	var initial_instance_id: int = lab.get_instance_id()
	var material_events: Array[int] = []
	session.materials_changed.connect(func(amount: int): material_events.append(amount))

	_check(session.phase == GameSession.Phase.PREPARATION and session.day == 1 and session.materials == 12,
		"map session starts at day one with initial materials")
	_check(panel.session == session, "the controls bind the map's existing session")
	_check(panel.phase_label.text.contains("第 1 /") and panel.phase_label.text.contains("白天部署"),
		"the panel immediately displays the initial day and phase")
	_check(panel.materials_label.text.contains("工料 12"), "the panel immediately displays initial materials")
	_check(not panel.next_button.disabled and panel.clear_button.disabled,
		"only the preparation transition is initially enabled")
	_check(preview.selected == 0 and lab.preview_night == 1,
		"route inspection follows the real first day by default")
	_check(world_tint.color.is_equal_approx(Color.WHITE), "preparation leaves world colors unchanged")
	_check(world_tint.get_canvas() != overlay.get_canvas() and panel.get_canvas() == overlay.get_canvas(),
		"map annotations and session controls use a canvas separate from the world tint")
	var initial_panel_modulate: Color = panel.modulate
	var initial_overlay_modulate: Color = overlay.modulate

	lab.route_check.button_pressed = true
	_check(not preview.disabled, "enabling route inspection makes its night selector available")
	_select_preview(preview, 5)
	_check(lab.preview_night == 5, "a fixed fifth-night preview selects fifth-night routes")
	_check(session.day == 1 and session.phase == GameSession.Phase.PREPARATION and session.materials == 12,
		"fixed route inspection cannot change the real day, phase or materials")

	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.NIGHT and session.day == 1,
		"the start button enters the real session's night")
	_check(panel.phase_label.text.contains("夜间守备") and panel.next_button.disabled and not panel.clear_button.disabled,
		"the panel updates its phase and enabled transitions from the real session")
	_check(not world_tint.color.is_equal_approx(Color.WHITE), "night changes the world tint")
	_check(panel.modulate == initial_panel_modulate and overlay.modulate == initial_overlay_modulate
		and world_tint.get_canvas() != panel.get_canvas(), "night tint stays outside the interface canvas")
	_check(lab.preview_night == 5 and preview.selected == 5,
		"entering the real night preserves a fixed route preview")
	panel.clear_button.pressed.emit()
	_check(session.phase == GameSession.Phase.DAWN, "the developer clear button reports a cleared night")
	_check(not panel.next_button.disabled and panel.clear_button.disabled,
		"dawn enables settlement and disables a second clear report")
	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.PREPARATION and session.day == 2 and session.materials == 18,
		"the settlement button starts day two and grants its income")
	_check(material_events == [18], "day-two income is emitted once")
	panel.clear_button.pressed.emit()
	_check(not session.advance_day() and session.materials == 18 and material_events == [18],
		"repeated clear or settlement cannot grant duplicate income")
	_check(panel.phase_label.text.contains("第 2 /") and panel.phase_label.text.contains("白天部署")
		and panel.materials_label.text.contains("工料 18"), "the panel follows the real second-day state")
	_check(preview.selected == 5 and lab.preview_night == 5,
		"advancing the real day preserves a fixed fifth-night preview")
	_check(preview.get_item_text(0).contains("第 2 夜"), "the follow option names the current real night")
	_select_preview(preview, 0)
	_check(lab.preview_night == 2 and session.day == 2 and session.materials == 18,
		"switching back to follow immediately restores the real second-night preview")
	_check(world_tint.color.is_equal_approx(Color.WHITE), "settlement restores preparation world colors")
	_check(session.try_spend_materials(3) and panel.materials_label.text.contains("工料 15"),
		"material changes outside the panel still update its display")

	# Change all review-only state before clicking the same reset control as the user.
	lab.set_view(2)
	player.position += Vector2(64, 64)
	player.velocity = Vector2(40, 20)
	camera.position += Vector2(80, -40)
	camera.zoom *= 1.25
	lab.follow_player = true
	lab.selected_cell = Vector2i(0, 0)
	lab.grid_check.button_pressed = true
	lab.inference_check.button_pressed = false
	_select_preview(preview, 5)
	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.NIGHT and session.day == 2,
		"restart begins from an altered session rather than its default state")
	panel.get_node("Content/ResetRun").pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var restored: Node2D = current_scene as Node2D
	_check(is_instance_valid(restored), "reset reloads the current map scene")
	if not is_instance_valid(restored):
		_finish()
		return
	_check(restored.get_instance_id() != initial_instance_id, "reset creates a fresh scene instance")
	var restored_session: GameSession = restored.get_node("GameSession")
	var restored_panel: SessionDebugPanel = restored.session_panel
	var restored_player: CharacterBody2D = restored.get_node("Player")
	var restored_camera: Camera2D = restored.get_node("MapCamera")
	_check(restored_session.phase == GameSession.Phase.PREPARATION and restored_session.day == 1
		and restored_session.materials == 12, "restart restores the initial phase, day and materials")
	_check(restored_panel.session == restored_session and restored_panel.phase_label.text.contains("第 1 /")
		and restored_panel.materials_label.text.contains("工料 12"), "the restarted controls bind the fresh session")
	_check(restored_player.position.is_equal_approx(initial_player_position) and restored_player.velocity.is_zero_approx(),
		"restart restores the player's spawn and motion state")
	_check(restored.current_view == 0 and not restored.follow_player,
		"restart restores the full-map view without following the player")
	_check(restored_camera.position.is_equal_approx(initial_camera_position)
		and restored_camera.zoom.is_equal_approx(initial_camera_zoom), "restart restores the initial camera position and zoom")
	_check(restored.selected_cell == Vector2i(-999, -999), "restart clears the selected cell")
	_check(not restored.show_routes and not restored.show_grid and restored.show_inference,
		"restart restores route, grid and inference visibility")
	_check(not restored.route_check.button_pressed and not restored.grid_check.button_pressed
		and restored.inference_check.button_pressed, "restart restores the visibility controls")
	_check(not restored.get_node("Level/TerrainMask").visible, "restart also hides the actual terrain mask")
	_check(restored.preview_night == 1 and restored.night_preview.selected == 0 and restored.night_preview.disabled,
		"restart restores the first-night follow preview and its disabled control")
	_check(restored.get_node("WorldTint").color.is_equal_approx(Color.WHITE), "restart removes the previous night's world tint")
	current_scene = null
	restored.free()
	_finish()


func _select_preview(preview: OptionButton, index: int) -> void:
	# Programmatic selection does not emit the user's item_selected signal.
	preview.select(index)
	preview.item_selected.emit(index)


func _finish() -> void:
	print("Yongchang session checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
