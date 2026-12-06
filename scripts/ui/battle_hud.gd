class_name BattleHud
extends Control
## Presentation and placement only; existing controls retain their run-owned callbacks.

const INK := Color("e1e6dc")
const MUTED := Color("a8b4a5")
const GOLD := Color("dbc796")
const PANEL := Color("27332f")
const STONE := Color("344239")
const BUILD_ACTIONS: Array[String] = ["arrow", "signal", "tiger", "barricade", "barracks"]
const AUXILIARY_ACTIONS: Array[String] = ["cancel", "demolish", "network"]
const NARROW_VIEWPORT_WIDTH: float = 1100.0
const STANDARD_HUD_HEIGHT: float = 220.0
const NARROW_HUD_HEIGHT: float = 240.0
const BUILD_TEXTURES := {
	"arrow": preload("res://assets/art/ui/yongchang_ui_01/building_arrow.png"),
	"signal": preload("res://assets/art/ui/yongchang_ui_01/building_signal.png"),
	"tiger": preload("res://assets/art/ui/yongchang_ui_01/building_tiger.png"),
	"barricade": preload("res://assets/art/ui/yongchang_ui_01/building_barricade.png"),
	"barracks": preload("res://assets/art/ui/yongchang_ui_01/building_barracks.png"),
}


var view_toggle_button: Button
var view_drawer: Control
var info_panel: Panel
var phase_button: Button
var refuge_button: Button
var upgrade_button: Button
var focus_button: Button
var offscreen_warning: OffscreenEnemyWarning

var _lab: Node2D
var _background: Panel
var _phase_controls: Control
var _phase_status: Control
var _phase_label: Label
var _materials_label: Label
var _build_area: Control
var _order_area: Control
var _brand: Label
var _build_heading: Label
var _selected_summary: Label
var _inspection: Label
var _population: Label
var _health: Label
var _threat_summary: Label
var _view_summary: Label
var _drawer_title: Label
var _drawer_close: Button
var _drawer_restart: Button
var _drawer_nodes: Array[Control] = []
var _drawer_open: bool = false


func bind(lab: Node2D) -> void:
	_lab = lab
	name = "BattleHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ui := get_parent() as Control
	ui.move_child(self, 0)
	for node_name in ["TopBar", "Brand", "Version", "ViewTitle", "InspectionPanel"]:
		var old := ui.get_node_or_null(node_name) as Control
		if old != null:
			old.hide()
	_lab.combat_label.hide()
	_lab.evacuation_panel.hide()
	ui.get_node("CombatPanel").hide()
	_background = _panel(self, "BottomPanel", PANEL)
	_background.show_behind_parent = true
	_brand = _label(self, "FortressTitle", "永昌堡  /  城防调度", 12, GOLD)
	_build_heading = _label(self, "BuildHeading", "营 造", 12, GOLD)
	_build_area = Control.new()
	_build_area.name = "Buildings"
	_build_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_build_area)
	_order_area = Control.new()
	_order_area.name = "UnitOrders"
	_order_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_order_area)
	info_panel = _panel(self, "BattleInformation", STONE)
	info_panel.clip_contents = true
	_label(info_panel, "Heading", "战 场  /  接 应", 12, GOLD).position = Vector2(12, 10)
	_threat_summary = _label(info_panel, "ThreatSummary", "", 11, GOLD)
	_selected_summary = _label(info_panel, "Selection", "", 12, INK)
	_inspection = _label(info_panel, "Inspection", "", 11, MUTED)
	_inspection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspection.max_lines_visible = 3
	_population = _label(info_panel, "Reception", "", 12, GOLD)
	refuge_button = Button.new()
	refuge_button.name = "RefugeOrders"
	refuge_button.text = "宗祠 [Z]"
	add_child(refuge_button)
	_style_button(refuge_button, 11)
	refuge_button.pressed.connect(_lab.select_refuge)
	upgrade_button = Button.new()
	upgrade_button.name = "UpgradeStructure"
	info_panel.add_child(upgrade_button)
	_style_button(upgrade_button, 11)
	upgrade_button.pressed.connect(_lab.upgrade_selected_structure)
	focus_button = Button.new()
	focus_button.name = "FocusFire"
	info_panel.add_child(focus_button)
	_style_button(focus_button, 11)
	focus_button.pressed.connect(_lab.prepare_focus_order)
	_health = _label(self, "Health", "", 11, MUTED)
	_view_summary = _label(self, "ViewSummary", "", 11, MUTED)
	if _lab.developer_tools_enabled:
		_adapt_session_panel()
	else:
		_build_player_phase_controls()
	_style_button(phase_button, 13, true)
	_phase_label.add_theme_font_size_override("font_size", 12)
	_phase_label.clip_text = true
	_materials_label.add_theme_font_size_override("font_size", 24)
	_materials_label.clip_text = true
	_adapt_buildings()
	_adapt_orders()
	_adapt_footer(ui)
	_adapt_view_drawer(ui)
	offscreen_warning = OffscreenEnemyWarning.new()
	add_child(offscreen_warning)
	offscreen_warning.bind(_lab)
	_lab.session.materials_changed.connect(_on_materials_changed)
	_lab.session.materials_mode_changed.connect(_on_materials_mode_changed)
	resized.connect(layout_hud)
	layout_hud()
	refresh()


