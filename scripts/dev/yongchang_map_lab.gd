extends Node2D
## Shared map viewer and the first playable combat prototype.

const SESSION_PANEL_SCENE = preload("res://scenes/dev/session_debug_panel.tscn")
const REFERENCE_MAP_PATH := "res://scenes/levels/yongchang_graybox.tscn"
const COMPACT_MAP_PATH := "res://scenes/levels/yongchang_compact_graybox.tscn"
const DEFAULT_WAVE_PROFILE_PATH := "res://data/waves/default_wave_profile.json"
const FOLLOWER_SCENE = preload("res://scenes/actors/follower.tscn")
const MUSTER_POINT := Vector2(896, 944)
const SELECTION_DRAG_THRESHOLD: float = 6.0
const BUILD_ACTIONS: Array[String] = ["arrow", "signal", "cancel", "network", "tiger",
	"debug", "barricade", "demolish", "barracks"]

const INK := Color("e1e6dc")
const MUTED := Color("a7b2ab")
const PANEL := Color("27332f")
const ACCENT := Color("dbc796")

var developer_tools_enabled: bool = OS.has_feature("editor")
var ui_hidden: bool = false
var show_routes: bool = false
var show_inference: bool = false
var show_grid: bool = false
var show_fields: bool = false
var preview_night: int = 1
var follow_player: bool = false
var view_title: String = "全堡与周边地形"
var view_subtitle: String = "上北下南  /  城址比例 757 × 449 m"
var selected_cell := Vector2i(-999, -999)
var theme_font: SystemFont
var detail_label: Label
var status_label: Label
var view_label: Label
var route_check: CheckBox
var inference_check: CheckBox
var art_check: CheckBox
var grid_check: CheckBox
var reference_check: CheckBox
var fields_check: CheckBox
var title_label: Label
var metrics_label: Label
var disclaimer_label: Label
var inspection_timer: float = 0.0
var is_dragging: bool = false
var view_buttons: Array[Button] = []
var east_view_buttons: Array[Button] = []
var current_view: int = 0
var session_panel: SessionDebugPanel
var night_preview: OptionButton
var refuge_view_button: Button
var wave: WaveManager
var build_manager: BuildManager
var followers: Array[Follower] = []
var combat_world: Node2D
var build_kind: String = ""
var combat_label: Label
var combat_hint: Label
var build_buttons: Array[Button] = []
var _build_controls: Dictionary = {}
var network_button: Button
var gate_manager: GateManager
var scout_intel: ScoutIntel
var developer_route_preview: bool = false
var combat_debug_panel: CombatDebugPanel
var wave_editor_panel: WaveEditorPanel
var _wave_editor_owns_pause: bool = false
var _wave_editor_previous_pause: bool = false
var _wave_editor_restore_debug: bool = false
var evacuation_manager: EvacuationManager
var evacuation_label: Label
var evacuation_villages_label: Label
var evacuation_hint: Label
var evacuation_panel: Panel
var selected_followers: Array[int] = [0, 1]
var guard_order_pending: bool = false
var escort_order_pending: bool = false
var order_buttons: Array[Button] = []
var order_status: Label
var garrison_button: Button
var _last_drowned_count: int = 0
var _compact_player_position := Vector2.ZERO
var pause_panel: PauseMenu
var _returning_to_menu: bool = false
var end_panel: ColorRect
var end_card: PanelContainer
var end_title: Label
var end_stats: Label
var lumber_manager: LumberManager
var ally_recovery: AllyRecoveryManager
var ally_spacing: AllySpacingManager
var lumber_label: Label
var selection_drag_active: bool:
	get:
		return _selection_pressed and _selection_dragged
var selection_rect: Rect2:
	get:
		if not selection_drag_active:
			return Rect2()
		return Rect2(_selection_start, _selection_end - _selection_start).abs()
var _selection_pressed: bool = false
var _selection_dragged: bool = false
var _selection_start := Vector2.ZERO
var _selection_end := Vector2.ZERO
var _selection_additive: bool = false
var _selection_box: Panel
var _selection_feedback: Control
var battle_hud: BattleHud
var defense_command: DefenseCommand
var day_night_lighting: DayNightLighting
var dawn_recovery: DawnRecovery
var selected_structure: Node2D
var focus_order_pending: bool = false

@onready var level: YongchangGraybox = $Level
@onready var player: PlayerController = $Player
@onready var camera: Camera2D = $MapCamera
@onready var overlay: Control = $Interface/MapOverlay
@onready var session: GameSession = $GameSession
@onready var world_tint: CanvasModulate = $WorldTint
@onready var east_art: Node2D = $Level/EastArt
@onready var refuge_core: RefugeCore = $Level/RefugeCore


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("b5b9b1"))
	theme_font = SystemFont.new()
	theme_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	_prepare_runtime_spawn(level)
	player.global_position = level.get_marker("PlayerSpawn").global_position
	player.set("movement_bounds", level.map_bounds.grow(-8))
	# The debug mask must remain visible above the optional visual sample.
	level.get_node("TerrainMask").z_index = 5
	_build_interface()
	refuge_core.health_changed.connect(_on_refuge_health_changed)
	refuge_core.destroyed.connect(session.report_core_destroyed)
	_sync_layout_controls()
	if developer_tools_enabled:
		session_panel.bind_session(session)
		session_panel.restart_requested.connect(_on_restart_requested)
	session.phase_changed.connect(_on_session_phase_changed)
	_on_session_phase_changed(session.phase, session.day)
	get_viewport().size_changed.connect(_on_resize)
	set_view(0)
	_setup_combat()
	_build_run_panels()
	_setup_pause_menu()
	evacuation_manager.counters_changed.connect(_on_outcome_counts_changed)
	_setup_ally_spacing()
	_setup_rule_closeout()
	_setup_selection_box()
	if developer_tools_enabled:
		_setup_wave_editor()
	_setup_defense_commands()
	_setup_day_night_lighting()
	battle_hud = BattleHud.new()
	battle_hud.name = "BattleHud"
	$Interface/ReviewUI.add_child(battle_hud)
	battle_hud.bind(self)
	set_view(0)
	get_window().focus_exited.connect(_cancel_map_pointer)


## The playable marker moves at runtime; authored map data is left intact.
func _prepare_runtime_spawn(map: YongchangGraybox) -> void:
	if map.layout_kind != "compact":
		return
	var marker := map.get_marker("PlayerSpawn")
	marker.global_position = map.to_global(MUSTER_POINT)
	marker.set_meta("label", "瓮城前集结点")
	marker.set_meta("detail", "玩家初生与将士休整归队位置；入口受阻时在附近合法干地等待归队。")


func _setup_day_night_lighting() -> void:
	day_night_lighting = DayNightLighting.new()
	day_night_lighting.name = "DayNightLighting"
	day_night_lighting.z_index = 16
	add_child(day_night_lighting)
	day_night_lighting.bind(session, world_tint, level, build_manager, refuge_core,
		camera, map_rect)


func _setup_defense_commands() -> void:
	defense_command = DefenseCommand.new()
	defense_command.name = "DefenseCommand"
	add_child(defense_command)
	defense_command.bind(session, level, refuge_core, build_manager, wave)
	defense_command.state_changed.connect(_on_defense_command_changed)


func _on_defense_command_changed() -> void:
	if is_instance_valid(battle_hud):
		battle_hud.refresh()
	if is_instance_valid(_selection_feedback):
		_selection_feedback.queue_redraw()


func select_refuge() -> void:
	if not _orders_enabled():
		return
	_select_build("")
	selected_structure = refuge_core
	selected_followers.clear()
	_refresh_follower_orders()
	_on_defense_command_changed()


func upgrade_selected_structure() -> bool:
	var accepted := false
	if selected_structure is PlatformBattery:
		accepted = defense_command.try_upgrade_platform(selected_structure)
	elif selected_structure == refuge_core:
		accepted = defense_command.try_upgrade_refuge()
	combat_hint.text = "升级完成。" if accepted else "无法升级：需白天、足够工料且尚未达到最高级。"
	_on_defense_command_changed()
	return accepted


func prepare_focus_order() -> void:
	if not defense_command.can_prepare_focus():
		return
	_select_build("")
	selected_structure = refuge_core
	focus_order_pending = true
	combat_hint.text = "点选集火区域：各单位优先攻击射程内的标记敌军。右键 / Esc 取消。"
	_on_defense_command_changed()


func _setup_rule_closeout() -> void:
	lumber_manager = LumberManager.new()
	lumber_manager.name = "LumberManager"
	lumber_manager.materials_per_worker = session.rules.lumber_materials_per_worker
	lumber_manager.away_duration = session.rules.lumber_away_seconds
	add_child(lumber_manager)
	lumber_manager.bind(session, level, evacuation_manager, combat_world, gate_manager, build_manager)
	ally_recovery = AllyRecoveryManager.new()
	ally_recovery.name = "AllyRecoveryManager"
	ally_recovery.recovery_delay = session.rules.ally_recovery_seconds
	add_child(ally_recovery)
	ally_recovery.bind(session, level, gate_manager, build_manager,
		player as PlayerController, followers, level.to_global(MUSTER_POINT))
	ally_recovery.actor_recovered.connect(_on_actor_recovered)
	dawn_recovery = DawnRecovery.new()
	dawn_recovery.name = "DawnRecovery"
	add_child(dawn_recovery)
	dawn_recovery.bind(session, build_manager, gate_manager, refuge_core, player, followers)
	_refresh_combat_status()


func _on_actor_recovered(actor: PlayerController) -> void:
	combat_hint.text = "玩家已在瓮城前归队。" if actor == player else "将士休整结束，已在瓮城前归队。"
	_refresh_combat_status()


func _setup_ally_spacing() -> void:
	ally_spacing = AllySpacingManager.new()
	ally_spacing.name = "AllySpacingManager"
	add_child(ally_spacing)
	ally_spacing.bind(session, level, gate_manager, build_manager, player, followers)
	evacuation_manager.bind_spacing_manager(ally_spacing)


func _on_session_phase_changed(phase: int, day: int) -> void:
	_cancel_unit_selection()
	focus_order_pending = false
	if phase == GameSession.Phase.FINISHED and is_instance_valid(end_panel):
		_show_end_screen()
	if developer_tools_enabled:
		night_preview.set_item_text(0, "跟随回合 · 第 %d 夜" % day)
		_on_preview_night_selected(night_preview.selected)
	else:
		_on_preview_night_selected(0)


func _on_preview_night_selected(index: int) -> void:
	# Fixed previews are inspection only; they never advance the actual session.
	preview_night = session.day if index == 0 else index
	overlay.queue_redraw()


