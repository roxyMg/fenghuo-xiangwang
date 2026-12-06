extends SceneTree
## Offline authoring tool. The resulting scene is editable without this tool.

const LevelScript = preload("res://scripts/levels/yongchang_graybox.gd")
const RefugeScript = preload("res://scripts/levels/refuge_core.gd")
const COLORS := {
	"plain": Color("b5b9b1"), "field": Color("a1a99b"),
	"slope": Color("929b90"), "ridge": Color("646f69"),
	"wetland": Color("9aa9a5"), "water": Color("768f98"),
}
var level: Node2D
var folders: Dictionary = {}
var layout: Dictionary
var compact: bool = false


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	compact = "--compact" in OS.get_cmdline_user_args()
	var layout_path := "res://data/maps/yongchang_compact_layout.json" if compact else "res://data/maps/yongchang_layout.json"
	var file := FileAccess.open(layout_path, FileAccess.READ)
	if file == null:
		push_error("Run generate_yongchang_layout.py first.")
		quit(1)
		return
	layout = JSON.parse_string(file.get_as_text())
	level = Node2D.new()
	level.name = "YongchangGraybox"
	level.set_script(LevelScript)
	level.set("layout_kind", layout.get("layout_kind", "historical"))
	level.set("map_bounds", _rect_bounds(layout["bounds"]))
	level.set("fortress_bounds", _rect_bounds(layout["fortress"]))
	level.set("pixels_per_metre", float(layout["pixels_per_metre"]))
	level.set_meta("basis", "Documented topology; approximate positions; inferred surroundings. See docs/YONGCHANG_MAP.md")
	level.set_meta("route_graph", layout["graph"])
	if compact:
		level.set_meta("blocked_cells", PackedInt32Array(layout["blocked_cells"]))
		level.set_meta("terrain_kinds", PackedStringArray(layout["terrain_kinds"]))
	var views: Array[Rect2] = []
	for area in layout.get("views", []):
		views.append(_rect_bounds(area))
	level.set_meta("view_regions", views)
	var inference: Array[PackedVector2Array] = []
	for segment in layout.get("inference_lines", []):
		inference.append(_points(segment))
	level.set_meta("inference_lines", inference)
	for folder_name in ["Terrain", "Roads", "Water", "Bridges", "Fortifications", "Details", "Routes", "Markers", "Platforms"]:
		var folder := Node2D.new()
		folder.name = folder_name
		_adopt(folder, level)
		folders[folder_name] = folder
	var body := StaticBody2D.new()
	body.name = "Collisions"
	body.collision_layer = 1
	_adopt(body, level)
	folders["Collisions"] = body
	if compact:
		_bake_ground_tiles()
	else:
		_bake_historical_ground()
	for raw in layout["walls"] + layout["towers"]:
		var item: Dictionary = raw
		var points := _rect(item["rect"])
		var shadow := points.duplicate()
		for i in shadow.size():
			shadow[i] += Vector2(8, 10)
		_polygon(item["name"] + "Shadow", shadow, Color(0.15, 0.2, 0.18, 0.26), "Fortifications")
		var polygon := _polygon(item["name"], points, Color("e1e3da"), "Fortifications")
		polygon.set_meta("evidence", item["basis"])
		polygon.set_meta("height_m", 5.6)
		_line(item["name"] + "Outline", _closed(points), Color("4a5c58"), 2.5, "Fortifications")
		_collision(item["name"], points)
	for raw in layout["markers"]:
		var item: Dictionary = raw
		var marker := Marker2D.new()
		marker.name = item["name"]
		marker.position = Vector2(item["point"][0], item["point"][1])
		for key in ["label", "kind", "basis", "detail", "priority"]:
			marker.set_meta(key, item[key])
		_adopt(marker, folders["Markers"])
		if item["kind"] == "water_gate":
			# Closed sluices block land units, including at narrow water openings.
			var width: float = 64 if "Upper" in str(item["name"]) else 44
			var p := marker.position
			var bars := PackedVector2Array([p + Vector2(-width / 2, 0), p + Vector2(width / 2, 0)])
			_line(item["name"] + "Sluice", bars, Color("cbd3cd"), 12, "Details")
			_collision(item["name"] + "Sluice", _rect([p.x - width / 2, p.y - 6, width, 12]))
	for raw in layout["routes"]:
		var item: Dictionary = raw
		var path := Path2D.new()
		path.name = item["name"]
		path.curve = Curve2D.new()
		path.curve.bake_interval = 8.0
		for point in _points(item["points"]):
			path.curve.add_point(point)
		for key in ["kind", "nights", "label", "basis"]:
			path.set_meta(key, PackedInt32Array(item[key]) if key == "nights" else item[key])
		if item.has("counts_as_rescue"):
			path.set_meta("counts_as_rescue", item["counts_as_rescue"])
		for key in ["spawn_enabled", "purpose"]:
			if item.has(key):
				path.set_meta(key, item[key])
		_adopt(path, folders["Routes"])
	for raw in layout.get("platforms", []):
		var item: Dictionary = raw
		var platform := Marker2D.new()
		platform.name = item["name"]
		platform.position = Vector2(item["position"][0], item["position"][1])
		for key in ["range", "half_angle_degrees", "label", "basis"]:
			platform.set_meta(key, item[key])
		platform.set_meta("facing", Vector2(item["facing"][0], item["facing"][1]))
		platform.set_meta("footprint", _rect_bounds(item["rect"]))
		platform.set_meta("detail", "固定敌台驻防位，守军沿配置方向侧射；按 F 查看射界，传警连接影响作战效率。")
		_adopt(platform, folders["Platforms"])
		var pos := platform.position
		var facing: Vector2 = platform.get_meta("facing")
		_line(item["name"] + "Emplacement", _closed(_rect([pos.x - 10, pos.y - 10, 20, 20])), Color("806a39"), 3, "Details")
		_line(item["name"] + "Facing", PackedVector2Array([pos, pos + facing * 25]), Color("806a39"), 4, "Details")
	_bake_refuge()
	_bake_villages()
	_bake_landscape_props()
	_bake_mask()
	var packed := PackedScene.new()
	var result := packed.pack(level)
	if result == OK:
		DirAccess.make_dir_recursive_absolute("res://scenes/levels")
		var output := "res://scenes/levels/yongchang_compact_graybox.tscn" if compact else "res://scenes/levels/yongchang_graybox.tscn"
		result = ResourceSaver.save(packed, output)
	print("Yongchang bake: ", error_string(result), "; nodes: ", level.find_children("*", "", true, false).size())
	level.free()
	quit(0 if result == OK else 1)


