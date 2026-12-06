class_name LumberWorker
extends Node2D
## A presentation-only worker. The rescued Villager remains the safe identity.

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const CLEARANCE: float = 6.0
const UNIT_VISUAL_SCRIPT = preload("res://scripts/actors/unit_visual.gd")

var worker_id: int = 0
var speed: float = 84.0
var trip_state: String:
	get:
		return _state
var is_blocked: bool:
	get:
		return _blocked or _departure_remaining > 0.0
var is_away: bool:
	get:
		return _state == "away"
var is_returning: bool:
	get:
		return _state in ["fading_in", "returning"]
var carrying_lumber: bool:
	get:
		return _carrying
var home_position: Vector2:
	get:
		return _home
var away_remaining: float:
	get:
		return maxf(0.0, _away_duration - _phase_elapsed) if is_away else 0.0

var _state: String = "idle"
var _points := PackedVector2Array()
var _next_point: int = 1
var _home := Vector2.ZERO
var _phase_elapsed: float = 0.0
var _away_duration: float = 12.0
var _fade_duration: float = 0.8
var _departure_remaining: float = 0.0
var _blocked: bool = false
var _carrying: bool = false
var _externally_visible: bool = true
var _completion_reported: bool = false
var _facing := Vector2.LEFT
var _walk_clock: float = 0.0
var _unit_visual: UnitVisual


func _ready() -> void:
	z_index = 11
	set_physics_process(false)
	set_meta("role", "lumber_worker_visual")
	_unit_visual = UNIT_VISUAL_SCRIPT.new()
	_unit_visual.configure("villager", global_position)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	queue_redraw()


func start_trip(identity: int, points: PackedVector2Array, away_duration: float,
		fade_duration: float, delay: float = 0.0) -> bool:
	if identity <= 0 or points.size() < 2:
		return false
	for point in points:
		if not point.is_finite():
			return false
	worker_id = identity
	_points = points.duplicate()
	_home = points[0]
	global_position = _home
	if _unit_visual != null:
		_unit_visual.configure("villager", global_position)
	_next_point = 1
	_state = "outbound"
	_phase_elapsed = 0.0
	_away_duration = maxf(0.0, away_duration)
	_fade_duration = maxf(0.01, fade_duration)
	_departure_remaining = maxf(0.0, delay)
	_blocked = false
	_carrying = false
	_completion_reported = false
	modulate.a = 1.0
	_apply_visibility()
	queue_redraw()
	return true


func get_trip_points() -> PackedVector2Array:
	return _points.duplicate()


func set_trip_visible(value: bool) -> void:
	_externally_visible = value
	_apply_visibility()


func get_combat_status() -> String:
	if is_blocked:
		return "出耕路受阻，等候通行" if _blocked else "等候依次出工"
	match _state:
		"outbound":
			return "经出耕小道前往后山"
		"fading_out":
			return "进入后山"
		"away":
			return "后山伐木 · %.1f秒" % away_remaining
		"fading_in":
			return "携木返程"
		"returning":
			return "运木返回宗祠"
	return "已回宗祠"


