extends Control

signal battle_requested(design: ShipDesign)
signal test_sortie_requested(design_id: String)
signal library_requested
signal menu_requested

const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const ChangePreviewScript = preload("res://scripts/shipbuilding/change_preview.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const ShipyardBindingsScript = preload("res://scripts/shipbuilding/binding_table.gd")
const BulkReroutePreviewScript = preload("res://scripts/shipbuilding/bulk_reroute_preview.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")

const STAT_DEFINITIONS := [
	["mass", "Total Mass"], ["edge_mass", "Girder Mass"], ["panel_mass", "Panel Mass"],
	["module_mass", "Module Mass"], ["thrust", "Resultant Thrust"], ["thrust_vector", "Thrust Vector"],
	["twr", "Thrust / Weight"], ["max_speed", "Max Speed"], ["turn_rate", "Turn Rate"],
	["armor", "Total Armor"], ["armor_facings", "Armor by Facing"], ["shield", "Shield / Regen"],
	["hull_hp", "Hull Integrity"], ["hull_repair", "Hull Repair"], ["weapon_dps", "DPS (online)"],
	["weapon_effective_dps", "Effective DPS"], ["mounts", "Mounts / Traversal"], ["max_weapon_range", "Max Weapon Range"],
	["average_accuracy", "Average Hit Chance"], ["power", "Power Used / Output"], ["crew", "Crew"],
	["fuel", "Fuel / Capacity"], ["fuel_feeds", "Fuel Feed Redundancy"], ["delta_v", "Delta-v"], ["connectivity", "Connectivity"],
	["structure", "Nodes / Edges / Panels"], ["max_stress", "Max Stress Ratio"]
]
const PART_ICON_PATHS := {
	"girder": "res://assets/icons/part_girder.svg",
	"panel": "res://assets/icons/part_panel.svg",
	"reactor": "res://assets/icons/part_reactor.svg",
	"engine": "res://assets/icons/part_engine.svg",
	"shield": "res://assets/icons/part_shield.svg",
	"weapon": "res://assets/icons/part_weapon.svg",
	"armor": "res://assets/icons/part_armor.svg",
	"utility": "res://assets/icons/part_utility.svg",
	"fuel_tank": "res://assets/icons/part_reactor.svg",
	"crew": "res://assets/icons/part_utility.svg",
	"bridge": "res://assets/icons/part_utility.svg",
	"conduit": "res://assets/icons/part_girder.svg",
	"hardpoint": "res://assets/icons/part_weapon.svg"
}
const WORK_PLANE_DEPTH_AXES := {
	ShipyardEditor.WORK_PLANE_FRONT: "Z",
	ShipyardEditor.WORK_PLANE_FLOOR: "Y",
	ShipyardEditor.WORK_PLANE_SIDE: "X"
}
const WORK_PLANE_ORDER := [
	ShipyardEditor.WORK_PLANE_FRONT,
	ShipyardEditor.WORK_PLANE_FLOOR,
	ShipyardEditor.WORK_PLANE_SIDE
]
const PART_FILTER_ALL := ""
const PART_FILTER_STRUCTURE := "structure"
const PART_CATEGORY_FILTER_LABELS := {
	"reactor": "Reactors",
	"engine": "Engines",
	"fuel_tank": "Fuel Tanks",
	"shield": "Shields",
	"weapon": "Weapons",
	"armor": "Armor",
	"crew": "Crew",
	"bridge": "Bridges",
	"utility": "Utilities",
	"conduit": "Conduits",
	"hardpoint": "Hardpoints"
}
const TOOL_SHORTCUTS := {
	ShipyardEditor.TOOL_SELECT: "1",
	ShipyardEditor.TOOL_NODE: "2",
	ShipyardEditor.TOOL_EDGE: "3",
	ShipyardEditor.TOOL_PANEL: "4",
	ShipyardEditor.TOOL_MODULE: "5",
	ShipyardEditor.TOOL_LINK: "6",
	ShipyardEditor.TOOL_DELETE: "7"
}
const TOOL_KEYCODES := {
	KEY_1: ShipyardEditor.TOOL_SELECT,
	KEY_2: ShipyardEditor.TOOL_NODE,
	KEY_3: ShipyardEditor.TOOL_EDGE,
	KEY_4: ShipyardEditor.TOOL_PANEL,
	KEY_5: ShipyardEditor.TOOL_MODULE,
	KEY_6: ShipyardEditor.TOOL_LINK,
	KEY_7: ShipyardEditor.TOOL_DELETE
}

var _selected_hull_id: String = ""
var _design: ShipDesign = null
var _stats: Dictionary = {}
var _validation: Dictionary = {}
var _compiled: Dictionary = {}
var _editor: ShipyardEditor
var _hull_buttons: Dictionary = {}
var _name_edit: LineEdit
var _hull_title_label: Label
var _hull_role_label: Label
var _budget_label: Label
var _stat_labels: Dictionary = {}
var _validation_box: VBoxContainer
var _cost_label: Label
var _time_label: Label
var _status_label: Label
var _placement_summary_label: Label
var _placement_feedback_label: Label
var _hover_label: Label
var _selection_label: Label
var _module_summary_label: Label
var _test_button: Button
var _material_option: OptionButton
var _girder_option: OptionButton
var _panel_face_option: OptionButton
var _panel_material_option: OptionButton
var _panel_thickness_spin: SpinBox
var _module_option: OptionButton
var _normal_option: OptionButton
var _depth_spin: SpinBox
var _depth_label: Label
var _work_plane_option: OptionButton
var _work_plane_controls: VBoxContainer
var _girder_controls: VBoxContainer
var _panel_controls: VBoxContainer
var _module_controls: VBoxContainer
var _selection_controls: HBoxContainer
var _selection_add_button: Button
var _selection_secondary_button: Button
var _selection_duplicate_button: Button
var _selection_relocate_button: Button
var _selection_delete_button: Button
var _selection_impact_label: Label
var _debug_button: Button
var _network_button: Button
var _port_button: Button
var _silhouette_button: Button
var _components_button: Button
var _build_tab_button: Button
var _left_panel: PanelContainer
var _right_panel: PanelContainer
var _left_content: VBoxContainer
var _right_content: VBoxContainer
var _left_collapse_button: Button
var _right_collapse_button: Button
var _left_collapsed: bool = false
var _right_collapsed: bool = false
var _bindings_table: Dictionary = {}
var _persisting_workspace: bool = false
var _workspace_save_queued: bool = false
var _last_layer_filter_signature: String = ""
var _interior_audit_panel: PanelContainer
var _interior_audit_summary_label: Label
var _interior_audit_list: VBoxContainer
var _interior_ack_label: Label
var _interior_ack_list: VBoxContainer
var _interior_reroute_button: Button
var _right_scroll: ScrollContainer
var _focused_work_order_key: String = ""
var _explode_checkbox: CheckBox
var _explode_slider: HSlider
var _explode_value_label: Label
var _dry_dock_button: Button
var _camera_preset_buttons: Dictionary = {}
var _undo_button: Button
var _redo_button: Button
var _tool_buttons: Dictionary = {}
var _syncing_ui: bool = false
var _current_design_id: String = ""
var _dirty: bool = false
var _metadata_dirty: bool = false
var _unsaved_draft: bool = false
var _pending_action: Callable = Callable()
var _design_list: DesignLibraryList
var _modal: ModalDialog
var _starter_modal: StarterTemplateModal
var _stock_banner: PanelContainer
var _load_error_banner: PanelContainer
var _load_error_label: Label
var _load_error_active: bool = false
var _duplicate_to_edit_button: Button
var _save_button: Button
var _save_as_button: Button
var _duplicate_button: Button
var _rename_button: Button
var _delete_button: Button
var _favorite_button: Button
var _notes_button: Button
var _tags_button: Button
var _metadata_label: Label
var _parts_tray: VBoxContainer
var _parts_tray_buttons: Dictionary = {}
var _parts_tray_groups: Dictionary = {}
var _part_search_edit: LineEdit
var _part_filter_option: OptionButton
var _parts_tray_summary_label: Label
var _part_info_label: Label
var _subsystem_labels: Dictionary = {}
var _change_preview_panel: PanelContainer
var _change_preview_title: Label
var _change_preview_body: VBoxContainer
var _change_preview_note: Label
var _change_preview_rows: Dictionary = {}
var _change_preview_signature: String = ""
var _change_preview_structure_signature: String = ""
var _hovered_work_order: Dictionary = {}
var _work_order_cards: Dictionary = {}
var _acknowledged_cards: Dictionary = {}
var _work_order_set: Dictionary = {}
var _active_placement_candidate: PlacementCandidate = null
var _last_validation_valid: bool = true
var _has_validation_state: bool = false
var _sound_button: Button
var _cancel_placement_button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bindings_table = ShipyardBindingsScript.load_table()
	_build_ui()
	if not Catalog.hull_order.is_empty():
		var initial_id := RosterStore.get_last_design_id()
		if initial_id.is_empty():
			var stock := RosterStore.get_stock_design_for_hull(str(Catalog.hull_order[0]))
			initial_id = str(stock.get("id", ""))
		if not initial_id.is_empty():
			_load_design_record(initial_id)
		else:
			_select_hull(str(Catalog.hull_order[0]))
	else:
		_status_label.text = "Catalog failed to load: %s" % Catalog.load_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)

func _build_ui() -> void:
	_build_background()
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", UiKit.theme_constant("space_4xl", 18))
	outer.add_theme_constant_override("margin_right", UiKit.theme_constant("space_4xl", 18))
	outer.add_theme_constant_override("margin_top", UiKit.theme_constant("space_2xl", 14))
	outer.add_theme_constant_override("margin_bottom", UiKit.theme_constant("space_2xl", 14))
	add_child(outer)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", UiKit.theme_constant("grid_gutter", 10))
	outer.add_child(page)
	_build_header(page)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UiKit.theme_constant("grid_gutter", 10))
	page.add_child(body)
	_build_left_panel(body)
	_build_center_panel(body)
	_build_right_panel(body)
	_modal = ModalDialog.new()
	add_child(_modal)
	_starter_modal = StarterTemplateModal.new()
	add_child(_starter_modal)
	_starter_modal.template_created.connect(_on_starter_template_created)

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

func _build_header(page: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 50
	header.add_theme_constant_override("separation", 5)
	page.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_make_label("VOIDYARD COMMAND", 25, UiKit.COL_TEXT))
	title_box.add_child(_make_label("GIRDER-GRAPH SHIPYARD / LAY KEEL, PLATE HULL, MOUNT SYSTEMS, TEST IN COMBAT", 11, UiKit.COL_MUTED))
	_status_label = _make_label("Ready.", 13, UiKit.COL_MUTED)
	_status_label.custom_minimum_size.x = 270
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_status_label)
	header.add_child(_make_small_button("< MENU", _on_menu_pressed))
	header.add_child(_make_small_button("LIBRARY", _on_library_pressed))
	header.add_child(_make_small_button("NEW DESIGN", _on_new_design_from_picker_pressed))
	_save_button = _make_small_button("SAVE", _on_save_pressed)
	header.add_child(_save_button)
	_save_as_button = _make_small_button("SAVE AS", _on_save_as_pressed)
	header.add_child(_save_as_button)
	_duplicate_button = _make_small_button("DUPLICATE", _on_duplicate_pressed)
	_duplicate_button.tooltip_text = "Duplicate the entire design (Ctrl+Shift+D). With a selected part in Select mode, Ctrl+D duplicates the part instead."
	header.add_child(_duplicate_button)
	_rename_button = _make_small_button("RENAME", _on_rename_pressed)
	header.add_child(_rename_button)
	_delete_button = _make_small_button("DELETE", _on_delete_pressed)
	_delete_button.tooltip_text = "Delete this saved design from the library. To remove a selected ship part, use the Delete key or the selection bar."
	header.add_child(_delete_button)
	_favorite_button = _make_small_button("☆", _on_favorite_pressed)
	_favorite_button.custom_minimum_size.x = 36
	_favorite_button.tooltip_text = "Toggle favorite"
	header.add_child(_favorite_button)

