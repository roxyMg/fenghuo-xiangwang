extends SceneTree
## Equipment is one target, snapshots its preset, and resolves its squad only once.

const CARRIER_SCENE = preload("res://scenes/actors/enemies/assault_carrier.tscn")
const WOOD_SCENE = preload("res://scenes/buildings/barricade.tscn")

class DeploymentProvider extends Node:
	var allow_release: bool = false

	func can_release_carrier(_carrier: RouteEnemy, _reason: String) -> bool:
		return allow_release

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _check_snapshot_and_damage()
	await _check_deployment_and_freeze()
	await _check_blocked_deployment()
	await _check_ladder_wood()
	await _check_ladder_gate_and_deployment()
	print("Assault carrier actor checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)


func _fixture(kind: String = "boat") -> Dictionary:
	var fixture := Node2D.new()
	root.add_child(fixture)
	var map := YongchangGraybox.new()
	map.layout_kind = "compact"
	map.map_bounds = Rect2(-512, -512, 1024, 1024)
	fixture.add_child(map)
	var core := RefugeCore.new()
	core.grid_cell = Vector2i(10, 10)
	map.add_child(core)
	var definition := AssaultSquadDefinition.new()
	definition.carrier_kind = kind
	if kind == "ladder":
		definition.max_health = 48
		definition.speed = 56.0
		definition.deploy_duration = 2.0
	var actor := CARRIER_SCENE.instantiate() as AssaultCarrier
	fixture.add_child(actor)
	actor.set_physics_process(false)
	actor.configure_assault(PackedVector2Array([Vector2.ZERO, Vector2(104, 0)]),
		core, definition)
	actor.bind_combat_context(map, null)
	var releases: Array[String] = []
	var deaths: Array[RouteEnemy] = []
	actor.squad_released.connect(func(_actor: RouteEnemy, reason: String):
		releases.append(reason))
	actor.died.connect(func(enemy: RouteEnemy): deaths.append(enemy))
	return {"fixture":fixture, "map":map, "core":core, "definition":definition,
		"actor":actor, "releases":releases, "deaths":deaths}


func _step(actor: AssaultCarrier, duration: float) -> void:
	var left := duration
	while left > 0.00001:
		var tick := minf(0.025, left)
		actor._physics_process(tick)
		left -= tick


func _check_snapshot_and_damage() -> void:
	var f := _fixture()
	var actor: AssaultCarrier = f.actor
	var definition: AssaultSquadDefinition = f.definition
	_check(actor.health == 72 and actor.passenger_count == 6
		and actor.get_child_count() == 0 and actor.allows_water_shots(),
		"a default boat owns one health pool and six visual occupants with no hidden damageable actor nodes")
	definition.passenger_kinds.append("future_enemy")
	var returned := actor.get_passenger_kinds()
	returned.clear()
	_check(actor.passenger_count == 6 and definition.passenger_kinds.size() == 7,
		"a configured carrier snapshots its six IDs and returns independent arrays for future roster changes")
	_check(not actor.take_damage(0) and not actor.take_damage(-1) and actor.health == 72,
		"invalid equipment damage leaves its health and pending squad intact")
	actor.take_damage(4)
	_check(actor.health == 68 and actor.passenger_count == 6 and f.releases.is_empty(),
		"ordinary damage affects only the hull without leaking damage or casualties into passengers")
	actor.take_damage(10000)
	actor.take_damage(10000)
	actor._physics_process(20.0)
	_check(actor.is_dead and actor.attack_phase == "broken" and f.releases == ["destroyed"]
		and f.deaths.is_empty(),
		"destruction emits one atomic squad-resolution event and never the ordinary death signal first")
	_check(not actor.is_queued_for_deletion(),
		"Wave retains ownership of carrier removal until drowning or passenger spawning is committed")
	var before := actor.global_position
	_check(not actor.configure_assault(PackedVector2Array([Vector2.ONE]), f.core, definition)
		and actor.global_position == before and actor.has_released,
		"an invalid reconfiguration cannot clear a consumed release flag or move the broken equipment")
	f.fixture.free()
	await process_frame


func _check_deployment_and_freeze() -> void:
	var f := _fixture()
	var actor: AssaultCarrier = f.actor
	var definition: AssaultSquadDefinition = f.definition
	actor._physics_process(0.5)
	var progress := actor.progress
	var position := actor.global_position
	actor.set_simulation_enabled(false)
	actor.bind_combat_context(f.map, null)
	actor._physics_process(20.0)
	_check(actor.progress == progress and actor.global_position == position
		and f.releases.is_empty(),
		"H-style suspension and map rebinding preserve transport progress and its still-contained squad")
	actor.set_simulation_enabled(true)
	actor._physics_process(20.0)
	_check(actor.attack_phase == "deploying" and actor.progress == actor.route_length
		and f.releases.is_empty(),
		"reaching shore begins a distinct equipment-only deployment instead of spending a large-frame remainder")
	_step(actor, 0.5)
	var deployment := actor.deployment_progress
	actor.set_simulation_enabled(false)
	actor._physics_process(20.0)
	_check(actor.deployment_progress == deployment and f.releases.is_empty(),
		"deployment countdown cannot finish or release passengers while the map is suspended")
	actor.set_simulation_enabled(true)
	_step(actor, 1.2)
	actor._physics_process(20.0)
	_check(actor.attack_phase == "released" and f.releases == ["landed"]
		and f.deaths.is_empty() and f.core.health == f.core.max_health,
		"normal shore deployment signals the six-person handoff once without attacking the core")
	var original_maximum := definition.max_health
	actor.configure_assault(PackedVector2Array([Vector2.ZERO, Vector2(104,0)]),
		f.core, definition)
	actor.set_max_health(37, true)
	_check(actor.health == 37 and actor.max_health == 37 and not actor.has_released
		and definition.max_health == original_maximum and actor.passenger_count == 6,
		"a fresh actor may receive an absolute developer hull override without rewriting its preset or passengers")
	f.fixture.free()
	await process_frame


func _check_blocked_deployment() -> void:
	var f := _fixture()
	var actor: AssaultCarrier = f.actor
	var provider := DeploymentProvider.new()
	f.fixture.add_child(provider)
	actor.bind_combat_context(f.map, provider)
	actor._physics_process(20.0)
	actor._physics_process(1.7)
	_check(actor.attack_phase == "deploying" and not actor.has_released
		and actor.get_combat_status().contains("受阻") and f.releases.is_empty(),
		"a blocked landing retains all six passengers in their still-targetable equipment")
	actor.take_damage(4)
	actor.set_simulation_enabled(false)
	_check(not actor.take_damage(10000) and actor.health == 68
		and not actor.has_released and f.releases.is_empty(),
		"a suspended carrier rejects lethal damage rather than losing its release decision during H")
	provider.allow_release = true
	actor._physics_process(20.0)
	_check(actor.health == 68 and f.releases.is_empty(),
		"blocked equipment remains damageable while H freezes its release retry")
	actor.set_simulation_enabled(true)
	actor._physics_process(0.3)
	_check(f.releases == ["landed"] and actor.has_released,
		"clearing the landing opens exactly one atomic deployment without resetting the squad")
	f.fixture.free()
	await process_frame


func _check_ladder_wood() -> void:
	var f := _fixture("ladder")
	var actor: AssaultCarrier = f.actor
	var definition: AssaultSquadDefinition = f.definition
	actor.configure_assault(PackedVector2Array([Vector2(-64,0),Vector2(192,0)]),
		f.core, definition)
	var manager := BuildManager.new()
	f.fixture.add_child(manager)
	var wood := WOOD_SCENE.instantiate() as Barricade
	f.fixture.add_child(wood)
	wood.global_position = Vector2(32,0)
	manager._buildings.append(wood)
	actor.bind_build_manager(manager)
	var bystander := PlayerController.new()
	f.fixture.add_child(bystander)
	bystander.set_physics_process(false)
	bystander.global_position = Vector2(-15,15)
	await physics_frame
	await physics_frame
	actor._physics_process(1.4)
	_check(actor.global_position.x < 18 and wood.health == 48
		and actor.get_combat_status().contains("破障") and f.releases.is_empty(),
		"a real wooden roadblock stops the carried ladder and starts a tell without exposing passengers")
	_step(actor, 0.2)
	actor.set_simulation_enabled(false)
	actor._physics_process(3.0)
	_check(wood.health == 48,
		"H freezes an in-flight equipment obstacle strike before its first eight-point impact")
	actor.set_simulation_enabled(true)
	_step(actor, 0.2)
	_check(wood.health == 40 and bystander.health == bystander.max_health
		and actor.passenger_count == 6,
		"the ladder team deals one eight-point structure hit, not a nearby soldier hit or a passenger release")
	_step(actor, 1.1)
	_check(wood.health == 32,
		"equipment obstacle attacks retain a one-second cadence instead of applying per-frame damage")
	var held := actor.progress
	wood.take_damage(wood.health)
	await physics_frame
	await physics_frame
	actor._physics_process(0.3)
	_check(actor.progress > held and f.releases.is_empty(),
		"destroying the obstruction frees the same equipment and squad onto its preserved route")
	actor.take_damage(10000)
	_check(f.releases == ["destroyed"] and f.deaths.is_empty()
		and not actor.allows_water_shots(),
		"a broken ladder delegates its six-person release to Wave through the same atomic event")
	f.fixture.free()
	await process_frame


func _check_ladder_gate_and_deployment() -> void:
	var f := _fixture("ladder")
	var actor: AssaultCarrier = f.actor
	var definition: AssaultSquadDefinition = f.definition
	actor.configure_assault(PackedVector2Array([Vector2(-64,0),Vector2(192,0)]),
		f.core, definition)
	var gates := GateManager.new()
	f.fixture.add_child(gates)
	var gate := GateController.new()
	f.fixture.add_child(gate)
	gate.global_position = Vector2(32,0)
	gate.set_open(false)
	gates._gates.append(gate)
	actor.bind_gate_manager(gates)
	await physics_frame
	await physics_frame
	actor._physics_process(2.0)
	_step(actor, 0.4)
	_check(actor.global_position.x < 24 and gate.health == gate.max_health - 8
		and f.releases.is_empty(),
		"a real closed gate receives the same telegraphed eight-point obstacle hit without carrying units through it")
	gate.take_damage(gate.health)
	await physics_frame
	await physics_frame
	actor._physics_process(20.0)
	_step(actor, 1.9)
	_check(actor.attack_phase == "deploying" and f.releases.is_empty(),
		"the two-second ladder setup remains equipment-only after its approach is cleared")
	_step(actor, 0.2)
	actor._physics_process(20.0)
	_check(f.releases == ["climbed"] and f.deaths.is_empty()
		and f.core.health == f.core.max_health,
		"normal ladder completion emits one climb handoff and never a carrier attack on the core")
	f.fixture.free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
	print("PASS " if condition else "FAIL ", message)
