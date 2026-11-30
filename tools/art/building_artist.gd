extends RefCounted
## Draws architecture in footprint space: x spans the footprint width and y runs from the back
## edge down to the front edge at y = 0, the anchor used for Y-sorting. Vertical height is shown
## by lifting the roof plan, which exposes the south wall; light comes from the upper left.

const SvgCanvas := preload("res://tools/art/svg_canvas.gd")

const INK := "#332d27"
const OUTLINE := 1.15
const DETAIL := 0.5

const ROOF := "#3e454f"
const ROOF_LIGHT := "#5b636e"
const ROOF_DARK := "#2b313a"
const ROOF_BACK := "#343b44"
const ROOF_RIDGE := "#1e232a"
const PLASTER := "#ebdab6"
const PLASTER_LIGHT := "#f6e9c9"
const PLASTER_SHADE := "#cfba8f"
const TIMBER := "#5e442e"
const TIMBER_LIGHT := "#8a684a"
const DOOR := "#4e3728"
const PAPER := "#f1e6cb"
const STONE := "#a9a190"
const STONE_LIGHT := "#cfc7b4"
const STONE_DARK := "#7d7663"
const STONE_LINE := "#6d675a"
const WALL_TOP := "#b5b19c"
const WALL_TOP_LIGHT := "#ccc8b1"
const WALL_FACE := "#908d7c"
const WALL_FACE_LIGHT := "#a6a390"
const WALL_FACE_DARK := "#6b6e5f"
const STRAW := "#d2b46e"
const STRAW_LIGHT := "#e9d59c"
const STRAW_DARK := "#a3854c"
const MUD := "#c9b58c"
const MUD_SHADE := "#a99467"
const WOOD := "#7b5c40"
const WOOD_DARK := "#58402c"
const WOOD_LIGHT := "#a08060"
const LACQUER := "#a63e2a"
const LACQUER_LIGHT := "#c35a3c"
const AWNING := "#e6dcc4"
const AWNING_SHADE := "#c2b598"
const FLAG_RED := "#b5432e"
const FLAG_RED_LIGHT := "#d06a4b"
const IRON := "#5f6368"
const ROPE := "#b9a26f"

const DEFAULT_HOUSE := {
	"wall_height": 26.0, "roof_rise": 11.0, "overhang": 5.0, "hip": 0.0, "roof": "tile",
	"door": true, "door_x": 0.0, "awning": false, "wall": "plaster", "horns": false,
}


func house(c: SvgCanvas, size: Vector2, style: Dictionary, rng: RandomNumberGenerator) -> void:
	var s: Dictionary = DEFAULT_HOUSE.merged(style, true)
	var w := size.x
	var d := size.y
	var h: float = s.wall_height
	var over: float = s.overhang
	var hip: float = s.hip * w
	var x0 := -w * 0.5
	var x1 := w * 0.5
	var y_back := -d - over - h
	var y_ridge: float = -d * 0.5 - h - s.roof_rise
	var y_front := over - h
	c.soft_shadow(PackedVector2Array([Vector2(x0 - over, -d - over), Vector2(x1 + over, -d - over),
		Vector2(x1 + over, over), Vector2(x0 - over, over)]), Vector2(7, 6), 0.26)
	_facade(c, s, x0, x1, -h, 0.0, rng)
	var back := PackedVector2Array([Vector2(x0 - over, y_back), Vector2(x1 + over, y_back),
		Vector2(x1 - hip, y_ridge), Vector2(x0 + hip, y_ridge)])
	var slope := PackedVector2Array([Vector2(x0 + hip, y_ridge), Vector2(x1 - hip, y_ridge),
		Vector2(x1 + over, y_front), Vector2(x0 - over, y_front)])
	_roof_surface(c, back, s, rng, false)
	if hip > 0.0:
		var lit := ROOF_LIGHT if s.roof == "tile" else STRAW_LIGHT
		var shaded := ROOF_DARK if s.roof == "tile" else STRAW_DARK
		c.polygon(PackedVector2Array([Vector2(x0 - over, y_back), Vector2(x0 - over, y_front),
			Vector2(x0 + hip, y_ridge)]), lit, INK, DETAIL)
		c.polygon(PackedVector2Array([Vector2(x1 + over, y_back), Vector2(x1 + over, y_front),
			Vector2(x1 - hip, y_ridge)]), shaded, INK, DETAIL)
	_roof_surface(c, slope, s, rng, true)
	c.stroke_path(SvgCanvas.polygon_path(slope), INK, OUTLINE)
	var ridge_a := Vector2(x0 + hip - 1.5, y_ridge)
	var ridge_b := Vector2(x1 - hip + 1.5, y_ridge)
	if s.roof == "thatch":
		# A capped straw roll along the ridge, tied at intervals.
		var ridge_centre := (ridge_a + ridge_b) * 0.5
		var half := (ridge_b.x - ridge_a.x) * 0.5 + 2.0
		c.blob(SvgCanvas.rect_points(ridge_centre.x - half, y_ridge - 2.7, half * 2.0, 5.4),
			STRAW_DARK, rng, 0.45, INK, 0.7)
		c.polyline(PackedVector2Array([Vector2(ridge_a.x - 1.0, y_ridge - 1.3),
			ridge_centre + Vector2(0, -1.7), Vector2(ridge_b.x + 1.0, y_ridge - 1.3)]), STRAW, 0.9, 0.7)
		for i in range(1, 5):
			var x := ridge_a.x + (ridge_b.x - ridge_a.x) * float(i) / 5.0
			c.line(Vector2(x, y_ridge - 3.0), Vector2(x, y_ridge + 3.0), "#6d5a3c", 0.7)
	else:
		c.hand_line(ridge_a, ridge_b, INK, 4.4, rng, 0.12)
		c.hand_line(ridge_a, ridge_b, ROOF_RIDGE, 2.8, rng, 0.12)
		c.line(ridge_a + Vector2(0.8, -0.9), ridge_b - Vector2(0.8, -0.9), ROOF_LIGHT, 0.7, 0.6)
		# Segmented ridge caps along the main ridge, as on the reference roofs.
		var caps := maxi(1, int((ridge_b.x - ridge_a.x) / 13.0))
		for i in range(caps):
			var cap_x: float = ridge_a.x + (ridge_b.x - ridge_a.x) * (float(i) + 0.5) / float(caps)
			c.box(Vector2(cap_x, y_ridge - 0.4), 5.2, 3.8, ROOF_DARK, INK, 0.4)
		c.box(ridge_a, 3.6, 3.8, ROOF_DARK, INK, DETAIL)
		c.box(ridge_b, 3.6, 3.8, ROOF_DARK, INK, DETAIL)
		if s.horns:
			_horn(c, ridge_a, -1.0)
			_horn(c, ridge_b, 1.0)
	c.hand_line(Vector2(x0 - over, y_back), Vector2(x1 + over, y_back), INK, 1.5, rng, 0.2)
	c.hand_line(Vector2(x0 - over, y_back), Vector2(x0 - over, y_front), INK, 1.7, rng, 0.2)
	c.hand_line(Vector2(x1 + over, y_back), Vector2(x1 + over, y_front), INK, 2.0, rng, 0.2)
	_eave(c, Vector2(x0 - over, y_front), Vector2(x1 + over, y_front), s.roof == "tile", rng)
	if s.awning:
		_awning(c, s.door_x * w, -h + 8.2, rng)
	if s.get("chimney", false):
		_chimney(c, Vector2(x0 + w * 0.3, y_ridge + 5.0))


func _chimney(c: SvgCanvas, at: Vector2) -> void:
	# A boiling shed's flue with a wisp of smoke drifting downwind.
	c.rect(at.x - 2.6, at.y - 9.0, 5.2, 11.0, MUD_SHADE, INK, 0.6)
	c.rect(at.x - 3.4, at.y - 10.2, 6.8, 2.2, STONE_DARK, INK, 0.5)
	var drifts: Array[Vector2] = [Vector2(2.0, -15.0), Vector2(6.5, -23.0), Vector2(12.0, -32.0)]
	for i in range(drifts.size()):
		c.circle(at + drifts[i], 2.8 + i * 1.2, "#d9d6cc", "", 0.0, 0.5 - i * 0.13)


