class_name OffscreenEnemyWarning
extends Control
## A read-only warning for actual enemies approaching an unseen city gate.

const SCAN_INTERVAL: float = 0.2
const EDGE_ORDER: Array[String] = ["north", "east", "south", "west"]
const EDGE_DIRECTIONS := {"north": Vector2.UP, "east": Vector2.RIGHT,
	"south": Vector2.DOWN, "west": Vector2.LEFT}
const EDGE_NAMES := {"north": "北侧", "east": "东侧", "south": "南侧", "west": "西侧"}
const ALERT_COLOR := Color("ffb29a")
const PLATE_COLOR := Color("382c29e8")
const BORDER_COLOR := Color("d66a50")

@export_range(1.0, 30.0, 0.5) var gate_alert_cells: float = 8.0

var _lab: Node2D
var _session: GameSession
var _font: Font
var _remaining: float = 0.0
var _warnings: Array[Dictionary] = []


func _exit_tree() -> void:
	_unbind()


func _process(delta: float) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	_remaining -= delta
	if _remaining <= 0.0:
		_remaining = SCAN_INTERVAL
		refresh_now()


## Bind the existing battle assembly; this component never changes the run.
func bind(lab: Node2D) -> void:
	_unbind()
	_lab = lab
	_session = lab.session
	_font = lab.theme_font
	name = "OffscreenEnemyWarning"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 3
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_session.phase_changed.connect(_on_phase_changed)
	_remaining = 0.0
	refresh_now()


## Return an independent snapshot for UI inspection and regression checks.
func get_warnings() -> Array[Dictionary]:
	return _warnings.duplicate(true)


## Re-evaluate current actors and the exposed map area, never pending wave data.
func refresh_now() -> void:
	if get_tree().paused:
		return
	_warnings.clear()
	if _can_display():
		var gates := PackedVector2Array()
		for gate in _lab.gate_manager.get_gates():
			gates.append(gate.global_position)
		_warnings = collect_warnings(_lab.wave.get_enemies(), gates,
			_lab.get_canvas_transform(), _lab.map_rect(), gate_alert_cells * YongchangGraybox.CELL_SIZE)
	queue_redraw()


## Project live targets and combine them into at most one marker on each screen edge.
## Gate positions are global; frame and projected enemy positions are canvas pixels.
static func collect_warnings(enemies: Array, gate_positions: PackedVector2Array,
		world_to_screen: Transform2D, frame: Rect2, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not frame.has_area() or not is_finite(radius) or radius <= 0.0 or gate_positions.is_empty():
		return result
	var buckets: Dictionary = {}
	for enemy: Variant in enemies:
		if not is_instance_valid(enemy) or not enemy is RouteEnemy or enemy.is_dead \
				or enemy.is_queued_for_deletion() or not enemy.is_visible_in_tree():
			continue
		if enemy is AssaultCarrier and enemy.has_released:
			continue
		if enemy is SwordRaider and enemy.is_withdrawing:
			continue
		var world_point: Vector2 = enemy.global_position
		if not world_point.is_finite() or not _near_gate(world_point, gate_positions, radius):
			continue
		var screen_point := world_to_screen * world_point
		if not screen_point.is_finite() or frame.has_point(screen_point):
			continue
		var edge := _edge_for_point(screen_point, frame)
		if not buckets.has(edge):
			buckets[edge] = {"count": 0, "sum": Vector2.ZERO}
		buckets[edge]["count"] += 1
		buckets[edge]["sum"] += screen_point
	for edge in EDGE_ORDER:
		if not buckets.has(edge):
			continue
		var count: int = buckets[edge]["count"]
		var average: Vector2 = buckets[edge]["sum"] / count
		result.append({"edge": edge, "count": count,
			"position": _edge_point(average, frame), "direction": EDGE_DIRECTIONS[edge]})
	return result


static func _near_gate(point: Vector2, gates: PackedVector2Array, radius: float) -> bool:
	for gate in gates:
		if gate.is_finite() and point.distance_squared_to(gate) <= radius * radius:
			return true
	return false


static func _edge_for_point(point: Vector2, frame: Rect2) -> String:
	var relative := point - frame.get_center()
	var normalized := relative / (frame.size * 0.5)
	if absf(normalized.x) > absf(normalized.y):
		return "east" if relative.x >= 0.0 else "west"
	return "south" if relative.y >= 0.0 else "north"


static func _edge_point(point: Vector2, frame: Rect2) -> Vector2:
	var inset := minf(16.0, minf(frame.size.x, frame.size.y) * 0.2)
	var inner := frame.grow(-inset)
	var relative := point - frame.get_center()
	var fraction := minf(inner.size.x * 0.5 / maxf(0.001, absf(relative.x)),
		inner.size.y * 0.5 / maxf(0.001, absf(relative.y)))
	return frame.get_center() + relative * fraction


func _can_display() -> bool:
	return is_instance_valid(_lab) and is_instance_valid(_session) \
		and _session.phase == GameSession.Phase.NIGHT and not _lab.ui_hidden \
		and _lab.level.layout_kind == "compact" and is_instance_valid(_lab.wave) \
		and is_instance_valid(_lab.gate_manager)


func _draw() -> void:
	if _warnings.is_empty() or not is_instance_valid(_lab) or _font == null:
		return
	var frame: Rect2 = _lab.map_rect()
	for warning in _warnings:
		var tip: Vector2 = warning["position"]
		var direction: Vector2 = warning["direction"]
		var normal := Vector2(-direction.y, direction.x)
		draw_polyline(PackedVector2Array([tip - direction * 10.0 + normal * 6.0,
			tip, tip - direction * 10.0 - normal * 6.0]), ALERT_COLOR, 3.0, true)
		var text := "%s来敌 ×%d" % [EDGE_NAMES[warning["edge"]], warning["count"]]
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18.0
		var plate := Rect2(tip - Vector2(width * 0.5, 14.0), Vector2(width, 28.0))
		if absf(direction.x) > 0.0:
			plate.position.x = tip.x - width - 15.0 if direction.x > 0.0 else tip.x + 15.0
		else:
			plate.position.y = tip.y - 43.0 if direction.y > 0.0 else tip.y + 15.0
		plate.position.x = clampf(plate.position.x, frame.position.x + 5.0,
			maxf(frame.position.x + 5.0, frame.end.x - plate.size.x - 5.0))
		plate.position.y = clampf(plate.position.y, frame.position.y + 5.0,
			maxf(frame.position.y + 5.0, frame.end.y - plate.size.y - 5.0))
		draw_rect(plate, PLATE_COLOR)
		draw_rect(plate, BORDER_COLOR, false, 1.0)
		draw_string(_font, plate.position + Vector2(9.0, 18.0), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ALERT_COLOR)


func _on_phase_changed(_phase: int, _day: int) -> void:
	refresh_now()


func _unbind() -> void:
	if is_instance_valid(_session) and _session.phase_changed.is_connected(_on_phase_changed):
		_session.phase_changed.disconnect(_on_phase_changed)
	_session = null
	_lab = null
	_warnings.clear()
