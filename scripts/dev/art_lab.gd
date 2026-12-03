extends Node2D
## Art review room for the generated sprites, opened with F6. It doubles as the worked example
## of placing them: foot anchors, quarter scale, footprint rectangles, and the gate layers
## around an actor. It is a review tool only and is not wired into the game entry.

const MANIFEST_PATH := "res://data/art/sprites.json"
const SPRITE_SCALE := 0.25
const GROUND := Color("d6cbb0")
const GRID := Color(0.25, 0.22, 0.16, 0.1)
const FOOTPRINT := Color(0.16, 0.5, 0.28, 0.85)
const SHELF_WIDTH := 1120.0
const GATE_SETS: Array[String] = ["gate_south", "gate_north", "gate_side", "wallgate_south"]

var _camera: Camera2D
var _footprints: Array[Rect2] = []
var _grid_area := Rect2()


func _ready() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.zoom = Vector2(0.6, 0.6)
	_camera.make_current()
	var shelf_top := _build_characters(manifest.characters)
	_build_sprites(manifest.sprites, shelf_top)
	_build_gates(manifest)
	queue_redraw()


func _process(delta: float) -> void:
	var pan := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	pan += Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	_camera.position += pan.limit_length(1.0) * 760.0 * delta / _camera.zoom.x


func _unhandled_input(event: InputEvent) -> void:
	var wheel := event as InputEventMouseButton
	if wheel == null or not wheel.pressed:
		return
	if wheel.button_index == MOUSE_BUTTON_WHEEL_UP:
		_camera.zoom = (_camera.zoom * 1.12).clamp(Vector2(0.2, 0.2), Vector2(3.0, 3.0))
	elif wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_camera.zoom = (_camera.zoom / 1.12).clamp(Vector2(0.2, 0.2), Vector2(3.0, 3.0))


func _draw() -> void:
	draw_rect(Rect2(-4000, -4000, 9000, 9000), GROUND)
	var x := floorf(_grid_area.position.x / 32.0) * 32.0
	while x < _grid_area.end.x:
		draw_line(Vector2(x, _grid_area.position.y), Vector2(x, _grid_area.end.y), GRID)
		x += 32.0
	var y := floorf(_grid_area.position.y / 32.0) * 32.0
	while y < _grid_area.end.y:
		draw_line(Vector2(_grid_area.position.x, y), Vector2(_grid_area.end.x, y), GRID)
		y += 32.0
	for rect in _footprints:
		draw_rect(rect, FOOTPRINT, false, 1.0)
		draw_line(rect.position + Vector2(rect.size.x * 0.5 - 4.0, rect.size.y),
			rect.position + Vector2(rect.size.x * 0.5 + 4.0, rect.size.y), FOOTPRINT, 2.0)


func _actor(frames: SpriteFrames, animation: String, at: Vector2, anchor: Vector2, z: int = 0) -> AnimatedSprite2D:
	var actor := AnimatedSprite2D.new()
	actor.sprite_frames = frames
	actor.animation = animation
	actor.centered = false
	actor.offset = -anchor
	actor.scale = Vector2.ONE * SPRITE_SCALE
	actor.position = at
	actor.z_index = z
	add_child(actor)
	actor.play()
	return actor


func _sprite(entry: Dictionary, at: Vector2, z: int = 0) -> Sprite2D:
	# `at` is the footprint's front centre (a tile's top-left corner); the stored anchor maps it
	# onto the image.
	var anchor := Vector2(float(entry.anchor[0]), float(entry.anchor[1]))
	var sprite := Sprite2D.new()
	sprite.texture = load(entry.path)
	sprite.centered = false
	sprite.offset = -anchor
	sprite.scale = Vector2.ONE * SPRITE_SCALE
	sprite.position = at
	sprite.z_index = z
	add_child(sprite)
	var footprint := Vector2(float(entry.footprint[0]), float(entry.footprint[1]))
	_footprints.append(Rect2(at, footprint) if anchor == Vector2.ZERO else
		Rect2(at - Vector2(footprint.x * 0.5, footprint.y), footprint))
	return sprite


func _label(text: String, at: Vector2) -> void:
	var label := Label.new()
	label.text = text
	label.position = at
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color("2f2a24"))
	label.z_index = 5
	add_child(label)


