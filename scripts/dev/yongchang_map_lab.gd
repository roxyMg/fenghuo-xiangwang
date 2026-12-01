extends Node2D
## Shared map viewer and the first playable combat prototype.

const SESSION_PANEL_SCENE = preload("res://scenes/dev/session_debug_panel.tscn")
const REFERENCE_MAP_PATH := "res://scenes/levels/yongchang_graybox.tscn"
const COMPACT_MAP_PATH := "res://scenes/levels/yongchang_compact_graybox.tscn"
const FOLLOWER_SCENE = preload("res://scenes/actors/follower.tscn")

const INK := Color("e1e6dc")
const MUTED := Color("a7b2ab")
const PANEL := Color("27332f")
const ACCENT := Color("dbc796")

@onready var level: YongchangGraybox = $Level
@onready var player: CharacterBody2D = $Player
@onready var camera: Camera2D = $MapCamera
@onready var overlay: Control = $Interface/MapOverlay
@onready var session: GameSession = $GameSession
@onready var world_tint: CanvasModulate = $WorldTint
@onready var east_art: Node2D = $Level/EastArt
@onready var refuge_core: RefugeCore = $Level/RefugeCore

var show_routes: bool = false
var show_inference: bool = true
var show_grid: bool = false
var show_fields: bool = false
var preview_night: int = 1
var follow_player: bool = false
var view_title: String = "全堡与周边地形"
var view_subtitle: String = "上北下南  /  城址比例 757 × 449 m"
var selected_cell := Vector2i(-999, -999)
var theme_font: SystemFont
var tutorial_panel: Panel
var end_panel: Panel
var end_title: Label
var end_stats: Label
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
var network_button: Button
var gate_manager: GateManager
var scout_intel: ScoutIntel
var developer_route_preview: bool = false
var combat_debug_panel: CombatDebugPanel
var evacuation_manager: EvacuationManager
var evacuation_label: Label
var evacuation_villages_label: Label
var evacuation_hint: Label
var evacuation_panel: Panel
var selected_followers: Array[int] = [0, 1]
var guard_order_pending: bool = false
var order_buttons: Array[Button] = []
var order_status: Label
var _compact_player_position := Vector2.ZERO


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("b5b9b1"))
	theme_font = SystemFont.new()
	theme_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	player.position = level.get_marker("PlayerSpawn").global_position
	player.set("movement_bounds", level.map_bounds.grow(-8))
	# The debug mask must remain visible above the optional visual sample.
	level.get_node("TerrainMask").z_index = 5
	_build_interface()
	refuge_core.health_changed.connect(_on_refuge_health_changed)
	refuge_core.destroyed.connect(session.report_core_destroyed)
	_sync_layout_controls()
	session_panel.bind_session(session)
	session_panel.restart_requested.connect(_on_restart_requested)
	session.phase_changed.connect(_on_session_phase_changed)
	_on_session_phase_changed(session.phase, session.day)
	get_viewport().size_changed.connect(_on_resize)
	set_view(0)
	_setup_combat()
	_build_tutorial()
	_build_end_screen()
	_ensure_art_overlay()


## The run-outcome panel: shown once the session reaches FINISHED, on top of everything.
func _build_end_screen() -> void:
	var ui := get_node("Interface/ReviewUI") as Control
	end_panel = _panel(ui, "EndScreen", Rect2(400, 214, 480, 244),
		Color(0.12, 0.17, 0.14, 0.97))
	end_title = _label(end_panel, "EndTitle", "", Vector2(24, 22), 24, ACCENT)
	end_stats = _label(end_panel, "EndStats", "", Vector2(24, 64), 13, INK)
	end_stats.size = Vector2(432, 96)
	end_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var restart := Button.new()
	restart.name = "EndRestart"
	restart.text = "再开一局"
	restart.position = Vector2(24, 196)
	restart.size = Vector2(168, 30)
	restart.focus_mode = Control.FOCUS_NONE
	restart.add_theme_font_size_override("font_size", 13)
	restart.add_theme_color_override("font_color", Color("28352e"))
	restart.add_theme_stylebox_override("normal", _style(ACCENT))
	restart.add_theme_stylebox_override("hover", _style(Color("e8dab0")))
	restart.add_theme_stylebox_override("pressed", _style(Color("c9b47e")))
	restart.pressed.connect(_on_restart_requested)
	end_panel.add_child(restart)
	end_panel.visible = false


