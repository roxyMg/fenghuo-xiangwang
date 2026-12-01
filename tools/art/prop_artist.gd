extends RefCounted
## Draws scenery props in footprint space (origin at the front centre, up is negative) and
## composes the three village kits from houses, props and ground tiles.

const SvgCanvas := preload("res://tools/art/svg_canvas.gd")
const BuildingArtist := preload("res://tools/art/building_artist.gd")

const INK := "#332d27"
const EARTH := "#d0bc92"
const EARTH_LIGHT := "#e0d1ab"
const EARTH_DARK := "#a5916a"
const LANE := "#ddcfa9"
const GRASS := "#9aa25c"
const GRASS_DARK := "#6e7c42"
const GRASS_LIGHT := "#c1c47c"
const LEAF := "#a3a75e"
const LEAF_DARK := "#5f7038"
const LEAF_LIGHT := "#c9cc7e"
const PINE := "#44603a"
const PINE_DARK := "#33492c"
const TRUNK := "#66523e"
const STRAW := "#d2b46e"
const STRAW_LIGHT := "#e9d59c"
const STRAW_DARK := "#a3854c"
const WATER := "#7ea8a3"
const WATER_LIGHT := "#b3cdc5"
const WATER_DARK := "#59867f"
const SALT := "#f1ede2"
const SALT_SHADE := "#d4cdbc"
const WOOD := "#7b5c40"
const WOOD_DARK := "#58402c"
const WOOD_LIGHT := "#a08060"
const ROPE := "#b9a26f"
const NET := "#e2dac2"
const FISH := "#9aa7ad"
const BASKET := "#c39c5c"
const BASKET_DARK := "#92703c"


# ---------------------------------------------------------------- vegetation and small props

func tree(c: SvgCanvas, size: float, kind: String, rng: RandomNumberGenerator) -> void:
	var r := size * 0.42
	c.ground_shadow(Vector2(r * 0.5, -size * 0.02), r * 1.1, r * 0.42, 0.32)
	c.outlined_line(Vector2(0, 0), Vector2(0, -size * 0.42), TRUNK, size * 0.075)
	if kind == "bamboo":
		_bamboo(c, size, rng)
		return
	var centre := Vector2(0, -size * 0.6)
	var dark := LEAF_DARK
	var mid := LEAF
	var light := LEAF_LIGHT
	var stretch := Vector2.ONE
	if kind == "cypress":
		dark = PINE_DARK
		mid = PINE
		light = "#6f8c55"
		stretch = Vector2(0.72, 1.25)
	elif kind == "willow":
		dark = "#7d8f4e"
		mid = "#a9b566"
		light = "#cdd48a"
	var lobes: Array[Vector2] = []
	for i in range(7):
		var angle := TAU * float(i) / 7.0 + rng.randf_range(-0.3, 0.3)
		lobes.append(centre + Vector2(cos(angle) * r * 0.55 * stretch.x,
			sin(angle) * r * 0.5 * stretch.y))
	lobes.append(centre)
	for lobe in lobes:
		c.blob(SvgCanvas.ellipse_points(lobe + Vector2(r * 0.1, r * 0.12), r * 0.5, r * 0.44, 10),
			dark, rng, 0.8, INK, 0.6)
	for i in range(5):
		var lobe: Vector2 = lobes[i] * 0.75 + centre * 0.25 + Vector2(-r * 0.12, -r * 0.14)
		c.blob(SvgCanvas.ellipse_points(lobe, r * 0.4, r * 0.34, 10), mid, rng, 0.7)
	for i in range(3):
		var lobe: Vector2 = lobes[i] * 0.45 + centre * 0.55 + Vector2(-r * 0.22, -r * 0.26)
		c.blob(SvgCanvas.ellipse_points(lobe, r * 0.22, r * 0.17, 9), light, rng, 0.5, "", 0.0, 0.85)
	var canopy := SvgCanvas.ellipse_points(centre, r * 0.95 * stretch.x, r * 0.85 * stretch.y, 14)
	c.speckles(canopy, int(size * 0.5), rng, [dark, light], 0.45, Vector2(1.4, 0.9), 0.5)
	if kind == "willow":
		for i in range(9):
			var x := -r * 0.85 + r * 1.7 * float(i) / 8.0
			c.hand_line(Vector2(x, centre.y + r * 0.4),
				Vector2(x + rng.randf_range(-1.5, 1.5), centre.y + r * 1.45), "#8fa057", 0.5,
				rng, 0.3, 0.8)