func _bake_ground_tiles() -> void:
	# Compact ground, obstacle rectangles and placement flags come from one
	# discrete authoring grid. Buildings and walls retain their own geometry.
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(32, 32)
	tiles.add_physics_layer()
	tiles.set_physics_layer_collision_layer(0, 1)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(0, "terrain")
	tiles.set_custom_data_layer_type(0, TYPE_STRING)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(1, "style")
	tiles.set_custom_data_layer_type(1, TYPE_STRING)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = load("res://data/maps/yongchang_ground_tiles.svg")
	atlas.texture_region_size = Vector2i(32, 32)
	tiles.add_source(atlas, 0)
	var types: Array = layout["ground_types"]
	for index in types.size():
		var kind: Dictionary = types[index]
		var coords := Vector2i(index, 0)
		atlas.create_tile(coords)
		var tile := atlas.get_tile_data(coords, 0)
		tile.set_custom_data("terrain", str(kind["kind"]))
		tile.set_custom_data("style", str(kind.get("style", "")))
		if str(kind["kind"]) in ["water", "ridge"]:
			tile.set_collision_polygons_count(0, 1)
			tile.set_collision_polygon_points(0, 0, PackedVector2Array([
				Vector2(-16, -16), Vector2(16, -16), Vector2(16, 16), Vector2(-16, 16)]))
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = tiles
	_adopt(ground, level)
	level.move_child(ground, 0)
	var cells: Array = layout["ground_tiles"]
	for index in range(0, cells.size(), 3):
		ground.set_cell(Vector2i(cells[index], cells[index + 1]), 0, Vector2i(cells[index + 2], 0))


func _bake_historical_ground() -> void:
	# Connected estuary pieces share one depth scale, so a polygon boundary
	# cannot restart the shallow colour and create a seam across the river mouth.
	var estuary_bounds := Rect2()
	var has_estuary_bounds := false
	for surface: Dictionary in layout["surfaces"]:
		if surface.get("style", "") == "estuary":
			var bounds := _polygon_bounds(_points(surface["points"]))
			estuary_bounds = estuary_bounds.merge(bounds) if has_estuary_bounds else bounds
			has_estuary_bounds = true
	for raw in layout["surfaces"]:
		var item: Dictionary = raw
		var points := _points(item["points"])
		var kind: String = item["kind"]
		var style: String = item.get("style", "")
		var is_rice_paddy: bool = style == "rice_paddy" or (compact and kind == "field" \
			and str(item["name"]).begins_with("NorthRicePaddy"))
		var surface_color: Color = _surface_color(kind, style, is_rice_paddy)
		var polygon := _polygon(item["name"], points, surface_color, "Water" if kind == "water" else "Terrain")
		polygon.set_meta("evidence", item["basis"])
		polygon.set_meta("basis", item["basis"])
		polygon.set_meta("kind", kind)
		polygon.set_meta("footprint", _polygon_bounds(points))
		if not style.is_empty():
			polygon.set_meta("style", style)
		if style == "estuary":
			# A shore-to-sea colour wash is visual depth only, with unchanged water rules.
			var depth_colors := PackedColorArray()
			for point in points:
				var depth := clampf((point.x - estuary_bounds.position.x) / maxf(1.0, estuary_bounds.size.x), 0.0, 1.0)
				depth_colors.append(Color("9bb3af").lerp(Color("6d8d9b"), depth))
			polygon.color = Color.WHITE
			polygon.vertex_colors = depth_colors
		if kind == "water":
			_add_water_collision(points)
			_line(item["name"] + "Bank", _closed(points), Color("607a83"), 2, "Water")
		elif kind == "ridge":
			_collision(item["name"], points)
		elif kind == "field":
			var boundary_color := Color("8f895f") if is_rice_paddy else Color("8c988c")
			var furrow_color := Color("a09568") if is_rice_paddy else Color("94a08f")
			_line(item["name"] + "Boundary", _closed(points), boundary_color, 2, "Terrain")
			var box := Rect2(points[0], points[2] - points[0])
			for y in range(int(box.position.y) + 36, int(box.end.y), 40):
				_line(item["name"] + "Furrow" + str(y), PackedVector2Array([
					Vector2(box.position.x + 12, y), Vector2(box.end.x - 12, y)]), furrow_color, 2, "Terrain")
		_bake_surface_detail(item, points, polygon)
	_bake_roads()
	for raw in layout["bridges"]:
		var item: Dictionary = raw
		var points := _rect(item["rect"])
		var polygon := _polygon(item["name"], points, Color("dad8c9"), "Bridges")
		polygon.set_meta("evidence", item["basis"])
		_line(item["name"] + "Edge", _closed(points), Color("5b6a69"), 2.5, "Bridges")


