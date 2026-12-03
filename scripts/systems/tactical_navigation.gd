class_name TacticalNavigation
extends RefCounted
## Small, on-demand paths for commanded allies; never changes enemy route data.
## All positions are global. Terrain/door/obstacle collision uses layer 1 only.

const GRID_STEP: float = 16.0
const MAX_VISITED: int = 24000
const DIRECTIONS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]


## Empty means invalid or unreachable. A valid path includes start and exact goal.
static func find_path(map: Node2D, start: Vector2, goal: Vector2,
		clearance: float = 7.5, gates: Node = null, obstacles: Node = null,
		ignore_gates: bool = false) -> PackedVector2Array:
	if not is_instance_valid(map) or not map.is_inside_tree() \
			or not start.is_finite() or not goal.is_finite():
		return PackedVector2Array()
	if not segment_clear(map, start, start, clearance, gates, obstacles, ignore_gates) \
			or not segment_clear(map, goal, goal, clearance, gates, obstacles, ignore_gates):
		return PackedVector2Array()
	if segment_clear(map, start, goal, clearance, gates, obstacles, ignore_gates):
		return PackedVector2Array([start, goal])
	var bounds: Rect2 = map.get("map_bounds")
	var first := Vector2i((bounds.position / GRID_STEP).ceil())
	var last := Vector2i((bounds.end / GRID_STEP).floor())
	var region := Rect2i(first, last - first + Vector2i.ONE)
	var local_start := map.to_local(start)
	var local_goal := map.to_local(goal)
	var origin := _nearest_cell(map, local_start, region, start, clearance, gates, obstacles, ignore_gates)
	var destination := _nearest_cell(map, local_goal, region, goal, clearance, gates, obstacles, ignore_gates)
	if origin == Vector2i.MAX or destination == Vector2i.MAX:
		return PackedVector2Array()
	var frontier: Array[Dictionary] = []
	_heap_push(frontier, {"cell":origin, "score":Vector2(origin).distance_to(destination)})
	var costs: Dictionary = {origin:0.0}
	var previous: Dictionary = {}
	var visited: Dictionary = {}
	var passable: Dictionary = {origin:true, destination:true}
	while not frontier.is_empty() and visited.size() < MAX_VISITED:
		var cell: Vector2i = _heap_pop(frontier)["cell"]
		if visited.has(cell):
			continue
		if cell == destination:
			var path := PackedVector2Array([goal])
			var cursor := destination
			path.append(map.to_global(Vector2(cursor) * GRID_STEP))
			while previous.has(cursor):
				cursor = previous[cursor]
				path.append(map.to_global(Vector2(cursor) * GRID_STEP))
			path.append(start)
			path.reverse()
			return _simplify(map, path, clearance, gates, obstacles, ignore_gates)
		visited[cell] = true
		var from := map.to_global(Vector2(cell) * GRID_STEP)
		for direction: Vector2i in DIRECTIONS:
			var neighbour := cell + direction
			if not region.has_point(neighbour) or visited.has(neighbour):
				continue
			var to := map.to_global(Vector2(neighbour) * GRID_STEP)
			if not passable.has(neighbour):
				passable[neighbour] = segment_clear(map, to, to, clearance, gates, obstacles, ignore_gates)
			if not bool(passable[neighbour]) \
					or not segment_clear(map, from, to, clearance, gates, obstacles, ignore_gates):
				continue
			var cost: float = float(costs[cell]) + Vector2(direction).length()
			if costs.has(neighbour) and cost >= float(costs[neighbour]):
				continue
			costs[neighbour] = cost
			previous[neighbour] = cell
			_heap_push(frontier, {"cell":neighbour,
				"score":cost + Vector2(neighbour).distance_to(destination)})
	return PackedVector2Array()


## A swept circle prevents cutting corners or crossing water, gates and wood.
## Pure query: unlike enemy gate checks, this never raises an attack alert.
static func segment_clear(map: Node2D, start: Vector2, goal: Vector2,
		clearance: float = 7.5, gates: Node = null, obstacles: Node = null,
		ignore_gates: bool = false) -> bool:
	if not is_instance_valid(map) or not map.is_inside_tree() \
			or not start.is_finite() or not goal.is_finite():
		return false
	var bounds: Rect2 = map.get("map_bounds")
	if not bounds.grow(-maxf(0.0, clearance)).has_point(map.to_local(start)) \
			or not bounds.grow(-maxf(0.0, clearance)).has_point(map.to_local(goal)):
		return false
	if not ignore_gates and is_instance_valid(gates) and gates.has_method("get_gates"):
		for gate in gates.get_gates():
			if gate.segment_hit_fraction(start, goal, clearance) >= 0.0:
				return false
	if is_instance_valid(obstacles) and obstacles.has_method("get_blocking_barricade") \
			and obstacles.get_blocking_barricade(start, goal, clearance) != null:
		return false
	var shape := CircleShape2D.new()
	shape.radius = maxf(0.1, clearance)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, start)
	query.collision_mask = 1
	# Escort planning may cross closed doors; actual movement still requests a safe opening.
	if ignore_gates and is_instance_valid(gates) and gates.has_method("get_gates"):
		var doors: Array[RID] = []
		for gate in gates.get_gates():
			if gate is CollisionObject2D:
				doors.append(gate.get_rid())
		query.exclude = doors
	var space := map.get_world_2d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.motion = goal - start
	var motion := space.cast_motion(query)
	return motion[0] >= 1.0


static func _nearest_cell(map: Node2D, local: Vector2, region: Rect2i,
		world: Vector2, clearance: float, gates: Node, obstacles: Node, ignore_gates: bool) -> Vector2i:
	var centre := Vector2i((local / GRID_STEP).round())
	var selected := Vector2i.MAX
	var best := INF
	for y in range(-2, 3):
		for x in range(-2, 3):
			var cell := centre + Vector2i(x, y)
			if not region.has_point(cell):
				continue
			var point := map.to_global(Vector2(cell) * GRID_STEP)
			var distance := world.distance_squared_to(point)
			if distance < best and segment_clear(map, world, point, clearance, gates, obstacles, ignore_gates):
				selected = cell
				best = distance
	return selected


static func _simplify(map: Node2D, path: PackedVector2Array, clearance: float,
		gates: Node, obstacles: Node, ignore_gates: bool) -> PackedVector2Array:
	var result := PackedVector2Array([path[0]])
	var index := 0
	while index < path.size() - 1:
		var next := index + 1
		for candidate in range(path.size() - 1, index, -1):
			if segment_clear(map, path[index], path[candidate], clearance, gates, obstacles, ignore_gates):
				next = candidate
				break
		if result[-1].distance_squared_to(path[next]) > 0.0001:
			result.append(path[next])
		index = next
	return result


static func _heap_push(heap: Array[Dictionary], entry: Dictionary) -> void:
	heap.append(entry)
	var index := heap.size() - 1
	while index > 0:
		var parent := floori((index - 1) / 2.0)
		if float(heap[parent]["score"]) <= float(entry["score"]):
			break
		heap[index] = heap[parent]
		index = parent
	heap[index] = entry


static func _heap_pop(heap: Array[Dictionary]) -> Dictionary:
	var first := heap[0]
	var last: Dictionary = heap.pop_back()
	if heap.is_empty():
		return first
	var index := 0
	while index * 2 + 1 < heap.size():
		var child := index * 2 + 1
		if child + 1 < heap.size() \
				and float(heap[child + 1]["score"]) < float(heap[child]["score"]):
			child += 1
		if float(last["score"]) <= float(heap[child]["score"]):
			break
		heap[index] = heap[child]
		index = child
	heap[index] = last
	return first
