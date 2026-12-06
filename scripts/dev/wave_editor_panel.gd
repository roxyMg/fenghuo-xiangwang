class_name WaveEditorPanel
extends PanelContainer
## Edits a configuration draft. Only an explicit Apply asks WaveManager to change this run.

signal closed

const INK := Color("e1e6dc")
const MUTED := Color("a7b2ab")
const GOLD := Color("dbc796")
const MAX_PROFILE_BYTES: int = 2097152

var night_select: OptionButton
var row_list: ItemList
var kind_select: OptionButton
var route_select: OptionButton
var count_spin: SpinBox
var interval_spin: SpinBox
var delay_spin: SpinBox
var add_button: Button
var duplicate_button: Button
var delete_button: Button
var up_button: Button
var down_button: Button
var reset_button: Button
var apply_button: Button
var save_button: Button
var load_button: Button
var reload_button: Button
var close_button: Button
var path_edit: LineEdit
var status_label: Label
var summary_label: Label

var _session: GameSession
var _wave: WaveManager
var _draft: Dictionary = {}
var _kind_options: Array = []
var _selected_row: int = -1
var _current_night: int = 1
var _dirty: bool = false
var _updating: bool = false
var _applying: bool = false
var _is_built: bool = false
var _layout_pending: bool = false
var _notice: Label
var _count_label: Label
var _group_note: Label
var _body_scroll: ScrollContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 20
	_build_controls()
	minimum_size_changed.connect(_queue_layout)
	get_viewport().size_changed.connect(_queue_layout)
	_queue_layout()
	hide()


func _exit_tree() -> void:
	_unbind()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode in [KEY_ESCAPE, KEY_F4]:
		get_viewport().set_input_as_handled()
		close_editor()


func bind(session: GameSession, wave: WaveManager) -> void:
	_unbind()
	_build_controls()
	_session = session
	_wave = wave
	_draft = {}
	_dirty = false
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if is_instance_valid(_wave):
		_wave.schedule_changed.connect(_on_schedule_changed)
		_kind_options = _wave.get_spawn_kind_options()
	_refresh_nights()
	_refresh_kinds()
	_show_night(_current_night)
	_set_status("准备就绪，打开后可调整各夜的出场批次。")
	_refresh_actions()


func open_editor() -> void:
	_build_controls()
	if _draft.is_empty() and is_instance_valid(_wave):
		reload_current_profile()
	show()
	_refresh_actions()
	_queue_layout()
	close_button.grab_focus()


func toggle_visibility() -> void:
	if visible:
		close_editor()
	else:
		open_editor()


func close_editor() -> void:
	if not visible:
		return
	_commit_focused_input()
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and is_ancestor_of(focus):
		focus.release_focus()
	hide()
	closed.emit()


## A fresh deep copy keeps tests, file operations and other UI from mutating the live draft.
func get_draft_profile() -> Dictionary:
	return _draft.duplicate(true)


## Validation is pure: loading a profile never applies it to an ongoing run.
func set_draft_profile(profile: Dictionary) -> bool:
	if not _validate_profile(profile):
		return false
	var normalized: Dictionary = _wave.normalize_wave_profile(profile)
	_draft = normalized["profile"].duplicate(true)
	_dirty = true
	_refresh_nights()
	_show_night(_current_night)
	_set_status("配置已载入草稿；点击“应用到本局”后才会生效。")
	return true


func reload_current_profile() -> void:
	if not is_instance_valid(_wave):
		_draft = {}
		_set_status("当前场景尚未绑定波次管理器。", true)
		_refresh_actions()
		return
	_kind_options = _wave.get_spawn_kind_options()
	_draft = _wave.export_wave_profile().duplicate(true)
	_dirty = false
	_refresh_nights()
	_refresh_kinds()
	_show_night(_current_night)
	_set_status("已读取本局配置。修改先保留为草稿，保存JSON不会自动改动游戏。")