func hud_height() -> float:
	return NARROW_HUD_HEIGHT if get_viewport_rect().size.x < NARROW_VIEWPORT_WIDTH \
		else STANDARD_HUD_HEIGHT


func get_input_blockers() -> Array[Control]:
	var result: Array[Control] = []
	if is_instance_valid(_background):
		result.append(_background)
	if is_instance_valid(view_drawer):
		result.append(view_drawer)
	if is_instance_valid(_lab) and is_instance_valid(_lab.combat_debug_panel):
		result.append(_lab.combat_debug_panel)
	return result


func layout_hud() -> void:
	if not is_instance_valid(_lab) or not is_instance_valid(_background):
		return
	var viewport := get_viewport_rect().size
	var narrow := viewport.x < NARROW_VIEWPORT_WIDTH
	var height := hud_height()
	var top := viewport.y - height
	var left := 148.0 if narrow else 192.0
	var middle_x := left + 36.0
	var right_width := 222.0 if narrow else 292.0
	var right_x := viewport.x - right_width - 16.0
	var middle_width := right_x - middle_x - 18.0
	_place(_background, Rect2(0, top, viewport.x, height))
	_place(_brand, Rect2(16, top + 12, left, 18))
	_place(_phase_controls, Rect2(16, top + 36, left, 124))
	_place(_phase_status, Rect2(0, 0, left, 64))
	_place(phase_button, Rect2(0, 72, left, 44))
	_place(_health, Rect2(16, top + 156, left, 34))
	_place(_build_heading, Rect2(middle_x, top + 12, 100, 18))
	_place(_build_area, Rect2(middle_x, top + 36, middle_width, 78))
	var card_width := (middle_width - 24.0) / 5.0
	for slot in range(BUILD_ACTIONS.size()):
		_place(_lab.get_build_control(BUILD_ACTIONS[slot]),
			Rect2(slot * (card_width + 6.0), 0, card_width, 78))
	_place(_order_area, Rect2(middle_x, top + 126, middle_width, 30))
	var order_width := (middle_width - 30.0) / 7.0
	var orders: Array[Control] = [_lab.order_buttons[0], _lab.order_buttons[1],
		_lab.order_buttons[2], _lab.garrison_button, _lab.order_buttons[3],
		_lab.order_buttons[4], _lab.order_buttons[5]]
	for slot in range(orders.size()):
		_place(orders[slot], Rect2(slot * (order_width + 5.0), 0, order_width, 30))
	var auxiliary_y := top + 166.0
	var auxiliary_width := 78.0 if narrow else 96.0
	for slot in range(AUXILIARY_ACTIONS.size()):
		_place(_lab.get_build_control(AUXILIARY_ACTIONS[slot]),
			Rect2(middle_x + slot * (auxiliary_width + 5.0), auxiliary_y, auxiliary_width, 26))
	_place(refuge_button, Rect2(middle_x + 3 * (auxiliary_width + 5.0), auxiliary_y, auxiliary_width, 26))
	_place(_view_summary, Rect2(middle_x + 4 * (auxiliary_width + 5.0), auxiliary_y + 4,
		maxf(0, middle_width - 4 * (auxiliary_width + 5.0)), 20))
	_place(info_panel, Rect2(right_x, top + 12, right_width, height - 52))
	_place(info_panel.get_node("Heading"), Rect2(12, 10, 108, 18))
	_place(_threat_summary, Rect2(124, 10, right_width - 136, 18))
	_place(_selected_summary, Rect2(12, 34, right_width - 24, 20))
	_place(_inspection, Rect2(12, 60, right_width - 24, 45))
	_place(_population, Rect2(12, 115, right_width - 24, height - 174))
	var action_width := (right_width - 30.0) * 0.5
	_place(upgrade_button, Rect2(12, 118, action_width, 30))
	_place(focus_button, Rect2(18 + action_width, 118, action_width, 30))
	_layout_footer(viewport, top + height - 30)
	_layout_drawer(viewport, top)
	if _lab.ui_hidden:
		_drawer_open = false
	view_drawer.visible = _drawer_open and not _lab.ui_hidden
	view_toggle_button.set_pressed_no_signal(_drawer_open)
	queue_redraw()


