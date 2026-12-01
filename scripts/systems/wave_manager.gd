class_name WaveManager
extends Node
## Owns the real-night spawn queue and living registry; never reads preview_night.

signal night_cleared
signal counts_changed
signal enemy_health_setting_changed(maximum: int)

const ENEMY_SCENE: PackedScene = preload("res://scenes/actors/enemies/route_enemy.tscn")

@export_range(1, 20, 1) var enemies_per_route: int = 3
@export_range(0.1, 10.0, 0.1) var spawn_interval: float = 1.4
@export_range(1, 10000, 1) var enemy_max_health: int = 12

var living_count: int:
	get:
		return _enemies.size()
var pending_count: int:
	get:
		return _pending_routes.size()

var _session: GameSession
var _core: RefugeCore
var _actors_parent: Node2D
var _cached_routes: Array[Path2D] = []
var _pending_routes: Array[Path2D] = []
var _enemies: Array[RouteEnemy] = []
var _spawn_timer: float = 0.0
var _simulation_enabled: bool = true
var _night_active: bool = false
var _active_day: int = 0
var _gate_manager: GateManager
var _build_manager: Node


func _physics_process(delta: float) -> void:
	if not _can_simulate() or not _night_active:
		return
	_spawn_timer -= maxf(0.0, delta)
	while _spawn_timer <= 0.0 and not _pending_routes.is_empty():
		_spawn_timer += maxf(0.1, spawn_interval)
		_spawn_enemy(_pending_routes.pop_front())
	_check_night_cleared()


## Bind explicit run dependencies and cache paths before the map can be replaced.
## Rebinding clears the previous queue/actors; call once for a newly loaded run.
func bind(session: GameSession, level: YongchangGraybox,
		core: RefugeCore, actors_parent: Node2D) -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	_clear_night()
	for path in _cached_routes:
		path.free()
	_cached_routes.clear()
	_session = session
	_core = core
	_actors_parent = actors_parent
	if not is_instance_valid(session) or not is_instance_valid(level):
		return
	var routes := level.get_node_or_null("Routes")
	if routes != null:
		for child in routes.get_children():
			if child is Path2D and child.get_meta("kind", "") == "enemy" \
					and bool(child.get_meta("spawn_enabled", true)):
				_cache_route(child)
	_session.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(_session.phase, _session.day)


## Only the bound session's actual NIGHT can start a wave; repeats are rejected.
func start_night(night: int) -> bool:
	if not is_instance_valid(_session) or _session.phase != GameSession.Phase.NIGHT:
		return false
	if night != _session.day or _night_active or _active_day == night:
		return false
	if not is_instance_valid(_core):
		return false
	if _core.is_destroyed or not is_instance_valid(_actors_parent):
		return false
	_clear_night()
	_active_day = night
	var routes: Array[Path2D] = []
	for path in _cached_routes:
		if night in path.get_meta("nights", []):
			routes.append(path)
	var count := enemies_per_route + floori(float(night - 1) / 2.0)
	for _round in count:
		for route in routes:
			_pending_routes.append(route)
	_spawn_timer = 0.0
	_night_active = true
	counts_changed.emit()
	return true


## Snapshot of live instances; callers must still validate references after damage.
func get_enemies() -> Array[RouteEnemy]:
	return _enemies.duplicate()


## Change this run's enemy health, optionally refilling currently living enemies.
func set_enemy_max_health(value: int, apply_existing: bool = true) -> bool:
	if value <= 0 or value > 10000:
		return false
	enemy_max_health = value
	if apply_existing:
		for enemy in get_enemies():
			if is_instance_valid(enemy) and not enemy.is_dead:
				enemy.set_max_health(value, true)
	enemy_health_setting_changed.emit(value)
	return true


## Reference-map mode freezes the queue and every living actor without resetting.
func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	_update_enemy_simulation()


## Inject the current run's physical gates into both existing and future enemies.
func bind_gate_manager(value: GateManager) -> void:
	_gate_manager = value
	for enemy in get_enemies():
		if is_instance_valid(_gate_manager):
			_gate_manager.bind_enemy(enemy)


## Obstacles are run-owned and must reach both living and subsequently spawned units.
func bind_build_manager(value: Node) -> void:
	_build_manager = value
	for enemy in get_enemies():
		enemy.bind_build_manager(value)


func _cache_route(source: Path2D) -> void:
	if source.curve == null:
		return
	var path := Path2D.new()
	path.name = source.name
	path.top_level = true
	path.transform = source.global_transform
	path.curve = source.curve.duplicate() as Curve2D
	path.set_meta("nights", source.get_meta("nights", []))
	add_child(path)
	_cached_routes.append(path)


func _spawn_enemy(route: Path2D) -> void:
	var enemy := ENEMY_SCENE.instantiate() as RouteEnemy
	enemy.max_health = enemy_max_health
	_actors_parent.add_child(enemy)
	if not enemy.configure(route, _core):
		enemy.queue_free()
		counts_changed.emit()
		return
	if is_instance_valid(_gate_manager):
		_gate_manager.bind_enemy(enemy)
	if is_instance_valid(_build_manager):
		enemy.bind_build_manager(_build_manager)
	_enemies.append(enemy)
	enemy.died.connect(_on_enemy_died)
	enemy.tree_exiting.connect(_on_enemy_exiting.bind(enemy))
	enemy.set_simulation_enabled(_can_simulate())
	counts_changed.emit()


func _can_simulate() -> bool:
	return _simulation_enabled and is_instance_valid(_session) \
		and _session.phase == GameSession.Phase.NIGHT \
		and is_instance_valid(_core) and not _core.is_destroyed


func _on_phase_changed(phase: int, day: int) -> void:
	if phase == GameSession.Phase.NIGHT:
		start_night(day)
	elif phase == GameSession.Phase.PREPARATION:
		_clear_night()
	else:
		_night_active = false
		_pending_routes.clear()
		counts_changed.emit()
	_update_enemy_simulation()


func _update_enemy_simulation() -> void:
	for enemy in _enemies:
		if is_instance_valid(enemy):
			enemy.set_simulation_enabled(_can_simulate())


func _on_enemy_died(enemy: RouteEnemy) -> void:
	_remove_enemy(enemy)


func _on_enemy_exiting(enemy: RouteEnemy) -> void:
	_remove_enemy(enemy)


func _remove_enemy(enemy: RouteEnemy) -> void:
	if not _enemies.has(enemy):
		return
	_enemies.erase(enemy)
	counts_changed.emit()
	_check_night_cleared()


func _check_night_cleared() -> void:
	if not _night_active or not _can_simulate():
		return
	if not _pending_routes.is_empty() or not _enemies.is_empty():
		return
	_night_active = false
	night_cleared.emit()
	_session.report_night_cleared()


func _clear_night() -> void:
	_night_active = false
	_pending_routes.clear()
	var previous := _enemies.duplicate()
	_enemies.clear()
	for enemy in previous:
		if is_instance_valid(enemy):
			enemy.set_simulation_enabled(false)
			enemy.queue_free()
	_spawn_timer = 0.0
	_active_day = 0
	counts_changed.emit()
