class_name Follower
extends "res://scripts/actors/player_controller.gd"
## A mobile ally follows its commander or travels to a commanded guard position.

signal order_changed

enum OrderMode { FOLLOW, GUARD, ESCORT }

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")

@export var following_distance: float = 26.0
@export var trail_sample_distance: float = 4.0
@export var catch_up_multiplier: float = 1.15
@export var path_retry_interval: float = 0.8

var order_mode: OrderMode:
	get:
		return _order_mode
var guard_position: Vector2:
	get:
		return _guard_position
var has_reached_guard_position: bool:
	get:
		return _order_mode in [OrderMode.GUARD, OrderMode.ESCORT] and _guard_arrived
var is_order_blocked: bool:
	get:
		return _order_blocked
var escort_position: Vector2:
	get:
		return _escort_position
var escort_stage: String:
	get:
		return _escort_stage if _order_mode == OrderMode.ESCORT else ""
var escort_count: int:
	get:
		return _escort_count if _order_mode == OrderMode.ESCORT else 0

var _leader: CharacterBody2D
var _slot: int = 0
var _trail := PackedVector2Array()
var _last_leader_position := Vector2.ZERO
var _order_mode: OrderMode = OrderMode.FOLLOW
var _guard_position := Vector2.ZERO
var _guard_order_origin := Vector2.ZERO
var _guard_arrived: bool = false
var _order_blocked: bool = false
var _navigation_map: Node2D
var _gates: Node
var _obstacles: Node
var _order_path := PackedVector2Array()
var _path_index: int = 1
var _path_retry: float = 0.0
var _rejoining: bool = false
var _rejoin_goal := Vector2.ZERO
var _escort_position := Vector2.ZERO
var _escort_stage: String = "assembling"
var _escort_count: int = 0
var _escort_paused: bool = false
var _escort_speed_limit: float = 64.0


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or is_dead or not is_instance_valid(_leader):
		velocity = Vector2.ZERO
		return
	if delta <= 0.0:
		return
	_path_retry = maxf(0.0, _path_retry - delta)
	if _order_mode in [OrderMode.GUARD, OrderMode.ESCORT]:
		_advance_guard(delta)
	elif _rejoining:
		_advance_rejoin(delta)
	else:
		_sample_leader()
		_follow_trail(delta)
	var target := _combat.auto_attack()
	if is_instance_valid(target):
		_facing = global_position.direction_to(target.global_position)
	elif not velocity.is_zero_approx():
		_facing = velocity.normalized()
	queue_redraw()


## slot is zero-based; each follower keeps one more spacing behind the commander.
func bind(
	leader: CharacterBody2D, wave: WaveManager, session: GameSession, slot: int
) -> void:
	_leader = leader
	_slot = maxi(slot, 0)
	bind_combat(wave, session)
	speed = float(leader.get("speed"))
	movement_bounds = leader.get("movement_bounds")
	reset_following()


## Inject only this run's current map and pure blocker queries. H may replace Level.
func bind_navigation(map: Node2D, gates: Node = null, obstacles: Node = null) -> void:
	_navigation_map = map
	_gates = gates
	_obstacles = obstacles
	_path_retry = 0.0


## A follow command never teleports; a detached guard first rejoins by a clear path.
func command_follow() -> bool:
	if not _simulation_enabled or is_dead or not is_instance_valid(_leader):
		return false
	var goal := _leader.global_position
	var path := _find_path(goal)
	if path.is_empty():
		return false
	_order_mode = OrderMode.FOLLOW
	_clear_escort_activity()
	_guard_arrived = false
	_order_blocked = false
	_rejoining = true
	_rejoin_goal = goal
	_set_order_path(path)
	_trail.clear()
	_last_leader_position = goal
	_trail.append(goal)
	order_changed.emit()
	queue_redraw()
	return true


## A rejected point preserves the previous command. The exact point is not snapped.
func command_guard(point: Vector2) -> bool:
	if not _simulation_enabled or is_dead or not point.is_finite():
		return false
	var path := _find_path(point)
	if path.is_empty():
		return false
	_order_mode = OrderMode.GUARD
	_clear_escort_activity()
	_guard_position = point
	_guard_order_origin = point
	_guard_arrived = global_position.distance_to(point) <= 1.0
	_order_blocked = false
	_rejoining = false
	_set_order_path(path)
	order_changed.emit()
	queue_redraw()
	return true


## Escort owns one rally point; its evacuation manager supplies only trip progress.
## Rejecting an unreachable point leaves the current order and batch unchanged.
func command_escort(point: Vector2) -> bool:
	if not _simulation_enabled or is_dead or not point.is_finite():
		return false
	var path := _find_path(point, true)
	if path.is_empty():
		return false
	_order_mode = OrderMode.ESCORT
	_escort_position = point
	_escort_stage = "assembling"
	_escort_count = 0
	_escort_paused = false
	_guard_position = point
	_guard_arrived = global_position.distance_to(point) <= 1.0
	_order_blocked = false
	_rejoining = false
	_set_order_path(path)
	order_changed.emit()
	queue_redraw()
	return true


