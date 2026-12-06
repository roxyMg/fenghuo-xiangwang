class_name SwordRaider
extends RouteEnemy
## A short-range sword fighter uses a bounded detour, then returns to its route.

signal withdrew(enemy: RouteEnemy)

const UNIT_VISUAL_SCRIPT = preload("res://scripts/actors/unit_visual.gd")
const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const SLASH_DURATION: float = 0.14
const INTERCEPT_CONTACT_DISTANCE: float = 24.0

@export var body_color: Color = Color("d55349")
@export_range(1, 10000, 1) var melee_damage: int = 6
@export var melee_range: float = 26.0
@export var alert_radius: float = 80.0
@export var chase_leash: float = 96.0
@export var melee_windup: float = 0.35
@export var melee_interval: float = 1.0
@export var target_scan_interval: float = 0.2
@export var endpoint_hold_duration: float = 3.0
@export var collision_clearance: float = 9.0

var enemy_kind: String:
	get:
		return _get_enemy_kind()
var display_name: String:
	get:
		return _get_display_name()
var melee_target: Node2D:
	get:
		return _melee_target if is_instance_valid(_melee_target) else null
var route_anchor: Vector2:
	get:
		return _route_anchor
var is_winding_up: bool:
	get:
		return _windup_remaining > 0.0 and not is_dead
var windup_remaining: float:
	get:
		return _windup_remaining
var is_withdrawing: bool:
	get:
		return _withdrawing
var combat_state: String:
	get:
		if is_dead:
			return "dead"
		if _withdraw_emitted:
			return "withdrawn"
		if is_winding_up:
			return "windup"
		if _returning:
			return "return"
		if _recovery_remaining > 0.0:
			return "recover"
		if is_instance_valid(_melee_target):
			return "chase"
		if _withdrawing:
			return "withdraw"
		return "hold" if _has_reached_endpoint and not _can_attack_core else "advance"

var _navigation_map: Node2D
var _target_provider: Node
var _melee_target: Node2D
var _route_anchor := Vector2.ZERO
var _chase_trail := PackedVector2Array()
var _returning: bool = false
var _return_index: int = -1
var _windup_target: Node2D
var _windup_is_structure: bool = false
var _windup_remaining: float = 0.0
var _recovery_remaining: float = 0.0
var _scan_remaining: float = 0.0
var _slash_remaining: float = 0.0
var _endpoint_hold_elapsed: float = 0.0
var _withdrawing: bool = false
var _retreat_index: int = -1
var _withdraw_emitted: bool = false
var _facing := Vector2.LEFT
var _walk_clock: float = 0.0
var _interceptor: Node2D
var _unit_visual: UnitVisual


func _ready() -> void:
	super._ready()
	_unit_visual = UNIT_VISUAL_SCRIPT.new()
	var kind := "enemy_spearman" if enemy_kind == "spearman" else enemy_kind
	_unit_visual.configure(kind, global_position, true)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(delta: float) -> void:
	if not _simulation_enabled or is_dead:
		return
	_unit_visual.advance(delta, global_position, _facing, _get_visual_attack_stage())
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or is_dead or _withdraw_emitted or delta <= 0.0 \
			or _points.size() < 2 or not is_instance_valid(_core) or _core.is_destroyed:
		return
	_hit_flash = maxf(0.0, _hit_flash - delta)
	_slash_remaining = maxf(0.0, _slash_remaining - delta)
	_recovery_remaining = maxf(0.0, _recovery_remaining - delta)
	_scan_remaining = maxf(0.0, _scan_remaining - delta)
	_refresh_interceptor()
	queue_redraw()
	if is_winding_up:
		_advance_strike(delta)
		return
	# Physical blockers take precedence; a swing can never hit a soldier and gate.
	var structure := _current_structure()
	if structure != null:
		_melee_target = null
		if _can_strike(structure, true) and _recovery_remaining <= 0.0:
			_begin_strike(structure, true)
		return
	if get_interceptor() != null:
		_advance_interception(delta)
		return
	if _returning:
		_advance_return(maxf(0.0, speed) * delta)
		return
	# The trail also records an engagement whose target was freed between ticks.
	if not _chase_trail.is_empty() and not _can_pursue(melee_target):
		_end_engagement()
		if _returning:
			_advance_return(maxf(0.0, speed) * delta)
			return
	if _scan_remaining <= 0.0:
		_scan_remaining = maxf(0.05, target_scan_interval)
		_select_target()
	if is_instance_valid(_melee_target):
		_endpoint_hold_elapsed = 0.0
		_face(_melee_target.global_position - global_position)
		if _can_strike(_melee_target, false):
			if _recovery_remaining <= 0.0:
				_begin_strike(_melee_target, false)
		else:
			_advance_chase(maxf(0.0, speed) * delta)
		return
	if _withdrawing:
		_advance_withdrawal(maxf(0.0, speed) * delta)
	elif _has_reached_endpoint and not _can_attack_core:
		_endpoint_hold_elapsed += delta
		if _endpoint_hold_elapsed >= maxf(0.0, endpoint_hold_duration):
			_withdrawing = true
			_retreat_index = _points.size() - 2
	else:
		var before := global_position
		_advance_along_route(maxf(0.0, speed) * delta)
		_face(global_position - before)
		_route_anchor = global_position


