class_name MainMenuScreen
extends Control

signal shipyard_requested
signal library_requested
signal fleets_requested
signal deploy_requested
signal quick_battle_requested
signal quit_requested

var _session_label: Label
var _migration_label: Label
var _quick_button: Button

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
	_migration_label.text = "Legacy shipyard_designs.json was migrated into designs.json (v3); the original file was left untouched." if RosterStore.migrated_from_legacy else ""
	if _quick_button != null:
		_quick_button.disabled = not bool(RosterStore.get_quick_battle_config().get("ok", false))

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
		"quit":
			quit_requested.emit()

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
