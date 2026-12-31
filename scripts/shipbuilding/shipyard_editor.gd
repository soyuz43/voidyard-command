class_name ShipyardEditor
extends Control

const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")
const ShipyardCameraScript = preload("res://scripts/shipbuilding/shipyard_camera.gd")
const PlacementRuleEngineScript = preload("res://scripts/shipbuilding/placement_rule_engine.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const LayoutTradeoffScript = preload("res://scripts/shipbuilding/layout_tradeoff.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const ChangePreviewScript = preload("res://scripts/shipbuilding/change_preview.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const LinkChangePreviewScript = preload("res://scripts/shipbuilding/link_change_preview.gd")
const BlueprintCommandStackScript = preload("res://scripts/shipbuilding/blueprint_command_stack.gd")
const CutawayStateScript = preload("res://scripts/shipbuilding/cutaway_state.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")
const BulkReroutePreviewScript = preload("res://scripts/shipbuilding/bulk_reroute_preview.gd")
const ShipyardBindingsScript = preload("res://scripts/shipbuilding/binding_table.gd")
const ViewTriadScript = preload("res://scripts/ui/view_triad.gd")
const DryDockScene = preload("res://scenes/drydock/dry_dock.tscn")
const OrbitalEnvironmentScene = preload("res://scenes/drydock/orbital_environment.tscn")

signal graph_changed
signal selection_changed(selection_type: String, selection_id: String)
signal hover_changed(text: String)
signal placement_feedback(message: String, valid: bool)
signal document_revision_changed(revision: int)
signal depth_offset_changed(value: float)
signal view_mode_changed(explode_enabled: bool, explode_amount: float)
signal view_layout_changed(mode: String)
signal audit_changed(report: Dictionary)
signal placement_candidate_changed(candidate)
signal audit_marker_clicked(finding_id: String)
signal layer_state_changed(state: Dictionary)
signal camera_state_changed(state: Dictionary)

const TOOL_SELECT := "select"
const TOOL_NODE := "node"
const TOOL_EDGE := "edge"
const TOOL_PANEL := "panel"
const TOOL_MODULE := "module"
const TOOL_LINK := "link"
const TOOL_DELETE := "delete"
const WORK_PLANE_FRONT := "front"
const WORK_PLANE_FLOOR := "floor"
const WORK_PLANE_SIDE := "side"
const WORK_PLANE_LABELS := {
	WORK_PLANE_FRONT: "Front (XY)",
	WORK_PLANE_FLOOR: "Floor (XZ)",
	WORK_PLANE_SIDE: "Side (YZ)"
}
const VIEW_EXTERIOR := "exterior"
const VIEW_COMPONENTS := "components"
const SHELL_SOLID := "solid"
const SHELL_GHOST := "ghost"
const SHELL_CUTAWAY := "cutaway"
const SHELL_HIDDEN := "hidden"
const SHELL_MODES := ["solid", "ghost", "cutaway", "hidden"]
const SHELL_LABELS := {
	"solid": "Solid",
	"ghost": "Ghost",
	"cutaway": "Cutaway",
	"hidden": "Hidden"
}
const ROLL_STEP_DEGREES := 15.0
const TOOL_LABELS := {
	TOOL_SELECT: "Select",
	TOOL_NODE: "Place Node",
	TOOL_EDGE: "Draw Edge",
	TOOL_PANEL: "Plate Edge",
	TOOL_MODULE: "Mount Module",
	TOOL_LINK: "Link Ports",
	TOOL_DELETE: "Delete"
}
const DEPTH_LIMIT := 8.0
const EXPLODE_LIMIT := 2.0
const VOLUMETRIC_EXPLODE_DEFAULT := 0.55
const PART_FLASH_DURATION := 0.16
const VISUAL_HOLDER_MAPS := ["node_nodes", "edge_nodes", "panel_nodes", "module_nodes", "link_nodes"]

var design: ShipDesign = null
var stats: Dictionary = {}
var config: Dictionary = {}
var grid_unit: float = 0.5
var depth_offset: float = 0.0
var active_tool: String = TOOL_SELECT
var work_plane: String = WORK_PLANE_FRONT
var selected_material: String = "steel"
var selected_girder_type: String = "i_beam"
var selected_panel_face: String = "+z"
var selected_panel_material: String = "steel"
var selected_panel_thickness: float = 0.1
var selected_module_type: String = ""
var selected_mount_normal: String = "+x"
var selection_type: String = ""
var selection_id: String = ""
var debug_enabled: bool = false
var silhouette_enabled: bool = false
var explode_enabled: bool = false
var explode_amount: float = 0.0
var view_mode: String = VIEW_EXTERIOR
var shell_mode: String = SHELL_SOLID
var modules_visible: bool = true
var markers_visible: bool = true
var marker_rule_filters: Dictionary = {}
var stress_overlay_enabled: bool = false
var grid_visible: bool = true
var cutaway_axis: String = "x"
var cutaway_depth: float = 0.0
var cutaway_beyond_mode: String = "ghost"
var network_overlay_enabled: bool = true
var port_overlay_enabled: bool = true
## The user's dry dock preference. It is kept as-is while the dock is
## unavailable so a hull change restores the dock the user asked for; use
## is_dry_dock_enabled() for the effective state.
var dry_dock_enabled: bool = true
## A hull may declare that it has no orbital dry dock (presentation data). The
## dock rig, its adaptive fixture solver, and placement retraction are then
## skipped entirely; the orbital environment and planet stay.
var dry_dock_available: bool = true
var read_only: bool = false
var hover_text: String = ""
var hover_type: String = ""
var hover_id: String = ""

var _graph: SkeletonGraph
var _command_stack: BlueprintCommandStack = BlueprintCommandStackScript.new()
var _pending_before_snapshot: Dictionary = {}
var _pending_command_label: String = ""
var _last_placement_result: Dictionary = {}
var _placement_candidate: PlacementCandidate = null
var _part_preview_root: Node3D
var _port_indicator_root: Node3D
var _port_targets: Array[Dictionary] = []
var _link_start_port: Dictionary = {}
var _edge_start_node: String = ""
var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _world_root: Node3D
var _camera: ShipyardCamera
var _orbital_environment
var _grid_root: Node3D
var _visual_root: Node3D
var _debug_root: Node3D
var _audit_root: Node3D
var _audit_report: Dictionary = {}
var _relocating_module_id: String = ""
var _exterior_view_state: Dictionary = {}
var _interior_ghost_material: StandardMaterial3D
var _dragging_roll: bool = false
var _dry_dock_host: Node3D
var _dry_dock_instance
var _dry_dock_result: Dictionary = {}
var _dry_dock_plan_signature: String = ""
var _dry_dock_bounds_input: Dictionary = {}
var _dry_dock_geometry: Array[Dictionary] = []
var _dry_dock_work_active: bool = false
var _dry_dock_work_point: Vector3 = Vector3.ZERO
var _ship_bounds_min: Vector3 = Vector3(-1.0, -1.0, -0.5)
var _ship_bounds_max: Vector3 = Vector3(1.0, 1.0, 0.5)
var _dry_dock_bounds_min: Vector3 = Vector3.ZERO
var _dry_dock_bounds_max: Vector3 = Vector3.ZERO
var _has_ship_bounds: bool = false
var _has_dry_dock_bounds: bool = false
var _dragging_orbit: bool = false
var _dragging_pan: bool = false
var _left_pan_active: bool = false
var _right_mouse_down: bool = false
var _last_mouse: Vector2 = Vector2.ZERO
var _status_banner: Label
var _last_debug_counts: Dictionary = {}
var _last_visual_result: Dictionary = {}
var _subsystem_highlight_restore: Array[Dictionary] = []
var _subsystem_highlight_id: String = ""
var _placement_preview_root: Node3D
var _placement_preview_mesh: MeshInstance3D
var _placement_preview_dots: Array[MeshInstance3D] = []
var _placement_preview_material: StandardMaterial3D
var _placement_dot_material: StandardMaterial3D
var _placement_preview_state: Dictionary = {}
var _placement_config: Dictionary = {}
var _placement_ghost_alpha: float = 0.48
var _last_preview_feedback: String = ""
var _last_candidate_preview_signature: String = ""
var _part_flashes: Array[Dictionary] = []
var _last_flash_ids: Array[String] = []
var _last_connect_flash_ids: Array[String] = []
var _pointer_screen: Vector2 = Vector2.ZERO
var _pointer_in_viewport: bool = false
var _pointer_exposure_dirty: bool = false
var _panel_target_weights: Dictionary = {}
var _panel_target_offsets: Dictionary = {}
var _panel_exposure_weights: Dictionary = {}
var _panel_offsets: Dictionary = {}
var _before_state_cache: Dictionary = {}
var _before_state_revision: int = -1
var _before_state_build_count: int = 0
var _before_state_hit_count: int = 0
var _candidate_preview_cache: Dictionary = {}
var _work_order_preview_cache: Dictionary = {}
var _work_order_pulse_targets: Array[Dictionary] = []
var _work_order_pulse_restore: Array[Dictionary] = []
var _work_order_pulse_material: StandardMaterial3D
var _work_order_pulse_phase: float = 0.0
var _work_order_pulse_active: bool = false
var _audit_marker_entries: Array[Dictionary] = []
var _link_preview_cache: Dictionary = {}
var _relocation_after_stats_cache: Dictionary = {}
var _link_preview_hit_count: int = 0
var _link_preview_eval_count: int = 0
var _compile_count: int = 0
var _audit_count: int = 0
var _route_eval_count: int = 0
var _drag_pending: bool = false
var _drag_active: bool = false
var _drag_module_id: String = ""
var _drag_press_position: Vector2 = Vector2.ZERO
var _drag_cursor_position: Vector2 = Vector2.ZERO
var _drag_previous_selection_type: String = ""
var _drag_previous_selection_id: String = ""
var _drag_previous_tool: String = TOOL_SELECT
var _drag_previous_selected_module_type: String = ""
var _drag_previous_selected_mount_normal: String = "+x"
var _drag_previous_relocating_id: String = ""
var _drag_previous_last_placement_result: Dictionary = {}
var _drag_snap_key: String = ""
var _drag_candidate = null
var _drag_candidate_cache: Dictionary = {}
var _drag_port_candidates: Array[Dictionary] = []
var _drag_port_screens: PackedVector2Array = PackedVector2Array()
var _drag_port_ids: PackedStringArray = PackedStringArray()
var _drag_port_hits: Array[Dictionary] = []
var _drag_port_pick_radius_cached: float = 18.0
var _drag_port_cache_ready: bool = false
var _drag_required_port_type: String = ""
var _drag_no_port_hit: Dictionary = {}
var _candidate_emit_pending: bool = false
var _candidate_emit_scheduled: bool = false
var _last_relocation_preview: Dictionary = {}
var _last_relocation_preview_signature: String = ""
var _candidate_signature_cache: Dictionary = {}
var _drag_start_world: Vector3 = Vector3.ZERO
var _drag_pointer_move_count: int = 0
var _drag_snap_eval_count: int = 0
var _drag_cache_hit_count: int = 0
var _drag_pointer_compile_count: int = 0
var _drag_pointer_audit_count: int = 0
var _drag_pointer_route_count: int = 0
var _drag_hud: PanelContainer
var _drag_hud_title: Label
var _drag_hud_clearance: Label
var _drag_hud_stress: Label
var _drag_hud_mass: Label
var _drag_hud_links: Label
var _drag_hud_signature: String = ""
var _view_triad
var _layers_strip: PanelContainer
var _layers_content: VBoxContainer
var _layer_shell_option: OptionButton
var _cutaway_controls: VBoxContainer
var _layer_cutaway_axis_option: OptionButton
var _layer_cutaway_slider: HSlider
var _layer_cutaway_value_label: Label
var _layer_toggles: Dictionary = {}
var _layer_rule_buttons: Dictionary = {}
var _triad_config: Dictionary = {}
var _cutaway_config: Dictionary = {}
var _cutaway_cache_signature: String = ""
var _cutaway_visibility: Dictionary = {}
var _cutaway_recompute_count: int = 0
var _cutaway_apply_count: int = 0
var _layer_presentation_signature: String = ""
var _layer_ghost_restore: Array[Dictionary] = []
var _layer_original_materials: Dictionary = {}
var _layer_mesh_cache: Dictionary = {}
var _cutaway_state_map: Dictionary = {}
var _ghost_materials: Dictionary = {}
var _layer_state_syncing: bool = false
var _exterior_shell_mode: String = SHELL_SOLID
var _bindings_table: Dictionary = {}
var _last_bulk_reroute_preview: Dictionary = {}
var _last_preview_holder: Node3D
var _preview_visual_key: String = ""
var _preview_visual_holder: Node3D = null
var _placement_part_preview_material: StandardMaterial3D = null
var _placement_part_preview_color: Color
var _placement_part_preview_alpha: float = -1.0
var _placement_part_preview_emission: float = -1.0
var _stress_tint_restore: Array[Dictionary] = []
var _stress_tint_materials: Dictionary = {}
var _stress_tint_active: bool = false
var _stress_tint_stats: Dictionary = {}
var _stress_tint_max_ratio: float = 0.0
var _stress_tint_classes: Dictionary = {}
var _stress_tint_silhouette: bool = false
var _stress_tint_signature: String = ""
var _stress_tint_targets: Array[Dictionary] = []
var _stress_tint_silhouette_targets: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	set_process(false)
	_bindings_table = ShipyardBindingsScript.load_table()
	_build_viewport()

func _process(delta: float) -> void:
	if _pointer_exposure_dirty:
		_refresh_pointer_exposure_targets()
		_pointer_exposure_dirty = false
	_update_panel_exposure(delta)
	_update_part_flashes(delta)
	_update_work_order_pulse(delta)
	_sync_process_state()

func _build_viewport() -> void:
	var dry_dock_config: Dictionary = DryDockBuilderScript.load_config()
	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_container.gui_input.connect(_on_viewport_input)
	_viewport_container.mouse_entered.connect(_on_viewport_mouse_entered)
	_viewport_container.mouse_exited.connect(_on_viewport_mouse_exited)
	add_child(_viewport_container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport_container.add_child(_viewport)
	_world_root = Node3D.new()
	_viewport.add_child(_world_root)
	_orbital_environment = OrbitalEnvironmentScene.instantiate()
	_orbital_environment.name = "OrbitalEnvironment"
	_world_root.add_child(_orbital_environment)
	_camera = ShipyardCameraScript.new()
	_camera.name = "ShipyardCamera"
	_world_root.add_child(_camera)
	_camera.configure(DryDockBuilderScript.config_dictionary(dry_dock_config, "camera", "dry_dock"))
	_camera.current = true
	_camera.view_changed.connect(_on_camera_view_changed)
	_grid_root = Node3D.new()
	_grid_root.name = "WorkPlaneGrid"
	_world_root.add_child(_grid_root)
	_visual_root = Node3D.new()
	_world_root.add_child(_visual_root)
	_debug_root = Node3D.new()
	_world_root.add_child(_debug_root)
	_audit_root = Node3D.new()
	_audit_root.name = "InteriorAuditMarkers"
	_world_root.add_child(_audit_root)
	_dry_dock_host = Node3D.new()
	_dry_dock_host.name = "DryDockHost"
	_world_root.add_child(_dry_dock_host)
	_dry_dock_instance = DryDockScene.instantiate()
	_dry_dock_instance.name = "OrbitalDryDock"
	_dry_dock_host.add_child(_dry_dock_instance)
	_build_placement_preview()
	_status_banner = Label.new()
	_status_banner.position = Vector2(12.0, 360.0)
	_status_banner.add_theme_font_size_override("font_size", 12)
	_status_banner.add_theme_color_override("font_color", UiKit.COL_MUTED)
	_status_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status_banner)
	_build_drag_hud()
	_build_view_triad()
	_build_layers_strip()

func _build_view_triad() -> void:
	_triad_config = DryDockBuilderScript.config_dictionary(
		DryDockBuilderScript.load_config(), "triad", "dry_dock"
	)
	_view_triad = ViewTriadScript.new()
	_view_triad.name = "ViewTriad"
	_view_triad.z_index = 15
	add_child(_view_triad)
	_view_triad.configure(_triad_config)
	_view_triad.set_camera(_camera)
	_view_triad.face_requested.connect(_on_triad_face_requested)
	_view_triad.roll_drag_requested.connect(_on_triad_roll_drag_requested)
	_view_triad.hero_requested.connect(_on_triad_hero_requested)

func _on_triad_face_requested(face: String) -> void:
	var normalized := face.to_lower()
	if ["top", "side", "front"].has(normalized):
		set_camera_preset(normalized)
	if _view_triad != null:
		_view_triad.set_active_face(normalized)

func _on_triad_roll_drag_requested(delta_radians: float) -> void:
	roll_camera(delta_radians)
	_sync_triad_active_preset()

func _on_triad_hero_requested() -> void:
	reset_camera_hero()

func _on_camera_view_changed(preset_name: String) -> void:
	if _view_triad != null:
		_view_triad.set_active_face(preset_name)
	camera_state_changed.emit(_camera.get_view_state() if _camera != null else {})

func reset_camera_hero() -> void:
	if _camera == null:
		return
	_camera.set_preset("hero")
	_camera.set_roll(0.0)
	set_camera_preset("hero")
	if _view_triad != null:
		_view_triad.set_active_face("hero")

func _sync_triad_active_preset() -> void:
	if _view_triad == null or _camera == null:
		return
	_view_triad.set_active_face(str(_camera.preset))

func _build_layers_strip() -> void:
	var cutaway_cfg = config.get("cutaway", {}) if not config.is_empty() else Catalog.shipbuilding.get("cutaway", {})
	_cutaway_config = cutaway_cfg if cutaway_cfg is Dictionary else {}
	if _cutaway_config.is_empty():
		_cutaway_config = {
			"default_axis": "x", "default_depth": 0.0, "beyond_mode": "ghost",
			"ghost_alpha": 0.18, "ghost_color": "palette:ship.marker.muted"
		}
	cutaway_axis = CutawayStateScript.normalize_axis(_cutaway_config.get("default_axis", "x"))
	cutaway_depth = CutawayStateScript.normalize_depth(_cutaway_config.get("default_depth", 0.0))
	cutaway_beyond_mode = CutawayStateScript.normalize_mode(_cutaway_config.get("beyond_mode", "ghost"))
	marker_rule_filters = WorkspaceStateScript.default_marker_rule_filters(config)
	_layers_strip = PanelContainer.new()
	_layers_strip.name = "LayersStrip"
	_layers_strip.z_index = 14
	_layers_strip.anchor_left = 0.0
	_layers_strip.anchor_right = 0.0
	_layers_strip.anchor_top = 0.0
	_layers_strip.anchor_bottom = 0.0
	_layers_strip.offset_left = 10.0
	_layers_strip.offset_top = 10.0
	_layers_strip.offset_right = 252.0
	_layers_strip.offset_bottom = 340.0
	_layers_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.apply_variation(_layers_strip, "HudStripPanel")
	add_child(_layers_strip)
	_layers_content = VBoxContainer.new()
	_layers_content.add_theme_constant_override("separation", 2)
	_layers_strip.add_child(_layers_content)
	var title := Label.new()
	title.text = "LAYERS"
	title.theme_type_variation = &"SectionLabel"
	_layers_content.add_child(title)
	# Shell mode row.
	var shell_row := HBoxContainer.new()
	shell_row.add_theme_constant_override("separation", 4)
	_layers_content.add_child(shell_row)
	var shell_label := Label.new()
	shell_label.text = "Shell"
	shell_label.theme_type_variation = &"HudLabel"
	shell_label.custom_minimum_size.x = 58
	shell_row.add_child(shell_label)
	_layer_shell_option = OptionButton.new()
	_layer_shell_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_shell_option.add_theme_font_size_override("font_size", 11)
	for mode_id in SHELL_MODES:
		_layer_shell_option.add_item(str(SHELL_LABELS.get(mode_id, mode_id.capitalize())))
		_layer_shell_option.set_item_metadata(_layer_shell_option.item_count - 1, mode_id)
	_layer_shell_option.item_selected.connect(_on_layer_shell_selected)
	shell_row.add_child(_layer_shell_option)
	# Cutaway axis/depth controls, visible only for Shell=Cutaway.
	_cutaway_controls = VBoxContainer.new()
	_cutaway_controls.add_theme_constant_override("separation", 2)
	_cutaway_controls.visible = false
	_layers_content.add_child(_cutaway_controls)
	var axis_row := HBoxContainer.new()
	axis_row.add_theme_constant_override("separation", 4)
	_cutaway_controls.add_child(axis_row)
	var axis_label := Label.new()
	axis_label.text = "Axis"
	axis_label.theme_type_variation = &"HudLabel"
	axis_label.custom_minimum_size.x = 58
	axis_row.add_child(axis_label)
	_layer_cutaway_axis_option = OptionButton.new()
	_layer_cutaway_axis_option.add_theme_font_size_override("font_size", 11)
	for axis_id in ["x", "y", "z"]:
		_layer_cutaway_axis_option.add_item(axis_id.to_upper())
		_layer_cutaway_axis_option.set_item_metadata(_layer_cutaway_axis_option.item_count - 1, axis_id)
	_layer_cutaway_axis_option.item_selected.connect(_on_cutaway_axis_selected)
	axis_row.add_child(_layer_cutaway_axis_option)
	var depth_row := HBoxContainer.new()
	depth_row.add_theme_constant_override("separation", 4)
	_cutaway_controls.add_child(depth_row)
	var depth_label := Label.new()
	depth_label.text = "Depth"
	depth_label.theme_type_variation = &"HudLabel"
	depth_label.custom_minimum_size.x = 58
	depth_row.add_child(depth_label)
	_layer_cutaway_slider = HSlider.new()
	_layer_cutaway_slider.min_value = 0.0
	_layer_cutaway_slider.max_value = 1.0
	_layer_cutaway_slider.step = 0.01
	_layer_cutaway_slider.value = 0.0
	_layer_cutaway_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_cutaway_slider.editable = true
	_layer_cutaway_slider.value_changed.connect(_on_cutaway_depth_changed)
	depth_row.add_child(_layer_cutaway_slider)
	_layer_cutaway_value_label = Label.new()
	_layer_cutaway_value_label.text = "0.00"
	_layer_cutaway_value_label.theme_type_variation = &"DataSmallLabel"
	_layer_cutaway_value_label.custom_minimum_size.x = 34
	depth_row.add_child(_layer_cutaway_value_label)
	# Layer toggle rows.
	for entry in [
		["silhouette", "Silhouette [H]"],
		["modules", "Modules"],
		["conduits", "Conduits [N]"],
		["ports", "Ports [P]"],
		["markers", "Markers"],
		["stress", "Stress"],
		["grid", "Grid"],
		["dock", "Dock [D]"]
	]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_layers_content.add_child(row)
		var check := CheckBox.new()
		check.text = str(entry[1])
		check.add_theme_font_size_override("font_size", 11)
		check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		check.toggled.connect(_on_layer_toggle.bind(str(entry[0])))
		row.add_child(check)
		_layer_toggles[str(entry[0])] = check
	_layers_content.add_child(HSeparator.new())
	var filter_label := Label.new()
	filter_label.text = "MARKER / WORK-ORDER FILTERS"
	filter_label.theme_type_variation = &"FieldLabel"
	_layers_content.add_child(filter_label)
	var filter_flow := HFlowContainer.new()
	filter_flow.add_theme_constant_override("h_separation", 3)
	filter_flow.add_theme_constant_override("v_separation", 2)
	_layers_content.add_child(filter_flow)
	var filter_labels := {
		"conduit_through_module": "CONDUIT",
		"power_fuel_crossing": "RACEWAY",
		"blocked_link": "BLOCKED",
		"module_no_service_access": "ACCESS"
	}
	for rule_id in WorkspaceStateScript._known_rules(config):
		var chip := Button.new()
		chip.text = str(filter_labels.get(rule_id, rule_id.to_upper()))
		chip.toggle_mode = true
		chip.button_pressed = true
		chip.theme_type_variation = &"SmallButton"
		chip.add_theme_font_size_override("font_size", 10)
		chip.tooltip_text = "Filter %s findings in both 3D markers and the work-order list." % rule_id.replace("_", " ")
		chip.toggled.connect(_on_marker_rule_filter_toggled.bind(rule_id))
		filter_flow.add_child(chip)
		_layer_rule_buttons[rule_id] = chip
	_sync_layer_controls()

func _sync_layer_controls() -> void:
	_layer_state_syncing = true
	if _layer_shell_option != null:
		var shell_index := maxi(_layer_shell_option.get_item_index(SHELL_MODES.find(shell_mode)), 0)
		for index in range(_layer_shell_option.item_count):
			if str(_layer_shell_option.get_item_metadata(index)) == shell_mode:
				shell_index = index
				break
		_layer_shell_option.select(shell_index)
	if _cutaway_controls != null:
		_cutaway_controls.visible = shell_mode == SHELL_CUTAWAY
	if _layer_cutaway_axis_option != null:
		for index in range(_layer_cutaway_axis_option.item_count):
			if str(_layer_cutaway_axis_option.get_item_metadata(index)) == cutaway_axis:
				_layer_cutaway_axis_option.select(index)
				break
	if _layer_cutaway_slider != null:
		_layer_cutaway_slider.set_value_no_signal(cutaway_depth)
	if _layer_cutaway_value_label != null:
		_layer_cutaway_value_label.text = "%.2f" % cutaway_depth
	var toggle_values := {
		"silhouette": silhouette_enabled,
		"modules": modules_visible,
		"conduits": network_overlay_enabled,
		"ports": port_overlay_enabled,
		"markers": markers_visible,
		"stress": stress_overlay_enabled,
		"grid": grid_visible,
		# The dock toggle shows the effective state: a hull without a dock keeps
		# the preference (get_layer_state) but must not read as dock-on.
		"dock": dry_dock_enabled and dry_dock_available
	}
	for key in toggle_values.keys():
		if _layer_toggles.has(key):
			var check: CheckBox = _layer_toggles[key]
			check.set_pressed_no_signal(bool(toggle_values[key]))
	for rule_id in _layer_rule_buttons.keys():
		var chip: Button = _layer_rule_buttons[rule_id]
		chip.set_pressed_no_signal(bool(marker_rule_filters.get(rule_id, true)))
	_layer_state_syncing = false

func _on_layer_shell_selected(index: int) -> void:
	if _layer_state_syncing or _layer_shell_option == null:
		return
	set_shell_mode(str(_layer_shell_option.get_item_metadata(index)))

func _on_cutaway_axis_selected(index: int) -> void:
	if _layer_state_syncing or _layer_cutaway_axis_option == null:
		return
	set_cutaway_axis(str(_layer_cutaway_axis_option.get_item_metadata(index)))

func _on_cutaway_depth_changed(value: float) -> void:
	if _layer_state_syncing:
		return
	set_cutaway_depth(value)

func _on_layer_toggle(pressed: bool, key: String) -> void:
	if _layer_state_syncing:
		return
	match key:
		"silhouette":
			set_silhouette_enabled(pressed)
		"modules":
			set_modules_visible(pressed)
		"conduits":
			set_network_overlay_enabled(pressed)
		"ports":
			set_port_overlay_enabled(pressed)
		"markers":
			set_markers_visible(pressed)
		"stress":
			set_stress_overlay_enabled(pressed)
		"grid":
			set_grid_visible(pressed)
		"dock":
			set_dry_dock_enabled(pressed)

func _on_marker_rule_filter_toggled(pressed: bool, rule_id: String) -> void:
	if _layer_state_syncing:
		return
	set_marker_rule_filter(rule_id, pressed)

func _build_placement_preview() -> void:
	_placement_config = DryDockBuilderScript.config_dictionary(
		DryDockBuilderScript.load_config(), "placement", "dry_dock"
	)
	var colors: Dictionary = DryDockBuilderScript.config_dictionary(
		_placement_config, "colors", "dry_dock.placement"
	)
	_placement_ghost_alpha = DryDockBuilderScript.config_float(
		_placement_config, "ghost_alpha", "dry_dock.placement"
	)
	var valid_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, "valid", "dry_dock.placement.colors"),
		"dry_dock.placement.colors.valid"
	)
	var snap_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, "snap", "dry_dock.placement.colors"),
		"dry_dock.placement.colors.snap"
	)
	_placement_preview_material = _make_preview_material(valid_color, _placement_ghost_alpha)
	_placement_dot_material = _make_preview_material(snap_color, 0.92)
	_placement_preview_root = Node3D.new()
	_placement_preview_root.name = "PlacementPreview"
	_world_root.add_child(_placement_preview_root)
	var unit_mesh := BoxMesh.new()
	unit_mesh.size = Vector3.ONE
	_placement_preview_mesh = MeshInstance3D.new()
	_placement_preview_mesh.name = "Ghost"
	_placement_preview_mesh.mesh = unit_mesh
	_placement_preview_mesh.material_override = _placement_preview_material
	_placement_preview_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_placement_preview_mesh.visible = false
	_placement_preview_root.add_child(_placement_preview_mesh)
	_part_preview_root = Node3D.new()
	_part_preview_root.name = "ActualPartPreviewRoot"
	_placement_preview_root.add_child(_part_preview_root)
	_port_indicator_root = Node3D.new()
	_port_indicator_root.name = "MountingPorts"
	_world_root.add_child(_port_indicator_root)
	var dot_count := DryDockBuilderScript.config_int(
		_placement_config, "snap_dot_count", "dry_dock.placement"
	)
	for index in range(dot_count):
		var dot := MeshInstance3D.new()
		dot.name = "SnapDot%02d" % index
		dot.mesh = unit_mesh
		dot.material_override = _placement_dot_material
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot.visible = false
		_placement_preview_root.add_child(dot)
		_placement_preview_dots.append(dot)

func _make_preview_material(color: Color, alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = PaletteData.with_alpha(color, alpha)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	return material

func _build_drag_hud() -> void:
	_drag_hud = PanelContainer.new()
	_drag_hud.name = "DragCursorHud"
	_drag_hud.visible = false
	_drag_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_hud.z_index = 20
	UiKit.apply_variation(_drag_hud, "HudPanel")
	add_child(_drag_hud)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 1)
	_drag_hud.add_child(content)
	_drag_hud_title = Label.new()
	_drag_hud_title.theme_type_variation = &"HudHeaderLabel"
	_drag_hud_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_drag_hud_title)
	_drag_hud_clearance = Label.new()
	_drag_hud_clearance.theme_type_variation = &"DataLabel"
	_drag_hud_clearance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_drag_hud_clearance)
	_drag_hud_stress = Label.new()
	_drag_hud_stress.theme_type_variation = &"DataLabel"
	_drag_hud_stress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_drag_hud_stress)
	_drag_hud_mass = Label.new()
	_drag_hud_mass.theme_type_variation = &"DataLabel"
	_drag_hud_mass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_drag_hud_mass)
	_drag_hud_links = Label.new()
	_drag_hud_links.theme_type_variation = &"DataSmallLabel"
	_drag_hud_links.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_drag_hud_links)

func set_design(p_design: ShipDesign) -> void:
	_clear_drag_session(false)
	_clear_stress_tint()
	_relocating_module_id = ""
	clear_work_order_hover()
	_reset_placement_preview_state()
	_clear_part_flashes()
	_dry_dock_plan_signature = ""
	design = p_design
	config = Catalog.shipbuilding if not Catalog.shipbuilding.is_empty() else MaterialLibrary.load_config()
	var raw_cutaway_cfg = config.get("cutaway", {})
	_cutaway_config = raw_cutaway_cfg if raw_cutaway_cfg is Dictionary else {}
	_ghost_materials.clear()
	if marker_rule_filters.is_empty():
		marker_rule_filters = WorkspaceStateScript.default_marker_rule_filters(config)
	else:
		for rule_id in WorkspaceStateScript._known_rules(config):
			if not marker_rule_filters.has(rule_id):
				marker_rule_filters[rule_id] = true
	grid_unit = maxf(float(design.grid_unit), MaterialLibrary.get_grid_unit(config)) if design != null else MaterialLibrary.get_grid_unit(config)
	selected_panel_thickness = float(config.get("panel", {}).get("default_thickness", selected_panel_thickness))
	selected_panel_face = str(config.get("panel", {}).get("default_face", selected_panel_face))
	_graph = SkeletonGraph.new(config)
	_graph.load_design(design)
	_command_stack.reset(_document_fingerprint())
	_invalidate_preview_caches()
	_pending_before_snapshot = {}
	_pending_command_label = ""
	_edge_start_node = ""
	_link_start_port = {}
	_last_placement_result = {}
	_set_placement_candidate(null)
	_last_preview_feedback = ""
	selection_type = ""
	selection_id = ""
	_clear_subsystem_highlight()
	hover_type = ""
	hover_id = ""
	if not hover_text.is_empty():
		hover_text = ""
		hover_changed.emit(hover_text)
	_reset_panel_exposure_state()
	_cutaway_cache_signature = ""
	_cutaway_visibility = {}
	_cutaway_state_map = {}
	explode_enabled = design != null and bool(design.volumetric) and view_mode != VIEW_COMPONENTS
	explode_amount = VOLUMETRIC_EXPLODE_DEFAULT if explode_enabled else 0.0
	_audit_report = _compute_audit_report()
	_rebuild_visuals()
	_rebuild_port_indicators()
	_fit_camera_to_design()
	document_revision_changed.emit(_command_stack.revision)
	view_mode_changed.emit(explode_enabled, explode_amount)
	audit_changed.emit(get_audit_report())
	_sync_layer_controls()
	_sync_triad_active_preset()