## A successful configure starts a fresh actor; a rejected route changes nothing.
func configure(route: Path2D, core: RefugeCore) -> bool:
	if not super.configure(route, core):
		return false
	_clear_interceptor(false)
	_melee_target = null
	_route_anchor = global_position
	_chase_trail.clear()
	_returning = false
	_return_index = -1
	_windup_target = null
	_windup_is_structure = false
	_windup_remaining = 0.0
	_recovery_remaining = 0.0
	_scan_remaining = 0.0
	_slash_remaining = 0.0
	_endpoint_hold_elapsed = 0.0
	_withdrawing = false
	_retreat_index = -1
	_withdraw_emitted = false
	_walk_clock = 0.0
	_facing = (_points[1] - _points[0]).normalized()
	return true


## H replaces the map, but never resets a live target, windup, trail or retreat.
func bind_combat_context(map: Node2D, provider: Node) -> void:
	_navigation_map = map
	_target_provider = provider


## A shield owns its two slots; actors only retain a structural, run-local claim.
## Failed claims preserve both actors. H suspends validation until physics resumes.
func bind_interceptor(soldier: Node2D) -> bool:
	if not _simulation_enabled or is_dead or _withdraw_emitted \
			or not _target_available(soldier) or _current_structure() != null \
			or not soldier.has_method("try_acquire_interception"):
		return false
	if get_interceptor() != null:
		return get_interceptor() == soldier
	if not soldier.try_acquire_interception(self):
		return false
	_interceptor = soldier
	if _returning:
		_chase_trail.resize(maxi(0, _return_index + 1))
	if _chase_trail.is_empty():
		_chase_trail.append(_route_anchor)
	if not _chase_trail[-1].is_equal_approx(global_position):
		_chase_trail.append(global_position)
	_returning = false
	if not _is_committed_charge():
		_melee_target = soldier
		_windup_target = null
		_windup_remaining = 0.0
	queue_redraw()
	return true


## Pure identity query so hidden/reference-map UI never mutates an engagement.
func get_interceptor() -> Node2D:
	return _interceptor if is_instance_valid(_interceptor) \
		and not _interceptor.is_queued_for_deletion() else null


## Only the holder can release its claim; soldiers call this when leaving guard.
func release_interceptor(soldier: Node) -> void:
	if soldier == _interceptor:
		_clear_interceptor(true)


func take_damage(amount: int) -> bool:
	var accepted := super.take_damage(amount)
	if is_dead:
		_clear_interceptor(false)
	return accepted


func _exit_tree() -> void:
	_clear_interceptor(false)


func _is_committed_charge() -> bool:
	return false


func _refresh_interceptor() -> void:
	if _interceptor == null:
		return
	var soldier := get_interceptor()
	if soldier == null or not _target_available(soldier) \
			or not soldier.can_intercept_enemy(self) \
			or not _segment_clear(global_position, soldier.global_position, 0.5):
		_clear_interceptor(true)


