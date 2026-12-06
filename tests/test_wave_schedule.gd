extends SceneTree
## Configured rows must become the actual night queue, not a preview-only budget.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _fixture() -> Dictionary:
	var holder := Node2D.new()
	root.add_child(holder)
	var level := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	holder.add_child(level)
	await physics_frame
	await physics_frame
	var session := GameSession.new()
	holder.add_child(session)
	var wave := WaveManager.new()
	holder.add_child(wave)
	wave.set_physics_process(false)
	wave.bind(session, level, level.get_refuge_core(), holder)
	return {"holder":holder, "level":level, "session":session, "wave":wave}


func _row(kind: String, route: String = "EastAssault", count: int = 1,
		interval: float = 0.5, delay: float = 0.0) -> Dictionary:
	return {"kind":kind, "route_id":route, "count":count, "interval":interval, "delay":delay}


func _step(wave: WaveManager, delta: float) -> void:
	wave._physics_process(delta)
	for enemy in wave.get_enemies():
		enemy.set_physics_process(false)


func _run() -> void:
	await _check_defaults_and_schema()
	await _check_actual_order_and_timing()
	await _check_carriers_and_empty_night()
	await _check_packaged_profile()
	print("Wave schedule checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check_packaged_profile() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	var profile: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/waves/default_wave_profile.json"))
	_check(wave.apply_wave_profile(profile, true),
		"the saved five-night JSON validates against real enabled routes and registered enemies")
	var accepted := wave.export_wave_profile()
	var totals: Array[int] = []
	for night in range(1, 6):
		totals.append(wave.get_night_enemy_composition(night).total)
	_check(totals == [11, 14, 30, 60, 80],
		"packaged schedules count all infantry and six-person boat and ladder groups")
	var rows := wave.get_default_night_schedule(1)
	rows.clear()
	_check(wave.set_night_schedule(1, []) and wave.reset_night_schedule(1)
		and wave.export_wave_profile() == accepted,
		"default snapshots are isolated and resetting a night restores the packaged settings")
	_check(not wave.apply_wave_profile({}, true) and wave.export_wave_profile() == accepted
		and wave.get_default_night_schedule(1) == wave.get_night_schedule(1),
		"invalid replacement defaults leave both the current schedule and reset baseline intact")
	f.session.start_night()
	_step(wave, 0.0)
	_check(wave.living_count == 1 and wave.pending_count == 10,
		"the saved first batch starts the actual eleven-enemy night immediately")
	_step(wave, 1.49)
	_check(wave.living_count == 1, "the saved 1.5-second batch interval is respected")
	_step(wave, 0.02)
	_check(wave.living_count == 2 and wave.pending_count == 9,
		"the second enemy spawns only after the saved interval")
	f.holder.free()
	await process_frame


