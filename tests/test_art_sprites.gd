extends SceneTree
## Generated art must stay usable: every animation resolves to the right sheet region, every
## sprite matches its manifest, and the gate layers of a set stack on one canvas.

const MANIFEST_PATH := "res://data/art/sprites.json"

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	var info: Dictionary = manifest.characters
	var scale := float(manifest.render_scale)
	var frame := Vector2(float(info.frame_size[0]), float(info.frame_size[1])) * scale
	var frames: SpriteFrames = load(info.frames)
	_check(frames != null, "character frames resource loads")
	for variant: String in info.variants:
		var sheet: Texture2D = load(info.variants[variant].sheet)
		_check(sheet != null, "%s sheet loads" % variant)
		if sheet == null:
			continue
		_check(sheet.get_size() == frame * Vector2(7, info.rows.size()),
			"%s sheet is 7 columns by %d rows of %s" % [variant, info.rows.size(), frame])
		for facing: String in info.rows:
			for anim: Dictionary in info.animations:
				var animation := "%s_%s_%s" % [variant, anim.name, facing]
				_check(frames.has_animation(animation), "%s exists" % animation)
				if not frames.has_animation(animation):
					continue
				var row: int = info.rows.find(facing)
				_check(frames.get_frame_count(animation) == anim.columns.size(),
					"%s has %d frames" % [animation, anim.columns.size()])
				for index in range(frames.get_frame_count(animation)):
					var atlas := frames.get_frame_texture(animation, index) as AtlasTexture
					_check(atlas != null and atlas.atlas == sheet, "%s frame %d reads its own sheet" % [animation, index])
					if atlas:
						var column: int = anim.columns[index]
						_check(atlas.region == Rect2(Vector2(column * frame.x, row * frame.y), frame),
							"%s frame %d covers column %d row %d" % [animation, index, column, row])
	for sprite_name: String in manifest.sprites:
		var entry: Dictionary = manifest.sprites[sprite_name]
		var texture: Texture2D = load(entry.path)
		_check(texture != null, "%s loads" % sprite_name)
		if texture == null:
			continue
		var expected := Vector2(float(entry.size[0]), float(entry.size[1]))
		_check(texture.get_size() == expected, "%s is %s pixels" % [sprite_name, expected])
		var anchor := Vector2(float(entry.anchor[0]), float(entry.anchor[1]))
		_check(anchor.x >= 0.0 and anchor.y >= 0.0 and anchor.x < expected.x and anchor.y < expected.y,
			"%s anchor lies inside the image" % sprite_name)
		# Ask the stored image, not the texture: headless runs have no rendering device to ask.
		var image := texture.get_image()
		_check(image != null and image.has_mipmaps(), "%s imports with mipmaps" % sprite_name)
	_check_gate_layers(manifest.sprites, "gate_south")
	_check_gate_layers(manifest.sprites, "gate_north")
	_check_gate_layers(manifest.sprites, "gate_side")
	_check_gate_layers(manifest.sprites, "wallgate_south")
	var lab: PackedScene = load("res://scenes/dev/art_lab.tscn")
	_check(lab != null, "art lab scene loads")
	if lab:
		var instance := lab.instantiate()
		root.add_child(instance)
		_check(instance.get_child_count() > 20, "art lab builds its review nodes")
		instance.queue_free()
	print("Art sprite checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_gate_layers(sprites: Dictionary, set: String) -> void:
	var layers: Array[String] = ["upper", "floor_closed", "floor_open"]
	for index in range(1, layers.size()):
		var base: Dictionary = sprites["%s_%s" % [set, layers[0]]]
		var other: Dictionary = sprites["%s_%s" % [set, layers[index]]]
		_check(base.size == other.size and base.anchor == other.anchor,
			"%s %s shares canvas and anchor with the upper layer" % [set, layers[index]])


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
