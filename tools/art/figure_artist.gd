extends RefCounted
## Draws one character frame into an SvgCanvas. The origin is the foot anchor used for Y-sorting.
## Light comes from the upper left on every frame, including mirrored facings.

const SvgCanvas := preload("res://tools/art/svg_canvas.gd")

const INK := "#3a342e"
const SKIN := "#e7c9a5"
const SKIN_LIGHT := "#f4dfbd"
const SKIN_SHADE := "#cda27b"
const HAIR := "#2d2825"
const HAIR_SHEEN := "#574d46"
const SHOE := "#2a2724"
const SHOE_FAR := "#3f3934"
const STRAW := "#cfb57b"
const STRAW_LIGHT := "#e3cd96"
const STRAW_DARK := "#a58a55"
const RED := "#a8492f"
const RED_DARK := "#7f3422"
const RED_LIGHT := "#c5654a"
const STEEL := "#d9dcde"
const WOOD_LIGHT := "#b08e62"
const WOOD_DARK := "#5c4532"
const BASKET := "#c9a86a"
const BASKET_LIGHT := "#ddc089"
const BASKET_DARK := "#9c7b45"
const TIE := "#7d3327"
const BOWSTRING := "#efe8d4"
const FLETCHING := "#efe8d4"
const BRASS := "#d8c27c"

const HEAD_Y := -28.7
const HEAD_RADIUS := 6.45
const SHOULDER_Y := -22.4
const WALK_STRIDES := [1.0, 0.0, -1.0, 0.0]
const WALK_BOB := [0.0, -0.7, 0.0, -0.7]

const DEFAULTS := {
	"hem": "long", "head": "topknot", "gear": "none", "collar": "#ece5d3",
	"trousers": "#4f4a44", "load": "#9da45c",
	"head_colour": "#3f4a5c", "head_colour_dark": "#2c3543",
}


func pose_for(column: int) -> Dictionary:
	if column == 0:
		return {"stride": 0.0, "bob": 0.0, "action": 0}
	if column <= 4:
		return {"stride": WALK_STRIDES[column - 1], "bob": WALK_BOB[column - 1], "action": 0}
	return {"stride": 0.0, "bob": 0.0 if column == 5 else -0.8, "action": column - 4}


func draw(c: SvgCanvas, outfit: Dictionary, direction: String, pose: Dictionary,
		rng: RandomNumberGenerator) -> void:
	# Outfit values win over the defaults; merging the other way would erase the variant.
	var o: Dictionary = outfit.merged(DEFAULTS)
	if not o.has("robe_dark"):
		o.robe_dark = "#" + Color(o.robe).darkened(0.18).to_html(false)
	if direction == "down" or direction == "up":
		_frontal(c, o, direction == "up", pose, rng)
	else:
		_profile(c, o, 1.0 if direction == "right" else -1.0, pose, rng)


func _frontal(c: SvgCanvas, o: Dictionary, away: bool, p: Dictionary,
		rng: RandomNumberGenerator) -> void:
	var fy := -1.0 if away else 1.0
	var by: float = p.bob
	var stride: float = p.stride
	var short_robe: bool = o.hem == "short"
	var hem := -10.6 if short_robe else -3.4
	var top := SHOULDER_Y + by
	# Screen side of the figure's right hand: the figure faces the camera when not walking away.
	var side := 1.0 if away else -1.0
	var hands := _frontal_hands(o, fy, by, stride, p, side)
	_shadow(c)
	if o.get("quiver", false):
		_quiver_frontal(c, away, by, side)
	if o.gear == "bow" and int(p.action) > 0 and fy < 0.0:
		_bow_away(c, by, p, true)
	if o.gear == "pole":
		_pole_frontal(c, by, stride, true, side, o.load)
	_foot(c, Vector2(-3.4, -0.9 + fy * (2.4 * maxf(stride, 0.0) - 1.4 * maxf(-stride, 0.0))), true)
	_foot(c, Vector2(3.4, -0.9 + fy * (2.4 * maxf(-stride, 0.0) - 1.4 * maxf(stride, 0.0))), true)
	if short_robe:
		c.outlined_line(Vector2(-3.4, hem + by + 1.4), Vector2(-3.4, -1.2), o.trousers, 3.5)
		c.outlined_line(Vector2(3.4, hem + by + 1.4), Vector2(3.4, -1.2), o.trousers, 3.5)
	_robe_frontal(c, o, top, hem, by, rng)
	if o.has("vest"):
		_vest_frontal(c, o.vest, top, by)
		c.polyline(PackedVector2Array([Vector2(-3.2, top + 0.5), Vector2(0, top + 1.8),
			Vector2(3.2, top + 0.5)]), o.collar, 1.3)
	elif o.has("sash"):
		c.box(Vector2(0, -12.6 + by), 14.6, 2.0, o.sash, INK, 0.5)
		_collar_frontal(c, o, away, top, by)
	else:
		_collar_frontal(c, o, away, top, by)
	if hands.arms:
		# Seen from the front the figure's right hand is on the viewer's left, so each arm
		# runs from the shoulder on the same screen side as its hand.
		c.outlined_line(Vector2(6.4 * side, top + 1.3), hands.r, o.robe_dark, 3.3)
		c.outlined_line(Vector2(-6.4 * side, top + 1.3), hands.l, o.robe_dark, 3.3)
	match o.gear:
		"spear":
			_spear_frontal(c, fy, by, p, side)
		"bow":
			if fy > 0.0 or int(p.action) == 0:
				_bow_front(c, by, p, side)
		"hoe":
			_hoe_frontal(c, side, by, p)
	if o.gear == "pole":
		_pole_frontal(c, by, stride, false, side, o.load)
	if hands.arms:
		c.circle(hands.l, 1.6, SKIN, INK, 0.5)
		c.circle(hands.r, 1.6, SKIN, INK, 0.5)
	if o.gear == "bow" and int(p.action) > 0 and fy < 0.0:
		_bow_away(c, by, p, false)
	_head_frontal(c, o, away, by, rng)