func _clear_interceptor(return_to_route: bool) -> void:
	var previous := get_interceptor()
	_interceptor = null
	if previous != null and previous.has_method("unregister_intercepted_enemy"):
		previous.unregister_intercepted_enemy(self)
	if return_to_route and not _is_committed_charge():
		_end_engagement()


func _advance_interception(delta: float) -> void:
	var soldier := get_interceptor()
	if soldier == null:
		return
	_returning = false
	_melee_target = soldier
	_face(soldier.global_position - global_position)
	if _can_strike(soldier, false):
		if _recovery_remaining <= 0.0:
			_begin_strike(soldier, false)
		return
	# A claim at 34 units closes to weapon reach without pushing through the shield.
	var gap := global_position.distance_to(soldier.global_position)
	var distance := minf(maxf(0.0, speed) * delta,
		maxf(0.0, gap - maxf(INTERCEPT_CONTACT_DISTANCE, melee_range * 0.8)))
	var desired := global_position.move_toward(soldier.global_position, distance)
	if _move_local(desired) and not _chase_trail[-1].is_equal_approx(global_position):
		_chase_trail.append(global_position)


## A swept contact query catches shields between frames, without global body walls.
## The caller must move to the returned fraction and acquire the slot before impact.
func _interception_contact(start: Vector2, end: Vector2) -> Dictionary:
	if not is_instance_valid(_target_provider) \
			or not _target_provider.has_method("get_melee_targets"):
		return {}
	var selected: Node2D
	var earliest := INF
	var motion := end - start
	var length_squared := motion.length_squared()
	if length_squared <= 0.0001:
		return {}
	for raw in _target_provider.get_melee_targets():
		var soldier := raw as Node2D
		if not _target_available(soldier) or not soldier.has_method("can_intercept") \
				or not soldier.can_intercept() \
				or (get_interceptor() != null and get_interceptor() != soldier):
			continue
		if get_interceptor() != soldier \
				and int(soldier.get("current_intercept_count")) >= int(soldier.get("intercept_capacity")):
			continue
		var offset := start - soldier.global_position
		var projection := offset.dot(motion)
		var radius_squared := INTERCEPT_CONTACT_DISTANCE * INTERCEPT_CONTACT_DISTANCE
		var fraction := 0.0
		if offset.length_squared() <= radius_squared:
			if projection >= 0.0:
				continue
		else:
			var discriminant := projection * projection \
				- length_squared * (offset.length_squared() - radius_squared)
			if discriminant < 0.0:
				continue
			fraction = (-projection - sqrt(discriminant)) / length_squared
		if fraction < 0.0 or fraction > 1.0 or fraction >= earliest \
				or not _segment_clear(start, soldier.global_position, 0.5):
			continue
		selected = soldier
		earliest = fraction
	return {"soldier": selected, "fraction": earliest} if selected != null else {}


## Soldiers can apply directional protection; other old targets retain their API.
func _deal_melee_damage(target: Node2D, amount: int) -> bool:
	if not is_instance_valid(target):
		return false
	if target.has_method("take_melee_damage"):
		return bool(target.take_melee_damage(amount, self))
	return bool(target.take_damage(amount))


## Short labels shared by the world hover and distant map symbols.
func _get_enemy_kind() -> String:
	return "sword_raider"


func _get_display_name() -> String:
	return "普通持刀者"


func get_attack_description() -> String:
	return "持刀者；黄弧蓄力，白弧挥刀。拉开或隔断可避开攻击。"


func get_combat_status() -> String:
	if is_winding_up:
		return "举刀蓄力"
	if get_interceptor() != null:
		return "与长牌手交战"
	var structure := _current_structure()
	if structure == _blocking_gate and structure != null:
		return "攻击城门"
	if structure == _blocking_barricade and structure != null:
		return "拆除拒马"
	if structure == _core and structure != null:
		return "攻击宗祠"
	match combat_state:
		"dead":
			return "已阵亡"
		"withdrawn":
			return "已撤离"
		"return":
			return "返回原路"
		"recover":
			return "挥刀收势"
		"chase":
			return "近身追击"
		"withdraw":
			return "原路撤退"
		"hold":
			return "终点警戒"
	return "沿路进攻"


