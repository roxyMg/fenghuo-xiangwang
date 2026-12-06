extends SceneTree
## Offline preparation of user-supplied sprite sheets. Does not rebuild the map.

const OUTPUT := "res://assets/art/actors/yongchang_units_01"
const FRAME_SIZE := Vector2i(320, 320)
const FOOT_ANCHOR := Vector2i(160, 288)
const SHEETS := {
	"commander": ["指挥官", "四视指挥官.png", "向左图.png", "向右弓箭指挥官精灵图.png"],
	"archer": ["弓手", "四向弓手精灵图.png", "向左图.png", "向右图.png"],
	"enemy_archer": ["敌军弓手", "弓手战士四视图.png", "向左图.png", "向右图.png"],
	"matchlock_gunner": ["敌军鸟铳手", "四向图.png", "向左图.png", "向右图.png"],
	"villager": ["乡民", "四象图.png", "向左图.png", "向右图.png"],
	"shield": ["长盾手", "四姿守卫图.png", "向左动作图.png", "向右动作图.png"],
	"spear": ["长枪手", "明代村兵四视图角色设定.png", "向左动作图.png", "向右动作图.png"],
	"sword_raider": ["刀手", "四向待机图.png", "左向刀手七帧动作精灵图.png", "向右行走与挥刀动作.png"],
	"enemy_spearman": ["敌军长枪手", "四向待机图.png", "向左攻击图.png", "向右攻击图.png"],
	"elite_swordsman": ["精锐刀手", "四面立姿精灵图.png", "向左剑术动作图.png", "向右剑术动作图.png"],
}

var _failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var selected := _selected_units()
	if _failed:
		quit(1)
		return
	var record := {
		"date": "2026-12-06", "provider": "User supplied; original author/tool unconfirmed",
		"frame_size": [320, 320], "foot_anchor": [160, 288],
		"notes": [
			"Original PNGs retained in art; derived files use English names.",
			"Alpha-connected silhouettes separate overlapping weapon extents.",
			"Each source row has one scale; each frame is anchored by its lower silhouette.",
			"SpriteFrames render_scales compensate canvas fitting to keep idle/walk body size stable.",
			"Idle source order: down, up, left, right. Side row: idle, walk1-4, attack1-2.",
			"Enemy spear right sheet has a semi-transparent white field; core alpha >= 0.5 removes it.",
		],
		"units": {},
	}
	var manifest_path := OUTPUT.path_join("source_manifest.json")
	if FileAccess.file_exists(manifest_path):
		var previous: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if not previous is Dictionary or not previous.get("units") is Dictionary:
			push_error("Cannot update an invalid existing source manifest: " + manifest_path)
			quit(1)
			return
		record = previous
	var changed := false
	for kind: String in SHEETS:
		if not selected.is_empty() and kind not in selected:
			continue
		if _sources_are_current(kind, SHEETS[kind], record.units.get(kind, [])):
			print("Unchanged ", kind, ": source hashes match; output retained")
			continue
		var rows := _build_unit(kind, SHEETS[kind])
		if rows.size() == 3:
			record.units[kind] = rows
			changed = true
	if changed:
		var file := FileAccess.open(manifest_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(record, "\t", true, true) + "\n")
	quit(1 if _failed else 0)


## Optional --only enemy_archer (comma-separated IDs also accepted).
## By default only new or changed sources are prepared; old manifest rows remain intact.
func _selected_units() -> PackedStringArray:
	var arguments := OS.get_cmdline_user_args()
	var selected := PackedStringArray()
	for index in arguments.size():
		if arguments[index] != "--only":
			continue
		if index + 1 >= arguments.size():
			push_error("--only requires at least one unit ID")
			_failed = true
			return selected
		selected = arguments[index + 1].split(",", false)
		for kind in selected:
			if not SHEETS.has(kind):
				push_error("Unknown unit ID: " + kind)
				_failed = true
	return selected


func _sources_are_current(kind: String, sources: Array, records: Array) -> bool:
	if records.size() != 3 or not FileAccess.file_exists(OUTPUT.path_join(kind + ".png")) \
			or not FileAccess.file_exists(OUTPUT.path_join(kind + ".tres")):
		return false
	for row in range(3):
		var path := "res://art/人物/".path_join(sources[0]).path_join(sources[row + 1])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != records[row].get("sha256", ""):
			return false
	return true


