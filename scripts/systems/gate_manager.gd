class_name GateManager
extends Node
## Run-owned land gates; static map markers only supply their initial positions.

signal gates_changed

const GATE_SCENE = preload("res://scenes/buildings/gate_controller.tscn")
const GATE_IDS := ["GateEast", "GateNorth", "GateSouth", "GateWest", "GateEastOuter"]

@export var attack_alert_radius: float = 160.0
@export var enemy_clearance: float = 10.0
@export var civilian_clearance: float = 8.0
@export var civilian_request_radius: float = 64.0
@export var civilian_passage_duration: float = 0.75

var _session: GameSession
var _wave: WaveManager
var _gates: Array[GateController] = []
var _simulation_enabled: bool = true
var _civilian_passages: Dictionary = {}
var _civilian_opened_gates: Dictionary = {}


func _physics_process(delta: float) -> void:
	if not _can_close_for_attack():
		return
	_update_civilian_passages(maxf(0.0, delta))
	for gate in get_gates():
		_refresh_gate_passage(gate)


## Instantiate the four city gates and the barbican outer gate from static markers.
func bind(session: GameSession, level: YongchangGraybox, wave: WaveManager,
		container: Node2D) -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	var previous := _gates.duplicate()
	_gates.clear()
	_civilian_passages.clear()
	_civilian_opened_gates.clear()
	for gate in previous:
		if is_instance_valid(gate):
			gate.set_simulation_enabled(false)
			gate.queue_free()
	_session = session
	_wave = wave
	for gate_id in GATE_IDS:
		var marker := level.get_marker(gate_id)
		if marker == null:
			continue
		var gate := GATE_SCENE.instantiate() as GateController
		gate.name = gate_id
		container.add_child(gate)
		gate.configure(marker, level)
		gate.set_simulation_enabled(_simulation_enabled)
		gate.state_changed.connect(_on_gate_state_changed)
		_gates.append(gate)
	_session.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(_session.phase, _session.day)
	for enemy in _wave.get_enemies():
		bind_enemy(enemy)
	gates_changed.emit()


func get_gates() -> Array[GateController]:
	var result: Array[GateController] = []
	for gate in _gates:
		if is_instance_valid(gate) and not gate.is_queued_for_deletion():
			result.append(gate)
	return result


func get_gate(gate_id: String) -> GateController:
	for gate in get_gates():
		if gate.gate_id == gate_id:
			return gate
	return null


func bind_enemy(enemy: RouteEnemy) -> void:
	if is_instance_valid(enemy):
		enemy.bind_gate_manager(self)


## Return the first closed gate crossed by this movement segment, never a later one.
## Crossing a still-open gate on a large night frame also triggers its local alert.
func get_blocking_gate(start: Vector2, end: Vector2) -> GateController:
	if not _simulation_enabled:
		return null
	var nearest: GateController = null
	var best_fraction := INF
	for gate in get_gates():
		if gate.is_open and _can_close_for_attack() \
				and gate.segment_hit_fraction(start, end, enemy_clearance, false) >= 0.0 \
				and not _can_keep_civilian_opening(gate):
			gate.set_open(false)
		var fraction := gate.segment_hit_fraction(start, end, enemy_clearance)
		if fraction >= 0.0 and fraction < best_fraction:
			best_fraction = fraction
			nearest = gate
	return nearest


## Request only the next short route step. Safe night passages open a real gate
## for everybody; nearby enemies deny entry, but an occupant may leave the doorway.
## Requests far from a closed gate fail rather than opening it remotely.
func request_civilian_passage(civilian: Node2D, start: Vector2, end: Vector2) -> bool:
	if not _simulation_enabled or not _is_active_civilian(civilian):
		return false
	if not is_instance_valid(_session) or _session.phase == GameSession.Phase.FINISHED:
		return false
	if _session.phase != GameSession.Phase.NIGHT:
		return get_civilian_blocking_gate(start, end) == null
	for gate in get_gates():
		if gate.is_destroyed \
				or gate.segment_hit_fraction(start, end, civilian_clearance, false) < 0.0:
			continue
		var passages: Dictionary = _civilian_passages.get(gate.gate_id, {})
		var identifier := civilian.get_instance_id()
		var inside := gate.segment_hit_fraction(start, start, 0.0, false) >= 0.0 \
			or (passages.has(identifier) and _civilian_is_in_doorway(gate, civilian))
		if gate.global_position.distance_to(start) > civilian_request_radius and not inside:
			if gate.is_open and not _gate_is_threatened(gate):
				continue
			return false
		if _gate_is_threatened(gate) and not inside:
			_erase_civilian_passage(gate.gate_id, civilian.get_instance_id())
			_refresh_gate_passage(gate)
			return false
		var previous: Dictionary = passages.get(identifier, {})
		passages[identifier] = {
			"civilian": weakref(civilian),
			"remaining": maxf(0.1, civilian_passage_duration),
			"approach": previous.get("approach", start),
			"entered": bool(previous.get("entered", false)) or inside,
		}
		_civilian_passages[gate.gate_id] = passages
		_civilian_opened_gates[gate.gate_id] = true
		gate.set_open(true)
	return get_civilian_blocking_gate(start, end) == null