func _select_target() -> void:
	if not is_instance_valid(_navigation_map) or not is_instance_valid(_target_provider) \
			or not _target_provider.has_method("get_melee_targets"):
		return
	var selected: Node2D = melee_target if _can_pursue(melee_target) else null
	var priority := _target_priority(selected) if selected != null else 2147483647
	var nearest := global_position.distance_squared_to(selected.global_position) \
		if selected != null else INF
	for raw in _target_provider.get_melee_targets():
		var candidate := raw as Node2D
		if not _target_available(candidate):
			continue
		if _shield_at_capacity(candidate):
			continue
		var distance := global_position.distance_squared_to(candidate.global_position)
		if distance > maxf(0.0, alert_radius) * maxf(0.0, alert_radius) \
				or candidate.global_position.distance_to(_route_anchor) > maxf(0.0, chase_leash) \
				or not _segment_clear(global_position, candidate.global_position, 0.5):
			continue
		var candidate_priority := _target_priority(candidate)
		if candidate_priority < priority or (candidate_priority == priority and distance < nearest):
			selected = candidate
			priority = candidate_priority
			nearest = distance
	if selected == null:
		return
	if not is_instance_valid(_melee_target):
		_chase_trail = PackedVector2Array([global_position])
	_melee_target = selected


func _target_available(target: Node2D) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion() \
			or not target.has_method("take_damage") or not is_instance_valid(_target_provider):
		return false
	if _target_provider.has_method("is_melee_target_available"):
		return bool(_target_provider.is_melee_target_available(target))
	return false


func _target_priority(target: Node2D) -> int:
	if is_instance_valid(_target_provider) \
			and _target_provider.has_method("get_melee_target_priority"):
		return int(_target_provider.get_melee_target_priority(target))
	return 1


func _can_pursue(target: Node2D) -> bool:
	return _target_available(target) and not _shield_at_capacity(target) \
		and target.global_position.distance_to(_route_anchor) <= maxf(0.0, chase_leash) \
		and global_position.distance_to(target.global_position) <= maxf(alert_radius, chase_leash) \
		and _segment_clear(global_position, target.global_position, 0.5)


func _shield_at_capacity(target: Node2D) -> bool:
	return is_instance_valid(target) and target.has_method("can_intercept") \
		and target.can_intercept() and get_interceptor() != target \
		and int(target.get("current_intercept_count")) >= int(target.get("intercept_capacity"))


func _advance_chase(distance: float) -> void:
	var gap := global_position.distance_to(_melee_target.global_position)
	var desired := global_position.move_toward(_melee_target.global_position,
		minf(distance, maxf(0.0, gap - maxf(1.0, melee_range) * 0.8)))
	if desired.distance_to(_route_anchor) > maxf(0.0, chase_leash) \
			or not _move_local(desired):
		_end_engagement()
		return
	if _chase_trail.is_empty() or not _chase_trail[-1].is_equal_approx(global_position):
		_chase_trail.append(global_position)


func _end_engagement() -> void:
	_melee_target = null
	_windup_target = null
	_windup_remaining = 0.0
	_returning = global_position.distance_squared_to(_route_anchor) > 0.0001
	_return_index = _chase_trail.size() - 1
	if _returning and _return_index < 0:
		_chase_trail = PackedVector2Array([_route_anchor])
		_return_index = 0


func _advance_return(distance: float) -> void:
	while _return_index >= 0:
		var goal := _chase_trail[_return_index]
		var remaining := global_position.distance_to(goal)
		if remaining <= 0.001:
			_return_index -= 1
			continue
		if distance <= 0.0:
			return
		var desired := global_position.move_toward(goal, minf(distance, remaining))
		if not _move_local(desired):
			return
		distance -= minf(distance, remaining)
	if global_position.distance_squared_to(_route_anchor) > 0.0001:
		if not _move_local(global_position.move_toward(_route_anchor, distance)):
			return
		if global_position.distance_squared_to(_route_anchor) > 0.0001:
			return
	_returning = false
	_chase_trail.clear()
	_scan_remaining = 0.0


