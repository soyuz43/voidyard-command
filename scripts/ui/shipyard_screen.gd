extends Control

signal battle_requested(design: ShipDesign)

const CATEGORY_SECTIONS := {
	"reactor": "REACTORS",
	"engine": "ENGINES",
	"shield": "SHIELD PROJECTORS",
	"weapon": "WEAPONS",
	"armor": "ARMOR",
	"utility": "UTILITY SYSTEMS"
}
const STAT_DEFINITIONS := [
	["hull_hp", "Hull Integrity"],
	["armor", "Armor"],
	["shield", "Shield / Regen"],
	["hull_repair", "Hull Repair"],
	["weapon_dps", "Weapon DPS"],
	["weapon_effective_dps", "Effective DPS"],
	["mounts", "Mounts / Traversal"],
	["max_weapon_range", "Max Weapon Range"],
	["average_accuracy", "Average Hit Chance"],
	["max_speed", "Max Speed"],
	["turn_rate", "Turn Rate"],
	["mass", "Total Mass"],
	["thrust", "Total Thrust"],
	["power", "Power Used / Output"],
	["crew", "Crew"],
	["slots", "Slots Filled"]
]

var _selected_hull_id: String = ""
var _design: ShipDesign = null
var _stats: Dictionary = {}
var _validation: Dictionary = {}
var _preview: BlueprintPreview
var _hull_buttons: Dictionary = {}
var _slot_options: Dictionary = {}
var _slots_container: VBoxContainer
var _slot_summary_label: Label
var _name_edit: LineEdit
var _hull_title_label: Label
var _hull_role_label: Label
var _stat_labels: Dictionary = {}
var _validation_box: VBoxContainer
var _cost_label: Label
var _time_label: Label
var _status_label: Label
var _test_button: Button
var _syncing_ui: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	if not Catalog.hull_order.is_empty():
		_select_hull(Catalog.hull_order[0])
	else:
		_status_label.text = "Catalog failed to load: %s" % Catalog.load_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)

func _build_ui() -> void:
	_build_background()
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 22)
	outer.add_theme_constant_override("margin_right", 22)
	outer.add_theme_constant_override("margin_top", 18)
	outer.add_theme_constant_override("margin_bottom", 18)
	add_child(outer)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	outer.add_child(page)
	_build_header(page)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	page.add_child(body)
	_build_left_panel(body)
	_build_center_panel(body)
	_build_right_panel(body)

func _build_background() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color("#0b2036"), Color("#071321"), Color("#02060d")])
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

func _build_header(page: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 56
	header.add_theme_constant_override("separation", 14)
	page.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_make_label("VOIDYARD COMMAND", 26, UiKit.COL_TEXT))
	title_box.add_child(_make_label("SHIPYARD / BUILD A HULL, FIT MODULES, TEST IT IN COMBAT", 12, UiKit.COL_MUTED))
	var bay_label := _make_label("BLUEPRINT BAY 01", 13, UiKit.COL_ACCENT)
	bay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(bay_label)

func _build_left_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 252
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	vbox.add_child(_make_section_label("HULL SELECT"))
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for hull_id in Catalog.hull_order:
		var hull: Dictionary = Catalog.get_hull(hull_id)
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 74)
		button.text = "%s\n%s\n%d slots | %d cr" % [
			str(hull.get("name", "Unknown Hull")),
			str(hull.get("role", "")),
			_hull_slot_count(hull),
			int(hull.get("base_cost", 0))
		]
		button.add_theme_font_size_override("font_size", 13)
		button.tooltip_text = str(hull.get("description", ""))
		button.pressed.connect(_on_hull_button_pressed.bind(hull_id))
		vbox.add_child(button)
		_hull_buttons[hull_id] = button
	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_section_label("DESIGN PRESSURE"))
	var hint := _make_wrapped_label("Every module adds mass, crew, cost, and power draw. Reactors create power; engines turn power into speed. A blueprint with a power deficit, no engines, or crew overflow cannot launch.", 14, UiKit.COL_MUTED)
	hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	vbox.add_child(hint)
	var legend := _make_body_label("Cyan bar: shield\nGreen bar: hull\nSlots hold one module each.")
	legend.add_theme_color_override("font_color", UiKit.COL_MUTED)
	vbox.add_child(legend)

