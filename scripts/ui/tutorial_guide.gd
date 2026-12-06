class_name TutorialGuide
extends PanelContainer
## Menu-only reading view. Rules are read from configuration; no run is created.

signal closed

const DEFAULT_RULES = preload("res://data/rules/default_session.tres")
const INK := Color("e1e6dc")
const MUTED := Color("a7b2ab")
const ACCENT := Color("dbc796")

var close_button: Button
var scroll_container: ScrollContainer
var tabs: TabBar

var _pages: Array[Dictionary] = []
var _sections: VBoxContainer
var _page_note: Label
var _layout_pending: bool = false


func _ready() -> void:
	name = "TutorialGuide"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_setup_theme()
	minimum_size_changed.connect(_queue_card_layout)
	_build_view()
	_layout_card()
	_queue_card_layout()
	get_viewport().size_changed.connect(_queue_card_layout)
	hide()


## Opening always begins with the goal and daytime preparations.
func open_guide() -> void:
	if not is_node_ready():
		return
	tabs.set_current_tab(0)
	_show_page(0)
	_layout_card()
	show()
	_queue_card_layout()
	close_button.grab_focus()


## The host owns modal blocking, keyboard shortcuts and menu focus restoration.
func close_guide() -> void:
	if not visible:
		return
	hide()
	closed.emit()


## Fresh text records for accessibility and content checks, never live controls.
func get_sections() -> Array[Dictionary]:
	if _pages.is_empty():
		_pages = _build_pages()
	var result: Array[Dictionary] = []
	for page in _pages:
		for section in page["sections"]:
			result.append({"page": page["title"], "title": section["title"],
				"body": section["body"]})
	return result


func _setup_theme() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	var guide_theme := Theme.new()
	guide_theme.default_font = font
	guide_theme.default_font_size = 16
	theme = guide_theme
	var card := StyleBoxFlat.new()
	card.bg_color = Color("202e29")
	card.border_color = Color("777f68")
	card.set_border_width_all(1)
	card.set_corner_radius_all(4)
	card.content_margin_left = 26
	card.content_margin_right = 26
	card.content_margin_top = 22
	card.content_margin_bottom = 22
	add_theme_stylebox_override("panel", card)
	for state in ["normal", "hover", "pressed", "focus"]:
		var button_style := StyleBoxFlat.new()
		button_style.bg_color = Color("dbc796") if state in ["hover", "pressed"] else Color("30423a")
		if state == "focus":
			button_style.bg_color = Color.TRANSPARENT
		button_style.border_color = ACCENT if state != "normal" else Color("75806a")
		button_style.set_border_width_all(2 if state == "focus" else 1)
		button_style.set_corner_radius_all(3)
		button_style.content_margin_left = 22
		button_style.content_margin_right = 22
		guide_theme.set_stylebox(state, "Button", button_style)
	guide_theme.set_color("font_color", "Button", INK)
	guide_theme.set_color("font_hover_color", "Button", Color("24342c"))
	guide_theme.set_color("font_pressed_color", "Button", Color("24342c"))
	guide_theme.set_color("font_focus_color", "Button", INK)
	guide_theme.set_color("font_selected_color", "TabBar", ACCENT)
	guide_theme.set_color("font_unselected_color", "TabBar", MUTED)
	guide_theme.set_font_size("font_size", "TabBar", 16)
	for selected in [true, false]:
		var tab_style := StyleBoxFlat.new()
		tab_style.bg_color = Color("30423a") if selected else Color("26352e")
		tab_style.border_color = ACCENT if selected else Color("4a5a4d")
		tab_style.border_width_bottom = 2 if selected else 1
		tab_style.content_margin_left = 18
		tab_style.content_margin_right = 18
		tab_style.content_margin_top = 8
		tab_style.content_margin_bottom = 8
		guide_theme.set_stylebox("tab_selected" if selected else "tab_unselected", "TabBar", tab_style)


