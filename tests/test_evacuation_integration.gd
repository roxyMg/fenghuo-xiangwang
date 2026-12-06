extends SceneTree
## Four real villages, reception sources and run lifetime must share one rescue ledger.

const MAP_SCENE = preload("res://scenes/dev/yongchang_map_lab.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var lab := MAP_SCENE.instantiate() as Node2D
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await process_frame
	var manager: EvacuationManager = lab.evacuation_manager
	manager.set_physics_process(false)
	lab.wave.set_physics_process(false)
	_park_army(lab)
	for battery in lab.build_manager.get_platform_batteries():
		battery.set_physics_process(false)
	for villager in manager.get_villagers():
		villager.set_physics_process(false)
	manager.refresh_reception()
	var counts: Dictionary = manager.get_counts()
	_check(counts["total"] == 12 and counts["waiting"] == 12
		and counts["rescued"] == 0 and counts["lost"] == 0,
		"F5 creates twelve waiting villagers and no rescue or loss before reception")
	var tags_are_distinct := true
	for villager in manager.get_villagers():
		tags_are_distinct = tags_are_distinct and villager.is_in_group("villagers") \
			and villager.is_in_group("damageable_villagers") \
			and villager.faction == "civilian" and villager.target_tag == "villager"
	_check(tags_are_distinct and manager.get_attackable_villagers().size() == 12,
		"villagers expose separate civilian targeting tags and a live vulnerable registry")
	var correct_populations := true
	for village_id in ["North", "South", "NorthEast", "SouthEast"]:
		correct_populations = correct_populations and _people(manager, village_id).size() == 3
	_check(correct_populations, "each of the four actual village IDs owns exactly three villagers")
	_check(lab.get("evacuation_label") != null,
		"the F5 entry exposes a rescue status label alongside the runtime manager")
	var north := _people(manager, "North")
	var north_village: Node2D = lab.level.get_node("Villages/North")
	lab.player.global_position = lab.level.to_global(north_village.get_meta("assembly"))
	lab.player.take_damage(100000)
	manager.refresh_reception()
	_check(_departed(north) == 0,
		"an incapacitated commander beside a village cannot trigger reception")
	lab.player.set_max_health(100, true)
	manager.refresh_reception()
	_check(_departed(north) == 0 and manager.waiting_count == 12,
		"even a living commander beside a real village cannot trigger daytime reception")
	_park_army(lab)
	_check(_start_route_fixture(north) == 3,
		"explicit actor starts isolate the existing route rules from night-only public recruitment")
	for villager in north:
		villager._physics_process(0.5)
	_check(north[0].global_position.distance_to(north[2].global_position) > 1.0,
		"the activated group has staggered travel rather than three coincident moving bodies")
	var north_route: Path2D = lab.level.get_route("VillagerNorth")
	var north_entry := north_route.to_global(
		north_route.curve.get_point_position(north_route.curve.point_count - 1))
	var middle_person: Villager = north[1]
	middle_person._physics_process(
		(north_route.curve.get_baked_length() - middle_person.progress) / middle_person.speed)
	_check(middle_person.global_position.distance_to(north_entry) < 0.01
		and not middle_person.is_rescued and manager.rescued_count == 0
		and middle_person in manager.get_attackable_villagers(),
		"the old north gate-inside endpoint is a waypoint, not the final refuge or rescue trigger")
	var blockade_cell := Vector2i(11, 8)
	_check(lab.build_manager.try_place(blockade_cell, "barricade"),
		"a purchased road barricade can obstruct the real interior reception lane")
	middle_person._physics_process(100.0)
	_check(middle_person.is_waiting_at_roadblock and not middle_person.is_rescued
		and manager.get_counts()["road_waiting"] == 1 and manager.rescued_count == 0,
		"a civilian waits at a physical road barricade instead of passing through or being rescued")
	var waiting_position := middle_person.global_position
	middle_person.set_simulation_enabled(false)
	middle_person._physics_process(100.0)
	_check(middle_person.global_position == waiting_position and middle_person.is_waiting_at_roadblock,
		"suspension retains an obstructed civilian and its road-waiting state")
	middle_person.set_simulation_enabled(true)
	var removed_blockade: bool = lab.build_manager.try_remove(blockade_cell)
	middle_person._physics_process(100.0)
	_check(removed_blockade and middle_person.is_rescued
		and manager.get_counts()["road_waiting"] == 0 and manager.rescued_count == 1,
		"removing the real obstacle resumes the route and settles the refuge arrival exactly once")
	for villager in north:
		villager._physics_process(100.0)
	_check(manager.get_counts()["rescued"] == 3
		and manager.get_attackable_villagers().size() == 9,
		"the first real route reaches the ancestral refuge and removes rescued civilians from targeting")
	var settled_once := true
	for villager in north:
		settled_once = settled_once and not villager.start_evacuation() \
			and not villager.take_damage(1)
		villager._physics_process(100.0)
	_check(settled_once and manager.get_counts()["rescued"] == 3,
		"safe arrival cannot be restarted, injured or settled a second time")
	var south := _people(manager, "South")
	_check(south[0].take_damage(1) and manager.get_counts()["lost"] == 0,
		"ordinary nonfatal villager damage does not count as a loss")
	_check(south[0].take_damage(100000) and not south[0].take_damage(1)
		and manager.get_counts()["lost"] == 1 and manager.get_counts()["rescued"] == 3
		and south[0] not in manager.get_attackable_villagers(),
		"a civilian death records one loss, never a rescue, and is no longer targetable")
	var south_village: Node2D = lab.level.get_node("Villages/South")
	lab.followers[0].global_position = lab.level.to_global(south_village.get_meta("assembly"))
	manager.refresh_reception()
	_check(_departed(south) == 0 and south[0].is_dead,
		"a real mobile follower cannot receive the surviving pair during daytime")
	_park_army(lab)
	_start_route_fixture(south)
	for villager in south:
		villager._physics_process(100.0)
	_check(manager.get_counts()["rescued"] == 5 and manager.get_counts()["lost"] == 1,
		"the actual south bridge route rescues its survivors with the loss ledger unchanged")
	var northeast_village: Node2D = lab.level.get_node("Villages/NorthEast")
	var assembly: Vector2 = lab.level.to_global(northeast_village.get_meta("assembly"))
	var relay_cells := _relay_chain(lab.build_manager, assembly)
	lab.session.set_unlimited_materials(true)
	var connected_chain := not relay_cells.is_empty()
	for cell in relay_cells:
		connected_chain = lab.build_manager.try_place(cell, "signal") and connected_chain
	manager.refresh_reception()
	var northeast := _people(manager, "NorthEast")
	_check(connected_chain and _departed(northeast) == 0
		and _departed(_people(manager, "SouthEast")) == 0,
		"real purchased connected buildings cannot receive a daytime village")
	_start_route_fixture(northeast)
	for villager in northeast:
		villager._physics_process(100.0)
	_check(manager.get_counts()["rescued"] == 8 and manager.get_counts()["lost"] == 1,
		"the existing northeast route adds its three survivors exactly once")
	var southeast := _people(manager, "SouthEast")
	var southeast_village: Node2D = lab.level.get_node("Villages/SouthEast")
	lab.player.global_position = lab.level.to_global(southeast_village.get_meta("assembly"))
	manager.refresh_reception()
	_park_army(lab)
	_check(_departed(southeast) == 0,
		"a later daytime commander visit also leaves the remaining village at work")
	_start_route_fixture(southeast)
	for villager in southeast:
		villager._physics_process(0.5)
	var traveller: Villager = southeast[2]
	var travelling_position := traveller.global_position
	var traveller_id := traveller.get_instance_id()
	var before_comparison := manager.get_counts()
	lab.reference_check.button_pressed = true
	traveller._physics_process(100.0)
	manager.refresh_reception()
	_check(traveller.global_position == travelling_position
		and manager.get_counts() == before_comparison,
		"H reference comparison freezes civilian movement and reception accounting")
	lab.reference_check.button_pressed = false
	_check(traveller.get_instance_id() == traveller_id
		and traveller.global_position == travelling_position,
		"returning from H retains the same travelling civilian and progress")
	lab.session.start_night()
	lab.session.report_night_cleared()
	lab.session.advance_day()
	_check(lab.session.day == 2 and manager.get_villagers().size() == 12
		and traveller.get_instance_id() == traveller_id and manager.get_counts() == before_comparison,
		"day advancement retains waiting and travelling people instead of spawning new populations")
	for index in range(2):
		southeast[index]._physics_process(100.0)
	_check(manager.get_counts()["rescued"] == 10 and manager.get_counts()["lost"] == 1,
		"the actual southeast route also reaches safety while another member remains travelling")
	var all_four_endpoints := true
	var occupied_seats: Array[Vector2] = []
	var safe_area: Rect2 = lab.refuge_core.get_meta("safe_area")
	for village_id in ["North", "South", "NorthEast", "SouthEast"]:
		var found_safe_member := false
		for villager in _people(manager, village_id):
			if villager.is_rescued:
				found_safe_member = true
				all_four_endpoints = all_four_endpoints \
					and safe_area.has_point(lab.refuge_core.to_local(villager.global_position))
				if villager.global_position not in occupied_seats:
					occupied_seats.append(villager.global_position)
		all_four_endpoints = all_four_endpoints and found_safe_member
	_check(all_four_endpoints and occupied_seats.size() == manager.rescued_count,
		"all four villages settle in distinct bedrolls inside the ancestral refuge safe area")
	var before_finished := manager.get_counts()
	travelling_position = traveller.global_position
	lab.refuge_core.take_damage(100000)
	traveller._physics_process(100.0)
	manager.refresh_reception()
	_check(lab.session.phase == GameSession.Phase.FINISHED
		and traveller.global_position == travelling_position and manager.get_counts() == before_finished,
		"core loss stops the remaining civilian without silently rescuing or killing it")
	lab._on_restart_requested()
	await process_frame
	await process_frame
	await process_frame
	var fresh: Node2D = current_scene
	var fresh_manager: EvacuationManager = fresh.evacuation_manager
	var fresh_counts := fresh_manager.get_counts()
	_check(fresh != lab and fresh_counts["total"] == 12 and fresh_counts["waiting"] == 12
		and fresh_counts["rescued"] == 0 and fresh_counts["lost"] == 0
		and fresh_manager.get_attackable_villagers().size() == 12,
		"reset rebuilds exactly twelve waiting civilians and clears the rescue and loss ledger")
	var old_reference_found := false
	for villager in fresh_manager.get_villagers():
		old_reference_found = old_reference_found or villager.get_instance_id() == traveller_id
	_check(not old_reference_found and get_nodes_in_group("villagers").size() == 12,
		"reset discards former-run civilian references and group registrations")
	fresh.free()
	print("Evacuation integration checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


## A low-level path fixture only; this does not exercise public daytime reception.
func _start_route_fixture(people: Array[Villager]) -> int:
	var started := 0
	for index in range(people.size()):
		var person := people[index]
		if person.is_dead:
			continue
		person.global_position = person._waiting_position
		if person.start_evacuation(float(index) * 0.35):
			started += 1
	return started


func _people(manager: EvacuationManager, village_id: String) -> Array[Villager]:
	var result: Array[Villager] = []
	for villager in manager.get_villagers():
		if villager.village_id == village_id:
			result.append(villager)
	return result


func _departed(people: Array[Villager]) -> int:
	var count := 0
	for villager in people:
		if villager.has_departed and not villager.is_dead:
			count += 1
	return count


func _park_army(lab: Node2D) -> void:
	lab.player.set_physics_process(false)
	lab.player.global_position = lab.level.to_global(Vector2(112, 272))
	for follower in lab.followers:
		follower.set_physics_process(false)
		follower.global_position = lab.player.global_position


func _relay_chain(manager: BuildManager, target: Vector2) -> Array[Vector2i]:
	var level := manager.level
	var queue: Array[Vector2i] = []
	var previous: Dictionary = {}
	for cell: Vector2i in level.get_node("TerrainMask").get_used_cells():
		var position := level.cell_to_world(cell)
		if level.is_buildable(cell) and not manager.is_in_city(position) \
				and manager.can_connect_at(position, "relay"):
			queue.append(cell)
			previous[cell] = cell
	var cursor := 0
	var goal := Vector2i(-999, -999)
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		if level.cell_to_world(cell).distance_to(target) <= 128.0:
			goal = cell
			break
		for dx in range(-8, 9):
			for dy in range(-8, 9):
				if dx * dx + dy * dy > 64 or dx * dx + dy * dy == 0:
					continue
				var candidate := cell + Vector2i(dx, dy)
				if not previous.has(candidate) and level.is_buildable(candidate) \
						and not manager.is_in_city(level.cell_to_world(candidate)):
					previous[candidate] = cell
					queue.append(candidate)
	var result: Array[Vector2i] = []
	if not previous.has(goal):
		return result
	while true:
		result.push_front(goal)
		if previous[goal] == goal:
			break
		goal = previous[goal]
	return result


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
