class_name DefenseCommand
extends Node
## Owns upgrade purchases and the refuge skill timers for this one run.

signal state_changed

var focus_active: bool:
	get:
		return _focus_time_left > 0.0 and is_instance_valid(_session) \
			and _session.phase == GameSession.Phase.NIGHT
var focus_center: Vector2:
	get:
		return _focus_center
var focus_time_left: float:
	get:
		return _focus_time_left
var focus_cooldown_left: float:
	get:
		return _focus_cooldown_left

var _session: GameSession
var _level: YongchangGraybox
var _core: RefugeCore
var _build_manager: BuildManager
var _wave: WaveManager
var _simulation_enabled: bool = true
var _focus_center := Vector2.ZERO
var _focus_time_left: float = 0.0
var _focus_cooldown_left: float = 0.0
var _purchase_in_progress: bool = false


func _exit_tree() -> void:
	_unbind()


func _physics_process(delta: float) -> void:
	if not _is_usable_run() or _session.phase == GameSession.Phase.FINISHED \
			or delta <= 0.0 or not is_finite(delta):
		return
	var before := Vector2(_focus_time_left, _focus_cooldown_left)
	_focus_cooldown_left = maxf(0.0, _focus_cooldown_left - delta)
	if focus_active:
		_focus_time_left = maxf(0.0, _focus_time_left - delta)
		if _focus_time_left == 0.0:
			_wave.clear_focus_area()
	if before != Vector2(_focus_time_left, _focus_cooldown_left):
		state_changed.emit()


## Rebinding starts a fresh command lifecycle, leaving old providers unsubscribed.
func bind(session: GameSession, level: YongchangGraybox, core: RefugeCore,
		manager: BuildManager, wave: WaveManager) -> void:
	_unbind()
	_session = session
	_level = level
	_core = core
	_build_manager = manager
	_wave = wave
	_focus_time_left = 0.0
	_focus_cooldown_left = 0.0
	_focus_center = Vector2.ZERO
	_purchase_in_progress = false
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if is_instance_valid(_core):
		_core.destroyed.connect(_on_core_destroyed)
	state_changed.emit()


## H changes only the navigation surface. Levels and skill progress stay intact.
func set_level(level: YongchangGraybox) -> void:
	_level = level
	state_changed.emit()


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	state_changed.emit()


func get_platform_upgrade_cost(battery: PlatformBattery) -> int:
	return battery.get_upgrade_cost() if is_instance_valid(battery) else 0


func can_upgrade_platform(battery: PlatformBattery) -> bool:
	if not _can_purchase() or not is_instance_valid(battery) \
			or battery.is_queued_for_deletion() or not battery.is_operational \
			or battery not in _build_manager.get_platform_batteries():
		return false
	var cost := get_platform_upgrade_cost(battery)
	return cost > 0 and _session.can_afford_materials(cost)


## Validation precedes the sole GameSession payment; repeated/max-level requests fail.
func try_upgrade_platform(battery: PlatformBattery) -> bool:
	if not can_upgrade_platform(battery):
		return false
	_purchase_in_progress = true
	var paid := _session.try_spend_materials(get_platform_upgrade_cost(battery))
	var upgraded := paid and is_instance_valid(battery) and battery.apply_upgrade()
	_purchase_in_progress = false
	if upgraded:
		state_changed.emit()
	return upgraded


func get_refuge_upgrade_cost() -> int:
	return DefenseRules.REFUGE_UPGRADE_COST if is_instance_valid(_core) \
		and _core.upgrade_level < 2 else 0


func can_upgrade_refuge() -> bool:
	var cost := get_refuge_upgrade_cost()
	return _can_purchase() and cost > 0 and _session.can_afford_materials(cost)


func try_upgrade_refuge() -> bool:
	if not can_upgrade_refuge():
		return false
	_purchase_in_progress = true
	var paid := _session.try_spend_materials(get_refuge_upgrade_cost())
	var upgraded := paid and is_instance_valid(_core) and _core.apply_upgrade()
	_purchase_in_progress = false
	if upgraded:
		state_changed.emit()
	return upgraded


## The UI can enter targeting mode without inventing a trial map coordinate.
func can_prepare_focus() -> bool:
	return _is_usable_run() and _session.phase == GameSession.Phase.NIGHT \
		and _core.focus_unlocked and _focus_cooldown_left <= 0.0


## Target coordinates are global; an empty area is legal and can catch later arrivals.
func can_issue_focus(point: Vector2) -> bool:
	return can_prepare_focus() and point.is_finite() \
		and _level.map_bounds.has_point(_level.to_local(point))


func try_issue_focus(point: Vector2) -> bool:
	if not can_issue_focus(point) or not _wave.set_focus_area(point, DefenseRules.FOCUS_RADIUS):
		return false
	_focus_center = point
	_focus_time_left = DefenseRules.FOCUS_DURATION
	_focus_cooldown_left = DefenseRules.FOCUS_COOLDOWN
	state_changed.emit()
	return true


## Stop the order without refunding its cooldown, including on dawn or core loss.
func clear_focus() -> void:
	_focus_time_left = 0.0
	if is_instance_valid(_wave):
		_wave.clear_focus_area()
	state_changed.emit()


func _can_purchase() -> bool:
	return not _purchase_in_progress and _is_usable_run() \
		and _session.phase == GameSession.Phase.PREPARATION


func _is_usable_run() -> bool:
	return _simulation_enabled and is_inside_tree() and not get_tree().paused \
		and is_instance_valid(_session) and is_instance_valid(_level) \
		and _level.layout_kind == "compact" and is_instance_valid(_core) \
		and _core.is_operational and not _core.is_queued_for_deletion() \
		and is_instance_valid(_build_manager) and is_instance_valid(_wave)


func _on_phase_changed(phase: int, _day: int) -> void:
	if phase != GameSession.Phase.NIGHT:
		clear_focus()
	else:
		state_changed.emit()


func _on_core_destroyed() -> void:
	clear_focus()


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	if is_instance_valid(_core) and _core.destroyed.is_connected(_on_core_destroyed):
		_core.destroyed.disconnect(_on_core_destroyed)
	if is_instance_valid(_wave):
		_wave.clear_focus_area()
	_session = null
	_level = null
	_core = null
	_build_manager = null
	_wave = null
