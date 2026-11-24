extends Node
## Developer harness only. Its manual clear button must not enter the final HUD.

@onready var session: GameSession = $GameSession
@onready var ground: FoundationGround = $World/Ground
@onready var phase_label: Label = $Interface/Panel/Content/PhaseLabel
@onready var materials_label: Label = $Interface/Panel/Content/MaterialsLabel
@onready var next_button: Button = $Interface/Panel/Content/NextPhase
@onready var clear_button: Button = $Interface/Panel/Content/ClearNight


func _ready() -> void:
	session.phase_changed.connect(_on_phase_changed)
	session.materials_changed.connect(_on_materials_changed)
	next_button.pressed.connect(_on_next_phase)
	clear_button.pressed.connect(session.report_night_cleared)
	$Interface/Panel/Content/ResetRun.pressed.connect(_on_reset_run)
	_on_phase_changed(session.phase, session.day)
	_on_materials_changed(session.materials)


func _on_next_phase() -> void:
	if session.phase == GameSession.Phase.PREPARATION:
		session.start_night()
	elif session.phase == GameSession.Phase.DAWN:
		session.advance_day()


func _on_phase_changed(phase: int, day: int) -> void:
	var names := ["白天 · 部署", "夜晚 · 守备", "黎明 · 结算", "五夜流程验证完成"]
	phase_label.text = "第 %d / %d 日\n%s" % [day, session.rules.total_nights, names[phase]]
	clear_button.disabled = phase != GameSession.Phase.NIGHT
	next_button.disabled = phase not in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]
	next_button.text = "开始夜晚" if phase == GameSession.Phase.PREPARATION else "确认黎明结算"
	ground.set_night(phase == GameSession.Phase.NIGHT)


func _on_materials_changed(amount: int) -> void:
	materials_label.text = "工料  %d" % amount


func _on_reset_run() -> void:
	get_tree().reload_current_scene()
