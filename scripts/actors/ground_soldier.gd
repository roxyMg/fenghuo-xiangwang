class_name GroundSoldier
extends Follower
## Barracks infantry reuse orders and navigation while owning melee and interception.

const INTERCEPT_SCAN_INTERVAL: float = 0.15
const STRIKE_FLASH_DURATION: float = 0.14

@export_enum("shield", "spear") var unit_kind: String = "shield"
@export var intercept_range: float = 34.0
@export_range(1, 8, 1) var intercept_capacity: int = 2

var display_name: String:
	get: return "长牌手" if unit_kind == "shield" else "长枪兵"
var current_intercept_count: int:
	get:
		var count := 0
		for enemy in _intercepted:
			if _enemy_alive(enemy):
				count += 1
		return count
var melee_damage: int = 4
var melee_range: float = 28.0
var melee_windup: float = 0.35
var melee_interval: float = 1.1
var is_winding_up: bool:
	get: return _windup_remaining > 0.0 and not is_dead
var windup_remaining: float:
	get: return _windup_remaining
var melee_target: RouteEnemy:
	get: return _melee_target if is_instance_valid(_melee_target) else null

var _battle_wave: WaveManager
var _battle_session: GameSession
var _intercepted: Array[Node2D] = []
var _scan_remaining: float = 0.0
var _melee_target: RouteEnemy
var _windup_remaining: float = 0.0
var _melee_cooldown: float = 0.0
var _strike_flash: float = 0.0


func _ready() -> void:
	max_health = 80 if unit_kind == "shield" else 44
	melee_damage = 4 if unit_kind == "shield" else 6
	melee_range = 28.0 if unit_kind == "shield" else 60.0
	melee_windup = 0.35 if unit_kind == "shield" else 0.4
	super._ready()
	z_index = 13


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or delta <= 0.0:
		return
	if is_dead or not is_instance_valid(_leader):
		velocity = Vector2.ZERO
		release_interceptions()
		_cancel_strike()
		return
	_path_retry = maxf(0.0, _path_retry - delta)
	if _order_mode in [OrderMode.GUARD, OrderMode.ESCORT]:
		_advance_guard(delta)
	elif _rejoining:
		_advance_rejoin(delta)
	else:
		_sample_leader()
		_follow_trail(delta)
	if not velocity.is_zero_approx():
		_facing = velocity.normalized()
	_strike_flash = maxf(0.0, _strike_flash - delta)
	_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	_scan_remaining = maxf(0.0, _scan_remaining - delta)
	_prune_interceptions()
	if not _battle_active():
		release_interceptions()
		_cancel_strike()
		queue_redraw()
		return
	if not can_intercept():
		release_interceptions()
	elif _scan_remaining <= 0.0:
		_scan_remaining = INTERCEPT_SCAN_INTERVAL
		_scan_interceptions()
	if is_winding_up:
		_advance_strike(delta)
	elif _melee_cooldown <= 0.0:
		_select_melee_target()
		if melee_target != null:
			_facing = global_position.direction_to(melee_target.global_position)
			_windup_remaining = maxf(0.01, melee_windup)
	queue_redraw()


func _exit_tree() -> void:
	release_interceptions()


## Binding starts the unit's orders; map rebinding remains the inherited H-safe API.
func bind(leader: CharacterBody2D, wave: WaveManager, session: GameSession,
		slot: int) -> void:
	if is_instance_valid(_battle_session) \
			and _battle_session.phase_changed.is_connected(_on_session_phase_changed):
		_battle_session.phase_changed.disconnect(_on_session_phase_changed)
	release_interceptions()
	_battle_wave = wave
	_battle_session = session
	super.bind(leader, wave, session, slot)
	if is_instance_valid(session):
		session.phase_changed.connect(_on_session_phase_changed)


func command_follow() -> bool:
	if not super.command_follow():
		return false
	release_interceptions()
	_cancel_strike()
	return true


func command_guard(point: Vector2) -> bool:
	if not super.command_guard(point):
		return false
	release_interceptions()
	_cancel_strike()
	return true


func command_escort(point: Vector2) -> bool:
	if not super.command_escort(point):
		return false
	release_interceptions()
	_cancel_strike()
	return true


func reset_following() -> void:
	release_interceptions()
	_cancel_strike()
	super.reset_following()


