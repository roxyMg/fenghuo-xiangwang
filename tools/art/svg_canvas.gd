extends RefCounted
## Minimal SVG writer for the offline art tools. Coordinates are logical pixels; bake scripts rasterize the document.

const INK := "#3a342e"
const SHADOW := "#1c1a15"

var width: float
var height: float
var _body: PackedStringArray = []
var _defs: PackedStringArray = []
var _open_groups: int = 0
var _gradient_serial: int = 0


func _init(size: Vector2, translate: Vector2 = Vector2.ZERO) -> void:
	width = size.x
	height = size.y
	if translate != Vector2.ZERO:
		open_group("translate(%s %s)" % [num(translate.x), num(translate.y)])


static func num(value: float) -> String:
	return String.num(value, 2)


static func jitter(points: PackedVector2Array, rng: RandomNumberGenerator,
		amplitude: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(point + Vector2(
			rng.randf_range(-amplitude, amplitude), rng.randf_range(-amplitude, amplitude)))
	return result


static func inset(points: PackedVector2Array, distance: float) -> PackedVector2Array:
	# Pulls every vertex toward the centroid; adequate for the convex shapes used here.
	var centre := Vector2.ZERO
	for point in points:
		centre += point
	centre /= maxi(points.size(), 1)
	var result := PackedVector2Array()
	for point in points:
		result.append(point + (centre - point).limit_length(distance))
	return result


static func moved(points: PackedVector2Array, offset: Vector2) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(point + offset)
	return result


static func rect_points(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])


static func box_points(centre: Vector2, w: float, h: float) -> PackedVector2Array:
	return rect_points(centre.x - w * 0.5, centre.y - h * 0.5, w, h)


static func ellipse_points(centre: Vector2, rx: float, ry: float, count: int,
		rotation_degrees: float = 0.0) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(count):
		var angle := TAU * float(i) / float(count)
		result.append(centre + Vector2(cos(angle) * rx, sin(angle) * ry).rotated(
			deg_to_rad(rotation_degrees)))
	return result


static func blob_path(points: PackedVector2Array, rng: RandomNumberGenerator,
		amplitude: float) -> String:
	# Closed smooth curve through jittered points; reads as a drawn line rather than a vector edge.
	var dense := PackedVector2Array()
	var count := points.size()
	for i in range(count):
		var a := points[i]
		var b := points[(i + 1) % count]
		var pieces := maxi(1, ceili(a.distance_to(b) / 7.0))
		for k in range(pieces):
			var point := a.lerp(b, float(k) / float(pieces))
			if k > 0 and amplitude > 0.0:
				point += Vector2(rng.randf_range(-amplitude, amplitude),
					rng.randf_range(-amplitude, amplitude))
			dense.append(point)
	var total := dense.size()
	var start := (dense[total - 1] + dense[0]) * 0.5
	var d := "M%s %s" % [num(start.x), num(start.y)]
	for i in range(total):
		var control := dense[i]
		var end := (dense[i] + dense[(i + 1) % total]) * 0.5
		d += "Q%s %s %s %s" % [num(control.x), num(control.y), num(end.x), num(end.y)]
	return d + "Z"


static func polygon_path(points: PackedVector2Array) -> String:
	var d := "M%s %s" % [num(points[0].x), num(points[0].y)]
	for i in range(1, points.size()):
		d += "L%s %s" % [num(points[i].x), num(points[i].y)]
	return d + "Z"


static func line_path(points: PackedVector2Array, closed: bool = false) -> String:
	var d := "M%s %s" % [num(points[0].x), num(points[0].y)]
	for i in range(1, points.size()):
		d += "L%s %s" % [num(points[i].x), num(points[i].y)]
	return d + ("Z" if closed else "")


func open_group(transform: String = "", opacity: float = 1.0) -> void:
	var attributes := ""
	if not transform.is_empty():
		attributes += ' transform="%s"' % transform
	if opacity < 1.0:
		attributes += ' opacity="%s"' % num(opacity)
	_body.append("<g%s>" % attributes)
	_open_groups += 1


