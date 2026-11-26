extends Node2D
## Map review plus shared M0 session controls. Waves and combat are not simulated.

const SESSION_PANEL_SCENE = preload("res://scenes/dev/session_debug_panel.tscn")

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

var show_routes: bool = false
var show_inference: bool = true
var show_grid: bool = false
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
var grid_check: CheckBox
var inspection_timer: float = 0.0
var is_dragging: bool = false
var view_buttons: Array[Button] = []
var current_view: int = 0
var session_panel: SessionDebugPanel
var night_preview: OptionButton


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("b5b9b1"))
	theme_font = SystemFont.new()
	theme_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	player.position = level.get_marker("PlayerSpawn").global_position
	_build_interface()
	session_panel.bind_session(session)
	session_panel.restart_requested.connect(_on_restart_requested)
	session.phase_changed.connect(_on_session_phase_changed)
	_on_session_phase_changed(session.phase, session.day)
	get_viewport().size_changed.connect(_on_resize)
	set_view(0)


func _on_session_phase_changed(phase: int, day: int) -> void:
	match phase:
		GameSession.Phase.NIGHT: world_tint.color = Color(0.72, 0.78, 0.92)
		GameSession.Phase.DAWN: world_tint.color = Color(1.0, 0.95, 0.88)
		_: world_tint.color = Color.WHITE
	night_preview.set_item_text(0, "跟随回合 · 第 %d 夜" % day)
	_on_preview_night_selected(night_preview.selected)


func _on_preview_night_selected(index: int) -> void:
	# Fixed previews are inspection only; they never advance the actual session.
	preview_night = session.day if index == 0 else index
	overlay.queue_redraw()


func _on_restart_requested() -> void:
	get_tree().reload_current_scene()


func map_rect() -> Rect2:
	var size := get_viewport_rect().size
	return Rect2(292, 92, maxf(size.x - 316, 320), maxf(size.y - 154, 240))


func set_view(index: int) -> void:
	current_view = index
	follow_player = false
	var areas := [Rect2(-1540, -660, 5344, 4360), Rect2(1300, 1230, 1240, 820),
		Rect2(320, -340, 1240, 800), Rect2(-1380, 460, 1800, 2360)]
	var titles := ["全堡与周边地形", "东门 · 瓮城与桥头", "北门 · 双河水门", "西侧 · 山麓与出耕通道"]
	var subtitles := ["上北下南  /  城址比例 757 × 449 m", "双门折线瓶颈  /  瓮城尺寸与外门朝向暂定",
		"两条内河贯穿南北  /  水闸阻挡陆上通行", "西高东低的区域假设  /  两处小门位置暂定"]
	view_title = titles[index]
	view_subtitle = subtitles[index]
	var area: Rect2 = areas[index]
	var frame := map_rect()
	var amount := minf(frame.size.x / area.size.x, frame.size.y / area.size.y)
	camera.zoom = Vector2.ONE * amount
	_center_on(area.get_center())
	for i in view_buttons.size():
		view_buttons[i].button_pressed = i == index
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
	var direction := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	if direction != Vector2.ZERO:
		follow_player = false
		camera.position += direction * 460 * delta / camera.zoom.x
		camera.force_update_scroll()
	inspection_timer += delta
	if inspection_timer > 0.12:
		inspection_timer = 0.0
		_update_inspection()
	overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: set_view(0)
			KEY_2: set_view(1)
			KEY_3: set_view(2)
			KEY_4: set_view(3)
			KEY_R: route_check.button_pressed = not route_check.button_pressed
			KEY_I: inference_check.button_pressed = not inference_check.button_pressed
			KEY_G: grid_check.button_pressed = not grid_check.button_pressed
			KEY_SPACE:
				follow_player = not follow_player
				if follow_player:
					camera.zoom = Vector2.ONE * 1.0
			KEY_HOME:
				player.position = level.get_marker("PlayerSpawn").global_position
				set_view(1)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			is_dragging = event.pressed
		if not map_rect().has_point(event.position):
			return
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor := get_global_mouse_position()
			var multiplier := 1.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.16
			camera.zoom = Vector2.ONE * clampf(camera.zoom.x * multiplier, 0.09, 1.8)
			camera.force_update_scroll()
			camera.position += anchor - get_global_mouse_position()
			camera.force_update_scroll()
			follow_player = false
		elif event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected_cell = level.world_to_cell(get_global_mouse_position())
	if event is InputEventMouseMotion and is_dragging:
		camera.position -= event.relative / camera.zoom.x
		camera.force_update_scroll()
		follow_player = false


