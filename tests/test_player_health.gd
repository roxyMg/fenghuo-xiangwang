extends SceneTree
## Actor health boundaries, one-shot death and developer revival without a new ending.

const PLAYER_SCRIPT = preload("res://scripts/actors/player_controller.gd")
const FOLLOWER_SCRIPT = preload("res://scripts/actors/follower.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var player := PLAYER_SCRIPT.new() as PlayerController
	player.max_health = 60
	player.movement_bounds = Rect2(-1000, -1000, 2000, 2000)
	fixture.add_child(player)
	player.set_physics_process(false)
	var events: Array[Vector2i] = []
	var deaths: Array[int] = []
	player.health_changed.connect(func(current: int, maximum: int):
		events.append(Vector2i(current, maximum)))
	player.died.connect(func(): deaths.append(player.health))
	_check(player.health == 60 and player.max_health == 60 and not player.is_dead,
		"a fresh actor starts with its configured maximum health")
	_check(not player.take_damage(0) and not player.take_damage(-3)
		and player.health == 60 and events.is_empty(),
		"non-positive damage is rejected without health events")
	_check(player.take_damage(13) and player.health == 47 and events == [Vector2i(47, 60)],
		"accepted damage changes the owned health and reports current and maximum")
	_check(not player.set_max_health(0) and not player.set_max_health(10001)
		and player.health == 47 and player.max_health == 60,
		"invalid health settings leave both current and maximum unchanged")
	_check(player.set_max_health(35, false) and player.health == 35 and player.max_health == 35,
		"lowering the cap without refill clamps current health")
	_check(player.set_max_health(80, false) and player.health == 35 and player.max_health == 80,
		"raising the cap without refill preserves existing health")
	_check(player.set_max_health(80) and player.health == 80,
		"the developer refill explicitly restores health to the configured cap")
	_check(player.take_damage(5000) and player.health == 0 and player.is_dead
		and deaths == [0], "lethal damage clamps to zero and emits death once")
	_check(not player.take_damage(1) and deaths == [0],
		"post-death damage cannot emit a second death or lower health below zero")
	_check(not player.attack_at(Vector2(100, 0)) and not player._combat._simulation_enabled,
		"a downed commander cannot fire and its shared weapon is disabled")
	player.velocity = Vector2(40, 40)
	var position_before := player.position
	Input.action_press("move_right")
	player._physics_process(1.0 / 60.0)
	Input.action_release("move_right")
	_check(player.position == position_before and player.velocity == Vector2.ZERO,
		"a downed commander rejects movement input")
	_check(player.set_max_health(100, false) and player.health == 0 and player.is_dead,
		"raising the cap without refill does not revive a downed commander")
	player.set_simulation_enabled(false)
	_check(player.set_max_health(100, true) and player.health == 100 and not player.is_dead
		and not player._combat._simulation_enabled,
		"developer revival preserves the reference viewer's independent simulation freeze")
	player.set_simulation_enabled(true)
	_check(player._combat._simulation_enabled,
		"a revived actor's weapon resumes only after simulation is enabled")
	player.take_damage(100)
	_check(deaths.size() == 2, "a later life can report its own single death")
	var other_player := PLAYER_SCRIPT.new() as PlayerController
	fixture.add_child(other_player)
	other_player.set_physics_process(false)
	_check(other_player.health == 100 and other_player.max_health == 100,
		"a new actor keeps default health rather than carrying a former actor's settings")
	var follower := FOLLOWER_SCRIPT.new() as Follower
	fixture.add_child(follower)
	follower.set_physics_process(false)
	var session := GameSession.new()
	fixture.add_child(session)
	var wave := WaveManager.new()
	fixture.add_child(wave)
	wave.set_physics_process(false)
	follower.bind(other_player, wave, session, 0)
	other_player.position += Vector2(100, 0)
	follower.take_damage(follower.health)
	follower.velocity = Vector2(20, 20)
	var follower_position := follower.position
	follower._physics_process(1.0 / 60.0)
	_check(follower.is_dead and follower.position == follower_position
		and follower.velocity == Vector2.ZERO,
		"a follower inheriting health also respects the downed movement guard")
	fixture.free()
	print("Player health checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
