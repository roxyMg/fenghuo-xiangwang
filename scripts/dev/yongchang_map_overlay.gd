extends Control
## Screen-space annotations keep labels legible while the map is zoomed out.

const INK := Color("30433b")
const RUST := Color("a04e39")
const GREEN := Color("35675b")
const AMBER := Color("a98141")

var lab: Node2D
var font: Font


func _ready() -> void:
	lab = get_parent().get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _screen(point: Vector2) -> Vector2:
	return lab.level.get_global_transform_with_canvas() * point


func _draw() -> void:
	if lab == null or lab.theme_font == null:
		return
	font = lab.theme_font
	var frame: Rect2 = lab.map_rect()
	if lab.show_inference:
		_inference_boundaries(frame)
	if lab.show_grid:
		_dimensions(frame)
	if lab.show_fields:
		_platform_fields(frame)
	if lab.show_routes:
		_routes(frame)
		_carrier_routes(frame)
	_markers(frame)
	_player(frame)
	_combat_units(frame)
	_villagers(frame)
	_signal_preview(frame)
	if not lab.build_kind.is_empty() and lab.level.layout_kind == "compact":
		var mouse := get_viewport().get_mouse_position()
		if frame.has_point(mouse):
			var cell: Vector2i = lab.level.world_to_cell(lab.get_global_mouse_position())
			var side: float = 32 * lab.camera.zoom.x
			var valid: bool = lab.build_manager.can_remove(cell) if lab.build_kind == "demolish" \
				else lab.build_manager.can_place(cell, lab.build_kind)
			var color := Color(0.2, 0.8, 0.5, 0.55) if valid else Color(0.9, 0.2, 0.2, 0.55)
			var preview_cells: Array[Vector2i] = []
			if lab.build_kind == "demolish":
				var building: DefenseBuilding = lab.build_manager.get_building_at(cell)
				if building != null:
					preview_cells = building.get_occupied_cells()
				else:
					preview_cells.append(cell)
			else:
				preview_cells = lab.build_manager.get_footprint_cells(cell, lab.build_kind)
			for occupied_cell in preview_cells:
				var center := _screen(lab.level.to_local(lab.level.cell_to_world(occupied_cell)))
				var bounds := Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side)
				draw_rect(bounds, color)
				draw_rect(bounds, Color(0.95, 0.96, 0.8, 0.8), false, 1.0)
	if lab.show_grid and lab.level.layout_kind == "compact":
		for building in lab.build_manager.get_buildings():
			for cell in building.get_occupied_cells():
				var center := _screen(lab.level.to_local(lab.level.cell_to_world(cell)))
				var side: float = 32 * lab.camera.zoom.x
				if frame.has_point(center):
					draw_rect(Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side),
						Color("e9c986"), false, 1.3)
	if lab.show_grid:
		_compass_and_scale(frame)


func _carrier_routes(frame: Rect2) -> void:
	if lab.level.layout_kind != "compact" or lab.session.phase != GameSession.Phase.NIGHT:
		return
	for carrier in lab.wave.get_carriers():
		var points: PackedVector2Array = carrier.get_transport_points()
		var colour := Color("62bec6") if carrier.get_carrier_kind() == "boat" else Color("d6a36b")
		for index in range(1, points.size()):
			_dashed(_screen(lab.level.to_local(points[index-1])),
				_screen(lab.level.to_local(points[index])), colour, frame)
		var span: PackedVector2Array = carrier.get_deployment_span()
		if span.size() == 2:
			_dashed(_screen(lab.level.to_local(span[0])),
				_screen(lab.level.to_local(span[1])), colour, frame)
		var point := _screen(lab.level.to_local(carrier.global_position))
		if frame.grow(-24).has_point(point):
			_caption(point+Vector2(12, 14), "%s%d人 · %s" % [
				"舟载" if carrier.get_carrier_kind()=="boat" else "携梯",
				carrier.passenger_count, carrier.get_meta("assault_route_label", "")], colour, true)


