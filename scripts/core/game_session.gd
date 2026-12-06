class_name GameSession
extends Node
## One owner for run phase and materials. No spawning, combat or UI code here.

signal phase_changed(phase: int, day: int)
signal materials_changed(amount: int)
signal materials_mode_changed(enabled: bool)
signal lumber_delivered(worker_id: int, amount: int)

enum Phase { PREPARATION, NIGHT, DAWN, FINISHED }

const FAILURE_CORE_DESTROYED := "core_destroyed"

@export var rules: SessionRules = preload("res://data/rules/default_session.tres")

var phase: Phase = Phase.PREPARATION
var day: int = 1
var materials: int = 0
var failure_reason: String = ""
var unlimited_materials: bool:
	get:
		return _unlimited_materials
var _unlimited_materials: bool = false
var _lumber_last_paid_day: Dictionary = {}
var _lumber_income_today: int = 0
var _lumber_total_income: int = 0
var lumber_income_today: int:
	get:
		return _lumber_income_today
var lumber_total_income: int:
	get:
		return _lumber_total_income


func _ready() -> void:
	reset_run()


func reset_run() -> void:
	day = 1
	materials = rules.initial_materials
	phase = Phase.PREPARATION
	failure_reason = ""
	_unlimited_materials = false
	_lumber_last_paid_day.clear()
	_lumber_income_today = 0
	_lumber_total_income = 0
	materials_mode_changed.emit(false)
	materials_changed.emit(materials)
	phase_changed.emit(phase, day)


func start_night() -> bool:
	if phase != Phase.PREPARATION:
		return false
	_set_phase(Phase.NIGHT)
	return true


func report_night_cleared() -> bool:
	# WaveManager must call only when spawning is over AND living enemies == 0.
	if phase != Phase.NIGHT:
		return false
	_set_phase(Phase.DAWN)
	return true


func advance_day() -> bool:
	if phase != Phase.DAWN:
		return false
	if day >= rules.total_nights:
		# Reaching this state alone is not a victory; outcome logic arrives in M2.
		_set_phase(Phase.FINISHED)
	else:
		day += 1
		_lumber_income_today = 0
		materials += rules.daily_materials
		materials_changed.emit(materials)
		_set_phase(Phase.PREPARATION)
	return true


func try_spend_materials(amount: int) -> bool:
	if phase not in [Phase.PREPARATION, Phase.NIGHT]:
		return false
	if not can_afford_materials(amount):
		return false
	if _unlimited_materials:
		return true
	materials -= amount
	materials_changed.emit(materials)
	return true


## The build registry verifies one live purchase before requesting its refund.
## Zero is valid for a building placed without payment in developer mode.
func try_refund_demolition(amount: int) -> bool:
	if phase != Phase.PREPARATION or amount < 0:
		return false
	if amount > 0:
		materials += amount
		materials_changed.emit(materials)
	return true


## A rescued worker earns only after a completed daytime return, starting on
## the day after rescue. Repeated callbacks cannot mint a second daily payment.
func grant_lumber_delivery(worker_id: int, rescued_day: int, amount: int) -> bool:
	if phase != Phase.PREPARATION or worker_id <= 0 or rescued_day < 1 \
			or rescued_day >= day or amount <= 0 or amount > 100 \
			or int(_lumber_last_paid_day.get(worker_id, 0)) == day:
		return false
	_lumber_last_paid_day[worker_id] = day
	_lumber_income_today += amount
	_lumber_total_income += amount
	materials += amount
	materials_changed.emit(materials)
	lumber_delivered.emit(worker_id, amount)
	return true


## Development-only switch: retain the finite reserve and all placement/phase rules.
func set_unlimited_materials(enabled: bool) -> void:
	if _unlimited_materials == enabled:
		return
	_unlimited_materials = enabled
	materials_mode_changed.emit(enabled)


func can_afford_materials(amount: int) -> bool:
	return amount > 0 and (_unlimited_materials or amount <= materials)


## End the active run when its single refuge core is destroyed; repeat reports fail.
func report_core_destroyed() -> bool:
	if phase == Phase.FINISHED:
		return false
	failure_reason = FAILURE_CORE_DESTROYED
	_set_phase(Phase.FINISHED)
	return true


func _set_phase(next_phase: Phase) -> void:
	phase = next_phase
	phase_changed.emit(phase, day)