func apply_draft() -> bool:
	_commit_focused_input()
	if not is_instance_valid(_wave):
		_set_status("没有可应用的波次管理器。", true)
		return false
	_applying = true
	var accepted := _wave.apply_wave_profile(_draft.duplicate(true))
	_applying = false
	if not accepted:
		_set_status(_wave.get_schedule_error(), true)
		_refresh_actions()
		return false
	_draft = _wave.export_wave_profile().duplicate(true)
	_dirty = false
	_show_night(_current_night)
	_set_status("已应用到本局。开始夜晚后使用这份出兵快照；重开前可保存JSON复用。")
	return true


func save_profile(path: String = "") -> bool:
	_commit_focused_input()
	if not _validate_profile(_draft):
		return false
	var destination := _resolve_path(path)
	if destination.is_empty():
		return false
	var file := FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		_set_status("无法保存文件（错误%d）：%s" % [FileAccess.get_open_error(), destination], true)
		return false
	# Write sufficient precision for configured timing values.
	file.store_string(JSON.stringify(_draft, "\t", true, true) + "\n")
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		_set_status("文件未能完整写入（错误%d）。" % error, true)
		return false
	path_edit.text = destination
	path_edit.tooltip_text = ProjectSettings.globalize_path(destination)
	_set_status("已保存JSON配置；下次可载入并应用：%s" % destination)
	return true


func load_profile(path: String = "") -> bool:
	var source := _resolve_path(path)
	if source.is_empty():
		return false
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		_set_status("无法读取文件（错误%d）：%s" % [FileAccess.get_open_error(), source], true)
		return false
	if file.get_length() > MAX_PROFILE_BYTES:
		file.close()
		_set_status("配置文件超过2MB，请检查是否选择了正确的JSON。", true)
		return false
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		_set_status("JSON格式错误，第%d行：%s" % [json.get_error_line(), json.get_error_message()], true)
		return false
	if not json.data is Dictionary:
		_set_status("配置最外层必须是包含version与nights的JSON对象。", true)
		return false
	if not set_draft_profile(json.data):
		return false
	path_edit.text = source
	path_edit.tooltip_text = ProjectSettings.globalize_path(source)
	return true


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	if is_instance_valid(_wave) and _wave.schedule_changed.is_connected(_on_schedule_changed):
		_wave.schedule_changed.disconnect(_on_schedule_changed)
	_session = null
	_wave = null