func _roof_surface(c: SvgCanvas, quad: PackedVector2Array, s: Dictionary,
		rng: RandomNumberGenerator, front: bool) -> void:
	if s.roof == "thatch":
		c.polygon(quad, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
			[0.0, STRAW_LIGHT, 1.0], [0.5, STRAW, 1.0], [1.0, STRAW_DARK, 1.0]]))
		c.speckles(SvgCanvas.inset(quad, 1.5), int(quad[1].x * 0.9), rng,
			[STRAW_DARK, STRAW_LIGHT, "#8f7443"], 0.55, Vector2(0.9, 2.4), 0.55)
		return
	c.polygon(quad, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
		[0.0, ROOF_LIGHT if front else ROOF, 1.0], [0.55, ROOF if front else ROOF_BACK, 1.0],
		[1.0, ROOF_DARK, 1.0]]))
	var top := quad[1].x - quad[0].x
	var bottom := quad[2].x - quad[3].x
	var count := maxi(4, int(round(bottom / 4.4)))
	for i in range(count + 1):
		var t := float(i) / float(count)
		var a := quad[0].lerp(quad[1], t)
		var b := quad[3].lerp(quad[2], t)
		var mid := (a + b) * 0.5 + (b - a).orthogonal().normalized() * 0.9
		var d := "M%s %s Q%s %s %s %s" % [SvgCanvas.num(a.x), SvgCanvas.num(a.y),
			SvgCanvas.num(mid.x), SvgCanvas.num(mid.y), SvgCanvas.num(b.x), SvgCanvas.num(b.y)]
		c.stroke_path(d, ROOF_DARK, 0.5, 0.5)
		# Sunlit half-round tiles vary from roll to roll; the last one would overhang the edge.
		if i < count and rng.randf() > 0.35:
			var shift := Vector2(bottom / float(count) * 0.5, 0.0)
			var d2 := "M%s %s Q%s %s %s %s" % [SvgCanvas.num(a.x + shift.x), SvgCanvas.num(a.y),
				SvgCanvas.num(mid.x + shift.x), SvgCanvas.num(mid.y), SvgCanvas.num(b.x + shift.x),
				SvgCanvas.num(b.y)]
			c.stroke_path(d2, ROOF_LIGHT, 0.45, 0.3 + rng.randf() * 0.25)
	for k in range(1, 4):
		var t := float(k) / 4.0
		c.line(quad[0].lerp(quad[3], t), quad[1].lerp(quad[2], t), INK, 0.35, 0.12)


func _curve(a: Vector2, control: Vector2, b: Vector2, count: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(count + 1):
		var t := float(i) / float(count)
		points.append(a.lerp(control, t).lerp(control.lerp(b, t), t))
	return points


func _eave(c: SvgCanvas, a: Vector2, b: Vector2, tiled: bool, rng: RandomNumberGenerator) -> void:
	if not tiled:
		var points := PackedVector2Array()
		for i in range(13):
			points.append(a.lerp(b, float(i) / 12.0) + Vector2(0, rng.randf_range(-0.6, 1.4)))
		c.polyline(points, INK, 2.2)
		c.polyline(points, STRAW_DARK, 1.2)
		return
	# Chinese eaves lift at the corners; a soffit band fills the gap above the sagging curve.
	var lift := Vector2(0, -1.8)
	var curve := _curve(a + lift, (a + b) * 0.5 + Vector2(0, 2.8), b + lift, 18)
	var band := PackedVector2Array([a + Vector2(0, -3.4), b + Vector2(0, -3.4)])
	curve.reverse()
	band.append_array(curve)
	c.polygon(band, ROOF_DARK)
	c.polyline(curve, INK, 2.6)
	c.polyline(curve, ROOF_RIDGE, 1.4)
	for i in range(1, curve.size() - 1):
		c.circle(curve[i] + Vector2(0, -1.3), 0.7, ROOF_LIGHT, "", 0.0, 0.8)


func _horn(c: SvgCanvas, at: Vector2, direction: float) -> void:
	# Upturned ridge end used on the gate tower and the ancestral hall.
	var d := "M%s %s Q%s %s %s %s" % [SvgCanvas.num(at.x), SvgCanvas.num(at.y),
		SvgCanvas.num(at.x + direction * 4.0), SvgCanvas.num(at.y - 0.4),
		SvgCanvas.num(at.x + direction * 5.6), SvgCanvas.num(at.y - 4.6)]
	c.stroke_path(d, INK, 3.8)
	c.stroke_path(d, ROOF_RIDGE, 2.4)
	c.circle(Vector2(at.x + direction * 5.8, at.y - 5.0), 1.1, ROOF_RIDGE, INK, 0.4)


func _facade(c: SvgCanvas, s: Dictionary, x0: float, x1: float, top: float, bottom: float,
		rng: RandomNumberGenerator) -> void:
	var w := x1 - x0
	var shape := SvgCanvas.jitter(SvgCanvas.rect_points(x0, top, w, bottom - top), rng, 0.12)
	var plaster: bool = s.wall != "mud"
	var light := PLASTER_LIGHT if plaster else STRAW_LIGHT
	var base: String = PLASTER if plaster else MUD
	var shade := PLASTER_SHADE if plaster else MUD_SHADE
	c.polygon(shape, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
		[0.0, light, 1.0], [0.55, base, 1.0], [1.0, shade, 1.0]]))
	c.rect(x0, top, w, 6.5, c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [
		[0.0, "#000000", 0.32], [1.0, "#000000", 0.0]]))
	if plaster:
		c.speckles(SvgCanvas.inset(shape, 2.2), int(w * 0.4), rng, [shade, light], 0.5,
			Vector2(1.3, 0.8), 0.5)
	c.rect(x0, bottom - 2.0, w, 2.0, STONE_DARK, INK, DETAIL)
	c.line(Vector2(x0 + 0.5, bottom - 2.0), Vector2(x1 - 0.5, bottom - 2.0), STONE_LIGHT, 0.6, 0.8)
	if s.wall == "lacquer":
		_colonnade(c, x0, x1, top, bottom)
	else:
		for x in [x0 + 0.9, x1 - 0.9]:
			c.rect(x - 0.9, top, 1.8, bottom - top - 2.0, TIMBER, INK, 0.4)
		c.rect(x0 + 0.9, top + 6.6, w - 1.8, 1.7, TIMBER, INK, 0.4)
		var door_x: float = x0 + w * 0.5 + s.door_x * w
		var door_top := top + 9.4
		var door_bottom := bottom - 2.0
		if s.door:
			_door(c, Vector2(door_x, door_top), 15.0, door_bottom - door_top)
			c.rect(door_x - 9.0, bottom - 1.4, 18.0, 1.4, STONE_LIGHT, INK, 0.4)
		else:
			_window(c, Vector2(door_x, door_top + 5.0), 12.0, 6.4)
		for side: float in [-1.0, 1.0]:
			var wx := door_x + side * w * 0.3
			if absf(wx - x0) < 9.0 or absf(wx - x1) < 9.0:
				continue
			_window(c, Vector2(wx, top + 13.2))
	c.stroke_path(SvgCanvas.polygon_path(shape), INK, OUTLINE)
	if s.get("steps", false):
		_steps(c, x0 + w * 0.5)


func _colonnade(c: SvgCanvas, x0: float, x1: float, top: float, bottom: float) -> void:
	# Hall front: lacquered columns with lattice doors between them.
	var w := x1 - x0
	c.rect(x0 + 0.9, top + 6.8, w - 1.8, 2.2, LACQUER, INK, 0.45)
	c.line(Vector2(x0 + 1.4, top + 7.3), Vector2(x1 - 1.4, top + 7.3), LACQUER_LIGHT, 0.5, 0.7)
	var columns := 6
	var gap := (w - 2.0) / float(columns - 1)
	for i in range(columns):
		var x := x0 + 1.0 + gap * float(i)
		if i < columns - 1:
			var px := x + 1.6
			var pw := gap - 3.2
			c.rect(px, top + 9.6, pw, bottom - top - 11.8, "#953a24", INK, 0.55)
			for k in range(1, 3):
				var lx := px + pw * float(k) / 3.0
				c.line(Vector2(lx, top + 10.2), Vector2(lx, bottom - 5.6), LACQUER_LIGHT, 0.4, 0.85)
			for k in range(1, 4):
				var ly := top + 10.2 + (bottom - top - 16.2) * float(k) / 4.0
				c.line(Vector2(px + 0.6, ly), Vector2(px + pw - 0.6, ly), LACQUER_LIGHT, 0.4, 0.85)
			c.rect(px + 0.3, bottom - 5.2, pw - 0.6, 2.4, "#8a6a3c", INK, 0.35)
		c.rect(x - 1.4, top + 8.6, 2.8, bottom - top - 10.6, LACQUER_LIGHT, INK, 0.5)
		c.rect(x + 0.3, top + 8.6, 1.1, bottom - top - 10.6, "#000000", "", 0.0, 0.16)
		c.rect(x - 2.0, bottom - 2.4, 4.0, 2.4, STONE_LIGHT, INK, 0.4)
	# Name board left blank; lettering can be overlaid in-engine.
	c.rect(x0 + w * 0.5 - 9.0, top + 1.4, 18.0, 4.8, "#26303a", INK, 0.5)
	c.rect(x0 + w * 0.5 - 7.8, top + 2.3, 15.6, 3.0, "none", "#c9a95c", 0.45)


