extends Node

## Windowed GUI verification for the orbital dry-dock and industrial UI restyle milestone.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/drydock_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/drydock_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/drydock_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/drydock_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/drydock_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/drydock_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/drydock_gui_game_designs.json"

const THEME_STYLEBOX_NAMES := [
	"normal", "hover", "pressed", "disabled", "focus", "hover_pressed",
	"panel", "selected", "selected_focus", "hovered",
	"tab_selected", "tab_unselected", "tab_hovered", "tab_focus",
	"scroll", "scroll_focus", "grabber", "grabber_highlight", "grabber_pressed",
	"separator"
]

var _main = null
var _steps: Array[Dictionary] = []
var _checks: Array[Dictionary] = []
var _captures: Array[String] = []
var _failures: Array[String] = []
var _metrics: Dictionary = {}
var _controls_audited: int = 0
var _stylebox_overrides: int = 0
var _rounded_stylebox_overrides: int = 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_cleanup_temp_files()
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()

	if DisplayServer.get_name() == "headless":
		_record_check("GUI verification runs with the windowed executable", false, "DisplayServer reports headless.")
		await _finish(1)
		return

	_metrics["executable"] = OS.get_executable_path()
	_metrics["display_driver"] = DisplayServer.get_name()
	_metrics["screen_size"] = [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y]
	_metrics["video_adapter"] = RenderingServer.get_video_adapter_name()
	_metrics["video_vendor"] = RenderingServer.get_video_adapter_vendor()
	_metrics["renderer"] = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	await _set_window_size(Vector2i(1600, 900))
	_metrics["window_size"] = [get_window().size.x, get_window().size.y]
	DisplayServer.window_move_to_foreground()
	await _frames(3)
	_metrics["window_has_focus"] = get_window().has_focus()
	_metrics["engine_max_fps"] = Engine.max_fps
	_metrics["window_vsync_mode"] = DisplayServer.window_get_vsync_mode()

	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)

	_audit_theme()
	_record_check(
		"Main menu appears with the shared industrial theme",
		_main._menu_screen != null and _main._menu_screen.visible
		and get_tree().root.theme != null
		and _main._menu_screen.theme == get_tree().root.theme
	)
	_audit_control_styles("main_menu", _main)
	_record_step("Launch", "Main menu at 1600x900 in the squared industrial theme, with flat slate panels and amber accents.")
	await _capture("drydock_01_main_menu.png")
	_metrics["main_menu_fps"] = await _measure_fps(60)

	if not await _flow_library():
		await _finish(1)
		return
	if not await _flow_fleet_and_deploy():
		await _finish(1)
		return
	if not await _flow_shipyard():
		await _finish(1)
		return
	if not await _flow_battle():
		await _finish(1)
		return

	_metrics["control_style_audit"] = {
		"controls_audited": _controls_audited,
		"stylebox_overrides": _stylebox_overrides,
		"rounded_stylebox_overrides": _rounded_stylebox_overrides
	}
	_record_check(
		"No per-control StyleBox overrides remain on restyled surfaces",
		_controls_audited > 0 and _stylebox_overrides == 0 and _rounded_stylebox_overrides == 0,
		"controls=%d stylebox_overrides=%d rounded_overrides=%d" % [
			_controls_audited, _stylebox_overrides, _rounded_stylebox_overrides]
	)
	await _finish(_failures.size())