func set_read_only(value: bool) -> void:
	read_only = value
	if read_only:
		_clear_drag_session(false)
		_clear_stress_tint()
		_relocating_module_id = ""
		active_tool = TOOL_SELECT
		_edge_start_node = ""
		_clear_placement_preview()
		_set_placement_candidate(null)
		_rebuild_port_indicators()
	_update_status_banner()
	_mark_pointer_exposure_dirty()

func set_stats(p_stats: Dictionary) -> void:
	stats = p_stats
	if debug_enabled:
		_rebuild_visuals()

func set_tool(tool: String) -> void:
	if read_only and tool != TOOL_SELECT:
		active_tool = TOOL_SELECT
		_edge_start_node = ""
		_clear_placement_preview()
		_update_status_banner()
		_mark_pointer_exposure_dirty()
		return
	if TOOL_LABELS.has(tool):
		_clear_drag_session(false)
		_clear_stress_tint()
		_relocating_module_id = ""
		active_tool = tool
		_edge_start_node = ""
		if tool != TOOL_LINK:
			_link_start_port = {}
		_set_placement_candidate(null)
		_last_placement_result = {}
		_clear_placement_preview()
		_update_status_banner()
		_rebuild_port_indicators()
		placement_feedback.emit(_contextual_instruction(), true)
		show_selected_part_preview()
		_mark_pointer_exposure_dirty()

func cancel_placement() -> bool:
	if _drag_active or _drag_pending:
		_cancel_module_drag(false)
		return true
	if active_tool == TOOL_SELECT and _edge_start_node.is_empty() and _link_start_port.is_empty() and _relocating_module_id.is_empty():
		return false
	_clear_drag_session(false)
	_clear_stress_tint()
	_relocating_module_id = ""
	_edge_start_node = ""
	_link_start_port = {}
	_set_placement_candidate(null)
	_last_placement_result = {}
	active_tool = TOOL_SELECT
	_clear_placement_preview()
	_update_status_banner()
	_rebuild_port_indicators()
	placement_feedback.emit("Placement cancelled. Selection mode restored.", true)
	_mark_pointer_exposure_dirty()
	return true

func is_placement_active() -> bool:
	return _is_placement_tool(active_tool)

func set_depth_offset(value: float) -> void:
	var precision := int(config.get("serialization_precision", 4))
	var clamped := clampf(value, -DEPTH_LIMIT, DEPTH_LIMIT)
	var normalized := SkeletonGraph.fixed_float(roundf(clamped / maxf(grid_unit, 0.0001)) * grid_unit, precision)
	if is_equal_approx(normalized, depth_offset):
		return
	depth_offset = normalized
	_reset_placement_preview_state()
	_refresh_work_plane_visuals()
	depth_offset_changed.emit(depth_offset)
	if _is_placement_tool(active_tool):
		show_selected_part_preview()

func adjust_placement_depth(steps: int) -> bool:
	if read_only or not _is_placement_tool(active_tool) or steps == 0:
		return false
	var previous := depth_offset
	set_depth_offset(depth_offset + float(steps) * grid_unit)
	return not is_equal_approx(previous, depth_offset)

func set_work_plane(plane_name: String) -> void:
	var normalized := plane_name.to_lower()
	if not WORK_PLANE_LABELS.has(normalized) or normalized == work_plane:
		return
	work_plane = normalized
	_edge_start_node = ""
	_set_placement_candidate(null)
	_reset_placement_preview_state()
	_rebuild_visuals()
	placement_feedback.emit(_contextual_instruction(), true)
	show_selected_part_preview()

func get_work_plane() -> String:
	return work_plane

func toggle_debug_overlay() -> void:
	debug_enabled = not debug_enabled
	_rebuild_visuals()

func set_debug_enabled(value: bool) -> void:
	if debug_enabled != value:
		debug_enabled = value
		_rebuild_visuals()

func toggle_network_overlay() -> void:
	network_overlay_enabled = not network_overlay_enabled
	if not _refresh_ship_visuals():
		_rebuild_visuals()

func set_network_overlay_enabled(value: bool) -> void:
	if network_overlay_enabled == value:
		_sync_layer_controls()
		return
	network_overlay_enabled = value
	if not _refresh_ship_visuals():
		_rebuild_visuals()
	_sync_layer_controls()
	_emit_layer_state_changed()

func toggle_port_overlay() -> void:
	port_overlay_enabled = not port_overlay_enabled
	_rebuild_port_indicators()
	_sync_layer_controls()
	_emit_layer_state_changed()

func set_port_overlay_enabled(value: bool) -> void:
	if port_overlay_enabled == value:
		_sync_layer_controls()
		return
	port_overlay_enabled = value
	_rebuild_port_indicators()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_view_mode() -> String:
	return view_mode

func is_components_mode() -> bool:
	return view_mode == VIEW_COMPONENTS

func set_view_mode(mode: String) -> void:
	var normalized := VIEW_COMPONENTS if str(mode).to_lower() == VIEW_COMPONENTS else VIEW_EXTERIOR
	if normalized == view_mode:
		return
	_clear_drag_session(false)
	_clear_stress_tint()
	_dragging_roll = false
	if normalized == VIEW_COMPONENTS:
		_exterior_view_state = _camera.get_view_state() if _camera != null else {}
		_exterior_shell_mode = shell_mode if shell_mode != SHELL_HIDDEN else SHELL_SOLID
		if shell_mode != SHELL_HIDDEN:
			shell_mode = SHELL_HIDDEN
		_reset_panel_exposure_state()
	else:
		if shell_mode == SHELL_HIDDEN and _exterior_shell_mode != SHELL_HIDDEN:
			shell_mode = _exterior_shell_mode
	view_mode = normalized
	if view_mode != VIEW_COMPONENTS:
		explode_enabled = design != null and bool(design.volumetric)
		explode_amount = VOLUMETRIC_EXPLODE_DEFAULT if explode_enabled else 0.0
	_rebuild_visuals()
	_sync_layer_controls()
	_emit_layer_state_changed()
	_sync_triad_active_preset()
	if _camera != null:
		if view_mode == VIEW_COMPONENTS:
			_camera.set_preset("top")
			_camera.fit_to_bounds(false)
		elif not _exterior_view_state.is_empty():
			_camera.apply_view_state(_exterior_view_state)
			_exterior_view_state = {}
		else:
			_camera.set_preset("hero")
			fit_camera_to_design()
	_rebuild_port_indicators()
	view_layout_changed.emit(view_mode)
	view_mode_changed.emit(explode_enabled, explode_amount)
	_mark_pointer_exposure_dirty()

func toggle_components_mode() -> void:
	set_view_mode(VIEW_EXTERIOR if view_mode == VIEW_COMPONENTS else VIEW_COMPONENTS)

func _cutaway_settings() -> Dictionary:
	if _cutaway_config.is_empty():
		var raw = config.get("cutaway", {})
		_cutaway_config = raw if raw is Dictionary else {}
	return _cutaway_config

func get_shell_mode() -> String:
	return shell_mode

func set_shell_mode(mode: String) -> void:
	var normalized := WorkspaceStateScript.normalize_shell_mode(mode)
	if shell_mode == normalized:
		_sync_layer_controls()
		return
	shell_mode = normalized
	if shell_mode != SHELL_HIDDEN and view_mode == VIEW_EXTERIOR:
		_exterior_shell_mode = shell_mode
	_rebuild_visuals()
	_sync_layer_controls()
	_emit_layer_state_changed()

func set_cutaway_axis(axis: String) -> void:
	var normalized := CutawayStateScript.normalize_axis(axis)
	if cutaway_axis == normalized:
		_sync_layer_controls()
		return
	cutaway_axis = normalized
	_apply_layer_presentation()
	_sync_layer_controls()
	_emit_layer_state_changed()

func set_cutaway_depth(depth: float) -> void:
	var normalized := CutawayStateScript.normalize_depth(depth)
	if is_equal_approx(cutaway_depth, normalized):
		_sync_layer_controls()
		return
	cutaway_depth = normalized
	_apply_layer_presentation()
	_sync_layer_controls()
	_emit_layer_state_changed()

func set_cutaway_beyond_mode(mode: String) -> void:
	var normalized := CutawayStateScript.normalize_mode(mode)
	if cutaway_beyond_mode == normalized:
		return
	cutaway_beyond_mode = normalized
	_apply_layer_presentation()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_cutaway_state() -> Dictionary:
	return {
		"axis": cutaway_axis,
		"depth": cutaway_depth,
		"beyond_mode": cutaway_beyond_mode,
		"shell_mode": shell_mode,
		"active": shell_mode == SHELL_CUTAWAY,
		"signature": _cutaway_cache_signature,
		"recompute_count": _cutaway_recompute_count,
		"apply_count": _cutaway_apply_count,
		"threshold": float(_cutaway_visibility.get("threshold", 0.0)),
		"counts": (_cutaway_visibility.get("counts", {}) as Dictionary).duplicate(true),
		"hidden": (_cutaway_visibility.get("hidden", []) as Array).duplicate(),
		"ghosted": (_cutaway_visibility.get("ghosted", []) as Array).duplicate()
	}

func get_modules_visible() -> bool:
	return modules_visible

func set_modules_visible(value: bool) -> void:
	if modules_visible == value:
		_sync_layer_controls()
		return
	modules_visible = value
	_apply_layer_presentation()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_markers_visible() -> bool:
	return markers_visible

func set_markers_visible(value: bool) -> void:
	if markers_visible == value:
		_sync_layer_controls()
		return
	markers_visible = value
	_rebuild_audit_markers()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_marker_rule_filters() -> Dictionary:
	return marker_rule_filters.duplicate(true)

func set_marker_rule_filter(rule_id: String, enabled: bool) -> void:
	if rule_id.is_empty():
		return
	if bool(marker_rule_filters.get(rule_id, true)) == enabled:
		_sync_layer_controls()
		return
	marker_rule_filters[rule_id] = enabled
	_rebuild_audit_markers()
	_sync_layer_controls()
	_emit_layer_state_changed()

func set_marker_rule_filters(filters: Dictionary) -> void:
	var normalized := WorkspaceStateScript.normalize_marker_rule_filters(filters, config)
	if normalized == marker_rule_filters:
		_sync_layer_controls()
		return
	marker_rule_filters = normalized
	_rebuild_audit_markers()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_stress_overlay_enabled() -> bool:
	return stress_overlay_enabled

func set_stress_overlay_enabled(value: bool) -> void:
	if stress_overlay_enabled == value:
		_sync_layer_controls()
		return
	stress_overlay_enabled = value
	if not _refresh_ship_visuals():
		_rebuild_visuals()
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_grid_visible() -> bool:
	return grid_visible

func set_grid_visible(value: bool) -> void:
	if grid_visible == value:
		_sync_layer_controls()
		return
	grid_visible = value
	if _grid_root != null:
		_grid_root.visible = grid_visible
	_sync_layer_controls()
	_emit_layer_state_changed()

func get_layer_state() -> Dictionary:
	return {
		"shell_mode": shell_mode,
		"silhouette": silhouette_enabled,
		"modules": modules_visible,
		"conduits": network_overlay_enabled,
		"ports": port_overlay_enabled,
		"markers": markers_visible,
		"marker_rule_filters": marker_rule_filters.duplicate(true),
		"stress": stress_overlay_enabled,
		"grid": grid_visible,
		"dock": dry_dock_enabled,
		"cutaway_axis": cutaway_axis,
		"cutaway_depth": cutaway_depth,
		"cutaway_beyond_mode": cutaway_beyond_mode
	}

func set_layer_state(state: Dictionary) -> void:
	var normalized := WorkspaceStateScript.normalize_layers(state, config)
	shell_mode = str(normalized.get("shell_mode", SHELL_SOLID))
	silhouette_enabled = bool(normalized.get("silhouette", false))
	modules_visible = bool(normalized.get("modules", true))
	network_overlay_enabled = bool(normalized.get("conduits", true))
	port_overlay_enabled = bool(normalized.get("ports", true))
	markers_visible = bool(normalized.get("markers", true))
	marker_rule_filters = (normalized.get("marker_rule_filters", {}) as Dictionary).duplicate(true)
	stress_overlay_enabled = bool(normalized.get("stress", false))
	grid_visible = bool(normalized.get("grid", true))
	dry_dock_enabled = bool(normalized.get("dock", true))
	cutaway_axis = str(normalized.get("cutaway_axis", "x"))
	cutaway_depth = float(normalized.get("cutaway_depth", 0.0))
	cutaway_beyond_mode = str(normalized.get("cutaway_beyond_mode", "ghost"))
	if _dry_dock_host != null:
		_dry_dock_host.visible = dry_dock_enabled and dry_dock_available
	if _grid_root != null:
		_grid_root.visible = grid_visible
	_rebuild_visuals()
	_rebuild_port_indicators()
	_rebuild_audit_markers()
	_sync_layer_controls()
	_emit_layer_state_changed()

func _emit_layer_state_changed() -> void:
	layer_state_changed.emit(get_layer_state())

func get_bindings_table() -> Dictionary:
	return _bindings_table

func _ghost_material_for(key: String) -> StandardMaterial3D:
	if _ghost_materials.has(key):
		return _ghost_materials[key]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	var color: Color
	var alpha: float
	if key == "cutaway":
		var cut_cfg := _cutaway_settings()
		var token := str(cut_cfg.get("ghost_color", "palette:ship.marker.muted"))
		color = PaletteData.resolve(token, _interior_color("ghost", "ship.marker.muted"))
		alpha = clampf(float(cut_cfg.get("ghost_alpha", 0.18)), 0.0, 1.0)
	else:
		color = _interior_color("ghost", "ship.marker.muted")
		alpha = clampf(float(_interior_config().get("ghost_alpha", 0.16)), 0.0, 1.0)
	material.albedo_color = PaletteData.with_alpha(color, alpha)
	_ghost_materials[key] = material
	return material

func _holder_meshes(holder: Node3D) -> Array:
	var key := holder.get_instance_id()
	if _layer_mesh_cache.has(key):
		return _layer_mesh_cache[key]
	var meshes: Array = []
	if holder is MeshInstance3D:
		meshes.append(holder)
	for child in holder.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			meshes.append(child)
	_layer_mesh_cache[key] = meshes
	return meshes

func _apply_holder_ghost_key(holder: Node3D, ghost_key: String) -> void:
	var previous := str(holder.get_meta("applied_ghost_key", ""))
	if previous == ghost_key:
		return
	var meshes := _holder_meshes(holder)
	if ghost_key.is_empty():
		for raw_mesh in meshes:
			var mesh := raw_mesh as MeshInstance3D
			if mesh == null or not is_instance_valid(mesh):
				continue
			var mesh_id := mesh.get_instance_id()
			if _layer_original_materials.has(mesh_id):
				var entry: Dictionary = _layer_original_materials[mesh_id]
				if entry.get("mesh", null) == mesh:
					var original = entry.get("material", null)
					mesh.material_override = original if original is Material else null
				_layer_original_materials.erase(mesh_id)
		holder.set_meta("applied_ghost_key", "")
		return
	var material := _ghost_material_for(ghost_key)
	for raw_mesh in meshes:
		var mesh := raw_mesh as MeshInstance3D
		if mesh == null or not is_instance_valid(mesh):
			continue
		var mesh_id := mesh.get_instance_id()
		if not _layer_original_materials.has(mesh_id):
			_layer_original_materials[mesh_id] = {"mesh": mesh, "material": mesh.material_override}
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.set_meta("applied_ghost_key", ghost_key)

func _collect_part_centroids() -> Dictionary:
	var result: Dictionary = {}
	for mapping in [
		["panel_nodes", "panel"],
		["module_nodes", "module"],
		["edge_nodes", "edge"],
		["node_nodes", "node"],
		["link_nodes", "link"]
	]:
		var holders: Dictionary = _last_visual_result.get(str(mapping[0]), {})
		var prefix := str(mapping[1])
		for raw_id in holders.keys():
			var holder = holders[raw_id]
			if not (holder is Node3D) or not is_instance_valid(holder):
				continue
			var box := _holder_world_aabb(holder)
			var centroid := box.get_center() if box.size.length_squared() > 0.000001 else (holder as Node3D).global_position
			result["%s:%s" % [prefix, str(raw_id)]] = centroid
	return result

func _layer_part_state(part_key: String, cutaway_active: bool) -> String:
	if cutaway_active:
		return str(_cutaway_state_map.get(part_key, CutawayStateScript.STATE_VISIBLE))
	return CutawayStateScript.STATE_VISIBLE

func _apply_holder_desired(holder: Node3D, visible_now: bool, ghost_key: String, interior_ghost_flag: bool, state: String) -> void:
	if not is_instance_valid(holder):
		return
	if bool(holder.get_meta("part_hidden", false)) != (not visible_now):
		holder.set_meta("part_hidden", not visible_now)
	if holder.visible != visible_now:
		holder.visible = visible_now
	if str(holder.get_meta("cutaway_state", "")) != state:
		holder.set_meta("cutaway_state", state)
	if bool(holder.get_meta("cutaway_ghost", false)) != (state == CutawayStateScript.STATE_GHOST):
		holder.set_meta("cutaway_ghost", state == CutawayStateScript.STATE_GHOST)
	if bool(holder.get_meta("interior_ghost", false)) != interior_ghost_flag:
		holder.set_meta("interior_ghost", interior_ghost_flag)
	_apply_holder_ghost_key(holder, ghost_key if visible_now else "")

func _apply_layer_presentation() -> void:
	if _last_visual_result.is_empty():
		return
	_layer_presentation_signature = "%s|%s|%s|%s|%s|%s" % [
		view_mode, shell_mode, str(modules_visible), str(_command_stack.revision if _command_stack != null else 0),
		str(_last_visual_result.get("holder", null) != null), str(_last_visual_result.get("counts", {}).get("panels", 0))
	]
	var cutaway_active := shell_mode == SHELL_CUTAWAY
	var cutaway_sig := CutawayStateScript.signature(
		_command_stack.revision if _command_stack != null else 0,
		cutaway_axis, cutaway_depth, cutaway_beyond_mode, cutaway_active
	)
	if cutaway_active:
		if cutaway_sig != _cutaway_cache_signature or _cutaway_visibility.is_empty():
			var centroids := _collect_part_centroids()
			var min_bounds := _ship_bounds_min
			var max_bounds := _ship_bounds_max
			if not _has_ship_bounds:
				min_bounds = Vector3(-1.0, -1.0, -0.5)
				max_bounds = Vector3(1.0, 1.0, 0.5)
			_cutaway_visibility = CutawayStateScript.partition(
				centroids, min_bounds, max_bounds, cutaway_axis, cutaway_depth, cutaway_beyond_mode
			)
			_cutaway_state_map = {}
			for key in _cutaway_visibility.get("visible", []):
				_cutaway_state_map[str(key)] = CutawayStateScript.STATE_VISIBLE
			for key in _cutaway_visibility.get("hidden", []):
				_cutaway_state_map[str(key)] = CutawayStateScript.STATE_HIDDEN
			for key in _cutaway_visibility.get("ghosted", []):
				_cutaway_state_map[str(key)] = CutawayStateScript.STATE_GHOST
			_cutaway_cache_signature = cutaway_sig
			_cutaway_recompute_count += 1
	else:
		if _cutaway_cache_signature != cutaway_sig or _cutaway_visibility.is_empty():
			_cutaway_visibility = CutawayStateScript.partition({}, _ship_bounds_min, _ship_bounds_max, cutaway_axis, cutaway_depth, cutaway_beyond_mode)
			_cutaway_state_map = {}
			_cutaway_cache_signature = cutaway_sig
	_cutaway_apply_count += 1
	var components_mode := view_mode == VIEW_COMPONENTS
	var rules: Dictionary = config.get("exposure_rules", {})
	var resolved := _resolved_module_map() if components_mode else {}
	# Shell panels.
	var panel_nodes: Dictionary = _last_visual_result.get("panel_nodes", {})
	if not panel_nodes.is_empty():
		for raw_id in panel_nodes.keys():
			var holder = panel_nodes[raw_id]
			if not (holder is Node3D) or not is_instance_valid(holder):
				continue
			var state := CutawayStateScript.STATE_VISIBLE
			var ghost_key := ""
			match shell_mode:
				SHELL_HIDDEN:
					state = CutawayStateScript.STATE_HIDDEN
				SHELL_GHOST:
					state = CutawayStateScript.STATE_GHOST
					ghost_key = "shell"
				SHELL_CUTAWAY:
					state = _layer_part_state("panel:%s" % str(raw_id), true)
					if state == CutawayStateScript.STATE_GHOST:
						ghost_key = "cutaway"
			_apply_holder_desired(holder as Node3D, state != CutawayStateScript.STATE_HIDDEN, ghost_key, false, state)
	# Modules.
	var module_nodes: Dictionary = _last_visual_result.get("module_nodes", {})
	if not module_nodes.is_empty():
		for raw_id in module_nodes.keys():
			var holder = module_nodes[raw_id]
			if not (holder is Node3D) or not is_instance_valid(holder):
				continue
			var state := CutawayStateScript.STATE_VISIBLE
			var ghost_key := ""
			if not modules_visible:
				state = CutawayStateScript.STATE_HIDDEN
			elif cutaway_active:
				state = _layer_part_state("module:%s" % str(raw_id), true)
				if state == CutawayStateScript.STATE_GHOST:
					ghost_key = "cutaway"
			var interior_ghost_flag := false
			if components_mode and state != CutawayStateScript.STATE_HIDDEN:
				var entry: Dictionary = resolved.get(str(raw_id), {})
				var exposure := _exposure_for_module_entry(entry, rules)
				if exposure != "internal":
					interior_ghost_flag = true
					if ghost_key.is_empty():
						ghost_key = "interior"
			_apply_holder_desired(holder as Node3D, state != CutawayStateScript.STATE_HIDDEN, ghost_key, interior_ghost_flag, state)
	# Other part layers (girders, nodes, links) participate in cutaway peeling.
	if cutaway_active:
		for mapping in [["edge_nodes", "edge"], ["node_nodes", "node"], ["link_nodes", "link"]]:
			var holders: Dictionary = _last_visual_result.get(str(mapping[0]), {})
			var prefix := str(mapping[1])
			for raw_id in holders.keys():
				var holder = holders[raw_id]
				if not (holder is Node3D) or not is_instance_valid(holder):
					continue
				var part_state := _layer_part_state("%s:%s" % [prefix, str(raw_id)], true)
				var ghost_key := "cutaway" if part_state == CutawayStateScript.STATE_GHOST else ""
				_apply_holder_desired(holder as Node3D, part_state != CutawayStateScript.STATE_HIDDEN, ghost_key, false, part_state)
	else:
		for mapping in ["edge_nodes", "node_nodes", "link_nodes"]:
			var holders: Dictionary = _last_visual_result.get(mapping, {})
			for raw_id in holders.keys():
				var holder = holders[raw_id]
				if holder is Node3D and is_instance_valid(holder):
					_apply_holder_desired(holder as Node3D, true, "", false, CutawayStateScript.STATE_VISIBLE)
	var silhouette = _last_visual_result.get("silhouette_node", null)
	if silhouette is Node3D and is_instance_valid(silhouette):
		(silhouette as Node3D).visible = true

func _is_part_hidden_from_pick(type_name: String, part_id: String) -> bool:
	var mapping := {
		"panel": "panel_nodes",
		"module": "module_nodes",
		"edge": "edge_nodes",
		"node": "node_nodes",
		"link": "link_nodes"
	}
	var holder_key := str(mapping.get(type_name, ""))
	if holder_key.is_empty():
		return false
	var holders: Dictionary = _last_visual_result.get(holder_key, {})
	var holder = holders.get(part_id, null)
	if holder is Node3D and is_instance_valid(holder):
		if bool((holder as Node3D).get_meta("part_hidden", false)):
			return true
		if not (holder as Node3D).visible:
			return true
	return false

func roll_camera(angle: float) -> void:
	if _camera != null:
		_camera.roll_by(angle)

func adjust_camera_roll(steps: int) -> bool:
	if _camera == null or steps == 0:
		return false
	roll_camera(deg_to_rad(ROLL_STEP_DEGREES) * float(steps))
	return true

func get_audit_report() -> Dictionary:
	return _audit_report.duplicate(true)

func get_layout_snapshot() -> Dictionary:
	if design == null or _graph == null:
		return {"rigidity": {}, "clearance": {}}
	return LayoutTradeoffScript.snapshot(_graph, Catalog.components, config, Catalog.get_combat_config())

func preview_layout_tradeoff(candidate) -> Dictionary:
	if design == null or _graph == null or candidate == null or not bool(candidate.valid):
		return {}
	var after_source := _build_after_source_for_candidate(candidate)
	if after_source.is_empty():
		return {}
	return LayoutTradeoffScript.evaluate(_graph, after_source, Catalog.components, config, Catalog.get_combat_config())

func get_active_work_order_keys() -> Array[String]:
	var report := _audit_report
	if report.is_empty():
		report = _compute_audit_report()
	return InteriorWorkOrdersScript.active_keys(report, config)

func _preview_options() -> Dictionary:
	return {
		"config": config,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	}

func _invalidate_preview_caches() -> void:
	_before_state_cache = {}
	_before_state_revision = -1
	_candidate_preview_cache.clear()
	_work_order_preview_cache.clear()
	_link_preview_cache.clear()
	_relocation_after_stats_cache.clear()
	_drag_candidate_cache.clear()
	_candidate_signature_cache.clear()
	_last_relocation_preview = {}
	_last_relocation_preview_signature = ""
	_before_state_build_count = 0
	_before_state_hit_count = 0
	_link_preview_hit_count = 0
	_link_preview_eval_count = 0

func _sync_preview_cache_revision() -> void:
	var revision: int = _command_stack.revision if _command_stack != null else 0
	if revision == _before_state_revision:
		return
	_before_state_revision = revision
	_before_state_cache = {}
	_candidate_preview_cache.clear()
	_work_order_preview_cache.clear()
	_link_preview_cache.clear()
	_relocation_after_stats_cache.clear()
	_drag_candidate_cache.clear()
	_candidate_signature_cache.clear()
	_last_relocation_preview = {}
	_last_relocation_preview_signature = ""

func get_preview_cache_stats() -> Dictionary:
	_sync_preview_cache_revision()
	return {
		"revision": _before_state_revision,
		"before_builds": _before_state_build_count,
		"before_hits": _before_state_hit_count,
		"before_cached": not _before_state_cache.is_empty(),
		"candidate_entries": _candidate_preview_cache.size(),
		"work_order_entries": _work_order_preview_cache.size(),
		"link_entries": _link_preview_cache.size(),
		"link_hits": _link_preview_hit_count,
		"link_evals": _link_preview_eval_count,
		"compile_count": _compile_count,
		"audit_count": _audit_count,
		"route_count": _route_eval_count
	}

func _compiled_state_for_source(source) -> Dictionary:
	_compile_count += 1
	_audit_count += 1
	var compiled: Dictionary = BlueprintCompilerScript.compile(source, _preview_options())
	var stats: Dictionary = {}
	if compiled.get("stats", {}) is Dictionary:
		stats = (compiled.get("stats", {}) as Dictionary).duplicate(true)
	var audit: Dictionary = InteriorAuditScript.analyze(source, Catalog.components, config)
	return {"compiled": compiled, "stats": stats, "audit": audit}

## Compiled before-state cache keyed by document revision; cleared only when the
## revision changes (or a new document is loaded). Hover previews read this.
func get_before_state() -> Dictionary:
	if design == null or _graph == null:
		return {"compiled": {}, "stats": {}, "audit": {}}
	_sync_preview_cache_revision()
	if _before_state_cache.has("state"):
		_before_state_hit_count += 1
		return _before_state_cache["state"]
	var state := _compiled_state_for_source(_graph_source_dict(""))
	_before_state_cache = {"state": state}
	_before_state_build_count += 1
	return state

func _candidate_preview_key(candidate) -> String:
	if not _relocating_module_id.is_empty() and active_tool == TOOL_MODULE:
		return "%d|relocate|%s|%s" % [_before_state_revision, _relocating_module_id, _placement_candidate_signature(candidate)]
	return "%d|%s|%s" % [_before_state_revision, "", _placement_candidate_signature(candidate)]

func get_relocation_link_changes(candidate) -> Dictionary:
	if design == null or _graph == null or candidate == null or _relocating_module_id.is_empty():
		return {}
	_sync_preview_cache_revision()
	var cache_key := "%d|%s|%s" % [_before_state_revision, _relocating_module_id, _placement_candidate_signature(candidate)]
	if _link_preview_cache.has(cache_key):
		_link_preview_hit_count += 1
		return _link_preview_cache[cache_key]
	var result: Dictionary = LinkChangePreviewScript.evaluate_relocation(
		_graph, _relocating_module_id, candidate.parameters, Catalog.components, config
	)
	_link_preview_eval_count += 1
	_route_eval_count += 1
	_link_preview_cache[cache_key] = result
	return result

func get_candidate_link_changes(candidate) -> Dictionary:
	return get_relocation_link_changes(candidate)

func get_link_change_preview(candidate) -> Dictionary:
	return get_relocation_link_changes(candidate)

func get_audit_marker_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_entry in _audit_marker_entries:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		result.append({
			"finding_id": str(entry.get("finding_id", "")),
			"rule": str(entry.get("rule", "")),
			"shape": str(entry.get("shape", "")),
			"tone": str(entry.get("tone", "")),
			"position": entry.get("position", Vector3.ZERO),
			"object_type": str(entry.get("object_type", "")),
			"object_id": str(entry.get("object_id", "")),
			"related_type": str(entry.get("related_type", "")),
			"related_id": str(entry.get("related_id", ""))
		})
	return result

func get_candidate_signature(candidate) -> String:
	return _placement_candidate_signature(candidate)

func get_change_preview_for_candidate(candidate) -> Dictionary:
	if design == null or _graph == null or candidate == null or not bool(candidate.valid):
		if _relocating_module_id.is_empty() or candidate == null or not bool(candidate.valid):
			_clear_stress_tint()
		return {}
	_sync_preview_cache_revision()
	var cache_key := _candidate_preview_key(candidate)
	if _candidate_preview_cache.has(cache_key):
		var cached_preview: Dictionary = _candidate_preview_cache[cache_key]
		if not _relocating_module_id.is_empty():
			var cached_stats = _relocation_after_stats_cache.get(cache_key, {})
			_apply_stress_tint_from_preview(cached_preview, cached_stats if cached_stats is Dictionary else {}, cache_key)
		return cached_preview
	var relocating := not _relocating_module_id.is_empty() and active_tool == TOOL_MODULE
	var link_result: Dictionary = {}
	if relocating:
		link_result = get_relocation_link_changes(candidate)
	var after_source := _build_after_source_for_candidate(candidate)
	if after_source.is_empty():
		return {}
	var before_state := get_before_state()
	var after_state := _compiled_state_for_source(after_source)
	var action := "relocate_module" if relocating else str(candidate.action)
	var is_weapon := candidate.part != null and str(candidate.part.category).to_lower() == "weapon"
	var options := {"is_weapon": is_weapon}
	if not link_result.is_empty():
		options["link_changes"] = link_result
	var preview := ChangePreviewScript.build(before_state, after_state, action, options)
	_candidate_preview_cache[cache_key] = preview
	if relocating:
		var after_stats: Dictionary = after_state.get("stats", {}) if after_state.get("stats", {}) is Dictionary else {}
		_relocation_after_stats_cache[cache_key] = after_stats
		_apply_stress_tint_from_preview(preview, after_stats, cache_key)
	return preview

func get_work_order_preview(order: Dictionary) -> Dictionary:
	if design == null or _graph == null or order.is_empty():
		return {"ok": false, "reason": "No work order is selected.", "preview": {}}
	_sync_preview_cache_revision()
	var action := str(order.get("primary_action", "locate"))
	var cache_key := "%d|%s|%s" % [_before_state_revision, str(order.get("key", "")), action]
	if _work_order_preview_cache.has(cache_key):
		return _work_order_preview_cache[cache_key]
	var plan: Dictionary = InteriorWorkOrdersScript.resolve_action_plan(order, _graph, Catalog.components, config)
	var result: Dictionary = {}
	if not bool(plan.get("ok", false)):
		result = {
			"ok": false, "action": action, "reason": str(plan.get("reason", "This fix is not available.")),
			"guided": bool(plan.get("guided", false)), "no_change": bool(plan.get("no_change", false)),
			"plan": plan, "preview": {}
		}
	elif bool(plan.get("guided", false)) or bool(plan.get("no_change", false)):
		result = {
			"ok": true, "action": action, "reason": "",
			"guided": bool(plan.get("guided", false)), "no_change": bool(plan.get("no_change", false)),
			"plan": plan, "preview": {}
		}
	else:
		var before_state := get_before_state()
		var after_source = plan.get("after_source", {})
		var after_state := _compiled_state_for_source(after_source)
		var preview := ChangePreviewScript.build(before_state, after_state, action, {"is_weapon": false})
		result = {
			"ok": true, "action": action, "reason": "", "guided": false, "no_change": false,
			"plan": plan, "preview": preview
		}
	_work_order_preview_cache[cache_key] = result
	return result

func focus_work_order(order: Dictionary) -> Dictionary:
	var object_type := str(order.get("object_type", ""))
	var object_id := str(order.get("object_id", ""))
	if not object_id.is_empty():
		select_object(object_type, object_id)
	var raw_position = order.get("position", Vector3.ZERO)
	if raw_position is Vector3:
		focus_view_point(raw_position)
	return {"ok": true, "action": "locate", "no_change": true, "message": "Located %s %s." % [object_type, object_id]}

