extends SceneTree
## Escort orders keep their own real cohort and settle only at the refuge beds.

const FOLLOWER_SCENE = preload("res://scenes/actors/follower.tscn")
const SOLDIER_SCENE = preload("res://scenes/actors/ground_soldier.tscn")

class EscortGateWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _run() -> void:
	await _check_order_contract()
	await _check_wait_for_rally()
	await _check_assembly_and_interruptions()
	await _check_dynamic_blocker()
	await _check_escort_gate()
	await _check_real_refuge_trip()
	print("Escort order checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _route(label: String, points: PackedVector2Array) -> Path2D:
	var path := Path2D.new()
	path.name = label
	path.curve = Curve2D.new()
	for point in points:
		path.curve.add_point(point)
	return path


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var level := YongchangGraybox.new()
	level.map_bounds = Rect2(-512, -384, 1536, 1024)
	holder.add_child(level)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	var villages := Node2D.new()
	villages.name = "Villages"
	level.add_child(villages)
	var arrival := Vector2(640, 128)
	routes.add_child(_route("RefugeFromNorth",
		PackedVector2Array([Vector2(512, 128), arrival])))
	for index in range(2):
		var village := Node2D.new()
		village.name = "Village%d" % index
		village.set_meta("capacity", 3)
		village.set_meta("assembly", Vector2(index * 320, 0))
		village.set_meta("route", "VillageRoute%d" % index)
		villages.add_child(village)
		routes.add_child(_route("VillageRoute%d" % index,
			PackedVector2Array([Vector2(index * 320, 0), Vector2(512, 128)])))
	var core := RefugeCore.new()
	core.name = "RefugeCore"
	level.add_child(core)
	var ground := Node2D.new()
	ground.name = "Ground"
	core.add_child(ground)
	for index in range(6):
		var bed := Polygon2D.new()
		bed.name = "Bedroll%d" % (index + 1)
		var centre := arrival + Vector2(32 + index * 12, 0)
		bed.polygon = PackedVector2Array([centre + Vector2(-3,-3),
			centre + Vector2(3,-3), centre + Vector2(3,3), centre + Vector2(-3,3)])
		ground.add_child(bed)
	var session := GameSession.new()
	holder.add_child(session)
	var wave := EscortGateWave.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	var player := PlayerController.new()
	player.global_position = Vector2(-320, -256)
	holder.add_child(player)
	player.set_physics_process(false)
	var followers: Array[Follower] = []
	for index in range(2):
		var follower: Follower = (FOLLOWER_SCENE if index == 0 else SOLDIER_SCENE).instantiate()
		follower.scale = Vector2.ONE * 0.65
		holder.add_child(follower)
		follower.bind(player, wave, session, index)
		follower.bind_navigation(level)
		follower.set_physics_process(false)
		follower._combat.set_physics_process(false)
		followers.append(follower)
	var manager := EvacuationManager.new()
	holder.add_child(manager)
	manager.set_physics_process(false)
	manager.bind(session, level, null, null, player, followers, holder)
	for person in manager.get_villagers():
		person.set_physics_process(false)
	return {"holder":holder, "level":level, "session":session, "wave":wave,
		"player":player, "followers":followers, "manager":manager}


func _people(manager: EvacuationManager, village: String) -> Array[Villager]:
	var result: Array[Villager] = []
	for person in manager.get_villagers():
		if person.village_id == village:
			result.append(person)
	return result


func _settle_departures(manager: EvacuationManager) -> void:
	for person in manager.get_villagers():
		person._physics_process(1.0)


func _check_order_contract() -> void:
	var f := _fixture()
	await physics_frame
	var archer: Follower = f.followers[0]
	var soldier: GroundSoldier = f.followers[1]
	archer.global_position = Vector2(-128, 0)
	soldier.global_position = Vector2(320, -128)
	_check(archer.command_escort(Vector2.ZERO)
		and archer.order_mode == Follower.OrderMode.ESCORT
		and archer.escort_position == Vector2.ZERO,
		"an individual follower accepts an escort rally point without replacing its identity")
	_check(archer.global_position == Vector2(-128,0)
		and archer.escort_stage == "assembling" and archer.escort_count == 0,
		"an accepted escort order walks to its rally and does not count sheltered civilians")
	_check(soldier.command_escort(Vector2(320,0))
		and soldier.order_mode == Follower.OrderMode.ESCORT,
		"the existing barracks infantry accepts the same escort order")
	var previous := archer.escort_position
	_check(not archer.command_escort(Vector2.INF) and archer.escort_position == previous,
		"an invalid escort destination preserves the previous valid order")
	archer.set_simulation_enabled(false)
	_check(not archer.command_escort(Vector2(32,0))
		and not archer.command_follow() and archer.escort_position == previous,
		"a suspended follower rejects new commands without corrupting its escort point")
	archer.set_simulation_enabled(true)
	_check(archer.command_guard(Vector2(-96,0))
		and archer.order_mode == Follower.OrderMode.GUARD,
		"a selected follower can replace escort with its own guard order")
	_check(soldier.order_mode == Follower.OrderMode.ESCORT
		and soldier.escort_position == Vector2(320,0),
		"changing one unit's state preserves another unit's assigned escort")
	_check(archer.command_follow() and archer.order_mode == Follower.OrderMode.FOLLOW,
		"follow explicitly replaces the selected unit's guard state")
	f.holder.free()
	await process_frame


func _check_wait_for_rally() -> void:
	var f := _fixture()
	await physics_frame
	var manager: EvacuationManager = f.manager
	var actor: Follower = f.followers[0]
	actor.global_position = Vector2(-64,0)
	actor.command_escort(Vector2(0,64))
	f.session.start_night()
	_settle_departures(manager)
	manager.refresh_escort_orders()
	_check(not actor.has_reached_guard_position and actor.escort_stage == "assembling"
		and manager.get_counts().hidden == 6,
		"a leader still walking to its assigned rally cannot prematurely call households out or dispatch them")
	f.holder.free()
	await process_frame


func _check_assembly_and_interruptions() -> void:
	var f := _fixture()
	await physics_frame
	var manager: EvacuationManager = f.manager
	var archer: Follower = f.followers[0]
	var soldier: GroundSoldier = f.followers[1]
	archer.global_position = Vector2.ZERO
	soldier.global_position = Vector2(320,0)
	archer.command_escort(Vector2.ZERO)
	soldier.command_escort(Vector2(320,0))
	manager.refresh_escort_orders()
	_check(manager.get_counts().waiting == 6 and archer.escort_count == 0,
		"daytime escort orders do not receive households still doing their normal work")
	f.session.start_night()
	var group := _people(manager, "Village0")
	var other := _people(manager, "Village1")
	manager.refresh_escort_orders()
	_check(archer.escort_stage == "assembling",
		"the three-person threshold cannot skip the staggered emergence from houses")
	_settle_departures(manager)
	group[2].global_position = Vector2(180,0)
	other[0].global_position = Vector2(10,0)
	manager.refresh_escort_orders()
	_check(archer.escort_stage == "assembling" and archer.escort_count == 2,
		"a distant third member and a nearby villager belonging to another leader do not form a cohort")
	group[2].global_position = Vector2(24,0)
	manager.refresh_escort_orders()
	_check(archer.escort_stage == "to_refuge" and archer.escort_count == 3,
		"three actually assembled members of the same leader start one automatic refuge trip")
	_check(not archer.has_reached_guard_position,
		"an outbound escort does not report arrival at its refuge destination early")
	group[2].global_position = Vector2(-220,0)
	manager.refresh_escort_orders()
	await physics_frame
	var waiting_position := archer.global_position
	archer._physics_process(archer.get_physics_process_delta_time())
	_check(archer.global_position == waiting_position
		and archer.get_order_status().contains("等候"),
		"an outbound leader waits for a living straggler instead of abandoning the rear of its cohort")
	group[2].global_position = Vector2(24,0)
	manager.refresh_escort_orders()
	var held := archer.global_position
	var stage := archer.escort_stage
	manager.set_simulation_enabled(false)
	archer.set_simulation_enabled(false)
	manager._physics_process(10.0)
	archer._physics_process(10.0)
	_check(archer.global_position == held and archer.escort_stage == stage
		and group[0].escort_leader == archer,
		"reference suspension preserves the live escort cohort and its current stage")
	manager.set_simulation_enabled(true)
	archer.set_simulation_enabled(true)
	f.session.report_night_cleared()
	manager.refresh_escort_orders()
	_check(group[0].escort_leader == archer and group[0].is_escorting
		and archer.escort_stage == "to_refuge",
		"dawn preserves a dispatched automatic escort instead of separating its cohort")
	archer.command_guard(archer.global_position)
	manager.refresh_escort_orders()
	_check(group[0].state == Villager.State.ESCORT_WAITING
		and group[0].escort_leader == null and not group[0].is_dead
		and manager.rescued_count == 0,
		"changing to guard releases the former cohort alive and unrescued at its present location")
	f.holder.free()
	await process_frame
	await _check_leader_loss_and_terminal()


func _check_leader_loss_and_terminal() -> void:
	var f := _fixture()
	await physics_frame
	var manager: EvacuationManager = f.manager
	var archer: Follower = f.followers[0]
	archer.global_position = Vector2.ZERO
	archer.command_escort(Vector2.ZERO)
	f.session.start_night()
	_settle_departures(manager)
	manager.refresh_escort_orders()
	var group := _people(manager, "Village0")
	var before := group[0].global_position
	archer.take_damage(10000)
	manager.refresh_escort_orders()
	_check(group[0].state == Villager.State.ESCORT_WAITING
		and group[0].escort_leader == null and group[0].global_position == before
		and manager.lost_count == 0,
		"an incapacitated leader leaves its civilians waiting without teleport, death or false rescue")
	var soldier: GroundSoldier = f.followers[1]
	soldier.global_position = group[0].global_position
	soldier.command_escort(soldier.global_position)
	manager.refresh_reception()
	_settle_departures(manager)
	manager.refresh_escort_orders()
	_check(group[0].escort_leader == soldier and group[0].is_escorting,
		"a living barracks soldier can receive the abandoned group through normal reception")
	var held := soldier.global_position
	var stage := soldier.escort_stage
	f.session.report_core_destroyed()
	manager._physics_process(30.0)
	manager.refresh_escort_orders()
	_check(soldier.global_position == held and soldier.escort_stage == stage
		and manager.rescued_count == 0,
		"a terminal run cannot advance escort stages or pay a false arrival")
	f.holder.free()
	await process_frame


func _check_dynamic_blocker() -> void:
	var f := _fixture()
	await physics_frame
	var manager: EvacuationManager = f.manager
	var actor: Follower = f.followers[0]
	actor.global_position = Vector2.ZERO
	actor.command_escort(Vector2.ZERO)
	f.session.start_night()
	_settle_departures(manager)
	manager.refresh_escort_orders()
	var collision := StaticBody2D.new()
	collision.collision_layer = 1
	collision.collision_mask = 0
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(16,1024)
	shape.shape = box
	shape.position = Vector2(24,128)
	collision.add_child(shape)
	f.level.add_child(collision)
	await physics_frame
	await physics_frame
	for _tick in range(24):
		await physics_frame
		var delta := actor.get_physics_process_delta_time()
		manager._physics_process(delta)
		actor._physics_process(delta)
		for person in manager.get_villagers():
			person._physics_process(delta)
	_check(actor.global_position.x < 16.0 and actor.is_order_blocked
		and actor.escort_stage == "to_refuge" and manager.rescued_count == 0,
		"a new solid obstruction stops the actual escort body while retaining its unfinished refuge trip")
	collision.queue_free()
	await process_frame
	await physics_frame
	for _tick in range(100):
		await physics_frame
		var delta := actor.get_physics_process_delta_time()
		manager._physics_process(delta)
		actor._physics_process(delta)
		for person in manager.get_villagers():
			person._physics_process(delta)
		if actor.global_position.x > 40.0:
			break
	_check(actor.global_position.x > 40.0 and actor.escort_stage == "to_refuge",
		"clearing the obstruction lets the same leader retry and continue instead of requiring a new order")
	f.holder.free()
	await process_frame


func _check_escort_gate() -> void:
	var f := _fixture()
	var markers := Node2D.new()
	markers.name = "Markers"
	f.level.add_child(markers)
	var marker := Marker2D.new()
	marker.name = "GateNorth"
	markers.add_child(marker)
	var gates := GateManager.new()
	f.holder.add_child(gates)
	gates.bind(f.session, f.level, f.wave, f.holder)
	var actor: Follower = f.followers[0]
	actor.bind_navigation(f.level, gates)
	actor.global_position = Vector2(0,-48)
	f.session.start_night()
	var gate: GateController = gates.get_gate("GateNorth")
	gate.set_open(false)
	await physics_frame
	await physics_frame
	_check(gate.is_blocking and not gate._collision.disabled
		and actor.command_escort(Vector2(0,48)),
		"escort planning accepts a rally behind a genuinely closed gate without opening it remotely")
	var threat := RouteEnemy.new()
	f.holder.add_child(threat)
	threat.set_physics_process(false)
	threat.global_position = Vector2(48,-32)
	f.wave.targets.append(threat)
	for _tick in range(32):
		await physics_frame
		actor._physics_process(actor.get_physics_process_delta_time())
	_check(gate.is_blocking and actor.global_position.y < -8.0
		and actor.order_mode == Follower.OrderMode.ESCORT,
		"a nearby enemy denies the real escort opening and retains the waiting unit's order outside")
	f.wave.targets.clear()
	threat.queue_free()
	var opened := false
	for _tick in range(120):
		await physics_frame
		actor._physics_process(actor.get_physics_process_delta_time())
		opened = opened or (gate.is_open and gate._collision.disabled)
		if actor.has_reached_guard_position:
			break
	_check(opened and actor.has_reached_guard_position
		and actor.global_position.distance_to(Vector2(0,48)) <= 1.0,
		"removing the threat opens the actual collider and resumes the same deferred escort path")
	f.holder.free()
	await process_frame


## One physics tick may consume a corner and continue down the next path segment.
## Check those consumed segments, not the shortcut chord joining the tick's ends.
func _cleared_motion(lab, actor: Follower, start: Vector2,
		path: PackedVector2Array, first_index: int, delta: float) -> bool:
	var points := PackedVector2Array([start])
	if actor._order_path == path:
		for index in range(first_index, mini(actor._path_index, path.size())):
			points.append(path[index])
	elif start.distance_to(actor.global_position) > 0.01:
		print("Escort moved while replacing its sampled path: ", start, " -> ", actor.global_position)
		return false
	points.append(actor.global_position)
	var travelled := 0.0
	for index in range(1, points.size()):
		travelled += points[index - 1].distance_to(points[index])
		if not TacticalNavigation.segment_clear(lab.level, points[index - 1], points[index],
				actor._clearance(), lab.gate_manager, lab.build_manager):
			print("Uncleared escort subsegment: ", points[index - 1], " -> ", points[index])
			return false
	var pace := minf(actor.speed, actor._escort_speed_limit) \
		if actor.escort_stage == "to_refuge" else actor.speed
	# Path vertices within 0.5 units are consumed without snapping the body to them.
	if travelled > pace * delta + 0.5 * points.size() + 0.01:
		print("Escort exceeded movement budget: ", travelled, " > ", pace * delta)
		return false
	if actor._order_path == path and actor._path_index < path.size():
		var segment_start := points[-2]
		var nearest := Geometry2D.get_closest_point_to_segment(actor.global_position,
			segment_start, path[actor._path_index])
		if nearest.distance_to(actor.global_position) > 0.5:
			print("Escort left its current path segment: ", actor.global_position)
			return false
	return true


func _check_real_refuge_trip() -> void:
	var lab = load("res://scenes/dev/yongchang_map_lab.tscn").instantiate()
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await physics_frame
	lab.tutorial_panel.hide()
	lab.wave.set_physics_process(false)
	lab.lumber_manager.set_physics_process(false)
	lab.ally_recovery.set_physics_process(false)
	lab.player.set_physics_process(false)
	for ally in lab.followers:
		ally.set_physics_process(false)
		ally._combat.set_physics_process(false)
	var manager: EvacuationManager = lab.evacuation_manager
	manager.set_physics_process(false)
	for person in manager.get_villagers():
		person.set_physics_process(false)
	var actor: Follower = lab.followers[0]
	var village: Node2D = lab.level.get_node("Villages/North")
	var rally: Vector2 = lab.level.to_global(village.get_meta("assembly"))
	actor.global_position = rally
	var north_gate: GateController = lab.gate_manager.get_gate("GateNorth")
	north_gate.set_open(false)
	await physics_frame
	await physics_frame
	_check(north_gate.is_blocking and not north_gate._collision.disabled,
		"the full real-map trip begins with the north gate's actual collider closed")
	_check(actor.command_escort(rally), "the actual north village admits a real follower's escort rally order")
	lab.session.start_night()
	var group := _people(manager, "North")
	var identities: Array[int] = []
	for person in group:
		identities.append(person.get_instance_id())
	var original_scale := Engine.time_scale
	Engine.time_scale = 8.0
	var max_step := 0.0
	var safe := true
	var departed := false
	var reached := false
	var returned := false
	var slowed := false
	var gate_opened := false
	for _tick in range(1600):
		await physics_frame
		var delta := actor.get_physics_process_delta_time()
		manager._physics_process(delta)
		var previous := actor.global_position
		var path_index := actor._path_index
		var path := actor._order_path.duplicate()
		actor._physics_process(delta)
		gate_opened = gate_opened or (north_gate.is_open and north_gate._collision.disabled)
		max_step = maxf(max_step, previous.distance_to(actor.global_position))
		safe = _cleared_motion(lab, actor, previous, path, path_index, delta) and safe
		departed = departed or actor.escort_stage == "to_refuge"
		if actor.escort_stage == "to_refuge" and actor.velocity.length() > 0.1:
			slowed = slowed or actor.velocity.length() <= group[0].speed + 0.1
		for person in group:
			person._physics_process(delta)
		if manager.rescued_count == 3:
			reached = true
		if reached and actor.escort_stage == "assembling" \
				and actor.global_position.distance_to(rally) <= 2.0:
			returned = true
			break
	Engine.time_scale = original_scale
	_check(departed and slowed,
		"three real north-village civilians dispatch a leader moving at their escort pace")
	_check(reached and manager.rescued_count == 3 and manager.lost_count == 0,
		"the real group walks through the north gate and courtyard to all three original refuge beds")
	_check(gate_opened,
		"the safe real-map cohort actually opens the initially closed north gate before walking through")
	var same_people := group.size() == identities.size()
	var at_beds := true
	for index in range(group.size()):
		same_people = same_people and group[index].get_instance_id() == identities[index]
		at_beds = at_beds and group[index].is_rescued \
			and group[index].global_position.distance_to(group[index]._refuge_seat) <= 1.0
	_check(same_people and at_beds and manager.get_rescued_records().size() == 3,
		"escort arrival retains each original civilian identity and records exactly one terminal rescue")
	_check(safe and max_step < 40.0,
		"the actual leader walks continuous cleared segments without jumping water, walls or the gate")
	_check(returned and actor.order_mode == Follower.OrderMode.ESCORT
		and actor.escort_position == rally and actor.escort_count == 0,
		"after all three are settled the same follower returns to its original rally for another cohort")
	manager.refresh_escort_orders()
	manager.refresh_reception()
	_check(manager.rescued_count == 3 and manager.get_counts().total == 12,
		"repeated escort scans never duplicate the delivered group or spawn extra civilians")
	lab.free()
	await process_frame