func _build_left_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 310
	body.add_child(panel)
	_left_panel = panel
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	panel.add_child(outer)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 4)
	outer.add_child(header_row)
	var header_label := _make_section_label("DESIGNS")
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(header_label)
	_left_collapse_button = _make_small_button("<", _on_left_collapse_pressed)
	_left_collapse_button.custom_minimum_size.x = 28
	_left_collapse_button.tooltip_text = "Collapse or expand the designs/controls panel."
	header_row.add_child(_left_collapse_button)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	outer.add_child(vbox)
	_left_content = vbox
	var design_actions := HBoxContainer.new()
	design_actions.add_theme_constant_override("separation", 6)
	vbox.add_child(design_actions)
	var new_design_button := _make_small_button("+ NEW DESIGN", _on_new_design_from_picker_pressed)
	new_design_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	design_actions.add_child(new_design_button)
	var library_button := _make_small_button("OPEN LIBRARY", _on_library_pressed)
	library_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	design_actions.add_child(library_button)
	_design_list = DesignLibraryList.new()
	_design_list.custom_minimum_size.y = 310
	vbox.add_child(_design_list)
	_design_list.size_flags_vertical = Control.SIZE_FILL
	_design_list.design_chosen.connect(_on_design_chosen)
	_design_list.new_design_requested.connect(_on_new_design_from_picker_pressed)
	_budget_label = _make_wrapped_label("", 12, UiKit.COL_MUTED)
	vbox.add_child(_budget_label)
	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_section_label("BUILDER CONTROLS"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var controls := VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_theme_constant_override("separation", 5)
	scroll.add_child(controls)
	controls.add_child(_make_section_label("PARTS CATALOG"))
	controls.add_child(_make_wrapped_label(
		"Search or filter the catalog, then choose a part for guided placement. Placement stays active for repeats; Escape cancels.",
		11, UiKit.COL_MUTED
	))
	_part_search_edit = LineEdit.new()
	_part_search_edit.placeholder_text = "Search parts by name, type, or role..."
	_part_search_edit.clear_button_enabled = true
	_part_search_edit.tooltip_text = "Filter the parts catalog. Ctrl+F focuses search; Escape clears and returns focus to the editor."
	_part_search_edit.text_changed.connect(_on_part_search_changed)
	controls.add_child(_part_search_edit)
	_part_filter_option = OptionButton.new()
	_part_filter_option.fit_to_longest_item = false
	_part_filter_option.clip_text = true
	_part_filter_option.tooltip_text = "Show all parts, structure, or one subsystem category."
	_part_filter_option.item_selected.connect(_on_part_filter_selected)
	controls.add_child(_part_filter_option)
	_parts_tray_summary_label = _make_label("", 11, UiKit.COL_MUTED)
	controls.add_child(_parts_tray_summary_label)
	var catalog_scroll := ScrollContainer.new()
	catalog_scroll.custom_minimum_size.y = 170.0
	catalog_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catalog_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls.add_child(catalog_scroll)
	_parts_tray = VBoxContainer.new()
	_parts_tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parts_tray.add_theme_constant_override("separation", 4)
	catalog_scroll.add_child(_parts_tray)
	_part_info_label = _make_wrapped_label("", 11, UiKit.COL_ACCENT)
	controls.add_child(_part_info_label)
	controls.add_child(HSeparator.new())
	controls.add_child(_make_section_label("CONTEXTUAL CONTROLS"))
	_work_plane_controls = VBoxContainer.new()
	_work_plane_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_work_plane_controls.add_theme_constant_override("separation", 4)
	controls.add_child(_work_plane_controls)
	_work_plane_controls.add_child(_make_field_label("Construction Work Plane"))
	_work_plane_option = OptionButton.new()
	_work_plane_controls.add_child(_work_plane_option)
	_depth_label = _make_field_label("Build Plane Depth (Z)")
	_work_plane_controls.add_child(_depth_label)
	_depth_spin = SpinBox.new()
	_depth_spin.min_value = -ShipyardEditor.DEPTH_LIMIT
	_depth_spin.max_value = ShipyardEditor.DEPTH_LIMIT
	_depth_spin.step = 0.5
	_work_plane_controls.add_child(_depth_spin)
	_girder_controls = VBoxContainer.new()
	_girder_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_girder_controls.add_theme_constant_override("separation", 4)
	controls.add_child(_girder_controls)
	_material_option = OptionButton.new()
	_girder_controls.add_child(_make_field_label("Girder Material"))
	_girder_controls.add_child(_material_option)
	_girder_option = OptionButton.new()
	_girder_controls.add_child(_make_field_label("Girder Type"))
	_girder_controls.add_child(_girder_option)
	_panel_controls = VBoxContainer.new()
	_panel_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_controls.add_theme_constant_override("separation", 4)
	controls.add_child(_panel_controls)
	_panel_face_option = OptionButton.new()
	_panel_controls.add_child(_make_field_label("Panel Face Normal"))
	_panel_controls.add_child(_panel_face_option)
	_panel_material_option = OptionButton.new()
	_panel_controls.add_child(_make_field_label("Panel Material"))
	_panel_controls.add_child(_panel_material_option)
	var panel_config: Dictionary = Catalog.shipbuilding.get("panel", {})
	_panel_thickness_spin = SpinBox.new()
	_panel_thickness_spin.min_value = float(panel_config.get("min_thickness", 0.0))
	_panel_thickness_spin.max_value = float(panel_config.get("max_thickness", 1.0))
	_panel_thickness_spin.step = float(panel_config.get("thickness_step", 0.01))
	_panel_thickness_spin.value = float(panel_config.get("default_thickness", 0.0))
	_panel_controls.add_child(_make_field_label("Panel Thickness"))
	_panel_controls.add_child(_panel_thickness_spin)
	_module_controls = VBoxContainer.new()
	_module_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_module_controls.add_theme_constant_override("separation", 4)
	controls.add_child(_module_controls)
	_module_option = OptionButton.new()
	_module_option.fit_to_longest_item = false
	_module_option.clip_text = true
	_module_controls.add_child(_make_field_label("Module Type"))
	_module_controls.add_child(_module_option)
	_module_summary_label = _make_wrapped_label("", 11, UiKit.COL_MUTED)
	_module_controls.add_child(_module_summary_label)
	_normal_option = OptionButton.new()
	_module_controls.add_child(_make_field_label("Mount Normal"))
	_module_controls.add_child(_normal_option)
	var hint := _make_wrapped_label(
		"Tools: 1 Select, 2 Joint, 3 Girder, 4 Plate, 5 Mount, 6 Link, 7 Delete\nOrbit: MMB drag (RMB drag alternate)  |  Pan: Shift+drag or Alt+LMB  |  Roll: view triad ring\nDepth: RMB + Wheel or [ / ]  |  Fit: F  |  Dock: D  |  Explode: E\nComponents: I  |  Find part: Ctrl+F  |  Undo: Ctrl+Z  |  Redo: Ctrl+Y",
		11, UiKit.COL_MUTED
	)
	controls.add_child(hint)
	_populate_builder_options()

func _populate_builder_options() -> void:
	var config: Dictionary = Catalog.shipbuilding
	_part_filter_option.add_item("All buildable parts")
	_part_filter_option.set_item_metadata(0, PART_FILTER_ALL)
	_part_filter_option.add_item("Structure (girders + panels)")
	_part_filter_option.set_item_metadata(1, PART_FILTER_STRUCTURE)
	for category in PartCatalog.category_order(config):
		if category == "girder" or category == "panel" or category == "node":
			continue
		var filter_label := str(PART_CATEGORY_FILTER_LABELS.get(category, category.replace("_", " ").capitalize()))
		var filter_index := _part_filter_option.item_count
		_part_filter_option.add_item(filter_label)
		_part_filter_option.set_item_metadata(filter_index, category)
	for plane_name in WORK_PLANE_ORDER:
		var plane_index := _work_plane_option.item_count
		_work_plane_option.add_item(str(ShipyardEditor.WORK_PLANE_LABELS.get(plane_name, plane_name)))
		_work_plane_option.set_item_metadata(plane_index, plane_name)
	var materials: Dictionary = MaterialLibrary.get_materials(config, false)
	for material_id in materials.keys():
		var material: Dictionary = materials[material_id]
		var index := _material_option.item_count
		_material_option.add_item("%s (%.2fx mass)" % [str(material.get("label", material_id)), float(material.get("mass_multiplier", 1.0))])
		_material_option.set_item_metadata(index, str(material_id))
		var panel_index := _panel_material_option.item_count
		_panel_material_option.add_item(str(material.get("label", material_id)))
		_panel_material_option.set_item_metadata(panel_index, str(material_id))
	var girders: Dictionary = MaterialLibrary.get_girder_types(config)
	for girder_id in girders.keys():
		var girder: Dictionary = girders[girder_id]
		var index := _girder_option.item_count
		_girder_option.add_item(str(girder.get("label", girder_id)))
		_girder_option.set_item_metadata(index, str(girder_id))
	for face in ModuleMountSystem.supported_normal_faces(config):
		var panel_face_index := _panel_face_option.item_count
		_panel_face_option.add_item(face)
		_panel_face_option.set_item_metadata(panel_face_index, face)
		var normal_index := _normal_option.item_count
		_normal_option.add_item(face)
		_normal_option.set_item_metadata(normal_index, face)
	var component_ids: Array[String] = []
	for component_id in Catalog.components.keys():
		component_ids.append(str(component_id))
	component_ids.sort()
	for component_id in component_ids:
		var component: Dictionary = Catalog.get_component(component_id)
		var index := _module_option.item_count
		_module_option.add_item("%s | %s" % [str(component.get("category", "")).to_upper(), Catalog.component_summary(component)])
		_module_option.set_item_metadata(index, component_id)
		_module_option.set_item_tooltip(index, Catalog.component_tooltip(component))
	_material_option.item_selected.connect(_on_builder_controls_changed)
	_girder_option.item_selected.connect(_on_builder_controls_changed)
	_panel_face_option.item_selected.connect(_on_builder_controls_changed)
	_panel_material_option.item_selected.connect(_on_builder_controls_changed)
	_panel_thickness_spin.value_changed.connect(_on_panel_thickness_changed)
	_module_option.item_selected.connect(_on_builder_controls_changed)
	_normal_option.item_selected.connect(_on_builder_controls_changed)
	_work_plane_option.item_selected.connect(_on_work_plane_selected)
	_depth_spin.value_changed.connect(_on_depth_changed)
	_sync_option_by_metadata(_work_plane_option, ShipyardEditor.WORK_PLANE_FRONT)
	_sync_option_by_metadata(_material_option, "steel")
	_sync_option_by_metadata(_panel_material_option, "steel")
	_sync_option_by_metadata(_girder_option, "i_beam")
	_sync_option_by_metadata(_panel_face_option, "+z")
	_sync_option_by_metadata(_normal_option, "+x")
	_sync_option_by_metadata(_part_filter_option, PART_FILTER_ALL)
	if _module_option.item_count > 0:
		_module_option.select(0)
	_populate_parts_tray()
	_sync_parts_tray_selection()

func _populate_parts_tray() -> void:
	if _parts_tray == null:
		return
	for child in _parts_tray.get_children():
		_parts_tray.remove_child(child)
		child.queue_free()
	_parts_tray_buttons.clear()
	_parts_tray_groups.clear()
	var all_definitions := Catalog.get_part_definitions(false)
	var filter_id := str(_part_filter_option.get_item_metadata(_part_filter_option.selected)) if _part_filter_option != null and _part_filter_option.selected >= 0 else PART_FILTER_ALL
	var query := _part_search_edit.text.strip_edges().to_lower() if _part_search_edit != null else ""
	var girder_definitions: Array[PartDefinition] = []
	var panel_definitions: Array[PartDefinition] = []
	var module_definitions: Array[PartDefinition] = []
	var matched_count := 0
	for definition in all_definitions:
		if definition == null or not _part_matches_filter(definition, filter_id, query):
			continue
		matched_count += 1
		if definition.category == "girder":
			girder_definitions.append(definition)
		elif definition.category == "panel":
			panel_definitions.append(definition)
		else:
			module_definitions.append(definition)
	if not girder_definitions.is_empty():
		_add_parts_tray_group("girder", "GIRDERS", girder_definitions)
	if not panel_definitions.is_empty():
		_add_parts_tray_group("material", "PANELS", panel_definitions)
	if not module_definitions.is_empty():
		_add_module_tray_groups(module_definitions)
	if matched_count == 0:
		var empty_message := _make_wrapped_label(
			"No parts match this search and filter. Clear the search or choose All buildable parts.",
			11, UiKit.COL_WARN
		)
		_parts_tray.add_child(empty_message)
	if _parts_tray_summary_label != null:
		if matched_count == 0:
			_parts_tray_summary_label.text = "0 of %d parts shown" % all_definitions.size()
			_parts_tray_summary_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		elif query.is_empty() and filter_id.is_empty():
			_parts_tray_summary_label.text = "%d buildable parts - click one to place" % all_definitions.size()
			_parts_tray_summary_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
		else:
			_parts_tray_summary_label.text = "%d of %d parts shown" % [matched_count, all_definitions.size()]
			_parts_tray_summary_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _part_matches_filter(definition: PartDefinition, filter_id: String, query: String) -> bool:
	if filter_id == PART_FILTER_STRUCTURE:
		if definition.category != "girder" and definition.category != "panel":
			return false
	elif not filter_id.is_empty() and definition.category != filter_id:
		return false
	if query.is_empty():
		return true
	var category_label := str(PART_CATEGORY_FILTER_LABELS.get(definition.category, definition.category.replace("_", " ")))
	var haystack := " ".join([
		definition.display_name(),
		definition.source_id,
		definition.category.replace("_", " "),
		category_label,
		definition.description,
		definition.constraint_summary()
	]).to_lower()
	return haystack.contains(query)

func _on_part_search_changed(_new_text: String) -> void:
	_populate_parts_tray()
	_sync_parts_tray_selection()

func _on_part_filter_selected(_index: int) -> void:
	_populate_parts_tray()
	_sync_parts_tray_selection()

func _add_parts_tray_group(
	group_key: String,
	label_text: String,
	definitions: Array[PartDefinition]
) -> void:
	var group := ButtonGroup.new()
	_parts_tray_groups[group_key] = group
	_parts_tray.add_child(_make_field_label("%s  |  %d" % [label_text, definitions.size()]))
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	_parts_tray.add_child(flow)
	for definition in definitions:
		_add_parts_tray_button(flow, group_key, group, definition)

func _add_module_tray_groups(definitions: Array[PartDefinition]) -> void:
	var group := ButtonGroup.new()
	_parts_tray_groups["module"] = group
	_parts_tray.add_child(_make_field_label("MODULES  |  %d" % definitions.size()))
	for category in PartCatalog.category_order():
		if category == "girder" or category == "panel":
			continue
		var category_definitions: Array[PartDefinition] = []
		for definition in definitions:
			if definition.category == category:
				category_definitions.append(definition)
		if category_definitions.is_empty():
			continue
		_parts_tray.add_child(_make_field_label("  %s  |  %d" % [category.to_upper(), category_definitions.size()]))
		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_theme_constant_override("h_separation", 4)
		flow.add_theme_constant_override("v_separation", 4)
		_parts_tray.add_child(flow)
		for definition in category_definitions:
			_add_parts_tray_button(flow, "module", group, definition)
	var other_definitions: Array[PartDefinition] = []
	for definition in definitions:
		if PartCatalog.category_order().has(definition.category):
			continue
		other_definitions.append(definition)
	if not other_definitions.is_empty():
		_parts_tray.add_child(_make_field_label("  OTHER"))
		var other_flow := HFlowContainer.new()
		other_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		other_flow.add_theme_constant_override("h_separation", 4)
		other_flow.add_theme_constant_override("v_separation", 4)
		_parts_tray.add_child(other_flow)
		for definition in other_definitions:
			_add_parts_tray_button(other_flow, "module", group, definition)

func _add_parts_tray_button(flow: HFlowContainer, group_key: String, group: ButtonGroup, definition: PartDefinition) -> void:
	if definition == null:
		return
	var source_id := definition.source_id
	var button := Button.new()
	button.text = definition.display_name().to_upper()
	button.toggle_mode = true
	button.button_group = group
	button.clip_text = true
	button.custom_minimum_size = Vector2(96.0, 34.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var icon_path := str(PART_ICON_PATHS.get(definition.icon, PART_ICON_PATHS.get(definition.category, "")))
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		button.icon = load(icon_path)
		button.add_theme_constant_override("icon_max_width", 16)
	var description := definition.description if not definition.description.is_empty() else definition.display_name()
	button.tooltip_text = "%s\n%s\n%s" % [definition.display_name(), description, definition.constraint_summary()]
	UiKit.apply_variation(button, "DataButton")
	button.pressed.connect(_on_tray_part_pressed.bind(group_key, source_id))
	flow.add_child(button)
	_parts_tray_buttons["%s:%s" % [group_key, source_id]] = button

func _sync_parts_tray_selection() -> void:
	if _parts_tray_buttons.is_empty():
		return
	var current := {
		"girder": _selected_metadata(_girder_option, ""),
		"material": _selected_metadata(_material_option, ""),
		"module": _selected_metadata(_module_option, "")
	}
	for raw_key in _parts_tray_buttons.keys():
		var key := str(raw_key)
		var separator := key.find(":")
		if separator < 0:
			continue
		var group_key := key.substr(0, separator)
		var part_id := key.substr(separator + 1)
		var button: Button = _parts_tray_buttons[key]
		button.set_pressed_no_signal(str(current.get(group_key, "")) == part_id)
	_update_part_info()

func _update_part_info() -> void:
	if _part_info_label == null or _editor == null:
		return
	var definition: PartDefinition = null
	if _editor.active_tool == ShipyardEditor.TOOL_EDGE or _editor.selection_type == "edge":
		definition = Catalog.get_part_definition("girder:%s" % _selected_metadata(_girder_option, _editor.selected_girder_type))
	elif _editor.active_tool == ShipyardEditor.TOOL_PANEL or _editor.selection_type == "panel":
		definition = Catalog.get_part_definition("panel:%s" % _selected_metadata(_panel_material_option, _editor.selected_panel_material))
	elif _editor.active_tool == ShipyardEditor.TOOL_MODULE or _editor.selection_type == "module":
		definition = Catalog.get_part_definition("module:%s" % _selected_metadata(_module_option, _editor.selected_module_type))
	elif _editor.active_tool == ShipyardEditor.TOOL_NODE:
		definition = PartCatalog.make_node_definition(Catalog.shipbuilding)
	if definition == null:
		_part_info_label.text = ""
		return
	var description := definition.description if not definition.description.is_empty() else "Authored ship component."
	_part_info_label.text = "%s  |  %s\n%s" % [definition.display_name(), definition.constraint_summary(), description]

func _sync_tool_buttons() -> void:
	if _editor == null:
		return
	for raw_tool in _tool_buttons.keys():
		var button: Button = _tool_buttons[raw_tool]
		if button != null:
			button.set_pressed_no_signal(str(raw_tool) == _editor.active_tool)

func _on_tray_part_pressed(group_key: String, part_id: String) -> void:
	if _editor == null or _syncing_ui or _is_stock_design_active() or _load_error_active:
		return
	var catalog_prefix := "module"
	if group_key == "girder":
		catalog_prefix = "girder"
	elif group_key == "material":
		catalog_prefix = "panel"
	var definition: PartDefinition = Catalog.get_part_definition("%s:%s" % [catalog_prefix, part_id])
	if definition == null:
		_status_label.text = "Catalog part '%s' is unavailable." % part_id
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	var next_tool := ShipyardEditor.TOOL_EDGE
	match group_key:
		"girder":
			_sync_option_by_metadata(_girder_option, definition.girder_type)
			_editor.selected_girder_type = definition.girder_type
			next_tool = ShipyardEditor.TOOL_EDGE
		"material":
			_sync_option_by_metadata(_material_option, definition.material_id)
			_sync_option_by_metadata(_panel_material_option, definition.material_id)
			_editor.selected_material = definition.material_id
			_editor.selected_panel_material = definition.material_id
			var default_face := str(Catalog.shipbuilding.get("panel", {}).get("default_face", "+z"))
			_sync_option_by_metadata(_panel_face_option, default_face)
			_editor.selected_panel_face = default_face
			var default_thickness := float(definition.parameters.get("default_thickness", _panel_thickness_spin.value))
			_syncing_ui = true
			_panel_thickness_spin.value = default_thickness
			_syncing_ui = false
			_editor.selected_panel_thickness = default_thickness
			next_tool = ShipyardEditor.TOOL_PANEL
		"module":
			_sync_option_by_metadata(_module_option, definition.component_id)
			_editor.selected_module_type = definition.component_id
			var default_normal := str(definition.parameters.get("default_normal", _editor.selected_mount_normal))
			_sync_option_by_metadata(_normal_option, default_normal)
			_editor.selected_mount_normal = default_normal
			next_tool = ShipyardEditor.TOOL_MODULE
			_update_module_summary()
	_editor.set_tool(next_tool)
	_sync_tool_buttons()
	_sync_parts_tray_selection()
	_update_contextual_controls()
	_status_label.text = "Part selected: %s. Placement mode active; Escape cancels." % definition.display_name()
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _build_center_panel(body: HBoxContainer) -> void:
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 8)
	body.add_child(center)
	_stock_banner = PanelContainer.new()
	UiKit.apply_variation(_stock_banner, "BannerWarnPanel")
	_stock_banner.visible = false
	center.add_child(_stock_banner)
	var stock_row := HBoxContainer.new()
	stock_row.add_theme_constant_override("separation", 10)
	_stock_banner.add_child(stock_row)
	var stock_label := _make_label("STOCK DESIGN  -  READ-ONLY PREVIEW. Duplicate to edit blueprints, notes, or tags.", 12, UiKit.COL_WARN)
	stock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stock_row.add_child(stock_label)
	_duplicate_to_edit_button = _make_small_button("DUPLICATE TO EDIT", _on_duplicate_to_edit_pressed)
	stock_row.add_child(_duplicate_to_edit_button)
	_load_error_banner = PanelContainer.new()
	UiKit.apply_variation(_load_error_banner, "BannerWarnPanel")
	_load_error_banner.visible = false
	center.add_child(_load_error_banner)
	_load_error_label = _make_wrapped_label("", 12, UiKit.COL_DANGER)
	_load_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load_error_banner.add_child(_load_error_label)
	var toolbar := HFlowContainer.new()
	toolbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_theme_constant_override("h_separation", 5)
	toolbar.add_theme_constant_override("v_separation", 5)
	center.add_child(toolbar)
	_build_tab_button = Button.new()
	_build_tab_button.text = "BUILD"
	_build_tab_button.toggle_mode = true
	_build_tab_button.tooltip_text = "BUILD workspace: exterior shell, structure, and construction tools."
	_build_tab_button.pressed.connect(_on_build_tab_pressed)
	toolbar.add_child(_build_tab_button)
	var group := ButtonGroup.new()
	for tool in ShipyardEditor.TOOL_LABELS.keys():
		var button := Button.new()
		button.text = str(ShipyardEditor.TOOL_LABELS[tool])
		button.toggle_mode = true
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 12)
		button.tooltip_text = "%s [%s] - click or use the number key. Escape returns to Select." % [
			str(ShipyardEditor.TOOL_LABELS[tool]), str(TOOL_SHORTCUTS.get(tool, ""))
		]
		button.pressed.connect(_on_tool_pressed.bind(str(tool)))
		toolbar.add_child(button)
		_tool_buttons[str(tool)] = button
	_undo_button = Button.new()
	_undo_button.text = "UNDO"
	_undo_button.pressed.connect(_on_undo_pressed)
	toolbar.add_child(_undo_button)
	_redo_button = Button.new()
	_redo_button.text = "REDO"
	_redo_button.pressed.connect(_on_redo_pressed)
	toolbar.add_child(_redo_button)
	_debug_button = Button.new()
	_debug_button.text = "DEBUG OFF"
	_debug_button.tooltip_text = "Toggle the full F3 diagnostic overlay (grid, normals, labels, thrust arrows, stress)."
	_debug_button.pressed.connect(_on_debug_pressed)
	toolbar.add_child(_debug_button)
	_components_button = Button.new()
	_components_button.text = "COMPONENTS [I]"
	_components_button.toggle_mode = true
	_components_button.tooltip_text = "Switch to the COMPONENTS workspace (I): interior audit, work orders, relocation, and layers."
	_components_button.toggled.connect(_on_components_toggled)
	toolbar.add_child(_components_button)
	_explode_checkbox = CheckBox.new()
	_explode_checkbox.text = "EXPLODE [E]"
	_explode_checkbox.tooltip_text = "Toggle pointer-driven opaque shell explosion (E). Shell panels near the cursor move apart to reveal the structure underneath."
	_explode_checkbox.toggled.connect(_on_explode_toggled)
	toolbar.add_child(_explode_checkbox)
	var explode_box := HBoxContainer.new()
	explode_box.add_theme_constant_override("separation", 4)
	explode_box.add_child(_make_label("TRAVEL", 11, UiKit.COL_MUTED))
	_explode_slider = HSlider.new()
	_explode_slider.min_value = 0.0
	_explode_slider.max_value = ShipyardEditor.EXPLODE_LIMIT
	_explode_slider.step = 0.05
	_explode_slider.value = 0.0
	_explode_slider.custom_minimum_size.x = 96
	_explode_slider.tooltip_text = "Set how far shell panels travel when the pointer opens them. Visual only: blueprint, stats, and combat geometry stay unchanged."
	_explode_slider.value_changed.connect(_on_explode_changed)
	explode_box.add_child(_explode_slider)
	_explode_value_label = _make_label("0.00", 11, UiKit.COL_MUTED)
	_explode_value_label.custom_minimum_size.x = 30
	explode_box.add_child(_explode_value_label)
	toolbar.add_child(explode_box)
	for entry in [["HERO", "hero"], ["TOP", "top"], ["SIDE", "side"], ["FRONT", "front"]]:
		var preset_id := str(entry[1])
		var view_button := _make_small_button(str(entry[0]), _on_camera_preset_pressed.bind(preset_id))
		view_button.tooltip_text = "Switch shipyard camera to the %s view." % str(entry[0]).capitalize()
		toolbar.add_child(view_button)
		_camera_preset_buttons[preset_id] = view_button
	var fit_button := _make_small_button("FIT [F]", _on_fit_camera_pressed)
	fit_button.tooltip_text = "Fit the ship and dry dock together in the viewport (F)."
	toolbar.add_child(fit_button)
	_sound_button = _make_small_button(_sound_button_text(), _on_sound_toggled)
	_sound_button.tooltip_text = "Mute or enable procedural build UI sounds on the UI bus."
	toolbar.add_child(_sound_button)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	center.add_child(status_row)
	_placement_summary_label = _make_label("SELECT MODE", 11, UiKit.COL_ACCENT)
	_placement_summary_label.custom_minimum_size.x = 210
	_placement_summary_label.clip_text = true
	status_row.add_child(_placement_summary_label)
	_placement_feedback_label = _make_wrapped_label(
		"Select a catalog part or choose a construction tool. Every placement preview is validated before commitment.",
		12, UiKit.COL_MUTED
	)
	_placement_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_placement_feedback_label.custom_minimum_size.y = 34
	status_row.add_child(_placement_feedback_label)
	_cancel_placement_button = _make_small_button("CANCEL [ESC]", _on_cancel_placement_pressed)
	_cancel_placement_button.tooltip_text = "Leave the active tool and return to Select mode (Escape)."
	_cancel_placement_button.visible = false
	status_row.add_child(_cancel_placement_button)
	var editor_panel := PanelContainer.new()
	editor_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(editor_panel)
	_editor = ShipyardEditor.new()
	_editor.custom_minimum_size = Vector2(420.0, 320.0)
	_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor_panel.add_child(_editor)
	_editor.graph_changed.connect(_on_graph_changed)
	_editor.selection_changed.connect(_on_selection_changed)
	_editor.hover_changed.connect(_on_hover_changed)
	_editor.placement_feedback.connect(_on_placement_feedback)
	_editor.placement_candidate_changed.connect(_on_placement_candidate_changed)
	_editor.depth_offset_changed.connect(_on_editor_depth_offset_changed)
	_editor.view_mode_changed.connect(_on_editor_view_mode_changed)
	_editor.view_layout_changed.connect(_on_view_layout_changed)
	_editor.audit_changed.connect(_on_audit_changed)
	_editor.audit_marker_clicked.connect(_on_audit_marker_clicked)
	_editor.layer_state_changed.connect(_on_layer_state_changed)
	_editor.camera_state_changed.connect(_on_camera_state_changed)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	center.add_child(footer)
	_hover_label = _make_label("Hover a girder for load data.", 12, UiKit.COL_MUTED)
	_hover_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hover_label.clip_text = true
	footer.add_child(_hover_label)
	_selection_label = _make_label("No selection", 12, UiKit.COL_ACCENT)
	_selection_label.custom_minimum_size.x = 140.0
	_selection_label.clip_text = true
	footer.add_child(_selection_label)
	_selection_impact_label = _make_label("", 11, UiKit.COL_WARN)
	_selection_impact_label.visible = false
	footer.add_child(_selection_impact_label)
	_selection_controls = HBoxContainer.new()
	_selection_controls.add_theme_constant_override("separation", 5)
	_selection_controls.visible = false
	footer.add_child(_selection_controls)
	_selection_add_button = _make_small_button("ADD", _on_selection_add_pressed)
	_selection_add_button.tooltip_text = "Add a connected part using the current catalog settings."
	_selection_controls.add_child(_selection_add_button)
	_selection_secondary_button = _make_small_button("MOUNT", _on_selection_secondary_pressed)
	_selection_secondary_button.tooltip_text = "Add from the current catalog selection."
	_selection_controls.add_child(_selection_secondary_button)
	_selection_relocate_button = _make_small_button("RELOCATE", _on_selection_relocate_pressed)
	_selection_relocate_button.tooltip_text = "Move the selected module to another mounting port. Interior clearance and structural rigidity are previewed before commit."
	_selection_controls.add_child(_selection_relocate_button)
	_selection_duplicate_button = _make_small_button("DUPLICATE", _on_selection_duplicate_pressed)
	_selection_duplicate_button.tooltip_text = "Duplicate the selected part (Ctrl+D while selected)."
	_selection_controls.add_child(_selection_duplicate_button)
	_selection_delete_button = _make_small_button("DELETE", _on_selection_delete_pressed)
	_selection_delete_button.tooltip_text = "Delete the selected part (Delete). Ctrl+Z restores it."
	_selection_controls.add_child(_selection_delete_button)
	_tool_buttons[ShipyardEditor.TOOL_SELECT].button_pressed = true
	_sync_overlay_buttons()
	_update_contextual_controls()