func set_developer_route_preview(enabled: bool) -> void:
	if not developer_tools_enabled:
		return
	developer_route_preview = enabled
	if is_instance_valid(combat_debug_panel):
		combat_debug_panel.route_preview_check.set_pressed_no_signal(enabled)
	route_check.text = "开发路线预演  [R]" if enabled else "敌情 / 疏散路线  [R]"
	if not enabled:
		night_preview.select(0)
		_on_preview_night_selected(0)
	night_preview.disabled = not show_routes or not enabled
	overlay.queue_redraw()


## Ordinary daytime route visibility is earned by connected exterior signal towers.
func can_display_route(path: Path2D) -> bool:
	var kind: String = path.get_meta("kind", "")
	if kind == "enemy":
		if not bool(path.get_meta("spawn_enabled", true)):
			return false
		var night := preview_night if developer_route_preview else session.day
		var route_active: bool = night in path.get_meta("nights", [])
		if is_instance_valid(wave):
			route_active = str(path.name) in wave.get_night_route_ids(night)
		if not route_active:
			return false
		if developer_route_preview:
			return true
		if session.phase == GameSession.Phase.PREPARATION:
			return is_instance_valid(scout_intel) and scout_intel.can_preview_route(str(path.name))
		return true
	if developer_route_preview:
		return preview_night in path.get_meta("nights", [])
	return kind in ["villager", "refuge"] and session.day in path.get_meta("nights", [])


func _on_restart_requested() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _setup_pause_menu() -> void:
	pause_panel = PauseMenu.new()
	pause_panel.name = "PauseMenu"
	add_child(pause_panel)
	pause_panel.resume_requested.connect(set_pause_menu_visible.bind(false))
	pause_panel.menu_requested.connect(return_to_main_menu)


func set_pause_menu_visible(show_menu: bool) -> void:
	if not is_instance_valid(pause_panel):
		return
	if show_menu and session.phase == GameSession.Phase.FINISHED:
		return
	_cancel_unit_selection()
	is_dragging = false
	pause_panel.visible = show_menu
	get_tree().paused = show_menu
	if show_menu:
		pause_panel.focus_resume()
	else:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null:
			focus.release_focus()


func return_to_main_menu() -> void:
	if _returning_to_menu:
		return
	_returning_to_menu = true
	if is_instance_valid(wave_editor_panel):
		wave_editor_panel.close_editor()
	set_pause_menu_visible(false)
	var error := get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	if error != OK:
		_returning_to_menu = false
		combat_hint.text = "主界面暂时无法加载，请继续游戏后重试。"


func _exit_tree() -> void:
	if _wave_editor_owns_pause:
		get_tree().paused = _wave_editor_previous_pause
	if is_instance_valid(pause_panel) and pause_panel.visible:
		get_tree().paused = false


func _setup_wave_editor() -> void:
	wave_editor_panel = WaveEditorPanel.new()
	wave_editor_panel.name = "WaveEditorPanel"
	$Interface/ReviewUI.add_child(wave_editor_panel)
	wave_editor_panel.bind(session, wave)
	wave_editor_panel.visibility_changed.connect(_on_wave_editor_visibility_changed)
	combat_debug_panel.wave_editor_requested.connect(open_wave_editor)


func open_wave_editor() -> void:
	if not is_instance_valid(wave_editor_panel) or session.phase == GameSession.Phase.FINISHED:
		return
	if wave_editor_panel.is_visible_in_tree():
		return
	if ui_hidden:
		set_ui_hidden(false)
	_cancel_map_pointer()
	_wave_editor_restore_debug = combat_debug_panel.visible
	combat_debug_panel.hide()
	wave_editor_panel.open_editor()


func _on_wave_editor_visibility_changed() -> void:
	if not is_instance_valid(wave_editor_panel):
		return
	if wave_editor_panel.is_visible_in_tree():
		_cancel_map_pointer()
		if not _wave_editor_owns_pause:
			_wave_editor_previous_pause = get_tree().paused
			_wave_editor_owns_pause = true
			get_tree().paused = true
	elif _wave_editor_owns_pause:
		_wave_editor_owns_pause = false
		get_tree().paused = _wave_editor_previous_pause
		if _wave_editor_restore_debug and not ui_hidden \
				and session.phase != GameSession.Phase.FINISHED:
			combat_debug_panel.show()
		_wave_editor_restore_debug = false


func _on_wave_schedule_changed() -> void:
	_refresh_combat_status()
	overlay.queue_redraw()


func _on_reference_toggled(enabled: bool) -> void:
	_cancel_unit_selection()
	selected_structure = null
	focus_order_pending = false
	if is_instance_valid(wave):
		if enabled:
			_compact_player_position = player.global_position
		_set_combat_enabled(false)
	var path := REFERENCE_MAP_PATH if enabled else COMPACT_MAP_PATH
	var packed := load(path) as PackedScene
	var replacement := packed.instantiate() as YongchangGraybox
	# Keep authored placement when switching inspection geometry, so cached global
	# actor, building and work-route positions still refer to the same battlefield.
	replacement.transform = level.transform
	var index := level.get_index()
	# Reviewing another layout must not heal or replace this run's core state.
	if refuge_core.get_parent() == level:
		refuge_core.reparent(self)
	level.remove_child(east_art)
	remove_child(level)
	level.queue_free()
	replacement.name = "Level"
	add_child(replacement)
	move_child(replacement, index)
	level = replacement
	_prepare_runtime_spawn(level)
	level.add_child(east_art)
	if level.layout_kind == "compact":
		var fresh_core := level.get_refuge_core()
		level.remove_child(fresh_core)
		fresh_core.queue_free()
		refuge_core.reparent(level)
	refuge_core.visible = level.layout_kind == "compact"
	level.get_node("TerrainMask").z_index = 5
	level.set_mask_visible(show_grid)
	player.set("movement_bounds", level.map_bounds.grow(-8))
	player.global_position = level.get_marker("PlayerSpawn").global_position if enabled \
		else _compact_player_position
	player.velocity = Vector2.ZERO
	selected_cell = Vector2i(-999, -999)
	_sync_layout_controls()
	set_view(current_view)
	if is_instance_valid(build_manager):
		build_manager.level = level
		wave.set_level(level)
		scout_intel.set_level(level)
		if is_instance_valid(defense_command):
			defense_command.set_level(level)
		if is_instance_valid(day_night_lighting):
			day_night_lighting.set_level(level)
		if is_instance_valid(evacuation_manager):
			evacuation_manager.set_level(level)
		if is_instance_valid(lumber_manager):
			lumber_manager.set_level(level)
		if is_instance_valid(ally_recovery):
			ally_recovery.set_level(level)
		if is_instance_valid(ally_spacing):
			ally_spacing.set_level(level)
		if not enabled:
			for follower in followers:
				follower.bind_navigation(level, gate_manager, build_manager)
			_set_combat_enabled(true)
		_refresh_combat_status()


func _sync_layout_controls() -> void:
	var compact := level.layout_kind == "compact"
	art_check.disabled = compact
	art_check.button_pressed = not compact
	east_art.visible = not compact
	title_label.text = "永昌堡\n烽火战场" if compact else "永昌堡\n原比例参考"
	metrics_label.text = "24 × 40 格堡城 · 8 × 10 格瓮城\n四村各 3 人 · 接应目标 8 人\n120 × 84 格外图 · 12 敌台" if compact else "757 × 449 m · 12 敌台\n4 城门 / 4 水门 / 2 出耕小门"
	disclaimer_label.text = "四村与地形为玩法推演\n四村各 3 人 · 夜间近村口接应" if compact else "原比例参考 · 可对照东门材质\n门河位置示意，海岸线未定"
	refuge_view_button.disabled = not compact
	_update_refuge_readout()
	var view_names := ["1   全堡与四村", "2   东门与两个近村", "3   北村与稻田", "4   南村与河埠"] if compact else ["1   全堡与周边地形", "2   东门与瓮城", "3   北门与水门", "4   西侧与出耕通道"]
	for index in view_buttons.size():
		view_buttons[index].text = view_names[index]
	for button in east_view_buttons:
		button.disabled = not compact
	fields_check.disabled = not compact
	fields_check.tooltip_text = "查看固定驻军当前有效射界。"
	if developer_tools_enabled:
		fields_check.tooltip_text += "开发路线预演中同时开启 R 和 F 可查看侧射测试路线。"
	art_check.tooltip_text = "原比例参考模式可用 T 对照东门材质。紧凑战场默认显示手绘美术。"


func _on_refuge_health_changed(_current: int, _maximum: int) -> void:
	refuge_core.modulate = Color("a77b6c") if refuge_core.is_destroyed else Color.WHITE
	_update_refuge_readout()
	overlay.queue_redraw()


func _update_refuge_readout() -> void:
	if level.layout_kind == "compact":
		metrics_label.text = "24 × 40 格堡城 · 8 × 10 格瓮城\n四村各 3 人 · 接应目标 8 人\n宗祠核心 %d / %d · 12 敌台" % [refuge_core.health, refuge_core.max_health]


func map_rect() -> Rect2:
	if ui_hidden:
		return get_viewport_rect()
	var size := get_viewport_rect().size
	var height := battle_hud.hud_height() if is_instance_valid(battle_hud) \
		else (240.0 if size.x < 1100.0 else 220.0)
	return Rect2(Vector2.ZERO, Vector2(size.x, maxf(1.0, size.y - height)))