func _inference_boundaries(frame: Rect2) -> void:
	var segments: Array = lab.level.get_meta("inference_lines", [])
	if segments.is_empty() and lab.level.layout_kind == "historical":
		segments = [PackedVector2Array([Vector2(-920, -650), Vector2(-800, 3700)]),
			PackedVector2Array([Vector2(3020, -650), Vector2(3020, 3700)])]
	for points in segments:
		_dashed(_screen(points[0]), _screen(points[1]), AMBER, frame)
	if lab.level.layout_kind == "compact":
		return
	# Foothill contour lines express an unmeasured rise, rather than fake DEM data.
	for x in [-1420, -1290, -1160, -1030]:
		var points := PackedVector2Array()
		for y in range(-640, 3720, 100):
			points.append(_screen(Vector2(x + 34 * sin(y / 230.0), y)))
		for i in range(points.size() - 1):
			if frame.has_point(points[i]) and frame.has_point(points[i + 1]):
				draw_line(points[i], points[i + 1], Color(0.85, 0.89, 0.80, 0.17), 1, true)


func _dimensions(frame: Rect2) -> void:
	var compact: bool = lab.level.layout_kind == "compact"
	if compact and lab.current_view != 0:
		return
	if lab.camera.zoom.x > (0.6 if compact else 0.24):
		return
	var bounds: Rect2 = lab.level.fortress_bounds
	var margin: float = 80 if compact else 140
	var a := _screen(bounds.position + Vector2(0, -margin))
	var b := _screen(Vector2(bounds.end.x, bounds.position.y - margin))
	if frame.has_point(a) and frame.has_point(b):
		draw_line(a, b, INK, 1, true)
		draw_line(a - Vector2(0, 4), a + Vector2(0, 4), INK)
		draw_line(b - Vector2(0, 4), b + Vector2(0, 4), INK)
		_caption((a + b) / 2 + Vector2(-22, -9), "24 格" if compact else "449 m", INK, false)
	a = _screen(bounds.position + Vector2(-margin, 0))
	b = _screen(Vector2(bounds.position.x - margin, bounds.end.y))
	if frame.has_point(a) and frame.has_point(b):
		draw_line(a, b, INK, 1, true)
		_caption((a + b) / 2 + Vector2(-50, 38), "40 格" if compact else "757 m", INK, false)


func _platform_fields(frame: Rect2) -> void:
	var clip := PackedVector2Array([frame.position, Vector2(frame.end.x, frame.position.y),
		frame.end, Vector2(frame.position.x, frame.end.y)])
	for platform in lab.level.get_platforms():
		var facing: Vector2 = platform.get_meta("facing")
		var reach: float = platform.get_meta("range")
		if is_instance_valid(lab.build_manager):
			for battery in lab.build_manager.get_platform_batteries():
				if battery.platform_id == str(platform.name):
					reach = battery.effective_range
					break
		var half: float = PI
		var polygon := PackedVector2Array([_screen(platform.position)])
		for step in range(25):
			var angle: float = facing.angle() - half + half * 2 * step / 24.0
			polygon.append(_screen(platform.position + Vector2.from_angle(angle) * reach))
		for piece in Geometry2D.intersect_polygons(polygon, clip):
			draw_colored_polygon(piece, Color(0.16, 0.40, 0.47, 0.17))
			var outline: PackedVector2Array = piece.duplicate()
			outline.append(piece[0])
			draw_polyline(outline, Color(0.16, 0.40, 0.47, 0.7), 1.3, true)
		var point := _screen(platform.position)
		if frame.grow(-16).has_point(point):
			draw_circle(point, 4, Color("806a39"))
			if lab.camera.zoom.x >= 0.55 and not _behind_inspection(point):
				_caption(point + Vector2(8, -10), platform.get_meta("label"), INK, true)