func _steps(c: SvgCanvas, x: float) -> void:
	var tones: Array[String] = [STONE_LIGHT, STONE, STONE_DARK]
	for i in range(3):
		var half := 22.0 + i * 5.0
		var y := i * 2.4
		c.rect(x - half, y, half * 2.0, 2.4, tones[i], INK, 0.45)
		c.line(Vector2(x - half + 0.6, y + 0.4), Vector2(x + half - 0.6, y + 0.4), "#ffffff", 0.4, 0.35)


func _door(c: SvgCanvas, at: Vector2, w: float, h: float) -> void:
	c.rect(at.x - w * 0.5, at.y, w, h, DOOR, INK, 0.75)
	c.rect(at.x - w * 0.5 + 1.3, at.y + 1.3, w - 2.6, h - 2.6, "none", TIMBER_LIGHT, 0.5)
	c.line(Vector2(at.x, at.y + 1.0), Vector2(at.x, at.y + h - 1.0), INK, 0.5, 0.85)
	for dy in [3.4, 7.4]:
		if dy > h - 1.5:
			continue
		for dx in [-3.6, 3.6]:
			c.circle(Vector2(at.x + dx, at.y + dy), 0.6, "#b99a56", INK, 0.3)


func _window(c: SvgCanvas, at: Vector2, w: float = 11.0, h: float = 6.2) -> void:
	c.rect(at.x - w * 0.5, at.y - h * 0.5, w, h, PAPER, TIMBER, 0.85)
	for i in range(1, 4):
		var x := at.x - w * 0.5 + w * float(i) / 4.0
		c.line(Vector2(x, at.y - h * 0.5 + 0.5), Vector2(x, at.y + h * 0.5 - 0.5), TIMBER, 0.45)
	c.line(Vector2(at.x - w * 0.5 + 0.5, at.y), Vector2(at.x + w * 0.5 - 0.5, at.y), TIMBER, 0.45)
	c.line(Vector2(at.x - w * 0.5 + 0.7, at.y + 0.8), Vector2(at.x + w * 0.5 - 0.7, at.y + 0.8),
		"#ffffff", 0.5, 0.35)


func _awning(c: SvgCanvas, x: float, y: float, rng: RandomNumberGenerator) -> void:
	var shape := PackedVector2Array([Vector2(x - 16, y), Vector2(x + 16, y),
		Vector2(x + 19, y + 6.4), Vector2(x - 19, y + 6.4)])
	for side in [-1.0, 1.0]:
		c.outlined_line(Vector2(x + side * 18.4, y + 6.2), Vector2(x + side * 18.4, 0.0), TIMBER, 1.1)
	c.soft_shadow(PackedVector2Array([Vector2(x - 19, y + 6.4), Vector2(x + 19, y + 6.4),
		Vector2(x + 19, -1.0), Vector2(x - 19, -1.0)]), Vector2(3, 0), 0.16)
	c.polygon(SvgCanvas.jitter(shape, rng, 0.2), c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [
		[0.0, "#f3ecda", 1.0], [0.7, AWNING, 1.0], [1.0, AWNING_SHADE, 1.0]]), INK, 0.75)
	for i in range(1, 4):
		var t := float(i) / 4.0
		c.hand_line(Vector2(x - 16 + 32 * t, y + 0.6), Vector2(x - 19 + 38 * t, y + 6.2),
			AWNING_SHADE, 0.45, rng, 0.2, 0.8)
	for i in range(6):
		var sx := x - 19 + 38.0 * float(i) / 6.0
		c.stroke_path("M%s %s q3.2 1.8 6.3 0" % [SvgCanvas.num(sx), SvgCanvas.num(y + 6.4)],
			AWNING_SHADE, 0.5, 0.9)


# ---------------------------------------------------------------- fortifications

func _stone_face(c: SvgCanvas, quad: PackedVector2Array, rng: RandomNumberGenerator,
		lit: bool, course: float = 6.0) -> void:
	# Ashlar courses on a vertical face given as top-left, top-right, bottom-right, bottom-left.
	var base := WALL_FACE_LIGHT if lit else WALL_FACE_DARK
	var shade := WALL_FACE if lit else "#565a4d"
	c.polygon(quad, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [[0.0, base, 1.0], [1.0, shade, 1.0]]))
	var left := minf(quad[0].x, quad[3].x)
	var right := maxf(quad[1].x, quad[2].x)
	var top := minf(quad[0].y, quad[1].y)
	var bottom := maxf(quad[2].y, quad[3].y)
	var rows := int((bottom - top) / course)
	var serial := 0
	for row in range(rows + 1):
		var y := top + row * course
		c.line(Vector2(left, y), Vector2(right, y), STONE_LINE, 0.55, 0.6)
		var x := left + (10.0 if row % 2 == 1 else 0.0)
		while x < right:
			var w := 15.0 + fposmod(serial * 7.3, 8.0)
			var x_end := minf(x + w, right)
			if row < rows and rng.randf() > 0.5:
				c.rect(x + 0.7, y + 0.7, x_end - x - 1.4, course - 1.4,
					WALL_TOP_LIGHT if rng.randf() > 0.45 else WALL_FACE_DARK, "", 0.0, 0.15)
			c.line(Vector2(x_end, y), Vector2(x_end, minf(y + course, bottom)), STONE_LINE, 0.5, 0.5)
			x = x_end + 0.01
			serial += 1
	c.stroke_path(SvgCanvas.polygon_path(quad), INK, OUTLINE)


func _walkway(c: SvgCanvas, r: Rect2, rng: RandomNumberGenerator) -> void:
	var outline := SvgCanvas.polygon_path(SvgCanvas.rect_points(r.position.x, r.position.y, r.size.x, r.size.y))
	c.polygon(SvgCanvas.jitter(SvgCanvas.rect_points(r.position.x, r.position.y, r.size.x, r.size.y),
		rng, 0.1), c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
		[0.0, WALL_TOP_LIGHT, 1.0], [0.6, WALL_TOP, 1.0], [1.0, "#8f907d", 1.0]]))
	var row := 0
	var y := r.position.y + 8.0
	while y < r.end.y - 1.5:
		c.line(Vector2(r.position.x + 0.8, y), Vector2(r.end.x - 0.8, y), STONE_LINE, 0.45, 0.4)
		var x := r.position.x + 8.0 + (8.0 if row % 2 == 1 else 0.0)
		while x < r.end.x - 1.5:
			c.line(Vector2(x, y - 8.0), Vector2(x, y), STONE_LINE, 0.4, 0.3)
			x += 16.0
		y += 8.0
		row += 1
	c.stroke_path(outline, INK, 0.7)


func _merlons(c: SvgCanvas, x_from: float, x_to: float, y: float) -> void:
	# Parapet along a south-facing edge at screen y: a low wall topped by merlons.
	c.rect(x_from, y - 3.2, x_to - x_from, 3.2, WALL_TOP_LIGHT, INK, 0.5)
	c.rect(x_from, y, x_to - x_from, 4.6, WALL_FACE_LIGHT, INK, 0.5)
	var x := x_from + 3.0
	while x < x_to - 7.0:
		c.rect(x, y - 8.2, 7.5, 5.2, "#c9c6ae", INK, 0.6)
		c.rect(x, y - 3.0, 7.5, 7.6, WALL_FACE_LIGHT, INK, 0.6)
		c.rect(x + 5.2, y - 3.0, 2.3, 7.6, "#000000", "", 0.0, 0.12)
		x += 13.0


func _merlons_along_y(c: SvgCanvas, x: float, y_from: float, y_to: float) -> void:
	# Parapet along a north-south edge: only the merlon tops are visible. They stay inside the
	# wall walk so the walk's outline remains the silhouette.
	c.rect(x + 0.6, y_from + 0.6, 3.8, y_to - y_from - 1.2, WALL_TOP_LIGHT, INK, 0.4)
	var y := y_from + 6.0
	while y < y_to - 9.0:
		c.rect(x + 1.0, y, 3.0, 8.0, "#c9c6ae", INK, 0.4)
		y += 13.0


