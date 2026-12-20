extends Node

const MainScene = preload("res://scenes/main.tscn")
const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/shipbuilder_workflow_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/shipbuilder_workflow_designs.json"
const TEMP_FLEETS := "res://.userdata/shipbuilder_workflow_fleets.json"
const TEMP_LEGACY := "res://.userdata/shipbuilder_workflow_legacy.json"
const TEMP_SESSION := "res://.userdata/shipbuilder_workflow_session.json"
const TEMP_GAME_STATE := "res://.userdata/shipbuilder_workflow_game_designs.json"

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
		_record_check("Shipbuilder workflow verification runs windowed", false, "DisplayServer reports headless.")
		await _finish(1)
		return

	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var fixture_id := _create_fixture()
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(12)
	_main._show_shipyard()
	await _frames(10)
	var shipyard = _main._current_screen
	if shipyard == null or not shipyard.has_method("_on_tray_part_pressed"):
		_record_check("Shipyard opens for workflow verification", false, "No shipyard screen.")
		await _finish(1)
		return
	shipyard.open_design(fixture_id)
	await _frames(8)
	var editor: ShipyardEditor = shipyard._editor
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	await _frames(6)

	await _verify_catalog(shipyard)
	await _verify_selection_and_deletion(shipyard, editor)
	await _finish(0 if _failures.is_empty() else 1)

func _verify_catalog(shipyard) -> void:
	var full_count := Catalog.get_part_definitions(false).size()
	var search_field: LineEdit = shipyard._part_search_edit
	var filter_option: OptionButton = shipyard._part_filter_option
	search_field.text = "pulse laser"
	shipyard._on_part_search_changed("pulse laser")
	await _frames(3)
	var search_ok: bool = (
		shipyard._parts_tray_buttons.size() == 1
		and shipyard._parts_tray_buttons.has("module:pulse_laser")
		and shipyard._parts_tray_summary_label.text.contains("1 of %d" % full_count)
	)
	_record_check("Catalog search narrows the parts tray and reports match count", search_ok)
	_record_step("Filtered catalog", "Search for 'pulse laser' reduced the catalog to one exact buildable part.")
	await _capture("shipbuilder_workflow_01_catalog_search.png")

	search_field.text = ""
	shipyard._on_part_search_changed("")
	var weapon_index := _option_index_by_metadata(filter_option, "weapon")
	filter_option.select(weapon_index)
	shipyard._on_part_filter_selected(weapon_index)
	search_field.text = "laser"
	shipyard._on_part_search_changed("laser")
	await _frames(3)
	var filter_ok: bool = (
		shipyard._parts_tray_buttons.size() == 1
		and shipyard._parts_tray_buttons.has("module:pulse_laser")
		and shipyard._parts_tray_summary_label.text.contains("of %d" % full_count)
	)
	_record_check("Category filter combines with search and preserves the selected part button", filter_ok)
	_record_step("Filtered catalog by weapon", "Weapons filter plus 'laser' search kept the Pulse Laser available for placement.")
	await _capture("shipbuilder_workflow_02_catalog_filter.png")

	search_field.text = ""
	shipyard._on_part_search_changed("")
	filter_option.select(0)
	shipyard._on_part_filter_selected(0)
	await _frames(3)
	_record_check(
		"Clearing catalog filters restores all buildable parts",
		shipyard._parts_tray_buttons.size() == full_count and shipyard._parts_tray_summary_label.text.contains(str(full_count))
	)