func _build_characters(info: Dictionary) -> float:
	## Rows are facings, columns are variants; returns the y where the shelf below may start.
	var frames: SpriteFrames = load(info.frames)
	var anchor := Vector2(float(info.anchor[0]), float(info.anchor[1]))
	var left := 60.0
	var top := 70.0
	var variants: Array = info.variants.keys()
	variants.sort()
	for column in range(variants.size()):
		var variant: String = variants[column]
		_label(variant, Vector2(left + column * 130.0, top - 46.0))
		for row in range(info.rows.size()):
			var facing: String = info.rows[row]
			var at := Vector2(left + column * 130.0 + 12.0, top + row * 74.0)
			_actor(frames, "%s_walk_%s" % [variant, facing], at, anchor)
			_actor(frames, "%s_idle_%s" % [variant, facing], at + Vector2(40.0, 0.0), anchor)
			_actor(frames, "%s_action_%s" % [variant, facing], at + Vector2(80.0, 0.0), anchor)
			if column == 0:
				_label(facing, Vector2(8.0, at.y - 16.0))
	_label("walk        idle        action      (foot anchor on the line; 4x art shown at 25%)",
		Vector2(left, top - 26.0))
	return top + info.rows.size() * 74.0 + 40.0


func _build_sprites(sprites: Dictionary, from_y: float) -> void:
	# Items are gathered a row at a time so the tallest one sets where the row's baseline sits.
	var names: Array = sprites.keys()
	names.sort()
	var row: Array[String] = []
	var row_width := 0.0
	var top := from_y + 20.0
	for sprite_name: String in names + [""]:
		var entry: Dictionary = sprites.get(sprite_name, {})
		var width := float(entry.get("size", [0.0, 0.0])[0]) * SPRITE_SCALE + 34.0
		if row_width + width > SHELF_WIDTH or sprite_name.is_empty():
			top = _place_row(sprites, row, top)
			row.clear()
			row_width = 0.0
			if sprite_name.is_empty():
				break
		if _is_gate_layer(sprite_name):
			continue
		row.append(sprite_name)
		row_width += width
	_grid_area = Rect2(0.0, from_y, SHELF_WIDTH + 80.0, top - from_y + 10.0)


func _place_row(sprites: Dictionary, row: Array[String], top: float) -> float:
	# Sits every item of one shelf row on a common baseline; returns the next row's top.
	var above := 0.0
	var below := 0.0
	for sprite_name in row:
		var entry: Dictionary = sprites[sprite_name]
		above = maxf(above, float(entry.anchor[1]) * SPRITE_SCALE)
		below = maxf(below, (float(entry.size[1]) - float(entry.anchor[1])) * SPRITE_SCALE)
	var x := 40.0
	var baseline := top + above
	for sprite_name in row:
		var entry: Dictionary = sprites[sprite_name]
		var extent := Vector2(float(entry.size[0]), float(entry.size[1])) * SPRITE_SCALE
		var anchor := Vector2(float(entry.anchor[0]), float(entry.anchor[1])) * SPRITE_SCALE
		_sprite(entry, Vector2(x, baseline))
		_label(sprite_name, Vector2(x - anchor.x, baseline - anchor.y + extent.y + 6.0))
		x += extent.x + 34.0
	return baseline + below + 26.0


func _is_gate_layer(sprite_name: String) -> bool:
	for prefix in GATE_SETS:
		if sprite_name.begins_with(prefix):
			return true
	return false


func _build_gates(manifest: Dictionary) -> void:
	# Each set shows closed and open states stacked the way the game layers them, with a
	# villager standing in the passage of the open one: floor below actors, upper layer above.
	var frames: SpriteFrames = load(manifest.characters.frames)
	var anchor := Vector2(float(manifest.characters.anchor[0]), float(manifest.characters.anchor[1]))
	var top := _grid_area.end.y + 190.0
	_label("gates: floor layer under actors, upper layer over them (green box = 128 x 40 block)",
		Vector2(40.0, top - 150.0))
	var column := 0
	for set: String in GATE_SETS:
		for state: String in ["closed", "open"]:
			var at := Vector2(150.0 + column * 240.0, top)
			_sprite(manifest.sprites["%s_floor_%s" % [set, state]], at, -1)
			_sprite(manifest.sprites["%s_upper" % set], at, 1)
			if state == "open":
				var inside := Vector2(0.0, -12.0) if set == "gate_south" else Vector2(0.0, -58.0)
				_actor(frames, "civilian_indigo_walk_up", at + inside, anchor)
				_actor(frames, "soldier_spearman_idle_down", at + inside + Vector2(28.0, 10.0), anchor)
			_label("%s / %s" % [set, state], at + Vector2(-96.0, 44.0))
			column += 1
	_grid_area.size.y = top + 60.0 - _grid_area.position.y
