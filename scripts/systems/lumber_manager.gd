class_name LumberManager
extends Node
## Rescued identities stay safe; this manager owns their daily work presentations.
## GameSession alone grants material income after a complete return to the refuge.

signal counts_changed
signal delivery_completed(worker_id: int, amount: int)

const WORKER_SCRIPT = preload("res://scripts/actors/lumber_worker.gd")
const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const ROUTE_POINTS := [Vector2(112,320), Vector2(112,352), Vector2(96,352),
	Vector2(0,352), Vector2(-144,352), Vector2(-144,640),
	Vector2(-400,640), Vector2(-448,640)]

@export_range(1, 100, 1) var materials_per_worker: int = 2
@export var worker_speed: float = 84.0
@export var away_duration: float = 12.0
@export var fade_duration: float = 0.8
@export var departure_spacing: float = 0.25
@export var path_retry_interval: float = 1.0

var _session: GameSession
var _level: Node2D
var _evacuation: Node
var _container: Node2D
var _gates: Node
var _obstacles: Node
var _simulation_enabled: bool = true
var _records: Dictionary = {}
var _jobs: Dictionary = {}
var _dispatched_day: Dictionary = {}
var _day_deliveries: Dictionary = {}
var _scan_remaining: float = 0.0
var _retry_remaining: float = 0.0
var _published_counts: Dictionary = {}


func _physics_process(delta: float) -> void:
	if not _can_work() or delta <= 0.0:
		return
	_scan_remaining -= delta
	_retry_remaining = maxf(0.0, _retry_remaining - delta)
	if _scan_remaining <= 0.0:
		_scan_remaining = 0.25
		_refresh_records()
		_dispatch_available()
	for identity in _jobs.keys():
		var job: Dictionary = _jobs[identity]
		var worker := _worker(job)
		if not is_instance_valid(worker):
			_restore_source(job)
			_jobs.erase(identity)
			continue
		# An interrupted trip occupies this day's work allowance even if it was
		# dispatched on a former day. Its remaining travel/work is never skipped.
		_dispatched_day[identity] = _session.day
		if worker.advance_trip(delta, _level, _gates, _obstacles):
			_deliver(identity, job)
	_notify_counts()


func bind(session: GameSession, level: Node2D, evacuation: Node,
		container: Node2D, gates: Node = null, obstacles: Node = null) -> void:
	_unbind()
	_clear_jobs()
	_records.clear()
	_dispatched_day.clear()
	_day_deliveries.clear()
	_published_counts.clear()
	_session = session
	_level = level
	_evacuation = evacuation
	_container = container
	_gates = gates
	_obstacles = obstacles
	_scan_remaining = 0.0
	_retry_remaining = 0.0
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if is_instance_valid(_evacuation) and _evacuation.has_signal("counters_changed"):
		_evacuation.connect("counters_changed", _on_rescued_records_changed)
	_refresh_records()
	_apply_visibility()
	_notify_counts()


## H replaces only map dependencies. Cached world routes, work and income remain.
func set_level(map: Node2D) -> void:
	_level = map
	_apply_visibility()


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value
	_apply_visibility()


func get_workers() -> Array[LumberWorker]:
	var result: Array[LumberWorker] = []
	for job in _jobs.values():
		var worker := _worker(job)
		if is_instance_valid(worker) and not worker.is_queued_for_deletion():
			result.append(worker)
	return result


func get_counts() -> Dictionary:
	var result := {"eligible":0, "working":_jobs.size(), "outbound":0,
		"away":0, "returning":0, "waiting":0, "delivered_today":0, "earned_today":0}
	if not is_instance_valid(_session):
		return result
	for identity in _records:
		var record: Dictionary = _records[identity]
		if _session.day > int(record["rescued_day"]):
			result["eligible"] += 1
			if not _jobs.has(identity) and int(_dispatched_day.get(identity, 0)) != _session.day:
				result["waiting"] += 1
	for worker in get_workers():
		if worker.is_away:
			result["away"] += 1
		elif worker.is_returning:
			result["returning"] += 1
		else:
			result["outbound"] += 1
		if worker.is_blocked:
			result["waiting"] += 1
	var delivered: Dictionary = _day_deliveries.get(_session.day, {})
	result["delivered_today"] = int(delivered.get("workers", 0))
	result["earned_today"] = int(delivered.get("materials", 0))
	return result


func get_status_text() -> String:
	var counts := get_counts()
	return "伐木：出工%d / 山中%d / 返程%d · 今日+%d工料（%d人）" % [
		counts.outbound, counts.away, counts.returning,
		counts.earned_today, counts.delivered_today]


func _exit_tree() -> void:
	_unbind()
	_clear_jobs()


func _can_work() -> bool:
	return _simulation_enabled and is_instance_valid(_session) \
		and _session.phase == GameSession.Phase.PREPARATION \
		and is_instance_valid(_level) and _level.get("layout_kind") == "compact" \
		and is_instance_valid(_container)


