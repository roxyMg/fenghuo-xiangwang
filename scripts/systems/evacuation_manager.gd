class_name EvacuationManager
extends Node
## Owns village reception, civilian terminal records and the current run's counts.

signal village_activated(village_id: String)
signal counters_changed

const VILLAGER_SCENE = preload("res://scenes/actors/villager.tscn")
const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")

@export var soldier_reception_radius: float = 96.0
@export var reception_check_interval: float = 0.2
@export var departure_spacing: float = 0.35
@export_range(1, 12, 1) var escort_minimum_villagers: int = 3
@export var escort_assembly_radius: float = 96.0

var rescued_count: int:
	get:
		return int(get_counts()["rescued"])
var lost_count: int:
	get:
		return int(get_counts()["lost"])
var active_count: int:
	get:
		return int(get_counts()["active"])
var waiting_count: int:
	get:
		return int(get_counts()["waiting"])

var _session: GameSession
var _build_manager: BuildManager
var _gate_manager: GateManager
var _player: CharacterBody2D
var _followers: Array[Node2D] = []
var _container: Node2D
var _villagers: Array[Villager] = []
var _villages: Array[Dictionary] = []
var _records: Dictionary = {}
var _simulation_enabled: bool = true
var _check_timer: float = 0.0
var _is_clearing: bool = false
var _level: Node2D
var _escort_parties: Dictionary = {}
var _spacing_manager: Node


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or not is_instance_valid(_session) \
			or _session.phase == GameSession.Phase.FINISHED:
		return
	_check_timer -= maxf(0.0, delta)
	if _check_timer <= 0.0:
		_check_timer = maxf(0.05, reception_check_interval)
		if _session.phase == GameSession.Phase.NIGHT:
			refresh_reception()
		else:
			_resume_existing_escorts()
			refresh_escort_orders()


## Build this run's civilians from static village metadata, caching all world paths.
## Rebinding replaces the former run; H comparison should only pause this manager.
func bind(session: GameSession, level: YongchangGraybox, build_manager: BuildManager,
		gate_manager: GateManager, player: CharacterBody2D, followers: Array,
		container: Node2D) -> void:
	_unbind_dependencies()
	_clear_villagers()
	_session = session
	_build_manager = build_manager
	_gate_manager = gate_manager
	_player = player
	_container = container
	_level = level
	_followers.clear()
	for follower in followers:
		if is_instance_valid(follower) and follower is Node2D:
			add_follower(follower)
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if not is_instance_valid(level) or not is_instance_valid(container):
		counters_changed.emit()
		return
	var village_folder := level.get_node_or_null("Villages")
	if village_folder != null:
		for source in village_folder.get_children():
			_spawn_village(source, level)
	_apply_actor_simulation()
	_apply_shelter_phase()
	_check_timer = 0.0
	refresh_reception()
	counters_changed.emit()


## Register a newly recruited soldier without resetting civilians or their leaders.
func add_follower(follower: Node2D) -> bool:
	if not is_instance_valid(follower) or _followers.has(follower):
		return false
	_followers.append(follower)
	if follower is Follower:
		var changed := _on_escort_order_changed.bind(follower)
		if not follower.order_changed.is_connected(changed):
			follower.order_changed.connect(changed)
		if not follower.died.is_connected(changed):
			follower.died.connect(changed)
	return true


## Optional same-run spacing query keeps simultaneous refuge drop-offs distinct.
func bind_spacing_manager(manager: Node) -> void:
	_spacing_manager = manager


func get_villagers() -> Array[Villager]:
	var result: Array[Villager] = []
	for villager in _villagers:
		if is_instance_valid(villager) and not villager.is_queued_for_deletion():
			result.append(villager)
	return result


## Production reads completed rescues without changing their terminal identity
## or adding them back to the escort/attackable counts.
func get_rescued_records() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for villager in get_villagers():
		var identity := villager.get_instance_id()
		if not _records.has(identity) or not villager.is_rescued:
			continue
		var record: Dictionary = _records[identity]
		result.append({"worker_id":identity, "rescued_day":int(record.get("rescued_day", 0)),
			"villager":villager, "home":villager.global_position})
	return result


## Dedicated future enemy target list; safe and dead identities remain outside it.
func get_attackable_villagers() -> Array[Villager]:
	var result: Array[Villager] = []
	for villager in get_villagers():
		if not villager.is_dead and not villager.is_rescued and not villager.is_hidden:
			result.append(villager)
	return result


## Waiting, moving, gate/road waiting, rescued and lost categories are exclusive.
func get_counts() -> Dictionary:
	var result := _empty_counts()
	for record in _records.values():
		_add_state_to_counts(result, int(record["state"]))
	return result


