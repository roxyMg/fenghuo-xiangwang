class_name AssaultCarrier
extends RouteEnemy
## The equipment is the sole target until Wave atomically resolves the whole squad.

signal squad_released(carrier: RouteEnemy, reason: String)

const NAVIGATION = preload("res://scripts/systems/tactical_navigation.gd")
const ART_PATHS := {"boat": "res://assets/art/enemies/boat_transport.png",
	"ladder": "res://assets/art/enemies/ladder_transport.png"}
const ART_SIZES := {"boat": Vector2(80, 44), "ladder": Vector2(78, 38)}
const ART_CONTENT_REGIONS := {"boat": Rect2(200, 107, 1346, 757),
	"ladder": Rect2(91, 243, 1689, 383)}
const BOAT_ART_FORWARD_DEGREES: float = -25.0
const PAINTED_ART_ROOT := "res://assets/art/enemies/yongchang_assault_01/"
const PAINTED_ART_KEYS: Array[String] = ["boat_right", "boat_left", "boat_deploy_right",
	"boat_deploy_left", "ladder_right", "ladder_left", "ladder_down", "ladder_up", "deployed_ladder"]
const LAND_CLEARANCE: float = 10.0
const OBSTACLE_DAMAGE: int = 8
const OBSTACLE_REACH: float = 32.0
const OBSTACLE_WINDUP: float = 0.35
const OBSTACLE_INTERVAL: float = 1.0
const RELEASE_RETRY_INTERVAL: float = 0.25

var carrier_kind: String:
	get:
		return _carrier_kind
var enemy_kind: String:
	get:
		return "boat_transport" if _carrier_kind == "boat" else "ladder_transport"
var display_name: String:
	get:
		return "舟载登陆队" if _carrier_kind == "boat" else "携梯小组"
var body_color: Color:
	get:
		return Color("9a8055") if _carrier_kind == "boat" else Color("a18a60")
var attack_phase: String:
	get:
		return _phase
var has_released: bool:
	get:
		return _release_emitted
var passenger_count: int:
	get:
		return _passenger_kinds.size()
var deployment_progress: float:
	get:
		return 0.0 if _phase == "moving" else \
			clampf(1.0 - _deploy_remaining / maxf(0.001, _deploy_duration), 0.0, 1.0)

var _carrier_kind: String = "boat"
var _passenger_kinds: Array[String] = []
var _configured: bool = false
var _release_emitted: bool = false
var _phase: String = "moving"
var _deploy_duration: float = 1.6
var _deploy_remaining: float = 1.6
var _facing := Vector2.RIGHT
var _navigation_map: Node2D
var _target_provider: Node
var _texture: Texture2D
var _texture_region := Rect2()
var _motion_blocked: bool = false
var _obstacle_windup: float = 0.0
var _obstacle_cooldown: float = 0.0
var _deployment_blocked: bool = false
var _release_retry_remaining: float = 0.0
var _deployment_span := PackedVector2Array()
var _painted_art: Dictionary = {}


func _init() -> void:
	max_health = 72
	speed = 52.0
	core_damage = 0


func _ready() -> void:
	super._ready()
	z_index = 12
	_load_art()


func _physics_process(delta: float) -> void:
	if not _simulation_enabled or not _configured or _release_emitted \
			or delta <= 0.0 or not is_instance_valid(_core) or _core.is_destroyed:
		return
	_hit_flash = maxf(0.0, _hit_flash - delta)
	_obstacle_cooldown = maxf(0.0, _obstacle_cooldown - delta)
	_release_retry_remaining = maxf(0.0, _release_retry_remaining - delta)
	if _phase == "moving":
		if _attack_obstacle(delta):
			queue_redraw()
			return
		_advance_transport(maxf(0.0, speed) * delta)
		if _motion_blocked:
			_attack_obstacle(0.0)
		if _has_reached_endpoint:
			_phase = "deploying"
			_deploy_remaining = _deploy_duration
			# Keep a distinct equipment-only deployment frame, even for large deltas.
			queue_redraw()
			return
	elif _phase == "deploying":
		_deploy_remaining = maxf(0.0, _deploy_remaining - delta)
		if _deploy_remaining <= 0.0 and _release_retry_remaining <= 0.0:
			_release_squad("landed" if _carrier_kind == "boat" else "climbed")
	queue_redraw()


