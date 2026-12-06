class_name DefenseBuilding
extends Node2D
## A light arrow emplacement or signal relay; runtime state belongs to this instance.

signal destroyed(building: DefenseBuilding)

# The source crops and display sizes match the confirmed east-gate art trial.
# Display rectangles are relative to the logical footprint's centre.
const DEPLOYABLE_ART := {
	"arrow": [
		preload("res://assets/art/buildings/yongchang_deployables_01/arrow_tower.png"),
		Rect2(191, 221, 637, 1074), Rect2(-24.48, -69.62, 48.96, 82.62)],
	"signal": [
		preload("res://assets/art/buildings/yongchang_deployables_01/signal_tower_detailed.png"),
		Rect2(264, 203, 554, 1026), Rect2(-15, -40, 31, 53)],
	"barricade": [
		preload("res://assets/art/buildings/yongchang_deployables_01/barricade.png"),
		Rect2(266, 274, 1164, 425), Rect2(-34, -12, 68, 25)],
	"barracks": [
		preload("res://assets/art/buildings/yongchang_deployables_01/barracks_training_ground.png"),
		Rect2(351, 253, 780, 506), Rect2(-41, -26, 82, 53)],
}

@export_enum("arrow", "signal", "tiger", "barricade", "barracks") var tower_kind: String = "arrow"
@export var max_health: int = 60
@export var attack_range: float = DefenseRules.ARROW_RANGE
@export var attack_interval: float = 1.0
@export var damage: int = 4

var grid_cell := Vector2i.ZERO
## North-west anchor and grid size are separate from the visual/physical centre.
var footprint_size := Vector2i.ONE
var is_connected: bool = false
var health: int = 60
var network_role: String:
	get:
		if tower_kind in ["barricade", "barracks"]:
			return "none"
		return "terminal" if tower_kind in ["arrow", "tiger"] else "relay"
var is_operational: bool:
	get:
		return health > 0
var effective_range: float:
	get:
		return attack_range * (1.0 if is_connected else 0.5)
var effective_interval: float:
	get:
		return attack_interval / (1.0 if is_connected else 0.3)

var _wave: WaveManager
var _session: GameSession
var _cooldown: float = 0.0
var _trace_time: float = 0.0
var _trace_end := Vector2.ZERO
var _simulation_enabled: bool = true


func _ready() -> void:
	health = max_health
	# Fixed wall garrisons keep their authored layer; deployable arrows sit behind
	# other player buildings, above the terrain, without changing their footprint.
	z_index = 6 if tower_kind == "arrow" and not self is PlatformBattery else 7
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _physics_process(delta: float) -> void:
	if not _simulation_enabled:
		return
	_trace_time = maxf(0.0, _trace_time - delta)
	queue_redraw()
	if not is_operational or tower_kind != "arrow" or not is_instance_valid(_session):
		return
	if _session.phase != GameSession.Phase.NIGHT or not is_instance_valid(_wave):
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown > 0.0:
		return
	var target := get_attack_target()
	if target != null:
		_trace_end = to_local(target.global_position)
		_trace_time = 0.13
		_cooldown = effective_interval
		target.take_damage(damage)


func bind(wave: WaveManager, session: GameSession) -> void:
	_wave = wave
	_session = session


## Focus changes priority only. Each weapon keeps its own range and visibility rules.
## If no focused target is legal, the nearest ordinary target remains available.
func get_attack_target() -> RouteEnemy:
	if not is_instance_valid(_wave):
		return null
	for enemy in _wave.get_focus_targets(global_position, effective_range):
		if _is_legal_target(enemy):
			return enemy
	var target: RouteEnemy = null
	var nearest := INF
	var best_priority := 2147483647
	for enemy in _wave.get_enemies():
		if not _is_legal_target(enemy):
			continue
		var distance := global_position.distance_to(enemy.global_position)
		var priority := 0 if tower_kind == "arrow" and not self is PlatformBattery \
			and enemy is RangedRaider else 1
		if priority < best_priority or (priority == best_priority and distance <= nearest):
			best_priority = priority
			nearest = distance
			target = enemy
	return target


