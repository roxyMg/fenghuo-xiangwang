class_name WaveManager
extends Node
## Owns the real-night spawn queue and living registry; never reads preview_night.

signal night_cleared
signal counts_changed
signal enemy_health_setting_changed(maximum: int)

const ENEMY_SCENE: PackedScene = preload("res://scenes/actors/enemies/sword_raider.tscn")
const ELITE_SCENE: PackedScene = preload("res://scenes/actors/enemies/elite_swordsman.tscn")
const SPEARMAN_SCENE: PackedScene = preload("res://scenes/actors/enemies/spearman.tscn")
const ARCHER_SCENE: PackedScene = preload("res://scenes/actors/enemies/archer.tscn")
const MATCHLOCK_SCENE: PackedScene = preload("res://scenes/actors/enemies/matchlock_gunner.tscn")
const ENEMY_SCENES := {"sword_raider": ENEMY_SCENE, "elite_swordsman": ELITE_SCENE,
	"spearman": SPEARMAN_SCENE, "archer": ARCHER_SCENE, "matchlock_gunner": MATCHLOCK_SCENE}
const CARRIER_SCENE = preload("res://scenes/actors/enemies/assault_carrier.tscn")
const BOAT_DEFINITION = preload("res://data/enemies/boat_squad.tres")
const LADDER_DEFINITION = preload("res://data/enemies/ladder_squad.tres")
const ASSAULT_ROUTES = preload("res://scripts/systems/assault_route_planner.gd")

@export_range(1, 20, 1) var enemies_per_route: int = 3
@export_range(0.1, 10.0, 0.1) var spawn_interval: float = 1.4
@export_range(1, 10000, 1) var enemy_max_health: int = 12

var withdrawn_count: int = 0
var drowned_count: int = 0

var living_count: int:
	get:
		return _enemies.size()
var pending_count: int:
	get:
		return _pending_routes.size()
var elite_living_count: int:
	get:
		return _count_living_kind("elite_swordsman")
var spearman_living_count: int:
	get:
		return _count_living_kind("spearman")
var archer_living_count: int:
	get: return _count_living_kind("archer")
var matchlock_living_count: int:
	get: return _count_living_kind("matchlock_gunner")
var carrier_living_count: int:
	get: return get_carriers().size()
var passenger_pending_count: int:
	get:
		var count := 0
		for order in _pending_routes:
			if order.has("assault_kind"):
				count += _definition(order["assault_kind"]).passenger_kinds.size()
		for carrier in get_carriers():
			count += carrier.passenger_count
		return count

var _session: GameSession
var _core: RefugeCore
var _actors_parent: Node2D
var _cached_routes: Array[Path2D] = []
var _pending_routes: Array[Dictionary] = []
var _enemies: Array[RouteEnemy] = []
var _spawn_timer: float = 0.0
var _simulation_enabled: bool = true
var _night_active: bool = false
var _active_day: int = 0
var _gate_manager: GateManager
var _build_manager: Node
var _level: YongchangGraybox
var _melee_soldiers: Array[Node2D] = []
var _civilian_provider: Node
var _enemy_health_override_active: bool = false
var _enemy_scenes: Dictionary = ENEMY_SCENES.duplicate()
var _assault_plans: Dictionary = {}
var _assault_plans_ready: bool = false
var _carrier_plans: Dictionary = {}
var _entries: Array[Dictionary] = []
var _assault_branch_cursor := {"boat":0, "ladder":0}
var _ladder_spans: Array[Dictionary] = []
var _hidden_ambient_boats: Array[Node2D] = []