## A route-only request cannot silently discard the equipment's squad preset.
func configure(_route: Path2D, _refuge: RefugeCore) -> bool:
	return false


## Points are copied in global world coordinates. Invalid requests change nothing.
## Configure before applying any per-run developer health override.
func configure_assault(transport_path: PackedVector2Array, core: RefugeCore,
		definition: AssaultSquadDefinition) -> bool:
	if not is_instance_valid(core) or core.is_destroyed \
			or definition == null or not definition.is_valid():
		return false
	var points := PackedVector2Array()
	var length := 0.0
	for point in transport_path:
		if not point.is_finite():
			return false
		if not points.is_empty():
			var distance := points[-1].distance_to(point)
			if distance <= 0.001:
				continue
			length += distance
		points.append(point)
	if points.size() < 2 or length <= 0.001:
		return false
	_points = points
	_route_length = length
	_core = core
	_carrier_kind = definition.carrier_kind
	_passenger_kinds = definition.passenger_kinds.duplicate()
	max_health = definition.max_health
	speed = definition.speed
	_health = max_health
	_is_dead = false
	_progress = 0.0
	_next_point = 1
	_has_reached_endpoint = false
	_can_attack_core = false
	_attack_timer = 0.0
	_hit_flash = 0.0
	_blocking_gate = null
	_blocking_barricade = null
	_deploy_duration = definition.deploy_duration
	_deploy_remaining = definition.deploy_duration
	_release_emitted = false
	_phase = "moving"
	_motion_blocked = false
	_obstacle_windup = 0.0
	_obstacle_cooldown = 0.0
	_deployment_blocked = false
	_release_retry_remaining = 0.0
	_deployment_span = PackedVector2Array()
	_configured = true
	_facing = (points[1] - points[0]).normalized()
	global_position = points[0]
	_load_art()
	queue_redraw()
	return true


## H replaces only these dependencies. It never refills equipment or squad state.
func bind_combat_context(map: Node2D, provider: Node) -> void:
	_navigation_map = map
	_target_provider = provider


func get_carrier_kind() -> String:
	return _carrier_kind


## Directional group art is presentation only; it does not create passenger actors.
func get_visual_direction() -> String:
	if _carrier_kind == "ladder" and absf(_facing.y) > absf(_facing.x):
		return "up" if _facing.y < 0.0 else "down"
	return "left" if _facing.x < 0.0 else "right"


## Non-six-person future presets retain the equipment/individual-dot fallback.
func get_visual_art_key() -> String:
	if passenger_count != 6:
		return ""
	var prefix := "boat_deploy" if _carrier_kind == "boat" and _phase == "deploying" else _carrier_kind
	var key := prefix + "_" + get_visual_direction()
	return key if _painted_art.has(key) else ""


func get_target_radius() -> float:
	return 24.0 if _carrier_kind == "boat" else 22.0


func allows_water_shots() -> bool:
	return _carrier_kind == "boat"


## Instance snapshot for atomic spawning; callers cannot edit the shared resource.
func get_passenger_kinds() -> Array[String]:
	return _passenger_kinds.duplicate()


func get_transport_points() -> PackedVector2Array:
	return _points.duplicate()


## Global endpoints identify the authored moat-and-wall span, never free walking.
func set_deployment_span(points: PackedVector2Array) -> void:
	if points.size() == 2 and points[0].is_finite() and points[1].is_finite():
		_deployment_span = points.duplicate()
	queue_redraw()


func get_deployment_span() -> PackedVector2Array:
	return _deployment_span.duplicate()


