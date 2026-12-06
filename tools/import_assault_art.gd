extends SceneTree
## Offline crops of user-supplied assault groups; gameplay and originals stay intact.

const OUTPUT := "res://assets/art/enemies/yongchang_assault_01"
const IMPORT_TEMPLATE := "res://assets/art/actors/yongchang_units_01/archer.png.import"
const SOURCES := {
	"boat_right": ["res://art/人物/舟载队/双向图.png", "left_half", false],
	"boat_left": ["res://art/人物/舟载队/双向图.png", "right_half", false],
	"boat_deploy_right": ["res://art/人物/舟载队/六人登陆艇战士小队.png", "all", false],
	"boat_deploy_left": ["res://art/人物/舟载队/六人登陆艇战士小队.png", "all", true],
	"ladder_right": ["res://art/人物/云梯组/横向图.png", "all", false],
	"ladder_left": ["res://art/人物/云梯组/横向图.png", "all", true],
	"ladder_down": ["res://art/人物/云梯组/上下竖向图.png", "left_half", false],
	"ladder_up": ["res://art/人物/云梯组/上下竖向图.png", "right_half", false],
	"deployed_ladder": ["res://art/景致/云梯.png", "all", false],
}

var _failed: bool = false
var _images: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var manifest_path := OUTPUT.path_join("source_manifest.json")
	var record: Dictionary = {"provider": "User supplied; original author/tool unconfirmed",
		"notes": ["Original PNGs retained unchanged in art.",
			"Crops preserve source RGBA; only matching directional mirrors are derived.",
			"These are six-person group illustrations, not independent passenger targets."],
		"sprites": {}}
	if FileAccess.file_exists(manifest_path):
		var previous: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if not previous is Dictionary or not previous.get("sprites") is Dictionary:
			push_error("Invalid assault art source manifest")
			quit(1)
			return
		record = previous
	var changed := false
	for kind: String in SOURCES:
		var specification: Array = SOURCES[kind]
		var source_path: String = specification[0]
		var digest := FileAccess.get_sha256(source_path)
		var previous: Dictionary = record.sprites.get(kind, {})
		var output_path := OUTPUT.path_join(kind + ".png")
		if previous.get("sha256", "") == digest and not digest.is_empty() \
				and FileAccess.file_exists(output_path):
			print("Unchanged ", kind, ": source hash matches")
			continue
		var prepared := _prepare_sprite(kind, specification)
		if not prepared.is_empty():
			record.sprites[kind] = prepared
			changed = true
	if changed:
		var file := FileAccess.open(manifest_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(record, "\t", true, true) + "\n")
	quit(1 if _failed else 0)


func _prepare_sprite(kind: String, specification: Array) -> Dictionary:
	var source_path: String = specification[0]
	if not _images.has(source_path):
		var loaded := Image.load_from_file(ProjectSettings.globalize_path(source_path))
		if loaded == null or loaded.is_empty():
			push_error("Cannot load assault source: " + source_path)
			_failed = true
			return {}
		loaded.convert(Image.FORMAT_RGBA8)
		_images[source_path] = loaded
	var source: Image = _images[source_path]
	var region := Rect2i(Vector2i.ZERO, source.get_size())
	if specification[1] == "left_half":
		region.size.x = source.get_width() / 2
	elif specification[1] == "right_half":
		region.position.x = source.get_width() / 2
		region.size.x -= region.position.x
	var bounds := _core_bounds(source, region)
	if not bounds.has_area():
		push_error("No opaque illustration found: " + source_path)
		_failed = true
		return {}
	var image := source.get_region(bounds)
	var mirrored: bool = specification[2]
	if mirrored:
		image.flip_x()
	var output_path := OUTPUT.path_join(kind + ".png")
	if image.save_png(output_path) != OK:
		push_error("Cannot save assault crop: " + output_path)
		_failed = true
		return {}
	_prepare_import_settings(output_path)
	print("Prepared ", kind, ": ", image.get_size())
	return {"source": source_path.trim_prefix("res://"),
		"sha256": FileAccess.get_sha256(source_path),
		"source_region": [region.position.x, region.position.y, region.size.x, region.size.y],
		"crop": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
		"mirrored": mirrored, "output": output_path.trim_prefix("res://"),
		"size": [image.get_width(), image.get_height()]}


func _core_bounds(source: Image, region: Rect2i) -> Rect2i:
	var bytes := source.get_data()
	var minimum := region.end
	var maximum := region.position - Vector2i.ONE
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			if bytes[(y * source.get_width() + x) * 4 + 3] >= 128:
				minimum = minimum.min(Vector2i(x, y))
				maximum = maximum.max(Vector2i(x, y))
	if maximum.x < minimum.x:
		return Rect2i()
	return Rect2i(minimum, maximum - minimum + Vector2i.ONE).grow(2).intersection(region)


func _prepare_import_settings(png_path: String) -> void:
	var config := ConfigFile.new()
	var import_path := png_path + ".import"
	if config.load(import_path) != OK:
		if config.load(IMPORT_TEMPLATE) != OK:
			push_error("Missing texture import template")
			_failed = true
			return
		config.erase_section_key("remap", "uid")
	var cache_path := "res://.godot/imported/" + png_path.get_file() + "-" + png_path.md5_text() + ".ctex"
	config.set_value("remap", "path", cache_path)
	config.set_value("deps", "source_file", png_path)
	config.set_value("deps", "dest_files", PackedStringArray([cache_path]))
	config.set_value("params", "mipmaps/generate", true)
	if config.save(import_path) != OK:
		push_error("Cannot save assault texture settings: " + import_path)
		_failed = true
