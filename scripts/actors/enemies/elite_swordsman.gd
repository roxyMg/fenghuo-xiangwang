class_name EliteSwordsman
extends SwordRaider
## A committed, telegraphed lunge leaves a short recovery window for counterplay.

enum AttackPhase { NONE, WINDUP, LUNGE, RECOVER }

@export var charge_trigger_range: float = 72.0
@export var charge_windup: float = 0.6
@export var charge_speed: float = 240.0
@export var charge_max_distance: float = 48.0
@export var charge_recovery: float = 0.9

var attack_phase: String:
	get:
		if is_dead:
			return "none"
		return ["none", "windup", "lunge", "recover"][_elite_phase]
var charge_progress: float:
	get:
		return clampf(_charge_travelled / maxf(0.001, _charge_limit), 0.0, 1.0)
var charge_distance: float:
	get:
		return _charge_travelled
var locked_direction: Vector2:
	get:
		return _locked_direction
var charge_origin: Vector2:
	get:
		return _charge_origin
var charge_destination: Vector2:
	get:
		return _charge_destination
var recovery_remaining: float:
	get:
		return _recovery_remaining

var _elite_phase: AttackPhase = AttackPhase.NONE
var _elite_target: Node2D
var _locked_direction := Vector2.LEFT
var _charge_origin := Vector2.ZERO
var _charge_destination := Vector2.ZERO
var _charge_limit: float = 0.0
var _charge_travelled: float = 0.0


func _init() -> void:
	body_color = Color("e2a043")
	max_health = 24
	speed = 108.0
	melee_damage = 10
	melee_range = 32.0
	alert_radius = 104.0
	chase_leash = 144.0


func _physics_process(delta: float) -> void:
	if _elite_phase == AttackPhase.NONE:
		super._physics_process(delta)
		return
	if not _simulation_enabled or is_dead or _withdraw_emitted or delta <= 0.0 \
			or _points.size() < 2 or not is_instance_valid(_core) or _core.is_destroyed:
		return
	_hit_flash = maxf(0.0, _hit_flash - delta)
	_slash_remaining = maxf(0.0, _slash_remaining - delta)
	_scan_remaining = maxf(0.0, _scan_remaining - delta)
	_refresh_interceptor()
	queue_redraw()
	if _elite_phase == AttackPhase.RECOVER:
		_recovery_remaining = maxf(0.0, _recovery_remaining - delta)
		if _recovery_remaining <= 0.0:
			_elite_phase = AttackPhase.NONE
			_elite_target = null
			_scan_remaining = 0.0
		return
	var target: Node2D = _elite_target if is_instance_valid(_elite_target) else null
	if not _target_available(target):
		_end_engagement()
		return
	if _elite_phase == AttackPhase.WINDUP:
		if not _segment_clear(global_position, target.global_position, 0.5):
			_end_engagement()
			return
		_windup_remaining = maxf(0.0, _windup_remaining - delta)
		if _windup_remaining <= 0.0:
			_elite_phase = AttackPhase.LUNGE
			if _charge_limit <= 0.001:
				_complete_charge()
		return
	_advance_charge(delta)


func configure(route: Path2D, core: RefugeCore) -> bool:
	if not super.configure(route, core):
		return false
	_elite_phase = AttackPhase.NONE
	_elite_target = null
	_locked_direction = _facing
	_charge_origin = global_position
	_charge_destination = global_position
	_charge_limit = 0.0
	_charge_travelled = 0.0
	return true


func _get_enemy_kind() -> String:
	return "elite_swordsman"


func _is_committed_charge() -> bool:
	return _elite_phase != AttackPhase.NONE


func _get_display_name() -> String:
	return "善刀突击者"


func get_attack_description() -> String:
	return "橙金双圈长刀；先锁定冲线再突进。横移躲开，收招时反击。"


func get_combat_status() -> String:
	if is_dead:
		return "已阵亡"
	match _elite_phase:
		AttackPhase.WINDUP:
			return "蓄势锁定冲线"
		AttackPhase.LUNGE:
			return "长刀突进"
		AttackPhase.RECOVER:
			return "收招空隙"
	return super.get_combat_status()


func _can_strike(target: Node2D, structure: bool) -> bool:
	if structure:
		return super._can_strike(target, true)
	return _target_available(target) \
		and target.global_position.distance_to(_route_anchor) <= maxf(0.0, chase_leash) \
		and global_position.distance_to(target.global_position) \
			<= maxf(melee_range, charge_trigger_range) \
		and _segment_clear(global_position, target.global_position, 0.5)


func _begin_strike(target: Node2D, structure: bool) -> void:
	if structure:
		super._begin_strike(target, true)
		return
	_elite_target = target
	_elite_phase = AttackPhase.WINDUP
	_windup_target = target
	_windup_is_structure = false
	_windup_remaining = maxf(0.01, charge_windup)
	_charge_origin = global_position
	_locked_direction = global_position.direction_to(target.global_position)
	if _locked_direction.is_zero_approx():
		_locked_direction = _facing
	var gap := global_position.distance_to(target.global_position)
	# Stop short enough to use the blade; nearby enemies receive a stationary cut.
	_charge_limit = minf(maxf(0.0, charge_max_distance),
		maxf(0.0, gap - maxf(1.0, melee_range) * 0.72)) if gap > melee_range else 0.0
	_charge_destination = _charge_origin + _locked_direction * _charge_limit
	_charge_travelled = 0.0
	_facing = _locked_direction
	queue_redraw()