func _build_right_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 310
	body.add_child(panel)
	_right_panel = panel
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	panel.add_child(outer)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 4)
	outer.add_child(header_row)
	var header_label := _make_section_label("BLUEPRINT IDENTITY")
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(header_label)
	_right_collapse_button = _make_small_button(">", _on_right_collapse_pressed)
	_right_collapse_button.custom_minimum_size.x = 28
	_right_collapse_button.tooltip_text = "Collapse or expand the blueprint/audit panel."
	header_row.add_child(_right_collapse_button)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	outer.add_child(vbox)
	_right_content = vbox
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Design name"
	_name_edit.max_length = 42
	_name_edit.text_changed.connect(_on_name_changed)
	vbox.add_child(_name_edit)
	var identity_row := HBoxContainer.new()
	identity_row.add_theme_constant_override("separation", 6)
	vbox.add_child(identity_row)
	_metadata_label = _make_label("", 10, UiKit.COL_MUTED)
	_metadata_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_metadata_label.clip_text = true
	identity_row.add_child(_metadata_label)
	_favorite_button = _make_small_button("☆", _on_favorite_pressed)
	_favorite_button.custom_minimum_size.x = 36
	_favorite_button.tooltip_text = "Toggle favorite"
	identity_row.add_child(_favorite_button)
	_hull_title_label = _make_label("", 16, UiKit.COL_TEXT)
	vbox.add_child(_hull_title_label)
	_hull_role_label = _make_body_label("")
	_hull_role_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	_hull_role_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_hull_role_label)
	var metadata_actions := HBoxContainer.new()
	metadata_actions.add_theme_constant_override("separation", 6)
	vbox.add_child(metadata_actions)
	_notes_button = _make_small_button("EDIT NOTES", _on_edit_notes_pressed)
	_notes_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metadata_actions.add_child(_notes_button)
	_tags_button = _make_small_button("EDIT TAGS", _on_edit_tags_pressed)
	_tags_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metadata_actions.add_child(_tags_button)
	vbox.add_child(HSeparator.new())
	_build_subsystem_controls(vbox)
	vbox.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_right_scroll = scroll
	var summary := VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_theme_constant_override("separation", 4)
	scroll.add_child(summary)
	_build_change_preview_panel(summary)
	_build_interior_audit_panel(summary)
	summary.add_child(_make_section_label("LIVE PERFORMANCE"))
	for definition in STAT_DEFINITIONS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 7)
		summary.add_child(row)
		var name_label := _make_label(str(definition[1]), 12, UiKit.COL_MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var value_label := _make_label("--", 12, UiKit.COL_TEXT)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(value_label)
		_stat_labels[str(definition[0])] = value_label
	summary.add_child(HSeparator.new())
	var validation_panel := PanelContainer.new()
	validation_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(validation_panel)
	var validation_content := VBoxContainer.new()
	validation_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	validation_content.add_theme_constant_override("separation", 4)
	validation_panel.add_child(validation_content)
	validation_content.add_child(_make_section_label("STRUCTURAL INTEGRITY"))
	_validation_box = VBoxContainer.new()
	_validation_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_validation_box.add_theme_constant_override("separation", 4)
	validation_content.add_child(_validation_box)
	var cost_row := HBoxContainer.new()
	cost_row.add_theme_constant_override("separation", 18)
	vbox.add_child(cost_row)
	var cost_box := VBoxContainer.new()
	cost_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_row.add_child(cost_box)
	cost_box.add_child(_make_label("TOTAL COST", 10, UiKit.COL_MUTED))
	_cost_label = _make_label("0 cr", 22, UiKit.COL_ACCENT)
	cost_box.add_child(_cost_label)
	var time_box := VBoxContainer.new()
	cost_row.add_child(time_box)
	time_box.add_child(_make_label("BUILD TIME", 10, UiKit.COL_MUTED))
	_time_label = _make_label("0 s", 22, UiKit.COL_TEXT)
	time_box.add_child(_time_label)
	_test_button = Button.new()
	_test_button.text = "TEST SORTIE"
	_test_button.custom_minimum_size.y = 44
	_test_button.add_theme_font_size_override("font_size", 16)
	_style_primary_button(_test_button)
	_test_button.pressed.connect(_on_test_sortie_pressed)
	vbox.add_child(_test_button)

func _build_change_preview_panel(parent: VBoxContainer) -> void:
	_change_preview_panel = PanelContainer.new()
	_change_preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_change_preview_panel.visible = false
	UiKit.apply_variation(_change_preview_panel, "CardPanel")
	parent.add_child(_change_preview_panel)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 4)
	_change_preview_panel.add_child(content)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	content.add_child(header)
	var title := _make_section_label("CHANGE PREVIEW")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_change_preview_title = _make_label("", 10, UiKit.COL_MUTED)
	_change_preview_title.theme_type_variation = &"DataSmallLabel"
	_change_preview_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_change_preview_title.clip_text = true
	header.add_child(_change_preview_title)
	_change_preview_body = VBoxContainer.new()
	_change_preview_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_change_preview_body.add_theme_constant_override("separation", 3)
	content.add_child(_change_preview_body)
	_change_preview_note = _make_wrapped_label("", 10, UiKit.COL_WARN)
	_change_preview_note.theme_type_variation = &"StatusWarnLabel"
	_change_preview_note.visible = false
	content.add_child(_change_preview_note)
	parent.add_child(HSeparator.new())

func _build_subsystem_controls(parent: VBoxContainer) -> void:
	var subsystems: Dictionary = Catalog.shipbuilding.get("subsystems", {})
	var definitions: Dictionary = subsystems.get("definitions", {})
	var order: Array = []
	var raw_order = subsystems.get("order", [])
	if raw_order is Array:
		for entry in raw_order:
			order.append(str(entry))
	if order.is_empty():
		for key in definitions.keys():
			order.append(str(key))
		order.sort()
	var section := VBoxContainer.new()
	section.name = "SubsystemControls"
	section.add_theme_constant_override("separation", 2)
	parent.add_child(section)
	section.add_child(_make_section_label("SUBSYSTEMS"))
	for raw_id in order:
		var subsystem_id := str(raw_id)
		var definition: Dictionary = definitions.get(subsystem_id, {})
		var label_text := str(definition.get("label", subsystem_id.capitalize()))
		var label := _make_label(label_text, 12, UiKit.COL_TEXT)
		label.name = "SubsystemLabel_%s" % subsystem_id
		label.tooltip_text = "Ship components grouped under %s by the subsystem catalog." % label_text
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		section.add_child(label)
		_subsystem_labels[subsystem_id] = label

func _build_interior_audit_panel(parent: VBoxContainer) -> void:
	_interior_audit_panel = PanelContainer.new()
	_interior_audit_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.apply_variation(_interior_audit_panel, "InsetPanel")
	parent.add_child(_interior_audit_panel)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 4)
	_interior_audit_panel.add_child(content)
	content.add_child(_make_section_label("INTERIOR WORK ORDERS"))
	_interior_audit_summary_label = _make_wrapped_label(
		"Open COMPONENTS [I] for the interior view and engineering work orders.",
		11, UiKit.COL_MUTED
	)
	content.add_child(_interior_audit_summary_label)
	_interior_audit_list = VBoxContainer.new()
	_interior_audit_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_interior_audit_list.add_theme_constant_override("separation", 4)
	content.add_child(_interior_audit_list)
	_interior_ack_label = _make_section_label("ACKNOWLEDGED")
	_interior_ack_label.visible = false
	content.add_child(_interior_ack_label)
	_interior_ack_list = VBoxContainer.new()
	_interior_ack_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_interior_ack_list.add_theme_constant_override("separation", 3)
	content.add_child(_interior_ack_list)
	_interior_reroute_button = _make_small_button("REROUTE AUTO CONDUITS", _on_reroute_conduits_pressed)
	_interior_reroute_button.tooltip_text = "Re-route every automatic power/fuel link around non-conduit module footprints and opposite-resource raceways when a clear channel exists. Manual links stay hard-wired."
	content.add_child(_interior_reroute_button)
	parent.add_child(HSeparator.new())

func _select_hull(hull_id: String) -> void:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	if hull.is_empty():
		return
	var record := RosterStore.get_stock_design_for_hull(hull_id)
	if not record.is_empty():
		_load_design_record(str(record.get("id", "")))
		return
	var model := Catalog.make_default_design(hull_id)
	_apply_design_model(model, false, "", hull_id)

func _is_stock_design_active() -> bool:
	return not _current_design_id.is_empty() and RosterStore.is_stock_design(_current_design_id)

func open_design(design_id: String) -> void:
	if _design_list == null:
		return
	if RosterStore.has_design(design_id):
		_load_design_record(design_id)

func _load_design_record(design_id: String) -> void:
	var record := RosterStore.get_design_record(design_id)
	if record.is_empty():
		return
	var model := RosterStore.blueprint_record_to_model(record, Catalog.shipbuilding)
	var load_error := str(record.get("load_error", ""))
	if load_error.is_empty() and model != null:
		load_error = model.load_error
	if not load_error.is_empty() or model == null:
		if load_error.is_empty():
			load_error = "Malformed blueprint data."
		_show_load_error("Blueprint '%s' could not be loaded: %s" % [str(record.get("name", design_id)), load_error])
		return
	_clear_load_error()
	_apply_design_model(model, bool(record.get("is_stock", false)), design_id, str(record.get("hull_class", "")))

func _apply_design_model(model: ShipDesign, is_stock: bool, design_id: String, hull_id: String) -> void:
	_clear_load_error()
	_design = model
	_selected_hull_id = hull_id if not hull_id.is_empty() else _design.hull_id
	_current_design_id = design_id
	_metadata_dirty = false
	_unsaved_draft = false
	_dirty = false
	_has_validation_state = false
	_active_placement_candidate = null
	_reset_change_preview()
	_syncing_ui = true
	_name_edit.text = _design.name
	_syncing_ui = false
	_editor.set_read_only(is_stock)
	_editor.apply_hull_presentation(Catalog.get_hull(str(_design.hull_class)) if _design != null else {})
	_editor.set_design(_design)
	_apply_view_preferences(_design != null and bool(_design.volumetric))
	_editor.mark_saved()
	_editor.set_tool(ShipyardEditor.TOOL_SELECT)
	_sync_overlay_buttons()
	_sync_editor_controls_from_ui()
	_refresh_identity_labels(_selected_hull_id)
	_apply_read_only_ui(is_stock)
	if not design_id.is_empty():
		RosterStore.remember_design(design_id)
	_refresh_calculations()
	if _design_list != null:
		_design_list.refresh(design_id)
	_status_label.text = "Stock preview (read-only). Duplicate to edit." if is_stock else "Design loaded."
	_status_label.add_theme_color_override("font_color", UiKit.COL_WARN if is_stock else UiKit.COL_MUTED)

func _show_load_error(message: String) -> void:
	_load_error_active = true
	_load_error_label.text = "LOAD ERROR  -  %s  The current blueprint was not modified." % message
	_load_error_banner.visible = true
	_stock_banner.visible = false
	_apply_read_only_ui(false)
	_status_label.text = message
	_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
	_placement_feedback_label.text = "Load failed. Repair the blueprint data or choose another design."
	_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_DANGER)

func _clear_load_error() -> void:
	_load_error_active = false
	if _load_error_banner != null:
		_load_error_banner.visible = false
	if _load_error_label != null:
		_load_error_label.text = ""