func _show_end_screen() -> void:
	var lost := session.failure_reason == GameSession.FAILURE_CORE_DESTROYED
	var rescued := evacuation_manager.rescued_count if is_instance_valid(evacuation_manager) else 0
	var lost_count := evacuation_manager.lost_count if is_instance_valid(evacuation_manager) else 0
	var goal: int = session.rules.rescue_goal
	if lost:
		end_title.text = "失守 · 宗祠避难院被毁"
		end_title.add_theme_color_override("font_color", Color("d06a4b"))
	elif rescued >= goal:
		end_title.text = "胜利 · 乡民已入堡"
		end_title.add_theme_color_override("font_color", ACCENT)
	else:
		end_title.text = "守城完成 · 接应不足"
		end_title.add_theme_color_override("font_color", Color("dbc796"))
	end_stats.text = "坚持到第 %d 夜结束。\n收容乡民 %d / %d 人 · 沿途损失 %d 人 · 目标 %d 人。\n点击“再开一局”，重新守护永昌堡。" % [
		session.day, rescued, session.rules.total_villagers, lost_count, goal]
	end_panel.visible = true


func _ensure_art_overlay() -> void:
	# The generated sprite art rides on the compact map as a standalone visual layer;
	# the graybox keeps owning collisions, routes, markers and the build mask.
	if level.layout_kind != "compact" or level.get_node_or_null("ArtOverlay") != null:
		return
	var packed := load("res://scenes/levels/yongchang_art_overlay.tscn") as PackedScene
	if packed == null:
		return
	var overlay := packed.instantiate() as Node2D
	overlay.name = "ArtOverlay"
	level.add_child(overlay)
	var villages := level.get_node_or_null("Villages")
	if villages != null:
		villages.visible = false
	var refuge_visuals := level.get_node_or_null("RefugeCore/Structures")
	if refuge_visuals != null:
		refuge_visuals.visible = false
	var fortifications := level.get_node_or_null("Fortifications")
	if fortifications != null:
		# Wall strips and bastion bodies come from the art overlay now.
		fortifications.visible = false


func _on_session_phase_changed(phase: int, day: int) -> void:
	match phase:
		GameSession.Phase.NIGHT: world_tint.color = Color(0.72, 0.78, 0.92)
		GameSession.Phase.DAWN: world_tint.color = Color(1.0, 0.95, 0.88)
		GameSession.Phase.FINISHED: _show_end_screen()
		_: world_tint.color = Color.WHITE
	night_preview.set_item_text(0, "跟随回合 · 第 %d 夜" % day)
	_on_preview_night_selected(night_preview.selected)


func _on_preview_night_selected(index: int) -> void:
	# Fixed previews are inspection only; they never advance the actual session.
	preview_night = session.day if index == 0 else index
	overlay.queue_redraw()


func set_developer_route_preview(enabled: bool) -> void:
	developer_route_preview = enabled
	if is_instance_valid(combat_debug_panel):
		combat_debug_panel.route_preview_check.set_pressed_no_signal(enabled)
	route_check.text = "开发路线预演  [R]" if enabled else "敌情 / 疏散路线  [R]"
	if not enabled:
		night_preview.select(0)
		_on_preview_night_selected(0)
	night_preview.disabled = not show_routes or not enabled
	overlay.queue_redraw()


## Ordinary daytime route visibility is earned by connected forward outposts.
func can_display_route(path: Path2D) -> bool:
	if developer_route_preview:
		return preview_night in path.get_meta("nights", [])
	var kind: String = path.get_meta("kind", "")
	if kind == "enemy":
		if not bool(path.get_meta("spawn_enabled", true)):
			return false
		if session.phase == GameSession.Phase.PREPARATION:
			return is_instance_valid(scout_intel) and scout_intel.can_preview_route(str(path.name))
		return session.day in path.get_meta("nights", [])
	return kind in ["villager", "refuge"] and session.day in path.get_meta("nights", [])


func _on_restart_requested() -> void:
	get_tree().reload_current_scene()


func _on_reference_toggled(enabled: bool) -> void:
	if is_instance_valid(wave):
		if enabled:
			_compact_player_position = player.global_position
		_set_combat_enabled(false)
	var path := REFERENCE_MAP_PATH if enabled else COMPACT_MAP_PATH
	var packed := load(path) as PackedScene
	var replacement := packed.instantiate() as YongchangGraybox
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
	level.add_child(east_art)
	if level.layout_kind == "compact":
		var fresh_core := level.get_refuge_core()
		level.remove_child(fresh_core)
		fresh_core.queue_free()
		refuge_core.reparent(level)
	refuge_core.visible = level.layout_kind == "compact"
	level.get_node("TerrainMask").z_index = 5
	level.set_mask_visible(show_grid)
	_ensure_art_overlay()
	player.set("movement_bounds", level.map_bounds.grow(-8))
	player.global_position = level.get_marker("PlayerSpawn").global_position if enabled \
		else _compact_player_position
	player.velocity = Vector2.ZERO
	selected_cell = Vector2i(-999, -999)
	_sync_layout_controls()
	set_view(current_view)
	if is_instance_valid(build_manager):
		build_manager.level = level
		scout_intel.set_level(level)
		if is_instance_valid(evacuation_manager):
			evacuation_manager.set_level(level)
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
	title_label.text = "永昌堡\n玩法灰盒" if compact else "永昌堡\n原比例参考"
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
	fields_check.tooltip_text = "固定驻军当前有效射界；R+F 同时开启可查看不出兵的侧射测试路线。"
	art_check.tooltip_text = "原比例参考模式可查看已有材质；紧凑布局暂用灰盒，不伸缩原美术。"