func set_view(index: int) -> void:
	_cancel_unit_selection()
	is_dragging = false
	index = clampi(index, 0, 7 if level.layout_kind == "compact" else 3)
	current_view = index
	follow_player = false
	var areas := [Rect2(-1540, -660, 5344, 4360), Rect2(1300, 1230, 1240, 820),
		Rect2(320, -340, 1240, 800), Rect2(-1380, 460, 1800, 2360)]
	var titles := ["全堡与周边地形", "东门 · TileMap 材质样段", "北门 · 双河水门", "西侧 · 山麓与出耕通道"]
	var subtitles := ["上北下南  /  城址比例 757 × 449 m", "草地 · 田垄 · 河岸 · 石桥 · 石砌墙  /  T 对照灰盒",
		"两条内河贯穿南北  /  水闸阻挡陆上通行", "西高东低的区域假设  /  两处小门位置暂定"]
	if level.layout_kind == "compact":
		areas = level.get_meta("view_regions")
		titles = ["战场总览", "东门 · 瓮城与两个近村", "北村 · 稻田与入堡田路", "南村 · 河埠与桥头接应", "宗祠避难院 · 最后防线",
			"东侧前沿 · 水网与田路", "南侧河口 · 木埠与沿岸路", "北缘 · 盐田与疏林"]
		subtitles = ["四村各 3 人 / 东侧合计 6 人 / 村位与地形为玩法推演", "盐户近村 + 农渔近村 / 外桥与疏散共用道路",
			"稻田 · 灌渠 · 草垛 / R 查看经北门入堡路线", "河埠 · 渔船 · 晾网 / R 查看过桥与南门入堡路线",
			"正堂 + 收容院 + 义军旗台 / 共用核心耐久 / 形制为玩法推演",
			"东扩 32 格 / 主路与侧路 / 桥前阻击、桥后退守",
			"南村水道向东接河口 / 小木码头 / 海岸与位置为玩法推演",
			"盐田干堤与断续疏林 / 北向绕行通道 / 无额外高地加成"]
	view_title = titles[index]
	view_subtitle = subtitles[index]
	var area: Rect2 = areas[index]
	var frame := map_rect()
	var amount := minf(frame.size.x / area.size.x, frame.size.y / area.size.y)
	camera.zoom = Vector2.ONE * amount
	_center_on(area.get_center())
	for i in view_buttons.size():
		view_buttons[i].button_pressed = i == index
	for i in east_view_buttons.size():
		east_view_buttons[i].set_pressed_no_signal(index == i + 5)
	refuge_view_button.button_pressed = index == 4
	view_label.text = view_title
	_update_inspection()
	overlay.queue_redraw()


func _center_on(point: Vector2) -> void:
	camera.zoom = Vector2.ONE * maxf(camera.zoom.x,
		MapCameraBounds.minimum_zoom(_camera_world_bounds(), map_rect()))
	var screen_offset := map_rect().get_center() - get_viewport_rect().size * 0.5
	camera.global_position = point - screen_offset / camera.zoom.x
	_apply_camera_bounds()


func _camera_world_bounds() -> Rect2:
	var local_bounds := level.map_bounds
	var first := level.to_global(local_bounds.position)
	var last := level.to_global(local_bounds.end)
	return Rect2(first, last - first).abs()


## Constrain the visible map rectangle; bottom HUD space is deliberately excluded.
func _apply_camera_bounds() -> void:
	if not is_instance_valid(level) or not is_instance_valid(camera):
		return
	var result := MapCameraBounds.constrain(camera.global_position, camera.zoom.x,
		get_viewport_rect().size, map_rect(), _camera_world_bounds())
	camera.zoom = Vector2.ONE * float(result["zoom"])
	camera.global_position = result["position"]
	camera.force_update_scroll()


func _process(delta: float) -> void:
	if follow_player:
		_center_on(player.global_position)
	var focus := get_viewport().gui_get_focus_owner()
	var editing_text := focus is LineEdit or focus is TextEdit
	var direction := Vector2.ZERO if editing_text else Vector2(
		Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	if direction != Vector2.ZERO:
		_cancel_unit_selection()
		follow_player = false
		camera.position += direction * 460 * delta / camera.zoom.x
		_apply_camera_bounds()
	# Also enforce after editor/runtime property changes or a pending resize.
	_apply_camera_bounds()
	inspection_timer += delta
	if inspection_timer > 0.12:
		inspection_timer = 0.0
		_update_inspection()
		if is_instance_valid(wave):
			_refresh_combat_status()
	if is_instance_valid(build_manager):
		build_manager.show_network = Input.is_action_pressed("signal_view") \
			or network_button.button_pressed
		build_manager.queue_redraw()
	overlay.queue_redraw()
	if is_instance_valid(_selection_feedback):
		_selection_feedback.queue_redraw()


## F1 works even while a SpinBox owns keyboard focus, and also restores hidden UI.
func _input(event: InputEvent) -> void:
	# A started world gesture must receive its release even over a GUI panel.
	if _selection_pressed:
		if event is InputEventMouseMotion:
			_update_unit_selection(event.position)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if not event.pressed:
					_finish_unit_selection(event.position)
				get_viewport().set_input_as_handled()
				return
			if event.pressed:
				_cancel_unit_selection()
				if event.button_index == MOUSE_BUTTON_RIGHT:
					get_viewport().set_input_as_handled()
					return
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			_cancel_unit_selection()
			selected_followers.clear()
			_refresh_follower_orders()
			get_viewport().set_input_as_handled()
			return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_F4:
			if developer_tools_enabled:
				open_wave_editor()
				get_viewport().set_input_as_handled()
		KEY_F1:
			set_ui_hidden(not ui_hidden)
			get_viewport().set_input_as_handled()


## Preserve the inspected world centre and zoom; hiding panels never pauses a run.
func set_ui_hidden(hidden: bool) -> void:
	_cancel_unit_selection()
	is_dragging = false
	if ui_hidden == hidden:
		return
	var centre := get_canvas_transform().affine_inverse() * map_rect().get_center()
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	ui_hidden = hidden
	$Interface.visible = not hidden
	if is_instance_valid(battle_hud):
		battle_hud.layout_hud()
	_center_on(centre)
	overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(end_panel) and end_panel.is_visible_in_tree():
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F2:
				if is_instance_valid(combat_debug_panel):
					_cancel_unit_selection()
					combat_debug_panel.toggle_visibility()
			KEY_1:
				set_view(0)
			KEY_2:
				set_view(1)
			KEY_3:
				set_view(2)
			KEY_4:
				set_view(3)
			KEY_5:
				if level.layout_kind == "compact":
					set_view(5)
			KEY_6:
				if level.layout_kind == "compact":
					set_view(6)
			KEY_7:
				if level.layout_kind == "compact":
					set_view(7)
			KEY_C:
				if level.layout_kind == "compact":
					set_view(4)
			KEY_Z:
				select_refuge()
			KEY_R:
				route_check.button_pressed = not route_check.button_pressed
			KEY_I:
				if developer_tools_enabled:
					inference_check.button_pressed = not inference_check.button_pressed
			KEY_G:
				if developer_tools_enabled:
					grid_check.button_pressed = not grid_check.button_pressed
			KEY_H:
				if developer_tools_enabled:
					reference_check.button_pressed = not reference_check.button_pressed
			KEY_F:
				if not fields_check.disabled:
					fields_check.button_pressed = not fields_check.button_pressed
			KEY_T:
				if developer_tools_enabled and not art_check.disabled:
					art_check.button_pressed = not art_check.button_pressed
			KEY_SPACE:
				_cancel_unit_selection()
				follow_player = not follow_player
				if follow_player:
					camera.zoom = Vector2.ONE * 1.0
					_center_on(player.global_position)
			KEY_HOME:
				if developer_tools_enabled:
					if not player.is_dead:
						player.global_position = level.get_marker("PlayerSpawn").global_position
						for follower in followers:
							if not follower.is_dead:
								follower.reset_following()
					set_view(1)
			KEY_Q:
				_select_followers(-1)
			KEY_V:
				_command_followers_follow()
			KEY_B:
				_prepare_guard_order()
			KEY_N:
				_prepare_escort_order()
			KEY_ESCAPE:
				if not build_kind.is_empty() or guard_order_pending or escort_order_pending or focus_order_pending:
					_select_build("")
				elif is_instance_valid(selected_structure):
					selected_structure = null
					_on_defense_command_changed()
				elif not selected_followers.is_empty():
					selected_followers.clear()
					_refresh_follower_orders()
				else:
					set_pause_menu_visible(true)
				get_viewport().set_input_as_handled()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			is_dragging = event.pressed
		if not _is_map_input_point(event.position):
			return
		var world_position: Vector2 = get_canvas_transform().affine_inverse() * event.position
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor := get_global_mouse_position()
			var multiplier := 1.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.16
			camera.zoom = Vector2.ONE * clampf(camera.zoom.x * multiplier, 0.09, 1.8)
			camera.force_update_scroll()
			camera.position += anchor - get_global_mouse_position()
			_apply_camera_bounds()
			follow_player = false
		elif event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if focus_order_pending:
				if defense_command.try_issue_focus(world_position):
					focus_order_pending = false
					combat_hint.text = "集火指令已下达。"
					_on_defense_command_changed()
				return
			selected_cell = level.world_to_cell(world_position)
			if level.layout_kind == "compact" and is_instance_valid(build_manager):
				if build_kind == "demolish":
					var refund := build_manager.get_remove_refund(selected_cell)
					combat_hint.text = "建筑已拆除 · 返还%d工料。" % refund if build_manager.try_remove(selected_cell) \
						else "无法拆除：仅白天可拆玩家部署建筑，请点击建筑占位格。"
				elif not build_kind.is_empty():
					var placed := build_manager.try_place(selected_cell, build_kind)
					if placed:
						var building: DefenseBuilding = build_manager.get_buildings()[-1]
						if build_kind == "barracks":
							combat_hint.text = "3×3兵营已建造，白天依次出1长牌＋2长枪；点击“营兵”选择，右键驻守。"
						elif build_kind == "barricade":
							combat_hint.text = "拒马已布置 · 敌军将停步拆障，也会挡住我军和乡民。白天可拆除。"
						else:
							combat_hint.text = "建造完成 · 传警已接通。" if building.is_connected \
								else "已建造但未接通：先从旗台逐段延伸信号塔，金线表示有效连接。"
					else:
						combat_hint.text = "无法建造：需白天、合法地块、未占用且工料足够。"
				else:
					if guard_order_pending:
						_command_followers_guard(world_position)
					elif escort_order_pending:
						_command_followers_escort(world_position)
					else:
						_begin_unit_selection(event.position, event.shift_pressed)
		elif event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			if not build_kind.is_empty() or guard_order_pending or escort_order_pending or focus_order_pending:
				guard_order_pending = false
				_select_build("")
			elif player.get_global_transform_with_canvas().origin.distance_to(event.position) <= 18:
				_command_followers_follow()
			else:
				_command_followers_guard(world_position)
	if event is InputEventMouseMotion and is_dragging:
		camera.position -= event.relative / camera.zoom.x
		_apply_camera_bounds()
		follow_player = false


func _on_resize() -> void:
	_cancel_unit_selection()
	if is_instance_valid(battle_hud):
		battle_hud.layout_hud()
	_apply_camera_bounds()
	_layout_run_panels()


## Screen-space feedback remains visible during F1's full-map play. Layer zero
## sits above the world and below ordinary panels; it never consumes input.
func _setup_selection_box() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "UnitSelectionCanvas"
	canvas.layer = 0
	add_child(canvas)
	_selection_feedback = Control.new()
	_selection_feedback.name = "SelectedUnits"
	_selection_feedback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_selection_feedback)
	_selection_feedback.draw.connect(_draw_selected_units)
	_selection_box = Panel.new()
	_selection_box.name = "SelectionBox"
	_selection_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.35,0.72,0.60,0.12)
	style.border_color = Color(0.64,0.90,0.74,0.95)
	style.set_border_width_all(2)
	_selection_box.add_theme_stylebox_override("panel",style)
	canvas.add_child(_selection_box)
	_selection_box.hide()