func _bamboo(c: SvgCanvas, size: float, rng: RandomNumberGenerator) -> void:
	for i in range(5):
		var x := -size * 0.22 + size * 0.11 * float(i)
		var top := -size * (0.7 + rng.randf_range(0.0, 0.25))
		c.hand_line(Vector2(x * 0.6, 0), Vector2(x, top), "#7f8f4a", 1.3, rng, 0.5)
		for k in range(1, 4):
			var y := top * float(k) / 4.0
			c.line(Vector2(x * 0.95 - 1.2, y), Vector2(x * 0.95 + 1.2, y), "#5e6b36", 0.5)
		for k in range(3):
			var at := Vector2(x + rng.randf_range(-6, 6), top + rng.randf_range(2, 14))
			c.line(at, at + Vector2(rng.randf_range(-7, 7), rng.randf_range(-5, 2)), "#93a653", 1.6, 0.9)


func haystack(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	c.ground_shadow(Vector2(3, -1), 12.0, 4.5, 0.3)
	c.blob(SvgCanvas.ellipse_points(Vector2(0, -5), 10.5, 7.5, 12), STRAW, rng, 0.5, INK, 0.7)
	c.blob(SvgCanvas.ellipse_points(Vector2(-1.5, -13.5), 6.5, 5.5, 12), c.radial_gradient(
		Vector2(0.4, 0.35), 0.7, [[0.0, STRAW_LIGHT, 1.0], [0.6, STRAW, 1.0], [1.0, STRAW_DARK, 1.0]]),
		rng, 0.5, INK, 0.7)
	c.outlined_line(Vector2(0, -18), Vector2(0, -24), WOOD_DARK, 1.1)
	c.speckles(SvgCanvas.ellipse_points(Vector2(0, -5), 9.5, 6.5, 12), 26, rng,
		[STRAW_DARK, STRAW_LIGHT], 0.45, Vector2(2.2, 0.6), 0.6)


func straw_rack(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 32x16: two posts, a pole, and straw hung to dry.
	c.ground_shadow(Vector2(2, 0), 17.0, 3.5, 0.25)
	for x in [-14.0, 14.0]:
		c.outlined_line(Vector2(x, 0), Vector2(x, -19.0), WOOD_DARK, 1.6)
	c.outlined_line(Vector2(-17, -19), Vector2(17, -19), WOOD_DARK, 1.6)
	for i in range(9):
		var x := -12.0 + i * 3.0
		for k in range(3):
			c.hand_line(Vector2(x + k * 0.9 - 0.9, -18.5), Vector2(x + k * 0.9 - 0.9 + rng.randf_range(-0.8, 0.8), -6.0),
				STRAW if k != 1 else STRAW_DARK, 0.9, rng, 0.2, 0.95)


func salt_stack(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 32x32: a mat-covered mound of salt.
	c.ground_shadow(Vector2(3, -2), 15.0, 5.5, 0.28)
	c.blob(SvgCanvas.ellipse_points(Vector2(0, -9), 13.0, 9.0, 12), SALT, rng, 0.5, INK, 0.7)
	c.blob(SvgCanvas.ellipse_points(Vector2(-1.5, -14.5), 8.0, 4.6, 12), STRAW, rng, 0.4, INK, 0.6)
	c.stroke_path("M-12 -9 Q0 -3 12 -9", ROPE, 0.7, 0.9)
	c.stroke_path("M-9 -14 Q0 -9 9 -14", ROPE, 0.6, 0.8)
	c.polyline(PackedVector2Array([Vector2(-11, -12), Vector2(-6, -17), Vector2(2, -18.5)]),
		"#ffffff", 0.7, 0.8)


func boat(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 64x24: a plank-built sampan with a woven mat canopy, seen from above.
	c.ellipse(Vector2(2, -10), 31.0, 8.5, "#000000", "", 0.0, 0.0, 0.22)
	var hull := PackedVector2Array([Vector2(-31, -11), Vector2(-22, -18.5), Vector2(18, -18.5),
		Vector2(31, -13), Vector2(31, -11), Vector2(18, -3.5), Vector2(-22, -3.5), Vector2(-31, -9)])
	c.polygon(SvgCanvas.jitter(hull, rng, 0.2), c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [
		[0.0, WOOD_LIGHT, 1.0], [1.0, WOOD, 1.0]]), INK, 0.8)
	for y in [-14.5, -11.0, -7.5]:
		c.line(Vector2(-20, y), Vector2(18, y), WOOD_DARK, 0.4, 0.6)
	c.ellipse(Vector2(-1, -11), 13.0, 5.6, "#3d3933", INK, 0.7)
	for x in [-10.0, -5.5, -1.0, 3.5, 8.0]:
		c.stroke_path("M%s -15.4 Q%s -18.4 %s -15.4" % [SvgCanvas.num(x - 2.2), SvgCanvas.num(x), SvgCanvas.num(x + 2.2)],
			"#6a6258", 0.45, 0.8)
	c.outlined_line(Vector2(12, -9), Vector2(30, -21), WOOD_LIGHT, 1.1)
	c.polygon(PackedVector2Array([Vector2(29, -21), Vector2(34, -24), Vector2(31, -19.5)]), WOOD, INK, 0.4)


func dock(c: SvgCanvas, size: Vector2, rng: RandomNumberGenerator) -> void:
	# Planked landing on posts; the shadow falls on the water.
	var w := size.x
	var d := size.y
	c.rect(-w * 0.5 + 3.0, -d + 4.0, w, d, "#000000", "", 0.0, 0.2)
	c.rect(-w * 0.5, -d, w, d, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
		[0.0, WOOD_LIGHT, 1.0], [1.0, WOOD, 1.0]]), INK, 0.8)
	var y := -d + 4.0
	while y < -1.0:
		c.hand_line(Vector2(-w * 0.5 + 0.8, y), Vector2(w * 0.5 - 0.8, y), WOOD_DARK, 0.5, rng, 0.1, 0.7)
		y += 4.0
	var x := -w * 0.5 + 3.0
	while x < w * 0.5:
		c.rect(x - 1.3, -d - 0.4, 2.6, 2.6, WOOD_DARK, INK, 0.4)
		c.rect(x - 1.3, -2.2, 2.6, 2.6, WOOD_DARK, INK, 0.4)
		x += 16.0


func net_rack(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 32x32: two posts carrying a pole with a net hung to dry.
	c.ground_shadow(Vector2(2, 0), 17.0, 4.0, 0.25)
	var net := Rect2(-11.0, -18.0, 22.0, 14.0)
	c.rect(net.position.x, net.position.y, net.size.x, net.size.y, "#000000", "", 0.0, 0.1)
	_diagonals(c, net, 1.0)
	_diagonals(c, net, -1.0)
	for x in [-14.0, 14.0]:
		c.outlined_line(Vector2(x, 0), Vector2(x, -21.0), WOOD_DARK, 1.7)
	c.outlined_line(Vector2(-17, -21), Vector2(17, -21), WOOD_DARK, 1.7)
	for i in range(4):
		c.ellipse(Vector2(-9.0 + i * 6.0, -4.0), 1.6, 1.1, "#d9c27c", INK, 0.35)


func _diagonals(c: SvgCanvas, r: Rect2, direction: float) -> void:
	# 45-degree mesh lines clipped to the rectangle.
	for k in range(-7, 8):
		var x0 := r.position.x + r.size.x * 0.5 + k * 4.2 - direction * r.size.y * 0.5
		var enter := maxf(0.0, (r.position.x - x0) / direction) if direction > 0.0 \
			else maxf(0.0, (x0 - r.end.x) / -direction)
		var leave := minf(r.size.y, (r.end.x - x0) / direction) if direction > 0.0 \
			else minf(r.size.y, (x0 - r.position.x) / -direction)
		if leave <= enter:
			continue
		c.line(Vector2(x0 + direction * enter, r.position.y + enter),
			Vector2(x0 + direction * leave, r.position.y + leave), NET, 0.4, 0.8)


func fish_rack(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 32x16: split fish hanging from a pole.
	c.ground_shadow(Vector2(2, 0), 17.0, 3.0, 0.22)
	for x in [-14.0, 14.0]:
		c.outlined_line(Vector2(x, 0), Vector2(x, -15.0), WOOD_DARK, 1.5)
	c.outlined_line(Vector2(-17, -15), Vector2(17, -15), WOOD_DARK, 1.5)
	for i in range(4):
		var x := -9.0 + i * 6.0
		c.line(Vector2(x, -14.5), Vector2(x, -11.5), NET, 0.4)
		c.ellipse(Vector2(x, -8.0), 1.5, 3.4, FISH, INK, 0.4)
		c.polygon(PackedVector2Array([Vector2(x - 1.3, -5.2), Vector2(x + 1.3, -5.2), Vector2(x, -2.6)]),
			"#7f8c92", INK, 0.35)
		c.line(Vector2(x - 0.8, -9.4), Vector2(x + 0.8, -9.4), "#ffffff", 0.4, 0.6)


func baskets(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 16x16: two wicker baskets.
	c.ground_shadow(Vector2(1, 0), 9.0, 3.0, 0.25)
	for at in [Vector2(-3.5, -5.5), Vector2(4.5, -9.0)]:
		c.ellipse(at, 5.0, 3.7, BASKET, INK, 0.6)
		c.ellipse(at + Vector2(0, -0.6), 3.6, 2.3, "#dcb878", BASKET_DARK, 0.5)
		c.stroke_path("M%s %s q3.4 2.2 6.8 0" % [SvgCanvas.num(at.x - 3.4), SvgCanvas.num(at.y + 0.6)],
			BASKET_DARK, 0.45, 0.7)


func windmill(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 40x40: sail windmill driving a chain pump, after the reference salt village.
	c.ground_shadow(Vector2(3, 0), 18.0, 6.0, 0.28)
	c.outlined_line(Vector2(-13, 0), Vector2(-2, -36), WOOD, 2.6)
	c.outlined_line(Vector2(13, 0), Vector2(2, -36), WOOD, 2.6)
	c.outlined_line(Vector2(-9, -16), Vector2(9, -16), WOOD_DARK, 1.4)
	c.outlined_line(Vector2(-6, -28), Vector2(6, -28), WOOD_DARK, 1.2)
	var hub := Vector2(0, -38)
	c.circle(hub, 2.6, WOOD_DARK, INK, 0.6)
	for i in range(4):
		var angle := TAU * float(i) / 4.0 + 0.4
		var direction := Vector2(cos(angle), sin(angle))
		var across := direction.orthogonal()
		var tip := hub + direction * 24.0
		c.polygon(PackedVector2Array([hub + direction * 3.0 + across * 1.0,
			tip + across * 5.2, tip - across * 0.6, hub + direction * 3.0 - across * 1.0]),
			"#e9dfc6", INK, 0.55, 0.94)
		c.line(hub + direction * 3.0, tip, WOOD_DARK, 1.0)
		c.line(hub + direction * 14.0 + across * 3.4, hub + direction * 14.0 - across * 0.8, WOOD_DARK, 0.5)
	c.rect(-9.0, -4.5, 18.0, 4.5, WOOD_LIGHT, INK, 0.5)
	c.rect(-8.0, -3.6, 16.0, 1.8, "#8fb5ae", "", 0.0, 0.9)


func fence(c: SvgCanvas, rng: RandomNumberGenerator) -> void:
	# Footprint 32x10: wood post-and-rail fence running east-west.
	c.ground_shadow(Vector2(1, 0), 17.0, 3.0, 0.2)
	for x in [-14.0, 0.0, 14.0]:
		c.outlined_line(Vector2(x, -1.0), Vector2(x, -12.0), WOOD_DARK, 1.7)
	c.hand_line(Vector2(-17, -9.5), Vector2(17, -9.5), WOOD, 1.4, rng, 0.15)
	c.hand_line(Vector2(-17, -5.0), Vector2(17, -5.0), WOOD, 1.2, rng, 0.15)


# ---------------------------------------------------------------- ground tiles

func draw_tile(c: SvgCanvas, kind: String, at: Vector2, rng: RandomNumberGenerator) -> void:
	# Fills a 32x32 square whose top-left corner is `at`; edges are seamless.
	match kind:
		"paddy_flooded":
			c.rect(at.x, at.y, 32.0, 32.0, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
				[0.0, "#c4ddd4", 1.0], [0.5, "#9fc3b6", 1.0], [1.0, "#84a89c", 1.0]]))
			c.stroke_path("M%s %s q4 -1.2 8 0 t8 0" % [SvgCanvas.num(at.x + 3), SvgCanvas.num(at.y + 24)],
				"#d8e9e2", 0.5, 0.7)
			_rows(c, at, ["#5f9440", "#79ad4e"], 5, 3)
		"paddy_green":
			c.rect(at.x, at.y, 32.0, 32.0, "#7fa84e")
			_rows(c, at, [LEAF_DARK, LEAF, LEAF_LIGHT], 5, 3)
		"paddy_gold":
			c.rect(at.x, at.y, 32.0, 32.0, "#c9b46a")
			_rows(c, at, [STRAW_DARK, "#b49a5c"], 5, 3)
		"vegetable":
			c.rect(at.x, at.y, 32.0, 32.0, "#7a6a4e")
			_rows(c, at, ["#6f9640", "#8fb553"], 4, 3)
		"salt_pan":
			c.rect(at.x, at.y, 32.0, 32.0, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
				[0.0, "#d5e8e1", 1.0], [1.0, "#a9cdc2", 1.0]]))
			c.stroke_path("M%s %s q4 -1 8 0 t8 0 t8 0" % [SvgCanvas.num(at.x + 4), SvgCanvas.num(at.y + 11)],
				"#eef4f1", 0.6, 0.8)
			c.hand_line(Vector2(at.x + 2, at.y + 28), Vector2(at.x + 30, at.y + 28), "#f4f1e8", 1.6, rng, 0.5, 0.9)
		"salt_dry":
			c.rect(at.x, at.y, 32.0, 32.0, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [
				[0.0, SALT, 1.0], [1.0, SALT_SHADE, 1.0]]))
			c.speckles(SvgCanvas.rect_points(at.x + 2, at.y + 2, 28, 28), 14, rng,
				["#ffffff", "#bfb8a6"], 0.6, Vector2(1.8, 0.5), 0.7)


