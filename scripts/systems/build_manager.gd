class_name BuildManager
extends Node2D
## Validates a complete purchase before charging; rebuilds signal BFS on changes.

signal building_placed(building: DefenseBuilding)
signal network_changed

const BUILDING_SCENE = preload("res://scenes/buildings/defense_building.tscn")
const PLATFORM_SCENE = preload("res://scenes/buildings/platform_battery.tscn")
const BARRICADE_SCENE = preload("res://scenes/buildings/barricade.tscn")
const COSTS := {"arrow": 5, "signal": 3, "outpost": 4, "barricade": 3}
const RELAY_RANGE: float = 8.0 * YongchangGraybox.CELL_SIZE
const TERMINAL_RANGE: float = 6.0 * YongchangGraybox.CELL_SIZE

var level: YongchangGraybox
var show_network: bool = false
var _session: GameSession
var _core: RefugeCore
var _wave: WaveManager
var _container: Node2D
var _buildings: Array[DefenseBuilding] = []
var _platform_batteries: Array[PlatformBattery] = []
var _simulation_enabled: bool = true
var _links: Array[PackedVector2Array] = []
var _source_positions: Array[Vector2] = []


func bind(session: GameSession, map: YongchangGraybox, core: RefugeCore,
		wave: WaveManager, container: Node2D) -> void:
	if is_instance_valid(_core) and _core.destroyed.is_connected(rebuild_network):
		_core.destroyed.disconnect(rebuild_network)
	_clear_registered_defenses()
	_session = session
	level = map
	_core = core
	_wave = wave
	_container = container
	_core.destroyed.connect(rebuild_network)
	for marker in level.get_platforms():
		var battery := PLATFORM_SCENE.instantiate() as PlatformBattery
		_container.add_child(battery)
		battery.configure(marker, level)
		battery.bind(_wave, _session)
		battery.set_simulation_enabled(_simulation_enabled)
		_register_defense(battery)
		_platform_batteries.append(battery)
	rebuild_network()


## All coordinates are shared Level cells. A false result changes no state.
func can_place(cell: Vector2i, kind: String) -> bool:
	if not _simulation_enabled or not COSTS.has(kind) or not is_instance_valid(level):
		return false
	if level.layout_kind != "compact" or _session.phase != GameSession.Phase.PREPARATION:
		return false
	var valid_ground := _is_barricade_ground(cell) if kind == "barricade" \
		else level.is_buildable(cell)
	if not valid_ground or not _session.can_afford_materials(int(COSTS[kind])):
		return false
	for building in get_buildings():
		if building.grid_cell == cell:
			return false
	return true


func try_place(cell: Vector2i, kind: String) -> bool:
	if not can_place(cell, kind):
		return false
	var scene: PackedScene = BARRICADE_SCENE if kind == "barricade" else BUILDING_SCENE
	var building := scene.instantiate() as DefenseBuilding
	building.tower_kind = kind
	if kind != "barricade":
		building.max_health = 60 if kind == "arrow" else 50
	building.grid_cell = cell
	if not _session.try_spend_materials(int(COSTS[kind])):
		building.free()
		return false
	_container.add_child(building)
	building.global_position = level.cell_to_world(cell)
	building.bind(_wave, _session)
	_register_defense(building)
	_buildings.append(building)
	rebuild_network()
	building_placed.emit(building)
	return true


## Includes purchased obstacles for occupancy; get_defenses excludes obstacles.
func get_buildings() -> Array[DefenseBuilding]:
	var result: Array[DefenseBuilding] = []
	for building in _buildings:
		if is_instance_valid(building) and not building.is_queued_for_deletion():
			result.append(building)
	return result


func get_barricades() -> Array[Barricade]:
	var result: Array[Barricade] = []
	for building in get_buildings():
		if building is Barricade and building.is_operational:
			result.append(building)
	return result


## Pure segment query. Return only the first obstacle crossed in world space.
func get_blocking_barricade(start: Vector2, end: Vector2,
		clearance: float = 9.0) -> Barricade:
	if not _simulation_enabled:
		return null
	var nearest: Barricade = null
	var best_fraction := INF
	for barricade in get_barricades():
		var fraction := barricade.segment_hit_fraction(start, end, clearance)
		if fraction >= 0.0 and fraction < best_fraction:
			best_fraction = fraction
			nearest = barricade
	return nearest


## Daylight removal is deliberate and gives no material refund.
func can_remove(cell: Vector2i) -> bool:
	if not _simulation_enabled or not is_instance_valid(_session) \
			or _session.phase != GameSession.Phase.PREPARATION \
			or not is_instance_valid(level) or level.layout_kind != "compact":
		return false
	for barricade in get_barricades():
		if barricade.grid_cell == cell:
			return true
	return false


func try_remove(cell: Vector2i) -> bool:
	if not can_remove(cell):
		return false
	for barricade in get_barricades():
		if barricade.grid_cell == cell:
			return barricade.take_damage(barricade.health)
	return false


## Fixed batteries are separate from purchased ground towers and their occupancy.
func get_platform_batteries() -> Array[PlatformBattery]:
	var result: Array[PlatformBattery] = []
	for battery in _platform_batteries:
		if is_instance_valid(battery) and not battery.is_queued_for_deletion():
			result.append(battery)
	return result


