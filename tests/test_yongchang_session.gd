extends SceneTree
## Checks the map/session connection and real scene restart, not cosmetic layout.

const MAP_SCENE_PATH := "res://scenes/dev/yongchang_map_lab.tscn"
const MapScene = preload(MAP_SCENE_PATH)
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check_panel_rebinding() -> void:
	var holder := Node.new()
	root.add_child(holder)
	var first := GameSession.new()
	var second := GameSession.new()
	holder.add_child(first)
	holder.add_child(second)
	var panel := load("res://scenes/dev/session_debug_panel.tscn").instantiate() as SessionDebugPanel
	holder.add_child(panel)
	panel.bind_session(first)
	panel.bind_session(second)
	var phase_before := panel.phase_label.text
	var materials_before := panel.materials_label.text
	first.try_spend_materials(3)
	first.start_night()
	first.set_unlimited_materials(true)
	_check(panel.phase_label.text == phase_before and panel.materials_label.text == materials_before,
		"rebinding the panel isolates its display from the previous session's events")
	second.try_spend_materials(3)
	second.start_night()
	second.set_unlimited_materials(true)
	_check(panel.phase_label.text.contains("夜间守备") and panel.materials_label.text.contains("∞")
		and panel.materials_label.text.contains(str(second.materials))
		and panel.next_button.disabled and not panel.clear_button.disabled,
		"the newly bound session still updates phase, materials and development mode")
	panel.bind_session(null)
	phase_before = panel.phase_label.text
	materials_before = panel.materials_label.text
	second.report_night_cleared()
	second.advance_day()
	second.set_unlimited_materials(false)
	second.try_spend_materials(1)
	_check(panel.session == null and panel.next_button.disabled and panel.clear_button.disabled
		and panel.phase_label.text == phase_before and panel.materials_label.text == materials_before,
		"binding no session disables transitions and stops responses to the old session")
	panel.bind_session(second)
	panel.free()
	var detached := true
	for external_session in [first, second]:
		for signal_name in ["phase_changed", "materials_changed", "materials_mode_changed"]:
			detached = detached and external_session.get_signal_connection_list(signal_name).is_empty()
	_check(detached, "freeing the panel leaves no subscriptions on either external session")
	holder.free()