func _build_controls() -> void:
	if _is_built:
		return
	_is_built = true
	name = "WaveEditorPanel"
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 20
	mouse_filter = Control.MOUSE_FILTER_STOP
	_setup_theme()
	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 10)
	add_child(content)
	var heading := HBoxContainer.new()
	content.add_child(heading)
	var title := _label(heading, "波次编辑器  [F4]", 23, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_button = _button(heading, "关闭", close_editor)
	close_button.name = "CloseEditor"
	_notice = _label(content, "", 13, MUTED)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.max_lines_visible = 2
	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "EditorScroll"
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.custom_minimum_size.y = 100
	_body_scroll.follow_focus = true
	content.add_child(_body_scroll)
	var body := VBoxContainer.new()
	body.name = "EditorBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	_body_scroll.add_child(body)
	var night_row := HBoxContainer.new()
	night_row.add_theme_constant_override("separation", 12)
	body.add_child(night_row)
	_label(night_row, "编辑夜次", 14, GOLD)
	night_select = OptionButton.new()
	night_select.name = "NightSelect"
	night_select.custom_minimum_size = Vector2(118, 34)
	night_row.add_child(night_select)
	night_select.item_selected.connect(_on_night_selected)
	summary_label = _label(night_row, "", 13, INK)
	summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var workspace := HBoxContainer.new()
	workspace.add_theme_constant_override("separation", 20)
	body.add_child(workspace)
	var rows_column := VBoxContainer.new()
	rows_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workspace.add_child(rows_column)
	_label(rows_column, "出场顺序  /  先上后下", 14, GOLD)
	row_list = ItemList.new()
	row_list.name = "BatchList"
	row_list.custom_minimum_size = Vector2(272, 224)
	row_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row_list.allow_reselect = true
	rows_column.add_child(row_list)
	row_list.item_selected.connect(_on_row_selected)
	var batch_actions := HBoxContainer.new()
	batch_actions.add_theme_constant_override("separation", 5)
	rows_column.add_child(batch_actions)
	add_button = _button(batch_actions, "添加", _add_row)
	duplicate_button = _button(batch_actions, "复制", _duplicate_row)
	delete_button = _button(batch_actions, "删除", _delete_row)
	up_button = _button(batch_actions, "上移", _move_row.bind(-1))
	down_button = _button(batch_actions, "下移", _move_row.bind(1))
	var detail_column := VBoxContainer.new()
	detail_column.custom_minimum_size.x = 300
	detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_column.add_theme_constant_override("separation", 8)
	workspace.add_child(detail_column)
	_label(detail_column, "选中批次", 14, GOLD)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 7)
	detail_column.add_child(grid)
	_label(grid, "兵种", 13, INK)
	kind_select = _option(grid, "SpawnKind")
	kind_select.item_selected.connect(_on_kind_selected)
	_count_label = _label(grid, "数量（人）", 13, INK)
	count_spin = _spin(grid, "SpawnCount", 1, 100, 1)
	count_spin.rounded = true
	count_spin.value_changed.connect(_on_row_value_changed.bind("count"))
	_label(grid, "进攻路线", 13, INK)
	route_select = _option(grid, "SpawnRoute")
	route_select.item_selected.connect(_on_route_selected)
	_label(grid, "批前等待（秒）", 13, INK)
	delay_spin = _spin(grid, "BatchDelay", 0, 120, 0.01)
	delay_spin.value_changed.connect(_on_row_value_changed.bind("delay"))
	_label(grid, "批内间隔（秒）", 13, INK)
	interval_spin = _spin(grid, "SpawnInterval", 0.1, 30, 0.01)
	interval_spin.value_changed.connect(_on_row_value_changed.bind("interval"))
	_group_note = _label(detail_column, "", 12, GOLD)
	_group_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var timing := _label(detail_column,
		"批前等待从上一批最后一个单位出生后计算；批内间隔只控制本批单位。舟载与携梯按组计数。", 12, MUTED)
	timing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var file_row := HBoxContainer.new()
	file_row.add_theme_constant_override("separation", 8)
	body.add_child(file_row)
	_label(file_row, "JSON路径", 13, MUTED)
	path_edit = LineEdit.new()
	path_edit.name = "ProfilePath"
	path_edit.text = "user://wave_profile.json"
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.custom_minimum_size.y = 34
	file_row.add_child(path_edit)
	save_button = _button(file_row, "保存配置", func(): save_profile())
	load_button = _button(file_row, "载入配置", func(): load_profile())
	var file_note := _label(body, "保存全部夜次草稿。user://为本机用户目录，也可填写绝对JSON路径；导出程序中res://可能只读。", 12, MUTED)
	file_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	apply_button = _button(actions, "应用到本局", func(): apply_draft())
	apply_button.name = "ApplyProfile"
	apply_button.custom_minimum_size = Vector2(168, 38)
	reset_button = _button(actions, "该夜恢复默认草稿", _reset_night)
	reload_button = _button(actions, "放弃草稿并重读本局", reload_current_profile)
	status_label = _label(content, "", 12, GOLD)
	status_label.name = "EditorStatus"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.max_lines_visible = 2
	status_label.custom_minimum_size.y = 30
	_refresh_actions()


func _setup_theme() -> void:
	var ui_theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	ui_theme.default_font = font
	ui_theme.default_font_size = 13
	theme = ui_theme
	var panel := _style(Color("27332f"), Color("7a7c5c"))
	panel.content_margin_left = 20
	panel.content_margin_right = 20
	panel.content_margin_top = 16
	panel.content_margin_bottom = 16
	add_theme_stylebox_override("panel", panel)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var fill := Color("344c3d") if state == "hover" else Color("2b4034")
		if state == "pressed":
			fill = GOLD
		if state == "focus":
			fill = Color.TRANSPARENT
		if state == "disabled":
			fill = Color("26342d")
		ui_theme.set_stylebox(state, "Button", _style(fill, GOLD if state != "normal" else Color("59694f")))
	ui_theme.set_color("font_color", "Button", INK)
	ui_theme.set_color("font_pressed_color", "Button", Color("25372c"))
	ui_theme.set_color("font_hover_pressed_color", "Button", Color("25372c"))
	ui_theme.set_color("font_disabled_color", "Button", Color("74816f"))
	ui_theme.set_stylebox("panel", "ItemList", _style(Color("1d2d25"), Color("59694f")))
	ui_theme.set_stylebox("selected", "ItemList", _style(Color("59674c"), GOLD))
	ui_theme.set_stylebox("selected_focus", "ItemList", _style(Color("59674c"), GOLD))
	ui_theme.set_color("font_color", "ItemList", INK)
	ui_theme.set_color("font_selected_color", "ItemList", Color("fff1ca"))