func _rows(c: SvgCanvas, at: Vector2, colours: Array, columns: int, lines: int) -> void:
	for row in range(lines):
		var y := at.y + 5.5 + row * (21.0 / float(lines - 1))
		for col in range(columns):
			var x := at.x + 3.5 + col * (25.0 / float(columns - 1))
			c.line(Vector2(x - 1.1, y + 0.4), Vector2(x + 1.1, y - 0.4), colours[(row + col) % colours.size()], 1.3)


# ---------------------------------------------------------------- village kits

func village(c: SvgCanvas, kind: String, footprint: Vector2, building: BuildingArtist,
		rng: RandomNumberGenerator) -> void:
	var w := footprint.x
	var d := footprint.y
	_ground(c, footprint, kind == "salt", rng)
	_grass_tufts(c, footprint, rng)
	if kind == "paddy":
		_lane(c, Vector2(0, -190), Vector2(0, -16), 40.0, rng)
		_place(c, Vector2(-88, -176), func() -> void: building.house(c, Vector2(96, 64), {"awning": true}, rng))
		_place(c, Vector2(88, -176), func() -> void: building.house(c, Vector2(96, 64), {}, rng))
		_place(c, Vector2(0, -96), func() -> void: building.house(c, Vector2(80, 64), {"door_x": 0.1}, rng))
		_field(c, Vector2(-168, -96), 3, 2, ["paddy_flooded", "paddy_green"], rng)
		_field(c, Vector2(72, -92), 2, 1, ["vegetable"], rng)
		_place(c, Vector2(-44, -80), func() -> void: haystack(c, rng))
		_place(c, Vector2(-18, -90), func() -> void: haystack(c, rng))
		_place(c, Vector2(40, -84), func() -> void: straw_rack(c, rng))
		_place(c, Vector2(44, -56), func() -> void: fence(c, rng))
		_place(c, Vector2(84, -56), func() -> void: fence(c, rng))
		_place(c, Vector2(150, -64), func() -> void: tree(c, 58.0, "broadleaf", rng))
		_place(c, Vector2(-152, -124), func() -> void: tree(c, 50.0, "bamboo", rng))
	elif kind == "fisher":
		_water(c, w, 56.0, rng)
		_lane(c, Vector2(-60, -190), Vector2(-60, -52), 36.0, rng)
		_place(c, Vector2(-104, -184), func() -> void: building.house(c, Vector2(80, 64), {}, rng))
		_place(c, Vector2(-8, -168), func() -> void: building.house(c, Vector2(80, 64), {"door_x": -0.1}, rng))
		_place(c, Vector2(96, -176), func() -> void: building.house(c, Vector2(64, 48),
			{"roof": "thatch", "wall": "mud", "hip": 0.1, "wall_height": 22.0}, rng))
		_place(c, Vector2(72, -4), func() -> void: dock(c, Vector2(36, 60), rng))
		_place(c, Vector2(-96, -26), func() -> void: boat(c, rng))
		_place(c, Vector2(-22, -14), func() -> void: boat(c, rng))
		_place(c, Vector2(-150, -74), func() -> void: net_rack(c, rng))
		_place(c, Vector2(-112, -66), func() -> void: net_rack(c, rng))
		_place(c, Vector2(132, -98), func() -> void: fish_rack(c, rng))
		_place(c, Vector2(40, -84), func() -> void: baskets(c, rng))
		_place(c, Vector2(24, -102), func() -> void: fence(c, rng))
		_place(c, Vector2(62, -102), func() -> void: fence(c, rng))
		_place(c, Vector2(-158, -126), func() -> void: tree(c, 60.0, "willow", rng))
		_place(c, Vector2(150, -150), func() -> void: tree(c, 52.0, "broadleaf", rng))
	else:
		_lane(c, Vector2(40, -196), Vector2(40, -16), 38.0, rng)
		_place(c, Vector2(-100, -184), func() -> void: building.house(c, Vector2(80, 64), {}, rng))
		_place(c, Vector2(-4, -176), func() -> void: building.house(c, Vector2(80, 64), {"door_x": 0.12}, rng))
		_place(c, Vector2(104, -184), func() -> void: building.house(c, Vector2(64, 48),
			{"roof": "thatch", "wall": "mud", "hip": 0.1, "wall_height": 22.0, "chimney": true}, rng))
		_field(c, Vector2(-168, -104), 3, 2, ["salt_pan", "salt_dry"], rng)
		_place(c, Vector2(-24, -84), func() -> void: salt_stack(c, rng))
		_place(c, Vector2(22, -76), func() -> void: salt_stack(c, rng))
		_place(c, Vector2(62, -98), func() -> void: baskets(c, rng))
		_place(c, Vector2(148, -148), func() -> void: windmill(c, rng))
		_place(c, Vector2(152, -70), func() -> void: tree(c, 50.0, "broadleaf", rng))
		_place(c, Vector2(-156, -140), func() -> void: tree(c, 44.0, "broadleaf", rng))


