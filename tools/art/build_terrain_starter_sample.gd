extends SceneTree
## Offline authoring for a full hand-painted base with independent transparent cutouts.
## Run explicitly after importing the PNGs; the saved scene has no script dependency.

const ART_PATH := "res://assets/art/terrain/terrain_starter_01/"
const SCENE_PATH := "res://scenes/levels/art/terrain_starter_sample.tscn"
const SAMPLE_SIZE := Vector2(768, 512)
const BASE_SCALE := 0.5
const ROAD_HEIGHT := 64.0
const ROAD_CENTER_Y := 256.0
const ROAD_SOURCE_CENTER_Y := 359.0
const BRIDGE_CENTER := Vector2(384, 256)
const CONTENT_ALPHA_THRESHOLD := 128
const ASSET_SIZES := {
	"base_landscape": Vector2i(1536, 1024),
	"road_horizontal": Vector2i(2172, 724),
	"rice_field": Vector2i(1536, 1024),
	"salt_pan": Vector2i(1619, 971),
	"stone_bridge_horizontal": Vector2i(1402, 1122),
}
# Deliberate production bounds at alpha >= 128. Faint model haze must not set the scale.
# The complete PNG still draws outside these bounds, preserving leaf tips and padding.
const CONTENT_RECTS := {
	"road_horizontal": Rect2i(51, 237, 2071, 244),
	"rice_field": Rect2i(275, 165, 966, 689),
	"salt_pan": Rect2i(207, 187, 1206, 588),
	"stone_bridge_horizontal": Rect2i(282, 239, 836, 628),
}

var _sample: Node2D
var _textures: Dictionary = {}


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	if not _load_textures():
		quit(1)
		return
	var directory_error := DirAccess.make_dir_recursive_absolute(SCENE_PATH.get_base_dir())
	if directory_error != OK:
		push_error("Cannot create sample output directory: " + error_string(directory_error))
		quit(1)
		return
	_sample = Node2D.new()
	_sample.name = "TerrainStarterSample"
	_sample.set_meta("purpose", "Hand-painted base with four independent transparent asset types.")
	_sample.set_meta("assembly_mode", "layered_base_with_independent_sprites")
	_sample.set_meta("sample_bounds", Rect2(Vector2.ZERO, SAMPLE_SIZE))
	_sample.set_meta("base_pixels_per_world_unit", 2)
	var base := _make_layer("BaseLayer", 0)
	base.set_meta("purpose", "Approved grass, river water and riverbanks base image.")
	_build_base(base)
	var surfaces := _make_layer("SurfaceLayer", 10)
	surfaces.set_meta("purpose", "Two independent roads, one rice field and four salt pans.")
	_add_road_segment("WestRoad", 0.0, 304.0, surfaces)
	_add_road_segment("EastRoad", 464.0, 768.0, surfaces)
	_add_cutout("RiceField", "rice_field", surfaces, Vector2(160, 112), 176.0)
	var salt_centers := [
		Vector2(556, 374), Vector2(660, 374),
		Vector2(556, 436), Vector2(660, 436),
	]
	for index in range(salt_centers.size()):
		_add_cutout("SaltPan" + str(index + 1), "salt_pan", surfaces, salt_centers[index], 88.0)
	var buildings := _make_layer("BuildingLayer", 20)
	buildings.set_meta("purpose", "Independently placed bridge and future buildings.")
	_add_cutout("StoneBridge", "stone_bridge_horizontal", buildings, BRIDGE_CENTER,
		180.0, Vector2(0.5, 0.4))
	var decorations := _make_layer("DecorationLayer", 30)
	decorations.set_meta("purpose", "Optional independent trees, rocks and boats.")
	var camera := Camera2D.new()
	camera.name = "SampleCamera"
	camera.position = SAMPLE_SIZE * 0.5
	camera.zoom = Vector2(1.25, 1.25)
	camera.set_meta("purpose", "F6 preview camera; disable when reusing in a game scene.")
	_adopt(camera)
	var packed := PackedScene.new()
	var pack_error := packed.pack(_sample)
	if pack_error == OK:
		pack_error = ResourceSaver.save(packed, SCENE_PATH)
	print("Layered terrain sample: ", error_string(pack_error), "; ",
		int(SAMPLE_SIZE.x), "x", int(SAMPLE_SIZE.y), " world units; independent cutouts.")
	_sample.free()
	quit(0 if pack_error == OK else 1)


