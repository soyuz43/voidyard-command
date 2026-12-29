extends Node

## Windowed GUI verification for the Argus capital / carrier-ready hull.
##
## Run with the GUI executable (not the headless console build):
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/argus_gui_verification.tscn
##
## Captures the stock Argus designs in the shipyard and in battle, renders the
## F3 pressure view at capital scale, and writes a JSON report. This harness
## requires a display; it refuses to run headless.

const MainScene = preload("res://scenes/main.tscn")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/argus_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/argus_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/argus_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/argus_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/argus_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/argus_gui_game_designs.json"

var _main = null
var _checks: Array[Dictionary] = []
var _failures: Array[String] = []
var _captures: Array[String] = []
var _metrics: Dictionary = {}

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_cleanup_temp_files()
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()
	if DisplayServer.get_name() == "headless":
		_record_check(false, "GUI verification runs with the windowed executable", "DisplayServer reports headless.")
		await _finish(1)
		return
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)
	_metrics["executable"] = OS.get_executable_path()
	_metrics["display_driver"] = DisplayServer.get_name()
	_metrics["video_adapter"] = RenderingServer.get_video_adapter_name()
	await _set_window_size(Vector2i(1600, 900))

	# --- Shipyard: both stock Argus designs --------------------------------
	for design_id in ["stock_argus_carrier", "stock_argus_siege"]:
		var record: Dictionary = RosterStore.get_design_record(design_id)
		if record.is_empty():
			_record_check(false, "Stock design %s is present." % design_id, "RosterStore returned no record.")
			continue
		_main._show_shipyard(false, design_id)
		await _frames(8)
		var shipyard = _main._current_screen
		if shipyard == null or not shipyard.has_method("open_design"):
			_record_check(false, "Shipyard opens for %s." % design_id, "No shipyard screen.")
			continue
		shipyard.open_design(design_id)
		await _frames(8)
		var editor = shipyard._editor
		if editor != null:
			editor.set_camera_preset("hero")
			editor.fit_camera_to_design()
			await _frames(6)
		_record_check(
			editor != null and editor.design != null and editor.design.nodes.size() > 100,
			"Argus design %s opens in the shipyard with a full capital graph." % design_id,
			"nodes=%d" % (editor.design.nodes.size() if editor != null and editor.design != null else 0)
		)
		var before: int = editor.get_document_revision() if editor != null else -1
		if editor != null:
			editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
			await _frames(6)
			await _capture("argus_%s_components.png" % design_id)
			editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)
			await _frames(6)
		_record_check(
			editor != null and editor.get_document_revision() == before,
			"View-mode switching on %s never mutates the blueprint." % design_id
		)
		await _capture("argus_%s_shipyard.png" % design_id)

	# --- Battle: capital scale + F3 pressure view --------------------------
	var arena: Dictionary = RosterStore.get_arena("default_arena")
	var carrier: Dictionary = RosterStore.get_design_record("stock_argus_carrier")
	var siege: Dictionary = RosterStore.get_design_record("stock_argus_siege")
	if carrier.is_empty() or siege.is_empty():
		_record_check(false, "Argus battle stages", "Stock designs missing.")
		await _finish(1)
		return
	_main._show_battle_config({
		"ok": true,
		"mode_size": 2,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Argus Line",
		"enemy_fleet_name": "Argus Line",
		"player_slots": [carrier, siege],
		"enemy_slots": [carrier, siege],
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true
	})
	get_tree().paused = true
	await _frames(6)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		_record_check(false, "Argus battle screen stages", "No battle screen.")
		await _finish(1)
		return
	var target: ShipController = battle._player_ships[0]
	_record_check(
		battle._player_ships.size() == 2 and battle._enemy_ships.size() == 2,
		"Argus 2v2 stages four capital ships."
	)
	var topology: Dictionary = target.structural_state.get("compartments", {})
	var order: Array = topology.get("order", []) if topology is Dictionary else []
	_record_check(
		order.size() >= 6,
		"Capital ship derives %d sealed compartments in battle." % order.size()
	)
	battle._debug_enabled = true
	battle._debug_overlay.set_debug_enabled(true)
	battle.advance_simulation(1.0)
	await _frames(6)
	await _capture("argus_battle_f3.png")
	var f3_state: Dictionary = battle._debug_overlay.get_compartment_debug_state()
	_record_check(
		int(f3_state.get("compartments", 0)) >= 6,
		"F3 renders every capital compartment (%d drawn)." % int(f3_state.get("compartments", 0))
	)
	battle._debug_enabled = false
	battle._debug_overlay.set_debug_enabled(false)
	await _frames(4)
	await _capture("argus_battle.png")

	_audit_theme_styleboxes()
	await _finish(0)

func _set_window_size(size: Vector2i) -> void:
	get_window().size = size
	await _frames(5)

func _frames(count: int) -> void:
	for index in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> bool:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null:
		_failures.append("Could not read viewport image for %s." % file_name)
		return false
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var error := image.save_png(path)
	if error == OK:
		_captures.append(file_name)
		print("CAPTURE %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])
		return true
	_failures.append("Could not save capture %s (error %d)" % [file_name, error])
	return false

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

func _record_check(passed: bool, label: String, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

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
		"captures": _captures,
		"metrics": _metrics
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("ARGUS GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("ARGUS GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	get_tree().quit(exit_code)
