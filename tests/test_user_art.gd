extends SceneTree
## Runtime wiring, pause and frame integrity for the supplied art integration.

const VISUAL_SCRIPT = preload("res://scripts/actors/unit_visual.gd")
const ACTOR_SCENES := {
	"commander": "res://scenes/actors/player.tscn",
	"archer": "res://scenes/actors/follower.tscn",
	"enemy_archer": "res://scenes/actors/enemies/archer.tscn",
	"matchlock_gunner": "res://scenes/actors/enemies/matchlock_gunner.tscn",
	"shield": "res://scenes/actors/ground_soldier.tscn",
	"sword_raider": "res://scenes/actors/enemies/sword_raider.tscn",
	"enemy_spearman": "res://scenes/actors/enemies/spearman.tscn",
	"elite_swordsman": "res://scenes/actors/enemies/elite_swordsman.tscn",
}

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_frames()
	_check_visual_states()
	_check_actor_wiring()
	_check_rendered_heights()
	_check_docks()
	print("User art checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_frames() -> void:
	for kind: String in VISUAL_SCRIPT.FRAME_SETS:
		var frames: SpriteFrames = VISUAL_SCRIPT.FRAME_SETS[kind]
		var valid := true
		for animation: StringName in frames.get_animation_names():
			var count := 1 if String(animation).begins_with("idle_") else (
				4 if String(animation).begins_with("walk_") else 2)
			valid = valid and frames.get_frame_count(animation) == count
			for index in frames.get_frame_count(animation):
				var texture := frames.get_frame_texture(animation, index) as AtlasTexture
				valid = valid and texture != null and texture.get_size() == Vector2(320, 320)
		_check(valid and frames.get_animation_names().size() == 8,
			kind + " has four idle directions, two walks and two attacks")
		var texture: Texture2D = frames.get_frame_texture(&"idle_down", 0).atlas
		_check(texture.get_image().has_mipmaps(), kind + " uses mipmapped import")
		var scales: Vector3 = frames.get_meta("render_scales")
		_check(scales.x >= 0.14 and scales.y >= 0.14 and scales.z >= 0.14,
			kind + " carries row scale compensation")


func _check_visual_states() -> void:
	var visual := VISUAL_SCRIPT.new()
	visual.configure("commander", Vector2.ZERO)
	visual.advance(0.1, Vector2.ZERO, Vector2.UP)
	_check(visual.animation == &"idle_up", "stationary facing uses the four-view idle")
	visual.advance(0.1, Vector2(16, 0), Vector2.RIGHT)
	_check(visual.animation == &"walk_right" and visual.frame == 2,
		"actual movement advances the walk, without a second movement system")
	visual.advance(0.005, Vector2(16, 0), Vector2.RIGHT)
	_check(visual.animation == &"walk_right" and visual.frame == 2,
		"extra render frames between physics ticks do not flicker back to idle")
	visual.advance(0.1, Vector2(16, 0), Vector2.RIGHT)
	_check(visual.animation == &"idle_right", "stopping movement settles back to idle")
	visual.advance(0.1, Vector2(1000, 0), Vector2.LEFT)
	_check(visual.animation == &"idle_left", "map replacement teleport does not count as walking")
	visual.advance(0.1, Vector2(1000, 0), Vector2.LEFT, 1)
	_check(visual.animation == &"attack_left" and visual.frame == 0,
		"melee windup uses the first supplied attack pose")
	visual.advance(0.1, Vector2(1000, 0), Vector2.LEFT, 2)
	_check(visual.frame == 1, "release uses the second supplied attack pose")
	visual.configure("commander", Vector2.ZERO)
	visual.begin_shot()
	visual.advance(0.05, Vector2.ZERO, Vector2.RIGHT)
	_check(visual.animation == &"attack_right" and visual.frame == 0, "bow draw starts on shot")
	visual.advance(0.1, Vector2.ZERO, Vector2.RIGHT)
	_check(visual.frame == 1, "bow release follows draw")
	visual.advance(0.1, Vector2.ZERO, Vector2.RIGHT)
	_check(visual.animation == &"idle_right", "bow pose expires without retaining combat state")


func _check_actor_wiring() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var actors: Dictionary = {}
	for kind: String in ACTOR_SCENES:
		var actor: Node2D = load(ACTOR_SCENES[kind]).instantiate()
		fixture.add_child(actor)
		actor.set_process(false)
		actor.set_physics_process(false)
		actors[kind] = actor
		var visual: UnitVisual = actor.get("_unit_visual")
		_check(visual != null and visual.has_art(), kind + " uses the new art in its real scene")
		actor.set("_facing", Vector2.LEFT)
		actor.call("_process", 0.1)
		actor.set_simulation_enabled(false)
		actor.position += Vector2(16, 0)
		actor.set("_facing", Vector2.RIGHT)
		actor.call("_process", 0.1)
		_check(visual.animation == &"idle_left", kind + " freezes its visual with simulation")
	var ally_visual: UnitVisual = actors.archer.get("_unit_visual")
	var enemy_visual: UnitVisual = actors.enemy_archer.get("_unit_visual")
	_check(ally_visual.get("_frames") == VISUAL_SCRIPT.FRAME_SETS.archer,
		"the actual friendly follower retains the supplied friendly archer frame set")
	_check(enemy_visual.get("_frames") == VISUAL_SCRIPT.FRAME_SETS.enemy_archer
		and enemy_visual.get("_frames") != ally_visual.get("_frames"),
		"the actual enemy archer uses its separately supplied enemy archer frame set")
	var gunner: Node2D = load("res://scenes/actors/enemies/matchlock_gunner.tscn").instantiate()
	fixture.add_child(gunner)
	_check(gunner.get("_unit_visual").has_art()
		and gunner.get("_unit_visual").get("_frames") == VISUAL_SCRIPT.FRAME_SETS.matchlock_gunner,
		"the actual matchlock gunner uses its newly supplied matchlock frame set")
	var player: PlayerController = load(ACTOR_SCENES.commander).instantiate()
	fixture.add_child(player)
	player.set_process(false)
	player.set_physics_process(false)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	player.bind_combat(wave, session)
	_check(not player.attack_at(Vector2(80, 0)), "preparation shot remains illegal")
	session.start_night()
	_check(player.attack_at(Vector2(80, 0)), "accepted combat shot starts presentation")
	player.call("_process", 0.05)
	_check(player.get("_unit_visual").animation == &"attack_right",
		"real weapon shot signal reaches commander art")
	_check(not player.attack_at(Vector2(80, 0)), "art cannot bypass weapon cooldown")
	fixture.free()


func _check_rendered_heights() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var subjects := [
		["commander", ACTOR_SCENES.commander, 0.65],
		["archer", ACTOR_SCENES.archer, 0.65],
		["shield", ACTOR_SCENES.shield, 1.0],
		["spear", ACTOR_SCENES.shield, 1.0],
		["sword_raider", ACTOR_SCENES.sword_raider, 1.0],
		["enemy_spearman", ACTOR_SCENES.enemy_spearman, 1.0],
		["elite_swordsman", ACTOR_SCENES.elite_swordsman, 1.0],
		["enemy_archer", ACTOR_SCENES.enemy_archer, 1.0],
		["matchlock_gunner", ACTOR_SCENES.matchlock_gunner, 1.0],
	]
	var actors: Dictionary = {}
	var heights: Array[float] = []
	for subject: Array in subjects:
		var kind: String = subject[0]
		var actor: Node2D = load(subject[1]).instantiate()
		if kind == "spear":
			actor.set("unit_kind", "spear")
		actor.scale = Vector2.ONE * float(subject[2])
		fixture.add_child(actor)
		actor.set_process(false)
		actor.set_physics_process(false)
		actors[kind] = actor
		var height := _idle_silhouette_world_height(actor)
		heights.append(height)
		_check(absf(height - 20.25) <= 1.0,
			"%s actual idle alpha silhouette stays near 20.25 world units at root scale %s" % [
				kind, subject[2]])
	_check(heights.max() - heights.min() <= 1.0,
		"scaled commander and follower bodies match the scale-one infantry and enemy silhouettes")
	var nested := Node2D.new()
	nested.scale = Vector2.ONE * 1.5
	fixture.add_child(nested)
	fixture.scale = Vector2.ONE * 0.8
	for kind: String in ["commander", "archer"]:
		var actor: Node2D = actors[kind]
		actor.reparent(nested, false)
		_check(not is_equal_approx(actor.global_scale.y, actor.scale.y)
			and absf(_idle_silhouette_world_height(actor) - 20.25) <= 1.0,
			kind + " retains its measured body height through nested parent and actor scales")
	fixture.free()


## Measure the imported texture's actual alpha extent, excluding empty frame space.
## This catches double-scaling even when the declared metadata looks correct.
func _idle_silhouette_world_height(actor: Node2D) -> float:
	var visual: UnitVisual = actor.get("_unit_visual")
	if visual == null or not visual.has_art():
		return 0.0
	var frames: SpriteFrames = visual.get("_frames")
	var texture := frames.get_frame_texture(&"idle_down", 0) as AtlasTexture
	if texture == null:
		return 0.0
	var image := texture.atlas.get_image()
	if image == null:
		return 0.0
	if image.is_compressed():
		image.decompress()
	var region := Rect2i(texture.region)
	var first := region.end.y
	var last := region.position.y - 1
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			if image.get_pixel(x, y).a > 0.1:
				first = mini(first, y)
				last = maxi(last, y)
				break
	if last < first:
		return 0.0
	return (last - first + 1) * visual.get_render_scale(actor) \
		* absf(actor.global_transform.get_scale().y)


func _check_docks() -> void:
	var map: YongchangGraybox = load(
		"res://scenes/levels/yongchang_compact_graybox.tscn").instantiate()
	root.add_child(map)
	for path: String in ["Villages/South/Props/SouthDock01",
			"Villages/SouthEast/Props/SouthEastDock01", "Landscape/EstuaryDock"]:
		var dock := map.get_node(path) as Node2D
		var sprite := dock.get_node_or_null("DockArt") as Sprite2D
		var footprint: Rect2 = dock.get_meta("footprint")
		var offset := Vector2(0, 16) if dock.name == "EstuaryDock" else Vector2.ZERO
		_check(sprite != null and sprite.global_position.is_equal_approx(
			map.to_global(footprint.get_center() + offset)), path + " art uses the intended visual anchor")
		_check(not dock.get_node("Dock").visible, path + " replaces the old geometry")
	map.free()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