## The authoring mask uses square-ended segment footprints. Build their exact
## union once: no overlapping strips, no internal outlines and no filled holes.
## Coordinate compression is suitable for both existing orthogonal map layouts.
func _bake_roads() -> void:
	var rectangles: Array[Rect2] = []
	var xs: Array[float] = []
	var ys: Array[float] = []
	for raw in layout["roads"]:
		var item: Dictionary = raw
		var points := _points(item["points"])
		var half_width: float = float(item["width"]) / 2.0
		for index in range(points.size() - 1):
			var start := points[index]
			var end := points[index + 1]
			if start.is_equal_approx(end):
				continue
			assert(is_equal_approx(start.x, end.x) or is_equal_approx(start.y, end.y),
				"Road union requires orthogonal authored segments: " + str(item["name"]))
			var rect := Rect2(Vector2(minf(start.x, end.x), minf(start.y, end.y)),
				Vector2(absf(end.x - start.x), absf(end.y - start.y))).grow(half_width)
			rectangles.append(rect)
			for x in [rect.position.x, rect.end.x]:
				if not xs.has(x):
					xs.append(x)
			for y in [rect.position.y, rect.end.y]:
				if not ys.has(y):
					ys.append(y)
	xs.sort()
	ys.sort()
	var occupied: Dictionary = {}
	for rect in rectangles:
		for y in range(ys.find(rect.position.y), ys.find(rect.end.y)):
			for x in range(xs.find(rect.position.x), xs.find(rect.end.x)):
				occupied[Vector2i(x, y)] = true
	var pieces := _road_union_rectangles(occupied, xs, ys)
	var outlines := _road_union_outlines(occupied, xs, ys)
	var area := 0.0
	for index in range(pieces.size()):
		var rect := pieces[index]
		var points := PackedVector2Array([rect.position,
			Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)])
		var surface := _polygon("RoadSurface%03d" % index, points, Color("cac7b7"), "Roads")
		# Adjacent exact tiles share edges; anti-aliasing them separately creates seams.
		surface.antialiased = false
		surface.set_meta("road_surface", true)
		surface.set_meta("surface_role", "road_surface")
		surface.set_meta("footprint", rect)
		area += rect.get_area()
	for index in range(outlines.size()):
		var line := Line2D.new()
		line.name = "RoadOutline%03d" % index
		line.points = outlines[index]
		line.width = 2.0
		line.default_color = Color("a8ab9f")
		line.antialiased = true
		line.set_meta("road_outline", true)
		line.set_meta("surface_role", "road_outline")
		_adopt(line, folders["Roads"])
	for target in [level, folders["Roads"]]:
		target.set_meta("road_surface_algorithm", "orthogonal_rect_union")
		target.set_meta("road_surface_area", area)
		target.set_meta("road_surface_piece_count", pieces.size())
		target.set_meta("road_outline_segment_count", outlines.size())