## Infantry never fire the inherited bow, including through generic attack input.
func attack_at(_world_position: Vector2) -> bool:
	return false


func take_damage(amount: int) -> bool:
	var accepted := super.take_damage(amount)
	if is_dead:
		release_interceptions()
		_cancel_strike()
	return accepted


## A raised shield reduces a frontal 120-degree melee hit by forty percent.
## Unattributed damage, attacks from behind and moving infantry take full damage.
func take_melee_damage(amount: int, attacker: Node2D) -> bool:
	var applied := amount
	if amount > 0 and can_intercept() and is_instance_valid(attacker):
		var direction := global_position.direction_to(attacker.global_position)
		if direction.is_zero_approx() or _facing.dot(direction) >= 0.5:
			applied = maxi(1, ceili(float(amount) * 0.6))
	return take_damage(applied)


## Only a living shield holding its exact guard point can claim an enemy.
func can_intercept() -> bool:
	return unit_kind == "shield" and _battle_active() \
		and has_reached_guard_position \
		and global_position.distance_to(guard_position) <= 1.0


## Existing assignments may keep their slot; new claims require free capacity.
func can_intercept_enemy(enemy: Node2D) -> bool:
	if not can_intercept() or not _enemy_alive(enemy) \
			or global_position.distance_to(enemy.global_position) > maxf(0.0, intercept_range) \
			or not _melee_line_clear(enemy):
		return false
	return _intercepted.has(enemy) or current_intercept_count < intercept_capacity


## Enemy.bind_interceptor calls this synchronously before saving its own owner.
func try_acquire_interception(enemy: Node2D) -> bool:
	_prune_interceptions()
	if not can_intercept_enemy(enemy):
		return false
	if not _intercepted.has(enemy):
		if _intercepted.is_empty():
			_facing = global_position.direction_to(enemy.global_position)
		_intercepted.append(enemy)
	queue_redraw()
	return true


## An enemy releases its slot on death, departure or explicit disengagement.
func unregister_intercepted_enemy(enemy: Node2D) -> void:
	_intercepted.erase(enemy)
	queue_redraw()


func release_interceptions() -> void:
	var previous := _intercepted.duplicate()
	_intercepted.clear()
	for enemy in previous:
		if is_instance_valid(enemy) and enemy.has_method("release_interceptor"):
			enemy.release_interceptor(self)
	queue_redraw()


func get_combat_status() -> String:
	if is_dead:
		return "已阵亡"
	if is_winding_up:
		return "举牌出刀" if unit_kind == "shield" else "架枪蓄力"
	if _melee_cooldown > 0.0:
		return "近战收势"
	if has_reached_guard_position:
		return "举牌拦截 %d/%d" % [current_intercept_count, intercept_capacity] \
			if unit_kind == "shield" else "架枪驻守"
	if _order_mode == OrderMode.GUARD:
		return "前往驻地" if not is_order_blocked else "通路受阻"
	return "随队行进"


func _sync_weapon_activity() -> void:
	if is_instance_valid(_combat):
		_combat.set_simulation_enabled(false)


func _battle_active() -> bool:
	return _simulation_enabled and not is_dead \
		and is_instance_valid(_battle_session) \
		and _battle_session.phase == GameSession.Phase.NIGHT \
		and is_instance_valid(_battle_wave)


func _enemy_alive(enemy: Node2D) -> bool:
	return is_instance_valid(enemy) and enemy is RouteEnemy \
		and not enemy.is_queued_for_deletion() and not enemy.is_dead


func _melee_line_clear(enemy: Node2D) -> bool:
	return NAVIGATION.segment_clear(_navigation_map, global_position,
		enemy.global_position, 0.5, _gates, _obstacles)


func _prune_interceptions() -> void:
	for enemy in _intercepted.duplicate():
		if not _enemy_alive(enemy):
			_intercepted.erase(enemy)
		elif not enemy.has_method("get_interceptor") or enemy.get_interceptor() != self:
			_intercepted.erase(enemy)


func _scan_interceptions() -> void:
	var candidates: Array[RouteEnemy] = _battle_wave.get_enemies()
	candidates.sort_custom(func(a: RouteEnemy, b: RouteEnemy) -> bool:
		return global_position.distance_squared_to(a.global_position) \
			< global_position.distance_squared_to(b.global_position))
	for enemy in candidates:
		if current_intercept_count >= intercept_capacity:
			return
		if can_intercept_enemy(enemy) and enemy.has_method("bind_interceptor"):
			enemy.bind_interceptor(self)