func _markers(frame: Rect2) -> void:
	var zoom: float = lab.camera.zoom.x
	var overview_limit: float = 0.55 if lab.level.layout_kind == "compact" else 0.25
	for child in lab.level.get_node("Markers").get_children():
		var marker := child as Marker2D
		var kind: String = marker.get_meta("kind")
		if str(marker.name).begins_with("WallApproach") \
				and (not lab.show_fields or not lab.developer_route_preview):
			continue
		var priority: int = marker.get_meta("priority")
		var village_detail: bool = kind == "signal_site" and lab.current_view != 0 and zoom >= 0.3
		if priority > (1 if zoom < overview_limit else 2) and not village_detail:
			continue
		if not lab.show_routes and kind in ["enemy", "villager", "checkpoint", "entry"]:
			continue
		var point: Vector2 = _screen(marker.position)
		if not frame.grow(-18).has_point(point) or _behind_inspection(point):
			continue
		var color := INK
		if kind == "enemy":
			color = RUST
		elif kind in ["villager", "checkpoint", "entry", "village", "signal_site"]:
			color = GREEN
		elif marker.get_meta("basis") == "inferred":
			color = AMBER
		var label: String = marker.get_meta("label")
		var offset := Vector2(9, -9)
		if kind == "gate":
			draw_circle(point, 5, Color("e8ddba"))
			draw_circle(point, 5, INK, false, 1.5)
			if "East" in marker.name:
				offset = Vector2(9, -29) if zoom >= 0.25 else Vector2(9, -7)
			elif "West" in marker.name:
				offset = Vector2(-105, -12)
			elif "South" in marker.name:
				offset = Vector2(10, 23)
			else:
				offset = Vector2(10, 26)
		elif kind == "core":
			draw_rect(Rect2(point - Vector2(6, 6), Vector2(12, 12)), Color("e3d6b0"))
			draw_rect(Rect2(point - Vector2(6, 6), Vector2(12, 12)), INK, false, 1.5)
			offset = Vector2(-35, -20)
			if lab.current_view == 4 and lab.level.layout_kind == "compact":
				offset = Vector2(22, -25)
		elif kind == "village":
			draw_circle(point, 6, Color("d8e3cb"))
			draw_circle(point, 6, GREEN, false, 1.5)
			offset = Vector2(10, -14)
			if marker.name == "VillageNorthEast":
				offset = Vector2(-140, -20)
		elif kind == "signal_site":
			draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), GREEN, false, 1.5)
			offset = Vector2(8, 18)
		elif kind == "terrain":
			offset = Vector2(-30, 0)
			if marker.name == "UpperCanalLabel":
				offset = Vector2(-32, -8)
			elif marker.name == "LowerCanalLabel":
				offset = Vector2(7, 13)
			elif marker.name == "SeaDirection":
				offset = Vector2(-50, -10)
		else:
			draw_circle(point, 3.5, color)
		if marker.name == "Barbican":
			offset = Vector2(32, -65) if zoom >= 0.25 else Vector2(12, 21)
		if marker.name == "GateWaitingPoint":
			offset = Vector2(16, 12)
		if marker.name == "EntryPoint":
			offset = Vector2(-96, 44)
		if marker.name == "GuidanceCheckpoint":
			offset = Vector2(10, 23)
		if zoom < overview_limit and marker.name == "Barbican":
			continue
		_caption(point + offset, label, color, kind != "terrain")


func _routes(frame: Rect2) -> void:
	for child in lab.level.get_node("Routes").get_children():
		var path := child as Path2D
		if not lab.can_display_route(path):
			continue
		var kind: String = path.get_meta("kind")
		var fire_test := not bool(path.get_meta("spawn_enabled", true))
		if fire_test and not lab.show_fields:
			continue
		var color := GREEN if kind in ["villager", "refuge"] else RUST
		if fire_test:
			color = Color("536f8c")
		if kind == "reroute":
			color = AMBER
		var shift := Vector2(0, 5) if kind in ["villager", "refuge"] else Vector2.ZERO
		for i in range(path.curve.point_count - 1):
			var a := _screen(path.curve.get_point_position(i)) + shift
			var b := _screen(path.curve.get_point_position(i + 1)) + shift
			var clipped := _clip_line(a, b, frame)
			if clipped.size() != 2:
				continue
			if kind == "reroute" or fire_test:
				_dashed(clipped[0], clipped[1], color, frame)
			else:
				draw_line(clipped[0], clipped[1], color, 2.0, true)
			var mid: Vector2 = (clipped[0] + clipped[1]) / 2
			var dir: Vector2 = (b - a).normalized()
			if a.distance_to(b) > 22:
				draw_colored_polygon(PackedVector2Array([mid + dir * 5,
					mid - dir * 4 + dir.orthogonal() * 3, mid - dir * 4 - dir.orthogonal() * 3]), color)