## Return fresh HUD dictionaries; callers cannot modify village or terminal state.
func get_village_summaries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for village in _villages:
		var summary := _empty_counts()
		summary["id"] = village["id"]
		summary["label"] = village["label"]
		summary["activated"] = village["activated"]
		for record in _records.values():
			if record["village_id"] == village["id"]:
				_add_state_to_counts(summary, int(record["state"]))
		result.append(summary)
	return result


## Check friendly reception once now. The normal scan is limited to five per second.
func refresh_reception() -> void:
	if not _can_receive():
		return
	_receive_night_escorts()
	refresh_escort_orders()


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value
	_apply_actor_simulation()
	if value:
		refresh_reception()


## Reference-map replacement refreshes navigation only, never population or escorts.
func set_level(level: Node2D) -> void:
	_level = level
	for villager in get_villagers():
		villager.bind_navigation(level)


func _receive_night_escorts() -> void:
	for village in _villages:
		var leader := _nearest_soldier(village["assembly"])
		if leader == null:
			continue
		var started := false
		var slot := 0
		for villager in get_villagers():
			if villager.village_id == village["id"] and villager.is_hidden:
				if villager.start_escort(leader, _escort_slots(leader),
						float(slot) * maxf(0.0, departure_spacing)):
					started = true
				slot += 1
		if started:
			village["activated"] = true
			village_activated.emit(str(village["id"]))
	for villager in get_villagers():
		if villager.state == Villager.State.ESCORT_WAITING:
			var leader := _nearest_soldier(villager.global_position)
			if leader != null:
				villager.start_escort(leader, _escort_slots(leader))


func _escort_slots(leader: Node2D) -> int:
	var result := 0
	for villager in get_villagers():
		if villager.is_escorting and villager.escort_leader == leader:
			result += 1
	return result


func _nearest_soldier(position: Vector2) -> Node2D:
	var nearest: Node2D = null
	var limit := soldier_reception_radius
	var soldiers: Array[Node2D] = _followers.duplicate()
	soldiers.push_front(_player)
	for soldier in soldiers:
		if soldier is Follower and soldier.order_mode == Follower.OrderMode.ESCORT \
				and (soldier.escort_stage != "assembling" or not soldier.has_reached_guard_position):
			continue
		if _is_live_soldier(soldier) and soldier.global_position.distance_to(position) <= limit:
			limit = soldier.global_position.distance_to(position)
			nearest = soldier
	return nearest


func _apply_shelter_phase() -> void:
	if not is_instance_valid(_session):
		return
	var night := _session.phase == GameSession.Phase.NIGHT
	if _session.phase == GameSession.Phase.FINISHED:
		return
	for villager in get_villagers():
		villager.set_night_shelter(night)
	if not night:
		_resume_existing_escorts()


## Dawn may open a deferred gate collider after the phase signal. Retry only
## existing night travellers; nobody still working is activated during daylight.
func _resume_existing_escorts() -> void:
	for villager in get_villagers():
		if villager.is_escorting:
			var leader := villager.escort_leader
			if leader is Follower and leader.order_mode == Follower.OrderMode.ESCORT:
				continue
			villager.resume_refuge_route()


## Advance only this run's explicit escort parties. The normal scan calls this
## at five Hz; callers may also refresh after a deliberate command or fixture step.
func refresh_escort_orders() -> void:
	if not _simulation_enabled or not is_instance_valid(_session) \
			or _session.phase == GameSession.Phase.FINISHED:
		return
	for identity in _escort_parties.keys():
		var record: Dictionary = _escort_parties[identity]
		var leader = record["leader"]
		if not is_instance_valid(leader) or not _is_live_soldier(leader) \
				or leader.order_mode != Follower.OrderMode.ESCORT \
				or not leader.escort_position.is_equal_approx(record["rally"]):
			_release_escort_party(leader if is_instance_valid(leader) else null, identity)
	for actor in _followers:
		if not actor is Follower or not _is_live_soldier(actor) \
				or actor.order_mode != Follower.OrderMode.ESCORT:
			continue
		var leader := actor as Follower
		var identity := leader.get_instance_id()
		if not _escort_parties.has(identity):
			_escort_parties[identity] = {"leader":leader, "rally":leader.escort_position,
				"members":[]}
		var record: Dictionary = _escort_parties[identity]
		match leader.escort_stage:
			"assembling":
				_assemble_escort(leader, record)
			"to_refuge":
				_advance_escort_trip(leader, record)
			"unloading":
				_complete_escort_trip(leader, record)
			"returning":
				if leader.has_reached_guard_position:
					record["members"] = []
					leader.set_escort_activity("assembling", 0)


