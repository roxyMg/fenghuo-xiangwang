extends SceneTree
## Fixed garrisons must shoot in all directions inside their effective radius.

const BATTERY_SCENE = preload("res://scenes/buildings/platform_battery.tscn")
const MAP_SCENE = preload("res://scenes/levels/yongchang_compact_graybox.tscn")

class BatteryTestWave extends WaveManager:
	var targets: Array[RouteEnemy] = []

	func get_enemies() -> Array[RouteEnemy]:
		return targets.duplicate()

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_cone_and_shooting()
	_check_static_map_coverage()
	_check_full_wall_registration()
	print("Platform battery checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_cone_and_shooting() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.position = Vector2(240, 180)
	map.rotation = PI * 0.5
	fixture.add_child(map)
	var marker := Marker2D.new()
	marker.name = "TransformedPlatform"
	marker.position = Vector2(100, 40)
	marker.set_meta("label", "test battery")
	marker.set_meta("facing", Vector2.RIGHT)
	marker.set_meta("range", 160.0)
	marker.set_meta("half_angle_degrees", 60.0)
	map.add_child(marker)
	var battery := BATTERY_SCENE.instantiate() as PlatformBattery
	fixture.add_child(battery)
	battery.set_physics_process(false)
	battery.configure(marker, map)
	_check(battery.global_position.is_equal_approx(marker.global_position)
		and battery.grid_cell == map.world_to_cell(marker.global_position)
		and battery.facing.is_equal_approx(Vector2.DOWN),
		"configuration copies global position, shared cell and transformed facing")
	_check(battery.attack_range == 160.0 and battery.half_angle_degrees == 60.0
		and battery.platform_id == "TransformedPlatform"
		and battery.network_role == "terminal",
		"a fixed garrison keeps marker rules and remains a signal terminal")
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := BatteryTestWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	battery.bind(wave, session)
	var enemy := RouteEnemy.new()
	fixture.add_child(enemy)
	enemy.set_physics_process(false)
	wave.targets.append(enemy)
	battery.set_connected(true)
	enemy.global_position = battery.global_position + battery.facing * 160.0
	_check(battery._target_is_in_range(enemy), "the forward full-range boundary is included")
	enemy.global_position += battery.facing * 0.1
	_check(not battery._target_is_in_range(enemy), "targets beyond range are excluded")
	enemy.global_position = battery.global_position - battery.facing * 30.0
	_check(battery._target_is_in_range(enemy), "nearby targets behind a battery are included")
	enemy.global_position = battery.global_position + battery.facing.rotated(deg_to_rad(60)) * 100.0
	_check(battery._target_is_in_range(enemy), "the firing sector edge is included")
	enemy.global_position = battery.global_position + battery.facing.rotated(deg_to_rad(61)) * 100.0
	_check(battery._target_is_in_range(enemy), "legacy facing and cone do not restrict 360-degree targeting")
	enemy.global_position = battery.global_position + battery.facing * 120.0
	battery._physics_process(1.0)
	_check(enemy.health == enemy.max_health, "a fixed garrison does not shoot during preparation")
	session.start_night()
	battery._physics_process(0.1)
	_check(enemy.health == enemy.max_health - battery.damage,
		"a connected garrison really damages a registered enemy in its sector")
	battery._physics_process(0.1)
	_check(enemy.health == enemy.max_health - battery.damage,
		"the shared attack cooldown prevents immediate extra damage")
	battery.set_connected(false)
	battery._physics_process(10.0)
	_check(enemy.health == enemy.max_health - battery.damage,
		"disconnection loses a target beyond half range even after cooldown")
	enemy.global_position = battery.global_position + battery.facing * 60.0
	battery._physics_process(0.1)
	_check(enemy.health == enemy.max_health - battery.damage * 2,
		"disconnected garrisons retain real close-range defense")
	battery.set_simulation_enabled(false)
	battery._physics_process(10.0)
	_check(enemy.health == enemy.max_health - battery.damage * 2,
		"reference suspension stops fixed garrison attacks")
	# A source map is disposable: batteries keep their own position, rules and state.
	var copied_position := battery.global_position
	var copied_facing := battery.facing
	map.free()
	battery.set_simulation_enabled(true)
	battery.set_connected(true)
	_check(battery.global_position == copied_position and battery.facing == copied_facing,
		"replacing the source map cannot invalidate the garrison's copied rules")
	fixture.free()


func _check_static_map_coverage() -> void:
	var map := MAP_SCENE.instantiate() as YongchangGraybox
	root.add_child(map)
	var session := GameSession.new()
	root.add_child(session)
	session.start_night()
	var wave := BatteryTestWave.new()
	root.add_child(wave)
	wave.set_physics_process(false)
	var route := map.get_route("EastAssault")
	var lengths: Dictionary = {}
	for marker in map.get_platforms():
		var battery := BATTERY_SCENE.instantiate() as PlatformBattery
		root.add_child(battery)
		battery.set_physics_process(false)
		battery.configure(marker, map)
		battery.bind(wave, session)
		battery.set_connected(true)
		var enemy := RouteEnemy.new()
		root.add_child(enemy)
		enemy.set_physics_process(false)
		wave.targets.clear()
		wave.targets.append(enemy)
		var covered_samples := 0
		var covered_position := Vector2.ZERO
		for distance in range(0, ceili(route.curve.get_baked_length()) + 1, 4):
			enemy.global_position = route.to_global(route.curve.sample_baked(float(distance)))
			if battery._target_is_in_range(enemy):
				covered_samples += 1
				covered_position = enemy.global_position
		lengths[str(marker.name)] = covered_samples * 4
		if str(marker.name).begins_with("Barbican"):
			_check(covered_samples > 0,
				"the real east assault passes through the firing sector of " + str(marker.name))
		if str(marker.name) == "EastSouth":
			_check(covered_samples > 0, "the south east-wall garrison covers the real gate approach")
		if covered_samples > 0:
			enemy.global_position = covered_position
			battery._physics_process(0.1)
			_check(enemy.health == enemy.max_health - battery.damage,
				"a real EastAssault position takes arrow damage from " + str(marker.name))
		enemy.free()
		battery.free()
	print("EastAssault covered lengths (sampled world units): ", JSON.stringify(lengths))
	wave.free()
	session.free()
	map.free()


func _check_full_wall_registration() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := MAP_SCENE.instantiate() as YongchangGraybox
	map.position = Vector2(71, -43)
	fixture.add_child(map)
	var platforms := map.get_platforms()
	var first_ids: Array[int] = []
	var counts := {"North": 0, "South": 0, "West": 0, "East": 0, "Barbican": 0}
	var complete_footprints := true
	for marker in platforms:
		first_ids.append(marker.get_instance_id())
		for side: String in counts:
			if str(marker.name).begins_with(side):
				counts[side] += 1
		if marker.get_meta("runtime_derived", false):
			var tower := map.get_node("Fortifications/" + str(marker.get_meta("tower_name"))) \
				as Polygon2D
			var local_position := tower.to_local(marker.global_position)
			complete_footprints = complete_footprints \
				and Geometry2D.is_point_in_polygon(local_position, tower.polygon) \
				and marker.owner == null
	_check(platforms.size() == 12 and counts == {
		"North": 3, "South": 3, "West": 2, "East": 2, "Barbican": 2},
		"the existing north, south, west and east/babican bastions all get one garrison")
	_check(complete_footprints,
		"derived markers stay inside existing bastion polygons and are not saved into the scene")
	var repeated_ids: Array[int] = []
	for marker in map.get_platforms():
		repeated_ids.append(marker.get_instance_id())
	_check(first_ids == repeated_ids and map.get_node("Platforms").get_child_count() == 12,
		"repeated platform queries reuse the eight derived markers without duplicates")
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := BatteryTestWave.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	var manager := BuildManager.new()
	fixture.add_child(manager)
	manager.bind(session, map, map.get_refuge_core(), wave, fixture)
	_check(manager.get_platform_batteries().size() == 12 and session.materials == 24,
		"normal BuildManager binding deploys all twelve batteries without buying new ground towers")
	session.start_night()
	var battery_ids: Array[int] = []
	var old_batteries: Array[PlatformBattery] = manager.get_platform_batteries()
	for battery in old_batteries:
		battery_ids.append(battery.get_instance_id())
		battery.set_physics_process(false)
		if str(battery.platform_id).begins_with("East") \
				or str(battery.platform_id).begins_with("Barbican"):
			continue
		var enemy := RouteEnemy.new()
		fixture.add_child(enemy)
		enemy.set_physics_process(false)
		wave.targets.clear()
		wave.targets.append(enemy)
		# Across the moat is genuine walkable ground, still inside the connected radius.
		enemy.global_position = battery.global_position + battery.facing * 112.0
		battery.set_connected(true)
		battery._physics_process(0.1)
		_check(map.is_walkable(enemy.global_position) \
			and enemy.health == enemy.max_health - battery.damage,
			"the added wall battery damages a nearby enemy on walkable land: " + battery.platform_id)
		enemy.free()
	wave.targets.clear()
	manager.set_simulation_enabled(false)
	map.free()
	manager.set_simulation_enabled(true)
	var preserved_ids: Array[int] = []
	for battery in manager.get_platform_batteries():
		preserved_ids.append(battery.get_instance_id())
	_check(preserved_ids == battery_ids,
		"reference-mode map disposal leaves all twelve runtime batteries intact")
	var replacement := MAP_SCENE.instantiate() as YongchangGraybox
	fixture.add_child(replacement)
	_check(replacement.platform_covers("North01", replacement.to_global(Vector2(96, -80))),
		"a direct coverage query also exposes a derived bastion without a prior platform listing")
	manager.bind(session, replacement, replacement.get_refuge_core(), wave, fixture)
	var old_queued := true
	for battery in old_batteries:
		old_queued = old_queued and battery.is_queued_for_deletion()
	_check(manager.get_platform_batteries().size() == 12 \
		and replacement.get_node("Platforms").get_child_count() == 12 and old_queued,
		"a fresh run replaces every old battery and derives exactly twelve new emplacements")
	fixture.free()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