func begin_work_order_relocate(order: Dictionary) -> bool:
	var module_id := str(order.get("related_id", "")) if str(order.get("related_type", "")) == "module" else str(order.get("object_id", ""))
	if module_id.is_empty() or _graph == null or not _graph.has_module(module_id):
		return false
	selection_type = "module"
	selection_id = module_id
	selection_changed.emit(selection_type, selection_id)
	return begin_module_relocation()

func apply_work_order_fix(order: Dictionary) -> Dictionary:
	if design == null or read_only:
		return {"ok": false, "message": "Read-only designs cannot apply work orders."}
	if str(order.get("primary_action", "")) == InteriorWorkOrdersScript.ACTION_LOCATE:
		return focus_work_order(order)
	var plan: Dictionary = InteriorWorkOrdersScript.resolve_action_plan(order, _graph, Catalog.components, config)
	if not bool(plan.get("ok", false)):
		return {"ok": false, "message": str(plan.get("reason", "The fix is not available."))}
	if bool(plan.get("guided", false)):
		begin_work_order_relocate(order)
		return {"ok": false, "message": "Choose a destination port for the module."}
	var link_id := str(plan.get("link_id", ""))
	var route_path = plan.get("path", [])
	if link_id.is_empty() or not (route_path is Array):
		return {"ok": false, "message": "The work-order plan has no route to apply."}
	var before := _snapshot()
	var found := false
	for raw_link in _graph.links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		if str(link.get("id", "")) == link_id:
			link["path"] = (route_path as Array).duplicate(true)
			found = true
			break
	if not found:
		return {"ok": false, "message": "Link %s no longer exists." % link_id}
	_graph.sort_graph()
	_graph.apply_to_design(design)
	_command_stack.record(before, _snapshot(), "Apply work order")
	document_revision_changed.emit(_command_stack.revision)
	selection_type = "link"
	selection_id = link_id
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)
	_flash_holders(_holders_for_ids([link_id]), [link_id], PaletteData.color("ui.good"), 1.2, PART_FLASH_DURATION)
	_sync_preview_cache_revision()
	var message := "Work order applied: re-routed %s." % link_id
	_emit_placement_feedback(message, true)
	return {"ok": true, "action": str(plan.get("action", "")), "link_id": link_id, "message": message}

func set_work_order_hover(object_type: String, object_id: String, related_type: String, related_id: String) -> void:
	_work_order_pulse_targets.clear()
	if not object_id.is_empty():
		_work_order_pulse_targets.append({"type": object_type, "id": object_id})
	if not related_id.is_empty() and related_id != object_id:
		_work_order_pulse_targets.append({"type": related_type, "id": related_id})
	_clear_work_order_pulse_restore()
	_apply_work_order_pulse()
	_sync_process_state()

func clear_work_order_hover() -> void:
	_work_order_pulse_targets.clear()
	_work_order_pulse_active = false
	_clear_work_order_pulse_restore()
	_sync_process_state()

func get_work_order_pulse_state() -> Dictionary:
	return {
		"active": _work_order_pulse_active,
		"targets": _work_order_pulse_targets.duplicate(true),
		"mesh_count": _work_order_pulse_restore.size(),
		"phase": _work_order_pulse_phase
	}

func _ensure_work_order_pulse_material() -> void:
	if _work_order_pulse_material != null:
		return
	var color := PaletteData.color("ui.accent.bright")
	_work_order_pulse_material = StandardMaterial3D.new()
	_work_order_pulse_material.albedo_color = color
	_work_order_pulse_material.emission_enabled = true
	_work_order_pulse_material.emission = color
	_work_order_pulse_material.emission_energy_multiplier = 1.0
	_work_order_pulse_material.cull_mode = BaseMaterial3D.CULL_DISABLED

func _apply_work_order_pulse() -> void:
	_clear_work_order_pulse_restore()
	if _work_order_pulse_targets.is_empty():
		_work_order_pulse_active = false
		return
	_ensure_work_order_pulse_material()
	var applied := false
	for raw_target in _work_order_pulse_targets:
		var target: Dictionary = raw_target
		var ids: Array[String] = [str(target.get("id", ""))]
		for holder in _holders_for_ids(ids):
			if holder is Node3D and is_instance_valid(holder):
				if _apply_pulse_material_recursive(holder as Node3D):
					applied = true
	_work_order_pulse_active = applied
	_update_work_order_pulse(0.0)

func _apply_pulse_material_recursive(node: Node3D) -> bool:
	var touched := false
	for child in node.get_children():
		if child is MeshInstance3D:
			var mesh_instance: MeshInstance3D = child
			_work_order_pulse_restore.append({"instance": mesh_instance, "material": mesh_instance.material_override})
			mesh_instance.material_override = _work_order_pulse_material
			touched = true
		elif child is Node3D:
			if _apply_pulse_material_recursive(child as Node3D):
				touched = true
	return touched

func _clear_work_order_pulse_restore() -> void:
	for raw_entry in _work_order_pulse_restore:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		var instance = entry.get("instance", null)
		if instance is MeshInstance3D and is_instance_valid(instance):
			(instance as MeshInstance3D).material_override = entry.get("material", null)
	_work_order_pulse_restore.clear()

func _update_work_order_pulse(delta: float) -> void:
	if not _work_order_pulse_active or _work_order_pulse_material == null:
		return
	_work_order_pulse_phase = fmod(_work_order_pulse_phase + delta * 2.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_work_order_pulse_phase * TAU)
	_work_order_pulse_material.emission_energy_multiplier = 0.45 + 0.95 * pulse

func is_relocating_module() -> bool:
	return not _relocating_module_id.is_empty()

func get_relocating_module_id() -> String:
	return _relocating_module_id


func _drag_threshold_px() -> float:
	var interior := _interior_config()
	return maxf(float(interior.get("drag_threshold_px", 6.0)), 1.0)

func _drag_port_pick_radius() -> float:
	var interior := _interior_config()
	return maxf(float(interior.get("drag_port_pick_radius", 18.0)), 4.0)

func is_drag_pending() -> bool:
	return _drag_pending

func is_dragging_module() -> bool:
	return _drag_active

func get_dragging_module_id() -> String:
	if _drag_active or _drag_pending:
		return _drag_module_id
	return ""

func get_drag_stats() -> Dictionary:
	return {
		"pending": _drag_pending,
		"active": _drag_active,
		"module_id": _drag_module_id,
		"snap_key": _drag_snap_key,
		"pointer_moves": _drag_pointer_move_count,
		"snap_evals": _drag_snap_eval_count,
		"cache_hits": _drag_cache_hit_count,
		"pointer_compile_count": _drag_pointer_compile_count,
		"pointer_audit_count": _drag_pointer_audit_count,
		"pointer_route_count": _drag_pointer_route_count,
		"compile_count": _compile_count,
		"audit_count": _audit_count,
		"route_count": _route_eval_count,
		"hud_visible": _drag_hud != null and _drag_hud.visible,
		"stress_tint_active": _stress_tint_active,
		"relocating": _relocating_module_id
	}

func get_drag_hud_state() -> Dictionary:
	if _drag_hud == null:
		return {"visible": false}
	return {
		"visible": _drag_hud.visible,
		"position": _drag_hud.position,
		"size": _drag_hud.size,
		"theme_variation": str(_drag_hud.theme_type_variation),
		"title": _drag_hud_title.text if _drag_hud_title != null else "",
		"clearance": _drag_hud_clearance.text if _drag_hud_clearance != null else "",
		"stress": _drag_hud_stress.text if _drag_hud_stress != null else "",
		"mass_cost": _drag_hud_mass.text if _drag_hud_mass != null else "",
		"links": _drag_hud_links.text if _drag_hud_links != null else "",
		"lines": [
			_drag_hud_title.text if _drag_hud_title != null else "",
			_drag_hud_clearance.text if _drag_hud_clearance != null else "",
			_drag_hud_stress.text if _drag_hud_stress != null else "",
			_drag_hud_mass.text if _drag_hud_mass != null else "",
			_drag_hud_links.text if _drag_hud_links != null else ""
		],
		"signature": _drag_hud_signature
	}

func get_stress_tint_state() -> Dictionary:
	var mesh_count := 0
	for raw_target in _stress_tint_targets:
		if raw_target is Dictionary:
			mesh_count += ((raw_target as Dictionary).get("meshes", []) as Array).size()
	for raw_sil in _stress_tint_silhouette_targets:
		if raw_sil is Dictionary:
			mesh_count += ((raw_sil as Dictionary).get("meshes", []) as Array).size()
	return {
		"active": _stress_tint_active,
		"edge_meshes": mesh_count,
		"edge_count": _stress_tint_targets.size(),
		"classes": _stress_tint_classes.duplicate(true),
		"max_stress_ratio": _stress_tint_max_ratio,
		"silhouette_tinted": _stress_tint_silhouette,
		"debug_enabled": debug_enabled
	}

func _is_internal_module_id(module_id: String) -> bool:
	if module_id.is_empty() or _graph == null:
		return false
	var entry: Dictionary = _resolved_module_map().get(module_id, {})
	if entry.is_empty():
		return false
	var rules: Dictionary = config.get("exposure_rules", {})
	return _exposure_for_module_entry(entry, rules) == "internal"

func _pick_internal_module_at_screen(screen_position: Vector2) -> String:
	if _graph == null or _camera == null:
		return ""
	var part_hit := _pick_part_at_screen(screen_position)
	if str(part_hit.get("type", "")) == "module":
		var module_id := str(part_hit.get("id", ""))
		if _is_internal_module_id(module_id):
			return module_id
	var projected := _projected_module_hit(screen_position, true)
	if str(projected.get("type", "")) == "module":
		var fallback_id := str(projected.get("id", ""))
		if _is_internal_module_id(fallback_id):
			return fallback_id
	return ""

func _capture_drag_previous_state() -> void:
	_drag_previous_selection_type = selection_type
	_drag_previous_selection_id = selection_id
	_drag_previous_tool = active_tool
	_drag_previous_selected_module_type = selected_module_type
	_drag_previous_selected_mount_normal = selected_mount_normal
	_drag_previous_relocating_id = _relocating_module_id
	_drag_previous_last_placement_result = _last_placement_result.duplicate(true)

func _try_begin_drag_press(screen_position: Vector2) -> bool:
	if design == null or _graph == null or read_only:
		return false
	if view_mode != VIEW_COMPONENTS or active_tool != TOOL_SELECT:
		return false
	if not _hit_test_audit_marker(screen_position).is_empty():
		return false
	var module_id := _pick_internal_module_at_screen(screen_position)
	if module_id.is_empty():
		return false
	_drag_pending = true
	_drag_active = false
	_drag_module_id = module_id
	_drag_press_position = screen_position
	_drag_cursor_position = screen_position
	_capture_drag_previous_state()
	return true

## Scripted/public drag entry point (same path as pointer press + threshold).
func begin_module_drag(module_id: String) -> bool:
	if design == null or _graph == null or read_only or module_id.is_empty():
		return false
	if view_mode != VIEW_COMPONENTS:
		return false
	if not _is_internal_module_id(module_id):
		return false
	_capture_drag_previous_state()
	_drag_pending = false
	_drag_active = true
	_drag_module_id = module_id
	_drag_cursor_position = _last_mouse
	_drag_press_position = _last_mouse
	_drag_pointer_move_count = 0
	_drag_snap_eval_count = 0
	_drag_cache_hit_count = 0
	_drag_pointer_compile_count = 0
	_drag_pointer_audit_count = 0
	_drag_pointer_route_count = 0
	var resolved_entry: Dictionary = _resolved_module_map().get(module_id, {})
	_drag_start_world = resolved_entry.get("center", Vector3.ZERO)
	if not _enter_relocation_mode(module_id):
		_clear_drag_session(true)
		return false
	_drag_snap_key = "__init__"
	_drag_candidate = null
	_candidate_emit_pending = false
	_drag_port_cache_ready = false
	_show_drag_hud()
	return true

func update_module_drag(screen_position: Vector2) -> Dictionary:
	_update_module_drag(screen_position)
	return get_drag_stats()

func finish_module_drag() -> PlacementResult:
	if not _drag_active:
		return null
	var candidate = _drag_candidate
	if candidate != null and bool(candidate.valid):
		var result: PlacementResult = commit_placement_candidate(candidate)
		_clear_drag_session(false)
		_hide_drag_hud()
		_clear_stress_tint()
		return result
	UiSfx.play_deny()
	var blocked := PlacementResult.new()
	blocked.add_reason("TARGET_REQUIRED", "Release on a compatible mounting port.")
	blocked.message = "Release on a compatible mounting port."
	_cancel_module_drag(true)
	_emit_placement_feedback("Relocation cancelled: no compatible mounting port.", false)
	_present_placement_result(blocked)
	return blocked

func _start_module_drag(screen_position: Vector2) -> void:
	if not _drag_pending:
		return
	_drag_pending = false
	_drag_active = true
	_drag_cursor_position = screen_position
	_drag_pointer_move_count = 0
	_drag_snap_eval_count = 0
	_drag_cache_hit_count = 0
	_drag_pointer_compile_count = 0
	_drag_pointer_audit_count = 0
	_drag_pointer_route_count = 0
	var resolved_entry: Dictionary = _resolved_module_map().get(_drag_module_id, {})
	_drag_start_world = resolved_entry.get("center", Vector3.ZERO)
	if not _enter_relocation_mode(_drag_module_id):
		_clear_drag_session(true)
		return
	_drag_snap_key = "__init__"
	_drag_candidate = null
	_drag_port_cache_ready = false
	_show_drag_hud()
	_update_module_drag(screen_position)

func _rebuild_drag_port_cache() -> void:
	_drag_port_candidates.clear()
	_drag_port_screens = PackedVector2Array()
	_drag_port_ids = PackedStringArray()
	_drag_port_hits.clear()
	_drag_port_pick_radius_cached = _drag_port_pick_radius()
	_drag_port_cache_ready = true
	if _camera == null or _port_targets.is_empty():
		return
	var part := PartCatalogScript.get_part("module:%s" % selected_module_type, config, Catalog.components)
	_drag_required_port_type = _required_port_type_for_part(part)
	for raw_target in _port_targets:
		var target: Dictionary = raw_target
		if str(target.get("host_type", "")) == "module" and str(target.get("host_id", "")) == _drag_module_id:
			continue
		if not _drag_required_port_type.is_empty() and str(target.get("type", "")) != _drag_required_port_type:
			continue
		var marker = target.get("marker", null)
		if marker is MeshInstance3D and not (marker as MeshInstance3D).visible:
			continue
		var hit := _port_hit_from_target(target)
		_drag_port_screens.append(_camera.unproject_position(target.get("position", Vector3.ZERO)))
		_drag_port_ids.append(str(target.get("id", "")))
		_drag_port_hits.append(hit)
		_drag_port_candidates.append(hit)

func _pick_drag_target_port(screen_position: Vector2) -> Dictionary:
	if not _drag_port_cache_ready:
		_rebuild_drag_port_cache()
	var count := _drag_port_screens.size()
	if count == 0:
		return _drag_no_port_hit
	var radius := _drag_port_pick_radius_cached
	var best_index := -1
	var best_distance := radius + 0.001
	var best_id := ""
	for index in range(count):
		var distance: float = _drag_port_screens[index].distance_to(screen_position)
		if distance > radius + 0.001:
			continue
		var candidate_id: String = _drag_port_ids[index]
		if best_index < 0 or distance < best_distance - 0.001:
			best_index = index
			best_distance = distance
			best_id = candidate_id
		elif absf(distance - best_distance) <= 0.001 and candidate_id < best_id:
			best_index = index
			best_id = candidate_id
	if best_index < 0:
		return _drag_no_port_hit
	return _drag_port_hits[best_index]

func _port_hit_from_target(target: Dictionary) -> Dictionary:
	var host_type := str(target.get("host_type", ""))
	var host_id := str(target.get("host_id", ""))
	return {
		"type": "port",
		"id": str(target.get("id", "")),
		"host_type": host_type,
		"host_id": host_id,
		"node_id": host_id if host_type == "node" else "",
		"port_id": str(target.get("port_id", "")),
		"port_type": str(target.get("type", "")),
		"resource_type": str(target.get("resource_type", "")),
		"capacity": float(target.get("capacity", 0.0)),
		"face": str(target.get("face", "")),
		"normal": target.get("normal", Vector3.RIGHT),
		"position": target.get("position", Vector3.ZERO)
	}

func _make_drag_free_candidate() -> PlacementCandidate:
	var part := PartCatalogScript.get_part("module:%s" % selected_module_type, config, Catalog.components)
	var candidate := PlacementCandidate.new()
	candidate.part = part
	candidate.part_id = part.id if part != null else ""
	candidate.action = "add_module"
	candidate.valid = false
	candidate.context = {"action": "add_module", "component_id": selected_module_type, "normal": selected_mount_normal}
	var normal := SkeletonGraph.face_normal(selected_mount_normal)
	if normal.length_squared() <= 0.000001:
		normal = Vector3.RIGHT
	candidate.target = {
		"type": "drag_free",
		"id": "drag_free",
		"position": Vector3.ZERO,
		"center": Vector3.ZERO,
		"normal": normal,
		"face": selected_mount_normal,
		"ordinal": 0
	}
	candidate.transform = Transform3D(ModuleMountSystem.basis_for_forward(normal), Vector3.ZERO)
	candidate.preview = {
		"kind": "module",
		"component_id": selected_module_type,
		"category": part.category if part != null else "",
		"node_id": "preview",
		"normal": normal,
		"ordinal": 0
	}
	candidate.add_reason("TARGET_REQUIRED", "Release on a compatible mounting port.")
	return candidate

func _drag_plane_world_point(screen_position: Vector2) -> Vector3:
	if _camera == null:
		return _drag_start_world
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var center := _viewport.size * 0.5 if _viewport != null else Vector2.ZERO
	var plane_normal := _camera.project_ray_normal(center)
	if plane_normal.length_squared() <= 0.000001:
		return _drag_start_world
	var plane := Plane(plane_normal.normalized(), _drag_start_world)
	var hit = plane.intersects_ray(origin, direction)
	if hit is Vector3:
		return hit
	return _drag_start_world

func _update_module_drag(screen_position: Vector2) -> void:
	if not _drag_active:
		return
	var compile_before := _compile_count
	var audit_before := _audit_count
	var route_before := _route_eval_count
	_drag_cursor_position = screen_position
	_drag_pointer_move_count += 1
	var port := _pick_drag_target_port(screen_position)
	var snap_key := str(port.get("id", "")) if not port.is_empty() else "free"
	if snap_key == _drag_snap_key:
		if port.is_empty():
			_position_drag_free_ghost(_drag_plane_world_point(screen_position))
		_sync_drag_hud_position()
		_drag_pointer_compile_count += _compile_count - compile_before
		_drag_pointer_audit_count += _audit_count - audit_before
		_drag_pointer_route_count += _route_eval_count - route_before
		return
	_drag_snap_key = snap_key
	_sync_preview_cache_revision()
	var cache_key := "%d|%s|%s" % [_before_state_revision, _drag_module_id, snap_key]
	var candidate = null
	if _drag_candidate_cache.has(cache_key):
		_drag_cache_hit_count += 1
		candidate = _drag_candidate_cache[cache_key]
	else:
		_drag_snap_eval_count += 1
		if port.is_empty():
			candidate = _make_drag_free_candidate()
		else:
			candidate = _evaluate_placement_from(port.get("position", Vector3.ZERO), port)
		_drag_candidate_cache[cache_key] = candidate
	_drag_candidate = candidate
	_present_drag_candidate(candidate, port, screen_position)
	_sync_drag_hud_position()
	_drag_pointer_compile_count += _compile_count - compile_before
	_drag_pointer_audit_count += _audit_count - audit_before
	_drag_pointer_route_count += _route_eval_count - route_before

func _present_drag_candidate(candidate: PlacementCandidate, port: Dictionary, screen_position: Vector2) -> void:
	_set_placement_candidate(candidate)
	var is_free := port.is_empty()
	if candidate == null:
		_clear_stress_tint()
		_update_drag_hud({})
		return
	var validity := "valid"
	if not candidate.valid:
		validity = "invalid"
	elif not candidate.reasons.is_empty():
		validity = "warning"
	var color := _placement_color_for(validity)
	_placement_preview_material.albedo_color = PaletteData.with_alpha(color, _placement_ghost_alpha)
	var snap_position: Vector3 = _drag_plane_world_point(screen_position) if is_free else candidate.target.get("position", candidate.transform.origin)
	if not is_free and not candidate.valid and candidate.target.has("position"):
		snap_position = candidate.target.get("position", snap_position)
	var display_candidate := _display_preview_candidate(candidate, snap_position)
	if is_free:
		var normal: Vector3 = candidate.target.get("normal", SkeletonGraph.face_normal(selected_mount_normal))
		display_candidate.target["position"] = snap_position
		display_candidate.target["center"] = snap_position
		display_candidate.transform = Transform3D(ModuleMountSystem.basis_for_forward(normal), snap_position)
	var has_part_preview := _apply_placement_preview_visuals(display_candidate, color, snap_position)
	_placement_preview_state = {
		"visible": true,
		"tool": active_tool,
		"position": snap_position,
		"validity": validity,
		"valid": candidate.valid,
		"color": color,
		"target_type": str(candidate.target.get("type", "")),
		"target_id": str(candidate.target.get("id", candidate.target.get("node_id", ""))),
		"snap_dots": _placement_preview_dots.size(),
		"part_id": candidate.part_id,
		"action": candidate.action,
		"message": candidate.message(),
		"reasons": candidate.blocking_codes(),
		"has_part_preview": has_part_preview,
		"drag": true
	}
	_dry_dock_work_active = dry_dock_available
	_dry_dock_work_point = snap_position
	var feedback_message := _contextual_instruction() if candidate.valid else candidate.message()
	if feedback_message != _last_preview_feedback:
		_emit_placement_feedback(feedback_message, candidate.valid)
	if candidate.valid:
		var preview: Dictionary = _last_relocation_preview
		if _last_relocation_preview_signature != _last_candidate_preview_signature or preview.is_empty():
			preview = get_change_preview_for_candidate(candidate)
		_update_drag_hud(preview)
	else:
		_clear_stress_tint()
		_update_drag_hud({})

func _position_drag_free_ghost(world_point: Vector3) -> void:
	if _placement_preview_state.is_empty():
		return
	_placement_preview_state["position"] = world_point
	if _last_preview_holder != null and is_instance_valid(_last_preview_holder):
		_last_preview_holder.position = world_point
	if _placement_preview_mesh != null:
		var ghost_size := DryDockBuilderScript.config_vector3(_placement_config, "ghost_node_size", "dry_dock.placement")
		_placement_preview_mesh.transform = Transform3D(Basis.from_scale(ghost_size), world_point)
	var dot_size := DryDockBuilderScript.config_float(_placement_config, "snap_dot_size", "dry_dock.placement")
	var spacing := DryDockBuilderScript.config_float(_placement_config, "snap_dot_spacing", "dry_dock.placement")
	var dot_count := maxi(_placement_preview_dots.size(), 1)
	for index in range(_placement_preview_dots.size()):
		var angle := TAU * float(index) / float(dot_count)
		var offset := Vector3(cos(angle), sin(angle), 0.0) * spacing
		var dot: MeshInstance3D = _placement_preview_dots[index]
		if dot != null:
			dot.transform = Transform3D(Basis.from_scale(Vector3.ONE * dot_size), world_point + offset)

func _show_drag_hud() -> void:
	if _drag_hud == null:
		return
	_drag_hud.visible = true
	_drag_hud_signature = ""
	if _drag_hud_title != null:
		_drag_hud_title.text = "RELOCATE %s" % _drag_module_id
	for label in [_drag_hud_clearance, _drag_hud_stress, _drag_hud_mass, _drag_hud_links]:
		if label is Label:
			(label as Label).text = ""
	_sync_drag_hud_position()

func _hide_drag_hud() -> void:
	if _drag_hud == null:
		return
	_drag_hud.visible = false
	_drag_hud_signature = ""
	if _drag_hud_title != null:
		_drag_hud_title.text = ""
	for label in [_drag_hud_clearance, _drag_hud_stress, _drag_hud_mass, _drag_hud_links]:
		if label is Label:
			(label as Label).text = ""

func _sync_drag_hud_position() -> void:
	if _drag_hud == null or not _drag_hud.visible:
		return
	var desired := _drag_cursor_position + Vector2(18.0, 18.0)
	var available := size
	if available.x <= 1.0 or available.y <= 1.0:
		available = _viewport_container.size if _viewport_container != null else Vector2(800.0, 600.0)
	var hud_size := _drag_hud.size
	if hud_size.x <= 1.0 or hud_size.y <= 1.0:
		hud_size = _drag_hud.get_combined_minimum_size()
	desired.x = clampf(desired.x, 4.0, maxf(4.0, available.x - hud_size.x - 4.0))
	desired.y = clampf(desired.y, 4.0, maxf(4.0, available.y - hud_size.y - 4.0))
	_drag_hud.position = desired

func _apply_hud_direction(label: Label, verdict: String) -> void:
	if label == null:
		return
	var color := UiKit.COL_TEXT
	if verdict == "better":
		color = UiKit.COL_GOOD
	elif verdict == "worse":
		color = UiKit.COL_DANGER
	var last_direction_color = label.get_meta("hud_direction_color") if label.has_meta("hud_direction_color") else null
	if not (last_direction_color is Color) or last_direction_color != color:
		label.set_meta("hud_direction_color", color)
		label.add_theme_color_override("font_color", color)

func _set_label_text(label: Label, text: String) -> void:
	if label != null and label.text != text:
		label.text = text

func _update_drag_hud(preview: Dictionary) -> void:
	if _drag_hud == null:
		return
	_show_title_only_hud()
	var rows: Dictionary = preview.get("rows_by_key", {}) if preview.get("rows_by_key", {}) is Dictionary else {}
	if preview.is_empty() or rows.is_empty():
		_set_label_text(_drag_hud_clearance, "No compatible mounting port")
		_set_label_text(_drag_hud_stress, "")
		_set_label_text(_drag_hud_mass, "")
		_set_label_text(_drag_hud_links, "")
		_drag_hud_signature = "invalid"
		_apply_hud_direction(_drag_hud_clearance, "worse")
		return
	var errors_row: Dictionary = rows.get("clearance_errors", {})
	var warnings_row: Dictionary = rows.get("clearance_warnings", {})
	var error_verdict := str(errors_row.get("verdict", "even"))
	var warning_verdict := str(warnings_row.get("verdict", "even"))
	var clearance_verdict := error_verdict if error_verdict != "even" else warning_verdict
	_set_label_text(_drag_hud_clearance, "Clearance %+d err / %+d warn" % [
		int(errors_row.get("delta", 0.0)), int(warnings_row.get("delta", 0.0))])
	_apply_hud_direction(_drag_hud_clearance, clearance_verdict)
	var stress_row: Dictionary = rows.get("max_stress_ratio", {})
	if not stress_row.is_empty():
		_set_label_text(_drag_hud_stress, "Stress %.2f → %.2f (%+.2f)" % [
			float(stress_row.get("before", 0.0)),
			float(stress_row.get("after", 0.0)),
			float(stress_row.get("delta", 0.0))])
		_apply_hud_direction(_drag_hud_stress, str(stress_row.get("verdict", "even")))
	var mass_row: Dictionary = rows.get("mass", {})
	var cost_row: Dictionary = rows.get("cost", {})
	if not mass_row.is_empty() or not cost_row.is_empty():
		_set_label_text(_drag_hud_mass, "Mass %+.1f t · Cost %+d cr" % [
			float(mass_row.get("delta", 0.0)), roundi(float(cost_row.get("delta", 0.0)))])
		var mass_verdict := str(mass_row.get("verdict", "even"))
		var cost_verdict := str(cost_row.get("verdict", "even"))
		var combined := mass_verdict if mass_verdict != "even" else cost_verdict
		_apply_hud_direction(_drag_hud_mass, combined)
	var link_summary := str(preview.get("link_summary", ""))
	if link_summary.is_empty():
		_set_label_text(_drag_hud_links, "Links unchanged")
	else:
		_set_label_text(_drag_hud_links, "Links: %s" % link_summary)
	_drag_hud_signature = "%s|%s|%s|%s" % [
		_drag_hud_clearance.text, _drag_hud_stress.text, _drag_hud_mass.text, _drag_hud_links.text]
	if _drag_hud_title != null:
		_drag_hud_title.text = "RELOCATE %s" % _drag_module_id

func _show_title_only_hud() -> void:
	if _drag_hud == null:
		return
	_drag_hud.visible = true
	if _drag_hud_title != null:
		_drag_hud_title.text = "RELOCATE %s" % _drag_module_id

func _finish_module_drag_release() -> bool:
	if not _drag_active:
		return false
	var candidate = _drag_candidate
	if candidate != null and bool(candidate.valid):
		var result: PlacementResult = commit_placement_candidate(candidate)
		_clear_drag_session(false)
		_hide_drag_hud()
		_clear_stress_tint()
		return result != null and result.ok
	UiSfx.play_deny()
	_cancel_module_drag(true)
	_emit_placement_feedback("Relocation cancelled: no compatible mounting port.", false)
	return false

func commit_module_drag() -> PlacementResult:
	return finish_module_drag()

func cancel_module_drag() -> bool:
	if not _drag_active and not _drag_pending:
		return false
	_cancel_module_drag(false)
	return true

func _cancel_module_drag(_play_deny: bool = false) -> void:
	var had_session := _drag_active or _drag_pending
	_clear_drag_session(true)
	if active_tool.is_empty():
		active_tool = TOOL_SELECT
	_edge_start_node = ""
	_link_start_port = {}
	_set_placement_candidate(null)
	_clear_placement_preview()
	_clear_stress_tint()
	_update_status_banner()
	_rebuild_port_indicators()
	if had_session:
		selection_changed.emit(selection_type, selection_id)
		placement_feedback.emit("Relocation cancelled. Selection mode restored.", true)
	_mark_pointer_exposure_dirty()

func _clear_drag_session(restore_previous: bool) -> void:
	var was_active := _drag_active or _drag_pending
	if restore_previous and was_active:
		selection_type = _drag_previous_selection_type
		selection_id = _drag_previous_selection_id
		active_tool = _drag_previous_tool
		_relocating_module_id = _drag_previous_relocating_id
		selected_module_type = _drag_previous_selected_module_type
		selected_mount_normal = _drag_previous_selected_mount_normal
		_last_placement_result = _drag_previous_last_placement_result.duplicate(true)
	_drag_pending = false
	_drag_active = false
	_drag_module_id = ""
	_drag_snap_key = ""
	_drag_candidate = null
	_drag_port_cache_ready = false
	_drag_port_candidates.clear()
	_drag_port_screens = PackedVector2Array()
	_drag_port_ids = PackedStringArray()
	_drag_port_hits.clear()
	_drag_previous_selection_type = ""
	_drag_previous_selection_id = ""
	_drag_previous_tool = TOOL_SELECT
	_drag_previous_relocating_id = ""
	_drag_previous_last_placement_result = {}
	_hide_drag_hud()

## Temporary girder/silhouette material tint for live relocation candidates.
## Reuses the F3 stress palette colors without enabling the full debug overlay.
func _stress_tint_material_for(classification: String) -> StandardMaterial3D:
	if _stress_tint_materials.has(classification):
		return _stress_tint_materials[classification]
	var color := MaterialLibrary.stress_color(classification, config)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.4
	material.roughness = 0.3
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.55
	_stress_tint_materials[classification] = material
	return material

func _apply_stress_tint_from_preview(_preview: Dictionary, after_stats: Dictionary = {}, signature: String = "") -> void:
	if after_stats.is_empty():
		return
	_apply_stress_tint(after_stats, signature)

func _build_stress_tint_ledger() -> void:
	_stress_tint_targets.clear()
	_stress_tint_silhouette_targets.clear()
	var edge_nodes: Dictionary = _last_visual_result.get("edge_nodes", {}) if _last_visual_result.get("edge_nodes", {}) is Dictionary else {}
	for raw_edge_id in edge_nodes.keys():
		var holder = edge_nodes[raw_edge_id]
		if not (holder is Node3D) or not is_instance_valid(holder):
			continue
		var meshes: Array[MeshInstance3D] = []
		var originals: Array = []
		_collect_stress_meshes(holder as Node3D, meshes, originals)
		if not meshes.is_empty():
			_stress_tint_targets.append({
				"edge_id": str(raw_edge_id),
				"meshes": meshes,
				"originals": originals,
				"material": null
			})
	var silhouette = _last_visual_result.get("silhouette_node", null)
	if silhouette is Node3D and is_instance_valid(silhouette):
		var sil_meshes: Array[MeshInstance3D] = []
		var sil_originals: Array = []
		_collect_stress_meshes(silhouette as Node3D, sil_meshes, sil_originals)
		if not sil_meshes.is_empty():
			_stress_tint_silhouette_targets.append({"meshes": sil_meshes, "originals": sil_originals})

func _collect_stress_meshes(node: Node3D, meshes: Array[MeshInstance3D], originals: Array) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mesh_instance: MeshInstance3D = child
			meshes.append(mesh_instance)
			originals.append(mesh_instance.material_override)
		elif child is Node3D:
			_collect_stress_meshes(child as Node3D, meshes, originals)

