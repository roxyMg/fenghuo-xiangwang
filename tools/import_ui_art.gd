extends SceneTree
## Prepare supplied UI pixels only; no repainting or generated replacement artwork.

const OUTPUT := "res://assets/art/ui/yongchang_ui_01/"
const MENU_SOURCE := "res://art/主页/主页图.png"
const ICON_SOURCE := "res://art/主页/建筑图标UI图.png"
const ICON_CELLS := {
	"arrow": Rect2i(40, 200, 295, 470),
	"tiger": Rect2i(355, 300, 320, 375),
	"barricade": Rect2i(685, 350, 340, 325),
	"signal": Rect2i(1025, 180, 310, 495),
	"barracks": Rect2i(1330, 300, 405, 375),
}
const OUTLINE_PADDING: int = 13

var _records: Array[Dictionary] = []


func _initialize() -> void:
	var menu := Image.load_from_file(MENU_SOURCE)
	var icons := Image.load_from_file(ICON_SOURCE)
	if menu == null or menu.is_empty() or icons == null or icons.is_empty():
		push_error("Cannot read the supplied home screen and building icon sheet.")
		quit(1)
		return
	menu.convert(Image.FORMAT_RGBA8)
	icons.convert(Image.FORMAT_RGBA8)
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	if not _save(menu, "main_menu", MENU_SOURCE, Rect2i(Vector2i.ZERO, menu.get_size())) \
			or not _save(menu.get_region(Rect2i(790, 20, 280, 130)),
				"menu_paper", MENU_SOURCE, Rect2i(790, 20, 280, 130)):
		quit(1)
		return
	for kind: String in ICON_CELLS:
		var cell: Rect2i = ICON_CELLS[kind]
		var icon := icons.get_region(cell)
		var bounds := _bright_bounds(icon).grow(OUTLINE_PADDING).intersection(
			Rect2i(Vector2i.ZERO, icon.get_size()))
		if not bounds.has_area():
			push_error("No supplied icon pixels for " + kind)
			quit(1)
			return
		var cropped := icon.get_region(bounds)
		_keep_supplied_silhouette(cropped)
		if not _save(cropped, "building_" + kind, ICON_SOURCE,
				Rect2i(cell.position + bounds.position, bounds.size), true):
			quit(1)
			return
	var manifest := FileAccess.open(OUTPUT + "source_manifest.json", FileAccess.WRITE)
	if manifest == null:
		push_error("Cannot write UI art source manifest.")
		quit(1)
		return
	manifest.store_string(JSON.stringify({"date": "2026-12-06",
		"provider": "User supplied; original author and tool unconfirmed.",
		"operation": "Crop existing pixels; icons discard background outside a thirteen-pixel "
			+ "neighborhood of the supplied pale shapes, retaining their original black outlines. "
			+ "No recoloring, repainting or generated pixels.",
		"menu_button_rects": {"start": [1172, 394, 382, 78],
			"tutorial": [1172, 493, 382, 76], "quit": [1172, 591, 382, 76]},
		"pieces": _records}, "\t", true, true) + "\n")
	quit()


func _save(image: Image, name: String, source: String, bounds: Rect2i,
		masked: bool = false) -> bool:
	var destination := OUTPUT + name + ".png"
	if image.save_png(destination) != OK:
		push_error("Cannot save supplied UI crop " + destination)
		return false
	var config := ConfigFile.new()
	config.set_value("remap", "importer", "texture")
	config.set_value("remap", "type", "CompressedTexture2D")
	config.set_value("deps", "source_file", destination)
	config.set_value("params", "compress/mode", 0)
	config.set_value("params", "mipmaps/generate", true)
	if config.save(destination + ".import") != OK:
		push_error("Cannot save UI crop import metadata " + destination)
		return false
	_records.append({"source": source, "source_sha256": FileAccess.get_sha256(source),
		"destination": destination, "sha256": FileAccess.get_sha256(destination),
		"source_rect": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
		"background_mask": masked})
	print(destination, " ", bounds)
	return true


func _is_pale(color: Color) -> bool:
	return color.a >= 0.5 and minf(color.r, minf(color.g, color.b)) >= 0.62


func _bright_bounds(image: Image) -> Rect2i:
	var minimum := image.get_size()
	var maximum := Vector2i(-1, -1)
	for y in image.get_height():
		for x in image.get_width():
			if _is_pale(image.get_pixel(x, y)):
				minimum = minimum.min(Vector2i(x, y))
				maximum = maximum.max(Vector2i(x, y))
	return Rect2i(minimum, maximum - minimum + Vector2i.ONE) if maximum.x >= 0 else Rect2i()


## Preserve original RGBA inside the artwork/outline neighborhood; discard its dark fog.
func _keep_supplied_silhouette(image: Image) -> void:
	var width := image.get_width()
	var height := image.get_height()
	var distance := PackedInt32Array()
	distance.resize(width * height)
	distance.fill(OUTLINE_PADDING + 1)
	for y in height:
		for x in width:
			var index := y * width + x
			if _is_pale(image.get_pixel(x, y)):
				distance[index] = 0
			else:
				if x > 0:
					distance[index] = mini(distance[index], distance[index - 1] + 1)
				if y > 0:
					for offset in range(maxi(0, x - 1), mini(width, x + 2)):
						distance[index] = mini(distance[index], distance[(y - 1) * width + offset] + 1)
	for y in range(height - 1, -1, -1):
		for x in range(width - 1, -1, -1):
			var index := y * width + x
			if x + 1 < width:
				distance[index] = mini(distance[index], distance[index + 1] + 1)
			if y + 1 < height:
				for offset in range(maxi(0, x - 1), mini(width, x + 2)):
					distance[index] = mini(distance[index], distance[(y + 1) * width + offset] + 1)
			if distance[index] > OUTLINE_PADDING:
				image.set_pixel(x, y, Color(0, 0, 0, 0))
