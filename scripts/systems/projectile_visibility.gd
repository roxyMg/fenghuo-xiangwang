class_name ProjectileVisibility
extends RefCounted
## Water can be shot across to a boat; walls and other real solids still stop arrows.


static func obstruction(map: Node2D, space: PhysicsDirectSpaceState2D,
		start: Vector2, end: Vector2, allow_water: bool = false) -> Dictionary:
	var excluded: Array[RID] = []
	var ground_hit: Dictionary = {}
	if allow_water and is_instance_valid(map) and map.has_method("terrain_at"):
		# Tile physics may share a body RID across a quadrant. Check hard ground
		# separately before excluding a water body, so ridge tiles never disappear.
		var steps := maxi(1, ceili(start.distance_to(end) / 4.0))
		for index in range(steps + 1):
			var point := start.lerp(end, float(index) / steps)
			var cell: Vector2i = map.call("world_to_cell", point)
			if str(map.call("terrain_at", cell)) in ["ridge", "outside"]:
				ground_hit = {"position": point}
				break
	for _attempt in range(128):
		var query := PhysicsRayQueryParameters2D.create(start, end, 1, excluded)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return ground_hit
		if not allow_water or not _is_water(map, hit):
			if not ground_hit.is_empty() and start.distance_squared_to(ground_hit.position) \
					< start.distance_squared_to(hit.position):
				return ground_hit
			return hit
		excluded.append(hit["rid"])
	# An unusually long chain remains blocked rather than ignoring unexamined solids.
	return {"position": start}


static func _is_water(map: Node2D, hit: Dictionary) -> bool:
	if not is_instance_valid(map) or not map.has_method("terrain_at") \
			or not hit.get("collider") is TileMapLayer:
		return false
	var point: Vector2 = hit["position"]
	var normal: Vector2 = hit["normal"]
	var cell: Vector2i = map.call("world_to_cell", point - normal * 0.5)
	return str(map.call("terrain_at", cell)) == "water"
