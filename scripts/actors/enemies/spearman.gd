class_name Spearman
extends SwordRaider
## A surviving low-health hit arms one committed charge, never an extra life.

enum AttackPhase { NONE, WINDUP, LUNGE, RECOVER }

const CHARGE_STEP: float = 8.0

@export_range(0.0, 1.0, 0.01) var low_health_ratio: float = 0.15
@export var charge_windup: float = 0.7
@export var charge_speed: float = 280.0
@export var charge_max_distance: float = 96.0
@export var charge_recovery: float = 0.9
@export var charge_hit_width: float = 10.0
@export_range(1, 10000, 1) var charge_damage: int = 14

var attack_phase: String:
	get:
		return "none" if is_dead else ["none", "windup", "lunge", "recover"][_charge_phase]
var charge_used: bool:
	get:
		return _charge_used
var charge_pending: bool:
	get:
		return _charge_pending
var locked_direction: Vector2:
	get:
		return _locked_direction
var charge_distance: float:
	get:
		return _charge_travelled
var charge_origin: Vector2:
	get:
		return _charge_origin
var charge_destination: Vector2:
	get:
		return _charge_origin + _locked_direction * _charge_limit
var recovery_remaining: float:
	get:
		return _recovery_remaining

var _charge_phase: AttackPhase = AttackPhase.NONE
var _charge_used: bool = false
var _charge_pending: bool = false
var _locked_direction := Vector2.LEFT
var _charge_origin := Vector2.ZERO
var _charge_limit: float = 0.0
var _charge_travelled: float = 0.0


func _init() -> void:
	body_color = Color("b98add")
	max_health = 22
	speed = 82.0
	melee_damage = 8
	melee_range = 48.0
	melee_windup = 0.45
	melee_interval = 1.3
	alert_radius = 104.0
	chase_leash = 160.0


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or is_dead or _withdraw_emitted or delta <= 0.0 \
			or _points.size() < 2 or not is_instance_valid(_core) or _core.is_destroyed:
		return
	_refresh_interceptor()
	if _charge_pending:
		_begin_charge()
		return
	if _charge_phase == AttackPhase.NONE:
		super._physics_process(delta)
		return
	_hit_flash = maxf(0.0, _hit_flash - delta)
	_slash_remaining = maxf(0.0, _slash_remaining - delta)
	queue_redraw()
	match _charge_phase:
		AttackPhase.WINDUP:
			_windup_remaining = maxf(0.0, _windup_remaining - delta)
			if _windup_remaining <= 0.0:
				_charge_phase = AttackPhase.LUNGE
		AttackPhase.LUNGE:
			_advance_charge(delta)
		AttackPhase.RECOVER:
			_recovery_remaining = maxf(0.0, _recovery_remaining - delta)
			if _recovery_remaining <= 0.0:
				_charge_phase = AttackPhase.NONE
				_end_engagement()
				_scan_remaining = 0.0


## Only accepted surviving damage can arm a charge; parameter edits cannot.
func take_damage(amount: int) -> bool:
	if not super.take_damage(amount):
		return false
	if is_dead:
		_charge_pending = false
		_charge_phase = AttackPhase.NONE
	elif not _charge_used and float(health) <= float(maxi(1, max_health)) * low_health_ratio:
		_charge_pending = true
	return true


## Reconfiguration is a new actor life; invalid routes leave every flag intact.
func configure(route: Path2D, core: RefugeCore) -> bool:
	if not super.configure(route, core):
		return false
	_charge_phase = AttackPhase.NONE
	_charge_used = false
	_charge_pending = false
	_locked_direction = _facing
	_charge_origin = global_position
	_charge_limit = 0.0
	_charge_travelled = 0.0
	return true


func _get_enemy_kind() -> String:
	return "spearman"


func _is_committed_charge() -> bool:
	return _charge_phase != AttackPhase.NONE


func _get_display_name() -> String:
	return "长枪手"


func get_attack_description() -> String:
	return "敌军长枪；血量降至15%且存活时，蓄势后向前冲锋一次。横移躲开枪线。"


