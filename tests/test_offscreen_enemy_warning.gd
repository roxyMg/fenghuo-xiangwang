extends SceneTree
## Check actual target filtering, projected edges and the HUD's phase lifecycle.

class WarningWave extends WaveManager:
	var actors: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return actors.duplicate()


class WarningGates extends GateManager:
	var entries: Array[GateController] = []

	func get_gates() -> Array[GateController]:
		return entries.duplicate()


class WarningLab extends Node2D:
	var session: GameSession
	var wave: WarningWave
	var gate_manager: WarningGates
	var level: YongchangGraybox
	var ui_hidden: bool = false
	var theme_font: Font = ThemeDB.fallback_font
	var frame := Rect2(0, 0, 800, 500)

	func map_rect() -> Rect2:
		return frame


const FRAME := Rect2(0, 0, 800, 500)
var gate_positions := PackedVector2Array([Vector2(900, 250), Vector2(-100, 250),
	Vector2(400, -100), Vector2(400, 600)])

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _enemy(holder: Node2D, point: Vector2) -> RouteEnemy:
	var enemy := RouteEnemy.new()
	holder.add_child(enemy)
	enemy.global_position = point
	enemy.set_process(false)
	enemy.set_physics_process(false)
	return enemy


func _collect(enemies: Array, radius: float = 256.0, frame: Rect2 = FRAME,
		projection: Transform2D = Transform2D.IDENTITY) -> Array[Dictionary]:
	return OffscreenEnemyWarning.collect_warnings(enemies, gate_positions, projection, frame, radius)


