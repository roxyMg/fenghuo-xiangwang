class_name TigerEmplacement
extends DefenseBuilding
## Short-range scatter cannon. The ignition locks a direction; damage uses a snapshot.

const PROJECTILE_VISIBILITY = preload("res://scripts/systems/projectile_visibility.gd")
# Texture, upright display rectangle, and muzzle in local world coordinates.
# Keep all four bodies inside the 32-wide emplacement without stretching the source.
const CANNON_ART := {
	"up": [preload("res://assets/art/buildings/yongchang_tiger_01/up.png"),
		Rect2(-16, -26, 32, 49), Vector2(0, -24)],
	"right": [preload("res://assets/art/buildings/yongchang_tiger_01/right.png"),
		Rect2(-16, -10, 32, 17), Vector2(15, -4)],
	"down": [preload("res://assets/art/buildings/yongchang_tiger_01/down.png"),
		Rect2(-16, -21, 32, 40), Vector2(0, 14)],
	"left": [preload("res://assets/art/buildings/yongchang_tiger_01/left.png"),
		Rect2(-16, -10, 32, 17), Vector2(-15, -4)],
}

@export var half_angle_degrees: float = DefenseRules.TIGER_HALF_ANGLE_DEGREES
@export var ignition_seconds: float = DefenseRules.TIGER_IGNITION_SECONDS

var _facing := Vector2.RIGHT
var _ignition_remaining: float = 0.0
var _smoke_remaining: float = 0.0
var _scatter_remaining: float = 0.0


func _init() -> void:
	tower_kind = "tiger"
	max_health = DefenseRules.TIGER_MAX_HEALTH
	damage = DefenseRules.TIGER_DAMAGE
	attack_range = DefenseRules.TIGER_RANGE
	attack_interval = DefenseRules.TIGER_INTERVAL
	footprint_size = DefenseRules.BUILD_FOOTPRINTS[tower_kind]


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or not is_operational or delta <= 0.0 \
			or not is_instance_valid(_session) or not is_instance_valid(_wave):
		return
	if _session.phase != GameSession.Phase.NIGHT:
		# A new day cannot resume an unspent ignition from the preceding night.
		if _session.phase != GameSession.Phase.FINISHED and _ignition_remaining > 0.0:
			_ignition_remaining = 0.0
			queue_redraw()
		return
	_smoke_remaining = maxf(0.0, _smoke_remaining - delta)
	_scatter_remaining = maxf(0.0, _scatter_remaining - delta)
	queue_redraw()
	if _ignition_remaining > 0.0:
		_ignition_remaining = maxf(0.0, _ignition_remaining - delta)
		if _ignition_remaining <= 0.0:
			_fire_scatter()
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown > 0.0:
		return
	var target := get_attack_target()
	if target == null:
		return
	var direction := global_position.direction_to(target.global_position)
	if not direction.is_zero_approx():
		_facing = direction
	_ignition_remaining = maxf(0.01, ignition_seconds)


## World-space direction of the current or most recently ignited shot.
func get_facing() -> Vector2:
	return _facing


func get_combat_status() -> String:
	if _ignition_remaining > 0.0:
		return "点火 %.1f秒" % _ignition_remaining
	if _cooldown > 0.0:
		return "装填 %.1f秒" % _cooldown
	return "待敌"


func _target_is_visible(enemy: RouteEnemy) -> bool:
	var map := _wave.get_combat_level()
	var allow_water: bool = enemy.get_meta("assault_entry_state", "") in ["disembarking", "climbing"] \
		or (enemy.has_method("allows_water_shots") and bool(enemy.call("allows_water_shots")))
	return PROJECTILE_VISIBILITY.obstruction(map, get_world_2d().direct_space_state,
		global_position, enemy.global_position, allow_water).is_empty()


func _inside_scatter(enemy: RouteEnemy) -> bool:
	if not _is_legal_target(enemy):
		return false
	var offset := enemy.global_position - global_position
	if offset.is_zero_approx():
		return true
	return _facing.dot(offset.normalized()) >= cos(deg_to_rad(half_angle_degrees))


func _fire_scatter() -> void:
	# Filter the complete target set before applying damage: a broken ladder can
	# release new infantry synchronously, but those soldiers cannot take this shot.
	var targets: Array[RouteEnemy] = []
	for enemy in _wave.get_enemies():
		if _inside_scatter(enemy):
			targets.append(enemy)
	_cooldown = effective_interval
	_smoke_remaining = 0.65
	_scatter_remaining = 0.15
	for enemy in targets:
		if is_instance_valid(enemy) and not enemy.is_dead and not enemy.is_queued_for_deletion():
			enemy.take_damage(damage)
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2(0, 5), 0.0, Vector2(1.0, 0.48))
	draw_circle(Vector2.ZERO, 15, Color(0, 0, 0, 0.24))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var art: Array = CANNON_ART[_cannon_art_direction()]
	var tint := Color.WHITE if is_connected else Color("d0ceca")
	draw_texture_rect(art[0], art[1], false, tint)
	# Only the shot effects follow the exact aim. Each illustrated base stays upright.
	var muzzle: Vector2 = art[2]
	draw_set_transform(muzzle, _facing.angle(), Vector2.ONE)
	if _ignition_remaining > 0.0:
		draw_circle(Vector2(-13, -3), 2.0, Color("e3a24d"))
	if _scatter_remaining > 0.0:
		for angle in [-0.7, -0.35, 0.0, 0.35, 0.7]:
			draw_line(Vector2.ZERO, Vector2.RIGHT.rotated(angle) * 31,
				Color(0.91, 0.84, 0.63, _scatter_remaining / 0.15), 1.2)
	if _smoke_remaining > 0.0:
		var progress := 1.0 - _smoke_remaining / 0.65
		for index in range(3):
			draw_circle(Vector2(2 + progress * 18 + index * 7, -3 - index * 3),
				6 + progress * 7, Color(0.74, 0.75, 0.69, _smoke_remaining * 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_deployable_status()


func _cannon_art_direction() -> String:
	if absf(_facing.x) >= absf(_facing.y):
		return "right" if _facing.x >= 0.0 else "left"
	return "down" if _facing.y >= 0.0 else "up"
