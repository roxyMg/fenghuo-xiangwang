class_name DayNightLighting
extends Node2D
## Presentation only: the existing session owns every phase and gameplay value.

const DAY_COLOR := Color.WHITE
const DUSK_COLOR := Color(0.91, 0.70, 0.48)
const NIGHT_COLOR := Color(0.34, 0.42, 0.59)
const DAWN_COLOR := Color(1.0, 0.94, 0.83)
const LIGHT_SELECTION_INTERVAL: float = 0.2
const ART_LAMP_ANCHORS: JSON = preload("res://data/art/building_lamp_anchors.json")

@export_range(0.1, 10.0, 0.1) var transition_seconds: float = 3.0
@export_range(0, 12, 1) var local_light_budget: int = 12
@export var village_lamps_enabled: bool = true

var night_amount: float:
	get:
		return _night_amount
var is_transitioning: bool:
	get:
		return _transition_active

var _session: GameSession
var _tint: CanvasModulate
var _level: YongchangGraybox
var _manager: BuildManager
var _core: RefugeCore
var _camera: Camera2D
var _visible_rect_provider: Callable
var _static_lamps: Array[Dictionary] = []
var _beacon_lamps: Dictionary = {}
var _simulation_enabled: bool = true
var _night_amount: float = 0.0
var _start_amount: float = 0.0
var _target_amount: float = 0.0
var _start_color := DAY_COLOR
var _target_color := DAY_COLOR
var _target_phase: int = GameSession.Phase.PREPARATION
var _transition_elapsed: float = 0.0
var _transition_active: bool = false
var _visual_clock: float = 0.0
var _selection_remaining: float = 0.0


func _exit_tree() -> void:
	_unbind()


func _process(delta: float) -> void:
	if not _simulation_enabled or not is_instance_valid(_session) \
			or _session.phase == GameSession.Phase.FINISHED or get_tree().paused \
			or delta <= 0.0 or not is_finite(delta):
		return
	_visual_clock += delta
	if _transition_active and is_instance_valid(_tint):
		_transition_elapsed = minf(_transition_elapsed + delta, maxf(0.1, transition_seconds))
		var progress := smoothstep(0.0, 1.0, _transition_elapsed / maxf(0.1, transition_seconds))
		if _target_phase == GameSession.Phase.NIGHT:
			_tint.color = _start_color.lerp(DUSK_COLOR, progress / 0.38) if progress < 0.38 \
				else DUSK_COLOR.lerp(_target_color, (progress - 0.38) / 0.62)
		else:
			_tint.color = _start_color.lerp(_target_color, progress)
		_night_amount = lerpf(_start_amount, _target_amount, progress)
		if _transition_elapsed >= maxf(0.1, transition_seconds):
			_tint.color = _target_color
			_night_amount = _target_amount
			_transition_active = false
	_apply_lamps()
	_selection_remaining -= delta
	if _selection_remaining <= 0.0:
		_selection_remaining = LIGHT_SELECTION_INTERVAL
		_select_local_lights()


## Initial binding matches the real phase immediately; later changes interpolate.
func bind(session: GameSession, tint: CanvasModulate, level: YongchangGraybox,
		manager: BuildManager, core: RefugeCore, camera: Camera2D = null,
		visible_rect_provider: Callable = Callable()) -> void:
	_unbind()
	_clear_lamps()
	_session = session
	_tint = tint
	_level = level
	_manager = manager
	_core = core
	_camera = camera
	_visible_rect_provider = visible_rect_provider
	_visual_clock = 0.0
	_selection_remaining = 0.0
	_target_phase = session.phase if is_instance_valid(session) else GameSession.Phase.PREPARATION
	_target_color = _color_for_phase(_target_phase)
	_night_amount = 1.0 if _target_phase == GameSession.Phase.NIGHT else 0.0
	_target_amount = _night_amount
	_start_amount = _night_amount
	_start_color = _target_color
	_transition_active = false
	if is_instance_valid(_tint):
		_tint.color = _target_color
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if is_instance_valid(_manager):
		_manager.network_changed.connect(_refresh_beacons)
	if is_instance_valid(_core):
		_core.destroyed.connect(_apply_lamps)
	_rebuild_lamps()


