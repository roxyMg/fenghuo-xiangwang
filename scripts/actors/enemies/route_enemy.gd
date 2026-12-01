class_name RouteEnemy
extends Node2D
## Raider enemy on a copied world-space route; the route survives map comparison/replacement.

signal died(enemy: RouteEnemy)
signal reached_core(enemy: RouteEnemy)
signal health_changed(current: int, maximum: int)

const FRAMES := preload("res://assets/art/actors/character_frames.tres")

@export var speed: float = 90.0
@export_range(1, 10000, 1) var max_health: int = 12
@export_range(1, 10000, 1) var core_damage: int = 8
@export_range(0.1, 10.0, 0.1) var core_attack_interval: float = 1.0
@export var core_attack_distance: float = 32.0

var health: int:
	get:
		return _health
var is_dead: bool:
	get:
		return _is_dead
var progress: float:
	get:
		return _progress
var route_length: float:
	get:
		return _route_length
var has_reached_endpoint: bool:
	get:
		return _has_reached_endpoint
var route_id: String = ""

var _health: int = 12
var _is_dead: bool = false
var _progress: float = 0.0
var _route_length: float = 0.0
var _has_reached_endpoint: bool = false
var _can_attack_core: bool = false
var _simulation_enabled: bool = true
var _points := PackedVector2Array()
var _next_point: int = 1
var _core: RefugeCore
var _attack_timer: float = 0.0
var _hit_flash: float = 0.0
var _sprite: AnimatedSprite2D
var _anim_facing_name := "down"
var _facing_dir := Vector2.DOWN
var _last_position := Vector2.ZERO
var _gate_manager: GateManager
var _blocking_gate: GateController
# Keep the query dependency structural: BuildManager preloads defense scenes.
var _build_manager: Node
var _blocking_barricade: Barricade


func _ready() -> void:
	z_index = 12
	_health = maxi(1, max_health)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "BodySprite"
	_sprite.sprite_frames = FRAMES
	_sprite.centered = false
	_sprite.offset = Vector2(-96, -204)
	_sprite.scale = Vector2.ONE * 0.25
	_sprite.z_index = -1
	add_child(_sprite)
	_sprite.play("wokou_raider_walk_down")
	queue_redraw()


func _process(_delta: float) -> void:
	if _sprite == null:
		return
	_sprite.modulate = Color(1.8, 1.5, 1.4) if _hit_flash > 0.0 else Color.WHITE
	if _is_dead:
		_sprite.pause()
		return
	var moved := global_position - _last_position
	_last_position = global_position
	if moved.length() > 0.8:
		_facing_dir = moved
	var facing := _anim_facing_name
	if absf(_facing_dir.x) > absf(_facing_dir.y):
		facing = "right" if _facing_dir.x > 0.0 else "left"
	elif absf(_facing_dir.y) > 0.0:
		facing = "down" if _facing_dir.y > 0.0 else "up"
	var mode := "walk" if moved.length() > 0.8 else "idle"
	var animation := "wokou_raider_%s_%s" % [mode, facing]
	if facing != _anim_facing_name or _sprite.animation != animation:
		_anim_facing_name = facing
		if _sprite.sprite_frames.has_animation(animation):
			_sprite.play(animation)


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or _is_dead or _points.size() < 2:
		return
	if not is_instance_valid(_core) or _core.is_destroyed:
		return
	_hit_flash = maxf(0.0, _hit_flash - delta)
	if is_instance_valid(_blocking_barricade) and _blocking_barricade.is_blocking:
		_attack_timer -= delta
		if _attack_timer <= 0.0:
			_attack_timer = maxf(0.1, core_attack_interval)
			_blocking_barricade.take_damage(core_damage)
	elif is_instance_valid(_blocking_gate) and _blocking_gate.is_blocking:
		_attack_timer -= delta
		if _attack_timer <= 0.0:
			_attack_timer = maxf(0.1, core_attack_interval)
			_blocking_gate.take_damage(core_damage)
	elif not _has_reached_endpoint:
		if is_instance_valid(_blocking_barricade):
			_blocking_barricade = null
			_attack_timer = 0.0
		if is_instance_valid(_blocking_gate):
			_blocking_gate = null
			_attack_timer = 0.0
		_advance_along_route(maxf(0.0, speed) * delta)
	elif _can_attack_core:
		_attack_timer -= delta
		if _attack_timer <= 0.0:
			_attack_timer = maxf(0.1, core_attack_interval)
			_core.take_damage(core_damage)
	queue_redraw()


