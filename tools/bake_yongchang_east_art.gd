extends SceneTree
## Offline visual sample authoring. Does not modify the graybox or its geometry.

const SAMPLE_BOUNDS := Rect2(1280, 1184, 1280, 864)
const OUTPUT_SCENE := "res://scenes/levels/yongchang_east_art.tscn"
const TILESET_PATH := "res://data/maps/yongchang_art_tileset.tres"
const ART_PATH := "res://assets/art/terrain/"

var sample: Node2D
var layout: Dictionary
var clip_polygon: PackedVector2Array
var textures: Dictionary = {}
var serial: int = 0


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	layout = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/maps/yongchang_layout.json"))
	clip_polygon = _rectangle(SAMPLE_BOUNDS)
	sample = Node2D.new()
	sample.name = "EastArt"
	sample.set_meta("sample_bounds", SAMPLE_BOUNDS)
	sample.set_meta("purpose", "Local visual sample; graybox owns rules and collisions.")
	for key in ["water", "dirt", "stone", "wall_top", "wall_face"]:
		textures[key] = load(ART_PATH + key + ".svg")
	_bake_ground()
	_bake_fields()
	_bake_roads()
	_bake_water()
	_bake_bridges()
	_bake_walls()
	_bake_gate_details()
	var packed := PackedScene.new()
	var result := packed.pack(sample)
	if result == OK:
		result = ResourceSaver.save(packed, OUTPUT_SCENE)
	print("East art sample: ", error_string(result), "; visual nodes: ",
		sample.get_child_count())
	sample.free()
	quit(0 if result == OK else 1)


func _bake_ground() -> void:
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(32, 32)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = load(ART_PATH + "yongchang_tiles.svg")
	atlas.texture_region_size = Vector2i(32, 32)
	tiles.add_source(atlas, 0)
	for x in range(8):
		for y in range(4):
			atlas.create_tile(Vector2i(x, y))
	ResourceSaver.save(tiles, TILESET_PATH, ResourceSaver.FLAG_CHANGE_PATH)
	var ground := TileMapLayer.new()
	ground.name = "GroundTiles"
	ground.tile_set = ResourceLoader.load(TILESET_PATH, "TileSet", ResourceLoader.CACHE_MODE_REPLACE)
	ground.collision_enabled = false
	ground.navigation_enabled = false
	_adopt(ground)
	var variations := RandomNumberGenerator.new()
	variations.seed = 1560
	for y in range(int(SAMPLE_BOUNDS.position.y / 32), int(SAMPLE_BOUNDS.end.y / 32)):
		for x in range(int(SAMPLE_BOUNDS.position.x / 32), int(SAMPLE_BOUNDS.end.x / 32)):
			var cell := Vector2i(x, y)
			var point := Vector2(cell) * 32 + Vector2(16, 16)
			var kind: int = 0
			for raw in layout["surfaces"]:
				if raw["kind"] == "field" and Geometry2D.is_point_in_polygon(
					point, _points(raw["points"])):
					kind = 3
			var variant := variations.randi_range(0, 3)
			ground.set_cell(cell, 0, Vector2i(kind, variant))
	# A worn, paved yard inside the barbican; no new gameplay occupancy.
	var yard := _rectangle(Rect2(1804, 1416, 168, 200))
	_polygon("BarbicanYard", yard, Color("d1c5a3"), "stone")


func _bake_fields() -> void:
	for raw in layout["surfaces"]:
		if raw["kind"] != "field":
			continue
		var points := _points(raw["points"])
		if Geometry2D.intersect_polygons(points, clip_polygon).is_empty():
			continue
		_line("FieldEarth", _closed(points), Color("998455"), 5)
		_line("FieldRim", _closed(points), Color("b8ab76"), 2)


func _bake_roads() -> void:
	for raw in layout["roads"]:
		var points := _points(raw["points"])
		var width: float = raw["width"]
		for i in range(points.size() - 1):
			var a := points[i]
			var b := points[i + 1]
			var offset := (b - a).normalized().orthogonal() * width * 0.5
			_polygon("RoadShoulder", PackedVector2Array([
				a + offset * 1.22, b + offset * 1.22,
				b - offset * 1.22, a - offset * 1.22]), Color("b1a879"))
			_polygon("Road", PackedVector2Array([
				a + offset, b + offset, b - offset, a - offset]), Color.WHITE, "dirt")


func _bake_water() -> void:
	for raw in layout["surfaces"]:
		if raw["kind"] != "water":
			continue
		var points := _points(raw["points"])
		if Geometry2D.intersect_polygons(points, clip_polygon).is_empty():
			continue
		# Exact banks follow the accepted sub-cell polygons, not the 32-unit mask.
		_line("EarthBank", _closed(points), Color("827b57"), 8)
		_polygon("Water", points, Color.WHITE, "water")
		_line("BankStone", _closed(points), Color("c6c5a0"), 2)
		_line("BankShade", _closed(points), Color(0.15, 0.29, 0.29, 0.38), 0.8)