func _refresh_identity_labels(hull_id: String) -> void:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	_hull_title_label.text = str(hull.get("name", ""))
	_hull_role_label.text = "%s  |  base crew %d / %d" % [str(hull.get("role", "")), int(hull.get("crew_base", 0)), int(hull.get("crew_capacity", 0))]
	var record := RosterStore.get_design_record(_current_design_id)
	var is_stock := bool(record.get("is_stock", false))
	if record.is_empty():
		_metadata_label.text = "UNSAVED DRAFT"
	else:
		_metadata_label.text = "%s  |  ID %s  |  Updated %s" % ["STOCK - READ-ONLY" if is_stock else "CUSTOM", _current_design_id, str(record.get("updated_at", "")).replace("T", " ").substr(0, 16)]
	var favorite := bool(record.get("favorite", false))
	_favorite_button.text = "★" if favorite else "☆"
	_favorite_button.add_theme_color_override("font_color", UiKit.COL_WARN if favorite else UiKit.COL_MUTED)
	_save_as_button.disabled = _design == null
	_notes_button.disabled = is_stock or record.is_empty()
	_tags_button.disabled = is_stock or record.is_empty()

func _apply_read_only_ui(is_stock: bool) -> void:
	var ui_read_only := is_stock or _load_error_active
	_stock_banner.visible = is_stock and not _load_error_active
	_name_edit.editable = not ui_read_only
	for tool in _tool_buttons.keys():
		var button: Button = _tool_buttons[tool]
		button.disabled = ui_read_only and str(tool) != ShipyardEditor.TOOL_SELECT
	for raw_button in _parts_tray_buttons.values():
		if raw_button is Button:
			(raw_button as Button).disabled = ui_read_only
	if _part_search_edit != null:
		_part_search_edit.editable = not ui_read_only
	if _part_filter_option != null:
		_part_filter_option.disabled = ui_read_only
	if _work_plane_option != null:
		_work_plane_option.disabled = ui_read_only
	if _depth_spin != null:
		_depth_spin.editable = not ui_read_only
	if ui_read_only and _editor != null:
		_editor.set_read_only(true)
	if ui_read_only and _tool_buttons.has(ShipyardEditor.TOOL_SELECT):
		_tool_buttons[ShipyardEditor.TOOL_SELECT].button_pressed = true
	_update_selection_action_buttons()
	_update_design_action_buttons()

func _update_design_action_buttons() -> void:
	var is_stock := _is_stock_design_active()
	var has_design := _design != null
	var locked := is_stock or _load_error_active
	_save_button.disabled = not has_design or locked or not _dirty
	_save_as_button.disabled = not has_design or _load_error_active
	_duplicate_button.disabled = _current_design_id.is_empty()
	_rename_button.disabled = _current_design_id.is_empty() or locked
	_delete_button.disabled = _current_design_id.is_empty() or locked
	_favorite_button.disabled = _current_design_id.is_empty()
	_notes_button.disabled = _current_design_id.is_empty() or locked
	_tags_button.disabled = _current_design_id.is_empty() or locked

func _refresh_calculations() -> void:
	if _design == null or _editor == null:
		return
	_compiled = BlueprintCompiler.compile(_design, {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	})
	var compiled_stats = _compiled.get("stats", {})
	_stats = (compiled_stats as Dictionary).duplicate(true) if compiled_stats is Dictionary else {}
	var compiled_geometry = _compiled.get("geometry", {})
	_stats["geometry"] = (compiled_geometry as Dictionary).duplicate(true) if compiled_geometry is Dictionary else {}
	var compiled_validation = _compiled.get("validation", {})
	_validation = (compiled_validation as Dictionary).duplicate(true) if compiled_validation is Dictionary else {}
	if _validation.is_empty():
		_validation = {"valid": false, "errors": _compiled.get("errors", ["Blueprint validation failed."]), "warnings": []}
	_editor.set_stats(_stats)
	_update_stat_labels()
	_update_validation_messages()
	_update_budget_label()
	_cost_label.text = "%d cr" % int(_stats.get("cost", 0))
	_time_label.text = "%.0f s" % float(_stats.get("build_time", 0.0))
	_test_button.disabled = not bool(_validation.get("valid", false))
	_test_button.tooltip_text = "Resolve blueprint errors before Test Sortie." if _test_button.disabled else "Launch a 1v1 Test Sortie with this design and choose a stock enemy on the next screen."
	_sync_history_controls()
	var validation_valid := bool(_validation.get("valid", false))
	if _has_validation_state and validation_valid != _last_validation_valid:
		UiSfx.play_validation_changed(not validation_valid)
	_last_validation_valid = validation_valid
	_has_validation_state = true
	_refresh_change_preview()
	_update_dirty_state()

func _update_stat_labels() -> void:
	_set_stat("mass", "%.1f t" % float(_stats.get("mass", 0.0)))
	_set_stat("edge_mass", "%.1f t" % float(_stats.get("edge_mass", 0.0)))
	_set_stat("panel_mass", "%.1f t" % float(_stats.get("panel_mass", 0.0)))
	_set_stat("module_mass", "%.1f t" % float(_stats.get("module_mass", 0.0)))
	var thrust_vec: Vector3 = _stats.get("thrust_vector", Vector3.ZERO)
	_set_stat("thrust", "%.0f" % float(_stats.get("thrust", 0.0)))
	_set_stat("thrust_vector", "%.0f, %.0f, %.0f" % [thrust_vec.x, thrust_vec.y, thrust_vec.z])
	_set_stat("twr", "%.3f" % float(_stats.get("twr", 0.0)))
	_set_stat("max_speed", "%.1f u/s" % float(_stats.get("max_speed", 0.0)))
	_set_stat("turn_rate", "%.0f deg/s" % float(_stats.get("turn_rate", 0.0)))
	_set_stat("armor", "%.1f" % float(_stats.get("armor", 0.0)))
	var facing_parts := PackedStringArray()
	for raw_facing in _stats.get("defense_facings", []):
		var facing: Dictionary = raw_facing
		facing_parts.append("%s %.0f" % [str(facing.get("id", "")).substr(0, 1).to_upper(), float(facing.get("armor", 0.0))])
	_set_stat("armor_facings", " | ".join(facing_parts))
	_set_stat("shield", "%d | %.1f/s" % [roundi(float(_stats.get("shield_capacity", 0.0))), float(_stats.get("shield_regen", 0.0))])
	_set_stat("hull_hp", "%.0f" % float(_stats.get("hull_hp", 0.0)))
	_set_stat("hull_repair", "%.1f /s" % float(_stats.get("hull_repair", 0.0)))
	var online_dps := float(_stats.get("weapon_dps", 0.0))
	var installed_dps := float(_stats.get("installed_weapon_dps", online_dps))
	var dps_text := "%.1f" % online_dps
	if absf(online_dps - installed_dps) > 0.001:
		dps_text += " (%.1f installed)" % installed_dps
	_set_stat("weapon_dps", dps_text)
	_set_stat("weapon_effective_dps", "%.1f" % float(_stats.get("weapon_effective_dps", 0.0)))
	_set_stat("mounts", "%d turret / %d fixed | %.0f deg/s" % [int(_stats.get("turret_mount_count", 0)), int(_stats.get("fixed_mount_count", 0)), float(_stats.get("average_traversal_deg_per_sec", 0.0))])
	_set_stat("max_weapon_range", "%.0f" % float(_stats.get("max_weapon_range", 0.0)))
	_set_stat("average_accuracy", "%.0f%%" % (float(_stats.get("average_accuracy", 0.0)) * 100.0))
	var power_generated := float(_stats.get("power_generated", 0.0))
	var power_used := float(_stats.get("power_used", 0.0))
	var power_balance := float(_stats.get("power_balance", 0.0))
	var power_color := UiKit.COL_GOOD
	if power_balance < -0.001:
		power_color = UiKit.COL_DANGER
	elif power_generated > 0.0 and power_used / power_generated > 0.95:
		power_color = UiKit.COL_WARN
	_set_stat("power", "%d / %d (%s)" % [roundi(power_used), roundi(power_generated), _signed_number(power_balance)], power_color)
	var usable_fuel := float(_stats.get("usable_fuel", 0.0))
	var fuel_capacity := float(_stats.get("fuel_capacity", 0.0))
	var fuel_connected := bool(_stats.get("fuel_connected", false))
	var fuel_color := UiKit.COL_GOOD if fuel_connected else UiKit.COL_WARN
	_set_stat("fuel", "%.1f / %.1f t (%s)" % [usable_fuel, fuel_capacity, "linked" if fuel_connected else "no route"], fuel_color)
	var redundancy: Dictionary = _stats.get("fuel_feed_redundancy", {}) if _stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	var feed_mode := str(redundancy.get("mode", ""))
	var feed_count := int(redundancy.get("engine_feed_count", 0))
	var trunk_count := int(redundancy.get("shared_trunk_count", 0))
	if feed_count <= 0:
		_set_stat("fuel_feeds", "no engine feed", UiKit.COL_MUTED)
	elif feed_mode == "shared":
		_set_stat("fuel_feeds", "shared (%d trunk%s)" % [trunk_count, "" if trunk_count == 1 else "s"], UiKit.COL_WARN)
	else:
		_set_stat("fuel_feeds", "independent (%d feeds)" % feed_count, UiKit.COL_GOOD)
	var delta_v := float(_stats.get("delta_v", 0.0))
	var weighted_isp := float(_stats.get("weighted_isp", 0.0))
	_set_stat("delta_v", "%.0f m/s  |  Isp %.0f s" % [delta_v, weighted_isp], UiKit.COL_GOOD if delta_v > 0.0 else UiKit.COL_WARN)
	var connectivity: Dictionary = _stats.get("connectivity", {})
	var power_consumers := int(connectivity.get("power_consumer_count", 0))
	var powered_consumers := int(connectivity.get("powered_consumer_count", 0))
	var engines := int(connectivity.get("engine_count", 0))
	var connected_engines := int(connectivity.get("connected_engine_count", 0))
	var active_links := int(connectivity.get("active_link_count", 0))
	var blocked_links := int(connectivity.get("blocked_link_count", 0))
	var connectivity_color := UiKit.COL_GOOD
	if blocked_links > 0 or powered_consumers < power_consumers or (engines > 0 and connected_engines < engines):
		connectivity_color = UiKit.COL_WARN
	var connectivity_text := "Power %d/%d | Fuel %d/%d | Links %d" % [powered_consumers, power_consumers, connected_engines, engines, active_links]
	if blocked_links > 0:
		connectivity_text += " (%d blocked)" % blocked_links
	_set_stat("connectivity", connectivity_text, connectivity_color)
	var crew_used := int(_stats.get("crew_used", 0))
	var crew_capacity := int(_stats.get("crew_capacity", 0))
	_set_stat("crew", "%d / %d" % [crew_used, crew_capacity], UiKit.COL_DANGER if crew_used > crew_capacity else UiKit.COL_TEXT)
	_set_stat("structure", "%d / %d / %d" % [int(_stats.get("node_count", 0)), int(_stats.get("edge_count", 0)), int(_stats.get("panel_count", 0))])
	var load_result: Dictionary = _stats.get("load_result", {})
	var stress_color := UiKit.COL_GOOD
	if not load_result.get("overstressed_edges", []).is_empty():
		stress_color = UiKit.COL_DANGER
	elif not load_result.get("marginal_edges", []).is_empty():
		stress_color = UiKit.COL_WARN
	_set_stat("max_stress", "%.2f" % float(_stats.get("max_stress_ratio", 0.0)), stress_color)

func _update_budget_label() -> void:
	var budget: Dictionary = _stats.get("budget", {})
	_budget_label.text = "Budget: %d/%d nodes | %d/%d edges | %d/%d modules\nMass %.1f/%.1f t | Cost %d/%d cr" % [
		int(_stats.get("node_count", 0)), int(budget.get("max_nodes", 0)),
		int(_stats.get("edge_count", 0)), int(budget.get("max_edges", 0)),
		int(_stats.get("module_count", 0)), int(budget.get("max_module_slots", 0)),
		float(_stats.get("mass", 0.0)), float(budget.get("max_mass", 0.0)),
		int(_stats.get("cost", 0)), int(budget.get("max_cost", 0))
	]

func _update_validation_messages() -> void:
	_clear_children(_validation_box)
	var errors: Array = _validation.get("errors", [])
	var warnings: Array = _validation.get("warnings", [])
	if errors.is_empty() and warnings.is_empty():
		_validation_box.add_child(_make_wrapped_label("Flight-ready: no blocking issues.", 13, UiKit.COL_GOOD))
	for message in errors:
		_validation_box.add_child(_make_wrapped_label("ERROR: %s" % str(message), 13, UiKit.COL_DANGER))
	for message in warnings:
		_validation_box.add_child(_make_wrapped_label("WARN: %s" % str(message), 13, UiKit.COL_WARN))

func _on_placement_candidate_changed(candidate) -> void:
	_active_placement_candidate = candidate
	if _hovered_work_order.is_empty():
		_refresh_change_preview()

func _reset_change_preview() -> void:
	_hovered_work_order = {}
	if _editor != null:
		_editor.clear_work_order_hover()
	_change_preview_signature = ""
	_change_preview_structure_signature = ""
	if _change_preview_body != null:
		_clear_children(_change_preview_body)
	_change_preview_rows.clear()
	_hide_change_preview()

func _candidate_action_title(candidate) -> String:
	if _editor != null and _editor.is_relocating_module():
		return "RELOCATE MODULE · %s" % _editor.get_relocating_module_id().to_upper()
	if candidate == null:
		return ""
	return str(candidate.action).replace("_", " ").to_upper()

func _refresh_change_preview() -> void:
	if _change_preview_panel == null or _editor == null:
		return
	var preview: Dictionary = {}
	var action_title := ""
	var note := ""
	if not _hovered_work_order.is_empty():
		action_title = "WORK ORDER · %s" % str(_hovered_work_order.get("title", ""))
		var result: Dictionary = _editor.get_work_order_preview(_hovered_work_order)
		if bool(result.get("ok", false)):
			var candidate_preview = result.get("preview", {})
			if candidate_preview is Dictionary and bool((candidate_preview as Dictionary).get("ok", false)):
				preview = candidate_preview
				var plan = result.get("plan", {})
				if plan is Dictionary and bool((plan as Dictionary).get("fallback_through_module", false)):
					note = "Route still crosses a module; consider RELOCATE MODULE."
			elif bool(result.get("guided", false)):
				note = "Guided relocation: choose a destination port in the viewport."
			elif bool(result.get("no_change", false)):
				note = "Locate only — no blueprint change."
		else:
			note = str(result.get("reason", "No automatic fix is available."))
	elif _active_placement_candidate != null and bool(_active_placement_candidate.valid):
		action_title = _candidate_action_title(_active_placement_candidate)
		preview = _editor.get_change_preview_for_candidate(_active_placement_candidate)
	if preview.is_empty() or not bool(preview.get("ok", false)):
		_hide_change_preview()
		return
	_show_change_preview(preview, action_title, note)

func _preview_structure_signature(preview: Dictionary) -> String:
	var parts: Array[String] = []
	for raw_section in preview.get("sections", []):
		if not (raw_section is Dictionary):
			continue
		var section: Dictionary = raw_section
		var section_id := str(section.get("id", ""))
		parts.append("S:%s" % section_id)
		for raw_row in section.get("rows", []):
			if raw_row is Dictionary:
				parts.append("R:%s:%s" % [str((raw_row as Dictionary).get("key", "")), str((raw_row as Dictionary).get("kind", "row"))])
		if section_id == "interior":
			parts.append("V:%s" % ("1" if not str(section.get("verdict_text", "")).is_empty() else "0"))
			var links = section.get("links", [])
			parts.append("L:%s" % ("1" if links is Array and not (links as Array).is_empty() else "0"))
	return "|".join(parts)

func _configure_preview_link_label(link_label: Label, link_entry: Dictionary) -> void:
	var mass_delta := float(link_entry.get("mass_delta", 0.0))
	var cost_delta := float(link_entry.get("cost_delta", 0.0))
	var disposition := str(link_entry.get("disposition", ""))
	match disposition:
		"rerouted":
			link_label.text = "REROUTED %s → %s | %+.1f t | %+d cr" % [
				str(link_entry.get("old_link_id", "")), str(link_entry.get("new_link_id", "")),
				mass_delta, roundi(cost_delta)]
		"removed", "dropped":
			link_label.text = "REMOVED %s | %+.1f t | %+d cr" % [
				str(link_entry.get("old_link_id", link_entry.get("id", ""))),
				mass_delta, roundi(cost_delta)]
		_:
			link_label.text = "KEPT %s | %s | %+.1f t | %+d cr" % [
				str(link_entry.get("old_link_id", link_entry.get("id", ""))),
				str(link_entry.get("resource_type", "link")),
				mass_delta, roundi(cost_delta)]
	link_label.theme_type_variation = &"DataSmallLabel"
	link_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_label.clip_text = true
	if absf(mass_delta) > 0.000001 or absf(cost_delta) > 0.000001:
		link_label.add_theme_color_override("font_color", UiKit.COL_GOOD if mass_delta < 0.0 else UiKit.COL_DANGER)
	else:
		link_label.remove_theme_color_override("font_color")

func _update_preview_links(links_info: Dictionary, links: Array, link_summary: String) -> void:
	var container = links_info.get("row", null)
	if not (container is VBoxContainer) or not is_instance_valid(container):
		return
	var link_labels: Array = links_info.get("labels", [])
	var used := 0
	for raw_link in links:
		if not (raw_link is Dictionary):
			continue
		var link_entry: Dictionary = raw_link
		var link_label: Label = null
		if used < link_labels.size():
			link_label = link_labels[used]
		else:
			link_label = Label.new()
			(container as VBoxContainer).add_child(link_label)
			link_labels.append(link_label)
		_configure_preview_link_label(link_label, link_entry)
		link_label.visible = true
		used += 1
	for index in range(used, link_labels.size()):
		var stale_label = link_labels[index]
		if stale_label is Label and is_instance_valid(stale_label):
			(stale_label as Label).visible = false
	links_info["labels"] = link_labels
	links_info["summary"] = link_summary
	links_info["links"] = links