func _apply_stress_tint(after_stats: Dictionary, signature: String = "") -> void:
	if _relocating_module_id.is_empty() or read_only or after_stats.is_empty():
		_clear_stress_tint()
		return
	if not signature.is_empty() and signature == _stress_tint_signature and _stress_tint_active:
		return
	if _stress_tint_targets.is_empty():
		_build_stress_tint_ledger()
	if _stress_tint_targets.is_empty():
		_clear_stress_tint()
		return
	var load_result: Dictionary = after_stats.get("load_result", {}) if after_stats.get("load_result", {}) is Dictionary else {}
	var edge_result_map: Dictionary = {}
	for raw_result in load_result.get("edge_results", []):
		if raw_result is Dictionary:
			edge_result_map[str((raw_result as Dictionary).get("edge_id", ""))] = raw_result
	var classes: Dictionary = {}
	for raw_target in _stress_tint_targets:
		var target: Dictionary = raw_target
		var edge_id := str(target.get("edge_id", ""))
		var edge_result: Dictionary = edge_result_map.get(edge_id, {})
		var stress_ratio := float(edge_result.get("stress_ratio", 0.0))
		var classification := str(edge_result.get("classification", ""))
		if classification.is_empty():
			var edge := _graph.get_edge(edge_id) if _graph != null else {}
			classification = MaterialLibrary.classify_stress(str(edge.get("material", "steel")), stress_ratio, config)
		var material := _stress_tint_material_for(classification)
		classes[classification] = int(classes.get(classification, 0)) + 1
		if target.get("material", null) == material:
			continue
		target["material"] = material
		var meshes: Array = target.get("meshes", [])
		for raw_mesh in meshes:
			if raw_mesh is MeshInstance3D and is_instance_valid(raw_mesh):
				var mesh_instance: MeshInstance3D = raw_mesh
				if mesh_instance.material_override != material:
					mesh_instance.material_override = material
	_stress_tint_silhouette = false
	if not _stress_tint_silhouette_targets.is_empty():
		var max_ratio := float(after_stats.get("max_stress_ratio", load_result.get("max_stress_ratio", 0.0)))
		var ratio_threshold := float(config.get("stress", {}).get("overstressed_ratio", 1.0))
		var max_class := "overstressed" if max_ratio >= ratio_threshold else ("marginal" if max_ratio > 0.7 else "safe")
		var outline_material := _stress_tint_material_for(max_class)
		for raw_sil in _stress_tint_silhouette_targets:
			for raw_mesh in (raw_sil as Dictionary).get("meshes", []):
				if raw_mesh is MeshInstance3D and is_instance_valid(raw_mesh):
					var mesh_instance: MeshInstance3D = raw_mesh
					if mesh_instance.material_override != outline_material:
						mesh_instance.material_override = outline_material
		_stress_tint_silhouette = true
	_stress_tint_active = true
	_stress_tint_stats = after_stats
	_stress_tint_classes = classes
	_stress_tint_max_ratio = float(after_stats.get("max_stress_ratio", load_result.get("max_stress_ratio", 0.0)))
	_stress_tint_signature = signature

func _clear_stress_tint() -> void:
	for raw_target in _stress_tint_targets:
		var target: Dictionary = raw_target
		var meshes: Array = target.get("meshes", [])
		var originals: Array = target.get("originals", [])
		for index in range(meshes.size()):
			var instance = meshes[index]
			if instance is MeshInstance3D and is_instance_valid(instance):
				(instance as MeshInstance3D).material_override = originals[index] if index < originals.size() else null
	for raw_sil in _stress_tint_silhouette_targets:
		var sil: Dictionary = raw_sil
		var meshes: Array = sil.get("meshes", [])
		var originals: Array = sil.get("originals", [])
		for index in range(meshes.size()):
			var instance = meshes[index]
			if instance is MeshInstance3D and is_instance_valid(instance):
				(instance as MeshInstance3D).material_override = originals[index] if index < originals.size() else null
	_stress_tint_targets.clear()
	_stress_tint_silhouette_targets.clear()
	_stress_tint_active = false
	_stress_tint_stats = {}
	_stress_tint_classes = {}
	_stress_tint_max_ratio = 0.0
	_stress_tint_silhouette = false
	_stress_tint_signature = ""

func begin_module_relocation() -> bool:
	if design == null or read_only or selection_type != "module" or selection_id.is_empty():
		return false
	if not _enter_relocation_mode(selection_id):
		return false
	_emit_placement_feedback("Relocating module %s (%s). Choose a highlighted mount port; Esc cancels." % [selection_id, selected_module_type], true)
	show_selected_part_preview()
	return true

func _enter_relocation_mode(module_id: String) -> bool:
	var module := _module_from_graph(module_id)
	if module.is_empty():
		return false
	var component_id := str(module.get("type", ""))
	if Catalog.get_component(component_id).is_empty():
		return false
	_relocating_module_id = module_id
	selected_module_type = component_id
	var module_normal := ModuleMountSystem.parse_normal(module.get("normal", "+x"), SkeletonGraph.face_normal("+x"))
	selected_mount_normal = SkeletonGraph.normal_to_face(module_normal)
	active_tool = TOOL_MODULE
	_edge_start_node = ""
	_link_start_port = {}
	_set_placement_candidate(null)
	_last_placement_result = {}
	_clear_placement_preview()
	_update_status_banner()
	_rebuild_port_indicators()
	_mark_pointer_exposure_dirty()
	selection_changed.emit(selection_type, selection_id)
	return true

func preview_reroute_auto_links() -> Dictionary:
	if design == null or read_only or _graph == null:
		return {
			"ok": false, "rerouted": 0, "changed": 0, "fallback": 0, "failed": 0,
			"still_cross_modules": 0, "mass_delta": 0.0, "cost_delta": 0.0,
			"summary": "0 links re-routed · 0 still cross modules · mass +0.000 t · cost +0 cr",
			"affected_links": [], "trial_source": {}, "revision": _command_stack.revision if _command_stack != null else 0
		}
	var preview := BulkReroutePreviewScript.build(design, Catalog.components, config, {
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	})
	preview["revision"] = _command_stack.revision if _command_stack != null else 0
	_last_bulk_reroute_preview = preview.duplicate(true)
	return preview

func apply_reroute_preview(preview: Dictionary) -> Dictionary:
	if design == null or read_only or _graph == null:
		return {"ok": false, "message": "Reroute is unavailable in read-only mode.", "rerouted": 0, "fallback": 0, "failed": 0}
	if preview.is_empty() or not (preview.get("trial_source", {}) is Dictionary) or (preview.get("trial_source", {}) as Dictionary).is_empty():
		return {"ok": false, "message": "No reroute preview is available.", "rerouted": 0, "fallback": 0, "failed": 0}
	var base_fingerprint := str(preview.get("base_fingerprint", ""))
	if not base_fingerprint.is_empty() and base_fingerprint != _document_fingerprint():
		return {"ok": false, "message": "Reroute preview is stale; reopen the summary before applying.", "rerouted": 0, "fallback": 0, "failed": 0}
	var rerouted := int(preview.get("rerouted", 0))
	var fallback := int(preview.get("fallback", 0))
	var failed := int(preview.get("failed", 0))
	if rerouted <= 0:
		return {
			"ok": false, "rerouted": 0, "changed": int(preview.get("changed", 0)),
			"fallback": fallback, "failed": failed,
			"message": "No auto-routed conduits needed re-routing.",
			"summary": str(preview.get("summary", ""))
		}
	var before := _snapshot()
	var trial_design = ShipDesign.from_dict((preview.get("trial_source", {}) as Dictionary).duplicate(true), config)
	if trial_design == null:
		return {"ok": false, "message": "Reroute trial copy could not be loaded.", "rerouted": 0, "fallback": 0, "failed": failed}
	_graph.load_design(trial_design)
	_graph.sort_graph()
	_graph.apply_to_design(design)
	_command_stack.record(before, _snapshot(), "Reroute conduits")
	document_revision_changed.emit(_command_stack.revision)
	_after_mutation(true)
	_last_bulk_reroute_preview = {}
	_emit_placement_feedback("Rerouted %d auto conduit%s (%d kept a module fallback)." % [
		rerouted, "" if rerouted == 1 else "s", fallback], true)
	return {
		"ok": true,
		"rerouted": rerouted,
		"changed": int(preview.get("changed", 0)),
		"fallback": fallback,
		"failed": failed,
		"still_cross_modules": int(preview.get("still_cross_modules", 0)),
		"mass_delta": float(preview.get("mass_delta", 0.0)),
		"cost_delta": float(preview.get("cost_delta", 0.0)),
		"summary": str(preview.get("summary", "")),
		"message": "Rerouted %d auto conduit%s (%d kept a module fallback)." % [
			rerouted, "" if rerouted == 1 else "s", fallback]
	}

## Compatibility entry point: computes the same one-trial-copy summary then
## commits it as one undoable composite command (UI uses the modal preview path).
func reroute_auto_links() -> Dictionary:
	var preview := preview_reroute_auto_links()
	if not bool(preview.get("ok", false)) or int(preview.get("rerouted", 0)) <= 0:
		return {
			"ok": false,
			"rerouted": int(preview.get("rerouted", 0)),
			"fallback": int(preview.get("fallback", 0)),
			"failed": int(preview.get("failed", 0))
		}
	var applied := apply_reroute_preview(preview)
	return {
		"ok": bool(applied.get("ok", false)),
		"rerouted": int(applied.get("rerouted", 0)),
		"fallback": int(applied.get("fallback", 0)),
		"failed": int(applied.get("failed", 0)),
		"summary": str(applied.get("summary", ""))
	}

func _placement_source() -> Variant:
	if _relocating_module_id.is_empty():
		return _graph
	return _graph_source_dict(_relocating_module_id)

func _graph_source_dict(exclude_module_id: String = "") -> Dictionary:
	var nodes: Array = []
	for raw_node in _graph.nodes:
		if raw_node is Dictionary:
			nodes.append((raw_node as Dictionary).duplicate(true))
	var edges: Array = []
	for raw_edge in _graph.edges:
		if raw_edge is Dictionary:
			edges.append((raw_edge as Dictionary).duplicate(true))
	var panels: Array = []
	for raw_panel in _graph.panels:
		if raw_panel is Dictionary:
			panels.append((raw_panel as Dictionary).duplicate(true))
	var modules: Array = []
	for raw_module in _graph.modules:
		if not (raw_module is Dictionary):
			continue
		if not exclude_module_id.is_empty() and str((raw_module as Dictionary).get("id", "")) == exclude_module_id:
			continue
		modules.append((raw_module as Dictionary).duplicate(true))
	var links: Array = []
	for raw_link in _graph.links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		if not exclude_module_id.is_empty() and (str(link.get("from_part", "")) == exclude_module_id or str(link.get("to_part", "")) == exclude_module_id):
			continue
		links.append(link.duplicate(true))
	return {
		"version": _graph.version,
		"hull_class": _graph.hull_class,
		"grid_unit": _graph.grid_unit,
		"volumetric": _graph.volumetric,
		"hull_template": _graph.hull_template,
		"nodes": nodes,
		"edges": edges,
		"panels": panels,
		"modules": modules,
		"links": links,
		"fatigue": _graph.fatigue.duplicate(true)
	}

func _apply_relocation_parameters(module: Dictionary, parameters: Dictionary) -> void:
	LinkChangePreviewScript.apply_relocation_parameters(module, parameters)

## Trial copy for read-only previews. Route evaluation is intentionally omitted
## here (no auto_route_missing): link routing is deferred to Apply so hover
## previews never run the full auto-router per mouse move.
func _build_after_source_for_candidate(candidate) -> Dictionary:
	if candidate == null:
		return {}
	if not _relocating_module_id.is_empty() and active_tool == TOOL_MODULE:
		var link_result := get_relocation_link_changes(candidate)
		if bool(link_result.get("ok", false)):
			var after_source = link_result.get("after_source", {})
			if after_source is Dictionary:
				return (after_source as Dictionary).duplicate(true)
		return {}
	var source_dict := _graph_source_dict("")
	var result := PlacementRuleEngineScript.commit(source_dict, candidate, config, Catalog.components)
	if not result.ok:
		return {}
	return source_dict

func _compute_audit_report() -> Dictionary:
	if design == null or _graph == null:
		return {"findings": [], "error_count": 0, "warning_count": 0, "metrics": {}}
	return InteriorAuditScript.analyze(_graph, Catalog.components, config)

func _recompute_audit() -> void:
	_audit_report = _compute_audit_report()
	_rebuild_audit_markers()
	audit_changed.emit(get_audit_report())

func _interior_config() -> Dictionary:
	var raw = config.get("interior", {})
	return raw if raw is Dictionary else {}

func _interior_network_scale() -> float:
	return clampf(float(_interior_config().get("network_scale", 1.6)), 0.5, 4.0)

func _interior_color(key: String, fallback_token: String) -> Color:
	var colors: Dictionary = _interior_config().get("colors", {}) if _interior_config().get("colors", {}) is Dictionary else {}
	var token := str(colors.get(key, "palette:%s" % fallback_token))
	return PaletteData.resolve(token, PaletteData.color(fallback_token))

func _apply_interior_presentation() -> void:
	_apply_layer_presentation()

func _apply_ghost_material_recursive(node: Node3D) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mesh_instance := child as MeshInstance3D
			mesh_instance.material_override = _interior_ghost_material
			mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif child is Node3D:
			_apply_ghost_material_recursive(child as Node3D)

func _rebuild_audit_markers() -> void:
	if _audit_root == null:
		return
	_clear_children(_audit_root)
	_audit_marker_entries.clear()
	if view_mode != VIEW_COMPONENTS or _audit_report.is_empty() or not markers_visible:
		return
	var raw_findings = _audit_report.get("findings", [])
	if not (raw_findings is Array) or (raw_findings as Array).is_empty():
		return
	var findings: Array = []
	for raw_finding in raw_findings:
		if raw_finding is Dictionary and bool(marker_rule_filters.get(str((raw_finding as Dictionary).get("rule", "")), true)):
			findings.append(raw_finding)
	if findings.is_empty():
		return
	var interior_config := _interior_config()
	var marker_size := maxf(float(interior_config.get("marker_size", 0.22)), 0.05)
	var point_mesh := BoxMesh.new()
	point_mesh.size = Vector3.ONE * (marker_size * 0.72)
	var materials: Dictionary = {}
	for raw_finding in findings:
		if not (raw_finding is Dictionary):
			continue
		var finding: Dictionary = raw_finding
		var finding_id := str(finding.get("id", ""))
		var rule_id := str(finding.get("rule", ""))
		var spec: Dictionary = InteriorAuditScript.marker_spec(rule_id, config)
		var shape := str(spec.get("shape", "ring"))
		var tone := str(spec.get("tone", "warn"))
		var color_token := str(spec.get("color", ""))
		var material = materials.get(color_token, null)
		if material == null:
			var fallback_token := "shipyard.preview.warning"
			if tone == "danger":
				fallback_token = "ship.network.blocked"
			elif tone == "accent":
				fallback_token = "ui.accent"
			var color: Color = PaletteData.resolve(color_token, _interior_color(str(finding.get("severity", "warning")), fallback_token)) if not color_token.is_empty() else _interior_color(str(finding.get("severity", "warning")), fallback_token)
			material = _make_unshaded_material(PaletteData.with_alpha(color, 0.95))
			material.no_depth_test = true
			materials[color_token] = material
		var raw_position = finding.get("position", Vector3.ZERO)
		var position: Vector3 = raw_position if raw_position is Vector3 else Vector3.ZERO
		var marker := MeshInstance3D.new()
		var sanitized_id := finding_id.replace(":", "_").replace("|", "_")
		marker.name = "Audit_%s" % sanitized_id
		marker.mesh = _build_marker_mesh(shape, tone, marker_size)
		marker.material_override = material
		marker.position = position
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.set_meta("finding_id", finding_id)
		marker.set_meta("finding_rule", rule_id)
		marker.set_meta("marker_shape", shape)
		marker.set_meta("audit_marker", true)
		_audit_root.add_child(marker)
		_audit_marker_entries.append({
			"finding_id": finding_id,
			"rule": rule_id,
			"shape": shape,
			"tone": tone,
			"position": position,
			"marker": marker,
			"title": str(finding.get("title", "")),
			"message": str(finding.get("message", "")),
			"severity": str(finding.get("severity", "warning")),
			"object_type": str(finding.get("object_type", "")),
			"object_id": str(finding.get("object_id", "")),
			"related_type": str(finding.get("related_type", "")),
			"related_id": str(finding.get("related_id", ""))
		})
		var points = finding.get("points", [])
		if points is Array and (points as Array).size() > 1:
			for raw_point in points:
				if not (raw_point is Vector3):
					continue
				var pin := MeshInstance3D.new()
				pin.mesh = point_mesh
				pin.material_override = material
				pin.position = raw_point
				pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				pin.set_meta("finding_id", finding_id)
				_audit_root.add_child(pin)

func _build_marker_mesh(shape: String, tone: String, marker_size: float) -> ArrayMesh:
	var s := marker_size * 1.7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match shape:
		"pin":
			var stem := CylinderMesh.new()
			stem.top_radius = 0.07 * s
			stem.bottom_radius = 0.07 * s
			stem.height = 1.15 * s
			stem.radial_segments = 8
			st.append_from(stem, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, -0.15 * s, 0.0)))
			var head := CylinderMesh.new()
			head.top_radius = 0.0
			head.bottom_radius = 0.36 * s
			head.height = 0.62 * s
			head.radial_segments = 10
			st.append_from(head, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.72 * s, 0.0)))
		"linked_bracket":
			var left := BoxMesh.new()
			left.size = Vector3(0.24 * s, 1.15 * s, 0.24 * s)
			st.append_from(left, 0, Transform3D(Basis.IDENTITY, Vector3(-0.58 * s, 0.0, 0.0)))
			var right := BoxMesh.new()
			right.size = Vector3(0.24 * s, 1.15 * s, 0.24 * s)
			st.append_from(right, 0, Transform3D(Basis.IDENTITY, Vector3(0.58 * s, 0.0, 0.0)))
			var cross := BoxMesh.new()
			cross.size = Vector3(1.4 * s, 0.22 * s, 0.26 * s)
			st.append_from(cross, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1 * s, 0.0)))
		_:
			var ring := TorusMesh.new()
			ring.inner_radius = 0.28 * s
			ring.outer_radius = 0.56 * s
			ring.rings = 12
			ring.ring_segments = 6
			st.append_from(ring, 0, Transform3D.IDENTITY)
			if tone == "accent":
				var core := BoxMesh.new()
				core.size = Vector3(0.22 * s, 0.22 * s, 0.22 * s)
				st.append_from(core, 0, Transform3D.IDENTITY)
	var mesh = st.commit()
	if mesh is ArrayMesh:
		return mesh
	return ArrayMesh.new()

func _hit_test_audit_marker(screen_position: Vector2) -> Dictionary:
	if view_mode != VIEW_COMPONENTS or _camera == null or _audit_marker_entries.is_empty():
		return {}
	var radius := InteriorAuditScript.marker_pick_radius(config)
	var best: Dictionary = {}
	var best_distance := radius + 0.001
	var best_id := ""
	for raw_entry in _audit_marker_entries:
		var entry: Dictionary = raw_entry
		var position: Vector3 = entry.get("position", Vector3.ZERO)
		if _camera.is_position_behind(position):
			continue
		var projected := _camera.unproject_position(position)
		var distance := projected.distance_to(screen_position)
		if distance > radius + 0.001:
			continue
		var finding_id := str(entry.get("finding_id", ""))
		var better := best.is_empty() or distance < best_distance - 0.001
		if not better and absf(distance - best_distance) <= 0.001 and finding_id < best_id:
			better = true
		if not better:
			continue
		best_distance = distance
		best = entry
		best_id = finding_id
	if best.is_empty():
		return {}
	return {
		"type": "audit_marker",
		"id": str(best.get("finding_id", "")),
		"finding_id": str(best.get("finding_id", "")),
		"rule": str(best.get("rule", "")),
		"marker_shape": str(best.get("shape", "")),
		"position": best.get("position", Vector3.ZERO),
		"entry": best
	}

func activate_audit_marker(finding_id: String) -> Dictionary:
	if finding_id.is_empty():
		return {}
	var entry: Dictionary = {}
	for raw_entry in _audit_marker_entries:
		if raw_entry is Dictionary and str((raw_entry as Dictionary).get("finding_id", "")) == finding_id:
			entry = raw_entry
			break
	if entry.is_empty():
		for raw_finding in _audit_report.get("findings", []):
			if raw_finding is Dictionary and str((raw_finding as Dictionary).get("id", "")) == finding_id:
				entry = {
					"finding_id": finding_id,
					"object_type": str((raw_finding as Dictionary).get("object_type", "")),
					"object_id": str((raw_finding as Dictionary).get("object_id", "")),
					"related_type": str((raw_finding as Dictionary).get("related_type", "")),
					"related_id": str((raw_finding as Dictionary).get("related_id", "")),
					"position": (raw_finding as Dictionary).get("position", Vector3.ZERO),
					"title": str((raw_finding as Dictionary).get("title", "")),
					"message": str((raw_finding as Dictionary).get("message", ""))
				}
				break
	if entry.is_empty():
		return {}
	var object_type := str(entry.get("object_type", ""))
	var object_id := str(entry.get("object_id", ""))
	if not object_id.is_empty():
		select_object(object_type, object_id)
	var raw_position = entry.get("position", Vector3.ZERO)
	if raw_position is Vector3:
		focus_view_point(raw_position)
	set_work_order_hover(object_type, object_id, str(entry.get("related_type", "")), str(entry.get("related_id", "")))
	audit_marker_clicked.emit(finding_id)
	return entry.duplicate(true)

func select_object(object_type: String, object_id: String) -> void:
	selection_type = object_type if not object_id.is_empty() else ""
	selection_id = object_id if not object_id.is_empty() else ""
	if not _refresh_ship_visuals():
		_rebuild_visuals()
	_sync_port_indicator_visibility()
	selection_changed.emit(selection_type, selection_id)

func get_subsystem_order() -> Array[String]:
	var result: Array[String] = []
	var subsystems: Dictionary = config.get("subsystems", {})
	var raw_order = subsystems.get("order", [])
	if raw_order is Array:
		for entry in raw_order:
			result.append(str(entry))
	if result.is_empty():
		var definitions = subsystems.get("definitions", {})
		if definitions is Dictionary:
			for key in (definitions as Dictionary).keys():
				result.append(str(key))
			result.sort()
	return result

func get_subsystem_label(subsystem_id: String) -> String:
	var definitions: Dictionary = config.get("subsystems", {}).get("definitions", {})
	var definition = definitions.get(subsystem_id, {})
	if definition is Dictionary and not (definition as Dictionary).is_empty():
		return str((definition as Dictionary).get("label", subsystem_id.capitalize()))
	return subsystem_id.capitalize()

func get_component_subsystem(component_id: String) -> String:
	if component_id.is_empty():
		return ""
	var definitions: Dictionary = config.get("subsystems", {}).get("definitions", {})
	var order := get_subsystem_order()
	for subsystem_id in order:
		var definition: Dictionary = definitions.get(subsystem_id, {})
		var components = definition.get("components", [])
		if components is Array and (components as Array).has(component_id):
			return subsystem_id
	var component: Dictionary = Catalog.get_component(component_id)
	var category := str(component.get("category", ""))
	if category.is_empty():
		return ""
	for subsystem_id in order:
		var definition: Dictionary = definitions.get(subsystem_id, {})
		var categories = definition.get("categories", [])
		if categories is Array and (categories as Array).has(category):
			return subsystem_id
	return ""

func get_module_subsystem(module_id: String) -> String:
	if module_id.is_empty():
		return ""
	var module := _module_from_graph(module_id) if _graph != null else {}
	if module.is_empty() and design != null:
		for raw_module in design.modules:
			if raw_module is Dictionary and str((raw_module as Dictionary).get("id", "")) == module_id:
				module = raw_module as Dictionary
				break
	if module.is_empty():
		return ""
	return get_component_subsystem(str(module.get("type", "")))

func get_modules_in_subsystem(subsystem_id: String) -> Array[String]:
	var result: Array[String] = []
	if subsystem_id.is_empty():
		return result
	var source_modules: Array = []
	if _graph != null:
		source_modules = _graph.modules
	elif design != null:
		source_modules = design.modules
	for raw_module in source_modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var module_id := str(module.get("id", ""))
		if module_id.is_empty():
			continue
		if get_component_subsystem(str(module.get("type", ""))) == subsystem_id:
			result.append(module_id)
	result.sort()
	return result

func get_hovered_subsystem() -> String:
	if hover_type != "module" or hover_id.is_empty():
		return ""
	return get_module_subsystem(hover_id)

func get_highlighted_subsystem() -> String:
	return _subsystem_highlight_id

func get_subsystem_highlight_kind(module_id: String) -> String:
	if _subsystem_highlight_id.is_empty() or module_id.is_empty():
		return ""
	var module_nodes: Dictionary = _last_visual_result.get("module_nodes", {})
	var holder = module_nodes.get(module_id, null)
	if not (holder is Node3D) or not is_instance_valid(holder):
		return ""
	return _subsystem_highlight_kind_on_holder(holder as Node3D)

func _subsystem_highlight_kind_on_holder(holder: Node3D) -> String:
	if holder == null:
		return ""
	for child in holder.get_children():
		if child is MeshInstance3D:
			var kind := str((child as MeshInstance3D).get_meta("subsystem_highlight", ""))
			if not kind.is_empty():
				return kind
		elif child is Node3D:
			var nested := _subsystem_highlight_kind_on_holder(child as Node3D)
			if not nested.is_empty():
				return nested
	return ""

func _clear_subsystem_highlight() -> void:
	for raw_entry in _subsystem_highlight_restore:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		var instance = entry.get("instance", null)
		if instance is MeshInstance3D and is_instance_valid(instance):
			var mesh_instance: MeshInstance3D = instance
			mesh_instance.material_override = entry.get("material", null)
			mesh_instance.remove_meta("subsystem_highlight")
			mesh_instance.remove_meta("subsystem_highlight_id")
	_subsystem_highlight_restore.clear()
	_subsystem_highlight_id = ""

func _apply_subsystem_highlight(subsystem_id: String) -> void:
	_clear_subsystem_highlight()
	if subsystem_id.is_empty() or _last_visual_result.is_empty():
		return
	var module_nodes: Dictionary = _last_visual_result.get("module_nodes", {})
	if module_nodes.is_empty():
		return
	var matched_material := _make_subsystem_highlight_material(PaletteData.color("ship.hover"), 0.85)
	var dim_material := _make_subsystem_highlight_material(PaletteData.color("ship.marker.muted"), 0.08)
	var matched_lookup := {}
	for module_id in get_modules_in_subsystem(subsystem_id):
		matched_lookup[module_id] = true
	var applied := false
	for raw_module_id in module_nodes.keys():
		var module_id := str(raw_module_id)
		var holder = module_nodes[raw_module_id]
		if not (holder is Node3D) or not is_instance_valid(holder):
			continue
		var kind := "matched" if matched_lookup.has(module_id) else "dim"
		var material: StandardMaterial3D = matched_material if kind == "matched" else dim_material
		if _apply_subsystem_material_recursive(holder as Node3D, material, subsystem_id, kind):
			applied = true
	if applied:
		_subsystem_highlight_id = subsystem_id

func _apply_subsystem_material_recursive(node: Node3D, material: StandardMaterial3D, subsystem_id: String, kind: String) -> bool:
	var touched := false
	for child in node.get_children():
		if child is MeshInstance3D:
			var mesh_instance: MeshInstance3D = child
			_subsystem_highlight_restore.append({
				"instance": mesh_instance,
				"material": mesh_instance.material_override
			})
			mesh_instance.material_override = material
			mesh_instance.set_meta("subsystem_highlight", kind)
			mesh_instance.set_meta("subsystem_highlight_id", subsystem_id)
			touched = true
		elif child is Node3D:
			if _apply_subsystem_material_recursive(child as Node3D, material, subsystem_id, kind):
				touched = true
	return touched

func _make_subsystem_highlight_material(color: Color, emission_energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.35
	material.roughness = 0.35
	material.emission_enabled = emission_energy > 0.0
	material.emission = color
	material.emission_energy_multiplier = emission_energy
	return material

func show_selected_part_preview(screen_position: Vector2 = Vector2(-1.0, -1.0)) -> Dictionary:
	if design == null or read_only or not _is_placement_tool(active_tool):
		_clear_placement_preview()
		return get_placement_preview_state()
	if screen_position.x >= 0.0:
		return update_placement_preview_at_screen(screen_position, {})
	if _last_mouse != Vector2.ZERO and _viewport_container != null and _viewport_container.size.x > 1.0:
		return update_placement_preview_at_screen(_last_mouse, {})
	if _viewport_container != null and _viewport_container.size.x > 1.0:
		return update_placement_preview_at_screen(_viewport_container.size * 0.5, {})
	return preview_at_world_position(_grid_point(0.0, 0.0), {})

func clear_selection() -> void:
	clear_work_order_hover()
	select_object("", "")

func add_node_at_grid(position: Vector3) -> Dictionary:
	if design == null or read_only:
		return {}
	var part := PartCatalogScript.make_node_definition(config)
	var result := commit_placement_context(part, {
		"action": "add_node",
		"position": position,
		"orientation": _orientation_for_work_plane()
	})
	if not result.ok:
		return {}
	return _graph.get_node(str(result.operation.get("node_id", result.changed_ids.back() if not result.changed_ids.is_empty() else "")))

func add_edge_between(node_a: String, node_b: String, material_id: String = "", girder_type: String = "") -> Dictionary:
	if design == null or read_only:
		return {}
	var material := material_id if not material_id.is_empty() else selected_material
	var girder := girder_type if not girder_type.is_empty() else selected_girder_type
	var part := PartCatalogScript.get_part("girder:%s" % girder, config, Catalog.components)
	var result := commit_placement_context(part, {
		"action": "add_edge",
		"anchor_id": node_a,
		"end_node_id": node_b,
		"material_id": material,
		"girder_type": girder
	})
	if not result.ok:
		return {}
	return _graph.get_edge(str(result.operation.get("edge_id", "")))

func plate_edge(edge_id: String, face: String = "", material_id: String = "", thickness: float = -1.0) -> Dictionary:
	if design == null or read_only:
		return {}
	var resolved_face := face if not face.is_empty() else selected_panel_face
	var resolved_material := material_id if not material_id.is_empty() else selected_panel_material
	var resolved_thickness := thickness if thickness >= 0.0 else selected_panel_thickness
	var part := PartCatalogScript.get_part("panel:%s" % resolved_material, config, Catalog.components)
	var result := commit_placement_context(part, {
		"action": "add_panel",
		"edge_id": edge_id,
		"face": resolved_face,
		"material_id": resolved_material,
		"thickness": resolved_thickness
	})
	if not result.ok:
		return {}
	return _panel_from_graph(str(result.operation.get("panel_id", "")))

func mount_module(node_id: String, component_id: String = "", normal_face: String = "") -> Dictionary:
	if design == null or read_only:
		return {}
	var component := component_id if not component_id.is_empty() else selected_module_type
	var face := normal_face if not normal_face.is_empty() else selected_mount_normal
	var part := PartCatalogScript.get_part("module:%s" % component, config, Catalog.components)
	var result := commit_placement_context(part, {
		"action": "add_module",
		"node_id": node_id,
		"component_id": component,
		"normal": face
	})
	if not result.ok:
		return {}
	return _module_from_graph(str(result.operation.get("module_id", "")))

func commit_placement_context(part: PartDefinition, context: Dictionary) -> PlacementResult:
	if design == null or read_only or part == null:
		var blocked := PlacementResult.new()
		blocked.add_reason("READ_ONLY", "The blueprint cannot be edited in its current state.")
		blocked.message = "The blueprint cannot be edited in its current state."
		return blocked
	var candidate := PlacementRuleEngineScript.evaluate(_graph, part, context, config, Catalog.components)
	return commit_placement_candidate(candidate)

func commit_placement_candidate(candidate: PlacementCandidate) -> PlacementResult:
	if candidate == null or design == null or read_only:
		var blocked := PlacementResult.new()
		blocked.add_reason("TARGET_REQUIRED", "Select a part and a valid construction target.")
		blocked.message = "Select a part and a valid construction target."
		_present_placement_result(blocked)
		return blocked
	if not _relocating_module_id.is_empty() and active_tool == TOOL_MODULE:
		return _commit_module_relocation(candidate)
	var before := _snapshot()
	var result := PlacementRuleEngineScript.commit(_graph, candidate, config, Catalog.components)
	_last_placement_result = result.to_dict()
	if not result.ok:
		_present_placement_result(result)
		return result
	var created_links: Array[Dictionary] = []
	if str(result.operation.get("type", "")) == "add_module":
		created_links = ResourceNetworkScript.auto_route_missing(_graph, Catalog.components, config)
	_set_placement_candidate(null)
	_edge_start_node = ""
	selection_type = ""
	selection_id = ""
	if not result.changed_ids.is_empty():
		var changed_id := str(result.changed_ids[result.changed_ids.size() - 1])
		match str(result.operation.get("type", "")):
			"add_node":
				selection_type = "node"
				selection_id = changed_id
			"add_edge":
				selection_type = "edge"
				selection_id = changed_id
			"add_panel":
				selection_type = "panel"
				selection_id = changed_id
			"add_module":
				selection_type = "module"
				selection_id = changed_id
	_graph.sort_graph()
	_graph.apply_to_design(design)
	_command_stack.record(before, _snapshot(), _command_label_for_candidate(candidate))
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)
	document_revision_changed.emit(_command_stack.revision)
	_present_placement_result(result)
	_emit_commit_feedback(candidate, result, created_links)
	return result

func evaluate_placement_at_screen(screen_position: Vector2, hit: Dictionary = {}) -> PlacementCandidate:
	if design == null or read_only or not _is_placement_tool(active_tool):
		return null
	var resolved_hit := hit if not hit.is_empty() else hit_test(screen_position)
	return _evaluate_placement_from(snap_screen_position(screen_position), resolved_hit)