func _profile(c: SvgCanvas, o: Dictionary, fx: float, p: Dictionary,
		rng: RandomNumberGenerator) -> void:
	var by: float = p.bob
	var stride: float = p.stride
	var short_robe: bool = o.hem == "short"
	var hem := -10.6 if short_robe else -3.4
	var top := SHOULDER_Y + by
	var hands := _profile_hands(o, fx, by, stride, p)
	_shadow(c)
	if o.get("quiver", false):
		_quiver_profile(c, fx, by)
	var reach := 3.6 * absf(stride)
	_foot(c, Vector2(fx * reach, -0.7), true)
	_foot(c, Vector2(-fx * reach, -1.6), false)
	if short_robe:
		c.outlined_line(Vector2(fx * 0.6, hem + by + 1.2), Vector2(fx * reach, -1.0), o.trousers, 3.5)
	# The far arm sits behind the torso.
	c.outlined_line(Vector2(-fx * 3.8, top + 1.5), hands.far, o.robe_dark, 3.3)
	c.circle(hands.far, 1.55, SKIN_SHADE, INK, 0.5)
	_robe_profile(c, o, top, hem, by, fx, rng)
	if o.has("vest"):
		_vest_profile(c, o.vest, top, by, fx)
	elif o.has("sash"):
		c.box(Vector2(0, -12.6 + by), 12.2, 2.0, o.sash, INK, 0.5)
	c.polyline(PackedVector2Array([Vector2(-fx * 4.4, top + 0.6), Vector2(fx * 3.4, top + 2.7)]),
		INK, 2.4, 0.55)
	c.polyline(PackedVector2Array([Vector2(-fx * 4.4, top + 0.6), Vector2(fx * 3.4, top + 2.7)]),
		o.collar, 1.3)
	c.outlined_line(Vector2(fx * 3.4, top + 1.5), hands.near, o.robe_dark, 3.3)
	match o.gear:
		"spear":
			_spear_profile(c, fx, by, p)
		"bow":
			_bow_profile(c, fx, by, p)
		"hoe":
			_hoe_profile(c, fx, by, p)
		"pole":
			_pole_profile(c, fx, by, stride, o.load)
	c.circle(hands.near, 1.6, SKIN, INK, 0.5)
	_head_profile(c, o, fx, by, rng)


# ---------------------------------------------------------------- body parts

func _shadow(c: SvgCanvas) -> void:
	c.ground_shadow(Vector2(0, 0.5), 8.6, 3.2, 0.36)


func _foot(c: SvgCanvas, at: Vector2, near: bool = true) -> void:
	c.ellipse(at, 2.5, 1.45, SHOE if near else SHOE_FAR, INK, 0.5)


func _robe_frontal(c: SvgCanvas, o: Dictionary, top: float, hem: float, by: float,
		rng: RandomNumberGenerator) -> void:
	var shape := SvgCanvas.jitter(PackedVector2Array([
		Vector2(-6.3, top), Vector2(6.3, top), Vector2(7.2, -13.0 + by),
		Vector2(8.9, hem + by + 0.8), Vector2(0.0, hem + by), Vector2(-8.9, hem + by + 0.8),
		Vector2(-7.2, -13.0 + by)]), rng, 0.16)
	c.polygon(shape, o.robe)
	c.polygon(PackedVector2Array([
		Vector2(1.4, top), Vector2(6.3, top), Vector2(7.2, -13.0 + by),
		Vector2(8.9, hem + by + 0.8), Vector2(1.4, hem + by + 0.4)]), "#000000", "", 0.0, 0.16)
	c.polyline(PackedVector2Array([Vector2(-5.9, top + 1.4), Vector2(-6.9, -13.0 + by),
		Vector2(-8.4, hem + by + 1.0)]), "#ffffff", 0.8, 0.22)
	c.stroke_path(SvgCanvas.polygon_path(shape), INK, 0.85)
	c.line(Vector2(-8.6, hem + by + 1.0), Vector2(8.6, hem + by + 1.0), INK, 0.4, 0.3)
	c.line(Vector2(-2.8, -11.2 + by), Vector2(-3.3, hem + by + 1.8), INK, 0.4, 0.2)


func _robe_profile(c: SvgCanvas, o: Dictionary, top: float, hem: float, by: float, fx: float,
		rng: RandomNumberGenerator) -> void:
	var shape := SvgCanvas.jitter(PackedVector2Array([
		Vector2(-fx * 5.2, top), Vector2(fx * 5.2, top), Vector2(fx * 6.4, -13.0 + by),
		Vector2(fx * 7.8, hem + by + 0.9), Vector2(0, hem + by), Vector2(-fx * 7.4, hem + by + 0.9),
		Vector2(-fx * 6.4, -13.0 + by)]), rng, 0.16)
	c.polygon(shape, o.robe)
	var right_low := 7.8 if fx > 0.0 else 7.4
	c.polygon(PackedVector2Array([Vector2(1.2, top), Vector2(5.2, top), Vector2(6.4, -13.0 + by),
		Vector2(right_low, hem + by + 0.9), Vector2(1.2, hem + by + 0.4)]), "#000000", "", 0.0, 0.16)
	var left_low := -7.4 if fx > 0.0 else -7.8
	c.polyline(PackedVector2Array([Vector2(-5.0, top + 1.4), Vector2(-6.2, -13.0 + by),
		Vector2(left_low + 0.5, hem + by + 1.0)]), "#ffffff", 0.8, 0.22)
	c.stroke_path(SvgCanvas.polygon_path(shape), INK, 0.85)
	c.line(Vector2(-fx * 7.2, hem + by + 1.0), Vector2(fx * 7.6, hem + by + 1.0), INK, 0.4, 0.3)