func _refresh_records() -> void:
	if not is_instance_valid(_evacuation) or not _evacuation.has_method("get_rescued_records"):
		return
	for raw in _evacuation.get_rescued_records():
		if not raw is Dictionary:
			continue
		var identity := int(raw.get("worker_id", 0))
		var rescued_day := int(raw.get("rescued_day", 0))
		var raw_source = raw.get("villager")
		var source: Node2D = raw_source as Node2D if is_instance_valid(raw_source) else null
		var home: Vector2 = raw.get("home", Vector2.INF)
		if identity <= 0 or rescued_day <= 0 or not is_instance_valid(source) or not home.is_finite():
			continue
		if not _records.has(identity):
			_records[identity] = {"rescued_day":rescued_day, "source":weakref(source), "home":home}


func _dispatch_available() -> void:
	if not _can_work() or _retry_remaining > 0.0:
		return
	var departure_slot := 0
	var path_failed := false
	for identity in _records.keys():
		var record: Dictionary = _records[identity]
		if _jobs.has(identity) or _session.day <= int(record["rescued_day"]) \
				or int(_dispatched_day.get(identity, 0)) == _session.day:
			continue
		var source := _source(record)
		if source == null:
			continue
		var points := _build_outbound_path(record["home"])
		if points.size() < 2:
			path_failed = true
			continue
		var worker := WORKER_SCRIPT.new() as LumberWorker
		worker.name = "LumberWorker_%d" % identity
		worker.speed = worker_speed
		_container.add_child(worker)
		if not worker.start_trip(identity, points, away_duration, fade_duration,
				float(departure_slot) * maxf(0.0, departure_spacing)):
			worker.queue_free()
			continue
		departure_slot += 1
		var was_visible := source.visible
		source.hide()
		_jobs[identity] = {"worker":worker, "source":record["source"],
			"original_visible":was_visible, "rescued_day":record["rescued_day"]}
		_dispatched_day[identity] = _session.day
	if path_failed:
		_retry_remaining = maxf(0.25, path_retry_interval)
	_apply_visibility()


func _build_outbound_path(home: Vector2) -> PackedVector2Array:
	var result := PackedVector2Array([home])
	for local_point in ROUTE_POINTS:
		var target := _level.to_global(local_point)
		var segment := NAVIGATION.find_path(_level, result[-1], target,
			LumberWorker.CLEARANCE, _gates, _obstacles)
		if segment.is_empty():
			return PackedVector2Array()
		for point in segment:
			if not point.is_equal_approx(result[-1]):
				result.append(point)
	return result


func _deliver(identity: int, job: Dictionary) -> void:
	# The session checks phase, rescue date and same-person/day uniqueness again.
	var amount := maxi(1, materials_per_worker)
	var accepted := _session.grant_lumber_delivery(identity, int(job["rescued_day"]), amount)
	if accepted:
		var totals: Dictionary = _day_deliveries.get(_session.day, {"workers":0, "materials":0})
		totals["workers"] += 1
		totals["materials"] += amount
		_day_deliveries[_session.day] = totals
		delivery_completed.emit(identity, amount)
	_restore_source(job)
	var worker := _worker(job)
	if is_instance_valid(worker):
		worker.queue_free()
	_jobs.erase(identity)
	_notify_counts()


func _on_phase_changed(_phase: int, _day: int) -> void:
	# Preserve unfinished trips overnight. They consume the following day's slot
	# and still need their remaining walk/work/return before receiving anything.
	if _can_work():
		for identity in _jobs:
			_dispatched_day[identity] = _session.day
		_scan_remaining = 0.0
		_refresh_records()
	_apply_visibility()
	_notify_counts()


func _on_rescued_records_changed() -> void:
	_refresh_records()
	_scan_remaining = 0.0
	_notify_counts()


func _apply_visibility() -> void:
	var show_workers := _can_work()
	for worker in get_workers():
		worker.set_trip_visible(show_workers)


func _source(record: Dictionary) -> Node2D:
	var reference: WeakRef = record.get("source")
	if reference == null:
		return null
	var value = reference.get_ref()
	return value as Node2D if is_instance_valid(value) else null


func _worker(job: Dictionary) -> LumberWorker:
	var value = job.get("worker")
	return value as LumberWorker if is_instance_valid(value) else null


func _notify_counts() -> void:
	var counts := get_counts()
	if counts != _published_counts:
		_published_counts = counts.duplicate()
		counts_changed.emit()


func _restore_source(job: Dictionary) -> void:
	var source := _source(job)
	if source != null:
		source.visible = bool(job.get("original_visible", true))


func _clear_jobs() -> void:
	for job in _jobs.values():
		_restore_source(job)
		var worker := _worker(job)
		if is_instance_valid(worker) and not worker.is_queued_for_deletion():
			worker.queue_free()
	_jobs.clear()


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	if is_instance_valid(_evacuation) and _evacuation.has_signal("counters_changed") \
			and _evacuation.is_connected("counters_changed", _on_rescued_records_changed):
		_evacuation.disconnect("counters_changed", _on_rescued_records_changed)