func _run() -> void:
	_check_panel_rebinding()
	_check(ProjectSettings.get_setting("application/run/main_scene", "") == "res://scenes/ui/main_menu.tscn",
		"the main menu is the default entry before starting the playable map")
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
	var level: YongchangGraybox = lab.level
	var initial_player_position: Vector2 = player.position
	var initial_camera_position: Vector2 = camera.position
	var initial_camera_zoom: Vector2 = camera.zoom
	var initial_instance_id: int = lab.get_instance_id()
	var material_events: Array[int] = []
	session.materials_changed.connect(func(amount: int): material_events.append(amount))

	_check(session.phase == GameSession.Phase.PREPARATION and session.day == 1 and session.materials == 24,
		"map session starts at day one with initial materials")
	_check(panel.session == session, "the controls bind the map's existing session")
	_check(panel.phase_label.text.contains("第 1 /") and panel.phase_label.text.contains("白天部署"),
		"the panel immediately displays the initial day and phase")
	_check(panel.materials_label.text.contains("工料 24"), "the panel immediately displays initial materials")
	_check(not panel.next_button.disabled and panel.clear_button.disabled,
		"only the preparation transition is initially enabled")
	_check(preview.selected == 0 and lab.preview_night == 1,
		"route inspection follows the real first day by default")
	_check(world_tint.color.is_equal_approx(Color.WHITE), "preparation leaves world colors unchanged")
	_check(world_tint.get_canvas() != overlay.get_canvas() and panel.get_canvas() == overlay.get_canvas(),
		"map annotations and session controls use a canvas separate from the world tint")
	var initial_panel_modulate: Color = panel.modulate
	var initial_overlay_modulate: Color = overlay.modulate
	_check(level.layout_kind == "compact" and not lab.reference_check.button_pressed,
		"the single entry starts with the compact gameplay layout")
	_check(not lab.show_fields and not lab.fields_check.button_pressed
		and not lab.fields_check.disabled, "firing-arc inspection starts off and available")
	_check_east_art(lab)
	_check_refuge_comparison(lab)
	await _check_interface_visibility(lab)

	lab.route_check.button_pressed = true
	lab.set_developer_route_preview(true)
	_check(not preview.disabled, "enabling route inspection makes its night selector available")
	_select_preview(preview, 5)
	_check(lab.preview_night == 5, "a fixed fifth-night preview selects fifth-night routes")
	_check(session.day == 1 and session.phase == GameSession.Phase.PREPARATION and session.materials == 24,
		"fixed route inspection cannot change the real day, phase or materials")

	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.NIGHT and session.day == 1,
		"the start button enters the real session's night")
	_check(panel.phase_label.text.contains("夜间守备") and panel.next_button.disabled and not panel.clear_button.disabled,
		"the panel updates its phase and enabled transitions from the real session")
	_check(lab.day_night_lighting.get_ambient_target().is_equal_approx(DayNightLighting.NIGHT_COLOR),
		"night requests the dark world tint")
	lab.day_night_lighting._process(lab.day_night_lighting.transition_seconds)
	_check(world_tint.color.is_equal_approx(DayNightLighting.NIGHT_COLOR),
		"night finishes the world tint transition")
	_check(panel.modulate == initial_panel_modulate and overlay.modulate == initial_overlay_modulate
		and world_tint.get_canvas() != panel.get_canvas(), "night tint stays outside the interface canvas")
	_check(lab.preview_night == 5 and preview.selected == 5,
		"entering the real night preserves a fixed route preview")
	lab.reference_check.button_pressed = true
	_check(lab.level.layout_kind == "historical" and panel.session == session
		and session.phase == GameSession.Phase.NIGHT and session.day == 1
		and session.materials == 24 and lab.preview_night == 5,
		"reference comparison during night preserves the same session and fixed preview")
	lab.reference_check.button_pressed = false
	_check(lab.level.layout_kind == "compact" and session.phase == GameSession.Phase.NIGHT
		and not world_tint.color.is_equal_approx(Color.WHITE),
		"returning to the compact layout does not end or lighten the real night")
	panel.clear_button.pressed.emit()
	_check(session.phase == GameSession.Phase.DAWN, "the developer clear button reports a cleared night")
	_check(not panel.next_button.disabled and panel.clear_button.disabled,
		"dawn enables settlement and disables a second clear report")
	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.PREPARATION and session.day == 2 and session.materials == 36,
		"the settlement button starts day two and grants its income")
	_check(material_events == [36], "day-two income is emitted once")
	panel.clear_button.pressed.emit()
	_check(not session.advance_day() and session.materials == 36 and material_events == [36],
		"repeated clear or settlement cannot grant duplicate income")
	_check(panel.phase_label.text.contains("第 2 /") and panel.phase_label.text.contains("白天部署")
		and panel.materials_label.text.contains("工料 36"), "the panel follows the real second-day state")
	_check(preview.selected == 5 and lab.preview_night == 5,
		"advancing the real day preserves a fixed fifth-night preview")
	_check(preview.get_item_text(0).contains("第 2 夜"), "the follow option names the current real night")
	_select_preview(preview, 0)
	_check(lab.preview_night == 2 and session.day == 2 and session.materials == 36,
		"switching back to follow immediately restores the real second-night preview")
	_check(lab.day_night_lighting.get_ambient_target().is_equal_approx(Color.WHITE),
		"settlement requests preparation world colors")
	lab.day_night_lighting._process(lab.day_night_lighting.transition_seconds)
	_check(world_tint.color.is_equal_approx(Color.WHITE), "settlement restores preparation world colors")
	_check(session.try_spend_materials(3) and panel.materials_label.text.contains("工料 33"),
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
	lab.fields_check.button_pressed = true
	lab.reference_check.button_pressed = true
	lab.art_check.button_pressed = false
	_select_preview(preview, 5)
	panel.next_button.pressed.emit()
	_check(session.phase == GameSession.Phase.NIGHT and session.day == 2,
		"restart begins from an altered session rather than its default state")
	_check_refuge_failure(lab)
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
		and restored_session.materials == 24, "restart restores the initial phase, day and materials")
	var restored_core := restored.get("refuge_core") as RefugeCore
	_check(restored_core != null and restored_core.health == restored_core.max_health
		and restored_core.is_operational and not restored_core.is_destroyed
		and restored_session.failure_reason.is_empty(),
		"restart replaces the destroyed refuge and clears the previous loss")
	_check(restored_panel.session == restored_session and restored_panel.phase_label.text.contains("第 1 /")
		and restored_panel.materials_label.text.contains("工料 24"), "the restarted controls bind the fresh session")
	_check(restored_player.position.is_equal_approx(initial_player_position) and restored_player.velocity.is_zero_approx(),
		"restart restores the player's spawn and motion state")
	_check(restored.current_view == 0 and not restored.follow_player,
		"restart restores the full-map view without following the player")
	_check(restored_camera.position.is_equal_approx(initial_camera_position)
		and restored_camera.zoom.is_equal_approx(initial_camera_zoom), "restart restores the initial camera position and zoom")
	_check(restored.selected_cell == Vector2i(-999, -999), "restart clears the selected cell")
	_check(not restored.show_routes and not restored.show_grid and not restored.show_inference,
		"restart restores a clean map without route, grid or research overlays")
	_check(not restored.route_check.button_pressed and not restored.grid_check.button_pressed
		and not restored.inference_check.button_pressed, "restart restores the visibility controls")
	_check(not restored.get_node("Level/TerrainMask").visible, "restart also hides the actual terrain mask")
	_check(restored.level.layout_kind == "compact" and not restored.reference_check.button_pressed,
		"restart leaves historical comparison and restores compact geometry")
	_check(not restored.show_fields and not restored.fields_check.button_pressed
		and not restored.fields_check.disabled, "restart clears the firing-arc inspection state")
	_check(not restored.art_check.button_pressed and restored.art_check.disabled
		and not restored.get_node("Level/EastArt").visible,
		"restart keeps historical art hidden on the compact geometry")
	_check(restored.level.has_node("ConfirmedMapArt"),
		"restart restores the confirmed art on the compact battlefield")
	_check(restored.preview_night == 1 and restored.night_preview.selected == 0 and restored.night_preview.disabled,
		"restart restores the first-night follow preview and its disabled control")
	_check(restored.get_node("WorldTint").color.is_equal_approx(Color.WHITE), "restart removes the previous night's world tint")
	current_scene = null
	restored.free()
	_finish()