func _refresh_nights() -> void:
	_updating = true
	night_select.clear()
	var total := _session.rules.total_nights if is_instance_valid(_session) else 5
	for night in range(1, total + 1):
		night_select.add_item("第 %d 夜" % night)
		night_select.set_item_metadata(night - 1, night)
	_current_night = clampi(_current_night, 1, total)
	night_select.select(_current_night - 1)
	_updating = false


func _refresh_kinds() -> void:
	kind_select.clear()
	for option in _kind_options:
		kind_select.add_item(str(option["label"]))
		kind_select.set_item_metadata(kind_select.item_count - 1, str(option["id"]))


func _show_night(night: int) -> void:
	_current_night = night
	_selected_row = 0 if not _rows().is_empty() else -1
	_refresh_list(true)
	_refresh_actions()


func _on_night_selected(index: int) -> void:
	if _updating:
		return
	_show_night(int(night_select.get_item_metadata(index)))


func _on_row_selected(index: int) -> void:
	_selected_row = index
	_load_row_controls()
	_refresh_actions()


func _refresh_list(load_controls: bool) -> void:
	row_list.clear()
	var rows := _rows()
	for index in range(rows.size()):
		var row: Dictionary = rows[index]
		var name := _kind_name(str(row["kind"]))
		var unit := "组" if _group_size(str(row["kind"])) > 1 else "人"
		row_list.add_item("%02d  %s ×%d%s  ·  等%s / 隔%s秒" % [index + 1,
			name, int(row["count"]), unit, _seconds(row["delay"]), _seconds(row["interval"])])
		row_list.set_item_tooltip(index, "路线：%s\n批前等待%s秒；本批每个间隔%s秒。" % [
			str(row["route_id"]), _seconds(row["delay"]), _seconds(row["interval"])])
	if rows.is_empty():
		_selected_row = -1
	else:
		_selected_row = clampi(_selected_row, 0, rows.size() - 1)
		row_list.select(_selected_row)
	if load_controls:
		_load_row_controls()
	_update_summary()


func _load_row_controls() -> void:
	_updating = true
	var rows := _rows()
	if _selected_row >= 0 and _selected_row < rows.size():
		var row: Dictionary = rows[_selected_row]
		_select_id(kind_select, str(row["kind"]))
		_fill_routes(str(row["kind"]), str(row["route_id"]))
		count_spin.set_value_no_signal(float(row["count"]))
		delay_spin.set_value_no_signal(float(row["delay"]))
		interval_spin.set_value_no_signal(float(row["interval"]))
	_updating = false
	_update_group_note()
	_refresh_actions()


func _fill_routes(kind: String, selected_id: String) -> void:
	route_select.clear()
	if not is_instance_valid(_wave):
		return
	for option in _wave.get_spawn_route_options(kind):
		route_select.add_item(str(option["label"]))
		route_select.set_item_metadata(route_select.item_count - 1, str(option["id"]))
	_select_id(route_select, selected_id)


func _on_kind_selected(index: int) -> void:
	if _updating or not _has_row():
		return
	var row: Dictionary = _rows()[_selected_row]
	row["kind"] = str(kind_select.get_item_metadata(index))
	_fill_routes(str(row["kind"]), str(row["route_id"]))
	row["route_id"] = _selected_id(route_select)
	_mark_edited()
	_refresh_list(false)
	_update_group_note()


func _on_route_selected(index: int) -> void:
	if _updating or not _has_row():
		return
	_rows()[_selected_row]["route_id"] = str(route_select.get_item_metadata(index))
	_mark_edited()
	_refresh_list(false)