## Traffic may adjust an idle post by at most one friendly body diameter per order.
## Keep the original requested post so repeated passages cannot accumulate drift.
func can_yield_guard_to(point: Vector2) -> bool:
	return _order_mode == OrderMode.GUARD and _guard_arrived and point.is_finite() \
		and _guard_order_origin.distance_to(point) <= 12.0


func record_guard_yield() -> void:
	if not can_yield_guard_to(global_position):
		return
	_guard_position = global_position
	_order_path.clear()
	order_changed.emit()


## A trip destination is separate from the player's persistent rally point.
## A blocked trip keeps its requested endpoint and retries instead of teleporting.
func set_escort_destination(point: Vector2, stage: String) -> bool:
	if _order_mode != OrderMode.ESCORT or is_dead or not point.is_finite():
		return false
	_guard_position = point
	_guard_arrived = global_position.distance_to(point) <= 1.0
	_escort_stage = stage
	_escort_paused = false
	_set_order_path(_find_path(point, true))
	_order_blocked = _order_path.is_empty() and not _guard_arrived
	queue_redraw()
	return not _order_blocked


func set_escort_activity(stage: String, count: int, paused: bool = false,
		speed_limit: float = 64.0) -> void:
	if _order_mode != OrderMode.ESCORT:
		return
	_escort_stage = stage
	_escort_count = maxi(0, count)
	_escort_paused = paused
	_escort_speed_limit = maxf(1.0, speed_limit)
	queue_redraw()


func get_order_status() -> String:
	if is_dead:
		return "负伤退场"
	if is_order_blocked:
		return "通路受阻"
	match _order_mode:
		OrderMode.FOLLOW:
			return "跟随"
		OrderMode.GUARD:
			return "驻防" if _guard_arrived else "前往驻防"
		OrderMode.ESCORT:
			match _escort_stage:
				"to_refuge":
					return "护送入祠 · 等候乡民" if _escort_paused else "护送入祠"
				"unloading":
					return "护送 · 等待入祠"
				"returning":
					return "返回接应点"
			return "护送 · 集结%d/3" % _escort_count if _guard_arrived else "护送 · 前往接应点"
	return ""


func _clear_escort_activity() -> void:
	_escort_count = 0
	_escort_paused = false
	if is_instance_valid(_gates) and _gates.has_method("release_civilian_passage"):
		_gates.release_civilian_passage(self)


## Used when the viewer deliberately teleports the commander (Home/map switch).
## The spawn offset is tested against map collision before being applied.
func reset_following() -> void:
	_order_mode = OrderMode.FOLLOW
	_clear_escort_activity()
	_guard_arrived = false
	_order_blocked = false
	_rejoining = false
	_order_path.clear()
	_trail.clear()
	velocity = Vector2.ZERO
	if not is_instance_valid(_leader):
		return
	global_position = _leader.global_position
	# Bridges may block the default rear offset; try the other safe axes first.
	for direction in [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.UP]:
		var offset: Vector2 = direction * following_distance * (_slot + 1)
		if not test_move(global_transform, offset):
			global_position += offset
			break
	_last_leader_position = _leader.global_position
	_trail.append(_last_leader_position)
	_facing = Vector2.UP
	order_changed.emit()
	queue_redraw()


func _sample_leader() -> void:
	var current := _leader.global_position
	if current.distance_to(_last_leader_position) > 512.0:
		# Home explicitly calls reset_following; other leader relocation is walked.
		command_follow()
		return
	if current.distance_squared_to(_last_leader_position) >= pow(trail_sample_distance, 2):
		_trail.append(current)
		_last_leader_position = current


func _follow_trail(delta: float) -> void:
	while not _trail.is_empty() and global_position.distance_to(_trail[0]) < 1.0:
		_trail.remove_at(0)
	if _trail.is_empty():
		velocity = Vector2.ZERO
		return
	var remaining := global_position.distance_to(_trail[0])
	for index in range(1, _trail.size()):
		remaining += _trail[index - 1].distance_to(_trail[index])
	var available := remaining - following_distance * (_slot + 1)
	if available <= 1.0:
		velocity = Vector2.ZERO
		return
	var budget := minf(available, speed * catch_up_multiplier * delta)
	var initial_position := global_position
	# Consume several samples when catching up without cutting across their corners.
	for _step in range(32):
		if budget <= 0.01 or _trail.is_empty():
			break
		var difference := _trail[0] - global_position
		if difference.length() < 1.0:
			_trail.remove_at(0)
			continue
		var movement := minf(budget, difference.length())
		velocity = difference.normalized() * movement / delta
		var previous_position := global_position
		move_and_slide()
		var travelled := previous_position.distance_to(global_position)
		budget -= travelled
		if travelled < movement * 0.25:
			break
	velocity = (global_position - initial_position) / delta
	if velocity.length_squared() < 1.0 and available > following_distance \
			and _path_retry <= 0.0 and is_instance_valid(_navigation_map):
		command_follow()