func _check_defaults_and_schema() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	var totals: Array[int] = []
	for night in range(1, 6):
		totals.append(wave.get_night_enemy_composition(night).total)
	_check(totals == [3, 6, 4, 8, 12],
		"adding schedule tools preserves the original five-night personnel budgets")
	var profile: Dictionary = wave.export_wave_profile()
	for night in range(1, 6):
		wave.get_night_schedule(night)
		wave.get_night_route_ids(night)
	_check(f.session.phase == GameSession.Phase.PREPARATION
		and wave.pending_count == 0 and wave.living_count == 0,
		"reading all editable schedules and route previews never starts a night or spawns actors")
	var route_ids: Array[String] = []
	for option in wave.get_spawn_route_options("archer"):
		route_ids.append(option.id)
	route_ids.sort()
	_check(route_ids == ["CoastalRaid", "EastAssault", "EastProbe", "SouthAssault"],
		"the editor exposes the four enabled attack routes and never restores removed or side-fire routes")
	var group_sizes: Dictionary = {}
	for option in wave.get_spawn_kind_options():
		group_sizes[option.id] = option.group_size
	_check(group_sizes.get("boat", 0) == 6 and group_sizes.get("ladder", 0) == 6
		and group_sizes.get("archer", 0) == 1 and group_sizes.get("matchlock_gunner", 0) == 1,
		"editable kinds distinguish individual ranged enemies from six-person transport groups")
	var copy: Dictionary = wave.export_wave_profile()
	copy.nights[0].rows.clear()
	_check(wave.export_wave_profile() == profile,
		"a returned profile is a deep snapshot and cannot silently change live configuration")
	var invalid_rows: Array = []
	for alteration in [{"kind":"missing_kind"}, {"route_id":"WallApproachSouthTarget"},
			{"route_id":"NorthAssault"}, {"count":0}, {"count":101}, {"count":1.5},
			{"interval":0.0}, {"interval":NAN}, {"delay":-1.0}, {"delay":121.0}]:
		var row := _row("sword_raider")
		row.merge(alteration, true)
		invalid_rows.append(row)
	var atomic_rows := true
	for row in invalid_rows:
		var candidate: Array[Dictionary] = [row]
		atomic_rows = atomic_rows and not wave.set_night_schedule(1, candidate) \
			and wave.export_wave_profile() == profile
	var too_many: Array[Dictionary] = [_row("archer", "EastAssault", 100),
		_row("archer", "EastAssault", 100), _row("archer", "EastAssault", 100),
		_row("archer", "EastAssault", 100)]
	atomic_rows = atomic_rows and not wave.set_night_schedule(1, too_many) \
		and wave.export_wave_profile() == profile
	_check(atomic_rows,
		"invalid kinds, routes, counts, timing and excessive budgets reject their whole edit without mutation")
	var invalid_profiles: Array[Dictionary] = [{}, {"version":2, "nights":profile.nights},
		{"version":1, "nights":[]}, {"version":1, "nights":[profile.nights[0], profile.nights[0]]}]
	var atomic_profiles := true
	for candidate in invalid_profiles:
		atomic_profiles = atomic_profiles and not wave.apply_wave_profile(candidate) \
			and wave.export_wave_profile() == profile
	_check(atomic_profiles and not wave.get_schedule_error().is_empty(),
		"invalid or incomplete profile versions fail atomically and expose a useful validation error")
	var decoded = JSON.parse_string(JSON.stringify(profile))
	var roundtrip_accepted: bool = decoded is Dictionary and wave.apply_wave_profile(decoded)
	wave.set_simulation_enabled(false)
	var frozen_profile: Dictionary = wave.export_wave_profile()
	var replacement: Array[Dictionary] = [_row("archer")]
	_check(not wave.set_night_schedule(1, replacement)
		and wave.export_wave_profile() == frozen_profile,
		"reference suspension rejects configuration changes without replacing the previous profile")
	wave.set_simulation_enabled(true)
	f.session.start_night()
	_step(wave, 0.0)
	var first_matches := wave.living_count == 1
	if first_matches:
		first_matches = wave.get_enemies()[0].get("enemy_kind") == profile.nights[0].rows[0].kind \
			and wave.get_enemies()[0].route_id == profile.nights[0].rows[0].route_id
	_step(wave, 1.39)
	var held_default_interval := wave.living_count == 1
	_step(wave, 0.02)
	_check(roundtrip_accepted and wave.get_night_enemy_composition(5).total == 12
		and first_matches and held_default_interval and wave.living_count == 2
		and wave.get_enemies()[1].get("enemy_kind") == profile.nights[0].rows[1].kind
		and wave.get_enemies()[1].route_id == profile.nights[0].rows[1].route_id,
		"default JSON round-trip preserves actual kind, route order, immediate first spawn and the 1.4-second interval")
	f.holder.free()
	await process_frame
	f = await _fixture()
	wave = f.wave
	wave.enemies_per_route = 1
	var expected: int = wave.get_night_enemy_composition(1).total
	f.session.start_night()
	_step(wave, 100.0)
	_check(expected == 1 and wave.living_count == expected and wave.carrier_living_count == 0,
		"without an override the legacy enemies-per-route tuning still controls a genuinely smaller wave")
	f.holder.free()
	await process_frame