func _build_view() -> void:
	_pages = _build_pages()
	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 14)
	add_child(content)
	_add_text(content, "Title", "操作教程", 27, ACCENT)
	_add_text(content, "Subtitle", "先布防，再接应；守住宗祠，带乡民平安入堡。", 15, MUTED)
	tabs = TabBar.new()
	tabs.name = "Pages"
	tabs.focus_mode = Control.FOCUS_ALL
	tabs.custom_minimum_size.y = 38
	tabs.tab_alignment = TabBar.ALIGNMENT_CENTER
	for page in _pages:
		tabs.add_tab(page["title"])
	content.add_child(tabs)
	tabs.tab_changed.connect(_show_page)
	scroll_container = ScrollContainer.new()
	scroll_container.name = "ReadingArea"
	scroll_container.custom_minimum_size.y = 150
	scroll_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_container.follow_focus = true
	content.add_child(scroll_container)
	_sections = VBoxContainer.new()
	_sections.name = "Sections"
	_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sections.add_theme_constant_override("separation", 16)
	scroll_container.add_child(_sections)
	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.add_theme_constant_override("separation", 16)
	content.add_child(footer)
	_page_note = _add_text(footer, "PageNote", "", 13, MUTED)
	_page_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button = Button.new()
	close_button.name = "CloseTutorial"
	close_button.text = "返回主界面"
	close_button.custom_minimum_size = Vector2(164, 44)
	close_button.focus_mode = Control.FOCUS_ALL
	close_button.pressed.connect(close_guide)
	footer.add_child(close_button)
	_show_page(0)


func _show_page(index: int) -> void:
	if not is_instance_valid(_sections) or index < 0 or index >= _pages.size():
		return
	for child in _sections.get_children():
		_sections.remove_child(child)
		child.queue_free()
	var section_index := 0
	for section in _pages[index]["sections"]:
		var group := VBoxContainer.new()
		group.name = "Section%d" % section_index
		group.add_theme_constant_override("separation", 6)
		_sections.add_child(group)
		_add_text(group, "Heading", section["title"], 18, ACCENT)
		_add_text(group, "Body", section["body"], 16, INK)
		section_index += 1
	scroll_container.scroll_vertical = 0
	_page_note.text = "%d / %d　·　滚轮阅读　·　Esc / F3 返回" % [index + 1, _pages.size()]
	_queue_card_layout()


