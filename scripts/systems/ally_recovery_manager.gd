class_name AllyRecoveryManager
extends Node
## Keeps the same commander and recruited soldiers through retreat and recovery.

signal recovery_started(actor: PlayerController)
signal actor_recovered(actor: PlayerController)
signal states_changed

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const RETURN_CLEARANCE: float = 13.0
const RETURN_SPACING: float = 28.0

@export var recovery_delay: float = 30.0
@export var retreat_duration: float = 1.2
@export var retreat_distance: float = 36.0
@export var fade_in_duration: float = 0.8
@export var respawn_retry_interval: float = 0.4

var pending_count: int:
	get:
		return _recoveries.size()

var _session: GameSession
var _level: YongchangGraybox
var _gates: Node
var _obstacles: Node
var _commander: PlayerController
var _spawn_point := Vector2.ZERO
var _simulation_enabled: bool = true
var _actors: Array[PlayerController] = []
var _subscriptions: Dictionary = {}
var _recoveries: Dictionary = {}
var _waiting_followers: Dictionary = {}
var _issuing_order: bool = false
var _refilling_actor: bool = false
var _rejoin_retry: float = 0.0


func _physics_process(delta: float) -> void:
	if delta <= 0.0 or not _can_advance():
		return
	for identity in _recoveries.keys():
		var record: Dictionary = _recoveries[identity]
		var raw = record["actor"]
		if not is_instance_valid(raw) or raw.is_queued_for_deletion():
			_recoveries.erase(identity)
			continue
		var actor := raw as PlayerController
		if not actor.is_dead:
			_cancel_recovery(actor)
			continue
		actor.set_simulation_enabled(false)
		actor.collision_layer = 0
		actor.collision_mask = 0
		record["remaining"] = maxf(0.0, float(record["remaining"]) - delta)
		match str(record["stage"]):
			"retreat":
				_advance_retreat(actor, record, delta)
			"waiting", "blocked":
				if record["remaining"] <= 0.0:
					record["retry"] = maxf(0.0, float(record["retry"]) - delta)
					if record["retry"] <= 0.0:
						_begin_return(actor, record)
			"returning":
				_advance_return(actor, record, delta)
	_rejoin_retry = maxf(0.0, _rejoin_retry - delta)
	if _rejoin_retry <= 0.0:
		_rejoin_retry = maxf(0.1, respawn_retry_interval)
		_rejoin_waiting_followers()


func bind(session: GameSession, map: YongchangGraybox, gates: Node, obstacles: Node,
		commander: PlayerController, followers: Array, spawn_point: Vector2) -> void:
	_clear_bindings()
	_session = session
	_level = map
	_gates = gates
	_obstacles = obstacles
	_commander = commander
	_spawn_point = spawn_point
	add_actor(commander)
	for raw in followers:
		if is_instance_valid(raw) and raw is PlayerController:
			add_actor(raw)


## Barracks recruitment registers an existing soldier, never creates a replacement.
func add_actor(actor: PlayerController) -> bool:
	if not is_instance_valid(actor) or _actors.has(actor):
		return false
	_actors.append(actor)
	var died_callback := _on_actor_died.bind(actor)
	var health_callback := _on_health_changed.bind(actor)
	var order_callback := _on_order_changed.bind(actor)
	actor.died.connect(died_callback)
	actor.health_changed.connect(health_callback)
	if actor is Follower:
		actor.order_changed.connect(order_callback)
	_subscriptions[actor.get_instance_id()] = {"actor":actor, "died":died_callback,
		"health":health_callback, "order":order_callback}
	if actor.is_dead:
		_on_actor_died(actor)
	return true


## H replaces only navigation; no timer, instance or original alpha is reset.
func set_level(map: YongchangGraybox) -> void:
	_level = map


func set_spawn_point(point: Vector2) -> void:
	if point.is_finite():
		_spawn_point = point


## Call after the entry's ordinary actor simulation toggle, so recovering bodies
## remain non-solid and unable to act even when H returns to the compact map.
func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	for record in _recoveries.values():
		var raw = record["actor"]
		if is_instance_valid(raw):
			var actor := raw as PlayerController
			actor.set_simulation_enabled(false)
			actor.collision_layer = 0
			actor.collision_mask = 0


func is_recovering(actor: PlayerController) -> bool:
	return is_instance_valid(actor) and _recoveries.has(actor.get_instance_id())