func _physics_process(delta: float) -> void:
	if not _can_simulate() or not _night_active:
		return
	_advance_entries(maxf(0.0, delta))
	_spawn_timer -= maxf(0.0, delta)
	while _spawn_timer <= 0.0 and not _pending_routes.is_empty():
		_spawn_timer += maxf(0.1, spawn_interval)
		var order: Dictionary = _pending_routes.pop_front()
		if order.has("assault_kind"):
			_spawn_assault(order["assault_kind"])
		else:
			_spawn_enemy(order["route"], order["enemy_kind"])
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
	_level = level
	_assault_plans.clear()
	_assault_plans_ready = false
	_assault_branch_cursor = {"boat":0, "ladder":0}
	_melee_soldiers.clear()
	_civilian_provider = null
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
	var composition := get_night_enemy_composition(night)
	var elite_budget: int = composition["elite"]
	var elite_round := mini(2, count - 1)
	for _round in count:
		for index in range(routes.size()):
			var elite := _round == elite_round and index >= routes.size() - elite_budget
			_pending_routes.append({"route": routes[index],
				"enemy_kind": "elite_swordsman" if elite else "sword_raider"})
	# Replace the last ordinary slots without touching the first round or elites.
	var spear_budget: int = composition["spearman"]
	for index in range(_pending_routes.size() - 1, routes.size() - 1, -1):
		if spear_budget <= 0:
			break
		if _pending_routes[index]["enemy_kind"] == "sword_raider":
			_pending_routes[index]["enemy_kind"] = "spearman"
			spear_budget -= 1
	if composition["boat_groups"] > 0 and night == 4:
		var foot_orders: Array[Dictionary] = []
		for kind in ["sword_raider", "elite_swordsman"]:
			for order in _pending_routes:
				if order.get("enemy_kind", "") == kind:
					foot_orders.append(order)
					break
		_pending_routes = foot_orders
		_pending_routes.append({"assault_kind":"boat"})
	elif night == 5 and composition["boat_groups"] > 0 \
			and composition["ladder_groups"] > 0:
		_pending_routes.clear()
		_pending_routes.append({"assault_kind":"boat"})
		_pending_routes.append({"assault_kind":"ladder"})
	_spawn_timer = 0.0
	_night_active = true
	counts_changed.emit()
	return true


## Snapshot of live instances; callers must still validate references after damage.
func get_enemies() -> Array[RouteEnemy]:
	return _enemies.duplicate()


## Equipment, not its protected crew, is registered as a damageable target.
func get_carriers() -> Array[AssaultCarrier]:
	var result: Array[AssaultCarrier] = []
	for enemy in _enemies:
		if is_instance_valid(enemy) and enemy is AssaultCarrier \
				and not enemy.has_released and not enemy.is_queued_for_deletion():
			result.append(enemy)
	return result


func get_combat_level() -> YongchangGraybox:
	return _level


## Extend this run's registry. Existing type IDs cannot be silently replaced.
func register_enemy_scene(kind: String, scene: PackedScene) -> bool:
	if kind.strip_edges().is_empty() or scene == null or _enemy_scenes.has(kind):
		return false
	var probe := scene.instantiate()
	var valid := probe is RouteEnemy and not probe is AssaultCarrier
	probe.free()
	if not valid:
		return false
	_enemy_scenes[kind] = scene
	return true


## F2's explicit extra group participates in the real night and its clear condition.
## A missing route/preset rejects the whole request without partial actors.
func spawn_assault_group(kind: String) -> bool:
	if not _can_simulate() or not is_instance_valid(_level) \
			or _level.layout_kind != "compact":
		return false
	_ensure_assault_plans()
	if not _spawn_assault(kind):
		return false
	_night_active = true
	return true


## Explicit developer reinforcements reuse the authored eastern attack route.
## This never changes formal wave budgets, transport presets or preview state.
func spawn_developer_enemy(kind: String) -> bool:
	if kind not in ["archer", "matchlock_gunner"] or not _can_simulate() \
			or not is_instance_valid(_level) or _level.layout_kind != "compact":
		return false
	var route: Path2D
	for path in _cached_routes:
		if str(path.name) == "EastAssault":
			route = path
			break
	if route == null:
		return false
	if _spawn_enemy(route, kind) == null:
		return false
	_night_active = true
	return true