func _find_path(goal: Vector2, escort_planning: bool = false) -> PackedVector2Array:
	if not is_instance_valid(_navigation_map):
		return PackedVector2Array()
	return NAVIGATION.find_path(_navigation_map, global_position, goal,
		_clearance(), _gates, _obstacles, escort_planning)


func _clearance() -> float:
	var collision := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision != null and collision.shape is CircleShape2D:
		return (collision.shape as CircleShape2D).radius \
			* maxf(absf(collision.global_scale.x), absf(collision.global_scale.y))
	return 7.5


func _set_order_path(path: PackedVector2Array) -> void:
	_order_path = path
	_path_index = 1
	_path_retry = maxf(0.2, path_retry_interval)


func _advance_guard(delta: float) -> void:
	if _order_mode == OrderMode.ESCORT and _escort_paused:
		velocity = Vector2.ZERO
		return
	if _guard_arrived:
		velocity = Vector2.ZERO
		return
	if _order_path.is_empty():
		if _path_retry <= 0.0:
			_set_order_path(_find_path(_guard_position, _order_mode == OrderMode.ESCORT))
		_order_blocked = _order_path.is_empty()
		velocity = Vector2.ZERO
		return
	_advance_order_path(delta)
	if global_position.distance_to(_guard_position) <= 1.0:
		_guard_arrived = true
		_order_blocked = false
		velocity = Vector2.ZERO
		order_changed.emit()


func _advance_rejoin(delta: float) -> void:
	_sample_leader()
	if not _rejoining:
		return
	if global_position.distance_to(_leader.global_position) \
			<= following_distance * (_slot + 1) + 2.0 \
			and NAVIGATION.segment_clear(_navigation_map, global_position,
				_leader.global_position, _clearance(), _gates, _obstacles):
		_rejoining = false
		_order_blocked = false
		_order_path.clear()
		velocity = Vector2.ZERO
		return
	if _order_path.is_empty() or _path_index >= _order_path.size():
		if _path_retry <= 0.0:
			_rejoin_goal = _leader.global_position
			_set_order_path(_find_path(_rejoin_goal))
		_order_blocked = _order_path.is_empty()
		velocity = Vector2.ZERO
		return
	_advance_order_path(delta)


func _advance_order_path(delta: float) -> void:
	var initial := global_position
	var travel_speed := minf(speed, _escort_speed_limit) \
		if _order_mode == OrderMode.ESCORT and _escort_stage == "to_refuge" else speed
	var budget := travel_speed * delta
	for _step in range(32):
		if budget <= 0.01 or _path_index >= _order_path.size():
			break
		var target := _order_path[_path_index]
		var distance := global_position.distance_to(target)
		if distance <= 0.5:
			_path_index += 1
			continue
		var move_distance := minf(budget, distance)
		var destination := global_position.move_toward(target, move_distance)
		if _order_mode == OrderMode.ESCORT and is_instance_valid(_gates) \
				and not _gates.request_escort_passage(self, global_position, destination):
			_order_blocked = true
			break
		if not NAVIGATION.segment_clear(_navigation_map, global_position, destination,
				_clearance(), _gates, _obstacles):
			_order_blocked = true
			if _order_mode != OrderMode.ESCORT:
				_order_path.clear()
			elif _path_retry <= 0.0:
				_set_order_path(_find_path(_guard_position, true))
			break
		velocity = global_position.direction_to(target) * move_distance / delta
		var previous := global_position
		move_and_slide()
		var travelled := previous.distance_to(global_position)
		budget -= travelled
		if travelled < move_distance * 0.25:
			_order_blocked = true
			if _order_mode != OrderMode.ESCORT:
				_order_path.clear()
			elif _path_retry <= 0.0:
				_set_order_path(_find_path(_guard_position, true))
			break
	_order_blocked = _order_path.is_empty()
	if _order_mode == OrderMode.ESCORT and _path_index < _order_path.size() \
			and global_position.is_equal_approx(initial):
		_order_blocked = true
	velocity = (global_position - initial) / delta


func _get_visual_kind() -> String:
	return "archer"


func _draw() -> void:
	super._draw()
	if _order_mode == OrderMode.GUARD:
		draw_rect(Rect2(-17, -17, 34, 34), Color("e9d59a"), false, 1.5)
	elif _order_mode == OrderMode.ESCORT:
		draw_arc(Vector2.ZERO, 18.0, 0, TAU, 24, Color("9bd8bf"), 1.5)