func get_remaining(actor: PlayerController) -> float:
	if not is_recovering(actor):
		return 0.0
	return float(_recoveries[actor.get_instance_id()]["remaining"])


func get_status(actor: PlayerController) -> String:
	if not is_recovering(actor):
		return ""
	var record: Dictionary = _recoveries[actor.get_instance_id()]
	match str(record["stage"]):
		"retreat":
			return "负伤退场"
		"blocked":
			return "归队点受阻 · 等待空位"
		"returning":
			return "正在归队"
	return "休整 · %d秒后归队" % ceili(float(record["remaining"]))


func _on_actor_died(actor: PlayerController) -> void:
	if not is_instance_valid(actor) or not actor.is_dead or is_recovering(actor) \
			or not is_instance_valid(_session) or _session.phase == GameSession.Phase.FINISHED:
		return
	var record := {"actor":actor, "remaining":maxf(0.0, recovery_delay),
		"stage":"retreat", "elapsed":0.0, "retry":0.0,
		"origin":actor.global_position, "direction":Vector2.LEFT if randi() % 2 == 0 else Vector2.RIGHT,
		"modulate":actor.modulate, "visible":actor.visible,
		"collision_layer":actor.collision_layer, "collision_mask":actor.collision_mask}
	_recoveries[actor.get_instance_id()] = record
	_waiting_followers.erase(actor.get_instance_id())
	actor.set_simulation_enabled(false)
	actor.collision_layer = 0
	actor.collision_mask = 0
	if actor.has_method("release_interceptions"):
		actor.release_interceptions()
	if actor == _commander:
		_hold_followers_for_commander()
	recovery_started.emit(actor)
	states_changed.emit()


func _advance_retreat(actor: PlayerController, record: Dictionary, delta: float) -> void:
	record["elapsed"] = float(record["elapsed"]) + delta
	var fraction := clampf(float(record["elapsed"]) / maxf(0.01, retreat_duration), 0.0, 1.0)
	var desired: Vector2 = Vector2(record["origin"]) + Vector2(record["direction"]) \
		* maxf(0.0, retreat_distance) * fraction
	if NAVIGATION.segment_clear(_level, actor.global_position, desired,
			RETURN_CLEARANCE, _gates, _obstacles):
		actor.global_position = desired
	_set_alpha(actor, record, 1.0 - fraction)
	if fraction >= 1.0:
		actor.hide()
		record["stage"] = "waiting"
		record["elapsed"] = 0.0
		states_changed.emit()


func _begin_return(actor: PlayerController, record: Dictionary) -> void:
	var point := _find_return_point(actor)
	if not point.is_finite():
		record["stage"] = "blocked"
		record["retry"] = maxf(0.1, respawn_retry_interval)
		states_changed.emit()
		return
	actor.global_position = point
	actor.show()
	_set_alpha(actor, record, 0.0)
	record["stage"] = "returning"
	record["elapsed"] = 0.0
	states_changed.emit()


func _advance_return(actor: PlayerController, record: Dictionary, delta: float) -> void:
	if not _point_clear(actor, actor.global_position):
		actor.hide()
		record["stage"] = "blocked"
		record["retry"] = maxf(0.1, respawn_retry_interval)
		states_changed.emit()
		return
	record["elapsed"] = float(record["elapsed"]) + delta
	var fraction := clampf(float(record["elapsed"]) / maxf(0.01, fade_in_duration), 0.0, 1.0)
	_set_alpha(actor, record, fraction)
	if fraction >= 1.0:
		_refilling_actor = true
		actor.set_max_health(actor.max_health, true)
		_refilling_actor = false
		_restore_actor(actor, record)
		_recoveries.erase(actor.get_instance_id())
		if actor is Follower:
			_guard_then_rejoin(actor)
		_rejoin_retry = 0.0
		actor_recovered.emit(actor)
		states_changed.emit()


func _find_return_point(actor: PlayerController) -> Vector2:
	var offsets: Array[Vector2] = [Vector2.ZERO, Vector2(-28,0), Vector2(28,0),
		Vector2(0,28), Vector2(-28,28), Vector2(28,28)]
	for row in range(2,5):
		for column in range(-3,4):
			offsets.append(Vector2(column,row) * RETURN_SPACING)
	var slot := maxi(0, _actors.find(actor))
	if slot < offsets.size():
		var preferred: Vector2 = _spawn_point + offsets[slot]
		if _point_clear(actor, preferred):
			return preferred
	for offset in offsets:
		var point := _spawn_point + offset
		if _point_clear(actor, point):
			return point
	return Vector2.INF