## Wave owns this temporary visual until all six exposed soldiers have crossed.
func make_deployed_ladder(points: PackedVector2Array) -> Sprite2D:
	if _carrier_kind != "ladder" or points.size() != 2:
		return null
	var texture: Texture2D = _painted_art.get("deployed_ladder", _texture)
	if texture == null:
		return null
	var region := Rect2(Vector2.ZERO, texture.get_size()) \
		if _painted_art.has("deployed_ladder") else _texture_region
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.region_enabled = true
	sprite.region_rect = region
	sprite.scale = Vector2(points[0].distance_to(points[1]) / region.size.x,
		28.0 / region.size.y)
	sprite.rotation = (points[1] - points[0]).angle()
	sprite.z_index = 11
	return sprite


func get_attack_description() -> String:
	if _carrier_kind == "boat":
		return "舟上%d人只共享船体耐久；抵岸后展开，水上击沉则乘员全部溺亡。" % passenger_count
	return "携梯%d人只共享梯具耐久；架梯后跨壕攀墙，击破梯具则散开走城门。" % passenger_count


func get_combat_status() -> String:
	if _phase == "broken":
		return "舟体破损" if _carrier_kind == "boat" else "梯具破损"
	if _phase == "released":
		return "已登岸展开" if _carrier_kind == "boat" else "已攀城展开"
	if _phase == "deploying":
		if _deployment_blocked:
			return "登岸点受阻，等待空位" if _carrier_kind == "boat" else "攀城落点受阻，等待空位"
		return "靠岸展开" if _carrier_kind == "boat" else "架梯攀城"
	if _current_obstacle() != null:
		return "携梯破障蓄势" if _obstacle_windup > 0.0 else "携梯破障"
	if _motion_blocked:
		return "前路受阻，等待通路"
	return "舟载航行" if _carrier_kind == "boat" else "合力携梯"


## Damage has no passenger targets or overflow. Wave resolves this signal first.
## In particular, a destroyed carrier does not emit the ordinary enemy death signal.
func take_damage(amount: int) -> bool:
	if amount <= 0 or not _simulation_enabled or not _configured or _release_emitted or _is_dead:
		return false
	_health = maxi(0, _health - amount)
	_hit_flash = 0.12
	if _health == 0:
		_is_dead = true
		health_changed.emit(_health, max_health)
		_spawn_break_effect()
		_release_squad("destroyed")
	else:
		health_changed.emit(_health, max_health)
	queue_redraw()
	return true


func _release_squad(reason: String) -> void:
	if _release_emitted:
		return
	if reason != "destroyed" and is_instance_valid(_target_provider) \
			and _target_provider.has_method("can_release_carrier") \
			and not bool(_target_provider.call("can_release_carrier", self, reason)):
		_deployment_blocked = true
		_release_retry_remaining = RELEASE_RETRY_INTERVAL
		return
	_release_emitted = true
	_deployment_blocked = false
	_phase = "broken" if reason == "destroyed" else "released"
	# Set every one-time flag before observers spawn units or remove this actor.
	# Wave removes the carrier only after its passengers/drown count are committed.
	squad_released.emit(self, reason)
	queue_redraw()


func _spawn_break_effect() -> void:
	if not is_inside_tree() or get_parent() == null:
		return
	# A short wooden splinter effect lives beyond Wave's atomic carrier removal.
	# There is no gunpowder/fire blast and it owns no gameplay or passenger state.
	var fragments := CPUParticles2D.new()
	fragments.name = "CarrierWoodFragments"
	fragments.amount = 12
	fragments.lifetime = 0.45
	fragments.one_shot = true
	fragments.explosiveness = 1.0
	fragments.direction = Vector2.UP
	fragments.spread = 180.0
	fragments.gravity = Vector2(0, 40)
	fragments.initial_velocity_min = 22.0
	fragments.initial_velocity_max = 45.0
	fragments.scale_amount_min = 1.1
	fragments.scale_amount_max = 2.8
	fragments.color = Color("a08b63")
	fragments.emitting = false
	fragments.finished.connect(fragments.queue_free)
	get_parent().add_child(fragments)
	fragments.global_position = global_position
	fragments.emitting = true