## Replace a few existing soldiers; never add enemies or alter the authored routes.
## The first round of every route remains ordinary, including short custom waves.
func get_night_enemy_composition(night: int) -> Dictionary:
	var route_count := 0
	for path in _cached_routes:
		if night in path.get_meta("nights", []):
			route_count += 1
	var rounds := enemies_per_route + floori(float(night - 1) / 2.0)
	var total := route_count * maxi(0, rounds)
	var elite := mini(route_count, maxi(1, night - 2)) if night >= 2 and rounds >= 2 else 0
	var spear_slots := maxi(0, total - route_count - elite)
	var spearman := mini(mini(route_count, maxi(1, night - 3)), spear_slots) \
		if night >= 3 and rounds >= 2 else 0
	var result := {"ordinary": total - elite - spearman, "elite": elite,
		"spearman": spearman, "total": total, "boat_groups":0,
		"ladder_groups":0, "carried":0, "foot":total, "other":0}
	if night < 4 or enemies_per_route < 3:
		return result
	_ensure_assault_plans()
	if night == 4 and _assault_plans.has("boat") and _valid_definition(BOAT_DEFINITION):
		var kinds: Array[String] = BOAT_DEFINITION.passenger_kinds.duplicate()
		kinds.append_array(["sword_raider", "elite_swordsman"])
		_set_composition_kinds(result, kinds)
		result["boat_groups"] = 1
		result["carried"] = BOAT_DEFINITION.passenger_kinds.size()
		result["foot"] = 2
	elif night == 5 and _assault_plans.has("boat") and _assault_plans.has("ladder") \
			and _valid_definition(BOAT_DEFINITION) and _valid_definition(LADDER_DEFINITION):
		var kinds: Array[String] = BOAT_DEFINITION.passenger_kinds.duplicate()
		kinds.append_array(LADDER_DEFINITION.passenger_kinds)
		_set_composition_kinds(result, kinds)
		result["boat_groups"] = 1
		result["ladder_groups"] = 1
		result["carried"] = kinds.size()
		result["foot"] = 0
	return result


func _count_living_kind(kind: String) -> int:
	var count := 0
	for enemy in _enemies:
		if is_instance_valid(enemy) and not enemy.is_dead \
				and enemy.has_method("get_combat_status") and enemy.get("enemy_kind") == kind:
			count += 1
	return count


## Inject this run's actors without making the enemy depend on their scene types.
func bind_combat_targets(player: Node2D, followers: Array, civilians: Node) -> void:
	_melee_soldiers.clear()
	if is_instance_valid(player):
		_melee_soldiers.append(player)
	for follower in followers:
		if is_instance_valid(follower) and follower is Node2D:
			_melee_soldiers.append(follower)
	_civilian_provider = civilians
	_refresh_enemy_combat_context()


## H replaces only the navigation surface, preserving each enemy's battle state.
func set_level(map: YongchangGraybox) -> void:
	_restore_ambient_boats()
	_level = map
	if is_instance_valid(map) and map.layout_kind == "compact":
		for carrier in get_carriers():
			if carrier.carrier_kind == "boat":
				_hide_ambient_boats(carrier.get_transport_points())
	_refresh_enemy_combat_context()


## A fresh small snapshot; enemies cache their searches instead of polling per frame.
func get_melee_targets() -> Array[Node2D]:
	var targets: Array[Node2D] = []
	if not _can_simulate():
		return targets
	for soldier in _melee_soldiers:
		# A freed infantry node cannot be passed through a typed Node2D argument.
		if is_instance_valid(soldier) and is_melee_target_available(soldier):
			targets.append(soldier)
	if is_instance_valid(_civilian_provider) and _civilian_provider.has_method("get_attackable_villagers"):
		for civilian in _civilian_provider.get_attackable_villagers():
			if is_melee_target_available(civilian):
				targets.append(civilian)
	if is_instance_valid(_build_manager) and _build_manager.has_method("get_buildings"):
		for building in _build_manager.get_buildings():
			if is_melee_target_available(building):
				targets.append(building)
	return targets


