extends SceneTree
## Offline authoring tool. The resulting scene is editable without this tool.

const LevelScript = preload("res://scripts/levels/yongchang_graybox.gd")
const COLORS := {
	"plain": Color("b5b9b1"), "field": Color("a1a99b"),
	"slope": Color("929b90"), "ridge": Color("646f69"),
	"wetland": Color("9aa9a5"), "water": Color("768f98"),
}
var level: Node2D
var folders: Dictionary = {}
var layout: Dictionary


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var file := FileAccess.open("res://data/maps/yongchang_layout.json", FileAccess.READ)
	if file == null:
		push_error("Run generate_yongchang_layout.py first.")
		quit(1)
		return
	layout = JSON.parse_string(file.get_as_text())
	level = Node2D.new()
	level.name = "YongchangGraybox"
	level.set_script(LevelScript)
	level.set_meta("basis", "Documented topology; approximate positions; inferred surroundings. See docs/YONGCHANG_MAP.md")
	level.set_meta("route_graph", layout["graph"])
	for folder_name in ["Terrain", "Roads", "Water", "Bridges", "Fortifications", "Details", "Routes", "Markers"]:
		var folder := Node2D.new()
		folder.name = folder_name
		_adopt(folder, level)
		folders[folder_name] = folder
	var body := StaticBody2D.new()
	body.name = "Collisions"
	body.collision_layer = 1
	_adopt(body, level)
	folders["Collisions"] = body
	for raw in layout["surfaces"]:
		var item: Dictionary = raw
		var points := _points(item["points"])
		var kind: String = item["kind"]
		var polygon := _polygon(item["name"], points, COLORS[kind], "Water" if kind == "water" else "Terrain")
		polygon.set_meta("evidence", item["basis"])
		if kind == "water":
			_add_water_collision(points)
			_line(item["name"] + "Bank", _closed(points), Color("607a83"), 2, "Water")
		elif kind == "ridge":
			_collision(item["name"], points)
		elif kind == "field":
			_line(item["name"] + "Boundary", _closed(points), Color("8c988c"), 2, "Terrain")
			var box := Rect2(points[0], points[2] - points[0])
			for y in range(int(box.position.y) + 36, int(box.end.y), 40):
				_line(item["name"] + "Furrow" + str(y), PackedVector2Array([
					Vector2(box.position.x + 12, y), Vector2(box.end.x - 12, y)]), Color("94a08f"), 2, "Terrain")
	for raw in layout["roads"]:
		var item: Dictionary = raw
		_line(item["name"] + "Edge", _points(item["points"]), Color("a8ab9f"), item["width"] + 5, "Roads")
		_line(item["name"], _points(item["points"]), Color("cac7b7"), item["width"], "Roads")
	for raw in layout["bridges"]:
		var item: Dictionary = raw
		var points := _rect(item["rect"])
		var polygon := _polygon(item["name"], points, Color("dad8c9"), "Bridges")
		polygon.set_meta("evidence", item["basis"])
		_line(item["name"] + "Edge", _closed(points), Color("5b6a69"), 2.5, "Bridges")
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
		_adopt(path, folders["Routes"])
	_bake_mask()
	var packed := PackedScene.new()
	var result := packed.pack(level)
	if result == OK:
		DirAccess.make_dir_recursive_absolute("res://scenes/levels")
		result = ResourceSaver.save(packed, "res://scenes/levels/yongchang_graybox.tscn")
	print("Yongchang bake: ", error_string(result), "; nodes: ", level.find_children("*", "", true, false).size())
	level.free()
	quit(0 if result == OK else 1)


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
	var mask := TileMapLayer.new()
	mask.name = "TerrainMask"
	mask.tile_set = tiles
	mask.visible = false
	mask.modulate.a = 0.62
	_adopt(mask, level)
	var cells: Array = layout["cells"]
	for index in range(0, cells.size(), 3):
		mask.set_cell(Vector2i(cells[index], cells[index + 1]), 0, Vector2i(cells[index + 2], 0))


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