func preview_placement_context(part: PartDefinition, context: Dictionary) -> PlacementCandidate:
	if design == null or part == null or read_only:
		return null
	return PlacementRuleEngineScript.evaluate(_graph, part, context, config, Catalog.components)

func _panel_from_graph(panel_id: String) -> Dictionary:
	for raw_panel in _graph.panels:
		if str((raw_panel as Dictionary).get("id", "")) == panel_id:
			return raw_panel
	return {}

func _module_from_graph(module_id: String) -> Dictionary:
	for raw_module in _graph.modules:
		if str((raw_module as Dictionary).get("id", "")) == module_id:
			return raw_module
	return {}

func update_selected_edge(material_id: String, girder_type: String) -> bool:
	if read_only:
		return false
	if selection_type != "edge" or selection_id.is_empty():
		return false
	if MaterialLibrary.effective_girder(girder_type, material_id, config).is_empty():
		return false
	var edge := _graph.get_edge(selection_id)
	if edge.is_empty():
		return false
	_push_undo("Change girder")
	var effective := MaterialLibrary.effective_girder(girder_type, material_id, config)
	edge["material"] = material_id
	edge["girder_type"] = girder_type
	edge["section_rating"] = float(effective.get("strength_rating", 0.0))
	_after_mutation()
	return true

func update_selected_panel(face: String, material_id: String, thickness: float) -> bool:
	if read_only:
		return false
	if selection_type != "panel" or selection_id.is_empty():
		return false
	var panel_index := -1
	for index in range(_graph.panels.size()):
		if str(_graph.panels[index].get("id", "")) == selection_id:
			panel_index = index
			break
	if panel_index < 0:
		return false
	var canonical_face := SkeletonGraph.canonical_face_name(face)
	var normal := SkeletonGraph.face_normal(canonical_face)
	if normal.length_squared() <= 0.000001 or MaterialLibrary.get_material(material_id, config).is_empty():
		_emit_placement_feedback("Choose a valid panel material and face normal.", false)
		return false
	var edge := _graph.get_edge(str(_graph.panels[panel_index].get("edge", "")))
	var first := _graph.get_node(str(edge.get("a", "")))
	var second := _graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		return false
	var edge_dir := (SkeletonGraph.array_to_vector(second.get("pos", [])) - SkeletonGraph.array_to_vector(first.get("pos", []))).normalized()
	if absf(normal.dot(edge_dir)) > 0.92:
		_emit_placement_feedback("Panel normal %s is parallel to the selected girder. Choose a perpendicular face." % canonical_face, false)
		return false
	for index in range(_graph.panels.size()):
		if index == panel_index:
			continue
		if str(_graph.panels[index].get("edge", "")) == str(_graph.panels[panel_index].get("edge", "")) \
				and SkeletonGraph.canonical_face_name(str(_graph.panels[index].get("face", ""))) == canonical_face:
			_emit_placement_feedback("A panel already covers this edge on face %s." % canonical_face, false)
			return false
	_push_undo("Change panel")
	_graph.panels[panel_index]["face"] = canonical_face
	_graph.panels[panel_index]["material"] = material_id
	var panel_config: Dictionary = config.get("panel", {})
	_graph.panels[panel_index]["thickness"] = clampf(thickness, float(panel_config.get("min_thickness", thickness)), float(panel_config.get("max_thickness", thickness)))
	_after_mutation()
	return true

func update_selected_module(component_id: String, normal_face: String) -> bool:
	if read_only:
		return false
	if selection_type != "module" or selection_id.is_empty() or component_id.is_empty():
		return false
	var normal := SkeletonGraph.face_normal(normal_face)
	if normal.length_squared() <= 0.000001:
		return false
	if Catalog.get_component(component_id).is_empty():
		_emit_placement_feedback("Component '%s' is not in the catalog." % component_id, false)
		return false
	var module_index := -1
	for index in range(_graph.modules.size()):
		if str(_graph.modules[index].get("id", "")) == selection_id:
			module_index = index
			break
	if module_index < 0:
		return false
	_push_undo("Change module")
	_graph.modules[module_index]["type"] = component_id
	_graph.modules[module_index]["normal"] = SkeletonGraph.vector_to_array(normal)
	ResourceNetworkScript.auto_route_missing(_graph, Catalog.components, config)
	_after_mutation()
	return true

func get_delete_impact(object_type: String = "", object_id: String = "") -> Dictionary:
	var resolved_type := object_type if not object_type.is_empty() else selection_type
	var resolved_id := object_id if not object_id.is_empty() else selection_id
	var empty_counts := {"node": 0, "edge": 0, "panel": 0, "module": 0, "link": 0}
	if resolved_type.is_empty() or resolved_id.is_empty():
		return {
			"ok": false,
			"protected": false,
			"blocked_reason": "Select a part to remove.",
			"counts": empty_counts,
			"removed_count": 0,
			"dependent_count": 0,
			"summary": ""
		}
	if resolved_type == "node" and resolved_id == MaterialLibrary.get_core_node_id(config):
		return {
			"ok": false,
			"protected": true,
			"blocked_reason": "The core joint is protected and cannot be deleted.",
			"counts": empty_counts,
			"removed_count": 0,
			"dependent_count": 0,
			"summary": "Core joint protected."
		}
	if not _selection_target_exists(resolved_type, resolved_id):
		return {
			"ok": false,
			"protected": false,
			"blocked_reason": "The selected part no longer exists.",
			"counts": empty_counts,
			"removed_count": 0,
			"dependent_count": 0,
			"summary": ""
		}
	var removed := _collect_delete_sets(resolved_type, resolved_id)
	var counts := {}
	var total := 0
	for part_type in ["node", "edge", "panel", "module", "link"]:
		var count := (removed[part_type] as Dictionary).size()
		counts[part_type] = count
		total += count
	var labels := {
		"node": "joint",
		"edge": "girder",
		"panel": "panel",
		"module": "module",
		"link": "link"
	}
	var parts: Array[String] = []
	for part_type in ["node", "edge", "panel", "module", "link"]:
		var count := int(counts.get(part_type, 0))
		if count <= 0:
			continue
		var noun := str(labels.get(part_type, part_type))
		parts.append("%d %s%s" % [count, noun, "" if count == 1 else ("s" if not noun.ends_with("s") else "")])
	return {
		"ok": true,
		"protected": false,
		"blocked_reason": "",
		"counts": counts,
		"removed_count": total,
		"dependent_count": maxi(0, total - 1),
		"summary": "Removes " + ", ".join(parts) + "."
	}

func _collect_delete_sets(object_type: String, object_id: String) -> Dictionary:
	var removed := {"node": {}, "edge": {}, "panel": {}, "module": {}, "link": {}}
	var primary_set: Dictionary = removed[object_type]
	primary_set[object_id] = true
	var changed := true
	while changed:
		changed = false
		var node_ids: Dictionary = removed["node"]
		var edge_ids: Dictionary = removed["edge"]
		var panel_ids: Dictionary = removed["panel"]
		var module_ids: Dictionary = removed["module"]
		for edge in _graph.edges:
			var edge_id := str(edge.get("id", ""))
			if edge_ids.has(edge_id):
				continue
			if node_ids.has(str(edge.get("a", ""))) or node_ids.has(str(edge.get("b", ""))):
				edge_ids[edge_id] = true
				changed = true
		for panel in _graph.panels:
			var panel_id := str(panel.get("id", ""))
			if panel_ids.has(panel_id):
				continue
			if edge_ids.has(str(panel.get("edge", ""))):
				panel_ids[panel_id] = true
				changed = true
		for module in _graph.modules:
			var module_id := str(module.get("id", ""))
			if module_ids.has(module_id):
				continue
			var host_type := str(module.get("host_type", "node"))
			if host_type.is_empty():
				host_type = "node"
			var host_id := str(module.get("host_id", module.get("node", "")))
			var host_removed := false
			match host_type:
				"node":
					host_removed = node_ids.has(host_id)
				"edge":
					host_removed = edge_ids.has(host_id)
				"panel":
					host_removed = panel_ids.has(host_id)
				"module":
					host_removed = module_ids.has(host_id)
			if host_removed:
				module_ids[module_id] = true
				changed = true
		for link in _graph.links:
			var link_id := str(link.get("id", ""))
			var link_ids: Dictionary = removed["link"]
			if link_ids.has(link_id):
				continue
			if module_ids.has(str(link.get("from_part", ""))) or module_ids.has(str(link.get("to_part", ""))):
				link_ids[link_id] = true
				changed = true
	return removed

func _selection_target_exists(object_type: String, object_id: String) -> bool:
	match object_type:
		"node":
			return _graph.has_node(object_id)
		"edge":
			return _graph.has_edge(object_id)
		"panel":
			return _graph.has_panel(object_id)
		"module":
			return _graph.has_module(object_id)
		"link":
			return _graph.has_link(object_id)
	return false

func get_selected_edge_anchor() -> String:
	if selection_type == "node" and _graph.has_node(selection_id):
		return selection_id
	if selection_type != "edge":
		return ""
	var edge := _graph.get_edge(selection_id)
	if edge.is_empty():
		return ""
	var first_id := str(edge.get("a", ""))
	var second_id := str(edge.get("b", ""))
	var first := _graph.get_node(first_id)
	var second := _graph.get_node(second_id)
	if first.is_empty() or second.is_empty():
		return ""
	if _last_mouse == Vector2.ZERO or _camera == null:
		return first_id
	var first_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(first.get("pos", [])))
	var second_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(second.get("pos", [])))
	return first_id if first_screen.distance_to(_last_mouse) <= second_screen.distance_to(_last_mouse) else second_id

func begin_girder_from_selection() -> bool:
	if read_only:
		return false
	var anchor := get_selected_edge_anchor()
	if anchor.is_empty():
		_emit_placement_feedback("Select a joint or girder to start a connected girder.", false)
		return false
	set_tool(TOOL_EDGE)
	_edge_start_node = anchor
	_update_status_banner()
	_clear_placement_preview()
	_emit_placement_feedback("Anchor %s locked. Choose an endpoint joint or grid position; Escape cancels." % anchor, true)
	show_selected_part_preview()
	return true

func start_linking_from_selection() -> bool:
	if read_only or selection_type != "module":
		return false
	set_tool(TOOL_LINK)
	_emit_placement_feedback("Link Ports active. Click a highlighted port on the selected module, then a compatible target.", true)
	_rebuild_port_indicators()
	return true

func delete_selection() -> bool:
	if read_only:
		return false
	if selection_type.is_empty() or selection_id.is_empty():
		return false
	var impact := get_delete_impact()
	if not bool(impact.get("ok", false)):
		_emit_placement_feedback(str(impact.get("blocked_reason", "The selected item cannot be deleted.")), false)
		return false
	var labels := {"node": "joint", "edge": "girder", "panel": "panel", "module": "module", "link": "link"}
	_push_undo("Delete %s %s" % [str(labels.get(selection_type, selection_type)), selection_id])
	var removed := false
	match selection_type:
		"node":
			removed = _graph.delete_node(selection_id, true)
		"edge":
			removed = _graph.delete_edge(selection_id)
		"panel":
			removed = _graph.delete_panel(selection_id)
		"module":
			removed = _graph.delete_module(selection_id)
		"link":
			for index in range(_graph.links.size()):
				if str(_graph.links[index].get("id", "")) == selection_id:
					_graph.links.remove_at(index)
					removed = true
					break
	if not removed:
		_cancel_pending_command()
		_emit_placement_feedback("The selected item could not be deleted.", false)
		return false
	selection_type = ""
	selection_id = ""
	_after_mutation()
	selection_changed.emit("", "")
	return true

func duplicate_selection() -> Dictionary:
	if design == null or read_only or selection_type.is_empty() or selection_id.is_empty():
		var blocked := PlacementResult.new()
		blocked.add_reason("TARGET_REQUIRED", "Select a joint, girder, panel, or module to duplicate.")
		blocked.message = "Select a joint, girder, panel, or module to duplicate."
		_present_placement_result(blocked)
		return {"ok": false, "message": blocked.message}
	match selection_type:
		"node":
			var source_node := _graph.get_node(selection_id)
			if source_node.is_empty():
				return {"ok": false, "message": "Selected joint no longer exists."}
			var position := _next_free_offset(SkeletonGraph.array_to_vector(source_node.get("pos", [])), [])
			var part := PartCatalogScript.make_node_definition(config)
			var result := commit_placement_context(part, {
				"action": "add_node",
				"position": position,
				"orientation": source_node.get("orientation", [])
			})
			return result.to_dict()
		"edge":
			return _duplicate_edge_group(_graph.get_edge(selection_id))
		"panel":
			var panel := _panel_from_graph(selection_id)
			if panel.is_empty():
				return {"ok": false, "message": "Selected panel no longer exists."}
			var part := PartCatalogScript.get_part("panel:%s" % str(panel.get("material", "steel")), config, Catalog.components)
			var face_order := ["+z", "-z", "+y", "-y", "+x", "-x"]
			var face_start := face_order.find(SkeletonGraph.canonical_face_name(str(panel.get("face", "+z"))))
			for offset in range(1, face_order.size() + 1):
				var face := str(face_order[(face_start + offset) % face_order.size()])
				var context := {
					"action": "add_panel",
					"edge_id": str(panel.get("edge", "")),
					"face": face,
					"material_id": str(panel.get("material", "steel")),
					"thickness": float(panel.get("thickness", selected_panel_thickness))
				}
				var candidate := preview_placement_context(part, context)
				if candidate != null and bool(candidate.valid):
					return commit_placement_context(part, context).to_dict()
			return {"ok": false, "message": "No free perpendicular panel face remains on this girder."}
		"module":
			var module := _module_from_graph(selection_id)
			if module.is_empty():
				return {"ok": false, "message": "Selected module no longer exists."}
			var part := PartCatalogScript.get_part("module:%s" % str(module.get("type", "")), config, Catalog.components)
			var normal := ModuleMountSystem.parse_normal(module.get("normal", "+x"))
			var faces := ModuleMountSystem.supported_normal_faces(config)
			var face_start := faces.find(SkeletonGraph.normal_to_face(normal))
			for offset in range(1, faces.size() + 1):
				var face := str(faces[(face_start + offset) % faces.size()])
				var context := {
					"action": "add_module",
					"node_id": str(module.get("node", "")),
					"component_id": str(module.get("type", "")),
					"normal": face
				}
				var candidate := preview_placement_context(part, context)
				if candidate != null and bool(candidate.valid):
					return commit_placement_context(part, context).to_dict()
			return {"ok": false, "message": "No free compatible mounting face remains on this joint."}
	return {"ok": false, "message": "This selection cannot be duplicated."}

func _duplicate_edge_group(edge: Dictionary) -> Dictionary:
	if edge.is_empty():
		return {"ok": false, "message": "Selected girder no longer exists."}
	var first := _graph.get_node(str(edge.get("a", "")))
	var second := _graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		return {"ok": false, "message": "Selected girder references missing joints."}
	var a := SkeletonGraph.array_to_vector(first.get("pos", []))
	var b := SkeletonGraph.array_to_vector(second.get("pos", []))
	var offset := _duplicate_offset_for_edge(a, b)
	var before := _snapshot()
	var new_a := _graph.add_node(a + offset)
	var new_b := _graph.add_node(b + offset)
	if new_a.is_empty() or new_b.is_empty():
		_graph.load_design(design)
		return {"ok": false, "message": "The duplicated girder could not find free endpoints."}
	var new_edge := _graph.add_edge(str(new_a.get("id", "")), str(new_b.get("id", "")), str(edge.get("material", "steel")), str(edge.get("girder_type", "i_beam")))
	if new_edge.is_empty():
		_apply_snapshot(before)
		return {"ok": false, "message": "The duplicated girder could not be created."}
	var trial := design.duplicate_design()
	_graph.apply_to_design(trial)
	var compiled := BlueprintCompiler.compile(trial, {"config": config, "components": Catalog.components, "combat_config": Catalog.get_combat_config()})
	if not bool(compiled.get("ok", false)):
		_apply_snapshot(before)
		var message := str(compiled.get("errors", ["Duplicate girder violates structural rules."])[0])
		_emit_placement_feedback(message, false)
		return {"ok": false, "message": message}
	_graph.sort_graph()
	_graph.apply_to_design(design)
	_command_stack.record(before, _snapshot(), "Duplicate girder")
	selection_type = "edge"
	selection_id = str(new_edge.get("id", ""))
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)
	document_revision_changed.emit(_command_stack.revision)
	_emit_placement_feedback("Girder duplicated.", true)
	return {"ok": true, "message": "Girder duplicated.", "edge_id": selection_id}

func _duplicate_offset_for_edge(a: Vector3, b: Vector3) -> Vector3:
	var edge_dir := (b - a).normalized()
	var directions: Array[Vector3] = [Vector3(0.0, grid_unit, 0.0), Vector3(0.0, 0.0, grid_unit), Vector3(grid_unit, 0.0, 0.0)]
	for direction in directions:
		if absf(direction.normalized().dot(edge_dir)) < 0.85:
			return direction
	return Vector3(0.0, grid_unit, 0.0)

func _next_free_offset(position: Vector3, extra_points: Array[Vector3]) -> Vector3:
	var offsets: Array[Vector3] = [Vector3(grid_unit, 0.0, 0.0), Vector3(0.0, grid_unit, 0.0), Vector3(0.0, 0.0, grid_unit)]
	for offset in offsets:
		var probe := position + offset
		var free := true
		for raw_node in _graph.nodes:
			if SkeletonGraph.array_to_vector((raw_node as Dictionary).get("pos", [])).distance_to(probe) <= 0.0001:
				free = false
				break
		if free:
			for point in extra_points:
				if point.distance_to(probe) <= 0.0001:
					free = false
					break
		if free:
			return probe
	return position + offsets[0]

func _next_panel_face(current_face: String) -> String:
	var order := ["+z", "-z", "+y", "-y", "+x", "-x"]
	var index := order.find(SkeletonGraph.canonical_face_name(current_face))
	return order[(index + 1) % order.size()] if index >= 0 else "+z"

func undo() -> bool:
	if read_only or not _command_stack.can_undo() or design == null:
		return false
	_pending_before_snapshot = {}
	var entry := _command_stack.undo()
	if entry.is_empty():
		return false
	_apply_snapshot(entry.get("snapshot", {}))
	document_revision_changed.emit(_command_stack.revision)
	return true

func redo() -> bool:
	if read_only or not _command_stack.can_redo() or design == null:
		return false
	_pending_before_snapshot = {}
	var entry := _command_stack.redo()
	if entry.is_empty():
		return false
	_apply_snapshot(entry.get("snapshot", {}))
	document_revision_changed.emit(_command_stack.revision)
	return true

func can_undo() -> bool:
	return _command_stack.can_undo()

func can_redo() -> bool:
	return _command_stack.can_redo()

func get_undo_label() -> String:
	return _command_stack.undo_label()

func get_redo_label() -> String:
	return _command_stack.redo_label()

func get_last_command_label() -> String:
	return _command_stack.latest_label()

func get_document_revision() -> int:
	return _command_stack.revision

func mark_saved() -> void:
	_command_stack.mark_saved(_document_fingerprint())

func is_document_dirty() -> bool:
	return _command_stack.is_dirty(_document_fingerprint())

func snap_screen_position(screen_position: Vector2) -> Vector3:
	var plane := _work_plane_object()
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var intersection = plane.intersects_ray(origin, direction)
	if intersection == null:
		intersection = plane.project(_camera.target)
	var point: Vector3 = intersection
	point = _constrain_to_work_plane(point)
	return _snap_to_grid(point)

func _work_plane_object() -> Plane:
	match work_plane:
		WORK_PLANE_FLOOR:
			return Plane(Vector3.UP, depth_offset)
		WORK_PLANE_SIDE:
			return Plane(Vector3.RIGHT, depth_offset)
	return Plane(Vector3.BACK, depth_offset)

func _constrain_to_work_plane(point: Vector3) -> Vector3:
	var result := point
	match work_plane:
		WORK_PLANE_FLOOR:
			result.y = depth_offset
		WORK_PLANE_SIDE:
			result.x = depth_offset
		_:
			result.z = depth_offset
	return result

func _snap_to_grid(point: Vector3) -> Vector3:
	var snapped := SkeletonGraph.snap_position(point, grid_unit, int(config.get("serialization_precision", 4)))
	return _constrain_to_work_plane(snapped)

func _orientation_for_work_plane() -> String:
	match work_plane:
		WORK_PLANE_FLOOR:
			return "floor"
		WORK_PLANE_SIDE:
			return "side"
	return "front"

func _grid_point(u: float, v: float) -> Vector3:
	match work_plane:
		WORK_PLANE_FLOOR:
			return Vector3(u, depth_offset, v)
		WORK_PLANE_SIDE:
			return Vector3(depth_offset, v, u)
	return Vector3(u, v, depth_offset)

func orbit_camera(delta_x: float, delta_y: float) -> void:
	if _camera != null:
		_camera.orbit(delta_x, delta_y)
	_mark_pointer_exposure_dirty()

func pan_camera(delta_x: float, delta_y: float) -> void:
	if _camera != null:
		_camera.pan(delta_x, delta_y)
	_mark_pointer_exposure_dirty()

func zoom_camera(wheel_amount: float) -> void:
	if _camera != null:
		_camera.zoom(wheel_amount)
	_mark_pointer_exposure_dirty()

func fit_camera_to_design() -> void:
	_fit_camera_to_design()

func set_camera_preset(preset_name: String) -> void:
	if _camera == null:
		return
	_camera.set_preset(preset_name)
	_fit_camera_to_design()

func get_camera_preset() -> String:
	return _camera.preset if _camera != null else ""

func set_dry_dock_available(value: bool) -> void:
	if dry_dock_available == value:
		return
	dry_dock_available = value
	if not value:
		# Hide the rig and drop its solved state, but keep dry_dock_enabled: it
		# is the user's preference, not this hull's state, so the dock comes
		# back on a hull that has one.
		_dry_dock_work_active = false
		_dry_dock_result = {}
		_dry_dock_plan_signature = ""
		_has_dry_dock_bounds = false
	if _dry_dock_host != null:
		_dry_dock_host.visible = dry_dock_enabled and dry_dock_available
	if dry_dock_available:
		_rebuild_dry_dock_if_needed()
	_sync_layer_controls()
	_fit_camera_to_design()
	_emit_layer_state_changed()

func is_dry_dock_available() -> bool:
	return dry_dock_available

## Applies the hull record's `presentation` block: dock availability and
## per-hull camera limits. Applied unconditionally so a hull without a
## `presentation` block restores the shared dock camera settings.
func apply_hull_presentation(hull: Dictionary) -> void:
	var presentation: Dictionary = hull.get("presentation", {}) if hull.get("presentation", {}) is Dictionary else {}
	var camera_overrides: Dictionary = presentation.get("camera", {}) if presentation.get("camera", {}) is Dictionary else {}
	if _camera != null:
		_camera.apply_overrides(camera_overrides)
	set_dry_dock_available(bool(presentation.get("dry_dock", true)))
	_fit_camera_to_design()

func set_dry_dock_enabled(value: bool) -> void:
	if not dry_dock_available:
		# This hull has no dock, so the toggle is a no-op; the preference stays
		# as the user last set it for hulls that do.
		if _dry_dock_host != null:
			_dry_dock_host.visible = false
		_sync_layer_controls()
		return
	if dry_dock_enabled == value:
		_sync_layer_controls()
		return
	dry_dock_enabled = value
	if _dry_dock_host != null:
		_dry_dock_host.visible = dry_dock_enabled
	_sync_layer_controls()
	_emit_layer_state_changed()

func toggle_dry_dock() -> void:
	if not dry_dock_available:
		return
	set_dry_dock_enabled(not dry_dock_enabled)

func is_dry_dock_enabled() -> bool:
	return dry_dock_enabled and dry_dock_available

func get_dry_dock_result() -> Dictionary:
	return _dry_dock_result

func get_dry_dock_model_id() -> String:
	if _dry_dock_instance == null:
		return ""
	return _dry_dock_instance.get_model_id()

func get_dry_dock_instance():
	return _dry_dock_instance

func get_orbital_environment():
	return _orbital_environment

func get_fixture_ids() -> Array[String]:
	if _dry_dock_instance == null:
		return []
	return _dry_dock_instance.get_fixture_ids()

func get_fixture_pose(fixture_id: String, settled: bool = false) -> Dictionary:
	if _dry_dock_instance == null:
		return {}
	return _dry_dock_instance.get_fixture_pose(fixture_id, settled)

func is_fixture_retracted(fixture_id: String) -> bool:
	for raw_fixture in _dry_dock_result.get("fixtures", []):
		if raw_fixture is Dictionary and str((raw_fixture as Dictionary).get("id", "")) == fixture_id:
			return bool((raw_fixture as Dictionary).get("is_retracted", false))
	return false

func are_nearby_fixtures_retracted(point: Vector3) -> bool:
	var fixtures_cfg: Dictionary = DryDockBuilderScript.config_dictionary(
		DryDockBuilderScript.load_config(), "fixtures", "dry_dock"
	)
	var work_cfg: Dictionary = DryDockBuilderScript.config_dictionary(
		fixtures_cfg, "work_area", "dry_dock.fixtures"
	)
	var radius := DryDockBuilderScript.config_float(
		work_cfg, "retract_radius", "dry_dock.fixtures.work_area"
	)
	var found := false
	for raw_fixture in _dry_dock_result.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		var grip: Vector3 = fixture.get("grip_point", Vector3.ZERO)
		if Vector2(grip.x, grip.y).distance_to(Vector2(point.x, point.y)) <= radius:
			found = true
			if not bool(fixture.get("is_retracted", false)):
				return false
	return found

func get_placement_preview_state() -> Dictionary:
	return _placement_preview_state.duplicate(true)

func is_placement_work_active() -> bool:
	return _dry_dock_work_active

func end_placement_preview() -> void:
	_clear_placement_preview(true)

func settle_dry_dock_animation() -> void:
	if _dry_dock_instance != null:
		_dry_dock_instance.settle_immediately()

func get_hover_text_for_edge(edge_id: String) -> String:
	if edge_id.is_empty():
		return ""
	var edge := _graph.get_edge(edge_id) if _graph != null else {}
	if edge.is_empty():
		return ""
	var result := LoadSolver.get_edge_result(stats.get("load_result", {}), edge_id)
	if result.is_empty():
		return "%s | %s %s | no solver result" % [edge_id, str(edge.get("material", "")), str(edge.get("girder_type", ""))]
	var fatigue := float(design.fatigue.get(edge_id, 0.0)) if design != null else 0.0
	return "%s | %s %s | L %.2f m | M %.2f t | axial %.1f | bend %.1f | stress %.2f %s | fatigue %.4f" % [
		edge_id,
		str(edge.get("material", "")),
		str(edge.get("girder_type", "")),
		float(result.get("length", 0.0)),
		float(result.get("mass", 0.0)),
		float(result.get("axial_load", 0.0)),
		float(result.get("bending_moment", 0.0)),
		float(result.get("stress_ratio", 0.0)),
		str(result.get("classification", "")),
		fatigue
	]

func get_last_debug_counts() -> Dictionary:
	return _last_debug_counts.duplicate(true)

func _snapshot() -> Dictionary:
	return {
		"design_id": design.design_id,
		"name": design.name,
		"blueprint": BlueprintSerializer.to_dict(design, config),
		"selection_type": selection_type,
		"selection_id": selection_id
	}

func _push_undo(label: String = "Edit") -> void:
	if design == null:
		return
	_pending_before_snapshot = _snapshot()
	_pending_command_label = label

func _cancel_pending_command() -> void:
	_pending_before_snapshot = {}
	_pending_command_label = ""

func _document_fingerprint() -> String:
	if design == null:
		return ""
	return JSON.stringify(BlueprintSerializer.to_dict(design, config)).sha256_text()

func _apply_snapshot(snapshot: Dictionary) -> void:
	var selection_was_empty := selection_type.is_empty() or selection_id.is_empty()
	var restored := ShipDesign.from_storage_dict(snapshot, config)
	design.version = restored.version
	design.design_id = restored.design_id
	design.name = restored.name
	design.hull_id = restored.hull_id
	design.hull_class = restored.hull_class
	design.grid_unit = restored.grid_unit
	design.nodes = restored.nodes.duplicate(true)
	design.edges = restored.edges.duplicate(true)
	design.panels = restored.panels.duplicate(true)
	design.modules = restored.modules.duplicate(true)
	design.links = restored.links.duplicate(true)
	design.fatigue = restored.fatigue.duplicate(true)
	design.volumetric = restored.volumetric
	design.hull_template = restored.hull_template
	_graph.load_design(design)
	_pending_before_snapshot = {}
	_link_start_port = {}
	var restored_type := str(snapshot.get("selection_type", ""))
	var restored_id := str(snapshot.get("selection_id", ""))
	if selection_was_empty:
		if _selection_target_exists(restored_type, restored_id):
			selection_type = restored_type
			selection_id = restored_id
		else:
			selection_type = ""
			selection_id = ""
	else:
		if not _selection_target_exists(selection_type, selection_id):
			selection_type = ""
			selection_id = ""
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)

func _after_mutation(emit_signal: bool = true) -> void:
	_set_placement_candidate(null)
	_reset_placement_preview_state()
	_graph.sort_graph()
	_graph.apply_to_design(design)
	if not _pending_before_snapshot.is_empty():
		_command_stack.record(_pending_before_snapshot, _snapshot(), _pending_command_label)
		_pending_before_snapshot = {}
		_pending_command_label = ""
		document_revision_changed.emit(_command_stack.revision)
	if debug_enabled or not _refresh_ship_visuals():
		_rebuild_visuals()
	else:
		_update_status_banner()
		_update_ship_bounds_from_visuals()
		_rebuild_dry_dock_if_needed()
		_update_camera_bounds()
	_rebuild_port_indicators()
	_recompute_audit()
	if emit_signal:
		graph_changed.emit()

func _update_camera_transform() -> void:
	if _camera == null:
		return
	_camera.update_camera_transform()

func _fit_camera_to_design() -> void:
	if _camera == null:
		return
	if not _has_ship_bounds and _graph != null and not _graph.nodes.is_empty():
		var minimum := Vector3(INF, INF, INF)
		var maximum := Vector3(-INF, -INF, -INF)
		for node in _graph.nodes:
			var point := SkeletonGraph.array_to_vector(node.get("pos", []))
			minimum = minimum.min(point)
			maximum = maximum.max(point)
		_ship_bounds_min = minimum - Vector3.ONE * 0.35
		_ship_bounds_max = maximum + Vector3.ONE * 0.35
		_has_ship_bounds = true
	_camera.set_bounds(
		_ship_bounds_min,
		_ship_bounds_max,
		_dry_dock_bounds_min,
		_dry_dock_bounds_max,
		_has_dry_dock_bounds
	)
	_camera.fit_to_bounds(dry_dock_enabled and dry_dock_available and _has_dry_dock_bounds and view_mode != VIEW_COMPONENTS)
	_mark_pointer_exposure_dirty()

func focus_view_point(point: Vector3) -> void:
	if _camera == null:
		return
	_camera.target = point
	_camera.update_camera_transform()

func _mouse_binding_action(button_name: String, gesture: String, ctrl: bool, shift: bool, alt: bool) -> String:
	if _bindings_table.is_empty():
		_bindings_table = ShipyardBindingsScript.load_table()
	return ShipyardBindingsScript.action_for_mouse(_bindings_table, button_name, gesture, ctrl, shift, alt)

func _mouse_button_name(button_index: int) -> String:
	match button_index:
		MOUSE_BUTTON_LEFT:
			return "MOUSE_BUTTON_LEFT"
		MOUSE_BUTTON_RIGHT:
			return "MOUSE_BUTTON_RIGHT"
		MOUSE_BUTTON_MIDDLE:
			return "MOUSE_BUTTON_MIDDLE"
		_:
			return ""

