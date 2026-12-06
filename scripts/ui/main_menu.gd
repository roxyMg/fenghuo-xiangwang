class_name MainMenu
extends Control
## Owns only the front-end screen; a new run is created after Start is accepted.

const GAME_SCENE_PATH: String = "res://scenes/dev/yongchang_map_lab.tscn"
const BACKGROUND := Color("252a29")
const INK := Color("e5e7d7")
const MUTED := Color("a4b5a3")
const GOLD := Color("ddc78e")
const MENU_ART = preload("res://assets/art/ui/yongchang_ui_01/main_menu.png")
const MENU_PAPER = preload("res://assets/art/ui/yongchang_ui_01/menu_paper.png")
const ART_SIZE := Vector2(1679, 937)
const ART_CARD := Rect2(1123, 153, 471, 567)
const ART_BUTTONS: Array[Rect2] = [Rect2(1172, 394, 382, 78),
	Rect2(1172, 493, 382, 76), Rect2(1172, 591, 382, 76)]

var start_button: Button
var tutorial_button: Button
var quit_button: Button
var tutorial_guide: TutorialGuide
var modal_backdrop: ColorRect
var is_starting: bool:
	get:
		return _starting

var _starting: bool = false
var _card: PanelContainer
var _title: Label
var _subtitle: Label
var _eyebrow: Label
var _footer: Label
var _error_label: Label
var _art_rect := Rect2()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var system_font := SystemFont.new()
	system_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	theme = Theme.new()
	theme.default_font = system_font
	theme.default_font_size = 16
	_build_content()
	_build_tutorial()
	resized.connect(_layout_content)
	_layout_content()
	start_button.call_deferred("grab_focus")


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_F3:
		if tutorial_guide.visible:
			close_tutorial()
		else:
			show_tutorial()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_ESCAPE and tutorial_guide.visible:
		close_tutorial()
		get_viewport().set_input_as_handled()


## Repeated activation is ignored while a scene change is pending.
## Failure keeps this menu available and reports the actual load error.
func start_game() -> void:
	if _starting or tutorial_guide.visible:
		return
	_starting = true
	_set_menu_enabled(false)
	start_button.text = "正在入堡…"
	_error_label.hide()
	get_tree().paused = false
	var result := get_tree().change_scene_to_file(GAME_SCENE_PATH)
	if result != OK:
		_starting = false
		start_button.text = "开始游戏"
		_set_menu_enabled(true)
		_error_label.text = "未能进入关卡，请重试。（错误 %d）" % result
		_error_label.show()
		start_button.grab_focus()


func show_tutorial() -> void:
	if _starting or tutorial_guide.visible:
		return
	_set_menu_enabled(false)
	modal_backdrop.show()
	tutorial_guide.open_guide()


func close_tutorial() -> void:
	if tutorial_guide.visible:
		tutorial_guide.close_guide()


func quit_game() -> void:
	if _starting or tutorial_guide.visible:
		return
	get_tree().quit()


func _on_tutorial_closed() -> void:
	modal_backdrop.hide()
	_set_menu_enabled(not _starting)
	if not _starting:
		tutorial_button.grab_focus()


func _set_menu_enabled(enabled: bool) -> void:
	for button in [start_button, tutorial_button, quit_button]:
		button.disabled = not enabled