func _check_refuge_comparison(lab: Node2D) -> void:
	var core := lab.get("refuge_core") as RefugeCore
	_check(core != null and core.get_parent() == lab.level and core.is_operational,
		"the map's active refuge is the same core exposed by the scene assembly")
	if core == null:
		return
	var instance_id := core.get_instance_id()
	var session: GameSession = lab.session
	var day: int = session.day
	var materials: int = session.materials
	_check(core.take_damage(17) and core.health == core.max_health - 17,
		"the assembled refuge accepts damage without destroying the whole compound")
	lab.set_view(4)
	_check(lab.current_view == 4, "the existing viewer can inspect the refuge in its own close view")
	lab.reference_check.button_pressed = true
	_check(lab.level.layout_kind == "historical" and not core.visible
		and core.is_inside_tree() and core.get_instance_id() == instance_id,
		"historical comparison hides and preserves the live refuge instead of replacing it")
	lab.reference_check.button_pressed = false
	_check(lab.get("refuge_core") == core and core.get_instance_id() == instance_id
		and core.get_parent() == lab.level and lab.level.get_node_or_null("RefugeCore") == core
		and core.visible and core.health == core.max_health - 17,
		"returning to the gameplay map keeps the same damaged refuge instance")
	_check(session.day == day and session.materials == materials
		and session.phase == GameSession.Phase.PREPARATION and session.failure_reason.is_empty(),
		"refuge inspection and damage do not advance time or grant materials")
	lab.set_view(0)


func _check_refuge_failure(lab: Node2D) -> void:
	lab.reference_check.button_pressed = false
	var core := lab.get("refuge_core") as RefugeCore
	_check(core != null and core.health > 0, "the live refuge survives earlier comparisons until it is destroyed")
	if core == null:
		return
	var session: GameSession = lab.session
	var panel: SessionDebugPanel = lab.session_panel
	var day: int = session.day
	var materials: int = session.materials
	var destruction_events: Array[int] = []
	var phase_events: Array[int] = []
	core.destroyed.connect(func(): destruction_events.append(core.get_instance_id()))
	session.phase_changed.connect(func(phase: int, _day: int): phase_events.append(phase))
	_check(core.take_damage(core.health) and core.is_destroyed and not core.is_operational
		and session.phase == GameSession.Phase.FINISHED and session.failure_reason == "core_destroyed",
		"destroying the refuge immediately reports fortress loss to the existing session")
	_check(panel.phase_label.text.contains("城堡失守") and panel.phase_label.text.contains("宗祠避难院")
		and panel.next_button.text.contains("失守") and panel.next_button.disabled and panel.clear_button.disabled,
		"the session panel distinguishes refuge loss from normal flow completion")
	lab.reference_check.button_pressed = true
	lab.reference_check.button_pressed = false
	_check(lab.get("refuge_core") == core and core.health == 0 and core.is_destroyed
		and session.phase == GameSession.Phase.FINISHED and session.failure_reason == "core_destroyed",
		"switching reference maps cannot revive the destroyed refuge or clear the loss")
	panel.clear_button.pressed.emit()
	panel.next_button.pressed.emit()
	_check(not core.take_damage(1) and not session.report_core_destroyed()
		and not session.advance_day() and not session.start_night() and not session.try_spend_materials(1)
		and session.day == day and session.materials == materials,
		"repeated damage and transition requests cannot continue or mutate a lost run")
	_check(destruction_events.size() == 1 and phase_events == [GameSession.Phase.FINISHED],
		"the core-to-session destruction chain emits its terminal notifications once")