func _place(c: SvgCanvas, at: Vector2, draw: Callable) -> void:
	c.open_group("translate(%s %s)" % [SvgCanvas.num(at.x), SvgCanvas.num(at.y)])
	draw.call()
	c.close_group()


func _ground(c: SvgCanvas, footprint: Vector2, salty: bool, rng: RandomNumberGenerator) -> void:
	var w := footprint.x
	var d := footprint.y
	var grass := SvgCanvas.rect_points(-w * 0.5 + 2, -d + 2, w - 4, d - 8)
	c.blob(SvgCanvas.inset(grass, -6.0), GRASS_DARK, rng, 2.5, "", 0.0, 0.9)
	c.blob(grass, GRASS, rng, 2.0, "", 0.0, 1.0)
	var earth := SvgCanvas.rect_points(-w * 0.5 + 12, -d + 14, w - 24, d - 30)
	c.blob(earth, c.linear_gradient(Vector2(0, 0), Vector2(1, 1), [[0.0, EARTH_LIGHT, 1.0],
		[0.6, EARTH, 1.0], [1.0, EARTH_DARK, 1.0]]), rng, 3.0, "", 0.0, 1.0)
	c.speckles(SvgCanvas.inset(earth, 6.0), int(w * d / 900.0), rng,
		[SALT_SHADE, EARTH_DARK, EARTH_LIGHT] if salty else [EARTH_DARK, EARTH_LIGHT], 0.6,
		Vector2(1.6, 1.0), 0.45)


