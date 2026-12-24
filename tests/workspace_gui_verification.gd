extends Node

const MainScene = preload("res://scenes/main.tscn")
const ShipyardBindingsScript = preload("res://scripts/shipbuilding/binding_table.gd")
const CutawayStateScript = preload("res://scripts/shipbuilding/cutaway_state.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")
const BulkReroutePreviewScript = preload("res://scripts/shipbuilding/bulk_reroute_preview.gd")
const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/workspace_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/workspace_designs.json"
const TEMP_FLEETS := "res://.userdata/workspace_fleets.json"
const TEMP_LEGACY := "res://.userdata/workspace_legacy.json"
const TEMP_SESSION := "res://.userdata/workspace_session.json"
const TEMP_GAME_STATE := "res://.userdata/workspace_game_designs.json"
const THEME_STYLEBOX_NAMES := ["normal", "hover", "pressed", "disabled", "focus", "panel", "background", "fill"]

var _main = null
var _checks: Array[Dictionary] = []
var _failures: Array[String] = []
var _captures: Array[String] = []
var _steps: Array[Dictionary] = []
var _metrics: Dictionary = {}
var _controls_audited: int = 0
var _stylebox_overrides: int = 0
var _rounded_stylebox_overrides: int = 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_remove_previous_captures()
	_cleanup_temp_files()
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()
	if DisplayServer.get_name() == "headless":
		_record_check("Workspace GUI verification runs windowed", false, "DisplayServer reports headless.")
		await _finish(1)
		return
	get_window().size = Vector2i(1600, 900)
	await _frames(5)

	var fixtures := _create_fixtures()
	if fixtures.is_empty():
		await _finish(1)
		return
	var cutaway_id := str(fixtures.get("cutaway_id", ""))
	var bulk_id := str(fixtures.get("bulk_id", ""))
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(12)
	_main._show_shipyard()
	await _frames(10)
	var shipyard = _main._current_screen
	if shipyard == null or shipyard._editor == null:
		_record_check("Shipyard opens for workspace verification", false, "No shipyard screen.")
		await _finish(1)
		return
	_audit_control_styles("shipyard_open")
	shipyard.open_design(cutaway_id)
	await _frames(10)
	var editor: ShipyardEditor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	await _frames(4)

	# --- Phase A: binding audit, view triad, CAD navigation ---
	var table: Dictionary = ShipyardBindingsScript.load_table("res://data/shipyard_bindings.json", true)
	var binding_validation: Dictionary = ShipyardBindingsScript.validate(table)
	_record_check(
		"Data-driven binding table has no collisions and Q/E roll is removed",
		not table.is_empty() and bool(binding_validation.get("ok", false))
			and (binding_validation.get("collisions", []) as Array).is_empty()
			and ShipyardBindingsScript.action_for_key(table, KEY_Q, false, false, false) == ""
			and ShipyardBindingsScript.action_for_key(table, KEY_E, false, false, false) == "view.explode"
			and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_MIDDLE", "drag", false, false, false) == "camera.orbit_mmb"
			and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_MIDDLE", "drag", false, true, false) == "camera.pan_shift_drag",
		str(binding_validation)
	)
	var triad = editor._view_triad
	var face_rects: Dictionary = triad.get_face_rects()
	var axes_before: Dictionary = triad.get_axis_vectors()
	_record_check(
		"View triad exists with projected axes and TOP/SIDE/FRONT faces",
		triad != null and face_rects.has("top") and face_rects.has("side") and face_rects.has("front")
			and axes_before.has("x") and axes_before.has("y") and axes_before.has("z"),
		"faces=%s" % str(face_rects.keys())
	)
	await _capture("workspace_01_triad.png")
	var axis_x_before: Vector2 = (axes_before.get("x", {}) as Dictionary).get("screen", Vector2.ZERO)
	editor.orbit_camera(40.0, -16.0)
	await _frames(2)
	var axes_after: Dictionary = triad.get_axis_vectors()
	var axis_x_after: Vector2 = (axes_after.get("x", {}) as Dictionary).get("screen", Vector2.ZERO)
	triad.simulate_face_click("top")
	await _frames(2)
	var triad_top_ok: bool = editor.get_camera_preset() == "top" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	triad.simulate_face_click("side")
	await _frames(2)
	var triad_side_ok: bool = editor.get_camera_preset() == "side" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	triad.simulate_face_click("front")
	await _frames(2)
	var triad_front_ok: bool = editor.get_camera_preset() == "front" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	var roll_before: float = editor._camera.roll
	var basis_before: Basis = editor._camera.global_transform.basis
	triad.simulate_roll_drag(0.4)
	await _frames(2)
	var triad_roll_ok: bool = absf(angle_difference(roll_before, editor._camera.roll)) > 0.35 \
		and not editor._camera.global_transform.basis.is_equal_approx(basis_before)
	triad.simulate_hero_double_click()
	await _frames(2)
	var triad_reset_ok: bool = editor.get_camera_preset() == "hero" \
		and editor._camera.projection == Camera3D.PROJECTION_PERSPECTIVE \
		and absf(editor._camera.roll) < 0.001
	_record_check(
		"Triad faces trigger presets, live axis projection follows the camera, ring drag rolls, and double-click resets HERO",
		axis_x_before.distance_to(axis_x_after) > 0.02
			and triad_top_ok and triad_side_ok and triad_front_ok and triad_roll_ok and triad_reset_ok,
		"axis_shift=%.3f roll=%.2f" % [axis_x_before.distance_to(axis_x_after), editor._camera.roll]
	)
	_record_step("Triad checked", "Projected axes tracked live basis; TOP/SIDE/FRONT, ring roll, and HERO double-click reset all responded.")

	# CAD nav: MMB orbit, Shift+MMB pan, RMB alternate orbit, aliases, wheel zoom.
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	var center: Vector2 = editor._viewport_container.size * 0.5
	var yaw_before_mmb: float = editor._camera.yaw
	_mouse_button(editor, MOUSE_BUTTON_MIDDLE, true, center)
	_mouse_motion(editor, center + Vector2(26.0, 0.0), Vector2(26.0, 0.0), MOUSE_BUTTON_MASK_MIDDLE)
	_mouse_button(editor, MOUSE_BUTTON_MIDDLE, false, center + Vector2(26.0, 0.0))
	var mmb_orbit_ok: bool = not is_equal_approx(editor._camera.yaw, yaw_before_mmb) and editor.get_camera_preset() == "custom"
	var target_before_pan: Vector3 = editor._camera.target
	_mouse_button(editor, MOUSE_BUTTON_MIDDLE, true, center, true)
	_mouse_motion(editor, center + Vector2(18.0, 0.0), Vector2(18.0, 0.0), MOUSE_BUTTON_MASK_MIDDLE)
	_mouse_button(editor, MOUSE_BUTTON_MIDDLE, false, center + Vector2(18.0, 0.0), true)
	var shift_mmb_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_pan)
	var yaw_before_rmb: float = editor._camera.yaw
	_mouse_button(editor, MOUSE_BUTTON_RIGHT, true, center)
	_mouse_motion(editor, center + Vector2(15.0, 0.0), Vector2(15.0, 0.0), MOUSE_BUTTON_MASK_RIGHT)
	_mouse_button(editor, MOUSE_BUTTON_RIGHT, false, center + Vector2(15.0, 0.0))
	var rmb_orbit_ok: bool = not is_equal_approx(editor._camera.yaw, yaw_before_rmb)
	var target_before_alt: Vector3 = editor._camera.target
	_mouse_button(editor, MOUSE_BUTTON_LEFT, true, center, false, true)
	_mouse_motion(editor, center + Vector2(12.0, 0.0), Vector2(12.0, 0.0), MOUSE_BUTTON_MASK_LEFT)
	_mouse_button(editor, MOUSE_BUTTON_LEFT, false, center + Vector2(12.0, 0.0), false, true)
	var alt_left_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_alt)
	var target_before_shift_left: Vector3 = editor._camera.target
	_mouse_button(editor, MOUSE_BUTTON_LEFT, true, center, true)
	_mouse_motion(editor, center + Vector2(10.0, 0.0), Vector2(10.0, 0.0), MOUSE_BUTTON_MASK_LEFT)
	_mouse_button(editor, MOUSE_BUTTON_LEFT, false, center + Vector2(10.0, 0.0), true)
	var shift_left_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_shift_left)
	var distance_before_wheel: float = editor._camera.distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = center
	editor._on_viewport_input(wheel)
	var wheel_zoom_ok: bool = editor._camera.distance < distance_before_wheel
	_record_check(
		"CAD navigation matches the documented scheme and aliases",
		mmb_orbit_ok and shift_mmb_pan_ok and rmb_orbit_ok and alt_left_pan_ok and shift_left_pan_ok and wheel_zoom_ok,
		"mmb=%s shift_mmb=%s rmb=%s alt_left=%s shift_left=%s wheel=%s" % [
			str(mmb_orbit_ok), str(shift_mmb_pan_ok), str(rmb_orbit_ok), str(alt_left_pan_ok), str(shift_left_pan_ok), str(wheel_zoom_ok)]
	)
	await _capture("workspace_02_cad_nav.png")
	# RMB+wheel placement depth and [ ] stepping.
	editor.set_camera_preset("hero")
	editor.set_work_plane(ShipyardEditor.WORK_PLANE_FRONT)
	editor.set_depth_offset(0.0)
	editor.set_tool(ShipyardEditor.TOOL_PANEL)
	_mouse_button(editor, MOUSE_BUTTON_RIGHT, true, center)
	var right_wheel := InputEventMouseButton.new()
	right_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	right_wheel.pressed = true
	right_wheel.position = center
	right_wheel.button_mask = MOUSE_BUTTON_MASK_RIGHT
	editor._on_viewport_input(right_wheel)
	_mouse_button(editor, MOUSE_BUTTON_RIGHT, false, center)
	var rmb_wheel_ok: bool = absf(editor.depth_offset - editor.grid_unit) < 0.001
	_key(shipyard, KEY_BRACKETRIGHT)
	var bracket_ok: bool = absf(editor.depth_offset - 2.0 * editor.grid_unit) < 0.001
	editor.cancel_placement()
	editor.set_depth_offset(0.0)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	_record_check(
		"RMB+wheel placement depth and bracket depth stepping remain intact",
		rmb_wheel_ok and bracket_ok,
		"depth=%.2f" % editor.depth_offset
	)

	# Layers strip: single home for layer state, old toolbar toggles removed.
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	await _frames(4)
	var roll_before_qe: float = editor._camera.roll
	var explode_before_e: bool = editor.explode_enabled
	_key(shipyard, KEY_Q)
	_key(shipyard, KEY_E)
	await _frames(2)
	var qe_ok: bool = absf(editor._camera.roll - roll_before_qe) < 0.0001 and editor.explode_enabled != explode_before_e
	_record_check(
		"Q/E roll is removed; E still toggles explode while camera roll stays unchanged",
		qe_ok,
		"roll=%.2f explode=%s" % [editor._camera.roll, str(editor.explode_enabled)]
	)
	var pre_layers_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var pre_layers_rev := editor.get_document_revision()
	var pre_layers_undo := editor._command_stack.undo_depth()
	var pre_layers_dirty: bool = bool(shipyard._dirty)
	var pre_layers_stats := var_to_str(_scalar_stats(shipyard._stats))
	var pre_layers_audit := JSON.stringify(editor.get_audit_report())
	var redundant_removed: bool = shipyard._network_button == null and shipyard._port_button == null \
		and shipyard._silhouette_button == null and shipyard._dry_dock_button == null
	var strip_ok: bool = editor._layers_strip != null and editor._layer_toggles.size() == 8 \
		and editor._layer_shell_option != null and editor._layer_shell_option.item_count == 4 \
		and editor._layer_rule_buttons.size() >= 4 and redundant_removed
	# Toggle layers via strip controls/checkboxes.
	_toggle_layer(editor, "silhouette", true)
	_toggle_layer(editor, "modules", false)
	_toggle_layer(editor, "conduits", false)
	_toggle_layer(editor, "ports", false)
	_toggle_layer(editor, "markers", false)
	_toggle_layer(editor, "stress", true)
	_toggle_layer(editor, "grid", false)
	_toggle_layer(editor, "dock", false)
	await _frames(3)
	var layers: Dictionary = editor.get_layer_state()
	var grid_off_ok: bool = not editor._grid_root.visible
	var dock_off_ok: bool = not editor._dry_dock_host.visible and not editor.is_dry_dock_enabled()
	var modules_hidden_ok := true
	for raw_id in (editor.get_visual_result().get("module_nodes", {}) as Dictionary).keys():
		var holder = (editor.get_visual_result().get("module_nodes", {}) as Dictionary)[raw_id]
		if holder is Node3D and (holder as Node3D).visible and not bool((holder as Node3D).get_meta("part_hidden", false)):
			modules_hidden_ok = false
	var purity_ok: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_layers_bp
		and editor.get_document_revision() == pre_layers_rev
		and editor._command_stack.undo_depth() == pre_layers_undo
		and bool(shipyard._dirty) == pre_layers_dirty
		and var_to_str(_scalar_stats(shipyard._stats)) == pre_layers_stats
		and JSON.stringify(editor.get_audit_report()) == pre_layers_audit
	)
	_record_check(
		"Layers strip replaces scattered toolbar toggles as the single layer-state home without mutating design data",
		strip_ok and grid_off_ok and dock_off_ok and modules_hidden_ok and purity_ok
			and not bool(layers.get("modules", true)) and not bool(layers.get("conduits", true))
			and not bool(layers.get("grid", true)),
		"strip=%s grid_off=%s dock_off=%s modules_hidden=%s purity=%s" % [str(strip_ok), str(grid_off_ok), str(dock_off_ok), str(modules_hidden_ok), str(purity_ok)]
	)
	# Restore baseline layers before cutaway checks.
	for entry in [["silhouette", false], ["modules", true], ["conduits", true], ["ports", true], ["markers", true], ["stress", false], ["grid", true], ["dock", true]]:
		_toggle_layer(editor, str(entry[0]), bool(entry[1]))
	await _frames(3)
	editor.set_silhouette_enabled(false)
	editor.set_dry_dock_enabled(true)
	await _frames(2)
	shipyard._unhandled_key_input(_key_event(KEY_H))
	await _frames(2)
	var h_on_ok: bool = editor.silhouette_enabled and (editor._layer_toggles["silhouette"] as CheckBox).button_pressed
	shipyard._unhandled_key_input(_key_event(KEY_H))
	await _frames(2)
	var h_off_ok: bool = not editor.silhouette_enabled and not (editor._layer_toggles["silhouette"] as CheckBox).button_pressed
	shipyard._unhandled_key_input(_key_event(KEY_D))
	await _frames(2)
	var d_off_ok: bool = not editor.is_dry_dock_enabled() and not (editor._layer_toggles["dock"] as CheckBox).button_pressed
	shipyard._unhandled_key_input(_key_event(KEY_D))
	await _frames(2)
	var d_on_ok: bool = editor.is_dry_dock_enabled() and (editor._layer_toggles["dock"] as CheckBox).button_pressed
	_record_check(
		"Layer hotkeys remain fast paths and sync with strip checkboxes",
		h_on_ok and h_off_ok and d_off_ok and d_on_ok,
		"silhouette=%s dock=%s" % [str(editor.silhouette_enabled), str(editor.is_dry_dock_enabled())]
	)
	await _capture("workspace_03_layers_strip.png")

	# --- Phase B: cutaway on Leviathan with frame timing ---
	var leviathan: Dictionary = RosterStore.get_stock_design_for_hull("leviathan_destroyer")
	var leviathan_record: Dictionary = RosterStore.duplicate_design(str(leviathan.get("id", "")), "Workspace Leviathan")
	shipyard.open_design(str(leviathan_record.get("id", "")))
	await _frames(10)
	editor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	await _frames(4)
	# Select Cutaway through the data-driven layers strip shell option.
	for index in range(editor._layer_shell_option.item_count):
		if str(editor._layer_shell_option.get_item_metadata(index)) == ShipyardEditor.SHELL_CUTAWAY:
			editor._layer_shell_option.select(index)
			editor._layer_shell_option.item_selected.emit(index)
			break
	await _frames(4)
	var cutaway_ui_ok: bool = editor.get_shell_mode() == ShipyardEditor.SHELL_CUTAWAY \
		and editor._cutaway_controls != null and editor._cutaway_controls.visible \
		and editor._layer_cutaway_axis_option.item_count == 3
	editor.set_cutaway_axis("x")
	editor.set_cutaway_depth(0.0)
	await _frames(2)
	var state_zero: Dictionary = editor.get_cutaway_state()
	editor.set_cutaway_depth(0.55)
	await _frames(4)
	var state_peel: Dictionary = editor.get_cutaway_state()
	var visible_panels := 0
	var ghost_panels := 0
	var hidden_panels := 0
	for raw_id in (editor.get_visual_result().get("panel_nodes", {}) as Dictionary).keys():
		var holder = (editor.get_visual_result().get("panel_nodes", {}) as Dictionary)[raw_id]
		if not (holder is Node3D):
			continue
		if not (holder as Node3D).visible:
			hidden_panels += 1
		elif bool((holder as Node3D).get_meta("cutaway_ghost", false)):
			ghost_panels += 1
		else:
			visible_panels += 1
	var recompute_before_rest: int = int(state_peel.get("recompute_count", 0))
	_record_check(
		"Cutaway UI exposes axis/depth and peels the hull progressively instead of hiding it wholesale",
		cutaway_ui_ok and int(state_zero.get("counts", {}).get("hidden", -1)) == 0
			and int(state_zero.get("counts", {}).get("ghosted", -1)) == 0
			and int(state_peel.get("counts", {}).get("ghosted", 0)) > 0
			and ghost_panels > 0 and visible_panels > 0,
		"axis_ui=%s zero=%s peel=%s panels=%d/%d/%d" % [
			str(cutaway_ui_ok), str(state_zero.get("counts", {})), str(state_peel.get("counts", {})),
			visible_panels, hidden_panels, ghost_panels]
	)
	_metrics["cutaway_peel_counts"] = {
		"visible": visible_panels, "hidden": hidden_panels, "ghosted": ghost_panels,
		"part_counts": state_peel.get("counts", {}), "threshold": state_peel.get("threshold", 0.0)
	}
	await _capture("workspace_04_cutaway_peel.png")
	# Cache: no recompute on repeated depth or camera orbit; one per depth change.
	var orbit_samples: Array = []
	var orbit_handler_samples: Array = []
	var orbit_recompute_start: int = int(editor.get_cutaway_state().get("recompute_count", 0))
	for index in range(45):
		var start_usec := Time.get_ticks_usec()
		editor.orbit_camera(1.5, 0.0)
		var handler_usec := Time.get_ticks_usec()
		orbit_handler_samples.append(float(handler_usec - start_usec) / 1000.0)
		await get_tree().process_frame
		orbit_samples.append(float(Time.get_ticks_usec() - start_usec) / 1000.0)
	var orbit_recompute_end: int = int(editor.get_cutaway_state().get("recompute_count", 0))
	var cutaway_samples: Array = []
	var cutaway_handler_samples: Array = []
	var cutaway_recompute_start := orbit_recompute_end
	for index in range(1, 41):
		var start_usec := Time.get_ticks_usec()
		editor.set_cutaway_depth(0.10 + float(index) * 0.015)
		var handler_usec := Time.get_ticks_usec()
		cutaway_handler_samples.append(float(handler_usec - start_usec) / 1000.0)
		await get_tree().process_frame
		cutaway_samples.append(float(Time.get_ticks_usec() - start_usec) / 1000.0)
	var cutaway_recompute_end: int = int(editor.get_cutaway_state().get("recompute_count", 0))
	editor.set_cutaway_depth(editor.cutaway_depth)
	var same_depth_ok: bool = int(editor.get_cutaway_state().get("recompute_count", -1)) == cutaway_recompute_end
	_metrics["leviathan_orbit_frame_avg_ms"] = _average(orbit_samples)
	_metrics["leviathan_orbit_frame_max_ms"] = _maximum(orbit_samples)
	_metrics["leviathan_orbit_fps"] = 1000.0 / maxf(_average(orbit_samples), 0.001)
	_metrics["leviathan_cutaway_frame_avg_ms"] = _average(cutaway_samples)
	_metrics["leviathan_cutaway_frame_max_ms"] = _maximum(cutaway_samples)
	_metrics["leviathan_cutaway_fps"] = 1000.0 / maxf(_average(cutaway_samples), 0.001)
	_metrics["leviathan_orbit_handler_avg_ms"] = _average(orbit_handler_samples)
	_metrics["leviathan_orbit_handler_max_ms"] = _maximum(orbit_handler_samples)
	_metrics["leviathan_cutaway_handler_avg_ms"] = _average(cutaway_handler_samples)
	_metrics["leviathan_cutaway_handler_max_ms"] = _maximum(cutaway_handler_samples)
	_metrics["leviathan_orbit_recomputes"] = orbit_recompute_end - orbit_recompute_start
	_metrics["leviathan_cutaway_recomputes"] = cutaway_recompute_end - cutaway_recompute_start
	_metrics["leviathan_cutaway_slider_steps"] = 40
	_record_check(
		"Cutaway visibility caches per revision+plane: zero recompute during orbit/repeat depth, one per depth change",
		orbit_recompute_end == orbit_recompute_start
			and cutaway_recompute_end - cutaway_recompute_start == 40
			and same_depth_ok,
		"orbit_recomputes=%d depth_recomputes=%d" % [orbit_recompute_end - orbit_recompute_start, cutaway_recompute_end - cutaway_recompute_start]
	)
	_record_step("Measured Leviathan orbit + cutaway slider frame times", "orbit frame avg %.2f ms (max %.2f), handler avg %.2f ms | cutaway frame avg %.2f ms (max %.2f), handler avg %.2f ms" % [
		_average(orbit_samples), _maximum(orbit_samples), _average(orbit_handler_samples),
		_average(cutaway_samples), _maximum(cutaway_samples), _average(cutaway_handler_samples)
	])
	_record_check(
		"Leviathan orbit and cutaway-slider frame times recorded; handlers stay within a 60 fps budget",
		_average(orbit_samples) > 0.0 and _average(cutaway_samples) > 0.0
			and _average(orbit_handler_samples) <= 16.67 and _average(cutaway_handler_samples) <= 16.67,
		"orbit frame=%.2fms handler=%.2fms | cutaway frame=%.2fms handler=%.2fms" % [
			_average(orbit_samples), _average(orbit_handler_samples),
			_average(cutaway_samples), _average(cutaway_handler_samples)]
	)
	# Hide vs ghost picking on a pickable panel.
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_port_overlay_enabled(false)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	editor.set_cutaway_depth(0.0)
	await _frames(3)
	var target_panel := ""
	var target_screen := Vector2(-1.0, -1.0)
	for raw_panel_id in (editor.get_visual_result().get("panel_nodes", {}) as Dictionary).keys():
		var holder = (editor.get_visual_result().get("panel_nodes", {}) as Dictionary)[raw_panel_id]
		if not (holder is Node3D):
			continue
		var screen: Vector2 = editor._camera.unproject_position(_holder_world_center(holder as Node3D))
		if not _screen_in_viewport(editor, screen):
			continue
		var hit: Dictionary = editor.hit_test(screen)
		if str(hit.get("type", "")) == "panel" and str(hit.get("id", "")) == str(raw_panel_id):
			target_panel = str(raw_panel_id)
			target_screen = screen
			break
	var hide_pick_ok := false
	var ghost_pick_ok := false
	if not target_panel.is_empty():
		editor.set_shell_mode(ShipyardEditor.SHELL_CUTAWAY)
		editor.set_cutaway_beyond_mode("hide")
		editor.set_cutaway_axis("x")
		for step in range(1, 25):
			editor.set_cutaway_depth(float(step) * 0.04)
			if (editor.get_cutaway_state().get("hidden", []) as Array).has("panel:%s" % target_panel):
				break
		await _frames(2)
		var hidden_hit: Dictionary = editor.hit_test(target_screen)
		hide_pick_ok = editor._is_part_hidden_from_pick("panel", target_panel) \
			and not (str(hidden_hit.get("type", "")) == "panel" and str(hidden_hit.get("id", "")) == target_panel)
		editor.set_cutaway_beyond_mode("ghost")
		await _frames(2)
		var ghost_hit: Dictionary = editor.hit_test(target_screen)
		ghost_pick_ok = not editor._is_part_hidden_from_pick("panel", target_panel) \
			and str(ghost_hit.get("type", "")) == "panel" and str(ghost_hit.get("id", "")) == target_panel
	_record_check(
		"Hidden cutaway parts are excluded from picking while ghosted parts stay pickable",
		not target_panel.is_empty() and hide_pick_ok and ghost_pick_ok,
		"panel=%s hide=%s ghost=%s" % [target_panel, str(hide_pick_ok), str(ghost_pick_ok)]
	)
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_cutaway_depth(0.0)
	editor.set_cutaway_beyond_mode("ghost")

	# --- Phase C: bulk reroute modal, apply/undo/cancel ---
	shipyard.open_design(bulk_id)
	await _frames(10)
	editor = shipyard._editor
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	await _frames(3)
	var pre_bulk_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var pre_bulk_rev := editor.get_document_revision()
	var pre_bulk_undo := editor._command_stack.undo_depth()
	var pre_bulk_dirty: bool = bool(shipyard._dirty)
	var preview: Dictionary = editor.preview_reroute_auto_links()
	var preview_pure: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bulk_bp
		and editor.get_document_revision() == pre_bulk_rev
		and editor._command_stack.undo_depth() == pre_bulk_undo
		and bool(shipyard._dirty) == pre_bulk_dirty
	)
	shipyard._on_reroute_conduits_pressed()
	await _frames(4)
	var modal_open: bool = shipyard._modal != null and shipyard._modal.is_open() \
		and str(shipyard._modal._title_label.text) == "BULK REROUTE PREVIEW"
	var modal_message := str(shipyard._modal._message_label.text) if shipyard._modal != null else ""
	var summary_ok: bool = modal_message.contains(str(preview.get("summary", ""))) \
		and modal_message.contains("Affected links:") \
		and modal_message.contains("Apply commits all rerouted links") \
		and int(preview.get("changed", 0)) > 0 \
		and absf(float(preview.get("mass_delta", 0.0))) > 0.0001
	_metrics["bulk_preview_summary"] = str(preview.get("summary", ""))
	_metrics["bulk_preview_counts"] = {
		"rerouted": preview.get("rerouted", 0), "changed": preview.get("changed", 0),
		"still_cross_modules": preview.get("still_cross_modules", 0),
		"mass_delta": preview.get("mass_delta", 0.0), "cost_delta": preview.get("cost_delta", 0.0)
	}
	await _capture("workspace_05_bulk_modal.png")
	var modal_pre_apply_ok: bool = BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bulk_bp \
		and editor.get_document_revision() == pre_bulk_rev
	_press_modal_button(shipyard, "CANCEL")
	await _frames(3)
	var cancel_ok: bool = (
		not shipyard._modal.is_open()
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bulk_bp
		and editor.get_document_revision() == pre_bulk_rev
		and editor._command_stack.undo_depth() == pre_bulk_undo
		and bool(shipyard._dirty) == pre_bulk_dirty
	)
	shipyard._on_reroute_conduits_pressed()
	await _frames(3)
	_press_modal_button(shipyard, "APPLY REROUTE")
	await _frames(5)
	var applied_links_json := JSON.stringify(editor.design.links)
	var trial_links_json := JSON.stringify((preview.get("trial_source", {}) as Dictionary).get("links", []))
	var after_stats: Dictionary = editor.get_before_state().get("stats", {}) if editor.get_before_state().get("stats", {}) is Dictionary else {}
	var stats_match_ok: bool = (
		absf(float(after_stats.get("mass", 0.0)) - float((preview.get("stats_after", {}) as Dictionary).get("mass", 0.0))) < 0.0001
		and absf(float(after_stats.get("cost", 0.0)) - float((preview.get("stats_after", {}) as Dictionary).get("cost", 0.0))) < 0.0001
		and absf(float(preview.get("mass_delta", 0.0)) - (float((preview.get("stats_after", {}) as Dictionary).get("mass", 0.0)) - float((preview.get("stats_before", {}) as Dictionary).get("mass", 0.0)))) < 0.0001
	)
	var apply_ok: bool = (
		applied_links_json == trial_links_json
		and editor.get_document_revision() == pre_bulk_rev + 1
		and editor._command_stack.undo_depth() == pre_bulk_undo + 1
		and str(editor.get_undo_label()).to_lower().contains("reroute")
		and stats_match_ok
	)
	editor.undo()
	await _frames(4)
	var undo_ok: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bulk_bp
		and editor._command_stack.undo_depth() == pre_bulk_undo
	)
	_record_check(
		"Bulk reroute opens a single-trial-copy pre-apply modal; Cancel is byte-identical, Apply matches trial copy in one undo step, Undo round-trips all links",
		preview_pure and modal_open and summary_ok and modal_pre_apply_ok and cancel_ok and apply_ok and undo_ok,
		"modal=%s preview_pure=%s cancel=%s apply=%s undo=%s stats=%s summary='%s'" % [
			str(modal_open), str(preview_pure), str(cancel_ok), str(apply_ok), str(undo_ok), str(stats_match_ok), str(preview.get("summary", ""))]
	)
	_record_step("Bulk modal verified", "Summary: %s | Cancel untouched | Apply/Undo one step" % str(preview.get("summary", "")))

	# --- Marker filters + persistence + panel collapsed state ---
	var kestrel: Dictionary = RosterStore.get_stock_design_for_hull("kestrel_corvette")
	var filter_record: Dictionary = RosterStore.duplicate_design(str(kestrel.get("id", "")), "Workspace Filter Fixture")
	shipyard.open_design(str(filter_record.get("id", "")))
	await _frames(10)
	editor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	await _frames(5)
	editor.set_markers_visible(true)
	editor.set_marker_rule_filters({})
	await _frames(4)
	shipyard._refresh_interior_audit()
	await _frames(2)
	var all_markers: Array[Dictionary] = editor.get_audit_marker_entries()
	var filter_rule := "conduit_through_module"
	var rule_exists := false
	for entry in all_markers:
		if str(entry.get("rule", "")) == filter_rule:
			rule_exists = true
	if not rule_exists and not all_markers.is_empty():
		filter_rule = str(all_markers[0].get("rule", ""))
	# Toggle the rule chip in the strip.
	var chip: Button = editor._layer_rule_buttons.get(filter_rule, null) as Button
	if chip != null:
		chip.button_pressed = false
	await _frames(4)
	shipyard._refresh_interior_audit()
	await _frames(2)
	var filtered_markers: Array[Dictionary] = editor.get_audit_marker_entries()
	var marker_rules_ok := true
	for entry in filtered_markers:
		if str(entry.get("rule", "")) == filter_rule:
			marker_rules_ok = false
	var list_rules_ok := true
	for raw_order in shipyard._work_order_set.get("orders", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == filter_rule:
			list_rules_ok = false
	_record_check(
		"Marker rule chips filter both 3D markers and work-order list consistently",
		chip != null and not chip.button_pressed and marker_rules_ok and list_rules_ok
			and filtered_markers.size() < all_markers.size(),
		"rule=%s markers %d->%d marker_ok=%s list_ok=%s" % [filter_rule, all_markers.size(), filtered_markers.size(), str(marker_rules_ok), str(list_rules_ok)]
	)
	await _capture("workspace_07_marker_filters.png")
	# Persist workspace: active tab components, layers cutaway y 0.42 hide, camera side roll, filter, collapsed panels.
	editor.set_shell_mode(ShipyardEditor.SHELL_CUTAWAY)
	editor.set_cutaway_axis("y")
	editor.set_cutaway_depth(0.42)
	editor.set_cutaway_beyond_mode("hide")
	editor.set_modules_visible(true)
	editor.set_network_overlay_enabled(false)
	editor.set_port_overlay_enabled(false)
	editor.set_markers_visible(true)
	editor.set_grid_visible(false)
	editor.set_dry_dock_enabled(false)
	editor.set_camera_preset("side")
	editor._camera.set_roll(0.27)
	shipyard._set_left_collapsed(true)
	shipyard._set_right_collapsed(false)
	await _frames(2)
	shipyard._persist_workspace_state()
	await _frames(3)
	RosterStore.reload_all()
	var reloaded: Dictionary = RosterStore.get_workspace_prefs()
	var reloaded_layers: Dictionary = reloaded.get("layers", {})
	var persisted_values_ok: bool = (
		str(reloaded.get("active_tab", "")) == "components"
		and str(reloaded_layers.get("shell_mode", "")) == "cutaway"
		and str(reloaded_layers.get("cutaway_axis", "")) == "y"
		and absf(float(reloaded_layers.get("cutaway_depth", 0.0)) - 0.42) < 0.001
		and str(reloaded_layers.get("cutaway_beyond_mode", "")) == "hide"
		and not bool(reloaded_layers.get("conduits", true))
		and not bool(reloaded_layers.get("ports", true))
		and not bool(reloaded_layers.get("grid", true))
		and not bool(reloaded_layers.get("dock", true))
		and not bool((reloaded_layers.get("marker_rule_filters", {}) as Dictionary).get(filter_rule, true))
		and str(reloaded.get("camera_preset", "")) == "side"
		and absf(float(reloaded.get("camera_roll", 0.0)) - 0.27) < 0.001
		and bool((reloaded.get("panel_collapsed", {}) as Dictionary).get("left", false))
	)
	# Reopen the shipyard so the reloaded session workspace is applied to a fresh screen.
	_main._show_shipyard(false, str(filter_record.get("id", "")))
	await _frames(10)
	shipyard = _main._current_screen
	editor = shipyard._editor
	await _frames(5)
	var live_layers: Dictionary = editor.get_layer_state()
	var restored_ok: bool = (
		editor.is_components_mode()
		and str(live_layers.get("shell_mode", "")) == "cutaway"
		and str(live_layers.get("cutaway_axis", "")) == "y"
		and absf(float(live_layers.get("cutaway_depth", 0.0)) - 0.42) < 0.001
		and not bool(live_layers.get("conduits", true))
		and not bool(live_layers.get("grid", true))
		and not bool(live_layers.get("dock", true))
		and not bool((live_layers.get("marker_rule_filters", {}) as Dictionary).get(filter_rule, true))
		and editor.get_camera_preset() == "side"
		and absf(editor._camera.roll - 0.27) < 0.001
		and shipyard._left_collapsed
		and shipyard._right_collapsed == false
	)
	await _capture("workspace_06_reload_persistence.png")
	RosterStore.set_shipyard_view_prefs({}, true)
	RosterStore.reload_all()
	var defaults: Dictionary = RosterStore.get_workspace_prefs()
	var defaults_ok: bool = (
		str(defaults.get("active_tab", "")) == "build"
		and str((defaults.get("layers", {}) as Dictionary).get("shell_mode", "")) == "solid"
		and bool((defaults.get("layers", {}) as Dictionary).get("conduits", false))
		and bool((defaults.get("layers", {}) as Dictionary).get("grid", false))
		and (defaults.get("work_order_filter", []) as Array).size() == 4
		and not bool((defaults.get("panel_collapsed", {}) as Dictionary).get("left", true))
	)
	_record_check(
		"Workspace state (tab, shell/cutaway, layers, filters, camera preset+roll, collapsed panels) persists across reload and defaults on missing keys",
		persisted_values_ok and restored_ok and defaults_ok,
		"persisted=%s restored=%s defaults=%s" % [str(persisted_values_ok), str(restored_ok), str(defaults_ok)]
	)
	_record_step("Reload persistence verified", "RosterStore session.json round-trip restored components tab, cutaway y/0.42 hide, camera side+roll, filter, and collapsed panel.")

	# Stylebox / rounded audit on all visited surfaces including modal + layers strip + triad.
	shipyard._apply_workspace_state()
	await _frames(3)
	_audit_control_styles("workspace_final")
	_audit_theme_styleboxes()
	_record_check(
		"Visited workspace surfaces use zero per-control stylebox/rounded overrides and palette policy stays green",
		_stylebox_overrides == 0 and _rounded_stylebox_overrides == 0
			and _controls_audited > 0 and int(_metrics.get("theme_rounded_styleboxes", -1)) == 0,
		"controls=%d styleboxes=%d rounded=%d" % [_controls_audited, _stylebox_overrides, _rounded_stylebox_overrides]
	)
	await _finish(0)

func _create_fixtures() -> Dictionary:
	var stock_kestrel: Dictionary = RosterStore.get_stock_design_for_hull("kestrel_corvette")
	if stock_kestrel.is_empty():
		return {}
	var cutaway_record: Dictionary = RosterStore.duplicate_design(str(stock_kestrel.get("id", "")), "Workspace Cutaway Fixture")
	if cutaway_record.is_empty():
		return {}
	var bulk_bp: Dictionary = (stock_kestrel.get("blueprint", {}) as Dictionary).duplicate(true)
	var links: Array = bulk_bp.get("links", [])
	if not links.is_empty() and links[0] is Dictionary:
		(links[0] as Dictionary)["path"] = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var bulk_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Workspace Bulk Fixture", bulk_bp)
	if bulk_record.is_empty():
		return {}
	return {"cutaway_id": str(cutaway_record.get("id", "")), "bulk_id": str(bulk_record.get("id", ""))}

func _toggle_layer(editor: ShipyardEditor, key: String, value: bool) -> void:
	var check: CheckBox = editor._layer_toggles.get(key, null) as CheckBox
	if check == null:
		return
	check.button_pressed = value

func _key_event(keycode: int, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	return event

func _key(shipyard, keycode: int, ctrl: bool = false, shift: bool = false) -> void:
	shipyard._unhandled_key_input(_key_event(keycode, ctrl, shift))

func _mouse_button(editor: ShipyardEditor, button_index: int, pressed: bool, position: Vector2, shift: bool = false, alt: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	event.shift_pressed = shift
	event.alt_pressed = alt
	editor._on_viewport_input(event)

func _mouse_motion(editor: ShipyardEditor, position: Vector2, relative: Vector2, button_mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.relative = relative
	event.button_mask = button_mask
	editor._on_viewport_input(event)

func _press_modal_button(shipyard, label: String) -> bool:
	if shipyard._modal == null or shipyard._modal._button_row == null:
		return false
	for child in shipyard._modal._button_row.get_children():
		if child is Button and str((child as Button).text) == label:
			(child as Button).pressed.emit()
			return true
	return false

func _holder_world_center(holder: Node3D) -> Vector3:
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var found := false
	for raw_mesh in holder.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := raw_mesh as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var bounds := mesh_instance.mesh.get_aabb()
		for x in [bounds.position.x, bounds.end.x]:
			for y in [bounds.position.y, bounds.end.y]:
				for z in [bounds.position.z, bounds.end.z]:
					var point: Vector3 = mesh_instance.global_transform * Vector3(x, y, z)
					minimum = minimum.min(point)
					maximum = maximum.max(point)
					found = true
	return (minimum + maximum) * 0.5 if found else holder.global_position

func _scalar_stats(stats: Dictionary) -> Dictionary:
	var result := {}
	for key in stats.keys():
		var value = stats[key]
		if value is float or value is int or value is bool or value is String:
			result[str(key)] = value
	return result

func _screen_in_viewport(editor: ShipyardEditor, point: Vector2) -> bool:
	var size: Vector2 = editor._viewport.size if editor._viewport != null else editor._viewport_container.size
	return point.x >= 0.0 and point.y >= 0.0 and point.x <= size.x and point.y <= size.y

func _average(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0.0
	for sample in samples:
		total += float(sample)
	return total / float(samples.size())

func _maximum(samples: Array) -> float:
	var result := 0.0
	for sample in samples:
		result = maxf(result, float(sample))
	return result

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

func _record_step(action: String, observed: String) -> void:
	_steps.append({"action": action, "observed": observed})
	print("ACTION %s | %s" % [action, observed])

func _record_check(label: String, passed: bool, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

func _audit_control_styles(surface: String) -> void:
	var nodes: Array = []
	_collect_nodes(_main, nodes)
	var controls := 0
	for node in nodes:
		if not (node is Control):
			continue
		controls += 1
		var control := node as Control
		for stylebox_name in THEME_STYLEBOX_NAMES:
			if not control.has_theme_stylebox_override(str(stylebox_name)):
				continue
			_stylebox_overrides += 1
			var box: StyleBox = control.get_theme_stylebox(str(stylebox_name))
			if box is StyleBoxFlat:
				var flat: StyleBoxFlat = box
				if flat.corner_radius_top_left > 0 or flat.corner_radius_top_right > 0 \
						or flat.corner_radius_bottom_left > 0 or flat.corner_radius_bottom_right > 0:
					_rounded_stylebox_overrides += 1
	_controls_audited += controls
	_record_step("Audited UI surface", "%s: %d controls, %d stylebox overrides, %d rounded overrides." % [surface, controls, _stylebox_overrides, _rounded_stylebox_overrides])

func _audit_theme_styleboxes() -> void:
	var theme: Theme = UiKit.make_theme()
	var stylebox_count := 0
	var rounded := 0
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
				rounded += 1
	_metrics["theme_styleboxes"] = stylebox_count
	_metrics["theme_rounded_styleboxes"] = rounded
	_record_check("Industrial theme styleboxes remain squared (%d styleboxes, %d rounded)." % [stylebox_count, rounded], stylebox_count >= 40 and rounded == 0)

func _collect_nodes(node: Node, out: Array) -> void:
	out.append(node)
	for child in node.get_children():
		_collect_nodes(child, out)

func _remove_previous_captures() -> void:
	var dir := DirAccess.open(OUT_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("workspace_") and (file_name.ends_with(".png") or file_name == "workspace_gui_report.json"):
			dir.remove(file_name)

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
	print("WORKSPACE GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("WORKSPACE GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()
	])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
