class_name DawnRecovery
extends Node
## One full recovery for living allies and intact structures per completed night.

var _session: GameSession
var _buildings: BuildManager
var _gates: GateManager
var _core: RefugeCore
var _player: PlayerController
var _followers: Array = []
var _last_recovered_day: int = 0
var _simulation_enabled: bool = true


func _exit_tree() -> void:
	_unbind()


func bind(session: GameSession, buildings: BuildManager, gates: GateManager,
		core: RefugeCore, player: PlayerController, followers: Array) -> void:
	var previous_day := _last_recovered_day if session == _session else 0
	_unbind()
	_session = session
	_buildings = buildings
	_gates = gates
	_core = core
	_player = player
	_followers = followers
	_last_recovered_day = previous_day
	_session.phase_changed.connect(_on_phase_changed)


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	if enabled and is_instance_valid(_session) and _session.phase == GameSession.Phase.DAWN:
		_recover(_session.day)


func _on_phase_changed(phase: int, day: int) -> void:
	if phase == GameSession.Phase.DAWN:
		_recover(day)


func _recover(day: int) -> void:
	if not _simulation_enabled or day <= _last_recovered_day \
			or not is_instance_valid(_buildings) or not is_instance_valid(_buildings.level) \
			or _buildings.level.layout_kind != "compact":
		return
	_last_recovered_day = day
	if is_instance_valid(_player):
		_player.restore_health()
	for actor: Variant in _followers:
		if is_instance_valid(actor) and actor is PlayerController:
			actor.restore_health()
	for building in _buildings.get_buildings():
		building.restore_health()
	for battery in _buildings.get_platform_batteries():
		battery.restore_health()
	if is_instance_valid(_gates):
		for gate in _gates.get_gates():
			gate.restore_health()
	if is_instance_valid(_core):
		_core.restore_health()


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	_session = null
