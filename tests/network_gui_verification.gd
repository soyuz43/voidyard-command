extends Node

## Windowed GUI verification for realistic parts, ports, connectivity, fuel, and delta-v.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/network_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/network_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/network_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/network_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/network_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/network_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/network_gui_game_designs.json"

var _main = null
var _steps: Array[Dictionary] = []
var _checks: Array[Dictionary] = []
var _captures: Array[String] = []
var _failures: Array[String] = []
var _metrics: Dictionary = {}
var _design_ids: Dictionary = {}
var _fixture_report: Dictionary = {}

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

	if not _create_fixture_designs():
		await _finish(1)
		return

	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)
	_metrics["executable"] = OS.get_executable_path()
	_metrics["display_driver"] = DisplayServer.get_name()
	_metrics["window_size_before"] = [get_window().size.x, get_window().size.y]
	await _set_window_size(Vector2i(1600, 900))
	_metrics["window_size"] = [get_window().size.x, get_window().size.y]
	_metrics["fixtures"] = _fixture_report

	if not _press_button(_main._menu_screen, "SHIPYARD", "main menu"):
		await _finish(1)
		return
	await _frames(8)
	var shipyard = _main._current_screen
	if shipyard == null or shipyard._editor == null:
		_record_check("Shipyard opens from main menu", false, "Shipyard or editor unavailable.")
		await _finish(1)
		return
	shipyard._editor._viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_record_check("Shipyard opens from main menu", not _main._menu_screen.visible and shipyard._editor != null)

	if not await _flow_stock_leviathan(shipyard):
		await _finish(1)
		return
	if not await _flow_dimension_scale(shipyard):
		await _finish(1)
		return
	if not await _flow_power_network(shipyard):
		await _finish(1)
		return
	if not await _flow_port_hover(shipyard):
		await _finish(1)
		return
	if not await _flow_weapon_rejection(shipyard):
		await _finish(1)
		return
	if not await _flow_fuel_and_stats(shipyard):
		await _finish(1)
		return
	if not await _flow_fleet_and_deploy(shipyard):
		await _finish(1)
		return

	await _finish(0)

func _create_fixture_designs() -> bool:
	var scale_source := _source("leviathan_destroyer", [
		_node("core", 0.0, 0.0, 0.0),
		_node("n_fission", -4.0, -3.2, 0.0),
		_node("n_fusion", -4.0, 0.0, 0.0),
		_node("n_antimatter", -4.0, 3.2, 0.0),
		_node("n_rail", 0.0, -2.5, 0.0),
		_node("n_pd", 0.0, 2.5, 0.0)
	], [
		_edge("e0", "core", "n_fission"),
		_edge("e1", "core", "n_fusion"),
		_edge("e2", "core", "n_antimatter"),
		_edge("e3", "core", "n_rail"),
		_edge("e4", "core", "n_pd")
	], [
		_module("m000", "n_fission", "fission_core", [1.0, 0.0, 0.0]),
		_module("m001", "n_fusion", "fusion_core", [1.0, 0.0, 0.0]),
		_module("m002", "n_antimatter", "antimatter_core", [1.0, 0.0, 0.0]),
		_module("m003", "n_rail", "rail_cannon", [1.0, 0.0, 0.0]),
		_module("m004", "n_pd", "point_defense", [1.0, 0.0, 0.0]),
		_module("m005", "core", "ion_drive", [-1.0, 0.0, 0.0]),
		_module("m006", "core", "fuel_tank_small", [1.0, 0.0, 0.0])
	])
	var power_source := _source("bastion_frigate", [
		_node("core", 0.0, 0.0, 0.0),
		_node("n1", 4.0, 0.0, 0.0),
		_node("n2", 4.0, 2.0, 0.0)
	], [
		_edge("e0", "core", "n1"),
		_edge("e1", "n1", "n2")
	], [
		_module("m000", "core", "fusion_core", [1.0, 0.0, 0.0]),
		_module("m001", "core", "plasma_drive", [-1.0, 0.0, 0.0]),
		_module("m002", "n2", "pulse_laser", [1.0, 0.0, 0.0])
	])
	var fuel_source := _source("bastion_frigate", [
		_node("core", 0.0, 0.0, 0.0),
		_node("n1", 4.0, 0.0, 0.0),
		_node("n2", 4.0, 2.0, 0.0),
		_node("n3", 0.0, 1.8, 0.0)
	], [
		_edge("e0", "core", "n1"),
		_edge("e1", "n1", "n2"),
		_edge("e2", "core", "n3")
	], [
		_module("m000", "core", "fusion_core", [1.0, 0.0, 0.0]),
		_module("m001", "core", "plasma_drive", [-1.0, 0.0, 0.0]),
		_module("m002", "n3", "fuel_tank_medium", [1.0, 0.0, 0.0])
	])
	for entry in [
		["scale", scale_source, "GUI Scale Comparison"],
		["power", power_source, "GUI Power Conduit"],
		["fuel", fuel_source, "GUI Fuel Line"]
	]:
		var key := str(entry[0])
		var created := _create_fixture_design(entry[1], str(entry[2]))
		if str(created.get("id", "")).is_empty():
			_record_check("Fixture design '%s' can be created" % key, false, str(created.get("error", "")))
			return false
		_design_ids[key] = str(created.get("id", ""))
		_fixture_report[key] = created.get("report", {})
	return true