## Pure passability query for civilian movement: never raises an enemy alert.
## Escort leaders request the same short, threat-checked real opening as civilians.
## Only a current escort order is accepted; planning never calls this mutation.
func request_escort_passage(leader: Node2D, start: Vector2, end: Vector2) -> bool:
	if not is_instance_valid(leader) or not leader.has_method("command_escort") \
			or str(leader.get("escort_stage")).is_empty():
		return false
	return request_civilian_passage(leader, start, end)


## Pure passability query for civilian movement: never raises an enemy alert.
func get_civilian_blocking_gate(start: Vector2, end: Vector2) -> GateController:
	if not _simulation_enabled:
		return null
	var nearest: GateController = null
	var best_fraction := INF
	for gate in get_gates():
		var fraction := gate.segment_hit_fraction(start, end, civilian_clearance)
		if fraction >= 0.0 and fraction < best_fraction:
			best_fraction = fraction
			nearest = gate
	return nearest


## Call on rescue/loss/removal. Weak leases also expire or discard freed actors.
func release_civilian_passage(civilian: Node2D) -> void:
	if not is_instance_valid(civilian):
		return
	for gate in get_gates():
		_erase_civilian_passage(gate.gate_id, civilian.get_instance_id())
		if _can_close_for_attack():
			_refresh_gate_passage(gate)


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value
	for gate in get_gates():
		gate.set_simulation_enabled(value)


func _on_phase_changed(phase: int, _day: int) -> void:
	if phase != GameSession.Phase.NIGHT:
		_civilian_passages.clear()
		_civilian_opened_gates.clear()
		for gate in get_gates():
			gate.set_open(true)


func _update_civilian_passages(delta: float) -> void:
	for gate in get_gates():
		var passages: Dictionary = _civilian_passages.get(gate.gate_id, {})
		for identifier in passages.keys():
			var record: Dictionary = passages[identifier]
			var civilian := (record["civilian"] as WeakRef).get_ref() as Node2D
			if not _is_active_civilian(civilian):
				passages.erase(identifier)
				continue
			record["remaining"] = maxf(0.0, float(record["remaining"]) - delta)
			var inside := _civilian_is_in_doorway(gate, civilian)
			var traversed := gate.segment_hit_fraction(record["approach"],
				civilian.global_position, civilian_clearance, false) >= 0.0
			if not inside and (bool(record["entered"]) or traversed \
					or float(record["remaining"]) <= 0.0):
				passages.erase(identifier)
			elif inside:
				record["entered"] = true
		if passages.is_empty():
			_civilian_passages.erase(gate.gate_id)
		else:
			_civilian_passages[gate.gate_id] = passages


func _refresh_gate_passage(gate: GateController) -> void:
	if gate.is_destroyed:
		_civilian_passages.erase(gate.gate_id)
		_civilian_opened_gates.erase(gate.gate_id)
		return
	if _gate_is_threatened(gate):
		if not _has_civilian_in_doorway(gate):
			gate.set_open(false)
		return
	if not _civilian_opened_gates.has(gate.gate_id):
		return
	if _civilian_passages.has(gate.gate_id):
		gate.set_open(true)
	else:
		gate.set_open(false)
		_civilian_opened_gates.erase(gate.gate_id)


func _can_keep_civilian_opening(gate: GateController) -> bool:
	return _civilian_passages.has(gate.gate_id) \
		and (not _gate_is_threatened(gate) or _has_civilian_in_doorway(gate))


func _has_civilian_in_doorway(gate: GateController) -> bool:
	var passages: Dictionary = _civilian_passages.get(gate.gate_id, {})
	for record in passages.values():
		var civilian := (record["civilian"] as WeakRef).get_ref() as Node2D
		if _is_active_civilian(civilian) and _civilian_is_in_doorway(gate, civilian):
			return true
	return false


func _civilian_is_in_doorway(gate: GateController, civilian: Node2D) -> bool:
	return gate.segment_hit_fraction(civilian.global_position, civilian.global_position,
		civilian_clearance, false) >= 0.0


func _gate_is_threatened(gate: GateController) -> bool:
	if not is_instance_valid(_wave):
		return false
	for enemy in _wave.get_enemies():
		if is_instance_valid(enemy) and not enemy.is_dead \
				and gate.global_position.distance_to(enemy.global_position) <= attack_alert_radius:
			return true
	return false


func _erase_civilian_passage(gate_id: String, identifier: int) -> void:
	var passages: Dictionary = _civilian_passages.get(gate_id, {})
	passages.erase(identifier)
	if passages.is_empty():
		_civilian_passages.erase(gate_id)
	else:
		_civilian_passages[gate_id] = passages


func _is_active_civilian(civilian: Node2D) -> bool:
	if not is_instance_valid(civilian) or civilian.is_queued_for_deletion():
		return false
	# The gate accepts Node2D so it has no dependency on a specific civilian scene.
	for property in civilian.get_property_list():
		if property["name"] in ["is_dead", "is_rescued"] and bool(civilian.get(property["name"])):
			return false
	return true


func _can_close_for_attack() -> bool:
	return _simulation_enabled and is_instance_valid(_session) and is_instance_valid(_wave) \
		and _session.phase == GameSession.Phase.NIGHT


func _on_gate_state_changed() -> void:
	gates_changed.emit()