func arrow_tower(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Ground arrow tower: a small stone base, a timber cabin with a red lattice front and a
	# tiled hip roof; the bowman reads from the open deck.
	var size := 32.0
	var base := 9.0
	var upper := 13.0
	var rise := 8.0
	var over := 5.0
	var x0 := -size * 0.5
	var x1 := size * 0.5
	c.soft_shadow(PackedVector2Array([Vector2(x0, -size), Vector2(x1, -size), Vector2(x1, 0), Vector2(x0, 0)]),
		Vector2(7, 7), 0.26)
	_stone_face(c, PackedVector2Array([Vector2(x1 - 2.5, -size - base), Vector2(x1 - 2.5, -base),
		Vector2(x1, 0), Vector2(x1, -size)]), rng, false, 4.0)
	_stone_face(c, PackedVector2Array([Vector2(x0 - 2.5, -base), Vector2(x1 - 2.5, -base),
		Vector2(x1, 0), Vector2(x0, 0)]), rng, true, 4.0)
	_walkway(c, Rect2(x0 - 2.5, -size - base, size + 2.5, size), rng)
	var storey := Rect2(x0 + 5.0, -size - base, size - 10.0, size * 0.75)
	var facade_y: float = storey.end.y - upper
	c.rect(storey.position.x, facade_y, storey.size.x, upper, PLASTER, INK, 0.75)
	c.rect(storey.position.x + 3.5, facade_y + 2.6, storey.size.x - 7.0, upper - 5.2, LACQUER, INK, 0.5)
	c.rect(storey.position.x + 5.0, facade_y + 4.0, storey.size.x - 10.0, upper - 8.0, PAPER, "", 0.0, 0.9)
	var bands := maxi(1, int((storey.size.x - 10.0) / 5.0))
	for i in range(1, bands):
		var lx: float = storey.position.x + 5.0 + (storey.size.x - 10.0) * float(i) / float(bands)
		c.line(Vector2(lx, facade_y + 4.0), Vector2(lx, facade_y + upper - 4.0), LACQUER_LIGHT, 0.45, 0.9)
	var ridge := storey.position.y + storey.size.y * 0.5 - upper
	_roof_pair(c, storey.get_center().x - 1.5, storey.size.x * 0.5, over, 0.0,
		storey.position.y - upper - over, ridge, storey.end.y - upper + over, rng)


func signal_tower(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Signal relay: a tall pole with a red banner and a lit brazier, on a small stone base.
	c.ground_shadow(Vector2(3, 0), 15.0, 5.0, 0.26)
	_stone_face(c, PackedVector2Array([Vector2(9.0, -14.0), Vector2(9.0, -6.0),
		Vector2(11.5, 0), Vector2(11.5, -14.0)]), rng, false, 3.0)
	_stone_face(c, PackedVector2Array([Vector2(-11.5, -6.0), Vector2(9.0, -6.0),
		Vector2(11.5, 0), Vector2(-9.0, 0)]), rng, true, 3.0)
	c.outlined_line(Vector2(0, -6), Vector2(0, -44), WOOD_DARK, 2.2)
	c.outlined_line(Vector2(-9, -12), Vector2(0, -34), WOOD_DARK, 1.2)
	c.outlined_line(Vector2(9, -12), Vector2(0, -34), WOOD_DARK, 1.2)
	c.hand_line(Vector2(-9, -38), Vector2(9, -38), WOOD_DARK, 1.4, rng, 0.2)
	# Brazier: iron basket over a small flame.
	c.polygon(PackedVector2Array([Vector2(-4.5, -40.5), Vector2(4.5, -40.5), Vector2(3.0, -45.0),
		Vector2(-3.0, -45.0)]), IRON, INK, 0.5)
	for flame in [Vector2(-1.8, -49.5), Vector2(1.4, -48.2)]:
		c.polygon(PackedVector2Array([flame + Vector2(-1.6, 0), flame + Vector2(0.2, -4.6),
			flame + Vector2(1.6, -0.6)]), "#e09b3c", "#8a4a1e", 0.5)
	c.polygon(PackedVector2Array([Vector2(0, -44.5), Vector2(3.0, -45.8), Vector2(5.2, -43.4)]),
		"#f0c46a", "#8a4a1e", 0.4)
	# Banner hangs from the cross arm.
	var banner := PackedVector2Array([Vector2(2.2, -36.6), Vector2(16.0, -35.2),
		Vector2(15.4, -25.0), Vector2(2.2, -26.8)])
	c.blob(banner, FLAG_RED, rng, 0.3, INK, 0.6)
	c.polyline(PackedVector2Array([Vector2(4.4, -31.0), Vector2(13.6, -30.4)]), FLAG_RED_LIGHT, 0.8, 0.8)


func sentry_tower(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Scouting outpost: a thatched lookout hut on four posts with a small teal pennant.
	c.ground_shadow(Vector2(3, 0), 16.0, 6.0, 0.26)
	for point in [Vector2(-11, 0), Vector2(-3, 0), Vector2(5, 0), Vector2(12, 0)]:
		c.outlined_line(point, point + Vector2(0, -24), WOOD_DARK, 1.7)
	c.hand_line(Vector2(-12, -16), Vector2(12, -16), WOOD_DARK, 1.1, rng, 0.2)
	c.hand_line(Vector2(-11, -24), Vector2(12, -24), WOOD_LIGHT, 4.2, rng, 0.2)
	c.hand_line(Vector2(-11, -24), Vector2(12, -24), WOOD_DARK, 1.4, rng, 0.2)
	for x in [-8.0, 0.0, 8.0]:
		c.line(Vector2(x, -24), Vector2(x, -27), WOOD_DARK, 0.9)
	c.polyline(PackedVector2Array([Vector2(-13, -27), Vector2(13, -27)]), WOOD_DARK, 1.5)
	# Thatch cone: a bell-shaped roof from a narrow apex down to the eave ring.
	var bell := PackedVector2Array([Vector2(0, -41), Vector2(-4, -40), Vector2(-9, -36),
		Vector2(-12.5, -31), Vector2(-13.5, -27), Vector2(13.5, -27), Vector2(12.5, -31),
		Vector2(9, -36), Vector2(4, -40)])
	c.blob(bell, STRAW, rng, 0.4, INK, 0.8)
	c.polyline(PackedVector2Array([Vector2(-11.5, -29.5), Vector2(0, -30.5), Vector2(11.5, -29.5)]),
		STRAW_DARK, 0.9, 0.8)
	for i in range(5):
		var t := float(i) / 4.0
		c.line(Vector2(-10 + 20 * t, -29.5), Vector2(-2 + 4 * t, -39.5), STRAW_DARK, 0.5, 0.6)
	c.circle(Vector2(0, -41), 1.4, WOOD_DARK, INK, 0.5)
	c.outlined_line(Vector2(13, -30), Vector2(13, -40), WOOD_DARK, 1.0)
	c.polygon(PackedVector2Array([Vector2(13.2, -40), Vector2(22.0, -38.4), Vector2(13.2, -36.6)]),
		"#6bc6d1", INK, 0.45)


func barricade(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Wooden abatis after the 纪效新书 reference: crossed logs with sharpened stakes.
	c.ground_shadow(Vector2(3, 0), 17.0, 5.0, 0.26)
	for frame: Vector2 in [Vector2(-7, -6), Vector2(7, -6)]:
		for direction: float in [-1.0, 1.0]:
			var a: Vector2 = frame + Vector2(-6 * direction, 6)
			var b: Vector2 = frame + Vector2(6 * direction, -10)
			c.outlined_line(a, b, WOOD, 3.0)
			c.polygon(PackedVector2Array([b, b + Vector2(-1.6 * direction, 3.2),
				b + Vector2(1.6 * direction, 3.2)]), WOOD_DARK, INK, 0.4)
	c.hand_line(Vector2(-15, -2), Vector2(15, -2), WOOD_DARK, 3.4, rng, 0.2)
	c.hand_line(Vector2(-13, -8), Vector2(13, -8), WOOD, 2.6, rng, 0.2)
	# A couple of bound spears bristling upward.
	for spear: Vector2 in [Vector2(-3, -10), Vector2(4, -12)]:
		c.outlined_line(spear, spear + Vector2(2.4, -7), WOOD_LIGHT, 1.3)
		c.polygon(PackedVector2Array([spear + Vector2(2.4, -7), spear + Vector2(1.2, -10.4),
			spear + Vector2(3.6, -9.0)]), IRON, INK, 0.4)
	for rope_at: Vector2 in [Vector2(-6, -3), Vector2(6, -3)]:
		c.line(rope_at + Vector2(-2.4, 0), rope_at + Vector2(2.4, 0), ROPE, 1.0)


func wall_tile(c: SvgCanvas, vertical: bool, at: Vector2, rng: RandomNumberGenerator) -> void:
	# 32x32 stone strip tile. The horizontal version carries its coping along the top edge;
	# the vertical one along the left edge, so 16-unit strips sample the right band.
	c.rect(at.x, at.y, 32.0, 32.0, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
		[0.0, WALL_FACE, 1.0], [1.0, WALL_FACE_DARK, 1.0]]))
	var serial := 0
	if not vertical:
		var y := at.y + 4.0
		while y < at.y + 32.0:
			c.line(Vector2(at.x, y), Vector2(at.x + 32.0, y), STONE_LINE, 0.55, 0.55)
			var x := at.x + (8.0 if int((y - at.y) / 6.0) % 2 == 1 else 0.0)
			while x < at.x + 32.0:
				var w := 12.0 + fposmod(serial * 5.7, 6.0)
				c.line(Vector2(x, y - 6.0), Vector2(minf(x, at.x + 32.0), y), STONE_LINE, 0.5, 0.4)
				x += w
				serial += 1
			y += 6.0
		c.rect(at.x, at.y, 32.0, 3.4, WALL_TOP_LIGHT, INK, 0.5)
		c.rect(at.x, at.y + 3.4, 32.0, 1.2, WALL_FACE_DARK, "", 0.0, 0.6)
		var mx := at.x + 2.0
		while mx < at.x + 32.0:
			c.rect(mx, at.y - 0.5, 6.0, 2.6, "#c9c6ae", INK, 0.45)
			mx += 13.0
	else:
		var x := at.x + 4.0
		while x < at.x + 32.0:
			c.line(Vector2(x, at.y), Vector2(x, at.y + 32.0), STONE_LINE, 0.55, 0.55)
			var y := at.y + (8.0 if int((x - at.x) / 6.0) % 2 == 1 else 0.0)
			while y < at.y + 32.0:
				var h := 12.0 + fposmod(serial * 5.7, 6.0)
				c.line(Vector2(x - 6.0, y), Vector2(x, minf(y, at.y + 32.0)), STONE_LINE, 0.5, 0.4)
				y += h
				serial += 1
			x += 6.0
		c.rect(at.x, at.y, 3.4, 32.0, WALL_TOP_LIGHT, INK, 0.5)
		c.rect(at.x + 3.4, at.y, 1.2, 32.0, WALL_FACE_DARK, "", 0.0, 0.6)
		var my := at.y + 2.0
		while my < at.y + 32.0:
			c.rect(at.x - 0.5, my, 2.6, 6.0, "#c9c6ae", INK, 0.45)
			my += 13.0


func bastion(c: SvgCanvas, size: float, rng: RandomNumberGenerator) -> void:
	# Watchtower bastion in the reference's look: battered stone base, an open stone deck,
	# a tall timber upper storey with cream panels and a red lattice, a tiled hip roof, and
	# the fixed crossbow on the front deck.
	var base := 20.0
	var upper := 26.0
	var rise := 10.0
	var over := 6.0
	var x0 := -size * 0.5
	var x1 := size * 0.5
	c.soft_shadow(PackedVector2Array([Vector2(x0, -size), Vector2(x1, -size), Vector2(x1, 0), Vector2(x0, 0)]),
		Vector2(9, 9), 0.28)
	_stone_face(c, PackedVector2Array([Vector2(x1 - 3.0, -size - base), Vector2(x1 - 3.0, -base),
		Vector2(x1, 0), Vector2(x1, -size)]), rng, false, 5.0)
	_stone_face(c, PackedVector2Array([Vector2(x0 - 3.0, -base), Vector2(x1 - 3.0, -base),
		Vector2(x1, 0), Vector2(x0, 0)]), rng, true, 5.0)
	c.polygon(PackedVector2Array([Vector2(x0 - 3.6, -4.6), Vector2(x1 + 0.6, -4.6),
		Vector2(x1 + 1.4, 0), Vector2(x0 - 1.4, 0)]), WALL_FACE_DARK, INK, 0.6)
	var deck := Rect2(x0 - 3.0, -size - base, size + 3.0, size)
	_walkway(c, deck, rng)
	var storey := Rect2(x0 + 6.0, deck.position.y, size - 12.0, size * 0.42)
	# The south facade hangs from the storey's front edge, so the roof leaves a visible band.
	var facade_y: float = storey.end.y - upper
	c.rect(storey.position.x, facade_y, storey.size.x, upper, PLASTER, INK, 0.8)
	c.rect(storey.position.x + 4.5, facade_y + 3.0, storey.size.x - 9.0,
		upper - 6.0, LACQUER, INK, 0.5)
	c.rect(storey.position.x + 6.0, facade_y + 4.6, storey.size.x - 12.0,
		upper - 9.2, PAPER, "", 0.0, 0.9)
	var bands := maxi(1, int((storey.size.x - 12.0) / 6.0))
	for i in range(1, bands):
		var lx: float = storey.position.x + 6.0 + (storey.size.x - 12.0) * float(i) / float(bands)
		c.line(Vector2(lx, facade_y + 4.6), Vector2(lx, facade_y + upper - 4.6),
			LACQUER_LIGHT, 0.45, 0.9)
	for px in [storey.position.x + 0.6, storey.end.x - 3.0]:
		c.rect(px, facade_y, 2.4, upper, TIMBER, INK, 0.5)
	# Side parapets first; the roof overlaps their back halves.
	_merlons_along_y(c, deck.position.x, deck.position.y, deck.end.y - 4.0)
	_merlons_along_y(c, deck.end.x - 4.6, deck.position.y, deck.end.y - 4.0)
	var ridge := deck.position.y - upper + storey.size.y * 0.5 - rise
	_roof_pair(c, storey.get_center().x - 1.5, storey.size.x * 0.5, over, 0.0,
		deck.position.y - upper - over, ridge, storey.end.y - upper + over, rng)
	_ballista(c, Vector2(deck.get_center().x, -base - size * 0.30))
	_bolt_bundle(c, Vector2(deck.get_center().x - 15.0, -base - size * 0.44))
	_banner(c, Vector2(deck.end.x - 10.0, -base - 5.0), 30.0, rng)
	_merlons(c, deck.position.x, deck.end.x, deck.end.y)


func _ballista(c: SvgCanvas, at: Vector2) -> void:
	c.ground_shadow(at + Vector2(1.5, 1.0), 13.0, 9.0, 0.28)
	c.rect(at.x - 6.5, at.y - 8.5, 13.0, 17.0, WOOD_DARK, INK, 0.7)
	c.rect(at.x - 5.0, at.y - 7.0, 10.0, 14.0, WOOD, INK, 0.4)
	c.rect(at.x - 1.7, at.y - 9.5, 3.4, 18.0, WOOD_LIGHT, INK, 0.55)
	c.rect(at.x - 12.5, at.y - 2.4, 25.0, 2.8, WOOD_LIGHT, INK, 0.6)
	c.line(Vector2(at.x - 12.0, at.y - 1.0), Vector2(at.x + 12.0, at.y - 1.0), "#e9e2d0", 0.45)
	c.line(Vector2(at.x, at.y - 8.0), Vector2(at.x, at.y + 8.6), WOOD_LIGHT, 0.8)
	c.polygon(PackedVector2Array([Vector2(at.x, at.y + 11.0), Vector2(at.x - 1.1, at.y + 8.0),
		Vector2(at.x + 1.1, at.y + 8.0)]), IRON, INK, 0.3)


func _bolt_bundle(c: SvgCanvas, at: Vector2) -> void:
	c.ground_shadow(at, 6.5, 3.5, 0.25)
	c.ellipse(at, 6.0, 3.2, WOOD_LIGHT, INK, 0.6)
	for i in range(5):
		var y := at.y - 2.0 + i * 1.0
		c.line(Vector2(at.x - 5.0, y), Vector2(at.x + 5.0, y), WOOD_DARK, 0.4, 0.7)
	c.line(Vector2(at.x - 1.0, at.y - 3.2), Vector2(at.x - 1.0, at.y + 3.2), "#b99a56", 0.8)


func _banner(c: SvgCanvas, base: Vector2, height: float, rng: RandomNumberGenerator) -> void:
	c.ground_shadow(base + Vector2(2.5, 1.0), 4.0, 2.2, 0.25)
	c.outlined_line(base, base + Vector2(0, -height), WOOD_DARK, 1.3)
	var top := base + Vector2(0, -height)
	c.polygon(PackedVector2Array([top + Vector2(0, 1.6), top + Vector2(1.0, -2.8),
		top + Vector2(1.9, 1.6)]), IRON, INK, 0.35)
	var flag := PackedVector2Array([top + Vector2(1.2, 2.4), top + Vector2(15.0, 4.0),
		top + Vector2(13.6, 10.2), top + Vector2(1.2, 11.0)])
	c.blob(flag, FLAG_RED, rng, 0.3, INK, 0.6)
	c.polyline(PackedVector2Array([top + Vector2(2.6, 6.6), top + Vector2(12.6, 7.2)]),
		FLAG_RED_LIGHT, 0.8, 0.8)


func gate(c: SvgCanvas, size: Vector2, orientation: String, layer: String, state: String,
		with_tower: bool, rng: RandomNumberGenerator) -> void:
	# Three layers per gate: "upper" sits over actors, the two "floor" states sit under them.
	# Orientations: the passage runs north-south ("south" or "north" opening) or east-west ("side").
	var h := 32.0
	var w := size.x
	var d := size.y
	var x0 := -w * 0.5
	var x1 := w * 0.5
	var half := 24.0
	# The wall top is the footprint lifted by its height and nudged west to show the east face.
	var top := Rect2(x0 - 3.0, -d - h, w, d)
	var slot := Rect2()
	if orientation == "north":
		slot = Rect2(-half, top.position.y, half * 2.0, d)
	elif orientation == "side":
		slot = Rect2(top.position.x, -d * 0.5 - half - h, w, half * 2.0)
	if layer == "floor":
		c.soft_shadow(PackedVector2Array([Vector2(x0, -d), Vector2(x1, -d), Vector2(x1, 0),
			Vector2(x0, 0)]), Vector2(8, 8), 0.28)
		if orientation == "south":
			_passage_front(c, Rect2(-half, -22.0, half * 2.0, 22.0), state)
		else:
			_passage_plan(c, slot, state, orientation == "side")
		return
	_stone_face(c, PackedVector2Array([Vector2(x1 - 3.0, -d - h), Vector2(x1 - 3.0, -h),
		Vector2(x1, 0), Vector2(x1, -d)]), rng, false)
	if orientation == "south":
		_stone_face(c, PackedVector2Array([Vector2(x0 - 3.0, -h), Vector2(-half, -h),
			Vector2(-half, 0), Vector2(x0, 0)]), rng, true)
		_stone_face(c, PackedVector2Array([Vector2(half, -h), Vector2(x1 - 3.0, -h),
			Vector2(x1, 0), Vector2(half, 0)]), rng, true)
		_stone_face(c, PackedVector2Array([Vector2(-half, -h), Vector2(half, -h),
			Vector2(half, -22.0), Vector2(-half, -22.0)]), rng, true, 5.0)
		# Dressed jambs and lintel course around the opening.
		c.rect(-half - 3.2, -26.6, 3.2, 26.6, STONE_LIGHT, INK, 0.55)
		c.rect(half, -26.6, 3.2, 26.6, STONE_LIGHT, INK, 0.55)
		c.rect(-half - 3.2, -26.6, half * 2.0 + 6.4, 4.0, STONE_LIGHT, INK, 0.55)
		c.line(Vector2(-half - 2.6, -25.8), Vector2(half + 2.6, -25.8), "#ffffff", 0.5, 0.5)
	else:
		_stone_face(c, PackedVector2Array([Vector2(x0 - 3.0, -h), Vector2(x1 - 3.0, -h),
			Vector2(x1, 0), Vector2(x0, 0)]), rng, true)
	# Wall walk, leaving the passage open where it runs under the top.
	match orientation:
		"south":
			_walkway(c, top, rng)
		"north":
			_walkway(c, Rect2(top.position.x, top.position.y, slot.position.x - top.position.x, d), rng)
			_walkway(c, Rect2(slot.end.x, top.position.y, top.end.x - slot.end.x, d), rng)
		_:
			_walkway(c, Rect2(top.position.x, top.position.y, w, slot.position.y - top.position.y), rng)
			_walkway(c, Rect2(top.position.x, slot.end.y, w, top.end.y - slot.end.y), rng)
	if with_tower:
		_tower(c, orientation, top, h, rng)
	_merlons(c, top.position.x, top.end.x, top.end.y)
	_merlons_along_y(c, top.position.x, top.position.y, top.end.y - 4.0)
	_merlons_along_y(c, top.end.x - 4.6, top.position.y, top.end.y - 4.0)
	c.rect(top.position.x, top.position.y, top.size.x, 4.6, WALL_TOP_LIGHT, INK, 0.45)


func _passage_front(c: SvgCanvas, r: Rect2, state: String) -> void:
	if state == "closed":
		c.rect(r.position.x, r.position.y, r.size.x, r.size.y, "#6b3a28", INK, 0.7)
		c.rect(r.position.x + 1.5, r.position.y + 1.5, r.size.x - 3.0, r.size.y - 2.2, "none",
			WOOD_LIGHT, 0.5)
		var seam := r.get_center().x
		c.line(Vector2(seam, r.position.y + 1.0), Vector2(seam, r.end.y - 0.5), INK, 0.6, 0.9)
		for row in range(4):
			for col in range(5):
				c.circle(Vector2(r.position.x + 5.0 + col * 9.5, r.position.y + 4.2 + row * 4.6),
					0.75, "#c9a95c", INK, 0.3)
		for side: float in [-1.0, 1.0]:
			c.circle(Vector2(seam + side * 3.4, r.end.y - 3.4), 1.2, "none", "#c9a95c", 0.7)
	else:
		# Open: the lit floor fades into the dark passage, leaves folded back against the walls.
		c.rect(r.position.x, r.position.y, r.size.x, r.size.y, c.linear_gradient(
			Vector2(0, 0), Vector2(0, 1), [[0.0, "#171513", 1.0], [0.55, "#2e2a24", 1.0],
			[1.0, "#5a5346", 1.0]]))
		for i in range(1, 5):
			var t := float(i) / 5.0
			var y := r.end.y - r.size.y * t
			var inset := 3.0 * t
			c.line(Vector2(r.position.x + inset, y), Vector2(r.end.x - inset, y), "#6e6657",
				0.4, 0.3 + 0.12 * t)
		for side: float in [-1.0, 1.0]:
			var x := r.position.x if side < 0.0 else r.end.x - 3.2
			c.rect(x, r.position.y, 3.2, r.size.y, "#6b3a28", INK, 0.5)
			c.line(Vector2(x + 1.6, r.position.y + 0.8), Vector2(x + 1.6, r.end.y - 0.8),
				WOOD_LIGHT, 0.4, 0.8)
	c.rect(r.position.x, r.end.y - 1.2, r.size.x, 1.2, STONE_LIGHT, INK, 0.4)


func _passage_plan(c: SvgCanvas, r: Rect2, state: String, along_x: bool) -> void:
	# Passage seen from above through the gap in the wall walk.
	c.rect(r.position.x, r.position.y, r.size.x, r.size.y, "#2a2722")
	if along_x:
		for x in range(int(r.position.x) + 6, int(r.end.x) - 3, 8):
			c.line(Vector2(x, r.position.y + 1.5), Vector2(x, r.end.y - 1.5), "#4a453b", 0.4, 0.6)
	else:
		for y in range(int(r.position.y) + 6, int(r.end.y) - 3, 8):
			c.line(Vector2(r.position.x + 1.5, y), Vector2(r.end.x - 1.5, y), "#4a453b", 0.4, 0.6)
	if state == "closed":
		# Closed leaves seen from above: a bar at the outer end of the passage.
		var bar := Rect2(r.end.x - 5.0, r.position.y + 1.0, 4.0, r.size.y - 2.0) if along_x \
			else Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 4.0)
		c.rect(bar.position.x, bar.position.y, bar.size.x, bar.size.y, "#6b3a28", INK, 0.5)
		for i in range(5):
			var t := (float(i) + 0.5) / 5.0
			var at := bar.position + Vector2(bar.size.x * t, bar.size.y * 0.5) if along_x \
				else bar.position + Vector2(bar.size.x * 0.5, bar.size.y * t)
			c.circle(at, 0.6, "#c9a95c", "", 0.0, 0.9)
	else:
		if along_x:
			c.rect(r.position.x, r.position.y + 0.8, r.size.x, 2.4, "#6b3a28", INK, 0.4)
			c.rect(r.position.x, r.end.y - 3.2, r.size.x, 2.4, "#6b3a28", INK, 0.4)
		else:
			c.rect(r.position.x + 0.8, r.position.y, 2.4, r.size.y, "#6b3a28", INK, 0.4)
			c.rect(r.end.x - 3.2, r.position.y, 2.4, r.size.y, "#6b3a28", INK, 0.4)
	c.stroke_path(SvgCanvas.polygon_path(SvgCanvas.rect_points(r.position.x, r.position.y,
		r.size.x, r.size.y)), INK, 0.7)


func _tower(c: SvgCanvas, orientation: String, top: Rect2, h: float,
		rng: RandomNumberGenerator) -> void:
	# Gate tower standing on the wall walk. Heights stack: wall, pavilion body, roof.
	var body := 24.0
	var rise := 14.0
	var over := 8.0
	var cx := top.get_center().x
	if orientation != "side":
		var front := top.end.y - 6.0
		var back := front - 32.0
		_tower_facade(c, Rect2(cx - 44.0, front - h - body, 88.0, body))
		_roof_pair(c, cx, 44.0, over, 0.1, back - over - h - body,
			(front + back) * 0.5 - h - body - rise, front + over - h - body, rng)
		return
	var plan_front := top.get_center().y + 44.0
	var plan_back := plan_front - 88.0
	var ridge_front := plan_front - 24.0 - h - body - rise
	var ridge_back := plan_back + 24.0 - h - body - rise
	var eave_front := plan_front + over - h - body
	var eave_back := plan_back - over - h - body
	var reach := 16.0 + over
	_tower_end(c, Rect2(cx - 16.0, plan_front - h - body, 32.0, body))
	var west := PackedVector2Array([Vector2(cx, ridge_back), Vector2(cx, ridge_front),
		Vector2(cx - reach, eave_front), Vector2(cx - reach, eave_back)])
	var east := PackedVector2Array([Vector2(cx, ridge_back), Vector2(cx, ridge_front),
		Vector2(cx + reach, eave_front), Vector2(cx + reach, eave_back)])
	var south := PackedVector2Array([Vector2(cx, ridge_front), Vector2(cx + reach, eave_front),
		Vector2(cx - reach, eave_front)])
	var north := PackedVector2Array([Vector2(cx, ridge_back), Vector2(cx - reach, eave_back),
		Vector2(cx + reach, eave_back)])
	var style := {"roof": "tile"}
	c.polygon(north, ROOF_BACK)
	c.polygon(west, ROOF_LIGHT)
	c.polygon(east, ROOF_DARK)
	# The hip end facing the camera is a triangle, so it gets radiating tile lines of its own.
	c.polygon(south, c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [
		[0.0, ROOF_LIGHT, 1.0], [1.0, ROOF, 1.0]]))
	for i in range(1, 11):
		c.line(south[0], south[1].lerp(south[2], float(i) / 11.0), ROOF_DARK, 0.45, 0.4)
	for i in range(int((ridge_front - ridge_back) / 4.4) + 1):
		var y := ridge_back + i * 4.4
		c.line(Vector2(cx - 0.6, y), Vector2(cx - reach + 1.0, y + rise - over), ROOF_RIDGE, 0.45, 0.4)
		c.line(Vector2(cx + 0.6, y), Vector2(cx + reach - 1.0, y + rise - over), "#2f3439", 0.45, 0.45)
	for quad in [north, west, east, south]:
		c.stroke_path(SvgCanvas.polygon_path(quad), INK, OUTLINE)
	c.hand_line(Vector2(cx, ridge_back), Vector2(cx, ridge_front), INK, 4.4, rng, 0.12)
	c.hand_line(Vector2(cx, ridge_back), Vector2(cx, ridge_front), ROOF_RIDGE, 2.8, rng, 0.12)
	# The ridge runs away from the camera, so its ornament curls up at the far end.
	var horn := "M%s %s Q%s %s %s %s" % [SvgCanvas.num(cx), SvgCanvas.num(ridge_back),
		SvgCanvas.num(cx - 4.0), SvgCanvas.num(ridge_back - 0.6),
		SvgCanvas.num(cx - 5.4), SvgCanvas.num(ridge_back - 5.0)]
	c.stroke_path(horn, INK, 3.8)
	c.stroke_path(horn, ROOF_RIDGE, 2.4)
	_eave(c, Vector2(cx - reach, eave_front), Vector2(cx + reach, eave_front), true, rng)


