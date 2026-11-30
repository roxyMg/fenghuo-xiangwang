extends SceneTree
## Offline authoring of character sheets and building sprites. Vector art is generated in code,
## rasterized to PNG, and a SpriteFrames resource plus a manifest are written beside it.
## Run: godot --headless --path . --script res://tools/bake_art_sprites.gd

const SvgCanvas := preload("res://tools/art/svg_canvas.gd")
const FigureArtist := preload("res://tools/art/figure_artist.gd")
const BuildingArtist := preload("res://tools/art/building_artist.gd")
const PropArtist := preload("res://tools/art/prop_artist.gd")

const RENDER_SCALE := 4.0
# Every frame shares one size; the anchor is the foot point used for Y-sorting, in frame pixels.
const FRAME_SIZE := Vector2i(48, 56)
const FRAME_ANCHOR := Vector2i(24, 51)
const DIRECTIONS: Array[String] = ["down", "up", "left", "right"]
# Sheet columns: idle, four walk frames, two action frames (labour for civilians, attack for soldiers).
const ANIMATIONS := [
	{"name": "idle", "columns": [0], "speed": 1.0, "loop": true},
	{"name": "walk", "columns": [1, 2, 3, 4], "speed": 8.0, "loop": true},
	{"name": "action", "columns": [5, 6], "speed": 5.0, "loop": false},
]
const ACTOR_PATH := "res://assets/art/actors/"
const FRAMES_PATH := "res://assets/art/actors/character_frames.tres"
const BUILDING_PATH := "res://assets/art/buildings/"
const PROP_PATH := "res://assets/art/props/"
const MANIFEST_PATH := "res://data/art/sprites.json"
const SPRITE_PATHS := {"buildings": BUILDING_PATH, "props": PROP_PATH}
# Every layer of a gate shares one canvas so the pieces stack without alignment work.
const GATE_PAD := Vector4(12, 108, 16, 8)
const WALLGATE_PAD := Vector4(12, 44, 16, 8)

