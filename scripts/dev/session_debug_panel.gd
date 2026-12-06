class_name SessionDebugPanel
extends PanelContainer
## Developer controls for an existing GameSession; never creates its own session.

signal restart_requested

var session: GameSession

@onready var phase_label: Label = $Content/Status/PhaseLabel
@onready var materials_label: Label = $Content/Status/MaterialsLabel
@onready var next_button: Button = $Content/NextPhase
@onready var clear_button: Button = $Content/ClearNight


func _ready() -> void:
	next_button.pressed.connect(_on_next_phase)
	clear_button.pressed.connect(_on_clear_night)
	$Content/ResetRun.pressed.connect(_on_restart_pressed)


func _exit_tree() -> void:
	_unbind_session()


func bind_session(value: GameSession) -> void:
	_unbind_session()
	session = value
	if not is_instance_valid(session):
		next_button.disabled = true
		clear_button.disabled = true
		return
	session.phase_changed.connect(_on_phase_changed)
	session.materials_changed.connect(_on_materials_changed)
	session.materials_mode_changed.connect(_on_materials_mode_changed)
	_on_phase_changed(session.phase, session.day)
	_on_materials_changed(session.materials)


func _unbind_session() -> void:
	if is_instance_valid(session):
		if session.phase_changed.is_connected(_on_phase_changed):
			session.phase_changed.disconnect(_on_phase_changed)
		if session.materials_changed.is_connected(_on_materials_changed):
			session.materials_changed.disconnect(_on_materials_changed)
		if session.materials_mode_changed.is_connected(_on_materials_mode_changed):
			session.materials_mode_changed.disconnect(_on_materials_mode_changed)
	session = null


func _on_restart_pressed() -> void:
	restart_requested.emit()


func _on_next_phase() -> void:
	if not is_instance_valid(session):
		return
	if session.phase == GameSession.Phase.PREPARATION:
		session.start_night()
	elif session.phase == GameSession.Phase.DAWN:
		session.advance_day()


func _on_clear_night() -> void:
	if is_instance_valid(session):
		session.report_night_cleared()


func _on_phase_changed(phase: int, day: int) -> void:
	var names := ["白天部署", "夜间守备", "黎明结算", "流程完成"]
	phase_label.text = "第 %d / %d 日 · %s" % [day, session.rules.total_nights, names[phase]]
	var core_lost := phase == GameSession.Phase.FINISHED \
		and session.failure_reason == GameSession.FAILURE_CORE_DESTROYED
	if core_lost:
		phase_label.text = "城堡失守 · 宗祠避难院被毁"
	clear_button.disabled = phase != GameSession.Phase.NIGHT
	next_button.disabled = phase not in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]
	match phase:
		GameSession.Phase.PREPARATION:
			next_button.text = "开始夜晚"
		GameSession.Phase.FINISHED:
			next_button.text = "城堡失守" if core_lost else "流程已完成"
		_:
			next_button.text = "确认黎明结算"


func _on_materials_changed(amount: int) -> void:
	materials_label.text = "工料 ∞（开发） / 储备 %d" % amount if session.unlimited_materials \
		else "工料 %d  /  开发回合验证" % amount


func _on_materials_mode_changed(_enabled: bool) -> void:
	_on_materials_changed(session.materials)