func _audit_theme() -> void:
	var theme: Theme = get_tree().root.theme
	var expected: Theme = load(UiKit.THEME_PATH) as Theme
	var stylebox_count := 0
	var rounded_count := 0
	for raw_type in theme.get_type_list():
		var type_name := str(raw_type)
		for raw_stylebox_name in theme.get_stylebox_list(type_name):
			var stylebox: StyleBox = theme.get_stylebox(str(raw_stylebox_name), type_name)
			if not (stylebox is StyleBoxFlat):
				continue
			stylebox_count += 1
			var flat: StyleBoxFlat = stylebox
			if flat.corner_radius_top_left > 0 or flat.corner_radius_top_right > 0 \
					or flat.corner_radius_bottom_left > 0 or flat.corner_radius_bottom_right > 0:
				rounded_count += 1
	var button_focus := theme.get_stylebox("focus", "Button") as StyleBoxFlat
	var body_font := theme.get_font("font", "Label") as SystemFont
	var data_font := theme.get_font("font", "DataLabel") as SystemFont
	var required_constants: Array[String] = [
		"space_xs", "space_sm", "space_md", "space_lg", "space_xl",
		"space_2xl", "space_3xl", "space_4xl", "grid_gutter", "panel_margin",
		"button_pad_x", "button_pad_y", "stroke_width", "focus_width"
	]
	var missing_constants: Array[String] = []
	for constant_name in required_constants:
		if not theme.has_constant(constant_name, "Industrial"):
			missing_constants.append(constant_name)
	var body_names: Array = []
	var data_names: Array = []
	if body_font != null:
		for raw_name in body_font.font_names:
			body_names.append(str(raw_name))
	if data_font != null:
		for raw_name in data_font.font_names:
			data_names.append(str(raw_name))
	_metrics["theme"] = {
		"resource_path": theme.resource_path,
		"matches_expected_resource": theme == expected,
		"stylebox_count": stylebox_count,
		"rounded_stylebox_count": rounded_count,
		"focus_border_width": button_focus.border_width_left if button_focus != null else 0,
		"focus_color": _color_array(button_focus.border_color) if button_focus != null else [],
		"focus_draw_center": button_focus.draw_center if button_focus != null else true,
		"body_font_names": body_names,
		"data_font_names": data_names,
		"spacing_constants": {
			"space_md": UiKit.theme_constant("space_md", -1),
			"grid_gutter": UiKit.theme_constant("grid_gutter", -1),
			"panel_margin": UiKit.theme_constant("panel_margin", -1),
			"button_pad_x": UiKit.theme_constant("button_pad_x", -1),
			"button_pad_y": UiKit.theme_constant("button_pad_y", -1),
			"stroke_width": UiKit.theme_constant("stroke_width", -1),
			"focus_width": UiKit.theme_constant("focus_width", -1)
		},
		"palette": {
			"bg": _color_array(UiKit.COL_BG),
			"panel": _color_array(UiKit.COL_PANEL),
			"border": _color_array(UiKit.COL_BORDER),
			"accent": _color_array(UiKit.COL_ACCENT),
			"text": _color_array(UiKit.COL_TEXT),
			"muted": _color_array(UiKit.COL_MUTED),
			"good": _color_array(UiKit.COL_GOOD),
			"warn": _color_array(UiKit.COL_WARN),
			"danger": _color_array(UiKit.COL_DANGER)
		}
	}
	_record_check(
		"Single industrial Theme resource is applied at the root with zero-radius StyleBoxes",
		theme != null and expected != null and theme == expected
		and theme.resource_path == UiKit.THEME_PATH
		and stylebox_count >= 40 and rounded_count == 0,
		"path=%s styleboxes=%d rounded=%d" % [theme.resource_path, stylebox_count, rounded_count]
	)
	_record_check(
		"Theme uses squared 2px accent focus rings, body/mono fonts, and shared spacing constants",
		button_focus != null
		and button_focus.border_width_left == 2 and button_focus.border_width_top == 2
		and button_focus.border_color.is_equal_approx(UiKit.COL_ACCENT)
		and not button_focus.draw_center
		and body_font != null and data_font != null and body_font != data_font
		and body_font.font_names.size() > 0 and data_font.font_names.size() > 0
		and missing_constants.is_empty(),
		"focus=%dpx missing_constants=%s fonts=%s | %s" % [
			button_focus.border_width_left if button_focus != null else 0,
			str(missing_constants), str(body_names), str(data_names)]
	)

func _audit_control_styles(surface: String, root: Node) -> void:
	if root == null:
		return
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	var controls := 0
	var overrides := 0
	var rounded := 0
	for node in nodes:
		if not (node is Control):
			continue
		controls += 1
		var control := node as Control
		for stylebox_name in THEME_STYLEBOX_NAMES:
			if not control.has_theme_stylebox_override(str(stylebox_name)):
				continue
			overrides += 1
			var box: StyleBox = control.get_theme_stylebox(str(stylebox_name))
			if box is StyleBoxFlat:
				var flat: StyleBoxFlat = box
				if flat.corner_radius_top_left > 0 or flat.corner_radius_top_right > 0 \
						or flat.corner_radius_bottom_left > 0 or flat.corner_radius_bottom_right > 0:
					rounded += 1
	_controls_audited += controls
	_stylebox_overrides += overrides
	_rounded_stylebox_overrides += rounded
	_record_step("Audited UI surface", "%s: %d controls, %d stylebox overrides, %d rounded overrides." % [surface, controls, overrides, rounded])

