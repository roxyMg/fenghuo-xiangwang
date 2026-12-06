class_name AssaultRoutePlanner
extends RefCounted
## Runtime routes reuse the authored roads; only the marked ladder span crosses a wall.

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const CLEARANCE: float = 9.0
const BOAT_APPROACH := [Vector2(3008,1968), Vector2(2304,1968),
	Vector2(1904,1968), Vector2(1680,1936), Vector2(1552,1904)]
const BOAT_SHORE := Vector2(1040,1808)
const LADDER_OUTSIDE := Vector2(880,368)
const LADDER_INSIDE := Vector2(880,512)
const BRANCH_LABELS := {"boat":["南村码头", "河口渠口"], "ladder":["瓮城北墙", "瓮城东墙"]}


## A failed plan is empty and cannot reserve a queue slot or create an actor.
## Geometry queries happen only when a wave first requests a plan, never each frame.
static func create_plan(map: YongchangGraybox, kind: String,
		routes: Array[Path2D], branch: int = 0) -> Dictionary:
	if not is_instance_valid(map) or map.layout_kind != "compact" \
			or map.get_node_or_null("Ground") == null or branch < 0 or branch > 1:
		return {}
	if kind == "boat":
		return _boat_plan(map, routes, branch)
	if kind == "ladder":
		return _ladder_plan(map, routes, branch)
	return {}


## Sample the real Ground, including water width, rather than crossing dry land.
static func water_path_valid(map: YongchangGraybox, points: PackedVector2Array) -> bool:
	if not is_instance_valid(map) or points.size() < 2:
		return false
	for index in range(1, points.size()):
		var steps := maxi(1, ceili(points[index - 1].distance_to(points[index]) / 12.0))
		for step in range(steps + 1):
			var point := points[index - 1].lerp(points[index], float(step) / steps)
			if map.terrain_at(map.world_to_cell(point)) != "water":
				return false
	return true


static func ground_path_valid(map: YongchangGraybox, points: PackedVector2Array) -> bool:
	if points.size() < 2:
		return false
	for index in range(1, points.size()):
		if not NAVIGATION.segment_clear(map, points[index - 1], points[index], CLEARANCE):
			return false
	return true


static func _boat_plan(map: YongchangGraybox, routes: Array[Path2D], branch: int) -> Dictionary:
	var source := _route_points(routes, "SouthAssault")
	var approach := PackedVector2Array(BOAT_APPROACH)
	var shore_local := BOAT_SHORE
	if branch == 0:
		approach.append_array(PackedVector2Array([Vector2(1072,1904), Vector2(1072,1808)]))
	else:
		approach.append_array(PackedVector2Array([Vector2(1504,1904), Vector2(1504,1776)]))
		shore_local = Vector2(1456,1776)
	var transport := _world_points(map, approach)
	if source.is_empty() or not water_path_valid(map, transport):
		return {}
	var shore := map.to_global(shore_local)
	var join := map.to_global(Vector2(384,1472))
	var ground := NAVIGATION.find_path(map, shore, join, CLEARANCE)
	if ground.is_empty():
		return {}
	ground = _join(ground, _suffix(source, join))
	if ground.size() < 2:
		return {}
	return {"kind":"boat", "route_id":"BoatLanding%d" % branch,
		"branch":branch, "label":BRANCH_LABELS.boat[branch], "transport":transport,
		"ground":ground, "emergency":PackedVector2Array(),
		"entry":PackedVector2Array([transport[-1], shore]), "entry_duration":0.65}


static func _ladder_plan(map: YongchangGraybox, routes: Array[Path2D], branch: int) -> Dictionary:
	var source := _route_points(routes, "EastAssault")
	var join := map.to_global(Vector2(1248,960))
	var prefix := _prefix(source, join)
	if prefix.is_empty():
		return {}
	# Both user-marked branches stop on the OUTER dry bank. Only the deployed
	# siege ladder spans the moat and wall; carrying soldiers never walk on water.
	var outside_local := LADDER_OUTSIDE
	var inside_local := LADDER_INSIDE
	var bank_local := PackedVector2Array([Vector2(1248,960), Vector2(1248,336),
		Vector2(880,336), LADDER_OUTSIDE])
	var retreat_local := PackedVector2Array([LADDER_OUTSIDE, Vector2(880,336),
		Vector2(1248,336), Vector2(1248,960)])
	if branch == 1:
		outside_local = Vector2(1144,640)
		inside_local = Vector2(1000,640)
		bank_local = PackedVector2Array([Vector2(1248,960), Vector2(1248,640), outside_local])
		retreat_local = PackedVector2Array([outside_local, Vector2(1248,640), Vector2(1248,960)])
	var bank := _world_points(map, bank_local)
	var transport := _join(prefix, bank)
	if not ground_path_valid(map, transport):
		return {}
	var outside := map.to_global(outside_local)
	var inside := map.to_global(inside_local)
	if not NAVIGATION.segment_clear(map, inside, inside, CLEARANCE) \
			or not NAVIGATION.segment_clear(map, outside, outside, CLEARANCE):
		return {}
	var inner_join := map.to_global(Vector2(896,640))
	var ground := NAVIGATION.find_path(map, inside, inner_join, CLEARANCE)
	if ground.is_empty():
		return {}
	ground = _join(ground, _suffix(source, inner_join))
	retreat_local.append_array(PackedVector2Array([Vector2(896,960),
		Vector2(896,800), Vector2(896,640)]))
	var emergency := _world_points(map, retreat_local)
	emergency = _join(emergency, _suffix(source, inner_join))
	return {"kind":"ladder", "route_id":"LadderBarbican%d" % branch,
		"branch":branch, "label":BRANCH_LABELS.ladder[branch], "transport":transport,
		"ground":ground, "emergency":emergency,
		"entry":PackedVector2Array([outside, inside]), "entry_duration":1.2}


static func _route_points(routes: Array[Path2D], name: String) -> PackedVector2Array:
	for route in routes:
		if str(route.name) != name or route.curve == null:
			continue
		var points := PackedVector2Array()
		for index in route.curve.point_count:
			points.append(route.to_global(route.curve.get_point_position(index)))
		return points
	return PackedVector2Array()


static func _world_points(map: Node2D, local: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in local:
		result.append(map.to_global(point))
	return result


static func _prefix(points: PackedVector2Array, end: Vector2) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(point)
		if point.distance_to(end) < 0.5:
			return result
	return PackedVector2Array()


static func _suffix(points: PackedVector2Array, start: Vector2) -> PackedVector2Array:
	for index in points.size():
		if points[index].distance_to(start) < 0.5:
			return points.slice(index)
	return PackedVector2Array()


static func _join(first: PackedVector2Array, second: PackedVector2Array) -> PackedVector2Array:
	var result := first.duplicate()
	for point in second:
		if result.is_empty() or result[-1].distance_to(point) > 0.001:
			result.append(point)
	return result