func _draw_selected_units() -> void:
	if not _orders_enabled():
		return
	if is_instance_valid(selected_structure):
		var point := selected_structure.global_position
		if selected_structure == refuge_core:
			point = level.cell_to_world(refuge_core.grid_cell)
		var screen := get_canvas_transform() * point
		_selection_feedback.draw_arc(screen, 24.0, 0, TAU, 48, ACCENT, 2.0)
	if is_instance_valid(defense_command) and (focus_order_pending or defense_command.focus_active):
		var point := get_global_mouse_position() if focus_order_pending else defense_command.focus_center
		var screen := get_canvas_transform() * point
		var radius := DefenseRules.FOCUS_RADIUS * camera.zoom.x
		var color := Color("ecd298") if focus_order_pending else Color("ed936a")
		_selection_feedback.draw_circle(screen, radius, Color(color, 0.10))
		_selection_feedback.draw_arc(screen, radius, 0, TAU, 64, color, 2.0)
	for index in selected_followers:
		if not _is_selectable_follower(index):
			continue
		var transform := followers[index].get_global_transform_with_canvas()
		if not _is_map_input_point(transform.origin):
			continue
		var radius := maxf(5.0, 9.0 * transform.get_scale().abs().x)
		_selection_feedback.draw_arc(transform.origin, radius, 0, TAU, 32, Color("f1d486"), 1.8)
		if selected_followers.size() == 1:
			var caption := followers[index].get_order_status()
			var label_point := transform.origin + Vector2(radius + 5.0, -12.0)
			_selection_feedback.draw_string_outline(theme_font, label_point, caption,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color("27332f"))
			_selection_feedback.draw_string(theme_font, label_point, caption,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f1d486"))


func _is_map_input_point(point: Vector2) -> bool:
	if not map_rect().has_point(point):
		return false
	if ui_hidden:
		return true
	if (is_instance_valid(pause_panel) and pause_panel.visible) \
			or (is_instance_valid(end_panel) and end_panel.is_visible_in_tree()):
		return false
	var panels: Array[Control] = [evacuation_panel, combat_debug_panel]
	if is_instance_valid(wave_editor_panel):
		panels.append(wave_editor_panel)
	if is_instance_valid(battle_hud):
		panels.append_array(battle_hud.get_input_blockers())
	if is_instance_valid(detail_label):
		panels.append(detail_label.get_parent() as Control)
	for panel in panels:
		if is_instance_valid(panel) and panel.is_visible_in_tree() \
				and panel.get_global_rect().has_point(point):
			return false
	return true


func _begin_unit_selection(point: Vector2, additive: bool) -> void:
	if not _orders_enabled() or not build_kind.is_empty() or guard_order_pending or escort_order_pending \
			or not _is_map_input_point(point):
		return
	_selection_pressed = true
	_selection_dragged = false
	_selection_start = point
	_selection_end = point
	_selection_additive = additive


func _update_unit_selection(point: Vector2) -> void:
	if not _selection_pressed:
		return
	if not _orders_enabled():
		_cancel_unit_selection()
		return
	var area := map_rect()
	_selection_end = point.clamp(area.position, area.end)
	if _selection_start.distance_to(point) >= SELECTION_DRAG_THRESHOLD:
		_selection_dragged = true
		follow_player = false
	if is_instance_valid(_selection_box):
		_selection_box.visible = selection_drag_active
		_selection_box.position = selection_rect.position
		_selection_box.size = selection_rect.size


func _finish_unit_selection(point: Vector2) -> void:
	if not _selection_pressed:
		return
	_update_unit_selection(point)
	if not _selection_pressed:
		return
	var dragged := _selection_dragged
	var rectangle := selection_rect
	var additive := _selection_additive
	_cancel_unit_selection()
	if dragged:
		selected_structure = null
		if not additive:
			selected_followers.clear()
		for index in range(followers.size()):
			if not _is_selectable_follower(index):
				continue
			var screen := followers[index].get_global_transform_with_canvas().origin
			if rectangle.grow(0.5).has_point(screen) and _is_map_input_point(screen) \
					and index not in selected_followers:
				selected_followers.append(index)
		selected_followers.sort()
		_refresh_follower_orders()
	elif _is_map_input_point(point):
		if _select_structure_at(point):
			_refresh_follower_orders()
			_on_defense_command_changed()
		elif not _select_follower_at(point, additive):
			selected_structure = null
			player.attack_at(get_canvas_transform().affine_inverse() * point)


func _cancel_unit_selection() -> void:
	_selection_pressed = false
	_selection_dragged = false
	if is_instance_valid(_selection_box):
		_selection_box.hide()


func _select_structure_at(screen_point: Vector2) -> bool:
	var world_point := get_canvas_transform().affine_inverse() * screen_point
	var target: Node2D
	for battery in build_manager.get_platform_batteries():
		if battery.global_position.distance_to(world_point) <= 30.0:
			target = battery
			break
	if target == null:
		var core_position := level.cell_to_world(refuge_core.grid_cell)
		if core_position.distance_to(world_point) <= 42.0:
			target = refuge_core
	if target == null:
		return false
	selected_structure = null if selected_structure == target else target
	selected_followers.clear()
	return true


func _cancel_map_pointer() -> void:
	_cancel_unit_selection()
	is_dragging = false


func _is_selectable_follower(index: int) -> bool:
	return index >= 0 and index < followers.size() and is_instance_valid(followers[index]) \
		and not followers[index].is_queued_for_deletion() and not followers[index].is_dead \
		and followers[index].is_visible_in_tree() and followers[index].modulate.a > 0.01


func _update_inspection() -> void:
	var mouse := get_viewport().get_mouse_position()
	var cell := level.world_to_cell(get_global_mouse_position())
	var scale_note := "32 单位 / 格 · 玩法比例" if level.layout_kind == "compact" else "32 单位 / 格 · 8 m"
	status_label.text = "%s    缩放 %d%%    巡查 %s" % [scale_note, roundi(camera.zoom.x * 100),
		"跟随中" if follow_player else "自由视角"]
	if not map_rect().has_point(mouse):
		return
	var nearest: Marker2D = null
	var distance: float = 28.0
	var inspection_markers := level.get_node("Markers").get_children()
	inspection_markers.append_array(level.get_platforms())
	for child in inspection_markers:
		var marker := child as Marker2D
		var screen: Vector2 = marker.get_global_transform_with_canvas().origin
		var candidate := screen.distance_to(mouse)
		if candidate < distance:
			distance = candidate
			nearest = marker
	if nearest != null:
		detail_label.text = "%s\n%s" % [nearest.get_meta("label"), nearest.get_meta("detail")]
	else:
		var names := {"plain": "平地", "field": "田地", "water": "水面", "road": "道路", "wall": "城防",
			"slope": "山麓", "ridge": "山脊", "wetland": "湿地", "bridge": "桥面", "reserved": "历史参考预留", "outside": "图外"}
		var terrain := level.terrain_at(cell)
		var description := "静态地形允许建造；还需系统检查占位、阶段与工料。"
		if not level.is_buildable(cell):
			description = "此格不可建造：道路、水面、城防或图外。"
			if level.layout_kind == "compact" and terrain in ["plain", "field"]:
				description = "此处已有固定设施或树木占地，不可建造。"
			elif terrain == "reserved":
				description = "原比例参考图的预留位置。"
		detail_label.text = "地块 (%d, %d) · %s\n%s" % [cell.x, cell.y, names.get(terrain, terrain), description]
	if is_instance_valid(build_manager) and level.layout_kind == "compact":
		if not build_kind.is_empty():
			detail_label.text = placement_description(cell, build_kind)
			return
		var occupied := build_manager.get_building_at(cell)
		if occupied != null and occupied.tower_kind == "barracks":
			detail_label.text = "兵营 · 占地3×3 · 耐久%d/%d\n%s\n首次出1长牌＋2长枪；白天出兵，出口被堵会等待。" % [
				occupied.health, occupied.max_health, occupied.call("get_production_status")]
			return
		for follower in followers:
			if follower.get_global_transform_with_canvas().origin.distance_to(mouse) <= 18:
				var unit_name: String = follower.display_name if follower is GroundSoldier else "弓随从"
				detail_label.text = "%s · %s\n生命%d/%d · 点选后V跟随 / B驻防 / N护送" % [
					unit_name, follower.get_order_status(), follower.health, follower.max_health]
				return
		for barricade in build_manager.get_barricades():
			var point := barricade.get_global_transform_with_canvas().origin
			if point.distance_to(mouse) <= 22:
				detail_label.text = "拒马木障 · 占地1×1 · 耐久 %d/%d\n阻挡双方通行；敌军会拆障，白天可选择拆除。" % [
					barricade.health, barricade.max_health]
				return
		for building in build_manager.get_defenses():
			var point := building.get_global_transform_with_canvas().origin
			if point.distance_to(mouse) <= 22:
				var label: String = {"signal":"信号塔", "tiger":"虎蹲炮", "arrow":"箭塔"}[building.tower_kind]
				if building is PlatformBattery:
					label = building.display_name
				var status := "传警畅通" if building.is_connected else "断联 · 仅近距防守"
				if building.network_role == "relay":
					status = "已接通 · 向外中继 8 格" if building.is_connected \
						else "未接通 · 需距旗台或有效中继 8 格内"
				detail_label.text = "%s · %s%s\n%s" % [label,
					("占地1×2 · " if building.tower_kind == "tiger" else "占地1×1 · ") \
						if not building is PlatformBattery else "", status,
					"仅传警，不射击；箭塔和敌台是接收终端。" if building.network_role == "relay" \
					else "当前射程 %.1f 格 · 每 %.2f 秒一箭" % [
						building.effective_range / 32.0, building.effective_interval]]
				if building.tower_kind == "signal":
					detail_label.text = "%s · %s\n%s" % [label, status,
						scout_intel.get_relay_status(building)]
				elif building.tower_kind == "tiger":
					detail_label.text += "\n" + str(building.call("get_combat_status"))
				break
	if is_instance_valid(wave) and level.layout_kind == "compact" and build_kind.is_empty():
		for enemy in wave.get_enemies():
			if not enemy.has_method("get_combat_status"):
				continue
			var point := enemy.get_global_transform_with_canvas().origin
			var inspect_radius := maxf(18.0, float(enemy.call("get_target_radius")) * camera.zoom.x) \
				if enemy.has_method("get_target_radius") else 18.0
			if point.distance_to(mouse) <= inspect_radius:
				detail_label.text = describe_enemy(enemy)
				return


## A read-only description shared by pointer inspection and current-unit views.
func describe_enemy(enemy: RouteEnemy) -> String:
	if not is_instance_valid(enemy) or not enemy.has_method("get_combat_status"):
		return ""
	if enemy.has_method("get_carrier_kind"):
		var passengers: Array = enemy.call("get_passenger_kinds")
		return "%s · %s · %s\n载具耐久%d/%d · 乘员%d人受载具保护\n%s" % [
			enemy.get("display_name"), enemy.get_meta("assault_route_label", ""),
			enemy.get_combat_status(), enemy.health, enemy.max_health,
			passengers.size(), enemy.get_attack_description()]
	var description: String = enemy.get_attack_description() if enemy.has_method("get_attack_description") \
		else "红球短刀；黄弧蓄力，白弧挥刀。拉开或隔断可避开攻击。"
	var combat_state: String = enemy.get_combat_status()
	match str(enemy.get_meta("assault_entry_state", "")):
		"disembarking":
			combat_state = "离舟上岸"
		"climbing":
			combat_state = "沿梯攀城"
		"dispersing":
			combat_state = "梯毁，散开交战"
	if str(enemy.get("enemy_kind")) in ["archer", "matchlock_gunner"]:
		return "%s · %s\n生命%d/%d · 射击%d伤 / 射程%d\n%s" % [
			enemy.get("display_name"), combat_state, enemy.health, enemy.max_health,
			enemy.get("ranged_damage"), int(enemy.get("ranged_range")), description]
	return "%s · %s\n生命 %d/%d · 近战伤害 %d\n%s" % [
		enemy.get("display_name"), combat_state, enemy.health, enemy.max_health,
		enemy.get("melee_damage"), description]


## Explain the preview using the same currently reachable sources as the BFS.
func placement_description(cell: Vector2i, kind: String) -> String:
	if kind == "demolish":
		return "拆除建筑 · 点击返还%d工料\n实付费用60%%，向上取整；固定城防不可拆。" % build_manager.get_remove_refund(cell) \
			if build_manager.can_remove(cell) else "拆除建筑 · 此格无法拆除\n仅白天可拆玩家部署的存活建筑。"
	if kind == "barricade":
		return "拒马木障 · 1×1，3 工料 / 48 耐久\n阻挡双方，不需传警；不要封死乡民接应路。" if build_manager.can_place(cell, kind) \
			else "拒马木障 · 此格无法放置\n需白天空地或道路；门洞、桥水、预留位及占用处不可建。"
	if kind == "barracks":
		return "兵营 · 3×3，8工料含1长牌＋2长枪\n九格均须合法、未占用；白天依次出兵，需留出口。" \
			if build_manager.can_place(cell, kind) else \
			"兵营 · 3×3无法放置\n需白天、8工料、九格合法且未占用，避开将士及通路。"
	var label: String = {"signal":"信号塔1×1", "tiger":"虎蹲炮1×2", "arrow":"箭塔1×1"}[kind]
	if not build_manager.can_place(cell, kind):
		if kind == "signal" and build_manager.is_in_city(level.cell_to_world(cell)):
			return "城内默认传警\n信号塔只需部署在城外，向前延伸信号与侦察。"
		return "%s · 此格无法放置\n需白天、合法空地、未占用且工料足够。" % label
	var position := build_manager.get_footprint_rect(cell, kind).get_center()
	var role := "relay" if kind == "signal" else "terminal"
	if build_manager.can_connect_at(position, role):
		var note := "城外12格侦察，向外8格中继。" if kind == "signal" else \
			("点火后扇形齐射，满射程5.5格。" if kind == "tiger" else "连通射程8格，优先弓手、鸟铳手等远程敌军。")
		return "%s · 放置后接通\n%s" % [label, note]
	return "%s · 放置后断联\n需城外有效信号塔6格内；信号塔可从城边向外8格接力。" % label


func _build_interface() -> void:
	var ui := Control.new()
	ui.name = "ReviewUI"
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font = theme_font
	theme.default_font_size = 14
	ui.theme = theme
	$Interface.add_child(ui)
	_panel(ui, "TopBar", Rect2(0, 0, 1280, 74), PANEL, true)
	var rail := _panel(ui, "Sidebar", Rect2(0, 74, 272, 646), PANEL)
	rail.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	rail.offset_top = 74
	rail.offset_right = 272
	_label(ui, "Brand", "烽火相望  /  关卡研究", Vector2(24, 23), 20, INK)
	_label(ui, "Version", "YONGCHANG / MAIN MENU 0.21", Vector2(24, 52), 10, MUTED)
	if developer_tools_enabled:
		session_panel = SESSION_PANEL_SCENE.instantiate()
		ui.add_child(session_panel)
	title_label = _label(rail, "Title", "永昌堡\n烽火战场", Vector2(24, 22), 28, INK)
	metrics_label = _label(rail, "Metrics", "", Vector2(24, 112), 13, MUTED)
	_label(rail, "ViewsHeading", "查看区域", Vector2(24, 174), 12, ACCENT)
	refuge_view_button = Button.new()
	refuge_view_button.name = "RefugeView"
	refuge_view_button.text = "避难院 [C]"
	refuge_view_button.position = Vector2(128, 170)
	refuge_view_button.size = Vector2(124, 24)
	refuge_view_button.toggle_mode = true
	refuge_view_button.focus_mode = Control.FOCUS_NONE
	refuge_view_button.add_theme_font_size_override("font_size", 12)
	refuge_view_button.pressed.connect(set_view.bind(4))
	rail.add_child(refuge_view_button)
	for i in range(4):
		var button := Button.new()
		button.name = "View" + str(i + 1)
		button.text = ["1   全堡与周边地形", "2   东门与瓮城", "3   北门与水门", "4   西侧与出耕通道"][i]
		button.position = Vector2(20, 201 + 34 * i)
		button.size = Vector2(232, 32)
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_color_override("font_color", MUTED)
		button.add_theme_color_override("font_pressed_color", Color("28352e"))
		button.add_theme_stylebox_override("normal", _style(Color("303d36")))
		button.add_theme_stylebox_override("hover", _style(Color("415147")))
		button.add_theme_stylebox_override("pressed", _style(ACCENT))
		button.pressed.connect(set_view.bind(i))
		rail.add_child(button)
		view_buttons.append(button)
	for i in range(3):
		var button := Button.new()
		button.name = "EastView%d" % (i + 5)
		button.text = ["前沿 [5]", "河口 [6]", "盐田 [7]"][i]
		button.position = Vector2(24 + i * 78, 340)
		button.size = Vector2(72, 24)
		button.add_theme_font_size_override("font_size", 11)
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = true
		button.pressed.connect(set_view.bind(i + 5))
		rail.add_child(button)
		east_view_buttons.append(button)
	route_check = _checkbox(rail, "RoutesToggle", "敌情 / 疏散路线  [R]", Vector2(20, 366), false)
	route_check.tooltip_text = "白天须由城外连通信号塔探明进攻路线。"
	route_check.toggled.connect(_on_routes_toggled)
	if developer_tools_enabled:
		route_check.tooltip_text += "F2 可显式开启开发预演。"
		night_preview = OptionButton.new()
		night_preview.name = "NightPreview"
		night_preview.add_item("跟随回合 · 第 1 夜")
		for text in ["第一夜 · 沿海侵扰", "第二夜 · 门外试探", "第三夜 · 东门主攻", "第四夜 · 双门与改道", "第五夜 · 多门分压"]:
			night_preview.add_item("预演：" + text)
		night_preview.selected = 0
		night_preview.focus_mode = Control.FOCUS_NONE
		night_preview.tooltip_text = "固定夜次需 F2 开启开发路线预演；普通模式按本夜信号塔情报显示。"
		night_preview.item_selected.connect(_on_preview_night_selected)
		night_preview.disabled = true
		rail.add_child(night_preview)
	grid_check = _checkbox(rail, "GridToggle", "地形 / 禁建格  [G]", Vector2(20, 434), false)
	grid_check.toggled.connect(_on_grid_toggled)
	fields_check = _checkbox(rail, "FieldsToggle", "侧射范围  [F]", Vector2(20, 470), false)
	fields_check.toggled.connect(_on_fields_toggled)
	reference_check = _checkbox(rail, "ReferenceToggle", "原比例参考  [H]", Vector2(20, 506), false)
	reference_check.toggled.connect(_on_reference_toggled)
	inference_check = _checkbox(rail, "InferenceToggle", "地貌推演  [I]", Vector2(20, 578), false)
	inference_check.toggled.connect(_on_inference_toggled)
	art_check = _checkbox(rail, "ArtToggle", "参考图材质  [T]", Vector2(20, 542), false)
	art_check.toggled.connect(_on_art_toggled)
	disclaimer_label = _label(rail, "Disclaimer", "", Vector2(24, 608), 11, ACCENT)
	view_label = _label(ui, "ViewTitle", view_title, Vector2(300, 92), 22, Color("293c34"))
	var detail_panel := _panel(ui, "InspectionPanel", Rect2(940, 104, 312, 100), Color(0.16, 0.21, 0.18, 0.92))
	detail_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	detail_panel.offset_left = -330
	detail_panel.offset_right = -24
	detail_panel.offset_top = 108
	detail_panel.offset_bottom = 214
	detail_label = _label(detail_panel, "InspectionText", "查看要素\n鼠标移至城门、水系或地块，可查看依据与约束。", Vector2(14, 12), 12, INK)
	detail_label.size = Vector2(278, 82)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var footer := _panel(ui, "Footer", Rect2(272, 662, 1008, 58), PANEL)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 272
	footer.offset_top = -58
	var hide_ui := Button.new()
	hide_ui.name = "HideInterface"
	hide_ui.text = "隐藏界面 [F1]"
	hide_ui.focus_mode = Control.FOCUS_NONE
	footer.add_child(hide_ui)
	hide_ui.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hide_ui.offset_left = -154
	hide_ui.offset_right = -12
	hide_ui.offset_top = 4
	hide_ui.offset_bottom = 28
	hide_ui.pressed.connect(set_ui_hidden.bind(true))
	status_label = _label(footer, "MapStatus", "", Vector2(20, 8), 11, ACCENT)
	_label(footer, "Controls", "WASD 巡查 · 空格跟随 · Home 归位 · 滚轮缩放 · 中键拖移 / 方向键平移 · F1 界面", Vector2(20, 29), 12, INK)
	var guide := _dialog_button(footer, "PauseToggle", "游戏菜单 [Esc]", set_pause_menu_visible.bind(true))
	guide.custom_minimum_size.y = 24
	guide.add_theme_font_size_override("font_size", 12)
	guide.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	guide.offset_left = -302
	guide.offset_right = -164
	guide.offset_top = 4
	guide.offset_bottom = 28


func _on_routes_toggled(enabled: bool) -> void:
	show_routes = enabled
	if is_instance_valid(night_preview):
		night_preview.disabled = not enabled or not developer_route_preview


func _on_grid_toggled(enabled: bool) -> void:
	show_grid = enabled
	level.set_mask_visible(enabled)


func _on_fields_toggled(enabled: bool) -> void:
	show_fields = enabled


func _on_inference_toggled(enabled: bool) -> void:
	show_inference = enabled


func _on_art_toggled(enabled: bool) -> void:
	east_art.visible = enabled and level.layout_kind != "compact"


## Selectively adapted from zz's tutorial/outcome work; no sprite or map-art dependency.
func _build_run_panels() -> void:
	var ui := get_node("Interface/ReviewUI") as Control
	end_panel = ColorRect.new()
	end_panel.name = "EndScreen"
	end_panel.z_index = 30
	end_panel.color = Color(0.04, 0.07, 0.05, 0.65)
	end_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(end_panel)
	end_card = _dialog_card(end_panel, "Panel")
	var result := VBoxContainer.new()
	result.name = "Content"
	result.add_theme_constant_override("separation", 16)
	end_card.add_child(result)
	end_title = _dialog_text(result, "EndTitle", "", 24, ACCENT)
	end_stats = _dialog_text(result, "EndStats", "", 15, INK)
	end_stats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dialog_button(result, "EndRestart", "再开一局", _on_restart_requested)
	_dialog_button(result, "EndMainMenu", "返回主界面", return_to_main_menu)
	end_panel.hide()
	_layout_run_panels()


func _dialog_card(parent: Control, node_name: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = node_name
	var style := _style(PANEL)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	card.add_theme_stylebox_override("panel", style)
	parent.add_child(card)
	card.set_anchors_preset(Control.PRESET_CENTER)
	return card


func _dialog_text(parent: Control, node_name: String, text: String,
		font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _dialog_button(parent: Control, node_name: String, text: String,
		handler: Callable) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 30
	button.add_theme_color_override("font_color", Color("28352e"))
	button.add_theme_stylebox_override("normal", _style(ACCENT))
	button.add_theme_stylebox_override("hover", _style(Color("e8dab0")))
	button.add_theme_stylebox_override("pressed", _style(Color("c9b47e")))
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


func _layout_run_panels() -> void:
	var viewport := get_viewport_rect().size
	if is_instance_valid(end_card):
		var half := Vector2(minf(540, viewport.x - 32), minf(300, viewport.y - 32)) * 0.5
		end_card.offset_left = -half.x
		end_card.offset_right = half.x
		end_card.offset_top = -half.y
		end_card.offset_bottom = half.y


func _show_end_screen() -> void:
	_cancel_unit_selection()
	if is_instance_valid(wave_editor_panel):
		wave_editor_panel.close_editor()
	set_pause_menu_visible(false)
	if is_instance_valid(combat_debug_panel):
		combat_debug_panel.hide()
	guard_order_pending = false
	escort_order_pending = false
	_select_build("")
	set_ui_hidden(false)
	player.set_simulation_enabled(false)
	for follower in followers:
		follower.set_simulation_enabled(false)
	_refresh_end_screen()
	end_panel.show()


func _on_outcome_counts_changed() -> void:
	if session.phase == GameSession.Phase.FINISHED and is_instance_valid(end_stats):
		_refresh_end_screen()


## Presentation only: the existing session and evacuation manager own all rules/counts.
func _refresh_end_screen() -> void:
	var rescued := evacuation_manager.rescued_count
	var lost_count := evacuation_manager.lost_count
	var total := session.rules.total_villagers
	var pending := maxi(0, total - rescued - lost_count)
	var core_lost := session.failure_reason == GameSession.FAILURE_CORE_DESTROYED
	var survived := not core_lost and session.day >= session.rules.total_nights
	end_title.text = "失守 · 宗祠避难院被毁" if core_lost else (
		"胜利 · 乡民已入堡" if survived and rescued >= session.rules.rescue_goal else (
			"守城完成 · 接应不足" if survived else "本局结束"))
	end_title.add_theme_color_override("font_color", Color("d06a4b") if core_lost else ACCENT)
	var progress := "第 %d 日失守，宗祠核心已毁。" % session.day if core_lost else (
		"已完成全部 %d 夜守备。" % session.rules.total_nights if survived else "本局提前结束。")
	end_stats.text = "%s\n收容 %d / %d 人 · 沿途损失 %d 人 · 未收容 %d 人\n完整胜利目标：收容至少 %d 人。" % [
		progress, rescued, total, lost_count, pending, session.rules.rescue_goal]


func _setup_combat() -> void:
	combat_world = Node2D.new()
	combat_world.name = "CombatWorld"
	add_child(combat_world)
	wave = WaveManager.new()
	wave.name = "WaveManager"
	add_child(wave)
	wave.bind(session, level, refuge_core, combat_world)
	var profile: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_WAVE_PROFILE_PATH))
	if not wave.apply_wave_profile(profile, true):
		push_error("内置波次配置载入失败：%s" % wave.get_schedule_error())
	build_manager = BuildManager.new()
	build_manager.name = "BuildManager"
	add_child(build_manager)
	build_manager.bind(session, level, refuge_core, wave, combat_world)
	build_manager.building_placed.connect(_on_building_placed)
	wave.bind_build_manager(build_manager)
	gate_manager = GateManager.new()
	gate_manager.name = "GateManager"
	add_child(gate_manager)
	gate_manager.bind(session, level, wave, combat_world)
	wave.bind_gate_manager(gate_manager)
	scout_intel = ScoutIntel.new()
	scout_intel.name = "ScoutIntel"
	add_child(scout_intel)
	scout_intel.bind(session, level, build_manager)
	scout_intel.bind_wave_provider(wave)
	wave.schedule_changed.connect(_on_wave_schedule_changed)
	player.bind_combat(wave, session)
	for slot in range(2):
		var follower := FOLLOWER_SCENE.instantiate() as Follower
		follower.name = "Follower%d" % (slot + 1)
		follower.scale = player.scale
		follower.speed = player.speed
		follower.movement_bounds = level.map_bounds.grow(-8)
		combat_world.add_child(follower)
		follower.bind(player, wave, session, slot)
		follower.bind_navigation(level, gate_manager, build_manager)
		followers.append(follower)
	var panel := _panel($Interface/ReviewUI, "CombatPanel", Rect2(), PANEL)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 292
	panel.offset_right = -24
	panel.offset_top = -246
	panel.offset_bottom = -58
	combat_label = _label(panel, "CombatStatus", "", Vector2(14, 8), 13, ACCENT)
	var names := ["ArrowBuild", "SignalBuild", "CancelBuild", "NetworkView", "TigerBuild", "DeveloperSettings",
		"BarricadeBuild", "BarricadeRemove", "BarracksBuild"]
	var texts := ["箭塔1×1 · 5", "信号塔1×1 · 3", "取消 / 攻击", "查看传警 [Tab]", "虎蹲炮1×2 · 8", "开发调参 [F2]",
		"拒马1×1 · 3", "拆除建筑", "兵营3×3 · 8"]
	var slots := [0, 1, 9, 5, 2, 6, 3, 8, 4]
	for index in range(names.size()):
		var action := BUILD_ACTIONS[index]
		if action == "debug" and not developer_tools_enabled:
			continue
		var button := Button.new()
		button.name = names[index]
		button.text = texts[index]
		var slot: int = slots[index]
		button.position = Vector2(14 + (slot % 5) * 174, 34 + floori(slot / 5.0) * 36)
		button.size = Vector2(166, 30)
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = index != 2
		panel.add_child(button)
		build_buttons.append(button)
		_build_controls[action] = button
	for action in ["arrow", "signal", "tiger", "barricade", "demolish", "barracks"]:
		get_build_control(action).pressed.connect(_select_build.bind(action))
	get_build_control("cancel").pressed.connect(_select_build.bind(""))
	garrison_button = Button.new()
	garrison_button.name = "SelectGarrison"
	garrison_button.text = "营兵 · 0人"
	garrison_button.position = Vector2(362, 70)
	garrison_button.size = Vector2(166, 30)
	garrison_button.focus_mode = Control.FOCUS_NONE
	garrison_button.toggle_mode = true
	panel.add_child(garrison_button)
	garrison_button.pressed.connect(_select_garrison)
	_setup_follower_orders(panel)
	network_button = get_build_control("network")
	if developer_tools_enabled:
		_setup_combat_debug_panel()
	combat_hint = _label(panel, "CombatHint", "红球短刀普通兵；橙金双环长刀精锐；紫球长枪手残血15%冲锋一次，横移可躲。悬停查看状态。",
		Vector2(14, 148), 12, INK)
	session.phase_changed.connect(_on_combat_phase_changed)
	_setup_evacuation()
	_refresh_combat_status()


func _setup_combat_debug_panel() -> void:
	combat_debug_panel = CombatDebugPanel.new()
	combat_debug_panel.name = "CombatDebugPanel"
	$Interface/ReviewUI.add_child(combat_debug_panel)
	combat_debug_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	combat_debug_panel.offset_left = -404
	combat_debug_panel.offset_right = -24
	combat_debug_panel.offset_top = 88
	combat_debug_panel.offset_bottom = 696
	combat_debug_panel.bind(session, wave, player as PlayerController)
	combat_debug_panel.route_preview_toggled.connect(set_developer_route_preview)
	get_build_control("debug").pressed.connect(combat_debug_panel.toggle_visibility)
	combat_debug_panel.visibility_changed.connect(_on_debug_panel_visibility_changed)


## Read-only control lookup; unknown actions or an unbuilt interface return null.
## The legacy ordered array remains available to existing integration checks.
func get_build_control(action: String) -> Button:
	return _build_controls.get(action) as Button


func _on_debug_panel_visibility_changed() -> void:
	_cancel_unit_selection()
	get_build_control("debug").set_pressed_no_signal(combat_debug_panel.visible)


func _setup_follower_orders(panel: Control) -> void:
	var names := ["SelectAllFollowers", "SelectFollower1", "SelectFollower2", "FollowOrder", "GuardOrder", "EscortOrder"]
	var texts := ["全选 [Q]", "随从 1", "随从 2", "跟随 [V]", "驻防 [B]", "护送点选 [N]"]
	var positions := [14, 110, 258, 406, 530, 654]
	var widths := [88, 140, 140, 116, 116, 128]
	for index in range(names.size()):
		var button := Button.new()
		button.name = names[index]
		button.text = texts[index]
		button.position = Vector2(positions[index], 106)
		button.size = Vector2(widths[index], 30)
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = true
		button.clip_text = true
		panel.add_child(button)
		order_buttons.append(button)
	order_buttons[0].pressed.connect(_select_followers.bind(-1))
	order_buttons[1].pressed.connect(_select_followers.bind(0))
	order_buttons[2].pressed.connect(_select_followers.bind(1))
	order_buttons[3].pressed.connect(_command_followers_follow)
	order_buttons[4].pressed.connect(_prepare_guard_order)
	order_buttons[5].pressed.connect(_prepare_escort_order)
	order_status = _label(panel, "OrderStatus", "", Vector2(790, 114), 11, ACCENT)
	order_status.size = Vector2(148, 32)
	order_status.mouse_filter = Control.MOUSE_FILTER_PASS


func _orders_enabled() -> bool:
	return level.layout_kind == "compact" and session.phase != GameSession.Phase.FINISHED


func _select_garrison() -> void:
	if not _orders_enabled():
		return
	_cancel_unit_selection()
	var group: Array[int] = []
	for index in range(followers.size()):
		if _is_selectable_follower(index) and followers[index] is GroundSoldier:
			group.append(index)
	if _group_fully_selected(group):
		for index in group:
			selected_followers.erase(index)
	else:
		selected_followers = group
	_refresh_follower_orders()


func _on_building_placed(building: DefenseBuilding) -> void:
	if building.tower_kind != "barracks":
		return
	building.connect("soldier_spawned", _on_soldier_spawned)
	building.call("bind_garrison_context", player, wave, session, level, gate_manager,
		build_manager, combat_world, followers.size())


func _on_soldier_spawned(soldier: Follower) -> void:
	followers.append(soldier)
	if is_instance_valid(ally_recovery):
		ally_recovery.add_actor(soldier)
	if is_instance_valid(ally_spacing):
		ally_spacing.add_actor(soldier)
	evacuation_manager.add_follower(soldier)
	wave.bind_combat_targets(player, followers, evacuation_manager)
	_refresh_follower_orders()
	combat_hint.text = "营兵已出阵：单选／框选后，V跟随、B驻防、N护送；指令只作用于选中者。"


func _select_followers(index: int) -> void:
	selected_structure = null
	if not _orders_enabled():
		return
	_cancel_unit_selection()
	if index < 0:
		selected_followers.clear()
		for slot in range(followers.size()):
			if _is_selectable_follower(slot):
				selected_followers.append(slot)
	elif _is_selectable_follower(index):
		if index in selected_followers:
			selected_followers.erase(index)
		else:
			selected_followers.assign([index])
	_refresh_follower_orders()


func _select_follower_at(screen_point: Vector2, additive: bool) -> bool:
	var nearest := -1
	var distance := 16.0
	for index in range(followers.size()):
		if not _is_selectable_follower(index):
			continue
		var point := followers[index].get_global_transform_with_canvas().origin
		var candidate := point.distance_to(screen_point)
		var scale := followers[index].get_global_transform_with_canvas().get_scale().abs()
		var radius := maxf(16.0, 14.0 * maxf(scale.x, scale.y))
		if candidate <= radius and (nearest < 0 or candidate <= distance):
			distance = candidate
			nearest = index
	if nearest < 0 or not _orders_enabled():
		return false
	if not additive:
		_select_followers(nearest)
	elif nearest in selected_followers:
		selected_followers.erase(nearest)
	else:
		selected_followers.append(nearest)
	_refresh_follower_orders()
	return true


func _group_fully_selected(group: Array[int]) -> bool:
	if group.is_empty():
		return false
	for index in group:
		if index not in selected_followers:
			return false
	return true


func _command_followers_follow() -> void:
	if not _orders_enabled():
		return
	_select_build("")
	var accepted := 0
	for index in selected_followers:
		if followers[index].command_follow():
			accepted += 1
	combat_hint.text = "%d 名随从恢复跟随玩家。" % accepted if accepted > 0 \
		else "无法执行：请先选择存活随从，或清理归队通路。"
	_refresh_follower_orders()


func _prepare_guard_order() -> void:
	_prepare_position_order(false)


func _prepare_escort_order() -> void:
	_prepare_position_order(true)


func _prepare_position_order(escort: bool) -> void:
	if not _orders_enabled():
		return
	_select_build("")
	if selected_followers.is_empty():
		var command_name := "护送" if escort else "驻防"
		combat_hint.text = "先单选或框选需要%s的随从／营兵。" % command_name
		return
	if escort:
		escort_order_pending = true
		combat_hint.text = "点选护送接应点：每名将士集结本队3名乡民后送往宗祠，再返回等候。右键 / Esc 取消。"
	else:
		guard_order_pending = true
		combat_hint.text = "为选中者点选驻防位置；自动分开站位，到位后防守。右键 / Esc 取消。"
	_refresh_follower_orders()


func _command_followers_guard(world_point: Vector2) -> void:
	_command_selected_to(world_point, false)


func _command_followers_escort(world_point: Vector2) -> void:
	_command_selected_to(world_point, true)


func _command_selected_to(world_point: Vector2, escort: bool) -> void:
	if not _orders_enabled():
		return
	_select_build("")
	_refresh_follower_orders()
	var accepted := 0
	var spear_slot := 0
	var reserved: Array[Vector2] = []
	for index in selected_followers:
		var goal := world_point
		if followers[index] is GroundSoldier and selected_followers.size() > 1 \
				and followers[index].get("unit_kind") == "spear":
			goal += Vector2(-36, -18 if spear_slot % 2 == 0 else 18)
			spear_slot += 1
		if is_instance_valid(ally_spacing):
			goal = ally_spacing.find_free_destination(followers[index], goal, reserved, escort)
		if not goal.is_finite():
			continue
		var changed := followers[index].command_escort(goal) if escort \
			else followers[index].command_guard(goal)
		if changed:
			reserved.append(goal)
			accepted += 1
	var command_name := "护送接应点" if escort else "驻防点"
	combat_hint.text = "%d 名选中将士前往%s；其他单位保留原指令。" % [accepted, command_name] if accepted > 0 \
		else "无法下令：请选择存活将士及可达空地；墙、水、城门和拒马可能阻断通路。"
	_refresh_follower_orders()


func _refresh_follower_orders() -> void:
	if order_buttons.size() < 6:
		return
	var enabled := _orders_enabled()
	for index in selected_followers.duplicate():
		if enabled and not _is_selectable_follower(index):
			selected_followers.erase(index)
	var living: Array[int] = []
	var garrison: Array[int] = []
	for index in range(followers.size()):
		if _is_selectable_follower(index):
			living.append(index)
			if followers[index] is GroundSoldier:
				garrison.append(index)
	for button in order_buttons:
		button.disabled = not enabled
	order_buttons[0].set_pressed_no_signal(_group_fully_selected(living))
	for index in range(mini(2, followers.size())):
		var follower := followers[index]
		var status := follower.get_order_status()
		if follower.is_dead and is_instance_valid(ally_recovery):
			status = ally_recovery.get_status(follower)
		order_buttons[index + 1].text = "随从 %d · %s" % [index + 1, status]
		order_buttons[index + 1].tooltip_text = "随从%d · %s" % [index + 1, status]
		order_buttons[index + 1].disabled = not enabled or follower.is_dead
		order_buttons[index + 1].set_pressed_no_signal(index in selected_followers)
	var common_mode := -1
	var descriptions := PackedStringArray()
	for index in selected_followers:
		var follower := followers[index]
		if common_mode == -1:
			common_mode = follower.order_mode
		elif common_mode != follower.order_mode:
			common_mode = -2
		var unit_name: String = follower.display_name if follower is GroundSoldier else "随从%d" % (index + 1)
		descriptions.append("%s · %s" % [unit_name, follower.get_order_status()])
	for index in range(3, 6):
		order_buttons[index].disabled = not enabled or selected_followers.is_empty()
	order_buttons[3].set_pressed_no_signal(not guard_order_pending and not escort_order_pending \
		and common_mode == Follower.OrderMode.FOLLOW)
	order_buttons[4].set_pressed_no_signal(guard_order_pending \
		or (not escort_order_pending and common_mode == Follower.OrderMode.GUARD))
	order_buttons[5].set_pressed_no_signal(escort_order_pending \
		or (not guard_order_pending and common_mode == Follower.OrderMode.ESCORT))
	var mode_name: String = {0:"跟随", 1:"驻防", 2:"护送", -2:"混合指令"}.get(common_mode, "先选单位")
	order_status.text = "选中 %d 人\n%s" % [selected_followers.size(), mode_name]
	order_status.tooltip_text = "\n".join(descriptions)
	for index in range(3, 6):
		order_buttons[index].tooltip_text = "仅对选中者下令：\n" + "\n".join(descriptions)
	var garrison_count := 0
	var garrison_away := 0
	for follower in followers:
		if follower is GroundSoldier and not follower.is_dead:
			garrison_count += 1
		elif follower is GroundSoldier and follower.is_dead:
			garrison_away += 1
	if garrison_button != null:
		garrison_button.set_pressed_no_signal(_group_fully_selected(garrison))
		garrison_button.text = "营兵 · %d人" % garrison_count
		if garrison_away > 0:
			garrison_button.text += " / 待归%d" % garrison_away
		garrison_button.disabled = not enabled or garrison_count == 0


func _setup_evacuation() -> void:
	var ui := $Interface/ReviewUI as Control
	evacuation_panel = _panel(ui, "EvacuationPanel", Rect2(), PANEL)
	evacuation_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	evacuation_panel.offset_left = -330
	evacuation_panel.offset_right = -24
	evacuation_panel.offset_top = 224
	evacuation_panel.offset_bottom = 466
	_label(evacuation_panel, "Heading", "乡民接应 · 四村十二人", Vector2(14, 10), 14, ACCENT)
	evacuation_label = _label(evacuation_panel, "EvacuationCounts", "", Vector2(14, 36), 12, INK)
	evacuation_label.size = Vector2(278, 58)
	evacuation_villages_label = _label(evacuation_panel, "Villages", "", Vector2(14, 100), 11, INK)
	evacuation_villages_label.size = Vector2(278, 76)
	evacuation_hint = _label(evacuation_panel, "EvacuationHint",
		"白天乡民在村内劳作，不能接应。\n夜间将士近村口 3 格带往宗祠。",
		Vector2(14, 182), 11, ACCENT)
	evacuation_hint.size = Vector2(278, 34)
	lumber_label = _label(evacuation_panel, "LumberStatus", "", Vector2(14,216), 11, ACCENT)
	if is_instance_valid(combat_debug_panel):
		ui.move_child(combat_debug_panel, ui.get_child_count() - 1)
	evacuation_manager = EvacuationManager.new()
	evacuation_manager.name = "EvacuationManager"
	add_child(evacuation_manager)
	evacuation_manager.bind(session, level, build_manager, gate_manager,
		player, followers, combat_world)
	wave.bind_combat_targets(player, followers, evacuation_manager)
	evacuation_manager.counters_changed.connect(_refresh_evacuation_status)
	_refresh_evacuation_status()


func _refresh_evacuation_status() -> void:
	if not is_instance_valid(evacuation_manager) or evacuation_label == null:
		return
	var counts := evacuation_manager.get_counts()
	var waiting_label := "村内劳作" if session.phase in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN] \
		else "未接应"
	evacuation_label.text = "%s %d · 藏屋 %d · 随队 %d\n行进 %d · 等候 %d\n宗祠收容 %d/%d · 损失 %d · 目标 %d" % [
		waiting_label, counts.waiting, counts.get("hidden", 0), counts.get("escorting", 0), counts.active,
		counts.gate_waiting + counts.get("road_waiting", 0) + counts.get("escort_waiting", 0),
		counts.rescued, counts.total, counts.lost, session.rules.rescue_goal]
	var lines := PackedStringArray()
	var short_names := {"North":"北村", "South":"南村", "NorthEast":"东北村", "SouthEast":"东南村"}
	for village in evacuation_manager.get_village_summaries():
		var status := "白天劳作" if session.phase in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN] \
			else "待接应"
		if village.rescued + village.lost == village.total:
			status = "已结算"
		elif village.activated:
			status = "随队中" if village.get("escorting", 0) > 0 else "撤离中"
		elif village.get("hidden", 0) > 0:
			status = "夜间藏屋"
		lines.append("%s · 收容 %d/%d · %s" % [short_names.get(village.id, village.id),
			village.rescued, village.total, status])
	evacuation_villages_label.text = "\n".join(lines)
	evacuation_panel.visible = level.layout_kind == "compact" and not is_instance_valid(battle_hud)
	if is_instance_valid(lumber_manager) and lumber_label != null:
		var work := lumber_manager.get_counts()
		lumber_label.text = "外出%d · 山中%d · 回程%d · 今日+%d工料" % [
			int(work.get("outbound", 0)), int(work.get("away", 0)),
			int(work.get("returning", 0)), session.lumber_income_today]
	if session.phase == GameSession.Phase.FINISHED:
		evacuation_hint.text = "本局已结束 · 宗祠收容 %d 人，仍未抵达 %d 人。" % [
			counts.rescued, counts.total - counts.rescued - counts.lost]
	elif session.phase == GameSession.Phase.NIGHT:
		evacuation_hint.text = "夜间将士近村口 3 格叫出乡民并带队。\n带到宗祠收容；倒地领队可由其他将士接手。"
	else:
		evacuation_hint.text = "白天乡民在村内劳作，不能接应。\n夜间将士近村口 3 格带往宗祠。"
	if is_instance_valid(battle_hud):
		battle_hud.refresh()