func _check_east_art(lab: Node2D) -> void:
	var compact_art := lab.level.get_node_or_null("ConfirmedMapArt") as Node2D
	_check(is_instance_valid(compact_art) and compact_art.visible
		and compact_art.has_node("Terrain") and compact_art.has_node("RoadsAndBridges")
		and compact_art.has_node("Fortifications") and compact_art.has_node("Buildings")
		and compact_art.has_node("SuppliedFields") and compact_art.position == lab.level.map_bounds.position,
		"the compact battlefield starts with aligned terrain, road, fort and building art")
	var compact_ground := lab.level.get_node("Ground") as TileMapLayer
	_check(compact_ground.collision_enabled and compact_ground.self_modulate.a == 0.0
		and not compact_ground.get_used_cells().is_empty(),
		"confirmed art replaces graybox drawing while Ground supplies tiles and collisions")
	var east_art := lab.level.get_node_or_null("EastArt") as Node2D
	_check(is_instance_valid(east_art), "the map loads its east-gate art scene")
	if not is_instance_valid(east_art):
		return
	var art_check: CheckBox = lab.art_check
	_check(lab.current_view == 0 and art_check.disabled
		and not art_check.button_pressed and not east_art.visible,
		"historical-scale art is initially hidden on the compact gameplay layout")
	var art_instance_id := east_art.get_instance_id()
	var session: GameSession = lab.session
	var initial_day: int = session.day
	var initial_materials: int = session.materials
	var initial_phase: int = session.phase
	lab.grid_check.button_pressed = true
	lab.fields_check.button_pressed = true
	_check(lab.show_fields, "the firing-arc control enables inspection independently of combat")
	lab.reference_check.button_pressed = true
	var level: YongchangGraybox = lab.level
	_check(level.layout_kind == "historical" and not art_check.disabled
		and art_check.button_pressed and east_art.visible,
		"reference comparison enables the existing east-gate material sample")
	_check(not level.has_node("ConfirmedMapArt"),
		"the compact art does not render on the historical reference geometry")
	_check(lab.east_art.get_instance_id() == art_instance_id
		and east_art.get_parent() == level,
		"layout comparison preserves the original material scene instance")
	_check(session.day == initial_day and session.materials == initial_materials
		and session.phase == initial_phase,
		"switching geometry does not advance time or modify resources")
	_check(level.get_node("TerrainMask").visible and lab.fields_check.disabled,
		"reference comparison preserves the grid overlay and disables irrelevant firing arcs")
	var ground_tiles := east_art.get_node_or_null("GroundTiles") as TileMapLayer
	_check(is_instance_valid(ground_tiles) and not ground_tiles.get_used_cells().is_empty(),
		"the art scene contains painted ground tiles")
	_check(is_instance_valid(ground_tiles) and not ground_tiles.collision_enabled,
		"visual ground tiles do not create a second terrain collision layer")
	_check(east_art.find_children("*", "PhysicsBody2D", true, false).is_empty(),
		"the art scene adds no physics bodies")
	var initial_terrain := _sample_east_terrain(level)
	art_check.button_pressed = false
	_check(not east_art.visible, "the art control hides the actual east-gate art")
	_check(_sample_east_terrain(level) == initial_terrain,
		"hiding art preserves gate, bridge, bank and buildable-ground rules")
	art_check.button_pressed = true
	_check(east_art.visible, "the art control shows the actual east-gate art again")
	_check(_sample_east_terrain(level) == initial_terrain,
		"showing art again preserves the same terrain rules")
	lab.reference_check.button_pressed = false
	_check(lab.level.layout_kind == "compact" and art_check.disabled
		and not art_check.button_pressed and not east_art.visible,
		"returning to gameplay hides the unscaled historical material sample")
	_check(lab.level.has_node("ConfirmedMapArt"),
		"returning to gameplay restores the painted compact battlefield")
	_check(lab.east_art.get_instance_id() == art_instance_id
		and east_art.get_parent() == lab.level,
		"returning to gameplay retains the reusable material instance")
	_check(session.day == initial_day and session.materials == initial_materials
		and session.phase == initial_phase,
		"round-trip comparison preserves the same session values")
	_check(lab.level.get_node("TerrainMask").visible and not lab.fields_check.disabled,
		"compact comparison restores its grid overlay and firing-arc control")
	lab.grid_check.button_pressed = false
	lab.fields_check.button_pressed = false