## H replaces geometry, not the phase transition or visual clock.
func set_level(level: YongchangGraybox) -> void:
	_level = level
	_rebuild_lamps()


func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	_apply_lamps()
	_select_local_lights()


func get_ambient_target() -> Color:
	return _target_color


func get_lamps() -> Array[BuildingLamp]:
	var result: Array[BuildingLamp] = []
	for record in _all_records():
		var lamp: BuildingLamp = record["lamp"]
		if is_instance_valid(lamp) and not lamp.is_queued_for_deletion():
			result.append(lamp)
	return result


func get_local_light_count() -> int:
	var count := 0
	for lamp in get_lamps():
		if lamp.point_light.enabled:
			count += 1
	return count


func _on_phase_changed(phase: int, _day: int) -> void:
	if phase == GameSession.Phase.FINISHED:
		_transition_active = false
		if is_instance_valid(_tint):
			_target_color = _tint.color
		return
	_target_phase = phase
	_start_color = _tint.color if is_instance_valid(_tint) else _target_color
	_start_amount = _night_amount
	_target_color = _color_for_phase(phase)
	_target_amount = 1.0 if phase == GameSession.Phase.NIGHT else 0.0
	_transition_elapsed = 0.0
	_transition_active = not _start_color.is_equal_approx(_target_color) \
		or not is_equal_approx(_start_amount, _target_amount)


func _color_for_phase(phase: int) -> Color:
	match phase:
		GameSession.Phase.NIGHT:
			return NIGHT_COLOR
		GameSession.Phase.DAWN:
			return DAWN_COLOR
	return DAY_COLOR


func _rebuild_lamps() -> void:
	_clear_lamps()
	if not is_instance_valid(_level) or _level.layout_kind != "compact":
		return
	var adopted_art := _add_confirmed_art_lamps()
	if not adopted_art and is_instance_valid(_core):
		_add_structure_lamps(_core.get_node_or_null("Structures"), _core, "refuge", 112.0)
		_add_static_lamp(_level.cell_to_world(_core.grid_cell), _core, "refuge", 104.0)
	if is_instance_valid(_manager):
		for battery in _manager.get_platform_batteries():
			_add_static_lamp(battery.global_position + Vector2(0, -6), battery, "platform", 76.0)
	if not adopted_art and village_lamps_enabled:
		var villages := _level.get_node_or_null("Villages")
		if villages != null:
			for village in villages.get_children():
				_add_structure_lamps(village.get_node_or_null("Structures"), village, "house", 78.0)
	_refresh_beacons()


## The adopted overlay contains six city homes and one courtyard home without nodes.
## Its immutable anchors also align relocated village houses with their actual facades.
func _add_confirmed_art_lamps() -> bool:
	var art := _level.get_node_or_null("ConfirmedMapArt/Buildings") as Sprite2D
	if art == null:
		return false
	var data: Variant = ART_LAMP_ANCHORS.data
	if not data is Dictionary or data.get("overlay", "") != art.texture.resource_path:
		return false
	for record: Dictionary in data.get("lamps", []):
		var group: String = record["group"]
		if group == "village" and not village_lamps_enabled:
			continue
		var source: Node = _core if group == "refuge" else _level
		if group == "village":
			var structure := _level.find_child(record["name"], true, false)
			if structure != null:
				source = structure
		var coordinates: Array = record["position"]
		var point := _level.to_global(Vector2(coordinates[0], coordinates[1]))
		var kind := "refuge" if group == "refuge" else "house"
		var lamp := _add_static_lamp(point, source, kind, 112.0 if group == "refuge" else 78.0)
		lamp.name = record["name"]
	return true


