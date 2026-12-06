class_name AllySpacingManager
extends Node
## Small friendly bodies and local yielding keep unit markers distinct on narrow paths.

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const FRIENDLY_LAYER: int = 2

@export var contact_radius: float = 6.0
@export var destination_gap: float = 3.0
@export var separation_speed: float = 40.0
@export var destination_search_radius: float = 64.0

var _session: GameSession
var _level: Node2D
var _gates: Node
var _obstacles: Node
var _commander: PlayerController
var _actors: Array[PlayerController] = []
var _simulation_enabled: bool = true


func _ready() -> void:
	# Ordinary actors move first; yielding is a bounded physical correction afterward.
	process_physics_priority = 50


func _physics_process(delta: float) -> void:
	if delta <= 0.0 or not _can_advance():
		return
	var live: Array[PlayerController] = []
	for actor in _actors:
		if _is_live(actor):
			live.append(actor)
	for first_index in range(live.size()):
		for second_index in range(first_index + 1, live.size()):
			_resolve_pair(live[first_index], live[second_index], delta)


## Only current-run allies are configured; authored scenes and civilian/enemy bodies stay intact.
func bind(session: GameSession, level: Node2D, gates: Node, obstacles: Node,
		commander: PlayerController, followers: Array) -> void:
	_session = session
	_level = level
	_gates = gates
	_obstacles = obstacles
	_commander = commander
	_actors.clear()
	add_actor(commander)
	for actor in followers:
		if actor is PlayerController:
			add_actor(actor)


func add_actor(actor: PlayerController) -> bool:
	if not is_instance_valid(actor) or _actors.has(actor):
		return false
	_actors.append(actor)
	var collision := actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision == null:
		collision = CollisionShape2D.new()
		collision.name = "CollisionShape2D"
		actor.add_child(collision)
	var circle := CircleShape2D.new()
	circle.radius = maxf(2.0, contact_radius) / maxf(0.01,
		maxf(absf(actor.global_scale.x), absf(actor.global_scale.y)))
	collision.shape = circle
	if not actor.is_dead:
		actor.collision_layer |= FRIENDLY_LAYER
		actor.collision_mask |= FRIENDLY_LAYER
	return true


func set_level(level: Node2D) -> void:
	_level = level


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled


## Returns a nearby terrain-safe and unclaimed global point, or INF without changing orders.
## reserved contains points accepted earlier in this command; live GUARD/ESCORT goals also count.
func find_free_destination(actor: PlayerController, point: Vector2,
		reserved: Array[Vector2] = [], ignore_gates: bool = false) -> Vector2:
	if not _is_live(actor) or not point.is_finite() or not is_instance_valid(_level):
		return Vector2.INF
	var spacing := maxf(2.0, contact_radius) * 2.0 + maxf(0.0, destination_gap)
	var candidates: Array[Vector2] = [point]
	var rings := maxi(1, ceili(maxf(0.0, destination_search_radius) / spacing))
	for ring in range(1, rings + 1):
		# Nearby grid rings offer dry alternatives along a road as well as across it.
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) == ring:
					candidates.append(point + Vector2(x, y) * spacing)
	for candidate in candidates:
		if point.distance_to(candidate) > maxf(spacing, destination_search_radius) + 0.01:
			continue
		if not _destination_clear(actor, candidate, reserved):
			continue
		# Do not select a point across a wall or channel just because its centre is dry.
		if not NAVIGATION.find_path(_level, actor.global_position, candidate,
				_radius(actor), _gates, _obstacles, ignore_gates).is_empty():
			return candidate
	return Vector2.INF


## Convenience for callers without a preferred formation; each result matches its actor index.
func formation_destinations(actors: Array, point: Vector2) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var reserved: Array[Vector2] = []
	for raw in actors:
		var destination := Vector2.INF
		if raw is PlayerController:
			destination = find_free_destination(raw, point, reserved)
		result.append(destination)
		if destination.is_finite():
			reserved.append(destination)
	return result


func _destination_clear(actor: PlayerController, point: Vector2,
		reserved: Array[Vector2]) -> bool:
	var radius := _radius(actor)
	if not NAVIGATION.segment_clear(_level, point, point, radius, _gates, _obstacles):
		return false
	var spacing := radius + maxf(2.0, contact_radius) + maxf(0.0, destination_gap)
	for other_point in reserved:
		if point.distance_to(other_point) < spacing - 0.01:
			return false
	for other in _actors:
		if other == actor or not _is_live(other):
			continue
		var separation := radius + _radius(other) + maxf(0.0, destination_gap)
		if point.distance_to(other.global_position) < separation - 0.01:
			return false
		if other is Follower and other.order_mode != Follower.OrderMode.FOLLOW:
			if point.distance_to(other.guard_position) < separation - 0.01:
				return false
			if other.order_mode == Follower.OrderMode.ESCORT \
					and point.distance_to(other.escort_position) < separation - 0.01:
				return false
	return true