func _on_resize() -> void:
	set_view(current_view)


func _update_inspection() -> void:
	var mouse := get_viewport().get_mouse_position()
	var cell := level.world_to_cell(get_global_mouse_position())
	status_label.text = "32 格 / 8 m    缩放 %d%%    巡查 %s" % [roundi(camera.zoom.x * 100),
		"跟随中" if follow_player else "自由视角"]
	if not map_rect().has_point(mouse):
		return
	var nearest: Marker2D = null
	var distance: float = 28.0
	for child in level.get_node("Markers").get_children():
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
			"slope": "山麓", "ridge": "山脊", "wetland": "湿地", "bridge": "桥面", "reserved": "中枢预留", "outside": "图外"}
		detail_label.text = "地块 (%d, %d) · %s\n%s" % [cell.x, cell.y, names[level.terrain_at(cell)],
			"静态地形允许建造；还需系统检查占位、阶段与工料。" if level.is_buildable(cell) else "此格不可建造。道路、水面、城防与预留位已排除。"]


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
	_label(ui, "Version", "YONGCHANG / 1560 / GRAYBOX 0.1", Vector2(24, 52), 10, MUTED)
	session_panel = SESSION_PANEL_SCENE.instantiate()
	ui.add_child(session_panel)
	session_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	session_panel.offset_left = 300
	session_panel.offset_right = -24
	session_panel.offset_top = 9
	session_panel.offset_bottom = 65
	_label(rail, "Title", "永昌堡\n地形灰盒", Vector2(24, 22), 28, INK)
	_label(rail, "Metrics", "757 × 449 m  ·  12 敌台\n4 城门  /  4 水门  /  2 出耕小门", Vector2(24, 112), 13, MUTED)
	_label(rail, "ViewsHeading", "查看区域", Vector2(24, 174), 12, ACCENT)
	for i in range(4):
		var button := Button.new()
		button.name = "View" + str(i + 1)
		button.text = ["1   全堡与周边地形", "2   东门与瓮城", "3   北门与水门", "4   西侧与出耕通道"][i]
		button.position = Vector2(20, 201 + 36 * i)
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
	route_check = _checkbox(rail, "RoutesToggle", "路线预演  [R]", Vector2(20, 356), false)
	route_check.toggled.connect(func(value: bool): show_routes = value)
	night_preview = OptionButton.new()
	night_preview.name = "NightPreview"
	night_preview.position = Vector2(32, 394)
	night_preview.size = Vector2(210, 30)
	night_preview.add_item("跟随回合 · 第 1 夜")
	for text in ["第一夜 · 沿海侵扰", "第二夜 · 门外试探", "第三夜 · 东门主攻", "第四夜 · 双门与改道", "第五夜 · 多门分压"]:
		night_preview.add_item("预演：" + text)
	night_preview.selected = 0
	night_preview.focus_mode = Control.FOCUS_NONE
	night_preview.tooltip_text = "跟随回合使用当前日数；固定预演只查看路线，不会改变日数、工料或昼夜阶段。"
	night_preview.item_selected.connect(_on_preview_night_selected)
	route_check.toggled.connect(func(value: bool): night_preview.disabled = not value)
	night_preview.disabled = true
	rail.add_child(night_preview)
	grid_check = _checkbox(rail, "GridToggle", "地形 / 禁建格  [G]", Vector2(20, 434), false)
	grid_check.toggled.connect(func(value: bool): show_grid = value; level.set_mask_visible(value))
	inference_check = _checkbox(rail, "InferenceToggle", "推演范围  [I]", Vector2(20, 470), true)
	inference_check.toggled.connect(func(value: bool): show_inference = value)
	_label(rail, "Legend", "城防 / 内河  结构有据，位置示意\n外围地形  推演，虚线示意\n红 攻势    绿 乡民    黄 改道", Vector2(24, 523), 12, MUTED)
	_label(rail, "Disclaimer", "外围建筑已省略 · 海岸线未定\n路线为设计预览，不含战斗", Vector2(24, 594), 12, ACCENT)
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