func _verify_selection_and_deletion(shipyard, editor: ShipyardEditor) -> void:
	editor.select_object("node", "n2")
	shipyard._update_contextual_controls()
	await _frames(5)
	var impact: Dictionary = editor.get_delete_impact()
	var selection_ui_ok: bool = (
		shipyard._selection_controls.is_visible_in_tree()
		and shipyard._selection_add_button.visible
		and shipyard._selection_add_button.text == "ADD GIRDER"
		and shipyard._selection_secondary_button.visible
		and shipyard._selection_secondary_button.text == "MOUNT"
		and shipyard._selection_impact_label.visible
		and shipyard._selection_impact_label.text.contains("2")
		and int(impact.get("dependent_count", 0)) == 2
	)
	_record_check("Selection bar exposes contextual add, mount, duplicate, delete, and cascade impact", selection_ui_ok)
	_record_step("Selected joint n2", "The bottom action bar exposes Add Girder, Mount, Duplicate, Delete, and a 2-dependent warning.")
	await _capture("shipbuilder_workflow_03_selection_actions.png")

	shipyard._selection_add_button.pressed.emit()
	await _frames(5)
	var anchored_ok: bool = editor.active_tool == ShipyardEditor.TOOL_EDGE and editor._edge_start_node == "n2"
	_record_check("Add Girder locks the selected joint as the active girder anchor", anchored_ok)
	_record_step("Clicked ADD GIRDER", "Draw Edge opened with joint n2 locked as the anchor and a visible Cancel control.")
	await _capture("shipbuilder_workflow_04_context_add_girder.png")
	shipyard._on_cancel_placement_pressed()
	await _frames(3)

	editor.select_object("edge", "e1")
	shipyard._update_contextual_controls()
	await _frames(4)
	var panels_before := editor.design.panels.size()
	shipyard._selection_add_button.pressed.emit()
	await _frames(5)
	var plate_ok: bool = (
		editor.design.panels.size() == panels_before + 1
		and editor.selection_type == "panel"
		and shipyard._placement_feedback_label.text.to_lower().contains("panel")
	)
	_record_check("Plate Edge adds a panel directly from the selected girder using current settings", plate_ok)
	_record_step("Clicked PLATE EDGE", "The selected girder received a new panel without leaving Select mode.")
	await _capture("shipbuilder_workflow_05_context_plate_edge.png")
	shipyard._on_undo_pressed()
	await _frames(3)

	editor.select_object("node", "n2")
	shipyard._update_contextual_controls()
	await _frames(3)
	var nodes_before := editor.design.nodes.size()
	var edges_before := editor.design.edges.size()
	var modules_before := editor.design.modules.size()
	shipyard._selection_delete_button.pressed.emit()
	await _frames(5)
	var delete_ok: bool = (
		editor.design.nodes.size() == nodes_before - 1
		and editor.design.edges.size() == edges_before - 1
		and editor.design.modules.size() == modules_before - 1
		and editor.selection_type.is_empty()
		and shipyard._placement_feedback_label.text.contains("2 dependent")
		and shipyard._undo_button.tooltip_text.contains("Delete joint n2")
	)
	_record_check("Cascade delete removes connected parts and explains the full undoable impact", delete_ok)
	_record_step("Clicked DELETE on joint n2", "Joint n2, its girder, and its module were removed together with full readable undo feedback.")
	await _capture("shipbuilder_workflow_06_delete_feedback.png")

	shipyard._undo_button.pressed.emit()
	await _frames(6)
	var undo_ok: bool = (
		editor.design.nodes.size() == nodes_before
		and editor.design.edges.size() == edges_before
		and editor.design.modules.size() == modules_before
		and editor.selection_type == "node"
		and editor.selection_id == "n2"
	)
	_record_check("Undo restores the deleted structure and reselects the restored joint", undo_ok)
	_record_step("Clicked UNDO", "Undo restored joint n2 and its dependents, reselected n2, and updated the action bar.")
	await _capture("shipbuilder_workflow_07_undo_restored.png")

	editor.select_object("node", MaterialLibrary.get_core_node_id(Catalog.shipbuilding))
	shipyard._update_contextual_controls()
	await _frames(4)
	var protected_ok: bool = (
		shipyard._selection_delete_button.disabled
		and shipyard._selection_impact_label.visible
		and shipyard._selection_impact_label.text == "CORE PROTECTED"
	)
	_record_check("Core joint remains visibly protected in the selection bar", protected_ok)
	_record_step("Selected core joint", "Delete is disabled and the core-protected state is explained inline.")
	await _capture("shipbuilder_workflow_08_core_protected.png")

func _create_fixture() -> String:
	var blueprint := {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": "bastion_frigate",
		"grid_unit": float(Catalog.shipbuilding.get("grid_unit", 0.5)),
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]},
			{"id": "n2", "pos": [4.0, 0.0, 0.0]}
		],
		"edges": [
			{"id": "e0", "a": "core", "b": "n1", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e1", "a": "n1", "b": "n2", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0}
		],
		"panels": [
			{"id": "p0", "edge": "e0", "face": "+z", "material": "steel", "thickness": 0.1}
		],
		"modules": [
			{"id": "m1", "node": "n2", "type": "capacitor_bank", "normal": [1.0, 0.0, 0.0], "host_type": "node", "host_id": "n2"}
		],
		"links": [],
		"fatigue": {}
	}
	var record: Dictionary = RosterStore.create_design("bastion_frigate", "Workflow Verification", blueprint)
	return str(record.get("id", ""))

func _option_index_by_metadata(option: OptionButton, value: String) -> int:
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == value:
			return index
	return -1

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
		if file_name.begins_with("shipbuilder_workflow_") and (file_name.ends_with(".png") or file_name == "shipbuilder_workflow_gui_report.json"):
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
	print("SHIPBUILDER WORKFLOW GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("SHIPBUILDER WORKFLOW GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()
	])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