func _update_change_preview_in_place(preview: Dictionary, action_title: String, note: String) -> void:
	_change_preview_panel.visible = true
	_change_preview_title.text = action_title
	if _change_preview_note != null:
		_change_preview_note.text = note
		_change_preview_note.visible = not note.is_empty()
	for raw_section in preview.get("sections", []):
		if not (raw_section is Dictionary):
			continue
		var section: Dictionary = raw_section
		var section_id := str(section.get("id", ""))
		for raw_row in section.get("rows", []):
			if not (raw_row is Dictionary):
				continue
			var row: Dictionary = raw_row
			var key := str(row.get("key", ""))
			var info: Dictionary = _change_preview_rows.get(key, {})
			if info.is_empty():
				continue
			info["data"] = row
			var value_label = info.get("value", null)
			if value_label is Label:
				var new_text := str(row.get("display_text", ""))
				var new_variation := StringName(ChangePreviewScript.value_label_variation(str(row.get("verdict", "even"))))
				if (value_label as Label).text != new_text:
					(value_label as Label).text = new_text
				if (value_label as Label).theme_type_variation != new_variation:
					(value_label as Label).theme_type_variation = new_variation
			var gauge = info.get("gauge", null)
			if gauge is ProgressBar:
				var verdict := str(row.get("verdict", "even"))
				var gauge_variation := ChangePreviewScript.direction_variation(verdict)
				if key == "max_stress_ratio" and float(row.get("after", 0.0)) >= 1.0:
					gauge_variation = "GaugeDanger"
				var gauge_control: ProgressBar = gauge
				var gauge_name := StringName(gauge_variation)
				if gauge_control.theme_type_variation != gauge_name:
					gauge_control.theme_type_variation = gauge_name
				var gauge_new := clampf(float(row.get("gauge_value", 0.0)), 0.0, 1.0)
				if not is_equal_approx(gauge_control.value, gauge_new):
					gauge_control.value = gauge_new
		if section_id == "interior":
			var verdict_text := str(section.get("verdict_text", ""))
			var verdict_info: Dictionary = _change_preview_rows.get("__verdict__", {})
			var verdict_label = verdict_info.get("value", null)
			if verdict_label is Label and not verdict_text.is_empty():
				(verdict_label as Label).text = verdict_text
				(verdict_label as Label).theme_type_variation = StringName(ChangePreviewScript.verdict_variation(str(section.get("verdict", "mixed"))))
			var links = section.get("links", [])
			var links_info: Dictionary = _change_preview_rows.get("__links__", {})
			if links is Array and not (links as Array).is_empty() and not links_info.is_empty():
				_update_preview_links(links_info, links, str(section.get("link_summary", "")))

func _show_change_preview(preview: Dictionary, action_title: String, note: String = "") -> void:
	var signature := "%s|%s|%s|%s|%s|%s" % [
		action_title, note, str(preview.get("verdict", "")),
		str(preview.get("compact_summary", "")), JSON.stringify(preview.get("rows_by_key", {})),
		JSON.stringify(preview.get("link_changes", {}))
	]
	var structure_signature := _preview_structure_signature(preview)
	_change_preview_panel.visible = true
	_change_preview_title.text = action_title
	if _change_preview_note != null:
		_change_preview_note.text = note
		_change_preview_note.visible = not note.is_empty()
	if signature == _change_preview_signature and not _change_preview_rows.is_empty():
		return
	if structure_signature == _change_preview_structure_signature and not _change_preview_rows.is_empty():
		_change_preview_signature = signature
		_update_change_preview_in_place(preview, action_title, note)
		return
	_change_preview_signature = signature
	_change_preview_structure_signature = structure_signature
	_clear_children(_change_preview_body)
	_change_preview_rows.clear()
	for raw_section in preview.get("sections", []):
		if not (raw_section is Dictionary):
			continue
		var section: Dictionary = raw_section
		var section_id := str(section.get("id", ""))
		_change_preview_body.add_child(_make_section_label(str(section.get("label", section_id.to_upper()))))
		for raw_row in section.get("rows", []):
			if not (raw_row is Dictionary):
				continue
			var row: Dictionary = raw_row
			if str(row.get("kind", "row")) == "gauge":
				_change_preview_body.add_child(_build_gauge_row(row, section_id))
			else:
				_change_preview_body.add_child(_build_performance_row(row, section_id))
		if section_id == "interior":
			var verdict_text := str(section.get("verdict_text", ""))
			if not verdict_text.is_empty():
				var verdict_label := Label.new()
				verdict_label.text = verdict_text
				verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				verdict_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var verdict_key := str(section.get("verdict", "mixed"))
				verdict_label.theme_type_variation = StringName(ChangePreviewScript.verdict_variation(verdict_key))
				_change_preview_body.add_child(verdict_label)
				_change_preview_rows["__verdict__"] = {"row": verdict_label, "value": verdict_label, "section": "interior", "kind": "verdict"}
			var links = section.get("links", [])
			if links is Array and not (links as Array).is_empty():
				var link_summary := str(section.get("link_summary", ""))
				var links_container := VBoxContainer.new()
				links_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				links_container.add_theme_constant_override("separation", 1)
				_change_preview_body.add_child(links_container)
				var link_labels: Array[Label] = []
				for raw_link in links:
					if not (raw_link is Dictionary):
						continue
					var link_entry: Dictionary = raw_link
					var link_label := Label.new()
					_configure_preview_link_label(link_label, link_entry)
					links_container.add_child(link_label)
					link_labels.append(link_label)
				_change_preview_rows["__links__"] = {
					"row": links_container, "labels": link_labels, "section": "interior",
					"kind": "links", "summary": link_summary, "links": links
				}

func _build_performance_row(row: Dictionary, section_id: String) -> HBoxContainer:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 7)
	var name_label := Label.new()
	name_label.text = str(row.get("label", ""))
	name_label.theme_type_variation = &"MutedLabel"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	container.add_child(name_label)
	var value_label := Label.new()
	value_label.text = str(row.get("display_text", ""))
	value_label.theme_type_variation = StringName(ChangePreviewScript.value_label_variation(str(row.get("verdict", "even"))))
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.clip_text = true
	container.add_child(value_label)
	_change_preview_rows[str(row.get("key", ""))] = {
		"row": container, "name": name_label, "value": value_label, "gauge": null,
		"section": section_id, "kind": "row", "data": row
	}
	return container

func _build_gauge_row(row: Dictionary, section_id: String) -> HBoxContainer:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 6)
	var name_label := Label.new()
	name_label.text = str(row.get("label", ""))
	name_label.theme_type_variation = &"MutedLabel"
	name_label.custom_minimum_size.x = 102
	name_label.clip_text = true
	container.add_child(name_label)
	var verdict := str(row.get("verdict", "even"))
	var gauge_variation := ChangePreviewScript.direction_variation(verdict)
	if str(row.get("key", "")) == "max_stress_ratio" and float(row.get("after", 0.0)) >= 1.0:
		gauge_variation = "GaugeDanger"
	var gauge := ProgressBar.new()
	gauge.theme_type_variation = StringName(gauge_variation)
	gauge.show_percentage = false
	gauge.min_value = 0.0
	gauge.max_value = 1.0
	gauge.step = 0.001
	gauge.value = clampf(float(row.get("gauge_value", 0.0)), 0.0, 1.0)
	gauge.custom_minimum_size = Vector2(54.0, 10.0)
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	container.add_child(gauge)
	var value_label := Label.new()
	value_label.text = str(row.get("display_text", ""))
	value_label.theme_type_variation = StringName(ChangePreviewScript.value_label_variation(verdict))
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.clip_text = true
	container.add_child(value_label)
	_change_preview_rows[str(row.get("key", ""))] = {
		"row": container, "name": name_label, "value": value_label, "gauge": gauge,
		"section": section_id, "kind": "gauge", "data": row
	}
	return container

func _hide_change_preview() -> void:
	if _change_preview_panel != null:
		_change_preview_panel.visible = false
	_change_preview_signature = ""
	_change_preview_structure_signature = ""
	if _change_preview_note != null:
		_change_preview_note.visible = false
		_change_preview_note.text = ""

func _on_graph_changed() -> void:
	if not _is_stock_design_active() and not _load_error_active:
		_update_dirty_state()
	_refresh_calculations()
	_update_contextual_controls()

func _on_selection_changed(object_type: String, object_id: String) -> void:
	_sync_tool_buttons()
	if object_type.is_empty():
		_selection_label.text = "No selection"
		if not _focused_work_order_key.is_empty():
			_focused_work_order_key = ""
			_hovered_work_order = {}
			if _editor != null:
				_editor.clear_work_order_hover()
			_refresh_change_preview()
		_update_selection_action_buttons()
		_update_contextual_controls()
		return
	_selection_label.text = _selection_display_text(object_type, object_id)
	_syncing_ui = true
	if object_type == "edge":
		for edge in _design.edges:
			if str(edge.get("id", "")) == object_id:
				var material_id := str(edge.get("material", ""))
				var girder_type := str(edge.get("girder_type", ""))
				_sync_option_by_metadata(_material_option, material_id)
				_sync_option_by_metadata(_girder_option, girder_type)
				if _editor != null:
					_editor.selected_material = material_id
					_editor.selected_girder_type = girder_type
				break
	elif object_type == "panel":
		for panel in _design.panels:
			if str(panel.get("id", "")) == object_id:
				var panel_face := str(panel.get("face", "+z"))
				var panel_material := str(panel.get("material", "steel"))
				var panel_thickness := float(panel.get("thickness", 0.1))
				_sync_option_by_metadata(_panel_face_option, panel_face)
				_sync_option_by_metadata(_panel_material_option, panel_material)
				_panel_thickness_spin.value = panel_thickness
				if _editor != null:
					_editor.selected_panel_face = panel_face
					_editor.selected_panel_material = panel_material
					_editor.selected_panel_thickness = panel_thickness
				break
	elif object_type == "module":
		for module in _design.modules:
			if str(module.get("id", "")) == object_id:
				var module_type := str(module.get("type", ""))
				_sync_option_by_metadata(_module_option, module_type)
				var normal := ModuleMountSystem.parse_normal(module.get("normal", "+x"))
				var normal_face := SkeletonGraph.normal_to_face(normal)
				_sync_option_by_metadata(_normal_option, normal_face)
				if _editor != null:
					_editor.selected_module_type = module_type
					_editor.selected_mount_normal = normal_face
				_update_module_summary()
				break
	_sync_parts_tray_selection()
	_syncing_ui = false
	_update_selection_action_buttons()
	_update_contextual_controls()

func _selection_display_text(object_type: String, object_id: String) -> String:
	match object_type:
		"node":
			return "JOINT %s" % object_id
		"edge":
			for edge in _design.edges:
				if str(edge.get("id", "")) == object_id:
					return "GIRDER %s | %s / %s" % [
						object_id,
						str(edge.get("girder_type", "i_beam")).replace("_", " ").to_upper(),
						str(edge.get("material", "steel")).to_upper()
					]
			return "GIRDER %s" % object_id
		"panel":
			for panel in _design.panels:
				if str(panel.get("id", "")) == object_id:
					return "PANEL %s | %s %s" % [
						object_id,
						str(panel.get("material", "steel")).to_upper(),
						str(panel.get("face", "+z")).to_upper()
					]
			return "PANEL %s" % object_id
		"module":
			for module in _design.modules:
				if str(module.get("id", "")) == object_id:
					var component_id := str(module.get("type", ""))
					var component: Dictionary = Catalog.get_component(component_id)
					return "MODULE %s | %s" % [object_id, str(component.get("name", component_id)).to_upper()]
			return "MODULE %s" % object_id
		"link":
			for link in _design.links:
				if str(link.get("id", "")) == object_id:
					return "CONDUIT %s | %s" % [object_id, str(link.get("resource_type", "link")).to_upper()]
			return "CONDUIT %s" % object_id
	return "%s %s" % [object_type.to_upper(), object_id]

func get_focused_work_order_key() -> String:
	return _focused_work_order_key

func _on_audit_marker_clicked(finding_id: String) -> void:
	if finding_id.is_empty():
		return
	var found_order: Dictionary = {}
	for raw_order in _work_order_set.get("orders", []):
		if not (raw_order is Dictionary):
			continue
		var order: Dictionary = raw_order
		if str(order.get("finding_id", "")) == finding_id:
			found_order = order
			break
	if found_order.is_empty():
		for raw_order in _work_order_set.get("orders", []):
			if raw_order is Dictionary and str((raw_order as Dictionary).get("key", "")) == finding_id:
				found_order = raw_order
				break
	if found_order.is_empty():
		return
	var key := str(found_order.get("key", ""))
	_focused_work_order_key = key
	_hovered_work_order = found_order
	var card_info: Dictionary = _work_order_cards.get(key, _acknowledged_cards.get(key, {}))
	var card = card_info.get("card", null)
	if card is Control and is_instance_valid(card):
		var scroll_node: Node = card
		var target_scroll: ScrollContainer = null
		while scroll_node != null:
			if scroll_node is ScrollContainer:
				target_scroll = scroll_node as ScrollContainer
				break
			scroll_node = scroll_node.get_parent()
		if target_scroll == null:
			target_scroll = _right_scroll
		if target_scroll != null and target_scroll.is_ancestor_of(card as Control):
			target_scroll.ensure_control_visible(card as Control)
	if _editor != null:
		_editor.set_work_order_hover(
			str(found_order.get("object_type", "")), str(found_order.get("object_id", "")),
			str(found_order.get("related_type", "")), str(found_order.get("related_id", ""))
		)
	_refresh_change_preview()
	_status_label.text = "Marker: %s — %s" % [
		str(found_order.get("title", "FINDING")), str(found_order.get("why", ""))]
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _on_hover_changed(text: String) -> void:
	_hover_label.text = text if not text.is_empty() else "Hover a girder for material, load, stress, and fatigue data."

func _on_tool_pressed(tool: String) -> void:
	if _editor == null:
		return
	_editor.set_tool(tool)
	_sync_tool_buttons()
	_update_contextual_controls()
	_update_part_info()

func _on_builder_controls_changed(_index: int = 0) -> void:
	if _syncing_ui or _editor == null:
		return
	var material_id := _selected_metadata(_material_option, "steel")
	var girder_type := _selected_metadata(_girder_option, "i_beam")
	var panel_face := _selected_metadata(_panel_face_option, "+z")
	var panel_material := _selected_metadata(_panel_material_option, "steel")
	var module_id := _selected_metadata(_module_option, "")
	var normal_face := _selected_metadata(_normal_option, "+x")
	_editor.selected_material = material_id
	_editor.selected_girder_type = girder_type
	_editor.selected_panel_face = panel_face
	_editor.selected_panel_material = panel_material
	_editor.selected_panel_thickness = float(_panel_thickness_spin.value)
	_editor.selected_module_type = module_id
	_editor.selected_mount_normal = normal_face
	_update_module_summary()
	_editor.refresh_port_indicators()
	_sync_parts_tray_selection()
	if _editor.selection_type == "edge":
		_editor.update_selected_edge(material_id, girder_type)
	elif _editor.selection_type == "panel":
		_editor.update_selected_panel(panel_face, panel_material, float(_panel_thickness_spin.value))
	elif _editor.selection_type == "module":
		_editor.update_selected_module(module_id, normal_face)
	_update_part_info()
	_update_contextual_controls()
	if _editor.is_placement_active() and not _is_stock_design_active() and not _load_error_active:
		_editor.show_selected_part_preview()

func _on_panel_thickness_changed(_value: float) -> void:
	if _syncing_ui or _editor == null:
		return
	var panel_face := _selected_metadata(_panel_face_option, "+z")
	var panel_material := _selected_metadata(_panel_material_option, "steel")
	var panel_thickness := float(_panel_thickness_spin.value)
	_editor.selected_panel_face = panel_face
	_editor.selected_panel_material = panel_material
	_editor.selected_panel_thickness = panel_thickness
	if _editor.selection_type == "panel":
		_editor.update_selected_panel(panel_face, panel_material, panel_thickness)
	_update_part_info()
	_update_contextual_controls()
	if _editor.is_placement_active() and not _is_stock_design_active() and not _load_error_active:
		_editor.show_selected_part_preview()

func _sync_editor_controls_from_ui() -> void:
	if _editor == null:
		return
	_editor.selected_material = _selected_metadata(_material_option, "steel")
	_editor.selected_girder_type = _selected_metadata(_girder_option, "i_beam")
	_editor.selected_panel_face = _selected_metadata(_panel_face_option, "+z")
	_editor.selected_panel_material = _selected_metadata(_panel_material_option, "steel")
	_editor.selected_panel_thickness = float(_panel_thickness_spin.value)
	_editor.selected_module_type = _selected_metadata(_module_option, "")
	_editor.selected_mount_normal = _selected_metadata(_normal_option, "+x")
	_update_module_summary()
	_sync_parts_tray_selection()
	_sync_tool_buttons()
	_update_contextual_controls()

func _on_depth_changed(value: float) -> void:
	if _editor != null:
		_editor.set_depth_offset(value)
		_update_placement_summary()

func _on_editor_depth_offset_changed(value: float) -> void:
	if _depth_spin == null:
		return
	_syncing_ui = true
	if not is_equal_approx(_depth_spin.value, value):
		_depth_spin.value = value
	_syncing_ui = false
	_update_placement_summary()

func _on_work_plane_selected(index: int) -> void:
	if _editor == null or _syncing_ui:
		return
	var plane_name := str(_work_plane_option.get_item_metadata(index))
	if plane_name.is_empty():
		return
	_editor.set_work_plane(plane_name)
	_editor.set_depth_offset(float(_depth_spin.value))
	_update_work_plane_label()
	_update_contextual_controls()
	_editor.show_selected_part_preview()

func _update_work_plane_label() -> void:
	if _depth_label == null or _editor == null:
		return
	var axis := str(WORK_PLANE_DEPTH_AXES.get(_editor.work_plane, "Z"))
	_depth_label.text = "Build Plane Depth (%s)" % axis