func refresh() -> void:
	if not is_instance_valid(_lab) or not is_instance_valid(_population):
		return
	var session: GameSession = _lab.session
	if not _lab.developer_tools_enabled:
		_refresh_player_phase(session)
	if session.phase == GameSession.Phase.NIGHT:
		phase_button.text = "夜间守备中"
	_materials_label.text = "工料 ∞" if session.unlimited_materials else "工料 %d" % session.materials
	_materials_label.tooltip_text = "工料储备 %d" % session.materials
	_health.text = "玩家  %d/%d\n宗祠  %d/%d" % [_lab.player.health, _lab.player.max_health,
		_lab.refuge_core.health, _lab.refuge_core.max_health]
	_selected_summary.text = str(_lab.order_status.text).replace("\n", "  ·  ")
	_selected_summary.tooltip_text = _lab.order_status.tooltip_text
	_inspection.text = _lab.detail_label.text
	var build_names := {"arrow": "箭塔", "signal": "信号塔", "tiger": "虎蹲炮",
		"barricade": "拒马", "barracks": "兵营", "demolish": "拆除建筑"}
	if not _lab.build_kind.is_empty():
		_selected_summary.text = "营造  /  %s" % build_names.get(_lab.build_kind, _lab.build_kind)
		_inspection.text = _lab.combat_hint.text
	info_panel.tooltip_text = _lab.evacuation_villages_label.text + "\n" + _lab.evacuation_hint.text
	var counts: Dictionary = _lab.evacuation_manager.get_counts()
	if session.phase == GameSession.Phase.PREPARATION:
		var composition: Dictionary = _lab.wave.get_night_enemy_composition(session.day)
		_threat_summary.text = "本夜 %d 人" % int(composition.get("total", 0))
	else:
		_threat_summary.text = "敌%d · 待%d" % [_lab.wave.living_count, _lab.wave.pending_count]
	_population.text = "收容 %d/%d  ·  目标%d\n随队%d  等候%d  损失%d\n今日伐木  +%d工料" % [
		counts.rescued, counts.total, session.rules.rescue_goal, counts.get("escorting", 0),
		counts.gate_waiting + counts.get("road_waiting", 0) + counts.get("escort_waiting", 0),
		counts.lost, session.lumber_income_today]
	_lab.combat_hint.tooltip_text = _lab.combat_hint.text
	_view_summary.text = _lab.view_label.text
	_view_summary.tooltip_text = _lab.view_label.text
	_lab.order_buttons[1].text = "随从一"
	_lab.order_buttons[2].text = "随从二"
	_lab.order_buttons[3].text = "跟随[V]"
	_lab.order_buttons[4].text = "驻防[B]"
	_lab.order_buttons[5].text = "护送[N]"
	_refresh_structure_actions()
	for action in BUILD_ACTIONS:
		var button := _lab.get_build_control(action) as Button
		var icon := button.get_node_or_null("BuildingIcon") as TextureRect
		if icon != null:
			icon.self_modulate = Color(0.48, 0.52, 0.48) if button.disabled else Color.WHITE
	_lab.evacuation_panel.hide()


