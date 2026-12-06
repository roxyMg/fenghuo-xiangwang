class_name RangedRaider
extends SwordRaider
## A committed aim launches one swept projectile; cover and exposed targets are
## rechecked along its flight. Route, retreat and shield claims stay inherited.

const PROJECTILE_VISIBILITY = preload("res://scripts/systems/projectile_visibility.gd")
const MUZZLE_FLASH_DURATION: float = 0.12
const SMOKE_DURATION: float = 0.75

@export_range(1, 10000, 1) var ranged_damage: int = 6
@export var ranged_range: float = 176.0
@export var aim_duration: float = 0.65
@export var reload_duration: float = 0.85
@export var projectile_speed: float = 300.0
@export var projectile_hit_radius: float = 9.0

var attack_phase: String:
	get:
		if is_dead:
			return "none"
		if _ranged_aiming:
			return "aim"
		if _projectile_active:
			return "projectile"
		if _reload_active and _recovery_remaining > 0.0:
			return "reload"
		return "melee" if is_winding_up else "none"
var locked_aim_point: Vector2:
	get:
		return _locked_aim_point
var locked_direction: Vector2:
	get:
		return _locked_direction
var aim_remaining: float:
	get:
		return _windup_remaining if _ranged_aiming else 0.0
var reload_remaining: float:
	get:
		return _recovery_remaining if _reload_active else 0.0
var projectile_active: bool:
	get:
		return _projectile_active
var projectile_position: Vector2:
	get:
		return _projectile_position
var shot_count: int:
	get:
		return _shot_count

var _ranged_aiming: bool = false
var _reload_active: bool = false
var _locked_aim_point := Vector2.ZERO
var _locked_direction := Vector2.LEFT
var _projectile_active: bool = false
var _projectile_position := Vector2.ZERO
var _projectile_origin := Vector2.ZERO
var _projectile_direction := Vector2.LEFT
var _projectile_travelled: float = 0.0
var _projectile_limit: float = 0.0
var _projectile_damage: int = 0
var _shot_count: int = 0
var _muzzle_remaining: float = 0.0
var _smoke_remaining: float = 0.0
var _last_shot_origin := Vector2.ZERO
var _last_shot_direction := Vector2.LEFT
var _binding_interceptor: bool = false


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or is_dead or _withdraw_emitted or delta <= 0.0 \
			or _points.size() < 2 or not is_instance_valid(_core) or _core.is_destroyed:
		return
	_muzzle_remaining = maxf(0.0, _muzzle_remaining - delta)
	_smoke_remaining = maxf(0.0, _smoke_remaining - delta)
	_advance_projectile(delta)
	if _is_matchlock() and _reload_active and _recovery_remaining > 0.0:
		# A matchlock cannot march or fire a melee/structure attack while loading.
		_hit_flash = maxf(0.0, _hit_flash - delta)
		_slash_remaining = maxf(0.0, _slash_remaining - delta)
		_recovery_remaining = maxf(0.0, _recovery_remaining - delta)
		_scan_remaining = maxf(0.0, _scan_remaining - delta)
		_refresh_interceptor()
		if _recovery_remaining <= 0.0:
			_reload_active = false
		queue_redraw()
		return
	super._physics_process(delta)
	if _recovery_remaining <= 0.0:
		_reload_active = false


func configure(route: Path2D, core: RefugeCore) -> bool:
	if not super.configure(route, core):
		return false
	_ranged_aiming = false
	_reload_active = false
	_projectile_active = false
	_projectile_position = global_position
	_projectile_origin = global_position
	_projectile_travelled = 0.0
	_projectile_limit = 0.0
	_projectile_damage = 0
	_locked_aim_point = global_position
	_locked_direction = _facing
	_projectile_direction = _facing
	_shot_count = 0
	_muzzle_remaining = 0.0
	_smoke_remaining = 0.0
	_binding_interceptor = false
	return true


func take_damage(amount: int) -> bool:
	var accepted := super.take_damage(amount)
	if is_dead:
		_ranged_aiming = false
		_projectile_active = false
		_reload_active = false
		_windup_remaining = 0.0
		_recovery_remaining = 0.0
	return accepted


func bind_interceptor(soldier: Node2D) -> bool:
	# A nearby shield may engage a core-bound shooter before its ranged target
	# priority runs. Keep real door/wood blockers authoritative during the claim.
	_binding_interceptor = true
	var accepted := super.bind_interceptor(soldier)
	_binding_interceptor = false
	if accepted:
		_ranged_aiming = false
	return accepted


func _get_enemy_kind() -> String:
	return "ranged_raider"


func _get_display_name() -> String:
	return "远射者"


func _is_matchlock() -> bool:
	return false