func _tower_facade(c: SvgCanvas, r: Rect2) -> void:
	c.rect(r.position.x, r.position.y, r.size.x, r.size.y, LACQUER, INK, 0.8)
	var panels := 6
	var gap := r.size.x / float(panels)
	for i in range(panels):
		var x := r.position.x + gap * float(i)
		c.rect(x + 2.2, r.position.y + 1.2, gap - 4.4, r.size.y - 6.2, "#953a24", INK, 0.5)
		for k in range(1, 4):
			var lx := x + 2.2 + (gap - 4.4) * float(k) / 4.0
			c.line(Vector2(lx, r.position.y + 1.8), Vector2(lx, r.end.y - 5.6), LACQUER_LIGHT, 0.4, 0.85)
		for k in range(1, 3):
			var ly := r.position.y + 1.8 + (r.size.y - 7.8) * float(k) / 3.0
			c.line(Vector2(x + 2.8, ly), Vector2(x + gap - 2.8, ly), LACQUER_LIGHT, 0.4, 0.85)
		c.rect(x, r.position.y, 2.2, r.size.y, LACQUER_LIGHT, INK, 0.45)
	# Balcony rail along the bottom.
	c.rect(r.position.x, r.end.y - 4.4, r.size.x, 4.4, LACQUER_LIGHT, INK, 0.5)
	for i in range(int(r.size.x / 4.2)):
		var x := r.position.x + 2.6 + i * 4.2
		c.line(Vector2(x, r.end.y - 4.0), Vector2(x, r.end.y - 0.6), INK, 0.35, 0.6)