func _add_structure_lamps(folder: Node, source: Node, kind: String, radius: float) -> void:
	if folder == null:
		return
	for building in folder.get_children():
		if building.get_meta("kind", "") not in ["hall", "house", "shed"]:
			continue
		var footprint: Rect2 = building.get_meta("footprint", Rect2())
		if not footprint.has_area():
			continue
		var facing: Vector2 = building.get_meta("facing", Vector2.DOWN)
		var entry := footprint.get_center() + facing * footprint.size * 0.5 + facing * 3.0
		_add_static_lamp(_level.to_global(entry), source, kind, radius)


func _add_static_lamp(point: Vector2, source: Node, kind: String, radius: float) -> BuildingLamp:
	var lamp := BuildingLamp.new()
	add_child(lamp)
	lamp.configure(kind, radius, 0.65)
	lamp.global_position = point
	_static_lamps.append({"lamp":lamp, "source":source})
	return lamp


func _refresh_beacons() -> void:
	var active: Dictionary = {}
	if is_instance_valid(_manager) and is_instance_valid(_level) and _level.layout_kind == "compact":
		for building in _manager.get_buildings():
			if building.tower_kind != "signal" or not building.is_operational:
				continue
			var id := building.get_instance_id()
			active[id] = true
			if not _beacon_lamps.has(id):
				var new_lamp := BuildingLamp.new()
				add_child(new_lamp)
				new_lamp.configure("beacon", 108.0, 0.8, Vector2(0, 31))
				_beacon_lamps[id] = {"lamp":new_lamp, "source":building}
			var lamp: BuildingLamp = _beacon_lamps[id]["lamp"]
			lamp.global_position = building.global_position + Vector2(0, -31)
	for id in _beacon_lamps.keys():
		if not active.has(id):
			var lamp: BuildingLamp = _beacon_lamps[id]["lamp"]
			lamp.hide()
			lamp.queue_free()
			_beacon_lamps.erase(id)
	_apply_lamps()
	_select_local_lights()


func _all_records() -> Array[Dictionary]:
	var result: Array[Dictionary] = _static_lamps.duplicate()
	for record in _beacon_lamps.values():
		result.append(record)
	return result


func _source_is_live(source: Variant) -> bool:
	if not is_instance_valid(source) or source.is_queued_for_deletion():
		return false
	if source is DefenseBuilding or source is RefugeCore:
		return source.is_operational
	return true


func _apply_lamps() -> void:
	for record in _all_records():
		var lamp: BuildingLamp = record["lamp"]
		if is_instance_valid(lamp):
			var amount := _night_amount if _simulation_enabled and _source_is_live(record["source"]) else 0.0
			lamp.set_night_amount(amount, _visual_clock)


func _select_local_lights() -> void:
	var candidates: Array[BuildingLamp] = []
	var visible_rect := get_viewport_rect()
	if _visible_rect_provider.is_valid():
		visible_rect = _visible_rect_provider.call()
	var inverse := get_viewport().get_canvas_transform().affine_inverse()
	var world_rect := Rect2(inverse * visible_rect.position, Vector2.ZERO)
	world_rect = world_rect.expand(inverse * visible_rect.end)
	var center := world_rect.get_center()
	for lamp in get_lamps():
		lamp.set_local_light_active(false)
		if _simulation_enabled and lamp.night_amount > 0.001 \
				and world_rect.grow(lamp.light_radius).has_point(lamp.point_light.global_position):
			candidates.append(lamp)
	candidates.sort_custom(func(first: BuildingLamp, second: BuildingLamp) -> bool:
		return first.point_light.global_position.distance_squared_to(center) \
			< second.point_light.global_position.distance_squared_to(center))
	for index in range(mini(clampi(local_light_budget, 0, 12), candidates.size())):
		candidates[index].set_local_light_active(true)


func _clear_lamps() -> void:
	for lamp in get_lamps():
		lamp.hide()
		lamp.queue_free()
	_static_lamps.clear()
	_beacon_lamps.clear()


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	if is_instance_valid(_manager) and _manager.network_changed.is_connected(_refresh_beacons):
		_manager.network_changed.disconnect(_refresh_beacons)
	if is_instance_valid(_core) and _core.destroyed.is_connected(_apply_lamps):
		_core.destroyed.disconnect(_apply_lamps)
	_session = null
	_manager = null
	_core = null