func _resolve_pair(first: PlayerController, second: PlayerController, delta: float) -> void:
	var difference := second.global_position - first.global_position
	var limit := _radius(first) + _radius(second)
	var distance := difference.length()
	if distance > limit + 1.0:
		return
	var direction := difference.normalized() if distance > 0.01 else Vector2.RIGHT
	if distance < limit - 0.05:
		var amount := minf(limit - distance + 0.05, maxf(0.0, separation_speed) * delta)
		# Prefer leaving an arrived guard in place; same-point legacy guards get one
		# safe replacement goal only after their body has physically moved there.
		var mover := second if not _holds_point(second) or _holds_point(first) else first
		if _holds_point(mover) and mover is Follower \
				and mover.order_mode == Follower.OrderMode.ESCORT:
			mover = first if mover == second else second
			if _holds_point(mover) and mover is Follower \
					and mover.order_mode == Follower.OrderMode.ESCORT:
				return
		var push := direction if mover == second else -direction
		var moved := _nudge(mover, push * amount)
		if not moved:
			mover = first if mover == second else second
			push = direction if mover == second else -direction
			moved = _nudge(mover, push * amount)
		if moved and mover is Follower and mover.order_mode == Follower.OrderMode.GUARD \
				and mover.has_reached_guard_position:
			mover.command_guard(mover.global_position)
		return
	# Small circles can pass two abreast on a 32-unit bridge. A deterministic
	# sideways yield breaks the perfectly head-on symmetry of move_and_slide.
	var first_intent := _intent(first)
	var second_intent := _intent(second)
	var first_approaches := first_intent.dot(direction) > 0.1
	var second_approaches := second_intent.dot(-direction) > 0.1
	if not first_approaches and not second_approaches:
		return
	var mover := first if first_approaches and not _holds_point(first) else second
	if _holds_point(mover):
		return
	var side := Vector2(-direction.y, direction.x)
	if mover == second:
		side = -side
	var amount := minf(2.0, maxf(0.0, separation_speed) * delta)
	var yield_side := side
	if not _nudge(mover, side * amount):
		if _nudge(mover, -side * amount):
			yield_side = -side
	# A centered idle body leaves less than one diameter on either side of a
	# one-cell bridge. Back-and-forth nudges alone never open that passage.
	var holder := second if mover == first else first
	var blocked: bool = mover.is_order_blocked if mover is Follower \
		else mover.velocity.dot(_intent(mover)) < mover.speed * 0.25
	if blocked and holder is Follower \
			and holder.order_mode == Follower.OrderMode.GUARD and holder.has_reached_guard_position:
		if holder is GroundSoldier and (holder.current_intercept_count > 0 or holder.is_winding_up):
			return
		for motion in [-yield_side * amount, yield_side * amount]:
			if holder.can_yield_guard_to(holder.global_position + motion) and _nudge(holder, motion):
				holder.record_guard_yield()
				break


func _nudge(actor: PlayerController, motion: Vector2) -> bool:
	var before := actor.global_position
	if not NAVIGATION.segment_clear(_level, before, before + motion,
			_radius(actor), _gates, _obstacles):
		return false
	actor.move_and_collide(motion, false, 0.01)
	if not NAVIGATION.segment_clear(_level, actor.global_position, actor.global_position,
			_radius(actor), _gates, _obstacles):
		actor.global_position = before
		return false
	return before.distance_squared_to(actor.global_position) > 0.0001


func _intent(actor: PlayerController) -> Vector2:
	if actor is Follower:
		if actor.order_mode != Follower.OrderMode.FOLLOW:
			return actor.global_position.direction_to(actor.guard_position) \
				if not actor.has_reached_guard_position else Vector2.ZERO
		if is_instance_valid(_commander) and not _commander.is_dead \
				and actor.global_position.distance_to(_commander.global_position) > actor.following_distance:
			return actor.global_position.direction_to(_commander.global_position)
		return Vector2.ZERO
	if actor == _commander:
		var focus := actor.get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return Vector2.ZERO
		return Input.get_vector("move_left", "move_right", "move_up", "move_down")
	return actor.velocity.normalized()


func _holds_point(actor: PlayerController) -> bool:
	return actor is Follower and actor.has_reached_guard_position


func _radius(actor: PlayerController) -> float:
	var collision := actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision != null and collision.shape is CircleShape2D:
		return (collision.shape as CircleShape2D).radius * maxf(
			absf(collision.global_scale.x), absf(collision.global_scale.y))
	return maxf(2.0, contact_radius)


func _is_live(actor: PlayerController) -> bool:
	return is_instance_valid(actor) and not actor.is_queued_for_deletion() \
		and not actor.is_dead and actor.is_visible_in_tree() and actor.modulate.a > 0.01 \
		and (actor.collision_layer & FRIENDLY_LAYER) != 0


func _can_advance() -> bool:
	return _simulation_enabled and is_instance_valid(_session) \
		and _session.phase != GameSession.Phase.FINISHED and is_instance_valid(_level) \
		and _level.get("layout_kind") == "compact"
