class_name GameSession
extends Node
## One owner for run phase and materials. No spawning, combat or UI code here.

signal phase_changed(phase: int, day: int)
signal materials_changed(amount: int)

enum Phase { PREPARATION, NIGHT, DAWN, FINISHED }

@export var rules: SessionRules = preload("res://data/rules/default_session.tres")

var phase: Phase = Phase.PREPARATION
var day: int = 1
var materials: int = 0


func _ready() -> void:
	reset_run()


func reset_run() -> void:
	day = 1
	materials = rules.initial_materials
	phase = Phase.PREPARATION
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
		materials += rules.daily_materials
		materials_changed.emit(materials)
		_set_phase(Phase.PREPARATION)
	return true


func try_spend_materials(amount: int) -> bool:
	if phase not in [Phase.PREPARATION, Phase.NIGHT]:
		return false
	if amount <= 0 or amount > materials:
		return false
	materials -= amount
	materials_changed.emit(materials)
	return true


func _set_phase(next_phase: Phase) -> void:
	phase = next_phase
	phase_changed.emit(phase, day)