func _bake_bridges() -> void:
	for raw in layout["bridges"]:
		var r: Array = raw["rect"]
		var rect := Rect2(r[0], r[1], r[2], r[3])
		if not SAMPLE_BOUNDS.intersects(rect):
			continue
		_polygon("BridgeShadow", _rectangle(Rect2(
			rect.position + Vector2(4, 5), rect.size)), Color(0.14, 0.22, 0.19, 0.28))
		_polygon("Bridge", _rectangle(rect), Color.WHITE, "stone")
		var vertical := rect.size.y >= rect.size.x
		for sign_value in [-1, 1]:
			var offset := rect.size * 0.5
			if vertical:
				var x: float = rect.get_center().x + sign_value * (offset.x - 2)
				_line("BridgeCoping", PackedVector2Array([
					Vector2(x, rect.position.y), Vector2(x, rect.end.y)]), Color("ddd7b7"), 4)
			else:
				var y: float = rect.get_center().y + sign_value * (offset.y - 2)
				_line("BridgeCoping", PackedVector2Array([
					Vector2(rect.position.x, y), Vector2(rect.end.x, y)]), Color("ddd7b7"), 4)


func _bake_walls() -> void:
	for raw in layout["walls"] + layout["towers"]:
		var r: Array = raw["rect"]
		var rect := Rect2(r[0], r[1], r[2], r[3])
		if not SAMPLE_BOUNDS.intersects(rect):
			continue
		var footprint := _rectangle(rect)
		var top := footprint.duplicate()
		for i in range(top.size()):
			top[i] += Vector2(-3, -10)
		_polygon("WallShadow", _rectangle(Rect2(
			rect.position + Vector2(7, 9), rect.size)), Color(0.16, 0.21, 0.16, 0.30))
		_polygon("WallEastFace", PackedVector2Array([
			top[1], footprint[1], footprint[2], top[2]]), Color("a7a995"), "wall_face")
		_polygon("WallSouthFace", PackedVector2Array([
			top[2], footprint[2], footprint[3], top[3]]), Color.WHITE, "wall_face")
		_polygon("WallTop", top, Color.WHITE, "wall_top")
		_line("WallHighlight", PackedVector2Array([top[3], top[0], top[1]]), Color("e0d9b7"), 1.8)
		if rect.size.y > rect.size.x:
			for y in range(int(maxf(rect.position.y, SAMPLE_BOUNDS.position.y)),
				int(minf(rect.end.y, SAMPLE_BOUNDS.end.y)), 24):
				_polygon("Battlement", _rectangle(Rect2(rect.position.x - 4, y - 12, 7, 10)),
					Color("c4c3a6"), "wall_top")
		else:
			for x in range(int(rect.position.x), int(rect.end.x), 24):
				_polygon("Battlement", _rectangle(Rect2(x - 3, rect.position.y - 13, 10, 6)),
					Color("c4c3a6"), "wall_top")


func _bake_gate_details() -> void:
	# Open leaves lie beside the passage, so the 48-unit openings remain legible.
	for y in [1480.0, 1528.0]:
		_line("InnerGateLeaf", PackedVector2Array([
			Vector2(1788, y), Vector2(1769, y)]), Color("705b40"), 4)
	for x in [1868.0, 1916.0]:
		_line("OuterGateLeaf", PackedVector2Array([
			Vector2(x, 1624), Vector2(x, 1641)]), Color("705b40"), 4)
	# Small reeds use the bank as a visual anchor and stay clear of the bridge.
	for y in range(1750, 2020, 43):
		for i in range(3):
			var p := Vector2(1866 + i * 2, y + i * 3)
			_line("Reed", PackedVector2Array([p, p + Vector2(-2 + i * 2, -8)]),
				Color("6d825b"), 1.8)


func _polygon(node_name: String, points: PackedVector2Array, color: Color,
	texture_name: String = "") -> void:
	for piece in Geometry2D.intersect_polygons(points, clip_polygon):
		var polygon := Polygon2D.new()
		polygon.name = node_name + str(serial)
		serial += 1
		polygon.polygon = piece
		polygon.color = color
		if not texture_name.is_empty():
			polygon.texture = textures[texture_name]
			polygon.uv = piece
			polygon.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		_adopt(polygon)


func _line(node_name: String, points: PackedVector2Array, color: Color, width: float) -> void:
	for piece in Geometry2D.intersect_polyline_with_polygon(points, clip_polygon):
		var line := Line2D.new()
		line.name = node_name + str(serial)
		serial += 1
		line.points = piece
		line.default_color = color
		line.width = width
		line.antialiased = true
		_adopt(line)


func _adopt(node: Node) -> void:
	sample.add_child(node)
	node.owner = sample


func _points(raw: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for p in raw:
		points.append(Vector2(p[0], p[1]))
	return points


func _rectangle(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])


func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var closed := points.duplicate()
	closed.append(points[0])
	return closed
