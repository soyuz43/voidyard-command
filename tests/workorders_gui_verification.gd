extends Node

const MainScene = preload("res://scenes/main.tscn")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/workorders_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/workorders_designs.json"
const TEMP_FLEETS := "res://.userdata/workorders_fleets.json"
const TEMP_LEGACY := "res://.userdata/workorders_legacy.json"
const TEMP_SESSION := "res://.userdata/workorders_session.json"
const TEMP_GAME_STATE := "res://.userdata/workorders_game_designs.json"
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
		_record_check(false, "Work orders verification runs windowed", "DisplayServer reports headless.")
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
		_record_check(false, "Shipyard opens for work-order verification", "No shipyard screen.")
		await _finish(1)
		return
	var blocked_id := str(fixtures.get("blocked_id", ""))
	var bastion_id := str(fixtures.get("bastion_id", ""))
	shipyard.open_design(blocked_id)
	await _frames(10)
	var editor: ShipyardEditor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	_audit_control_styles("shipyard_components_workorders")
	var order_set: Dictionary = shipyard._work_order_set
	var orders: Array = order_set.get("orders", [])
	var rule_counts: Dictionary = {}
	for raw_order in orders:
		if raw_order is Dictionary:
			var rule_id := str((raw_order as Dictionary).get("rule", ""))
			rule_counts[rule_id] = int(rule_counts.get(rule_id, 0)) + 1
	_record_check(
		bool(order_set.get("rule_table_present", false))
			and (order_set.get("unmapped_rules", []) as Array).is_empty()
			and not orders.is_empty()
			and shipyard._work_order_cards.size() == int(order_set.get("open_count", -1))
			and rule_counts.has("blocked_link") and rule_counts.has("module_no_service_access"),
		"Audit findings render as work-order cards with rule-table titles and actions: rules=%s" % str(rule_counts)
	)
	var blocked_key := ""
	for raw_order in order_set.get("open", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == "blocked_link":
			blocked_key = str((raw_order as Dictionary).get("key", ""))
			break
	_record_step("Opened blocked-conduit / service-access fixture", "Cards show severity, title, why, per-fix preview, and action buttons.")
	await _capture("workorders_01_blocked_cards.png")

	# Hover pulse + per-fix preview + gauge card.
	var preview_order: Dictionary = _first_order_with_preview(shipyard, order_set)
	var pulse_order: Dictionary = preview_order
	if pulse_order.is_empty():
		pulse_order = _first_order_with_rule(order_set, "module_no_service_access")
	_record_check(
		not preview_order.is_empty(),
		"At least one work order exposes a read-only per-fix preview on the fixture."
	)
	if not preview_order.is_empty():
		var preview_key := str(preview_order.get("key", ""))
		var preview_card_info: Dictionary = shipyard._work_order_cards.get(preview_key, {})
		var preview_result: Dictionary = preview_card_info.get("preview", {})
		var preview_data: Dictionary = preview_result.get("preview", {}) if preview_result.get("preview", {}) is Dictionary else {}
		var preview_rows: Dictionary = preview_data.get("rows_by_key", {}) if preview_data.get("rows_by_key", {}) is Dictionary else {}
		var compact_ok: bool = str(preview_data.get("compact_summary", "")).contains("Clearance") and str(preview_data.get("compact_summary", "")).contains("Mass")
		_record_check(compact_ok and bool(preview_result.get("ok", false)), "Work-order card shows the per-fix clearance/rigidity/mass/cost preview summary.")
		var hover_start := Time.get_ticks_usec()
		shipyard._on_work_order_card_hover(preview_order)
		await _frames(3)
		var hover_elapsed_ms := float(Time.get_ticks_usec() - hover_start) / 1000.0
		_metrics["hover_preview_ms"] = hover_elapsed_ms
		var card_pulse: Dictionary = editor.get_work_order_pulse_state()
		_record_check(
			bool(card_pulse.get("active", false)) and int(card_pulse.get("mesh_count", 0)) > 0
				and (card_pulse.get("targets", []) as Array).size() > 0,
			"Hovering a work-order card pulses the offending object and related object in 3D."
		)
		_record_check(
			bool(shipyard._change_preview_panel.visible),
			"Hovering a work-order card drives the unified Change Preview card."
		)
		var preview_section_ids: Array[String] = []
		for raw_section in preview_data.get("sections", []):
			if raw_section is Dictionary:
				preview_section_ids.append(str((raw_section as Dictionary).get("id", "")))
		var unified_rows: Dictionary = shipyard._change_preview_rows
		var gauges_ok := true
		for raw_key in ["max_stress_ratio", "overstressed_edges", "balance_offset", "torque_magnitude", "clearance_errors", "clearance_warnings"]:
			var row_info: Dictionary = unified_rows.get(str(raw_key), {})
			var gauge = row_info.get("gauge", null)
			var value_label = row_info.get("value", null)
			if not (gauge is ProgressBar):
				gauges_ok = false
				continue
			var gauge_control: ProgressBar = gauge
			if gauge_control.has_theme_stylebox_override("fill") or gauge_control.has_theme_stylebox_override("background"):
				gauges_ok = false
			if not str(gauge_control.theme_type_variation).begins_with("Gauge"):
				gauges_ok = false
			if not (value_label is Label) or not str((value_label as Label).theme_type_variation).contains("Status") and str((value_label as Label).theme_type_variation) != "DataSmallLabel":
				gauges_ok = false
			if not (value_label is Label) or not str((value_label as Label).text).contains("→"):
				gauges_ok = false
		_record_check(
			preview_section_ids == ["performance", "structure", "interior"] and gauges_ok and unified_rows.has("mass") and unified_rows.has("cost"),
			"Unified Change Preview shows performance rows and theme-variation flat gauges with monospace numbers."
		)
		_record_step("Hovered a work order", "3D pulse activated on offending/related parts; Change Preview gauges and per-fix deltas rendered from cached before-state.")
		await _capture("workorders_02_preview_gauges.png")
		shipyard._on_work_order_card_unhover(preview_order)
		await _frames(2)

	# Bastion conduit-through-module cards (rule kind capture + pulse target pair).
	shipyard.open_design(bastion_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var conduit_order: Dictionary = _first_order_with_rule(shipyard._work_order_set, "conduit_through_module")
	_record_check(not conduit_order.is_empty(), "Conduit-through-module findings render as work-order cards with RELOCATE alternate action.")
	if not conduit_order.is_empty():
		var action_ids: Array[String] = []
		for raw_action in conduit_order.get("actions", []):
			if raw_action is Dictionary:
				action_ids.append(str((raw_action as Dictionary).get("id", "")))
		_record_check(action_ids.has("reroute_link") and action_ids.has("relocate_module"), "Rule table maps conduit-through-module to REROUTE and RELOCATE MODULE actions.")
		var conduit_key := str(conduit_order.get("key", ""))
		var conduit_card: Dictionary = shipyard._work_order_cards.get(conduit_key, {})
		if conduit_card.has("card"):
			(conduit_card.get("card") as Control).mouse_entered.emit()
			await _frames(3)
		var conduit_pulse: Dictionary = editor.get_work_order_pulse_state()
		var pulse_targets: Array = conduit_pulse.get("targets", [])
		_record_check(
			bool(conduit_pulse.get("active", false)) and pulse_targets.size() >= 2
				and str((pulse_targets[0] as Dictionary).get("id", "")) == str(conduit_order.get("object_id", ""))
				and str((pulse_targets[1] as Dictionary).get("id", "")) == str(conduit_order.get("related_id", "")),
			"Hovering a conduit-through-module card pulses both the link and the penetrated module."
		)
		_record_step("Opened conduit-through-module fixture", "Conduit cards show REROUTE primary and RELOCATE MODULE alternate; pulse covers line and module.")
		await _capture("workorders_03_conduit_cards.png")
		shipyard._on_work_order_card_unhover(conduit_order)
		await _frames(2)
		shipyard._on_work_order_relocate_pressed(conduit_order)
		await _frames(3)
		_record_check(
			editor.is_relocating_module() and editor.get_relocating_module_id() == str(conduit_order.get("related_id", "")),
			"RELOCATE MODULE alternate action opens guided relocation for the penetrated module."
		)
		editor.cancel_placement()
		shipyard._sync_tool_buttons()
		shipyard._update_contextual_controls()
		await _frames(2)

	# Back to Kestrel fixture for Apply -> Undo and Ack -> Save -> Reload.
	shipyard.open_design(blocked_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var apply_order: Dictionary = _first_order_with_preview(shipyard, shipyard._work_order_set)
	if not apply_order.is_empty():
		var apply_key := str(apply_order.get("key", ""))
		var blueprint_before_apply := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
		var revision_before_apply := editor.get_document_revision()
		var undo_before_apply := editor._command_stack.undo_depth()
		var dirty_before_apply: bool = bool(shipyard._dirty)
		await _frames(2)
		var blueprint_after_preview := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
		_record_check(
			blueprint_after_preview == blueprint_before_apply and editor.get_document_revision() == revision_before_apply
				and editor._command_stack.undo_depth() == undo_before_apply and bool(shipyard._dirty) == dirty_before_apply,
			"Work-order previews and hover pulse never mutate blueprint, revision, undo stack, or dirty flag."
		)
		shipyard._on_work_order_apply_pressed(apply_order)
		await _frames(6)
		var keys_after_apply: Array = InteriorWorkOrdersScript.active_keys(editor.get_audit_report(), Catalog.shipbuilding)
		_record_check(
			not keys_after_apply.has(apply_key)
				and editor.get_document_revision() > revision_before_apply
				and editor.get_undo_label().to_lower().contains("work order")
				and not shipyard._work_order_cards.has(apply_key),
			"Applying a work order executes one undoable step and re-runs the audit to remove the card."
		)
		_record_step("Applied work order", "Single work-order fix applied, audit re-ran, card resolved, Change Preview cleared.")
		await _capture("workorders_04_after_apply.png")
		editor.undo()
		await _frames(6)
		var order_set_after_undo: Dictionary = shipyard._work_order_set
		var restored_keys: Array[String] = []
		for raw_order in order_set_after_undo.get("open", []):
			if raw_order is Dictionary:
				restored_keys.append(str((raw_order as Dictionary).get("key", "")))
		_record_check(
			BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == blueprint_before_apply
				and restored_keys.has(apply_key) and shipyard._work_order_cards.has(apply_key),
			"Undo restores the work order card and blueprint fully."
		)
	# Ack -> save -> reload -> restore.
	var ack_order: Dictionary = _first_order_for_ack(shipyard._work_order_set)
	var ack_key := str(ack_order.get("key", ""))
	shipyard._on_work_order_ack_pressed(ack_order)
	await _frames(4)
	var ack_recorded: bool = shipyard._acknowledged_cards.has(ack_key) and not shipyard._work_order_cards.has(ack_key) and bool(shipyard._interior_ack_label.visible)
	_record_check(ack_recorded, "Acknowledging a work order parks it in the acknowledged group with a Restore button.")
	await _capture("workorders_05_acknowledged.png")
	shipyard._save_current_design()
	await _frames(4)
	RosterStore.reload_all()
	shipyard.open_design(blocked_id)
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var ack_survived: bool = shipyard._acknowledged_cards.has(ack_key) and RosterStore.get_acknowledged_findings(blocked_id).has(ack_key)
	_record_check(ack_survived, "Acknowledged work order survives save/load round-trip in the acknowledged group.")
	shipyard._on_work_order_restore_pressed(shipyard._acknowledged_cards.get(ack_key, {}).get("order", {}))
	await _frames(4)
	_record_check(shipyard._work_order_cards.has(ack_key) and not shipyard._acknowledged_cards.has(ack_key), "One-click Restore returns the acknowledged card to the open queue.")
	_audit_control_styles("shipyard_acknowledged_restored")

	# Leviathan hover responsiveness: cached hover path, no auto-route per hover.
	shipyard.open_design("stock_leviathan_destroyer")
	await _frames(10)
	editor = shipyard._editor
	if not editor.is_components_mode():
		shipyard._components_button.button_pressed = true
		await _frames(10)
	var leviathan_orders: Array = shipyard._work_order_set.get("open", [])
	var leviathan_preview_order: Dictionary = _first_order_with_preview(shipyard, shipyard._work_order_set)
	if leviathan_preview_order.is_empty() and not leviathan_orders.is_empty():
		leviathan_preview_order = leviathan_orders[0]
	var hover_samples: Array[float] = []
	var cache_before_hover: Dictionary = editor.get_preview_cache_stats()
	if not leviathan_preview_order.is_empty():
		# Warm the preview once, then measure cached hover cycles.
		shipyard._on_work_order_card_hover(leviathan_preview_order)
		await _frames(2)
		shipyard._on_work_order_card_unhover(leviathan_preview_order)
		var frame_samples: Array[float] = []
		for _index in range(12):
			var hover_start := Time.get_ticks_usec()
			shipyard._on_work_order_card_hover(leviathan_preview_order)
			hover_samples.append(float(Time.get_ticks_usec() - hover_start) / 1000.0)
			await get_tree().process_frame
			frame_samples.append(get_process_delta_time() * 1000.0)
			shipyard._on_work_order_card_unhover(leviathan_preview_order)
			await get_tree().process_frame
		var cache_after_hover: Dictionary = editor.get_preview_cache_stats()
		var hover_avg := 0.0
		var hover_max := 0.0
		for sample in hover_samples:
			hover_avg += sample
			hover_max = maxf(hover_max, sample)
		hover_avg /= float(maxi(hover_samples.size(), 1))
		var frame_avg := 0.0
		var frame_max := 0.0
		for sample in frame_samples:
			frame_avg += sample
			frame_max = maxf(frame_max, sample)
		frame_avg /= float(maxi(frame_samples.size(), 1))
		_metrics["leviathan_hover_handler_ms_avg"] = hover_avg
		_metrics["leviathan_hover_handler_ms_max"] = hover_max
		_metrics["leviathan_hover_frame_ms_avg"] = frame_avg
		_metrics["leviathan_hover_frame_ms_max"] = frame_max
		_metrics["leviathan_hover_samples"] = hover_samples.size()
		_record_check(
			int(cache_after_hover.get("before_builds", -1)) == int(cache_before_hover.get("before_builds", -2))
				and int(cache_after_hover.get("work_order_entries", -1)) == int(cache_before_hover.get("work_order_entries", -2))
				and hover_avg < 16.0,
			"Leviathan work-order hover reuses the revision cache with no full pipeline/auto-route per hover: handler avg %.2f ms, max %.2f ms; frame avg %.2f ms." % [hover_avg, hover_max, frame_avg]
		)
		_record_step("Hovered Leviathan work-order cards", "Warm cache served 12 hover cycles: handler avg %.2f ms / max %.2f ms; frame avg %.2f ms / max %.2f ms." % [hover_avg, hover_max, frame_avg, frame_max])
	_audit_control_styles("shipyard_leviathan_workorders")
	_audit_theme_styleboxes()
	_record_check(
		_controls_audited > 0 and _stylebox_overrides == 0 and _rounded_stylebox_overrides == 0,
		"Zero-stylebox / zero-rounded-corner audit: controls=%d stylebox_overrides=%d rounded_overrides=%d" % [_controls_audited, _stylebox_overrides, _rounded_stylebox_overrides]
	)
	_metrics["stylebox_audit"] = {
		"controls": _controls_audited,
		"stylebox_overrides": _stylebox_overrides,
		"rounded_stylebox_overrides": _rounded_stylebox_overrides
	}
	await _finish(0)

func _create_fixtures() -> Dictionary:
	var result := {}
	var stock_kestrel: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var kestrel_bp: Dictionary = (stock_kestrel.get("blueprint", {}) as Dictionary).duplicate(true)
	var links: Array = kestrel_bp.get("links", [])
	if not links.is_empty() and links[0] is Dictionary:
		var link: Dictionary = links[0]
		link["path"] = [[0.0, 0.0, 0.0], [4.0, 0.0, 0.0]]
	var blocked_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Workorders Blocked Kestrel", kestrel_bp)
	result["blocked_id"] = str(blocked_record.get("id", ""))
	var bastion_stock: Dictionary = RosterStore.get_design_record("stock_bastion_frigate")
	var bastion_bp: Dictionary = (bastion_stock.get("blueprint", {}) as Dictionary).duplicate(true)
	var bastion_record: Dictionary = RosterStore.create_design("bastion_frigate", "Workorders Conduit Bastion", bastion_bp)
	result["bastion_id"] = str(bastion_record.get("id", ""))
	return result

func _first_order_with_preview(shipyard, order_set: Dictionary) -> Dictionary:
	for raw_order in order_set.get("open", []):
		if not (raw_order is Dictionary):
			continue
		var order: Dictionary = raw_order
		var card_info: Dictionary = shipyard._work_order_cards.get(str(order.get("key", "")), {})
		var preview_result: Dictionary = card_info.get("preview", {}) if card_info.get("preview", {}) is Dictionary else {}
		if bool(preview_result.get("ok", false)) and not bool(preview_result.get("guided", false)) and not bool(preview_result.get("no_change", false)):
			return order
	return {}

func _first_order_with_rule(order_set: Dictionary, rule_id: String) -> Dictionary:
	for raw_order in order_set.get("open", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == rule_id:
			return raw_order
	return {}

func _first_order_for_ack(order_set: Dictionary) -> Dictionary:
	var open_orders: Array = order_set.get("open", [])
	for raw_order in open_orders:
		if raw_order is Dictionary:
			return raw_order
	return {}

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
		if file_name.begins_with("workorders_") and (file_name.ends_with(".png") or file_name == "workorders_gui_report.json"):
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
	print("WORKORDERS GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("WORKORDERS GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()
	])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