func _refresh_structure_actions() -> void:
	var selected: Node2D = _lab.selected_structure
	var command: DefenseCommand = _lab.defense_command
	var active: bool = is_instance_valid(selected) and _lab.level.layout_kind == "compact"
	upgrade_button.visible = active
	focus_button.visible = active and selected == _lab.refuge_core
	_population.visible = not active
	refuge_button.disabled = _lab.level.layout_kind != "compact" \
		or _lab.session.phase == GameSession.Phase.FINISHED
	if not active:
		return
	var cost := 0
	if selected is PlatformBattery:
		_selected_summary.text = "%s · Lv%d" % [selected.display_name, selected.upgrade_level]
		_inspection.text = "伤害%d · 射程%.1f格\n白天可升级射程与伤害。" % [
			selected.damage, selected.effective_range / 32.0]
		cost = command.get_platform_upgrade_cost(selected)
		upgrade_button.disabled = not command.can_upgrade_platform(selected)
	else:
		_selected_summary.text = "宗祠 · Lv%d" % _lab.refuge_core.upgrade_level
		_inspection.text = "升级解锁指定区域集火。" if not _lab.refuge_core.focus_unlocked else \
			"集火半径%.0f格 · 持续%.0f秒\n冷却%.0f秒；各自射程内敌军优先。" % [
				DefenseRules.FOCUS_RADIUS / 32.0, DefenseRules.FOCUS_DURATION, DefenseRules.FOCUS_COOLDOWN]
		cost = command.get_refuge_upgrade_cost()
		upgrade_button.disabled = not command.can_upgrade_refuge()
		focus_button.disabled = not command.can_prepare_focus() or _lab.focus_order_pending
		if _lab.focus_order_pending:
			focus_button.text = "点选范围…"
		elif command.focus_cooldown_left > 0:
			focus_button.text = "冷却 %ds" % ceili(command.focus_cooldown_left)
		else:
			focus_button.text = "指定集火"
		if command.focus_active:
			_inspection.text = "集火中 · 剩余%.1f秒\n标记区域内的合法敌军优先。" % command.focus_time_left
	upgrade_button.text = "升级 · %d工料" % cost if cost > 0 else "已达满级"
	upgrade_button.tooltip_text = "仅白天可升级；不会回复耐久。"


func _adapt_session_panel() -> void:
	var session_panel: PanelContainer = _lab.session_panel
	var previous := session_panel.get_node("Content") as Control
	var children := previous.get_children()
	var content := Control.new()
	content.name = "TemporaryContent"
	session_panel.add_child(content)
	for child in children:
		child.reparent(content, false)
	session_panel.remove_child(previous)
	previous.queue_free()
	content.name = "Content"
	session_panel.add_theme_stylebox_override("panel", _style(Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	session_panel.get_node("Content/ResetRun").hide()
	_lab.session_panel.clear_button.hide()
	_phase_controls = session_panel
	_phase_status = content.get_node("Status")
	_phase_label = _lab.session_panel.phase_label
	_materials_label = _lab.session_panel.materials_label
	phase_button = _lab.session_panel.next_button


func _build_player_phase_controls() -> void:
	_phase_controls = Control.new()
	_phase_controls.name = "PhaseControls"
	_phase_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_phase_controls)
	_phase_status = VBoxContainer.new()
	_phase_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phase_controls.add_child(_phase_status)
	_phase_label = _label(_phase_status, "PhaseLabel", "", 12, INK)
	_materials_label = _label(_phase_status, "MaterialsLabel", "", 24, GOLD)
	phase_button = Button.new()
	phase_button.name = "NextPhase"
	_phase_controls.add_child(phase_button)
	phase_button.pressed.connect(_on_phase_button_pressed)


func _refresh_player_phase(session: GameSession) -> void:
	var phase_names := ["白天部署", "夜间守备", "黎明结算", "流程完成"]
	var button_labels := ["开始夜晚", "夜间守备中", "确认黎明结算", "流程已完成"]
	_phase_label.text = "第 %d / %d 日 · %s" % [session.day, session.rules.total_nights,
		phase_names[session.phase]]
	phase_button.text = button_labels[session.phase]
	phase_button.disabled = session.phase not in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]


func _on_phase_button_pressed() -> void:
	var session: GameSession = _lab.session
	match session.phase:
		GameSession.Phase.PREPARATION:
			session.start_night()
		GameSession.Phase.DAWN:
			session.advance_day()