func _collar_frontal(c: SvgCanvas, o: Dictionary, away: bool, top: float, by: float) -> void:
	if away:
		c.polyline(PackedVector2Array([Vector2(-3.2, top + 0.8), Vector2(0, top + 1.9),
			Vector2(3.2, top + 0.8)]), o.collar, 1.3)
		return
	var v := PackedVector2Array([Vector2(-3.5, top), Vector2(0, -16.4 + by), Vector2(3.5, top)])
	c.polyline(v, INK, 2.3, 0.55)
	c.polyline(v, o.collar, 1.3)


func _vest_frontal(c: SvgCanvas, vest: Dictionary, top: float, by: float) -> void:
	var shape := PackedVector2Array([Vector2(-6.5, top + 0.4), Vector2(6.5, top + 0.4),
		Vector2(7.0, -12.2 + by), Vector2(-7.0, -12.2 + by)])
	c.polygon(shape, vest.base)
	c.polygon(PackedVector2Array([Vector2(1.6, top + 0.4), Vector2(6.5, top + 0.4),
		Vector2(7.0, -12.2 + by), Vector2(1.6, -12.2 + by)]), "#000000", "", 0.0, 0.14)
	for y in [-18.9, -15.6]:
		c.line(Vector2(-6.7, y + by), Vector2(6.7, y + by), vest.edge, 0.55, 0.8)
		for x in [-4.8, -1.6, 1.6, 4.8]:
			c.circle(Vector2(x, y + by - 1.4), 0.5, vest.stud)
	c.stroke_path(SvgCanvas.polygon_path(shape), INK, 0.7)
	c.box(Vector2(0, -11.3 + by), 14.2, 1.9, vest.sash, INK, 0.5)


func _vest_profile(c: SvgCanvas, vest: Dictionary, top: float, by: float, fx: float) -> void:
	var shape := PackedVector2Array([Vector2(-fx * 5.4, top + 0.4), Vector2(fx * 5.4, top + 0.4),
		Vector2(fx * 5.9, -12.2 + by), Vector2(-fx * 6.0, -12.2 + by)])
	c.polygon(shape, vest.base)
	c.polygon(PackedVector2Array([Vector2(1.4, top + 0.4), Vector2(5.4, top + 0.4),
		Vector2(5.9, -12.2 + by), Vector2(1.4, -12.2 + by)]), "#000000", "", 0.0, 0.14)
	for y in [-18.9, -15.6]:
		c.line(Vector2(-fx * 5.6, y + by), Vector2(fx * 5.6, y + by), vest.edge, 0.55, 0.8)
		for x in [-3.6, -0.4, 2.8]:
			c.circle(Vector2(fx * x, y + by - 1.4), 0.5, vest.stud)
	c.stroke_path(SvgCanvas.polygon_path(shape), INK, 0.7)
	c.box(Vector2(0, -11.3 + by), 11.8, 1.9, vest.sash, INK, 0.5)


# ---------------------------------------------------------------- head

func _skin_gradient(c: SvgCanvas) -> String:
	return c.radial_gradient(Vector2(0.36, 0.34), 0.8, [
		[0.0, SKIN_LIGHT, 1.0], [0.6, SKIN, 1.0], [1.0, SKIN_SHADE, 1.0]])


func _face_frontal(c: SvgCanvas, by: float) -> void:
	for x in [-2.3, 2.3]:
		c.ellipse(Vector2(x, -28.2 + by), 0.72, 1.05, INK)
		c.line(Vector2(x - 0.9, -30.0 + by), Vector2(x + 0.9, -30.2 + by), INK, 0.5, 0.75)
	c.line(Vector2(-0.9, -24.9 + by), Vector2(0.9, -24.9 + by), INK, 0.55, 0.75)


func _face_profile(c: SvgCanvas, fx: float, by: float) -> void:
	c.ellipse(Vector2(fx * 3.4, -28.3 + by), 0.72, 1.05, INK)
	c.line(Vector2(fx * 2.2, -30.1 + by), Vector2(fx * 4.5, -30.4 + by), INK, 0.5, 0.75)
	c.polygon(PackedVector2Array([Vector2(fx * 6.0, -28.1 + by), Vector2(fx * 7.5, -26.7 + by),
		Vector2(fx * 5.9, -26.4 + by)]), SKIN_SHADE, INK, 0.45)
	c.line(Vector2(fx * 4.4, -24.8 + by), Vector2(fx * 5.9, -25.1 + by), INK, 0.55, 0.75)


func _bun(c: SvgCanvas, at: Vector2, radius: float) -> void:
	c.circle(at, radius, HAIR, INK, 0.6)
	c.line(at + Vector2(-radius * 0.9, radius * 0.72), at + Vector2(radius * 0.9, radius * 0.72),
		TIE, 0.9)