func _run() -> void:
	_check_projection_and_targets()
	_check_lifecycle()
	print("Offscreen enemy warning checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_projection_and_targets() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	var east := _enemy(holder, Vector2(910, 250))
	var east_two := _enemy(holder, Vector2(930, 280))
	var nearby_visible := _enemy(holder, Vector2(790, 250))
	var far := _enemy(holder, Vector2(1400, 250))
	var warnings := _collect([east, east_two, nearby_visible, far])
	_check(warnings.size() == 1 and warnings[0].edge == "east" and warnings[0].count == 2,
		"only unseen enemies within eight cells of a real entrance contribute to the edge count")
	_check(FRAME.has_point(warnings[0].position) and warnings[0].direction == Vector2.RIGHT
		and warnings[0].position.x < FRAME.end.x and warnings[0].position.x > FRAME.end.x - 20,
		"the east arrow points outward from inside the exposed map rather than over its HUD")
	var exact := _enemy(holder, Vector2(1156, 250))
	var beyond := _enemy(holder, Vector2(1156.1, 250))
	warnings = _collect([exact, beyond])
	_check(warnings.size() == 1 and warnings[0].count == 1,
		"eight logical cells is an inclusive 256-world-unit threshold without warning about distant forces")
	var north := _enemy(holder, Vector2(400, -120))
	var south := _enemy(holder, Vector2(400, 630))
	var west := _enemy(holder, Vector2(-120, 250))
	warnings = _collect([north, east, east_two, south, west])
	var directions: Array[String] = []
	var bounded := true
	for warning in warnings:
		directions.append(warning.edge)
		bounded = bounded and FRAME.has_point(warning.position)
	_check(warnings.size() == 4 and directions == ["north", "east", "south", "west"] and bounded,
		"simultaneous threats combine into at most one correctly placed marker on each screen edge")
	var under_hud := _enemy(holder, Vector2(400, 550))
	warnings = _collect([under_hud])
	_check(warnings.size() == 1 and warnings[0].edge == "south" and warnings[0].position.y < 500,
		"an enemy hidden below the map by the bottom interface produces a visible lower-edge warning")
	var projection := Transform2D(Vector2(0.5, 0), Vector2(0, 0.5), Vector2(-100, 200))
	_check(_collect([east], 256.0, FRAME, projection).is_empty(),
		"camera zoom and panning use projected visibility rather than untransformed world coordinates")
	projection.origin = Vector2(400, 200)
	warnings = _collect([east], 256.0, FRAME, projection)
	_check(warnings.size() == 1 and warnings[0].edge == "east",
		"panning the same live enemy offscreen reveals its corresponding edge warning")
	var shifted := Rect2(80, 40, 640, 400)
	warnings = _collect([east, north], 256.0, shifted)
	_check(warnings.size() == 2 and shifted.has_point(warnings[0].position)
		and shifted.has_point(warnings[1].position),
		"a resized or offset exposed map keeps all marker tips within its own boundaries")
	east_two.hide()
	var dead := _enemy(holder, Vector2(940, 260))
	dead.take_damage(10000)
	var queued := _enemy(holder, Vector2(920, 260))
	queued.queue_free()
	warnings = _collect([east, east_two, dead, queued, null])
	_check(warnings.size() == 1 and warnings[0].count == 1,
		"dead, hidden, queued and missing enemies cannot leave misleading threat counts")
	var retreat := SwordRaider.new()
	holder.add_child(retreat)
	retreat.global_position = east.global_position
	retreat._withdrawing = true
	retreat.set_process(false)
	retreat.set_physics_process(false)
	var carrier := AssaultCarrier.new()
	holder.add_child(carrier)
	carrier.global_position = east.global_position
	carrier.set_process(false)
	carrier.set_physics_process(false)
	warnings = _collect([east, retreat, carrier])
	_check(warnings.size() == 1 and warnings[0].count == 2,
		"a protected transport counts as one equipment target while withdrawing infantry is excluded")
	carrier._release_emitted = true
	warnings = _collect([east, carrier])
	_check(warnings.size() == 1 and warnings[0].count == 1,
		"a released transport no longer contributes a second warning for its exposed troops")
	_check(OffscreenEnemyWarning.collect_warnings([east], PackedVector2Array(),
		Transform2D.IDENTITY, FRAME, 256).is_empty() and _collect([east], 0).is_empty()
		and _collect([east], 256, Rect2()).is_empty(),
		"missing entrances, empty viewports and non-positive ranges fail without creating false alerts")
	holder.free()


func _check_lifecycle() -> void:
	var lab := WarningLab.new()
	root.add_child(lab)
	lab.session = GameSession.new()
	lab.add_child(lab.session)
	lab.wave = WarningWave.new()
	lab.add_child(lab.wave)
	lab.gate_manager = WarningGates.new()
	lab.add_child(lab.gate_manager)
	lab.level = YongchangGraybox.new()
	lab.level.layout_kind = "compact"
	lab.add_child(lab.level)
	var gate := GateController.new()
	lab.add_child(gate)
	gate.global_position = Vector2(900, 250)
	lab.gate_manager.entries.append(gate)
	var enemy := _enemy(lab, Vector2(910, 250))
	lab.wave.actors.append(enemy)
	var warning := OffscreenEnemyWarning.new()
	lab.add_child(warning)
	warning.bind(lab)
	warning.set_process(false)
	_check(warning.get_warnings().is_empty() and warning.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"daytime has no combat alert and warning graphics never intercept map selection or shooting")
	lab.session.start_night()
	_check(warning.get_warnings().size() == 1,
		"starting the actual night immediately enables warnings from the current living registry")
	var copied := warning.get_warnings()
	copied[0].count = 999
	_check(warning.get_warnings()[0].count == 1,
		"inspecting a warning returns a snapshot rather than mutable UI state")
	lab.ui_hidden = true
	warning.refresh_now()
	_check(warning.get_warnings().is_empty(), "F1 hides the warning with the rest of the battle interface")
	lab.ui_hidden = false
	lab.level.layout_kind = "historical"
	warning.refresh_now()
	_check(warning.get_warnings().is_empty(), "reference-map comparison does not display compact-map enemy alerts")
	lab.level.layout_kind = "compact"
	warning.refresh_now()
	_check(warning.get_warnings().size() == 1, "returning from comparison restores current threats without duplicate markers")
	paused = true
	enemy.global_position = Vector2(700, 250)
	warning._process(1.0)
	_check(warning.get_warnings().size() == 1, "tree pause freezes the last visible warning frame")
	paused = false
	warning._process(OffscreenEnemyWarning.SCAN_INTERVAL)
	_check(warning.get_warnings().is_empty(), "resuming removes an alert when its enemy has entered the camera view")
	enemy.global_position = Vector2(910, 250)
	warning.refresh_now()
	lab.session.report_night_cleared()
	_check(warning.get_warnings().is_empty() and lab.session.materials == 24,
		"dawn clears all warnings without changing resources or the combat phase")
	lab.session.advance_day()
	lab.session.start_night()
	lab.session.report_core_destroyed()
	_check(warning.get_warnings().is_empty(), "a finished run cannot retain a stale combat warning")
	warning.bind(lab)
	warning.bind(lab)
	var identifier := warning.get_instance_id()
	_check(_subscription_count(lab.session, identifier) == 1,
		"rebinding keeps exactly one phase listener")
	warning.free()
	_check(_subscription_count(lab.session, identifier) == 0,
		"freeing the UI releases its external phase subscription")
	lab.free()


func _subscription_count(session: GameSession, identifier: int) -> int:
	var count := 0
	for entry in session.get_signal_connection_list("phase_changed"):
		var callback: Callable = entry.callable
		if callback.get_object_id() == identifier:
			count += 1
	return count