func _on_selection_duplicate_pressed() -> void:
	if _editor == null:
		return
	var selected_text := _selection_display_text(_editor.selection_type, _editor.selection_id)
	var result: Dictionary = _editor.duplicate_selection()
	if not bool(result.get("ok", false)):
		var message := str(result.get("message", "Nothing selected to duplicate."))
		_show_action_feedback("Duplicate blocked.", message, UiKit.COL_DANGER)
	else:
		_show_action_feedback(
			"Duplicated %s." % selected_text,
			"Duplicated %s. Ctrl+Z restores the prior layout." % selected_text,
			UiKit.COL_GOOD
		)

func _on_selection_delete_pressed() -> void:
	if _editor == null:
		return
	if _editor.active_tool != ShipyardEditor.TOOL_SELECT:
		return
	var impact: Dictionary = _editor.get_delete_impact()
	var selected_text := _selection_display_text(_editor.selection_type, _editor.selection_id)
	if _editor.delete_selection():
		var dependent_count := int(impact.get("dependent_count", 0))
		var detail := "Deleted %s. Ctrl+Z restores it." % selected_text if dependent_count <= 0 else "Deleted %s and %d dependent part%s. Ctrl+Z restores the full structure." % [selected_text, dependent_count, "" if dependent_count == 1 else "s"]
		_show_action_feedback("Deleted %s%s." % [selected_text, "" if dependent_count <= 0 else " +%d" % dependent_count], detail, UiKit.COL_GOOD)
	else:
		var blocked_reason := str(impact.get("blocked_reason", "The selected part could not be deleted."))
		_show_action_feedback("Delete blocked.", blocked_reason, UiKit.COL_DANGER)
		_sync_history_controls()

func _on_selection_add_pressed() -> void:
	if _editor == null or _editor.read_only or _editor.selection_type.is_empty():
		return
	match _editor.selection_type:
		"node":
			if _editor.begin_girder_from_selection():
				_sync_tool_buttons()
				_update_contextual_controls()
		"edge":
			var face := _selected_metadata(_panel_face_option, _editor.selected_panel_face)
			var material_id := _selected_metadata(_panel_material_option, _editor.selected_panel_material)
			var thickness := float(_panel_thickness_spin.value)
			_editor.plate_edge(_editor.selection_id, face, material_id, thickness)
		"module":
			if _editor.start_linking_from_selection():
				_sync_tool_buttons()
				_update_contextual_controls()

func _on_selection_secondary_pressed() -> void:
	if _editor == null or _editor.read_only or _editor.selection_type.is_empty():
		return
	match _editor.selection_type:
		"node":
			var component_id := _selected_metadata(_module_option, _editor.selected_module_type)
			var normal_face := _selected_metadata(_normal_option, _editor.selected_mount_normal)
			var result := _editor.mount_module(_editor.selection_id, component_id, normal_face)
			if result.is_empty():
				_status_label.text = "Could not mount %s on this joint." % component_id
				_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		"edge":
			if _editor.begin_girder_from_selection():
				_sync_tool_buttons()
				_update_contextual_controls()

func _on_cancel_placement_pressed() -> void:
	if _editor == null or not _editor.cancel_placement():
		return
	_sync_tool_buttons()
	_update_contextual_controls()
	_status_label.text = "Placement cancelled. Select mode restored."
	_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _on_undo_pressed() -> void:
	if _editor != null and _editor.can_undo():
		var label := _editor.get_undo_label()
		if _editor.undo():
			_show_action_feedback("Undo: %s." % label, "Undid %s. Any restorable selection was reselected." % label, UiKit.COL_ACCENT)
			_sync_history_controls()
		_update_dirty_state()

func _on_redo_pressed() -> void:
	if _editor != null and _editor.can_redo():
		var label := _editor.get_redo_label()
		if _editor.redo():
			_show_action_feedback("Redo: %s." % label, "Reapplied %s." % label, UiKit.COL_ACCENT)
			_sync_history_controls()
		_update_dirty_state()

func _show_action_feedback(short_text: String, detail: String, color: Color) -> void:
	if _status_label != null:
		_status_label.text = short_text
		_status_label.tooltip_text = detail
		_status_label.add_theme_color_override("font_color", color)
	if _placement_feedback_label != null:
		_placement_feedback_label.text = detail
		_placement_feedback_label.add_theme_color_override("font_color", color)

func _on_debug_pressed() -> void:
	if _editor == null:
		return
	_editor.toggle_debug_overlay()
	_debug_button.text = "DEBUG ON" if _editor.debug_enabled else "DEBUG OFF"

func _on_network_pressed() -> void:
	if _editor == null:
		return
	_editor.toggle_network_overlay()
	_sync_overlay_buttons()
	_status_label.text = "Conduits layer: %s." % ("ON" if _editor.network_overlay_enabled else "OFF")
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _on_port_pressed() -> void:
	if _editor == null:
		return
	_editor.toggle_port_overlay()
	_sync_overlay_buttons()
	_status_label.text = "Ports layer: %s." % ("ON" if _editor.port_overlay_enabled else "OFF")
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _sync_overlay_buttons() -> void:
	if _editor == null:
		return
	_editor._sync_layer_controls()
	_sync_components_button()

func _sync_components_button() -> void:
	if _editor == null:
		return
	var components_mode := _editor.is_components_mode()
	if _components_button != null:
		_components_button.set_pressed_no_signal(components_mode)
		_components_button.text = "COMPONENTS ON [I]" if components_mode else "COMPONENTS [I]"
	if _build_tab_button != null:
		_build_tab_button.set_pressed_no_signal(not components_mode)

func _on_build_tab_pressed() -> void:
	if _syncing_ui or _editor == null:
		return
	_editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)

func _on_components_toggled(pressed: bool) -> void:
	if _syncing_ui or _editor == null:
		return
	_editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS if pressed else ShipyardEditor.VIEW_EXTERIOR)

func _on_view_layout_changed(mode: String) -> void:
	_sync_components_button()
	_sync_view_controls()
	_refresh_interior_audit()
	_update_contextual_controls()
	if mode == ShipyardEditor.VIEW_COMPONENTS:
		_status_label.text = "COMPONENTS workspace: audit, work orders, relocation and layers. MMB drag orbit | view triad ring rolls | Wheel zoom."
		_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
		if _placement_feedback_label != null:
			_placement_feedback_label.text = "Direct inspection: switch Shell modes in the layers strip (Cutaway peels the hull), lay conduit/work-order filters, and RELOCATE a module to trade interior clearance against structural rigidity."
			_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	else:
		_status_label.text = "BUILD workspace restored."
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	_persist_workspace_state()

func _on_layer_state_changed(state: Dictionary) -> void:
	var filter_signature := "%s|%s" % [str(bool(state.get("markers", true))), JSON.stringify(state.get("marker_rule_filters", {}))]
	if filter_signature != _last_layer_filter_signature:
		_last_layer_filter_signature = filter_signature
		_refresh_interior_audit()
	_persist_workspace_state()

func _on_camera_state_changed(_state: Dictionary) -> void:
	_persist_workspace_state()

func _workspace_snapshot() -> Dictionary:
	if _editor == null:
		return {}
	var prefs := RosterStore.get_workspace_prefs()
	prefs["active_tab"] = "components" if _editor.is_components_mode() else "build"
	prefs["layers"] = _editor.get_layer_state()
	prefs["camera_preset"] = _editor.get_camera_preset()
	prefs["camera_roll"] = _editor._camera.roll if _editor._camera != null else 0.0
	prefs["panel_collapsed"] = {"left": _left_collapsed, "right": _right_collapsed}
	return prefs

func _persist_workspace_state() -> void:
	if _persisting_workspace or _editor == null:
		return
	var snapshot := _workspace_snapshot()
	if snapshot.is_empty():
		return
	_persisting_workspace = true
	RosterStore.set_shipyard_view_prefs(snapshot, false)
	if not _workspace_save_queued:
		_workspace_save_queued = true
		call_deferred("_flush_workspace_save")
	_persisting_workspace = false

func _flush_workspace_save() -> void:
	_workspace_save_queued = false
	RosterStore.save_session()

func _apply_workspace_state() -> void:
	if _editor == null:
		return
	var prefs := RosterStore.get_workspace_prefs()
	_persisting_workspace = true
	var active_tab := str(prefs.get("active_tab", "build"))
	var want_components := active_tab == "components"
	if _editor.is_components_mode() != want_components:
		_editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS if want_components else ShipyardEditor.VIEW_EXTERIOR)
	if prefs.get("layers", {}) is Dictionary:
		_editor.set_layer_state(prefs.get("layers", {}))
	var panel_prefs: Dictionary = prefs.get("panel_collapsed", {}) if prefs.get("panel_collapsed", {}) is Dictionary else {}
	_set_left_collapsed(bool(panel_prefs.get("left", false)))
	_set_right_collapsed(bool(panel_prefs.get("right", false)))
	var preset := str(prefs.get("camera_preset", "hero"))
	var roll := float(prefs.get("camera_roll", 0.0))
	if _editor._camera != null:
		if ["hero", "top", "side", "front"].has(preset):
			_editor.set_camera_preset(preset)
		else:
			_editor.set_camera_preset("hero")
		if absf(roll) > 0.00001:
			_editor._camera.set_roll(roll)
	_sync_components_button()
	_sync_view_controls()
	_refresh_interior_audit()
	_persisting_workspace = false

func _on_left_collapse_pressed() -> void:
	_set_left_collapsed(not _left_collapsed)
	_persist_workspace_state()

func _on_right_collapse_pressed() -> void:
	_set_right_collapsed(not _right_collapsed)
	_persist_workspace_state()

func _set_left_collapsed(collapsed: bool) -> void:
	_left_collapsed = collapsed
	if _left_content != null:
		_left_content.visible = not collapsed
	if _left_panel != null:
		_left_panel.custom_minimum_size.x = 42 if collapsed else 310
	if _left_collapse_button != null:
		_left_collapse_button.text = ">" if collapsed else "<"

func _set_right_collapsed(collapsed: bool) -> void:
	_right_collapsed = collapsed
	if _right_content != null:
		_right_content.visible = not collapsed
	if _right_panel != null:
		_right_panel.custom_minimum_size.x = 42 if collapsed else 310
	if _right_collapse_button != null:
		_right_collapse_button.text = "<" if collapsed else ">"

func _on_audit_changed(_report: Dictionary) -> void:
	_refresh_interior_audit()

func _refresh_interior_audit() -> void:
	if _interior_audit_summary_label == null or _interior_audit_list == null or _editor == null:
		return
	_clear_children(_interior_audit_list)
	if _interior_ack_list != null:
		_clear_children(_interior_ack_list)
	_work_order_cards.clear()
	_acknowledged_cards.clear()
	_work_order_set = {}
	if not _editor.is_components_mode():
		_interior_audit_summary_label.text = "Open COMPONENTS [I] for the interior view and engineering work orders."
		_interior_audit_summary_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
		if _interior_reroute_button != null:
			_interior_reroute_button.visible = false
		if _interior_ack_label != null:
			_interior_ack_label.visible = false
		if not _hovered_work_order.is_empty():
			_reset_change_preview()
		_refresh_change_preview()
		return
	var raw_report: Dictionary = _editor.get_audit_report()
	var report: Dictionary = WorkspaceStateScript.filter_audit_report(raw_report, _editor.get_marker_rule_filters())
	var ack_keys: Array = RosterStore.get_acknowledged_findings(_current_design_id) if not _current_design_id.is_empty() else []
	var order_set: Dictionary = InteriorWorkOrdersScript.build(report, ack_keys, Catalog.shipbuilding, Catalog.components)
	_work_order_set = order_set
	var open_orders: Array = order_set.get("open", [])
	var acknowledged_orders: Array = order_set.get("acknowledged", [])
	var metrics: Dictionary = report.get("metrics", {})
	var open_errors := 0
	var open_warnings := 0
	for raw_order in open_orders:
		if raw_order is Dictionary and str((raw_order as Dictionary).get("severity", "")) == "error":
			open_errors += 1
		else:
			open_warnings += 1
	_interior_audit_summary_label.text = "%d open · %d acknowledged · %d conduit%s · %d serviceable module%s" % [
		open_orders.size(), acknowledged_orders.size(),
		int(metrics.get("active_link_count", 0)), "" if int(metrics.get("active_link_count", 0)) == 1 else "s",
		int(metrics.get("serviceable_count", 0)), "" if int(metrics.get("serviceable_count", 0)) == 1 else "s"
	]
	var summary_color := UiKit.COL_DANGER if open_errors > 0 else (UiKit.COL_WARN if open_warnings > 0 else UiKit.COL_GOOD)
	_interior_audit_summary_label.add_theme_color_override("font_color", summary_color)
	for raw_order in open_orders:
		if raw_order is Dictionary:
			_build_work_order_card(raw_order as Dictionary, false)
	for raw_order in acknowledged_orders:
		if raw_order is Dictionary:
			_build_work_order_card(raw_order as Dictionary, true)
	if _interior_ack_label != null:
		_interior_ack_label.visible = not acknowledged_orders.is_empty()
		_interior_ack_label.text = "ACKNOWLEDGED (%d)" % acknowledged_orders.size()
	if _interior_reroute_button != null:
		_interior_reroute_button.visible = true
		_interior_reroute_button.disabled = _editor.read_only or _is_stock_design_active() or int(metrics.get("active_link_count", 0)) == 0
	if not _hovered_work_order.is_empty():
		var still_open := false
		for raw_order in open_orders:
			if raw_order is Dictionary and str((raw_order as Dictionary).get("key", "")) == str(_hovered_work_order.get("key", "")):
				still_open = true
				_hovered_work_order = raw_order
				break
		if not still_open:
			_hovered_work_order = {}
			_editor.clear_work_order_hover()
	_refresh_change_preview()

func _build_work_order_card(order: Dictionary, acknowledged: bool) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.apply_variation(card, "InsetPanel")
	if not acknowledged:
		card.mouse_entered.connect(_on_work_order_card_hover.bind(order))
		card.mouse_exited.connect(_on_work_order_card_unhover.bind(order))
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 3)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(content)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	content.add_child(header)
	var severity := str(order.get("severity", "warning"))
	var severity_badge := Label.new()
	severity_badge.text = "ERR" if severity == "error" else "WARN"
	severity_badge.theme_type_variation = &"BadgeDanger" if severity == "error" else &"BadgeWarn"
	header.add_child(severity_badge)
	var title_label := Label.new()
	title_label.text = str(order.get("title", "FINDING"))
	title_label.theme_type_variation = &"DataLabel"
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.clip_text = true
	title_label.tooltip_text = str(order.get("why", ""))
	header.add_child(title_label)
	var id_label := Label.new()
	id_label.text = str(order.get("object_id", "")).to_upper()
	id_label.theme_type_variation = &"DataSmallLabel"
	id_label.clip_text = true
	header.add_child(id_label)
	var why_label := Label.new()
	why_label.text = str(order.get("why", ""))
	why_label.theme_type_variation = &"MutedLabel"
	why_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	why_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(why_label)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	content.add_child(actions)
	if acknowledged:
		var restore_button := _make_small_button("RESTORE", _on_work_order_restore_pressed.bind(order))
		restore_button.tooltip_text = "Restore this acknowledged work order to the open queue."
		restore_button.disabled = _editor == null or _editor.read_only or _is_stock_design_active()
		actions.add_child(restore_button)
		_acknowledged_cards[str(order.get("key", ""))] = {"card": card, "order": order, "restore_button": restore_button}
		return
	var preview_result: Dictionary = _editor.get_work_order_preview(order) if _editor != null else {}
	var preview_label := Label.new()
	preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not bool(preview_result.get("ok", false)):
		preview_label.text = str(preview_result.get("reason", "No automatic fix is available."))
		preview_label.theme_type_variation = &"StatusWarnLabel"
	elif bool(preview_result.get("guided", false)):
		preview_label.text = "Guided relocation — choose a destination port."
		preview_label.theme_type_variation = &"MutedLabel"
	elif bool(preview_result.get("no_change", false)):
		preview_label.text = "Locate only — no blueprint change."
		preview_label.theme_type_variation = &"MutedLabel"
	else:
		var preview_data: Dictionary = preview_result.get("preview", {}) if preview_result.get("preview", {}) is Dictionary else {}
		preview_label.text = str(preview_data.get("compact_summary", ""))
		preview_label.theme_type_variation = StringName(ChangePreviewScript.verdict_variation(str(preview_data.get("verdict", "neutral"))))
	content.add_child(preview_label)
	var editable := _editor != null and not _editor.read_only and not _is_stock_design_active() and not _load_error_active
	var action_entries = order.get("actions", [])
	if action_entries is Array:
		for raw_action in action_entries:
			if not (raw_action is Dictionary):
				continue
			var action_entry: Dictionary = raw_action
			var action_id := str(action_entry.get("id", ""))
			var action_button := Button.new()
			action_button.text = str(action_entry.get("label", action_id.to_upper()))
			action_button.custom_minimum_size.y = 26
			UiKit.apply_variation(action_button, "SmallButton")
			if action_id == InteriorWorkOrdersScript.ACTION_LOCATE:
				action_button.pressed.connect(_on_work_order_locate_pressed.bind(order))
				if bool(preview_result.get("no_change", false)):
					action_button.theme_type_variation = &"PrimaryButton"
			elif action_id == InteriorWorkOrdersScript.ACTION_RELOCATE_MODULE:
				action_button.pressed.connect(_on_work_order_relocate_pressed.bind(order))
				action_button.disabled = not editable
				action_button.tooltip_text = "Select the penetrated module and open guided relocation with a live Change Preview."
			else:
				action_button.pressed.connect(_on_work_order_apply_pressed.bind(order))
				action_button.disabled = not editable or not bool(preview_result.get("ok", false))
				if not bool(preview_result.get("ok", false)):
					action_button.tooltip_text = str(preview_result.get("reason", "No automatic fix is available."))
			actions.add_child(action_button)
	var ack_button := _make_small_button("ACKNOWLEDGE", _on_work_order_ack_pressed.bind(order))
	ack_button.tooltip_text = "Park this work order in the acknowledged group. Restorable at any time; it never silences blocking validation errors."
	ack_button.disabled = not editable
	actions.add_child(ack_button)
	_work_order_cards[str(order.get("key", ""))] = {"card": card, "order": order, "preview": preview_result}

