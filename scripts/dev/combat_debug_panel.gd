class_name CombatDebugPanel
extends PanelContainer
## Optional current-run tuning controls. This panel owns no game or economy state.

signal route_preview_toggled(enabled: bool)

var enemy_health_spin: SpinBox
var player_health_spin: SpinBox
var apply_button: Button
var unlimited_check: CheckBox
var current_health_label: Label
var result_label: Label
var damage_button: Button
var refill_button: Button
var route_preview_check: CheckBox

var _session: GameSession
var _wave: WaveManager
var _player: PlayerController
var _is_built: bool = false
var _observed_player_maximum: int = 0


func _ready() -> void:
	_build_controls()
	hide()


## Bind the current run. Missing tuning interfaces disable controls with an explanation.
func bind(session: GameSession, wave: WaveManager, player: PlayerController) -> void:
	unbind()
	_build_controls()
	_session = session
	_wave = wave
	_player = player
	_observed_player_maximum = 0
	var supported := (
		is_instance_valid(session) and is_instance_valid(wave) and is_instance_valid(player)
		and session.has_method("set_unlimited_materials")
		and session.has_signal("materials_mode_changed")
		and wave.has_method("set_enemy_max_health")
		and wave.has_signal("enemy_health_setting_changed")
	)
	_set_controls_enabled(supported)
	if not supported:
		result_label.text = "当前场景未接入开发参数接口。"
		return
	_session.connect("materials_mode_changed", _on_materials_mode_changed)
	_wave.connect("enemy_health_setting_changed", _on_enemy_health_setting_changed)
	_player.health_changed.connect(_on_player_health_changed)
	enemy_health_spin.set_value_no_signal(int(_wave.get("enemy_max_health")))
	player_health_spin.set_value_no_signal(_player.max_health)
	_on_materials_mode_changed(bool(_session.get("unlimited_materials")))
	_on_player_health_changed(_player.health, _player.max_health)
	result_label.text = "应用后补满当前玩家及存活敌人，并影响后续出兵。"


## Drop subscriptions before replacing the run; this never changes the bound state.
func unbind() -> void:
	if is_instance_valid(_session) and _session.has_signal("materials_mode_changed") \
			and _session.is_connected("materials_mode_changed", _on_materials_mode_changed):
		_session.disconnect("materials_mode_changed", _on_materials_mode_changed)
	if is_instance_valid(_wave) and _wave.has_signal("enemy_health_setting_changed") \
			and _wave.is_connected("enemy_health_setting_changed", _on_enemy_health_setting_changed):
		_wave.disconnect("enemy_health_setting_changed", _on_enemy_health_setting_changed)
	if is_instance_valid(_player) \
			and _player.health_changed.is_connected(_on_player_health_changed):
		_player.health_changed.disconnect(_on_player_health_changed)
	_session = null
	_wave = null
	_player = null
	if _is_built:
		_set_controls_enabled(false)


func toggle_visibility() -> void:
	visible = not visible