func _on_viewport_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_button: InputEventMouseButton = event
		_record_pointer_position(mouse_button.position, true)
		var pan_modifier := mouse_button.shift_pressed or mouse_button.alt_pressed
		if mouse_button.button_index == MOUSE_BUTTON_RIGHT:
			_right_mouse_down = mouse_button.pressed
		if mouse_button.button_index == MOUSE_BUTTON_RIGHT or mouse_button.button_index == MOUSE_BUTTON_MIDDLE:
			var button_name := _mouse_button_name(mouse_button.button_index)
			var action := _mouse_binding_action(button_name, "drag", mouse_button.ctrl_pressed, mouse_button.shift_pressed, mouse_button.alt_pressed)
			if not mouse_button.pressed:
				_dragging_orbit = false
				_dragging_pan = false
				_dragging_roll = false
			elif action == "camera.pan_shift_drag" or action == "camera.pan_alt_left" or pan_modifier:
				_dragging_pan = true
				_dragging_orbit = false
				_dragging_roll = false
			else:
				# MMB drag and RMB drag are both orbit; RMB is the retained
				# alternate CAD orbit and MMB the primary CAD orbit.
				_dragging_orbit = true
				_dragging_pan = false
				_dragging_roll = false
			_last_mouse = mouse_button.position
			_mark_pointer_exposure_dirty()
			_viewport_container.accept_event()
			return
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and pan_modifier:
			_left_pan_active = mouse_button.pressed
			_dragging_pan = mouse_button.pressed
			_last_mouse = mouse_button.position
			_mark_pointer_exposure_dirty()
			_viewport_container.accept_event()
			return
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and not mouse_button.pressed and _left_pan_active:
			_left_pan_active = false
			_dragging_pan = false
			_mark_pointer_exposure_dirty()
			_viewport_container.accept_event()
			return
		if mouse_button.pressed and (mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP or mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_last_mouse = mouse_button.position
			var wheel_step := 1 if mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			var right_held := _right_mouse_down or (mouse_button.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0
			var depth_action := _mouse_binding_action("MOUSE_BUTTON_RIGHT", "wheel", false, false, false)
			var zoom_action := _mouse_binding_action("MOUSE_BUTTON_WHEEL", "wheel", false, false, false)
			if right_held and is_placement_active() and depth_action == "placement.depth_wheel":
				adjust_placement_depth(wheel_step)
			elif zoom_action == "camera.zoom_wheel":
				zoom_camera(float(wheel_step))
			else:
				zoom_camera(float(wheel_step))
			_viewport_container.accept_event()
			return
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and not mouse_button.pressed:
			if _drag_active:
				_update_module_drag(mouse_button.position)
				_finish_module_drag_release()
				_viewport_container.accept_event()
				return
			if _drag_pending:
				_drag_pending = false
				_drag_module_id = ""
				_handle_left_click(mouse_button.position)
				_viewport_container.accept_event()
				return
		if mouse_button.pressed and mouse_button.button_index == MOUSE_BUTTON_LEFT:
			if _try_begin_drag_press(mouse_button.position):
				_viewport_container.accept_event()
				return
			_handle_left_click(mouse_button.position)
			_viewport_container.accept_event()
			return
	elif event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		_record_pointer_position(motion.position, true)
		if _drag_active:
			_update_module_drag(motion.position)
			_last_mouse = motion.position
			_mark_pointer_exposure_dirty()
			_viewport_container.accept_event()
			return
		if _drag_pending and motion.position.distance_to(_drag_press_position) >= _drag_threshold_px():
			_start_module_drag(motion.position)
			_last_mouse = motion.position
			_mark_pointer_exposure_dirty()
			_viewport_container.accept_event()
			return
		if _dragging_orbit:
			orbit_camera(motion.relative.x, motion.relative.y)
		elif _dragging_pan:
			pan_camera(motion.relative.x, motion.relative.y)
		else:
			_update_hover(motion.position)
		_last_mouse = motion.position
		_mark_pointer_exposure_dirty()
		_viewport_container.accept_event()

func _on_viewport_mouse_entered() -> void:
	_pointer_in_viewport = true
	_mark_pointer_exposure_dirty()

func _on_viewport_mouse_exited() -> void:
	_pointer_in_viewport = false
	_mark_pointer_exposure_dirty()

func _record_pointer_position(screen_position: Vector2, in_viewport: bool = true) -> void:
	_pointer_screen = screen_position
	_pointer_in_viewport = in_viewport
	_mark_pointer_exposure_dirty()

func _handle_left_click(screen_position: Vector2) -> void:
	if design == null:
		return
	var hit := hit_test(screen_position)
	if str(hit.get("type", "")) == "audit_marker":
		activate_audit_marker(str(hit.get("finding_id", hit.get("id", ""))))
		return
	if read_only:
		_handle_selection_click(hit)
		return
	match active_tool:
		TOOL_SELECT:
			_handle_selection_click(hit)
		TOOL_DELETE:
			if not hit.is_empty():
				select_object(str(hit.get("type", "")), str(hit.get("id", "")))
				delete_selection()
		TOOL_NODE:
			var candidate := _evaluate_placement_from(snap_screen_position(screen_position), hit)
			commit_placement_candidate(candidate)
		TOOL_EDGE:
			if _edge_start_node.is_empty():
				if not hit.is_empty() and str(hit.get("type", "")) == "node":
					_edge_start_node = str(hit.get("id", ""))
					_emit_placement_feedback("Anchor %s locked. Choose an endpoint joint or a grid position." % _edge_start_node, true)
					update_placement_preview_at_screen(screen_position, hit)
				else:
					var invalid_girder := _evaluate_placement_from(snap_screen_position(screen_position), hit)
					_present_candidate(invalid_girder)
				return
			var candidate := _evaluate_placement_from(snap_screen_position(screen_position), hit)
			commit_placement_candidate(candidate)
		TOOL_PANEL:
			var candidate := _evaluate_placement_from(snap_screen_position(screen_position), hit)
			commit_placement_candidate(candidate)
		TOOL_MODULE:
			var candidate := _evaluate_placement_from(snap_screen_position(screen_position), hit)
			commit_placement_candidate(candidate)
		TOOL_LINK:
			if str(hit.get("type", "")) == "port":
				_handle_link_port_click(hit)
			else:
				_emit_placement_feedback("Choose a highlighted resource port on a module to start or finish a manual link.", false)
		_:
			pass

func _handle_selection_click(hit: Dictionary) -> void:
	if hit.is_empty():
		clear_selection()
		return
	var hit_type := str(hit.get("type", ""))
	var hit_id := str(hit.get("id", ""))
	if hit_type == "port" and selection_type == "panel":
		if str(hit.get("host_type", "")) == "panel" and str(hit.get("host_id", "")) == selection_id:
			clear_selection()
			return
	if hit_type == "panel" and selection_type == "panel" and selection_id == hit_id:
		clear_selection()
		return
	select_object(hit_type, hit_id)

func hit_test(screen_position: Vector2) -> Dictionary:
	if _graph == null or _camera == null:
		return {}
	if view_mode == VIEW_COMPONENTS and (read_only or active_tool == TOOL_SELECT or active_tool == TOOL_DELETE):
		var marker_hit := _hit_test_audit_marker(screen_position)
		if not marker_hit.is_empty():
			return marker_hit
	if active_tool == TOOL_MODULE or active_tool == TOOL_LINK or active_tool == TOOL_SELECT:
		var best_port := _hit_test_ports(screen_position)
		if not best_port.is_empty():
			return best_port
		if active_tool == TOOL_LINK:
			return {}
	if active_tool == TOOL_SELECT or active_tool == TOOL_DELETE:
		var part_hit := _pick_part_at_screen(screen_position)
		if not part_hit.is_empty():
			return part_hit
		return _hit_test_nodes_and_edges(screen_position)
	return _hit_test_placement(screen_position)

func _hit_test_ports(screen_position: Vector2) -> Dictionary:
	var best_port := {}
	var best_port_distance := 16.0 if active_tool == TOOL_MODULE or active_tool == TOOL_LINK else 11.0
	var best_port_id := ""
	var required_port_type := ""
	if active_tool == TOOL_MODULE and not selected_module_type.is_empty():
		var part := PartCatalogScript.get_part(
			"module:%s" % selected_module_type, config, Catalog.components
		)
		required_port_type = _required_port_type_for_part(part)
	for target in _port_targets:
		var marker = target.get("marker", null)
		if marker is MeshInstance3D and not (marker as MeshInstance3D).visible:
			continue
		if active_tool == TOOL_LINK and str(target.get("resource_type", "")).is_empty():
			continue
		if not required_port_type.is_empty() and str(target.get("type", "")) != required_port_type:
			continue
		var projected := _camera.unproject_position(target.get("position", Vector3.ZERO))
		var distance := projected.distance_to(screen_position)
		var target_id := str(target.get("id", ""))
		if distance > best_port_distance:
			continue
		var is_better := best_port.is_empty() or distance < best_port_distance - 0.001
		if not is_better and absf(distance - best_port_distance) <= 0.001 and target_id < best_port_id:
			is_better = true
		if not is_better:
			continue
		best_port_distance = distance
		best_port = target
		best_port_id = target_id
	if best_port.is_empty():
		return {}
	var host_type := str(best_port.get("host_type", ""))
	var host_id := str(best_port.get("host_id", ""))
	return {
		"type": "port",
		"id": str(best_port.get("id", "")),
		"host_type": host_type,
		"host_id": host_id,
		"node_id": host_id if host_type == "node" else "",
		"port_id": str(best_port.get("port_id", "")),
		"port_type": str(best_port.get("type", "")),
		"resource_type": str(best_port.get("resource_type", "")),
		"capacity": float(best_port.get("capacity", 0.0)),
		"face": str(best_port.get("face", "")),
		"normal": best_port.get("normal", Vector3.RIGHT),
		"position": best_port.get("position", Vector3.ZERO)
	}

func _hit_test_nodes_and_edges(screen_position: Vector2) -> Dictionary:
	var best_node := ""
	var best_node_distance := 12.0
	for node in _graph.nodes:
		var world := SkeletonGraph.array_to_vector(node.get("pos", []))
		var projected := _camera.unproject_position(world)
		var distance := projected.distance_to(screen_position)
		if distance <= best_node_distance:
			best_node_distance = distance
			best_node = str(node.get("id", ""))
	if not best_node.is_empty():
		return {"type": "node", "id": best_node}
	var best_edge := ""
	var best_edge_distance := 9.0
	for edge in _graph.edges:
		var first := _graph.get_node(str(edge.get("a", "")))
		var second := _graph.get_node(str(edge.get("b", "")))
		if first.is_empty() or second.is_empty():
			continue
		var first_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(first.get("pos", [])))
		var second_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(second.get("pos", [])))
		var distance := _point_segment_distance(screen_position, first_screen, second_screen)
		if distance <= best_edge_distance:
			best_edge_distance = distance
			best_edge = str(edge.get("id", ""))
	if not best_edge.is_empty():
		return {"type": "edge", "id": best_edge}
	return {}

func _hit_test_placement(screen_position: Vector2) -> Dictionary:
	var best_node := ""
	var best_node_distance := 12.0
	for node in _graph.nodes:
		var world := SkeletonGraph.array_to_vector(node.get("pos", []))
		var projected := _camera.unproject_position(world)
		var distance := projected.distance_to(screen_position)
		if distance <= best_node_distance:
			best_node_distance = distance
			best_node = str(node.get("id", ""))
	if not best_node.is_empty() and active_tool == TOOL_EDGE:
		return {"type": "node", "id": best_node}
	if active_tool == TOOL_MODULE:
		if not best_node.is_empty():
			return {"type": "node", "id": best_node}
	var best_edge := ""
	var best_edge_distance := 9.0
	for edge in _graph.edges:
		var first := _graph.get_node(str(edge.get("a", "")))
		var second := _graph.get_node(str(edge.get("b", "")))
		if first.is_empty() or second.is_empty():
			continue
		var first_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(first.get("pos", [])))
		var second_screen := _camera.unproject_position(SkeletonGraph.array_to_vector(second.get("pos", [])))
		var distance := _point_segment_distance(screen_position, first_screen, second_screen)
		if distance <= best_edge_distance:
			best_edge_distance = distance
			best_edge = str(edge.get("id", ""))
	if not best_edge.is_empty() and (active_tool == TOOL_PANEL or active_tool == TOOL_EDGE or active_tool == TOOL_MODULE):
		return {"type": "edge", "id": best_edge}
	if active_tool == TOOL_PANEL and best_edge.is_empty():
		return {}
	var best_panel := ""
	var best_panel_distance := 12.0
	for raw_panel in _graph.panels:
		var panel: Dictionary = raw_panel
		if _is_part_hidden_from_pick("panel", str(panel.get("id", ""))):
			continue
		var center := _panel_center(panel)
		var distance := _camera.unproject_position(center).distance_to(screen_position)
		if distance <= best_panel_distance:
			best_panel_distance = distance
			best_panel = str(panel.get("id", ""))
	if not best_panel.is_empty():
		return {"type": "panel", "id": best_panel}
	if not best_node.is_empty() and active_tool != TOOL_MODULE:
		return {"type": "node", "id": best_node}
	if not best_edge.is_empty() and active_tool != TOOL_MODULE:
		return {"type": "edge", "id": best_edge}
	var best_module := ""
	var best_module_distance := 14.0
	for raw_module in ModuleMountSystem.resolve_modules(_graph, Catalog.components, config):
		var module: Dictionary = raw_module
		if not bool(module.get("host_valid", false)) or not bool(module.get("component_valid", false)):
			continue
		var module_world: Vector3 = module.get("center", Vector3.ZERO)
		var module_distance := _camera.unproject_position(module_world).distance_to(screen_position)
		if module_distance <= best_module_distance:
			best_module_distance = module_distance
			best_module = str(module.get("id", ""))
	if not best_module.is_empty():
		return {"type": "module", "id": best_module}
	return {}

func _panel_pointer_config() -> Dictionary:
	return config.get("visuals", {}).get("panel", {}).get("pointer_explode", {})

func _can_pointer_explode() -> bool:
	return (
		design != null
		and view_mode != VIEW_COMPONENTS
		and explode_enabled
		and explode_amount > 0.0001
		and _pointer_in_viewport
		and not _dragging_orbit
		and not _dragging_pan
		and not _left_pan_active
		and not silhouette_enabled
		and (active_tool == TOOL_SELECT or active_tool == TOOL_DELETE)
	)

func _mark_pointer_exposure_dirty() -> void:
	_pointer_exposure_dirty = true
	_sync_process_state()

func _reset_panel_exposure_state() -> void:
	_panel_target_weights.clear()
	_panel_target_offsets.clear()
	_panel_exposure_weights.clear()
	_panel_offsets.clear()
	_pointer_in_viewport = false
	_pointer_exposure_dirty = false
	_sync_process_state()

func _has_active_panel_exposure() -> bool:
	return not _panel_target_weights.is_empty() or not _panel_exposure_weights.is_empty() or not _panel_offsets.is_empty()

func _sync_process_state() -> void:
	set_process(not _part_flashes.is_empty() or _pointer_exposure_dirty or _has_active_panel_exposure() or _work_order_pulse_active)

func _rest_shell_probe(screen_position: Vector2) -> Dictionary:
	if _camera == null or _last_visual_result.is_empty():
		return {}
	var ship_holder = _last_visual_result.get("holder", null)
	if not (ship_holder is Node3D) or not is_instance_valid(ship_holder):
		return {}
	var panel_metrics: Dictionary = _last_visual_result.get("panel_metrics", {})
	if panel_metrics.is_empty():
		return {}
	var world_origin := _camera.project_ray_origin(screen_position)
	var world_direction := _camera.project_ray_normal(screen_position)
	if world_direction.length_squared() <= 0.000001:
		return {}
	world_direction = world_direction.normalized()
	var ship_transform: Transform3D = (ship_holder as Node3D).global_transform.affine_inverse()
	var origin := ship_transform * world_origin
	var direction := (ship_transform.basis * world_direction).normalized()
	var panel_ids: Array = panel_metrics.keys()
	panel_ids.sort()
	var best := {}
	var best_distance := INF
	for raw_id in panel_ids:
		var metric: Dictionary = panel_metrics[raw_id]
		if not bool(metric.get("shell", false)):
			continue
		var hit := _raycast_panel_metric(metric, origin, direction)
		if hit.is_empty():
			continue
		var distance := float(hit.get("distance", INF))
		var panel_id := str(raw_id)
		if distance < best_distance - 0.0001 or (absf(distance - best_distance) <= 0.0001 and panel_id < str(best.get("panel_id", panel_id))):
			best_distance = distance
			best = {
				"panel_id": panel_id,
				"distance": distance,
				"point": hit.get("position", origin + direction * distance),
				"metric": metric
			}
	return best

func _raycast_panel_metric(metric: Dictionary, origin: Vector3, direction: Vector3) -> Dictionary:
	var half_extents: Vector3 = metric.get("half_extents", Vector3.ZERO)
	if half_extents.x <= 0.000001 or half_extents.y <= 0.000001 or half_extents.z <= 0.000001:
		return {}
	var metric_basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var inverse := metric_basis.transposed()
	var local_origin := inverse * (origin - center)
	var local_direction := inverse * direction
	var distance := _raycast_aabb_distance(local_origin, local_direction, AABB(-half_extents, half_extents * 2.0))
	if distance < 0.0:
		return {}
	return {"distance": distance, "position": origin + direction * distance}

