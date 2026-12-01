class_name RefugeCore
extends Node2D
## One refuge, one durability pool. The parent connects destruction to GameSession.

signal health_changed(current: int, maximum: int)
signal destroyed

@export_range(1, 100000, 1) var max_health: int = 100
@export var network_role: String = "source"
@export var grid_cell: Vector2i = Vector2i.ZERO

var _health: int = 0
var _is_destroyed: bool = false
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
