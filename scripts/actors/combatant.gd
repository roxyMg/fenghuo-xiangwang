class_name Combatant
extends Node2D
## Shared bow rules for the commander and mobile followers. No session writes.

signal shot_fired(world_position: Vector2)

const PROJECTILE_VISIBILITY = preload("res://scripts/systems/projectile_visibility.gd")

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
		var radius := float(enemy.call("get_target_radius")) \
			if enemy.has_method("get_target_radius") else arrow_hit_radius
		if perpendicular.length_squared() <= radius * radius \
				and _wall_hit(origin, enemy.global_position, _allows_water(enemy)).is_empty():
			selected = enemy
			selected_distance = along
	if selected != null:
		endpoint = selected.global_position
		selected.take_damage(attack_damage)
	else:
		var obstruction := _wall_hit(origin, endpoint)
		if not obstruction.is_empty():
			endpoint = obstruction["position"]
	_shot_end = endpoint
	_flash_remaining = 0.12
	_cooldown = attack_interval
	shot_fired.emit(world_position)
	queue_redraw()
	return true


## Followers select the nearest visible target, using the same fire and hit rules.
func auto_attack() -> RouteEnemy:
	if not _can_fire():
		return null
	for enemy in _wave.get_focus_targets(global_position, attack_range):
		if _wall_hit(global_position, enemy.global_position, _allows_water(enemy)).is_empty():
			fire_at(enemy.global_position)
			return enemy
	var selected: RouteEnemy = null
	var selected_distance := attack_range * attack_range
	for enemy in _wave.get_enemies():
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		var distance := global_position.distance_squared_to(enemy.global_position)
		if distance > selected_distance:
			continue
		if not _wall_hit(global_position, enemy.global_position, _allows_water(enemy)).is_empty():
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


func _allows_water(enemy: RouteEnemy) -> bool:
	return enemy.get_meta("assault_entry_state", "") in ["disembarking", "climbing"] \
		or (enemy.has_method("allows_water_shots") and bool(enemy.call("allows_water_shots")))


func _wall_hit(origin: Vector2, endpoint: Vector2, allow_water: bool = false) -> Dictionary:
	var map: Node2D = _wave.call("get_combat_level") if is_instance_valid(_wave) \
		and _wave.has_method("get_combat_level") else null
	return PROJECTILE_VISIBILITY.obstruction(map, get_world_2d().direct_space_state,
		origin, endpoint, allow_water)