func _assemble_escort(leader: Follower, record: Dictionary) -> void:
	var ready: Array[Villager] = []
	var associated: Array[Villager] = []
	for villager in get_villagers():
		if villager.escort_leader != leader or not villager.is_escorting \
				or villager.is_dead or villager.is_rescued:
			continue
		associated.append(villager)
		if villager.is_ready_for_escort \
				and villager.global_position.distance_to(leader.global_position) <= escort_assembly_radius:
			ready.append(villager)
	leader.set_escort_activity("assembling", ready.size())
	if not leader.has_reached_guard_position or ready.size() < escort_minimum_villagers:
		return
	var destination := ready[0].refuge_arrival
	if not destination.is_finite():
		return
	if is_instance_valid(_spacing_manager):
		var reserved: Array[Vector2] = []
		var dock: Vector2 = _spacing_manager.find_free_destination(leader, destination, reserved, true)
		if not dock.is_finite() or dock.distance_to(destination) > 40.0:
			return
		destination = dock
	for villager in associated:
		if villager not in ready:
			villager.release_escort(leader)
	for slot in range(ready.size()):
		ready[slot].set_escort_slot(slot)
	record["members"] = ready
	leader.set_escort_destination(destination, "to_refuge")
	_advance_escort_trip(leader, record)


func _advance_escort_trip(leader: Follower, record: Dictionary) -> void:
	var travelling: Array[Villager] = []
	var remaining := 0
	for raw in record["members"].duplicate():
		if not is_instance_valid(raw) or raw.is_dead or raw.is_rescued:
			continue
		if raw.state == Villager.State.ESCORT_WAITING \
				or (raw.is_escorting and raw.escort_leader != leader):
			record["members"].erase(raw)
			continue
		remaining += 1
		if raw.is_escorting and raw.escort_leader == leader:
			travelling.append(raw)
	var waiting := false
	var pace := 64.0
	for villager in travelling:
		pace = minf(pace, maxf(1.0, villager.speed * 0.9))
		if villager.is_waiting_at_gate or villager.is_waiting_at_roadblock \
				or villager.global_position.distance_to(leader.global_position) \
				> maxf(128.0, float(record["members"].size()) * 24.0 + 48.0):
			waiting = true
	leader.set_escort_activity("to_refuge", remaining, waiting, pace)
	if remaining == 0:
		_begin_escort_return(leader, record)
	elif leader.has_reached_guard_position:
		for villager in travelling:
			villager.resume_refuge_route()
		leader.set_escort_activity("unloading", remaining, true)


func _complete_escort_trip(leader: Follower, record: Dictionary) -> void:
	var remaining := 0
	for raw in record["members"].duplicate():
		if is_instance_valid(raw) and not raw.is_dead and not raw.is_rescued:
			if raw.state == Villager.State.ESCORT_WAITING \
					or (raw.is_escorting and raw.escort_leader != leader):
				record["members"].erase(raw)
				continue
			remaining += 1
			if raw.is_escorting and raw.escort_leader == leader:
				raw.resume_refuge_route()
	leader.set_escort_activity("unloading", remaining, true)
	if remaining == 0:
		_begin_escort_return(leader, record)


func _begin_escort_return(leader: Follower, record: Dictionary) -> void:
	record["members"] = []
	leader.set_escort_destination(leader.escort_position, "returning")
	leader.set_escort_activity("returning", 0)


## Success in a new manual order releases the former party synchronously.
## Arrival signals keep the same mode/rally and therefore retain its batch.
func _on_escort_order_changed(leader: Follower) -> void:
	if not is_instance_valid(leader):
		return
	var identity := leader.get_instance_id()
	if leader.is_dead or leader.order_mode != Follower.OrderMode.ESCORT \
			or (_escort_parties.has(identity) and not leader.escort_position.is_equal_approx(
				_escort_parties[identity]["rally"])):
		_release_escort_party(leader, identity)


func _release_escort_party(leader: Node2D, identity: int) -> void:
	if is_instance_valid(leader):
		for villager in get_villagers():
			if villager.escort_leader == leader:
				villager.release_escort(leader)
	_escort_parties.erase(identity)