func _advance_charge(delta: float) -> void:
	var distance := minf(maxf(0.0, charge_speed) * delta,
		maxf(0.0, _charge_limit - _charge_travelled))
	if distance <= 0.001:
		_complete_charge()
		return
	var desired := global_position + _locked_direction * distance
	if desired.distance_to(_route_anchor) > maxf(0.0, chase_leash):
		_complete_charge()
		return
	var before := global_position
	var contact := _interception_contact(before, desired)
	if not contact.is_empty():
		desired = before.lerp(desired, float(contact["fraction"]))
	var moved := _move_local(desired)
	_charge_travelled += before.distance_to(global_position)
	if not before.is_equal_approx(global_position):
		# Preserve every accepted burst segment for the parent's physical return.
		_chase_trail.append(global_position)
	if moved and not contact.is_empty() and bind_interceptor(contact["soldier"]):
		_complete_charge(contact["soldier"])
		return
	if not moved or _charge_travelled >= _charge_limit - 0.001:
		_complete_charge()


func _complete_charge(intercepted: Node2D = null) -> void:
	var target: Node2D = intercepted if intercepted != null else \
		(_elite_target if is_instance_valid(_elite_target) else null)
	var hit := false
	if _target_available(target) and super._can_strike(target, false):
		var offset := target.global_position - global_position
		hit = offset.is_zero_approx() \
			or _locked_direction.dot(offset.normalized()) >= 0.1
	_elite_phase = AttackPhase.RECOVER
	_windup_target = null
	_windup_remaining = 0.0
	_recovery_remaining = maxf(0.01, charge_recovery)
	_slash_remaining = SLASH_DURATION
	# One committed direction and one original target: no cleave or retargeted hit.
	if hit:
		_deal_melee_damage(target, melee_damage)
	queue_redraw()


func _end_engagement() -> void:
	_elite_phase = AttackPhase.NONE
	_elite_target = null
	super._end_engagement()


func _get_visual_attack_stage() -> int:
	if _elite_phase == AttackPhase.WINDUP:
		return 1
	if _elite_phase == AttackPhase.LUNGE:
		return 2
	return super._get_visual_attack_stage()


func _draw() -> void:
	if not _draw_unit_art():
		draw_circle(Vector2(0, 4), 11.0, Color(0.15, 0.10, 0.03, 0.32))
		var colour := Color("fff0c4") if _hit_flash > 0.0 else body_color
		draw_circle(Vector2.ZERO, 9.5, colour)
		draw_circle(Vector2.ZERO, 11.0, Color("795322"), false, 1.7)
		draw_circle(Vector2.ZERO, 14.0, Color("f7d889"), false, 1.2)
	var angle := _facing.angle()
	var blade_angle := angle + 0.5
	if _elite_phase == AttackPhase.WINDUP:
		var origin := to_local(_charge_origin)
		var end := to_local(_charge_destination)
		var ready := 1.0 - _windup_remaining / maxf(0.01, charge_windup)
		var tell_color := Color(1.0, 0.76, 0.28, 0.45 + ready * 0.5)
		if origin.distance_to(end) > 1.0:
			draw_line(origin, end, tell_color, 4.0)
			var direction := (end - origin).normalized()
			draw_line(end, end - direction * 9 + direction.orthogonal() * 5, tell_color, 2.0)
			draw_line(end, end - direction * 9 - direction.orthogonal() * 5, tell_color, 2.0)
		draw_arc(Vector2.ZERO, 24.0, angle - 0.8, angle + 0.8, 24, tell_color, 2.5)
		blade_angle = angle - 1.3
	elif _elite_phase == AttackPhase.LUNGE:
		draw_line(to_local(_charge_origin), Vector2.ZERO, Color(1.0, 0.83, 0.4, 0.6), 5.0)
		blade_angle = angle
	elif _slash_remaining > 0.0:
		draw_arc(Vector2.ZERO, 30.0, angle - 1.0, angle + 1.0, 28,
			Color(1.0, 0.98, 0.82, _slash_remaining / SLASH_DURATION), 3.5)
		blade_angle = angle + 0.8
	elif _elite_phase == AttackPhase.RECOVER:
		draw_arc(Vector2.ZERO, 17.0, angle + 0.8, angle + 4.8, 24, Color("bcb9a7"), 1.8)
		blade_angle = angle + 1.6
	elif is_winding_up:
		draw_arc(Vector2.ZERO, 25.0, angle - 0.8, angle + 0.8, 24, Color("ffd66f"), 2.5)
		blade_angle = angle - 1.0
	elif _withdrawing:
		draw_arc(Vector2.ZERO, 17.0, angle + 1.9, angle + 4.4, 16, Color("85bdc0"), 1.5)
	if not _unit_visual.has_art():
		var hilt := Vector2(6, 3).rotated(blade_angle)
		var edge := Vector2(13, 3).rotated(blade_angle)
		var tip := Vector2(30, 3).rotated(blade_angle)
		draw_line(hilt, edge, Color("65482c"), 3.8)
		draw_line(edge, tip, Color("fff4d7"), 3.0)
		draw_circle(Vector2(7, 3).rotated(blade_angle), 1.8, Color("d1b58a"))
		draw_circle(Vector2(11, 3).rotated(blade_angle), 1.8, Color("d1b58a"))
		draw_line(Vector2(13, -1).rotated(blade_angle), Vector2(13, 7).rotated(blade_angle),
			Color("71572d"), 2.0)
	draw_polyline(PackedVector2Array([Vector2(-3, -16), Vector2(0, -18),
		Vector2(3, -16)]), Color("ffe1a1"), 2.0)
	draw_rect(Rect2(-9, -23, 18, 2), Color("574329"))
	draw_rect(Rect2(-9, -23, 18.0 * health / maxi(1, max_health), 2), Color("f4d884"))