func _straw_hat(c: SvgCanvas, at: Vector2, rx: float, ry: float, front: bool) -> void:
	c.ellipse(at, rx, ry, c.radial_gradient(Vector2(0.42, 0.38), 0.62, [
		[0.0, STRAW_LIGHT, 1.0], [0.6, STRAW, 1.0], [1.0, STRAW_DARK, 1.0]]), INK, 0.8)
	for i in range(8):
		var angle := TAU * float(i) / 8.0 + 0.2
		c.line(at + Vector2(0, -0.8), at + Vector2(cos(angle) * rx * 0.93, sin(angle) * ry * 0.93),
			STRAW_DARK, 0.4, 0.6)
	c.circle(at + Vector2(0, -0.8), 0.9, STRAW_DARK, INK, 0.4)
	if front:
		c.stroke_path("M%s %s Q%s %s %s %s" % [SvgCanvas.num(at.x - rx * 0.7),
			SvgCanvas.num(at.y + ry * 0.62), SvgCanvas.num(at.x), SvgCanvas.num(at.y + ry * 1.0),
			SvgCanvas.num(at.x + rx * 0.7), SvgCanvas.num(at.y + ry * 0.62)], INK, 1.1, 0.25)


func _shade_right(c: SvgCanvas, shape: PackedVector2Array) -> void:
	var cut := PackedVector2Array([Vector2(1.2, -200.0), Vector2(200.0, -200.0),
		Vector2(200.0, 200.0), Vector2(1.2, 200.0)])
	for piece in Geometry2D.intersect_polygons(shape, cut):
		c.polygon(piece, "#000000", "", 0.0, 0.14)


func _dome_frontal(c: SvgCanvas, centre: Vector2, colour: String, shade: String) -> void:
	var dome := PackedVector2Array([
		Vector2(-6.9, centre.y - 0.3), Vector2(-5.4, centre.y - 5.0), Vector2(-2.0, centre.y - 7.6),
		Vector2(2.0, centre.y - 7.6), Vector2(5.4, centre.y - 5.0), Vector2(6.9, centre.y - 0.3),
		Vector2(3.6, centre.y - 1.5), Vector2(0, centre.y - 2.0), Vector2(-3.6, centre.y - 1.5)])
	c.polygon(dome, colour)
	_shade_right(c, dome)
	c.stroke_path(SvgCanvas.polygon_path(dome), INK, 0.75)
	c.line(Vector2(-7.3, centre.y - 0.2), Vector2(7.3, centre.y - 0.2), INK, 1.15)
	c.line(Vector2(-7.0, centre.y - 0.6), Vector2(7.0, centre.y - 0.6), shade, 0.5)
	c.polyline(PackedVector2Array([Vector2(-5.0, centre.y - 4.6), Vector2(-2.6, centre.y - 6.4)]),
		"#ffffff", 0.7, 0.35)
	c.circle(Vector2(0, centre.y - 8.3), 1.1, BRASS, INK, 0.45)


func _dome_profile(c: SvgCanvas, centre: Vector2, fx: float, colour: String, shade: String) -> void:
	var dome := PackedVector2Array([
		Vector2(fx * 6.9, centre.y - 0.4), Vector2(fx * 5.0, centre.y - 5.2),
		Vector2(fx * 0.6, centre.y - 7.8), Vector2(-fx * 4.6, centre.y - 6.6),
		Vector2(-fx * 6.9, centre.y - 2.4), Vector2(-fx * 6.6, centre.y + 1.6),
		Vector2(-fx * 4.8, centre.y + 0.4), Vector2(-fx * 1.0, centre.y - 2.6),
		Vector2(fx * 3.8, centre.y - 1.2)])
	c.polygon(dome, colour)
	_shade_right(c, dome)
	c.stroke_path(SvgCanvas.polygon_path(dome), INK, 0.75)
	c.line(Vector2(fx * 7.2, centre.y - 0.3), Vector2(-fx * 6.5, centre.y + 0.9), INK, 1.0)
	c.circle(Vector2(fx * 0.6, centre.y - 8.5), 1.1, BRASS, INK, 0.45)


