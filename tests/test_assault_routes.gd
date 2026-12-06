extends SceneTree
## Real Ground and original roads must support transport without a map rebuild.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _run() -> void:
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	root.add_child(level)
	await physics_frame
	await physics_frame
	var routes: Array[Path2D] = []
	for route in level.get_node("Routes").get_children():
		if route is Path2D and route.get_meta("kind", "") == "enemy" \
				and bool(route.get_meta("spawn_enabled", true)):
			routes.append(route)
	var boat := AssaultRoutePlanner.create_plan(level, "boat", routes)
	var ladder := AssaultRoutePlanner.create_plan(level, "ladder", routes)
	_check(not boat.is_empty(), "the actual estuary has a continuous usable boat approach and land exit")
	_check(not ladder.is_empty(), "the user-marked northern approach admits the carried ladder on dry ground")
	if boat.is_empty() or ladder.is_empty():
		level.free()
		quit(1)
		return
	_check(AssaultRoutePlanner.water_path_valid(level, boat.transport),
		"every sampled boat transport point remains over actual Ground water")
	_check(boat.transport[0].x > 2800 and boat.transport[-1].is_equal_approx(level.to_global(Vector2(1072,1808)))
		and level.terrain_at(level.world_to_cell(boat.ground[0])) != "water",
		"the boat follows the connected fishing reach to the marked South village dock")
	_check(AssaultRoutePlanner.ground_path_valid(level, ladder.transport),
		"the entire carried-ladder approach sweeps clear of water, buildings and walls")
	_check(ladder.transport[-1].is_equal_approx(level.to_global(AssaultRoutePlanner.LADDER_OUTSIDE))
		and ladder.ground[0].y > 488 and ladder.transport[-1].y < 384,
		"the north ladder stops outside the moat before a dedicated wall-crossing span")
	_check(not TacticalNavigation.segment_clear(level, ladder.entry[0], ladder.entry[1], 9),
		"the marked ladder span actually crosses a solid wall instead of using a fake open gate")
	_check(TacticalNavigation.segment_clear(level, ladder.entry[0], ladder.entry[0], 9)
		and TacticalNavigation.segment_clear(level, ladder.entry[1], ladder.entry[1], 9),
		"both ends of the visible climb are legal standing positions")
	var gate := level.to_global(Vector2(896,800))
	_check(ladder.emergency.has(gate) and not ladder.emergency.has(ladder.entry[1]),
		"a destroyed ladder's fallback uses the real outer gate and never inherits a free wall crossing")
	var core := level.get_refuge_core()
	var flag := core.to_global((Vector2(core.grid_cell) + Vector2.ONE * 0.5) * 32.0)
	_check(boat.ground[-1].distance_to(flag) < 1 and ladder.ground[-1].distance_to(flag) < 1,
		"both deployed groups finish on the existing refuge-core approach")
	var disabled := true
	for route in level.get_node("Routes").get_children():
		if str(route.name).begins_with("WallApproach"):
			disabled = disabled and not bool(route.get_meta("spawn_enabled", true))
	_check(disabled and level.get_node_or_null("Routes/NorthAssault") == null,
		"new assault plans do not reactivate side-fire test lines or the removed northern pressure route")
	_check(AssaultRoutePlanner.create_plan(level, "unknown", routes).is_empty(),
		"an unrecognised transport kind produces no partial route")
	for kind in ["boat", "ladder"]:
		var alternate := AssaultRoutePlanner.create_plan(level, kind, routes, 1)
		_check(not alternate.is_empty(), "%s has its second user-marked branch" % kind)
		if alternate.is_empty():
			continue
		var valid := AssaultRoutePlanner.water_path_valid(level, alternate.transport) if kind == "boat" \
			else AssaultRoutePlanner.ground_path_valid(level, alternate.transport)
		_check(valid, "%s alternate transport respects actual water or dry terrain" % kind)
		_check(AssaultRoutePlanner.ground_path_valid(level, alternate.ground),
			"%s alternate deployment rejoins a fully legal land route" % kind)
		if kind == "boat":
			_check(alternate.transport[-1].is_equal_approx(level.to_global(Vector2(1504,1776))),
				"the second boat branch ends at the marked estuary canal mouth")
		else:
			_check(alternate.entry[0].is_equal_approx(level.to_global(Vector2(1144,640)))
				and alternate.entry[1].is_equal_approx(level.to_global(Vector2(1000,640)))
				and AssaultRoutePlanner.ground_path_valid(level, alternate.emergency),
				"the second ladder crosses the east wall and retains a legal gate fallback")
	level.free()
	await process_frame
	print("Assault route checks: %d, failures: %d" % [checks,failures])
	quit(1 if failures else 0)