func _advance_transport(distance: float) -> void:
	_motion_blocked = false
	while distance > 0.001 and _next_point < _points.size():
		var target := _points[_next_point]
		var remaining := global_position.distance_to(target)
		if remaining <= 0.001:
			_next_point += 1
			continue
		var movement := minf(distance, remaining)
		var desired := global_position.move_toward(target, movement)
		# Water routes are authored separately. Equipment on land obeys the same
		# walls, closed doors and paid obstacles as the existing melee actors.
		if _carrier_kind == "ladder" and not _land_segment_clear(global_position, desired):
			_motion_blocked = true
			_stop_at_structure(desired)
			return
		_facing = global_position.direction_to(target)
		global_position = desired
		_progress += movement
		distance -= movement
		if movement >= remaining - 0.001:
			_next_point += 1
	if _next_point >= _points.size():
		_progress = _route_length
		_has_reached_endpoint = true


func _land_segment_clear(start: Vector2, end: Vector2) -> bool:
	if is_instance_valid(_navigation_map):
		return NAVIGATION.segment_clear(_navigation_map, start, end, LAND_CLEARANCE,
			_gate_manager, _build_manager)
	if is_instance_valid(_gate_manager) \
			and _gate_manager.get_blocking_gate(start, end) != null:
		return false
	return not is_instance_valid(_build_manager) \
		or _build_manager.get_blocking_barricade(start, end, LAND_CLEARANCE) == null


func _stop_at_structure(desired: Vector2) -> void:
	var gate: GateController
	var wood: Barricade
	var gate_fraction := INF
	var wood_fraction := INF
	if is_instance_valid(_gate_manager):
		gate = _gate_manager.get_blocking_gate(global_position, desired)
		if gate != null:
			gate_fraction = gate.segment_hit_fraction(global_position, desired, LAND_CLEARANCE)
	if is_instance_valid(_build_manager):
		wood = _build_manager.get_blocking_barricade(global_position, desired, LAND_CLEARANCE)
		if wood != null:
			wood_fraction = wood.segment_hit_fraction(global_position, desired, LAND_CLEARANCE)
	if gate == null and wood == null:
		return
	var fraction := clampf(minf(gate_fraction, wood_fraction) - 0.001, 0.0, 1.0)
	var stopped := global_position.lerp(desired, fraction)
	# Another wall or water section may stand before the queried paid obstacle.
	if not _land_segment_clear(global_position, stopped):
		return
	_progress += global_position.distance_to(stopped)
	if not global_position.is_equal_approx(stopped):
		_facing = global_position.direction_to(stopped)
	global_position = stopped
	_blocking_gate = gate if gate_fraction <= wood_fraction else null
	_blocking_barricade = wood if wood_fraction < gate_fraction else null


func _current_obstacle() -> Node2D:
	if is_instance_valid(_blocking_barricade) and _blocking_barricade.is_blocking:
		return _blocking_barricade
	if is_instance_valid(_blocking_gate) and _blocking_gate.is_blocking:
		return _blocking_gate
	return null


## Carriers may break the equipment directly obstructing their route, not soldiers.
func _attack_obstacle(delta: float) -> bool:
	var target := _current_obstacle()
	if _carrier_kind != "ladder" or target == null or target.is_queued_for_deletion():
		_obstacle_windup = 0.0
		_blocking_gate = null
		_blocking_barricade = null
		return false
	var fraction: float = target.segment_hit_fraction(global_position, target.global_position)
	var point := global_position.lerp(target.global_position, clampf(fraction, 0.0, 1.0)) \
		if fraction >= 0.0 else target.global_position
	if global_position.distance_to(point) > OBSTACLE_REACH:
		_obstacle_windup = 0.0
		return false
	_motion_blocked = true
	if not _obstacle_line_clear(target, point):
		_obstacle_windup = 0.0
		return true
	_facing = global_position.direction_to(point)
	if _obstacle_windup > 0.0:
		_obstacle_windup = maxf(0.0, _obstacle_windup - delta)
		if _obstacle_windup <= 0.0:
			_obstacle_cooldown = OBSTACLE_INTERVAL - OBSTACLE_WINDUP
			target.take_damage(OBSTACLE_DAMAGE)
	elif _obstacle_cooldown <= 0.0:
		_obstacle_windup = OBSTACLE_WINDUP
	return true


