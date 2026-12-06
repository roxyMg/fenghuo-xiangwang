class_name PlayerController
extends CharacterBody2D
## The commander moves against map collision and fires through an injected weapon.

signal health_changed(current: int, maximum: int)
signal died

const COMBATANT_SCRIPT = preload("res://scripts/actors/combatant.gd")
const UNIT_VISUAL_SCRIPT = preload("res://scripts/actors/unit_visual.gd")
const HIT_FLASH_DURATION: float = 0.15

@export var speed: float = 180.0
@export var movement_bounds: Rect2 = Rect2(64, 176, 800, 448)
@export_range(1, 10000, 1) var max_health: int = 100

var health: int:
	get:
		return _health
var is_dead: bool:
	get:
		return _health == 0

var _combat: Combatant
var _health: int = 100
var _simulation_enabled: bool = true
var _facing := Vector2.DOWN
var _hit_flash: float = 0.0
var _unit_visual: UnitVisual


func _ready() -> void:
	_combat = COMBATANT_SCRIPT.new()
	_combat.name = "Weapon"
	add_child(_combat)
	_combat.shot_fired.connect(_on_weapon_shot_fired)
	_unit_visual = UNIT_VISUAL_SCRIPT.new()
	_unit_visual.configure(_get_visual_kind(), global_position)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	max_health = clampi(max_health, 1, 10000)
	_health = max_health
	_sync_weapon_activity()
	health_changed.emit(_health, max_health)
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if not _simulation_enabled or is_dead:
		velocity = Vector2.ZERO
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		velocity = Vector2.ZERO
		return
	velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * speed
	move_and_slide()
	position = position.clamp(movement_bounds.position, movement_bounds.end)
	if not velocity.is_zero_approx():
		_facing = velocity.normalized()
		queue_redraw()


## Follower overrides physics movement but inherits this visual-only timer.
func _process(delta: float) -> void:
	if not _simulation_enabled:
		return
	_hit_flash = maxf(0.0, _hit_flash - maxf(0.0, delta))
	_unit_visual.advance(delta, global_position, _facing, _get_visual_attack_stage())
	queue_redraw()


## Dependencies are the current run's wave registry and single session owner.
func bind_combat(wave: WaveManager, session: GameSession) -> void:
	_combat.bind(wave, session)
	_sync_weapon_activity()


## Fire toward a global world point; false means the phase or cooldown forbids it.
## The map entry calls this only for an unhandled attack action in the play area.
func attack_at(world_position: Vector2) -> bool:
	if not _simulation_enabled or is_dead or _combat == null:
		return false
	if not _combat.fire_at(world_position):
		return false
	_facing = global_position.direction_to(world_position)
	queue_redraw()
	return true


## Reference-map inspection pauses movement, weapon cooldowns and firing.
func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	velocity = Vector2.ZERO
	_sync_weapon_activity()


## Reject invalid or post-death hits; one death event is sent for each living life.
func take_damage(amount: int) -> bool:
	if amount <= 0 or is_dead:
		return false
	_health = maxi(0, _health - amount)
	var died_now := is_dead
	_hit_flash = 0.0 if died_now else HIT_FLASH_DURATION
	if died_now:
		velocity = Vector2.ZERO
	_sync_weapon_activity()
	health_changed.emit(_health, max_health)
	if died_now:
		died.emit()
	queue_redraw()
	return true


## Dawn repairs living actors without cancelling a fallen actor's recovery journey.
func restore_health() -> bool:
	if is_dead or is_queued_for_deletion() or _health >= max_health:
		return false
	_health = max_health
	_hit_flash = 0.0
	health_changed.emit(_health, max_health)
	queue_redraw()
	return true


## Change only this actor's runtime maximum; optional refill revives for developer tests.
## Without refill, existing damage remains and current health is clamped to the new cap.
func set_max_health(value: int, refill: bool = true) -> bool:
	if value < 1 or value > 10000:
		return false
	var previous_maximum := max_health
	var previous_health := _health
	max_health = value
	_health = value if refill else mini(_health, value)
	if refill:
		_hit_flash = 0.0
	_sync_weapon_activity()
	if previous_maximum != max_health or previous_health != _health:
		health_changed.emit(_health, max_health)
	queue_redraw()
	return true


func _sync_weapon_activity() -> void:
	if is_instance_valid(_combat):
		_combat.set_simulation_enabled(_simulation_enabled and not is_dead)


func _get_visual_kind() -> String:
	return "commander"


func _get_visual_attack_stage() -> int:
	return 0


func _on_weapon_shot_fired(world_position: Vector2) -> void:
	_facing = global_position.direction_to(world_position)
	_unit_visual.begin_shot()


func _draw() -> void:
	if _unit_visual != null:
		_unit_visual.draw_on(self, _hit_flash > 0.0, is_dead)
	draw_rect(Rect2(-9, 12, 18, 2), Color("273b35"))
	draw_rect(Rect2(-9, 12, 18.0 * float(_health) / max_health, 2), Color("8bd3aa"))