func _create_fixture_design(source: Dictionary, display_name: String) -> Dictionary:
	ResourceNetworkScript.auto_route_missing(source, Catalog.components, Catalog.shipbuilding)
	var model := ShipDesign.from_dict(source, Catalog.shipbuilding)
	if model == null or not model.load_error.is_empty():
		return {"error": model.load_error if model != null else "model is null"}
	var evaluation := ShipCalculator.evaluate_design(
		Catalog.get_hull(model.hull_id), model, Catalog.components,
		Catalog.get_combat_config(), Catalog.shipbuilding
	)
	var stats: Dictionary = evaluation.get("stats", {})
	var validation: Dictionary = evaluation.get("validation", {})
	if not bool(validation.get("valid", false)):
		return {"error": "fixture validation failed: %s" % str(validation.get("errors", []))}
	var record := RosterStore.create_design_from_model(model, display_name)
	if record.is_empty():
		return {"error": RosterStore.last_error}
	var link_types: Array[String] = []
	for raw_link in (source.get("links", []) as Array):
		if raw_link is Dictionary:
			link_types.append(str((raw_link as Dictionary).get("resource_type", "")))
	return {
		"id": str(record.get("id", "")),
		"report": {
			"name": display_name,
			"links": link_types,
			"valid": bool(validation.get("valid", false)),
			"errors": validation.get("errors", []).duplicate(),
			"warnings": validation.get("warnings", []).duplicate(),
			"delta_v": float(stats.get("delta_v", 0.0)),
			"fuel_connected": bool(stats.get("fuel_connected", false)),
			"connectivity": (stats.get("connectivity", {}) as Dictionary).duplicate(true)
		}
	}

func _source(hull_class: String, nodes: Array, edges: Array, modules: Array) -> Dictionary:
	return {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": hull_class,
		"grid_unit": 0.5,
		"nodes": nodes,
		"edges": edges,
		"panels": [],
		"modules": modules,
		"links": [],
		"fatigue": {}
	}

func _node(node_id: String, x: float, y: float, z: float) -> Dictionary:
	return {"id": node_id, "pos": [x, y, z]}