func _obstacle_line_clear(target: Node2D, point: Vector2) -> bool:
	if not is_instance_valid(_navigation_map):
		return true
	var excluded: Array[RID] = []
	if target is CollisionObject2D:
		excluded.append(target.get_rid())
	var body := target.get_node_or_null("WoodenObstacle") as CollisionObject2D
	if body != null:
		excluded.append(body.get_rid())
	var ray := PhysicsRayQueryParameters2D.create(global_position, point, 1, excluded)
	return _navigation_map.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func _load_art() -> void:
	_painted_art.clear()
	for key in PAINTED_ART_KEYS:
		var painted_path := PAINTED_ART_ROOT + key + ".png"
		if ResourceLoader.exists(painted_path):
			var painted_texture := load(painted_path) as Texture2D
			if painted_texture != null:
				_painted_art[key] = painted_texture
	_texture = null
	_texture_region = Rect2()
	var path: String = ART_PATHS[_carrier_kind]
	if not ResourceLoader.exists(path):
		return
	_texture = load(path) as Texture2D
	if _texture == null:
		return
	var bitmap := _texture.get_image()
	if bitmap != null:
		_texture_region = Rect2(bitmap.get_used_rect())
	# Generated alpha may contain faint noise outside the visible painted object.
	# These renderer-only regions were measured at alpha >= 32; source PNGs stay intact.
	var painted: Rect2 = ART_CONTENT_REGIONS[_carrier_kind]
	if Rect2(Vector2.ZERO, _texture.get_size()).encloses(painted):
		_texture_region = painted
	if not _texture_region.has_area():
		_texture_region = Rect2(Vector2.ZERO, _texture.get_size())


func _draw() -> void:
	var facing_angle := _facing.angle()
	var painted_group := _draw_painted_group()
	if not painted_group and _texture != null and _texture_region.has_area():
		var maximum: Vector2 = ART_SIZES[_carrier_kind]
		var ratio := minf(maximum.x / _texture_region.size.x,
			maximum.y / _texture_region.size.y)
		var size := _texture_region.size * ratio
		var art_angle := deg_to_rad(BOAT_ART_FORWARD_DEGREES) \
			if _carrier_kind == "boat" else 0.0
		draw_set_transform(Vector2.ZERO, facing_angle - art_angle)
		if _carrier_kind == "ladder" and _phase == "deploying" and _deployment_span.size() == 2:
			size = Vector2(_deployment_span[0].distance_to(_deployment_span[1]), 28)
			draw_set_transform(to_local((_deployment_span[0] + _deployment_span[1]) * 0.5),
				(_deployment_span[1] - _deployment_span[0]).angle())
		var tint := Color("ffe8d0") if _hit_flash > 0.0 else Color.WHITE
		draw_texture_rect_region(_texture, Rect2(-size * 0.5, size), _texture_region, tint)
	elif not painted_group:
		draw_set_transform(Vector2.ZERO, facing_angle)
		_draw_equipment_placeholder()
	if not painted_group:
		draw_set_transform(Vector2.ZERO, facing_angle)
		_draw_passengers()
	draw_set_transform(Vector2.ZERO)
	var width := 56.0
	draw_rect(Rect2(-width * 0.5, -32, width, 4), Color("463c2e"))
	draw_rect(Rect2(-width * 0.5, -32, width * health / maxi(1, max_health), 4),
		Color("dfc692") if _hit_flash <= 0.0 else Color("fff0cf"))
	if _phase == "deploying":
		draw_arc(Vector2.ZERO, 28, -PI * 0.5,
			-PI * 0.5 + TAU * deployment_progress, 32, Color("d2be80"), 2.0)
	if _motion_blocked:
		draw_line(Vector2(-4, -39), Vector2(4, -39), Color("e2a287"), 2.0)
	if _obstacle_windup > 0.0:
		draw_arc(Vector2.ZERO, 26, facing_angle - 0.7, facing_angle + 0.7, 20,
			Color("e5c381"), 2.0)