func _build_unit(kind: String, sources: Array) -> Array:
	var atlas := Image.create(2240, 960, false, Image.FORMAT_RGBA8)
	var records: Array = []
	for row in range(3):
		var path := "res://art/人物/".path_join(sources[0]).path_join(sources[row + 1])
		var source := Image.load_from_file(ProjectSettings.globalize_path(path))
		if source == null or source.is_empty():
			push_error("Cannot load source: " + path)
			_failed = true
			return []
		source.convert(Image.FORMAT_RGBA8)
		var result := _extract_silhouettes(source)
		var bodies: Array = result.bodies
		var expected := 4 if row == 0 else 7
		if bodies.size() != expected:
			push_error("Expected %d silhouettes in %s; found %d" % [expected, path, bodies.size()])
			_failed = true
			return []
		var scale_factor := 270.0 / float(bodies[0].bounds.size.y)
		for body: Dictionary in bodies:
			body.anchor = _foot_anchor(body)
			var bounds: Rect2i = body.bounds
			var anchor: Vector2 = body.anchor
			var top_left := anchor - Vector2(bounds.position)
			var bottom_right := Vector2(bounds.end) - anchor
			scale_factor = minf(scale_factor, 156.0 / maxf(1.0, top_left.x))
			scale_factor = minf(scale_factor, 156.0 / maxf(1.0, bottom_right.x))
			scale_factor = minf(scale_factor, 282.0 / maxf(1.0, top_left.y))
		var row_record := {"source": path.trim_prefix("res://"),
			"sha256": FileAccess.get_sha256(path), "scale": scale_factor, "frames": []}
		for index in bodies.size():
			var body: Dictionary = bodies[index]
			var image: Image = body.image
			var size := Vector2i(Vector2(image.get_size()) * scale_factor)
			image.resize(maxi(1, size.x), maxi(1, size.y), Image.INTERPOLATE_LANCZOS)
			var local_anchor: Vector2 = body.anchor - Vector2(body.bounds.position)
			var placement := FOOT_ANCHOR - Vector2i(local_anchor * scale_factor)
			atlas.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()),
				Vector2i(index * FRAME_SIZE.x, row * FRAME_SIZE.y) + placement)
			row_record.frames.append({"source_bounds": _rect_array(body.bounds),
				"source_foot": [body.anchor.x, body.anchor.y],
				"atlas_position": [index * 320 + placement.x, row * 320 + placement.y]})
		row_record.render_scale = 40.5 / (scale_factor * bodies[0].bounds.size.y)
		records.append(row_record)
	var png_path := OUTPUT.path_join(kind + ".png")
	if atlas.save_png(png_path) != OK:
		_failed = true
		return []
	_prepare_import_settings(png_path)
	_write_frames(kind, records)
	print("Prepared ", kind, ": ", records.size(), " source sheets")
	return records


## Reuse the established atlas import options so a new unit has mipmaps immediately.
## Godot assigns a fresh UID when it imports this newly prepared PNG.
func _prepare_import_settings(png_path: String) -> void:
	var config := ConfigFile.new()
	var import_path := png_path + ".import"
	if config.load(import_path) != OK:
		if config.load(OUTPUT.path_join("archer.png.import")) != OK:
			push_error("Missing atlas import template")
			_failed = true
			return
		config.erase_section_key("remap", "uid")
	var cache_path := "res://.godot/imported/" + png_path.get_file() + "-" + png_path.md5_text() + ".ctex"
	config.set_value("remap", "path", cache_path)
	config.set_value("deps", "source_file", png_path)
	config.set_value("deps", "dest_files", PackedStringArray([cache_path]))
	config.set_value("params", "mipmaps/generate", true)
	if config.save(import_path) != OK:
		push_error("Cannot save atlas import settings: " + import_path)
		_failed = true