## The manager advances only in PREPARATION. Large test deltas still consume
## every bend and full work/fade duration, never cutting through a wall or water.
func advance_trip(delta: float, map: Node2D, gates: Node = null,
		obstacles: Node = null) -> bool:
	if delta <= 0.0 or _state == "idle" or _completion_reported:
		return false
	var remaining := delta
	_blocked = false
	var steps := 0
	while remaining > 0.00001 and steps < 512:
		steps += 1
		match _state:
			"outbound", "returning":
				if _departure_remaining > 0.0:
					var delay := minf(remaining, _departure_remaining)
					_departure_remaining -= delay
					remaining -= delay
					if remaining <= 0.00001:
						break
				var rate := maxf(0.0, speed)
				if rate <= 0.0:
					break
				var travelled := _advance_walk(remaining * rate, map, gates, obstacles)
				remaining = maxf(0.0, remaining - travelled / rate)
				if _blocked or _next_point < _points.size():
					break
				_phase_elapsed = 0.0
				if _state == "returning":
					_state = "complete"
				else:
					_state = "fading_out"
			"fading_out":
				var elapsed := minf(remaining, _fade_duration - _phase_elapsed)
				_phase_elapsed += elapsed
				remaining -= elapsed
				modulate.a = 1.0 - clampf(_phase_elapsed / _fade_duration, 0.0, 1.0)
				if _phase_elapsed >= _fade_duration - 0.00001:
					_state = "away"
					_phase_elapsed = 0.0
			"away":
				var elapsed := minf(remaining, maxf(0.0, _away_duration - _phase_elapsed))
				_phase_elapsed += elapsed
				remaining -= elapsed
				if _phase_elapsed >= _away_duration - 0.00001:
					_state = "fading_in"
					_phase_elapsed = 0.0
					_carrying = true
			"fading_in":
				var elapsed := minf(remaining, _fade_duration - _phase_elapsed)
				_phase_elapsed += elapsed
				remaining -= elapsed
				modulate.a = clampf(_phase_elapsed / _fade_duration, 0.0, 1.0)
				if _phase_elapsed >= _fade_duration - 0.00001:
					_state = "returning"
					_points.reverse()
					_next_point = 1
					_phase_elapsed = 0.0
			"complete":
				_completion_reported = true
				_apply_visibility()
				return true
			_:
				break
	_apply_visibility()
	if _unit_visual != null:
		_unit_visual.advance(delta, global_position, _facing)
	queue_redraw()
	if _state == "complete" and not _completion_reported:
		_completion_reported = true
		return true
	return false


func _advance_walk(distance: float, map: Node2D, gates: Node, obstacles: Node) -> float:
	var travelled := 0.0
	while distance > 0.00001 and _next_point < _points.size():
		var target := _points[_next_point]
		var gap := global_position.distance_to(target)
		if gap <= 0.001:
			_next_point += 1
			continue
		var step := minf(distance, gap)
		var desired := global_position.move_toward(target, step)
		if not NAVIGATION.segment_clear(map, global_position, desired, CLEARANCE, gates, obstacles):
			_blocked = true
			break
		_facing = global_position.direction_to(desired)
		global_position = desired
		_walk_clock += step / 16.0
		travelled += step
		distance -= step
		if gap <= step + 0.001:
			_next_point += 1
	return travelled


func _apply_visibility() -> void:
	visible = _externally_visible and _state not in ["away", "complete", "idle"]


func _draw() -> void:
	var has_art := _unit_visual != null and _unit_visual.draw_on(self, false)
	if not has_art:
		draw_circle(Vector2(0, 3), 7.0, Color(0.04, 0.07, 0.04, 0.24))
		var foot := sin(_walk_clock) * 2.0
		draw_line(Vector2(-3, 3), Vector2(-3, 8 + foot), Color("6c6245"), 2.0)
		draw_line(Vector2(3, 3), Vector2(3, 8 - foot), Color("6c6245"), 2.0)
		draw_circle(Vector2.ZERO, 6.0, Color("c3ae72"))
		draw_arc(Vector2(0, -1), 6.5, PI, TAU, 12, Color("e5d5a0"), 2.0)
	if _carrying:
		for offset in [-3,0,3]:
			draw_line(Vector2(-8, offset), Vector2(7, offset + 3), Color("80623c"), 3.0)
		draw_line(Vector2(-1,-5), Vector2(-2,7), Color("d2bf8a"), 1.5)
	else:
		var tool := _facing.orthogonal() * 8.0
		draw_line(tool + Vector2(0,6), tool + Vector2(0,-5), Color("876a43"), 2.0)
		draw_line(tool + Vector2(-2,-4), tool + Vector2(4,-4), Color("b9beb0"), 3.0)