func _move_local(desired: Vector2) -> bool:
	if desired.is_equal_approx(global_position):
		return true
	if _stop_at_obstacle(desired):
		return false
	if not _segment_clear(global_position, desired, collision_clearance):
		return false
	_face(desired - global_position)
	global_position = desired
	return true


func _segment_clear(start: Vector2, end: Vector2, clearance: float) -> bool:
	return NAVIGATION.segment_clear(_navigation_map, start, end, clearance,
		_gate_manager, _build_manager)


func _current_structure() -> Node2D:
	if is_instance_valid(_blocking_barricade) and _blocking_barricade.is_blocking:
		return _blocking_barricade
	_blocking_barricade = null
	if is_instance_valid(_blocking_gate) and _blocking_gate.is_blocking:
		return _blocking_gate
	_blocking_gate = null
	if _has_reached_endpoint and _can_attack_core and is_instance_valid(_core) \
			and not _core.is_destroyed:
		return _core
	return null


func _structure_point(target: Node2D) -> Vector2:
	if target == _core:
		return _core.to_global(Vector2(_core.grid_cell) * 32.0 + Vector2.ONE * 16.0)
	if target == _blocking_gate:
		var fraction := _blocking_gate.segment_hit_fraction(global_position,
			_blocking_gate.global_position)
		return global_position.lerp(_blocking_gate.global_position,
			clampf(fraction, 0.0, 1.0)) if fraction >= 0.0 else _blocking_gate.global_position
	if target == _blocking_barricade:
		var fraction := _blocking_barricade.segment_hit_fraction(global_position,
			_blocking_barricade.global_position)
		return global_position.lerp(_blocking_barricade.global_position,
			clampf(fraction, 0.0, 1.0)) if fraction >= 0.0 else _blocking_barricade.global_position
	return target.global_position


func _can_strike(target: Node2D, structure: bool) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if structure:
		if target != _current_structure():
			return false
	else:
		if not _target_available(target):
			return false
	var point := _structure_point(target) if structure else target.global_position
	var reach := maxf(melee_range, core_attack_distance) if target == _core else melee_range
	if global_position.distance_to(point) > maxf(0.0, reach):
		return false
	if not structure:
		return _segment_clear(global_position, point, 0.5)
	if not is_instance_valid(_navigation_map):
		return true
	# Ignore only the object being struck, never other gates, wood, walls or water.
	var excluded: Array[RID] = []
	if target is CollisionObject2D:
		excluded.append(target.get_rid())
	var body := target.get_node_or_null("WoodenObstacle") as CollisionObject2D
	if body != null:
		excluded.append(body.get_rid())
	var ray := PhysicsRayQueryParameters2D.create(global_position, point, 1, excluded)
	return _navigation_map.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func _begin_strike(target: Node2D, structure: bool) -> void:
	_windup_target = target
	_windup_is_structure = structure
	_windup_remaining = maxf(0.01, melee_windup)
	_face((_structure_point(target) if structure else target.global_position) - global_position)
	queue_redraw()


func _advance_strike(delta: float) -> void:
	var current: Node2D = _windup_target if is_instance_valid(_windup_target) else null
	if not _can_strike(current, _windup_is_structure):
		_windup_remaining = 0.0
		_windup_target = null
		if not _windup_is_structure:
			_end_engagement()
		return
	_windup_remaining = maxf(0.0, _windup_remaining - delta)
	if _windup_remaining > 0.0:
		return
	var target := _windup_target
	_windup_target = null
	var interval := core_attack_interval if _windup_is_structure else melee_interval
	_recovery_remaining = maxf(0.01, interval - maxf(0.01, melee_windup))
	_slash_remaining = SLASH_DURATION
	# This is the only damage call: one completed, revalidated swing, one target.
	_deal_melee_damage(target, core_damage if _windup_is_structure else melee_damage)
	queue_redraw()


func _advance_withdrawal(distance: float) -> void:
	while distance > 0.0 and _retreat_index >= 0:
		var goal := _points[_retreat_index]
		var remaining := global_position.distance_to(goal)
		if remaining <= 0.001:
			_retreat_index -= 1
			continue
		var desired := global_position.move_toward(goal, minf(distance, remaining))
		if _stop_at_obstacle(desired):
			return
		_face(desired - global_position)
		global_position = desired
		_route_anchor = global_position
		distance -= minf(distance, remaining)
	if _retreat_index >= 0:
		return
	_withdraw_emitted = true
	withdrew.emit(self)
	queue_free()