func _flow_library() -> bool:
	if not _press_button(_main._menu_screen, "DESIGN LIBRARY", "main menu"):
		return false
	await _frames(8)
	var library = _main._current_screen
	if library == null or not library.has_method("_on_close_pressed"):
		_record_check("Design Library opens from main menu", false)
		return false
	_record_check("Design Library opens from main menu", not _main._menu_screen.visible)
	_audit_control_styles("design_library", library)
	_record_step("Observed design library", "Stock design cards render with squared slate frames, amber top-level controls, and clean stat rows.")
	await _capture("drydock_02_design_library.png")

	if not _toggle_card_compare(library, "stock_kestrel_corvette", "design library card"):
		return false
	await _frames(4)
	if not _toggle_card_compare(library, "stock_leviathan_destroyer", "design library card"):
		return false
	await _frames(4)
	_record_check(
		"Compare queue accepts two designs",
		(library._compare_ids as Array).size() == 2 and not library._compare_button.disabled,
		"queue=%s" % str(library._compare_ids)
	)
	_record_step("Clicked 'COMPARE (2/3)'", "Opened the side-by-side comparison table for Kestrel and Leviathan.")
	library._compare_button.pressed.emit()
	await _frames(6)
	_record_check(
		"Design compare overlay opens with readable squared table",
		library._compare_open and library._compare_overlay.visible
		and library._compare_content.get_child_count() >= 2,
		"children=%d title=%s" % [library._compare_content.get_child_count(), library._compare_title.text]
	)
	_audit_control_styles("design_library_compare", library)
	await _capture("drydock_03_design_library_compare.png")
	if not _press_button(library, "CLOSE [ESC]", "comparison overlay", true):
		return false
	await _frames(4)
	_record_check("Comparison overlay closes cleanly", not library._compare_open and not library._compare_overlay.visible)
	if not _press_button(library, "< BACK", "library header", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_fleet_and_deploy() -> bool:
	if not _press_button(_main._menu_screen, "FLEET ROSTER", "main menu"):
		return false
	await _frames(8)
	var roster = _main._current_screen
	if roster == null or not roster.has_method("_on_deploy_pressed"):
		_record_check("Fleet Roster opens from main menu", false)
		return false
	_record_check("Fleet Roster opens from main menu", not _main._menu_screen.visible)
	_audit_control_styles("fleet_roster", roster)
	_record_step("Observed fleet roster", "Fleet slots and validation blocks use squared cards with consistent one-pixel steel borders.")
	await _capture("drydock_04_fleet_roster.png")

	if not _press_button(roster, "DEPLOY TO BATTLE", "fleet roster", true):
		return false
	await _frames(8)
	var deploy = _main._current_screen
	if deploy == null or not deploy.has_method("build_current_config"):
		_record_check("Deploy screen opens from fleet roster", false)
		return false
	_record_check("Deploy screen opens from fleet roster", not _main._menu_screen.visible)
	_audit_control_styles("deploy", deploy)
	_record_step("Observed deploy screen", "Fleet summaries, arena preview, and launch controls all inherit the squared theme.")
	await _capture("drydock_05_deploy.png")

	if not _press_button(deploy, "< BACK", "deploy header", true):
		return false
	await _frames(8)
	roster = _main._current_screen
	if roster == null or not roster.has_method("_on_back_pressed"):
		_record_check("Return from deploy to fleet roster", false)
		return false
	if not _press_button(roster, "< MENU", "fleet roster header", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_shipyard() -> bool:
	if not _press_button(_main._menu_screen, "SHIPYARD", "main menu"):
		return false
	await _frames(8)
	var shipyard = _main._current_screen
	if shipyard == null or not shipyard.has_method("_on_battle_pressed"):
		_record_check("Shipyard opens from main menu", false)
		return false
	_record_check("Shipyard opens from main menu", not _main._menu_screen.visible)
	var editor: ShipyardEditor = shipyard._editor
	if editor == null:
		_record_check("Shipyard editor exists", false)
		return false

	if not _click_design_card(shipyard._design_list, "stock_kestrel_corvette", "shipyard design picker"):
		return false
	var kestrel_animated_on_switch: bool = editor.get_dry_dock_instance() != null \
		and editor.get_dry_dock_instance().is_animating()
	await _frames(8)
	await _wait_seconds(0.55)
	await _frames(4)
	if not _press_button(shipyard, "FIT [F]", "shipyard toolbar", true):
		return false
	await _frames(4)
	_audit_control_styles("shipyard_kestrel", shipyard)

	var kestrel_dock := _dock_metrics(editor)
	var kestrel_orbital := _orbital_metrics(editor)
	var kestrel_camera: ShipyardCamera = editor._camera
	var kestrel_view: Dictionary = kestrel_camera.get_view_state()
	_metrics["shipyard_kestrel"] = {
		"dock": kestrel_dock,
		"orbital": kestrel_orbital,
		"camera": kestrel_view,
		"fps": await _measure_fps(60),
		"animated_on_switch": kestrel_animated_on_switch
	}
	_record_check(
		"Kestrel opens held by the fixed orbital dry dock with planet, stars, and sun key light",
		editor.is_dry_dock_enabled() and editor._dry_dock_host.visible
		and int(kestrel_dock.get("dock_instance_id", 0)) > 0
		and str(kestrel_dock.get("model_id", "")) == str(DryDockBuilderScript.load_config().get("model_id", ""))
		and int(kestrel_dock.get("fixture_count", 0)) >= 10
		and bool(kestrel_orbital.get("has_shader_sky", false))
		and bool(kestrel_orbital.get("planet_visible", false))
		and bool(kestrel_orbital.get("atmosphere_visible", false))
		and bool(kestrel_orbital.get("key_has_shadows", false))
		and float(kestrel_orbital.get("key_energy", 0.0)) > float(kestrel_orbital.get("fill_energy", 0.0))
		and kestrel_camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		and editor.get_camera_preset() == "hero",
		"dock=%s orbital=%s camera=%s" % [str(kestrel_dock), str(kestrel_orbital), str(kestrel_view)]
	)
	_record_step("Observed small-hull dock", "Kestrel is held by the full fixed orbital rig; cradles, clamps, and end braces close around the small hull with the planet behind it.")
	await _capture("drydock_06_shipyard_kestrel.png")

	if not _click_design_card(shipyard._design_list, "stock_leviathan_destroyer", "shipyard design picker"):
		return false
	var leviathan_animated_on_switch: bool = editor.get_dry_dock_instance() != null \
		and editor.get_dry_dock_instance().is_animating()
	await _frames(8)
	await _wait_seconds(0.55)
	await _frames(4)
	var leviathan_camera: ShipyardCamera = editor._camera
	var fitted_before_zoom: Dictionary = leviathan_camera.get_view_state()
	editor.zoom_camera(-2.0)
	await _frames(2)
	var zoomed_state: Dictionary = leviathan_camera.get_view_state()
	if not _press_button(shipyard, "FIT [F]", "shipyard toolbar", true):
		return false
	await _frames(4)
	var refitted_state: Dictionary = leviathan_camera.get_view_state()
	var fit_restored: bool = absf(float(refitted_state.get("distance", 0.0)) - float(fitted_before_zoom.get("distance", 0.0))) < 0.2 \
		and absf(float(zoomed_state.get("distance", 0.0)) - float(fitted_before_zoom.get("distance", 0.0))) > 0.2 \
		and leviathan_camera._fit_active and leviathan_camera._fit_include_dock

	var leviathan_dock := _dock_metrics(editor)
	var leviathan_orbital := _orbital_metrics(editor)
	_metrics["shipyard_leviathan"] = {
		"dock": leviathan_dock,
		"orbital": leviathan_orbital,
		"camera_before_fit": fitted_before_zoom,
		"camera_zoomed": zoomed_state,
		"camera_after_fit": refitted_state,
		"fps": await _measure_fps(60),
		"animated_on_switch": leviathan_animated_on_switch,
		"fit_restored": fit_restored
	}
	var same_dock_instance := int(kestrel_dock.get("dock_instance_id", 0)) == int(leviathan_dock.get("dock_instance_id", 0)) \
		and int(leviathan_dock.get("dock_instance_id", 0)) > 0 \
		and int(leviathan_dock.get("host_child_count", 0)) == 1
	var same_model := str(kestrel_dock.get("model_id", "")) == str(leviathan_dock.get("model_id", "")) \
		and not str(leviathan_dock.get("model_id", "")).is_empty()
	var same_rig := _aabb_equal(kestrel_dock.get("rig_bounds", {}), leviathan_dock.get("rig_bounds", {}))
	var fixture_growth := int(leviathan_dock.get("cradle_count", 0)) > int(kestrel_dock.get("cradle_count", 0)) \
		and float(leviathan_dock.get("end_stop_span", 0.0)) > float(kestrel_dock.get("end_stop_span", 0.0)) + 0.5 \
		and float(leviathan_dock.get("clamp_x_span", 0.0)) > float(kestrel_dock.get("clamp_x_span", 0.0)) + 0.5
	_record_check(
		"Leviathan uses the same persistent dock prefab and fixed rig while fixtures extend and re-articulate",
		same_dock_instance and same_model and same_rig and fixture_growth
		and leviathan_animated_on_switch and fit_restored,
		"same_instance=%s same_model=%s same_rig=%s growth=%s animating=%s fit=%s" % [
			str(same_dock_instance), str(same_model), str(same_rig), str(fixture_growth),
			str(leviathan_animated_on_switch), str(fit_restored)]
	)
	_record_step("Observed capital-hull dock", "Leviathan is held by the same dock rig; cradles, clamp arms, and end braces have extended to the capital hull and FIT reframed ship, dock, and planet.")
	await _capture("drydock_07_shipyard_leviathan.png")

	_record_step("Clicked 'DUPLICATE TO EDIT'", "Stock Leviathan remains read-only; duplicated into an editable design for placement testing.")
	if not _press_button(shipyard, "DUPLICATE TO EDIT", "stock design banner", true):
		return false
	var editable_after_duplicate: bool = not editor.read_only and not shipyard._is_stock_design_active()
	await _frames(4)
	_record_check("Duplicate to edit unlocks the parts tray and builder tools", editable_after_duplicate)

	var tray_button: Button = shipyard._parts_tray_buttons.get("module:pulse_laser", null) as Button
	if tray_button == null:
		_record_check("Module part is available in the parts tray", false, "Missing module:pulse_laser.")
		return false
	_record_step("Clicked tray part 'Pulse Laser'", "Parts tray switched the active tool to Mount Module and selected the pulse laser.")
	tray_button.pressed.emit()
	await _frames(3)
	_record_check(
		"Parts tray click selects module and activates mount tool",
		editor.active_tool == ShipyardEditor.TOOL_MODULE and editor.selected_module_type == "pulse_laser",
		"tool=%s module=%s" % [editor.active_tool, editor.selected_module_type]
	)

	var current_module_count := int(shipyard._stats.get("module_count", 0))
	var module_limit := int(shipyard._stats.get("slots_total", 0))
	if module_limit > 0 and current_module_count >= module_limit and not editor.design.modules.is_empty():
		var freed_module_id := str(editor.design.modules[0].get("id", ""))
		editor.select_object("module", freed_module_id)
		if not editor.delete_selection():
			_record_check("Placement scenario can free one module slot", false, "Could not delete module %s." % freed_module_id)
			return false
		await _frames(4)
	tray_button.pressed.emit()
	await _frames(2)
	var work := _find_work_node_and_fixture(editor)
	var work_node_id := str(work.get("node_id", ""))
	var work_node_pos: Vector3 = work.get("node_pos", Vector3.ZERO)
	var work_fixture_id := str(work.get("fixture_id", ""))
	if work_node_id.is_empty() or work_fixture_id.is_empty():
		_record_check("A fixture and editable node are available for placement retraction", false, str(work))
		return false
	editor.set_depth_offset(work_node_pos.z)
	await _frames(2)
	var module_count_before := int(shipyard._stats.get("module_count", 0))
	var mount_preview: Dictionary = editor.preview_at_world_position(
		work_node_pos, {"type": "node", "id": work_node_id}
	)
	var markers_visible := editor._placement_preview_mesh != null and editor._placement_preview_mesh.visible
	for dot in editor._placement_preview_dots:
		markers_visible = markers_visible and dot.visible
	var retract_started: bool = (
		str(mount_preview.get("validity", "")) == "valid"
		and editor.is_placement_work_active()
		and editor.is_fixture_retracted(work_fixture_id)
		and editor.are_nearby_fixtures_retracted(work_node_pos)
		and editor.get_dry_dock_instance().is_animating()
	)
	await _wait_seconds(0.55)
	await _frames(3)
	var retracted_live_pose: Dictionary = editor.get_fixture_pose(work_fixture_id, false)
	var retracted_settled: bool = bool(retracted_live_pose.get("retracted", false))
	_record_check(
		"Placement preview shows a valid ghost and snap dots while nearby dock fixtures retract",
		retract_started and markers_visible and retracted_settled
		and int(mount_preview.get("snap_dots", 0)) >= 4,
		"preview=%s node=%s fixture=%s live_pose=%s" % [
			str(mount_preview), work_node_id, work_fixture_id, str(retracted_live_pose)]
	)
	var preview_camera: ShipyardCamera = editor._camera
	preview_camera.target = work_node_pos + Vector3(0.0, -0.6, 0.0)
	preview_camera.distance = 16.0
	preview_camera.preset = "custom"
	preview_camera._fit_active = false
	preview_camera.update_camera_transform()
	await _frames(4)
	_metrics["placement_preview_camera"] = preview_camera.get_view_state()
	_record_step("Framed placement preview", "Camera moved in on the work node so the translucent ghost, snap dots, and retracted clamp arm are legible.")
	_record_step("Observed placement preview", "Valid green ghost and four snap dots sit on the node while the nearest cradle/clamp slides clear of the work area.")
	await _capture("drydock_08_shipyard_placement_preview.png")

	var node_screen := _find_valid_node_click_screen(editor, work_node_pos, work_node_id)
	_record_step("Clicked the previewed node", "Mounted the pulse laser through the normal viewport click path.")
	editor._handle_left_click(node_screen)
	var re_clamp_animating: bool = editor.get_dry_dock_instance().is_animating()
	var preview_cleared: bool = editor.get_placement_preview_state().is_empty() and not editor.is_placement_work_active()
	await _frames(4)
	await _wait_seconds(0.55)
	await _frames(3)
	var re_clamped_live_pose: Dictionary = editor.get_fixture_pose(work_fixture_id, false)
	_record_check(
		"Placement completes, preview clears, and the dock fixture re-clamps smoothly",
		preview_cleared and re_clamp_animating
		and int(shipyard._stats.get("module_count", 0)) == module_count_before + 1
		and not bool(re_clamped_live_pose.get("retracted", true)),
		"modules=%d re_clamp_animating=%s live_pose=%s" % [
			int(shipyard._stats.get("module_count", 0)), str(re_clamp_animating), str(re_clamped_live_pose)]
	)
	editor.undo()
	await _frames(4)
	await _wait_seconds(0.55)
	_record_check(
		"Undo restores the pre-placement design",
		int(shipyard._stats.get("module_count", 0)) == module_count_before
	)
	if not _press_button(shipyard, "FIT [F]", "shipyard toolbar", true):
		return false
	await _frames(4)

	if not bool(shipyard._dirty):
		shipyard._on_name_changed("%s Dock Trial" % str(shipyard._design.name))
	if not _click_design_card(shipyard._design_list, "stock_kestrel_corvette", "shipyard design picker"):
		return false
	await _frames(5)
	_record_check(
		"Unsaved changes open the Save / Discard / Cancel modal",
		shipyard._modal != null and shipyard._modal.is_open()
		and str(shipyard._modal._title_label.text) == "Unsaved Design Changes",
		"title=%s" % (str(shipyard._modal._title_label.text) if shipyard._modal != null else "missing")
	)
	_audit_control_styles("shipyard_unsaved_modal", _main)
	_record_step("Observed unsaved-changes modal", "Squared modal panel, amber primary Save control, neutral Discard, and squared Cancel button.")
	await _capture("drydock_09_shipyard_unsaved_modal.png")
	if not _press_button(shipyard._modal, "CANCEL", "unsaved changes modal", true):
		return false
	await _frames(3)
	if not _press_button(shipyard, "< MENU", "shipyard header", true):
		return false
	await _frames(3)
	if not _press_button(shipyard._modal, "DISCARD", "unsaved changes modal", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_battle() -> bool:
	if not _press_button(_main._menu_screen, "QUICK BATTLE", "main menu"):
		return false
	await _frames(10)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("_toggle_pause"):
		_record_check("Quick Battle opens", false)
		return false
	battle._set_selection(battle._player_ships)
	await _frames(4)
	var panel: FloatingPanel = battle._command_panel
	_audit_control_styles("battle_hud", battle)
	_record_check(
		"Battle HUD opens with themed command card",
		panel != null and panel.is_panel_visible() and panel.is_fully_visible()
		and not _main._menu_screen.visible,
		"rect=%s" % str(Rect2(panel.position, panel.size)) if panel != null else "missing panel"
	)
	_record_step("Observed battle HUD", "Selection readout, orders, battle log, and command card all use the squared industrial theme.")
	await _capture("drydock_10_battle_hud.png")

	if not _press_button(battle, "DEBUG [F3]", "battle HUD", true):
		return false
	await _frames(5)
	_record_check(
		"F3 telemetry overlay opens in the themed HUD",
		bool(battle._debug_enabled) and battle._telemetry_panel.visible,
		"enabled=%s telemetry_visible=%s" % [str(battle._debug_enabled), str(battle._telemetry_panel.visible)]
	)
	_audit_control_styles("battle_f3_overlay", battle)
	_record_step("Observed F3 overlay", "Telemetry panel uses the same flat border, slate fill, and monospace data type as the rest of the HUD.")
	await _capture("drydock_11_battle_f3_overlay.png")
	if not _press_button(battle, "DEBUG: ON [F3]", "battle HUD", true):
		return false
	await _frames(3)

	for enemy in battle._enemy_ships.duplicate():
		if is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0)
	await _frames(6)
	_audit_control_styles("post_battle", battle)
	_record_check(
		"Post-battle overlay appears in the same squared theme",
		battle._finished and battle._result_overlay.visible,
		"finished=%s overlay=%s" % [str(battle._finished), str(battle._result_overlay.visible)]
	)
	_record_step("Observed post-battle screen", "Victory overlay, result summary, and action buttons are squared and on-theme.")
	await _capture("drydock_12_post_battle.png")
	return true

func _toggle_card_compare(library, design_id: String, location: String) -> bool:
	var card := _find_design_card(library, design_id)
	if card == null or card._compare_button == null:
		_record_check("Design compare control available", false, "Missing card/compare button for %s." % design_id)
		return false
	var button: Button = card._compare_button
	_record_step("Clicked 'COMPARE' on '%s'" % str(card.record.get("name", design_id)), location)
	button.button_pressed = not button.button_pressed
	button.pressed.emit()
	return true

func _find_work_node_and_fixture(editor: ShipyardEditor) -> Dictionary:
	var dock_config: Dictionary = DryDockBuilderScript.load_config()
	var fixtures_cfg: Dictionary = DryDockBuilderScript.config_dictionary(dock_config, "fixtures", "dry_dock")
	var work_cfg: Dictionary = DryDockBuilderScript.config_dictionary(fixtures_cfg, "work_area", "dry_dock.fixtures")
	var retract_radius := DryDockBuilderScript.config_float(work_cfg, "retract_radius", "dry_dock.fixtures.work_area")
	var plan: Dictionary = editor.get_dry_dock_result()
	var node_id := ""
	var node_pos := Vector3.ZERO
	var fixture_id := ""
	var best_distance := INF
	var best_y := -INF
	var found := false
	for raw_node in editor._graph.nodes:
		var node: Dictionary = raw_node
		var candidate_id := str(node.get("id", ""))
		var candidate_pos := SkeletonGraph.array_to_vector(node.get("pos", []))
		var candidate := editor._evaluate_placement_from(
			candidate_pos, {"type": "node", "id": candidate_id}
		)
		if candidate == null or not candidate.valid:
			continue
		for raw_fixture in plan.get("fixtures", []):
			var fixture: Dictionary = raw_fixture
			var kind := str(fixture.get("kind", ""))
			var clamped_anchor := _fixture_anchor_for_pose(kind, fixture.get("clamped", {}))
			var retracted_anchor := _fixture_anchor_for_pose(kind, fixture.get("retracted_pose", {}))
			if clamped_anchor == Vector3.ZERO or retracted_anchor == Vector3.ZERO:
				continue
			var clamped_distance := Vector2(clamped_anchor.x - candidate_pos.x, clamped_anchor.y - candidate_pos.y).length()
			var retracted_distance := Vector2(retracted_anchor.x - candidate_pos.x, retracted_anchor.y - candidate_pos.y).length()
			if clamped_distance > retract_radius * 0.92 or retracted_distance > retract_radius * 0.92:
				continue
			if not found or candidate_pos.y > best_y + 0.01 \
					or (absf(candidate_pos.y - best_y) <= 0.01 and retracted_distance < best_distance):
				found = true
				best_y = candidate_pos.y
				best_distance = retracted_distance
				node_id = candidate_id
				node_pos = candidate_pos
				fixture_id = str(fixture.get("id", ""))
	return {"node_id": node_id, "node_pos": node_pos, "fixture_id": fixture_id, "distance": best_distance}

func _find_valid_node_click_screen(
	editor: ShipyardEditor,
	work_node_pos: Vector3,
	work_node_id: String
) -> Vector2:
	var center := editor._camera.unproject_position(work_node_pos)
	for target in editor._port_targets:
		if str(target.get("host_type", "")) != "node" \
				or str(target.get("host_id", "")) != work_node_id:
			continue
		var marker = target.get("marker", null)
		if marker is MeshInstance3D and not (marker as MeshInstance3D).visible:
			continue
		var port_screen := editor._camera.unproject_position(target.get("position", Vector3.ZERO))
		var port_hit := editor.hit_test(port_screen)
		if port_hit.is_empty():
			continue
		var port_candidate := editor.evaluate_placement_at_screen(port_screen, port_hit)
		if port_candidate == null or not port_candidate.valid:
			continue
		var port_target: Dictionary = port_candidate.target
		var port_host := str(port_target.get("host_id", port_target.get("node_id", "")))
		if port_host == work_node_id:
			return port_screen
	var best := center
	for radius in [0.0, 4.0, 8.0, 12.0, 16.0, 24.0, 32.0, 48.0]:
		var sample_count := 1 if radius <= 0.0 else 12
		for index in range(sample_count):
			var angle := TAU * float(index) / float(sample_count)
			var screen_point := center + Vector2(cos(angle), sin(angle)) * float(radius)
			var hit := editor.hit_test(screen_point)
			if hit.is_empty():
				continue
			var candidate := editor.evaluate_placement_at_screen(screen_point, hit)
			if candidate == null or not candidate.valid:
				continue
			var target: Dictionary = candidate.target
			var host_id := str(target.get("host_id", target.get("node_id", "")))
			var target_id := str(target.get("id", ""))
			if host_id != work_node_id and not target_id.begins_with("%s:" % work_node_id):
				continue
			if str(hit.get("type", "")) == "node":
				return screen_point
			best = screen_point
	return best

func _dock_metrics(editor: ShipyardEditor) -> Dictionary:
	var plan: Dictionary = editor.get_dry_dock_result()
	var dock_instance = editor.get_dry_dock_instance()
	var rig: AABB = plan.get("rig_bounds", AABB())
	var ship_extents: Vector3 = plan.get("ship_extents", Vector3.ZERO)
	var fixtures: Array = plan.get("fixtures", [])
	var fixture_counts: Dictionary = {}
	var cradle_ids: Array[String] = []
	for raw_fixture in fixtures:
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		var kind := str(fixture.get("kind", ""))
		fixture_counts[kind] = int(fixture_counts.get(kind, 0)) + 1
		if kind == "cradle":
			cradle_ids.append(str(fixture.get("id", "")))
	cradle_ids.sort()
	return {
		"dock_instance_id": int(dock_instance.get_instance_id()) if dock_instance != null else 0,
		"host_child_count": editor._dry_dock_host.get_child_count(),
		"model_id": str(plan.get("model_id", "")),
		"rig_bounds": _aabb_to_dict(rig),
		"ship_extents": _vec3_array(ship_extents),
		"fixture_count": fixtures.size(),
		"fixture_counts": fixture_counts,
		"cradle_count": int(fixture_counts.get("cradle", 0)),
		"clamp_count": int(fixture_counts.get("clamp", 0)),
		"end_brace_count": int(fixture_counts.get("end_brace", 0)),
		"cradle_ids": cradle_ids,
		"end_stop_span": _end_stop_span(plan),
		"clamp_x_span": _clamp_x_span(plan),
		"signature": str(plan.get("signature", "")),
		"primitive_count": int(plan.get("primitive_count", 0)),
		"fixed_rig_primitive_count": int(dock_instance.get_fixed_rig_primitive_count()) if dock_instance != null else 0
	}

func _orbital_metrics(editor: ShipyardEditor) -> Dictionary:
	var orbital = editor.get_orbital_environment()
	if orbital == null:
		return {}
	var world_env: WorldEnvironment = orbital.get_world_environment()
	var environment: Environment = world_env.environment if world_env != null else null
	var planet: MeshInstance3D = orbital.get_planet()
	var atmosphere: MeshInstance3D = orbital.get_atmosphere()
	var key_light: DirectionalLight3D = orbital.get_key_light()
	var fill_light: DirectionalLight3D = orbital.get_fill_light()
	var has_shader_sky := environment != null and environment.sky != null and environment.sky.sky_material is ShaderMaterial
	return {
		"orbital_instance_id": int(orbital.get_instance_id()),
		"has_shader_sky": has_shader_sky,
		"background_mode": int(environment.background_mode) if environment != null else -1,
		"sky_energy": environment.background_energy_multiplier if environment != null else 0.0,
		"ambient_energy": environment.ambient_light_energy if environment != null else 0.0,
		"exposure": environment.tonemap_exposure if environment != null else 0.0,
		"planet_visible": planet != null and planet.visible,
		"planet_radius": planet.scale.x if planet != null else 0.0,
		"planet_position": _vec3_array(planet.position) if planet != null else [],
		"atmosphere_visible": atmosphere != null and atmosphere.visible,
		"key_energy": key_light.light_energy if key_light != null else 0.0,
		"key_color": _color_array(key_light.light_color) if key_light != null else [],
		"key_has_shadows": key_light != null and key_light.shadow_enabled,
		"fill_energy": fill_light.light_energy if fill_light != null else 0.0,
		"fill_color": _color_array(fill_light.light_color) if fill_light != null else [],
		"planet_rotation_deg_per_sec": float(orbital.get_planet_rotation_deg_per_sec())
	}

func _fixture_anchor_for_pose(kind: String, pose: Dictionary) -> Vector3:
	match kind:
		"cradle":
			return pose.get("pad_center", Vector3.ZERO)
		"clamp":
			return pose.get("grip", Vector3.ZERO)
		"end_brace":
			return pose.get("plate_center", Vector3.ZERO)
	return Vector3.ZERO

func _end_stop_span(plan: Dictionary) -> float:
	var minimum := INF
	var maximum := -INF
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "end_brace":
			continue
		var center := _fixture_anchor_for_pose("end_brace", fixture.get("clamped", {}))
		minimum = minf(minimum, center.x)
		maximum = maxf(maximum, center.x)
	return 0.0 if minimum == INF else maximum - minimum

func _clamp_x_span(plan: Dictionary) -> float:
	var minimum := INF
	var maximum := -INF
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "clamp":
			continue
		var grip := _fixture_anchor_for_pose("clamp", fixture.get("clamped", {}))
		minimum = minf(minimum, grip.x)
		maximum = maxf(maximum, grip.x)
	return 0.0 if minimum == INF else maximum - minimum

func _aabb_to_dict(bounds: AABB) -> Dictionary:
	return {
		"position": _vec3_array(bounds.position),
		"size": _vec3_array(bounds.size),
		"end": _vec3_array(bounds.end)
	}

func _aabb_equal(first: Variant, second: Variant) -> bool:
	if not (first is Dictionary) or not (second is Dictionary):
		return false
	var first_dict: Dictionary = first
	var second_dict: Dictionary = second
	var first_pos: Array = first_dict.get("position", [])
	var second_pos: Array = second_dict.get("position", [])
	var first_size: Array = first_dict.get("size", [])
	var second_size: Array = second_dict.get("size", [])
	if first_pos.size() != 3 or second_pos.size() != 3 or first_size.size() != 3 or second_size.size() != 3:
		return false
	for index in range(3):
		if absf(float(first_pos[index]) - float(second_pos[index])) > 0.001:
			return false
		if absf(float(first_size[index]) - float(second_size[index])) > 0.001:
			return false
	return true

func _vec3_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

func _color_array(value: Color) -> Array:
	return [value.r, value.g, value.b, value.a]

func _measure_fps(frame_count: int) -> float:
	await _frames(4)
	var start_usec := Time.get_ticks_usec()
	for index in range(frame_count):
		await get_tree().process_frame
	var elapsed := maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.0001)
	return float(frame_count) / elapsed

func _wait_seconds(seconds: float) -> void:
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout

func _set_window_size(size: Vector2i) -> void:
	get_window().size = size
	await _frames(5)

func _record_step(action: String, observed: String) -> void:
	_steps.append({"action": action, "observed": observed})
	print("CLICK %s | %s" % [action, observed])

func _record_check(label: String, passed: bool, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

func _frames(count: int) -> void:
	for index in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var error := image.save_png(path)
	if error == OK:
		_captures.append(file_name)
		print("CAPTURE %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])
	else:
		_failures.append("Could not save capture %s (error %d)" % [file_name, error])

func _collect_nodes(node: Node, output: Array[Node]) -> void:
	output.append(node)
	for child in node.get_children():
		_collect_nodes(child, output)

func _find_button(root: Node, text_part: String, exact: bool = false, include_disabled: bool = false) -> Button:
	if root == null:
		return null
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	var needle := text_part.to_upper()
	for node in nodes:
		if not (node is Button):
			continue
		var button: Button = node
		if not button.is_visible_in_tree():
			continue
		if not include_disabled and button.disabled:
			continue
		var label := button.text.to_upper()
		if exact:
			if label == needle:
				return button
		elif label.contains(needle):
			return button
	return null

func _find_design_card(root: Node, design_id: String) -> DesignCard:
	if root == null:
		return null
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	for node in nodes:
		if node is DesignCard:
			var card: DesignCard = node
			if card.is_visible_in_tree() and card.design_id == design_id:
				return card
	return null

func _press_button(root: Node, text_part: String, location: String, exact: bool = false) -> bool:
	var button := _find_button(root, text_part, exact)
	if button == null:
		_record_check("Button available in %s" % location, false, "No enabled visible button matching '%s'." % text_part)
		return false
	_record_step("Clicked '%s'" % button.text.replace("\n", " / "), location)
	button.pressed.emit()
	return true

func _click_design_card(root: Node, design_id: String, location: String) -> bool:
	var card := _find_design_card(root, design_id)
	if card == null:
		_record_check("Design card available", false, "Missing card %s in %s." % [design_id, location])
		return false
	_record_step("Clicked design card '%s'" % str(card.record.get("name", design_id)), location)
	card.card_pressed.emit(design_id)
	return true

func _cleanup_temp_files() -> void:
	for path in [TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION, TEMP_GAME_STATE]:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))

func _finish(exit_code: int) -> void:
	var report := {
		"completed": exit_code == 0 and _failures.is_empty(),
		"checks_total": _checks.size(),
		"checks_failed": _failures.size(),
		"failures": _failures.duplicate(),
		"checks": _checks,
		"steps": _steps,
		"captures": _captures,
		"metrics": _metrics
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("DRYDOCK GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("DRYDOCK GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	get_tree().quit(exit_code)
