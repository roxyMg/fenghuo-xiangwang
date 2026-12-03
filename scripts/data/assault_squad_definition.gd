class_name AssaultSquadDefinition
extends Resource
## Reusable preset only; health, transport progress and release flags live on actors.

@export_enum("boat", "ladder") var carrier_kind: String = "boat"
@export var passenger_kinds: Array[String] = [
	"sword_raider", "sword_raider", "sword_raider", "sword_raider",
	"elite_swordsman", "spearman"]
@export_range(1, 10000, 1) var max_health: int = 72
@export var speed: float = 52.0
@export var deploy_duration: float = 1.6


## Enemy IDs are resolved by Wave's registry so future kinds need no actor changes.
func is_valid() -> bool:
	if carrier_kind not in ["boat", "ladder"] or passenger_kinds.is_empty() \
			or max_health <= 0 or not is_finite(speed) or speed <= 0.0 \
			or not is_finite(deploy_duration) or deploy_duration < 0.0:
		return false
	for kind in passenger_kinds:
		if kind.strip_edges().is_empty():
			return false
	return true