func _on_row_value_changed(value: float, field: String) -> void:
	if _updating or not _has_row():
		return
	var row: Dictionary = _rows()[_selected_row]
	# Changing one field must not quantize the other fields of a loaded profile.
	# Decimal input matches the hundredth-second precision shown by the controls.
	row[field] = int(value) if field == "count" else String.num(value, 2).to_float()
	_mark_edited()
	_refresh_list(false)
	_update_group_note()


func _add_row() -> void:
	if not is_instance_valid(_wave) or _draft.is_empty() or _kind_options.is_empty():
		return
	var kind := "sword_raider"
	if not _kind_exists(kind):
		kind = str(_kind_options[0]["id"])
	var routes: Array = _wave.get_spawn_route_options(kind)
	if routes.is_empty():
		_set_status("该兵种当前没有可用进攻路线。", true)
		return
	_rows().append({"kind": kind, "route_id": str(routes[0]["id"]), "count": 1,
		"interval": 1.4, "delay": 0.0})
	_selected_row = _rows().size() - 1
	_mark_edited()
	_refresh_list(true)
	row_list.ensure_current_is_visible()


func _duplicate_row() -> void:
	if not _has_row():
		return
	_rows().insert(_selected_row + 1, _rows()[_selected_row].duplicate(true))
	_selected_row += 1
	_mark_edited()
	_refresh_list(true)


func _delete_row() -> void:
	if not _has_row():
		return
	_rows().remove_at(_selected_row)
	_mark_edited()
	_refresh_list(true)


func _move_row(direction: int) -> void:
	if not _has_row():
		return
	var destination := _selected_row + direction
	var rows := _rows()
	if destination < 0 or destination >= rows.size():
		return
	var row: Dictionary = rows[_selected_row]
	rows[_selected_row] = rows[destination]
	rows[destination] = row
	_selected_row = destination
	_mark_edited()
	_refresh_list(true)


func _reset_night() -> void:
	if not is_instance_valid(_wave) or _draft.is_empty():
		return
	var entry := _night_entry()
	entry["rows"] = _wave.get_default_night_schedule(_current_night).duplicate(true)
	_mark_edited()
	_show_night(_current_night)
	_set_status("第%d夜已恢复为默认草稿，尚未应用；其他夜次草稿保留。" % _current_night)


func _rows() -> Array:
	return _night_entry().get("rows", [])


func _night_entry() -> Dictionary:
	for entry in _draft.get("nights", []):
		if int(entry.get("night", 0)) == _current_night:
			return entry
	return {}


func _has_row() -> bool:
	return _selected_row >= 0 and _selected_row < _rows().size()


func _update_summary() -> void:
	var people := 0
	var targets := 0
	var duration := 0.0
	for row in _rows():
		var count := int(row["count"])
		targets += count
		people += count * _group_size(str(row["kind"]))
		duration += float(row["delay"]) + maxi(0, count - 1) * float(row["interval"])
	summary_label.text = "本夜 %d 人 / %d 个出兵目标\n%d批，预计%s秒出完" % [
		people, targets, _rows().size(), _seconds(duration)]
	if targets == 0:
		summary_label.text = "本夜为空波次；开始后无敌军出场。"


func _update_group_note() -> void:
	if not _has_row():
		_count_label.text = "数量（人）"
		_group_note.text = "先添加或选中一批，再调整兵种与出场时间。"
		return
	var row: Dictionary = _rows()[_selected_row]
	var group := _group_size(str(row["kind"]))
	_count_label.text = "数量（组）" if group > 1 else "数量（人）"
	_group_note.text = "每组%d人；本批%d组，共%d人。" % [group, int(row["count"]),
		group * int(row["count"])] if group > 1 else "本批%d人，各自独立出场。" % int(row["count"])