## Recheck at the blade's impact: sheltered/rescued civilians cannot retain a lock.
func is_melee_target_available(target: Node2D) -> bool:
	if not _can_simulate() or not is_instance_valid(target) \
			or target.is_queued_for_deletion() or not target.has_method("take_damage"):
		return false
	if _melee_soldiers.has(target):
		return not bool(target.get("is_dead"))
	if is_instance_valid(_civilian_provider) and _civilian_provider.has_method("get_attackable_villagers") \
			and target.is_in_group("damageable_villagers"):
		for civilian in _civilian_provider.get_attackable_villagers():
			if civilian == target:
				return true
	if is_instance_valid(_build_manager) and _build_manager.has_method("get_buildings"):
		# TypedArray.find rejects a civilian argument in Array[DefenseBuilding].
		# Compare object identities without asking a typed array to cast the target.
		for building in _build_manager.get_buildings():
			if building == target:
				return building.tower_kind != "barricade" and building.is_operational
	return false


## Ordinary swordsmen engage nearby defenders before other exposed targets.
func get_melee_target_priority(target: Node2D) -> int:
	return 0 if _melee_soldiers.has(target) else 1


func _refresh_enemy_combat_context() -> void:
	for enemy in get_enemies():
		if enemy.has_method("bind_combat_context"):
			enemy.bind_combat_context(_level, self)


## Change this run's enemy health, optionally refilling currently living enemies.
func set_enemy_max_health(value: int, apply_existing: bool = true) -> bool:
	if value <= 0 or value > 10000:
		return false
	enemy_max_health = value
	_enemy_health_override_active = true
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


func _spawn_enemy(route: Path2D, enemy_kind: String = "sword_raider") -> RouteEnemy:
	var enemy := _create_enemy(route, enemy_kind)
	if enemy == null:
		return null
	_register_enemy(enemy)
	counts_changed.emit()
	return enemy


func _create_enemy(route: Path2D, enemy_kind: String) -> RouteEnemy:
	if not _enemy_scenes.has(enemy_kind) or not is_instance_valid(_actors_parent):
		return null
	var scene: PackedScene = _enemy_scenes[enemy_kind]
	var enemy := scene.instantiate() as RouteEnemy
	if enemy == null:
		return null
	# Presets differ by type until the developer explicitly applies a common HP.
	# Existing exported custom values also retain their former absolute semantics.
	if _enemy_health_override_active or enemy_max_health != 12 or enemy_kind == "sword_raider":
		enemy.max_health = enemy_max_health
	_actors_parent.add_child(enemy)
	if not enemy.configure(route, _core):
		enemy.queue_free()
		return null
	if is_instance_valid(_gate_manager):
		_gate_manager.bind_enemy(enemy)
	if is_instance_valid(_build_manager):
		enemy.bind_build_manager(_build_manager)
	if enemy.has_method("bind_combat_context"):
		enemy.bind_combat_context(_level, self)
	return enemy


func _register_enemy(enemy: RouteEnemy) -> void:
	_enemies.append(enemy)
	enemy.died.connect(_on_enemy_died)
	if enemy.has_signal("withdrew"):
		enemy.connect("withdrew", _on_enemy_withdrew)
	enemy.tree_exiting.connect(_on_enemy_exiting.bind(enemy))
	enemy.set_simulation_enabled(_can_simulate())


func _definition(kind: String) -> AssaultSquadDefinition:
	return BOAT_DEFINITION if kind == "boat" else LADDER_DEFINITION if kind == "ladder" else null


func _valid_definition(definition: AssaultSquadDefinition) -> bool:
	if definition == null or not definition.is_valid():
		return false
	for kind in definition.passenger_kinds:
		if not _enemy_scenes.has(kind):
			return false
	return true