func _lane(c: SvgCanvas, from: Vector2, to: Vector2, width: float, rng: RandomNumberGenerator) -> void:
	var along := (to - from).normalized()
	var across := along.orthogonal() * width * 0.5
	var shape := PackedVector2Array([from - across, to - across * 0.8, to + across * 0.8, from + across])
	c.blob(SvgCanvas.inset(shape, -2.0), EARTH_DARK, rng, 1.5, "", 0.0, 0.45)
	c.blob(shape, c.linear_gradient(Vector2(0, 0), Vector2(1, 0), [[0.0, LANE, 1.0], [1.0, "#d2c29c", 1.0]]),
		rng, 1.2)


const HALL := {"wall": "lacquer", "door": false, "horns": true, "hip": 0.12,
	"wall_height": 30.0, "roof_rise": 18.0, "overhang": 8.0, "steps": true}


func refuge(c: SvgCanvas, footprint: Vector2, building: BuildingArtist,
		rng: RandomNumberGenerator) -> void:
	# The ancestral-hall courtyard from the compact map: a 5 by 8 cell refuge with the hall at the
	# back, a wing on each side, the banner platform, enclosing walls and a roofed south gate.
	var w := footprint.x
	var d := footprint.y
	c.soft_shadow(SvgCanvas.rect_points(-w * 0.5, -d, w, d), Vector2(6, 6), 0.22)
	_paving(c, Rect2(-w * 0.5 + 6.0, -d + 6.0, w - 12.0, d - 12.0), rng)
	# Enclosing walls go down first so the hall roof covers the north wall behind it.
	_place(c, Vector2(0, -250), func() -> void: building.low_wall(c, -80, 80, rng))
	building.low_wall_ns(c, -77, -256, -6)
	building.low_wall_ns(c, 77, -256, -6)
	building.low_wall(c, -80, -32, rng)
	building.low_wall(c, 32, 80, rng)
	building.gate_roof(c, rng)
	_place(c, Vector2(0, -176), func() -> void: building.house(c, Vector2(128, 64), HALL, rng))
	_place(c, Vector2(-52, -96), func() -> void: building.wing(c, Vector2(24, 64), rng))
	_place(c, Vector2(52, -96), func() -> void: building.wing(c, Vector2(24, 64), rng))
	_place(c, Vector2(0, -72), func() -> void: building.flag_platform(c, rng))
	_place(c, Vector2(-66, -40), func() -> void: tree(c, 44.0, "cypress", rng))
	_place(c, Vector2(66, -40), func() -> void: tree(c, 44.0, "cypress", rng))