func close_group() -> void:
	_body.append("</g>")
	_open_groups -= 1


func to_svg() -> String:
	while _open_groups > 0:
		close_group()
	var head := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %s %s">' % [
		ceili(width), ceili(height), num(width), num(height)]
	return head + "<defs>" + "".join(_defs) + "</defs>" + "".join(_body) + "</svg>"


func linear_gradient(from: Vector2, to: Vector2, stops: Array) -> String:
	# Stops are [offset, colour, opacity] in bounding-box units.
	var id := "lg%d" % _gradient_serial
	_gradient_serial += 1
	var text := '<linearGradient id="%s" x1="%s" y1="%s" x2="%s" y2="%s">' % [
		id, num(from.x), num(from.y), num(to.x), num(to.y)]
	for stop in stops:
		text += '<stop offset="%s" stop-color="%s" stop-opacity="%s"/>' % [
			num(stop[0]), stop[1], num(stop[2])]
	_defs.append(text + "</linearGradient>")
	return "url(#%s)" % id


func radial_gradient(centre: Vector2, radius: float, stops: Array) -> String:
	var id := "rg%d" % _gradient_serial
	_gradient_serial += 1
	var text := '<radialGradient id="%s" cx="%s" cy="%s" r="%s">' % [
		id, num(centre.x), num(centre.y), num(radius)]
	for stop in stops:
		text += '<stop offset="%s" stop-color="%s" stop-opacity="%s"/>' % [
			num(stop[0]), stop[1], num(stop[2])]
	_defs.append(text + "</radialGradient>")
	return "url(#%s)" % id


func path(d: String, fill: String = "none", stroke: String = "", stroke_width: float = 0.0,
		opacity: float = 1.0) -> void:
	var attributes := ' fill="%s"' % fill
	if not stroke.is_empty():
		attributes += ' stroke="%s" stroke-width="%s" stroke-linejoin="round" stroke-linecap="round"' % [
			stroke, num(stroke_width)]
	if opacity < 1.0:
		attributes += ' opacity="%s"' % num(opacity)
	_body.append("<path d=\"%s\"%s/>" % [d, attributes])


func stroke_path(d: String, colour: String, stroke_width: float, opacity: float = 1.0) -> void:
	path(d, "none", colour, stroke_width, opacity)


func polygon(points: PackedVector2Array, fill: String, stroke: String = "",
		stroke_width: float = 0.0, opacity: float = 1.0) -> void:
	path(polygon_path(points), fill, stroke, stroke_width, opacity)


func blob(points: PackedVector2Array, fill: String, rng: RandomNumberGenerator,
		amplitude: float, stroke: String = INK, stroke_width: float = 0.8,
		opacity: float = 1.0) -> void:
	path(blob_path(points, rng, amplitude), fill, stroke, stroke_width, opacity)


func hand_line(a: Vector2, b: Vector2, colour: String, stroke_width: float, rng: RandomNumberGenerator,
		amplitude: float = 0.22, opacity: float = 1.0) -> void:
	var pieces := maxi(1, ceili(a.distance_to(b) / 9.0))
	var points := PackedVector2Array([a])
	for k in range(1, pieces):
		var deviation := (b - a).orthogonal().normalized() * rng.randf_range(-amplitude, amplitude)
		points.append(a.lerp(b, float(k) / float(pieces)) + deviation)
	points.append(b)
	polyline(points, colour, stroke_width, opacity)


func rect(x: float, y: float, w: float, h: float, fill: String, stroke: String = "",
		stroke_width: float = 0.0, opacity: float = 1.0) -> void:
	var attributes := ""
	if not stroke.is_empty():
		attributes = ' stroke="%s" stroke-width="%s" stroke-linejoin="round"' % [stroke, num(stroke_width)]
	if opacity < 1.0:
		attributes += ' opacity="%s"' % num(opacity)
	_body.append('<rect x="%s" y="%s" width="%s" height="%s" fill="%s"%s/>' % [
		num(x), num(y), num(w), num(h), fill, attributes])