func _spawn_village(source: Node, level: YongchangGraybox) -> void:
	var route_id := str(source.get_meta("route", ""))
	var route := level.get_route(route_id)
	if route == null or route.curve == null or route.curve.get_baked_points().size() < 2:
		return
	var continuation := _get_refuge_route(route, level)
	var core := level.get_refuge_core()
	if continuation == null or core == null:
		return
	var village_id := str(source.name)
	var label := str(source.get_meta("label", village_id))
	var assembly: Vector2 = source.get_meta("assembly", route.position)
	_villages.append({"id":village_id, "label":label,
		"assembly":level.to_global(assembly), "activated":false})
	var capacity := maxi(0, int(source.get_meta("capacity", 3)))
	for slot in range(capacity):
		var villager := VILLAGER_SCENE.instantiate() as Villager
		villager.name = "Villager_%s_%d" % [village_id, slot + 1]
		_container.add_child(villager)
		var seat := _get_refuge_seat(core, _villagers.size())
		if not seat.is_finite() \
				or not villager.configure(route, village_id, label, slot, continuation, seat):
			villager.queue_free()
			continue
		villager.bind_gate_manager(_gate_manager)
		villager.bind_build_manager(_build_manager)
		villager.bind_navigation(level, _shelter_position(source, level, slot,
			villager.global_position))
		villager.bind_day_labor(_day_work_route(source, level, villager.global_position, slot),
			str(source.get_meta("kind", "labor")), slot)
		_villagers.append(villager)
		_records[villager.get_instance_id()] = {
			"village_id":village_id, "state":Villager.State.WAITING, "rescued_day":0}
		villager.state_changed.connect(_on_villager_state_changed)
		villager.tree_exiting.connect(_on_villager_exiting.bind(villager))


func _shelter_position(source: Node, _level: Node2D, slot: int, fallback: Vector2) -> Vector2:
	var structures := source.get_node_or_null("Structures")
	if structures == null:
		return fallback
	var roofs: Array[Polygon2D] = []
	for child in structures.get_children():
		if child is Polygon2D and not child.polygon.is_empty():
			roofs.append(child)
	if roofs.is_empty():
		return fallback
	var roof := roofs[slot % roofs.size()]
	var centre := Vector2.ZERO
	for point in roof.polygon:
		centre += point
	return roof.to_global(centre / float(roof.polygon.size()))


func _get_refuge_route(village_route: Path2D, level: YongchangGraybox) -> Path2D:
	var last_point := village_route.curve.get_baked_points()[-1]
	var endpoint := village_route.to_global(last_point)
	for route_id in ["RefugeFromNorth", "RefugeFromSouth", "RefugeFromEast"]:
		var route := level.get_route(route_id)
		if route != null and route.curve != null and route.curve.point_count >= 2 \
				and route.to_global(route.curve.get_point_position(0)).is_equal_approx(endpoint):
			return route
	return null


func _get_refuge_seat(core: RefugeCore, seat_index: int) -> Vector2:
	var bedroll := core.get_node_or_null("Ground/Bedroll%d" % (seat_index + 1)) as Polygon2D
	if bedroll == null or bedroll.polygon.is_empty():
		return Vector2.INF
	var centre := Vector2.ZERO
	for point in bedroll.polygon:
		centre += point
	return bedroll.to_global(centre / float(bedroll.polygon.size()))


## Prefer existing production props, taking a clear point beside their footprint.
## Short straight circuits are selected once; no per-frame map-wide path search.
func _day_work_route(source: Node, level: YongchangGraybox,
		origin: Vector2, slot: int) -> PackedVector2Array:
	var authored_paths: Array = source.get_meta("day_work_paths", [])
	if not authored_paths.is_empty():
		var forward := PackedVector2Array([origin])
		var clear := true
		for local_point in authored_paths[slot % authored_paths.size()]:
			var target := level.to_global(local_point)
			if not _work_segment_clear(level, forward[-1], target):
				clear = false
				break
			forward.append(target)
		if clear and forward.size() >= 2:
			# Return through the same bridge bends; do not cut across water when
			# Villager wraps the last cached work point back to its origin.
			var circuit := forward.duplicate()
			for index in range(forward.size() - 2, 0, -1):
				circuit.append(forward[index])
			return circuit
	var candidates := PackedVector2Array()
	var props := source.get_node_or_null("Props")
	if props != null:
		var children := props.get_children()
		for offset in range(children.size()):
			var prop := children[(offset + slot) % children.size()]
			if not prop.has_meta("footprint"):
				continue
			var rect: Rect2 = prop.get_meta("footprint")
			var centre := rect.get_center()
			var shift := float(slot - 1) * 8.0
			for point in [Vector2(centre.x + shift, rect.end.y + 16.0),
					Vector2(centre.x + shift, rect.position.y - 16.0),
					Vector2(rect.end.x + 16.0, centre.y + shift),
					Vector2(rect.position.x - 16.0, centre.y + shift)]:
				candidates.append(level.to_global(point))
	# Fixtures and crowded props can use a small nearby household activity circuit.
	for direction in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		candidates.append(origin + direction.rotated(float(slot) * 0.25) * 40.0)
	for target in candidates:
		if origin.distance_to(target) <= 384.0 and _work_segment_clear(level, origin, target):
			return PackedVector2Array([origin, target])
	return PackedVector2Array()