func get_combat_status() -> String:
	if is_dead:
		return "已阵亡"
	if _ranged_aiming:
		return "举铳锁向瞄准" if _is_matchlock() else "张弓锁向蓄力"
	if _reload_active and _recovery_remaining > 0.0:
		return "站定装填 · %.1f秒" % _recovery_remaining if _is_matchlock() \
			else "搭箭恢复 · %.1f秒" % _recovery_remaining
	if get_interceptor() != null:
		return "被长牌牵制 · 短刀交战"
	if _projectile_active:
		return "铳弹飞行" if _is_matchlock() else "箭矢飞行"
	if is_instance_valid(_melee_target) and not _returning:
		return "接近射程"
	return super.get_combat_status()


func _current_structure() -> Node2D:
	var structure := super._current_structure()
	if structure != null and structure != _core:
		return structure
	if _binding_interceptor or get_interceptor() != null:
		return null
	# Only a route which actually ends at the core authorizes an earlier ranged
	# attack. A raid/withdrawal route cannot acquire the core across the map.
	if _can_attack_core and is_instance_valid(_core) and not _core.is_destroyed:
		var point := _structure_point(_core)
		if global_position.distance_to(point) <= maxf(0.0, ranged_range) \
				and _shot_clear(global_position, point):
			return _core
	return null


func _can_strike(target: Node2D, structure: bool) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if (structure and target != _core) or target == get_interceptor():
		return super._can_strike(target, structure)
	if structure:
		if target != _core or target != _current_structure():
			return false
	elif not _target_available(target):
		return false
	var point := _target_point(target)
	return global_position.distance_to(point) <= maxf(0.0, ranged_range) \
		and _shot_clear(global_position, point)


func _begin_strike(target: Node2D, structure: bool) -> void:
	if (structure and target != _core) or target == get_interceptor():
		_ranged_aiming = false
		super._begin_strike(target, structure)
		return
	# This actor owns a single projectile. A later, slower projectile setting may
	# outlive recovery; wait for it rather than silently replacing a flying shot.
	if _projectile_active:
		return
	_ranged_aiming = true
	_windup_target = target
	_windup_is_structure = structure
	_windup_remaining = maxf(0.01, aim_duration)
	_locked_aim_point = _target_point(target)
	_locked_direction = global_position.direction_to(_locked_aim_point)
	if _locked_direction.is_zero_approx():
		_locked_direction = _facing
	_face(_locked_direction)
	queue_redraw()


func _advance_strike(delta: float) -> void:
	if not _ranged_aiming:
		super._advance_strike(delta)
		return
	var target: Node2D = _windup_target if is_instance_valid(_windup_target) else null
	# Death, shelter and rescue cancel a pending shot. Movement does not retarget
	# the locked line: the victim can dodge before release or during the flight.
	if not _projectile_target_available(target):
		_end_engagement()
		return
	_windup_remaining = maxf(0.0, _windup_remaining - delta)
	if _windup_remaining > 0.0:
		return
	_ranged_aiming = false
	_windup_target = null
	_projectile_active = true
	_projectile_origin = global_position
	_projectile_position = global_position
	_projectile_direction = _locked_direction
	_projectile_travelled = 0.0
	_projectile_limit = maxf(0.0, ranged_range)
	_projectile_damage = ranged_damage
	_shot_count += 1
	_reload_active = true
	_recovery_remaining = maxf(0.01, reload_duration)
	_last_shot_origin = global_position
	_last_shot_direction = _projectile_direction
	_muzzle_remaining = MUZZLE_FLASH_DURATION
	_smoke_remaining = SMOKE_DURATION if _is_matchlock() else 0.0
	queue_redraw()


func _select_target() -> void:
	if not is_instance_valid(_navigation_map) or not is_instance_valid(_target_provider) \
			or not _target_provider.has_method("get_melee_targets"):
		return
	var selected: Node2D = melee_target if _can_pursue(melee_target) else null
	var priority := _target_priority(selected) if selected != null else 2147483647
	var nearest := global_position.distance_squared_to(selected.global_position) \
		if selected != null else INF
	for raw in _target_provider.get_melee_targets():
		if not is_instance_valid(raw):
			continue
		var candidate := raw as Node2D
		if not _can_pursue(candidate):
			continue
		var distance := global_position.distance_squared_to(candidate.global_position)
		if distance > maxf(0.0, alert_radius) * maxf(0.0, alert_radius):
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


func _can_pursue(target: Node2D) -> bool:
	if not _target_available(target) \
			or target.global_position.distance_to(_route_anchor) > maxf(0.0, chase_leash) \
			or global_position.distance_to(target.global_position) > maxf(alert_radius, chase_leash) \
			or not _shot_clear(global_position, target.global_position):
		return false
	# A clear shot over water does not imply a walkable approach. Reject a chase
	# which would hit the bank, return, then reacquire this same distant target.
	if global_position.distance_to(target.global_position) <= maxf(0.0, ranged_range):
		return true
	return _segment_clear(global_position, _firing_approach_point(target), collision_clearance)


