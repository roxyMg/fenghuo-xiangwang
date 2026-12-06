class_name MapCameraBounds
extends RefCounted
## Pure constraints for an unrotated, centred Camera2D with uniform positive zoom.
## Positions and map bounds are global; map_rect is the exposed screen area.

const MINIMUM_POSITIVE_ZOOM: float = 0.0001


## The exposed area must fit inside the world, including at its widest aspect.
## A smaller zoom would require showing space outside at least one map edge.
static func minimum_zoom(world_bounds: Rect2, map_rect: Rect2) -> float:
	var bounds := world_bounds.abs()
	var exposed := map_rect.abs()
	if not _valid_rect(bounds) or not _valid_rect(exposed):
		return 1.0
	return maxf(MINIMUM_POSITIVE_ZOOM,
		maxf(exposed.size.x / bounds.size.x, exposed.size.y / bounds.size.y))


## Resolve both outputs together whenever zoom, viewport, or HUD geometry changes.
## Camera.position equals the returned global position only under an untransformed parent.
static func constrain(desired: Vector2, zoom: float, viewport_size: Vector2,
		map_rect: Rect2, world_bounds: Rect2) -> Dictionary:
	var resolved_zoom := _resolve_zoom(zoom, world_bounds, map_rect)
	return {"zoom":resolved_zoom, "position":constrain_position(desired, resolved_zoom,
		viewport_size, map_rect, world_bounds)}


## Position-only callers must also apply at least minimum_zoom to the actual camera.
## Hidden space behind the HUD is allowed outside; only map_rect is constrained.
static func constrain_position(desired: Vector2, zoom: float, viewport_size: Vector2,
		map_rect: Rect2, world_bounds: Rect2) -> Vector2:
	var bounds := world_bounds.abs()
	var exposed := map_rect.abs()
	var fallback := desired if desired.is_finite() else Vector2.ZERO
	if not _valid_rect(bounds) or not _valid_rect(exposed) \
			or not viewport_size.is_finite() or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return fallback
	var resolved_zoom := _resolve_zoom(zoom, bounds, exposed)
	var half_viewport := viewport_size * 0.5
	# With a centred Camera2D, screen S maps to camera + (S - viewport/2) / zoom.
	var lower := bounds.position - (exposed.position - half_viewport) / resolved_zoom
	var upper := bounds.end - (exposed.end - half_viewport) / resolved_zoom
	var position := desired if desired.is_finite() else bounds.get_center() \
		- (exposed.get_center() - half_viewport) / resolved_zoom
	# Roundoff at a perfect fit may invert an interval by a few float units.
	return Vector2(_clamp_axis(position.x, lower.x, upper.x),
		_clamp_axis(position.y, lower.y, upper.y))


static func _resolve_zoom(zoom: float, world_bounds: Rect2, map_rect: Rect2) -> float:
	var safe_zoom := zoom if is_finite(zoom) and zoom > 0.0 else MINIMUM_POSITIVE_ZOOM
	return maxf(safe_zoom, minimum_zoom(world_bounds, map_rect))


static func _valid_rect(rect: Rect2) -> bool:
	return rect.position.is_finite() and rect.size.is_finite() \
		and rect.size.x > 0.0 and rect.size.y > 0.0


static func _clamp_axis(value: float, lower: float, upper: float) -> float:
	return clampf(value, lower, upper) if lower <= upper else (lower + upper) * 0.5