func _select_build(kind: String) -> void:
	_cancel_unit_selection()
	selected_structure = null
	focus_order_pending = false
	build_kind = kind
	guard_order_pending = false
	escort_order_pending = false
	if build_buttons.is_empty():
		return
	for action in ["arrow", "signal", "tiger", "barricade", "demolish", "barracks"]:
		get_build_control(action).set_pressed_no_signal(kind == action)
	if kind.is_empty():
		combat_hint.text = "左拖框选 / Shift追加 · 再点取消 · V跟随 / B驻防 / N护送 · 空地短点射击"
	elif kind == "barracks":
		combat_hint.text = "兵营3×3：8工料含1长牌＋2长枪。白天出兵，出口被堵会等待；点击位置为西北格。"
	elif kind == "barricade":
		combat_hint.text = "拒马：3 工料 / 48 耐久，堵路但不攻击、不传警。也挡我方，白天可拆除。右键取消。"
	elif kind == "demolish":
		combat_hint.text = "点击玩家部署建筑拆除，返还实付工料60%向上取整。仅白天可用，右键取消。"
	else:
		network_button.set_pressed_no_signal(true)
		match kind:
			"arrow":
				combat_hint.text = "箭塔：5工料，占地1×1；连通射程8格，失联4格，优先远程敌军。右键取消。"
			"signal":
				combat_hint.text = "信号塔：3工料，占地1×1，仅城外建造；8格中继、6格终端、12格白天侦察。"
			"tiger":
				combat_hint.text = "虎蹲炮：8工料，占地1×2；短程扇形散射，点火后齐射，装填较慢。"
	if is_instance_valid(battle_hud):
		battle_hud.refresh()