func _firing_approach_point(target: Node2D) -> Vector2:
	var gap := global_position.distance_to(target.global_position)
	return global_position.move_toward(target.global_position,
		maxf(0.0, gap - maxf(0.0, ranged_range - 1.0)))


func _advance_chase(distance: float) -> void:
	if _melee_target == get_interceptor():
		super._advance_chase(distance)
		return
	# Stop at the same validated firing point even during a long physics frame.
	var desired := global_position.move_toward(_firing_approach_point(_melee_target), distance)
	if desired.distance_to(_route_anchor) > maxf(0.0, chase_leash) or not _move_local(desired):
		_end_engagement()
		return
	if _chase_trail.is_empty() or not _chase_trail[-1].is_equal_approx(global_position):
		_chase_trail.append(global_position)


func _end_engagement() -> void:
	_ranged_aiming = false
	super._end_engagement()


func _target_point(target: Node2D) -> Vector2:
	return _structure_point(target) if target == _core else target.global_position


func _projectile_target_available(target: Node2D) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if target == _core:
		return _can_attack_core and not _core.is_destroyed
	return _target_available(target)


func _shot_clear(start: Vector2, end: Vector2) -> bool:
	return _shot_obstruction(start, end).is_empty()


func _shot_obstruction(start: Vector2, end: Vector2) -> Dictionary:
	if not is_instance_valid(_navigation_map) or not _navigation_map.is_inside_tree():
		return {"position": start}
	return PROJECTILE_VISIBILITY.obstruction(_navigation_map,
		_navigation_map.get_world_2d().direct_space_state, start, end, true)


func _advance_projectile(delta: float) -> void:
	if not _projectile_active:
		return
	var distance := minf(maxf(0.0, projectile_speed) * delta,
		maxf(0.0, _projectile_limit - _projectile_travelled))
	var start := _projectile_position
	var end := start + _projectile_direction * distance
	var obstruction := _shot_obstruction(start, end)
	if not obstruction.is_empty():
		end = obstruction["position"]
	var selected := _first_projectile_target(start, end)
	_projectile_position = end
	_projectile_travelled += start.distance_to(end)
	if not selected.is_empty():
		_projectile_position = selected["position"]
		_projectile_active = false
		var target: Node2D = selected["target"]
		if _projectile_target_available(target):
			# Projectile damage deliberately bypasses the shield's melee-only bonus.
			target.take_damage(_projectile_damage)
	elif not obstruction.is_empty() or _projectile_travelled >= _projectile_limit - 0.001:
		_projectile_active = false
	queue_redraw()


func _first_projectile_target(start: Vector2, end: Vector2) -> Dictionary:
	var candidates: Array[Node2D] = []
	if is_instance_valid(_target_provider) and _target_provider.has_method("get_melee_targets"):
		for raw in _target_provider.get_melee_targets():
			if not is_instance_valid(raw):
				continue
			var target := raw as Node2D
			if _projectile_target_available(target):
				candidates.append(target)
	if _projectile_target_available(_core):
		candidates.append(_core)
	var travel := start.distance_to(end)
	var selected: Dictionary = {}
	var nearest := INF
	for target in candidates:
		var point := _target_point(target)
		var offset := point - start
		var along := offset.dot(_projectile_direction)
		var radius := maxf(0.5, projectile_hit_radius)
		var lateral_squared := maxf(0.0, offset.length_squared() - along * along)
		if lateral_squared > radius * radius:
			continue
		var half_chord := sqrt(maxf(0.0, radius * radius - lateral_squared))
		var contact := maxf(0.0, along - half_chord)
		if along + half_chord < 0.0 or contact > travel or contact >= nearest \
				or not _shot_clear(start, point):
			continue
		nearest = contact
		selected = {"target":target, "position":start + _projectile_direction * contact}
	return selected


func _get_visual_attack_stage() -> int:
	if _ranged_aiming:
		return 1
	if _muzzle_remaining > 0.0 or _projectile_active:
		return 2
	return super._get_visual_attack_stage()