func _build_center_panel(body: HBoxContainer) -> void:
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 12)
	body.add_child(center)

	var preview_panel := PanelContainer.new()
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.size_flags_stretch_ratio = 0.85
	center.add_child(preview_panel)
	_preview = BlueprintPreview.new()
	_preview.custom_minimum_size.y = 250
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.add_child(_preview)

	var loadout_panel := PanelContainer.new()
	loadout_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	loadout_panel.size_flags_stretch_ratio = 1.35
	center.add_child(loadout_panel)
	var loadout_vbox := VBoxContainer.new()
	loadout_vbox.add_theme_constant_override("separation", 8)
	loadout_panel.add_child(loadout_vbox)
	var loadout_header := HBoxContainer.new()
	loadout_vbox.add_child(loadout_header)
	loadout_header.add_child(_make_section_label("LOADOUT"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	loadout_header.add_child(spacer)
	_slot_summary_label = _make_body_label("0 / 0 slots filled")
	_slot_summary_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	loadout_header.add_child(_slot_summary_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	loadout_vbox.add_child(scroll)
	_slots_container = VBoxContainer.new()
	_slots_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_container.add_theme_constant_override("separation", 6)
	scroll.add_child(_slots_container)

func _build_right_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 370
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	panel.add_child(vbox)
	vbox.add_child(_make_section_label("BLUEPRINT IDENTITY"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Design name"
	_name_edit.max_length = 42
	_name_edit.text_changed.connect(_on_name_changed)
	vbox.add_child(_name_edit)
	_hull_title_label = _make_label("", 17, UiKit.COL_TEXT)
	vbox.add_child(_hull_title_label)
	_hull_role_label = _make_body_label("")
	_hull_role_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	vbox.add_child(_hull_role_label)
	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(scroll)
	var summary := VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_theme_constant_override("separation", 5)
	scroll.add_child(summary)
	summary.add_child(_make_section_label("PERFORMANCE"))
	for definition in STAT_DEFINITIONS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		summary.add_child(row)
		var name_label := _make_label(str(definition[1]), 13, UiKit.COL_MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var value_label := _make_label("--", 13, UiKit.COL_TEXT)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(value_label)
		_stat_labels[str(definition[0])] = value_label
	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_section_label("VALIDATION"))
	_validation_box = VBoxContainer.new()
	_validation_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_validation_box.add_theme_constant_override("separation", 5)
	vbox.add_child(_validation_box)

	var cost_row := HBoxContainer.new()
	cost_row.add_theme_constant_override("separation", 18)
	vbox.add_child(cost_row)
	var cost_box := VBoxContainer.new()
	cost_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_box.add_theme_constant_override("separation", 0)
	cost_row.add_child(cost_box)
	cost_box.add_child(_make_label("TOTAL COST", 11, UiKit.COL_MUTED))
	_cost_label = _make_label("0 cr", 24, UiKit.COL_ACCENT)
	cost_box.add_child(_cost_label)
	var time_box := VBoxContainer.new()
	time_box.add_theme_constant_override("separation", 0)
	cost_row.add_child(time_box)
	time_box.add_child(_make_label("BUILD TIME", 11, UiKit.COL_MUTED))
	_time_label = _make_label("0 s", 20, UiKit.COL_TEXT)
	time_box.add_child(_time_label)

	_status_label = _make_body_label("")
	_status_label.custom_minimum_size.y = 20
	_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	vbox.add_child(_status_label)
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	vbox.add_child(action_row)
	var save_button := Button.new()
	save_button.text = "Save"
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_button.pressed.connect(_on_save_pressed)
	action_row.add_child(save_button)
	var reset_button := Button.new()
	reset_button.text = "Reset"
	reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_button.pressed.connect(_on_reset_pressed)
	action_row.add_child(reset_button)
	_test_button = Button.new()
	_test_button.text = "BATTLE TEST"
	_test_button.custom_minimum_size.y = 48
	_test_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_test_button.add_theme_font_size_override("font_size", 17)
	_style_primary_button(_test_button)
	_test_button.pressed.connect(_on_battle_pressed)
	vbox.add_child(_test_button)

func _select_hull(hull_id: String) -> void:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	if hull.is_empty():
		return
	_selected_hull_id = hull_id
	_design = GameState.get_design_for_hull(hull_id)
	_syncing_ui = true
	_name_edit.text = _design.name
	_syncing_ui = false
	for id in _hull_buttons.keys():
		if str(id) != hull_id:
			_hull_buttons[id].button_pressed = false
	if _hull_buttons.has(hull_id):
		_hull_buttons[hull_id].button_pressed = true
	_hull_title_label.text = str(hull.get("name", ""))
	_hull_role_label.text = "%s  |  %d base crew / %d capacity" % [
		str(hull.get("role", "")),
		int(hull.get("crew_base", 0)),
		int(hull.get("crew_capacity", 0))
	]
	_rebuild_slots(hull)
	_refresh_calculations()
	if GameState.designs.has(hull_id):
		_status_label.text = "Saved blueprint loaded."
	else:
		_status_label.text = "Stock blueprint loaded."
	_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _rebuild_slots(hull: Dictionary) -> void:
	_clear_children(_slots_container)
	_slot_options.clear()
	var slots: Dictionary = hull.get("slots", {})
	for category in ShipCalculator.CATEGORY_ORDER:
		var count: int = int(slots.get(category, 0))
		if count <= 0:
			continue
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 8)
		_slots_container.add_child(header)
		header.add_child(_make_label(str(CATEGORY_SECTIONS.get(category, category.to_upper())), 12, UiKit.COL_ACCENT))
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(spacer)
		header.add_child(_make_label("%d slot%s" % [count, "" if count == 1 else "s"], 12, UiKit.COL_MUTED))
		var choices: Array = Catalog.get_components_for(category)
		for index in range(count):
			var slot_key := "%s_%d" % [category, index]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			_slots_container.add_child(row)
			var slot_name := _make_body_label(ShipCalculator.slot_label(slot_key))
			slot_name.custom_minimum_size.x = 96
			slot_name.add_theme_color_override("font_color", UiKit.COL_MUTED)
			row.add_child(slot_name)
			var option := OptionButton.new()
			option.fit_to_longest_item = false
			option.clip_text = true
			option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			option.add_item("Empty slot")
			option.set_item_metadata(0, "")
			for raw_component in choices:
				var component: Dictionary = raw_component
				var item_index := option.item_count
				option.add_item(Catalog.component_summary(component))
				option.set_item_metadata(item_index, str(component.get("id", "")))
				option.set_item_tooltip(item_index, Catalog.component_tooltip(component))
			option.item_selected.connect(_on_slot_component_selected.bind(slot_key))
			row.add_child(option)
			_slot_options[slot_key] = option
			_sync_option_selection(option, str(_design.assignments.get(slot_key, "")))
		var gap := Control.new()
		gap.custom_minimum_size.y = 2
		_slots_container.add_child(gap)

func _sync_option_selection(option: OptionButton, component_id: String) -> void:
	var selected_index := 0
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == component_id:
			selected_index = index
			break
	option.select(selected_index)

func _refresh_calculations() -> void:
	if _design == null:
		return
	var hull: Dictionary = Catalog.get_hull(_selected_hull_id)
	_stats = ShipCalculator.calculate(hull, _design.assignments, Catalog.components, Catalog.get_combat_config())
	_validation = ShipCalculator.validate(hull, _stats)
	_preview.set_preview(hull, _stats, _design.name)
	_slot_summary_label.text = "%d / %d slots filled" % [int(_stats.get("slots_filled", 0)), int(_stats.get("slots_total", 0))]
	_update_stat_labels()
	_update_validation_messages()
	_cost_label.text = "%d cr" % int(_stats.get("cost", 0))
	_time_label.text = "%.0f s" % float(_stats.get("build_time", 0.0))
	_test_button.disabled = not bool(_validation.get("valid", false))
	if _test_button.disabled:
		_test_button.tooltip_text = "Resolve blueprint errors before battle testing."
	else:
		_test_button.tooltip_text = "Launch a 2v2 trial against the stock version of this hull."

func _update_stat_labels() -> void:
	_set_stat("hull_hp", "%d" % roundi(float(_stats.get("hull_hp", 0.0))))
	_set_stat("armor", "%d  (%.0f%% reduction)" % [
		roundi(float(_stats.get("armor", 0.0))),
		float(_stats.get("armor_mitigation", 0.0)) * 100.0
	])
	_set_stat("shield", "%d  |  %.1f regen/s" % [
		roundi(float(_stats.get("shield_capacity", 0.0))),
		float(_stats.get("shield_regen", 0.0))
	])
	_set_stat("hull_repair", "%.1f /s" % float(_stats.get("hull_repair", 0.0)))
	_set_stat("weapon_dps", "%.1f" % float(_stats.get("weapon_dps", 0.0)))
	_set_stat("weapon_effective_dps", "%.1f" % float(_stats.get("weapon_effective_dps", 0.0)))
	_set_stat("mounts", "%d turret / %d fixed | %.0f deg/s" % [
		int(_stats.get("turret_mount_count", 0)),
		int(_stats.get("fixed_mount_count", 0)),
		float(_stats.get("average_traversal_deg_per_sec", 0.0))
	])
	_set_stat("max_weapon_range", "%.0f" % float(_stats.get("max_weapon_range", 0.0)))
	_set_stat("average_accuracy", "%.0f%%" % (float(_stats.get("average_accuracy", 0.0)) * 100.0))
	_set_stat("max_speed", "%.1f u/s" % float(_stats.get("max_speed", 0.0)))
	_set_stat("turn_rate", "%.0f deg/s" % float(_stats.get("turn_rate", 0.0)))
	_set_stat("mass", "%.0f t" % float(_stats.get("mass", 0.0)))
	_set_stat("thrust", "%.0f" % float(_stats.get("thrust", 0.0)))

	var power_generated := float(_stats.get("power_generated", 0.0))
	var power_used := float(_stats.get("power_used", 0.0))
	var power_balance := float(_stats.get("power_balance", 0.0))
	var power_color := UiKit.COL_GOOD
	if power_balance < -0.001:
		power_color = UiKit.COL_DANGER
	elif power_generated > 0.0 and power_used / power_generated > 0.95:
		power_color = UiKit.COL_WARN
	_set_stat("power", "%d / %d  (%s)" % [roundi(power_used), roundi(power_generated), _signed_number(power_balance)], power_color)

	var crew_used := int(_stats.get("crew_used", 0))
	var crew_capacity := int(_stats.get("crew_capacity", 0))
	var crew_color := UiKit.COL_TEXT
	if crew_used > crew_capacity:
		crew_color = UiKit.COL_DANGER
	elif crew_capacity > 0 and float(crew_used) / float(crew_capacity) > 0.90:
		crew_color = UiKit.COL_WARN
	_set_stat("crew", "%d / %d" % [crew_used, crew_capacity], crew_color)

	var slots_filled := int(_stats.get("slots_filled", 0))
	var slots_total := int(_stats.get("slots_total", 0))
	_set_stat("slots", "%d / %d" % [slots_filled, slots_total], UiKit.COL_TEXT if slots_filled == slots_total else UiKit.COL_WARN)

func _update_validation_messages() -> void:
	_clear_children(_validation_box)
	var errors: Array = _validation.get("errors", [])
	var warnings: Array = _validation.get("warnings", [])
	if errors.is_empty() and warnings.is_empty():
		var ok_label := _make_wrapped_label("Flight-ready: no blocking issues.", 14, UiKit.COL_GOOD)
		_validation_box.add_child(ok_label)
	for message in errors:
		_validation_box.add_child(_make_wrapped_label("ERROR: %s" % str(message), 14, UiKit.COL_DANGER))
	for message in warnings:
		_validation_box.add_child(_make_wrapped_label("WARN: %s" % str(message), 14, UiKit.COL_WARN))

func _on_slot_component_selected(index: int, slot_key: String) -> void:
	if _syncing_ui or _design == null:
		return
	var option: OptionButton = _slot_options.get(slot_key)
	if option == null:
		return
	var component_id := str(option.get_item_metadata(index))
	if component_id.is_empty():
		_design.assignments.erase(slot_key)
	else:
		_design.assignments[slot_key] = component_id
	_mark_unsaved()
	_refresh_calculations()

func _on_name_changed(new_text: String) -> void:
	if _syncing_ui or _design == null:
		return
	_design.name = new_text
	_mark_unsaved()
	if _preview != null:
		_preview.set_preview(Catalog.get_hull(_selected_hull_id), _stats, _design.name)

func _on_hull_button_pressed(hull_id: String) -> void:
	if hull_id == _selected_hull_id:
		return
	_persist_current_silently()
	_select_hull(hull_id)

func _on_save_pressed() -> void:
	if _design == null:
		return
	_sanitize_current_design()
	var ok := GameState.save_design(_design)
	if ok:
		_status_label.text = "Blueprint saved."
		_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	else:
		_status_label.text = GameState.save_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)

func _on_reset_pressed() -> void:
	if _selected_hull_id.is_empty():
		return
	GameState.reset_design(_selected_hull_id)
	_select_hull(_selected_hull_id)
	_status_label.text = "Restored the stock blueprint."
	_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _on_battle_pressed() -> void:
	if _design == null or not bool(_validation.get("valid", false)):
		return
	_sanitize_current_design()
	GameState.save_design(_design)
	battle_requested.emit(_design.duplicate_design())

func _persist_current_silently() -> void:
	if _design == null:
		return
	_sanitize_current_design()
	GameState.save_design(_design)

func _sanitize_current_design() -> void:
	if _design == null:
		return
	_design.assignments = _stats.get("assignments", {}).duplicate(true)
	if _design.name.strip_edges().is_empty():
		var hull: Dictionary = Catalog.get_hull(_selected_hull_id)
		_design.name = str(hull.get("default_name", hull.get("name", "Custom Design")))
		_syncing_ui = true
		_name_edit.text = _design.name
		_syncing_ui = false
		if _preview != null:
			_preview.set_preview(hull, _stats, _design.name)

func _mark_unsaved() -> void:
	_status_label.text = "Unsaved changes."
	_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _hull_slot_count(hull: Dictionary) -> int:
	var slots: Dictionary = hull.get("slots", {})
	var total := 0
	for category in ShipCalculator.CATEGORY_ORDER:
		total += int(slots.get(category, 0))
	return total

func _signed_number(value: float) -> String:
	var rounded := roundi(value)
	if rounded > 0:
		return "+%d" % rounded
	return "%d" % rounded

func _set_stat(key: String, text: String, color: Color = UiKit.COL_TEXT) -> void:
	var label: Label = _stat_labels.get(key)
	if label == null:
		return
	label.text = text
	label.add_theme_color_override("font_color", color)

func _style_primary_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", UiKit.make_box(UiKit.COL_ACCENT_DARK, UiKit.COL_ACCENT, 1, 9, 14, 10))
	button.add_theme_stylebox_override("hover", UiKit.make_box(UiKit.COL_ACCENT_HOVER, UiKit.COL_ACCENT, 2, 9, 14, 10))
	button.add_theme_stylebox_override("pressed", UiKit.make_box(Color("#0f4b68"), UiKit.COL_ACCENT, 1, 9, 14, 10))
	button.add_theme_stylebox_override("focus", UiKit.make_box(Color(0, 0, 0, 0), UiKit.COL_ACCENT, 2, 9, 14, 10))
	button.add_theme_stylebox_override("disabled", UiKit.make_box(Color(0.06, 0.10, 0.14, 0.8), Color(0.18, 0.27, 0.34, 0.8), 1, 9, 14, 10))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_focus_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color(UiKit.COL_MUTED, 0.55))

func _make_section_label(text: String) -> Label:
	return _make_label(text, 12, UiKit.COL_ACCENT)

func _make_body_label(text: String) -> Label:
	return _make_label(text, 14, UiKit.COL_TEXT)

func _make_wrapped_label(text: String, font_size: int, color: Color) -> Label:
	var label := _make_label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
