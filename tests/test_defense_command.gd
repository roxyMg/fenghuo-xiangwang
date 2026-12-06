extends SceneTree
## Upgrade transactions and the single timed focus order must survive real phases.

class FocusTestWave extends WaveManager:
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


func _fixture(initial_materials: int = 24) -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	holder.add_child(level)
	await physics_frame
	await physics_frame
	var session := GameSession.new()
	session.rules = session.rules.duplicate() as SessionRules
	session.rules.initial_materials = initial_materials
	holder.add_child(session)
	var core := level.get_refuge_core()
	core.destroyed.connect(session.report_core_destroyed)
	var wave := FocusTestWave.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, core, holder)
	var manager := BuildManager.new()
	holder.add_child(manager)
	manager.bind(session, level, core, wave, holder)
	for battery in manager.get_platform_batteries():
		battery.set_physics_process(false)
	var command := DefenseCommand.new()
	holder.add_child(command)
	command.set_physics_process(false)
	command.bind(session, level, core, manager, wave)
	return {"holder":holder, "level":level, "core":core, "session":session,
		"wave":wave, "manager":manager, "command":command}


func _enemy(f: Dictionary, position: Vector2) -> RouteEnemy:
	var enemy := RouteEnemy.new()
	f.holder.add_child(enemy)
	enemy.global_position = position
	enemy.set_physics_process(false)
	f.wave.targets.append(enemy)
	return enemy


