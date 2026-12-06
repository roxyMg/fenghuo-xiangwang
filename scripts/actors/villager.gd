class_name Villager
extends Node2D
## A non-combat civilian follows cached village and interior routes to the refuge.

signal state_changed(villager: Villager)
signal health_changed(current: int, maximum: int)
signal rescued(villager: Villager)
signal lost(villager: Villager)
signal died(villager: Villager)

enum State { WAITING, EVACUATING, GATE_WAITING, RESCUED, DEAD, ROAD_WAITING,
	HIDDEN, ESCORTING, ESCORT_WAITING }

const IDENTITY_GROUP := "villagers"
const DAMAGEABLE_GROUP := "damageable_villagers"
const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const HIT_FLASH_DURATION: float = 0.15
const UNIT_VISUAL_SCRIPT = preload("res://scripts/actors/unit_visual.gd")

@export var speed: float = 72.0
@export var labor_speed: float = 28.0
@export var labor_pause_duration: float = 1.8
@export_range(1, 10000, 1) var max_health: int = 20

var village_id: String = ""
var village_label: String = ""
var faction: String:
	get:
		return "civilian"
var target_tag: String:
	get:
		return "villager"
var health: int:
	get:
		return _health
var state: State:
	get:
		return _state
var is_dead: bool:
	get:
		return _state == State.DEAD
var is_rescued: bool:
	get:
		return _state == State.RESCUED
var is_waiting_at_gate: bool:
	get:
		return _state == State.GATE_WAITING
var is_waiting_at_roadblock: bool:
	get:
		return _state == State.ROAD_WAITING
var is_hidden: bool:
	get:
		return _state == State.HIDDEN
var is_escorting: bool:
	get:
		return _escort_mode
var is_working: bool:
	get:
		return _state == State.WAITING and not _night_shelter and _labor_route.size() >= 2
var escort_leader: Node2D:
	get:
		return _escort_leader.get_ref() as Node2D if _escort_leader != null else null
var is_ready_for_escort: bool:
	get:
		return _escort_mode and _state == State.ESCORTING and _departure_delay <= 0.0
var refuge_arrival: Vector2:
	get:
		return _refuge_arrival
var has_departed: bool:
	get:
		return _state in [State.EVACUATING, State.GATE_WAITING, State.ROAD_WAITING,
			State.RESCUED, State.ESCORTING, State.ESCORT_WAITING]
var progress: float:
	get:
		return _progress
var route_length: float:
	get:
		return _route_length

var _state: State = State.WAITING
var _health: int = 20
var _configured: bool = false
var _simulation_enabled: bool = true
var _points := PackedVector2Array()
var _next_point: int = 1
var _progress: float = 0.0
var _route_length: float = 0.0
var _departure_delay: float = 0.0
var _arrival_offset := Vector2.ZERO
var _gate_manager: GateManager
var _build_manager: BuildManager
var _navigation_map: Node2D
var _waiting_position := Vector2.ZERO
var _shelter_position := Vector2.ZERO
var _refuge_arrival := Vector2.INF
var _refuge_seat := Vector2.INF
var _escort_leader: WeakRef
var _escort_mode: bool = false
var _escort_gap: float = 24.0
var _escort_last_position := Vector2.ZERO
var _escort_points := PackedVector2Array()
var _night_shelter: bool = false
var _labor_route := PackedVector2Array()
var _labor_next_point: int = 1
var _labor_pause: float = 0.0
var _labor_clock: float = 0.0
var _labor_kind: String = "labor"
var _hit_flash: float = 0.0
var _unit_visual: UnitVisual
var _visual_position := Vector2.ZERO
var _visual_facing := Vector2.DOWN


func _ready() -> void:
	z_index = 11
	max_health = clampi(max_health, 1, 10000)
	_health = max_health
	add_to_group(IDENTITY_GROUP)
	add_to_group(DAMAGEABLE_GROUP)
	_unit_visual = UNIT_VISUAL_SCRIPT.new()
	_unit_visual.configure("villager", global_position)
	_visual_position = global_position
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	queue_redraw()


func _exit_tree() -> void:
	_release_gate_passage()


