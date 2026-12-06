class_name SceneryArt
extends RefCounted
## Read-only presentation of existing terrain and prop metadata.

const MANIFEST: JSON = preload("res://assets/art/scenery/yongchang_scenery_02/source_manifest.json")
const LAYOUT: JSON = preload("res://data/maps/yongchang_compact_layout.json")
const ESTUARY_DOCK_OFFSET := Vector2(0, 16)
static var _textures: Dictionary = {}


static func texture_for(key: String) -> AtlasTexture:
	if _textures.has(key):
		return _textures[key]
	var record: Dictionary = MANIFEST.data.frames[key]
	var texture := AtlasTexture.new()
	texture.atlas = load(record.texture) as Texture2D
	var region: Array = record.region
	texture.region = Rect2(region[0], region[1], region[2], region[3])
	texture.filter_clip = true
	_textures[key] = texture
	return texture


static func apply(level: YongchangGraybox) -> void:
	var art := level.get_node_or_null("ConfirmedMapArt") as Node2D
	if art == null or art.has_node("SuppliedFields"):
		return
	_add_fields(level, art)
	var index := 0
	for container in [level.get_node_or_null("Landscape"), level.get_node_or_null("Villages")]:
		if container == null:
			continue
		var props: Array[Node] = []
		if container.name == "Villages":
			for village in container.get_children():
				var folder: Node = village.get_node_or_null("Props")
				if folder != null:
					props.append_array(folder.get_children())
		else:
			props.append_array(container.get_children())
		for prop: Node in props:
			if not prop is Node2D:
				continue
			if prop.name == "EstuaryReeds01":
				prop.hide()
				continue
			var kind: String = prop.get_meta("kind", "")
			var key := ""
			match kind:
				"dock":
					key = "dock_long_horizontal"
				"tree":
					key = "tree" if index % 3 != 0 else "forest_patch"
				"hay":
					key = "grain_drying_rack" if prop.name == "NorthHay02" else "haystack"
				"wood":
					key = "basket_firewood"
				"salt":
					key = "salt_stack"
				"boat":
					key = ["boat_down", "boat_up", "boat_left", "boat_right"][index % 4]
			if not key.is_empty():
				_replace_prop(level, prop, kind, key)
				index += 1


static func _replace_prop(level: YongchangGraybox, prop: Node2D, kind: String, key: String) -> void:
	var footprint: Rect2 = prop.get_meta("footprint", Rect2())
	if not footprint.has_area():
		return
	for geometry in prop.get_children():
		if geometry is Polygon2D or geometry is Line2D or geometry.name == "DockArt":
			geometry.hide()
	prop.show()
	var sprite := Sprite2D.new()
	sprite.name = "DockArt" if kind == "dock" else "SceneryArt"
	sprite.texture = texture_for(key)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var width := footprint.size.x
	if kind == "tree":
		width = maxf(32.0, width * 1.4)
	elif kind == "boat":
		width = 24.0 if key in ["boat_down", "boat_up"] else 45.0
	var amount := width / sprite.texture.get_width()
	sprite.scale = Vector2.ONE * amount
	var point := footprint.get_center()
	if kind == "tree":
		point.y = footprint.end.y - sprite.texture.get_height() * amount * 0.5
	if prop.name == "EstuaryDock":
		point += ESTUARY_DOCK_OFFSET
	prop.add_child(sprite)
	sprite.global_position = level.to_global(point)
	prop.z_index = 1 if kind == "boat" else 3


static func _add_fields(level: YongchangGraybox, art: Node2D) -> void:
	var fields := Node2D.new()
	fields.name = "SuppliedFields"
	art.add_child(fields)
	art.move_child(fields, 2)
	var covered: Dictionary = {}
	for surface: Dictionary in LAYOUT.data.surfaces:
		var salt: bool = surface.get("style", "") == "salt_pan"
		if not salt and (surface.get("kind", "") != "field" \
				or "DryGround" in str(surface.name) or "LandingGround" in str(surface.name)):
			continue
		var polygon := PackedVector2Array()
		for point: Array in surface.points:
			polygon.append(Vector2(point[0], point[1]))
		var bounds := Rect2(polygon[0], Vector2.ZERO)
		for point in polygon:
			bounds = bounds.expand(point)
		var start := Vector2i((bounds.position / 32.0).floor())
		var end := Vector2i((bounds.end / 32.0).ceil())
		var texture := texture_for("salt_pan_plots" if salt else "rice_plots")
		for y in range(start.y, end.y):
			for x in range(start.x, end.x):
				var cell := Vector2i(x, y)
				if covered.has(cell) or level.terrain_at(cell) != ("water" if salt else "field"):
					continue
				var centre := Vector2(cell) * 32.0 + Vector2(16, 16)
				if not Geometry2D.is_point_in_polygon(centre, polygon):
					continue
				covered[cell] = true
				var sprite := Sprite2D.new()
				sprite.texture = texture.atlas
				sprite.region_enabled = true
				var half := texture.region.size.x * 0.5
				sprite.region_rect = Rect2(texture.region.position + Vector2(posmod(x, 2) * half, 0),
					Vector2(half, texture.region.size.y))
				sprite.region_filter_clip_enabled = true
				sprite.centered = false
				sprite.scale = Vector2(32.0 / half, 32.0 / texture.region.size.y)
				sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				fields.add_child(sprite)
				sprite.global_position = level.to_global(Vector2(cell) * 32.0)
				sprite.set_meta("cell", cell)
				sprite.set_meta("kind", "salt_pan" if salt else "rice")