func get_combat_status() -> String:
	if is_dead:
		return "已阵亡"
	if _charge_pending:
		return "濒危，准备决死突刺"
	match _charge_phase:
		AttackPhase.WINDUP:
			return "决死突刺蓄势"
		AttackPhase.LUNGE:
			return "决死突刺冲锋"
		AttackPhase.RECOVER:
			return "突刺收招空隙"
	if is_winding_up:
		return "架枪蓄力"
	if _recovery_remaining > 0.0:
		return "枪刺收势"
	return super.get_combat_status()


func _begin_charge() -> void:
	_charge_pending = false
	_charge_used = true
	_charge_phase = AttackPhase.WINDUP
	_locked_direction = _facing
	if _target_available(melee_target):
		_locked_direction = global_position.direction_to(melee_target.global_position)
	if _locked_direction.is_zero_approx():
		_locked_direction = Vector2.LEFT
	_locked_direction = _locked_direction.normalized()
	_facing = _locked_direction
	_charge_origin = global_position
	_charge_travelled = 0.0
	# Clip the promise to the original engagement circle, without moving its anchor.
	var offset := global_position - _route_anchor
	var projection := offset.dot(_locked_direction)
	var lateral_squared := maxf(0.0, offset.length_squared() - projection * projection)
	var leash := maxf(0.0, chase_leash)
	var remaining := -projection + sqrt(maxf(0.0, leash * leash - lateral_squared))
	_charge_limit = minf(maxf(0.0, charge_max_distance), maxf(0.0, remaining))
	# If interrupted on the way home, discard the already-retraced outer trail.
	if _returning:
		_chase_trail.resize(maxi(0, _return_index + 1))
		if _chase_trail.is_empty():
			_chase_trail.append(_route_anchor)
	if _chase_trail.is_empty() or not _chase_trail[-1].is_equal_approx(global_position):
		_chase_trail.append(global_position)
	_returning = false
	_melee_target = null
	_windup_target = null
	_windup_remaining = maxf(0.01, charge_windup)
	_recovery_remaining = 0.0
	_slash_remaining = 0.0
	queue_redraw()


func _advance_charge(delta: float) -> void:
	var available := minf(maxf(0.0, charge_speed) * delta,
		maxf(0.0, _charge_limit - _charge_travelled))
	# A bounded sweep also handles a large physics delta without passing a target.
	while available > 0.001:
		if _try_charge_hit(global_position, global_position):
			_finish_charge()
			return
		var step := minf(CHARGE_STEP, available)
		var before := global_position
		var desired := before + _locked_direction * step
		if desired.distance_to(_route_anchor) > maxf(0.0, chase_leash) + 0.001:
			_finish_charge()
			return
		var contact := _interception_contact(before, desired)
		if not contact.is_empty():
			desired = before.lerp(desired, float(contact["fraction"]))
		var moved := _move_local(desired)
		var actual := before.distance_to(global_position)
		_charge_travelled += actual
		if actual > 0.001:
			_chase_trail.append(global_position)
		if moved and not contact.is_empty() and bind_interceptor(contact["soldier"]):
			_deal_melee_damage(contact["soldier"], charge_damage)
			_slash_remaining = SLASH_DURATION
			_finish_charge()
			return
		if _try_charge_hit(before, global_position):
			_finish_charge()
			return
		if not moved or actual <= 0.001:
			_finish_charge()
			return
		available -= actual
	if _charge_travelled >= _charge_limit - 0.001:
		_finish_charge()


func _try_charge_hit(start: Vector2, end: Vector2) -> bool:
	if not is_instance_valid(_target_provider) \
			or not _target_provider.has_method("get_melee_targets"):
		return false
	var selected: Node2D
	var nearest := INF
	var travel := start.distance_to(end)
	for raw in _target_provider.get_melee_targets():
		var target := raw as Node2D
		if not _target_available(target):
			continue
		var offset := target.global_position - start
		var forward := offset.dot(_locked_direction)
		var lateral := absf(offset.cross(_locked_direction))
		if forward < 0.0 or forward > travel + maxf(0.0, melee_range) \
				or lateral > maxf(0.0, charge_hit_width) or forward >= nearest:
			continue
		var body_point := start + _locked_direction * clampf(forward, 0.0, travel)
		if not _segment_clear(body_point, target.global_position, 0.5):
			continue
		selected = target
		nearest = forward
	if selected == null:
		return false
	# Exactly one selected live/exposed target receives damage per committed charge.
	_deal_melee_damage(selected, charge_damage)
	_slash_remaining = SLASH_DURATION
	return true