func box(centre: Vector2, w: float, h: float, fill: String, stroke: String = "",
		stroke_width: float = 0.0, opacity: float = 1.0) -> void:
	rect(centre.x - w * 0.5, centre.y - h * 0.5, w, h, fill, stroke, stroke_width, opacity)


func circle(centre: Vector2, radius: float, fill: String, stroke: String = "",
		stroke_width: float = 0.0, opacity: float = 1.0) -> void:
	var attributes := ""
	if not stroke.is_empty():
		attributes = ' stroke="%s" stroke-width="%s"' % [stroke, num(stroke_width)]
	if opacity < 1.0:
		attributes += ' opacity="%s"' % num(opacity)
	_body.append('<circle cx="%s" cy="%s" r="%s" fill="%s"%s/>' % [
		num(centre.x), num(centre.y), num(radius), fill, attributes])


func ellipse(centre: Vector2, rx: float, ry: float, fill: String, stroke: String = "",
		stroke_width: float = 0.0, rotation_degrees: float = 0.0, opacity: float = 1.0) -> void:
	var transform := ""
	if not is_zero_approx(rotation_degrees):
		transform = ' transform="rotate(%s %s %s)"' % [
			num(rotation_degrees), num(centre.x), num(centre.y)]
	var attributes := ""
	if not stroke.is_empty():
		attributes = ' stroke="%s" stroke-width="%s"' % [stroke, num(stroke_width)]
	if opacity < 1.0:
		attributes += ' opacity="%s"' % num(opacity)
	_body.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="%s"%s%s/>' % [
		num(centre.x), num(centre.y), num(rx), num(ry), fill, attributes, transform])


func line(a: Vector2, b: Vector2, colour: String, stroke_width: float, opacity: float = 1.0) -> void:
	polyline(PackedVector2Array([a, b]), colour, stroke_width, opacity)


func polyline(points: PackedVector2Array, colour: String, stroke_width: float,
		opacity: float = 1.0, closed: bool = false) -> void:
	stroke_path(line_path(points, closed), colour, stroke_width, opacity)


func outlined_line(a: Vector2, b: Vector2, colour: String, stroke_width: float) -> void:
	line(a, b, INK, stroke_width + 1.3)
	line(a, b, colour, stroke_width)


func soft_shadow(points: PackedVector2Array, offset: Vector2, alpha: float = 0.2,
		layers: int = 5) -> void:
	# Farthest and lightest layer first; stacked layers darken toward the contact edge.
	for i in range(layers, 0, -1):
		var reach := 0.3 + 0.7 * float(i) / float(layers)
		polygon(moved(points, offset * reach), SHADOW, "", 0.0, alpha * 0.3)


func ground_shadow(centre: Vector2, rx: float, ry: float, alpha: float = 0.3) -> void:
	ellipse(centre, rx, ry, radial_gradient(Vector2(0.5, 0.5), 0.5, [
		[0.0, SHADOW, alpha], [0.65, SHADOW, alpha * 0.55], [1.0, SHADOW, 0.0]]))


func speckles(inside: PackedVector2Array, count: int, rng: RandomNumberGenerator,
		colours: Array, stroke_width: float, length: Vector2, opacity: float) -> void:
	var bounds := Rect2(inside[0], Vector2.ZERO)
	for point in inside:
		bounds = bounds.expand(point)
	var drawn := 0
	var attempts := 0
	while drawn < count and attempts < count * 30:
		attempts += 1
		var point := Vector2(rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y))
		if not Geometry2D.is_point_in_polygon(point, inside):
			continue
		var tip := point + Vector2(rng.randf_range(-length.x, length.x),
			rng.randf_range(-length.y, length.y))
		line(point, tip, colours[rng.randi_range(0, colours.size() - 1)],
			stroke_width * rng.randf_range(0.7, 1.25), opacity)
		drawn += 1