func _check_interface_visibility(lab: Node2D) -> void:
	# An interior close view can keep its centre for both HUD and full-map modes.
	# Boundary clipping and minimum zoom are covered by the camera integration checks.
	lab.camera.zoom = Vector2.ONE
	lab._center_on(lab.level.to_global(lab.level.map_bounds.get_center()))
	var interface: CanvasLayer = lab.get_node("Interface")
	var original_rect: Rect2 = lab.map_rect()
	var original_zoom: Vector2 = lab.camera.zoom
	var centre: Vector2 = lab.get_canvas_transform().affine_inverse() * original_rect.get_center()
	var day: int = lab.session.day
	var materials: int = lab.session.materials
	lab.get_node("Interface/ReviewUI/Footer/HideInterface").pressed.emit()
	_check(lab.ui_hidden and not interface.visible and lab.map_rect() == lab.get_viewport_rect(),
		"the visible hide button removes the entire UI and gives the map the full viewport")
	_check(lab.camera.zoom == original_zoom and centre.is_equal_approx(
		lab.get_canvas_transform().affine_inverse() * lab.map_rect().get_center()),
		"hiding UI retains the same inspected world centre and zoom")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(40, 40)
	Input.parse_input_event(wheel)
	await process_frame
	_check(lab.camera.zoom.x > original_zoom.x,
		"the newly exposed former sidebar accepts actual map zoom input")
	var hidden_centre: Vector2 = lab.get_canvas_transform().affine_inverse() * lab.map_rect().get_center()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F1
	key.pressed = true
	Input.parse_input_event(key.duplicate())
	await process_frame
	key.pressed = false
	Input.parse_input_event(key.duplicate())
	_check(not lab.ui_hidden and interface.visible and lab.map_rect() == original_rect,
		"F1 restores the panels and the original map interaction rectangle")
	_check(hidden_centre.is_equal_approx(
		lab.get_canvas_transform().affine_inverse() * lab.map_rect().get_center()),
		"restoring panels retains the world centre after camera interaction")
	lab.combat_debug_panel.show()
	var spin: SpinBox = lab.combat_debug_panel.find_children("*", "SpinBox", true, false)[0]
	spin.get_line_edit().grab_focus()
	key.pressed = true
	Input.parse_input_event(key.duplicate())
	await process_frame
	key.pressed = false
	Input.parse_input_event(key.duplicate())
	_check(lab.ui_hidden and lab.get_viewport().gui_get_focus_owner() == null,
		"F1 works from a focused parameter field and releases its keyboard focus")
	key.pressed = true
	key.echo = true
	Input.parse_input_event(key.duplicate())
	await process_frame
	_check(lab.ui_hidden, "holding F1 does not flicker the interface on key repeat")
	key.echo = false
	Input.parse_input_event(key.duplicate())
	await process_frame
	key.pressed = false
	Input.parse_input_event(key.duplicate())
	_check(not lab.ui_hidden and lab.combat_debug_panel.visible
		and lab.session.day == day and lab.session.materials == materials
		and lab.session.phase == GameSession.Phase.PREPARATION,
		"showing UI restores child panel state without changing the session")
	lab.combat_debug_panel.hide()
	lab.camera.zoom = original_zoom
	lab._center_on(centre)


func _sample_east_terrain(level: YongchangGraybox) -> Array[bool]:
	var result: Array[bool] = []
	# Sample both gate openings, the outer bridge, adjacent water, wall and plain.
	for point: Vector2 in [Vector2(1796, 1504), Vector2(1892, 1624),
		Vector2(1892, 1700), Vector2(1940, 1700), Vector2(1796, 1450),
		Vector2(2208, 1504)]:
		result.append(level.is_walkable(point))
		result.append(level.is_buildable(level.world_to_cell(point)))
	return result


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