func _tower_end(c: SvgCanvas, r: Rect2) -> void:
	c.rect(r.position.x, r.position.y, r.size.x, r.size.y, LACQUER, INK, 0.8)
	c.rect(r.position.x + 3.0, r.position.y + 1.4, r.size.x - 6.0, r.size.y - 6.2, "#953a24", INK, 0.5)
	for k in range(1, 4):
		var lx := r.position.x + 3.0 + (r.size.x - 6.0) * float(k) / 4.0
		c.line(Vector2(lx, r.position.y + 2.0), Vector2(lx, r.end.y - 5.4), LACQUER_LIGHT, 0.4, 0.85)
	c.rect(r.position.x, r.end.y - 4.4, r.size.x, 4.4, LACQUER_LIGHT, INK, 0.5)
	for i in range(7):
		var x := r.position.x + 2.6 + i * 4.2
		c.line(Vector2(x, r.end.y - 4.0), Vector2(x, r.end.y - 0.6), INK, 0.35, 0.6)


func _roof_pair(c: SvgCanvas, cx: float, half: float, over: float, hip_ratio: float,
		y_back: float, y_ridge: float, y_front: float, rng: RandomNumberGenerator) -> void:
	# Hipped roof with an east-west ridge: back slope, hip ends, front slope, ridge and eaves.
	var hip := hip_ratio * half * 2.0
	var back := PackedVector2Array([Vector2(cx - half - over, y_back), Vector2(cx + half + over, y_back),
		Vector2(cx + half - hip, y_ridge), Vector2(cx - half + hip, y_ridge)])
	var slope := PackedVector2Array([Vector2(cx - half + hip, y_ridge), Vector2(cx + half - hip, y_ridge),
		Vector2(cx + half + over, y_front), Vector2(cx - half - over, y_front)])
	var style := {"roof": "tile"}
	_roof_surface(c, back, style, rng, false)
	c.polygon(PackedVector2Array([back[0], Vector2(cx - half - over, y_front), back[3]]),
		ROOF_LIGHT, INK, DETAIL)
	c.polygon(PackedVector2Array([back[1], Vector2(cx + half + over, y_front), back[2]]),
		ROOF_DARK, INK, DETAIL)
	_roof_surface(c, slope, style, rng, true)
	c.stroke_path(SvgCanvas.polygon_path(slope), INK, OUTLINE)
	var a := Vector2(cx - half + hip - 1.5, y_ridge)
	var b := Vector2(cx + half - hip + 1.5, y_ridge)
	c.hand_line(a, b, INK, 4.4, rng, 0.12)
	c.hand_line(a, b, ROOF_RIDGE, 2.8, rng, 0.12)
	c.line(a + Vector2(0.8, -0.9), b - Vector2(0.8, -0.9), ROOF_LIGHT, 0.7, 0.6)
	_horn(c, a, -1.0)
	_horn(c, b, 1.0)
	c.hand_line(Vector2(cx - half - over, y_back), Vector2(cx + half + over, y_back), INK, 1.5, rng, 0.2)
	c.hand_line(Vector2(cx - half - over, y_back), Vector2(cx - half - over, y_front), INK, 1.7, rng, 0.2)
	c.hand_line(Vector2(cx + half + over, y_back), Vector2(cx + half + over, y_front), INK, 2.0, rng, 0.2)
	_eave(c, Vector2(cx - half - over, y_front), Vector2(cx + half + over, y_front), true, rng)