func _refresh_pointer_exposure_targets() -> void:
	var next_weights := {}
	var next_offsets := {}
	if not _can_pointer_explode():
		_panel_target_weights = next_weights
		_panel_target_offsets = next_offsets
		_sync_process_state()
		return
	var ship_holder = _last_visual_result.get("holder", null)
	if not (ship_holder is Node3D) or not is_instance_valid(ship_holder):
		_panel_target_weights = next_weights
		_panel_target_offsets = next_offsets
		return
	var probe := _rest_shell_probe(_pointer_screen)
	if probe.is_empty():
		_panel_target_weights = next_weights
		_panel_target_offsets = next_offsets
		_sync_process_state()
		return
	var panel_metrics: Dictionary = _last_visual_result.get("panel_metrics", {})
	var hit_panel_id := str(probe.get("panel_id", ""))
	var hit_metric: Dictionary = probe.get("metric", {})
	var hit_basis: Basis = (hit_metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var hit_center: Vector3 = hit_metric.get("center", Vector3.ZERO)
	var hit_half: Vector3 = hit_metric.get("half_extents", Vector3.ZERO)
	var hit_point: Vector3 = probe.get("point", hit_center)
	var hit_offset := hit_basis.transposed() * (hit_point - hit_center)
	var hit_normal: Vector3 = hit_metric.get("normal", hit_basis.z)
	if hit_normal.length_squared() > 0.000001:
		hit_normal = hit_normal.normalized()
	var surface_point := hit_center + hit_basis * Vector3(
		clampf(hit_offset.x, -hit_half.x, hit_half.x),
		clampf(hit_offset.y, -hit_half.y, hit_half.y),
		0.0
	)
	var ship_inverse: Transform3D = (ship_holder as Node3D).global_transform.affine_inverse()
	var camera_back := (ship_inverse.basis * _camera.global_transform.basis.z).normalized()
	var centroid: Vector3 = _last_visual_result.get("centroid", Vector3.ZERO)
	var pointer_config := _panel_pointer_config()
	var radius := maxf(float(pointer_config.get("radius", 1.05)), 0.05)
	var lateral_ratio := maxf(float(pointer_config.get("lateral_ratio", 0.35)), 0.0)
	var panel_ids: Array = panel_metrics.keys()
	panel_ids.sort()
	for raw_id in panel_ids:
		var panel_id := str(raw_id)
		var metric: Dictionary = panel_metrics[raw_id]
		if not bool(metric.get("shell", false)):
			continue
		var metric_basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
		var center: Vector3 = metric.get("center", Vector3.ZERO)
		var half_extents: Vector3 = metric.get("half_extents", Vector3.ZERO)
		var normal: Vector3 = metric.get("normal", metric_basis.z)
		if normal.length_squared() <= 0.000001:
			continue
		normal = normal.normalized()
		if panel_id != hit_panel_id and normal.dot(camera_back) <= 0.02:
			continue
		var local_delta := metric_basis.transposed() * (surface_point - center)
		var planar_x := maxf(absf(local_delta.x) - half_extents.x, 0.0)
		var planar_y := maxf(absf(local_delta.y) - half_extents.y, 0.0)
		var planar_distance := Vector2(planar_x, planar_y).length()
		var proximity := clampf(1.0 - planar_distance / radius, 0.0, 1.0)
		var weight := proximity * proximity * (3.0 - 2.0 * proximity)
		if panel_id == hit_panel_id:
			weight = 1.0
		if weight <= 0.001:
			continue
		var delta := center - surface_point
		var tangent := delta - normal * delta.dot(normal)
		if tangent.length_squared() <= 0.000001:
			var radial := center - centroid
			tangent = radial - normal * radial.dot(normal)
		if tangent.length_squared() <= 0.000001:
			tangent = metric_basis.x
		tangent = tangent.normalized()
		var displacement := (normal + tangent * lateral_ratio) * explode_amount * weight
		next_weights[panel_id] = weight
		next_offsets[panel_id] = displacement
	_panel_target_weights = next_weights
	_panel_target_offsets = next_offsets
	_sync_process_state()

func _update_panel_exposure(delta: float) -> void:
	if delta <= 0.0:
		return
	var ids := {}
	for raw_id in _panel_target_weights.keys():
		ids[str(raw_id)] = true
	for raw_id in _panel_exposure_weights.keys():
		ids[str(raw_id)] = true
	for raw_id in _panel_offsets.keys():
		ids[str(raw_id)] = true
	if ids.is_empty():
		return
	var pointer_config := _panel_pointer_config()
	var response := maxf(float(pointer_config.get("response", 12.0)), 0.1)
	var release := maxf(float(pointer_config.get("release", 8.0)), 0.1)
	for raw_id in ids.keys():
		var panel_id := str(raw_id)
		var target_weight := float(_panel_target_weights.get(panel_id, 0.0))
		var target_offset := Vector3.ZERO
		var raw_target = _panel_target_offsets.get(panel_id, Vector3.ZERO)
		if raw_target is Vector3:
			target_offset = raw_target
		var current_weight := float(_panel_exposure_weights.get(panel_id, 0.0))
		var current_offset := Vector3.ZERO
		var raw_current = _panel_offsets.get(panel_id, Vector3.ZERO)
		if raw_current is Vector3:
			current_offset = raw_current
		var opening := target_weight > current_weight or target_offset.length_squared() > current_offset.length_squared()
		var rate := response if opening else release
		var blend := 1.0 - exp(-rate * delta)
		current_weight = lerpf(current_weight, target_weight, blend)
		current_offset = current_offset.lerp(target_offset, blend)
		if absf(current_weight - target_weight) <= 0.001 and current_offset.distance_squared_to(target_offset) <= 0.000001:
			current_weight = target_weight
			current_offset = target_offset
		if current_weight <= 0.001 and current_offset.length_squared() <= 0.000001:
			_panel_exposure_weights.erase(panel_id)
			_panel_offsets.erase(panel_id)
		else:
			_panel_exposure_weights[panel_id] = current_weight
			_panel_offsets[panel_id] = current_offset
	_apply_panel_offsets_to_visuals()

func _apply_panel_offsets_to_visuals() -> void:
	if _last_visual_result.is_empty():
		return
	ShipVisualBuilderScript.apply_panel_offsets(_last_visual_result, _panel_offsets)

func _opened_shell_weight_at_screen(screen_position: Vector2) -> float:
	if design == null or not explode_enabled or explode_amount <= 0.0001 or _panel_exposure_weights.is_empty():
		return 0.0
	var probe := _rest_shell_probe(screen_position)
	if probe.is_empty():
		return 0.0
	return float(_panel_exposure_weights.get(str(probe.get("panel_id", "")), 0.0))

func _pick_part_at_screen(screen_position: Vector2) -> Dictionary:
	if _camera == null or _graph == null:
		return {}
	var panel_nodes: Dictionary = _last_visual_result.get("panel_nodes", {})
	var module_nodes: Dictionary = _last_visual_result.get("module_nodes", {})
	if panel_nodes.is_empty() and module_nodes.is_empty():
		return _pick_part_center_fallback(screen_position)
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	if direction.length_squared() <= 0.000001:
		return {}
	direction = direction.normalized()
	var components_mode := view_mode == VIEW_COMPONENTS
	var panel_hits := _raycast_part_holders(panel_nodes, origin, direction)
	var module_hits := _raycast_part_holders(module_nodes, origin, direction, components_mode)
	var shell_ids := _shell_panel_ids()
	var has_shell := not shell_ids.is_empty() and not components_mode and shell_mode != SHELL_HIDDEN
	var pointer_config := _panel_pointer_config()
	var pick_min_weight := clampf(float(pointer_config.get("pick_min_weight", 0.65)), 0.0, 1.0)
	var shell_open_for_pick := has_shell and _opened_shell_weight_at_screen(screen_position) >= pick_min_weight
	var resolved_map := _resolved_module_map()
	var rules: Dictionary = config.get("exposure_rules", {})
	var best_kind := ""
	var best_id := ""
	var best_distance := INF
	for raw_module_id in module_hits.keys():
		var module_id := str(raw_module_id)
		if _is_part_hidden_from_pick("module", module_id):
			continue
		if has_shell and not shell_open_for_pick:
			var exposure := _exposure_for_module_entry(resolved_map.get(module_id, {}), rules)
			if exposure == "internal" or exposure == "armor":
				continue
		var distance := float((module_hits[raw_module_id] as Dictionary).get("distance", INF))
		if distance < best_distance - 0.0001 or (absf(distance - best_distance) <= 0.0001 and module_id < best_id):
			best_distance = distance
			best_kind = "module"
			best_id = module_id
	for raw_panel_id in panel_hits.keys():
		var panel_id := str(raw_panel_id)
		if _is_part_hidden_from_pick("panel", panel_id):
			continue
		if has_shell and not shell_ids.has(panel_id) and not shell_open_for_pick:
			continue
		var distance := float((panel_hits[raw_panel_id] as Dictionary).get("distance", INF))
		if distance < best_distance - 0.0001:
			best_distance = distance
			best_kind = "panel"
			best_id = panel_id
	if best_kind.is_empty() or best_id.is_empty():
		return {}
	return {"type": best_kind, "id": best_id}

func _pick_part_center_fallback(screen_position: Vector2) -> Dictionary:
	if view_mode == VIEW_COMPONENTS:
		return _projected_module_hit(screen_position, true)
	var pointer_config := _panel_pointer_config()
	var pick_min_weight := clampf(float(pointer_config.get("pick_min_weight", 0.65)), 0.0, 1.0)
	if _opened_shell_weight_at_screen(screen_position) >= pick_min_weight:
		var open_module := _projected_module_hit(screen_position)
		if not open_module.is_empty():
			return open_module
	var best_panel := ""
	var best_panel_distance := 12.0
	for raw_panel in _graph.panels:
		var panel: Dictionary = raw_panel
		var center := _panel_center(panel)
		var distance := _camera.unproject_position(center).distance_to(screen_position)
		if distance <= best_panel_distance:
			best_panel_distance = distance
			best_panel = str(panel.get("id", ""))
	if not best_panel.is_empty():
		return {"type": "panel", "id": best_panel}
	return _projected_module_hit(screen_position)

func _projected_module_hit(screen_position: Vector2, internal_only: bool = false) -> Dictionary:
	var best_module := ""
	var best_module_distance := 14.0
	var rules: Dictionary = config.get("exposure_rules", {})
	for raw_module in ModuleMountSystem.resolve_modules(_graph, Catalog.components, config):
		var module: Dictionary = raw_module
		if not bool(module.get("host_valid", false)) or not bool(module.get("component_valid", false)):
			continue
		if _is_part_hidden_from_pick("module", str(module.get("id", ""))):
			continue
		if internal_only and _exposure_for_module_entry(module, rules) != "internal":
			continue
		var module_world: Vector3 = module.get("center", Vector3.ZERO)
		var module_distance := _camera.unproject_position(module_world).distance_to(screen_position)
		if module_distance <= best_module_distance:
			best_module_distance = module_distance
			best_module = str(module.get("id", ""))
	if best_module.is_empty():
		return {}
	return {"type": "module", "id": best_module}

func _raycast_part_holders(holders: Dictionary, origin: Vector3, direction: Vector3, skip_ghost: bool = false) -> Dictionary:
	var hits := {}
	for raw_id in holders.keys():
		var holder = holders[raw_id]
		if not (holder is Node3D) or not is_instance_valid(holder):
			continue
		var holder_node: Node3D = holder
		if bool(holder_node.get_meta("part_hidden", false)) or not holder_node.visible:
			continue
		# Cutaway ghosted parts stay pickable; only components interior ghosts skip.
		if skip_ghost and bool(holder_node.get_meta("interior_ghost", false)) and not bool(holder_node.get_meta("cutaway_ghost", false)):
			continue
		var hit := _raycast_holder_meshes(holder_node, origin, direction)
		if hit.is_empty():
			continue
		var id := str(raw_id)
		var meta_id := str(holder_node.get_meta("panel_id", ""))
		if not meta_id.is_empty():
			id = meta_id
		if not hits.has(id) or float(hit.get("distance", INF)) < float((hits[id] as Dictionary).get("distance", INF)):
			hits[id] = hit
	return hits

func _raycast_holder_meshes(holder: Node3D, origin: Vector3, direction: Vector3) -> Dictionary:
	var best := {}
	_raycast_holder_mesh_recursive(holder, origin, direction, best)
	return best

func _raycast_holder_mesh_recursive(node: Node, origin: Vector3, direction: Vector3, best: Dictionary) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var hit := _raycast_mesh_instance(child as MeshInstance3D, origin, direction)
			if not hit.is_empty() and (best.is_empty() or float(hit.get("distance", INF)) < float(best.get("distance", INF))):
				best.clear()
				best.merge(hit)
		elif child is Node3D:
			_raycast_holder_mesh_recursive(child, origin, direction, best)

func _raycast_mesh_instance(mesh_instance: MeshInstance3D, origin: Vector3, direction: Vector3) -> Dictionary:
	if mesh_instance == null or not is_instance_valid(mesh_instance) or mesh_instance.mesh == null:
		return {}
	var bounds: AABB = mesh_instance.mesh.get_aabb()
	if bounds.size.x <= 0.000001 or bounds.size.y <= 0.000001 or bounds.size.z <= 0.000001:
		return {}
	var inverse := mesh_instance.global_transform.affine_inverse()
	var local_origin := inverse * origin
	var local_direction := inverse.basis * direction
	var distance := _raycast_aabb_distance(local_origin, local_direction, bounds)
	if distance < 0.0:
		return {}
	return {"distance": distance, "position": origin + direction * distance}

func _raycast_aabb_distance(local_origin: Vector3, local_direction: Vector3, bounds: AABB) -> float:
	var t_min := 0.0
	var t_max := INF
	for axis in range(3):
		var origin_value := local_origin[axis]
		var direction_value := local_direction[axis]
		var minimum := bounds.position[axis]
		var maximum := bounds.end[axis]
		if absf(direction_value) <= 0.000001:
			if origin_value < minimum or origin_value > maximum:
				return -1.0
			continue
		var first := (minimum - origin_value) / direction_value
		var second := (maximum - origin_value) / direction_value
		var near_value := minf(first, second)
		var far_value := maxf(first, second)
		if near_value > t_min:
			t_min = near_value
		t_max = minf(t_max, far_value)
		if t_min > t_max:
			return -1.0
	if t_max < 0.0 or t_min > t_max:
		return -1.0
	return maxf(t_min, 0.0)

func _shell_panel_ids() -> Dictionary:
	var result := {}
	var panel_nodes: Dictionary = _last_visual_result.get("panel_nodes", {})
	if not panel_nodes.is_empty():
		for raw_id in panel_nodes.keys():
			var holder = panel_nodes[raw_id]
			if holder is Node3D and bool((holder as Node3D).get_meta("shell", false)):
				result[str(raw_id)] = true
		return result
	if _graph != null:
		for raw_panel in _graph.panels:
			if raw_panel is Dictionary and bool((raw_panel as Dictionary).get("shell", false)):
				result[str((raw_panel as Dictionary).get("id", ""))] = true
	return result

func _resolved_module_map() -> Dictionary:
	var result := {}
	for raw_entry in ModuleMountSystem.resolve_modules(_graph, Catalog.components, config):
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		if not bool(entry.get("host_valid", false)) or not bool(entry.get("component_valid", false)):
			continue
		result[str(entry.get("id", ""))] = entry
	return result

func _exposure_for_module_entry(entry: Dictionary, rules: Dictionary) -> String:
	if entry.is_empty():
		return ""
	var exposure := str(entry.get("exposure", "")).to_lower()
	if not exposure.is_empty():
		return exposure
	var component_id := str(entry.get("type", ""))
	var category := str(entry.get("category", ""))
	if category.is_empty():
		category = str(Catalog.get_component(component_id).get("category", ""))
	if _text_array_contains(rules.get("armor_categories", []), category):
		return "armor"
	if _text_array_contains(rules.get("external_components", []), component_id):
		return "external"
	if _text_array_contains(rules.get("through_hull_components", []), component_id) or _text_array_contains(rules.get("through_hull_categories", []), category):
		return "through_hull"
	if _text_array_contains(rules.get("internal_components", []), component_id) or _text_array_contains(rules.get("internal_categories", []), category):
		return "internal"
	return ""

func _text_array_contains(raw_values, needle: String) -> bool:
	if needle.is_empty() or not (raw_values is Array):
		return false
	for raw_value in raw_values:
		if str(raw_value) == needle:
			return true
	return false

func _update_hover(screen_position: Vector2) -> void:
	_record_pointer_position(screen_position, true)
	var hit := hit_test(screen_position)
	var next_text := ""
	var next_type := ""
	var next_id := ""
	if not hit.is_empty():
		next_type = str(hit.get("type", ""))
		next_id = str(hit.get("id", ""))
	match next_type:
		"audit_marker":
			var marker_entry: Dictionary = hit.get("entry", {}) if hit.get("entry", {}) is Dictionary else {}
			next_text = "AUDIT %s | %s | %s" % [
				str(hit.get("rule", "finding")).replace("_", " ").to_upper(),
				str(marker_entry.get("object_id", "")),
				str(marker_entry.get("message", marker_entry.get("title", "")))
			]
		"port":
			var capacity_text := ""
			if float(hit.get("capacity", 0.0)) > 0.0:
				capacity_text = " | capacity %.0f" % float(hit.get("capacity", 0.0))
			next_text = "PORT %s [%s]%s | host %s %s | face %s" % [
				str(hit.get("port_id", "")),
				str(hit.get("port_type", "")),
				capacity_text,
				str(hit.get("host_type", "")),
				str(hit.get("host_id", "")),
				str(hit.get("face", ""))
			]
		"edge":
			next_text = get_hover_text_for_edge(next_id)
		"node":
			var node := _graph.get_node(next_id)
			var pos := SkeletonGraph.array_to_vector(node.get("pos", []))
			next_text = "NODE %s | (%.2f, %.2f, %.2f)" % [next_id, pos.x, pos.y, pos.z]
		"panel":
			next_text = _hover_text_for_panel(next_id)
		"module":
			next_text = _hover_text_for_module(next_id)
	if next_text != hover_text:
		hover_text = next_text
		hover_changed.emit(hover_text)
	var hover_target_changed := next_type != hover_type or next_id != hover_id
	if next_type != hover_type or next_id != hover_id:
		hover_type = next_type
		hover_id = next_id
	if hover_target_changed and not next_type.is_empty():
		UiSfx.play_hover()
	_sync_port_indicator_visibility()
	if hover_target_changed and design != null and not _refresh_ship_visuals():
		_rebuild_visuals()
	if _is_placement_tool(active_tool) and not read_only:
		update_placement_preview_at_screen(screen_position, hit)
	else:
		_clear_placement_preview()

func _hover_text_for_panel(panel_id: String) -> String:
	for panel in _graph.panels:
		if str(panel.get("id", "")) != panel_id:
			continue
		return "PANEL %s | %s | face %s | thickness %.2f" % [
			panel_id, str(panel.get("material", "")), str(panel.get("face", "")), float(panel.get("thickness", 0.0))]
	return ""

func _hover_text_for_module(module_id: String) -> String:
	for module in _graph.modules:
		if str(module.get("id", "")) != module_id:
			continue
		var component: Dictionary = Catalog.get_component(str(module.get("type", "")))
		return "MODULE %s | %s | %s" % [
			module_id, str(component.get("name", module.get("type", ""))), str(component.get("category", ""))]
	return ""

func _point_segment_distance(point: Vector2, first: Vector2, second: Vector2) -> float:
	var segment := second - first
	var length_squared := segment.length_squared()
	if length_squared <= 0.000001:
		return point.distance_to(first)
	var t := clampf((point - first).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(first + segment * t)

func _update_status_banner() -> void:
	if _status_banner == null:
		return
	var suffix := ""
	if not _edge_start_node.is_empty():
		suffix = " | edge start: %s" % _edge_start_node
	if not _relocating_module_id.is_empty():
		suffix = " | RELOCATE %s" % _relocating_module_id
	if read_only:
		suffix = " | READ-ONLY PREVIEW"
	var depth_axis := "Z"
	match work_plane:
		WORK_PLANE_FLOOR:
			depth_axis = "Y"
		WORK_PLANE_SIDE:
			depth_axis = "X"
	_status_banner.text = "%s | %s | depth %s %.2f | grid %.2f%s" % [
		str(TOOL_LABELS.get(active_tool, active_tool)),
		str(WORK_PLANE_LABELS.get(work_plane, work_plane)),
		depth_axis, depth_offset, grid_unit, suffix]

func _rebuild_visuals() -> void:
	if _visual_root == null:
		return
	_clear_part_flashes()
	_clear_work_order_pulse_restore()
	_clear_subsystem_highlight()
	_clear_children(_grid_root)
	_clear_children(_visual_root)
	_clear_children(_debug_root)
	_layer_mesh_cache.clear()
	_layer_original_materials.clear()
	_last_debug_counts = {
		"grid_lines": 0,
		"node_ids": 0,
		"edge_ids": 0,
		"panel_normals": 0,
		"thrust_arrows": 0,
		"stress_edges": 0
	}
	_update_status_banner()
	if _graph == null:
		return
	_build_grid()
	if _grid_root != null:
		_grid_root.visible = grid_visible
	var edge_results: Dictionary = _edge_result_map()
	_build_ship_visuals(edge_results)
	if debug_enabled:
		_build_debug_overlay(edge_results)
	_update_ship_bounds_from_visuals()
	_rebuild_dry_dock_if_needed()
	_update_camera_bounds()
	_apply_interior_presentation()
	_apply_panel_offsets_to_visuals()
	_apply_subsystem_highlight(get_hovered_subsystem())
	_rebuild_audit_markers()
	_apply_work_order_pulse()

func _refresh_work_plane_visuals() -> void:
	if debug_enabled:
		_rebuild_visuals()
		return
	if _grid_root == null:
		return
	_clear_children(_grid_root)
	_build_grid()
	_update_status_banner()

func _update_ship_bounds_from_visuals() -> void:
	_dry_dock_geometry.clear()
	var bounds_min := Vector3(INF, INF, INF)
	var bounds_max := Vector3(-INF, -INF, -INF)
	var found := false
	var visual_root = _last_visual_result.get("root", null)
	if visual_root is Node3D:
		for raw_child in (visual_root as Node3D).find_children("*", "MeshInstance3D", true, false):
			var mesh_instance := raw_child as MeshInstance3D
			if mesh_instance == null or mesh_instance.mesh == null:
				continue
			var local_aabb := mesh_instance.get_aabb()
			var mesh_transform := mesh_instance.global_transform
			for x in [local_aabb.position.x, local_aabb.end.x]:
				for y in [local_aabb.position.y, local_aabb.end.y]:
					for z in [local_aabb.position.z, local_aabb.end.z]:
						var point: Vector3 = mesh_transform * Vector3(x, y, z)
						bounds_min = bounds_min.min(point)
						bounds_max = bounds_max.max(point)
						found = true
	if not found and _graph != null and not _graph.nodes.is_empty():
		var joint_radius: float = maxf(float(config.get("visuals", {}).get("node_joint", {}).get("radius", 0.15)), 0.1)
		for node in _graph.nodes:
			var point := SkeletonGraph.array_to_vector(node.get("pos", []))
			bounds_min = bounds_min.min(point - Vector3.ONE * joint_radius)
			bounds_max = bounds_max.max(point + Vector3.ONE * joint_radius)
			found = true
	if not found:
		bounds_min = Vector3(-1.0, -1.0, -0.5)
		bounds_max = Vector3(1.0, 1.0, 0.5)
	_ship_bounds_min = bounds_min
	_ship_bounds_max = bounds_max
	_has_ship_bounds = true
	_extract_dry_dock_geometry()

func _extract_dry_dock_geometry() -> void:
	var mappings := [
		["node_nodes", true, "node"],
		["edge_nodes", true, "edge"],
		["panel_nodes", true, "panel"],
		["module_nodes", false, "module"]
	]
	for mapping in mappings:
		var holders: Dictionary = _last_visual_result.get(str(mapping[0]), {})
		var holder_ids := holders.keys()
		holder_ids.sort()
		for holder_id in holder_ids:
			var box := _holder_world_aabb(holders[holder_id])
			if box.size.length_squared() <= 0.000001:
				continue
			_dry_dock_geometry.append({
				"aabb": box,
				"structural": bool(mapping[1]),
				"kind": str(mapping[2])
			})

func _holder_world_aabb(holder: Variant) -> AABB:
	if not (holder is Node3D) or not is_instance_valid(holder):
		return AABB()
	var holder_node := holder as Node3D
	var meshes: Array = []
	if holder_node is MeshInstance3D:
		meshes.append(holder_node)
	for raw_child in holder_node.find_children("*", "MeshInstance3D", true, false):
		meshes.append(raw_child)
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var found := false
	for raw_mesh in meshes:
		var mesh_instance := raw_mesh as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var local_aabb := mesh_instance.get_aabb()
		var mesh_transform := mesh_instance.global_transform
		for x in [local_aabb.position.x, local_aabb.end.x]:
			for y in [local_aabb.position.y, local_aabb.end.y]:
				for z in [local_aabb.position.z, local_aabb.end.z]:
					var point: Vector3 = mesh_transform * Vector3(x, y, z)
					minimum = minimum.min(point)
					maximum = maximum.max(point)
					found = true
	return AABB(minimum, maximum - minimum) if found else AABB()

func _rebuild_dry_dock_if_needed() -> void:
	if not dry_dock_available:
		_has_dry_dock_bounds = false
		if _dry_dock_host != null:
			_dry_dock_host.visible = false
		return
	if _dry_dock_host == null or _dry_dock_instance == null or not _has_ship_bounds:
		return
	var extraction: Dictionary = {}
	if design != null:
		extraction = DryDockBuilderScript.extract_ship_bounds(design, config)
	var ship_min := _ship_bounds_min
	var ship_max := _ship_bounds_max
	if not extraction.is_empty():
		ship_min = ship_min.min(extraction.get("min", ship_min))
		ship_max = ship_max.max(extraction.get("max", ship_max))
	var ship_aabb := AABB(ship_min, ship_max - ship_min)
	var bounds_input: Dictionary = extraction.duplicate(true)
	bounds_input["bounds"] = ship_aabb
	bounds_input["min"] = ship_min
	bounds_input["max"] = ship_max
	bounds_input["center"] = (ship_min + ship_max) * 0.5
	bounds_input["extents"] = ship_max - ship_min
	if not _dry_dock_geometry.is_empty():
		bounds_input["geometry"] = _dry_dock_geometry.duplicate(true)
	_dry_dock_bounds_input = bounds_input
	_refresh_dry_dock_plan(false)

func _refresh_dry_dock_plan(immediate: bool = false) -> void:
	if not dry_dock_available:
		return
	if _dry_dock_instance == null or _dry_dock_bounds_input.is_empty():
		return
	var work_context := {"active": _dry_dock_work_active, "point": _dry_dock_work_point}
	var plan: Dictionary = DryDockBuilderScript.solve_fixtures(_dry_dock_bounds_input, {}, work_context)
	var signature := str(plan.get("signature", ""))
	if immediate or signature != _dry_dock_plan_signature:
		_dry_dock_plan_signature = signature
		_dry_dock_instance.apply_plan(plan, immediate)
	_dry_dock_result = plan
	var rig_bounds: AABB = DryDockBuilderScript.get_rig_bounds()
	_dry_dock_result["rig_bounds"] = rig_bounds
	_dry_dock_result["dock_bounds"] = rig_bounds
	_dry_dock_result["fixed_rig_bounds"] = rig_bounds
	_dry_dock_bounds_min = rig_bounds.position
	_dry_dock_bounds_max = rig_bounds.position + rig_bounds.size
	_has_dry_dock_bounds = true
	_dry_dock_host.visible = dry_dock_enabled

func _is_placement_tool(tool: String) -> bool:
	return tool == TOOL_NODE or tool == TOOL_EDGE or tool == TOOL_PANEL or tool == TOOL_MODULE

func update_placement_preview_at_screen(screen_position: Vector2, hit: Dictionary = {}) -> Dictionary:
	if read_only or design == null or _graph == null or _camera == null or not _is_placement_tool(active_tool):
		_clear_placement_preview()
		return get_placement_preview_state()
	var resolved_hit := hit if not hit.is_empty() else hit_test(screen_position)
	return _update_placement_preview_from(snap_screen_position(screen_position), resolved_hit)

func preview_at_world_position(world_point: Vector3, hit: Dictionary = {}) -> Dictionary:
	if read_only or design == null or _graph == null or not _is_placement_tool(active_tool):
		_clear_placement_preview()
		return get_placement_preview_state()
	return _update_placement_preview_from(world_point, hit)

func _commit_module_relocation(candidate: PlacementCandidate) -> PlacementResult:
	var module_id := _relocating_module_id
	_clear_stress_tint()
	_clear_drag_session(false)
	var result := PlacementResult.new()
	if not bool(candidate.valid):
		result.add_reason("TARGET_REQUIRED", candidate.message())
		result.message = candidate.message()
		_present_placement_result(result)
		return result
	var module_index := -1
	for index in range(_graph.modules.size()):
		if str(_graph.modules[index].get("id", "")) == module_id:
			module_index = index
			break
	if module_index < 0:
		_relocating_module_id = ""
		result.add_reason("TARGET_MISSING", "The module being relocated no longer exists.")
		result.message = "The module being relocated no longer exists."
		_present_placement_result(result)
		return result
	var before := _snapshot()
	var module: Dictionary = _graph.modules[module_index]
	_apply_relocation_parameters(module, candidate.parameters)
	var kept_links: Array[Dictionary] = []
	for raw_link in _graph.links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		if str(link.get("from_part", "")) == module_id or str(link.get("to_part", "")) == module_id:
			continue
		kept_links.append(link)
	_graph.links = kept_links
	var created_links: Array[Dictionary] = ResourceNetworkScript.auto_route_missing(_graph, Catalog.components, config)
	_relocating_module_id = ""
	active_tool = TOOL_SELECT
	_set_placement_candidate(null)
	_edge_start_node = ""
	_clear_placement_preview()
	_graph.sort_graph()
	_graph.apply_to_design(design)
	_command_stack.record(before, _snapshot(), "Relocate module")
	document_revision_changed.emit(_command_stack.revision)
	selection_type = "module"
	selection_id = module_id
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)
	UiSfx.play_place("medium")
	_flash_holders(_holders_for_ids([module_id]), [module_id], PaletteData.color("ui.accent.bright"), 1.35, PART_FLASH_DURATION)
	var created_link_ids: Array[String] = []
	for raw_link in created_links:
		if raw_link is Dictionary:
			var link_id := str((raw_link as Dictionary).get("id", ""))
			if not link_id.is_empty() and not created_link_ids.has(link_id):
				created_link_ids.append(link_id)
	if not created_link_ids.is_empty():
		UiSfx.play_connect()
		_last_connect_flash_ids = created_link_ids.duplicate()
		_flash_holders(_holders_for_ids(created_link_ids), created_link_ids, PaletteData.color("ui.good"), 1.15, PART_FLASH_DURATION)
		_last_flash_ids = [module_id]
	result.ok = true
	result.message = "Relocated module %s; links re-routed (%d created)." % [module_id, created_links.size()]
	result.operation = {"type": "relocate_module", "module_id": module_id, "changed_ids": [module_id], "created_links": created_link_ids.duplicate()}
	result.changed_ids = [module_id]
	_last_placement_result = result.to_dict()
	_emit_placement_feedback(result.message, true)
	return result

func _evaluate_placement_from(world_point: Vector3, hit: Dictionary) -> PlacementCandidate:
	if design == null or _graph == null or not _is_placement_tool(active_tool):
		return null
	var snapped := _snap_to_grid(_constrain_to_work_plane(world_point))
	var hit_type := str(hit.get("type", ""))
	var hit_id := str(hit.get("id", ""))
	var part: PartDefinition = null
	var context: Dictionary = {}
	match active_tool:
		TOOL_NODE:
			part = PartCatalogScript.make_node_definition(config)
			context = {
				"action": "add_node",
				"position": snapped,
				"orientation": _orientation_for_work_plane()
			}
		TOOL_EDGE:
			part = PartCatalogScript.get_part("girder:%s" % selected_girder_type, config, Catalog.components)
			var end_node_id := hit_id if hit_type == "node" else ""
			context = {
				"action": "add_edge",
				"anchor_id": _edge_start_node,
				"end_node_id": end_node_id,
				"position": snapped,
				"material_id": selected_material,
				"girder_type": selected_girder_type
			}
		TOOL_PANEL:
			part = PartCatalogScript.get_part("panel:%s" % selected_panel_material, config, Catalog.components)
			context = {
				"action": "add_panel",
				"edge_id": hit_id if hit_type == "edge" else "",
				"face": selected_panel_face,
				"material_id": selected_panel_material,
				"thickness": selected_panel_thickness
			}
		TOOL_MODULE:
			part = PartCatalogScript.get_part("module:%s" % selected_module_type, config, Catalog.components)
			var host_type := "node"
			var host_id := ""
			var node_id := ""
			var face := selected_mount_normal
			var host_port_id := ""
			if hit_type == "port":
				host_type = str(hit.get("host_type", "node"))
				host_id = str(hit.get("host_id", ""))
				node_id = host_id if host_type == "node" else ""
				host_port_id = str(hit.get("port_id", ""))
				face = str(hit.get("face", face))
			elif hit_type == "node" or hit_type == "edge" or hit_type == "panel" or hit_type == "module":
				host_type = hit_type
				host_id = hit_id
				node_id = host_id if host_type == "node" else ""
			if host_port_id.is_empty() and not host_id.is_empty() and part != null:
				var required_port := _required_port_type_for_part(part)
				var chosen := _best_host_port_for_face(host_type, host_id, required_port, face)
				if not chosen.is_empty():
					host_port_id = str(chosen.get("id", ""))
					face = SkeletonGraph.normal_to_face(chosen.get("normal_vector", SkeletonGraph.face_normal(face)))
			context = {
				"action": "add_module",
				"node_id": node_id,
				"host_type": host_type,
				"host_id": host_id,
				"host_port": host_port_id,
				"component_id": selected_module_type,
				"normal": face
			}
		_:
			return null
	return PlacementRuleEngineScript.evaluate(_placement_source(), part, context, config, Catalog.components)

func _required_port_type_for_part(part: PartDefinition) -> String:
	if part == null:
		return ""
	var mount_type := str(part.mount_type)
	if mount_type.is_empty():
		mount_type = "structural"
	var compatibility = config.get("port_compatibility", {}).get(mount_type, [])
	if compatibility is Array and not (compatibility as Array).is_empty():
		return str((compatibility as Array)[0])
	return mount_type

func _best_host_port_for_face(host_type: String, host_id: String, required_port_type: String, preferred_face: String) -> Dictionary:
	if host_type.is_empty() or host_id.is_empty() or required_port_type.is_empty():
		return {}
	var preferred_normal := SkeletonGraph.face_normal(SkeletonGraph.canonical_face_name(preferred_face))
	var best: Dictionary = {}
	var best_dot := 0.5
	var fallback: Dictionary = {}
	for port in ModuleMountSystem.host_ports(_graph, host_type, host_id, Catalog.components, config):
		if str(port.get("type", "")) != required_port_type:
			continue
		var port_id := str(port.get("id", ""))
		if fallback.is_empty() and port_id != "a" and port_id != "b":
			fallback = port
		var normal: Vector3 = port.get("normal_vector", Vector3.ZERO)
		if normal.length_squared() <= 0.000001 or preferred_normal.length_squared() <= 0.000001:
			continue
		var facing := normal.normalized().dot(preferred_normal.normalized())
		if facing > best_dot + 0.0001 or (absf(facing - best_dot) <= 0.0001 and not best.is_empty() and port_id < str(best.get("id", ""))):
			best_dot = facing
			best = port
	if not best.is_empty():
		return best
	if not fallback.is_empty():
		return fallback
	for port in ModuleMountSystem.host_ports(_graph, host_type, host_id, Catalog.components, config):
		if str(port.get("type", "")) == required_port_type:
			return port
	return {}

func _update_placement_preview_from(world_point: Vector3, hit: Dictionary) -> Dictionary:
	if design == null or _graph == null or not _is_placement_tool(active_tool):
		_clear_placement_preview()
		return get_placement_preview_state()
	var snapped := _snap_to_grid(_constrain_to_work_plane(world_point))
	var candidate := _evaluate_placement_from(snapped, hit)
	if candidate == null:
		_clear_placement_preview()
		return get_placement_preview_state()
	_set_placement_candidate(candidate)
	var validity := "valid"
	if not candidate.valid:
		validity = "invalid"
	elif not candidate.reasons.is_empty():
		validity = "warning"
	var color := _placement_color_for(validity)
	_placement_preview_material.albedo_color = PaletteData.with_alpha(color, _placement_ghost_alpha)
	var snap_position: Vector3 = snapped
	if candidate.valid:
		snap_position = candidate.target.get("position", candidate.transform.origin)
	elif candidate.target.has("position"):
		snap_position = candidate.target.get("position", snapped)
	var display_candidate := _display_preview_candidate(candidate, snapped)
	var has_part_preview := _apply_placement_preview_visuals(display_candidate, color, snap_position)
	var was_active := _dry_dock_work_active
	var previous_position := _dry_dock_work_point
	_placement_preview_state = {
		"visible": true,
		"tool": active_tool,
		"position": snap_position,
		"validity": validity,
		"valid": candidate.valid,
		"color": color,
		"target_type": str(candidate.target.get("type", "")),
		"target_id": str(candidate.target.get("id", candidate.target.get("node_id", ""))),
		"snap_dots": _placement_preview_dots.size(),
		"part_id": candidate.part_id,
		"action": candidate.action,
		"message": candidate.message(),
		"reasons": candidate.blocking_codes(),
		"has_part_preview": has_part_preview
	}
	_dry_dock_work_active = dry_dock_available
	_dry_dock_work_point = snap_position
	if dry_dock_available and (not was_active or not previous_position.is_equal_approx(snap_position)):
		_refresh_dry_dock_plan(false)
	var feedback_message := _contextual_instruction() if candidate.valid else candidate.message()
	if feedback_message != _last_preview_feedback:
		_emit_placement_feedback(feedback_message, candidate.valid)
	return _placement_preview_state.duplicate(true)

func _display_preview_candidate(candidate: PlacementCandidate, snapped: Vector3) -> PlacementCandidate:
	var display := PlacementCandidate.new()
	display.part = candidate.part
	display.part_id = candidate.part_id
	display.action = candidate.action
	display.target = candidate.target.duplicate(true)
	display.transform = candidate.transform
	display.occupied_ids = candidate.occupied_ids.duplicate()
	display.valid = candidate.valid
	display.reasons = candidate.reasons.duplicate(true)
	display.parameters = candidate.parameters.duplicate(true)
	display.context = candidate.context.duplicate(true)
	display.preview = candidate.preview.duplicate(true)
	if display.part == null:
		return display
	if not display.preview.is_empty():
		return display
	var origin := snapped
	if display.part.placement_behavior == PartDefinition.PLACEMENT_MODULE and display.target.has("position"):
		origin = display.target.get("position", snapped)
	match display.part.placement_behavior:
		PartDefinition.PLACEMENT_NODE:
			display.preview = {"kind": "node", "position": origin}
			display.transform = Transform3D(Basis.IDENTITY, origin)
			display.target["position"] = origin
		PartDefinition.PLACEMENT_GIRDER:
			var girder_a := origin
			var girder_b := origin + Vector3(grid_unit, 0.0, 0.0)
			var anchor_id := str(candidate.context.get("anchor_id", ""))
			var preview_material := str(candidate.context.get("material_id", selected_material))
			var preview_girder := str(display.part.girder_type) if not display.part.girder_type.is_empty() else selected_girder_type
			if not anchor_id.is_empty() and _graph.has_node(anchor_id):
				girder_a = SkeletonGraph.array_to_vector(_graph.get_node(anchor_id).get("pos", []))
				girder_b = snapped
				if girder_a.distance_to(girder_b) <= 0.01:
					girder_b = girder_a + Vector3(0.0, grid_unit, 0.0)
			display.preview = {
				"kind": "girder",
				"a": girder_a,
				"b": girder_b,
				"girder_type": preview_girder,
				"material_id": preview_material
			}
			display.transform = ShipVisualBuilderScript.segment_transform(girder_a, girder_b)
		PartDefinition.PLACEMENT_PANEL:
			var half_span := maxf(grid_unit * 1.5, 0.4)
			var panel_a := origin - Vector3(half_span, 0.0, 0.0)
			var panel_b := origin + Vector3(half_span, 0.0, 0.0)
			var edge_id := str(candidate.context.get("edge_id", ""))
			if not edge_id.is_empty() and _graph.has_edge(edge_id):
				var edge := _graph.get_edge(edge_id)
				var first := _graph.get_node(str(edge.get("a", "")))
				var second := _graph.get_node(str(edge.get("b", "")))
				if not first.is_empty() and not second.is_empty():
					panel_a = SkeletonGraph.array_to_vector(first.get("pos", []))
					panel_b = SkeletonGraph.array_to_vector(second.get("pos", []))
			var preview_face := SkeletonGraph.canonical_face_name(str(candidate.context.get("face", selected_panel_face)))
			if preview_face.is_empty():
				preview_face = selected_panel_face
			var preview_material := str(display.part.material_id) if not display.part.material_id.is_empty() else str(candidate.context.get("material_id", selected_panel_material))
			var preview_thickness := float(candidate.context.get("thickness", display.part.parameters.get("default_thickness", selected_panel_thickness)))
			display.preview = {
				"kind": "panel",
				"a": panel_a,
				"b": panel_b,
				"face": preview_face,
				"material_id": preview_material,
				"thickness": preview_thickness
			}
		PartDefinition.PLACEMENT_MODULE:
			var normal_face := SkeletonGraph.canonical_face_name(str(candidate.context.get("normal", selected_mount_normal)))
			if normal_face.is_empty():
				normal_face = selected_mount_normal
			var normal := SkeletonGraph.face_normal(normal_face)
			if normal.length_squared() <= 0.000001:
				normal = Vector3.RIGHT
			var preview_component := str(display.part.component_id) if not display.part.component_id.is_empty() else str(candidate.context.get("component_id", selected_module_type))
			display.preview = {
				"kind": "module",
				"component_id": preview_component,
				"category": display.part.category,
				"node_id": "preview",
				"normal": normal,
				"ordinal": 0
			}
			display.target["position"] = origin
			display.transform = Transform3D(ModuleMountSystem.basis_for_forward(normal), origin)
	return display

func _apply_cached_preview_material(holder: Node3D, color: Color, alpha: float, emission: float) -> void:
	if _placement_part_preview_material == null:
		_placement_part_preview_material = StandardMaterial3D.new()
		_placement_part_preview_material.metallic = 0.35
		_placement_part_preview_material.roughness = 0.38
		_placement_part_preview_material.emission_enabled = true
		_placement_part_preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_placement_part_preview_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _placement_part_preview_alpha < 0.0 or _placement_part_preview_color != color or not is_equal_approx(_placement_part_preview_alpha, alpha) or not is_equal_approx(_placement_part_preview_emission, emission):
		_placement_part_preview_color = color
		_placement_part_preview_alpha = alpha
		_placement_part_preview_emission = emission
		_placement_part_preview_material.albedo_color = PaletteData.with_alpha(color, alpha)
		_placement_part_preview_material.emission = color
		_placement_part_preview_material.emission_energy_multiplier = emission
	for raw_child in holder.find_children("*", "MeshInstance3D", true, false):
		var instance := raw_child as MeshInstance3D
		if instance == null:
			continue
		if instance.material_override != _placement_part_preview_material:
			instance.material_override = _placement_part_preview_material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _apply_placement_preview_visuals(candidate: PlacementCandidate, color: Color, snap_position: Vector3) -> bool:
	if _placement_preview_mesh == null or _placement_preview_root == null:
		return false
	_placement_preview_root.visible = true
	_placement_preview_mesh.visible = true
	var is_module_preview := candidate != null and candidate.part != null and str(candidate.preview.get("kind", "")) == "module"
	var preview_key := ""
	if is_module_preview:
		preview_key = "%s|%s" % [
			candidate.part_id,
			str(candidate.preview.get("component_id", candidate.part.component_id))
		]
	var reuse := not preview_key.is_empty() and preview_key == _preview_visual_key \
			and _preview_visual_holder != null and is_instance_valid(_preview_visual_holder) \
			and _preview_visual_holder.get_parent() == _part_preview_root
	var holder: Node3D = null
	if reuse:
		holder = _preview_visual_holder
		holder.transform = candidate.transform
	else:
		_clear_children(_part_preview_root)
		if candidate != null:
			holder = ShipVisualBuilderScript.build_part_preview(_part_preview_root, candidate, {
				"config": config,
				"combat_config": Catalog.get_combat_config(),
				"components": Catalog.components,
				"hull_id": design.hull_class if design != null else ""
			})
			if is_module_preview and holder != null:
				for child in holder.get_children():
					if child is Node3D:
						(child as Node3D).transform = Transform3D.IDENTITY
						break
				holder.transform = candidate.transform
		_preview_visual_key = preview_key
		_preview_visual_holder = holder
	var has_part_preview := holder != null
	_last_preview_holder = holder
	if has_part_preview:
		_apply_cached_preview_material(holder, color, _placement_ghost_alpha, 0.55)
		_placement_preview_mesh.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.01), snap_position)
	else:
		var ghost_size := DryDockBuilderScript.config_vector3(
			_placement_config, "ghost_node_size", "dry_dock.placement"
		)
		_placement_preview_mesh.transform = Transform3D(Basis.from_scale(ghost_size), snap_position)
	var dot_size := DryDockBuilderScript.config_float(
		_placement_config, "snap_dot_size", "dry_dock.placement"
	)
	var spacing := DryDockBuilderScript.config_float(
		_placement_config, "snap_dot_spacing", "dry_dock.placement"
	)
	var dot_count := maxi(_placement_preview_dots.size(), 1)
	for index in range(_placement_preview_dots.size()):
		var angle := TAU * float(index) / float(dot_count)
		var offset := Vector3(cos(angle), sin(angle), 0.0) * spacing
		var dot: MeshInstance3D = _placement_preview_dots[index]
		dot.transform = Transform3D(Basis.from_scale(Vector3.ONE * dot_size), snap_position + offset)
		dot.visible = true
	return has_part_preview

func _present_candidate(candidate: PlacementCandidate) -> void:
	_set_placement_candidate(candidate)
	if candidate == null:
		_emit_placement_feedback("Select a valid target for placement.", false)
		return
	if not candidate.valid:
		UiSfx.play_deny()
	_emit_placement_feedback(candidate.message(), candidate.valid)
	if not _placement_preview_state.is_empty():
		_placement_preview_state["message"] = candidate.message()
		_placement_preview_state["validity"] = "valid" if candidate.valid else "invalid"
		_placement_preview_state["valid"] = candidate.valid

func _present_placement_result(result: PlacementResult) -> void:
	if result == null:
		return
	_last_placement_result = result.to_dict()
	if not result.ok:
		UiSfx.play_deny()
	_emit_placement_feedback(result.message, result.ok)

func _placement_candidate_signature(candidate: PlacementCandidate) -> String:
	if candidate == null:
		return ""
	var instance_id := candidate.get_instance_id()
	if _candidate_signature_cache.has(instance_id):
		return str(_candidate_signature_cache[instance_id])
	var signature := ""
	if candidate.action == "add_node":
		signature = "add_node|%s|%s" % [candidate.part_id, str(candidate.valid)]
	else:
		signature = "%s|%s|%s|%s|%s" % [
			candidate.action,
			candidate.part_id,
			str(candidate.valid),
			str(candidate.target),
			str(candidate.parameters)
		]
	_candidate_signature_cache[instance_id] = signature
	return signature

func _flush_deferred_candidate_emit() -> void:
	_candidate_emit_scheduled = false
	if not _candidate_emit_pending:
		return
	_candidate_emit_pending = false
	placement_candidate_changed.emit(_placement_candidate)

func _set_placement_candidate(candidate: PlacementCandidate) -> void:
	_placement_candidate = candidate
	var signature := _placement_candidate_signature(candidate)
	if signature == _last_candidate_preview_signature:
		if _relocating_module_id.is_empty() or candidate == null or not bool(candidate.valid):
			_clear_stress_tint()
		return
	_last_candidate_preview_signature = signature
	if _drag_active:
		_candidate_emit_pending = true
		if not _candidate_emit_scheduled:
			_candidate_emit_scheduled = true
			call_deferred("_flush_deferred_candidate_emit")
	else:
		_candidate_emit_pending = false
		placement_candidate_changed.emit(candidate)
	if _relocating_module_id.is_empty() or candidate == null or not bool(candidate.valid):
		_clear_stress_tint()
	elif active_tool == TOOL_MODULE:
		_last_relocation_preview_signature = signature
		_last_relocation_preview = get_change_preview_for_candidate(candidate)

func _placement_weight_for_candidate(candidate: PlacementCandidate) -> String:
	if candidate == null or candidate.part == null:
		return "medium"
	var girder_type := str(candidate.part.girder_type)
	if candidate.action == "add_node" or girder_type == "keel_beam":
		return "heavy"
	if girder_type == "cross_brace" or candidate.action == "add_panel":
		return "light"
	return "medium"

func _emit_commit_feedback(candidate: PlacementCandidate, result: PlacementResult, created_links: Array[Dictionary]) -> void:
	UiSfx.play_place(_placement_weight_for_candidate(candidate))
	var placed_ids: Array[String] = []
	for raw_id in result.changed_ids:
		placed_ids.append(str(raw_id))
	_flash_holders(_holders_for_ids(placed_ids), placed_ids, PaletteData.color("ui.accent.bright"), 1.35, PART_FLASH_DURATION)
	var connection_ids: Array[String] = []
	for raw_link in created_links:
		if not (raw_link is Dictionary):
			continue
		var link_id := str((raw_link as Dictionary).get("id", ""))
		if not link_id.is_empty() and not connection_ids.has(link_id):
			connection_ids.append(link_id)
	for raw_module_id in _adjacent_connection_module_ids(result):
		var module_id := str(raw_module_id)
		if not module_id.is_empty() and not connection_ids.has(module_id):
			connection_ids.append(module_id)
	if connection_ids.is_empty():
		return
	UiSfx.play_connect()
	_last_connect_flash_ids = connection_ids.duplicate()
	_flash_holders(_holders_for_ids(connection_ids), connection_ids, PaletteData.color("ui.good"), 1.15, PART_FLASH_DURATION)

func _adjacent_connection_module_ids(result: PlacementResult) -> Array[String]:
	var module_ids: Array[String] = []
	if result == null or str(result.operation.get("type", "")) != "add_module":
		return module_ids
	var placed_module_id := str(result.operation.get("module_id", ""))
	if placed_module_id.is_empty() or _graph == null:
		return module_ids
	var network := ResourceNetworkScript.analyze(_graph, Catalog.components, config)
	for raw_connection in network.get("adjacent_connections", []):
		if not (raw_connection is Dictionary):
			continue
		var connection: Dictionary = raw_connection
		var from_module := str(connection.get("from_key", "")).split("|")[0]
		var to_module := str(connection.get("to_key", "")).split("|")[0]
		if from_module != placed_module_id and to_module != placed_module_id:
			continue
		for module_id in [from_module, to_module]:
			if not module_id.is_empty() and not module_ids.has(module_id):
				module_ids.append(module_id)
	return module_ids

