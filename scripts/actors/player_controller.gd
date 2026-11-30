class_name PlayerController
extends CharacterBody2D
## The commander moves against map collision and fires through an injected weapon.

signal health_changed(current: int, maximum: int)
signal died

const COMBATANT_SCRIPT = preload("res://scripts/actors/combatant.gd")

@export var speed: float = 180.0
@export var movement_bounds: Rect2 = Rect2(64, 176, 800, 448)
@export_range(1, 10000, 1) var max_health: int = 100

var health: int:
	get: return _health
var is_dead: bool:
	get: return _health == 0

var _combat: Combatant
var _health: int = 100
var _simulation_enabled: bool = true
var _facing := Vector2.DOWN
var _sprite: AnimatedSprite2D
var _anim_facing := "down"

## Generated art variant; followers override to the spearman in _init().
@export var sprite_variant: String = "soldier_swordsman"

const FRAMES := preload("res://assets/art/actors/character_frames.tres")


func _ready() -> void:
	_combat = COMBATANT_SCRIPT.new()
	_combat.name = "Weapon"
	add_child(_combat)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "BodySprite"
	_sprite.sprite_frames = FRAMES
	_sprite.centered = false
	_sprite.offset = Vector2(-96, -204)
	_sprite.scale = Vector2.ONE * 0.25
	_sprite.z_index = -1
	add_child(_sprite)
	_play_body_anim("idle")
	max_health = clampi(max_health, 1, 10000)
	_health = max_health
	_sync_weapon_activity()
	health_changed.emit(_health, max_health)
	queue_redraw()


func _process(_delta: float) -> void:
	if _sprite == null:
		return
	_sprite.visible = not is_dead
	if is_dead:
		_sprite.pause()
		return
	_play_body_anim("walk" if velocity.length() > 5.0 else "idle")


func _play_body_anim(mode: String) -> void:
	var facing := _anim_facing
	if absf(_facing.x) > absf(_facing.y):
		facing = "right" if _facing.x > 0.0 else "left"
	elif absf(_facing.y) > 0.0:
		facing = "down" if _facing.y > 0.0 else "up"
	var animation := "%s_%s_%s" % [sprite_variant, mode, facing]
	if facing != _anim_facing or _sprite.animation != animation:
		_anim_facing = facing
		if _sprite.sprite_frames.has_animation(animation):
			_sprite.play(animation)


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
	if died_now:
		velocity = Vector2.ZERO
	_sync_weapon_activity()
	health_changed.emit(_health, max_health)
	if died_now:
		died.emit()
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
	_sync_weapon_activity()
	if previous_maximum != max_health or previous_health != _health:
		health_changed.emit(_health, max_health)
	queue_redraw()
	return true


func _sync_weapon_activity() -> void:
	if is_instance_valid(_combat):
		_combat.set_simulation_enabled(_simulation_enabled and not is_dead)


func _draw() -> void:
	# The body is the generated sprite; only the state mark and the health bar remain here.
	if is_dead:
		draw_circle(Vector2(0, 0), 12.0, Color("69736f"))
	draw_rect(Rect2(-16, 26, 32, 4), Color("273b35"))
	draw_rect(Rect2(-16, 26, 32.0 * float(_health) / max_health, 4), Color("8bd3aa"))