func _edge(edge_id: String, a: String, b: String) -> Dictionary:
	return {"id": edge_id, "a": a, "b": b, "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0}

func _module(module_id: String, node_id: String, component_id: String, normal: Array) -> Dictionary:
	return {"id": module_id, "node": node_id, "type": component_id, "normal": normal}

func _flow_stock_leviathan(shipyard) -> bool:
	if not _click_design_card(shipyard._design_list, "stock_leviathan_destroyer", "shipyard design picker"):
		return false
	await _frames(8)
	await _wait_seconds(0.45)
	if not await _set_view_config(shipyard, "hero", true, true, false):
		return false
	await _wait_seconds(0.35)
	var editor: ShipyardEditor = shipyard._editor
	var visual: Dictionary = editor.get_visual_result()
	var counts: Dictionary = visual.get("counts", {})
	var colors := _visual_link_colors(visual)
	var antimatter_size := _visual_holder_max_size(visual.get("module_nodes", {}).get("m006", null))
	var fusion_size := _visual_holder_max_size(visual.get("module_nodes", {}).get("m004", null))
	_record_check(
		"Stock Leviathan opens read-only with meter-dimensioned parts and rendered conduits",
		str(shipyard._current_design_id) == "stock_leviathan_destroyer"
		and bool(editor.read_only) and int(counts.get("modules", 0)) == 22
		and int(counts.get("links", 0)) == 18
		and antimatter_size > fusion_size * 1.2
		and bool(colors.get("has_power", false)) and bool(colors.get("has_fuel", false)),
		"modules=%d links=%d antimatter=%.2f fusion=%.2f colors=%s" % [
			int(counts.get("modules", 0)), int(counts.get("links", 0)),
			antimatter_size, fusion_size, str(colors)]
	)
	_record_step("Clicked SHIPYARD then stock Leviathan", "Read-only Leviathan Dreadnought rendered with 22 dimensioned modules and 18 power/fuel conduits; large cores visibly dominate smaller reactors.")
	await _capture("network_gui_01_stock_leviathan_shipyard.png")
	return true

func _flow_dimension_scale(shipyard) -> bool:
	if not _click_design_card(shipyard._design_list, str(_design_ids.get("scale", "")), "shipyard design picker"):
		return false
	await _frames(8)
	if not await _set_view_config(shipyard, "side", false, true, false):
		return false
	await _frames(4)
	var editor: ShipyardEditor = shipyard._editor
	var visual: Dictionary = editor.get_visual_result()
	var module_nodes: Dictionary = visual.get("module_nodes", {})
	var fission := _visual_holder_max_size(module_nodes.get("m000", null))
	var fusion := _visual_holder_max_size(module_nodes.get("m001", null))
	var antimatter := _visual_holder_max_size(module_nodes.get("m002", null))
	var rail := _visual_holder_max_size(module_nodes.get("m003", null))
	var point_defense := _visual_holder_max_size(module_nodes.get("m004", null))
	var resolved := _resolved_modules_by_id(editor)
	_metrics["scale_comparison"] = {
		"fission_render_size": fission,
		"fusion_render_size": fusion,
		"antimatter_render_size": antimatter,
		"rail_render_size": rail,
		"point_defense_render_size": point_defense,
		"fission_dimensions": _vec3_array(resolved.get("m000", {}).get("dimensions", Vector3.ZERO)),
		"fusion_dimensions": _vec3_array(resolved.get("m001", {}).get("dimensions", Vector3.ZERO)),
		"antimatter_dimensions": _vec3_array(resolved.get("m002", {}).get("dimensions", Vector3.ZERO)),
		"rail_dimensions": _vec3_array(resolved.get("m003", {}).get("dimensions", Vector3.ZERO)),
		"point_defense_dimensions": _vec3_array(resolved.get("m004", {}).get("dimensions", Vector3.ZERO))
	}
	_record_check(
		"Reactor and weapon render sizes increase with authored meter dimensions",
		fission > 0.5 and fission < fusion and fusion < antimatter
		and rail > point_defense * 2.0,
		"reactors=%.2f<%.2f<%.2f rail=%.2f pd=%.2f" % [
			fission, fusion, antimatter, rail, point_defense]
	)
	_record_step("Clicked SIDE and DRY DOCK OFF", "Scale benchmark framed orthographically: fission, fusion, and antimatter cores step up in size, and the rail cannon dwarfs the point-defense battery.")
	await _capture("network_gui_02_scale_comparison.png")
	return true

func _flow_power_network(shipyard) -> bool:
	if not _click_design_card(shipyard._design_list, str(_design_ids.get("power", "")), "shipyard design picker"):
		return false
	await _frames(8)
	if not await _set_view_config(shipyard, "side", false, true, false):
		return false
	await _frames(4)
	var editor: ShipyardEditor = shipyard._editor
	var visual: Dictionary = editor.get_visual_result()
	var counts: Dictionary = visual.get("counts", {})
	var colors := _visual_link_colors(visual)
	var connectivity_text := str(shipyard._stat_labels.get("connectivity").text) if shipyard._stat_labels.has("connectivity") else ""
	_record_check(
		"Non-adjacent reactor and laser auto-route yellow power conduits",
		int(counts.get("links", 0)) == 2 and bool(colors.get("has_power", false))
		and not bool(colors.get("has_fuel", false))
		and connectivity_text.contains("Power 2/2") and connectivity_text.contains("Links 2"),
		"links=%d colors=%s connectivity='%s'" % [int(counts.get("links", 0)), str(colors), connectivity_text]
	)
	_record_step("Clicked GUI Power Conduit design and SIDE", "Fusion core, plasma drive, and remote pulse laser are connected by two auto-routed yellow power conduits; fuel stays unlinked without a tank.")
	await _capture("network_gui_03_power_conduits.png")

	if not _press_button(shipyard, "NETWORK ON [N]", "shipyard toolbar", true):
		return false
	await _frames(3)
	var hidden_counts: Dictionary = editor.get_visual_result().get("counts", {})
	var hidden_ok := int(hidden_counts.get("links", -1)) == 0 and not editor.network_overlay_enabled
	if not _press_button(shipyard, "NETWORK OFF [N]", "shipyard toolbar", true):
		return false
	await _frames(3)
	var shown_counts: Dictionary = editor.get_visual_result().get("counts", {})
	_record_check(
		"NETWORK toggle hides and restores conduit rendering without deleting links",
		hidden_ok and int(shown_counts.get("links", 0)) == 2 and editor.network_overlay_enabled
		and (editor.design.links as Array).size() == 2,
		"hidden_links=%d shown_links=%d records=%d" % [
			int(hidden_counts.get("links", -1)), int(shown_counts.get("links", 0)),
			(editor.design.links as Array).size()]
	)
	_record_step("Clicked NETWORK toggle off and on", "Conduit meshes disappeared while link records remained, then returned when the overlay was re-enabled.")
	return true

func _flow_port_hover(shipyard) -> bool:
	var editor: ShipyardEditor = shipyard._editor
	if not await _set_view_config(shipyard, "side", false, true, false):
		return false
	var select_button: Button = shipyard._tool_buttons.get(ShipyardEditor.TOOL_SELECT, null) as Button
	if select_button == null:
		_record_check("Select tool button is available", false, "Missing select tool button.")
		return false
	_record_step("Clicked Select tool", "Port overlay is off; hover must reveal the ports on the hovered part.")
	select_button.pressed.emit()
	await _frames(3)
	var state_before_clear := {
		"selection_type": editor.selection_type,
		"selection_id": editor.selection_id,
		"active_tool": editor.active_tool,
		"dragging_orbit": editor._dragging_orbit,
		"dragging_pan": editor._dragging_pan,
		"port_overlay_enabled": editor.port_overlay_enabled,
		"last_mouse": [editor._last_mouse.x, editor._last_mouse.y]
	}
	await _settle_mouse(editor, Vector2(5.0, 5.0))
	var hidden_count := _visible_port_targets(editor).size()

	var resolved := _resolved_modules_by_id(editor)
	var laser: Dictionary = resolved.get("m002", {})
	var laser_center: Vector3 = laser.get("center", Vector3.ZERO)
	if laser_center.is_zero_approx():
		_record_check("Pulse laser module is available for port hover", false, "Missing m002 pulse_laser center.")
		return false
	var camera: ShipyardCamera = editor._camera
	camera.target = laser_center
	camera.ortho_size = 3.5
	camera.size = camera.ortho_size
	camera._fit_active = false
	camera.preset = "custom"
	camera.update_camera_transform()
	await _frames(4)
	var module_screen := camera.unproject_position(laser_center)
	var module_hit := editor.hit_test(module_screen)
	await _settle_mouse(editor, module_screen)
	var hover_immediate := editor.hover_type
	var hover_id_immediate := editor.hover_id
	var visible_immediate := _visible_port_targets(editor).size()
	var after_module_hover := _visible_port_targets(editor)
	var module_hover_ok := (
		str(module_hit.get("type", "")) == "module"
		and str(module_hit.get("id", "")) == "m002"
		and (hover_immediate == "module" or editor.hover_type == "module")
		and hidden_count == 0 and visible_immediate >= 1
	)
	var module_targets: Array = []
	for raw_target in editor._port_targets:
		if raw_target is Dictionary and str((raw_target as Dictionary).get("host_id", "")) == "m002":
			var target: Dictionary = raw_target
			var marker = target.get("marker", null)
			module_targets.append({
				"id": str(target.get("id", "")),
				"host_type": str(target.get("host_type", "")),
				"port_type": str(target.get("type", "")),
				"visible": bool(marker.visible) if marker is MeshInstance3D else false
			})
	_metrics["port_hover_debug"] = {
		"state_before_clear": state_before_clear,
		"hover_immediate": hover_immediate,
		"hover_id_immediate": hover_id_immediate,
		"selection_type": editor.selection_type,
		"selection_id": editor.selection_id,
		"active_tool": editor.active_tool,
		"dragging_orbit": editor._dragging_orbit,
		"dragging_pan": editor._dragging_pan,
		"last_mouse": [editor._last_mouse.x, editor._last_mouse.y],
		"laser_center": _vec3_array(laser_center),
		"module_screen": [module_screen.x, module_screen.y],
		"viewport_container_size": [editor._viewport_container.size.x, editor._viewport_container.size.y],
		"viewport_size": [editor._viewport.size.x, editor._viewport.size.y],
		"module_hit": module_hit.duplicate(true),
		"hover_type": editor.hover_type,
		"hover_id": editor.hover_id,
		"hover_text": editor.hover_text,
		"hidden_count": hidden_count,
		"visible_after_module_hover": after_module_hover.size(),
		"port_target_total": editor._port_targets.size(),
		"module_targets": module_targets
	}

	var port_target: Dictionary = _visible_port_target_for_host(editor, "module", "m002")
	if port_target.is_empty():
		_record_check("Hovered module reveals its power port marker", false, "No visible port marker on module m002. debug=%s" % str(_metrics["port_hover_debug"]))
		return false
	var port_screen := camera.unproject_position(port_target.get("position", Vector3.ZERO))
	await _settle_mouse(editor, port_screen)
	var port_hover_immediate := editor.hover_type
	var port_text_immediate := editor.hover_text
	var port_visible_immediate := _visible_port_targets(editor).size()
	var visible_after_port := _visible_port_targets(editor)
	_record_check(
		"Port markers appear on hover and identify the port type",
		module_hover_ok and (port_hover_immediate == "port" or editor.hover_type == "port")
		and port_text_immediate.contains("PORT power_in") and port_text_immediate.contains("module m002")
		and port_visible_immediate >= 1 and visible_after_port.size() >= 1,
		"hidden=%d module_visible=%d port_visible=%d hover='%s'" % [
			hidden_count, after_module_hover.size(), visible_after_port.size(), editor.hover_text]
	)
	_record_step("Hovered the pulse laser then its power port", "With PORTS overlay off, the module hover revealed a colored power_in marker and hovering the marker showed 'PORT power_in [power_in] ... module m002'.")
	await _capture("network_gui_04_port_markers_hover.png")
	return true

func _flow_weapon_rejection(shipyard) -> bool:
	var editor: ShipyardEditor = shipyard._editor
	var tray_button: Button = shipyard._parts_tray_buttons.get("module:pulse_laser", null) as Button
	if tray_button == null:
		_record_check("Pulse Laser tray entry is available", false, "Missing module:pulse_laser.")
		return false
	_record_step("Clicked tray part 'PULSE LASER'", "Mount Module tool activated for pulse laser against the editable power test design.")
	tray_button.pressed.emit()
	await _frames(3)
	if not await _set_view_config(shipyard, "side", false, true, false):
		return false
	var module_count_before := int(shipyard._stats.get("module_count", 0))
	var click_point := _find_edge_click_screen(editor, "e1")
	if not click_point.get("ok", false):
		_record_check("Bare girder e1 can be targeted through the viewport", false, str(click_point))
		return false
	var screen: Vector2 = click_point.get("screen", Vector2.ZERO)
	await _settle_mouse(editor, screen)
	_record_step("Clicked bare girder e1 in the viewport", "Synthetic left click pressed the real SubViewportContainer input handler at the projected girder midpoint.")
	_emit_left_click(editor, screen)
	await _frames(4)
	var result: Dictionary = editor._last_placement_result
	var codes: Array[String] = []
	for raw_reason in result.get("reasons", []):
		if raw_reason is Dictionary:
			codes.append(str((raw_reason as Dictionary).get("code", "")))
	var result_message := str(result.get("message", ""))
	var feedback := str(shipyard._placement_feedback_label.text)
	var module_count_after := int(shipyard._stats.get("module_count", 0))
	var message_ok := (
		result_message.contains("weapon_mount") and result_message.contains("girder e1")
		and result_message.contains("weapon hardpoint")
	)
	_metrics["rejection"] = {
		"codes": codes.duplicate(),
		"message": result_message,
		"feedback_label": feedback,
		"module_count_before": module_count_before,
		"module_count_after": module_count_after
	}
	_record_check(
		"Weapon on bare girder is rejected with structured port mismatch feedback",
		not bool(result.get("ok", true)) and codes.has("PORT_TYPE_MISMATCH") and message_ok
		and feedback.contains("weapon_mount") and feedback.contains("girder e1")
		and feedback.contains("weapon hardpoint") and module_count_after == module_count_before,
		"codes=%s message='%s' feedback='%s'" % [str(codes), result_message, feedback]
	)
	_record_step("Observed structured rejection", "UI feedback named the missing weapon_mount port on girder e1 and directed the player to a hull module or weapon hardpoint; no module was added.")
	await _capture("network_gui_05_weapon_on_girder_rejected.png")
	return true

func _flow_fuel_and_stats(shipyard) -> bool:
	if not _click_design_card(shipyard._design_list, str(_design_ids.get("fuel", "")), "shipyard design picker"):
		return false
	await _frames(8)
	if not await _set_view_config(shipyard, "side", false, true, false):
		return false
	_scroll_stats_to_bottom(shipyard)
	await _frames(4)
	var editor: ShipyardEditor = shipyard._editor
	var visual: Dictionary = editor.get_visual_result()
	var counts: Dictionary = visual.get("counts", {})
	var colors := _visual_link_colors(visual)
	var stats: Dictionary = shipyard._stats
	var fuel_label := str(shipyard._stat_labels.get("fuel").text) if shipyard._stat_labels.has("fuel") else ""
	var delta_label := str(shipyard._stat_labels.get("delta_v").text) if shipyard._stat_labels.has("delta_v") else ""
	var connectivity_label := str(shipyard._stat_labels.get("connectivity").text) if shipyard._stat_labels.has("connectivity") else ""
	var validation_text := _collect_label_texts(shipyard._validation_box)
	var connectivity: Dictionary = stats.get("connectivity", {})
	_metrics["fuel_stats"] = {
		"fuel_label": fuel_label,
		"delta_v_label": delta_label,
		"connectivity_label": connectivity_label,
		"validation_text": validation_text,
		"fuel_capacity": float(stats.get("fuel_capacity", 0.0)),
		"usable_fuel": float(stats.get("usable_fuel", 0.0)),
		"fuel_connected": bool(stats.get("fuel_connected", false)),
		"delta_v": float(stats.get("delta_v", 0.0)),
		"weighted_isp": float(stats.get("weighted_isp", 0.0)),
		"connectivity": connectivity.duplicate(true),
		"link_colors": colors
	}
	_record_check(
		"Fuel tank and engine auto-route an orange fuel conduit and pass connectivity",
		int(counts.get("links", 0)) == 2 and bool(colors.get("has_power", false)) and bool(colors.get("has_fuel", false))
		and bool(stats.get("fuel_connected", false)) and absf(float(stats.get("usable_fuel", 0.0)) - 60.0) < 0.01
		and absf(float(stats.get("fuel_capacity", 0.0)) - 60.0) < 0.01,
		"links=%d colors=%s fuel=%.1f/%.1f connected=%s" % [
			int(counts.get("links", 0)), str(colors), float(stats.get("usable_fuel", 0.0)),
			float(stats.get("fuel_capacity", 0.0)), str(stats.get("fuel_connected", false))]
	)
	_record_check(
		"Stats panel exposes linked fuel, positive delta-v, connectivity counts, and no blocking/connectivity warnings",
		fuel_label.contains("60.0 / 60.0 t") and fuel_label.contains("linked")
		and delta_label.contains("m/s") and delta_label.contains("Isp")
		and connectivity_label.contains("Power 1/1") and connectivity_label.contains("Fuel 1/1")
		and connectivity_label.contains("Links 2")
		and float(stats.get("delta_v", 0.0)) > 1000.0
		and not validation_text.contains("ERROR:")
		and not validation_text.contains("no power connection")
		and not validation_text.contains("no fuel connection")
		and not validation_text.contains("No fuel tanks installed")
		and not validation_text.contains("is blocked"),
		"fuel='%s' delta='%s' conn='%s' validation='%s'" % [
			fuel_label, delta_label, connectivity_label, validation_text.replace("\n", " | ")]
	)
	_record_step("Clicked GUI Fuel Line design, SIDE, and scrolled LIVE PERFORMANCE", "Two auto-routed conduits are visible (yellow power and orange fuel). Stats show 60.0 / 60.0 t linked fuel, positive delta-v with weighted Isp, Power 1/1 | Fuel 1/1 | Links 2, and no blocking validation messages.")
	await _capture("network_gui_06_fuel_line_stats.png")
	return true

func _flow_fleet_and_deploy(shipyard) -> bool:
	if not _press_button(shipyard, "< MENU", "shipyard header", true):
		return false
	await _frames(8)
	if not _main._menu_screen.visible:
		_record_check("Shipyard returns to main menu", false, "Main menu did not become visible.")
		return false
	if not _press_button(_main._menu_screen, "FLEET ROSTER", "main menu"):
		return false
	await _frames(8)
	var roster = _main._current_screen
	if roster == null or not roster.has_method("_on_deploy_pressed"):
		_record_check("Fleet Roster opens from main menu", false, "Fleet roster unavailable.")
		return false
	if not _select_picker_metadata(roster._fleet_picker, "stock_fleet_3_line", "fleet roster picker"):
		return false
	await _frames(6)
	var delta_summary := str(roster._summary_labels.get("delta_v").text) if roster._summary_labels.has("delta_v") else ""
	var fuel_summary := str(roster._summary_labels.get("fuel").text) if roster._summary_labels.has("fuel") else ""
	var connectivity_summary := str(roster._summary_labels.get("connectivity").text) if roster._summary_labels.has("connectivity") else ""
	_record_check(
		"Stock 3v3 fleet roster shows delta-v, fuel, and connectivity summaries",
		str(roster._fleet.get("id", "")) == "stock_fleet_3_line"
		and roster._slot_container.get_child_count() == 3
		and delta_summary.contains("m/s") and fuel_summary.contains("t")
		and connectivity_summary.contains("/"),
		"slots=%d delta='%s' fuel='%s' connectivity='%s'" % [
			roster._slot_container.get_child_count(), delta_summary, fuel_summary, connectivity_summary]
	)
	_record_step("Clicked FLEET ROSTER and selected Line Squadron", "Stock 3v3 fleet shows three slots and summary values for average/minimum delta-v, linked fuel, and connected ships.")
	await _capture("network_gui_07_fleet_roster.png")

	if not _press_button(roster, "DEPLOY TO BATTLE", "fleet roster", true):
		return false
	await _frames(8)
	var deploy = _main._current_screen
	if deploy == null or not deploy.has_method("build_current_config"):
		_record_check("Deploy screen opens from fleet roster", false, "Deploy screen unavailable.")
		return false
	if not _select_picker_metadata(deploy._enemy_picker, "stock_fleet_3_line", "deploy enemy picker"):
		return false
	await _frames(5)
	var config: Dictionary = deploy.build_current_config()
	var player_texts := _collect_label_texts(deploy._player_summary_box)
	var enemy_texts := _collect_label_texts(deploy._enemy_summary_box)
	_record_check(
		"Deploy screen builds a valid 3v3 configuration with fleet resource summaries",
		bool(config.get("ok", false))
		and deploy.get_selected_player_fleet_id() == "stock_fleet_3_line"
		and deploy.get_selected_enemy_fleet_id() == "stock_fleet_3_line"
		and player_texts.contains("Avg Delta-v") and player_texts.contains("connected")
		and enemy_texts.contains("Avg Delta-v") and enemy_texts.contains("connected"),
		"ok=%s player=%s enemy=%s" % [
			str(config.get("ok", false)), deploy.get_selected_player_fleet_id(), deploy.get_selected_enemy_fleet_id()]
	)
	_record_step("Clicked DEPLOY TO BATTLE and selected stock Line Squadron as enemy", "Deploy remains healthy for 3v3, with both fleet panels showing resource-connected summaries and delta-v.")
	await _capture("network_gui_08_fleet_deploy.png")
	return true

func _set_view_config(shipyard, preset: String, dry_dock: bool, network: bool, ports: bool) -> bool:
	var editor: ShipyardEditor = shipyard._editor
	if editor.is_dry_dock_enabled() != dry_dock:
		var dry_text := "DRY DOCK ON [D]" if editor.is_dry_dock_enabled() else "DRY DOCK OFF [D]"
		if not _press_button(shipyard, dry_text, "shipyard toolbar", true):
			return false
		await _frames(2)
	if editor.network_overlay_enabled != network:
		var network_text := "NETWORK ON [N]" if editor.network_overlay_enabled else "NETWORK OFF [N]"
		if not _press_button(shipyard, network_text, "shipyard toolbar", true):
			return false
		await _frames(2)
	if editor.port_overlay_enabled != ports:
		var port_text := "PORTS ON [P]" if editor.port_overlay_enabled else "PORTS OFF [P]"
		if not _press_button(shipyard, port_text, "shipyard toolbar", true):
			return false
		await _frames(2)
	var camera_button: Button = shipyard._camera_preset_buttons.get(preset, null) as Button
	if camera_button == null:
		_record_check("Camera preset '%s' is available" % preset, false)
		return false
	_record_step("Clicked camera '%s'" % camera_button.text, "Shipyard camera switched to the %s view." % preset)
	camera_button.pressed.emit()
	await _frames(3)
	return true

func _visual_link_colors(visual: Dictionary) -> Dictionary:
	var colors: Array[Color] = []
	var link_nodes: Dictionary = visual.get("link_nodes", {})
	for raw_id in link_nodes.keys():
		_collect_mesh_colors(link_nodes.get(raw_id, null), colors)
	var power_color := PaletteData.resolve_required("palette:ship.network.power", "network.power")
	var fuel_color := PaletteData.resolve_required("palette:ship.network.fuel", "network.fuel")
	var blocked_color := PaletteData.resolve_required("palette:ship.network.blocked", "network.blocked")
	var has_power := false
	var has_fuel := false
	var has_blocked := false
	for color in colors:
		has_power = has_power or _color_close(color, power_color)
		has_fuel = has_fuel or _color_close(color, fuel_color)
		has_blocked = has_blocked or _color_close(color, blocked_color)
	return {
		"link_count": link_nodes.size(),
		"color_samples": colors.size(),
		"has_power": has_power,
		"has_fuel": has_fuel,
		"has_blocked": has_blocked
	}

func _collect_mesh_colors(node, output: Array[Color]) -> void:
	if not (node is Node):
		return
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = node
		var material = mesh_instance.material_override
		if material is StandardMaterial3D:
			output.append((material as StandardMaterial3D).albedo_color)
	for child in (node as Node).get_children():
		_collect_mesh_colors(child, output)

func _color_close(first: Color, second: Color) -> bool:
	return absf(first.r - second.r) <= 0.02 and absf(first.g - second.g) <= 0.02 and absf(first.b - second.b) <= 0.02

func _visual_holder_max_size(holder) -> float:
	if not (holder is Node3D):
		return 0.0
	var sizes: Array[float] = []
	_collect_holder_mesh_sizes(holder, Vector3.ONE, sizes)
	var best := 0.0
	for value in sizes:
		best = maxf(best, value)
	return best

func _collect_holder_mesh_sizes(node: Node, inherited_scale: Vector3, sizes: Array[float]) -> void:
	for child in node.get_children():
		if not (child is Node3D):
			continue
		var child_node: Node3D = child
		var local_scale := child_node.transform.basis.get_scale().abs()
		var combined := Vector3(
			inherited_scale.x * local_scale.x,
			inherited_scale.y * local_scale.y,
			inherited_scale.z * local_scale.z
		)
		if child_node is MeshInstance3D:
			var mesh_instance: MeshInstance3D = child_node
			var mesh = mesh_instance.mesh
			if mesh is Mesh:
				var size: Vector3 = (mesh as Mesh).get_aabb().size * combined
				sizes.append(maxf(size.x, maxf(size.y, size.z)))
		_collect_holder_mesh_sizes(child_node, combined, sizes)

func _resolved_modules_by_id(editor: ShipyardEditor) -> Dictionary:
	var result: Dictionary = {}
	for raw_entry in ModuleMountSystem.resolve_modules(editor._graph, Catalog.components, editor.config):
		if raw_entry is Dictionary:
			result[str((raw_entry as Dictionary).get("id", ""))] = raw_entry
	return result

func _visible_port_targets(editor: ShipyardEditor) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_target in editor._port_targets:
		if not (raw_target is Dictionary):
			continue
		var target: Dictionary = raw_target
		var marker = target.get("marker", null)
		if marker is MeshInstance3D:
			var marker_instance: MeshInstance3D = marker
			if marker_instance.visible and marker_instance.is_visible_in_tree():
				result.append(target)
	return result

func _visible_port_target_for_host(editor: ShipyardEditor, host_type: String, host_id: String) -> Dictionary:
	for target in _visible_port_targets(editor):
		if str(target.get("host_type", "")) == host_type and str(target.get("host_id", "")) == host_id:
			return target
	return {}

func _emit_mouse_motion(editor: ShipyardEditor, position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = editor._viewport_container.get_global_rect().position + position
	event.relative = Vector2.ZERO
	editor._viewport_container.gui_input.emit(event)

func _settle_mouse(editor: ShipyardEditor, position: Vector2) -> void:
	_emit_mouse_motion(editor, position)
	await _frames(2)

func _emit_left_click(editor: ShipyardEditor, position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.global_position = editor._viewport_container.get_global_rect().position + position
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		editor._viewport_container.gui_input.emit(event)

func _find_edge_click_screen(editor: ShipyardEditor, edge_id: String) -> Dictionary:
	if editor._graph == null or editor._camera == null:
		return {"ok": false, "reason": "Graph or camera unavailable."}
	var edge: Dictionary = editor._graph.get_edge(edge_id)
	if edge.is_empty():
		return {"ok": false, "reason": "Edge %s not found." % edge_id}
	var first: Dictionary = editor._graph.get_node(str(edge.get("a", "")))
	var second: Dictionary = editor._graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		return {"ok": false, "reason": "Edge %s endpoints unavailable." % edge_id}
	var a := SkeletonGraph.array_to_vector(first.get("pos", []))
	var b := SkeletonGraph.array_to_vector(second.get("pos", []))
	var rect: Rect2 = editor._viewport_container.get_rect()
	for fraction in [0.5, 0.4, 0.6, 0.3, 0.7, 0.25, 0.75]:
		var world := a.lerp(b, float(fraction))
		var screen := editor._camera.unproject_position(world)
		if not rect.has_point(screen):
			continue
		var hit := editor.hit_test(screen)
		if str(hit.get("type", "")) == "edge" and str(hit.get("id", "")) == edge_id:
			return {"ok": true, "screen": screen, "world": world, "hit": hit}
	return {"ok": false, "reason": "No sampled point on %s hit the edge in tool mode." % edge_id}

func _scroll_stats_to_bottom(shipyard) -> void:
	var current: Node = shipyard._stat_labels.get("fuel", null)
	while current != null and not (current is ScrollContainer):
		current = current.get_parent()
	if current is ScrollContainer:
		var scroll: ScrollContainer = current
		var bar: VScrollBar = scroll.get_v_scroll_bar()
		scroll.scroll_vertical = int(bar.max_value)

func _collect_label_texts(root: Node) -> String:
	if root == null:
		return ""
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	var texts: PackedStringArray = []
	for node in nodes:
		if node is Label and node.is_visible_in_tree():
			texts.append((node as Label).text)
	return "\n".join(texts)

func _select_picker_metadata(picker: OptionButton, metadata: String, location: String) -> bool:
	if picker == null:
		_record_check("Dropdown available", false, location)
		return false
	for index in range(picker.item_count):
		if str(picker.get_item_metadata(index)) == metadata:
			picker.select(index)
			picker.item_selected.emit(index)
			_record_step("Selected dropdown item '%s'" % picker.get_item_text(index), location)
			return true
	_record_check("Dropdown option available", false, "%s missing %s." % [location, metadata])
	return false

func _vec3_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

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
	var failed := _failures.size() > 0
	if failed:
		exit_code = 1
	var report := {
		"completed": not failed,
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
	print("NETWORK GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("NETWORK GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