# name: folder, artist kind, footprint in logical pixels, padding (left, top, right, bottom), params.
# Padding leaves room for roof height and the lower-right shadow; the anchor is in the manifest.
const SPRITES := {
	"house_gray_tile_96x64": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(96, 64), "pad": Vector4(8, 40, 16, 8), "params": {}},
	"house_gray_tile_96x64_back": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(96, 64), "pad": Vector4(8, 40, 16, 8), "params": {"door": false}},
	"house_gray_tile_96x64_awning": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(96, 64), "pad": Vector4(8, 40, 16, 8), "params": {"awning": true}},
	"house_gray_tile_80x64": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(80, 64), "pad": Vector4(8, 40, 16, 8), "params": {}},
	"house_gray_tile_80x64_back": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(80, 64), "pad": Vector4(8, 40, 16, 8), "params": {"door": false}},
	"shed_thatch_64x48": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(64, 48), "pad": Vector4(8, 38, 16, 8),
		"params": {"roof": "thatch", "wall": "mud", "hip": 0.1, "wall_height": 22.0}},
	"bastion_64x64": {"folder": "buildings", "kind": "bastion",
		"footprint": Vector2(64, 64), "pad": Vector4(8, 70, 18, 8), "params": {}},
	"bastion_48x48": {"folder": "buildings", "kind": "bastion",
		"footprint": Vector2(48, 48), "pad": Vector4(8, 70, 18, 8), "params": {}},
	"ancestral_hall": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(128, 64), "pad": Vector4(10, 48, 18, 12),
		"params": {"wall": "lacquer", "door": false, "horns": true, "hip": 0.12,
			"wall_height": 30.0, "roof_rise": 18.0, "overhang": 8.0, "steps": true}},
	"ancestral_wing": {"folder": "buildings", "kind": "wing",
		"footprint": Vector2(24, 64), "pad": Vector4(10, 42, 18, 8), "params": {}},
	"flag_platform": {"folder": "buildings", "kind": "flag_platform",
		"footprint": Vector2(32, 32), "pad": Vector4(10, 76, 28, 8), "params": {}},
	# The whole 5 by 8 cell refuge courtyard, matching the compact map's 160 x 256 footprint.
	"ancestral_complex": {"folder": "buildings", "kind": "refuge",
		"footprint": Vector2(160, 256), "pad": Vector4(16, 58, 24, 12), "params": {}},
	"shed_salt_boiling": {"folder": "buildings", "kind": "house",
		"footprint": Vector2(64, 48), "pad": Vector4(8, 66, 18, 8),
		"params": {"roof": "thatch", "wall": "mud", "hip": 0.1, "wall_height": 22.0, "chimney": true}},
	# Villages are drop-in compositions; every piece in them also exists on its own.
	"village_paddy": {"folder": "buildings", "kind": "village",
		"footprint": Vector2(352, 256), "pad": Vector4(20, 28, 24, 12), "params": {"village": "paddy"}},
	"village_fisher": {"folder": "buildings", "kind": "village",
		"footprint": Vector2(352, 256), "pad": Vector4(20, 28, 24, 12), "params": {"village": "fisher"}},
	"village_salt": {"folder": "buildings", "kind": "village",
		"footprint": Vector2(352, 256), "pad": Vector4(20, 28, 24, 12), "params": {"village": "salt"}},
	# Scenery. A tree's footprint is its trunk; the padding holds the crown.
	"tree_broadleaf": {"folder": "props", "kind": "tree", "footprint": Vector2(16, 16),
		"pad": Vector4(32, 54, 46, 12), "params": {"tree": "broadleaf", "size": 56.0}},
	"tree_broadleaf_small": {"folder": "props", "kind": "tree", "footprint": Vector2(16, 16),
		"pad": Vector4(28, 44, 40, 12), "params": {"tree": "broadleaf", "size": 44.0}},
	"tree_cypress": {"folder": "props", "kind": "tree", "footprint": Vector2(16, 16),
		"pad": Vector4(28, 62, 40, 12), "params": {"tree": "cypress", "size": 60.0}},
	"tree_willow": {"folder": "props", "kind": "tree", "footprint": Vector2(16, 16),
		"pad": Vector4(34, 56, 48, 12), "params": {"tree": "willow", "size": 60.0}},
	"tree_bamboo": {"folder": "props", "kind": "tree", "footprint": Vector2(16, 16),
		"pad": Vector4(26, 54, 38, 12), "params": {"tree": "bamboo", "size": 52.0}},
	"haystack": {"folder": "props", "kind": "haystack", "footprint": Vector2(24, 24),
		"pad": Vector4(8, 18, 14, 6), "params": {}},
	"straw_rack": {"folder": "props", "kind": "straw_rack", "footprint": Vector2(32, 16),
		"pad": Vector4(6, 16, 14, 6), "params": {}},
	"salt_stack": {"folder": "props", "kind": "salt_stack", "footprint": Vector2(32, 32),
		"pad": Vector4(8, 12, 16, 6), "params": {}},
	"boat": {"folder": "props", "kind": "boat", "footprint": Vector2(64, 24),
		"pad": Vector4(8, 16, 16, 12), "params": {}},
	"dock_36x60": {"folder": "props", "kind": "dock", "footprint": Vector2(36, 60),
		"pad": Vector4(8, 10, 16, 12), "params": {}},
	"dock_80x24": {"folder": "props", "kind": "dock", "footprint": Vector2(80, 24),
		"pad": Vector4(8, 10, 16, 12), "params": {}},
	"net_rack": {"folder": "props", "kind": "net_rack", "footprint": Vector2(32, 32),
		"pad": Vector4(8, 14, 16, 6), "params": {}},
	"fish_rack": {"folder": "props", "kind": "fish_rack", "footprint": Vector2(32, 16),
		"pad": Vector4(6, 14, 14, 6), "params": {}},
	"baskets": {"folder": "props", "kind": "baskets", "footprint": Vector2(16, 16),
		"pad": Vector4(8, 10, 14, 6), "params": {}},
	# Seamless 32-unit ground tiles.
	"tile_paddy_flooded": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "paddy_flooded"}},
	"tile_paddy_green": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "paddy_green"}},
	"tile_paddy_gold": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "paddy_gold"}},
	"tile_vegetable": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "vegetable"}},
	"tile_salt_pan": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "salt_pan"}},
	"tile_salt_dry": {"folder": "props", "kind": "tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"tile": "salt_dry"}},
	"windmill": {"folder": "props", "kind": "windmill", "footprint": Vector2(40, 40),
		"pad": Vector4(10, 46, 14, 8), "params": {}},
	"fence_32": {"folder": "props", "kind": "fence", "footprint": Vector2(32, 10),
		"pad": Vector4(6, 14, 8, 6), "params": {}},
	# Player-built facilities, matching the graybox 32-unit cell.
	"arrow_tower": {"folder": "buildings", "kind": "arrow_tower", "footprint": Vector2(32, 32),
		"pad": Vector4(8, 56, 14, 8), "params": {}},
	"signal_tower": {"folder": "buildings", "kind": "signal_tower", "footprint": Vector2(32, 32),
		"pad": Vector4(10, 52, 26, 8), "params": {}},
	"outpost_tower": {"folder": "buildings", "kind": "outpost_tower", "footprint": Vector2(32, 32),
		"pad": Vector4(10, 50, 24, 8), "params": {}},
	"barricade": {"folder": "buildings", "kind": "barricade", "footprint": Vector2(32, 32),
		"pad": Vector4(10, 22, 14, 8), "params": {}},
	# Stone wall strips for the map overlay; the coping sits on one edge of each.
	"tile_wall_h": {"folder": "props", "kind": "wall_tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"vertical": false}},
	"tile_wall_v": {"folder": "props", "kind": "wall_tile", "footprint": Vector2(32, 32),
		"corner": true, "pad": Vector4.ZERO, "params": {"vertical": true}},
}

const VEST_SPEAR := {"base": "#3e434a", "edge": "#5d636b", "stud": "#9298a0", "sash": "#a8492f"}
const VEST_SWORD := {"base": "#444a52", "edge": "#636a73", "stud": "#9298a0", "sash": "#872c1c"}

# Civilians wear Ming commoner tunics and robes; defenders wear dark iron lamellar
# with a red-plumed helmet, per the user's sprite-sheet reference.
const CHARACTERS := {
	"civilian_indigo": {"robe": "#5d6c8c", "head": "topknot"},
	"civilian_ochre": {"robe": "#b39c72", "hem": "short", "sash": "#6e4a34", "head": "wrap",
		"head_colour": "#d4d0c4", "head_colour_dark": "#a8a496"},
	"civilian_straw": {"robe": "#a08f70", "head": "straw_hat", "gear": "hoe"},
	"civilian_porter": {"robe": "#b5a586", "hem": "short", "sash": "#5f6f57", "gear": "pole"},
	"soldier_spearman": {"robe": "#4a4e55", "hem": "short", "trousers": "#3a3e44",
		"head": "helmet", "gear": "spear", "vest": VEST_SPEAR},
	"soldier_swordsman": {"robe": "#444850", "hem": "short", "trousers": "#3a3e44",
		"head": "helmet", "gear": "sword", "vest": VEST_SWORD},
	# The raider: dark short tunic, head wrap and a sabre; no armour, no plume.
	"wokou_raider": {"robe": "#3f4149", "hem": "short", "trousers": "#33363e",
		"sash": "#6e2f26", "head": "wrap", "head_colour": "#2e2f38",
		"head_colour_dark": "#1f2026", "gear": "sword"},
}


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var failures := 0
	for folder in [ACTOR_PATH, BUILDING_PATH, PROP_PATH, "res://data/art/"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var manifest := {
		"render_scale": RENDER_SCALE,
		"characters": {
			"frame_size": [FRAME_SIZE.x, FRAME_SIZE.y],
			"anchor": [FRAME_ANCHOR.x, FRAME_ANCHOR.y],
			"columns": ["idle", "walk_1", "walk_2", "walk_3", "walk_4", "action_1", "action_2"],
			"rows": DIRECTIONS,
			"animations": ANIMATIONS,
			"frames": FRAMES_PATH,
			"variants": {},
		},
		"sprites": {},
	}
	failures += _bake_characters(manifest)
	failures += 0 if _write_frames() == OK else 1
	failures += _bake_sprites(manifest)
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s" % MANIFEST_PATH)
		failures += 1
	else:
		file.store_string(JSON.stringify(manifest, "  ") + "\n")
	print("Art sheets: %d, sprites: %d, failures: %d" % [
		CHARACTERS.size(), manifest.sprites.size(), failures])
	print("Run the editor import (tools/check.ps1 does it) so Godot picks up the PNGs.")
	quit(1 if failures > 0 else 0)


func _bake_characters(manifest: Dictionary) -> int:
	var figure := FigureArtist.new()
	var failures := 0
	for variant: String in CHARACTERS:
		var rng := RandomNumberGenerator.new()
		var sheet := SvgCanvas.new(Vector2(FRAME_SIZE.x * 7, FRAME_SIZE.y * DIRECTIONS.size()))
		for row in range(DIRECTIONS.size()):
			for column in range(7):
				rng.seed = hash("%s/%s/%d" % [variant, DIRECTIONS[row], column])
				sheet.open_group("translate(%d %d)" % [
					column * FRAME_SIZE.x + FRAME_ANCHOR.x, row * FRAME_SIZE.y + FRAME_ANCHOR.y])
				figure.draw(sheet, CHARACTERS[variant], DIRECTIONS[row], figure.pose_for(column), rng)
				sheet.close_group()
		var path := "%s%s_sheet.png" % [ACTOR_PATH, variant]
		if _rasterize(sheet, path) != OK:
			failures += 1
			continue
		manifest.characters.variants[variant] = {"sheet": path}
		print("sheet ", variant, ": ", Vector2i(sheet.width, sheet.height) * int(RENDER_SCALE))
	return failures


func _bake_sprites(manifest: Dictionary) -> int:
	var failures := 0
	var table := SPRITES.duplicate()
	# Gates come in three layers per orientation; the barbican's plain outer gate has no tower.
	for orientation: String in ["south", "north", "side"]:
		var size := Vector2(40, 128) if orientation == "side" else Vector2(128, 40)
		for gate_kind: String in ["gate", "wallgate"]:
			if gate_kind == "wallgate" and orientation != "south":
				continue
			var pad := GATE_PAD if gate_kind == "gate" else WALLGATE_PAD
			for layer: String in ["upper", "floor_closed", "floor_open"]:
				table["%s_%s_%s" % [gate_kind, orientation, layer]] = {
					"folder": "buildings", "kind": "gate", "footprint": size, "pad": pad,
					"params": {"orientation": orientation,
						"layer": "upper" if layer == "upper" else "floor",
						"state": "closed" if layer == "floor_closed" else "open",
						"tower": gate_kind == "gate"}}
	for sprite_name: String in table:
		var spec: Dictionary = table[sprite_name]
		var folder: String = SPRITE_PATHS[spec.folder]
		var footprint: Vector2 = spec.footprint
		var pad: Vector4 = spec.pad
		# The canvas is the footprint plus padding; the anchor is the footprint's front centre.
		var canvas := SvgCanvas.new(
			Vector2(footprint.x + pad.x + pad.z, footprint.y + pad.y + pad.w),
			Vector2(pad.x + footprint.x * 0.5, pad.y + footprint.y))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(sprite_name)
		if not _draw_sprite(canvas, spec.kind, footprint, spec.get("params", {}), rng):
			push_error("No artist for sprite kind %s" % spec.kind)
			failures += 1
			continue
		var path := "%s%s.png" % [folder, sprite_name]
		if _rasterize(canvas, path) != OK:
			failures += 1
			continue
		# Tiles are laid from their top-left corner; everything else hangs from its front centre.
		var anchor := Vector2.ZERO
		if not spec.get("corner", false):
			anchor = Vector2(pad.x + footprint.x * 0.5, pad.y + footprint.y) * RENDER_SCALE
		manifest.sprites[sprite_name] = {
			"path": path,
			"footprint": [footprint.x, footprint.y],
			"anchor": [anchor.x, anchor.y],
			"size": [canvas.width * RENDER_SCALE, canvas.height * RENDER_SCALE],
		}
	return failures


func _draw_sprite(c: SvgCanvas, kind: String, footprint: Vector2, params: Dictionary,
		rng: RandomNumberGenerator) -> bool:
	var building := BuildingArtist.new()
	var prop := PropArtist.new()
	match kind:
		"house":
			building.house(c, footprint, params, rng)
		"bastion":
			building.bastion(c, footprint.x, rng)
		"gate":
			building.gate(c, footprint, params.orientation, params.layer, params.state,
				params.tower, rng)
		"wing":
			building.wing(c, footprint, rng)
		"flag_platform":
			building.flag_platform(c, rng)
		"village":
			prop.village(c, params.village, footprint, building, rng)
		"refuge":
			prop.refuge(c, footprint, building, rng)
		"tree":
			prop.tree(c, params.size, params.tree, rng)
		"haystack":
			prop.haystack(c, rng)
		"straw_rack":
			prop.straw_rack(c, rng)
		"salt_stack":
			prop.salt_stack(c, rng)
		"boat":
			prop.boat(c, rng)
		"dock":
			prop.dock(c, footprint, rng)
		"net_rack":
			prop.net_rack(c, rng)
		"fish_rack":
			prop.fish_rack(c, rng)
		"baskets":
			prop.baskets(c, rng)
		"windmill":
			prop.windmill(c, rng)
		"fence":
			prop.fence(c, rng)
		"arrow_tower":
			building.arrow_tower(c, rng)
		"signal_tower":
			building.signal_tower(c, rng)
		"outpost_tower":
			building.sentry_tower(c, rng)
		"barricade":
			building.barricade(c, rng)
		"wall_tile":
			building.wall_tile(c, params.vertical, Vector2(-footprint.x * 0.5, -footprint.y), rng)
		"tile":
			prop.draw_tile(c, params.tile, Vector2(-footprint.x * 0.5, -footprint.y), rng)
		_:
			return false
	return true


func _rasterize(canvas: SvgCanvas, path: String) -> Error:
	var image := Image.new()
	var err := image.load_svg_from_string(canvas.to_svg(), RENDER_SCALE)
	if err != OK:
		push_error("SVG rasterization failed for %s: %s" % [path, error_string(err)])
		return err
	err = image.save_png(path)
	if err != OK:
		push_error("Saving %s failed: %s" % [path, error_string(err)])
		return err
	_ensure_import(path)
	return err


func _ensure_import(path: String) -> void:
	# Art is authored at four times the logical size and shown at a quarter, so it needs mipmaps
	# to stay clean when zoomed out. Godot completes a minimal descriptor on its next import;
	# an existing descriptor keeps its uid and only gets the mipmap switch.
	var descriptor := path + ".import"
	if FileAccess.file_exists(descriptor):
		var text := FileAccess.get_file_as_string(descriptor)
		if text.contains("mipmaps/generate=false"):
			var existing := FileAccess.open(descriptor, FileAccess.WRITE)
			if existing:
				existing.store_string(text.replace("mipmaps/generate=false", "mipmaps/generate=true"))
		return
	var file := FileAccess.open(descriptor, FileAccess.WRITE)
	if file == null:
		return
	file.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\nsource_file=\"%s\"\n\n[params]\n\ncompress/mode=0\nmipmaps/generate=true\n" % path)


func _write_frames() -> Error:
	var header: PackedStringArray = []
	var body: PackedStringArray = []
	var animations: Array[String] = []
	var serial := 0
	for variant: String in CHARACTERS:
		serial += 1
		var ext_id := "%d_%s" % [serial, variant]
		header.append('[ext_resource type="Texture2D" path="%s%s_sheet.png" id="%s"]' % [
			ACTOR_PATH, variant, ext_id])
		for row in range(DIRECTIONS.size()):
			for anim: Dictionary in ANIMATIONS:
				var frames: Array[String] = []
				for column: int in anim.columns:
					serial += 1
					var sub_id := "AtlasTexture_%d" % serial
					body.append('[sub_resource type="AtlasTexture" id="%s"]\natlas = ExtResource("%s")\nregion = Rect2(%d, %d, %d, %d)\n' % [
						sub_id, ext_id, column * FRAME_SIZE.x * int(RENDER_SCALE),
						row * FRAME_SIZE.y * int(RENDER_SCALE), FRAME_SIZE.x * int(RENDER_SCALE),
						FRAME_SIZE.y * int(RENDER_SCALE)])
					frames.append("{\n\"duration\": 1.0,\n\"texture\": SubResource(\"%s\")\n}" % sub_id)
				animations.append("{\n\"frames\": [%s],\n\"loop\": %s,\n\"name\": &\"%s_%s_%s\",\n\"speed\": %s\n}" % [
					", ".join(frames), "true" if anim.loop else "false", variant, anim.name,
					DIRECTIONS[row], anim.speed])
	var text := "[gd_resource type=\"SpriteFrames\" load_steps=%d format=3]\n\n%s\n\n%s\n[resource]\nanimations = [%s]\n" % [
		serial + 1, "\n".join(header), "\n".join(body), ", ".join(animations)]
	var file := FileAccess.open(FRAMES_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s" % FRAMES_PATH)
		return FileAccess.get_open_error()
	file.store_string(text)
	return OK