# ---------------------------------------------------------------- ancestral hall pieces

func wing(c: SvgCanvas, size: Vector2, rng: RandomNumberGenerator) -> void:
	# A narrow side hall whose ridge runs north-south; its gable end faces the camera.
	var w := size.x
	var d := size.y
	var h := 24.0
	var rise := 10.0
	var over := 4.0
	var x0 := -w * 0.5
	var x1 := w * 0.5
	c.soft_shadow(PackedVector2Array([Vector2(x0 - over, -d - over), Vector2(x1 + over, -d - over),
		Vector2(x1 + over, over), Vector2(x0 - over, over)]), Vector2(7, 6), 0.26)
	_facade(c, {"wall": "plaster", "door": true, "door_x": 0.0}, x0, x1, -h, 0.0, rng)
	var y_rt := -d - h - rise
	var y_rb := -h - rise
	c.polygon(PackedVector2Array([Vector2(0, y_rt), Vector2(0, y_rb), Vector2(x1 + over, -h),
		Vector2(x1 + over, y_rt + rise)]), ROOF_DARK)
	var west := PackedVector2Array([Vector2(0, y_rt), Vector2(0, y_rb), Vector2(x0 - over, -h),
		Vector2(x0 - over, y_rt + rise)])
	c.polygon(west, c.linear_gradient(Vector2(0, 0), Vector2(1, 0), [
		[0.0, ROOF_LIGHT, 1.0], [1.0, ROOF, 1.0]]))
	var count := int(d / 4.4)
	for i in range(count + 1):
		var y := y_rb - i * 4.4
		c.line(Vector2(-0.6, y), Vector2(x0 - over + 1.0, y + rise - 1.4), ROOF_DARK, 0.45, 0.45)
		c.line(Vector2(0.6, y), Vector2(x1 + over - 1.0, y + rise - 1.4), ROOF_RIDGE, 0.45, 0.4)
	var east := PackedVector2Array([Vector2(0, y_rt), Vector2(0, y_rb), Vector2(x1 + over, -h),
		Vector2(x1 + over, y_rt + rise)])
	# Gable triangle over the south wall, then the bargeboards and the ridge.
	c.polygon(PackedVector2Array([Vector2(x0 - over, -h), Vector2(0, -h - rise), Vector2(x1 + over, -h)]),
		PLASTER_SHADE, INK, 0.6)
	for quad in [west, east]:
		c.stroke_path(SvgCanvas.polygon_path(quad), INK, OUTLINE)
	c.hand_line(Vector2(0, y_rt), Vector2(0, -h - rise - 0.5), INK, 4.4, rng, 0.12)
	c.hand_line(Vector2(0, y_rt), Vector2(0, -h - rise - 0.5), ROOF_RIDGE, 2.8, rng, 0.12)
	_eave(c, Vector2(x0 - over, -h), Vector2(x1 + over, -h), true, rng)


