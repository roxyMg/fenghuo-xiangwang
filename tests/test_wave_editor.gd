extends SceneTree
## Edit controls own a draft; only Apply may replace the run's accepted schedule.

var checks: int = 0
var failures: int = 0
var _created_files: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
	print("PASS " if value else "FAIL ", message)


func _rows(editor, night: int) -> Array:
	for entry in editor.get_draft_profile()["nights"]:
		if int(entry["night"]) == night:
			return entry["rows"]
	return []


func _choose(option: OptionButton, id: String) -> bool:
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == id:
			option.select(index)
			option.item_selected.emit(index)
			return true
	return false


func _select_row(editor, index: int) -> void:
	editor.row_list.select(index)
	editor.row_list.item_selected.emit(index)


func _select_night(editor, night: int) -> void:
	editor.night_select.select(night - 1)
	editor.night_select.item_selected.emit(night - 1)


func _run() -> void:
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
	var editor = load("res://scripts/dev/wave_editor_panel.gd").new()
	holder.add_child(editor)
	editor.bind(session, wave)
	editor.open_editor()
	await process_frame
	await process_frame
	_check(editor.visible and not editor.apply_button.disabled
		and session.phase == GameSession.Phase.PREPARATION and wave.pending_count == 0,
		"opening the wave editor exposes a daytime draft without starting or advancing combat")
	var profile: Dictionary = wave.export_wave_profile()
	profile.nights[0].rows = []
	_check(editor.set_draft_profile(profile) and editor.row_list.item_count == 0
		and wave.get_night_enemy_composition(1).total == 3,
		"clearing a draft night does not change the actual accepted default wave")
	editor.add_button.pressed.emit()
	_choose(editor.kind_select, "archer")
	_choose(editor.route_select, "EastAssault")
	editor.count_spin.value = 2
	editor.interval_spin.value = 0.5
	editor.delay_spin.value = 0.25
	if _rows(editor, 1).is_empty():
		_check(false, "the Add action must create a selectable draft batch")
		await _finish(holder)
		return
	var first: Dictionary = _rows(editor, 1)[0]
	_check(first.kind == "archer" and first.route_id == "EastAssault" and first.count == 2
		and is_equal_approx(float(first.interval), 0.5) and is_equal_approx(float(first.delay), 0.25)
		and wave.get_night_enemy_composition(1).total == 3,
		"the actual kind, route and numeric controls edit the selected draft row while runtime remains untouched")
	editor.add_button.pressed.emit()
	_choose(editor.kind_select, "matchlock_gunner")
	_choose(editor.route_select, "EastProbe")
	editor.count_spin.value = 1
	editor.delay_spin.value = 0.75
	_check(_rows(editor, 1).size() == 2 and _rows(editor, 1)[1].kind == "matchlock_gunner"
		and _rows(editor, 1)[1].route_id == "EastProbe",
		"adding another row gives the following enemy batch its independent kind and route")
	editor.up_button.pressed.emit()
	var moved_up: bool = _rows(editor, 1)[0].kind == "matchlock_gunner"
	editor.down_button.pressed.emit()
	_check(moved_up and _rows(editor, 1)[0].kind == "archer"
		and _rows(editor, 1)[1].kind == "matchlock_gunner",
		"the visible Up and Down actions reorder actual draft batches without sorting by enemy type")
	editor.duplicate_button.pressed.emit()
	var duplicated: bool = _rows(editor, 1).size() == 3
	editor.delete_button.pressed.emit()
	_check(duplicated and _rows(editor, 1).size() == 2
		and _rows(editor, 1)[0].count == 2,
		"duplicate and delete actions operate on the selected batch and preserve the other batch")
	var first_night: Array = _rows(editor, 1)
	_select_night(editor, 2)
	var second_count := _rows(editor, 2).size()
	editor.add_button.pressed.emit()
	_select_night(editor, 1)
	_check(_rows(editor, 1) == first_night and _rows(editor, 2).size() == second_count + 1,
		"switching night tabs retains independent unsaved draft changes for both nights")
	_check(editor.apply_draft() and wave.get_night_enemy_composition(1).total == 3
		and wave.get_night_enemy_composition(2).total == 7
		and wave.get_night_schedule(1)[0].kind == "archer",
		"Apply commits the complete validated multi-night draft through the actual wave owner")
	_select_row(editor, 0)
	editor.count_spin.value = 4
	var suffix := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var path := "user://wave_editor_test_%s.json" % suffix
	_created_files.append(path)
	var saved: bool = editor.save_profile(path)
	_check(saved and FileAccess.file_exists(path)
		and JSON.parse_string(FileAccess.get_file_as_string(path)) is Dictionary
		and wave.get_night_enemy_composition(1).total == 3,
		"saving serializes the changed valid draft without applying it or overwriting any default profile")
	var saved_draft: Dictionary = editor.get_draft_profile()
	editor.count_spin.value = 9
	_check(editor.load_profile(path) and editor.get_draft_profile() == saved_draft
		and wave.get_night_enemy_composition(1).total == 3,
		"loading the saved JSON restores its draft only and leaves the live accepted schedule unchanged")
	var malformed_path := "user://wave_editor_invalid_%s.json" % suffix
	_created_files.append(malformed_path)
	var malformed := FileAccess.open(malformed_path, FileAccess.WRITE)
	if malformed != null:
		malformed.store_string("{\"version\":")
		malformed.close()
	var before: Dictionary = editor.get_draft_profile()
	var accepted_profile: Dictionary = wave.export_wave_profile()
	var bad_schema: Dictionary = before.duplicate(true)
	bad_schema.version = 2
	_check(not editor.load_profile(malformed_path) and not editor.set_draft_profile(bad_schema)
		and editor.get_draft_profile() == before and wave.export_wave_profile() == accepted_profile,
		"invalid JSON and unsupported versions preserve both the working draft and accepted runtime configuration")
	var missing_dir := "user://wave_editor_missing_%s/profile.json" % suffix
	_check(not editor.save_profile(missing_dir) and not editor.load_profile(missing_dir)
		and editor.get_draft_profile() == before and wave.export_wave_profile() == accepted_profile
		and not editor.status_label.text.is_empty(),
		"file read or write failure reports a result without clearing the current draft or accepted schedule")
	editor.reset_button.pressed.emit()
	var reset_rows: Array = _rows(editor, 1)
	var reset_total := 0
	for row in reset_rows:
		reset_total += int(row.count)
	_check(reset_total == 3 and wave.export_wave_profile() == accepted_profile
		and editor.load_profile(path),
		"restoring a night's default is a draft operation and the saved alternative remains reloadable")
	session.start_night()
	var pending := wave.pending_count
	_check(editor.apply_button.disabled and not editor.apply_draft()
		and pending == 3 and wave.pending_count == pending
		and wave.export_wave_profile() == accepted_profile,
		"once a night begins the editor cannot apply a draft or rewrite its accepted three-enemy snapshot")
	var closing_draft: Dictionary = editor.get_draft_profile()
	editor.close_editor()
	editor.open_editor()
	_check(editor.visible and editor.get_draft_profile() == closing_draft
		and session.phase == GameSession.Phase.NIGHT and not paused,
		"closing and reopening the standalone panel preserves its draft without inventing another session or global pause")
	await _finish(holder)


func _finish(holder: Node) -> void:
	holder.free()
	await process_frame
	for created in _created_files:
		if FileAccess.file_exists(created):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(created))
	print("Wave editor checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)