func _on_combat_phase_changed(_phase: int, _day: int) -> void:
	var inspected := selected_structure
	_select_build("")
	if _phase != GameSession.Phase.FINISHED and is_instance_valid(inspected):
		selected_structure = inspected
	_refresh_combat_status()


func _set_combat_enabled(enabled: bool) -> void:
	wave.set_simulation_enabled(enabled)
	if is_instance_valid(day_night_lighting):
		day_night_lighting.set_simulation_enabled(enabled)
	if is_instance_valid(dawn_recovery):
		dawn_recovery.set_simulation_enabled(enabled)
	if is_instance_valid(defense_command):
		defense_command.set_simulation_enabled(enabled)
	for building in build_manager.get_buildings():
		if building.tower_kind == "barracks":
			building.call("set_level", level)
	build_manager.set_simulation_enabled(enabled)
	gate_manager.set_simulation_enabled(enabled)
	scout_intel.set_simulation_enabled(enabled)
	if is_instance_valid(evacuation_manager):
		evacuation_manager.set_simulation_enabled(enabled)
	if is_instance_valid(lumber_manager):
		lumber_manager.set_simulation_enabled(enabled)
	if is_instance_valid(ally_spacing):
		ally_spacing.set_simulation_enabled(enabled)
	player.set_simulation_enabled(enabled)
	combat_world.visible = enabled
	for follower in followers:
		follower.set_simulation_enabled(enabled)
	if is_instance_valid(ally_recovery):
		ally_recovery.set_simulation_enabled(enabled)
	_select_build("")


