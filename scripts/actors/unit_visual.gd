class_name UnitVisual
extends RefCounted
## Presentation only: movement and attack rules remain with the owning actor.

const FRAME_SETS := {
	"commander": preload("res://assets/art/actors/yongchang_units_01/commander.tres"),
	"archer": preload("res://assets/art/actors/yongchang_units_01/archer.tres"),
	"enemy_archer": preload("res://assets/art/actors/yongchang_units_01/enemy_archer.tres"),
	"matchlock_gunner": preload("res://assets/art/actors/yongchang_units_01/matchlock_gunner.tres"),
	"villager": preload("res://assets/art/actors/yongchang_units_01/villager.tres"),
	"shield": preload("res://assets/art/actors/yongchang_units_01/shield.tres"),
	"spear": preload("res://assets/art/actors/yongchang_units_01/spear.tres"),
	"sword_raider": preload("res://assets/art/actors/yongchang_units_01/sword_raider.tres"),
	"enemy_spearman": preload("res://assets/art/actors/yongchang_units_01/enemy_spearman.tres"),
	"elite_swordsman": preload("res://assets/art/actors/yongchang_units_01/elite_swordsman.tres"),
}
const RENDER_SCALE: float = 0.15
const BATTLEFIELD_SCALE: float = 0.5
const FRAME_SIZE := Vector2(320, 320)
const FOOT_ANCHOR := Vector2(160, 288)
const FOOT_POSITION := Vector2(0, 8)
const SHOT_DURATION: float = 0.24
const WALK_FRAME_DISTANCE: float = 8.0
const MOVEMENT_GRACE_SECONDS: float = 0.06
const OUTLINE_SHADER = preload("res://assets/shaders/unit_outline.gdshader")

var animation: StringName = &"idle_down"
var frame: int = 0
var _frames: SpriteFrames
var _previous_position := Vector2.ZERO
var _walk_distance: float = 0.0
var _moving_remaining: float = 0.0
var _shot_remaining: float = 0.0
var _side: String = "right"
var _enemy: bool = false
var _civilian: bool = false
var _render_scales := Vector3(RENDER_SCALE, RENDER_SCALE, RENDER_SCALE)
var _outline_material: ShaderMaterial
var _outline_texture: Texture2D
var _outline_scale: float = 0.0


## Unknown kinds have no replacement art and leave the caller's fallback available.
func configure(kind: String, world_position: Vector2, enemy: bool = false) -> void:
	var visual_kind := "enemy_archer" if enemy and kind == "archer" else kind
	_frames = FRAME_SETS.get(visual_kind)
	if _frames != null:
		_render_scales = _frames.get_meta("render_scales", _render_scales)
	_previous_position = world_position
	_enemy = enemy
	_civilian = visual_kind == "villager"
	_walk_distance = 0.0
	_moving_remaining = 0.0
	_shot_remaining = 0.0
	animation = &"idle_down"
	frame = 0


## Called only when the owner's weapon accepts an actual shot.
func begin_shot() -> void:
	_shot_remaining = SHOT_DURATION


func has_art() -> bool:
	return _frames != null


## Only the texture compensates a scaled actor root; physics and other cues retain it.
## Row metadata keeps the supplied body's nominal standing height at 20.25 world units.
func get_render_scale(canvas: Node2D) -> float:
	var row_scale := _render_scales.x
	if not String(animation).begins_with("idle_"):
		row_scale = _render_scales.y if _side == "left" else _render_scales.z
	return row_scale * BATTLEFIELD_SCALE / _actor_scale(canvas)


func _actor_scale(canvas: Node2D) -> float:
	return maxf(0.001, absf(canvas.global_transform.get_scale().y))


## Attack stages are 0=none, 1=windup and 2=release. Teleports do not animate walking.
func advance(delta: float, world_position: Vector2, facing: Vector2,
		attack_stage: int = 0) -> void:
	var distance := _previous_position.distance_to(world_position)
	_previous_position = world_position
	_moving_remaining = maxf(0.0, _moving_remaining - maxf(0.0, delta))
	if distance > 0.05 and distance < 64.0:
		_walk_distance += distance
		_moving_remaining = MOVEMENT_GRACE_SECONDS
	elif distance >= 64.0:
		_moving_remaining = 0.0
	if absf(facing.x) > 0.2:
		_side = "left" if facing.x < 0.0 else "right"
	_shot_remaining = maxf(0.0, _shot_remaining - maxf(0.0, delta))
	if attack_stage > 0 or _shot_remaining > 0.0:
		animation = StringName("attack_" + _side)
		frame = 1 if attack_stage == 2 or (
			attack_stage == 0 and _shot_remaining <= SHOT_DURATION * 0.5) else 0
	elif _moving_remaining > 0.0:
		animation = StringName("walk_" + _side)
		frame = int(_walk_distance / WALK_FRAME_DISTANCE) % 4
	else:
		var direction := _side
		if absf(facing.y) > absf(facing.x):
			direction = "up" if facing.y < 0.0 else "down"
		animation = StringName("idle_" + direction)
		frame = 0


## Draw at the actor's existing collision centre; no child or physics body is added.
func draw_on(canvas: Node2D, hit_flash: bool, dead: bool = false) -> bool:
	if _frames == null:
		return false
	var team := Color("cf826b") if _enemy else Color("91cbb8")
	if _civilian:
		team = Color("ddc58a")
	canvas.draw_set_transform(Vector2(0, 7), 0.0, Vector2(1.0, 0.4))
	canvas.draw_circle(Vector2.ZERO, 7.0, Color(0, 0, 0, 0.24))
	canvas.draw_circle(Vector2.ZERO, 7.0, team, false, 1.2)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var tint := Color(1.35, 1.25, 1.1) if hit_flash else Color.WHITE
	if dead:
		tint = Color(0.48, 0.52, 0.48, 0.65)
	var texture := _frames.get_frame_texture(animation, frame)
	var render_scale := get_render_scale(canvas)
	_prepare_outline(canvas, texture, render_scale * _actor_scale(canvas))
	canvas.draw_texture_rect(texture,
		Rect2(FOOT_POSITION - FOOT_ANCHOR * render_scale, FRAME_SIZE * render_scale),
		false, tint)
	return true


## Keep the sprite silhouette legible without drawing several offset copies.
## Bounds prevent sampling the adjacent pose in an AtlasTexture at the frame edge.
func _prepare_outline(canvas: Node2D, texture: Texture2D, render_scale: float) -> void:
	if _outline_material == null:
		_outline_material = ShaderMaterial.new()
		_outline_material.shader = OUTLINE_SHADER
	if canvas.material != _outline_material:
		canvas.material = _outline_material
	if _outline_texture == texture and is_equal_approx(_outline_scale, render_scale):
		return
	_outline_texture = texture
	_outline_scale = render_scale
	var bounds := Vector4(0.0, 0.0, 1.0, 1.0)
	if texture is AtlasTexture:
		var atlas_texture := texture as AtlasTexture
		var atlas_size: Vector2 = atlas_texture.atlas.get_size()
		var first: Vector2 = atlas_texture.region.position / atlas_size
		var last: Vector2 = atlas_texture.region.end / atlas_size
		bounds = Vector4(first.x, first.y, last.x, last.y)
	_outline_material.set_shader_parameter("frame_uv_bounds", bounds)
	_outline_material.set_shader_parameter("source_pixels_per_world", 1.0 / maxf(0.001, render_scale))