func _head_frontal(c: SvgCanvas, o: Dictionary, away: bool, by: float,
		rng: RandomNumberGenerator) -> void:
	var centre := Vector2(0, HEAD_Y + by)
	var crown := centre.y - HEAD_RADIUS
	var kind: String = o.head
	if kind == "straw_hat":
		if not away:
			c.circle(centre, HEAD_RADIUS, _skin_gradient(c), INK, 0.85)
			_face_frontal(c, by)
		_straw_hat(c, Vector2(0, -31.6 + by), 10.6 if away else 9.8, 6.6 if away else 5.6, not away)
		return
	if kind == "helmet" or kind == "helmet_dark":
		var colour := RED if kind == "helmet" else "#4b5057"
		var shade := RED_DARK if kind == "helmet" else "#32363b"
		if away:
			c.circle(centre, HEAD_RADIUS + 0.2, c.radial_gradient(Vector2(0.36, 0.3), 0.85, [
				[0.0, "#" + Color(colour).lightened(0.18).to_html(false), 1.0], [0.6, colour, 1.0],
				[1.0, shade, 1.0]]), INK, 0.85)
			c.polygon(PackedVector2Array([Vector2(-5.8, centre.y + 4.4), Vector2(5.8, centre.y + 4.4),
				Vector2(4.6, SHOULDER_Y + by + 0.8), Vector2(-4.6, SHOULDER_Y + by + 0.8)]),
				"#6b6252", INK, 0.55)
			c.circle(Vector2(0, crown - 1.4), 1.1, BRASS, INK, 0.45)
		else:
			c.circle(centre, HEAD_RADIUS, _skin_gradient(c), INK, 0.85)
			_face_frontal(c, by)
			_dome_frontal(c, centre, colour, shade)
		return
	if kind == "wrap":
		if away:
			c.circle(centre, HEAD_RADIUS, c.radial_gradient(Vector2(0.36, 0.3), 0.85, [
				[0.0, "#" + Color(o.head_colour).lightened(0.2).to_html(false), 1.0],
				[0.6, o.head_colour, 1.0], [1.0, o.head_colour_dark, 1.0]]), INK, 0.85)
			c.circle(Vector2(0, centre.y + 5.2), 1.3, o.head_colour_dark, INK, 0.5)
			c.line(Vector2(-0.9, centre.y + 6.2), Vector2(-1.6, centre.y + 8.6), o.head_colour_dark, 0.8)
			c.line(Vector2(0.9, centre.y + 6.2), Vector2(1.4, centre.y + 8.8), o.head_colour_dark, 0.8)
		else:
			c.circle(centre, HEAD_RADIUS, _skin_gradient(c), INK, 0.85)
			_face_frontal(c, by)
			var cap := PackedVector2Array([
				Vector2(6.7, centre.y + 0.4), Vector2(6.3, centre.y - 4.6), Vector2(3.4, centre.y - 7.0),
				Vector2(-3.4, centre.y - 7.0), Vector2(-6.3, centre.y - 4.6), Vector2(-6.7, centre.y + 0.4),
				Vector2(-3.5, centre.y - 0.9), Vector2(0, centre.y - 2.1), Vector2(3.5, centre.y - 0.9)])
			c.polygon(SvgCanvas.jitter(cap, rng, 0.12), o.head_colour, INK, 0.75)
			c.line(Vector2(-6.2, centre.y - 2.6), Vector2(6.2, centre.y - 3.4), o.head_colour_dark, 0.6, 0.7)
		return
	# Default: hair tied in a topknot.
	c.circle(centre, HEAD_RADIUS, _skin_gradient(c) if not away else c.radial_gradient(
		Vector2(0.36, 0.3), 0.85, [[0.0, HAIR_SHEEN, 1.0], [0.55, HAIR, 1.0], [1.0, "#1f1b19", 1.0]]),
		INK, 0.85)
	if away:
		c.stroke_path("M-3.6 %s q3.6 -1.8 7.2 0" % SvgCanvas.num(centre.y + 1.2), "#15120f", 0.5, 0.5)
		_bun(c, Vector2(0, crown - 1.2), 2.2)
		c.line(Vector2(-3.4, crown - 1.2), Vector2(3.4, crown - 1.2), "#d6ccae", 0.7)
		return
	_face_frontal(c, by)
	var cap := PackedVector2Array([
		Vector2(5.9, centre.y + 1.9), Vector2(6.5, centre.y - 0.9), Vector2(5.6, centre.y - 4.3),
		Vector2(3.2, centre.y - 6.2), Vector2(0, centre.y - 6.7), Vector2(-3.2, centre.y - 6.2),
		Vector2(-5.6, centre.y - 4.3), Vector2(-6.5, centre.y - 0.9), Vector2(-5.9, centre.y + 1.9),
		Vector2(-4.9, centre.y + 1.1), Vector2(-3.4, centre.y - 1.3), Vector2(0, centre.y - 2.6),
		Vector2(3.4, centre.y - 1.3), Vector2(4.9, centre.y + 1.1)])
	c.polygon(SvgCanvas.jitter(cap, rng, 0.1), HAIR, INK, 0.7)
	c.polyline(PackedVector2Array([Vector2(-4.4, centre.y - 4.6), Vector2(-2.4, centre.y - 5.7)]),
		HAIR_SHEEN, 0.7, 0.7)
	_bun(c, Vector2(0, crown - 1.3), 2.05)


func _head_profile(c: SvgCanvas, o: Dictionary, fx: float, by: float,
		rng: RandomNumberGenerator) -> void:
	var centre := Vector2(fx * 0.5, HEAD_Y + by)
	var kind: String = o.head
	c.circle(centre, HEAD_RADIUS, _skin_gradient(c), INK, 0.85)
	_face_profile(c, fx, by)
	if kind == "straw_hat":
		_straw_hat(c, Vector2(fx * 0.8, -31.8 + by), 10.2, 5.4, false)
		return
	if kind == "helmet" or kind == "helmet_dark":
		_dome_profile(c, centre, fx, RED if kind == "helmet" else "#4b5057",
			RED_DARK if kind == "helmet" else "#32363b")
		return
	if kind == "wrap":
		var cap := PackedVector2Array([
			Vector2(fx * 4.9, centre.y - 4.9), Vector2(fx * 0.6, centre.y - 7.1),
			Vector2(-fx * 5.2, centre.y - 5.6), Vector2(-fx * 6.7, centre.y - 1.6),
			Vector2(-fx * 6.2, centre.y + 2.6), Vector2(-fx * 4.2, centre.y + 1.6),
			Vector2(-fx * 1.6, centre.y - 2.6), Vector2(fx * 2.4, centre.y - 4.6)])
		c.polygon(SvgCanvas.jitter(cap, rng, 0.12), o.head_colour, INK, 0.75)
		c.circle(Vector2(-fx * 6.6, centre.y - 0.4), 1.3, o.head_colour_dark, INK, 0.5)
		return
	var hair := PackedVector2Array([
		Vector2(fx * 4.6, centre.y - 4.9), Vector2(fx * 1.4, centre.y - 6.6),
		Vector2(-fx * 3.8, centre.y - 5.7), Vector2(-fx * 6.2, centre.y - 2.5),
		Vector2(-fx * 6.5, centre.y + 1.5), Vector2(-fx * 5.0, centre.y + 3.1),
		Vector2(-fx * 2.4, centre.y + 1.8), Vector2(fx * 0.6, centre.y - 0.9),
		Vector2(fx * 2.6, centre.y - 3.1)])
	c.polygon(SvgCanvas.jitter(hair, rng, 0.1), HAIR, INK, 0.7)
	c.circle(Vector2(-fx * 1.6, centre.y + 1.2), 1.25, SKIN_SHADE, INK, 0.45)
	c.circle(Vector2(-fx * 2.0, centre.y - 7.7), 2.0, HAIR, INK, 0.6)
	c.line(Vector2(-fx * 3.8, centre.y - 6.3), Vector2(-fx * 0.2, centre.y - 6.3), TIE, 0.9)