func _extract_silhouettes(source: Image) -> Dictionary:
	var pixels := source.get_data()
	var width := source.get_width()
	var height := source.get_height()
	var labels := PackedInt32Array()
	labels.resize(width * height)
	var bodies: Array = []
	var identifier := 0
	for start in width * height:
		if labels[start] > 0 or pixels[start * 4 + 3] < 128:
			continue
		identifier += 1
		var queue := PackedInt32Array([start])
		labels[start] = identifier
		var cursor := 0
		var minimum := Vector2i(width, height)
		var maximum := Vector2i.ZERO
		while cursor < queue.size():
			var item := queue[cursor]
			cursor += 1
			var point := Vector2i(item % width, item / width)
			minimum = minimum.min(point)
			maximum = maximum.max(point)
			for next in [item - 1, item + 1, item - width, item + width]:
				if next < 0 or next >= labels.size() or absi(next % width - point.x) > 1:
					continue
				if labels[next] == 0 and pixels[next * 4 + 3] >= 128:
					labels[next] = identifier
					queue.append(next)
		if queue.size() > 3000:
			var bounds := Rect2i(minimum, maximum - minimum + Vector2i.ONE)
			bodies.append({"id": identifier, "bounds": bounds, "pixels": queue})
	bodies.sort_custom(func(first: Dictionary, second: Dictionary) -> bool:
		return first.bounds.position.x < second.bounds.position.x)
	for body: Dictionary in bodies:
		var bounds: Rect2i = body.bounds
		var image := Image.create(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
		for item: int in body.pixels:
			var x := item % width
			var y: int = item / width
			# Restore antialiased fringe only near this body, keeping adjacent frames separate.
			for offset_y in range(-1, 2):
				for offset_x in range(-1, 2):
					var point := Vector2i(x + offset_x, y + offset_y)
					if not bounds.has_point(point):
						continue
					var label := labels[point.y * width + point.x]
					if label == body.id or label == 0:
						image.set_pixelv(point - bounds.position, source.get_pixelv(point))
		body.image = image
	return {"bodies": bodies}


func _foot_anchor(body: Dictionary) -> Vector2:
	var image: Image = body.image
	var band_top := int(image.get_height() * 0.82)
	var total_x := 0.0
	var count := 0
	for y in range(band_top, image.get_height()):
		for x in image.get_width():
			if image.get_pixel(x, y).a > 0.5:
				total_x += x
				count += 1
	var centre := total_x / maxi(1, count)
	return Vector2(body.bounds.position) + Vector2(centre, image.get_height())


func _rect_array(rect: Rect2i) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _write_frames(kind: String, records: Array) -> void:
	var lines := PackedStringArray([
		"[gd_resource type=\"SpriteFrames\" format=3]", "",
		"[ext_resource type=\"Texture2D\" path=\"%s/%s.png\" id=\"1\"]" % [OUTPUT, kind], "",
	])
	for row in range(3):
		for column in range(4 if row == 0 else 7):
			lines.append("[sub_resource type=\"AtlasTexture\" id=\"Frame_%d_%d\"]" % [row, column])
			lines.append("atlas = ExtResource(\"1\")")
			lines.append("region = Rect2(%d, %d, 320, 320)" % [column * 320, row * 320])
			lines.append("")
	lines.append("[resource]")
	lines.append("metadata/render_scales = Vector3(%s, %s, %s)" % [
		records[0].render_scale, records[1].render_scale, records[2].render_scale])
	lines.append("animations = [")
	var animations: Array[String] = []
	var directions := ["down", "up", "left", "right"]
	for column in range(4):
		animations.append(_animation("idle_" + directions[column], 0, [column], true, 1.0))
	for row in range(1, 3):
		var side := "left" if row == 1 else "right"
		animations.append(_animation("walk_" + side, row, [1, 2, 3, 4], true, 8.0))
		animations.append(_animation("attack_" + side, row, [5, 6], false, 6.0))
	lines.append(",\n".join(animations))
	lines.append("]")
	var file := FileAccess.open(OUTPUT.path_join(kind + ".tres"), FileAccess.WRITE)
	file.store_string("\n".join(lines) + "\n")


func _animation(name: String, row: int, columns: Array, loop: bool, speed: float) -> String:
	var frames: Array[String] = []
	for column: int in columns:
		frames.append("{\"duration\": 1.0, \"texture\": SubResource(\"Frame_%d_%d\")}" % [row, column])
	return "{\"name\": &\"%s\", \"frames\": [%s], \"loop\": %s, \"speed\": %s}" % [
		name, ", ".join(frames), "true" if loop else "false", str(speed)]
