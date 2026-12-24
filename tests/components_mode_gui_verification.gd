extends Node

const MainScene = preload("res://scenes/main.tscn")
const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/components_mode_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/components_mode_designs.json"
const TEMP_FLEETS := "res://.userdata/components_mode_fleets.json"
const TEMP_LEGACY := "res://.userdata/components_mode_legacy.json"
const TEMP_SESSION := "res://.userdata/components_mode_session.json"
const TEMP_GAME_STATE := "res://.userdata/components_mode_game_designs.json"

var _main = null
var _checks: Array[Dictionary] = []
var _failures: Array[String] = []
var _captures: Array[String] = []
var _steps: Array[Dictionary] = []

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
		_record_check("Components mode verification runs windowed", false, "DisplayServer reports headless.")
		await _finish(1)
		return

	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(12)
	_main._show_shipyard()
	await _frames(10)
	var shipyard = _main._current_screen
	if shipyard == null or shipyard._editor == null:
		_record_check("Shipyard opens for components verification", false, "No shipyard screen.")
		await _finish(1)
		return
	var stock := RosterStore.get_stock_design_for_hull("kestrel_corvette")
	var stock_id := str(stock.get("id", ""))
	shipyard.open_design(stock_id)
	await _frames(10)
	var editor: ShipyardEditor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	editor.set_network_overlay_enabled(false)
	await _frames(6)

	var exterior_panels: int = (editor.get_visual_result().get("panel_nodes", {}) as Dictionary).size()
	var exterior_preset := editor.get_camera_preset()
	_record_check(
		"Exterior baseline renders hull panels",
		exterior_panels > 0 and editor.get_view_mode() == ShipyardEditor.VIEW_EXTERIOR,
		"panels=%d mode=%s" % [exterior_panels, editor.get_view_mode()]
	)
	await _capture("components_01_exterior_baseline.png")

	shipyard._components_button.button_pressed = true
	await _frames(8)
	var components_mode := editor.get_view_mode()
	var camera: ShipyardCamera = editor._camera
	var visual := editor.get_visual_result()
	var panel_nodes: Dictionary = visual.get("panel_nodes", {})
	var visible_panels := 0
	for raw_panel_id in panel_nodes.keys():
		var panel_holder = panel_nodes[raw_panel_id]
		if panel_holder is Node3D and (panel_holder as Node3D).visible and not bool((panel_holder as Node3D).get_meta("part_hidden", false)):
			visible_panels += 1
	var module_nodes: Dictionary = visual.get("module_nodes", {})
	var link_nodes: Dictionary = visual.get("link_nodes", {})
	var ghost_count := 0
	var solid_internal := 0
	var resolved := ModuleMountSystem.resolve_modules(editor._graph, Catalog.components, Catalog.shipbuilding)
	var rules: Dictionary = Catalog.shipbuilding.get("exposure_rules", {})
	for raw_module in resolved:
		var module: Dictionary = raw_module
		var module_id := str(module.get("id", ""))
		if not module_nodes.has(module_id):
			continue
		var holder = module_nodes[module_id]
		var ghost := holder is Node3D and bool((holder as Node3D).get_meta("interior_ghost", false))
		var exposure := str(module.get("exposure", "")).to_lower()
		var category := str(module.get("category", ""))
		if exposure.is_empty():
			if _contains(rules.get("internal_categories", []), category) or _contains(rules.get("internal_components", []), str(module.get("type", ""))):
				exposure = "internal"
		if ghost:
			ghost_count += 1
		elif exposure == "internal":
			solid_internal += 1
	_record_check(
		"Components button enters interior view mode",
		components_mode == ShipyardEditor.VIEW_COMPONENTS
			and shipyard._components_button.text.contains("ON")
			and camera.projection == Camera3D.PROJECTION_ORTHOGONAL
			and editor.get_camera_preset() == "top",
		"mode=%s preset=%s projection=%d" % [components_mode, editor.get_camera_preset(), camera.projection]
	)
	_record_check(
		"Components view hides shell panels and silhouette",
		visible_panels == 0 and editor.get_shell_mode() == ShipyardEditor.SHELL_HIDDEN and visual.get("silhouette_node", null) == null,
		"visible_panels=%d/%d shell=%s silhouette=%s" % [visible_panels, panel_nodes.size(), editor.get_shell_mode(), str(visual.get("silhouette_node", null))]
	)
	_record_check(
		"Components view ghosts external modules and keeps internal modules solid",
		ghost_count > 0 and solid_internal > 0,
		"ghosts=%d solid_internal=%d modules=%d" % [ghost_count, solid_internal, module_nodes.size()]
	)
	_record_check(
		"Components view forces conduit rendering on even when the network overlay is off",
		link_nodes.size() > 0 and not editor.network_overlay_enabled,
		"links=%d overlay=%s" % [link_nodes.size(), str(editor.network_overlay_enabled)]
	)
	var audit: Dictionary = editor.get_audit_report()
	var findings: Array = audit.get("findings", [])
	var summary_text: String = shipyard._interior_audit_summary_label.text
	_record_check(
		"Audit report drives the components panel",
		not findings.is_empty()
			and int(audit.get("error_count", 0)) > 0
			and summary_text.contains("open")
			and shipyard._work_order_cards.size() == int(shipyard._work_order_set.get("open_count", -1)),
		"findings=%d errors=%d summary=%s" % [findings.size(), int(audit.get("error_count", 0)), summary_text]
	)
	var marker_count := 0
	for child in editor._audit_root.get_children():
		if child is MeshInstance3D:
			marker_count += 1
	_record_check(
		"Audit markers are placed in the components viewport",
		marker_count >= findings.size(),
		"markers=%d findings=%d" % [marker_count, findings.size()]
	)
	await _capture("components_02_interior_top.png")

	var roll_before := camera.roll
	var basis_before := camera.global_transform.basis
	editor.adjust_camera_roll(2)
	await _frames(3)
	var roll_after := camera.roll
	_record_check(
		"Z-axis roll rotates the view around its look axis",
		absf(angle_difference(roll_before, roll_after)) > 0.2
			and not camera.global_transform.basis.is_equal_approx(basis_before),
		"roll_before=%.2f roll_after=%.2f" % [roll_before, roll_after]
	)
	editor.orbit_camera(36.0, -22.0)
	await _frames(3)
	_record_check(
		"Mouse orbit rotates X/Y axes from the top view",
		camera.preset == "custom" and absf(camera.yaw) > 0.05 and camera.projection == Camera3D.PROJECTION_ORTHOGONAL,
		"yaw=%.2f pitch=%.2f preset=%s" % [camera.yaw, camera.pitch, camera.preset]
	)
	await _capture("components_03_interior_rolled.png")

	editor.set_camera_preset("top")
	editor.set_port_overlay_enabled(false)
	await _frames(4)
	var reactor_id := ""
	var reactor_point := Vector3.ZERO
	for raw_module in resolved:
		var module: Dictionary = raw_module
		if str(module.get("category", "")) == "reactor":
			reactor_id = str(module.get("id", ""))
			reactor_point = module.get("center", Vector3.ZERO)
			break
	var reactor_screen := camera.unproject_position(reactor_point)
	var module_pick_screen := reactor_screen
	if not editor._hit_test_audit_marker(reactor_screen).is_empty():
		for pick_offset in [Vector2(18.0, 0.0), Vector2(-18.0, 0.0), Vector2(0.0, 18.0), Vector2(0.0, -18.0), Vector2(24.0, 0.0), Vector2(-24.0, 0.0)]:
			var probe_screen: Vector2 = reactor_screen + pick_offset
			if editor._hit_test_audit_marker(probe_screen).is_empty():
				var probe_hit: Dictionary = editor.hit_test(probe_screen)
				if str(probe_hit.get("type", "")) == "module" and str(probe_hit.get("id", "")) == reactor_id:
					module_pick_screen = probe_screen
					break
	var hit: Dictionary = editor.hit_test(module_pick_screen)
	_record_check(
		"Internal modules are directly pickable in components view",
		str(hit.get("type", "")) == "module" and str(hit.get("id", "")) == reactor_id,
		"hit=%s expected=%s" % [str(hit), reactor_id]
	)
	if not findings.is_empty():
		var open_orders: Array = shipyard._work_order_set.get("open", [])
		if not open_orders.is_empty():
			var first_order: Dictionary = open_orders[0]
			shipyard._on_work_order_locate_pressed(first_order)
			await _frames(4)
			_record_check(
				"A work-order LOCATE action selects its offending object",
				editor.selection_id == str(first_order.get("object_id", ""))
					and editor.selection_type == str(first_order.get("object_type", ""))
					and not shipyard._selection_label.text.is_empty(),
				"selected=%s:%s label=%s" % [editor.selection_type, editor.selection_id, shipyard._selection_label.text]
			)
	await _capture("components_04_interior_finding.png")

	var duplicate: Dictionary = RosterStore.duplicate_design(stock_id, "Components Relocate Test")
	var duplicate_id := str(duplicate.get("id", ""))
	shipyard.open_design(duplicate_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(8)
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.select_object("module", reactor_id)
	shipyard._update_contextual_controls()
	await _frames(4)
	_record_check(
		"RELOCATE action appears for the selected module",
		shipyard._selection_relocate_button.visible and not shipyard._selection_relocate_button.disabled,
		"visible=%s disabled=%s" % [str(shipyard._selection_relocate_button.visible), str(shipyard._selection_relocate_button.disabled)]
	)
	shipyard._selection_relocate_button.pressed.emit()
	await _frames(5)
	_record_check(
		"RELOCATE enters guided mount mode",
		editor.is_relocating_module()
			and editor.get_relocating_module_id() == reactor_id
			and editor.active_tool == ShipyardEditor.TOOL_MODULE
			and shipyard._placement_summary_label.text.contains("RELOCATE"),
		"relocating=%s tool=%s summary=%s" % [editor.get_relocating_module_id(), editor.active_tool, shipyard._placement_summary_label.text]
	)
	var relocate_component_id := str(editor._module_from_graph(reactor_id).get("type", ""))
	var relocate_part: PartDefinition = PartCatalog.get_part("module:%s" % relocate_component_id, Catalog.shipbuilding, Catalog.components)
	var current_entry: Dictionary = {}
	for raw_module in ModuleMountSystem.resolve_modules(editor._graph, Catalog.components, Catalog.shipbuilding):
		var module: Dictionary = raw_module
		if str(module.get("id", "")) == reactor_id:
			current_entry = module
			break
	var current_center: Vector3 = current_entry.get("center", Vector3.ZERO)
	var relocation_source = editor._placement_source()
	var relocation_candidate: PlacementCandidate = null
	for raw_port in ModuleMountSystem.all_host_ports(editor._graph, Catalog.components, Catalog.shipbuilding):
		var port: Dictionary = raw_port
		if str(port.get("type", "")) != "structural":
			continue
		var host_type := str(port.get("host_type", ""))
		if host_type == "module":
			continue
		var host_id := str(port.get("host_id", ""))
		var port_id := str(port.get("id", ""))
		if host_type == str(current_entry.get("host_type", "")) and host_id == str(current_entry.get("host_id", "")) and port_id == str(current_entry.get("host_port", "")):
			continue
		var normal_value = port.get("normal_vector", port.get("normal", Vector3.RIGHT))
		var normal_face := SkeletonGraph.normal_to_face(ModuleMountSystem.parse_normal(normal_value, Vector3.RIGHT))
		var context := {
			"action": "add_module",
			"node_id": host_id if host_type == "node" else "",
			"host_type": host_type,
			"host_id": host_id,
			"host_port": port_id,
			"component_id": relocate_component_id,
			"normal": normal_face
		}
		var candidate = PlacementRuleEngine.evaluate(relocation_source, relocate_part, context, Catalog.shipbuilding, Catalog.components)
		if not bool(candidate.valid):
			continue
		var target_center: Vector3 = (candidate.target as Dictionary).get("center", Vector3.ZERO)
		if target_center.distance_to(current_center) < 0.4:
			continue
		relocation_candidate = candidate
		break
	_record_check(
		"Relocation candidate evaluates against the blueprint without self-overlap",
		relocation_candidate != null and relocation_candidate.valid,
		"candidate=%s" % (str(relocation_candidate.target) if relocation_candidate != null else "none")
	)
	if relocation_candidate != null:
		var tradeoff: Dictionary = editor.preview_layout_tradeoff(relocation_candidate)
		var before_rigidity: Dictionary = tradeoff.get("before", {}).get("rigidity", {}) if tradeoff.get("before", {}) is Dictionary else {}
		var after_rigidity: Dictionary = tradeoff.get("after", {}).get("rigidity", {}) if tradeoff.get("after", {}) is Dictionary else {}
		var before_clearance: Dictionary = tradeoff.get("before", {}).get("clearance", {}) if tradeoff.get("before", {}) is Dictionary else {}
		var after_clearance: Dictionary = tradeoff.get("after", {}).get("clearance", {}) if tradeoff.get("after", {}) is Dictionary else {}
		_record_check(
			"Tradeoff preview juxtaposes clearance and rigidity before and after relocation",
			bool(tradeoff.get("ok", false))
				and not before_rigidity.is_empty() and not after_rigidity.is_empty()
				and not before_clearance.is_empty() and not after_clearance.is_empty()
				and not str(tradeoff.get("verdict_text", "")).is_empty(),
			"verdict=%s" % str(tradeoff.get("verdict_text", ""))
		)
		shipyard._on_placement_candidate_changed(relocation_candidate)
		await _frames(3)
		var preview_rows: Dictionary = shipyard._change_preview_rows
		var stress_row: Dictionary = preview_rows.get("max_stress_ratio", {})
		var stress_label: Label = stress_row.get("value", null)
		_record_check(
			"Unified Change Preview renders before/after stress and clearance gauges",
			bool(shipyard._change_preview_panel.visible)
				and stress_label != null and str(stress_label.text).contains("→")
				and preview_rows.has("clearance_errors") and preview_rows.has("mass") and preview_rows.has("cost"),
			str(stress_label.text) if stress_label != null else "missing"
		)
		await _capture("components_05_relocate_tradeoff.png")
		var old_host := str(editor._module_from_graph(reactor_id).get("host_id", ""))
		var old_port := str(editor._module_from_graph(reactor_id).get("host_port", ""))
		var relocate_result = editor.commit_placement_candidate(relocation_candidate)
		await _frames(6)
		var moved_module: Dictionary = editor._module_from_graph(reactor_id)
		_record_check(
			"Relocation commits the new host, re-routes links, and returns to selection",
			relocate_result != null and bool(relocate_result.ok)
				and not editor.is_relocating_module()
				and editor.active_tool == ShipyardEditor.TOOL_SELECT
				and (str(moved_module.get("host_id", "")) != old_host or str(moved_module.get("host_port", "")) != old_port)
				and editor.selection_type == "module" and editor.selection_id == reactor_id
				and editor.get_undo_label().to_lower().contains("relocate"),
			"ok=%s host=%s port=%s undo=%s" % [str(relocate_result.ok if relocate_result != null else false), str(moved_module.get("host_id", "")), str(moved_module.get("host_port", "")), editor.get_undo_label()]
		)
		editor.undo()
		await _frames(6)
		var restored_module: Dictionary = editor._module_from_graph(reactor_id)
		_record_check(
			"Undo restores the relocated module host and port",
			str(restored_module.get("host_id", "")) == old_host and str(restored_module.get("host_port", "")) == old_port,
			"restored=%s:%s expected=%s:%s" % [str(restored_module.get("host_id", "")), str(restored_module.get("host_port", "")), old_host, old_port]
		)
		shipyard._refresh_interior_audit()
		await _frames(3)
		var reroute_available: bool = shipyard._interior_reroute_button.visible and not shipyard._interior_reroute_button.disabled
		var pre_apply_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
		var pre_apply_rev := editor.get_document_revision()
		shipyard._interior_reroute_button.pressed.emit()
		await _frames(3)
		var modal_opened: bool = shipyard._modal != null and shipyard._modal.is_open() and str(shipyard._modal._title_label.text) == "BULK REROUTE PREVIEW"
		var summary_line := str(shipyard._modal._message_label.text) if shipyard._modal != null else ""
		var pre_apply_unchanged := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_apply_bp and editor.get_document_revision() == pre_apply_rev
		if modal_opened:
			_apply_bulk_modal(shipyard, "APPLY REROUTE")
			await _frames(5)
		_record_check(
			"REROUTE AUTO CONDUITS opens a pre-apply summary modal and applies as one step",
			reroute_available and modal_opened and pre_apply_unchanged
				and summary_line.contains("re-routed") and summary_line.contains("still cross modules")
				and not shipyard._modal.is_open()
				and (shipyard._status_label.text.contains("Rerouted") or shipyard._status_label.text.contains("No auto-routed")),
			"available=%s modal=%s unchanged=%s status=%s" % [str(reroute_available), str(modal_opened), str(pre_apply_unchanged), shipyard._status_label.text]
		)

	shipyard._components_button.button_pressed = false
	await _frames(8)
	var after_visual := editor.get_visual_result()
	var after_panels: Dictionary = after_visual.get("panel_nodes", {})
	var after_modules: Dictionary = after_visual.get("module_nodes", {})
	var remaining_ghosts := 0
	for raw_id in after_modules.keys():
		var holder = after_modules[raw_id]
		if holder is Node3D and bool((holder as Node3D).get_meta("interior_ghost", false)):
			remaining_ghosts += 1
	_record_check(
		"Returning to exterior restores panels, module materials, and camera",
		editor.get_view_mode() == ShipyardEditor.VIEW_EXTERIOR
			and after_panels.size() == exterior_panels
			and remaining_ghosts == 0
			and not editor.get_camera_preset() == "top"
			and not shipyard._interior_audit_summary_label.text.contains("open"),
		"mode=%s panels=%d ghosts=%d preset=%s exterior_preset=%s" % [
			editor.get_view_mode(), after_panels.size(), remaining_ghosts,
			editor.get_camera_preset(), exterior_preset
		]
	)
	_record_step("Toggled components off", "Exterior shell, camera framing, and materials returned; audit panel returned to its prompt.")
	await _capture("components_06_exterior_restored.png")
	await _finish(0)

func _apply_bulk_modal(shipyard, label: String) -> bool:
	if shipyard._modal == null or shipyard._modal._button_row == null:
		return false
	for child in shipyard._modal._button_row.get_children():
		if child is Button and str((child as Button).text) == label:
			(child as Button).pressed.emit()
			return true
	return false

func _contains(raw_values, needle: String) -> bool:
	if needle.is_empty() or not (raw_values is Array):
		return false
	for raw_value in raw_values:
		if str(raw_value) == needle:
			return true
	return false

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

func _remove_previous_captures() -> void:
	var dir := DirAccess.open(OUT_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("components_") and (file_name.ends_with(".png") or file_name == "components_mode_gui_report.json"):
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
		"captures": _captures
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	print("COMPONENTS MODE GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("COMPONENTS MODE GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()
	])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