func _combat_units(frame: Rect2) -> void:
	if not is_instance_valid(lab.wave) or lab.level.layout_kind != "compact":
		return
	if is_instance_valid(lab.gate_manager):
		for gate in lab.gate_manager.get_gates():
			var point := _screen(lab.level.to_local(gate.global_position))
			if frame.grow(-22).has_point(point) and lab.camera.zoom.x >= 0.35 \
					and not _behind_inspection(point):
				var state := "已毁" if gate.is_destroyed else ("开" if gate.is_open else "闭")
				_caption(point + Vector2(-30, -20), "%s %d/%d" % [
					state, gate.health, gate.max_health], INK, true)
	for enemy in lab.wave.get_enemies():
		var point := _screen(lab.level.to_local(enemy.global_position))
		# In close view the actor owns its blade, windup and hit flashes. A second
		# opaque circle here would cover those cues. Distant views keep a small marker.
		if frame.has_point(point) and lab.camera.zoom.x < 0.55:
			if enemy.has_method("get_carrier_kind"):
				var boat: bool = enemy.call("get_carrier_kind") == "boat"
				draw_rect(Rect2(point-Vector2(9, 4), Vector2(18, 8)), Color("9e7952"))
				if boat:
					draw_line(point+Vector2(-9, 6), point+Vector2(9, 6), Color("76b7b7"), 1.5)
				else:
					for offset in [-5, 0, 5]:
						draw_line(point+Vector2(offset, -4), point+Vector2(offset, 4), INK, 1.0)
				continue
			var color := Color("e34b49")
			if enemy.has_method("get_combat_status"):
				color = enemy.get("body_color")
			_unit_marker(point, 4.0, color)
			if enemy.has_method("get_combat_status"):
				var elite: bool = enemy.get("enemy_kind") == "elite_swordsman"
				var spearman: bool = enemy.get("enemy_kind") == "spearman"
				if enemy.get("enemy_kind") == "archer":
					draw_arc(point + Vector2(4, 0), 5.0, -1.3, 1.3, 12, Color("f1dfac"), 1.5)
					continue
				if enemy.get("enemy_kind") == "matchlock_gunner":
					draw_line(point + Vector2(1, 3), point + Vector2(11, -5), Color("c7d6dc"), 2.0)
					if enemy.get("attack_phase") == "reload":
						draw_circle(point, 7.0, Color("b7bdcc"), false, 1.0)
					continue
				if elite:
					draw_circle(point, 6.0, Color("f7d889"), false, 1.0)
				if spearman:
					draw_line(point + Vector2(-5, 4), point + Vector2(12, -8),
						Color("e8d6f8"), 1.5)
					if enemy.get("charge_pending") or enemy.get("attack_phase") == "windup":
						draw_circle(point, 7.0, Color("ff759a"), false, 1.5)
				else:
					draw_line(point + Vector2(3, 1),
						point + Vector2(9 if elite else 7, -5 if elite else -3),
						Color("f4e1c0"), 1.5)
	for follower_index in range(lab.followers.size()):
		var follower: Follower = lab.followers[follower_index]
		if not follower.visible or follower.is_dead:
			continue
		var point := _screen(lab.level.to_local(follower.global_position))
		if frame.has_point(point):
			if lab.camera.zoom.x < 0.55:
				var colour := Color("68b3da")
				if follower is GroundSoldier:
					colour = Color("55b9a4") if follower.unit_kind == "shield" else Color("78cfcb")
				_unit_marker(point, maxf(3.0, 7 * lab.camera.zoom.x), colour)
		if follower_index in lab.selected_followers \
				and follower.order_mode in [Follower.OrderMode.GUARD, Follower.OrderMode.ESCORT]:
			var destination := _screen(lab.level.to_local(follower.guard_position))
			if frame.has_point(destination):
				var colour := Color("d8c57f") if follower.order_mode == Follower.OrderMode.ESCORT else Color("73cbd8")
				draw_circle(destination, 5.0, Color("17201c"), false, 3.0, true)
				draw_circle(destination, 5.0, colour, false, 1.5, true)
	for building in lab.build_manager.get_defenses():
		var point := _screen(lab.level.to_local(building.global_position))
		if frame.has_point(point) and lab.camera.zoom.x < 0.65:
			var color := Color("e3bd70") if building.is_connected else Color("797b73")
			draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), color)
			draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), INK, false, 1)
		if building is PlatformBattery and frame.grow(-28).has_point(point) \
				and not _behind_inspection(point) and lab.camera.zoom.x >= 0.45:
			_caption(point + Vector2(8, 18),
				"驻军 · 畅通" if building.is_connected else "驻军 · 近防", INK, true)
	for barricade in lab.build_manager.get_barricades():
		var point := _screen(lab.level.to_local(barricade.global_position))
		if not frame.has_point(point):
			continue
		var radius: float = maxf(4.0, 12.0 * lab.camera.zoom.x)
		draw_line(point - Vector2.ONE * radius, point + Vector2.ONE * radius, Color("6e4933"), 3.0)
		draw_line(point + Vector2(-radius, radius), point + Vector2(radius, -radius), Color("6e4933"), 3.0)
		if lab.camera.zoom.x >= 0.55 and not _behind_inspection(point):
			_caption(point + Vector2(10, 16), "拒马 %d" % barricade.health, INK, true)
	for building in lab.build_manager.get_buildings():
		if building.tower_kind != "barracks":
			continue
		var point := _screen(lab.level.to_local(building.global_position))
		if frame.has_point(point) and not _behind_inspection(point):
			_caption(point + Vector2(-24, -24), "兵营3×3", INK, true)


