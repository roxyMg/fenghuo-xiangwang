class_name PlatformBattery
extends DefenseBuilding
## A fixed bow garrison searches the full circle and shares the signal rules.

var platform_id: String = ""
var display_name: String = ""
var facing := Vector2.RIGHT
var half_angle_degrees: float = 60.0


func _init() -> void:
	# The generated bastion art (baked map overlay) shows the tower; only the
	# garrison marks and range ring stay drawn by this node.
	draw_body = false


## Copy static map data into this run's battery; retain no marker or Level reference.
## facing is stored as a world-space direction, like enemy global positions.
func configure(marker: Marker2D, map: YongchangGraybox) -> void:
	platform_id = str(marker.name)
	display_name = str(marker.get_meta("label", platform_id))
	global_position = marker.global_position
	grid_cell = map.world_to_cell(global_position)
	tower_kind = "arrow"
	attack_range = float(marker.get_meta("range", 160.0))
	half_angle_degrees = float(marker.get_meta("half_angle_degrees", 60.0))
	var map_facing: Vector2 = marker.get_meta("facing", Vector2.RIGHT)
	facing = map.global_transform.basis_xform(map_facing).normalized()
	if facing.is_zero_approx():
		facing = Vector2.RIGHT
	queue_redraw()


func _target_is_in_range(enemy: RouteEnemy) -> bool:
	if not is_instance_valid(enemy) or enemy.is_dead:
		return false
	var offset := enemy.global_position - global_position
	return offset.length() <= effective_range


func _draw() -> void:
	super._draw()
	var accent := Color("83d0d9") if is_connected else Color("929da0")
	# Two blue garrison marks distinguish a fixed staffed battery from a ground tower.
	for x in [-8.0, 8.0]:
		draw_circle(Vector2(x, 13), 4.0, Color("4b9fc0"))
		draw_circle(Vector2(x, 13), 4.0, accent, false, 1.0)
	draw_arc(Vector2.ZERO, 23.0, 0, TAU, 32, accent, 1.3)