func flag_platform(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Stone base with the militia's banner: the signal source of the refuge.
	var s := 32.0
	var h := 8.0
	c.soft_shadow(PackedVector2Array([Vector2(-s * 0.5, -s), Vector2(s * 0.5, -s), Vector2(s * 0.5, 0),
		Vector2(-s * 0.5, 0)]), Vector2(7, 6), 0.26)
	_stone_face(c, PackedVector2Array([Vector2(s * 0.5 - 3.0, -s - h), Vector2(s * 0.5 - 3.0, -h),
		Vector2(s * 0.5, 0), Vector2(s * 0.5, -s)]), rng, false, 4.0)
	_stone_face(c, PackedVector2Array([Vector2(-s * 0.5 - 3.0, -h), Vector2(s * 0.5 - 3.0, -h),
		Vector2(s * 0.5, 0), Vector2(-s * 0.5, 0)]), rng, true, 4.0)
	_walkway(c, Rect2(-s * 0.5 - 3.0, -s - h, s, s), rng)
	var base := Vector2(-1.5, -s * 0.5 - h)
	c.outlined_line(base, base + Vector2(0, -74.0), WOOD_DARK, 1.5)
	c.outlined_line(base + Vector2(-12.0, -69.0), base + Vector2(16.0, -69.0), WOOD_DARK, 1.2)
	var top := base + Vector2(0, -74.0)
	c.polygon(PackedVector2Array([top + Vector2(0, 2.0), top + Vector2(1.2, -3.4),
		top + Vector2(2.3, 2.0)]), IRON, INK, 0.35)
	var banner := PackedVector2Array([base + Vector2(2.4, -67.6), base + Vector2(21.0, -67.6),
		base + Vector2(20.2, -34.0), base + Vector2(2.4, -36.4)])
	c.blob(banner, FLAG_RED, rng, 0.3, INK, 0.7)
	c.polygon(PackedVector2Array([base + Vector2(4.2, -65.4), base + Vector2(19.2, -65.4),
		base + Vector2(18.6, -62.4), base + Vector2(4.2, -62.6)]), FLAG_RED_LIGHT, "", 0.0, 0.8)
	c.circle(base + Vector2(11.8, -51.0), 5.2, "#d9b45a", INK, 0.5)
	c.circle(base + Vector2(11.8, -51.0), 2.3, FLAG_RED, "", 0.0, 0.9)
	for i in range(5):
		var x := 3.4 + i * 3.8
		c.line(base + Vector2(x, -35.6), base + Vector2(x, -31.6), "#d9b45a", 0.6)


func gate_roof(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Courtyard gate: two lacquered posts under a tiled roof; people pass beneath it.
	for x in [-30.0, 30.0]:
		c.rect(x - 1.8, -22.0, 3.6, 22.0, LACQUER_LIGHT, INK, 0.6)
		c.rect(x + 0.4, -22.0, 1.3, 22.0, "#000000", "", 0.0, 0.16)
		c.rect(x - 2.6, -2.4, 5.2, 2.4, STONE_LIGHT, INK, 0.4)
	c.rect(-33.0, -25.0, 66.0, 3.4, LACQUER, INK, 0.5)
	_roof_pair(c, 0.0, 34.0, 6.0, 0.0, -47.0, -39.0, -15.0, rng)


func low_wall(c: SvgCanvas, x0: float, x1: float, rng: RandomNumberGenerator) -> void:
	# Courtyard wall running east-west; its front face sits on y = 0.
	var h := 12.0
	var thickness := 6.0
	c.soft_shadow(PackedVector2Array([Vector2(x0, -thickness), Vector2(x1, -thickness),
		Vector2(x1, 0), Vector2(x0, 0)]), Vector2(6, 5), 0.22)
	c.polygon(SvgCanvas.jitter(SvgCanvas.rect_points(x0, -h, x1 - x0, h), rng, 0.12),
		c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [[0.0, PLASTER, 1.0], [1.0, PLASTER_SHADE, 1.0]]),
		INK, 0.7)
	c.rect(x0, -2.0, x1 - x0, 2.0, STONE_DARK, INK, 0.45)
	c.rect(x0 - 1.5, -thickness - h, x1 - x0 + 3.0, thickness, ROOF, INK, 0.6)
	c.rect(x0 - 1.5, -thickness - h + thickness * 0.5 - 1.2, x1 - x0 + 3.0, 2.4, ROOF_RIDGE)
	var x := x0 + 2.0
	while x < x1 - 2.0:
		c.line(Vector2(x, -thickness - h + 0.8), Vector2(x, -h - 0.8), ROOF_DARK, 0.4, 0.45)
		x += 4.4
	c.hand_line(Vector2(x0 - 1.5, -h), Vector2(x1 + 1.5, -h), INK, 2.0, rng, 0.12)
	c.hand_line(Vector2(x0 - 1.5, -h), Vector2(x1 + 1.5, -h), ROOF_RIDGE, 1.1, rng, 0.12)


func low_wall_ns(c: SvgCanvas, x: float, y_from: float, y_to: float) -> void:
	# Courtyard wall running north-south from y_from (back) to y_to (front); only its coping shows.
	var h := 12.0
	c.rect(x - 3.0, y_to - h, 6.0, h, PLASTER_SHADE, INK, 0.6)
	c.rect(x - 3.0, y_to - h, 6.0, 1.6, ROOF_RIDGE)
	c.rect(x - 3.5, y_from - h, 7.0, y_to - y_from, ROOF, INK, 0.6)
	c.rect(x - 1.2, y_from - h, 2.4, y_to - y_from, ROOF_RIDGE)
	c.rect(x - 3.0, y_to - 2.0, 6.0, 2.0, STONE_DARK, INK, 0.45)