func _adapt_buildings() -> void:
	var labels := ["箭塔  ·  5", "信号塔  ·  3", "虎蹲炮  ·  8", "拒马  ·  3", "兵营  ·  8"]
	var descriptions := ["箭塔 · 5工料\n1×1格；连通射程8格，优先远程敌军。",
		"信号塔 · 3工料\n1×1格，仅城外建造；8格接力、6格终端、12格白天侦察。",
		"虎蹲炮 · 8工料\n1×2格；短程扇形散射，点火后齐射，装填较慢。",
		"拒马 · 3工料\n1×1格；阻挡道路，敌军会拆障，也会挡我军乡民。",
		"兵营 · 8工料\n3×3格；首次招募1名长牌手和2名长枪兵。"]
	for slot in range(BUILD_ACTIONS.size()):
		var action: String = BUILD_ACTIONS[slot]
		var button := _lab.get_build_control(action) as Button
		button.reparent(_build_area, false)
		var footprint: Vector2i = DefenseRules.BUILD_FOOTPRINTS[action]
		button.text = "\n\n" + labels[slot] + "\n%d×%d" % [footprint.x, footprint.y]
		button.tooltip_text = descriptions[slot]
		_style_button(button, 12)
		var glyph := TextureRect.new()
		glyph.name = "BuildingIcon"
		glyph.texture = BUILD_TEXTURES[action]
		glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		glyph.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(glyph)
		glyph.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		glyph.offset_top = 4
		glyph.offset_bottom = 36
	for action in AUXILIARY_ACTIONS:
		var button := _lab.get_build_control(action) as Button
		button.reparent(self, false)
		_style_button(button, 11)
	_lab.get_build_control("cancel").text = "取消建造"
	_lab.get_build_control("demolish").text = "拆除建筑"
	_lab.get_build_control("demolish").tooltip_text = "白天拆除玩家部署建筑，返还实付工料60%向上取整。"
	_lab.get_build_control("network").text = "传警[Tab]"


func _adapt_orders() -> void:
	for button in _lab.order_buttons:
		button.reparent(_order_area, false)
		_style_button(button, 11)
	_lab.garrison_button.reparent(_order_area, false)
	_style_button(_lab.garrison_button, 11)
	_lab.order_buttons[0].text = "全选[Q]"
	_lab.order_status.hide()


func _adapt_footer(ui: Control) -> void:
	var footer := ui.get_node("Footer") as Panel
	footer.add_theme_stylebox_override("panel", _style(Color("1c2b24"), Color("58634e")))
	for child in footer.get_children():
		if child is Label:
			child.hide()
	_lab.combat_hint.reparent(footer, false)
	_lab.combat_hint.show()
	_lab.combat_hint.clip_text = true
	_lab.combat_hint.add_theme_font_size_override("font_size", 11)
	for child_name in ["HideInterface", "PauseToggle"]:
		_style_button(footer.get_node(child_name), 11)
	view_toggle_button = Button.new()
	view_toggle_button.name = "BattleViewToggle"
	view_toggle_button.text = "战场视图"
	view_toggle_button.toggle_mode = true
	footer.add_child(view_toggle_button)
	_style_button(view_toggle_button, 11)
	view_toggle_button.pressed.connect(_on_view_toggle_pressed)


func _layout_footer(viewport: Vector2, top: float) -> void:
	var footer := _lab.get_node("Interface/ReviewUI/Footer") as Control
	_place(footer, Rect2(0, top, viewport.x, 30))
	_place(_lab.combat_hint, Rect2(16, 7, maxf(80, viewport.x - 392), 18))
	_place(view_toggle_button, Rect2(viewport.x - 364, 3, 108, 24))
	_place(footer.get_node("PauseToggle"), Rect2(viewport.x - 248, 3, 118, 24))
	_place(footer.get_node("HideInterface"), Rect2(viewport.x - 122, 3, 110, 24))


func _adapt_view_drawer(ui: Control) -> void:
	view_drawer = ui.get_node("Sidebar") as Control
	view_drawer.add_theme_stylebox_override("panel", _style(PANEL, GOLD))
	view_drawer.z_index = 12
	view_drawer.clip_contents = true
	for child in view_drawer.get_children():
		if child is Label:
			child.hide()
	_drawer_title = _label(view_drawer, "DrawerHeading", "战场视图  /  情报与标注", 14, GOLD)
	_drawer_close = Button.new()
	_drawer_close.name = "CloseViews"
	_drawer_close.text = "收起"
	view_drawer.add_child(_drawer_close)
	_style_button(_drawer_close, 11)
	_drawer_close.pressed.connect(_on_drawer_close_pressed)
	_drawer_restart = Button.new()
	_drawer_restart.name = "RestartRun"
	_drawer_restart.text = "重新开始当前局"
	view_drawer.add_child(_drawer_restart)
	_style_button(_drawer_restart, 11)
	_drawer_restart.pressed.connect(_on_restart_pressed)
	for button in _lab.view_buttons + _lab.east_view_buttons+[_lab.refuge_view_button]:
		_style_button(button, 11)
	_drawer_nodes.assign([_lab.route_check, _lab.fields_check])
	var developer_checks: Array[Control] = [_lab.grid_check, _lab.reference_check,
		_lab.art_check, _lab.inference_check]
	if _lab.developer_tools_enabled:
		var debug_button: Button = _lab.get_build_control("debug")
		debug_button.reparent(view_drawer, false)
		_style_button(debug_button, 11)
		_drawer_nodes.append_array(developer_checks)
	else:
		for control in developer_checks:
			control.hide()
	for checkbox in _drawer_nodes:
		checkbox.add_theme_font_size_override("font_size", 11)
	view_drawer.hide()