func _refresh_actions() -> void:
	if not _is_built:
		return
	var bound := is_instance_valid(_wave) and is_instance_valid(_session)
	var editable := bound and not _draft.is_empty()
	var selected := editable and _has_row()
	for button in [duplicate_button, delete_button]:
		button.disabled = not selected
	up_button.disabled = not selected or _selected_row <= 0
	down_button.disabled = not selected or _selected_row >= _rows().size() - 1
	add_button.disabled = not editable
	reset_button.disabled = not editable
	reload_button.disabled = not bound
	night_select.disabled = not editable
	kind_select.disabled = not selected
	route_select.disabled = not selected
	count_spin.editable = selected
	delay_spin.editable = selected
	interval_spin.editable = selected
	save_button.disabled = not editable
	load_button.disabled = not bound
	apply_button.disabled = not editable or not _wave.can_edit_schedule()
	if not bound:
		_notice.text = "尚未绑定当前战局。"
	elif _session.phase == GameSession.Phase.PREPARATION:
		_notice.text = "草稿按先上后下出兵；只有“应用到本局”会改变本局配置。配置仅本局有效，可保存JSON复用。"
	else:
		_notice.text = "当前不在白天准备阶段，不能应用。可查看或整理草稿；已开始的夜晚不会被改写。"


func _on_phase_changed(_phase: int, _day: int) -> void:
	_refresh_actions()


func _on_schedule_changed() -> void:
	if _applying:
		return
	if not _dirty:
		reload_current_profile()
	else:
		_set_status("本局配置已在其他位置更新；这里保留未应用草稿，可应用或放弃重读。")


func _mark_edited() -> void:
	_dirty = true
	_refresh_actions()
	_set_status("第%d夜草稿已修改，尚未应用。" % _current_night)


func _validate_profile(profile: Dictionary) -> bool:
	if not is_instance_valid(_wave):
		_set_status("当前场景尚未绑定波次管理器。", true)
		return false
	if not _wave.validate_wave_profile(profile):
		_set_status(_wave.get_schedule_error(), true)
		return false
	return true


func _resolve_path(path: String) -> String:
	var result := path.strip_edges()
	if result.is_empty():
		result = path_edit.text.strip_edges()
	if result.is_empty() or result.get_extension().to_lower() != "json":
		_set_status("请填写以.json结尾的配置路径。", true)
		return ""
	return result


func _kind_exists(kind: String) -> bool:
	for option in _kind_options:
		if str(option["id"]) == kind:
			return true
	return false


func _kind_name(kind: String) -> String:
	for option in _kind_options:
		if str(option["id"]) == kind:
			return str(option["label"])
	return kind


func _group_size(kind: String) -> int:
	for option in _kind_options:
		if str(option["id"]) == kind:
			return maxi(1, int(option.get("group_size", 1)))
	return 1


func _select_id(option: OptionButton, id: String) -> void:
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == id:
			option.select(index)
			return
	if option.item_count > 0:
		option.select(0)


func _selected_id(option: OptionButton) -> String:
	return str(option.get_selected_metadata()) if option.selected >= 0 else ""


func _seconds(value: Variant) -> String:
	return String.num(float(value), 2).rstrip("0").rstrip(".")


func _commit_focused_input() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and is_ancestor_of(focus):
		focus.release_focus()


func _set_status(message: String, error: bool = false) -> void:
	if not is_instance_valid(status_label):
		return
	status_label.text = message if not message.is_empty() else "配置未能应用，请检查批次设置。"
	status_label.add_theme_color_override("font_color", Color("e7aa8a") if error else GOLD)
	_queue_layout()


func _queue_layout() -> void:
	if _layout_pending or not is_inside_tree():
		return
	_layout_pending = true
	call_deferred("_settle_layout")


func _settle_layout() -> void:
	_layout_pending = false
	var available := get_viewport_rect().size
	var card_size := Vector2(minf(1140, available.x - 40), minf(680, available.y - 40))
	card_size = card_size.max(Vector2(600, 420))
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	size = card_size
	position = (available - card_size) * 0.5


func _style(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style


func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Node, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size.y = 32
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


func _option(parent: Node, node_name: String) -> OptionButton:
	var option := OptionButton.new()
	option.name = node_name
	option.custom_minimum_size = Vector2(160, 32)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(option)
	return option


func _spin(parent: Node, node_name: String, minimum: float, maximum: float,
		increment: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.name = node_name
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = increment
	spin.custom_minimum_size = Vector2(160, 32)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spin)
	return spin