## Merge equal horizontal runs across adjacent rows. Each piece has disjoint
## interior; spaces enclosed by a ring road remain empty without hole triangulation.
func _road_union_rectangles(occupied: Dictionary, xs: Array[float],
		ys: Array[float]) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var active: Dictionary = {}
	for y in range(ys.size() - 1):
		var row: Dictionary = {}
		var x := 0
		while x < xs.size() - 1:
			if not occupied.has(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < xs.size() - 1 and occupied.has(Vector2i(x, y)):
				x += 1
			var key := Vector2i(start, x)
			var rect: Rect2 = active.get(key,
				Rect2(xs[start], ys[y], xs[x] - xs[start], 0.0))
			rect.size.y = ys[y + 1] - rect.position.y
			row[key] = rect
		for key in active:
			if not row.has(key):
				result.append(active[key])
		active = row
	for rect: Rect2 in active.values():
		result.append(rect)
	return result


## Only occupied/unoccupied neighbours contribute a boundary. Group collinear
## neighbours so an internal segment division can never leave an edge on the road.
func _road_union_outlines(occupied: Dictionary, xs: Array[float],
		ys: Array[float]) -> Array[PackedVector2Array]:
	var edges: Dictionary = {}
	for cell: Vector2i in occupied:
		if not occupied.has(cell + Vector2i.UP):
			_road_add_edge(edges, 0, cell.y, cell.x)
		if not occupied.has(cell + Vector2i.DOWN):
			_road_add_edge(edges, 0, cell.y + 1, cell.x)
		if not occupied.has(cell + Vector2i.LEFT):
			_road_add_edge(edges, 1, cell.x, cell.y)
		if not occupied.has(cell + Vector2i.RIGHT):
			_road_add_edge(edges, 1, cell.x + 1, cell.y)
	var result: Array[PackedVector2Array] = []
	for key: Vector2i in edges:
		var intervals: Array = edges[key]
		intervals.sort()
		var start: int = intervals[0]
		var end := start + 1
		for index in range(1, intervals.size()):
			var next: int = intervals[index]
			if next == end:
				end += 1
			else:
				result.append(_road_outline_points(key, start, end, xs, ys))
				start = next
				end = next + 1
		result.append(_road_outline_points(key, start, end, xs, ys))
	return result


func _road_add_edge(edges: Dictionary, axis: int, fixed: int, start: int) -> void:
	var key := Vector2i(axis, fixed)
	if not edges.has(key):
		edges[key] = []
	edges[key].append(start)


func _road_outline_points(key: Vector2i, start: int, end: int,
		xs: Array[float], ys: Array[float]) -> PackedVector2Array:
	if key.x == 0:
		return PackedVector2Array([Vector2(xs[start], ys[key.y]), Vector2(xs[end], ys[key.y])])
	return PackedVector2Array([Vector2(xs[key.y], ys[start]), Vector2(xs[key.y], ys[end])])


## Optional style changes appearance only. Collision/build rules still use kind.
func _surface_color(kind: String, style: String, is_rice_paddy: bool) -> Color:
	match style:
		"salt_pan":
			return Color("a7b8b2")
		"estuary":
			return Color("7898a1")
		"shore":
			return Color("c0b596")
		"dry_ground":
			return Color("b8b29b")
	if is_rice_paddy:
		return Color("b8ae7c")
	return COLORS[kind]


func _bake_surface_detail(item: Dictionary, points: PackedVector2Array,
		parent: Node2D) -> void:
	var style: String = item.get("style", "")
	var bounds := _polygon_bounds(points)
	match style:
		"salt_pan":
			# Pale crystallisation beds inside the real salt-water/lowland polygon.
			# The fine marks do not create walkable dikes or subtract collision.
			_village_line("SaltBedEdge", _closed(points), Color("e0dfcb"), 3.0, parent)
			for x in range(int(bounds.position.x) + 48, int(bounds.end.x), 48):
				_surface_detail_line(parent, "SaltBedDivider", Vector2(x, bounds.position.y + 8),
					Vector2(x, bounds.end.y - 8), points, Color("cbd2bf"), 2.0)
			for y in range(int(bounds.position.y) + 48, int(bounds.end.y), 48):
				_surface_detail_line(parent, "SaltBedDivider", Vector2(bounds.position.x + 8, y),
					Vector2(bounds.end.x - 8, y), points, Color("cbd2bf"), 2.0)
		"rice_paddy":
			for x in range(int(bounds.position.x) + 24, int(bounds.end.x), 32):
				for y in range(int(bounds.position.y) + 20, int(bounds.end.y), 32):
					var center := Vector2(x, y)
					if Geometry2D.is_point_in_polygon(center, points):
						_village_line("RiceShoot", PackedVector2Array([
							center + Vector2(-4, 3), center, center + Vector2(4, 3)]),
							Color("7e9067"), 1.5, parent)
		"estuary":
			for x in range(int(bounds.position.x) + 40, int(bounds.end.x) - 20, 96):
				for y in range(int(bounds.position.y) + 36, int(bounds.end.y) - 12, 72):
					_surface_detail_line(parent, "EstuaryRipple", Vector2(x, y),
						Vector2(x + 28, y), points, Color("a7c0c3"), 1.3)
		"shore":
			for x in range(int(bounds.position.x) + 28, int(bounds.end.x), 80):
				for y in range(int(bounds.position.y) + 24, int(bounds.end.y), 64):
					_surface_detail_line(parent, "ShoreSand", Vector2(x, y),
						Vector2(x + 9, y + 2), points, Color("a99f84"), 1.5)


func _surface_detail_line(parent: Node2D, node_name: String, start: Vector2,
		end: Vector2, boundary: PackedVector2Array, color: Color, width: float) -> void:
	# Every sampled point stays inside the source polygon, including concave banks.
	for index in range(9):
		if not Geometry2D.is_point_in_polygon(start.lerp(end, index / 8.0), boundary):
			return
	_village_line(node_name, PackedVector2Array([start, end]), color, width, parent)


func _bake_refuge() -> void:
	var item: Dictionary = layout.get("refuge_core", {})
	if item.is_empty():
		return
	var core := Node2D.new()
	core.name = "RefugeCore"
	core.set_script(RefugeScript)
	core.set("max_health", int(item["max_health"]))
	core.set("network_role", item["network_role"])
	core.set("grid_cell", Vector2i((Vector2(item["flag"][0], item["flag"][1]) / 32.0).floor()))
	_adopt(core, level)
	for key in ["label", "basis", "destruction_result"]:
		core.set_meta(key, item[key])
	core.set_meta("capacity", int(item["capacity"]))
	for key in ["bounds", "safe_area"]:
		core.set_meta(key, _rect_bounds(item[key]))
	for key in ["flag", "entrance", "arrival"]:
		core.set_meta(key, Vector2(item[key][0], item[key][1]))
	for folder_name in ["Ground", "Structures", "Details"]:
		var folder := Node2D.new()
		folder.name = folder_name
		_adopt(folder, core)
	var ground := core.get_node("Ground")
	var structures := core.get_node("Structures")
	var details := core.get_node("Details")
	_village_polygon("Courtyard", _rect(item["bounds"]), Color("c8c1aa"), ground)
	var safe := _rect_bounds(item["safe_area"])
	_village_polygon("ShelterArea", _rect(item["safe_area"]), Color("adb7a6"), ground)
	# Bedrolls mark empty shelter capacity, rather than already rescued civilians.
	for index in int(item["capacity"]):
		var x: float = safe.position.x + 4 + (index % 2) * 32
		var y: float = safe.position.y + 4 + floorf(index / 2.0) * 12
		_village_polygon("Bedroll" + str(index + 1), _rect([x, y, 24, 8]), Color("d5d9c9"), ground)
	for raw in item["structures"]:
		_bake_house(raw, structures)
	for raw in item["walls"]:
		var piece: Dictionary = raw
		var points := _rect(piece["rect"])
		_village_polygon(piece["name"], points, Color("9b9e90"), structures)
		_collision(piece["name"], points)
	var flag: Vector2 = core.get_meta("flag")
	var base := _rect([flag.x - 16, flag.y - 16, 32, 32])
	_village_polygon("FlagBase", base, Color("c7b988"), ground)
	_village_line("FlagBaseEdge", _closed(base), Color("9b8659"), 2, ground)
	_village_line("FlagPole", PackedVector2Array([flag, flag + Vector2(0, -32)]), Color("695e4a"), 3, details)
	_village_polygon("VolunteerBanner", PackedVector2Array([
		flag + Vector2(0, -32), flag + Vector2(24, -27), flag + Vector2(0, -19)]), Color("955b47"), details)
	var entry: Vector2 = core.get_meta("entrance")
	_village_line("EntranceThreshold", PackedVector2Array([
		entry - Vector2(28, 0), entry + Vector2(28, 0)]), Color("e2d8b6"), 5, details)
	var arrival: Vector2 = core.get_meta("arrival")
	_village_line("ArrivalRing", _closed(_ellipse(Rect2(arrival - Vector2(9, 9), Vector2(18, 18)), 20)),
		Color("4e7a65"), 2, details)


func _bake_villages() -> void:
	# All village content is static geometry; capacity is configuration, not rescued state.
	var villages: Array = layout.get("villages", [])
	if villages.is_empty():
		return
	var village_folder := Node2D.new()
	village_folder.name = "Villages"
	_adopt(village_folder, level)
	var village_nodes: Dictionary = {}
	for raw in villages:
		var item: Dictionary = raw
		var village := Node2D.new()
		village.name = item["name"]
		_adopt(village, village_folder)
		village_nodes[str(item["name"])] = village
		for key in ["label", "kind", "capacity", "route", "basis"]:
			village.set_meta(key, item[key])
		for key in ["assembly", "signal_site", "entry"]:
			var point: Array = item[key]
			village.set_meta(key, Vector2(point[0], point[1]))
		if item.has("day_work_paths"):
			var work_paths: Array[PackedVector2Array] = []
			for path in item["day_work_paths"]:
				work_paths.append(_points(path))
			village.set_meta("day_work_paths", work_paths)
		for folder_name in ["GroundMarks", "Structures", "Props"]:
			var folder := Node2D.new()
			folder.name = folder_name
			_adopt(folder, village)
		if not compact:
			_bake_village_marks(village)
	for raw in layout.get("structures", []):
		var item: Dictionary = raw
		var village: Node2D = village_nodes[str(item["village"])]
		_bake_house(item, village.get_node("Structures"))
	for raw in layout.get("props", []):
		var item: Dictionary = raw
		if not item.has("village"):
			continue
		var village: Node2D = village_nodes[str(item["village"])]
		_bake_village_prop(item, village.get_node("Props"))


func _bake_landscape_props() -> void:
	var landscape: Node2D = null
	for raw in layout.get("props", []):
		var item: Dictionary = raw
		if item.has("village"):
			continue
		if landscape == null:
			landscape = Node2D.new()
			landscape.name = "Landscape"
			_adopt(landscape, level)
		_bake_village_prop(item, landscape)


func _bake_village_marks(village: Node2D) -> void:
	var marks := village.get_node("GroundMarks")
	var assembly: Vector2 = village.get_meta("assembly")
	var circle := _ellipse(Rect2(assembly - Vector2(22, 22), Vector2(44, 44)), 24)
	_village_polygon("AssemblyArea", circle, Color(0.44, 0.65, 0.53, 0.28), marks)
	_village_line("AssemblyRing", _closed(circle), Color("4e7a65"), 2.5, marks)
	# Three inset rings mark capacity slots, not spawned or rescued villagers.
	for index in 3:
		var center := assembly + Vector2((index - 1) * 10, 0)
		var slot := _ellipse(Rect2(center - Vector2(3, 3), Vector2(6, 6)), 8)
		_village_line("CapacitySlot" + str(index + 1), _closed(slot), Color("4e7a65"), 1.5, marks)
	var signal_site: Vector2 = village.get_meta("signal_site")
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point: Vector2 = signal_site + corner * 13
		_village_line("SignalCorner", PackedVector2Array([
			point - Vector2(corner.x * 8, 0), point, point - Vector2(0, corner.y * 8)]),
			Color("967b3f"), 2.5, marks)
	_village_line("SignalReservation", PackedVector2Array([
		signal_site + Vector2(-4, 0), signal_site + Vector2(4, 0)]),
		Color("967b3f"), 2, marks)


func _bake_house(item: Dictionary, parent: Node) -> void:
	var name: String = item["name"]
	var box := _rect_bounds(item["rect"])
	var points := _rect(item["rect"])
	var shadow := points.duplicate()
	for index in shadow.size():
		shadow[index] += Vector2(5, 6)
	_village_polygon(name + "Shadow", shadow, Color(0.16, 0.2, 0.18, 0.24), parent)
	var house := _village_polygon(name, points, Color("727e79"), parent)
	house.set_meta("footprint", box)
	for key in ["kind", "village", "basis"]:
		if item.has(key):
			house.set_meta(key, item[key])
	var inset := box.grow(-3)
	var ridge_y := inset.get_center().y
	var is_shed: bool = item["kind"] == "shed"
	_village_polygon("RoofNorth", _rect([
		inset.position.x, inset.position.y, inset.size.x, inset.size.y / 2]),
		Color("aaa995") if is_shed else Color("bec3bb"), house)
	_village_polygon("RoofSouth", _rect([
		inset.position.x, ridge_y, inset.size.x, inset.size.y / 2]),
		Color("919684") if is_shed else Color("9da79f"), house)
	_village_line("Ridge", PackedVector2Array([
		Vector2(inset.position.x, ridge_y), Vector2(inset.end.x, ridge_y)]),
		Color("62716b"), 2, house)
	_village_line("WallOutline", _closed(points), Color("52635b"), 1.7, house)
	var facing_data: Array = item.get("facing", [0, 1])
	var facing := Vector2(facing_data[0], facing_data[1]).normalized()
	var door := box.get_center() + facing * box.size / 2
	var side := Vector2(-facing.y, facing.x) * 6
	_village_line("Door", PackedVector2Array([door - side, door + side]),
		Color("d1b687"), 4, house)
	house.set_meta("facing", facing)
	_collision(name, points)


func _bake_village_prop(item: Dictionary, parent: Node) -> void:
	var name: String = item["name"]
	var box := _rect_bounds(item["rect"])
	var points := _rect(item["rect"])
	var kind: String = item["kind"]
	var prop := Node2D.new()
	prop.name = name
	_adopt(prop, parent)
	for key in ["kind", "village", "basis"]:
		if item.has(key):
			prop.set_meta(key, item[key])
	var blocking: bool = item.get("blocking", kind == "tree")
	prop.set_meta("footprint", box)
	prop.set_meta("blocking", blocking)
	prop.set_meta("decorative", not blocking)
	var start := box.position
	var end := box.end
	var center := box.get_center()
	match kind:
		"hay":
			var pile := PackedVector2Array([
				Vector2(start.x, end.y), Vector2(start.x + box.size.x * 0.15, center.y),
				Vector2(center.x, start.y), Vector2(end.x - box.size.x * 0.15, center.y),
				Vector2(end.x, end.y)])
			_village_polygon("Hay", pile, Color("bdad76"), prop)
			_village_line("HayEdge", _closed(pile), Color("8e805a"), 1.5, prop)
			_village_line("Binding", PackedVector2Array([
				Vector2(center.x, start.y + 3), Vector2(center.x, end.y - 2)]),
				Color("8e805a"), 1.5, prop)
		"net":
			_village_polygon("Net", points, Color(0.3, 0.42, 0.42, 0.2), prop)
			_village_line("Frame", _closed(points), Color("626f64"), 2.5, prop)
			for index in range(1, 4):
				var fraction := index / 4.0
				_village_line("NetWarp", PackedVector2Array([
					Vector2(lerpf(start.x, end.x, fraction), start.y),
					Vector2(lerpf(start.x, end.x, fraction), end.y)]), Color("849388"), 1, prop)
				_village_line("NetWeft", PackedVector2Array([
					Vector2(start.x, lerpf(start.y, end.y, fraction)),
					Vector2(end.x, lerpf(start.y, end.y, fraction))]), Color("849388"), 1, prop)
		"boat":
			var hull := PackedVector2Array([
				Vector2(center.x, start.y), Vector2(end.x, start.y + box.size.y * 0.25),
				Vector2(end.x, end.y - box.size.y * 0.2), Vector2(center.x, end.y),
				Vector2(start.x, end.y - box.size.y * 0.2),
				Vector2(start.x, start.y + box.size.y * 0.25)])
			_village_polygon("Hull", hull, Color("948b76"), prop)
			_village_line("Gunwale", _closed(hull), Color("5c6a64"), 2, prop)
			for fraction in [0.35, 0.65]:
				var y: float = lerpf(start.y, end.y, fraction)
				_village_line("Seat", PackedVector2Array([
					Vector2(start.x + 3, y), Vector2(end.x - 3, y)]), Color("c0b89e"), 2.5, prop)
		"salt":
			_village_polygon("SaltMat", points, Color("9f9b83"), prop)
			for index in 3:
				var x: float = start.x + box.size.x * (index + 0.5) / 3
				var mound := PackedVector2Array([
					Vector2(x - box.size.x / 7, end.y - 3), Vector2(x, start.y + 3),
					Vector2(x + box.size.x / 7, end.y - 3)])
				_village_polygon("SaltPile", mound, Color("deded0"), prop)
		"wood":
			for index in 4:
				var y: float = start.y + box.size.y * (index + 0.5) / 4
				_village_line("Log", PackedVector2Array([
					Vector2(start.x + 2, y), Vector2(end.x - 2, y)]), Color("8d8169"), 3, prop)
		"dock":
			# A visual landing never subtracts from water collision like a bridge does.
			_village_polygon("Dock", points, Color("aa9f83"), prop)
			_village_line("DockEdge", _closed(points), Color("657369"), 2, prop)
			for y in range(int(start.y) + 6, int(end.y), 8):
				_village_line("Plank", PackedVector2Array([
					Vector2(start.x + 1, y), Vector2(end.x - 1, y)]), Color("8e896f"), 1.5, prop)
			for x in [start.x + 3, end.x - 3]:
				for y in [start.y + 3, end.y - 3]:
					_village_polygon("MooringPost", _rect([x - 2, y - 2, 4, 4]), Color("5d6253"), prop)
		"tree":
			# This closed undergrowth patch marks the exact blocking footprint.
			_village_polygon("Undergrowth", points, Color("8b9479"), prop)
			var canopy := _ellipse(box.grow(-2), 12)
			_village_polygon("TreeShadow", _ellipse(box.grow(-1), 12), Color("717e6d"), prop)
			_village_polygon("TreeCrown", canopy, Color("748b70"), prop)
			_village_polygon("TreeLight", _ellipse(Rect2(
				box.position + box.size * 0.12, box.size * 0.62), 10), Color("90a17d"), prop)
			_village_line("Trunk", PackedVector2Array([
				center + Vector2(0, box.size.y * 0.05),
				center + Vector2(0, box.size.y * 0.32)]), Color("695f47"), 3.0, prop)
		"reeds":
			for x in range(int(start.x) + 7, int(end.x) - 2, 15):
				for y in range(int(start.y) + 7, int(end.y) - 2, 17):
					var stalk := Vector2(x, y)
					_village_line("ReedStalk", PackedVector2Array([
						stalk + Vector2(-4, 6), stalk, stalk + Vector2(5, 5)]), Color("788d77"), 1.6, prop)
					_village_line("ReedHead", PackedVector2Array([
						stalk + Vector2(0, -3), stalk + Vector2(0, 3)]), Color("a7a07b"), 2.2, prop)
		"vegetables":
			_village_polygon("Patch", points, Color("999e7e"), prop)
			for y in range(int(start.y) + 6, int(end.y), 10):
				_village_line("Row", PackedVector2Array([
					Vector2(start.x + 3, y), Vector2(end.x - 3, y)]), Color("788b6d"), 3, prop)
	if blocking:
		_collision(name, points)


func _ellipse(box: Rect2, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in segments:
		var angle := TAU * index / segments
		points.append(box.get_center() + Vector2(cos(angle), sin(angle)) * box.size / 2)
	return points


func _village_polygon(node_name: String, points: PackedVector2Array,
		color: Color, parent: Node) -> Polygon2D:
	var polygon := Polygon2D.new()
	polygon.name = node_name
	polygon.polygon = points
	polygon.color = color
	_adopt(polygon, parent)
	return polygon


func _village_line(node_name: String, points: PackedVector2Array,
		color: Color, width: float, parent: Node) -> void:
	var line := Line2D.new()
	line.name = node_name
	line.points = points
	line.default_color = color
	line.width = width
	line.antialiased = true
	_adopt(line, parent)


func _bake_mask() -> void:
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(32, 32)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(0, "terrain")
	tiles.set_custom_data_layer_type(0, TYPE_STRING)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(1, "buildable")
	tiles.set_custom_data_layer_type(1, TYPE_BOOL)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = load("res://data/maps/terrain_mask.svg")
	atlas.texture_region_size = Vector2i(32, 32)
	tiles.add_source(atlas, 0)
	for index in layout["terrain_kinds"].size():
		var kind: String = layout["terrain_kinds"][index]
		atlas.create_tile(Vector2i(index, 0))
		var tile := atlas.get_tile_data(Vector2i(index, 0), 0)
		tile.set_custom_data("terrain", kind)
		tile.set_custom_data("buildable", kind in ["plain", "field"])
		if compact and kind in ["plain", "field"]:
			# Occupied ground keeps its real terrain identity; placement is a
			# separate property rather than a fabricated reserved terrain kind.
			atlas.create_alternative_tile(Vector2i(index, 0), 1)
			var occupied_tile := atlas.get_tile_data(Vector2i(index, 0), 1)
			occupied_tile.set_custom_data("terrain", kind)
			occupied_tile.set_custom_data("buildable", false)
	var mask := TileMapLayer.new()
	mask.name = "TerrainMask"
	mask.tile_set = tiles
	mask.visible = false
	mask.modulate.a = 0.62
	_adopt(mask, level)
	var blocked: Dictionary = {}
	var blocked_cells: Array = layout.get("blocked_cells", [])
	for index in range(0, blocked_cells.size(), 2):
		blocked[Vector2i(blocked_cells[index], blocked_cells[index + 1])] = true
	var cells: Array = layout["cells"]
	for index in range(0, cells.size(), 3):
		var cell := Vector2i(cells[index], cells[index + 1])
		var kind_index: int = cells[index + 2]
		var kind: String = layout["terrain_kinds"][kind_index]
		var alternative: int = 1 if compact and blocked.has(cell) and kind in ["plain", "field"] else 0
		mask.set_cell(cell, 0, Vector2i(kind_index, 0), alternative)


func _add_water_collision(points: PackedVector2Array) -> void:
	# Bridges subtract from water collision, so visual and physical crossings agree.
	var remaining: Array[PackedVector2Array] = [points]
	for raw in layout["bridges"]:
		var item: Dictionary = raw
		var next: Array[PackedVector2Array] = []
		for piece in remaining:
			next.append_array(Geometry2D.clip_polygons(piece, _rect(item["rect"])))
		remaining = next
	for i in remaining.size():
		_collision("Water", remaining[i])


func _adopt(node: Node, parent: Node) -> void:
	parent.add_child(node, true)
	node.owner = level


func _points(array: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in array:
		result.append(Vector2(p[0], p[1]))
	return result


func _rect(r: Array) -> PackedVector2Array:
	return PackedVector2Array([Vector2(r[0], r[1]), Vector2(r[0] + r[2], r[1]),
		Vector2(r[0] + r[2], r[1] + r[3]), Vector2(r[0], r[1] + r[3])])


func _rect_bounds(r: Array) -> Rect2:
	return Rect2(r[0], r[1], r[2], r[3])


func _polygon_bounds(points: PackedVector2Array) -> Rect2:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	return bounds


func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var result := points.duplicate()
	result.append(points[0])
	return result


func _polygon(node_name: String, points: PackedVector2Array, color: Color, folder: String) -> Polygon2D:
	var polygon := Polygon2D.new()
	polygon.name = node_name
	polygon.polygon = points
	polygon.color = color
	_adopt(polygon, folders[folder])
	return polygon


func _line(node_name: String, points: PackedVector2Array, color: Color, width: float, folder: String) -> void:
	var line := Line2D.new()
	line.name = node_name
	line.points = points
	line.default_color = color
	line.width = width
	line.antialiased = true
	_adopt(line, folders[folder])


func _collision(node_name: String, points: PackedVector2Array) -> void:
	var collision := CollisionPolygon2D.new()
	collision.name = node_name
	collision.polygon = points
	_adopt(collision, folders["Collisions"])