func _on_refuge_health_changed(_current: int, _maximum: int) -> void:
	refuge_core.modulate = Color("a77b6c") if refuge_core.is_destroyed else Color.WHITE
	_update_refuge_readout()
	overlay.queue_redraw()


func _update_refuge_readout() -> void:
	if level.layout_kind == "compact":
		metrics_label.text = "24 × 40 格堡城 · 8 × 10 格瓮城\n四村各 3 人 · 接应目标 8 人\n宗祠核心 %d / %d · 12 敌台" % [refuge_core.health, refuge_core.max_health]


func map_rect() -> Rect2:
	var size := get_viewport_rect().size
	return Rect2(292, 92, maxf(size.x - 316, 320), maxf(size.y - 350, 240))


func set_view(index: int) -> void:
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
		titles = ["永昌堡与四村灰盒", "东门 · 瓮城与两个近村", "北村 · 稻田与入堡田路", "南村 · 河埠与桥头接应", "宗祠避难院 · 最后防线",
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
	var screen_offset := map_rect().get_center() - get_viewport_rect().size * 0.5
	camera.position = point - screen_offset / camera.zoom.x
	camera.force_update_scroll()


func _process(delta: float) -> void:
	if follow_player:
		_center_on(player.global_position)
	var focus := get_viewport().gui_get_focus_owner()
	var editing_text := focus is LineEdit or focus is TextEdit
	var direction := Vector2.ZERO if editing_text else Vector2(
		Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	if direction != Vector2.ZERO:
		follow_player = false
		camera.position += direction * 460 * delta / camera.zoom.x
		camera.force_update_scroll()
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


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F2:
				if is_instance_valid(combat_debug_panel):
					combat_debug_panel.toggle_visibility()
			KEY_F1:
				_toggle_tutorial()
			KEY_1: set_view(0)
			KEY_2: set_view(1)
			KEY_3: set_view(2)
			KEY_4: set_view(3)
			KEY_5:
				if level.layout_kind == "compact": set_view(5)
			KEY_6:
				if level.layout_kind == "compact": set_view(6)
			KEY_7:
				if level.layout_kind == "compact": set_view(7)
			KEY_C:
				if level.layout_kind == "compact": set_view(4)
			KEY_R: route_check.button_pressed = not route_check.button_pressed
			KEY_I: inference_check.button_pressed = not inference_check.button_pressed
			KEY_G: grid_check.button_pressed = not grid_check.button_pressed
			KEY_H: reference_check.button_pressed = not reference_check.button_pressed
			KEY_F:
				if not fields_check.disabled:
					fields_check.button_pressed = not fields_check.button_pressed
			KEY_T:
				if not art_check.disabled:
					art_check.button_pressed = not art_check.button_pressed
			KEY_SPACE:
				follow_player = not follow_player
				if follow_player:
					camera.zoom = Vector2.ONE * 1.0
			KEY_HOME:
				player.position = level.get_marker("PlayerSpawn").global_position
				for follower in followers:
					follower.reset_following()
				set_view(1)
			KEY_Q: _select_followers(-1)
			KEY_V: _command_followers_follow()
			KEY_B: _prepare_guard_order()
			KEY_ESCAPE:
				guard_order_pending = false
				_select_build("")
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			is_dragging = event.pressed
		if not map_rect().has_point(event.position):
			return
		var world_position: Vector2 = get_canvas_transform().affine_inverse() * event.position
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor := get_global_mouse_position()
			var multiplier := 1.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.16
			camera.zoom = Vector2.ONE * clampf(camera.zoom.x * multiplier, 0.09, 1.8)
			camera.force_update_scroll()
			camera.position += anchor - get_global_mouse_position()
			camera.force_update_scroll()
			follow_player = false
		elif event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected_cell = level.world_to_cell(world_position)
			if level.layout_kind == "compact" and is_instance_valid(build_manager):
				if build_kind == "demolish":
					combat_hint.text = "拒马已拆除 · 通路恢复，不返还工料。" if build_manager.try_remove(selected_cell) \
						else "无法拆除：仅白天可拆我方拒马，请点击拒马所在格。"
				elif not build_kind.is_empty():
					var placed := build_manager.try_place(selected_cell, build_kind)
					if placed:
						var building: DefenseBuilding = build_manager.get_buildings()[-1]
						if build_kind == "barricade":
							combat_hint.text = "拒马已布置 · 敌军将停步拆障，也会挡住我军和乡民。白天可拆除。"
						else:
							combat_hint.text = "建造完成 · 传警已接通。" if building.is_connected \
								else "已建造但未接通：先从旗台逐段延伸信号塔，金线表示有效连接。"
					else:
						combat_hint.text = "无法建造：需白天、合法地块、未占用且工料足够。"
				else:
					if guard_order_pending:
						_command_followers_guard(world_position)
					elif not _select_follower_at(event.position, event.shift_pressed):
						player.attack_at(world_position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			if not build_kind.is_empty() or guard_order_pending:
				guard_order_pending = false
				_select_build("")
			elif player.get_global_transform_with_canvas().origin.distance_to(event.position) <= 18:
				_command_followers_follow()
			else:
				_command_followers_guard(world_position)
	if event is InputEventMouseMotion and is_dragging:
		camera.position -= event.relative / camera.zoom.x
		camera.force_update_scroll()
		follow_player = false


func _on_resize() -> void:
	set_view(current_view)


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
			"slope": "山麓", "ridge": "山脊", "wetland": "湿地", "bridge": "桥面", "reserved": "设施 / 集合预留", "outside": "图外"}
		detail_label.text = "地块 (%d, %d) · %s\n%s" % [cell.x, cell.y, names[level.terrain_at(cell)],
			"静态地形允许建造；还需系统检查占位、阶段与工料。" if level.is_buildable(cell) else "此格不可建造。道路、水面、城防与预留位已排除。"]
	if is_instance_valid(build_manager) and level.layout_kind == "compact":
		if not build_kind.is_empty():
			detail_label.text = placement_description(cell, build_kind)
			return
		for barricade in build_manager.get_barricades():
			var point := barricade.get_global_transform_with_canvas().origin
			if point.distance_to(mouse) <= 22:
				detail_label.text = "拒马木障 · 耐久 %d/%d\n阻挡双方通行；敌军会拆障，白天可选择拆除。" % [
					barricade.health, barricade.max_health]
				return
		for building in build_manager.get_defenses():
			var point := building.get_global_transform_with_canvas().origin
			if point.distance_to(mouse) <= 22:
				var label: String = {"signal":"信号塔", "outpost":"前沿哨站", "arrow":"箭塔"}[building.tower_kind]
				if building is PlatformBattery:
					label = building.display_name
				var status := "传警畅通" if building.is_connected else "断联 · 仅近距防守"
				if building.network_role == "relay":
					status = "已接通 · 向外中继 8 格" if building.is_connected \
						else "未接通 · 需距旗台或有效中继 8 格内"
				detail_label.text = "%s · %s\n%s" % [label, status,
					"仅传警，不射击；箭塔和敌台是接收终端。" if building.network_role == "relay" \
					else "当前射程 %.1f 格 · 每 %.2f 秒一箭" % [
						building.effective_range / 32.0, building.effective_interval]]
				if building.tower_kind == "outpost":
					detail_label.text = "%s · %s\n%s" % [label, status,
						scout_intel.get_outpost_status(building)]
				break


## Explain the preview using the same currently reachable sources as the BFS.
func placement_description(cell: Vector2i, kind: String) -> String:
	if kind == "demolish":
		return "拆除拒马 · 点击后移除，不返还工料。" if build_manager.can_remove(cell) \
			else "拆除拒马 · 此格无法拆除\n仅白天可拆我方拒马。"
	if kind == "barricade":
		return "拒马木障 · 可布置，3 工料 / 48 耐久\n阻挡双方，不需传警；不要封死乡民接应路。" if build_manager.can_place(cell, kind) \
			else "拒马木障 · 此格无法放置\n需白天空地或道路；门洞、桥水、预留位及占用处不可建。"
	var label: String = {"signal":"信号塔", "outpost":"前沿哨站", "arrow":"箭塔"}[kind]
	if not build_manager.can_place(cell, kind):
		return "%s · 此格无法放置\n需白天、合法空地、未占用且工料足够。" % label
	var position := level.cell_to_world(cell)
	var nearest := INF
	for source in build_manager.get_source_positions():
		nearest = minf(nearest, source.distance_to(position))
	var limit := BuildManager.TERMINAL_RANGE if kind == "arrow" else BuildManager.RELAY_RANGE
	if nearest <= limit:
		return "%s · 放置后接通\n最近有效源 %.1f 格 / 上限 %.0f 格。%s" % [
			label, nearest / 32.0, limit / 32.0,
			"城外侦察 12 格。" if kind == "outpost" else \
			("仅中继，不射击。" if kind == "signal" else "满射程 4 格。")]
	var note := "最近有效源 %.1f 格，超过 %.0f 格。" % [nearest / 32.0, limit / 32.0]
	if is_inf(nearest):
		note = "主源已毁，没有有效信号。"
	return "%s · 放置后断联\n%s 先从旗台逐段搭建中继。" % [label, note]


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
	_label(ui, "Version", "YONGCHANG / EASTERN FRONTIER 0.10", Vector2(24, 52), 10, MUTED)
	session_panel = SESSION_PANEL_SCENE.instantiate()
	ui.add_child(session_panel)
	session_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	session_panel.offset_left = 300
	session_panel.offset_right = -24
	session_panel.offset_top = 9
	session_panel.offset_bottom = 65
	title_label = _label(rail, "Title", "永昌堡\n玩法灰盒", Vector2(24, 22), 28, INK)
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
	route_check.tooltip_text = "白天须由城外有效哨站探明进攻路线；F2 可显式开启开发预演。"
	route_check.toggled.connect(func(value: bool): show_routes = value)
	night_preview = OptionButton.new()
	night_preview.name = "NightPreview"
	night_preview.position = Vector2(32, 400)
	night_preview.size = Vector2(210, 30)
	night_preview.add_item("跟随回合 · 第 1 夜")
	for text in ["第一夜 · 沿海侵扰", "第二夜 · 门外试探", "第三夜 · 东门主攻", "第四夜 · 双门与改道", "第五夜 · 多门分压"]:
		night_preview.add_item("预演：" + text)
	night_preview.selected = 0
	night_preview.focus_mode = Control.FOCUS_NONE
	night_preview.tooltip_text = "固定夜次需 F2 开启开发路线预演；普通模式按本夜哨站情报显示。"
	night_preview.item_selected.connect(_on_preview_night_selected)
	route_check.toggled.connect(func(value: bool): night_preview.disabled = not value or not developer_route_preview)
	night_preview.disabled = true
	rail.add_child(night_preview)
	grid_check = _checkbox(rail, "GridToggle", "地形 / 禁建格  [G]", Vector2(20, 434), false)
	grid_check.toggled.connect(func(value: bool): show_grid = value; level.set_mask_visible(value))
	fields_check = _checkbox(rail, "FieldsToggle", "侧射范围  [F]", Vector2(20, 470), false)
	fields_check.toggled.connect(func(value: bool): show_fields = value)
	reference_check = _checkbox(rail, "ReferenceToggle", "原比例参考  [H]", Vector2(20, 506), false)
	reference_check.toggled.connect(_on_reference_toggled)
	inference_check = _checkbox(rail, "InferenceToggle", "地貌推演  [I]", Vector2(20, 578), true)
	inference_check.toggled.connect(func(value: bool): show_inference = value)
	art_check = _checkbox(rail, "ArtToggle", "参考图材质  [T]", Vector2(20, 542), false)
	art_check.toggled.connect(func(value: bool): east_art.visible = value and level.layout_kind != "compact")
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
	status_label = _label(footer, "MapStatus", "", Vector2(20, 8), 11, ACCENT)
	_label(footer, "Controls", "WASD 巡查  ·  空格跟随  ·  Home 归位  ·  滚轮缩放  ·  中键拖移 / 方向键平移", Vector2(20, 29), 12, INK)
	var tutorial_button := Button.new()
	tutorial_button.name = "TutorialToggle"
	tutorial_button.text = "操作指南 [F1]"
	tutorial_button.position = Vector2(862, 15)
	tutorial_button.size = Vector2(126, 28)
	tutorial_button.focus_mode = Control.FOCUS_NONE
	tutorial_button.add_theme_font_size_override("font_size", 12)
	tutorial_button.add_theme_color_override("font_color", Color("28352e"))
	tutorial_button.pressed.connect(_toggle_tutorial)
	footer.add_child(tutorial_button)


## The operation tutorial shown for demos: built after the combat bar so it sits on top.
func _build_tutorial() -> void:
	var ui := get_node("Interface/ReviewUI") as Control
	tutorial_panel = _panel(ui, "Tutorial", Rect2(336, 96, 592, 596),
		Color(0.13, 0.18, 0.15, 0.97))
	_label(tutorial_panel, "TutorialTitle", "操作指南 · 烽火相望 demo", Vector2(18, 14), 20, ACCENT)
	_label(tutorial_panel, "TutorialSubtitle",
		"按顺序读完即可完整演示一夜；F1 或右下按钮随时开关。", Vector2(18, 44), 11, MUTED)
	var sections := [
		["巡查与镜头",
			"WASD 移动 · 空格跟随角色 · Home 归位 · 滚轮缩放 · 中键拖移 / 方向键平移\n数字 1–4 看全堡与四村，5–7 看前沿，C 看避难院。"],
		["白天布防（箭塔 5 · 信号塔 3 · 哨站 4 · 拒马 3）",
			"底部按钮选建筑，绿格左键放置，红格不能放；右键 / Esc / “取消”退出。\n普通塔不可建在道路，拒马可堵路；桥面、水面、城防与保留区禁建。"],
		["传警与情报",
			"义军旗台是主源，信号塔 / 哨站为中继（8 格），箭塔与驻军为终端（6 格）。\n按住 Tab 看连线；断联射程减半、攻速 30%。白天按 R 只显示哨站探明的路线。"],
		["随从指令",
			"左键点选 · Shift 加选 · Q 全选 · 右键地面 = 前往驻守 · 右键随从或 V = 跟随\n· B 点选驻守。随从会真实绕开门、拒马与地形。"],
		["夜间守备",
			"顶部“开始夜晚”开夜。左键射击；城门遇袭自动关闭，乡民到门时短暂安全通行。\n本夜出生结束且存活红球清零才进黎明；破门后续路，勿让敌军围门。"],
		["接应与结算",
			"白天乡民村内劳作，不可接应；夜间将士近村口 3 格带人出屋随队。\n乡民走到宗祠床位才算收容；接应满 8 人为胜，核心 100 耐久归零即失守。"],
		["调试与重开",
			"F2 调参（血量 / 无限工料）· G 禁建格 · F 射界 · R 路线预演 · I 推演范围\n· H 原比例参考。“重置整局”随时重开；完整说明见 docs/COMBAT_PROTOTYPE.md。"],
	]
	var y := 72.0
	for section: Array in sections:
		_label(tutorial_panel, "TutorialHead%d" % y, str(section[0]), Vector2(18, y), 13, ACCENT)
		var body := _label(tutorial_panel, "TutorialBody%d" % y, str(section[1]),
			Vector2(18, y + 21), 12, INK)
		body.size = Vector2(556, 42)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		y += 68.0
	var close_button := Button.new()
	close_button.name = "TutorialClose"
	close_button.text = "开始巡查 [F1]"
	close_button.position = Vector2(18, 554)
	close_button.size = Vector2(168, 30)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.add_theme_font_size_override("font_size", 13)
	close_button.add_theme_color_override("font_color", Color("28352e"))
	close_button.add_theme_stylebox_override("normal", _style(ACCENT))
	close_button.add_theme_stylebox_override("hover", _style(Color("e8dab0")))
	close_button.add_theme_stylebox_override("pressed", _style(Color("c9b47e")))
	close_button.pressed.connect(_toggle_tutorial)
	tutorial_panel.add_child(close_button)


func _toggle_tutorial() -> void:
	tutorial_panel.visible = not tutorial_panel.visible


func _setup_combat() -> void:
	combat_world = Node2D.new()
	combat_world.name = "CombatWorld"
	add_child(combat_world)
	wave = WaveManager.new()
	wave.name = "WaveManager"
	add_child(wave)
	wave.bind(session, level, refuge_core, combat_world)
	build_manager = BuildManager.new()
	build_manager.name = "BuildManager"
	add_child(build_manager)
	build_manager.bind(session, level, refuge_core, wave, combat_world)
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
	# Real waves own clear reports. Keep the legacy developer method for isolated checks.
	session_panel.clear_button.hide()
	var panel := _panel($Interface/ReviewUI, "CombatPanel", Rect2(), PANEL)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 292
	panel.offset_right = -24
	panel.offset_top = -246
	panel.offset_bottom = -58
	combat_label = _label(panel, "CombatStatus", "", Vector2(14, 8), 13, ACCENT)
	var names := ["ArrowBuild", "SignalBuild", "CancelBuild", "NetworkView", "OutpostBuild", "DeveloperSettings",
		"BarricadeBuild", "BarricadeRemove"]
	var texts := ["箭塔 · 5 工料", "信号塔 · 3 工料", "取消 / 攻击", "查看传警 [Tab]", "哨站 · 4 工料", "开发调参 [F2]",
		"拒马 · 3 工料", "拆除拒马"]
	var slots := [0, 1, 7, 4, 2, 5, 3, 6]
	for index in range(names.size()):
		var button := Button.new()
		button.name = names[index]
		button.text = texts[index]
		var slot: int = slots[index]
		button.position = Vector2(14 + (slot % 4) * 218, 34 + floori(slot / 4.0) * 36)
		button.size = Vector2(210, 30)
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = index != 2
		panel.add_child(button)
		build_buttons.append(button)
	build_buttons[0].pressed.connect(_select_build.bind("arrow"))
	build_buttons[1].pressed.connect(_select_build.bind("signal"))
	build_buttons[2].pressed.connect(_select_build.bind(""))
	build_buttons[4].pressed.connect(_select_build.bind("outpost"))
	build_buttons[6].pressed.connect(_select_build.bind("barricade"))
	build_buttons[7].pressed.connect(_select_build.bind("demolish"))
	_setup_follower_orders(panel)
	network_button = build_buttons[3]
	combat_debug_panel = CombatDebugPanel.new()
	combat_debug_panel.name = "CombatDebugPanel"
	$Interface/ReviewUI.add_child(combat_debug_panel)
	combat_debug_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	combat_debug_panel.offset_left = -404
	combat_debug_panel.offset_right = -24
	combat_debug_panel.offset_top = 158
	combat_debug_panel.offset_bottom = 542
	combat_debug_panel.bind(session, wave, player as PlayerController)
	combat_debug_panel.route_preview_toggled.connect(set_developer_route_preview)
	build_buttons[5].pressed.connect(combat_debug_panel.toggle_visibility)
	combat_debug_panel.visibility_changed.connect(func():
		build_buttons[5].set_pressed_no_signal(combat_debug_panel.visible))
	combat_hint = _label(panel, "CombatHint", "白天选建筑后点击地块；拒马可堵道路。夜晚左键射击，随从自动作战。",
		Vector2(14, 148), 12, INK)
	session.phase_changed.connect(_on_combat_phase_changed)
	_setup_evacuation()
	_refresh_combat_status()


func _setup_follower_orders(panel: Control) -> void:
	var names := ["SelectAllFollowers", "SelectFollower1", "SelectFollower2", "FollowOrder", "GuardOrder"]
	var texts := ["全选 [Q]", "随从 1", "随从 2", "跟随玩家 [V]", "驻守点选 [B]"]
	var positions := [14, 110, 274, 438, 610]
	var widths := [88, 156, 156, 164, 164]
	for index in range(names.size()):
		var button := Button.new()
		button.name = names[index]
		button.text = texts[index]
		button.position = Vector2(positions[index], 106)
		button.size = Vector2(widths[index], 30)
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = index < 3 or index == 4
		panel.add_child(button)
		order_buttons.append(button)
	order_buttons[0].pressed.connect(_select_followers.bind(-1))
	order_buttons[1].pressed.connect(_select_followers.bind(0))
	order_buttons[2].pressed.connect(_select_followers.bind(1))
	order_buttons[3].pressed.connect(_command_followers_follow)
	order_buttons[4].pressed.connect(_prepare_guard_order)
	order_status = _label(panel, "OrderStatus", "", Vector2(790, 114), 11, ACCENT)


func _orders_enabled() -> bool:
	return level.layout_kind == "compact" and session.phase != GameSession.Phase.FINISHED


func _select_followers(index: int) -> void:
	if not _orders_enabled():
		return
	selected_followers.clear()
	if index < 0:
		for slot in range(followers.size()):
			if not followers[slot].is_dead:
				selected_followers.append(slot)
	elif index < followers.size() and not followers[index].is_dead:
		selected_followers.append(index)
	_refresh_follower_orders()


func _select_follower_at(screen_point: Vector2, additive: bool) -> bool:
	var nearest := -1
	var distance := 16.0
	for index in range(followers.size()):
		if followers[index].is_dead:
			continue
		var point := followers[index].get_global_transform_with_canvas().origin
		var candidate := point.distance_to(screen_point)
		if candidate <= distance:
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
	if not _orders_enabled():
		return
	_select_build("")
	guard_order_pending = true
	combat_hint.text = "点击地图上的可达位置驻守；到位后自动防守。右键 / Esc 取消点选。"
	_refresh_follower_orders()


func _command_followers_guard(world_point: Vector2) -> void:
	if not _orders_enabled():
		return
	guard_order_pending = false
	var accepted := 0
	for index in selected_followers:
		if followers[index].command_guard(world_point):
			accepted += 1
	combat_hint.text = "%d 名随从前往驻守，其他随从保留原指令。" % accepted if accepted > 0 \
		else "无法驻守：请选中存活随从，并指定可达地面；门、水、墙和拒马会阻断通路。"
	_refresh_follower_orders()


func _refresh_follower_orders() -> void:
	if order_buttons.size() < 5:
		return
	var enabled := _orders_enabled()
	for button in order_buttons:
		button.disabled = not enabled
	order_buttons[0].set_pressed_no_signal(selected_followers.size() == followers.size())
	for index in range(followers.size()):
		var follower := followers[index]
		var status := "倒地" if follower.is_dead else "跟随"
		if not follower.is_dead and follower.order_mode == Follower.OrderMode.GUARD:
			status = "驻守" if follower.has_reached_guard_position else "前往驻守"
		order_buttons[index + 1].text = "随从 %d · %s" % [index + 1, status]
		order_buttons[index + 1].set_pressed_no_signal(index in selected_followers)
	order_buttons[4].set_pressed_no_signal(guard_order_pending)
	order_status.text = "选中 %d 人" % selected_followers.size()


func _setup_evacuation() -> void:
	var ui := $Interface/ReviewUI as Control
	evacuation_panel = _panel(ui, "EvacuationPanel", Rect2(), PANEL)
	evacuation_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	evacuation_panel.offset_left = -330
	evacuation_panel.offset_right = -24
	evacuation_panel.offset_top = 224
	evacuation_panel.offset_bottom = 448
	_label(evacuation_panel, "Heading", "乡民接应 · 四村十二人", Vector2(14, 10), 14, ACCENT)
	evacuation_label = _label(evacuation_panel, "EvacuationCounts", "", Vector2(14, 36), 12, INK)
	evacuation_label.size = Vector2(278, 58)
	evacuation_villages_label = _label(evacuation_panel, "Villages", "", Vector2(14, 100), 11, INK)
	evacuation_villages_label.size = Vector2(278, 76)
	evacuation_hint = _label(evacuation_panel, "EvacuationHint",
		"白天乡民在村内劳作，不能接应。\n夜间将士近村口 3 格带往宗祠。",
		Vector2(14, 182), 11, ACCENT)
	evacuation_hint.size = Vector2(278, 34)
	ui.move_child(combat_debug_panel, ui.get_child_count() - 1)
	evacuation_manager = EvacuationManager.new()
	evacuation_manager.name = "EvacuationManager"
	add_child(evacuation_manager)
	evacuation_manager.bind(session, level, build_manager, gate_manager,
		player, followers, combat_world)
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
	evacuation_panel.visible = level.layout_kind == "compact"
	if session.phase == GameSession.Phase.FINISHED:
		evacuation_hint.text = "本局已结束 · 宗祠收容 %d 人，仍未抵达 %d 人。" % [
			counts.rescued, counts.total - counts.rescued - counts.lost]
	elif session.phase == GameSession.Phase.NIGHT:
		evacuation_hint.text = "夜间将士近村口 3 格叫出乡民并带队。\n带到宗祠收容；倒地领队可由其他将士接手。"
	else:
		evacuation_hint.text = "白天乡民在村内劳作，不能接应。\n夜间将士近村口 3 格带往宗祠。"


func _select_build(kind: String) -> void:
	build_kind = kind
	guard_order_pending = false
	if build_buttons.is_empty():
		return
	build_buttons[0].set_pressed_no_signal(kind == "arrow")
	build_buttons[1].set_pressed_no_signal(kind == "signal")
	build_buttons[4].set_pressed_no_signal(kind == "outpost")
	build_buttons[6].set_pressed_no_signal(kind == "barricade")
	build_buttons[7].set_pressed_no_signal(kind == "demolish")
	if kind.is_empty():
		combat_hint.text = "左键射击 / 点选随从 · Shift 多选 · 右键地面驻守 / 玩家跟随 · Q 全选 · V 跟随 · B 驻守"
	elif kind == "barricade":
		combat_hint.text = "拒马：3 工料 / 48 耐久，堵路但不攻击、不传警。也挡我方，白天可拆除。右键取消。"
	elif kind == "demolish":
		combat_hint.text = "点击我方拒马所在格拆除，不返还工料。仅白天可用，右键取消。"
	else:
		network_button.set_pressed_no_signal(true)
		combat_hint.text = "信号塔：8 格接力；箭塔 / 敌台：距有效源 6 格内恢复满射程与攻速。右键取消。"
		if kind == "outpost":
			combat_hint.text = "前沿哨站：放在城外、接通传警，侦察 12 格内的本夜城外进攻线。右键取消。"


func _on_combat_phase_changed(_phase: int, _day: int) -> void:
	_select_build("")
	_refresh_combat_status()


func _set_combat_enabled(enabled: bool) -> void:
	wave.set_simulation_enabled(enabled)
	build_manager.set_simulation_enabled(enabled)
	gate_manager.set_simulation_enabled(enabled)
	scout_intel.set_simulation_enabled(enabled)
	if is_instance_valid(evacuation_manager):
		evacuation_manager.set_simulation_enabled(enabled)
	player.set_simulation_enabled(enabled)
	combat_world.visible = enabled
	for follower in followers:
		follower.set_simulation_enabled(enabled)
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
	combat_label.text = "敌 %d / 待出 %d · 玩家 %d/%d · 驻军 %d/%d 通 · 闭门 %d/%d · 情报 %d 路 · 核心 %d/%d" % [
		wave.living_count, wave.pending_count, player.health, player.max_health,
		connected_platforms, build_manager.get_platform_batteries().size(), closed_gates,
		gate_manager.get_gates().size(),
		scout_intel.get_revealed_route_ids().size(), refuge_core.health, refuge_core.max_health]
	if player.is_dead:
		combat_hint.text = "玩家已倒地，无法移动或射击；开发阶段可按 F2 补满 / 起身。"
	_refresh_evacuation_status()
	_refresh_follower_orders()
	for index in [0, 1, 4, 6, 7]:
		build_buttons[index].disabled = not enabled or session.phase != GameSession.Phase.PREPARATION
	if not enabled:
		combat_label.text = "原比例参考中 · 战斗与出阵已冻结，按 H 返回继续"
		session_panel.next_button.disabled = true
	else:
		session_panel.next_button.disabled = session.phase not in [
			GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]


func _checkbox(parent: Control, node_name: String, text: String, pos: Vector2, enabled: bool) -> CheckBox:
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


func _label(parent: Control, node_name: String, text: String, pos: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.position = pos
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _panel(parent: Control, node_name: String, rect: Rect2, color: Color, full_width: bool = false) -> Panel:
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