func _build_content() -> void:
	_eyebrow = _label(self, "Eyebrow", "永昌堡  /  守城与接应", 13, GOLD)
	_title = _label(self, "Title", "烽火\n相望", 84, INK)
	_subtitle = _label(self, "Subtitle", "筑一线城防，接一方乡民。", 18, MUTED)
	_footer = _label(self, "Footer", "一城灯火，待你相守。", 12, MUTED)
	# The supplied page already paints its title and copy. Keep one visible version.
	for label in [_eyebrow, _title, _subtitle, _footer]:
		label.hide()
	_card = PanelContainer.new()
	_card.name = "MenuCard"
	_card.add_theme_stylebox_override("panel", _style(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0))
	add_child(_card)
	var content := Control.new()
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(content)
	start_button = _button(content, "StartGame", "开始游戏", true)
	tutorial_button = _button(content, "Tutorial", "操作教程")
	quit_button = _button(content, "QuitGame", "退出游戏")
	start_button.pressed.connect(start_game)
	tutorial_button.pressed.connect(show_tutorial)
	quit_button.pressed.connect(quit_game)
	var buttons: Array[Button] = [start_button, tutorial_button, quit_button]
	for index in range(buttons.size()):
		buttons[index].focus_neighbor_top = buttons[index].get_path_to(buttons[(index + 2) % 3])
		buttons[index].focus_neighbor_bottom = buttons[index].get_path_to(buttons[(index + 1) % 3])
		buttons[index].focus_next = buttons[index].focus_neighbor_bottom
		buttons[index].focus_previous = buttons[index].focus_neighbor_top
	_error_label = _label(content, "StartError", "", 12, Color("efba9b"))
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.hide()


func _build_tutorial() -> void:
	modal_backdrop = ColorRect.new()
	modal_backdrop.name = "ModalBackdrop"
	modal_backdrop.color = Color(0.03, 0.08, 0.06, 0.86)
	modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(modal_backdrop)
	modal_backdrop.hide()
	tutorial_guide = TutorialGuide.new()
	tutorial_guide.name = "TutorialGuide"
	add_child(tutorial_guide)
	tutorial_guide.closed.connect(_on_tutorial_closed)


func _layout_content() -> void:
	if not is_instance_valid(_card):
		return
	# Contain the composition: no title, painted button or real hit area is cropped.
	var amount := minf(size.x / ART_SIZE.x, size.y / ART_SIZE.y)
	_art_rect = Rect2((size - ART_SIZE * amount) * 0.5, ART_SIZE * amount)
	_card.position = _art_rect.position + ART_CARD.position * amount
	_card.size = ART_CARD.size * amount
	var buttons: Array[Button] = [start_button, tutorial_button, quit_button]
	for index in buttons.size():
		buttons[index].position = (ART_BUTTONS[index].position - ART_CARD.position) * amount
		buttons[index].size = ART_BUTTONS[index].size * amount
	_error_label.position = Vector2(49, 522) * amount
	_error_label.size = Vector2(382, 40) * amount
	queue_redraw()


func _label(parent: Node, node_name: String, text: String, font_size: int,
		colour: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _button(parent: Control, node_name: String, text: String, primary: bool = false) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2.ZERO
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = text
	var normal := _style(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0)
	var hover := _style(Color(1, 0.88, 0.63, 0.12), GOLD, 0, 0)
	hover.set_border_width_all(1)
	var pressed := _style(Color(0.08, 0.09, 0.08, 0.22), GOLD, 0, 0)
	pressed.set_border_width_all(1)
	var focus := _style(Color(0, 0, 0, 0), Color("f0e1ad") if primary else GOLD, 0, 0)
	focus.set_border_width_all(2)
	focus.expand_margin_left = 3
	focus.expand_margin_right = 3
	focus.expand_margin_top = 3
	focus.expand_margin_bottom = 3
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_stylebox_override("disabled", _style(Color(0.08, 0.09, 0.08, 0.28),
		Color.TRANSPARENT, 0, 0))
	# Retain real button text for input/accessibility, without duplicating painted labels.
	for colour in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"font_disabled_color", "font_hover_pressed_color", "font_outline_color", "font_shadow_color"]:
		button.add_theme_color_override(colour, Color.TRANSPARENT)
	button.add_theme_font_size_override("font_size", 12)
	parent.add_child(button)
	return button


func _style(fill: Color, border: Color, horizontal_margin: float,
		vertical_margin: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.content_margin_left = horizontal_margin
	style.content_margin_right = horizontal_margin
	style.content_margin_top = vertical_margin
	style.content_margin_bottom = vertical_margin
	return style


## The supplied page paints its labels; real controls share its contained transform.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	draw_texture_rect(MENU_PAPER, Rect2(Vector2.ZERO, size), false)
	if _art_rect.has_area():
		draw_texture_rect(MENU_ART, _art_rect, false)
