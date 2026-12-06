class_name RefugeCore
extends Node2D
## One refuge, one durability pool. The parent connects destruction to GameSession.

signal health_changed(current: int, maximum: int)
signal destroyed
signal upgrade_changed(level: int)

@export_range(1, 100000, 1) var max_health: int = 100
@export var network_role: String = "source"
@export var grid_cell: Vector2i = Vector2i.ZERO

var _health: int = 0
var _is_destroyed: bool = false
var _upgrade_level: int = 1
var upgrade_level: int:
	get:
		return _upgrade_level
var focus_unlocked: bool:
	get:
		return _upgrade_level >= 2 and is_operational
var health: int:
	get:
		return _health
var is_destroyed: bool:
	get:
		return _is_destroyed
var is_operational: bool:
	get:
		return health > 0 and not is_destroyed


func _ready() -> void:
	max_health = maxi(1, max_health)
	_health = max_health


## The command system owns payment. Upgrading never heals or revives the refuge.
func apply_upgrade() -> bool:
	if not is_operational or is_queued_for_deletion() or _upgrade_level >= 2:
		return false
	_upgrade_level = 2
	upgrade_changed.emit(_upgrade_level)
	return true


func restore_health() -> bool:
	if not is_operational or is_queued_for_deletion() or _health >= max_health:
		return false
	_health = max_health
	health_changed.emit(_health, max_health)
	queue_redraw()
	return true


## Apply positive damage once; invalid or post-destruction requests change nothing.
func take_damage(amount: int) -> bool:
	if amount <= 0 or is_destroyed:
		return false
	_health = maxi(0, health - amount)
	var destroyed_now := health == 0
	# Set the terminal state before notifying listeners, including reentrant callers.
	if destroyed_now:
		_is_destroyed = true
	health_changed.emit(health, max_health)
	if destroyed_now:
		destroyed.emit()
	return true
