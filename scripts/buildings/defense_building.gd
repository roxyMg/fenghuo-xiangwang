class_name DefenseBuilding
extends Node2D
## A light arrow emplacement or signal relay; runtime state belongs to this instance.

signal destroyed(building: DefenseBuilding)

@export_enum("arrow", "signal", "outpost", "barricade") var tower_kind: String = "arrow"
@export var max_health: int = 60
@export var attack_range: float = 128.0
@export var attack_interval: float = 1.0
@export var damage: int = 4

var grid_cell := Vector2i.ZERO
var is_connected: bool = false
var health: int = 60
var network_role: String:
	get:
		if tower_kind == "barricade":
			return "none"
		return "terminal" if tower_kind == "arrow" else "relay"
var is_operational: bool:
	get: return health > 0
var effective_range: float:
	get: return attack_range * (1.0 if is_connected else 0.5)
var effective_interval: float:
	get: return attack_interval / (1.0 if is_connected else 0.3)

var _wave: WaveManager
var _session: GameSession
var _cooldown: float = 0.0
var _trace_time: float = 0.0
var _trace_end := Vector2.ZERO
var _simulation_enabled: bool = true
## Wall batteries draw the generated bastion art instead of this placeholder body;
## ground towers keep the drawn body. The trace line always stays visible.
var draw_body: bool = true


func _ready() -> void:
	health = max_health
	z_index = 7
	if draw_body:
		_build_kind_sprite()


## Ground facilities draw the generated sprite for their kind; wall batteries keep
## draw_body = false and read the bastion art from the baked map overlay instead.
func _build_kind_sprite() -> void:
	var sprite_name := ""
	match tower_kind:
		"arrow":
			sprite_name = "arrow_tower"
		"signal":
			sprite_name = "signal_tower"
		"outpost":
			sprite_name = "outpost_tower"
		"barricade":
			sprite_name = "barricade"
	if sprite_name.is_empty():
		return
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/art/sprites.json"))
	var entry: Dictionary = manifest["sprites"][sprite_name]
	var sprite := Sprite2D.new()
	sprite.name = "KindSprite"
	sprite.texture = load(entry["path"])
	sprite.centered = false
	sprite.offset = -Vector2(entry["anchor"][0], entry["anchor"][1])
	sprite.scale = Vector2.ONE * 0.25
	# Below actors so a walking unit never disappears behind a tower base.
	sprite.z_index = -8
	add_child(sprite)
	draw_body = false


func _physics_process(delta: float) -> void:
	if not _simulation_enabled:
		return
	_trace_time = maxf(0.0, _trace_time - delta)
	queue_redraw()
	if not is_operational or tower_kind != "arrow" or not is_instance_valid(_session):
		return
	if _session.phase != GameSession.Phase.NIGHT or not is_instance_valid(_wave):
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown > 0.0:
		return
	var target: RouteEnemy = null
	var nearest := effective_range
	for enemy in _wave.get_enemies():
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		var distance := global_position.distance_to(enemy.global_position)
		if distance <= nearest and _target_is_in_range(enemy):
			nearest = distance
			target = enemy
	if target != null:
		_trace_end = to_local(target.global_position)
		_trace_time = 0.13
		_cooldown = effective_interval
		target.take_damage(damage)


func bind(wave: WaveManager, session: GameSession) -> void:
	_wave = wave
	_session = session


func set_connected(value: bool) -> void:
	var previous_interval := effective_interval
	is_connected = value and is_operational
	# Preserve progress through the current shot when the network changes speed.
	_cooldown *= effective_interval / previous_interval
	queue_redraw()


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value


## Reject non-positive damage and repeated destruction without further signals.
func take_damage(amount: int) -> bool:
	if amount <= 0 or not is_operational:
		return false
	health = maxi(0, health - amount)
	if health == 0:
		is_connected = false
		destroyed.emit(self)
		queue_free()
	queue_redraw()
	return true


## Fixed emplacements override this to constrain targets to their firing cone.
func _target_is_in_range(enemy: RouteEnemy) -> bool:
	return global_position.distance_to(enemy.global_position) <= effective_range


func _draw() -> void:
	var accent := Color("e9ce84") if is_connected else Color("9b9b87")
	if draw_body:
		draw_circle(Vector2(0, 5), 17, Color(0, 0, 0, 0.25))
		draw_rect(Rect2(-13, -13, 26, 26), Color("634e39"))
		draw_rect(Rect2(-13, -13, 26, 26), accent, false, 2.0)
		if network_role == "relay":
			draw_line(Vector2(0, 8), Vector2(0, -21), accent, 3)
			draw_colored_polygon(PackedVector2Array([
				Vector2(0, -22), Vector2(13, -17), Vector2(0, -12)]), Color("dc9854"))
			draw_arc(Vector2(0, -20), 8, PI, TAU, 12, accent, 1.5)
			draw_circle(Vector2(17, -18), 3.0,
				Color("8fdfa1") if is_connected else Color("d97767"))
			if tower_kind == "outpost":
				draw_circle(Vector2(0, -20), 5, Color("6bc6d1"))
				draw_line(Vector2(-8, 9), Vector2(8, 9), Color("6bc6d1"), 3.0)
		else:
			draw_arc(Vector2.ZERO, 9, -PI * 0.65, PI * 0.65, 16, accent, 2.0)
			draw_line(Vector2(-4, -8), Vector2(-4, 8), accent, 1.0)
			draw_line(Vector2(-8, 0), Vector2(12, 0), accent, 2.0)
	if _trace_time > 0.0:
		draw_line(Vector2.ZERO, _trace_end, Color("ffdf8b"), 2.0)