func _holders_for_ids(ids: Array[String]) -> Array:
	var holders: Array = []
	for raw_id in ids:
		var id := str(raw_id)
		if id.is_empty():
			continue
		for map_key in VISUAL_HOLDER_MAPS:
			var holder_map = _last_visual_result.get(str(map_key), {})
			if not (holder_map is Dictionary):
				continue
			var holder = (holder_map as Dictionary).get(id, null)
			if is_instance_valid(holder) and holder is Node3D and not holders.has(holder):
				holders.append(holder)
	return holders

func _flash_holders(holders: Array, ids: Array[String], color: Color, energy: float = 1.3, duration: float = PART_FLASH_DURATION) -> void:
	var valid_holders: Array[Node3D] = []
	for raw_holder in holders:
		if is_instance_valid(raw_holder) and raw_holder is Node3D:
			valid_holders.append(raw_holder as Node3D)
	if valid_holders.is_empty():
		return
	var material := _make_part_flash_material(color, energy)
	var mesh_instances: Array[MeshInstance3D] = []
	for holder in valid_holders:
		_collect_flash_meshes(holder, mesh_instances)
	if mesh_instances.is_empty():
		return
	var resolved_duration := maxf(duration, 0.01)
	for mesh in mesh_instances:
		var original := _prepare_mesh_for_flash(mesh)
		mesh.material_override = material
		_part_flashes.append({
			"instance": mesh,
			"material": material,
			"original": original,
			"remaining": resolved_duration,
			"duration": resolved_duration,
			"energy": energy
		})
	_last_flash_ids = ids.duplicate()
	_sync_process_state()

func _collect_flash_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_flash_meshes(child, out)

func _make_part_flash_material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.35
	material.roughness = 0.3
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material

func _prepare_mesh_for_flash(mesh: MeshInstance3D) -> Material:
	var original: Material = mesh.material_override
	var kept: Array[Dictionary] = []
	for raw_entry in _part_flashes:
		var entry: Dictionary = raw_entry
		if entry.get("instance", null) == mesh:
			var prior_original = entry.get("original", null)
			original = prior_original if prior_original is Material else null
			_patch_subsystem_restore(mesh, entry.get("material", null), original)
		else:
			kept.append(entry)
	_part_flashes = kept
	return original

func _update_part_flashes(delta: float) -> void:
	if _part_flashes.is_empty():
		return
	var kept: Array[Dictionary] = []
	for raw_entry in _part_flashes:
		var entry: Dictionary = raw_entry
		var remaining := float(entry.get("remaining", 0.0)) - delta
		entry["remaining"] = remaining
		var material = entry.get("material", null)
		var duration := maxf(float(entry.get("duration", PART_FLASH_DURATION)), 0.001)
		if material is StandardMaterial3D:
			var strength := clampf(remaining / duration, 0.0, 1.0)
			(material as StandardMaterial3D).emission_energy_multiplier = 0.12 + float(entry.get("energy", 1.2)) * strength
		if remaining <= 0.0:
			_restore_part_flash(entry)
		else:
			kept.append(entry)
	_part_flashes = kept

func _restore_part_flash(entry: Dictionary) -> void:
	var instance = entry.get("instance", null)
	if instance == null or not is_instance_valid(instance):
		return
	if not (instance is MeshInstance3D):
		return
	var mesh: MeshInstance3D = instance
	var material = entry.get("material", null)
	var original = entry.get("original", null)
	if mesh.material_override == material:
		mesh.material_override = original if original is Material else null
	_patch_subsystem_restore(mesh, material, original)

func _patch_subsystem_restore(mesh: MeshInstance3D, material, original) -> void:
	if material == null:
		return
	for raw_restore in _subsystem_highlight_restore:
		if not (raw_restore is Dictionary):
			continue
		var restore: Dictionary = raw_restore
		if restore.get("instance", null) == mesh and restore.get("material", null) == material:
			restore["material"] = original

func _clear_part_flashes() -> void:
	for raw_entry in _part_flashes:
		if raw_entry is Dictionary:
			_restore_part_flash(raw_entry as Dictionary)
	_part_flashes.clear()
	_sync_process_state()

func get_active_flash_count() -> int:
	return _part_flashes.size()

func get_last_flash_ids() -> Array[String]:
	return _last_flash_ids.duplicate()

func get_last_connect_flash_ids() -> Array[String]:
	return _last_connect_flash_ids.duplicate()

func _emit_placement_feedback(message: String, valid: bool) -> void:
	_last_preview_feedback = message
	placement_feedback.emit(message, valid)

func _contextual_instruction() -> String:
	if read_only:
		return "Read-only preview. Duplicate this design to edit it."
	match active_tool:
		TOOL_NODE:
			return "Place a structural joint on the %s work plane. Click to place; Escape cancels." % str(WORK_PLANE_LABELS.get(work_plane, work_plane))
		TOOL_EDGE:
			if _edge_start_node.is_empty():
				return "Choose an anchor joint for the girder, then choose an endpoint."
			return "Anchor %s locked. Choose an endpoint joint or grid position; Escape cancels." % _edge_start_node
		TOOL_PANEL:
			return "Choose a girder edge to plate on face %s; Escape cancels." % selected_panel_face
		TOOL_MODULE:
			if not _relocating_module_id.is_empty():
				return "Relocating %s: choose a highlighted mounting port or compatible host; Escape cancels." % _relocating_module_id
			if selected_module_type.is_empty():
				return "Select a module from the catalog, then choose a highlighted mounting port or structural host."
			return "Choose a highlighted mounting port or compatible host for %s; Escape cancels." % selected_module_type
		TOOL_LINK:
			if _link_start_port.is_empty():
				return "Choose a power or fuel port to start a manual link; Escape cancels."
			return "Link source %s [%s] locked. Choose a compatible target port; Escape cancels." % [
				str(_link_start_port.get("port_id", "")), str(_link_start_port.get("port_type", ""))]
		TOOL_DELETE:
			return "Click a joint, girder, panel, or module to delete it; Escape returns to selection."
	return "Select a part to inspect it, or choose a catalog part or builder tool to construct."

func _command_label_for_candidate(candidate: PlacementCandidate) -> String:
	if candidate == null:
		return "Place part"
	match candidate.action:
		"add_node":
			return "Place joint"
		"add_edge":
			return "Draw girder"
		"add_panel":
			return "Attach panel"
		"add_module":
			return "Mount module"
	return "Place part"

func _rebuild_port_indicators() -> void:
	if _port_indicator_root == null:
		return
	_clear_children(_port_indicator_root)
	_port_targets.clear()
	if _graph == null:
		return
	var network_visuals: Dictionary = config.get("network_visuals", {})
	var marker_radius := maxf(float(network_visuals.get("port_marker_radius", 0.055)), 0.015)
	var port_colors: Dictionary = network_visuals.get("port_colors", {})
	var resource_types: Dictionary = config.get("resource_types", {})
	var marker_mesh := SphereMesh.new()
	marker_mesh.radius = marker_radius
	marker_mesh.height = marker_radius * 2.0
	marker_mesh.radial_segments = 10
	marker_mesh.rings = 5
	var marker_materials: Dictionary = {}
	for raw_port in ModuleMountSystem.all_host_ports(_graph, Catalog.components, config):
		var port: Dictionary = raw_port
		var host_type := str(port.get("host_type", ""))
		var host_id := str(port.get("host_id", ""))
		var port_id := str(port.get("id", ""))
		var port_type := str(port.get("type", ""))
		var position: Vector3 = port.get("position_world", Vector3.ZERO)
		var normal: Vector3 = port.get("normal_vector", Vector3.FORWARD)
		var resource_type := str(resource_types.get(port_type, ""))
		var marker_material: StandardMaterial3D = marker_materials.get(port_type, null)
		if marker_material == null:
			var color_ref := str(port_colors.get(port_type, "palette:ship.selection"))
			var marker_color := PaletteData.resolve(color_ref, PaletteData.color("ship.selection"))
			marker_color.a = 0.94
			marker_material = _make_unshaded_material(marker_color)
			marker_materials[port_type] = marker_material
		var target_id := "%s:%s:%s" % [host_type, host_id, port_id]
		var marker := MeshInstance3D.new()
		marker.name = "Port_%s_%s" % [host_type, target_id.replace(":", "_")]
		marker.mesh = marker_mesh
		marker.material_override = marker_material
		marker.position = position
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_port_indicator_root.add_child(marker)
		_port_targets.append({
			"id": target_id,
			"host_type": host_type,
			"host_id": host_id,
			"port_id": port_id,
			"type": port_type,
			"resource_type": resource_type,
			"capacity": float(port.get("capacity", 0.0)),
			"face": SkeletonGraph.normal_to_face(normal),
			"normal": normal,
			"position": position,
			"marker": marker
		})
	_sync_port_indicator_visibility()

func _sync_port_indicator_visibility() -> void:
	if _port_indicator_root == null:
		return
	var focus_host_type := ""
	var focus_host_id := ""
	if hover_type == "port":
		var hover_target := _port_target_by_id(hover_id)
		focus_host_type = str(hover_target.get("host_type", ""))
		focus_host_id = str(hover_target.get("host_id", ""))
	elif hover_type == "node" or hover_type == "edge" or hover_type == "panel" or hover_type == "module":
		focus_host_type = hover_type
		focus_host_id = hover_id
	if selection_type == "port":
		var selected_port := _port_target_by_id(selection_id)
		focus_host_type = str(selected_port.get("host_type", focus_host_type))
		focus_host_id = str(selected_port.get("host_id", focus_host_id))
	elif selection_type == "node" or selection_type == "edge" or selection_type == "panel" or selection_type == "module":
		focus_host_type = selection_type
		focus_host_id = selection_id
	var show_all := port_overlay_enabled or active_tool == TOOL_MODULE or active_tool == TOOL_LINK
	for raw_target in _port_targets:
		var target: Dictionary = raw_target
		var marker = target.get("marker", null)
		if not (marker is MeshInstance3D):
			continue
		var marker_instance: MeshInstance3D = marker
		var host_focused := (
			not focus_host_type.is_empty()
			and focus_host_type == str(target.get("host_type", ""))
			and focus_host_id == str(target.get("host_id", ""))
		)
		var is_link_start := (
			not _link_start_port.is_empty()
			and str(_link_start_port.get("host_type", "")) == str(target.get("host_type", ""))
			and str(_link_start_port.get("host_id", "")) == str(target.get("host_id", ""))
			and str(_link_start_port.get("port_id", "")) == str(target.get("port_id", ""))
		)
		marker_instance.visible = show_all or host_focused or is_link_start
		marker_instance.scale = Vector3.ONE * (1.65 if is_link_start else 1.0)

func _port_target_by_id(target_id: String) -> Dictionary:
	for target in _port_targets:
		if str(target.get("id", "")) == target_id:
			return target
	return {}

func _handle_link_port_click(hit: Dictionary) -> void:
	var port_type := str(hit.get("port_type", ""))
	var resource_type := str(hit.get("resource_type", config.get("resource_types", {}).get(port_type, "")))
	if resource_type.is_empty():
		_emit_placement_feedback("Port %s is %s; choose a power or fuel resource port." % [
			str(hit.get("port_id", "")), port_type], false)
		return
	var host_type := str(hit.get("host_type", ""))
	var host_id := str(hit.get("host_id", ""))
	if host_type != "module" or not _graph.has_module(host_id):
		_emit_placement_feedback("Resource links connect module ports. Choose a port shown on a mounted module.", false)
		return
	var current := {
		"host_type": host_type,
		"host_id": host_id,
		"port_id": str(hit.get("port_id", "")),
		"port_type": port_type,
		"resource_type": resource_type
	}
	if _link_start_port.is_empty():
		_link_start_port = current
		_rebuild_port_indicators()
		_emit_placement_feedback("Link source %s:%s [%s] selected. Choose a compatible %s target port; Escape cancels." % [
			host_id, str(current.get("port_id", "")), port_type, resource_type], true)
		return
	if str(_link_start_port.get("host_id", "")) == host_id and str(_link_start_port.get("port_id", "")) == str(current.get("port_id", "")):
		_link_start_port = {}
		_rebuild_port_indicators()
		_emit_placement_feedback("Link source cleared.", true)
		return
	if str(_link_start_port.get("resource_type", "")) != resource_type:
		UiSfx.play_deny()
		_emit_placement_feedback("Cannot link %s to %s; choose another %s port." % [
			str(_link_start_port.get("resource_type", "")), resource_type, str(_link_start_port.get("resource_type", ""))], false)
		return
	create_resource_link(
		str(_link_start_port.get("host_id", "")),
		str(_link_start_port.get("port_id", "")),
		host_id,
		str(current.get("port_id", ""))
	)

func create_resource_link(from_part: String, from_port: String, to_part: String, to_port: String) -> Dictionary:
	if design == null or read_only:
		return {}
	_push_undo("Create resource link")
	var link := ResourceNetworkScript.create_manual_link(
		_graph, from_part, from_port, to_part, to_port, Catalog.components, config
	)
	if link.is_empty():
		_cancel_pending_command()
		var error := ResourceNetworkScript.last_error
		if error.is_empty():
			error = "The manual resource link could not be created."
		UiSfx.play_deny()
		_emit_placement_feedback(error, false)
		return {}
	_link_start_port = {}
	_graph.sort_graph()
	_graph.apply_to_design(design)
	selection_type = "link"
	selection_id = str(link.get("id", ""))
	_after_mutation(true)
	selection_changed.emit(selection_type, selection_id)
	document_revision_changed.emit(_command_stack.revision)
	UiSfx.play_connect()
	var link_id := str(link.get("id", ""))
	_last_connect_flash_ids = [link_id] if not link_id.is_empty() else []
	_flash_holders(_holders_for_ids(_last_connect_flash_ids), _last_connect_flash_ids, PaletteData.color("ui.good"), 1.15, PART_FLASH_DURATION)
	_emit_placement_feedback("Manual %s link %s created from %s to %s." % [
		str(link.get("resource_type", "resource")), selection_id, from_part, to_part], true)
	return link

func refresh_port_indicators() -> void:
	_rebuild_port_indicators()

func _panel_center(panel: Dictionary) -> Vector3:
	if _graph == null:
		return Vector3.ZERO
	var edge := _graph.get_edge(str(panel.get("edge", "")))
	if edge.is_empty():
		return Vector3.ZERO
	var first := _graph.get_node(str(edge.get("a", "")))
	var second := _graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		return Vector3.ZERO
	var center := (SkeletonGraph.array_to_vector(first.get("pos", [])) + SkeletonGraph.array_to_vector(second.get("pos", []))) * 0.5
	var normal := SkeletonGraph.face_normal(SkeletonGraph.canonical_face_name(str(panel.get("face", "+z"))))
	var offset := float(config.get("panel", {}).get("offset", 0.04))
	return center + normal * offset

func _placement_color_for(validity: String) -> Color:
	var colors: Dictionary = DryDockBuilderScript.config_dictionary(
		_placement_config, "colors", "dry_dock.placement"
	)
	var key := validity if colors.has(validity) else "invalid"
	return PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, key, "dry_dock.placement.colors"),
		"dry_dock.placement.colors." + key
	)

func _reset_placement_preview_state() -> bool:
	var had_state := not _placement_preview_state.is_empty() or _dry_dock_work_active
	if _placement_preview_root != null:
		_placement_preview_root.visible = false
	if _part_preview_root != null:
		_clear_children(_part_preview_root)
	_last_preview_holder = null
	_preview_visual_holder = null
	_preview_visual_key = ""
	if _placement_preview_mesh != null:
		_placement_preview_mesh.visible = false
	for dot in _placement_preview_dots:
		if dot != null:
			dot.visible = false
	_placement_preview_state = {}
	_dry_dock_work_active = false
	return had_state

func _clear_placement_preview(update_dock: bool = true) -> void:
	_set_placement_candidate(null)
	var had_state := _reset_placement_preview_state()
	if update_dock and had_state and _dry_dock_instance != null and not _dry_dock_bounds_input.is_empty():
		_refresh_dry_dock_plan(false)

func _has_edge_between(node_a: String, node_b: String) -> bool:
	for raw_edge in _graph.edges:
		var edge: Dictionary = raw_edge
		var first := str(edge.get("a", ""))
		var second := str(edge.get("b", ""))
		if (first == node_a and second == node_b) or (first == node_b and second == node_a):
			return true
	return false

func _update_camera_bounds() -> void:
	if _camera == null or not _has_ship_bounds:
		return
	_camera.set_bounds(
		_ship_bounds_min,
		_ship_bounds_max,
		_dry_dock_bounds_min,
		_dry_dock_bounds_max,
		_has_dry_dock_bounds
	)

func _build_grid() -> void:
	var grid_config: Dictionary = config.get("visuals", {}).get("grid", {})
	var extent := float(grid_config.get("extent", 10.0))
	var major_every := maxi(int(grid_config.get("major_every", 4)), 1)
	var minor_color := PaletteData.resolve(str(grid_config.get("minor_color", "palette:ship.grid.minor")), PaletteData.color("ship.grid.minor"))
	minor_color.a = float(grid_config.get("minor_alpha", 0.22))
	var major_color := PaletteData.resolve(str(grid_config.get("major_color", "palette:ship.grid.major")), PaletteData.color("ship.grid.major"))
	major_color.a = float(grid_config.get("major_alpha", 0.52))
	_grid_root.add_child(_build_grid_mesh(minor_color, extent, grid_unit, false))
	_grid_root.add_child(_build_grid_mesh(major_color, extent, grid_unit * float(major_every), false))
	var reference_color := minor_color
	reference_color.a = minor_color.a * 0.38
	if work_plane != WORK_PLANE_FLOOR:
		_grid_root.add_child(_build_grid_mesh_for_plane(reference_color, extent, grid_unit * float(major_every), WORK_PLANE_FLOOR, 0.0, false))
	if work_plane != WORK_PLANE_FRONT:
		_grid_root.add_child(_build_grid_mesh_for_plane(reference_color, extent, grid_unit * float(major_every), WORK_PLANE_FRONT, 0.0, false))
	if work_plane != WORK_PLANE_SIDE:
		_grid_root.add_child(_build_grid_mesh_for_plane(reference_color, extent, grid_unit * float(major_every), WORK_PLANE_SIDE, 0.0, false))
	_build_axis_cue(grid_config, extent)
	_last_debug_counts["grid_lines"] = int(ceil(2.0 * extent / maxf(grid_unit, 0.001))) * 2 + 2

func _build_axis_cue(grid_config: Dictionary, extent: float) -> void:
	var axis_color := PaletteData.resolve(str(grid_config.get("axis_color", "palette:ship.grid.axis")), PaletteData.color("ship.grid.axis"))
	axis_color.a = float(grid_config.get("axis_alpha", 0.75))
	var width := maxf(float(grid_config.get("axis_width", 0.035)), 0.005)
	var material := _make_unshaded_material(axis_color)
	var origin := _grid_point(0.0, 0.0)
	match work_plane:
		WORK_PLANE_FLOOR:
			_grid_root.add_child(_add_axis_bar(Vector3(extent * 2.0, width, width), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(width, width, extent * 2.0), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(width, 1.2, width), origin + Vector3(0.0, 0.6, 0.0), material))
		WORK_PLANE_SIDE:
			_grid_root.add_child(_add_axis_bar(Vector3(width, extent * 2.0, width), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(width, width, extent * 2.0), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(1.2, width, width), origin + Vector3(0.6, 0.0, 0.0), material))
		_:
			_grid_root.add_child(_add_axis_bar(Vector3(extent * 2.0, width, width), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(width, extent * 2.0, width), origin, material))
			_grid_root.add_child(_add_axis_bar(Vector3(width, width, 1.2), origin + Vector3(0.0, 0.0, 0.6), material))
	var tip := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.12
	cone.height = 0.3
	cone.radial_segments = 10
	tip.mesh = cone
	tip.material_override = material
	match work_plane:
		WORK_PLANE_FLOOR:
			tip.position = origin + Vector3(0.0, 1.35, 0.0)
		WORK_PLANE_SIDE:
			tip.position = origin + Vector3(1.35, 0.0, 0.0)
			tip.rotation_degrees = Vector3(0.0, 0.0, -90.0)
		_:
			tip.position = origin + Vector3(0.0, 0.0, 1.35)
			tip.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grid_root.add_child(tip)

func _add_axis_bar(size: Vector3, center: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = center
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

func _build_ship_visuals(edge_results: Dictionary) -> void:
	if design == null:
		return
	var holder := Node3D.new()
	holder.name = "ShipGraphVisuals"
	holder.basis = ShipVisualBuilderScript.combat_to_graph_basis()
	_visual_root.add_child(holder)
	var components_mode := view_mode == VIEW_COMPONENTS
	var result: Dictionary = ShipVisualBuilderScript.build(holder, {
		"design": design,
		"config": config,
		"combat_config": Catalog.get_combat_config(),
		"components": Catalog.components,
		"detail": ShipVisualBuilderScript.DETAIL_FULL,
		"selection_type": selection_type,
		"selection_id": selection_id,
		"hover_type": hover_type,
		"hover_id": hover_id,
		"show_panels": true,
		"show_networks": network_overlay_enabled or components_mode,
		"network_scale": _interior_network_scale() if components_mode else 1.0,
		"silhouette": silhouette_enabled,
		"metrics": _validated_geometry_metrics()
	})
	result["holder"] = holder
	_last_visual_result = result
	var edge_nodes: Dictionary = result.get("edge_nodes", {})
	if debug_enabled or stress_overlay_enabled:
		for edge_id in edge_nodes.keys():
			var edge_result: Dictionary = edge_results.get(str(edge_id), {})
			if edge_result.is_empty():
				continue
			ShipVisualBuilderScript.tint_holder(
				edge_nodes[edge_id],
				MaterialLibrary.stress_color(str(edge_result.get("classification", "")), config),
				0.55
			)
			_last_debug_counts["stress_edges"] = int(_last_debug_counts.get("stress_edges", 0)) + 1

func _validated_geometry_metrics() -> Dictionary:
	var metrics = stats.get("geometry", {})
	if metrics is Dictionary and _metrics_match_design(metrics):
		return metrics
	return {}

func _metrics_match_design(metrics: Dictionary) -> bool:
	if design == null or metrics.is_empty():
		return false
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	if edge_metrics.size() != design.edges.size() or panel_metrics.size() != design.panels.size():
		return false
	for edge in design.edges:
		if not edge_metrics.has(str(edge.get("id", ""))):
			return false
	for panel in design.panels:
		if not panel_metrics.has(str(panel.get("id", ""))):
			return false
	return true

func _refresh_ship_visuals() -> bool:
	if _visual_root == null or design == null or _last_visual_result.is_empty():
		return false
	var holder = _last_visual_result.get("holder", null)
	if not (holder is Node3D) or not is_instance_valid(holder) or (holder as Node3D).get_parent() != _visual_root:
		return false
	_clear_work_order_pulse_restore()
	_clear_subsystem_highlight()
	var components_mode := view_mode == VIEW_COMPONENTS
	var refreshed: Dictionary = ShipVisualBuilderScript.refresh(holder, _last_visual_result, {
		"design": design,
		"config": config,
		"combat_config": Catalog.get_combat_config(),
		"components": Catalog.components,
		"detail": ShipVisualBuilderScript.DETAIL_FULL,
		"selection_type": selection_type,
		"selection_id": selection_id,
		"hover_type": hover_type,
		"hover_id": hover_id,
		"show_panels": true,
		"show_networks": network_overlay_enabled or components_mode,
		"network_scale": _interior_network_scale() if components_mode else 1.0,
		"silhouette": silhouette_enabled,
		"metrics": _validated_geometry_metrics()
	})
	if refreshed.is_empty() or refreshed.get("root", null) == null:
		return false
	refreshed["holder"] = holder
	_last_visual_result = refreshed
	_layer_mesh_cache.clear()
	if debug_enabled or stress_overlay_enabled:
		var refreshed_edges: Dictionary = refreshed.get("edge_nodes", {})
		var edge_results: Dictionary = _edge_result_map()
		for raw_edge_id in refreshed_edges.keys():
			var edge_id := str(raw_edge_id)
			var edge_result: Dictionary = edge_results.get(edge_id, {})
			if edge_result.is_empty():
				continue
			ShipVisualBuilderScript.tint_holder(
				refreshed_edges[raw_edge_id],
				MaterialLibrary.stress_color(str(edge_result.get("classification", "")), config),
				0.55
			)
	_apply_interior_presentation()
	_apply_panel_offsets_to_visuals()
	_apply_subsystem_highlight(get_hovered_subsystem())
	_rebuild_audit_markers()
	if _stress_tint_active and not _stress_tint_stats.is_empty():
		var tint_stats := _stress_tint_stats
		_clear_stress_tint()
		_apply_stress_tint(tint_stats)
	_apply_work_order_pulse()
	return true

func get_visual_result() -> Dictionary:
	return _last_visual_result

func toggle_silhouette_view() -> void:
	set_silhouette_enabled(not silhouette_enabled)

func set_silhouette_enabled(value: bool) -> void:
	if silhouette_enabled != value:
		silhouette_enabled = value
		if not _refresh_ship_visuals():
			_rebuild_visuals()
		_mark_pointer_exposure_dirty()
	_sync_layer_controls()
	_emit_layer_state_changed()

func is_explode_enabled() -> bool:
	return explode_enabled

func toggle_explode_view() -> void:
	set_explode_enabled(not explode_enabled)

func set_explode_enabled(value: bool) -> void:
	if explode_enabled == value:
		return
	explode_enabled = value
	_mark_pointer_exposure_dirty()
	view_mode_changed.emit(explode_enabled, explode_amount)

func get_explode_amount() -> float:
	return explode_amount

func set_explode_amount(value: float) -> void:
	var normalized := clampf(value, 0.0, EXPLODE_LIMIT)
	if is_equal_approx(explode_amount, normalized):
		return
	explode_amount = normalized
	_mark_pointer_exposure_dirty()
	view_mode_changed.emit(explode_enabled, explode_amount)

func _build_debug_overlay(edge_results: Dictionary) -> void:
	var grid_config: Dictionary = config.get("visuals", {}).get("grid", {})
	var debug_extent: float = maxf(float(grid_config.get("extent", 10.0)), 1.0)
	var debug_grid := _build_grid_mesh(PaletteData.color("ship.debug.grid"), debug_extent, grid_unit, true)
	_debug_root.add_child(debug_grid)
	_last_debug_counts["grid_lines"] = int(ceil(debug_extent * 2.0 / grid_unit)) * 2 + 2
	var normal_mesh := ImmediateMesh.new()
	var normal_material := _make_unshaded_material(PaletteData.color("ship.debug.normal"))
	var normal_vertices: Array[Vector3] = []
	var panel_metrics: Dictionary = {}
	for raw_metric in stats.get("load_result", {}).get("panel_result", {}).get("panels", []):
		if raw_metric is Dictionary:
			panel_metrics[str((raw_metric as Dictionary).get("id", ""))] = raw_metric
	for panel in _graph.panels:
		var metric: Dictionary = panel_metrics.get(str(panel.get("id", "")), {})
		if metric.is_empty():
			continue
		var center: Vector3 = metric.get("center", Vector3.ZERO) + (metric.get("normal", Vector3.ZERO) as Vector3) * float(config.get("panel", {}).get("offset", 0.04))
		var normal: Vector3 = metric.get("normal", Vector3.ZERO)
		normal_vertices.append(center)
		normal_vertices.append(center + normal * 0.42)
		_last_debug_counts["panel_normals"] = int(_last_debug_counts.get("panel_normals", 0)) + 1
	if not normal_vertices.is_empty():
		normal_mesh.surface_begin(Mesh.PRIMITIVE_LINES, normal_material)
		for vertex in normal_vertices:
			normal_mesh.surface_add_vertex(vertex)
		normal_mesh.surface_end()
		var normal_instance := MeshInstance3D.new()
		normal_instance.mesh = normal_mesh
		normal_instance.material_override = normal_material
		normal_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_debug_root.add_child(normal_instance)

	var arrow_mesh := ImmediateMesh.new()
	var arrow_material := _make_unshaded_material(PaletteData.color("ship.debug.thrust"))
	var arrow_vertices: Array[Vector3] = []
	for source_entry in stats.get("load_result", {}).get("thrust_sources", []):
		var origin: Vector3 = source_entry.get("origin", Vector3.ZERO)
		var vector: Vector3 = source_entry.get("vector", Vector3.ZERO)
		if vector.length_squared() <= 0.000001:
			continue
		var direction := vector.normalized()
		var tip := origin + direction * 1.15
		arrow_vertices.append(origin)
		arrow_vertices.append(tip)
		var side := direction.cross(Vector3(0.0, 0.0, 1.0))
		if side.length_squared() <= 0.0001:
			side = direction.cross(Vector3.UP)
		side = side.normalized()
		arrow_vertices.append(tip)
		arrow_vertices.append(tip - direction * 0.22 + side * 0.10)
		arrow_vertices.append(tip)
		arrow_vertices.append(tip - direction * 0.22 - side * 0.10)
		_last_debug_counts["thrust_arrows"] = int(_last_debug_counts.get("thrust_arrows", 0)) + 1
	if not arrow_vertices.is_empty():
		arrow_mesh.surface_begin(Mesh.PRIMITIVE_LINES, arrow_material)
		for vertex in arrow_vertices:
			arrow_mesh.surface_add_vertex(vertex)
		arrow_mesh.surface_end()
		var arrow_instance := MeshInstance3D.new()
		arrow_instance.mesh = arrow_mesh
		arrow_instance.material_override = arrow_material
		arrow_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_debug_root.add_child(arrow_instance)

	for node in _graph.nodes:
		var node_id := str(node.get("id", ""))
		var position := SkeletonGraph.array_to_vector(node.get("pos", [])) + Vector3(0.0, 0.16, 0.0)
		_debug_root.add_child(_make_id_label(node_id, position, PaletteData.color("ship.debug.node_id")))
		_last_debug_counts["node_ids"] = int(_last_debug_counts.get("node_ids", 0)) + 1
	for edge in _graph.edges:
		var edge_id := str(edge.get("id", ""))
		var first := _graph.get_node(str(edge.get("a", "")))
		var second := _graph.get_node(str(edge.get("b", "")))
		if first.is_empty() or second.is_empty():
			continue
		var midpoint := (SkeletonGraph.array_to_vector(first.get("pos", [])) + SkeletonGraph.array_to_vector(second.get("pos", []))) * 0.5
		var result: Dictionary = edge_results.get(edge_id, {})
		_debug_root.add_child(_make_id_label(edge_id, midpoint + Vector3(0.0, -0.14, 0.0), PaletteData.color("ship.debug.edge_id")))
		_last_debug_counts["edge_ids"] = int(_last_debug_counts.get("edge_ids", 0)) + 1

func _build_grid_mesh(color: Color, extent: float, step: float, full_depth: bool) -> MeshInstance3D:
	return _build_grid_mesh_for_plane(color, extent, step, work_plane, depth_offset, full_depth)

func _build_grid_mesh_for_plane(
	color: Color,
	extent: float,
	step: float,
	plane_name: String,
	plane_depth: float,
	full_depth: bool
) -> MeshInstance3D:
	var mesh := ImmediateMesh.new()
	var material := _make_unshaded_material(color)
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var steps := int(floor(extent / maxf(step, 0.001)))
	for index in range(-steps, steps + 1):
		var coordinate := float(index) * step
		match plane_name:
			WORK_PLANE_FLOOR:
				mesh.surface_add_vertex(Vector3(coordinate, plane_depth, -extent))
				mesh.surface_add_vertex(Vector3(coordinate, plane_depth, extent))
				mesh.surface_add_vertex(Vector3(-extent, plane_depth, coordinate))
				mesh.surface_add_vertex(Vector3(extent, plane_depth, coordinate))
			WORK_PLANE_SIDE:
				mesh.surface_add_vertex(Vector3(plane_depth, -extent, coordinate))
				mesh.surface_add_vertex(Vector3(plane_depth, extent, coordinate))
				mesh.surface_add_vertex(Vector3(plane_depth, coordinate, -extent))
				mesh.surface_add_vertex(Vector3(plane_depth, coordinate, extent))
			_:
				mesh.surface_add_vertex(Vector3(coordinate, -extent, plane_depth))
				mesh.surface_add_vertex(Vector3(coordinate, extent, plane_depth))
				mesh.surface_add_vertex(Vector3(-extent, coordinate, plane_depth))
				mesh.surface_add_vertex(Vector3(extent, coordinate, plane_depth))
	if full_depth:
		match plane_name:
			WORK_PLANE_FLOOR:
				mesh.surface_add_vertex(Vector3(0.0, plane_depth, 0.0))
				mesh.surface_add_vertex(Vector3(0.0, plane_depth - 1.0, 0.0))
			WORK_PLANE_SIDE:
				mesh.surface_add_vertex(Vector3(plane_depth, 0.0, 0.0))
				mesh.surface_add_vertex(Vector3(plane_depth - 1.0, 0.0, 0.0))
			_:
				mesh.surface_add_vertex(Vector3(0.0, 0.0, plane_depth))
				mesh.surface_add_vertex(Vector3(0.0, 0.0, plane_depth - 1.0))
	mesh.surface_end()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

func _make_id_label(text: String, position: Vector3, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = position
	label.font_size = 28
	label.pixel_size = 0.0038
	label.modulate = color
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.outline_size = 5
	return label

func _edge_result_map() -> Dictionary:
	var result: Dictionary = {}
	for raw in stats.get("load_result", {}).get("edge_results", []):
		if raw is Dictionary:
			result[str((raw as Dictionary).get("edge_id", ""))] = raw
	return result

func _make_unshaded_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if color.a < 0.999 else BaseMaterial3D.TRANSPARENCY_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