func _villagers(frame: Rect2) -> void:
	if not is_instance_valid(lab.evacuation_manager) or lab.level.layout_kind != "compact":
		return
	var tagged_villages: Dictionary = {}
	for villager in lab.evacuation_manager.get_villagers():
		if villager.is_dead or villager.is_rescued or not villager.visible:
			continue
		var point := _screen(lab.level.to_local(villager.global_position))
		if not frame.has_point(point):
			continue
		if lab.camera.zoom.x < 0.55:
			_unit_marker(point, maxf(3.5, 6.0 * lab.camera.zoom.x), Color("f0d58b"))
		if lab.camera.zoom.x >= 0.55 and not tagged_villages.has(villager.village_id) \
				and frame.grow(-24).has_point(point) and not _behind_inspection(point):
			_caption(point + Vector2(9, -15), "劳作" if villager.is_working else "乡民", INK, true)
			tagged_villages[villager.village_id] = true


func _signal_preview(frame: Rect2) -> void:
	if not is_instance_valid(lab.build_manager) or lab.level.layout_kind != "compact" \
			or lab.build_kind.is_empty() or lab.build_kind in ["barricade", "demolish", "barracks"]:
		return
	var mouse := get_viewport().get_mouse_position()
	if not frame.has_point(mouse):
		return
	var cell: Vector2i = lab.level.world_to_cell(lab.get_global_mouse_position())
	var position: Vector2 = lab.build_manager.get_footprint_rect(cell, lab.build_kind).get_center()
	var center := _screen(lab.level.to_local(position))
	var role := "relay" if lab.build_kind == "signal" else "terminal"
	var limit: float = BuildManager.RELAY_RANGE if role == "relay" else BuildManager.TERMINAL_RANGE
	var nearest := INF
	var source_point := Vector2.ZERO
	for source in lab.build_manager.get_source_positions():
		var distance: float = position.distance_to(source)
		if distance < nearest:
			nearest = distance
			source_point = _screen(lab.level.to_local(source))
	if role == "relay":
		var city_edge: Vector2 = lab.build_manager.get_city_connection_point(position)
		if city_edge.distance_to(position) < nearest:
			nearest = city_edge.distance_to(position)
			source_point = _screen(lab.level.to_local(city_edge))
	var connected: bool = lab.build_manager.can_connect_at(position, role)
	var color := Color("3a916b") if connected else Color("b26843")
	var base_range: float = DefenseRules.TIGER_RANGE if lab.build_kind == "tiger" else 128.0
	var radius: float = (base_range * (1.0 if connected else 0.5) if role == "terminal" \
		else BuildManager.RELAY_RANGE) * lab.camera.zoom.x
	for step in range(64):
		var a := center + Vector2.from_angle(TAU * step / 64.0) * radius
		var b := center + Vector2.from_angle(TAU * (step + 1) / 64.0) * radius
		var segment := _clip_line(a, b, frame)
		if segment.size() == 2:
			draw_line(segment[0], segment[1], color, 1.4, true)
	if not is_inf(nearest):
		_dashed(source_point, center, color, frame)
	if lab.build_kind == "signal":
		var scout_radius: float = lab.scout_intel.reconnaissance_radius * lab.camera.zoom.x
		for step in range(32):
			var a := center + Vector2.from_angle(TAU * step / 32.0) * scout_radius
			var b := center + Vector2.from_angle(TAU * (step + 0.5) / 32.0) * scout_radius
			var segment := _clip_line(a, b, frame)
			if segment.size() == 2:
				draw_line(segment[0], segment[1], Color("377b94"), 1.3, true)
	if frame.grow(-80).has_point(center):
		_caption(center + Vector2(10, -20), "可接通" if connected else "超出有效源范围", color, true)