func _stop_at_obstacle(desired: Vector2) -> bool:
	var gate: GateController = null
	var wood: Barricade = null
	var gate_fraction := INF
	var wood_fraction := INF
	if is_instance_valid(_gate_manager):
		gate = _gate_manager.get_blocking_gate(global_position, desired)
		if gate != null:
			gate_fraction = gate.segment_hit_fraction(global_position, desired, collision_clearance)
	if is_instance_valid(_build_manager):
		wood = _build_manager.get_blocking_barricade(global_position, desired, collision_clearance)
		if wood != null:
			wood_fraction = wood.segment_hit_fraction(global_position, desired, collision_clearance)
	if gate == null and wood == null:
		return false
	var fraction := clampf(minf(gate_fraction, wood_fraction), 0.0, 1.0)
	var stopped := global_position.lerp(desired, fraction)
	_face(stopped - global_position)
	global_position = stopped
	if gate_fraction <= wood_fraction:
		_blocking_gate = gate
	else:
		_blocking_barricade = wood
	return true


func _face(direction: Vector2) -> void:
	if not direction.is_zero_approx():
		_facing = direction.normalized()
		_walk_clock += direction.length() * 0.13


func _get_visual_attack_stage() -> int:
	if is_winding_up:
		return 1
	return 2 if _slash_remaining > 0.0 else 0


func _draw_unit_art() -> bool:
	return _unit_visual != null and _unit_visual.draw_on(self, _hit_flash > 0.0)


func _draw() -> void:
	if not _draw_unit_art():
		draw_circle(Vector2(0, 4), 10.0, Color(0.1, 0.03, 0.02, 0.3))
		var colour := Color("ffe2b8") if _hit_flash > 0.0 else body_color
		draw_circle(Vector2.ZERO, 9.0, colour)
		draw_circle(Vector2.ZERO, 9.0, Color("702c2a"), false, 1.5)
	var angle := _facing.angle()
	var knife_angle := angle + 0.48
	if is_winding_up:
		var ready := 1.0 - _windup_remaining / maxf(0.01, melee_windup)
		draw_arc(Vector2.ZERO, 20.0, angle - 0.7, angle + 0.7, 20,
			Color(1.0, 0.67, 0.25, 0.35 + ready * 0.6), 2.0)
		knife_angle = angle - 0.9 - ready * 0.3
	elif _slash_remaining > 0.0:
		var swing := 1.0 - _slash_remaining / SLASH_DURATION
		draw_arc(Vector2.ZERO, 23.0, angle - 1.1, angle + 1.1, 22,
			Color(1.0, 0.95, 0.73, _slash_remaining / SLASH_DURATION), 3.0)
		knife_angle = angle + lerpf(-1.1, 1.1, swing)
	elif is_instance_valid(_melee_target):
		draw_arc(Vector2.ZERO, 12.0, angle - 1.4, angle + 1.4, 18, Color("f7ab73"), 1.5)
	elif _withdrawing:
		draw_arc(Vector2.ZERO, 12.0, angle + 1.9, angle + 4.4, 16, Color("85bdc0"), 1.5)
	elif _has_reached_endpoint and not _can_attack_core:
		draw_circle(Vector2.ZERO, 12.0, Color("e0bb79"), false, 1.0)
	if not _unit_visual.has_art():
		var grip := Vector2(8, 3 + sin(_walk_clock) * 0.5).rotated(knife_angle)
		var tip := Vector2(20, 3).rotated(knife_angle)
		draw_line(grip, tip, Color("fff0cf"), 2.4)
		draw_line(Vector2(10, 0).rotated(knife_angle), Vector2(10, 6).rotated(knife_angle),
			Color("523d31"), 2.0)
	draw_rect(Rect2(-8, -19, 16, 2), Color("472c2a"))
	draw_rect(Rect2(-8, -19, 16.0 * health / maxi(1, max_health), 2), Color("f0c69b"))