func _on_work_order_card_hover(order: Dictionary) -> void:
	_focused_work_order_key = ""
	_hovered_work_order = order
	if _editor != null:
		_editor.set_work_order_hover(str(order.get("object_type", "")), str(order.get("object_id", "")), str(order.get("related_type", "")), str(order.get("related_id", "")))
	_refresh_change_preview()

func _on_work_order_card_unhover(order: Dictionary) -> void:
	if str(_hovered_work_order.get("key", "")) != str(order.get("key", "")):
		return
	if _focused_work_order_key == str(order.get("key", "")):
		return
	_hovered_work_order = {}
	if _editor != null:
		_editor.clear_work_order_hover()
	_refresh_change_preview()

func _on_work_order_locate_pressed(order: Dictionary) -> void:
	if _editor == null:
		return
	var result: Dictionary = _editor.focus_work_order(order)
	_status_label.text = str(result.get("message", "Located work order object."))
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _on_work_order_apply_pressed(order: Dictionary) -> void:
	if _editor == null:
		return
	var result: Dictionary = _editor.apply_work_order_fix(order)
	if bool(result.get("ok", false)):
		_status_label.text = str(result.get("message", "Work order applied."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
		if _placement_feedback_label != null:
			_placement_feedback_label.text = str(result.get("message", "Work order applied."))
			_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	else:
		_status_label.text = str(result.get("message", "Work order could not be applied."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		if _placement_feedback_label != null:
			_placement_feedback_label.text = str(result.get("message", "Work order could not be applied."))
			_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_WARN)
	_refresh_interior_audit()

func _on_work_order_relocate_pressed(order: Dictionary) -> void:
	if _editor == null:
		return
	if not _editor.begin_work_order_relocate(order):
		_status_label.text = "The module for this work order is no longer available."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return
	_sync_tool_buttons()
	_update_contextual_controls()
	_update_placement_summary()
	_status_label.text = "Relocating %s: choose a highlighted mounting port. Change Preview shows clearance vs rigidity." % _editor.get_relocating_module_id()
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	_refresh_change_preview()

func _on_work_order_ack_pressed(order: Dictionary) -> void:
	if _editor == null or _current_design_id.is_empty():
		return
	if _editor.read_only or _is_stock_design_active():
		_status_label.text = "Stock designs are read-only. Duplicate to edit or acknowledge work orders."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return
	var key := str(order.get("key", ""))
	if not RosterStore.acknowledge_finding(_current_design_id, key):
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_status_label.text = "Acknowledged %s. Restorable from the acknowledged group." % str(order.get("title", key))
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	_refresh_interior_audit()

func _on_work_order_restore_pressed(order: Dictionary) -> void:
	if _editor == null or _current_design_id.is_empty():
		return
	var key := str(order.get("key", ""))
	if not RosterStore.restore_acknowledged_finding(_current_design_id, key):
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_status_label.text = "Restored work order: %s." % str(order.get("title", key))
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	_refresh_interior_audit()

func _on_reroute_conduits_pressed() -> void:
	if _editor == null:
		return
	var preview: Dictionary = _editor.preview_reroute_auto_links()
	if not bool(preview.get("ok", false)) or int(preview.get("rerouted", 0)) <= 0:
		_status_label.text = "No auto-routed conduits needed re-routing."
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
		return
	if _modal == null:
		return
	var options: Array[Dictionary] = [
		{"id": "cancel", "label": "CANCEL"},
		{"id": "confirm", "label": "APPLY REROUTE", "primary": true}
	]
	_modal.open_options(
		"BULK REROUTE PREVIEW",
		BulkReroutePreviewScript.format_modal_message(preview),
		options,
		_on_bulk_reroute_choice.bind(preview)
	)

func _on_bulk_reroute_choice(option_id: String, preview: Dictionary) -> void:
	if _editor == null:
		return
	if option_id != "confirm":
		_status_label.text = "Bulk reroute cancelled; blueprint unchanged."
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
		return
	var result: Dictionary = _editor.apply_reroute_preview(preview)
	if bool(result.get("ok", false)):
		var rerouted := int(result.get("rerouted", 0))
		var fallback := int(result.get("fallback", 0))
		var failed := int(result.get("failed", 0))
		_status_label.text = str(result.get("message", "Rerouted %d auto conduit%s; %d kept a module fallback, %d failed." % [
			rerouted, "" if rerouted == 1 else "s", fallback, failed]))
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN if fallback > 0 or failed > 0 else UiKit.COL_GOOD)
	else:
		_status_label.text = str(result.get("message", "No auto-routed conduits needed re-routing."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	_refresh_interior_audit()

func _on_selection_relocate_pressed() -> void:
	if _editor == null:
		return
	if not _editor.begin_module_relocation():
		_status_label.text = "Select an editable module before relocating it."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return
	_sync_tool_buttons()
	_update_contextual_controls()
	_update_placement_summary()
	_status_label.text = "Relocating %s: choose a highlighted mounting port. Change Preview shows clearance vs rigidity." % _editor.get_relocating_module_id()
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	_refresh_change_preview()

func _on_silhouette_pressed() -> void:
	if _editor == null:
		return
	_editor.toggle_silhouette_view()
	_sync_silhouette_button()

func _sync_silhouette_button() -> void:
	if _editor == null:
		return
	if _editor != null:
		_editor._sync_layer_controls()

func _apply_view_preferences(volumetric_design: bool) -> void:
	if _editor == null:
		return
	var prefs := RosterStore.get_shipyard_view_prefs()
	var explode_enabled := bool(prefs.get("explode_enabled", false)) if bool(prefs.get("explode_enabled_user_set", false)) else volumetric_design
	var explode := float(prefs.get("explode", 0.0)) if bool(prefs.get("explode_user_set", false)) else (ShipyardEditor.VOLUMETRIC_EXPLODE_DEFAULT if volumetric_design else 0.0)
	_editor.set_explode_enabled(explode_enabled)
	_editor.set_explode_amount(explode)
	_sync_view_controls()
	_apply_workspace_state()

func _sync_view_controls() -> void:
	if _editor == null:
		return
	var was_syncing := _syncing_ui
	_syncing_ui = true
	var components_mode := _editor.is_components_mode()
	if _explode_checkbox != null:
		_explode_checkbox.disabled = components_mode
		_explode_checkbox.set_pressed_no_signal(_editor.explode_enabled)
	if _explode_slider != null:
		_explode_slider.editable = not components_mode
		_explode_slider.set_value_no_signal(_editor.explode_amount)
	_syncing_ui = was_syncing
	if _explode_value_label != null:
		_explode_value_label.text = "%.2f" % _editor.explode_amount

func _on_editor_view_mode_changed(_explode_enabled: bool, _explode_amount: float) -> void:
	_sync_view_controls()

func _on_explode_toggled(pressed: bool) -> void:
	if _syncing_ui or _editor == null:
		return
	_editor.set_explode_enabled(pressed)
	RosterStore.set_shipyard_explode_enabled(pressed)
	_sync_view_controls()
	_status_label.text = "Pointer exploded shell view: %s." % ("ON" if pressed else "OFF")
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _on_explode_changed(value: float) -> void:
	if _syncing_ui or _editor == null:
		return
	_editor.set_explode_amount(value)
	RosterStore.set_shipyard_explode(value)
	_sync_view_controls()
	_status_label.text = "Local explode travel: %.2f (visual only)." % _editor.explode_amount
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _on_camera_preset_pressed(preset_name: String) -> void:
	if _editor == null:
		return
	_editor.set_camera_preset(preset_name)
	_status_label.text = "Camera: %s view." % preset_name.capitalize()

func _on_fit_camera_pressed() -> void:
	if _editor == null:
		return
	_editor.fit_camera_to_design()
	_status_label.text = "Camera fitted to ship and dry dock."

func _on_dry_dock_pressed() -> void:
	if _editor == null:
		return
	if not _editor.is_dry_dock_available():
		_status_label.text = "This hull class has no dry dock."
		return
	_editor.toggle_dry_dock()
	_sync_dry_dock_button()

func _sync_dry_dock_button() -> void:
	if _editor == null:
		return
	_editor._sync_layer_controls()

func _on_name_changed(new_text: String) -> void:
	if _syncing_ui or _design == null or _is_stock_design_active():
		return
	_design.name = new_text
	_metadata_dirty = true
	_mark_unsaved()

func _on_hull_button_pressed(hull_id: String) -> void:
	_select_hull(hull_id)

func _on_new_skeleton_pressed() -> void:
	if _selected_hull_id.is_empty():
		return
	var hull_id := _selected_hull_id
	_run_or_prompt(func(): _create_new_skeleton(hull_id))

func _create_new_skeleton(hull_id: String) -> void:
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, Catalog.components, {"loadout": []})
	if blueprint.is_empty():
		var generator_error := HullTemplateGeneratorScript.last_error
		_status_label.text = generator_error if not generator_error.is_empty() else "Could not generate a hull skeleton for this class."
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	var display_name := "%s Custom" % str(Catalog.get_hull(hull_id).get("name", "Custom Hull"))
	var record := RosterStore.create_design(hull_id, display_name, blueprint)
	if record.is_empty():
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_load_design_record(str(record.get("id", "")))
	_unsaved_draft = true
	_update_dirty_state()
	_status_label.text = "New volumetric skeleton started (unsaved). Save to keep changes."
	_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _on_save_pressed() -> void:
	_save_current_design()

func _save_current_design() -> bool:
	if _design == null:
		return false
	if _is_stock_design_active():
		_status_label.text = "Stock designs are read-only. Duplicate to edit."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return false
	if _load_error_active:
		_status_label.text = "Resolve the blueprint load error before saving."
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return false
	_sanitize_current_design()
	if _current_design_id.is_empty():
		var created := RosterStore.create_design_from_model(_design, _design.name)
		if created.is_empty():
			_status_label.text = RosterStore.last_error
			_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
			return false
		_current_design_id = str(created.get("id", ""))
	if _editor != null:
		RosterStore.prune_acknowledged_findings(_current_design_id, _editor.get_active_work_order_keys(), false)
	if not RosterStore.update_design_model(_current_design_id, _design):
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return false
	if GameState.save_path != GameState.SAVE_PATH:
		GameState.save_design(_design)
	_editor.mark_saved()
	_metadata_dirty = false
	_unsaved_draft = false
	_update_dirty_state()
	_design.design_id = _current_design_id
	_refresh_identity_labels(_selected_hull_id)
	if _design_list != null:
		_design_list.refresh(_current_design_id)
	_status_label.text = "Design saved to designs.json (schema v%d)." % BlueprintSerializer.CURRENT_VERSION
	_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	return true

func _on_save_as_pressed() -> void:
	if _design == null:
		return
	var initial_name := "%s Copy" % str(_design.name)
	_modal.open_text("Save As", "Create a new design record with a fresh ID. The current design is not modified.", initial_name, false, "SAVE AS", func(text: String):
		var created := RosterStore.create_design_from_model(_design, text, _current_design_id)
		if created.is_empty():
			_status_label.text = RosterStore.last_error
			_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
			return
		_load_design_record(str(created.get("id", "")))
		_status_label.text = "Saved as '%s' (new ID %s)." % [str(created.get("name", "")), _current_design_id]
		_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	)

func _on_duplicate_to_edit_pressed() -> void:
	if _current_design_id.is_empty():
		return
	var record := RosterStore.duplicate_design(_current_design_id)
	if record.is_empty():
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_load_design_record(str(record.get("id", "")))
	_status_label.text = "Duplicated to editable design '%s' (ID %s)." % [str(record.get("name", "")), _current_design_id]
	_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)

func _on_duplicate_pressed() -> void:
	if _current_design_id.is_empty():
		return
	_run_or_prompt(func(): _duplicate_current_definition())

func _duplicate_current_definition() -> void:
	var record := RosterStore.duplicate_design(_current_design_id)
	if record.is_empty():
		_status_label.text = RosterStore.last_error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_load_design_record(str(record.get("id", "")))
	_status_label.text = "Duplicated as '%s' (new ID %s)." % [str(record.get("name", "")), _current_design_id]
	_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)

func _on_rename_pressed() -> void:
	if _current_design_id.is_empty():
		return
	if _is_stock_design_active():
		_modal.open_options("Stock Design Protected", "Stock designs are read-only. Duplicate one to rename and edit it.", [{"id": "ok", "label": "OK", "primary": true}], Callable())
		return
	_modal.open_text("Rename Design", "Enter a new name. The design ID (%s) stays stable across renames." % _current_design_id, str(_design.name), false, "RENAME", func(text: String):
		var resolved := text.strip_edges()
		if resolved.is_empty():
			_status_label.text = "Design name cannot be empty."
			_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
			return
		_design.name = resolved
		_syncing_ui = true
		_name_edit.text = resolved
		_syncing_ui = false
		if _dirty:
			_mark_unsaved()
		elif RosterStore.rename_design(_current_design_id, resolved):
			_refresh_identity_labels(_selected_hull_id)
			if _design_list != null:
				_design_list.refresh(_current_design_id)
			_status_label.text = "Renamed to '%s' (ID unchanged: %s)." % [resolved, _current_design_id]
			_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	)

func _on_delete_pressed() -> void:
	if _current_design_id.is_empty():
		return
	if _is_stock_design_active():
		_modal.open_options("Stock Design Protected", "Stock designs cannot be deleted. Duplicate one to create an editable copy.", [{"id": "ok", "label": "OK", "primary": true}], Callable())
		return
	var design_id := _current_design_id
	var design_name := str(_design.name)
	var referencing := RosterStore.get_fleets_referencing_design(design_id)
	if not referencing.is_empty():
		var fleet_names := PackedStringArray()
		for raw_fleet in referencing:
			fleet_names.append(str((raw_fleet as Dictionary).get("name", "Unnamed Fleet")))
		_modal.open_options("Design In Use", "'%s' is referenced by fleet(s): %s.\n\nRemove it from those fleets (leaving empty slots) and delete, or cancel." % [design_name, ", ".join(fleet_names)], [
			{"id": "cancel", "label": "Cancel"},
			{"id": "remove_and_delete", "label": "Remove from fleets and delete", "destructive": true}
		], func(option_id: String):
			if option_id == "remove_and_delete":
				var removed := RosterStore.delete_design_and_remove_from_fleets(design_id)
				if bool(removed.get("ok", false)):
					_after_current_design_deleted(design_id, "%s (removed from %s)" % [design_name, ", ".join(removed.get("changed_fleets", []))])
		)
		return
	_modal.open_confirm("Delete Design", "Delete '%s'? This cannot be undone." % design_name, "DELETE", func(option_id: String):
		if option_id != "confirm":
			return
		var result := RosterStore.delete_design(design_id)
		if bool(result.get("ok", false)):
			_after_current_design_deleted(design_id, design_name)
			return
		_status_label.text = str(result.get("message", "Delete failed."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
	, "CANCEL", true)


func _after_current_design_deleted(design_id: String, design_name: String) -> void:
	_current_design_id = ""
	var next_id := RosterStore.get_last_design_id()
	if next_id.is_empty() or next_id == design_id:
		var stock := RosterStore.get_stock_design_for_hull(_selected_hull_id)
		next_id = str(stock.get("id", ""))
	if next_id.is_empty():
		var all := RosterStore.all_designs()
		next_id = str(all[0].get("id", "")) if not all.is_empty() else ""
	if not next_id.is_empty():
		_load_design_record(next_id)
	_status_label.text = "Deleted '%s'." % design_name
	_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)

func _on_favorite_pressed() -> void:
	if _current_design_id.is_empty():
		return
	if RosterStore.toggle_favorite_design(_current_design_id):
		_refresh_identity_labels(_selected_hull_id)
		if _design_list != null:
			_design_list.refresh(_current_design_id)

func _on_edit_notes_pressed() -> void:
	if _current_design_id.is_empty():
		return
	var record := RosterStore.get_design_record(_current_design_id)
	if record.is_empty() or bool(record.get("is_stock", false)):
		_status_label.text = "Stock designs are read-only. Duplicate to edit."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return
	var design_id := _current_design_id
	_modal.open_text("Edit Notes", "Free-text player annotation shown on the design card.", str(record.get("notes", "")), true, "SAVE NOTES", func(text: String):
		if RosterStore.update_design_metadata(design_id, text, record.get("tags", [])):
			_refresh_identity_labels(_selected_hull_id)
			if _design_list != null:
				_design_list.refresh(design_id)
			_status_label.text = "Notes updated."
			_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	)

func _on_edit_tags_pressed() -> void:
	if _current_design_id.is_empty():
		return
	var record := RosterStore.get_design_record(_current_design_id)
	if record.is_empty() or bool(record.get("is_stock", false)):
		_status_label.text = "Stock designs are read-only. Duplicate to edit."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return
	var design_id := _current_design_id
	var initial := ", ".join(record.get("tags", [])) if record.get("tags", []) is Array else ""
	_modal.open_text("Edit Tags", "Enter comma-separated tags (for example: escort, laser, fast).", initial, false, "SAVE TAGS", func(text: String):
		var tags: Array = []
		for raw_tag in text.split(","):
			var tag_text := raw_tag.strip_edges()
			if not tag_text.is_empty():
				tags.append(tag_text)
		if RosterStore.update_design_metadata(design_id, str(record.get("notes", "")), tags):
			_refresh_identity_labels(_selected_hull_id)
			if _design_list != null:
				_design_list.refresh(design_id)
			_status_label.text = "Tags updated."
			_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)
	)

func _on_design_chosen(design_id: String) -> void:
	if design_id.is_empty() or design_id == _current_design_id:
		return
	_run_or_prompt(func(): _load_design_record(design_id))

func _on_new_design_from_picker_pressed() -> void:
	_run_or_prompt(func(): _open_new_design_hull_dialog())

func _open_new_design_hull_dialog() -> void:
	_starter_modal.open(_selected_hull_id, _current_design_id)

func _on_starter_template_created(option: Dictionary) -> void:
	var record: Dictionary = option.get("record", {}) if option.get("record", {}) is Dictionary else {}
	var design_id := str(record.get("id", ""))
	if design_id.is_empty():
		return
	_load_design_record(design_id)
	var kind := str(option.get("kind", ""))
	if kind == "skeleton" or kind == "empty":
		_unsaved_draft = true
		_update_dirty_state()
	var label := "Class Skeleton"
	match kind:
		"stock":
			label = "Stock Ship"
		"user":
			label = "Your Design"
		"empty":
			label = "Empty Hull"
	_status_label.text = "Started from %s: '%s'. Edit and Save to keep changes." % [label, str(record.get("name", design_id))]
	_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _on_menu_pressed() -> void:
	_run_or_prompt(func(): menu_requested.emit())

func _on_library_pressed() -> void:
	_run_or_prompt(func(): library_requested.emit())

func _on_reset_pressed() -> void:
	if _selected_hull_id.is_empty():
		return
	_run_or_prompt(func(): _select_hull(_selected_hull_id))

func _on_battle_pressed() -> void:
	_on_test_sortie_pressed()

func _on_test_sortie_pressed() -> void:
	if _design == null or not bool(_validation.get("valid", false)):
		return
	_run_or_prompt(func(): _launch_test_sortie_from_current())

func _launch_test_sortie_from_current() -> void:
	if _design == null or _load_error_active:
		return
	_sanitize_current_design()
	var compiled := BlueprintCompiler.compile(_design, {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	})
	if not bool(compiled.get("ok", false)):
		var errors: Array = compiled.get("errors", ["Blueprint validation failed."])
		_status_label.text = "Resolve blueprint errors before Test Sortie: %s" % str(errors[0] if not errors.is_empty() else "Unknown error")
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	if not _is_stock_design_active():
		if _current_design_id.is_empty() or _dirty:
			if not _save_current_design():
				return
	if _current_design_id.is_empty():
		_status_label.text = "Save the design before launching a Test Sortie."
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	test_sortie_requested.emit(_current_design_id)

func _launch_battle_from_current() -> void:
	if _design == null or _load_error_active:
		return
	_sanitize_current_design()
	var compiled := BlueprintCompiler.compile(_design, {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	})
	if not bool(compiled.get("ok", false)):
		var errors: Array = compiled.get("errors", ["Blueprint validation failed."])
		_status_label.text = "Resolve blueprint errors before battle testing: %s" % str(errors[0] if not errors.is_empty() else "Unknown error")
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		var issues: Array = compiled.get("issues", [])
		if not issues.is_empty():
			var first_issue: Dictionary = issues[0]
			_placement_feedback_label.text = str(first_issue.get("message", "Blueprint validation failed."))
			_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	if not _is_stock_design_active() and not _current_design_id.is_empty() and _dirty:
		_save_current_design()
	battle_requested.emit(_design.duplicate_design())

func _persist_current_silently() -> void:
	if _design == null or _is_stock_design_active():
		return
	if _dirty:
		_save_current_design()

func _run_or_prompt(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	_pending_action = action
	_modal.open_options("Unsaved Design Changes", "Design '%s' has unsaved changes. Save before continuing?" % str(_design.name if _design != null else "Design"), [
		{"id": "save", "label": "Save", "primary": true},
		{"id": "discard", "label": "Discard"},
		{"id": "cancel", "label": "Cancel"}
	], func(choice: String): resolve_dirty_prompt(choice))

func resolve_dirty_prompt(choice: String) -> bool:
	if choice == "cancel":
		_pending_action = Callable()
		_status_label.text = "Cancelled. Unsaved changes kept."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
		return false
	if choice == "save":
		if not _save_current_design():
			_pending_action = Callable()
			return false
	elif choice == "discard":
		_dirty = false
		if not _current_design_id.is_empty():
			var record := RosterStore.get_design_record(_current_design_id)
			if not record.is_empty():
				var model := RosterStore.blueprint_record_to_model(record, Catalog.shipbuilding)
				_apply_design_model(model, bool(record.get("is_stock", false)), _current_design_id, str(record.get("hull_class", _selected_hull_id)))
		_status_label.text = "Discarded unsaved changes."
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()
		return true
	return false

func _sanitize_current_design() -> void:
	if _design == null:
		return
	if _design.name.strip_edges().is_empty():
		var hull: Dictionary = Catalog.get_hull(_selected_hull_id)
		_design.name = str(hull.get("default_name", hull.get("name", "Custom Design")))
		_syncing_ui = true
		_name_edit.text = _design.name
		_syncing_ui = false

func _mark_unsaved() -> void:
	if _is_stock_design_active():
		return
	_update_dirty_state()
	_status_label.text = "Unsaved changes."
	_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _update_dirty_state() -> void:
	var editor_dirty := _editor != null and _editor.is_document_dirty()
	_dirty = not _is_stock_design_active() and not _load_error_active and (_unsaved_draft or _metadata_dirty or editor_dirty)
	_update_design_action_buttons()

func _update_selection_action_buttons() -> void:
	if _selection_duplicate_button == null or _selection_delete_button == null or _selection_add_button == null or _selection_secondary_button == null or _selection_relocate_button == null or _editor == null:
		return
	var has_selection := not _editor.selection_type.is_empty() and not _editor.selection_id.is_empty()
	var select_mode := _editor.active_tool == ShipyardEditor.TOOL_SELECT
	var editable := (
		not _editor.read_only
		and not _is_stock_design_active()
		and not _load_error_active
	)
	var enabled := editable and select_mode and has_selection
	var impact: Dictionary = _editor.get_delete_impact() if has_selection else {}
	var protected := bool(impact.get("protected", false))
	_selection_controls.visible = select_mode and has_selection
	_selection_add_button.visible = false
	_selection_secondary_button.visible = false
	_selection_relocate_button.visible = false
	if _selection_controls.visible:
		match _editor.selection_type:
			"node":
				_selection_add_button.visible = true
				_selection_add_button.text = "ADD GIRDER"
				_selection_add_button.tooltip_text = "Lock this joint as the anchor and choose a new endpoint on the work plane."
				_selection_secondary_button.visible = true
				_selection_secondary_button.text = "MOUNT"
				var component_id := _selected_metadata(_module_option, _editor.selected_module_type)
				var component: Dictionary = Catalog.get_component(component_id)
				_selection_secondary_button.tooltip_text = "Mount %s on this joint using normal %s." % [
					str(component.get("name", component_id)),
					_selected_metadata(_normal_option, _editor.selected_mount_normal)
				]
			"edge":
				_selection_add_button.visible = true
				_selection_add_button.text = "PLATE EDGE"
				_selection_add_button.tooltip_text = "Plate this girder with %s on face %s." % [
					_selected_metadata(_panel_material_option, _editor.selected_panel_material),
					_selected_metadata(_panel_face_option, _editor.selected_panel_face)
				]
				_selection_secondary_button.visible = true
				_selection_secondary_button.text = "EXTEND"
				_selection_secondary_button.tooltip_text = "Use the nearest girder endpoint as the anchor for a connected girder."
			"module":
				_selection_add_button.visible = true
				_selection_add_button.text = "LINK PORTS"
				_selection_add_button.tooltip_text = "Open Link Ports and highlight this module's power and fuel ports."
				_selection_relocate_button.visible = true
	_selection_add_button.disabled = not enabled
	_selection_secondary_button.disabled = not enabled
	_selection_relocate_button.disabled = not enabled
	_selection_duplicate_button.disabled = not enabled or _editor.selection_type == "link"
	_selection_duplicate_button.tooltip_text = "Duplicate the selected part (Ctrl+D while selected). Ctrl+Z restores the prior layout."
	_selection_delete_button.disabled = not enabled or protected
	var impact_summary := str(impact.get("summary", ""))
	if protected:
		_selection_delete_button.tooltip_text = impact_summary
	elif not impact_summary.is_empty():
		_selection_delete_button.tooltip_text = "Delete the selected part (Delete). %s Ctrl+Z restores it." % impact_summary
	else:
		_selection_delete_button.tooltip_text = "Delete the selected part (Delete). Ctrl+Z restores it."
	if _selection_impact_label != null:
		var dependent_count := int(impact.get("dependent_count", 0))
		_selection_impact_label.visible = _selection_controls.visible and (protected or dependent_count > 0)
		if protected:
			_selection_impact_label.text = "CORE PROTECTED"
			_selection_impact_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		elif dependent_count > 0:
			_selection_impact_label.text = "%d DEPENDENT%s" % [dependent_count, "" if dependent_count == 1 else "S"]
			_selection_impact_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _sync_history_controls() -> void:
	if _undo_button == null or _redo_button == null or _editor == null:
		return
	var undo_available := not _editor.read_only and _editor.can_undo()
	var redo_available := not _editor.read_only and _editor.can_redo()
	_undo_button.disabled = not undo_available
	_redo_button.disabled = not redo_available
	_undo_button.tooltip_text = "Undo %s (Ctrl+Z)." % _editor.get_undo_label() if undo_available else "Nothing to undo (Ctrl+Z)."
	_redo_button.tooltip_text = "Redo %s (Ctrl+Y or Ctrl+Shift+Z)." % _editor.get_redo_label() if redo_available else "Nothing to redo (Ctrl+Y)."

func _update_contextual_controls() -> void:
	if _editor == null:
		return
	var tool := _editor.active_tool
	var placing := tool == ShipyardEditor.TOOL_NODE or tool == ShipyardEditor.TOOL_EDGE or tool == ShipyardEditor.TOOL_PANEL or tool == ShipyardEditor.TOOL_MODULE
	if _work_plane_controls != null:
		_work_plane_controls.visible = placing
	if _girder_controls != null:
		_girder_controls.visible = tool == ShipyardEditor.TOOL_EDGE or _editor.selection_type == "edge"
	if _panel_controls != null:
		_panel_controls.visible = tool == ShipyardEditor.TOOL_PANEL or _editor.selection_type == "panel"
	if _module_controls != null:
		_module_controls.visible = tool == ShipyardEditor.TOOL_MODULE or _editor.selection_type == "module"
	if _selection_controls != null:
		_selection_controls.visible = tool == ShipyardEditor.TOOL_SELECT and not _editor.selection_type.is_empty()
	if _cancel_placement_button != null:
		_cancel_placement_button.visible = not _editor.read_only and not _load_error_active and tool != ShipyardEditor.TOOL_SELECT
	if _work_plane_option != null:
		_sync_option_by_metadata(_work_plane_option, _editor.work_plane)
	_update_work_plane_label()
	_update_selection_action_buttons()
	_update_placement_summary()
	_update_part_info()

func _update_placement_summary() -> void:
	if _placement_summary_label == null or _editor == null:
		return
	if _editor.read_only or _load_error_active:
		_placement_summary_label.text = "READ-ONLY PREVIEW"
		return
	var axis := str(WORK_PLANE_DEPTH_AXES.get(_editor.work_plane, "Z"))
	var plane := str(ShipyardEditor.WORK_PLANE_LABELS.get(_editor.work_plane, _editor.work_plane))
	match _editor.active_tool:
		ShipyardEditor.TOOL_NODE:
			_placement_summary_label.text = "PLACE JOINT | %s | %s %.2f" % [plane, axis, float(_depth_spin.value)]
		ShipyardEditor.TOOL_EDGE:
			var anchor := str(_editor._edge_start_node)
			_placement_summary_label.text = "DRAW GIRDER | %s / %s | %s" % [
				_selected_metadata(_girder_option, _editor.selected_girder_type),
				_selected_metadata(_material_option, _editor.selected_material),
				("anchor " + anchor) if not anchor.is_empty() else "%s %s %.2f" % [plane, axis, float(_depth_spin.value)]
			]
		ShipyardEditor.TOOL_PANEL:
			_placement_summary_label.text = "ATTACH PANEL | %s | face %s" % [
				_selected_metadata(_panel_material_option, _editor.selected_panel_material),
				_selected_metadata(_panel_face_option, _editor.selected_panel_face)
			]
		ShipyardEditor.TOOL_MODULE:
			if _editor.is_relocating_module():
				_placement_summary_label.text = "RELOCATE MODULE | %s | choose a port" % _editor.get_relocating_module_id()
			else:
				_placement_summary_label.text = "MOUNT MODULE | %s | port" % _selected_metadata(_module_option, _editor.selected_module_type)
		ShipyardEditor.TOOL_LINK:
			_placement_summary_label.text = "LINK PORTS | select a power or fuel port, then a compatible target"
		ShipyardEditor.TOOL_DELETE:
			_placement_summary_label.text = "DELETE MODE | click a ship part"
		_:
			if _editor.selection_type.is_empty():
				_placement_summary_label.text = "SELECT MODE"
			else:
				_placement_summary_label.text = "SELECTED | %s" % _selection_display_text(_editor.selection_type, _editor.selection_id)

func _on_placement_feedback(message: String, valid: bool) -> void:
	if _placement_feedback_label == null:
		return
	_placement_feedback_label.text = message
	_placement_feedback_label.add_theme_color_override("font_color", UiKit.COL_GOOD if valid else UiKit.COL_DANGER)
	_update_placement_summary()

func _sound_button_text() -> String:
	return "SFX ON" if UiSfx.enabled else "SFX OFF"

func _on_sound_toggled() -> void:
	UiSfx.set_enabled(not UiSfx.enabled)
	_sync_sound_button()
	_status_label.text = "Build UI sounds %s." % ("enabled" if UiSfx.enabled else "muted")
	_status_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)

func _sync_sound_button() -> void:
	if _sound_button != null:
		_sound_button.text = _sound_button_text()

func _key_action(key_event: InputEventKey) -> String:
	if _bindings_table.is_empty():
		_bindings_table = ShipyardBindingsScript.load_table()
	return ShipyardBindingsScript.action_for_key(
		_bindings_table,
		key_event.keycode,
		key_event.ctrl_pressed,
		key_event.shift_pressed,
		key_event.alt_pressed
	)

func _unhandled_key_input(event: InputEvent) -> void:
	if _modal != null and _modal.is_open():
		return
	if _starter_modal != null and _starter_modal.is_open():
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key_event: InputEventKey = event
	if _name_edit != null and _name_edit.has_focus():
		if key_event.keycode == KEY_ESCAPE:
			_name_edit.release_focus()
			get_viewport().set_input_as_handled()
		return
	if _part_search_edit != null and _part_search_edit.has_focus():
		if key_event.keycode == KEY_ESCAPE:
			_part_search_edit.text = ""
			_part_search_edit.release_focus()
			_populate_parts_tray()
			_sync_parts_tray_selection()
			get_viewport().set_input_as_handled()
		return
	var action := _key_action(key_event)
	if action.is_empty():
		return
	match action:
		"edit.cancel":
			if _editor != null and (_editor.active_tool != ShipyardEditor.TOOL_SELECT or _editor.is_dragging_module() or _editor.is_drag_pending()):
				_editor.cancel_placement()
				_sync_tool_buttons()
				_update_contextual_controls()
				_status_label.text = "Placement cancelled. Select mode restored."
				_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
			else:
				_on_menu_pressed()
		"edit.save":
			_on_save_pressed()
		"edit.search":
			if _part_search_edit != null:
				_part_search_edit.grab_focus()
				_part_search_edit.select_all()
		"edit.duplicate":
			if _editor != null and _editor.active_tool == ShipyardEditor.TOOL_SELECT and not _editor.selection_type.is_empty():
				_on_selection_duplicate_pressed()
			else:
				_on_duplicate_pressed()
		"edit.duplicate_design":
			_on_duplicate_pressed()
		"edit.rename":
			_on_rename_pressed()
		"edit.undo":
			_on_undo_pressed()
		"edit.redo":
			_on_redo_pressed()
		"edit.delete":
			_on_selection_delete_pressed()
		"view.debug":
			_on_debug_pressed()
		"view.network":
			_on_network_pressed()
		"view.ports":
			_on_port_pressed()
		"view.silhouette":
			_on_silhouette_pressed()
		"view.components":
			if _editor != null:
				_editor.toggle_components_mode()
		"view.explode":
			if _editor != null:
				_on_explode_toggled(not _editor.explode_enabled)
				if _explode_checkbox != null:
					_explode_checkbox.set_pressed_no_signal(_editor.explode_enabled)
		"camera.fit":
			_on_fit_camera_pressed()
		"view.dock":
			_on_dry_dock_pressed()
		"placement.depth_step":
			if _editor != null and _editor.adjust_placement_depth(-1 if key_event.keycode == KEY_BRACKETLEFT else 1):
				_update_placement_summary()
		_:
			if action.begins_with("tool."):
				var tool := ShipyardBindingsScript.action_param(_bindings_table, action, "tool")
				if not tool.is_empty():
					_on_tool_pressed(tool)
	get_viewport().set_input_as_handled()

func _update_module_summary() -> void:
	if _module_summary_label == null:
		return
	var component_id := _selected_metadata(_module_option, "")
	var component: Dictionary = Catalog.get_component(component_id)
	_module_summary_label.text = Catalog.component_summary(component) if not component.is_empty() else ""

func _selected_metadata(option: OptionButton, fallback: String) -> String:
	if option == null or option.selected < 0:
		return fallback
	return str(option.get_item_metadata(option.selected))

func _sync_option_by_metadata(option: OptionButton, value: String) -> void:
	if option == null:
		return
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == value:
			option.select(index)
			return

func _signed_number(value: float) -> String:
	var rounded := roundi(value)
	return "+%d" % rounded if rounded > 0 else "%d" % rounded

func _set_stat(key: String, text: String, color: Color = UiKit.COL_TEXT) -> void:
	var label: Label = _stat_labels.get(key)
	if label == null:
		return
	label.text = text
	label.add_theme_color_override("font_color", color)

func _style_primary_button(button: Button) -> void:
	UiKit.apply_variation(button, "PrimaryButton")

func _make_section_label(text: String) -> Label:
	var label := _make_label(text, 11, UiKit.COL_ACCENT)
	label.theme_type_variation = &"SectionLabel"
	return label

func _make_small_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	UiKit.apply_variation(button, "SmallButton")
	button.custom_minimum_size.y = 30
	button.pressed.connect(callback)
	return button

func _make_field_label(text: String) -> Label:
	var label := _make_label(text, 11, UiKit.COL_MUTED)
	label.theme_type_variation = &"FieldLabel"
	return label

func _make_body_label(text: String) -> Label:
	return _make_label(text, 13, UiKit.COL_TEXT)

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