func _draw_painted_group() -> bool:
	var key := get_visual_art_key()
	if key.is_empty():
		return false
	var texture: Texture2D = _painted_art[key]
	var upright := get_visual_direction() in ["up", "down"]
	var maximum := Vector2(40, 84) if _carrier_kind == "ladder" and upright else Vector2(84, 38)
	if _carrier_kind == "boat":
		maximum = ART_SIZES["boat"]
	var texture_size := texture.get_size()
	var ratio := minf(maximum.x / texture_size.x, maximum.y / texture_size.y)
	var size := texture_size * ratio
	var tint := Color("ffe8d0") if _hit_flash > 0.0 else Color.WHITE
	var art_angle := 0.0
	var bob := sin(_progress * 0.12) * 0.35 if _phase == "moving" else 0.0
	if _carrier_kind == "boat":
		art_angle = _facing.angle() - (PI if get_visual_direction() == "left" else 0.0)
	elif _phase == "deploying":
		tint.a = 1.0 - deployment_progress
	draw_set_transform(Vector2(0, bob), art_angle)
	draw_texture_rect(texture, Rect2(-size * 0.5, size), false, tint)
	if _carrier_kind == "ladder" and _phase == "deploying" \
			and _deployment_span.size() == 2 and _painted_art.has("deployed_ladder"):
		var wood: Texture2D = _painted_art["deployed_ladder"]
		var span_size := Vector2(_deployment_span[0].distance_to(_deployment_span[1]), 28)
		draw_set_transform(to_local((_deployment_span[0] + _deployment_span[1]) * 0.5),
			(_deployment_span[1] - _deployment_span[0]).angle())
		tint.a = deployment_progress
		draw_texture_rect(wood, Rect2(-span_size * 0.5, span_size), false, tint)
	return true


func _draw_passengers() -> void:
	# These are only visual occupants; no Node/health/collision target exists here.
	var columns := maxi(1, ceili(float(passenger_count) / 2.0))
	for index in passenger_count:
		var column := index / 2
		var along := lerpf(-20.0, 19.0, float(column) / maxf(1.0, columns - 1.0))
		var point := Vector2(along, -9 if index % 2 == 0 else 9)
		draw_circle(point + Vector2(-1, 2), 3.0, Color("775346"))
		draw_circle(point, 2.2, Color("baa184"))


func _draw_equipment_placeholder() -> void:
	# The optional fallback keeps headless rules usable before artwork is imported.
	var wood := Color("92744e") if _hit_flash <= 0.0 else Color("e2bb88")
	if _carrier_kind == "boat":
		draw_colored_polygon(PackedVector2Array([Vector2(-37,-9),Vector2(-24,-18),
			Vector2(24,-15),Vector2(40,0),Vector2(24,15),Vector2(-24,18),
			Vector2(-37,9)]),Color("594b3a"))
		for y in [-9,0,9]:
			draw_line(Vector2(-27,y),Vector2(27,y),wood,5)
	else:
		draw_line(Vector2(-38,-9),Vector2(38,-9),wood,4)
		draw_line(Vector2(-38,9),Vector2(38,9),wood,4)
		for x in range(-31,37,10):
			draw_line(Vector2(x,-9),Vector2(x,9),Color("ba9f71"),3)
