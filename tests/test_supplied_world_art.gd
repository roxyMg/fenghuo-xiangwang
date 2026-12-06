extends SceneTree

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
	create_timer(40.0).timeout.connect(func() -> void:
		push_error("World art checks timed out")
		quit(1))
	var map := load("res://scenes/levels/yongchang_compact_graybox.tscn").instantiate() as YongchangGraybox
	root.add_child(map)
	var fields := map.get_node("ConfirmedMapArt/SuppliedFields")
	var art := fields.get_parent()
	_check(fields.get_index() > art.get_node("RoadsAndBridges").get_index()
		and fields.get_index() < art.get_node("Buildings").get_index(), "new crops remain behind painted houses and walls")
	var safe := fields.get_child_count() > 0
	var salt_count := 0
	for sprite in fields.get_children():
		var salt: bool = sprite.get_meta("kind") == "salt_pan"
		salt_count += int(salt)
		safe = safe and map.terrain_at(sprite.get_meta("cell")) == ("water" if salt else "field")
	_check(safe and salt_count > 0, "rice and salt art use existing matching terrain without covering roads or bridges")
	var count := fields.get_child_count()
	SceneryArt.apply(map)
	_check(fields.get_child_count() == count, "reapplying static scenery creates no duplicate crop layer")
	var dock := map.get_node("Landscape/EstuaryDock") as Node2D
	var footprint: Rect2 = dock.get_meta("footprint")
	_check(dock.get_node("DockArt").global_position == map.to_global(footprint.get_center() + Vector2(0, 16)),
		"the estuary dock moves south half a cell visually while its footprint stays authored")
	_check(not map.get_node("Landscape/EstuaryReeds01").visible
		and map.get_node("Landscape/EstuaryReeds02").visible
		and map.get_node("Landscape/EstuaryNet01").visible,
		"only the circled estuary reeds are removed")
	var civilian := Villager.new()
	map.add_child(civilian)
	_check(civilian.get("_unit_visual").has_art(), "the real civilian uses supplied animation art")
	for kind in ["boat", "ladder"]:
		var carrier := AssaultCarrier.new()
		map.add_child(carrier)
		carrier.set_physics_process(false)
		var definition := AssaultSquadDefinition.new()
		definition.carrier_kind = kind
		carrier.configure_assault(PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]), map.get_refuge_core(), definition)
		_check(not carrier.get_visual_art_key().is_empty() and carrier.passenger_count == 6,
			kind + " uses the supplied group while keeping six protected passengers")
		if kind == "ladder":
			var span := carrier.make_deployed_ladder(PackedVector2Array([Vector2.ZERO, Vector2(100, 0)]))
			_check(span != null and span.texture.resource_path.ends_with("deployed_ladder.png"),
				"wall deployment uses the independent supplied wooden ladder")
			span.free()
	map.free()
	await process_frame
	print("Supplied world art checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)