func _paving(c: SvgCanvas, r: Rect2, rng: RandomNumberGenerator) -> void:
	c.rect(r.position.x, r.position.y, r.size.x, r.size.y, c.linear_gradient(Vector2(0, 0),
		Vector2(1, 1), [[0.0, "#d8d0ba", 1.0], [1.0, "#bdb49c", 1.0]]))
	var row := 0
	var y := r.position.y + 16.0
	while y < r.end.y - 2.0:
		c.line(Vector2(r.position.x + 1.0, y), Vector2(r.end.x - 1.0, y), "#948b74", 0.5, 0.5)
		var x := r.position.x + 16.0 + (16.0 if row % 2 == 1 else 0.0)
		while x < r.end.x - 2.0:
			c.line(Vector2(x, y - 16.0), Vector2(x, y), "#948b74", 0.45, 0.4)
			x += 32.0
		y += 16.0
		row += 1
	# A worn path from the gate up to the hall steps.
	c.rect(-14.0, r.position.y + 6.0, 28.0, r.size.y - 6.0, "#d2c7a8", "", 0.0, 0.55)
	c.speckles(SvgCanvas.inset(SvgCanvas.rect_points(r.position.x, r.position.y, r.size.x, r.size.y), 3.0),
		int(r.size.x * r.size.y / 700.0), rng, ["#a69d85", "#e6dec8"], 0.5, Vector2(1.4, 0.9), 0.4)