func _finish_charge() -> void:
	_charge_phase = AttackPhase.RECOVER
	_windup_remaining = 0.0
	_windup_target = null
	_recovery_remaining = maxf(0.01, charge_recovery)
	queue_redraw()


func _get_visual_attack_stage() -> int:
	if _charge_phase == AttackPhase.WINDUP:
		return 1
	if _charge_phase == AttackPhase.LUNGE:
		return 2
	return super._get_visual_attack_stage()


func _draw() -> void:
	if not _draw_unit_art():
		draw_circle(Vector2(0, 4), 10.0, Color(0.10, 0.03, 0.14, 0.32))
		var colour := Color("fff0ec") if _hit_flash > 0.0 else body_color
		draw_circle(Vector2.ZERO, 9.0, colour)
		draw_circle(Vector2.ZERO, 10.0, Color("603879"), false, 1.8)
	var angle := _facing.angle()
	var extension: float = 0.0
	if _charge_phase == AttackPhase.WINDUP:
		var origin := to_local(_charge_origin)
		var end := to_local(charge_destination + _locked_direction * melee_range)
		var ready := 1.0 - _windup_remaining / maxf(0.01, charge_windup)
		var warning := Color(1.0, 0.31, 0.65, 0.4 + ready * 0.6)
		var side := _locked_direction.orthogonal() * charge_hit_width
		draw_line(origin + side, end + side, warning, 1.0)
		draw_line(origin - side, end - side, warning, 1.0)
		draw_line(origin, end, warning, 2.5)
		draw_line(end, end - _locked_direction * 10 + side * 0.5, warning, 2.0)
		draw_line(end, end - _locked_direction * 10 - side * 0.5, warning, 2.0)
		draw_arc(Vector2.ZERO, 16.0, angle - PI, angle - PI + TAU * ready,
			28, warning, 2.4)
		extension = -5.0
	elif _charge_phase == AttackPhase.LUNGE:
		draw_line(to_local(_charge_origin), Vector2.ZERO, Color(1, 0.4, 0.7, 0.6), 5)
		extension = 5.0
	elif _charge_phase == AttackPhase.RECOVER:
		draw_arc(Vector2.ZERO, 16.0, angle + 0.8, angle + 4.8, 24, Color("bcb0ca"), 1.8)
	elif is_winding_up:
		draw_line(Vector2(12, 3).rotated(angle), Vector2(48, 3).rotated(angle),
			Color("f4d98c"), 4.0)
		extension = -4.0
	if _slash_remaining > 0.0:
		draw_line(Vector2(9, 3).rotated(angle), Vector2(49, 3).rotated(angle),
			Color(1, 0.93, 1, _slash_remaining / SLASH_DURATION), 5.0)
		extension = 4.0
	if _charge_pending or (_charge_used and health <= max_health * low_health_ratio):
		draw_circle(Vector2.ZERO, 13.0, Color("f35b83"), false, 1.6)
	if not _unit_visual.has_art():
		var tail := Vector2(-15 + extension, 3).rotated(angle)
		var head := Vector2(38 + extension, 3).rotated(angle)
		var tip := Vector2(48 + extension, 3).rotated(angle)
		draw_line(tail, head, Color("845d3a"), 3.3)
		draw_line(Vector2(5, 3).rotated(angle), Vector2(13, 3).rotated(angle),
			Color("dac1ac"), 4.0)
		draw_colored_polygon(PackedVector2Array([head + Vector2(0, -3).rotated(angle),
			tip, head + Vector2(0, 3).rotated(angle)]), Color("f7edf9"))
	draw_rect(Rect2(-8, -19, 16, 2), Color("433047"))
	draw_rect(Rect2(-8, -19, 16.0 * health / maxi(1, max_health), 2), Color("e3b9f2"))
