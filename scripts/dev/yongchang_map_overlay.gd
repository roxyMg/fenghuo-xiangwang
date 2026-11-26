extends Control
## Screen-space annotations keep labels legible while the map is zoomed out.

var lab: Node2D
var font: Font
const INK := Color("30433b")
const RUST := Color("a04e39")
const GREEN := Color("35675b")
const AMBER := Color("a98141")


func _ready() -> void:
	lab = get_parent().get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _screen(point: Vector2) -> Vector2:
	return lab.level.get_global_transform_with_canvas() * point


func _draw() -> void:
	if lab == null or lab.theme_font == null:
		return
	font = lab.theme_font
	var frame: Rect2 = lab.map_rect()
	if lab.show_inference:
		_inference_boundaries(frame)
	_dimensions(frame)
	if lab.show_routes:
		_routes(frame)
	_markers(frame)
	_player(frame)
	if lab.selected_cell.x != -999:
		var world: Vector2 = lab.level.cell_to_world(lab.selected_cell)
		var p := _screen(lab.level.to_local(world))
		var side: float = 32 * lab.camera.zoom.x
		if frame.has_point(p):
			draw_rect(Rect2(p - Vector2.ONE * side * 0.5, Vector2.ONE * side),
				GREEN if lab.level.is_buildable(lab.selected_cell) else RUST, false, 2)
	var top := Vector2(300, 146)
	draw_string(font, top, lab.view_subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	_compass_and_scale(frame)


func _inference_boundaries(frame: Rect2) -> void:
	for points in [PackedVector2Array([Vector2(-920, -650), Vector2(-800, 3700)]),
		PackedVector2Array([Vector2(3020, -650), Vector2(3020, 3700)])]:
		_dashed(_screen(points[0]), _screen(points[1]), AMBER, frame)
	# Foothill contour lines express an unmeasured rise, rather than fake DEM data.
	for x in [-1420, -1290, -1160, -1030]:
		var points := PackedVector2Array()
		for y in range(-640, 3720, 100):
			points.append(_screen(Vector2(x + 34 * sin(y / 230.0), y)))
		for i in range(points.size() - 1):
			if frame.has_point(points[i]) and frame.has_point(points[i + 1]):
				draw_line(points[i], points[i + 1], Color(0.85, 0.89, 0.80, 0.17), 1, true)


func _dimensions(frame: Rect2) -> void:
	if lab.camera.zoom.x > 0.24:
		return
	var a := _screen(Vector2(0, -140))
	var b := _screen(Vector2(1796, -140))
	if frame.has_point(a) and frame.has_point(b):
		draw_line(a, b, INK, 1, true)
		draw_line(a - Vector2(0, 4), a + Vector2(0, 4), INK)
		draw_line(b - Vector2(0, 4), b + Vector2(0, 4), INK)
		_caption((a + b) / 2 + Vector2(-22, -9), "449 m", INK, false)
	a = _screen(Vector2(-140, 0))
	b = _screen(Vector2(-140, 3028))
	if frame.has_point(a) and frame.has_point(b):
		draw_line(a, b, INK, 1, true)
		_caption((a + b) / 2 + Vector2(-50, 38), "757 m", INK, false)


func _markers(frame: Rect2) -> void:
	var zoom: float = lab.camera.zoom.x
	for child in lab.level.get_node("Markers").get_children():
		var marker := child as Marker2D
		var kind: String = marker.get_meta("kind")
		var priority: int = marker.get_meta("priority")
		if priority > (1 if zoom < 0.25 else 2):
			continue
		if not lab.show_routes and kind in ["enemy", "villager", "checkpoint", "entry"]:
			continue
		var point: Vector2 = _screen(marker.position)
		if not frame.grow(-18).has_point(point) or _behind_inspection(point):
			continue
		var color := INK
		if kind == "enemy": color = RUST
		elif kind in ["villager", "checkpoint", "entry"]: color = GREEN
		elif marker.get_meta("basis") == "inferred": color = AMBER
		var label: String = marker.get_meta("label")
		var offset := Vector2(9, -9)
		if kind == "gate":
			draw_circle(point, 5, Color("e8ddba"))
			draw_circle(point, 5, INK, false, 1.5)
			if "East" in marker.name: offset = Vector2(9, -29) if zoom >= 0.25 else Vector2(9, -7)
			elif "West" in marker.name: offset = Vector2(-105, -12)
			elif "South" in marker.name: offset = Vector2(10, 23)
			else: offset = Vector2(10, 26)
		elif kind == "core":
			draw_rect(Rect2(point - Vector2(6, 6), Vector2(12, 12)), Color("e3d6b0"))
			draw_rect(Rect2(point - Vector2(6, 6), Vector2(12, 12)), INK, false, 1.5)
			offset = Vector2(-35, -20)
		elif kind == "terrain":
			offset = Vector2(-30, 0)
			if marker.name == "UpperCanalLabel": offset = Vector2(-32, -8)
			elif marker.name == "LowerCanalLabel": offset = Vector2(7, 13)
			elif marker.name == "SeaDirection": offset = Vector2(-50, -10)
		else:
			draw_circle(point, 3.5, color)
		if marker.name == "Barbican": offset = Vector2(32, -65) if zoom >= 0.25 else Vector2(12, 21)
		if marker.name == "GateWaitingPoint": offset = Vector2(16, 12)
		if marker.name == "EntryPoint": offset = Vector2(-96, 44)
		if marker.name == "GuidanceCheckpoint": offset = Vector2(10, 23)
		if zoom < 0.25 and marker.name == "Barbican":
			continue
		_caption(point + offset, label, color, kind != "terrain")


func _routes(frame: Rect2) -> void:
	for child in lab.level.get_node("Routes").get_children():
		var path := child as Path2D
		if not lab.preview_night in path.get_meta("nights"):
			continue
		var kind: String = path.get_meta("kind")
		var color := GREEN if kind == "villager" else RUST
		if kind == "reroute": color = AMBER
		var shift := Vector2(0, 5) if kind == "villager" else Vector2.ZERO
		for i in range(path.curve.point_count - 1):
			var a := _screen(path.curve.get_point_position(i)) + shift
			var b := _screen(path.curve.get_point_position(i + 1)) + shift
			var clipped := _clip_line(a, b, frame)
			if clipped.size() != 2:
				continue
			if kind == "reroute":
				_dashed(clipped[0], clipped[1], color, frame)
			else:
				draw_line(clipped[0], clipped[1], color, 2.0, true)
			var mid: Vector2 = (clipped[0] + clipped[1]) / 2
			var dir: Vector2 = (b - a).normalized()
			if a.distance_to(b) > 22:
				draw_colored_polygon(PackedVector2Array([mid + dir * 5,
					mid - dir * 4 + dir.orthogonal() * 3, mid - dir * 4 - dir.orthogonal() * 3]), color)


func _player(frame: Rect2) -> void:
	var point: Vector2 = _screen(lab.level.to_local(lab.player.global_position))
	if frame.has_point(point):
		draw_circle(point, 5, Color("f0ddb0"))
		draw_circle(point, 7, INK, false, 1.5, true)
		if lab.camera.zoom.x > 0.3:
			_caption(point + Vector2(10, 25), "巡查", INK, true)


func _compass_and_scale(frame: Rect2) -> void:
	var p := Vector2(frame.end.x - 32, frame.end.y - 83)
	draw_line(p + Vector2(0, 18), p - Vector2(0, 20), INK, 1.5, true)
	draw_colored_polygon(PackedVector2Array([p - Vector2(0, 25), p + Vector2(-4, -11), p + Vector2(4, -11)]), INK)
	draw_string(font, p + Vector2(-4, -30), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)
	var metres: float = 100 if lab.camera.zoom.x < 0.25 else 20
	var length: float = metres * 4 * lab.camera.zoom.x
	var start := Vector2(frame.end.x - length - 22, frame.end.y - 17)
	draw_line(start, start + Vector2(length, 0), INK, 3)
	draw_line(start - Vector2(0, 4), start + Vector2(0, 4), INK)
	draw_line(start + Vector2(length, -4), start + Vector2(length, 4), INK)
	draw_string(font, start + Vector2(0, -10), "%d m" % metres, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)


func _caption(point: Vector2, text: String, color: Color, background: bool) -> void:
	var lines := text.split("\n")
	for i in lines.size():
		var pos := point + Vector2(0, i * 17)
		var width := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		if background:
			draw_style_box(_caption_box(), Rect2(pos + Vector2(-4, -13), Vector2(width + 8, 18)))
		draw_string(font, pos, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func _caption_box() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.88, 0.89, 0.83, 0.94)
	return style


func _behind_inspection(point: Vector2) -> bool:
	return Rect2(get_viewport_rect().size.x - 340, 90, 330, 138).has_point(point)


func _dashed(a: Vector2, b: Vector2, color: Color, frame: Rect2) -> void:
	var clipped := _clip_line(a, b, frame)
	if clipped.size() < 2:
		return
	var length: float = clipped[0].distance_to(clipped[1])
	var direction: Vector2 = (clipped[1] - clipped[0]).normalized()
	var start := 0.0
	while start < length:
		draw_line(clipped[0] + direction * start, clipped[0] + direction * minf(start + 6, length), color, 1.5, true)
		start += 11


func _clip_line(a: Vector2, b: Vector2, frame: Rect2) -> PackedVector2Array:
	var delta := b - a
	var low := 0.0
	var high := 1.0
	var ps := [-delta.x, delta.x, -delta.y, delta.y]
	var qs := [a.x - frame.position.x, frame.end.x - a.x, a.y - frame.position.y, frame.end.y - a.y]
	for i in range(4):
		if is_zero_approx(ps[i]):
			if qs[i] < 0: return PackedVector2Array()
		elif ps[i] < 0:
			low = maxf(low, qs[i] / ps[i])
		else:
			high = minf(high, qs[i] / ps[i])
		if low > high: return PackedVector2Array()
	return PackedVector2Array([a + delta * low, a + delta * high])