## Actual displacement drives the supplied walk cycle; no movement rule lives here.
func _process(delta: float) -> void:
	if not _simulation_enabled or _unit_visual == null:
		return
	var movement := global_position - _visual_position
	_visual_position = global_position
	if movement.length_squared() > 0.0025 and movement.length_squared() < 4096.0:
		_visual_facing = movement.normalized()
	var work_stage := 0
	if is_working and _labor_pause > 0.0:
		work_stage = 1 + int(_labor_clock * 3.0) % 2
	_unit_visual.advance(delta, global_position, _visual_facing, work_stage)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not _simulation_enabled:
		return
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - maxf(0.0, delta))
		queue_redraw()
	if is_working:
		_work_during_day(maxf(0.0, delta))
		return
	if _state not in [State.EVACUATING, State.GATE_WAITING, State.ROAD_WAITING,
				State.ESCORTING, State.ESCORT_WAITING]:
		return
	var remaining_time := maxf(0.0, delta)
	if _escort_mode and _departure_delay > 0.0 and not _record_escort_position():
		return
	if _departure_delay > 0.0:
		var elapsed := minf(_departure_delay, remaining_time)
		_departure_delay -= elapsed
		remaining_time -= elapsed
	if remaining_time > 0.0:
		if _escort_mode:
			_follow_escort(maxf(0.0, speed) * remaining_time)
		else:
			_advance_along_route(maxf(0.0, speed) * remaining_time)


## Configure once from a live Path2D; coordinates are copied into world space.
## An invalid or repeated request changes nothing and returns false.
func configure(route: Path2D, source_id: String, source_label: String, slot: int = 0,
		continuation: Path2D = null, refuge_seat: Vector2 = Vector2.INF) -> bool:
	if _configured or not is_instance_valid(route) or route.curve == null:
		return false
	var baked := route.curve.get_baked_points()
	if baked.size() < 2:
		return false
	var route_points := PackedVector2Array()
	for point in baked:
		var world: Vector2 = route.to_global(point)
		route_points.append(world)
	if route_points[0].is_equal_approx(route_points[-1]):
		return false
	if is_instance_valid(continuation):
		if continuation.curve == null or continuation.curve.get_baked_points().size() < 2:
			return false
		var interior := continuation.curve.get_baked_points()
		if not route_points[-1].is_equal_approx(continuation.to_global(interior[0])):
			return false
		for point in interior:
			var world := continuation.to_global(point)
			if not route_points[-1].is_equal_approx(world):
				route_points.append(world)
		_refuge_arrival = route_points[-1]
	if refuge_seat.is_finite():
		_refuge_seat = refuge_seat
		# Keep the approach along the courtyard aisle before turning onto the bedroll.
		var aisle := Vector2(route_points[-1].x, refuge_seat.y)
		if not route_points[-1].is_equal_approx(aisle):
			route_points.append(aisle)
		if not route_points[-1].is_equal_approx(refuge_seat):
			route_points.append(refuge_seat)
	village_id = source_id
	village_label = source_label
	var index := clampi(slot, 0, 2)
	var first_direction := route_points[0].direction_to(route_points[1])
	var lateral := first_direction.orthogonal() * float(index - 1) * 12.0
	_points.append(route_points[0] + lateral)
	_points.append_array(route_points)
	for point_index in range(1, _points.size()):
		_route_length += _points[point_index - 1].distance_to(_points[point_index])
	if not refuge_seat.is_finite():
		var last_direction := route_points[-2].direction_to(route_points[-1])
		_arrival_offset = last_direction.orthogonal() * float(index - 1) * 12.0
	global_position = _points[0]
	_waiting_position = global_position
	_shelter_position = global_position
	_configured = true
	queue_redraw()
	return true


func bind_gate_manager(value: GateManager) -> void:
	_release_gate_passage()
	_gate_manager = value


func bind_build_manager(value: BuildManager) -> void:
	_build_manager = value


## Map is refreshed after H; copied route and shelter coordinates stay unchanged.
func bind_navigation(map: Node2D, shelter_position: Vector2 = Vector2.INF) -> void:
	_navigation_map = map
	if shelter_position.is_finite():
		_shelter_position = shelter_position


## The manager validates and copies a local household work circuit once per run.
## Work stays WAITING in the reception ledger and never advances the refuge path.
func bind_day_labor(route: PackedVector2Array, kind: String = "labor", slot: int = 0) -> void:
	_labor_route = route.duplicate()
	_labor_kind = kind
	_labor_next_point = 1
	_labor_pause = float(maxi(slot, 0)) * 0.35
	_labor_clock = float(maxi(slot, 0)) * 1.2
	queue_redraw()