func _layout_drawer(viewport: Vector2, hud_top: float) -> void:
	var width := minf(524, viewport.x - 32)
	var height := minf(350, maxf(260, hud_top - 20)) if _lab.developer_tools_enabled else 230.0
	_place(view_drawer, Rect2(maxf(16, viewport.x - width - 16), hud_top - height - 8, width, height))
	_place(_drawer_title, Rect2(16, 12, width - 90, 22))
	_place(_drawer_close, Rect2(width - 70, 9, 54, 26))
	var half := (width - 42) / 2.0
	for index in range(_lab.view_buttons.size()):
		_place(_lab.view_buttons[index], Rect2(16 + (index % 2) * (half + 10),
			45 + 34 * floori(index / 2.0), half, 28))
	for index in range(_lab.east_view_buttons.size()):
		_place(_lab.east_view_buttons[index], Rect2(16 + index * 104, 116, 98, 27))
	_place(_lab.refuge_view_button, Rect2(width - 178, 116, 162, 27))
	_place(_lab.route_check, Rect2(16, 153, half, 28))
	if _lab.developer_tools_enabled:
		_place(_lab.night_preview, Rect2(26 + half, 153, half, 28))
		_place(_lab.grid_check, Rect2(16, 185, half, 28))
		_place(_lab.reference_check, Rect2(26 + half, 185, half, 28))
		_place(_lab.fields_check, Rect2(16, 217, half, 28))
		_place(_lab.art_check, Rect2(26 + half, 217, half, 28))
		_place(_lab.inference_check, Rect2(16, 249, half, 28))
		_place(_lab.get_build_control("debug"), Rect2(26 + half, 249, half, 28))
	else:
		_place(_lab.fields_check, Rect2(26 + half, 153, half, 28))
	_place(_drawer_restart, Rect2(16, height - 43, width - 32, 28))


func _place(control: Control, rectangle: Rect2) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	control.position = rectangle.position
	control.size = rectangle.size


func _style_button(button: Button, font_size: int, primary: bool = false) -> void:
	button.custom_minimum_size = Vector2.ZERO
	button.clip_text = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := Color("354b3c") if state == "hover" else Color("2b4034")
		if state == "pressed" or (primary and state == "normal"):
			fill = GOLD
		if state == "disabled":
			fill = Color("25352d")
		var edge := GOLD if state in ["hover", "pressed"] or primary else Color("58654f")
		button.add_theme_stylebox_override(state, _style(fill, edge))
	button.add_theme_color_override("font_color", Color("25372c") if primary else INK)
	button.add_theme_color_override("font_pressed_color", Color("25372c"))
	button.add_theme_color_override("font_hover_pressed_color", Color("25372c"))
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_disabled_color", Color("71816f"))


func _panel(parent: Node, node_name: String, fill: Color) -> Panel:
	var panel := Panel.new()
	panel.name = node_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _style(fill, Color("56634e")))
	parent.add_child(panel)
	return panel


func _label(parent: Node, node_name: String, text: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	parent.add_child(label)
	return label


func _style(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	return style


func _on_materials_changed(_amount: int) -> void:
	refresh()


func _on_materials_mode_changed(_enabled: bool) -> void:
	refresh()


func _on_view_toggle_pressed() -> void:
	_drawer_open = not _drawer_open
	layout_hud()


func _on_drawer_close_pressed() -> void:
	_drawer_open = false
	layout_hud()


func _on_restart_pressed() -> void:
	_lab._on_restart_requested()


func _draw() -> void:
	if not is_instance_valid(_background):
		return
	var top := get_viewport_rect().size.y - hud_height()
	draw_line(Vector2(0, top), Vector2(size.x, top), GOLD, 2)
	var left := 148.0 if size.x < NARROW_VIEWPORT_WIDTH else 192.0
	var right := 222.0 if size.x < NARROW_VIEWPORT_WIDTH else 292.0
	for x in [left + 26.0, size.x - right - 25.0]:
		draw_line(Vector2(x, top + 14), Vector2(x, top + hud_height() - 43), Color("626c52"), 1)