func _ensure_assault_plans() -> void:
	if _assault_plans_ready or not is_instance_valid(_level) \
			or _level.layout_kind != "compact" or _level.get_node_or_null("Ground") == null:
		return
	_assault_plans_ready = true
	for kind in ["boat", "ladder"]:
		var branches: Array[Dictionary] = []
		for branch in 2:
			var plan := ASSAULT_ROUTES.create_plan(_level, kind, _cached_routes, branch)
			if not plan.is_empty():
				branches.append(plan)
		if not branches.is_empty():
			_assault_plans[kind] = branches


func _set_composition_kinds(composition: Dictionary, kinds: Array[String]) -> void:
	composition["ordinary"] = kinds.count("sword_raider")
	composition["elite"] = kinds.count("elite_swordsman")
	composition["spearman"] = kinds.count("spearman")
	composition["total"] = kinds.size()
	composition["other"] = kinds.size() - int(composition["ordinary"]) \
		- int(composition["elite"]) - int(composition["spearman"])


func _spawn_assault(kind: String) -> bool:
	var definition := _definition(kind)
	if not _can_simulate() or not _assault_plans.has(kind) \
			or not _valid_definition(definition) or not is_instance_valid(_actors_parent):
		return false
	var branches: Array = _assault_plans[kind]
	var branch_index: int = int(_assault_branch_cursor[kind]) % branches.size()
	var plan: Dictionary = branches[branch_index]
	var carrier := CARRIER_SCENE.instantiate() as AssaultCarrier
	_actors_parent.add_child(carrier)
	if not carrier.configure_assault(plan["transport"], _core, definition):
		carrier.queue_free()
		return false
	carrier.route_id = plan["route_id"]
	if _enemy_health_override_active or enemy_max_health != 12:
		carrier.set_max_health(enemy_max_health, true)
	carrier.bind_combat_context(_level, self)
	carrier.bind_gate_manager(_gate_manager)
	carrier.bind_build_manager(_build_manager)
	carrier.set_deployment_span(plan["entry"])
	carrier.set_meta("assault_route_label", plan["label"])
	if kind == "boat":
		_hide_ambient_boats(plan["transport"])
	_carrier_plans[carrier.get_instance_id()] = plan.duplicate(true)
	_register_enemy(carrier)
	carrier.squad_released.connect(_on_squad_released)
	_assault_branch_cursor[kind] = int(_assault_branch_cursor[kind]) + 1
	counts_changed.emit()
	return true


## Normal deployment remains equipment-only until a complete safe squad fits.
## The actor asks synchronously before emitting; no partial passengers are created.
func can_release_carrier(raw: RouteEnemy, reason: String) -> bool:
	var carrier := raw as AssaultCarrier
	if carrier == null or not _can_simulate() \
			or not _carrier_plans.has(carrier.get_instance_id()):
		return false
	var plan: Dictionary = _carrier_plans[carrier.get_instance_id()]
	var deployment := _deployment_for(carrier, reason, plan)
	if deployment.size() != carrier.passenger_count:
		return false
	plan["deployment"] = deployment
	return true


