class_name PauseMenu
extends CanvasLayer
## Keeps only the pause controls responsive while the current run is suspended.

signal resume_requested
signal menu_requested

var resume_button: Button
var menu_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 40
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.035, 0.065, 0.055, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(centre)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(390, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("27332f")
	style.border_color = Color("746d53")
	style.set_border_width_all(1)
	style.content_margin_left = 30
	style.content_margin_right = 30
	style.content_margin_top = 26
	style.content_margin_bottom = 26
	card.add_theme_stylebox_override("panel", style)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	card.add_theme_font_override("font", font)
	card.add_theme_color_override("font_color", Color("e1e6dc"))
	centre.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	card.add_child(content)
	var heading := Label.new()
	heading.text = "游戏已暂停"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 24)
	content.add_child(heading)
	var note := Label.new()
	note.text = "返回主界面会结束当前这一局。"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	content.add_child(note)
	resume_button = _button(content, "继续游戏  [Esc]")
	resume_button.pressed.connect(func(): resume_requested.emit())
	menu_button = _button(content, "返回主界面 · 结束本局")
	menu_button.pressed.connect(func(): menu_requested.emit())
	for button in [resume_button, menu_button]:
		var other := menu_button if button == resume_button else resume_button
		button.focus_neighbor_top = button.get_path_to(other)
		button.focus_neighbor_bottom = button.get_path_to(other)
		button.focus_next = button.get_path_to(other)
		button.focus_previous = button.get_path_to(other)
	hide()


func focus_resume() -> void:
	resume_button.grab_focus()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume_requested.emit()


func _button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 44
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("dbc796") if state in ["hover", "pressed"] else Color("30423a")
		style.border_color = Color("dbc796") if state != "normal" else Color("75806a")
		style.set_border_width_all(2 if state == "focus" else 1)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color("e1e6dc"))
	button.add_theme_color_override("font_hover_color", Color("24342c"))
	button.add_theme_color_override("font_pressed_color", Color("24342c"))
	parent.add_child(button)
	return button