## A snapshot of all current terminal and relay instances in this run.
func get_defenses() -> Array[DefenseBuilding]:
	var result: Array[DefenseBuilding] = []
	for building in get_buildings():
		if not building is Barricade:
			result.append(building)
	for battery in get_platform_batteries():
		result.append(battery)
	return result


## Effective signal sources only: the live flag platform and connected relays.
func get_source_positions() -> Array[Vector2]:
	return _source_positions.duplicate()


## Each pair contains upstream and downstream positions in global world units.
func get_network_links() -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for link in _links:
		result.append(link.duplicate())
	return result


func set_simulation_enabled(value: bool) -> void:
	_simulation_enabled = value
	for building in get_buildings():
		building.set_simulation_enabled(value)
	for building in get_platform_batteries():
		building.set_simulation_enabled(value)


func rebuild_network() -> void:
	_links.clear()
	_source_positions.clear()
	if is_instance_valid(_core) and _core.is_operational:
		_source_positions.append(
			_core.to_global((Vector2(_core.grid_cell) + Vector2.ONE * 0.5)
				* YongchangGraybox.CELL_SIZE))
	var remaining: Array[DefenseBuilding] = []
	for building in get_defenses():
		building.set_connected(false)
		if building.network_role == "relay" and building.is_operational:
			remaining.append(building)
	var index := 0
	while index < _source_positions.size():
		var origin := _source_positions[index]
		for candidate in remaining.duplicate():
			if origin.distance_to(candidate.global_position) <= RELAY_RANGE:
				candidate.set_connected(true)
				_source_positions.append(candidate.global_position)
				_links.append(PackedVector2Array([origin, candidate.global_position]))
				remaining.erase(candidate)
		index += 1
	for building in get_defenses():
		if building.network_role != "terminal" or not building.is_operational:
			continue
		for origin in _source_positions:
			if origin.distance_to(building.global_position) <= TERMINAL_RANGE:
				building.set_connected(true)
				_links.append(PackedVector2Array([origin, building.global_position]))
				break
	queue_redraw()
	network_changed.emit()


func _on_building_destroyed(building: DefenseBuilding) -> void:
	_buildings.erase(building)
	if building is PlatformBattery:
		_platform_batteries.erase(building)
	rebuild_network()


func _on_building_exiting(building: DefenseBuilding) -> void:
	var registered_platform := building is PlatformBattery and building in _platform_batteries
	if building in _buildings or registered_platform:
		_buildings.erase(building)
		if registered_platform:
			_platform_batteries.erase(building)
		if not is_queued_for_deletion() and is_inside_tree():
			rebuild_network()


func _register_defense(building: DefenseBuilding) -> void:
	building.destroyed.connect(_on_building_destroyed)
	building.tree_exiting.connect(_on_building_exiting.bind(building))


func _clear_registered_defenses() -> void:
	var previous := get_buildings()
	for battery in get_platform_batteries():
		previous.append(battery)
	_buildings.clear()
	_platform_batteries.clear()
	for building in previous:
		building.set_simulation_enabled(false)
		building.queue_free()


func _is_barricade_ground(cell: Vector2i) -> bool:
	if not level.is_buildable(cell) and level.terrain_at(cell) != "road":
		return false
	var center := level.cell_to_world(cell)
	var half := Barricade.HALF_SIZE
	var local_center := level.to_local(center)
	var footprint := PackedVector2Array([
		local_center + Vector2(-half, -half), local_center + Vector2(half, -half),
		local_center + Vector2(half, half), local_center + Vector2(-half, half)])
	for point in footprint:
		if not level.is_walkable(level.to_global(point)):
			return false
	# Bridges and narrow gate openings must remain free, including edge overlap.
	var bridges := level.get_node_or_null("Bridges")
	if bridges != null:
		for bridge in bridges.get_children():
			if bridge is Polygon2D \
					and not Geometry2D.intersect_polygons(footprint, bridge.polygon).is_empty():
				return false
	var markers := level.get_node_or_null("Markers")
	if markers != null:
		for marker in markers.get_children():
			if marker is Marker2D and marker.get_meta("kind", "") == "gate" \
					and center.distance_to(marker.global_position) < 56.0:
				return false
	var villages := level.get_node_or_null("Villages")
	if villages != null:
		for village in villages.get_children():
			var assembly: Vector2 = level.to_global(village.get_meta("assembly", Vector2.INF))
			if center.distance_to(assembly) < 48.0:
				return false
	# Do not create wood through a living mobile ally already occupying this spot.
	var shape := RectangleShape2D.new()
	shape.size = Vector2.ONE * (half * 2.0 + 2.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, center)
	query.collision_mask = 2
	if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	for civilian in get_tree().get_nodes_in_group("damageable_villagers"):
		if civilian is Node2D \
				and center.distance_to(civilian.global_position) < half + 10.0:
			return false
	return true


func _draw() -> void:
	if not show_network or not _simulation_enabled:
		return
	for link in _links:
		draw_line(to_local(link[0]), to_local(link[1]), Color(0.9, 0.75, 0.4, 0.8), 2)
	for source in _source_positions:
		draw_arc(to_local(source), RELAY_RANGE, 0, TAU, 64,
			Color(0.4, 0.9, 0.6, 0.35), 1)
	for building in get_defenses():
		if building is PlatformBattery:
			continue
		var radius := building.effective_range if building.network_role == "terminal" else RELAY_RANGE
		draw_arc(to_local(building.global_position), radius, 0, TAU, 48,
			Color(0.9, 0.75, 0.4, 0.35), 1)
