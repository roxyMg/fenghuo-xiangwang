class_name Barracks
extends Barricade
## A three-cell-square passive building deploys one paid-for squad, once per run.

signal soldier_spawned(soldier: Follower)

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const SOLDIER_PATH: String = "res://scenes/actors/ground_soldier.tscn"
const SQUAD: Array[String] = ["shield", "spear", "spear"]
const BODY_SIZE := Vector2(92.0, 92.0)

@export var spawn_interval: float = 0.8

var produced_count: int:
	get: return _produced_count
var pending_count: int:
	get: return SQUAD.size() - _produced_count
var is_exit_blocked: bool:
	get: return _exit_blocked
var production_status: String:
	get:
		if not is_operational:
			return "兵营已毁"
		if pending_count == 0:
			return "首队已出齐，不自动补员"
		if _exit_blocked:
			return "出口受阻，待出 %d 人" % pending_count
		return "待出 %d 人（1长牌、2长枪首队）" % pending_count

var _garrison_bound: bool = false
var _leader: CharacterBody2D
var _navigation_map: Node2D
var _gates: Node
var _build_manager: Node
var _actors_parent: Node2D
var _slot_base: int = 0
var _produced_count: int = 0
var _production_remaining: float = 0.8
var _exit_blocked: bool = false
var _soldiers: Array[Follower] = []
var _soldier_scene: PackedScene


func _init() -> void:
	tower_kind = "barracks"
	max_health = 100
	footprint_size = Vector2i(3, 3)


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or not is_operational or not _garrison_bound \
			or pending_count <= 0 or delta <= 0.0 or not is_instance_valid(_session):
		return
	# A night begun before the queue finishes preserves the paid-for remainder.
	if _session.phase not in [GameSession.Phase.PREPARATION, GameSession.Phase.DAWN]:
		return
	_production_remaining = maxf(0.0, _production_remaining - delta)
	if _production_remaining > 0.0:
		return
	_exit_blocked = not _try_spawn_soldier()
	_production_remaining = maxf(0.1, spawn_interval)
	queue_redraw()


## Rebinding navigation never refills the one-time squad or spends materials.
## Dependencies must belong to the current run. Invalid binding changes nothing.
func bind_garrison_context(leader: CharacterBody2D, wave: WaveManager,
		session: GameSession, map: Node2D, gates: Node, build_manager: Node,
		actors_parent: Node2D, slot_base: int) -> bool:
	if not is_instance_valid(leader) or not is_instance_valid(wave) \
			or not is_instance_valid(session) or not is_instance_valid(map) \
			or not is_instance_valid(actors_parent):
		return false
	_leader = leader
	_navigation_map = map
	_gates = gates
	_build_manager = build_manager
	_actors_parent = actors_parent
	bind(wave, session)
	if not _garrison_bound:
		_slot_base = maxi(0, slot_base)
		_production_remaining = maxf(0.1, spawn_interval)
	_garrison_bound = true
	return true


## Existing soldiers remain independent when this building is destroyed.
func get_soldiers() -> Array[Follower]:
	var result: Array[Follower] = []
	for soldier in _soldiers:
		if is_instance_valid(soldier) and not soldier.is_queued_for_deletion():
			result.append(soldier)
	return result


func get_production_status() -> String:
	return production_status


## H changes only the navigation surface; the paid queue and timer stay intact.
func set_level(map: Node2D) -> void:
	_navigation_map = map


func get_obstacle_bounds() -> Rect2:
	return Rect2(-BODY_SIZE * 0.5, BODY_SIZE)


## The eastern doorway is the one physical deployment exit in this prototype.
func get_spawn_exit() -> Vector2:
	return to_global(Vector2(BODY_SIZE.x * 0.5 + 14.0, 0.0))