func _is_legal_target(enemy: RouteEnemy) -> bool:
	return is_instance_valid(enemy) and not enemy.is_dead \
		and not enemy.is_queued_for_deletion() and _target_is_in_range(enemy) \
		and _target_is_visible(enemy)


## Existing wall emplacements retain their authored firing behavior. Ground weapons
## can override this without placing a ray origin inside a fixed stone wall.
func _target_is_visible(_enemy: RouteEnemy) -> bool:
	return true


## Snapshot of all reserved build cells, including the north-west anchor.
func get_occupied_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in maxi(1, footprint_size.y):
		for x in maxi(1, footprint_size.x):
			cells.append(grid_cell + Vector2i(x, y))
	return cells


func set_connected(value: bool) -> void:
	var previous_interval := effective_interval
	is_connected = value and is_operational
	# Preserve progress through the current shot when the network changes speed.
	_cooldown *= effective_interval / previous_interval
	queue_redraw()


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value


## Reject non-positive damage and repeated destruction without further signals.
func take_damage(amount: int) -> bool:
	if amount <= 0 or not is_operational:
		return false
	health = maxi(0, health - amount)
	if health == 0:
		is_connected = false
		destroyed.emit(self)
		queue_free()
	queue_redraw()
	return true


func restore_health() -> bool:
	if not is_operational or is_queued_for_deletion() or health >= max_health:
		return false
	health = max_health
	queue_redraw()
	return true


## Fixed emplacements override this to constrain targets to their firing cone.
func _target_is_in_range(enemy: RouteEnemy) -> bool:
	return global_position.distance_to(enemy.global_position) <= effective_range


func _draw() -> void:
	var art: Array = DEPLOYABLE_ART.get(tower_kind, [])
	if art.is_empty():
		_draw_prototype_art()
	else:
		_draw_deployable_art(art)
		_draw_deployable_status()
	_draw_attack_trace()


func _draw_deployable_art(art: Array) -> void:
	var tint := Color("e2e0db") if tower_kind == "signal" and not is_connected else Color.WHITE
	draw_texture_rect_region(art[0], art[2], art[1], tint)


func _draw_deployable_status() -> void:
	if network_role == "none":
		return
	var status_position := Vector2(0, 18)
	draw_circle(status_position, 3.5, Color("362d24"))
	draw_circle(status_position, 2.4, Color("8fdfa1") if is_connected else Color("d97767"))


func _draw_prototype_art() -> void:
	var accent := Color("e9ce84") if is_connected else Color("9b9b87")
	draw_circle(Vector2(0, 5), 17, Color(0, 0, 0, 0.25))
	draw_rect(Rect2(-13, -13, 26, 26), Color("634e39"))
	draw_rect(Rect2(-13, -13, 26, 26), accent, false, 2.0)
	if network_role == "relay":
		draw_line(Vector2(0, 8), Vector2(0, -21), accent, 3)
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -22), Vector2(13, -17), Vector2(0, -12)]), Color("dc9854"))
		draw_arc(Vector2(0, -20), 8, PI, TAU, 12, accent, 1.5)
		draw_circle(Vector2(17, -18), 3.0,
			Color("8fdfa1") if is_connected else Color("d97767"))
	else:
		draw_arc(Vector2.ZERO, 9, -PI * 0.65, PI * 0.65, 16, accent, 2.0)
		draw_line(Vector2(-4, -8), Vector2(-4, 8), accent, 1.0)
		draw_line(Vector2(-8, 0), Vector2(12, 0), accent, 2.0)


func _draw_attack_trace() -> void:
	if _trace_time > 0.0:
		draw_line(Vector2.ZERO, _trace_end, Color("ffdf8b"), 2.0)