## Only unreceived people shelter at dusk; travellers never teleport back home.
func set_night_shelter(night: bool) -> void:
	_night_shelter = night
	if night and _state == State.WAITING:
		global_position = _shelter_position
		visible = false
		remove_from_group(DAMAGEABLE_GROUP)
		_set_state(State.HIDDEN)
	elif not night and _state == State.HIDDEN:
		global_position = _waiting_position
		_labor_next_point = 1
		_labor_pause = 0.0
		visible = true
		add_to_group(DAMAGEABLE_GROUP)
		_set_state(State.WAITING)


## An alive nearby escort calls a household outside. Failed paths leave it sheltered.
func start_escort(leader: Node2D, slot: int = 0, delay: float = 0.0) -> bool:
	if not _configured or not _simulation_enabled \
			or _state not in [State.HIDDEN, State.ESCORT_WAITING] or not _leader_is_live(leader):
		return false
	var origin := _waiting_position if is_hidden else global_position
	var path := _navigation_path(origin, leader.global_position)
	if path.is_empty() and origin.distance_to(leader.global_position) > 1.0:
		return false
	global_position = origin
	visible = true
	add_to_group(DAMAGEABLE_GROUP)
	_escort_mode = true
	_escort_leader = weakref(leader)
	_escort_last_position = leader.global_position
	_escort_gap = 24.0 * float(maxi(slot, 0) + 1)
	_escort_points = path
	_departure_delay = maxf(0.0, delay)
	_set_state(State.ESCORTING)
	return true


## A changed/dead leader leaves the same civilian awaiting another rescue.
func release_escort(leader: Node2D = null) -> bool:
	if not _escort_mode or is_dead or is_rescued \
			or (leader != null and escort_leader != leader):
		return false
	_escort_mode = false
	_escort_leader = null
	_escort_points.clear()
	_departure_delay = 0.0
	_release_gate_passage()
	_set_state(State.ESCORT_WAITING)
	return true


## Re-number one locked escort batch without changing its sampled travel trail.
func set_escort_slot(slot: int) -> void:
	if _escort_mode:
		_escort_gap = 24.0 * float(maxi(0, slot) + 1)


## Join the known evacuation route at a reachable nearby point, never teleport.
func resume_refuge_route() -> bool:
	if not _escort_mode or is_dead or is_rescued:
		return false
	var nearest_index := -1
	var nearest_distance := INF
	for index in range(_points.size()):
		var distance := global_position.distance_squared_to(_points[index])
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = index
	if nearest_index < 0:
		return false
	var approach := _navigation_path(global_position, _points[nearest_index])
	if approach.is_empty() and global_position.distance_to(_points[nearest_index]) > 1.0:
		return false
	var remaining := approach
	for index in range(nearest_index, _points.size()):
		if remaining.is_empty() or not remaining[-1].is_equal_approx(_points[index]):
			remaining.append(_points[index])
	_escort_mode = false
	_escort_leader = null
	_escort_points.clear()
	_points = remaining
	_next_point = 0
	_progress = 0.0
	_route_length = 0.0
	var previous := global_position
	for point in _points:
		_route_length += previous.distance_to(point)
		previous = point
	_set_state(State.EVACUATING)
	return true


## Once reception starts, civilians keep evacuating even if their escort leaves.
func start_evacuation(delay: float = 0.0) -> bool:
	if not _configured or not _simulation_enabled or _state != State.WAITING:
		return false
	# Low-level route entry remains available to rule checks. The session manager
	# never calls it for daytime workers; a displaced actor walks back, not teleports.
	if not global_position.is_equal_approx(_points[0]):
		var approach := _navigation_path(global_position, _points[0])
		if approach.is_empty():
			return false
		var complete := approach
		for point in _points:
			if complete.is_empty() or not complete[-1].is_equal_approx(point):
				complete.append(point)
		_points = complete
		_next_point = 0
		_route_length = 0.0
		var previous := global_position
		for point in _points:
			_route_length += previous.distance_to(point)
			previous = point
	_departure_delay = maxf(0.0, delay)
	_set_state(State.EVACUATING)
	return true


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled


