extends SceneTree
## Offline extraction of supplied cannon views and the dock pieces used in the map.

const CANNON_SOURCE: String = "res://art/建筑/虎蹲炮.png"
const DOCK_SOURCE: String = "res://art/景致/木质码头素材图集.png"
const CANNON_OUTPUT: String = "res://assets/art/buildings/yongchang_tiger_01/"
const DOCK_OUTPUT: String = "res://assets/art/scenery/yongchang_docks_01/"
const CANNON_CELLS := {
	"up": Rect2i(0, 0, 768, 768),
	"right": Rect2i(768, 0, 768, 768),
	"down": Rect2i(0, 768, 768, 768),
	"left": Rect2i(768, 768, 768, 768),
}
const DOCK_CELLS := {
	"dock_long_horizontal": Rect2i(68, 94, 670, 208),
}


func _initialize() -> void:
	var records: Array[Dictionary] = []
	for entry: Array in [[CANNON_SOURCE, CANNON_OUTPUT, CANNON_CELLS],
			[DOCK_SOURCE, DOCK_OUTPUT, DOCK_CELLS]]:
		var source := Image.load_from_file(entry[0])
		if source == null or source.is_empty():
			push_error("Cannot read supplied art: " + str(entry[0]))
			quit(1)
			return
		source.convert(Image.FORMAT_RGBA8)
		DirAccess.make_dir_recursive_absolute(entry[1])
		for piece: String in entry[2]:
			var cell: Rect2i = entry[2][piece]
			var image := source.get_region(cell)
			var used := _opaque_bounds(image)
			if used.size == Vector2i.ZERO:
				push_error("Empty structure crop: " + piece)
				quit(1)
				return
			var destination: String = entry[1] + piece + ".png"
			if image.get_region(used).save_png(destination) != OK:
				push_error("Cannot save structure crop: " + destination)
				quit(1)
				return
			var bounds := Rect2i(cell.position + used.position, used.size)
			records.append({"source": entry[0], "source_sha256": FileAccess.get_sha256(entry[0]),
				"destination": destination, "destination_sha256": FileAccess.get_sha256(destination),
				"source_rect": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]})
			print(destination, " ", bounds)
	var manifest := FileAccess.open(CANNON_OUTPUT + "extraction.json", FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"date": "2026-12-06", "operation":
		"Alpha-bound crop only; original supplied images preserved; no generated repaint.",
		"pieces": records}, "\t") + "\n")
	quit()


func _opaque_bounds(image: Image) -> Rect2i:
	var minimum := image.get_size()
	var maximum := Vector2i(-1, -1)
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a > 0.05:
				minimum = minimum.min(Vector2i(x, y))
				maximum = maximum.max(Vector2i(x, y))
	return Rect2i(minimum, maximum - minimum + Vector2i.ONE) \
		if maximum.x >= 0 else Rect2i()