func _refresh_combat_status() -> void:
	var enabled := level.layout_kind == "compact"
	var connected_platforms := 0
	for battery in build_manager.get_platform_batteries():
		if battery.is_connected:
			connected_platforms += 1
	var closed_gates := 0
	for gate in gate_manager.get_gates():
		if gate.is_blocking:
			closed_gates += 1
	var enemies_note := "敌 %d（精锐%d / 枪%d）/ 待出%d / 撤退%d" % [
		wave.living_count, wave.elite_living_count, wave.spearman_living_count,
		wave.pending_count, wave.withdrawn_count]
	if wave.carrier_living_count > 0 or wave.drowned_count > 0:
		enemies_note = "目标%d / 载具%d / 乘员%d / 溺亡%d / 待出%d" % [
			wave.living_count, wave.carrier_living_count, wave.passenger_pending_count,
			wave.drowned_count, wave.pending_count]
	if wave.archer_living_count > 0 or wave.matchlock_living_count > 0:
		enemies_note += " / 弓%d 铳%d" % [wave.archer_living_count, wave.matchlock_living_count]
	if session.phase == GameSession.Phase.PREPARATION:
		var composition := wave.get_night_enemy_composition(session.day)
		var parts := PackedStringArray()
		for kind in [["ordinary", "普通"], ["elite", "精锐"], ["spearman", "长枪"],
				["archer", "弓手"], ["matchlock_gunner", "鸟铳"]]:
			var count: int = composition.get(kind[0], 0)
			if count > 0:
				parts.append("%d%s" % [count, kind[1]])
		enemies_note = "本夜%d人" % composition.total
		if not parts.is_empty():
			enemies_note += " · " + " / ".join(parts)
		if composition.get("boat_groups", 0) + composition.get("ladder_groups", 0) > 0:
			enemies_note = "本夜%d人 · 舟载%d组 / 携梯%d组" % [
				composition.total, composition.boat_groups, composition.ladder_groups]
	if wave.drowned_count > _last_drowned_count:
		combat_hint.text = "舟船已击沉：船上%d人溺亡，本夜累计%d人。" % [
			wave.drowned_count - _last_drowned_count, wave.drowned_count]
	_last_drowned_count = wave.drowned_count
	combat_label.text = "%s · 玩家 %d/%d · 驻军 %d/%d 通 · 闭门 %d/%d · 情报 %d 路 · 核心 %d/%d" % [
		enemies_note, player.health, player.max_health,
		connected_platforms, build_manager.get_platform_batteries().size(), closed_gates,
		gate_manager.get_gates().size(),
		scout_intel.get_revealed_route_ids().size(), refuge_core.health, refuge_core.max_health]
	if player.is_dead:
		combat_hint.text = "玩家正在%s；休整结束后在瓮城前归队。" % ally_recovery.get_status(player) \
			if is_instance_valid(ally_recovery) else "玩家已退出战斗。"
	_refresh_evacuation_status()
	_refresh_follower_orders()
	for action in ["arrow", "signal", "tiger", "barricade", "demolish", "barracks"]:
		get_build_control(action).disabled = not enabled \
			or session.phase != GameSession.Phase.PREPARATION
	if not enabled:
		combat_label.text = "原比例参考中 · 战斗与出阵已冻结，按 H 返回继续"
	if is_instance_valid(session_panel):
		session_panel.next_button.disabled = not enabled or session.phase not in [
			GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]
	if is_instance_valid(battle_hud):
		battle_hud.refresh()


func _checkbox(parent: Control, node_name: String, text: String,
		pos: Vector2, enabled: bool) -> CheckBox:
	var control := CheckBox.new()
	control.name = node_name
	control.text = text
	control.position = pos
	control.size = Vector2(232, 32)
	control.button_pressed = enabled
	control.focus_mode = Control.FOCUS_NONE
	control.add_theme_color_override("font_color", INK)
	parent.add_child(control)
	return control


func _label(parent: Control, node_name: String, text: String,
		pos: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.position = pos
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _panel(parent: Control, node_name: String, rect: Rect2,
		color: Color, full_width: bool = false) -> Panel:
	var panel := Panel.new()
	panel.name = node_name
	panel.position = rect.position
	panel.size = rect.size
	panel.add_theme_stylebox_override("panel", _style(color))
	parent.add_child(panel)
	if full_width:
		panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		panel.offset_bottom = rect.size.y
	return panel


func _style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.content_margin_left = 10
	style.content_margin_right = 10
	return style
