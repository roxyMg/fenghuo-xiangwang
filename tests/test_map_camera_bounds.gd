extends SceneTree
## Constraints are checked through projected viewport corners, not another clamp implementation.

const BOUNDS = preload("res://scripts/systems/map_camera_bounds.gd")
const WORLD := Rect2(-768, -640, 3840, 2688)
const VIEWPORT := Vector2(1280, 720)
const EXPOSED := Rect2(0, 0, 1280, 500)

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
	_check(is_equal_approx(BOUNDS.minimum_zoom(WORLD, EXPOSED), 1.0 / 3.0),
		"minimum zoom fills the exposed width instead of fitting the entire map with blank margins")
	var fit := BOUNDS.constrain(Vector2(-40000, 30000), 0.01, VIEWPORT, EXPOSED, WORLD)
	_check(_contains_view(fit, VIEWPORT, EXPOSED, WORLD)
		and float(fit.zoom) >= 1.0 / 3.0 - 0.00001,
		"zooming far out resolves both zoom and position so every exposed corner stays on the map")
	var unchanged := BOUNDS.constrain(Vector2(900, 800), 1.0, VIEWPORT, EXPOSED, WORLD)
	_check(unchanged.position.is_equal_approx(Vector2(900, 800)) and unchanged.zoom == 1.0,
		"an ordinary interior camera keeps its requested centre and zoom")
	var north_west := BOUNDS.constrain(Vector2(-100000, -100000), 1.0,
		VIEWPORT, EXPOSED, WORLD)
	_check(north_west.position.is_equal_approx(Vector2(-128, -280))
		and _contains_view(north_west, VIEWPORT, EXPOSED, WORLD),
		"panning past the northwest edge stops with its visible corner exactly on the negative map origin")
	var south_east := BOUNDS.constrain(Vector2(100000, 100000), 1.0,
		VIEWPORT, EXPOSED, WORLD)
	_check(south_east.position.is_equal_approx(Vector2(2432, 1908))
		and _contains_view(south_east, VIEWPORT, EXPOSED, WORLD),
		"panning past the southeast edge accounts for the bottom HUD instead of stopping too early")
	var all_edges := true
	for corner in [Vector2(-1e6, -1e6), Vector2(1e6, -1e6),
			Vector2(-1e6, 1e6), Vector2(1e6, 1e6)]:
		for zoom in [0.1, 0.8, 1.8, 4.0]:
			all_edges = all_edges and _contains_view(BOUNDS.constrain(corner, zoom,
				VIEWPORT, EXPOSED, WORLD), VIEWPORT, EXPOSED, WORLD)
	_check(all_edges, "all four pan extremes remain inside at minimum, ordinary and close-up zooms")
	var offset_rect := Rect2(292, 92, 964, 370)
	var offset_result := BOUNDS.constrain(Vector2(-10000, 10000), 0.2,
		VIEWPORT, offset_rect, WORLD)
	_check(_contains_view(offset_result, VIEWPORT, offset_rect, WORLD),
		"an off-centre exposed region is constrained without assuming its origin is screen zero")
	var full_window := Rect2(Vector2.ZERO, VIEWPORT)
	_check(not _contains_view(south_east, VIEWPORT, full_window, WORLD),
		"map space hidden behind the bottom HUD may lie outside while the exposed map stays valid")
	var hidden_ui := BOUNDS.constrain(south_east.position, south_east.zoom,
		VIEWPORT, full_window, WORLD)
	_check(_contains_view(hidden_ui, VIEWPORT, full_window, WORLD)
		and hidden_ui.position.y < south_east.position.y,
		"hiding the HUD brings the newly exposed lower region back inside the map")
	var wide_view := Vector2(2400, 900)
	var wide_rect := Rect2(0, 0, 2400, 680)
	var wide := BOUNDS.constrain(Vector2(50000, 50000), 0.1, wide_view, wide_rect, WORLD)
	_check(_contains_view(wide, wide_view, wide_rect, WORLD)
		and float(wide.zoom) >= 0.625 - 0.00001,
		"a wide resized window raises the zoom floor enough to cover both horizontal edges")
	var tall_view := Vector2(600, 1200)
	var tall_rect := Rect2(0, 0, 600, 980)
	var tall := BOUNDS.constrain(Vector2(-50000, 50000), 0.1, tall_view, tall_rect, WORLD)
	_check(_contains_view(tall, tall_view, tall_rect, WORLD)
		and is_equal_approx(float(tall.zoom), 980.0 / 2688.0),
		"a tall viewport uses height as its limiting axis")
	var tiny_world := Rect2(50, -120, 64, 32)
	var tiny := BOUNDS.constrain(Vector2.ZERO, 0.1, VIEWPORT, EXPOSED, tiny_world)
	_check(is_equal_approx(float(tiny.zoom), 20.0)
		and _contains_view(tiny, VIEWPORT, EXPOSED, tiny_world),
		"a map smaller than the screen zooms in rather than exposing the surrounding void")
	var negative_zoom := BOUNDS.constrain(Vector2.ZERO, -5.0, VIEWPORT, EXPOSED, WORLD)
	_check(float(negative_zoom.zoom) > 0.0
		and _contains_view(negative_zoom, VIEWPORT, EXPOSED, WORLD),
		"non-positive zoom is replaced by a usable positive map-covering zoom")
	var invalid := BOUNDS.constrain(Vector2(NAN, INF), NAN, VIEWPORT, EXPOSED, WORLD)
	_check(invalid.position.is_finite() and is_finite(float(invalid.zoom))
		and _contains_view(invalid, VIEWPORT, EXPOSED, WORLD),
		"a non-finite camera request recovers to a finite visible map region")
	var reversed := Rect2(WORLD.end, -WORLD.size)
	var reversed_result := BOUNDS.constrain(Vector2(50000, 50000), 0.1,
		VIEWPORT, EXPOSED, reversed)
	_check(_contains_view(reversed_result, VIEWPORT, EXPOSED, WORLD)
		and is_equal_approx(BOUNDS.minimum_zoom(reversed, EXPOSED),
			BOUNDS.minimum_zoom(WORLD, EXPOSED)),
		"negative rectangle size is normalized consistently before constraining")
	var shift := Vector2(15000, -7000)
	var translated := BOUNDS.constrain(Vector2(100000, 100000) + shift, 1.0,
		VIEWPORT, EXPOSED, Rect2(WORLD.position + shift, WORLD.size))
	_check(translated.position.is_equal_approx(south_east.position + shift),
		"a translated level keeps the same constraint relative to its global map bounds")
	var close_up := BOUNDS.constrain(Vector2(384, 640), 4.0, VIEWPORT, EXPOSED, WORLD)
	_check(close_up.zoom == 4.0 and close_up.position.is_equal_approx(Vector2(384, 640)),
		"close inspection does not get forced back to a fixed maximum or map-centre view")
	var missing_map := BOUNDS.constrain(Vector2(INF, NAN), INF, VIEWPORT, EXPOSED, Rect2())
	_check(missing_map.position.is_finite() and is_finite(float(missing_map.zoom)),
		"absent map geometry never generates a non-finite camera transform")
	print("Map camera bounds checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _contains_view(result: Dictionary, viewport_size: Vector2,
		exposed: Rect2, world: Rect2) -> bool:
	var zoom: float = result.zoom
	var camera: Vector2 = result.position
	var canvas := Transform2D(0.0, Vector2.ONE * zoom, 0.0,
		viewport_size * 0.5 - camera * zoom)
	var inverse := canvas.affine_inverse()
	for corner in [exposed.position, Vector2(exposed.end.x, exposed.position.y),
			exposed.end, Vector2(exposed.position.x, exposed.end.y)]:
		if not world.grow(0.02).has_point(inverse * corner):
			return false
	return true