func _check_actual_order_and_timing() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	var rows: Array[Dictionary] = [_row("archer", "EastAssault", 2, 0.5, 0.25),
		_row("matchlock_gunner", "EastProbe", 1, 0.2, 0.75)]
	_check(wave.set_night_schedule(1, rows)
		and wave.get_night_enemy_composition(1).total == 3
		and wave.get_night_enemy_composition(1).foot == 3,
		"a daytime configuration replaces the selected night's actual personnel budget")
	rows[0].count = 99
	_check(wave.get_night_enemy_composition(1).total == 3,
		"mutating the caller's original rows cannot alter the accepted queue configuration")
	f.session.start_night()
	var pending := wave.pending_count
	var replacement: Array[Dictionary] = [_row("spearman")]
	_check(pending == 3 and not wave.set_night_schedule(1, replacement)
		and wave.pending_count == pending,
		"starting the real night freezes its accepted spawn snapshot against further edits")
	_step(wave, 0.24)
	_check(wave.living_count == 0 and wave.pending_count == 3,
		"the configured first-batch delay prevents an immediate enemy spawn")
	_step(wave, 0.02)
	_check(wave.living_count == 1 and wave.get_enemies()[0].get("enemy_kind") == "archer"
		and wave.get_enemies()[0].route_id == "EastAssault",
		"the first real spawn uses the configured archer and selected route even outside its old night metadata")
	_step(wave, 0.48)
	_check(wave.living_count == 1, "the batch's half-second interval is observed between its two archers")
	_step(wave, 0.02)
	_check(wave.living_count == 2 and wave.archer_living_count == 2,
		"the second interval completes exactly one additional configured enemy")
	wave.set_simulation_enabled(false)
	_step(wave, 100.0)
	_check(wave.living_count == 2 and wave.pending_count == 1,
		"H-style suspension consumes neither the remaining row delay nor its queued enemy")
	wave.set_simulation_enabled(true)
	_step(wave, 0.73)
	_check(wave.living_count == 2, "the next row waits its own batch delay after the preceding final spawn")
	_step(wave, 0.02)
	_check(wave.living_count == 3 and wave.pending_count == 0
		and wave.get_enemies()[2].get("enemy_kind") == "matchlock_gunner"
		and wave.get_enemies()[2].route_id == "EastProbe",
		"the final real spawn retains configured row order, count and independent route")
	for enemy in wave.get_enemies():
		enemy.take_damage(10000)
	_check(f.session.phase == GameSession.Phase.DAWN,
		"the edited night clears only after its real queue and surviving actors are both exhausted")
	f.holder.free()
	await process_frame
	f = await _fixture()
	wave = f.wave
	var reordered: Array[Dictionary] = [_row("spearman"), _row("sword_raider")]
	wave.set_night_schedule(1, reordered)
	f.session.start_night()
	_step(wave, 100.0)
	_check(wave.get_enemies().size() == 2 and wave.get_enemies()[0].get("enemy_kind") == "spearman"
		and wave.get_enemies()[1].get("enemy_kind") == "sword_raider",
		"reordering rows changes the actual creation order instead of sorting enemies back by kind")
	f.holder.free()
	await process_frame


func _check_carriers_and_empty_night() -> void:
	var f := await _fixture()
	var wave: WaveManager = f.wave
	var rows: Array[Dictionary] = [_row("boat", "auto", 2), _row("ladder", "auto", 1),
		_row("spearman", "SouthAssault", 1)]
	var accepted := wave.set_night_schedule(1, rows)
	var composition := wave.get_night_enemy_composition(1)
	_check(accepted and composition.total == 19 and composition.carried == 18
		and composition.foot == 1 and composition.boat_groups == 2 and composition.ladder_groups == 1,
		"two boats and a ladder mean eighteen protected people plus one foot soldier, not four people")
	f.session.start_night()
	_check(wave.pending_count == 4 and wave.passenger_pending_count == 18 and wave.living_count == 0,
		"the accepted transport schedule queues four targets without spawning hidden passenger actors")
	_step(wave, 100.0)
	_check(wave.living_count == 4 and wave.carrier_living_count == 3
		and wave.passenger_pending_count == 18 and wave.spearman_living_count == 1,
		"configured transport counts create the actual equipment targets and one real independent infantry")
	var boats: Array[AssaultCarrier] = []
	for carrier in wave.get_carriers():
		if carrier.carrier_kind == "boat":
			boats.append(carrier)
	_check(boats.size() == 2 and boats[0].route_id != boats[1].route_id,
		"successive configured boat groups keep the original alternating complete route branches")
	if not boats.is_empty():
		boats[0].take_damage(10000)
	_check(wave.drowned_count == 6 and wave.living_count == 3
		and wave.passenger_pending_count == 12 and f.session.phase == GameSession.Phase.NIGHT,
		"sinking a configured boat resolves only its own six crew without duplicate passengers or premature dawn")
	f.holder.free()
	await process_frame
	f = await _fixture()
	wave = f.wave
	var no_rows: Array[Dictionary] = []
	_check(wave.set_night_schedule(1, no_rows) and wave.get_night_enemy_composition(1).total == 0,
		"an intentionally empty night is a valid zero-person configuration")
	f.session.start_night()
	_step(wave, 0.01)
	_check(wave.living_count == 0 and wave.pending_count == 0
		and f.session.phase == GameSession.Phase.DAWN,
		"an empty edited night reaches the real clear condition rather than remaining stuck forever")
	f.holder.free()
	await process_frame