# ---------------------------------------------------------------- hands and gear

func _frontal_hands(o: Dictionary, fy: float, by: float, stride: float, p: Dictionary,
		side: float) -> Dictionary:
	var swing := fy * 2.0 * stride
	var left := Vector2(-8.3 * side, -13.5 + by - swing)
	var right := Vector2(8.3 * side, -13.5 + by + swing)
	var arms := true
	var action := int(p.action)
	match o.gear:
		"spear":
			if action == 0:
				right = Vector2(7.7 * side, -14.6 + by)
			elif action == 1:
				var a := Vector2(4.6 * side, -9.5 + by)
				var b := Vector2(9.2 * side, -43.0 + by)
				right = a.lerp(b, 0.3)
				left = a.lerp(b, 0.2)
			else:
				var base := Vector2(2.6 * side, -17.5 + by - 6.0 * fy)
				right = base + Vector2(0, fy) * 5.5
				left = base + Vector2(0, fy) * 2.0
		"bow":
			if action == 0:
				left = Vector2(-9.4 * side, -16.6 + by)
			elif fy < 0.0:
				# Aiming away: both arms are hidden by the torso and head.
				arms = false
			elif action == 1:
				left = Vector2(0, -13.0 + by)
				right = Vector2(1.2 * side, -25.6 + by)
			else:
				left = Vector2(0, -13.0 + by)
				right = Vector2(4.5 * side, -17.0 + by)
		"hoe":
			if action == 1:
				right = Vector2(4.0 * side, -19.5 + by)
				left = Vector2(6.3 * side, -25.6 + by)
			elif action == 2:
				right = Vector2(6.2 * side, -9.4 + by)
				left = Vector2(9.9 * side, -14.1 + by)
		"pole":
			right = Vector2(4.6 * side, -17.6 + by)
	return {"l": left, "r": right, "arms": arms}


func _profile_hands(o: Dictionary, fx: float, by: float, stride: float, p: Dictionary) -> Dictionary:
	var near := Vector2(fx * (3.4 - 2.4 * stride), -13.6 + by)
	var far := Vector2(fx * (-3.4 - 2.4 * stride), -13.2 + by)
	var action := int(p.action)
	match o.gear:
		"spear":
			if action == 0:
				near = Vector2(fx * 7.4, -14.8 + by)
			elif action == 1:
				var a := Vector2(fx * 4.5, -9.5 + by)
				var b := Vector2(fx * 1.2, -43.5 + by)
				near = a.lerp(b, 0.32)
				far = a.lerp(b, 0.2)
			else:
				near = Vector2(fx * 3.0, -17.8 + by)
				far = Vector2(-fx * 1.5, -17.8 + by)
		"bow":
			near = Vector2(fx * 10.4, -17.2 + by)
			if action == 1:
				far = Vector2(fx * 2.0, -22.0 + by)
			elif action == 2:
				far = Vector2(-fx * 4.2, -19.6 + by)
		"hoe":
			if action == 1:
				near = Vector2(-fx * 2.5, -16.0 + by).lerp(Vector2(fx * 11.5, -37.0 + by), 0.55)
				far = Vector2(-fx * 2.5, -16.0 + by)
			elif action == 2:
				near = Vector2(fx * 6.3, -11.4 + by)
				far = Vector2(fx * 2.1, -17.0 + by)
		"pole":
			near = Vector2(fx * 4.5, -21.4 + by)
	return {"near": near, "far": far}


func _spear(c: SvgCanvas, a: Vector2, b: Vector2) -> void:
	c.outlined_line(a, b, WOOD_LIGHT, 1.25)
	var along := (b - a).normalized()
	var across := along.orthogonal()
	c.polygon(PackedVector2Array([b + along * 5.6, b + along * 1.8 + across * 1.5,
		b - across * 1.1, b - along * 0.6, b + across * 1.1, b + along * 1.8 - across * 1.5]),
		STEEL, INK, 0.45)
	c.line(b - across * 1.4, b + across * 1.4, RED_DARK, 1.2)
	c.polygon(PackedVector2Array([b - along * 1.2, b - along * 2.8 + across * 2.4,
		b - along * 5.6 + across * 1.5, b - along * 4.6, b - along * 6.0 - across * 1.4,
		b - along * 2.8 - across * 2.3]), RED_LIGHT, INK, 0.35, 0.95)


