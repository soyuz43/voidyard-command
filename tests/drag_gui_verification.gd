extends Node

const MainScene = preload("res://scenes/main.tscn")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/drag_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/drag_designs.json"
const TEMP_FLEETS := "res://.userdata/drag_fleets.json"
const TEMP_LEGACY := "res://.userdata/drag_legacy.json"
const TEMP_SESSION := "res://.userdata/drag_session.json"
const TEMP_GAME_STATE := "res://.userdata/drag_game_designs.json"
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
		_record_check(false, "Drag GUI verification runs windowed", "DisplayServer reports headless.")
		await _finish(1)
		return
	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var fixtures := _create_fixtures()
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(12)
	_main._show_shipyard()
	await _frames(10)
	var shipyard = _main._current_screen
	if shipyard == null or shipyard._editor == null:
		_record_check(false, "Shipyard opens for drag verification", "No shipyard screen.")
		await _finish(1)
		return
	var kestrel_id := str(fixtures.get("kestrel_id", ""))
	var bastion_id := str(fixtures.get("bastion_id", ""))
	var blocked_id := str(fixtures.get("blocked_id", ""))
	shipyard.open_design(kestrel_id)
	await _frames(10)
	var editor: ShipyardEditor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	_audit_control_styles("shipyard_components_drag")

	var setup := _find_drag_targets(editor, 1)
	_record_check(not setup.is_empty(), "Kestrel components fixture exposes an internal module with a valid port target.")
	if setup.is_empty():
		await _finish(1)
		return
	var module_id := str(setup.get("module_id", ""))
	var target_id := str((setup.get("targets", []) as Array)[0].get("id", ""))
	var port_screen := _port_screen(editor, target_id)
	var pre_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var pre_revision := editor.get_document_revision()
	var pre_undo := editor._command_stack.undo_depth()

	# Live drag: ghost + cursor HUD + link-change preview + stress tint.
	var started := editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	await _frames(3)
	var drag_candidate = editor._drag_candidate
	var preview: Dictionary = editor.get_change_preview_for_candidate(drag_candidate) if drag_candidate != null else {}
	var link_changes: Dictionary = editor.get_candidate_link_changes(drag_candidate) if drag_candidate != null else {}
	var hud: Dictionary = editor.get_drag_hud_state()
	var tint: Dictionary = editor.get_stress_tint_state()
	var links_row: Dictionary = shipyard._change_preview_rows.get("__links__", {})
	var preview_links: Array = []
	for raw_section in preview.get("sections", []):
		if raw_section is Dictionary and str((raw_section as Dictionary).get("id", "")) == "interior":
			var raw_links = (raw_section as Dictionary).get("links", [])
			if raw_links is Array:
				preview_links = raw_links
	_record_check(
		started and drag_candidate != null and bool(drag_candidate.valid)
		and bool(hud.get("visible", false)) and str(hud.get("theme_variation", "")) == "HudPanel"
		and str(hud.get("clearance", "")).contains("Clearance")
		and str(hud.get("stress", "")).contains("Stress")
		and str(hud.get("mass_cost", "")).contains("Mass") and str(hud.get("mass_cost", "")).contains("Cost")
		and str(hud.get("links", "")).contains(str(link_changes.get("summary", "")))
		and bool(shipyard._change_preview_panel.visible)
		and not links_row.is_empty() and not preview_links.is_empty()
		and int((links_row.get("links", []) as Array).size()) == preview_links.size()
		and bool(tint.get("active", false)) and int(tint.get("edge_meshes", 0)) > 0
		and not bool(tint.get("debug_enabled", true))
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bp
		and editor.get_document_revision() == pre_revision
		and editor._command_stack.undo_depth() == pre_undo,
		"Drag shows ghost, cursor HUD, cached link-change preview in the Change Preview card, and stress tint without the debug overlay or state mutation."
	)
	_metrics["kestrel_drag_link_summary"] = str(link_changes.get("summary", ""))
	_metrics["kestrel_drag_link_counts"] = link_changes.get("counts", {})
	_metrics["drag_hud_lines"] = hud.get("lines", [])
	_record_step("Dragged internal module to compatible port", "HUD: %s | preview links: %s | tint: %s" % [str(hud.get("lines", [])), str(link_changes.get("summary", "")), str(tint)])
	await _capture("drag_01_ghost_hud_preview.png")
	# Move one pixel within the same snap to confirm the HUD tracks the pointer without re-eval.
	var stats_before_move: Dictionary = editor.get_drag_stats()
	editor.update_module_drag(port_screen + Vector2(2.0, 2.0))
	await _frames(1)
	var stats_after_move: Dictionary = editor.get_drag_stats()
	_record_check(
		int(stats_after_move.get("compile_count", -1)) == int(stats_before_move.get("compile_count", -2))
		and int(stats_after_move.get("audit_count", -1)) == int(stats_before_move.get("audit_count", -2))
		and int(stats_after_move.get("route_count", -1)) == int(stats_before_move.get("route_count", -2))
		and int(stats_after_move.get("snap_evals", -1)) == int(stats_before_move.get("snap_evals", -2)),
		"Pointer motion within a snapped candidate performs zero compile/audit/route and keeps the HUD live."
	)
	await _capture("drag_02_link_change_preview.png")

	# Commit: one undoable command, flash + cues, HUD/tint cleared.
	UiSfx.reset_telemetry()
	var commit_result = editor.finish_module_drag()
	var immediate_flashes := editor.get_active_flash_count()
	var immediate_flash_ids: Array[String] = editor.get_last_flash_ids()
	var immediate_connect_ids: Array[String] = editor.get_last_connect_flash_ids()
	var post_commit_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	_record_check(
		commit_result != null and bool(commit_result.ok) and post_commit_bp != pre_bp
		and immediate_flashes > 0 and immediate_flash_ids.has(module_id)
		and not bool(editor.get_drag_hud_state().get("visible", true))
		and not bool(editor.get_stress_tint_state().get("active", true))
		and editor.get_undo_label().to_lower().contains("relocate module")
		and editor._command_stack.undo_depth() == pre_undo + 1,
		"Releasing on a valid port commits one undoable relocation, flashes the module and links, and clears the HUD/tint."
	)
	_record_step("Committed drag relocation", "undo=%s module_flash=%s link_flash=%s" % [
		editor.get_undo_label(), str(immediate_flash_ids), str(immediate_connect_ids)])
	await _capture("drag_03_commit_flash.png")
	editor.undo()
	await _frames(3)
	var undone_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	editor.redo()
	await _frames(3)
	var redone_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	_record_check(undone_bp == pre_bp and redone_bp == post_commit_bp, "Undo/redo round-trips the dragged module position and its links.")
	editor.undo()
	await _frames(3)

	# Markers on Kestrel (linked bracket + ring), then Bastion (pin) and blocked link ring.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_camera_preset("top")
	editor.fit_camera_to_design()
	await _frames(3)
	var kestrel_entries: Array[Dictionary] = editor.get_audit_marker_entries()
	var marker_shapes_ok := not kestrel_entries.is_empty()
	var seen_shapes: Dictionary = {}
	var seen_rules: Dictionary = {}
	for entry in kestrel_entries:
		var rule_id := str(entry.get("rule", ""))
		var expected_shape := InteriorAuditScript.marker_shape(rule_id, Catalog.shipbuilding)
		seen_shapes[str(entry.get("shape", ""))] = true
		seen_rules[rule_id] = true
		if str(entry.get("shape", "")) != expected_shape:
			marker_shapes_ok = false
	_record_check(marker_shapes_ok and seen_shapes.has("linked_bracket") and seen_shapes.has("ring"), "Kestrel markers use data-driven linked-bracket and ring shapes.")
	_record_step("Captured Kestrel markers", "entries=%d shapes=%s" % [kestrel_entries.size(), str(seen_shapes.keys())])
	await _capture("drag_04_marker_shapes_kestrel.png")

	var click_focus_ok := false
	var clicked_marker_ok := false
	for entry in kestrel_entries:
		var entry_pos: Vector3 = entry.get("position", Vector3.ZERO)
		if editor._camera.is_position_behind(entry_pos):
			continue
		var marker_screen := editor._camera.unproject_position(entry_pos)
		var hit: Dictionary = editor._hit_test_audit_marker(marker_screen)
		if hit.is_empty():
			continue
		clicked_marker_ok = true
		editor._update_hover(marker_screen)
		var hover_ok := editor.hover_text.contains("AUDIT")
		editor._handle_left_click(marker_screen)
		var finding_id := str(hit.get("finding_id", ""))
		var expected_key := ""
		for raw_order in shipyard._work_order_set.get("orders", []):
			if raw_order is Dictionary and str((raw_order as Dictionary).get("finding_id", "")) == finding_id:
				expected_key = str((raw_order as Dictionary).get("key", ""))
				break
		click_focus_ok = hover_ok and not expected_key.is_empty() \
			and shipyard.get_focused_work_order_key() == expected_key \
			and not editor.selection_id.is_empty() \
			and bool(editor.get_work_order_pulse_state().get("active", false))
		break
	_record_check(clicked_marker_ok and click_focus_ok, "Clicking a marker selects the offending part, focuses its work-order card, pulses offender+related objects, and shows the hover readout.")
	await _capture("drag_05_click_to_card.png")
	var empty_screen := _find_empty_screen(editor)
	if empty_screen.x >= 0.0:
		editor._handle_left_click(empty_screen)
		await _frames(2)
	_record_check(
		editor.selection_id.is_empty() and shipyard.get_focused_work_order_key().is_empty()
		and not bool(editor.get_work_order_pulse_state().get("active", true)),
		"Empty-space click clears marker selection, card focus, and pulse."
	)

	shipyard.open_design(bastion_id)
	await _frames(10)
	editor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var bastion_entries: Array[Dictionary] = editor.get_audit_marker_entries()
	var bastion_pin_ok := false
	for entry in bastion_entries:
		seen_shapes[str(entry.get("shape", ""))] = true
		seen_rules[str(entry.get("rule", ""))] = true
		if str(entry.get("shape", "")) == "pin" and str(entry.get("rule", "")) == "conduit_through_module":
			bastion_pin_ok = true
	_record_check(bastion_pin_ok, "Conduit-through-module markers render as danger pins.")
	_record_step("Captured Bastion markers", "entries=%d rules=%s" % [bastion_entries.size(), str(seen_rules.keys())])
	await _capture("drag_06_marker_shapes_bastion.png")

	shipyard.open_design(blocked_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var blocked_entries: Array[Dictionary] = editor.get_audit_marker_entries()
	var blocked_ring_ok := false
	for entry in blocked_entries:
		seen_shapes[str(entry.get("shape", ""))] = true
		seen_rules[str(entry.get("rule", ""))] = true
		if str(entry.get("rule", "")) == "blocked_link" and str(entry.get("shape", "")) == "ring":
			blocked_ring_ok = true
	_record_check(blocked_ring_ok and seen_shapes.has("pin") and seen_shapes.has("linked_bracket") and seen_shapes.has("ring"),
		"All marker shape primitives are exercised across fixtures: pin, linked bracket, and ring.")
	_record_step("Captured blocked-link markers", "entries=%d shapes=%s" % [blocked_entries.size(), str(seen_shapes.keys())])
	await _capture("drag_07_marker_shapes_blocked.png")
	_metrics["marker_shapes_seen"] = seen_shapes.keys()
	_metrics["marker_rules_seen"] = seen_rules.keys()

	# Guided relocation tint lifecycle check.
	shipyard.open_design(kestrel_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	var guided_setup := _find_drag_targets(editor, 1)
	if not guided_setup.is_empty():
		var g_module := str(guided_setup.get("module_id", ""))
		var g_target := str((guided_setup.get("targets", []) as Array)[0].get("id", ""))
		editor.select_object("module", g_module)
		editor.begin_module_relocation()
		editor.update_placement_preview_at_screen(_port_screen(editor, g_target), {})
		await _frames(2)
		var guided_tint: Dictionary = editor.get_stress_tint_state()
		var guided_live = editor._placement_candidate
		editor.cancel_placement()
		await _frames(2)
		var guided_after: Dictionary = editor.get_stress_tint_state()
		_record_check(
			guided_live != null and bool(guided_live.valid)
			and bool(guided_tint.get("active", false)) and int(guided_tint.get("edge_meshes", 0)) > 0
			and not bool(guided_after.get("active", true)),
			"Guided relocation candidates share the temporary stress tint and restore materials on cancel."
		)

	# Leviathan drag timing: cached snap changes + pointer motion and frame times.
	shipyard.open_design(str(fixtures.get("leviathan_id", "")))
	await _frames(10)
	editor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var levi_setup := _find_drag_targets(editor, 2)
	if not levi_setup.is_empty():
		var levi_module := str(levi_setup.get("module_id", ""))
		var levi_targets: Array = levi_setup.get("targets", [])
		var p1 := _port_screen(editor, str((levi_targets[0] as Dictionary).get("id", "")))
		var p2 := _port_screen(editor, str((levi_targets[1] as Dictionary).get("id", ""))) if levi_targets.size() >= 2 else p1 + Vector2(1.0, 0.0)
		editor.begin_module_drag(levi_module)
		# Warm both snap signatures and the preview/link caches.
		editor.update_module_drag(p1)
		editor.update_module_drag(p2)
		editor.update_module_drag(p1)
		await _frames(3)
		var cache_before: Dictionary = editor.get_preview_cache_stats()
		var same_samples: Array[float] = []
		var snap_samples: Array[float] = []
		var frame_samples: Array[float] = []
		for index in range(12):
			var start := Time.get_ticks_usec()
			editor.update_module_drag(p1 + Vector2(float(index % 3), float(index % 2)))
			same_samples.append(float(Time.get_ticks_usec() - start) / 1000.0)
			await get_tree().process_frame
			frame_samples.append(get_process_delta_time() * 1000.0)
		for index in range(6):
			var start := Time.get_ticks_usec()
			editor.update_module_drag(p2 if index % 2 == 0 else p1)
			snap_samples.append(float(Time.get_ticks_usec() - start) / 1000.0)
			await get_tree().process_frame
			frame_samples.append(get_process_delta_time() * 1000.0)
		var cache_after: Dictionary = editor.get_preview_cache_stats()
		var same_avg := _average(same_samples)
		var same_max := _maximum(same_samples)
		var snap_avg := _average(snap_samples)
		var snap_max := _maximum(snap_samples)
		var frame_avg := _average(frame_samples)
		var frame_max := _maximum(frame_samples)
		_metrics["leviathan_drag_same_snap_ms_avg"] = same_avg
		_metrics["leviathan_drag_same_snap_ms_max"] = same_max
		_metrics["leviathan_drag_cached_snap_ms_avg"] = snap_avg
		_metrics["leviathan_drag_cached_snap_ms_max"] = snap_max
		_metrics["leviathan_drag_frame_ms_avg"] = frame_avg
		_metrics["leviathan_drag_frame_ms_max"] = frame_max
		_record_check(
			int(cache_after.get("compile_count", -1)) == int(cache_before.get("compile_count", -2))
			and int(cache_after.get("audit_count", -1)) == int(cache_before.get("audit_count", -2))
			and int(cache_after.get("route_count", -1)) == int(cache_before.get("route_count", -2))
			and int(cache_after.get("link_evals", -1)) == int(cache_before.get("link_evals", -2)),
			"Leviathan drag pointer motion and cached snap changes perform zero compile/audit/route."
		)
		_record_check(
			same_avg < 2.0 and snap_avg <= 2.0,
			"Leviathan drag handler stays in budget: same-snap avg %.2f ms / max %.2f ms; cached snap-change avg %.2f ms / max %.2f ms; frame avg %.2f ms / max %.2f ms." % [
				same_avg, same_max, snap_avg, snap_max, frame_avg, frame_max]
		)
		_record_step("Measured Leviathan drag timing", "same-snap avg %.2f ms, cached snap avg %.2f ms, frame avg %.2f ms" % [same_avg, snap_avg, frame_avg])
		await _capture("drag_08_leviathan_drag.png")
		editor.cancel_placement()
		await _frames(2)
	else:
		_record_check(false, "Leviathan exposes two warmable drag snap targets.")

	_audit_control_styles("shipyard_leviathan_drag")
	_audit_theme_styleboxes()
	_record_check(
		_controls_audited > 0 and _stylebox_overrides == 0 and _rounded_stylebox_overrides == 0,
		"Zero-stylebox / zero-rounded-corner audit: controls=%d stylebox_overrides=%d rounded_overrides=%d" % [
			_controls_audited, _stylebox_overrides, _rounded_stylebox_overrides]
	)
	_metrics["stylebox_audit"] = {
		"controls": _controls_audited,
		"stylebox_overrides": _stylebox_overrides,
		"rounded_stylebox_overrides": _rounded_stylebox_overrides
	}
	await _finish(0)

func _create_fixtures() -> Dictionary:
	var result := {}
	var kestrel_stock: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var kestrel_bp: Dictionary = (kestrel_stock.get("blueprint", {}) as Dictionary).duplicate(true)
	var kestrel_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Drag Kestrel", kestrel_bp)
	result["kestrel_id"] = str(kestrel_record.get("id", ""))
	var blocked_bp: Dictionary = (kestrel_stock.get("blueprint", {}) as Dictionary).duplicate(true)
	var links: Array = blocked_bp.get("links", [])
	if not links.is_empty() and links[0] is Dictionary:
		(links[0] as Dictionary)["path"] = [[0.0, 0.0, 0.0], [4.0, 0.0, 0.0]]
	var blocked_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Drag Blocked Kestrel", blocked_bp)
	result["blocked_id"] = str(blocked_record.get("id", ""))
	var bastion_stock: Dictionary = RosterStore.get_design_record("stock_bastion_frigate")
	var bastion_bp: Dictionary = (bastion_stock.get("blueprint", {}) as Dictionary).duplicate(true)
	var bastion_record: Dictionary = RosterStore.create_design("bastion_frigate", "Drag Bastion", bastion_bp)
	result["bastion_id"] = str(bastion_record.get("id", ""))
	var lev_stock: Dictionary = RosterStore.get_design_record("stock_leviathan_destroyer")
	var lev_bp: Dictionary = (lev_stock.get("blueprint", {}) as Dictionary).duplicate(true)
	var lev_record: Dictionary = RosterStore.create_design("leviathan_destroyer", "Drag Leviathan", lev_bp)
	result["leviathan_id"] = str(lev_record.get("id", ""))
	return result

func _find_drag_targets(editor: ShipyardEditor, max_targets: int) -> Dictionary:
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	var rules: Dictionary = Catalog.shipbuilding.get("exposure_rules", {})
	var resolved := editor._resolved_module_map()
	var module_ids: Array[String] = []
	for raw_id in resolved.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()
	for module_id in module_ids:
		var entry: Dictionary = resolved.get(module_id, {})
		if editor._exposure_for_module_entry(entry, rules) != "internal":
			continue
		editor.set_tool(ShipyardEditor.TOOL_SELECT)
		editor.select_object("module", module_id)
		if not editor.begin_module_relocation():
			continue
		var part := PartCatalog.get_part("module:%s" % str(entry.get("type", "")), Catalog.shipbuilding, Catalog.components)
		var required_type := editor._required_port_type_for_part(part)
		var current_host := str(entry.get("host_id", ""))
		var current_port := str(entry.get("host_port", ""))
		var targets: Array = []
		for raw_target in editor._port_targets:
			var target: Dictionary = raw_target
			if str(target.get("type", "")) != required_type:
				continue
			if str(target.get("host_type", "")) == "module" and str(target.get("host_id", "")) == module_id:
				continue
			if str(target.get("host_type", "")) == str(entry.get("host_type", "")) \
					and str(target.get("host_id", "")) == current_host \
					and str(target.get("port_id", "")) == current_port:
				continue
			var position: Vector3 = target.get("position", Vector3.ZERO)
			if editor._camera.is_position_behind(position):
				continue
			var screen := editor._camera.unproject_position(position)
			if not Rect2(Vector2.ZERO, editor._viewport.size).has_point(screen):
				continue
			var hit: Dictionary = editor._port_hit_from_target(target)
			var candidate = editor._evaluate_placement_from(position, hit)
			if candidate != null and bool(candidate.valid):
				targets.append({"id": str(target.get("id", "")), "screen": screen})
				if targets.size() >= max_targets:
					break
		editor.cancel_placement()
		if targets.size() >= max_targets:
			return {"module_id": module_id, "targets": targets}
	return {}

func _port_screen(editor: ShipyardEditor, target_id: String) -> Vector2:
	for raw_target in editor._port_targets:
		var target: Dictionary = raw_target
		if str(target.get("id", "")) == target_id:
			return editor._camera.unproject_position(target.get("position", Vector3.ZERO))
	return Vector2.ZERO

func _find_empty_screen(editor: ShipyardEditor) -> Vector2:
	var size: Vector2 = editor._viewport.size
	var margin := 4.0
	var step := 16.0
	var y := margin
	while y < size.y - margin:
		var x := margin
		while x < size.x - margin:
			var point := Vector2(x, y)
			if editor.hit_test(point).is_empty():
				return point
			x += step
		y += step
	return Vector2(-1.0, -1.0)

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

func _record_check(passed: bool, label: String, detail: String = "") -> void:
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
	_record_check(stylebox_count >= 40 and rounded == 0, "Industrial theme styleboxes remain squared (%d styleboxes, %d rounded)." % [stylebox_count, rounded])

func _collect_nodes(node: Node, out: Array) -> void:
	out.append(node)
	for child in node.get_children():
		_collect_nodes(child, out)

func _remove_previous_captures() -> void:
	var dir := DirAccess.open(OUT_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("drag_") and (file_name.ends_with(".png") or file_name == "drag_gui_report.json"):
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
	print("DRAG GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("DRAG GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()
	])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