func _run() -> void:
	await _check_upgrade_transactions()
	await _check_focus_lifecycle()
	print("Defense command checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_upgrade_transactions() -> void:
	var f := await _fixture(12)
	var command: DefenseCommand = f.command
	var battery: PlatformBattery = f.manager.get_platform_batteries()[0]
	var base_range := battery.attack_range
	var base_damage := battery.damage
	var reserve: int = f.session.materials
	_check(battery.upgrade_level == 1 and f.core.upgrade_level == 1
		and not f.core.focus_unlocked and not command.can_prepare_focus(),
		"a new run starts with level-one defenses and no unlocked focus skill")
	_check(command.try_upgrade_platform(battery) and battery.upgrade_level == 2
		and battery.attack_range == base_range + 32.0 and battery.damage == base_damage + 2
		and f.session.materials == reserve - 6,
		"the first real platform purchase spends six materials and increases range and damage")
	reserve = f.session.materials
	_check(not command.try_upgrade_platform(battery) and battery.upgrade_level == 2
		and f.session.materials == reserve and command.get_platform_upgrade_cost(battery) == 10,
		"insufficient materials reject a second upgrade without a charge or partial stat change")
	var foreign := PlatformBattery.new()
	f.holder.add_child(foreign)
	foreign.set_physics_process(false)
	_check(not command.try_upgrade_platform(foreign) and f.session.materials == reserve,
		"a battery from outside the bound run registry cannot consume upgrade materials")
	f.session.set_unlimited_materials(true)
	_check(command.try_upgrade_platform(battery) and battery.upgrade_level == 3
		and battery.attack_range == base_range + 64.0 and battery.damage == base_damage + 4
		and f.session.materials == reserve,
		"development unlimited materials preserve reserves while the final level uses total bonuses")
	_check(not command.try_upgrade_platform(battery)
		and command.get_platform_upgrade_cost(battery) == 0 and f.session.materials == reserve,
		"a maximum-level platform rejects repeated requests without spending")
	battery.configure(f.level.get_platforms()[0], f.level)
	_check(battery.upgrade_level == 3 and battery.attack_range == base_range + 64.0
		and battery.damage == base_damage + 4,
		"reconfiguring a marker retains the level without stacking its upgrade bonuses")
	f.session.start_night()
	var next_battery: PlatformBattery = f.manager.get_platform_batteries()[1]
	_check(not command.try_upgrade_platform(next_battery) and not command.try_upgrade_refuge()
		and next_battery.upgrade_level == 1 and f.core.upgrade_level == 1,
		"night-time purchases are rejected even when funds and the next upgrade are available")
	f.session.report_night_cleared()
	f.session.advance_day()
	f.core.take_damage(17)
	var health_before: int = f.core.health
	_check(command.try_upgrade_refuge() and f.core.upgrade_level == 2
		and f.core.focus_unlocked and f.core.health == health_before,
		"the refuge upgrade unlocks focus without healing its existing damage")
	_check(not command.try_upgrade_refuge() and command.get_refuge_upgrade_cost() == 0,
		"the refuge unlock can be purchased only once")
	command.set_simulation_enabled(false)
	_check(not command.try_upgrade_platform(next_battery) and battery.upgrade_level == 3
		and f.core.upgrade_level == 2,
		"reference inspection prevents purchases and retains upgraded instances")
	f.holder.free()
	await process_frame


func _check_focus_lifecycle() -> void:
	var f := await _fixture()
	var command: DefenseCommand = f.command
	var wave: FocusTestWave = f.wave
	var reserve: int = f.session.materials
	_check(command.try_upgrade_refuge() and f.session.materials == reserve - 10
		and not command.can_prepare_focus(),
		"the real refuge purchase spends ten materials but daytime cannot start its skill")
	f.session.start_night()
	var center := Vector2(900, 700)
	var origin := center - Vector2(160, 0)
	var outside := _enemy(f, origin + Vector2(8, 0))
	var first := _enemy(f, center - Vector2(50, 0))
	var second := _enemy(f, center + Vector2(20, 0))
	var far := _enemy(f, center + Vector2(100, 0))
	var hidden := _enemy(f, center - Vector2(40, 0))
	hidden.hide()
	var dead := _enemy(f, center - Vector2(35, 0))
	dead.take_damage(dead.max_health)
	_check(command.can_prepare_focus() and not command.try_issue_focus(Vector2(INF, 0))
		and not command.try_issue_focus(Vector2(100000, 100000))
		and command.focus_cooldown_left == 0.0,
		"invalid aim coordinates do not consume a ready skill")
	_check(command.try_issue_focus(center) and command.focus_active
		and command.focus_time_left == 8.0 and command.focus_cooldown_left == 30.0
		and command.focus_center == center,
		"a legal night-time order activates one area and starts its duration and cooldown")
	var selected := wave.get_focus_targets(origin, 200.0)
	_check(selected == [first, second] and wave.get_focus_target(origin, 200.0) == first
		and outside not in selected and far not in selected and hidden not in selected
		and dead not in selected and wave.get_focus_target(origin, 80.0) == null,
		"priority candidates are live visible area members within each shooter's actual range")
	selected.clear()
	_check(wave.get_focus_targets(origin, 200.0).size() == 2
		and not command.try_issue_focus(center + Vector2(20, 0)),
		"candidate snapshots are independent and a cooldown blocks replacing the current area")
	command._physics_process(2.0)
	var frozen := Vector2(command.focus_time_left, command.focus_cooldown_left)
	command.set_simulation_enabled(false)
	wave.set_simulation_enabled(false)
	command._physics_process(5.0)
	_check(Vector2(command.focus_time_left, command.focus_cooldown_left) == frozen
		and wave.get_focus_targets(origin, 200.0).is_empty(),
		"H inspection freezes both skill timers and stops focus targeting")
	command.set_simulation_enabled(true)
	wave.set_simulation_enabled(true)
	paused = true
	command._physics_process(5.0)
	paused = false
	_check(Vector2(command.focus_time_left, command.focus_cooldown_left) == frozen
		and wave.get_focus_target(origin, 200.0) == first,
		"tree pause preserves the same remaining order and cooldown until simulation resumes")
	command._physics_process(6.0)
	_check(not command.focus_active and command.focus_time_left == 0.0
		and wave.get_focus_targets(origin, 200.0).is_empty()
		and command.focus_cooldown_left == 22.0,
		"the single duration owner expires the area while keeping the remaining cooldown")
	command._physics_process(22.0)
	_check(command.can_prepare_focus() and command.try_issue_focus(center),
		"after the full cooldown the upgraded refuge can issue another order")
	f.session.report_night_cleared()
	_check(not command.focus_active and command.focus_time_left == 0.0
		and command.focus_cooldown_left == 30.0
		and wave.get_focus_targets(origin, 200.0).is_empty(),
		"dawn clears the order but does not refund its cooldown")
	command._physics_process(5.0)
	f.session.advance_day()
	_check(command.focus_cooldown_left == 25.0 and f.core.upgrade_level == 2,
		"ordinary day transitions retain the refuge level and the normally advancing cooldown")
	command._physics_process(25.0)
	f.session.start_night()
	_check(command.try_issue_focus(center), "a later night reuses the unlocked skill")
	f.core.take_damage(f.core.health)
	var terminal_cooldown := command.focus_cooldown_left
	command._physics_process(50.0)
	_check(f.session.phase == GameSession.Phase.FINISHED and not command.focus_active
		and not command.can_prepare_focus() and command.focus_cooldown_left == terminal_cooldown
		and wave.get_focus_targets(origin, 200.0).is_empty(),
		"core destruction clears targeting and terminal state freezes further skill activity")
	f.holder.free()
	await process_frame
	var fresh := await _fixture()
	_check(fresh.core.upgrade_level == 1 and fresh.command.focus_cooldown_left == 0.0
		and fresh.manager.get_platform_batteries()[0].upgrade_level == 1,
		"a new run has no old upgrade levels, focus area or cooldown")
	fresh.holder.free()
	await process_frame