func _on_squad_released(raw: RouteEnemy, reason: String) -> void:
	var carrier := raw as AssaultCarrier
	if carrier == null or not _can_simulate() or not _enemies.has(carrier):
		return
	var identity := carrier.get_instance_id()
	if not _carrier_plans.has(identity):
		return
	var plan: Dictionary = _carrier_plans[identity]
	if carrier.carrier_kind == "boat" and reason == "destroyed":
		# Crew was never spawned: sinking resolves its full protected headcount once.
		drowned_count += carrier.passenger_count
		_carrier_plans.erase(identity)
		_remove_enemy(carrier)
		carrier.queue_free()
		return
	var kinds := carrier.get_passenger_kinds()
	for kind in kinds:
		if not _enemy_scenes.has(kind):
			return
	var entry_mode := "disembarking" if carrier.carrier_kind == "boat" else "climbing"
	var entry_from := carrier.global_position
	var duration: float = plan["entry_duration"]
	if reason == "destroyed":
		# A broken ladder cannot confer its wall crossing. Continue to the real gate.
		entry_mode = "dispersing"
		duration = 0.0
	var deployment: Array = plan.get("deployment", []) if reason != "destroyed" else []
	if deployment.size() != kinds.size():
		deployment = _deployment_for(carrier, reason, plan)
	if deployment.size() != kinds.size():
		return
	var prepared: Array[RouteEnemy] = []
	for index in kinds.size():
		var path := _make_runtime_path(deployment[index]["points"], "ReleasedSquad")
		var soldier := _create_enemy(path, kinds[index])
		path.queue_free()
		if soldier == null:
			for previous in prepared:
				previous.queue_free()
			return
		prepared.append(soldier)
	# No physics or clear callback can observe a gap between the carrier and crew.
	for index in prepared.size():
		var soldier := prepared[index]
		_register_enemy(soldier)
		soldier.set_simulation_enabled(false)
		var destination: Vector2 = deployment[index]["points"][0]
		# Broken equipment exposes a scattered squad immediately, rather than six
		# overlapping bodies that look like one enemy until their delayed AI starts.
		var origin: Vector2 = destination if entry_mode == "dispersing" else entry_from
		soldier.global_position = origin
		soldier.set_meta("assault_entry_state", entry_mode)
		_entries.append({"enemy":soldier, "elapsed":-0.14 * index,
			"duration":duration, "from":origin, "to":destination})
	_carrier_plans.erase(identity)
	if entry_mode == "climbing":
		_keep_ladder_span(carrier, plan["entry"], duration + 0.14 * (kinds.size() - 1))
	_remove_enemy(carrier)
	carrier.queue_free()


func _deployment_for(carrier: AssaultCarrier, reason: String, plan: Dictionary) -> Array[Dictionary]:
	var base: PackedVector2Array = plan["ground"]
	if reason == "destroyed":
		base = _remaining_transport(carrier.global_position, plan["transport"])
		base = ASSAULT_ROUTES._join(base, plan["emergency"])
	if base.size() < 2:
		return []
	var origin := base[0]
	var offsets: Array[Vector2] = []
	for y in range(-4, 5):
		for x in range(-4, 5):
			offsets.append(Vector2(x,y) * 18.0)
	offsets.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.length_squared() < b.length_squared())
	var result: Array[Dictionary] = []
	for offset in offsets:
		var position := origin + offset
		if not _deployment_point_clear(position):
			continue
		var path := ASSAULT_ROUTES.NAVIGATION.find_path(_level, position, base[1],
			ASSAULT_ROUTES.CLEARANCE, null, _build_manager)
		if path.is_empty():
			continue
		path = ASSAULT_ROUTES._join(path, base.slice(1))
		result.append({"points":path})
		if result.size() == carrier.passenger_count:
			return result
	if reason == "destroyed" and carrier.carrier_kind == "ladder" \
			and ASSAULT_ROUTES.NAVIGATION.segment_clear(_level, origin, origin, 9.0):
		# A narrow bridge still admits a six-man single-file dispersion. Slots are
		# delayed individually, not placed across water or through a nearby wall.
		result.clear()
		for _index in carrier.passenger_count:
			result.append({"points":base.duplicate()})
	return result


func _deployment_point_clear(point: Vector2) -> bool:
	if not ASSAULT_ROUTES.NAVIGATION.segment_clear(_level, point, point,
			ASSAULT_ROUTES.CLEARANCE, null, _build_manager):
		return false
	var shape := CircleShape2D.new()
	shape.radius = 9.0
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 2
	return _level.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _advance_entries(delta: float) -> void:
	for span in _ladder_spans.duplicate():
		span["remaining"] = float(span["remaining"]) - delta
		if span["remaining"] <= 0.0:
			if is_instance_valid(span["sprite"]):
				span["sprite"].queue_free()
			_ladder_spans.erase(span)
	for entry in _entries.duplicate():
		var enemy = entry["enemy"]
		if not is_instance_valid(enemy) or enemy.is_dead or enemy.is_queued_for_deletion():
			_entries.erase(entry)
			continue
		entry["elapsed"] = float(entry["elapsed"]) + delta
		if entry["elapsed"] < 0.0:
			continue
		var fraction := 1.0 if entry["duration"] <= 0.0 else \
			clampf(float(entry["elapsed"]) / float(entry["duration"]), 0.0, 1.0)
		enemy.global_position = Vector2(entry["from"]).lerp(entry["to"], fraction)
		if fraction >= 1.0:
			enemy.remove_meta("assault_entry_state")
			_entries.erase(entry)
			enemy.set_simulation_enabled(_can_simulate())