func _add_text(parent: Node, node_name: String, text: String,
		font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("line_spacing", 4)
	parent.add_child(label)
	return label


## Wrapped labels can briefly report a tall minimum before their first width
## is assigned. Reapply the viewport bound after container layout settles.
func _queue_card_layout() -> void:
	if _layout_pending:
		return
	_layout_pending = true
	call_deferred("_settle_card_layout")


func _settle_card_layout() -> void:
	_layout_pending = false
	_layout_card()


func _layout_card() -> void:
	var available := get_viewport_rect().size
	var card_size := Vector2(minf(900.0, available.x - 48.0), minf(650.0, available.y - 48.0))
	card_size = card_size.max(Vector2(320.0, 400.0))
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	size = card_size
	position = (available - card_size) * 0.5


func _build_pages() -> Array[Dictionary]:
	var rules: SessionRules = DEFAULT_RULES
	return [
		{"title": "目标与布防", "sections": [
			{"title": "01　守住宗祠，接应乡民", "body":
				"四个村庄共有%d名乡民。守过%d个夜晚，并让至少%d人真正到达宗祠床位，即为完整胜利。宗祠被毁会立即失守；守城结束时，收容人数不足则显示接应不足。" % [
					rules.total_villagers, rules.total_nights, rules.rescue_goal]},
			{"title": "02　白天安排防线", "body":
				"开局有%d工料，确认黎明结算后进入次日并获得%d工料。白天可以移动、布防和调派将士，准备好后再点击“开始夜晚”。乡民白天正常劳作，不能在此时叫出接应。" % [
					rules.initial_materials, rules.daily_materials]},
			{"title": "03　建筑与兵营", "body":
				"箭塔5工料、信号塔3、拒马3，占1×1格。虎蹲炮8工料，占1×2格，点火后向扇形范围齐射，装填较慢。兵营占3×3格，8工料包含首队1名长牌手和2名长枪兵，白天依次出阵，出口受堵时等待。\n选择建筑后，绿格左键放置；红格不可建。右键或Esc取消。拒马也会挡住我军和乡民。白天选底栏“拆除建筑”，再点部署建筑的任意占位格，返还实付工料60%向上取整；兵营已出士兵保留，未出队列取消。固定城防不可拆。"},
			{"title": "04　传警与提前侦察", "body":
				"宗祠存续时，主城、瓮城及十二敌台默认处于信号区域。信号塔只在城外建造，从城边8格内接入并逐段8格中继，向6格内防御设施传警，同时侦察12格内本夜进攻线。断联后防御设施射程减半，攻速降至30%。\n按Tab看信号，按R查看已探明路线。白天点击敌台可花工料升级射程和伤害；底栏“宗祠[Z]”可升级宗祠，解锁夜间指定范围集火。点“指定集火”再点地图，右键或Esc取消待选范围。"}
		]},
		{"title": "守备与接应", "sections": [
			{"title": "05　夜间守备", "body":
				"开始夜晚后敌军沿道路进攻。玩家在空地短点左键射击，随从、营兵和防御设施会自动攻击。将士不会站在同一点，狭路相遇时会互相让行。\n红球持刀者会追击；橙金精锐会突进；紫色长枪手在最后15%血量时会蓄势冲锋一次。观察出手前兆、横向躲避，并利用收招时间反击。遇到弓手或鸟铳手时，可横移躲开锁定方向的箭弹，利用墙体遮挡。"},
			{"title": "06　舟载与携梯小组", "body":
				"乘舟、携梯和展开准备阶段，伤害只作用于载具。击沉舟船可使整组6人溺亡；击破梯具则使6人散开，继续从地面进攻。正常登陆或攀城后，敌人各自受伤；留意瓮城和城内的防守。"},
			{"title": "07　夜间叫出乡民", "body":
				"夜间未接应的乡民藏在屋内。活着的玩家、随从或营兵靠近村口3格内，可叫出乡民随队。只有到达宗祠的独立床位才计为收容，进入城门还不算完成。\n领队倒地时，尚未入祠的乡民会等待附近将士接手。乡民仍可能在沿途受伤，尽量留下通畅的返程道路。"},
			{"title": "08　自动护送：集结三人再入祠", "body":
				"选中随从或营兵，按N或点击“护送点选”，再点接应位置。单位先到指定地点等候，夜间叫出附近乡民；本队至少3名活乡民实际集结后，自动带往宗祠。其他领队的乡民、仍在屋内者不计入本队人数。\n护送者会放慢脚步并等落后者，到院前后让乡民各自入床。全批送达后，原单位返回原接应点等下一批；不足3人继续集结。改令或倒地时，未入祠者原地待援，已经进入最后入祠路线者继续前行。"},
			{"title": "09　城门与受阻等待", "body":
				"城门白天默认开启，夜间发现附近敌军时关闭。乡民与护送队在安全时可申请临时通行，有敌情则等待；城门被攻破后敌军也能通过。\n墙、水面、关闭的城门和拒马会阻挡通行。途中受阻会等待清障并重试，不会越墙或瞬移。夜间已经开始的护送可跨黎明继续，白天不再叫出新的乡民。"}
		]},
		{"title": "操作与补给", "sections": [
			{"title": "10　选择单位与三种指令", "body":
				"左键拖框选择随从和营兵，Shift拖框追加。短点未选单位可单选，再次点击已选单位会将其移出选中组；Shift短点增减个人，Q全选。选中圆环和状态按钮会显示本次命令将作用于谁，其他单位保留原指令。\nV 跟随：选中者恢复跟随玩家。\nB 驻防：再点可达位置，到位后留守。\nN 护送：再点接应位置，按三人集结流程自动往返。\n右键地面也可快速驻防，右键玩家可恢复跟随。"},
			{"title": "11　常用按键", "body":
				"WASD：移动玩家　　空地短点左键：射击\n左拖 / Shift左拖：框选 / 追加　　Q：全选\nV / B / N：跟随 / 驻防点选 / 护送点选\n滚轮：缩放　　中键或方向键：平移镜头\n空格：切换镜头跟随　　C：查看宗祠\nTab：传警连接　　R：敌情与疏散路线\nF1：隐藏或恢复界面，隐藏后仍可选择单位\nEsc：先取消拖框或点选工具，其次清空选择；无当前操作和选择时打开暂停菜单，暂停时再按继续。"},
			{"title": "12　获救乡民带回工料", "body":
				"乡民从收容次日的白天开始，经出耕小道去后山伐木。出门后淡出劳作，携木返回宗祠才发放工料；每人每天一趟、额外%d工料。途中未交付不计收入。\n提前开始夜晚会暂停尚未完成的出工，下一白天继续；出耕路被拒马或兵营堵住时，需要先清障。原乡民仍保留收容身份和人数。" % rules.lumber_materials_per_worker},
			{"title": "13　负伤休整与次日", "body":
				"玩家、随从和营兵血量归零后，会渐隐暂退，休整%d秒后在瓮城外门前附近满血归队。返场位置受堵时先等待，不会挤进障碍；原营兵归队不会重复招募。\n每夜结束进入黎明时，存活将士与未毁的建筑、敌台、城门和宗祠自动回满血。已毁设施不重建，负伤人员仍按原休整归队。确认结算再进入次日，最终分别列出已收容、损失与未收容人数。" % int(rules.ally_recovery_seconds)}
		]}
	]