func _can_strike(enemy: RouteEnemy) -> bool:
	return _battle_active() and _enemy_alive(enemy) \
		and global_position.distance_to(enemy.global_position) <= maxf(0.0, melee_range) \
		and _melee_line_clear(enemy)


func _select_melee_target() -> void:
	_melee_target = null
	var closest := INF
	for enemy in _battle_wave.get_enemies():
		if not _can_strike(enemy):
			continue
		var distance := global_position.distance_squared_to(enemy.global_position)
		if distance < closest:
			closest = distance
			_melee_target = enemy


func _advance_strike(delta: float) -> void:
	var enemy := melee_target
	if not _can_strike(enemy):
		_cancel_strike()
		return
	_windup_remaining = maxf(0.0, _windup_remaining - delta)
	if _windup_remaining > 0.0:
		return
	_melee_target = null
	_melee_cooldown = maxf(0.01, melee_interval - melee_windup)
	_strike_flash = STRIKE_FLASH_DURATION
	enemy.take_damage(melee_damage)


func _cancel_strike() -> void:
	_windup_remaining = 0.0
	_melee_target = null


func _on_session_phase_changed(phase: int, _day: int) -> void:
	if phase != GameSession.Phase.NIGHT:
		release_interceptions()
		_cancel_strike()


func _draw() -> void:
	var accent := Color("76c4ae") if unit_kind == "shield" else Color("78d6e2")
	var fill := Color("377b70") if unit_kind == "shield" else Color("348c9b")
	if is_dead:
		fill = Color("606d68")
		accent = Color("8c9990")
	elif _hit_flash > 0.0:
		fill = Color("fff0c8")
	draw_circle(Vector2(0, 4), 12.0, Color(0, 0, 0, 0.28))
	draw_circle(Vector2.ZERO, 10.0, fill)
	draw_circle(Vector2.ZERO, 11.0, accent, false, 1.8)
	var angle := _facing.angle()
	if unit_kind == "shield":
		var shield := PackedVector2Array([Vector2(10, -12), Vector2(15, -10),
			Vector2(15, 10), Vector2(10, 12)])
		for index in range(shield.size()):
			shield[index] = shield[index].rotated(angle)
		draw_colored_polygon(shield, Color("ba9d68"))
		draw_polyline(PackedVector2Array([shield[0], shield[1], shield[2],
			shield[3], shield[0]]), Color("e8d6a3"), 1.6)
		draw_line(Vector2(4, 9).rotated(angle), Vector2(23, 9).rotated(angle),
			Color("f2e6cb"), 2.0)
	else:
		var extension := -5.0 if is_winding_up else 4.0 if _strike_flash > 0.0 else 0.0
		draw_line(Vector2(-14, 3).rotated(angle),
			Vector2(44 + extension, 3).rotated(angle), Color("ac8457"), 3.0)
		draw_colored_polygon(PackedVector2Array([
			Vector2(42 + extension, 0).rotated(angle),
			Vector2(58 + extension, 3).rotated(angle),
			Vector2(42 + extension, 6).rotated(angle)]), Color("e5fbf8"))
	if is_winding_up:
		draw_arc(Vector2.ZERO, melee_range * 0.65, angle - 0.5, angle + 0.5,
			18, Color("ead584"), 2.3)
	elif _strike_flash > 0.0:
		draw_line(_facing * 13.0, _facing * melee_range,
			Color(0.88, 1.0, 0.94, _strike_flash / STRIKE_FLASH_DURATION), 4.0)
	if _order_mode == OrderMode.GUARD:
		draw_rect(Rect2(-16, -16, 32, 32), Color("e9d59a"), false, 1.3)
	elif _order_mode == OrderMode.ESCORT:
		draw_arc(Vector2.ZERO, 17.0, 0, TAU, 24, Color("9bd8bf"), 1.5)
	if unit_kind == "shield" and current_intercept_count > 0:
		for index in range(current_intercept_count):
			draw_circle(Vector2(-4 + index * 8, -23), 2.5, Color("f2d997"))
	draw_rect(Rect2(-13, 18, 26, 3), Color("273b35"))
	draw_rect(Rect2(-13, 18, 26.0 * health / maxi(1, max_health), 3), accent)