## Reuse the same painted ladder while the exposed crew crosses its visible span.
func _keep_ladder_span(carrier: AssaultCarrier, points: PackedVector2Array, duration: float) -> void:
	var sprite := carrier.make_deployed_ladder(points)
	if sprite == null:
		return
	_actors_parent.add_child(sprite)
	sprite.global_position = (points[0] + points[1]) * 0.5
	_ladder_spans.append({"sprite":sprite, "remaining":duration})


func _clear_ladder_spans() -> void:
	for span in _ladder_spans:
		if is_instance_valid(span["sprite"]):
			span["sprite"].queue_free()
	_ladder_spans.clear()


## Decorative fishing boats vacate the active waterway for this night. Keep the
## authored map untouched and restore its visuals on dawn, teardown or H rebinding.
func _hide_ambient_boats(points: PackedVector2Array) -> void:
	for node in _level.find_children("*", "Node2D", true, false):
		if node.get_meta("kind", "") != "boat" or not node.visible \
				or bool(node.get_meta("blocking", false)):
			continue
		var footprint: Rect2 = node.get_meta("footprint", Rect2())
		var centre := _level.to_global(footprint.get_center())
		for index in range(1, points.size()):
			var closest := Geometry2D.get_closest_point_to_segment(centre, points[index-1], points[index])
			if centre.distance_to(closest) < 56.0:
				_hidden_ambient_boats.append(node)
				node.hide()
				break


func _restore_ambient_boats() -> void:
	for boat in _hidden_ambient_boats:
		if is_instance_valid(boat):
			boat.show()
	_hidden_ambient_boats.clear()


func _make_runtime_path(points: PackedVector2Array, name_hint: String) -> Path2D:
	var path := Path2D.new()
	path.name = name_hint
	path.top_level = true
	path.curve = Curve2D.new()
	for point in points:
		path.curve.add_point(point)
	add_child(path)
	return path


func _remaining_transport(position: Vector2, points: PackedVector2Array) -> PackedVector2Array:
	var best := INF
	var next := 1
	for index in range(1, points.size()):
		var closest := Geometry2D.get_closest_point_to_segment(position, points[index - 1], points[index])
		var distance := position.distance_squared_to(closest)
		if distance < best:
			best = distance
			next = index
	return ASSAULT_ROUTES._join(PackedVector2Array([position]), points.slice(next))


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
		_clear_ladder_spans()
		_restore_ambient_boats()
		_pending_routes.clear()
		counts_changed.emit()
	_update_enemy_simulation()


func _update_enemy_simulation() -> void:
	for enemy in _enemies:
		if is_instance_valid(enemy):
			var entering := false
			for entry in _entries:
				if entry["enemy"] == enemy:
					entering = true
					break
			enemy.set_simulation_enabled(_can_simulate() and not entering)


func _on_enemy_died(enemy: RouteEnemy) -> void:
	_remove_enemy(enemy)


func _on_enemy_withdrew(enemy: RouteEnemy) -> void:
	if not _enemies.has(enemy):
		return
	withdrawn_count += 1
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
	_clear_ladder_spans()
	_restore_ambient_boats()
	withdrawn_count = 0
	drowned_count = 0
	_entries.clear()
	_carrier_plans.clear()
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