func _work_segment_clear(level: YongchangGraybox, start: Vector2, end: Vector2) -> bool:
	if not level.has_node("Collisions"):
		return true
	var samples := maxi(1, ceili(start.distance_to(end) / 4.0))
	for index in range(samples + 1):
		var centre := start.lerp(end, float(index) / samples)
		for offset in [Vector2.ZERO, Vector2(6, 0), Vector2(-6, 0), Vector2(0, 6), Vector2(0, -6)]:
			if not level.is_walkable(centre + offset):
				return false
	return true


func _is_live_soldier(soldier: Node2D) -> bool:
	if not is_instance_valid(soldier) or soldier.is_queued_for_deletion():
		return false
	return soldier.has_method("take_damage") and not bool(soldier.get("is_dead"))


func _can_receive() -> bool:
	return _simulation_enabled and is_instance_valid(_session) \
		and _session.phase == GameSession.Phase.NIGHT


func _apply_actor_simulation() -> void:
	var active := _simulation_enabled and is_instance_valid(_session) \
		and _session.phase != GameSession.Phase.FINISHED
	for villager in get_villagers():
		villager.set_simulation_enabled(active)


func _on_phase_changed(_phase: int, _day: int) -> void:
	_apply_actor_simulation()
	_apply_shelter_phase()
	refresh_reception()


func _on_villager_state_changed(villager: Villager) -> void:
	var key := villager.get_instance_id()
	if _records.has(key):
		if villager.state == Villager.State.RESCUED \
				and int(_records[key].get("rescued_day", 0)) == 0 and is_instance_valid(_session):
			_records[key]["rescued_day"] = _session.day
		_records[key]["state"] = villager.state
		counters_changed.emit()


func _on_villager_exiting(villager: Villager) -> void:
	if _is_clearing:
		return
	var key := villager.get_instance_id()
	if _records.has(key) and int(_records[key]["state"]) not in [
			Villager.State.RESCUED, Villager.State.DEAD]:
		_records[key]["state"] = Villager.State.DEAD
	_villagers.erase(villager)
	counters_changed.emit()


func _empty_counts() -> Dictionary:
	return {"waiting":0, "active":0, "gate_waiting":0, "road_waiting":0,
		"hidden":0, "escorting":0, "escort_waiting":0,
		"rescued":0, "lost":0, "total":0}


func _add_state_to_counts(counts: Dictionary, state_value: int) -> void:
	counts["total"] += 1
	match state_value:
		Villager.State.WAITING:
			counts["waiting"] += 1
		Villager.State.EVACUATING:
			counts["active"] += 1
		Villager.State.GATE_WAITING:
			counts["gate_waiting"] += 1
		Villager.State.ROAD_WAITING:
			counts["road_waiting"] += 1
		Villager.State.HIDDEN:
			counts["hidden"] += 1
		Villager.State.ESCORTING:
			counts["escorting"] += 1
		Villager.State.ESCORT_WAITING:
			counts["escort_waiting"] += 1
		Villager.State.RESCUED:
			counts["rescued"] += 1
		Villager.State.DEAD:
			counts["lost"] += 1


func _unbind_dependencies() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	for follower in _followers:
		if follower is Follower and is_instance_valid(follower):
			var changed := _on_escort_order_changed.bind(follower)
			if follower.order_changed.is_connected(changed):
				follower.order_changed.disconnect(changed)
			if follower.died.is_connected(changed):
				follower.died.disconnect(changed)
	_escort_parties.clear()


func _clear_villagers() -> void:
	_is_clearing = true
	var previous := _villagers.duplicate()
	_villagers.clear()
	_records.clear()
	_villages.clear()
	for villager in previous:
		if is_instance_valid(villager):
			villager.set_simulation_enabled(false)
			if villager.state_changed.is_connected(_on_villager_state_changed):
				villager.state_changed.disconnect(_on_villager_state_changed)
			var exiting := _on_villager_exiting.bind(villager)
			if villager.tree_exiting.is_connected(exiting):
				villager.tree_exiting.disconnect(exiting)
			villager.queue_free()
	_is_clearing = false