func _point_clear(actor: PlayerController, point: Vector2) -> bool:
	if not _can_advance() or not NAVIGATION.segment_clear(_level, point, point,
			RETURN_CLEARANCE, _gates, _obstacles):
		return false
	for other in _actors:
		if not is_instance_valid(other) or other == actor or other.is_queued_for_deletion():
			continue
		var occupying := not other.is_dead
		if is_recovering(other):
			occupying = _recoveries[other.get_instance_id()]["stage"] == "returning"
		if occupying and other.global_position.distance_squared_to(point) < RETURN_SPACING * RETURN_SPACING - 0.1:
			return false
	return true


func _set_alpha(actor: PlayerController, record: Dictionary, fraction: float) -> void:
	var colour: Color = record["modulate"]
	colour.a *= clampf(fraction, 0.0, 1.0)
	actor.modulate = colour


func _restore_actor(actor: PlayerController, record: Dictionary) -> void:
	actor.modulate = record["modulate"]
	actor.visible = record["visible"]
	actor.collision_layer = record["collision_layer"]
	actor.collision_mask = record["collision_mask"]
	actor.set_simulation_enabled(_can_advance())


func _on_health_changed(current: int, _maximum: int, actor: PlayerController) -> void:
	if current > 0 and not _refilling_actor and is_recovering(actor):
		_cancel_recovery(actor)


## F2 refill is an explicit live revival, so no stale timer may hide it again.
func _cancel_recovery(actor: PlayerController) -> void:
	var record: Dictionary = _recoveries[actor.get_instance_id()]
	_restore_actor(actor, record)
	_recoveries.erase(actor.get_instance_id())
	_rejoin_retry = 0.0
	states_changed.emit()


func _hold_followers_for_commander() -> void:
	for actor in _actors:
		if is_instance_valid(actor) and actor is Follower and not actor.is_dead \
				and actor.order_mode == Follower.OrderMode.FOLLOW:
			_guard_then_rejoin(actor)


func _guard_then_rejoin(actor: Follower) -> void:
	_issuing_order = true
	var guarded := actor.command_guard(actor.global_position)
	_issuing_order = false
	if guarded:
		_waiting_followers[actor.get_instance_id()] = {"actor":actor, "point":actor.guard_position}


func _on_order_changed(actor: PlayerController) -> void:
	if not _issuing_order and is_instance_valid(actor):
		_waiting_followers.erase(actor.get_instance_id())


func _rejoin_waiting_followers() -> void:
	if not is_instance_valid(_commander) or _commander.is_dead or is_recovering(_commander):
		return
	for identity in _waiting_followers.keys():
		var order: Dictionary = _waiting_followers[identity]
		var raw = order["actor"]
		if not is_instance_valid(raw) or raw.is_dead:
			_waiting_followers.erase(identity)
			continue
		var actor := raw as Follower
		if actor.order_mode != Follower.OrderMode.GUARD \
				or not actor.guard_position.is_equal_approx(order["point"]):
			_waiting_followers.erase(identity)
			continue
		_issuing_order = true
		var accepted := actor.command_follow()
		_issuing_order = false
		if accepted:
			_waiting_followers.erase(identity)


func _can_advance() -> bool:
	return _simulation_enabled and is_instance_valid(_session) \
		and _session.phase != GameSession.Phase.FINISHED and is_instance_valid(_level) \
		and _level.layout_kind == "compact"


func _clear_bindings() -> void:
	for record in _recoveries.values():
		var raw = record["actor"]
		if is_instance_valid(raw):
			var actor := raw as PlayerController
			_restore_actor(actor, record)
	for subscription in _subscriptions.values():
		var raw = subscription["actor"]
		if not is_instance_valid(raw):
			continue
		var actor := raw as PlayerController
		if actor.died.is_connected(subscription["died"]):
			actor.died.disconnect(subscription["died"])
		if actor.health_changed.is_connected(subscription["health"]):
			actor.health_changed.disconnect(subscription["health"])
		if actor is Follower and actor.order_changed.is_connected(subscription["order"]):
			actor.order_changed.disconnect(subscription["order"])
	_actors.clear()
	_subscriptions.clear()
	_recoveries.clear()
	_waiting_followers.clear()
	_rejoin_retry = 0.0