func _spear_frontal(c: SvgCanvas, fy: float, by: float, p: Dictionary, side: float) -> void:
	var a: Vector2
	var b: Vector2
	match int(p.action):
		0:
			a = Vector2(7.7 * side, -5.0 + by)
			b = Vector2(7.7 * side, -39.6 + by)
		1:
			a = Vector2(4.6 * side, -9.5 + by)
			b = Vector2(9.2 * side, -43.0 + by)
		_:
			a = Vector2(2.6 * side, -17.5 + by - 6.0 * fy)
			b = a + Vector2(0, fy) * 20.0
	_spear(c, a, b)


func _spear_profile(c: SvgCanvas, fx: float, by: float, p: Dictionary) -> void:
	var a: Vector2
	var b: Vector2
	match int(p.action):
		0:
			a = Vector2(fx * 7.4, -5.0 + by)
			b = Vector2(fx * 7.4, -39.6 + by)
		1:
			a = Vector2(fx * 4.5, -9.5 + by)
			b = Vector2(fx * 1.2, -43.5 + by)
		_:
			a = Vector2(-fx * 5.5, -17.8 + by)
			b = a + Vector2(fx * 22.5, 0)
	_spear(c, a, b)


func _bow_curve(c: SvgCanvas, a: Vector2, control: Vector2, b: Vector2) -> void:
	var d := "M%s %s Q%s %s %s %s" % [SvgCanvas.num(a.x), SvgCanvas.num(a.y),
		SvgCanvas.num(control.x), SvgCanvas.num(control.y), SvgCanvas.num(b.x), SvgCanvas.num(b.y)]
	c.stroke_path(d, INK, 2.3)
	c.stroke_path(d, WOOD_LIGHT, 1.3)


func _arrowhead(c: SvgCanvas, at: Vector2, direction: Vector2) -> void:
	var across := direction.orthogonal()
	c.polygon(PackedVector2Array([at + direction * 2.6, at + direction * 0.2 + across * 1.0,
		at + direction * 0.2 - across * 1.0]), STEEL, INK, 0.35)


func _bow_front(c: SvgCanvas, by: float, p: Dictionary, side: float) -> void:
	var action := int(p.action)
	if action > 0:
		# Aiming at the camera: the bow lies across the chest.
		var left_tip := Vector2(-8.0, -19.5 + by)
		var right_tip := Vector2(8.0, -19.5 + by)
		var belly := Vector2(0, -9.0 + by)
		_bow_curve(c, left_tip, belly, right_tip)
		var nock := Vector2(0.8 * side, -26.2 + by) if action == 1 else Vector2(0, -19.5 + by)
		c.line(left_tip, nock, BOWSTRING, 0.45)
		c.line(right_tip, nock, BOWSTRING, 0.45)
		if action == 1:
			c.line(nock, belly, WOOD_LIGHT, 0.7)
			_arrowhead(c, belly, Vector2(0, 1))
		else:
			c.line(Vector2(0, -8.0 + by), Vector2(0, -2.0 + by), WOOD_LIGHT, 0.7)
			_arrowhead(c, Vector2(0, -2.0 + by), Vector2(0, 1))
		return
	# Resting: the bow hangs at the left hand.
	var x := -9.4 * side
	_bow_curve(c, Vector2(x, -25.5 + by), Vector2(x - 4.9 * side, -17.0 + by), Vector2(x, -8.5 + by))
	c.line(Vector2(x, -25.5 + by), Vector2(x, -8.5 + by), BOWSTRING, 0.45)


func _bow_away(c: SvgCanvas, by: float, p: Dictionary, pre: bool) -> void:
	# Aiming away from the camera: the limbs show on both sides of the torso.
	var left_tip := Vector2(-9.6, -17.0 + by)
	var right_tip := Vector2(9.6, -17.0 + by)
	if pre:
		_bow_curve(c, left_tip, Vector2(0, -20.2 + by), right_tip)
		if int(p.action) == 2:
			c.line(left_tip, right_tip, BOWSTRING, 0.45)
		return
	if int(p.action) == 1:
		var nock := Vector2(0, -21.0 + by)
		c.line(left_tip, nock, BOWSTRING, 0.45)
		c.line(right_tip, nock, BOWSTRING, 0.45)
	else:
		c.line(Vector2(0, -38.0 + by), Vector2(0, -44.0 + by), WOOD_LIGHT, 0.7)
		_arrowhead(c, Vector2(0, -44.0 + by), Vector2(0, -1))


func _bow_profile(c: SvgCanvas, fx: float, by: float, p: Dictionary) -> void:
	var top_tip := Vector2(fx * 9.2, -27.4 + by)
	var bottom_tip := Vector2(fx * 9.2, -7.2 + by)
	var belly := Vector2(fx * 13.8, -17.3 + by)
	_bow_curve(c, top_tip, belly, bottom_tip)
	var action := int(p.action)
	if action == 0 or action == 2:
		c.line(top_tip, bottom_tip, BOWSTRING, 0.45)
	if action == 1:
		var nock := Vector2(fx * 2.0, -22.0 + by)
		c.line(top_tip, nock, BOWSTRING, 0.45)
		c.line(bottom_tip, nock, BOWSTRING, 0.45)
		c.outlined_line(nock, Vector2(fx * 12.6, -17.6 + by), WOOD_LIGHT, 0.7)
		_arrowhead(c, Vector2(fx * 12.6, -17.6 + by), Vector2(fx, 0))
	elif action == 2:
		c.outlined_line(Vector2(fx * 13.5, -17.3 + by), Vector2(fx * 21.0, -17.3 + by), WOOD_LIGHT, 0.7)
		_arrowhead(c, Vector2(fx * 21.0, -17.3 + by), Vector2(fx, 0))