func _try_spawn_soldier() -> bool:
	if not is_instance_valid(_leader) or not is_instance_valid(_navigation_map) \
			or not is_instance_valid(_actors_parent) or not _actors_parent.is_inside_tree():
		return false
	var door := get_spawn_exit()
	if not _spawn_point_clear(door):
		return false
	var position := _find_spawn_position(door)
	if not position.is_finite():
		return false
	if _soldier_scene == null:
		# Runtime loading keeps the BuildManager -> building -> actor -> Wave scene
		# dependency graph from acquiring a new preload cycle.
		_soldier_scene = load(SOLDIER_PATH) as PackedScene
	if _soldier_scene == null:
		return false
	var soldier := _soldier_scene.instantiate() as Follower
	if soldier == null:
		return false
	soldier.set("unit_kind", SQUAD[_produced_count])
	_actors_parent.add_child(soldier)
	soldier.bind(_leader, _wave, _session, _slot_base + _produced_count)
	soldier.bind_navigation(_navigation_map, _gates, _build_manager)
	soldier.global_position = position
	if not soldier.command_guard(position):
		soldier.queue_free()
		return false
	_soldiers.append(soldier)
	_produced_count += 1
	soldier_spawned.emit(soldier)
	return true


func _find_spawn_position(door: Vector2) -> Vector2:
	# Shield in front; spears occupy the two rear corners of a small formation.
	var offsets := [Vector2(24, 0), Vector2(0, -24), Vector2(0, 24),
		Vector2(24, -24), Vector2(24, 24), Vector2(48, 0)]
	for attempt in offsets.size():
		var index := (_produced_count + attempt) % offsets.size()
		var point: Vector2 = door + offsets[index]
		if _spawn_point_clear(point) and NAVIGATION.segment_clear(
				_navigation_map, door, point, 11.0, _gates, _build_manager):
			return point
	return Vector2.INF


func _spawn_point_clear(point: Vector2) -> bool:
	if not NAVIGATION.segment_clear(_navigation_map, point, point, 11.0,
			_gates, _build_manager):
		return false
	var shape := CircleShape2D.new()
	shape.radius = 11.0
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 2
	if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	for civilian in get_tree().get_nodes_in_group("damageable_villagers"):
		if civilian is Node2D and point.distance_to(civilian.global_position) < 22.0:
			return false
	return true


func _draw() -> void:
	draw_rect(Rect2(-48, -43, 96, 93), Color(0.04, 0.06, 0.04, 0.35))
	draw_rect(get_obstacle_bounds(), Color("6a6050"))
	draw_rect(get_obstacle_bounds(), Color("c2b38b"), false, 2.0)
	draw_rect(Rect2(-40, -37, 70, 74), Color("837556"))
	draw_rect(Rect2(-35, -29, 60, 58), Color("434b3f"))
	for y in [-25.0, 0.0, 25.0]:
		draw_line(Vector2(-32, y), Vector2(21, y), Color("b2aa86"), 3.0)
	draw_rect(Rect2(35, -12, 12, 24), Color("242e28"))
	draw_line(Vector2(37, -11), Vector2(46, -11), Color("e2c98d"), 2.0)
	draw_line(Vector2(-30, -40), Vector2(-30, -59), Color("c1a676"), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(-30, -59), Vector2(-6, -52),
		Vector2(-30, -45)]), Color("74b4a4"))
	draw_rect(Rect2(-40, -50, 80, 4), Color("303d31"))
	draw_rect(Rect2(-40, -50, 80.0 * health / maxi(1, max_health), 4), Color("9ccc9b"))
	for slot in SQUAD.size():
		var color := Color("94d5bd") if slot < _produced_count else Color("8d8064")
		draw_circle(Vector2(-15 + slot * 15, 39), 3.5, color)
	if _exit_blocked:
		draw_line(Vector2(48, -7), Vector2(58, 7), Color("eb8b73"), 2.5)
		draw_line(Vector2(48, 7), Vector2(58, -7), Color("eb8b73"), 2.5)