## Safe civilians are no longer legal targets. Positive lethal damage settles once.
func take_damage(amount: int) -> bool:
	if amount <= 0 or is_dead or is_rescued or is_hidden:
		return false
	_health = maxi(0, _health - amount)
	_hit_flash = HIT_FLASH_DURATION
	if _health == 0:
		remove_from_group(DAMAGEABLE_GROUP)
		_escort_mode = false
		_escort_leader = null
		_escort_points.clear()
		_release_gate_passage()
		_set_state(State.DEAD)
	health_changed.emit(_health, max_health)
	if is_dead:
		died.emit(self)
		lost.emit(self)
	queue_redraw()
	return true


func _leader_is_live(leader: Node2D) -> bool:
	return is_instance_valid(leader) and not leader.is_queued_for_deletion() \
		and leader.has_method("take_damage") and not bool(leader.get("is_dead"))


func _work_during_day(delta: float) -> void:
	_labor_clock += delta
	if _labor_pause > 0.0:
		_labor_pause = maxf(0.0, _labor_pause - delta)
		queue_redraw()
		return
	if _labor_next_point >= _labor_route.size():
		_labor_next_point = 0
	var target := _labor_route[_labor_next_point]
	var destination := global_position.move_toward(target, maxf(0.0, labor_speed) * delta)
	# Fixed terrain was checked when caching this short route; changed gates/wood
	# are queried on each step. A worker waits safely without changing rescue state.
	if is_instance_valid(_build_manager) \
			and _build_manager.get_blocking_barricade(global_position, destination, 6.0) != null:
		return
	if is_instance_valid(_gate_manager) \
			and _gate_manager.get_civilian_blocking_gate(global_position, destination) != null:
		return
	global_position = destination
	if global_position.distance_to(target) <= 0.1:
		_labor_next_point = (_labor_next_point + 1) % _labor_route.size()
		_labor_pause = maxf(0.1, labor_pause_duration)
	queue_redraw()


func _navigation_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	if is_instance_valid(_navigation_map) and _navigation_map.has_node("Collisions"):
		return NAVIGATION.find_path(_navigation_map, start, end, 6.0,
			_gate_manager, _build_manager)
	return PackedVector2Array([end])


func _follow_escort(distance: float) -> void:
	if _refuge_arrival.is_finite() and global_position.distance_to(_refuge_arrival) <= 48.0:
		if resume_refuge_route():
			_advance_along_route(distance)
			return
	if not _record_escort_position():
		return
	var current := escort_leader.global_position
	# At the courtyard approach, take the final aisle to the assigned bed independently.
	if _refuge_arrival.is_finite() and current.distance_to(_refuge_arrival) <= 48.0 \
			and global_position.distance_to(_refuge_arrival) <= maxf(160.0, _escort_gap + 96.0):
		if resume_refuge_route():
			_advance_along_route(distance)
			return
	while not _escort_points.is_empty() and global_position.distance_to(_escort_points[0]) < 0.5:
		_escort_points.remove_at(0)
	var available := 0.0
	var previous := global_position
	for point in _escort_points:
		available += previous.distance_to(point)
		previous = point
	var budget := minf(distance, maxf(0.0, available - _escort_gap))
	while budget > 0.001 and not _escort_points.is_empty():
		var target := _escort_points[0]
		var movement := minf(budget, global_position.distance_to(target))
		if movement < 0.001:
			_escort_points.remove_at(0)
			continue
		var destination := global_position.move_toward(target, movement)
		if not _can_step(destination):
			return
		if _state in [State.GATE_WAITING, State.ROAD_WAITING, State.ESCORT_WAITING]:
			_set_state(State.ESCORTING)
		global_position = destination
		_progress += movement
		budget -= movement
		if global_position.distance_to(target) < 0.5:
			_escort_points.remove_at(0)
	queue_redraw()


## Sample even during staggered departure so a fast escort's first corner is kept.
func _record_escort_position() -> bool:
	var leader := escort_leader
	if not _leader_is_live(leader) \
			or leader.global_position.distance_to(_escort_last_position) > 256.0:
		_escort_leader = null
		_release_gate_passage()
		_set_state(State.ESCORT_WAITING)
		return false
	var current := leader.global_position
	if current.distance_to(_escort_last_position) >= 4.0:
		_escort_points.append(current)
		_escort_last_position = current
	return true


