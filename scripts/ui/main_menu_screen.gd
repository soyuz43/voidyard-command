class_name MainMenuScreen
extends Control

signal shipyard_requested
signal library_requested
signal fleets_requested
signal deploy_requested
signal quick_battle_requested
signal test_sortie_requested
signal scenario_requested
signal quit_requested

var _session_label: Label
var _migration_label: Label
var _quick_button: Button
var _sound_check: CheckButton
var _volume_slider: HSlider
var _volume_value_label: Label
var _syncing_sound: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_background()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(660, 0)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", UiKit.theme_constant("space_xl", 12))
	panel.add_child(vbox)
	var title := _label("VOIDYARD COMMAND", 40, UiKit.COL_TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var subtitle := _label("CAPITAL SHIP DESIGN  /  FLEET ROSTER  /  TACTICAL DEPLOYMENT", 12, UiKit.COL_ACCENT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)
	vbox.add_child(HSeparator.new())
	_add_menu_button(vbox, "SHIPYARD", "Design, compare, and save capital ships. Stock designs open as read-only previews.", "shipyard")
	_add_menu_button(vbox, "DESIGN LIBRARY", "Browse, filter, sort, compare, and manage every saved design.", "library")
	_add_menu_button(vbox, "TEST SORTIE", "Pit one saved design against a stock opponent in a one-click 1v1 feedback loop.", "test_sortie")
	_add_menu_button(vbox, "HOLD THE LINE", "Thin gameplay loop: hold the flagship against raider waves until relief arrives. Venting the bridge compartment cuts the command link.", "scenario")
	var mode_size_list := RosterStore.supported_mode_list_label()
	var fleet_description := "Compose fleets from saved designs and validate them."
	if not mode_size_list.is_empty():
		fleet_description = "Compose fleets of %s ships from saved designs and validate them." % mode_size_list
	_add_menu_button(vbox, "FLEET ROSTER", fleet_description, "fleets")
	_add_menu_button(vbox, "DEPLOY", "Pick your fleet and an opponent, review the arena, and launch the battle.", "deploy")
	var mode_sizes := RosterStore.supported_mode_sizes()
	var quick_label := "QUICK BATTLE (%dv%d)" % [mode_sizes[0], mode_sizes[0]] if not mode_sizes.is_empty() else "QUICK BATTLE"
	_quick_button = _add_menu_button(vbox, quick_label, "One-click stock fleet vs stock fleet using the quick-battle data.", "quick")
	_add_menu_button(vbox, "QUIT", "Exit Voidyard Command.", "quit")
	vbox.add_child(HSeparator.new())
	_build_sound_settings(vbox)
	vbox.add_child(HSeparator.new())
	_session_label = _label("", 12, UiKit.COL_MUTED)
	_session_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_session_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_session_label)
	_migration_label = _label("", 11, UiKit.COL_WARN)
	_migration_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_migration_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_migration_label)
	refresh_summary()

func refresh_summary() -> void:
	if _session_label == null:
		return
	var parts := PackedStringArray()
	var last_design := RosterStore.get_last_design_id()
	if not last_design.is_empty():
		parts.append("Last design: %s" % str(RosterStore.get_design_record(last_design).get("name", last_design)))
	var last_fleet := RosterStore.get_last_fleet_id()
	if not last_fleet.is_empty():
		parts.append("Last fleet: %s" % str(RosterStore.get_fleet_record(last_fleet).get("name", last_fleet)))
	if parts.is_empty():
		_session_label.text = "No saved designs or fleets yet. Start in the Shipyard or duplicate a stock fleet."
	else:
		_session_label.text = "  |  ".join(parts)
	var last_matchup := RosterStore.get_last_test_matchup()
	if not last_matchup.is_empty():
		var player_id := str(last_matchup.get("player_design_id", ""))
		var enemy_id := str(last_matchup.get("enemy_design_id", ""))
		var player_name := str(RosterStore.get_design_record(player_id).get("name", player_id))
		var enemy_name := "Dummy Target" if enemy_id == "dummy" else str(RosterStore.get_design_record(enemy_id).get("name", enemy_id))
		if not player_name.is_empty() and not enemy_name.is_empty():
			_session_label.text = "%s\nLast test: %s vs %s" % [_session_label.text, player_name, enemy_name]
	_migration_label.text = "Legacy shipyard_designs.json was migrated into designs.json (v3); the original file was left untouched." if RosterStore.migrated_from_legacy else ""
	if _quick_button != null:
		_quick_button.disabled = not bool(RosterStore.get_quick_battle_config().get("ok", false))
	if _sound_check != null:
		_sync_sound_controls()

func _build_sound_settings(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	row.add_child(_label("BUILD SFX", 11, UiKit.COL_MUTED))
	_sound_check = CheckButton.new()
	_sound_check.tooltip_text = "Mute or enable procedural build UI sounds. All build sounds route through the UI bus."
	_sound_check.toggled.connect(_on_sound_toggled)
	row.add_child(_sound_check)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = -30.0
	_volume_slider.max_value = 0.0
	_volume_slider.step = 1.0
	_volume_slider.custom_minimum_size.x = 130
	_volume_slider.tooltip_text = "Master volume for the UI sound bus."
	_volume_slider.value_changed.connect(_on_sound_volume_changed)
	row.add_child(_volume_slider)
	_volume_value_label = _label("", 11, UiKit.COL_MUTED)
	_volume_value_label.custom_minimum_size.x = 52
	row.add_child(_volume_value_label)
	_sync_sound_controls()

func _sync_sound_controls() -> void:
	_syncing_sound = true
	if _sound_check != null:
		_sound_check.button_pressed = UiSfx.enabled
		_sound_check.text = "ON" if UiSfx.enabled else "OFF"
	if _volume_slider != null:
		_volume_slider.value = UiSfx.master_volume_db
	if _volume_value_label != null:
		_volume_value_label.text = "%.0f dB" % UiSfx.master_volume_db
	_syncing_sound = false

func _on_sound_toggled(pressed: bool) -> void:
	if _syncing_sound:
		return
	UiSfx.set_enabled(pressed)
	_sync_sound_controls()

func _on_sound_volume_changed(value: float) -> void:
	if _syncing_sound:
		return
	UiSfx.set_master_volume_db(value)
	_sync_sound_controls()

func _build_background() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([PaletteData.color("backdrop.mid"), PaletteData.color("backdrop.deep"), PaletteData.color("ui.bg.deep")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 512
	texture.height = 512
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.85, 1.0)
	var background := TextureRect.new()
	background.texture = texture
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

func _add_menu_button(parent: VBoxContainer, title: String, description: String, action: String) -> Button:
	var button := Button.new()
	button.text = "%s\n%s" % [title, description]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(0, 62)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(func(): _on_action_pressed(action))
	parent.add_child(button)
	return button

func _on_action_pressed(action: String) -> void:
	match action:
		"shipyard":
			shipyard_requested.emit()
		"library":
			library_requested.emit()
		"fleets":
			fleets_requested.emit()
		"deploy":
			deploy_requested.emit()
		"quick":
			quick_battle_requested.emit()
		"test_sortie":
			test_sortie_requested.emit()
		"scenario":
			scenario_requested.emit()
		"quit":
			quit_requested.emit()

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
