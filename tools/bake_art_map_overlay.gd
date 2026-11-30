extends SceneTree
## Bakes the generated sprite art into a standalone visual overlay for the compact map.
## Reads the compact layout JSON and the sprite manifest; emits one scene that the entry
## attaches beside the graybox visuals. Gameplay groups (TerrainMask, Collisions, Routes,
## Markers) are never touched, and the graybox scene is not modified.
## Run: godot --headless --path . --script res://tools/bake_art_map_overlay.gd

const LAYOUT_PATH := "res://data/maps/yongchang_compact_layout.json"
const MANIFEST_PATH := "res://data/art/sprites.json"
const OUTPUT_PATH := "res://scenes/levels/yongchang_art_overlay.tscn"

# Layout structures/props keep graybox footprints, so each art sprite gets its own scale.
var manifest: Dictionary
var serial: int = 0


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_PATH))
	var root := Node2D.new()
	root.name = "ArtOverlay"
	root.set_meta("purpose", "Generated art for walls, structures, towers, props and fields; graybox owns rules.")
	# Wall strips go down first so towers, gates and structures paint over them.
	for wall: Dictionary in layout["walls"]:
		var rect: Array = wall["rect"]
		_fill_rect_region(root, "tile_wall_h" if rect[3] <= rect[2] else "tile_wall_v",
			Rect2(rect[0], rect[1], rect[2], rect[3]))
	for structure: Dictionary in layout["structures"]:
		_place_structure(root, structure)
	var refuge: Dictionary = layout["refuge_core"]
	_place(root, "ancestral_complex", _front_centre(refuge["bounds"]), 1.0)
	for tower: Dictionary in layout["towers"]:
		var rect: Array = tower["rect"]
		var sprite_name := "bastion_64x64" if rect[2] > 48.0 else "bastion_48x48"
		_place(root, sprite_name, _front_centre(rect), 1.0)
	for prop: Dictionary in layout["props"]:
		_place_prop(root, prop)
	var fields: int = 0
	for surface: Dictionary in layout["surfaces"]:
		fields += _fill_surface(root, surface)
	var packed := PackedScene.new()
	var result := packed.pack(root)
	if result == OK:
		result = ResourceSaver.save(packed, OUTPUT_PATH)
	print("Art overlay: ", error_string(result), "; sprites: ", root.get_child_count(),
		" (fields: ", fields, ")")
	root.free()
	quit(0 if result == OK else 1)


func _front_centre(rect: Array) -> Vector2:
	return Vector2(rect[0] + rect[2] * 0.5, rect[1] + rect[3])


func _place(root: Node2D, sprite_name: String, at: Vector2, scale_factor: float) -> void:
	var entry: Dictionary = manifest["sprites"][sprite_name]
	var sprite := Sprite2D.new()
	sprite.name = "%s_%d" % [sprite_name, serial]
	serial += 1
	sprite.texture = load(entry["path"])
	sprite.centered = false
	sprite.offset = -Vector2(entry["anchor"][0], entry["anchor"][1])
	sprite.scale = Vector2.ONE * scale_factor * 0.25
	sprite.position = at
	root.add_child(sprite)
	sprite.owner = root



func _place_structure(root: Node2D, structure: Dictionary) -> void:
	var rect: Array = structure["rect"]
	var size := Vector2(rect[2], rect[3])
	var facing_back: bool = structure.get("facing", [0.0, 1.0])[1] < 0.0
	var sprite_name: String
	var scale_factor := 1.0
	match [structure["kind"], int(size.x), int(size.y)]:
		["house", 96, 64]:
			sprite_name = "house_gray_tile_96x64_back" if facing_back else "house_gray_tile_96x64"
		["house", 80, 64]:
			sprite_name = "house_gray_tile_80x64_back" if facing_back else "house_gray_tile_80x64"
		["house", 64, 64]:
			# The compact map has one small cottage; the 80-wide house art scaled to fit.
			sprite_name = "house_gray_tile_80x64_back" if facing_back else "house_gray_tile_80x64"
			scale_factor = size.x / 80.0
		["shed", 80, 64]:
			sprite_name = "shed_thatch_64x48"
			scale_factor = size.x / 64.0
		_:
			push_error("No art for structure %s %s" % [structure["name"], size])
			return
	_place(root, sprite_name, _front_centre(rect), scale_factor)


func _place_prop(root: Node2D, prop: Dictionary) -> void:
	var rect: Array = prop["rect"]
	var size := Vector2(rect[2], rect[3])
	match str(prop["kind"]):
		"hay":
			_place(root, "haystack", _front_centre(rect), _fit(size, 24.0))
		"net":
			_place(root, "net_rack", _front_centre(rect), _fit(size, 32.0))
		"boat":
			_place(root, "boat", _front_centre(rect), _fit(size, 64.0))
		"dock":
			_place(root, "dock_80x24" if size.x >= size.y else "dock_36x60",
				_front_centre(rect), _fit(size, maxf(24.0, size.y)))
		"salt":
			_place(root, "salt_stack", _front_centre(rect), _fit(size, 32.0))
		"tree":
			var variants: Array[String] = ["tree_broadleaf", "tree_broadleaf_small", "tree_cypress"]
			var variant: String = variants[abs(hash(str(prop["name"]))) % variants.size()]
			# Trees keep their authored size; the footprint only marks the trunk.
			_place(root, variant, _front_centre(rect), 1.0)
		"vegetables":
			_fill_rect_region(root, "tile_vegetable", Rect2(rect[0], rect[1], rect[2], rect[3]))
		_:
			pass


func _fit(size: Vector2, art_width: float) -> float:
	return clampf(size.x / art_width, 0.8, 2.4)


func _fill_rect_region(root: Node2D, sprite_name: String, rect: Rect2) -> void:
	var entry: Dictionary = manifest["sprites"][sprite_name]
	var sprite := Sprite2D.new()
	sprite.name = "%s_%d" % [sprite_name, serial]
	serial += 1
	sprite.texture = load(entry["path"])
	sprite.centered = false
	sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	sprite.region_enabled = true
	sprite.region_rect = Rect2(Vector2.ZERO, rect.size * 4.0)
	sprite.scale = Vector2.ONE * 0.25
	sprite.position = rect.position
	root.add_child(sprite)
	sprite.owner = root



func _fill_surface(root: Node2D, surface: Dictionary) -> int:
	if surface["kind"] != "field" and str(surface.get("style", "")) != "salt_pan":
		return 0
	var tile := "tile_salt_pan"
	if surface["kind"] == "field":
		# Flooded and green paddies alternate so a village reads as worked fields.
		tile = "tile_paddy_flooded" if abs(hash(str(surface["name"]))) % 2 == 0 else "tile_paddy_green"
	_fill_polygon(root, tile, surface["points"])
	return 1


func _fill_polygon(root: Node2D, sprite_name: String, raw_points: Array) -> void:
	# Tiles the ground texture inside the accepted layout polygon: UVs repeat every
	# 32 logical units and the polygon clips the rest.
	var entry: Dictionary = manifest["sprites"][sprite_name]
	var polygon := Polygon2D.new()
	polygon.name = "%s_%d" % [sprite_name, serial]
	serial += 1
	polygon.texture = load(entry["path"])
	polygon.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for raw in raw_points:
		points.append(Vector2(raw[0], raw[1]))
		uvs.append(Vector2(raw[0], raw[1]) * 4.0)
	polygon.polygon = points
	polygon.uv = uvs
	root.add_child(polygon)
	polygon.owner = root