func _hoe_blade(c: SvgCanvas, grip: Vector2, tip: Vector2) -> void:
	var along := (tip - grip).normalized()
	var across := along.orthogonal()
	var blade := across if across.y > 0.0 else -across
	c.polygon(PackedVector2Array([tip - along * 0.8, tip + blade * 5.2 - along * 0.8,
		tip + blade * 5.2 + along * 2.2, tip + along * 2.2]), "#5f6368", INK, 0.5)


func _hoe_frontal(c: SvgCanvas, side: float, by: float, p: Dictionary) -> void:
	var tip: Vector2
	var grip: Vector2
	if int(p.action) == 1:
		tip = Vector2(11.5 * side, -41.5 + by)
		grip = tip + Vector2(-0.42 * side, 0.9) * 17.0
	else:
		tip = Vector2(0, -1.6 + by)
		grip = tip + Vector2(0.62 * side, -0.78) * 18.0
	c.outlined_line(grip, tip, WOOD_LIGHT, 1.2)
	_hoe_blade(c, grip, tip)


func _hoe_profile(c: SvgCanvas, fx: float, by: float, p: Dictionary) -> void:
	var tip: Vector2
	var grip: Vector2
	if int(p.action) == 1:
		tip = Vector2(fx * 11.5, -37.0 + by)
		grip = Vector2(-fx * 2.5, -16.0 + by)
	else:
		tip = Vector2(fx * 13.5, -1.8 + by)
		grip = tip + Vector2(-fx * 11.4, -15.2)
	c.outlined_line(grip, tip, WOOD_LIGHT, 1.2)
	_hoe_blade(c, grip, tip)


func _basket(c: SvgCanvas, at: Vector2, load: String) -> void:
	c.ellipse(at, 4.8, 3.6, BASKET, INK, 0.6)
	c.ellipse(at + Vector2(0, -0.5), 3.5, 2.3, BASKET_LIGHT, BASKET_DARK, 0.5)
	for i in range(3):
		c.circle(at + Vector2(-1.8 + i * 1.8, -0.7), 0.95, load, INK, 0.3)
	c.stroke_path("M%s %s q3.4 2.2 6.8 0" % [SvgCanvas.num(at.x - 3.4), SvgCanvas.num(at.y + 0.4)],
		BASKET_DARK, 0.45, 0.7)


func _pole_frontal(c: SvgCanvas, by: float, stride: float, back: bool, side: float,
		load: String) -> void:
	var x := 4.6 * side
	var sway := 0.5 * stride
	if back:
		_basket(c, Vector2(x + sway, -42.0 + by), load)
		c.outlined_line(Vector2(x, -39.2 + by), Vector2(x, -7.0 + by), WOOD_LIGHT, 1.2)
	else:
		_basket(c, Vector2(x - sway, -4.4 + by), load)


func _pole_profile(c: SvgCanvas, fx: float, by: float, stride: float, load: String) -> void:
	var lift := 0.5 * stride
	_basket(c, Vector2(-fx * 15.0, -16.6 + by - lift), load)
	c.outlined_line(Vector2(-fx * 15.5, -22.4 + by - lift), Vector2(fx * 15.5, -22.4 + by + lift),
		WOOD_LIGHT, 1.2)
	_basket(c, Vector2(fx * 15.0, -16.6 + by + lift), load)


func _fletching(c: SvgCanvas, at: Vector2, side: float, index: int) -> void:
	c.polygon(PackedVector2Array([at + Vector2(-0.2 * side, 1.0), at + Vector2(0.9 * side, -1.6),
		at + Vector2(-0.9 * side, -1.4)]), RED_LIGHT if index % 2 == 0 else FLETCHING, INK, 0.3)


func _quiver_frontal(c: SvgCanvas, away: bool, by: float, side: float) -> void:
	if away:
		c.polygon(PackedVector2Array([Vector2(2.6 * side, -23.6 + by), Vector2(6.6 * side, -25.4 + by),
			Vector2(5.2 * side, -35.0 + by), Vector2(1.4 * side, -33.6 + by)]), WOOD_DARK, INK, 0.55)
		for i in range(3):
			_fletching(c, Vector2((1.8 + i * 1.4) * side, -36.6 + by), side, i)
	else:
		for i in range(3):
			_fletching(c, Vector2((2.4 + i * 1.4) * side, -24.8 + by - (0.6 if i == 1 else 0.0)),
				side, i)


func _quiver_profile(c: SvgCanvas, fx: float, by: float) -> void:
	c.polygon(PackedVector2Array([Vector2(-fx * 2.0, -23.8 + by), Vector2(-fx * 4.8, -25.0 + by),
		Vector2(-fx * 3.6, -34.4 + by), Vector2(-fx * 0.8, -33.2 + by)]), WOOD_DARK, INK, 0.55)
	for i in range(3):
		var at := Vector2(-fx * (1.2 + i * 0.9), -35.6 + by + i * 0.5)
		c.polygon(PackedVector2Array([at + Vector2(0, 1.0), at + Vector2(0.8, -1.5),
			at + Vector2(-0.8, -1.3)]), RED_LIGHT if i % 2 == 0 else FLETCHING, INK, 0.3)