func _draw() -> void:
	if not _draw_unit_art():
		draw_circle(Vector2(0, 4), 10.0, Color(0.04, 0.08, 0.07, 0.32))
		draw_circle(Vector2.ZERO, 9.0, Color("fff2d5") if _hit_flash > 0.0 else body_color)
		draw_circle(Vector2.ZERO, 10.0, Color("344b43"), false, 1.6)
	var angle := _facing.angle()
	if _ranged_aiming:
		var end := to_local(_locked_aim_point)
		var warning := Color("f5b66b") if _is_matchlock() else Color("cddd88")
		warning.a = 0.75
		draw_line(Vector2.ZERO, end, warning, 1.2)
		draw_circle(end, 8.0, warning, false, 1.2)
		var ready := 1.0 - _windup_remaining / maxf(0.01, aim_duration)
		draw_arc(Vector2.ZERO, 17.0, -PI * 0.5, -PI * 0.5 + TAU * ready, 28, warning, 2)
	if _is_matchlock():
		_draw_matchlock(angle)
	elif enemy_kind != "archer":
		_draw_bow(angle)
	else:
		_draw_backup_knife(angle)
	if _reload_active and _recovery_remaining > 0.0:
		var loaded := 1.0 - _recovery_remaining / maxf(0.01, reload_duration)
		draw_arc(Vector2.ZERO, 16.0, -PI * 0.5, -PI * 0.5 + TAU * loaded, 28,
			Color("c8d7c8"), 2.0)
	if _projectile_active:
		var head := to_local(_projectile_position)
		var tail := head - _projectile_direction * (18 if _is_matchlock() else 14)
		draw_line(tail, head, Color("ffe9bb") if _is_matchlock() else Color("e7ce94"),
			2.4 if _is_matchlock() else 1.8)
		if _is_matchlock():
			draw_circle(head, 2.2, Color("fff5cf"))
		else:
			var side := _projectile_direction.orthogonal() * 3
			draw_line(head, head - _projectile_direction * 5 + side, Color("fff4ce"), 1.5)
			draw_line(head, head - _projectile_direction * 5 - side, Color("fff4ce"), 1.5)
	if _smoke_remaining > 0.0:
		var age := 1.0 - _smoke_remaining / SMOKE_DURATION
		var muzzle := to_local(_last_shot_origin + _last_shot_direction * 23)
		for index in 3:
			var smoke := muzzle + _last_shot_direction * (4 + age * 20 + index * 4) \
				+ Vector2(0, -age * (8 + index * 4))
			draw_circle(smoke, 3 + age * 5, Color(0.83, 0.80, 0.69, (1.0 - age) * 0.35))
	draw_rect(Rect2(-8, -19, 16, 2), Color("293a36"))
	draw_rect(Rect2(-8, -19, 16.0 * health / maxi(1, max_health), 2), Color("cfdbc0"))


func _draw_bow(angle: float) -> void:
	var centre := Vector2(10, 0).rotated(angle)
	var bow := PackedVector2Array()
	for index in 13:
		var phase := -PI * 0.5 + PI * float(index) / 12.0
		bow.append(centre + Vector2(cos(phase) * 7, sin(phase) * 16).rotated(angle))
	draw_polyline(bow, Color("b8955b"), 2.4, true)
	var pulled := -5.0 if _ranged_aiming else 0.0
	var nock := centre + Vector2(pulled, 0).rotated(angle)
	draw_line(bow[0], nock, Color("e8dfbe"), 1.0)
	draw_line(nock, bow[-1], Color("e8dfbe"), 1.0)
	if _ranged_aiming:
		draw_line(nock, Vector2(25, 0).rotated(angle), Color("f1e3b8"), 1.7)
	_draw_backup_knife(angle)


func _draw_matchlock(angle: float) -> void:
	var weapon_angle := angle + (0.5 if _reload_active and not _ranged_aiming else 0.0)
	# The supplied poses already contain a gun; retain only independent effects.
	if _unit_visual == null or not _unit_visual.has_art():
		draw_line(Vector2(-12, 4).rotated(weapon_angle), Vector2(8, 4).rotated(weapon_angle),
			Color("aa7953"), 5)
		draw_line(Vector2(2, 4).rotated(weapon_angle), Vector2(29, 4).rotated(weapon_angle),
			Color("c4ccca"), 3)
		draw_line(Vector2(8, 4).rotated(weapon_angle), Vector2(8, -1).rotated(weapon_angle),
			Color("e0a162"), 1.5)
	if _muzzle_remaining > 0.0:
		var muzzle := to_local(_last_shot_origin + _last_shot_direction * 30)
		var side := _last_shot_direction.orthogonal() * 5
		draw_colored_polygon(PackedVector2Array([muzzle + side,
			muzzle + _last_shot_direction * 17, muzzle - side, muzzle - _last_shot_direction * 4]),
			Color("ffe2a4"))
	_draw_backup_knife(angle)


func _draw_backup_knife(angle: float) -> void:
	if not is_winding_up or _ranged_aiming:
		return
	draw_arc(Vector2.ZERO, 20, angle - 0.7, angle + 0.7, 18, Color("f1c688"), 2)
	draw_line(Vector2(7, -4).rotated(angle), Vector2(20, -4).rotated(angle),
		Color("fff2ce"), 2)
