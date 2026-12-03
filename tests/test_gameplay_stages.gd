extends SceneTree
## Integration checks for scouting, durable gates and current-run developer controls.

const MAP_SCENE = preload("res://scenes/dev/yongchang_map_lab.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_unlimited_materials()
	await _check_map_features()
	print("Gameplay stage checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_unlimited_materials() -> void:
	var session := GameSession.new()
	root.add_child(session)
	var reserve := session.materials
	_check(not session.unlimited_materials and not session.try_spend_materials(reserve + 1)
		and session.materials == reserve,
		"a fresh finite session still rejects purchases beyond its reserve")
	session.set_unlimited_materials(true)
	_check(session.try_spend_materials(reserve + 100000) and session.materials == reserve
		and not session.try_spend_materials(0) and not session.try_spend_materials(-1),
		"unlimited materials waive positive charges without accepting invalid amounts")
	session.set_unlimited_materials(false)
	_check(not session.unlimited_materials and session.materials == reserve
		and not session.can_afford_materials(reserve + 1),
		"disabling unlimited materials restores the unchanged finite reserve")
	session.start_night()
	session.set_unlimited_materials(true)
	_check(session.try_spend_materials(100000) and session.materials == reserve,
		"development resources also preserve the finite reserve during an active night")
	session.report_night_cleared()
	var dawn_rejected := not session.try_spend_materials(1)
	session.report_core_destroyed()
	_check(dawn_rejected and not session.try_spend_materials(1),
		"unlimited resources cannot bypass dawn or finished-session spending rules")
	session.reset_run()
	_check(not session.unlimited_materials and session.materials == reserve
		and session.phase == GameSession.Phase.PREPARATION,
		"resetting a run clears development resource mode")
	session.free()


func _check_map_features() -> void:
	var lab := MAP_SCENE.instantiate() as Node2D
	root.add_child(lab)
	current_scene = lab
	await process_frame
	await process_frame
	var session: GameSession = lab.session
	var wave: WaveManager = lab.wave
	var manager: BuildManager = lab.build_manager
	var intel: ScoutIntel = lab.scout_intel
	var gates: GateManager = lab.gate_manager
	var panel: CombatDebugPanel = lab.combat_debug_panel
	wave.set_physics_process(false)
	for battery in manager.get_platform_batteries():
		battery.set_physics_process(false)
	for follower in lab.followers:
		follower.set_simulation_enabled(false)
	var all_open := gates.get_gates().size() == 5
	for gate in gates.get_gates():
		all_open = all_open and gate.is_open and gate.health == gate.max_health
	_check(all_open and not session.unlimited_materials and not lab.developer_route_preview
		and not panel.visible,
		"F5 starts with five healthy open gates and development overrides switched off")
	panel.show()
	panel.player_health_spin.get_line_edit().grab_focus()
	var camera_position: Vector2 = lab.camera.position
	var player_position: Vector2 = lab.player.position
	Input.action_press("ui_right")
	Input.action_press("move_right")
	lab._process(0.25)
	lab.player._physics_process(0.25)
	Input.action_release("ui_right")
	Input.action_release("move_right")
	_check(lab.camera.position == camera_position and lab.player.position == player_position,
		"editing health numbers suppresses camera and commander movement polling")
	panel.player_health_spin.get_line_edit().release_focus()
	panel.hide()
	var coastal := lab.level.get_route("CoastalRaid") as Path2D
	lab.route_check.button_pressed = true
	_check(not lab.can_display_route(coastal) and intel.get_revealed_route_ids().is_empty()
		and lab.night_preview.disabled,
		"opening the normal route overlay cannot reveal an unscouted attack plan")
	lab.set_developer_route_preview(true)
	lab.night_preview.select(5)
	lab.night_preview.item_selected.emit(5)
	_check(lab.can_display_route(lab.level.get_route("SouthAssault"))
		and session.day == 1 and session.materials == 12 and wave.pending_count == 0,
		"development route inspection may review a future night without starting it")
	lab.set_developer_route_preview(false)
	_check(lab.night_preview.selected == 0 and lab.preview_night == session.day
		and lab.night_preview.disabled and not lab.can_display_route(coastal),
		"closing development inspection restores actual-day scouting restrictions")
	panel.unlimited_check.button_pressed = true
	var reserve := session.materials
	var chain_ok := true
	for cell in [Vector2i(9, 8), Vector2i(13, 9), Vector2i(18, 9),
			Vector2i(22, 12), Vector2i(25, 16)]:
		chain_ok = manager.try_place(cell, "signal") and chain_ok
	_check(chain_ok and intel.get_revealed_route_ids().is_empty()
		and not lab.can_display_route(coastal),
		"ordinary relays may extend the network but cannot replace a forward scout")
	var outpost_cell := Vector2i(29, 19)
	var outpost_placed := manager.try_place(outpost_cell, "outpost")
	_check(outpost_placed and session.unlimited_materials and session.materials == reserve
		and manager.get_buildings().size() == 6,
		"the developer switch enables purchases beyond the reserve without deducting it")
	var before_rejected := manager.get_buildings().size()
	_check(not manager.try_place(outpost_cell, "arrow")
		and not manager.try_place(Vector2i(-999, -999), "signal")
		and session.materials == reserve and manager.get_buildings().size() == before_rejected,
		"unlimited construction still rejects occupied cells and invalid map ground")
	var outpost: DefenseBuilding = manager.get_buildings()[-1]
	_check(outpost.tower_kind == "outpost" and outpost.is_connected
		and intel.get_revealed_route_ids() == ["CoastalRaid"] and lab.can_display_route(coastal),
		"a purchased connected front-line outpost unlocks the actual first-night route")
	manager.get_buildings()[0].take_damage(100000)
	_check(not outpost.is_connected and intel.get_revealed_route_ids().is_empty()
		and not lab.can_display_route(coastal),
		"breaking the upstream signal chain withdraws the live route intelligence")
	_check(manager.try_place(Vector2i(9, 8), "signal") and outpost.is_connected
		and lab.can_display_route(coastal),
		"a replacement relay restores the same forward outpost's route report")
	var outpost_id := outpost.get_instance_id()
	var east := gates.get_gate("GateEastOuter")
	var gate_id := east.get_instance_id()
	lab.reference_check.button_pressed = true
	_check(intel.get_revealed_route_ids().is_empty()
		and not lab.can_display_route(lab.level.get_route("CoastalRaid")),
		"historical reference mode cannot leak unscouted gameplay route overlays")
	lab.reference_check.button_pressed = false
	_check(gates.get_gate("GateEastOuter").get_instance_id() == gate_id
		and outpost.get_instance_id() == outpost_id and outpost.is_connected
		and lab.can_display_route(lab.level.get_route("CoastalRaid")),
		"returning from H preserves gate and outpost instances and restores valid intelligence")
	panel.enemy_health_spin.value = 40
	panel.player_health_spin.value = 75
	panel.apply_button.pressed.emit()
	_check(wave.enemy_max_health == 40 and lab.player.max_health == 75 and lab.player.health == 75,
		"the development panel applies player health and future-enemy health settings")
	# Configure the third day through public session methods; do not change shared rules.
	for _day in range(2):
		session.start_night()
		session.report_night_cleared()
		session.advance_day()
	session.start_night()
	var before_night_rejection := session.materials
	_check(not manager.try_place(Vector2i(10, 8), "signal")
		and session.materials == before_night_rejection,
		"unlimited development materials do not enable permanent building at night")
	all_open = true
	for gate in gates.get_gates():
		all_open = all_open and gate.is_open
	_check(all_open, "a quiet night starts with gates open until an actual approach triggers them")
	wave._physics_process(0.01)
	var enemy: RouteEnemy = wave.get_enemies()[0]
	enemy.set_physics_process(false)
	_check(enemy.max_health == 40 and enemy.health == 40,
		"a newly spawned formal-route enemy receives the panel's health setting")
	var core_health: int = lab.refuge_core.health
	enemy._physics_process(100.0)
	_check(not east.is_open and enemy.global_position.y > east.global_position.y
		and not enemy.has_reached_endpoint and lab.refuge_core.health == core_health,
		"a real assault route first closes and stops outside the barbican outer gate")
	_check(gates.get_gate("GateEast").is_open,
		"the distant inner east gate remains open while the assault is blocked outside the barbican")
	var original_gate_health := east.health
	enemy._physics_process(1.1)
	var swordsman := enemy as SwordRaider
	_check(swordsman != null and swordsman.is_winding_up
		and east.health == original_gate_health and lab.refuge_core.health == core_health,
		"the new swordsman telegraphs its first gate strike without immediate gate or core damage")
	if swordsman != null:
		enemy._physics_process(swordsman.melee_windup + 0.01)
	_check(east.health < original_gate_health and lab.refuge_core.health == core_health,
		"the blocked enemy attacks gate durability instead of damaging the protected core")
	_check(gates.get_gate("GateNorth").is_open and gates.get_gate("GateSouth").is_open
		and gates.get_gate("GateWest").is_open,
		"an east-gate assault does not close remote unattacked land gates")
	panel.enemy_health_spin.value = 64
	panel.player_health_spin.value = 90
	panel.apply_button.pressed.emit()
	_check(enemy.max_health == 64 and enemy.health == 64
		and lab.player.max_health == 90 and lab.player.health == 90,
		"health controls also refill existing enemies and the current player")
	wave._physics_process(2.0)
	var next_enemy: RouteEnemy = wave.get_enemies()[-1]
	next_enemy.set_physics_process(false)
	_check(next_enemy != enemy and next_enemy.max_health == 64 and next_enemy.health == 64,
		"subsequent wave members retain the updated enemy health setting")
	var damaged_gate_health := east.health
	session.report_night_cleared()
	session.advance_day()
	_check(east.is_open and east.health == damaged_gate_health,
		"daylight reopens a surviving gate without silently repairing its durability")
	lab.refuge_core.take_damage(100000)
	_check(session.phase == GameSession.Phase.FINISHED
		and not manager.try_place(Vector2i(10, 8), "signal")
		and not session.try_spend_materials(1),
		"the finished run rejects purchases despite an active unlimited-resource switch")
	lab._on_restart_requested()
	await process_frame
	await process_frame
	await process_frame
	var fresh: Node2D = current_scene
	var fresh_gates_full: bool = fresh.gate_manager.get_gates().size() == 5
	for gate in fresh.gate_manager.get_gates():
		fresh_gates_full = fresh_gates_full and gate.is_open and gate.health == gate.max_health
	_check(fresh_gates_full and fresh.gate_manager.get_gate("GateEastOuter").get_instance_id() != gate_id
		and fresh.session.day == 1 and fresh.session.materials == 12
		and not fresh.session.unlimited_materials and not fresh.developer_route_preview
		and fresh.build_manager.get_buildings().is_empty()
		and fresh.scout_intel.get_revealed_route_ids().is_empty()
		and fresh.wave.enemy_max_health == 12 and fresh.player.max_health == 100
		and fresh.player.health == 100 and not fresh.combat_debug_panel.visible,
		"restart recreates gates and clears scouting, health and developer-mode overrides")
	fresh.free()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