func _unit_marker(point: Vector2, radius: float, color: Color) -> void:
	draw_circle(point, radius + 1.8, Color("17201c"))
	draw_circle(point, radius + 0.8, Color("eee9dc"))
	draw_circle(point, radius, color)


func _player(frame: Rect2) -> void:
	if not lab.player.visible or lab.player.is_dead:
		return
	var point: Vector2 = _screen(lab.level.to_local(lab.player.global_position))
	if frame.has_point(point):
		if lab.camera.zoom.x < 0.55:
			_unit_marker(point, 5.0, Color("f0ddb0"))
		if lab.camera.zoom.x > 0.3:
			_caption(point + Vector2(10, 25), "巡查", INK, true)


func _compass_and_scale(frame: Rect2) -> void:
	var p := Vector2(frame.end.x - 32, frame.end.y - 83)
	draw_line(p + Vector2(0, 18), p - Vector2(0, 20), INK, 1.5, true)
	draw_colored_polygon(PackedVector2Array([p - Vector2(0, 25), p + Vector2(-4, -11), p + Vector2(4, -11)]), INK)
	draw_string(font, p + Vector2(-4, -30), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)
	var metres: float = 100 if lab.camera.zoom.x < 0.25 else 20
	var length: float = metres * 4 * lab.camera.zoom.x
	var caption := "%d m" % metres
	if lab.level.layout_kind == "compact":
		var cells: int = 4 if lab.camera.zoom.x < 0.5 else 2
		length = cells * 32 * lab.camera.zoom.x
		caption = "%d 格" % cells
	var start := Vector2(frame.end.x - length - 22, frame.end.y - 17)
	draw_line(start, start + Vector2(length, 0), INK, 3)
	draw_line(start - Vector2(0, 4), start + Vector2(0, 4), INK)
	draw_line(start + Vector2(length, -4), start + Vector2(length, 4), INK)
	draw_string(font, start + Vector2(0, -10), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)


func _caption(point: Vector2, text: String, color: Color, background: bool) -> void:
	var lines := text.split("\n")
	for i in lines.size():
		var pos := point + Vector2(0, i * 17)
		var width := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		if background:
			draw_style_box(_caption_box(), Rect2(pos + Vector2(-4, -13), Vector2(width + 8, 18)))
		draw_string(font, pos, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func _caption_box() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.88, 0.89, 0.83, 0.94)
	return style


func _behind_inspection(point: Vector2) -> bool:
	return not lab._is_map_input_point(point)


func _dashed(a: Vector2, b: Vector2, color: Color, frame: Rect2) -> void:
	var clipped := _clip_line(a, b, frame)
	if clipped.size() < 2:
		return
	var length: float = clipped[0].distance_to(clipped[1])
	var direction: Vector2 = (clipped[1] - clipped[0]).normalized()
	var start := 0.0
	while start < length:
		draw_line(clipped[0] + direction * start, clipped[0] + direction * minf(start + 6, length), color, 1.5, true)
		start += 11


func _clip_line(a: Vector2, b: Vector2, frame: Rect2) -> PackedVector2Array:
	var delta := b - a
	var low := 0.0
	var high := 1.0
	var ps := [-delta.x, delta.x, -delta.y, delta.y]
	var qs := [a.x - frame.position.x, frame.end.x - a.x, a.y - frame.position.y, frame.end.y - a.y]
	for i in range(4):
		if is_zero_approx(ps[i]):
			if qs[i] < 0:
				return PackedVector2Array()
		elif ps[i] < 0:
			low = maxf(low, qs[i] / ps[i])
		else:
			high = minf(high, qs[i] / ps[i])
		if low > high:
			return PackedVector2Array()
	return PackedVector2Array([a + delta * low, a + delta * high])
