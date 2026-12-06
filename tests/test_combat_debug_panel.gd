extends SceneTree
## Real developer controls must write through the current run's owner interfaces.

const PANEL_SCRIPT = preload("res://scripts/dev/combat_debug_panel.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var session := GameSession.new()
	fixture.add_child(session)
	var level := YongchangGraybox.new()
	fixture.add_child(level)
	var core := RefugeCore.new()
	level.add_child(core)
	var routes := Node2D.new()
	routes.name = "Routes"
	level.add_child(routes)
	var path := Path2D.new()
	path.name = "NightOne"
	path.curve = Curve2D.new()
	path.curve.add_point(Vector2(300, 300))
	path.curve.add_point(Vector2(500, 300))
	path.set_meta("kind", "enemy")
	path.set_meta("nights", [1])
	routes.add_child(path)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, fixture)
	var player := PlayerController.new()
	fixture.add_child(player)
	player.set_physics_process(false)
	var panel := PANEL_SCRIPT.new() as CombatDebugPanel
	fixture.add_child(panel)
	panel.bind(session, wave, player)
	_check(not panel.visible and not panel.apply_button.disabled,
		"the developer panel starts hidden while its bound controls are available")
	panel.toggle_visibility()
	_check(panel.visible, "the entry can reveal the optional developer panel")
	panel.toggle_visibility()
	_check(not panel.visible, "hiding the panel also removes its mouse hit region")
	_check(panel.enemy_health_spin.min_value == 1 and panel.enemy_health_spin.max_value == 10000
		and panel.player_health_spin.min_value == 1 and panel.player_health_spin.max_value == 10000,
		"health inputs expose positive bounded tuning ranges")
	_check(panel.enemy_health_spin.value == wave.enemy_max_health
		and panel.player_health_spin.value == player.max_health
		and not panel.unlimited_check.button_pressed,
		"binding immediately reflects the current finite run settings")
	player.take_damage(15)
	_check(panel.current_health_label.text.contains("85 / 100"),
		"the current-health display responds to real player damage")
	panel.enemy_health_spin.value = 41
	panel.player_health_spin.value = 155
	panel.apply_button.pressed.emit()
	_check(wave.enemy_max_health == 41 and player.max_health == 155 and player.health == 155,
		"apply writes both maximum-health settings through their owner interfaces")
	session.start_night()
	wave._physics_process(0.01)
	var first_enemy := wave.get_enemies()[0]
	first_enemy.set_physics_process(false)
	_check(first_enemy.max_health == 41 and first_enemy.health == 41,
		"future spawns receive the selected enemy health")
	first_enemy.take_damage(5)
	player.take_damage(50)
	panel.enemy_health_spin.value = 23
	panel.player_health_spin.value = 88
	panel.apply_button.pressed.emit()
	_check(first_enemy.max_health == 23 and first_enemy.health == 23
		and player.max_health == 88 and player.health == 88,
		"applying during combat adjusts and refills the existing enemy and player")
	wave._physics_process(2.0)
	var future_settings_applied := wave.get_enemies().size() > 1
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)
		future_settings_applied = future_settings_applied and enemy.health == 23
	_check(future_settings_applied, "subsequent enemies share the newly applied health setting")
	panel.unlimited_check.button_pressed = true
	var finite_reserve := session.materials
	_check(session.unlimited_materials and session.try_spend_materials(10000)
		and session.materials == finite_reserve,
		"the developer checkbox enables purchases without mutating the finite material reserve")
	panel.unlimited_check.button_pressed = false
	_check(not session.unlimited_materials and not session.try_spend_materials(10000)
		and session.materials == finite_reserve,
		"disabling unlimited mode restores the unchanged finite reserve")
	panel.damage_button.pressed.emit()
	_check(player.health == 78 and panel.current_health_label.text.contains("78 / 88"),
		"the damage control exercises real player health")
	player.set_max_health(5, true)
	panel.damage_button.pressed.emit()
	_check(player.is_dead and panel.current_health_label.text.contains("倒地")
		and session.phase == GameSession.Phase.NIGHT,
		"developer damage can down the player without introducing a new session ending")
	panel.refill_button.pressed.emit()
	_check(not player.is_dead and player.health == 5 and player.max_health == 5,
		"the refill control revives at the actual current maximum")
	var next_session := GameSession.new()
	fixture.add_child(next_session)
	var next_wave := WaveManager.new()
	fixture.add_child(next_wave)
	next_wave.set_physics_process(false)
	var next_player := PlayerController.new()
	fixture.add_child(next_player)
	next_player.set_physics_process(false)
	panel.bind(next_session, next_wave, next_player)
	var current_display := panel.current_health_label.text
	player.take_damage(1)
	session.set_unlimited_materials(true)
	wave.set_enemy_max_health(999, false)
	_check(panel.current_health_label.text == current_display
		and not panel.unlimited_check.button_pressed and panel.enemy_health_spin.value == 12,
		"rebinding unsubscribes old player, wave and material-mode signals")
	panel.damage_button.pressed.emit()
	_check(next_player.health == 90 and player.health == 4,
		"rebound controls affect only the new run's commander")
	panel.unbind()
	_check(panel.apply_button.disabled and panel.damage_button.disabled
		and panel.refill_button.disabled and panel.unlimited_check.disabled,
		"an unbound panel cannot send stale tuning requests")
	fixture.free()
	print("Combat debug panel checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
