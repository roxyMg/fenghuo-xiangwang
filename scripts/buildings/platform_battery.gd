class_name PlatformBattery
extends DefenseBuilding
## A fixed bow garrison searches the full circle and shares the signal rules.

signal upgrade_changed(level: int)

var platform_id: String = ""
var display_name: String = ""
var facing := Vector2.RIGHT
var half_angle_degrees: float = 60.0
var upgrade_level: int:
	get:
		return _upgrade_level
var _uses_painted_platform: bool = false
var _upgrade_level: int = 1
var _base_attack_range: float = -1.0
var _base_damage: int = -1


## Copy static map data into this run's battery; retain no marker or Level reference.
## facing is stored as a world-space direction, like enemy global positions.
func configure(marker: Marker2D, map: YongchangGraybox) -> void:
	platform_id = str(marker.name)
	display_name = str(marker.get_meta("label", platform_id))
	global_position = marker.global_position
	grid_cell = map.world_to_cell(global_position)
	tower_kind = "arrow"
	_uses_painted_platform = map.has_node("ConfirmedMapArt")
	_base_attack_range = float(marker.get_meta("range", 160.0))
	if _base_damage < 0:
		_base_damage = damage
	_apply_upgrade_stats()
	half_angle_degrees = float(marker.get_meta("half_angle_degrees", 60.0))
	var map_facing: Vector2 = marker.get_meta("facing", Vector2.RIGHT)
	facing = map.global_transform.basis_xform(map_facing).normalized()
	if facing.is_zero_approx():
		facing = Vector2.RIGHT
	queue_redraw()


## Price for the next level, or zero once this instance reaches its maximum.
func get_upgrade_cost() -> int:
	if _upgrade_level > DefenseRules.PLATFORM_UPGRADE_COSTS.size():
		return 0
	return DefenseRules.PLATFORM_UPGRADE_COSTS[_upgrade_level - 1]


## DefenseCommand validates ownership, phase and payment before requesting this.
func apply_upgrade() -> bool:
	if not is_operational or is_queued_for_deletion() or get_upgrade_cost() <= 0:
		return false
	if _base_attack_range < 0.0:
		_base_attack_range = attack_range
	if _base_damage < 0:
		_base_damage = damage
	_upgrade_level += 1
	_apply_upgrade_stats()
	upgrade_changed.emit(_upgrade_level)
	queue_redraw()
	return true


func _apply_upgrade_stats() -> void:
	attack_range = _base_attack_range + DefenseRules.PLATFORM_RANGE_BONUSES[_upgrade_level - 1]
	damage = _base_damage + DefenseRules.PLATFORM_DAMAGE_BONUSES[_upgrade_level - 1]


func _target_is_in_range(enemy: RouteEnemy) -> bool:
	if not is_instance_valid(enemy) or enemy.is_dead:
		return false
	var offset := enemy.global_position - global_position
	return offset.length() <= effective_range


func _draw() -> void:
	if _uses_painted_platform:
		var badge := Color("528b9e") if is_connected else Color("778083")
		for x in [-4.0, 4.0]:
			var point := Vector2(x, 2.0)
			draw_circle(point, 3.0, Color("323b3c"))
			draw_circle(point, 2.0, badge)
		_draw_attack_trace()
		_draw_upgrade_badge()
		return
	_draw_prototype_art()
	_draw_attack_trace()
	var accent := Color("83d0d9") if is_connected else Color("929da0")
	# Two blue garrison marks distinguish a fixed staffed battery from a ground tower.
	for x in [-8.0, 8.0]:
		draw_circle(Vector2(x, 13), 4.0, Color("4b9fc0"))
		draw_circle(Vector2(x, 13), 4.0, accent, false, 1.0)
	draw_arc(Vector2.ZERO, 23.0, 0, TAU, 32, accent, 1.3)
	_draw_upgrade_badge()


func _draw_upgrade_badge() -> void:
	for index in range(_upgrade_level - 1):
		draw_circle(Vector2(13 + index * 5, -12), 2.0, Color("e0c585"))
