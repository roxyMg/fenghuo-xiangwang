class_name Combatant
extends Node2D
## Shared bow rules for the commander and mobile followers. No session writes.

@export var attack_range: float = 150.0
@export var attack_damage: int = 4
@export var attack_interval: float = 0.55
@export var arrow_hit_radius: float = 12.0

var _wave: WaveManager
var _session: GameSession
var _simulation_enabled: bool = true
var _cooldown: float = 0.0
var _flash_remaining: float = 0.0
var _shot_end := Vector2.ZERO


func _physics_process(delta: float) -> void:
	if not _simulation_enabled:
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _flash_remaining > 0.0:
		_flash_remaining = maxf(0.0, _flash_remaining - delta)
		queue_redraw()


func _draw() -> void:
	if _flash_remaining <= 0.0:
		return
	var endpoint := to_local(_shot_end)
	draw_line(Vector2.ZERO, endpoint, Color("f4d994"), 2.0, true)
	var direction := endpoint.normalized()
	draw_line(endpoint, endpoint - direction.rotated(0.45) * 8.0, Color("fff0bf"), 2.0)
	draw_line(endpoint, endpoint - direction.rotated(-0.45) * 8.0, Color("fff0bf"), 2.0)


## Rebinding replaces references without retaining a former run's targets.
func bind(wave: WaveManager, session: GameSession) -> void:
	_wave = wave
	_session = session
	_cooldown = 0.0
	_flash_remaining = 0.0
	queue_redraw()


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	visible = enabled


## An arrow follows the aimed segment; map walls stop it before enemies behind them.
## A legal miss still uses the weapon cooldown and draws the shot.
func fire_at(world_position: Vector2) -> bool:
	if not _can_fire() or world_position.is_equal_approx(global_position):
		return false
	var origin := global_position
	var direction := origin.direction_to(world_position)
	var endpoint := origin + direction * attack_range
	var obstruction := _wall_hit(origin, endpoint)
	if not obstruction.is_empty():
		endpoint = obstruction["position"]
	var segment_length := origin.distance_to(endpoint)
	var selected: RouteEnemy = null
	var selected_distance := segment_length
	for enemy in _wave.get_enemies():
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		var offset := enemy.global_position - origin
		var along := offset.dot(direction)
		if along < 0.0 or along > selected_distance:
			continue
		var perpendicular := offset - direction * along
		if perpendicular.length_squared() <= arrow_hit_radius * arrow_hit_radius:
			selected = enemy
			selected_distance = along
	if selected != null:
		endpoint = selected.global_position
		selected.take_damage(attack_damage)
	_shot_end = endpoint
	_flash_remaining = 0.12
	_cooldown = attack_interval
	queue_redraw()
	return true


## Followers select the nearest visible target, using the same fire and hit rules.
func auto_attack() -> RouteEnemy:
	if not _can_fire():
		return null
	var selected: RouteEnemy = null
	var selected_distance := attack_range * attack_range
	for enemy in _wave.get_enemies():
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		var distance := global_position.distance_squared_to(enemy.global_position)
		if distance > selected_distance:
			continue
		if not _wall_hit(global_position, enemy.global_position).is_empty():
			continue
		selected = enemy
		selected_distance = distance
	if selected != null:
		fire_at(selected.global_position)
	return selected


func _can_fire() -> bool:
	return (
		_simulation_enabled and _cooldown <= 0.0
		and is_instance_valid(_wave) and is_instance_valid(_session)
		and _session.phase == GameSession.Phase.NIGHT
	)


func _wall_hit(origin: Vector2, endpoint: Vector2) -> Dictionary:
	var query := PhysicsRayQueryParameters2D.create(origin, endpoint, 1)
	return get_world_2d().direct_space_state.intersect_ray(query)
