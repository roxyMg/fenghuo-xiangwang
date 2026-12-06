class_name ScoutIntel
extends Node
## Event-driven daytime route intelligence from connected exterior signal relays.

signal intel_changed

@export_range(32.0, 2048.0, 32.0) var reconnaissance_radius: float = 384.0

var _session: GameSession
var _level: YongchangGraybox
var _build_manager: BuildManager
var _simulation_enabled: bool = true
var _revealed_route_ids: Array[String] = []
var _relay_coverage: Dictionary = {}
var _wave_provider: Node


## Bind this run's existing systems; rebinding disconnects old event subscriptions.
func bind(session: GameSession, level: YongchangGraybox, manager: BuildManager) -> void:
	_unbind_dependencies()
	_session = session
	_level = level
	_build_manager = manager
	if is_instance_valid(_session):
		_session.phase_changed.connect(_on_phase_changed)
	if is_instance_valid(_build_manager):
		# Purchases, destruction and reconnection already emit one network update.
		_build_manager.network_changed.connect(rebuild)
	rebuild()


## Viewing another map never carries route references from the removed Level.
func set_level(level: YongchangGraybox) -> void:
	_level = level
	rebuild()


## Optional live schedule queries replace only night membership, never route geometry.
func bind_wave_provider(provider: Node) -> void:
	_unbind_wave_provider()
	_wave_provider = provider
	if is_instance_valid(_wave_provider) and _wave_provider.has_signal("schedule_changed"):
		_wave_provider.connect("schedule_changed", rebuild)
	rebuild()


## Reference inspection suspends intelligence display without moving any relay.
func set_simulation_enabled(enabled: bool) -> void:
	_simulation_enabled = enabled
	rebuild()


## A snapshot of full route IDs discovered for the actual current preparation day.
func get_revealed_route_ids() -> Array[String]:
	if not _can_scout():
		return []
	return _revealed_route_ids.duplicate()


func can_preview_route(route_id: String) -> bool:
	return _can_scout() and route_id in _revealed_route_ids


## Explain why this building can or cannot report intelligence; no graph scan here.
func get_relay_status(building: DefenseBuilding) -> String:
	var reason := _get_unavailable_reason(building)
	if not reason.is_empty():
		return reason
	var coverage: Array = _relay_coverage.get(building.get_instance_id(), [])
	if coverage.is_empty():
		return "未覆盖本夜敌军的城外接近路线"
	return "已探明本夜 %d 条进攻路线" % coverage.size()


## Recompute only after placement/network, phase, map or inspection-mode changes.
func rebuild() -> void:
	_revealed_route_ids.clear()
	_relay_coverage.clear()
	if _can_scout():
		var routes := _get_eligible_routes()
		for building in _build_manager.get_buildings():
			if not _get_unavailable_reason(building).is_empty():
				continue
			var covered: Array[String] = []
			for route in routes:
				if _relay_covers_route(building.global_position, route):
					var route_id := str(route.name)
					covered.append(route_id)
					if route_id not in _revealed_route_ids:
						_revealed_route_ids.append(route_id)
			_relay_coverage[building.get_instance_id()] = covered
	_revealed_route_ids.sort()
	intel_changed.emit()


func _can_scout() -> bool:
	return (
		_simulation_enabled and is_instance_valid(_session)
		and _session.phase == GameSession.Phase.PREPARATION
		and is_instance_valid(_level) and _level.layout_kind == "compact"
		and is_instance_valid(_build_manager)
	)


func _get_unavailable_reason(building: DefenseBuilding) -> String:
	if not is_instance_valid(building) or building.is_queued_for_deletion():
		return "信号塔不存在"
	if building.tower_kind != "signal":
		return "此设施不提供前沿侦察"
	if not _simulation_enabled or not is_instance_valid(_level) \
			or _level.layout_kind != "compact":
		return "参考查看中，前沿侦察已暂停"
	if not is_instance_valid(_session) or not is_instance_valid(_build_manager):
		return "侦察尚未接入本局"
	if _session.phase != GameSession.Phase.PREPARATION:
		return "前沿侦察用于白天部署，次日重新报告敌情"
	if not building.is_operational:
		return "信号塔已毁，无法报告敌情"
	if _build_manager.is_in_city(building.global_position):
		return "须将信号塔部署在城外前沿"
	if not _level.is_buildable(_level.world_to_cell(building.global_position)):
		return "此处不是合法信号塔地块"
	if not building.is_connected:
		return "未接通传警，无法回报敌情"
	return ""


func _get_eligible_routes() -> Array[Path2D]:
	var result: Array[Path2D] = []
	var folder := _level.get_node_or_null("Routes")
	if folder == null:
		return result
	for child in folder.get_children():
		var path := child as Path2D
		if path == null or path.curve == null:
			continue
		if path.get_meta("kind", "") != "enemy" \
				or not bool(path.get_meta("spawn_enabled", true)):
			continue
		var eligible: bool = _session.day in path.get_meta("nights", [])
		if is_instance_valid(_wave_provider) and _wave_provider.has_method("get_night_route_ids"):
			eligible = str(path.name) in _wave_provider.get_night_route_ids(_session.day)
		if eligible:
			result.append(path)
	return result


func _relay_covers_route(position: Vector2, route: Path2D) -> bool:
	var points := route.curve.get_baked_points()
	for index in range(points.size() - 1):
		var first := _level.to_local(route.to_global(points[index]))
		var second := _level.to_local(route.to_global(points[index + 1]))
		if _covers_exterior_segment(position, first, second):
			return true
	return false


func _covers_exterior_segment(position: Vector2, first: Vector2, second: Vector2) -> bool:
	var difference := second - first
	if difference.is_zero_approx():
		return false
	# Cut at the fort's four boundary planes, then discard every interior piece.
	# Checking only the endpoints could leak intelligence through an indoor tail.
	var cuts: Array[float] = [0.0, 1.0]
	for bounds in _build_manager.get_city_signal_regions():
		if not is_zero_approx(difference.x):
			_add_cut(cuts, (bounds.position.x - first.x) / difference.x)
			_add_cut(cuts, (bounds.end.x - first.x) / difference.x)
		if not is_zero_approx(difference.y):
			_add_cut(cuts, (bounds.position.y - first.y) / difference.y)
			_add_cut(cuts, (bounds.end.y - first.y) / difference.y)
	cuts.sort()
	for index in range(cuts.size() - 1):
		var a := first + difference * cuts[index]
		var b := first + difference * cuts[index + 1]
		if _build_manager.is_in_city(_level.to_global((a + b) * 0.5)):
			continue
		var closest := Geometry2D.get_closest_point_to_segment(
			position, _level.to_global(a), _level.to_global(b))
		if position.distance_squared_to(closest) <= reconnaissance_radius * reconnaissance_radius:
			return true
	return false


func _add_cut(cuts: Array[float], value: float) -> void:
	if value > 0.0 and value < 1.0 and value not in cuts:
		cuts.append(value)


func _on_phase_changed(_phase: int, _day: int) -> void:
	rebuild()


func _unbind_dependencies() -> void:
	_unbind_wave_provider()
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	if is_instance_valid(_build_manager) and _build_manager.network_changed.is_connected(rebuild):
		_build_manager.network_changed.disconnect(rebuild)


func _unbind_wave_provider() -> void:
	if is_instance_valid(_wave_provider) and _wave_provider.has_signal("schedule_changed") \
			and _wave_provider.is_connected("schedule_changed", rebuild):
		_wave_provider.disconnect("schedule_changed", rebuild)
	_wave_provider = null