## Copy a route in world coordinates. Invalid routes/cores leave this actor unchanged.
func configure(route: Path2D, core: RefugeCore) -> bool:
	if not is_instance_valid(route) or route.curve == null:
		return false
	if not is_instance_valid(core) or core.is_destroyed:
		return false
	var baked := route.curve.get_baked_points()
	if baked.size() < 2:
		return false
	var points := PackedVector2Array()
	var length: float = 0.0
	for point in baked:
		var world_point: Vector2 = route.to_global(point)
		if not points.is_empty():
			length += points[-1].distance_to(world_point)
		points.append(world_point)
	if is_zero_approx(length):
		return false
	_points = points
	_route_length = length
	_core = core
	route_id = str(route.name)
	_health = maxi(1, max_health)
	_is_dead = false
	_progress = 0.0
	_next_point = 1
	_has_reached_endpoint = false
	_attack_timer = 0.0
	_hit_flash = 0.0
	_blocking_gate = null
	_blocking_barricade = null
	# RefugeCore uses the map origin; grid_cell identifies its flag-platform centre.
	var flag_position := core.to_global(Vector2(core.grid_cell) * 32.0 + Vector2.ONE * 16.0)
	_can_attack_core = points[-1].distance_to(flag_position) <= core_attack_distance
	global_position = points[0]
	queue_redraw()
	return true


## Positive damage is accepted once per living actor; death emits exactly once.
func take_damage(amount: int) -> bool:
	if amount <= 0 or _is_dead:
		return false
	_health = maxi(0, _health - amount)
	_hit_flash = 0.12
	var died_now := _health == 0
	if died_now:
		_is_dead = true
	health_changed.emit(_health, max_health)
	if died_now:
		died.emit(self)
		queue_free()
	queue_redraw()
	return true


## Adjust one live enemy's maximum health without changing shared resources.
func set_max_health(value: int, refill: bool = true) -> bool:
	if value <= 0 or _is_dead:
		return false
	max_health = value
	_health = value if refill else mini(_health, value)
	health_changed.emit(_health, max_health)
	queue_redraw()
	return true


func bind_gate_manager(value: GateManager) -> void:
	_gate_manager = value
	_blocking_gate = null


func bind_build_manager(value: Node) -> void:
	_build_manager = value
	_blocking_barricade = null


## Freeze both path progress and the core attack timer during reference inspection.
func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled


func _advance_along_route(distance: float) -> void:
	# Consume every crossed segment so a large frame never cuts across a corner.
	while distance > 0.0 and _next_point < _points.size():
		var target := _points[_next_point]
		var remaining := global_position.distance_to(target)
		var desired := global_position.move_toward(target, minf(distance, remaining))
		var gate: GateController = null
		var barricade: Barricade = null
		var gate_fraction := INF
		var barricade_fraction := INF
		if is_instance_valid(_gate_manager):
			gate = _gate_manager.get_blocking_gate(global_position, desired)
			if gate != null:
				gate_fraction = gate.segment_hit_fraction(global_position, desired,
					_gate_manager.enemy_clearance)
		if is_instance_valid(_build_manager):
			barricade = _build_manager.get_blocking_barricade(global_position, desired)
			if barricade != null:
				barricade_fraction = barricade.segment_hit_fraction(global_position, desired, 9.0)
		if gate != null or barricade != null:
			var fraction := minf(gate_fraction, barricade_fraction)
			var stopped := global_position.lerp(desired, maxf(0.0, fraction))
			_progress += global_position.distance_to(stopped)
			global_position = stopped
			if gate_fraction <= barricade_fraction:
				_blocking_gate = gate
			else:
				_blocking_barricade = barricade
			_attack_timer = 0.0
			return
		if distance >= remaining:
			global_position = target
			distance -= remaining
			_progress += remaining
			_next_point += 1
		else:
			global_position = global_position.move_toward(target, distance)
			_progress += distance
			distance = 0.0
	if _next_point >= _points.size():
		_progress = _route_length
		_has_reached_endpoint = true
		if _can_attack_core:
			reached_core.emit(self)


func _draw() -> void:
	# The raider body is the generated sprite; only the endpoint ring and health bar remain.
	if _has_reached_endpoint:
		draw_arc(Vector2.ZERO, 12.0, 0.0, TAU, 20, Color("f4b873"), 1.0)
	draw_rect(Rect2(-11, -16, 22, 3), Color("472c2a"))
	draw_rect(Rect2(-11, -16, 22.0 * float(_health) / maxi(1, max_health), 3),
		Color("f0c69b"))