func _field(c: SvgCanvas, at: Vector2, columns: int, rows: int, kinds: Array,
		rng: RandomNumberGenerator) -> void:
	# One ground type per row, so a field reads as bands of the same crop or condition.
	var size := Vector2(columns * 32.0, rows * 32.0)
	c.rect(at.x - 2.5, at.y - 2.5, size.x + 5.0, size.y + 5.0, "#000000", "", 0.0, 0.12)
	c.rect(at.x - 2.5, at.y - 2.5, size.x + 5.0, size.y + 5.0, EARTH_DARK, INK, 0.6)
	for row in range(rows):
		for col in range(columns):
			var kind: String = kinds[row % kinds.size()]
			var local := RandomNumberGenerator.new()
			local.seed = hash("%d/%d/%s" % [col, row, kind])
			draw_tile(c, kind, at + Vector2(col * 32.0, row * 32.0), local)


func _water(c: SvgCanvas, w: float, depth: float, rng: RandomNumberGenerator) -> void:
	# A band of water along the front edge with an earth bank.
	var y := -depth
	c.rect(-w * 0.5 + 1, y, w - 2, depth + 2, c.linear_gradient(Vector2(0, 0), Vector2(0, 1), [
		[0.0, WATER_DARK, 1.0], [0.4, WATER, 1.0], [1.0, "#8fb5ae", 1.0]]))
	c.hand_line(Vector2(-w * 0.5 + 1, y), Vector2(w * 0.5 - 1, y), EARTH_DARK, 5.0, rng, 0.8)
	c.hand_line(Vector2(-w * 0.5 + 1, y + 2.5), Vector2(w * 0.5 - 1, y + 2.5), WATER_DARK, 1.2, rng, 0.6, 0.8)
	for i in range(14):
		var at := Vector2(-w * 0.5 + 12 + rng.randf_range(0.0, w - 24), y + rng.randf_range(8, depth - 6))
		c.stroke_path("M%s %s q5 -1.4 10 0 t10 0" % [SvgCanvas.num(at.x), SvgCanvas.num(at.y)],
			WATER_LIGHT, 0.6, 0.75)


func _grass_tufts(c: SvgCanvas, footprint: Vector2, rng: RandomNumberGenerator) -> void:
	for i in range(int(footprint.x * footprint.y / 2600.0)):
		var x := rng.randf_range(-footprint.x * 0.5 + 8, footprint.x * 0.5 - 8)
		var y := rng.randf_range(-footprint.y + 10, -8)
		if absf(x) < 24 and y > -200:
			continue
		for k in range(3):
			c.line(Vector2(x, y), Vector2(x + (k - 1) * 1.6, y - 3.2 - rng.randf() * 1.5), GRASS_DARK, 0.5, 0.7)