func _build_controls() -> void:
	if _is_built:
		return
	_is_built = true
	name = "CombatDebugPanel"
	custom_minimum_size = Vector2(358, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.18, 0.15, 0.97)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 8)
	add_child(content)
	var heading := HBoxContainer.new()
	heading.name = "Heading"
	content.add_child(heading)
	var title := _label("开发者调参  [F2]")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close := Button.new()
	close.name = "Close"
	close.text = "关闭"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide)
	heading.add_child(close)
	content.add_child(_label("仅当前局；重开恢复默认参数。"))
	var grid := GridContainer.new()
	grid.name = "HealthSettings"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	content.add_child(grid)
	grid.add_child(_label("敌人最大血量"))
	enemy_health_spin = _health_input("EnemyHealthInput")
	grid.add_child(enemy_health_spin)
	grid.add_child(_label("玩家最大血量"))
	player_health_spin = _health_input("PlayerHealthInput")
	grid.add_child(player_health_spin)
	apply_button = Button.new()
	apply_button.name = "ApplyHealth"
	apply_button.text = "应用血量并补满"
	apply_button.focus_mode = Control.FOCUS_NONE
	apply_button.pressed.connect(_on_apply_health)
	content.add_child(apply_button)
	current_health_label = _label("玩家血量：等待绑定")
	current_health_label.name = "CurrentPlayerHealth"
	content.add_child(current_health_label)
	var health_actions := HBoxContainer.new()
	health_actions.name = "PlayerHealthActions"
	content.add_child(health_actions)
	damage_button = Button.new()
	damage_button.name = "DamagePlayer"
	damage_button.text = "玩家受伤 10"
	damage_button.focus_mode = Control.FOCUS_NONE
	damage_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	damage_button.pressed.connect(_on_damage_player)
	health_actions.add_child(damage_button)
	refill_button = Button.new()
	refill_button.name = "RefillPlayer"
	refill_button.text = "玩家补满 / 起身"
	refill_button.focus_mode = Control.FOCUS_NONE
	refill_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refill_button.pressed.connect(_on_refill_player)
	health_actions.add_child(refill_button)
	unlimited_check = CheckBox.new()
	unlimited_check.name = "UnlimitedMaterials"
	unlimited_check.text = "无限工料（开发）"
	unlimited_check.focus_mode = Control.FOCUS_NONE
	unlimited_check.toggled.connect(_on_unlimited_toggled)
	content.add_child(unlimited_check)
	route_preview_check = CheckBox.new()
	route_preview_check.name = "DeveloperRoutePreview"
	route_preview_check.text = "开发路线预演（忽略哨站情报）"
	route_preview_check.focus_mode = Control.FOCUS_NONE
	route_preview_check.toggled.connect(func(value: bool): route_preview_toggled.emit(value))
	content.add_child(route_preview_check)
	result_label = _label("")
	result_label.name = "Result"
	result_label.custom_minimum_size.x = 324
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(result_label)
	_set_controls_enabled(false)


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("e0e9dd"))
	return label


func _health_input(node_name: String) -> SpinBox:
	var spin := SpinBox.new()
	spin.name = node_name
	spin.min_value = 1
	spin.max_value = 10000
	spin.step = 1
	spin.rounded = true
	spin.custom_minimum_size.x = 144
	return spin


func _set_controls_enabled(enabled: bool) -> void:
	enemy_health_spin.editable = enabled
	player_health_spin.editable = enabled
	apply_button.disabled = not enabled
	damage_button.disabled = not enabled
	refill_button.disabled = not enabled
	unlimited_check.disabled = not enabled


func _on_apply_health() -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_wave):
		return
	var enemy_value := int(enemy_health_spin.value)
	var player_value := int(player_health_spin.value)
	var enemies_changed: bool = bool(_wave.call("set_enemy_max_health", enemy_value, true))
	var player_changed := _player.set_max_health(player_value, true)
	result_label.text = "已补满：玩家 %d，存活及后续敌人 %d。" % [player_value, enemy_value] \
		if enemies_changed and player_changed else "参数未应用，请检查 1–10000 的血量范围。"


func _on_damage_player() -> void:
	if not is_instance_valid(_player):
		return
	result_label.text = "玩家受到 10 点开发测试伤害。" if _player.take_damage(10) \
		else "玩家已倒地；可补满起身。"


func _on_refill_player() -> void:
	if is_instance_valid(_player) and _player.set_max_health(_player.max_health, true):
		result_label.text = "玩家已按当前上限补满；不改变回合结果。"


func _on_unlimited_toggled(enabled: bool) -> void:
	if is_instance_valid(_session):
		_session.call("set_unlimited_materials", enabled)


func _on_materials_mode_changed(enabled: bool) -> void:
	unlimited_check.set_pressed_no_signal(enabled)


func _on_enemy_health_setting_changed(maximum: int) -> void:
	enemy_health_spin.set_value_no_signal(maximum)


func _on_player_health_changed(current: int, maximum: int) -> void:
	if maximum != _observed_player_maximum:
		player_health_spin.set_value_no_signal(maximum)
		_observed_player_maximum = maximum
	current_health_label.text = "玩家血量 %d / %d · %s" % [current, maximum,
		"倒地（开发补满可起身）" if current == 0 else "可行动"]