func _can_step(destination: Vector2) -> bool:
	if is_instance_valid(_build_manager) \
			and _build_manager.get_blocking_barricade(global_position, destination, 8.0) != null:
		_release_gate_passage()
		_set_state(State.ROAD_WAITING)
		return false
	if is_instance_valid(_gate_manager) \
			and not _gate_manager.request_civilian_passage(self, global_position, destination):
		_set_state(State.GATE_WAITING)
		return false
	if is_instance_valid(_navigation_map) and _navigation_map.has_node("Collisions") \
			and not NAVIGATION.segment_clear(_navigation_map, global_position, destination,
				6.0, _gate_manager, _build_manager):
		_release_gate_passage()
		_set_state(State.ROAD_WAITING)
		return false
	return true


func _advance_along_route(distance: float) -> void:
	while distance > 0.0 and _next_point < _points.size():
		var target := _points[_next_point]
		var remaining := global_position.distance_to(target)
		if remaining <= 0.001:
			_next_point += 1
			continue
		var movement := minf(distance, remaining)
		var destination := global_position.move_toward(target, movement)
		if is_instance_valid(_build_manager) \
				and _build_manager.get_blocking_barricade(global_position, destination, 8.0) != null:
			_release_gate_passage()
			_set_state(State.ROAD_WAITING)
			return
		if is_instance_valid(_gate_manager):
			if not _gate_manager.request_civilian_passage(self, global_position, destination):
				_set_state(State.GATE_WAITING)
				return
		if _state in [State.GATE_WAITING, State.ROAD_WAITING]:
			_set_state(State.EVACUATING)
		global_position = destination
		_progress += movement
		distance -= movement
		if movement >= remaining:
			_next_point += 1
	if _next_point >= _points.size():
		_progress = _route_length
		global_position = _points[-1] + _arrival_offset
		remove_from_group(DAMAGEABLE_GROUP)
		_release_gate_passage()
		_set_state(State.RESCUED)
		rescued.emit(self)
	queue_redraw()


func _set_state(value: State) -> void:
	if _state == value:
		return
	_state = value
	if value in [State.HIDDEN, State.RESCUED, State.DEAD]:
		_hit_flash = 0.0
	state_changed.emit(self)
	queue_redraw()


func _release_gate_passage() -> void:
	if is_instance_valid(_gate_manager):
		_gate_manager.release_civilian_passage(self)


func _draw() -> void:
	var colour := Color("e6d99b")
	if is_rescued:
		colour = Color("8dc6a2")
	elif is_dead:
		colour = Color("746c65")
	elif _hit_flash > 0.0:
		colour = Color("fff0c8")
	elif is_waiting_at_gate or is_waiting_at_roadblock:
		colour = Color("e7a95d")
	var has_art := _unit_visual != null and _unit_visual.draw_on(self, _hit_flash > 0.0, is_dead)
	if not has_art:
		draw_circle(Vector2(0, 3), 7.0, Color(0, 0, 0, 0.18))
		draw_circle(Vector2.ZERO, 5.5, colour)
		var outline := Color("dc725c") if _hit_flash > 0.0 else Color("4c5141")
		draw_circle(Vector2.ZERO, 5.5, outline, false, 1.1)
		draw_line(Vector2(-4, 6), Vector2(4, 6), colour, 2.0)
	if is_working and not has_art:
		var stroke := sin(_labor_clock * 4.0) * 3.0 if _labor_pause > 0.0 else 0.0
		var tool := Vector2(9, 2 + stroke)
		draw_line(Vector2(3, 1), tool, Color("886442"), 1.5)
		if _labor_kind == "fishing":
			draw_arc(tool, 4.0, 0.0, PI, 8, Color("9ebdb3"), 1.0)
		else:
			draw_line(tool + Vector2(-3, 0), tool + Vector2(3, 0), Color("b5c0af"), 1.5)
	if is_waiting_at_gate or is_waiting_at_roadblock:
		draw_line(Vector2(0, -13), Vector2(0, -8), Color("bf6b36"), 2.0)
	if _health < max_health and not is_dead:
		draw_rect(Rect2(-7, -11, 14, 2), Color("3e4236"))
		draw_rect(Rect2(-7, -11, 14.0 * float(_health) / max_health, 2), colour)