func _load_textures() -> bool:
	for asset_name: String in ASSET_SIZES:
		var path := ART_PATH + asset_name + ".png"
		if not ResourceLoader.exists(path):
			push_error("Import the sample PNG before building: " + path)
			return false
		var texture := load(path) as Texture2D
		if texture == null or Vector2i(texture.get_size()) != ASSET_SIZES[asset_name]:
			push_error("Unexpected sample image size: " + path + "; expected " +
				str(ASSET_SIZES[asset_name]))
			return false
		if CONTENT_RECTS.has(asset_name):
			if texture.get_image().detect_alpha() == Image.ALPHA_NONE:
				push_error("Sample cutout needs real alpha transparency: " + path)
				return false
			var image_bounds := Rect2i(Vector2i.ZERO, Vector2i(texture.get_size()))
			if not image_bounds.encloses(CONTENT_RECTS[asset_name]):
				push_error("Sample content bounds lie outside the image: " + path)
				return false
		_textures[asset_name] = texture
	return true


func _make_layer(node_name: String, draw_order: int) -> Node2D:
	var layer := Node2D.new()
	layer.name = node_name
	layer.z_index = draw_order
	_adopt(layer)
	return layer


func _make_sprite(node_name: String, asset_name: String) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = _textures[asset_name]
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	return sprite


func _build_base(parent: Node2D) -> void:
	var landscape := _make_sprite("Landscape", "base_landscape")
	landscape.scale = Vector2(BASE_SCALE, BASE_SCALE)
	_adopt(landscape, parent)


func _add_road_segment(node_name: String, start_x: float, end_x: float,
	parent: Node2D) -> void:
	var content: Rect2i = CONTENT_RECTS["road_horizontal"]
	var uniform_scale := ROAD_HEIGHT / float(content.size.y)
	var source_width := (end_x - start_x) / uniform_scale
	var source_start := float(content.position.x) + (float(content.size.x) - source_width) * 0.5
	var road := _make_sprite(node_name, "road_horizontal")
	# Crop the middle of the long source road; never stretch its two axes independently.
	road.region_enabled = true
	road.region_filter_clip_enabled = true
	road.region_rect = Rect2(source_start, 0, source_width, road.texture.get_height())
	road.position = Vector2(start_x, ROAD_CENTER_Y)
	road.offset = Vector2(0, -ROAD_SOURCE_CENTER_Y)
	road.scale = Vector2.ONE * uniform_scale
	road.set_meta("source_content_rect", content)
	road.set_meta("content_alpha_threshold", CONTENT_ALPHA_THRESHOLD)
	road.set_meta("uniform_scale", uniform_scale)
	road.set_meta("visible_road_height", ROAD_HEIGHT)
	road.set_meta("world_span", Vector2(start_x, end_x))
	_adopt(road, parent)


func _add_cutout(node_name: String, asset_name: String, parent: Node2D,
	anchor_position: Vector2, visible_width: float,
	anchor_ratio: Vector2 = Vector2(0.5, 0.5)) -> void:
	var content: Rect2i = CONTENT_RECTS[asset_name]
	var uniform_scale := visible_width / float(content.size.x)
	var source_anchor := Vector2(content.position) + Vector2(content.size) * anchor_ratio
	var sprite := _make_sprite(node_name, asset_name)
	sprite.position = anchor_position
	sprite.offset = -source_anchor
	sprite.scale = Vector2.ONE * uniform_scale
	sprite.set_meta("source_content_rect", content)
	sprite.set_meta("content_alpha_threshold", CONTENT_ALPHA_THRESHOLD)
	sprite.set_meta("source_anchor", source_anchor)
	sprite.set_meta("uniform_scale", uniform_scale)
	sprite.set_meta("visible_content_width", visible_width)
	_adopt(sprite, parent)


func _adopt(node: Node, parent: Node = null) -> void:
	if parent == null:
		parent = _sample
	parent.add_child(node)
	node.owner = _sample
