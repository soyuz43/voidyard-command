extends Node

const MainScene = preload("res://scenes/main.tscn")
const StatChangePreviewScript = preload("res://scripts/shipbuilding/stat_change_preview.gd")
const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/test_loop_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/test_loop_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/test_loop_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/test_loop_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/test_loop_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/test_loop_gui_game_designs.json"
const ENEMY_STOCK_ID := "stock_bastion_frigate"
const PLAYER_NAME := "Sortie Dart"

var _main = null
var _steps: Array[Dictionary] = []
var _checks: Array[Dictionary] = []
var _captures: Array[String] = []
var _failures: Array[String] = []
var _metrics: Dictionary = {}
var _audio_telemetry: Dictionary = {}
var _sound_events: Array[String] = []
var _initial_ui_enabled: bool = true
var _initial_ui_volume_db: float = -6.0
var _player_id: String = ""
var _preview_id: String = ""
var _tactile_id: String = ""
var _validation_id: String = ""
var _relaunch_ms: int = -1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_remove_previous_captures()
	_cleanup_temp_files()
	_initial_ui_enabled = UiSfx.enabled
	_initial_ui_volume_db = UiSfx.master_volume_db
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()
	UiSfx.sound_fired.connect(_on_sound_fired)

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
	_metrics["in_editor_comparison"] = {
		"shipped": false,
		"status": "deferred",
		"reason": "Optional lowest-priority panel deferred to keep the Test Sortie loop, stat preview, tactile feedback, and starter templates within milestone scope."
	}
	_metrics["manual_playtest"] = {
		"required": true,
		"performed": false,
		"status": "pending human playtest"
	}
	await _set_window_size(Vector2i(1600, 900))
	DisplayServer.window_move_to_foreground()
	await _frames(3)
	_metrics["window_size"] = [get_window().size.x, get_window().size.y]

	_create_fixtures()
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(12)

	if not await _flow_test_sortie_menu_and_loop():
		await _finish(1)
		return
	if not await _flow_stat_preview():
		await _finish(1)
		return
	if not await _flow_tactile_feedback():
		await _finish(1)
		return
	if not await _flow_starter_templates():
		await _finish(1)
		return

	_metrics["test_sortie_relaunch_ms"] = _relaunch_ms
	_metrics["audio_telemetry"] = _audio_telemetry
	await _finish(_failures.size())

func _create_fixtures() -> void:
	var player_record: Dictionary = RosterStore.create_design("kestrel_corvette", PLAYER_NAME, {}, "stock_kestrel_corvette")
	_player_id = str(player_record.get("id", ""))
	var preview_blueprint: Dictionary = BlueprintSerializer.create_empty_blueprint("bastion_frigate", Catalog.shipbuilding)
	var preview_record: Dictionary = RosterStore.create_design("bastion_frigate", "Preview Bastion", preview_blueprint)
	_preview_id = str(preview_record.get("id", ""))
	var tactile_blueprint := _blueprint_source([
		_network_node("core", 0.0, 0.0, 0.0),
		_network_node("n1", 2.0, 0.0, 0.0),
		_network_node("n2", 0.0, 0.0, 2.0)
	], [_network_edge("e0", "core", "n1")], [], "bastion_frigate")
	var tactile_record: Dictionary = RosterStore.create_design("bastion_frigate", "Tactile Bastion", tactile_blueprint)
	_tactile_id = str(tactile_record.get("id", ""))
	var validation_blueprint := {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": "kestrel_corvette",
		"grid_unit": float(Catalog.shipbuilding.get("grid_unit", 0.5)),
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]}
		],
		"edges": [
			{"id": "e0", "a": "core", "b": "n1", "material": "steel", "girder_type": "i_beam"}
		],
		"panels": [],
		"modules": [
			{"id": "m1", "node": "core", "type": "fusion_core", "normal": [1.0, 0.0, 0.0], "host_type": "node", "host_id": "core"},
			{"id": "m2", "node": "n1", "type": "ion_drive", "normal": [1.0, 0.0, 0.0], "host_type": "node", "host_id": "n1"}
		],
		"links": [],
		"fatigue": {}
	}
	var validation_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Validation Kestrel", validation_blueprint)
	_validation_id = str(validation_record.get("id", ""))
	var player_evaluation: Dictionary = RosterStore.get_design_evaluation(_player_id)
	var validation_evaluation: Dictionary = RosterStore.get_design_evaluation(_validation_id)
	_record_check(
		"Windowed fixtures create a flight-ready player design and editable builder fixtures.",
		not _player_id.is_empty() and not _preview_id.is_empty() and not _tactile_id.is_empty() and not _validation_id.is_empty()
		and bool(player_evaluation.get("validation", {}).get("valid", false))
		and bool(validation_evaluation.get("validation", {}).get("valid", false)),
		"player=%s preview=%s tactile=%s validation=%s" % [_player_id, _preview_id, _tactile_id, _validation_id]
	)

func _flow_test_sortie_menu_and_loop() -> bool:
	var menu = _main._menu_screen
	var bus_index := AudioServer.get_bus_index("UI")
	var sound_controls_ok: bool = (
		menu != null and menu.visible and menu._sound_check != null and menu._volume_slider != null
		and bus_index >= 0
	)
	if sound_controls_ok:
		UiSfx.set_enabled(true)
		UiSfx.set_master_volume_db(-12.0)
		menu.refresh_summary()
		var synced_ok: bool = (
			bool(menu._sound_check.button_pressed) and str(menu._sound_check.text) == "ON"
			and is_equal_approx(float(menu._volume_slider.value), -12.0)
			and str(menu._volume_value_label.text).contains("-12")
		)
		menu._on_sound_toggled(false)
		var muted_ok: bool = not UiSfx.enabled and AudioServer.is_bus_mute(bus_index) and str(menu._sound_check.text) == "OFF"
		menu._on_sound_toggled(true)
		menu._on_sound_volume_changed(-12.0)
		var unmuted_ok: bool = (
			UiSfx.enabled and not AudioServer.is_bus_mute(bus_index)
			and is_equal_approx(AudioServer.get_bus_volume_db(bus_index), -12.0)
		)
		sound_controls_ok = synced_ok and muted_ok and unmuted_ok
	_record_check(
		"Main menu exposes build SFX mute and UI-bus volume controls with TEST SORTIE visible",
		sound_controls_ok and _find_button(menu, "TEST SORTIE") != null,
		"bus=%d volume=%.1f dB" % [bus_index, AudioServer.get_bus_volume_db(bus_index) if bus_index >= 0 else 0.0]
	)
	_audio_telemetry["bus_index"] = bus_index
	_audio_telemetry["bus_name"] = AudioServer.get_bus_name(bus_index) if bus_index >= 0 else ""
	_record_step("Observed main menu", "Main menu shows TEST SORTIE, last-test summary, and BUILD SFX mute/volume controls at 1600x900.")
	await _capture("test_loop_01_main_menu.png")

	if not _press_button(menu, "TEST SORTIE", "main menu"):
		return false
	await _frames(8)
	var picker = _main._current_screen
	if picker == null or not picker.has_method("get_selected_matchup"):
		_record_check("Test Sortie picker opens from the main menu", false)
		return false
	var player_ok: bool = bool(picker.select_player_design(_player_id))
	var enemy_ok: bool = bool(picker.select_enemy(ENEMY_STOCK_ID))
	await _frames(4)
	var enemy_ids: Array[String] = []
	for raw_enemy_id in picker._enemy_buttons.keys():
		enemy_ids.append(str(raw_enemy_id))
	var player_name := str(RosterStore.get_design_record(_player_id).get("name", _player_id))
	var enemy_name := str(RosterStore.get_design_record(ENEMY_STOCK_ID).get("name", ENEMY_STOCK_ID))
	var picker_ok: bool = (
		player_ok and enemy_ok and not bool(picker._launch_button.disabled)
		and str(picker._selected_player_id) == _player_id and str(picker._selected_enemy_id) == ENEMY_STOCK_ID
		and str(picker._matchup_label.text).contains(player_name) and str(picker._matchup_label.text).contains(enemy_name)
		and enemy_ids.has("stock_kestrel_corvette") and enemy_ids.has("stock_bastion_frigate")
		and enemy_ids.has("stock_leviathan_destroyer") and enemy_ids.has("dummy")
	)
	_record_check("Test Sortie picker offers saved designs and three stock enemies plus Dummy Target", picker_ok)
	_record_step("Selected Test Sortie matchup", "Picker pre-selects %s and %s; LAUNCH TEST SORTIE is enabled." % [player_name, enemy_name])
	await _capture("test_loop_02_test_sortie_picker.png")
	if not picker_ok:
		return false

	var launch_button = picker._launch_button
	_record_step("Clicked LAUNCH TEST SORTIE", "Launched %s vs %s as a one-ship-per-side Test Sortie." % [player_name, enemy_name])
	launch_button.pressed.emit()
	var battle = _main._current_screen
	var launch_layout_ok: bool = (
		battle != null and battle.has_method("advance_simulation")
		and bool(battle._battle_config.get("test_sortie", false)) and int(battle._mode_size) == 1
		and battle._player_ships.size() == 1 and battle._enemy_ships.size() == 1
		and battle._player_slot_records.size() == 1 and battle._enemy_slot_records.size() == 1
		and str((battle._player_slot_records[0] as Dictionary).get("id", "")) == _player_id
		and str((battle._enemy_slot_records[0] as Dictionary).get("id", "")) == ENEMY_STOCK_ID
		and battle._player_ships[0].get_roe_stance() != "hold_fire"
		and battle._enemy_ships[0].get_roe_stance() != "hold_fire"
		and battle._player_ships[0].global_position.distance_to(Vector3(0.0, 0.0, 28.0)) < 0.25
		and battle._enemy_ships[0].global_position.distance_to(Vector3(0.0, 0.0, -28.0)) < 0.25
	)
	await _frames(10)
	var battle_ready: bool = (
		launch_layout_ok and not bool(battle._finished)
		and str(battle._mode_label.text) == "TEST SORTIE" and str(battle._back_button.text) == "< TEST SORTIE"
		and battle._player_ships.size() == 1 and battle._enemy_ships.size() == 1
		and battle._player_slot_records.size() == 1 and battle._enemy_slot_records.size() == 1
		and str((battle._player_slot_records[0] as Dictionary).get("id", "")) == _player_id
		and str((battle._enemy_slot_records[0] as Dictionary).get("id", "")) == ENEMY_STOCK_ID
	)
	_record_check("Test Sortie launches the selected 1v1 matchup through the existing battle pipeline", battle_ready)
	_record_step("Observed Test Sortie battle", "TEST SORTIE HUD shows one friendly and one hostile ship spawned on the 1v1 layout.")
	await _capture("test_loop_03_test_sortie_battle.png")
	if not battle_ready:
		return false

	for raw_enemy in battle._enemy_ships.duplicate():
		if is_instance_valid(raw_enemy) and raw_enemy.alive:
			raw_enemy.apply_damage(999999.0)
	await _frames(10)
	var result_buttons: Dictionary = battle._result_buttons
	var loss_report: Dictionary = battle.get_loss_report()
	var victory_ok: bool = (
		bool(battle._finished) and bool(battle._result_overlay.visible)
		and str(battle._result_title.text) == "VICTORY"
		and str(battle._result_summary.text).contains(player_name)
		and str(battle._result_summary.text).contains(enemy_name)
		and str(battle._result_summary.text).contains("Ships lost")
		and (loss_report.get("enemy", []) as Array).has(enemy_name)
		and result_buttons.has("try_again") and result_buttons.has("edit_design")
		and result_buttons.has("battle_log") and result_buttons.has("menu")
		and not result_buttons.has("rematch") and not result_buttons.has("change_enemy")
		and str((result_buttons.get("try_again", null) as Button).text) == "TRY AGAIN"
		and str((result_buttons.get("edit_design", null) as Button).text) == "EDIT DESIGN"
		and str((result_buttons.get("battle_log", null) as Button).text) == "BATTLE LOG"
		and str((result_buttons.get("menu", null) as Button).text) == "RETURN TO MENU"
	)
	_record_check("Test Sortie Victory names the tested design, enemy design, and losses with Test Sortie actions", victory_ok)
	_record_step("Observed Test Sortie Victory", "Victory overlay shows %s defeated %s, enemy loss by design name, TRY AGAIN, EDIT DESIGN, BATTLE LOG, and RETURN TO MENU." % [player_name, enemy_name])
	await _capture("test_loop_04_test_sortie_victory.png")
	if not victory_ok:
		return false

	var log_button: Button = result_buttons.get("battle_log", null)
	log_button.pressed.emit()
	await _frames(3)
	var log_ok: bool = bool(battle._result_log_scroll.visible) and str(battle._result_log_button.text) == "HIDE LOG"
	_record_check("Test Sortie reuses the Battle Log toggle on the result overlay", log_ok)
	await _capture("test_loop_05_test_sortie_victory_log.png")

	var previous_battle_id: int = battle.get_instance_id()
	var try_again_button: Button = result_buttons.get("try_again", null)
	var relaunch_start_ms := Time.get_ticks_msec()
	_record_step("Clicked TRY AGAIN", "Relaunching the identical Test Sortie matchup with one click.")
	try_again_button.pressed.emit()
	_relaunch_ms = Time.get_ticks_msec() - relaunch_start_ms
	var retry_battle = _main._current_screen
	var retry_layout_ok: bool = (
		retry_battle != null and retry_battle.has_method("advance_simulation")
		and retry_battle.get_instance_id() != previous_battle_id
		and bool(retry_battle._battle_config.get("test_sortie", false)) and int(retry_battle._mode_size) == 1
		and retry_battle._player_ships.size() == 1 and retry_battle._enemy_ships.size() == 1
		and retry_battle._player_slot_records.size() == 1 and retry_battle._enemy_slot_records.size() == 1
		and str((retry_battle._player_slot_records[0] as Dictionary).get("id", "")) == _player_id
		and str((retry_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == ENEMY_STOCK_ID
		and retry_battle._player_ships[0].global_position.distance_to(Vector3(0.0, 0.0, 28.0)) < 0.25
		and retry_battle._enemy_ships[0].global_position.distance_to(Vector3(0.0, 0.0, -28.0)) < 0.25
	)
	await _frames(10)
	var retry_ok: bool = (
		retry_layout_ok and not bool(retry_battle._finished)
		and retry_battle._player_ships.size() == 1 and retry_battle._enemy_ships.size() == 1
		and retry_battle._player_slot_records.size() == 1 and retry_battle._enemy_slot_records.size() == 1
		and str((retry_battle._player_slot_records[0] as Dictionary).get("id", "")) == _player_id
		and str((retry_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == ENEMY_STOCK_ID
	)
	_record_check("TRY AGAIN relaunches the identical Test Sortie matchup in a fresh battle with one click", retry_ok, "scripted latency=%d ms" % _relaunch_ms)
	_record_step("Observed relaunched battle", "A fresh TEST SORTIE battle opened for %s vs %s with a new battle instance and the same 1v1 layout." % [player_name, enemy_name])
	await _capture("test_loop_06_try_again_battle.png")
	if not retry_ok:
		return false

	for raw_enemy in retry_battle._enemy_ships.duplicate():
		if is_instance_valid(raw_enemy) and raw_enemy.alive:
			raw_enemy.apply_damage(999999.0)
	await _frames(8)
	var retry_edit_button: Button = retry_battle._result_buttons.get("edit_design", null)
	_record_step("Clicked EDIT DESIGN", "Returning directly from the Test Sortie result to the shipyard with Sortie Dart loaded.")
	retry_edit_button.pressed.emit()
	await _frames(8)
	var shipyard = _main._current_screen
	var edit_loaded_ok: bool = (
		shipyard != null and shipyard.has_method("_on_test_sortie_pressed")
		and not shipyard.has_method("advance_simulation")
		and str(shipyard._current_design_id) == _player_id
		and shipyard._design != null and str(shipyard._design.name) == PLAYER_NAME
		and shipyard._editor != null and not shipyard._editor.read_only
		and shipyard._test_button != null and str(shipyard._test_button.text) == "TEST SORTIE"
		and not bool(shipyard._test_button.disabled)
	)
	_record_check("EDIT DESIGN returns directly to the shipyard with the tested design loaded and editable", edit_loaded_ok)
	_record_step("Observed shipyard return", "Shipyard reloads Sortie Dart with the TEST SORTIE button enabled.")
	await _capture("test_loop_07_edit_design_shipyard.png")
	if not edit_loaded_ok:
		return false
	return await _flow_test_sortie_entries_and_return(shipyard)

func _flow_test_sortie_entries_and_return(shipyard) -> bool:
	if not _press_button(shipyard, "TEST SORTIE", "shipyard action rail", true):
		return false
	await _frames(8)
	var shipyard_picker = _main._current_screen
	var shipyard_entry_ok: bool = (
		shipyard_picker != null and shipyard_picker.has_method("get_selected_matchup")
		and str(shipyard_picker._selected_player_id) == _player_id
		and str(_main._test_sortie_back_target) == "shipyard"
		and bool(shipyard_picker.select_enemy("dummy"))
	)
	_record_check("Shipyard TEST SORTIE opens the picker with the current design pre-selected", shipyard_entry_ok)
	if shipyard_entry_ok:
		shipyard_picker._on_back_pressed()
	await _frames(8)
	shipyard = _main._current_screen
	var shipyard_back_ok: bool = (
		shipyard != null and shipyard.has_method("_on_test_sortie_pressed")
		and str(shipyard._current_design_id) == _player_id
		and shipyard._editor != null and not shipyard._editor.read_only
	)
	_record_check("Test Sortie picker Back returns to the shipyard with the design preserved", shipyard_back_ok)
	if not shipyard_back_ok:
		return false

	if not _press_button(shipyard, "OPEN LIBRARY", "shipyard design actions"):
		return false
	await _frames(8)
	var library = _main._current_screen
	var library_card = _find_design_card(library, _player_id)
	var library_entry_ok: bool = (
		library != null and library_card != null and library_card._test_sortie_button != null
		and str(library_card._test_sortie_button.text) == "TEST SORTIE"
	)
	_record_check("Design library exposes a per-card TEST SORTIE action", library_entry_ok)
	_record_step("Observed design library", "Sortie Dart card shows TEST SORTIE beside the normal card actions.")
	await _capture("test_loop_08_design_library.png")
	if not library_entry_ok:
		return false
	_record_step("Clicked card TEST SORTIE", "Opened the picker with Sortie Dart selected.")
	library_card._test_sortie_button.pressed.emit()
	await _frames(8)
	var library_picker = _main._current_screen
	var library_picker_ok: bool = (
		library_picker != null and library_picker.has_method("get_selected_matchup")
		and str(library_picker._selected_player_id) == _player_id
		and str(_main._test_sortie_back_target) == "library"
	)
	_record_check("Library card TEST SORTIE opens the picker pre-selected and routes Back to the library", library_picker_ok)
	if library_picker_ok:
		library_picker._on_back_pressed()
	await _frames(8)
	library = _main._current_screen
	_record_check("Test Sortie picker Back from the library returns to the design library", library != null and _find_design_card(library, _player_id) != null)
	if not _press_button(library, "< BACK", "design library header", true):
		return false
	await _frames(8)
	shipyard = _main._current_screen
	if not _press_button(shipyard, "< MENU", "shipyard header", true):
		return false
	await _frames(8)
	var menu = _main._menu_screen
	if not _press_button(menu, "TEST SORTIE", "main menu"):
		return false
	await _frames(8)
	var dummy_picker = _main._current_screen
	if dummy_picker == null or not dummy_picker.has_method("select_enemy"):
		return false
	dummy_picker.select_player_design(_player_id)
	dummy_picker.select_enemy("dummy")
	await _frames(3)
	_record_step("Selected Dummy Target", "Chose the passive Dummy Target to verify the Test Sortie post-battle menu route.")
	dummy_picker._launch_button.pressed.emit()
	await _frames(10)
	var dummy_battle = _main._current_screen
	var dummy_ok: bool = (
		dummy_battle != null and dummy_battle.has_method("advance_simulation")
		and bool(dummy_battle._battle_config.get("enemy_passive", false))
		and str(dummy_battle._enemy_fleet_name) == "Dummy Target"
		and dummy_battle._enemy_ships.size() == 1
		and dummy_battle._enemy_ships[0].get_roe_stance() == "hold_fire"
		and not dummy_battle._enemy_ships[0].roe.can_fire()
	)
	_record_check("Dummy Target launches as a passive opponent for pure DPS testing", dummy_ok)
	if not dummy_ok:
		return false
	for raw_enemy in dummy_battle._enemy_ships.duplicate():
		if is_instance_valid(raw_enemy) and raw_enemy.alive:
			raw_enemy.apply_damage(999999.0)
	await _frames(8)
	var menu_button: Button = dummy_battle._result_buttons.get("menu", null)
	_record_step("Clicked RETURN TO MENU", "Closed the Test Sortie result and returned to the main menu.")
	menu_button.pressed.emit()
	await _frames(8)
	var returned_ok: bool = (
		_main._current_screen == null and _main._menu_screen.visible
		and str(_main._menu_screen._session_label.text).contains("Last test:")
		and str(_main._menu_screen._session_label.text).contains(PLAYER_NAME)
		and str(_main._menu_screen._session_label.text).contains("Dummy Target")
	)
	_record_check("RETURN TO MENU restores the main menu and summarizes the last tested matchup", returned_ok)
	_record_step("Observed closed loop", "Main menu shows Last test: Sortie Dart vs Dummy Target after the Test Sortie cycle.")
	await _capture("test_loop_09_return_to_menu.png")
	return returned_ok

func _flow_stat_preview() -> bool:
	_main._show_shipyard()
	await _frames(8)
	var shipyard = _main._current_screen
	if shipyard == null or not shipyard.has_method("_on_test_sortie_pressed"):
		return false
	shipyard.open_design(_preview_id)
	await _frames(8)
	var editor: ShipyardEditor = shipyard._editor
	editor.cancel_placement()
	_frame_editor_camera(editor, Vector3.ZERO, 11.0)
	await _frames(4)
	var blueprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var revision_before: int = editor.get_document_revision()
	var dirty_before: bool = bool(shipyard._dirty)
	shipyard._on_tray_part_pressed("module", "pulse_laser")
	await _frames(2)
	var preview_state: Dictionary = editor.preview_at_world_position(Vector3.ZERO, {"type": "node", "id": "core"})
	await _frames(5)
	var candidate = shipyard._active_placement_candidate
	var candidate_valid: bool = candidate != null and bool(candidate.valid)
	var rows: Dictionary = shipyard._stat_preview_rows
	var preview_options := {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	}
	var expected_preview: Dictionary = StatChangePreviewScript.compute(shipyard._design, candidate, preview_options) if candidate_valid else {}
	var rows_ok: bool = (
		candidate_valid and bool(shipyard._stat_preview_panel.visible)
		and bool(preview_state.get("visible", false))
		and bool(preview_state.get("has_part_preview", false))
		and editor.is_placement_work_active()
	)
	for raw_key in ["mass", "cost", "power_balance", "delta_v", "weapon_dps", "crew_used"]:
		var info: Dictionary = rows.get(str(raw_key), {})
		var row: HBoxContainer = info.get("row", null)
		var value: Label = info.get("value", null)
		if row == null or value == null or not bool(row.visible) or str(value.text).is_empty():
			rows_ok = false
	var expected_by_key: Dictionary = {}
	for raw_entry in expected_preview.get("rows", []):
		if raw_entry is Dictionary:
			expected_by_key[str((raw_entry as Dictionary).get("key", ""))] = raw_entry
	var mass_entry: Dictionary = expected_by_key.get("mass", {})
	var dps_entry: Dictionary = expected_by_key.get("weapon_dps", {})
	var mass_value: Label = rows.get("mass", {}).get("value", null)
	var dps_value: Label = rows.get("weapon_dps", {}).get("value", null)
	var color_ok := false
	if mass_value != null and dps_value != null:
		color_ok = (
			str(mass_value.text) == str(mass_entry.get("display_text", ""))
			and str(dps_value.text) == str(dps_entry.get("display_text", ""))
			and float(dps_entry.get("delta", 0.0)) > 0.0
			and mass_value.get_theme_color("font_color").is_equal_approx(UiKit.COL_DANGER)
			and dps_value.get_theme_color("font_color").is_equal_approx(UiKit.COL_GOOD)
		)
	var read_only_ok: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == blueprint_before
		and editor.get_document_revision() == revision_before
		and bool(shipyard._dirty) == dirty_before
	)
	_record_check(
		"Hovering a live placement candidate shows six read-only PLACEMENT PREVIEW delta rows with direction-aware colors",
		rows_ok and color_ok and read_only_ok,
		"mass=%s dps=%s" % [str(mass_entry.get("display_text", "")), str(dps_entry.get("display_text", ""))]
	)
	_record_step("Observed stat preview", "Pulse laser ghost sits on the Bastion core while PLACEMENT PREVIEW lists Mass, Cost, Power Margin, Delta-v, DPS, and Crew deltas.")
	await _capture("test_loop_10_stat_preview.png")
	if not (rows_ok and color_ok and read_only_ok):
		return false

	editor.preview_at_world_position(Vector3(100.0, 0.0, 0.0), {})
	await _frames(3)
	var invalid_ok: bool = (
		not bool(shipyard._stat_preview_panel.visible)
		and not str(shipyard._placement_feedback_label.text).is_empty()
	)
	_record_check("An invalid placement candidate hides the delta and leaves rejection feedback as the message", invalid_ok)
	if not invalid_ok:
		return false

	editor.preview_at_world_position(Vector3.ZERO, {"type": "node", "id": "core"})
	await _frames(3)
	var commit_candidate = shipyard._active_placement_candidate
	var mass_before := float(shipyard._stats.get("mass", 0.0))
	var commit_result = editor.commit_placement_candidate(commit_candidate) if commit_candidate != null else null
	var committed_ok: bool = commit_result != null and bool(commit_result.ok)
	var committed_module_id := ""
	if commit_result != null:
		committed_module_id = str(commit_result.operation.get("module_id", ""))
		if committed_module_id.is_empty() and not commit_result.changed_ids.is_empty():
			committed_module_id = str(commit_result.changed_ids[commit_result.changed_ids.size() - 1])
	var flash_ids: Array[String] = editor.get_last_flash_ids()
	var clear_ok: bool = (
		not bool(shipyard._stat_preview_panel.visible)
		and float(shipyard._stats.get("mass", 0.0)) > mass_before
		and editor.get_active_flash_count() > 0 and flash_ids.has(committed_module_id)
	)
	for raw_key in rows.keys():
		var info: Dictionary = rows[raw_key]
		var row: HBoxContainer = info.get("row", null)
		var value: Label = info.get("value", null)
		if row != null and bool(row.visible):
			clear_ok = false
		if value != null and str(value.text) != "--":
			clear_ok = false
	_record_check("Committing a previewed placement updates the baseline, clears the delta, and flashes the placed part", committed_ok and clear_ok)
	_record_step("Observed placement commit", "Pulse laser snapped onto the core, the preview cleared, and the new baseline mass replaced the old value.")
	await _capture("test_loop_11_stat_preview_committed.png")
	await _frames(4)
	editor.cancel_placement()
	return committed_ok and clear_ok

func _flow_tactile_feedback() -> bool:
	_main._show_shipyard(false, _tactile_id)
	await _frames(8)
	var shipyard = _main._current_screen
	var editor: ShipyardEditor = shipyard._editor if shipyard != null else null
	var fixture_ok: bool = (
		shipyard != null and editor != null and not editor.read_only
		and str(shipyard._current_design_id) == _tactile_id
		and editor._graph.nodes.size() == 3 and editor._graph.edges.size() == 1
	)
	if not fixture_ok:
		_record_check("Tactile feedback fixture opens editable in the shipyard", false)
		return false
	if editor.is_dry_dock_enabled():
		shipyard._on_dry_dock_pressed()
	_frame_editor_camera(editor, Vector3(0.0, 0.0, 1.0), 8.0)
	await _frames(4)

	var bus_index := AudioServer.get_bus_index("UI")
	UiSfx.set_enabled(true)
	shipyard._sync_sound_button()
	var toolbar_on_ok: bool = shipyard._sound_button != null and str(shipyard._sound_button.text) == "SFX ON"
	shipyard._on_sound_toggled()
	var toolbar_off_ok: bool = (
		not UiSfx.enabled and shipyard._sound_button != null
		and str(shipyard._sound_button.text) == "SFX OFF"
		and bus_index >= 0 and AudioServer.is_bus_mute(bus_index)
	)
	shipyard._on_sound_toggled()
	var toolbar_restored_ok: bool = (
		UiSfx.enabled and shipyard._sound_button != null
		and str(shipyard._sound_button.text) == "SFX ON"
		and bus_index >= 0 and not AudioServer.is_bus_mute(bus_index)
	)
	_record_check("Shipyard toolbar SFX mute toggles and restores the UI bus", toolbar_on_ok and toolbar_off_ok and toolbar_restored_ok)

	var timeline: Array[Dictionary] = []
	var flash_telemetry: Dictionary = {}
	UiSfx.reset_telemetry()
	var placed_node: Dictionary = editor.add_node_at_grid(Vector3(-2.0, 0.0, 0.0))
	var placed_node_id := str(placed_node.get("id", ""))
	var heavy_counts: Dictionary = UiSfx.get_event_counts()
	var heavy_flash_ids: Array[String] = editor.get_last_flash_ids()
	var heavy_ok: bool = (
		not placed_node.is_empty() and not placed_node_id.is_empty()
		and int(heavy_counts.get("place_heavy", 0)) == 1
		and int(heavy_counts.get("place_medium", 0)) == 0
		and int(heavy_counts.get("place_light", 0)) == 0
		and heavy_flash_ids.has(placed_node_id) and editor.get_active_flash_count() > 0
	)
	flash_telemetry["place_heavy"] = heavy_flash_ids.duplicate()
	timeline.append({"phase": "place_heavy", "events": heavy_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Placing a keel joint fires the heavy placement cue and flashes only the placed part", heavy_ok)
	_record_step("Observed heavy placement flash", "A new structural joint snapped into place with an amber highlight pulse and a heavier placement click.")
	_frame_editor_camera(editor, Vector3(-0.5, 0.0, 1.0), 7.5)
	await _capture("test_loop_12_tactile_place_flash.png")

	UiSfx.reset_telemetry()
	var placed_edge: Dictionary = editor.add_edge_between("core", "n2", "steel", "cross_brace")
	var placed_edge_id := str(placed_edge.get("id", ""))
	var light_counts: Dictionary = UiSfx.get_event_counts()
	var light_flash_ids: Array[String] = editor.get_last_flash_ids()
	var light_ok: bool = (
		not placed_edge.is_empty() and not placed_edge_id.is_empty()
		and int(light_counts.get("place_light", 0)) == 1
		and int(light_counts.get("place_heavy", 0)) == 0
		and int(light_counts.get("place_medium", 0)) == 0
		and light_flash_ids.has(placed_edge_id) and editor.get_active_flash_count() > 0
	)
	flash_telemetry["place_light"] = light_flash_ids.duplicate()
	timeline.append({"phase": "place_light", "events": light_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Placing a cross-brace fires the lighter placement cue and flashes only the placed part", light_ok)
	await _frames(1)

	UiSfx.reset_telemetry()
	var reactor: Dictionary = editor.mount_module("core", "fusion_core", "+x")
	var reactor_id := str(reactor.get("id", ""))
	var reactor_counts: Dictionary = UiSfx.get_event_counts()
	var reactor_ok: bool = (
		not reactor.is_empty() and not reactor_id.is_empty()
		and int(reactor_counts.get("place_medium", 0)) == 1
		and int(reactor_counts.get("connect", 0)) == 0
	)
	timeline.append({"phase": "place_medium", "events": reactor_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Mounting a standalone reactor fires the medium placement cue without a connection cue", reactor_ok)
	await _frames(1)

	UiSfx.reset_telemetry()
	var weapon: Dictionary = editor.mount_module("n1", "pulse_laser", "+x")
	var weapon_id := str(weapon.get("id", ""))
	var weapon_counts: Dictionary = UiSfx.get_event_counts()
	var connect_flash_ids: Array[String] = editor.get_last_connect_flash_ids()
	var connect_ok: bool = (
		not weapon.is_empty() and not weapon_id.is_empty()
		and int(weapon_counts.get("place_medium", 0)) == 1
		and int(weapon_counts.get("connect", 0)) == 1
		and not connect_flash_ids.is_empty() and editor.get_active_flash_count() > 0
	)
	flash_telemetry["connect"] = connect_flash_ids.duplicate()
	timeline.append({"phase": "auto_connect", "events": weapon_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Auto-routing a power link fires a distinct connect cue and flashes the connection without a sound storm", connect_ok)
	_record_step("Observed connection flash", "Mounting the pulse laser auto-routed its power link with a separate connect cue and green pulse on the linked parts.")
	_frame_editor_camera(editor, Vector3(1.0, 0.0, 1.0), 7.5)
	await _capture("test_loop_13_tactile_connect_flash.png")

	shipyard._on_tray_part_pressed("module", "pulse_laser")
	await _frames(1)
	editor.preview_at_world_position(Vector3(100.0, 0.0, 0.0), {})
	var invalid_candidate = editor._placement_candidate
	UiSfx.reset_telemetry()
	var invalid_result = editor.commit_placement_candidate(invalid_candidate) if invalid_candidate != null else null
	var deny_counts: Dictionary = UiSfx.get_event_counts()
	var deny_ok: bool = (
		invalid_candidate != null and not bool(invalid_candidate.valid)
		and invalid_result != null and not invalid_result.ok
		and int(deny_counts.get("deny", 0)) == 1
		and not str(shipyard._placement_feedback_label.text).is_empty()
	)
	timeline.append({"phase": "reject", "events": deny_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Rejecting an invalid placement fires the soft deny cue while leaving rejection feedback in place", deny_ok)
	editor.cancel_placement()
	await _frames(2)

	_frame_editor_camera(editor, Vector3(-0.5, 0.0, 1.0), 10.0)
	await _frames(3)
	var empty_point := _find_empty_editor_screen(editor)
	if empty_point.x >= 0.0:
		editor._update_hover(empty_point)
	await _frames(2)
	var part_point := _find_part_editor_screen(editor)
	UiSfx.reset_telemetry()
	if part_point.x >= 0.0:
		editor._update_hover(part_point)
	var hover_counts: Dictionary = UiSfx.get_event_counts()
	var hover_ok: bool = (
		part_point.x >= 0.0 and not str(editor.hover_type).is_empty()
		and int(hover_counts.get("hover", 0)) == 1
	)
	timeline.append({"phase": "hover", "events": hover_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Hovering a part fires one quiet hover tick", hover_ok)

	if not editor.is_dry_dock_enabled():
		shipyard._on_dry_dock_pressed()
	shipyard.open_design(_validation_id)
	await _frames(6)
	var validation_initial_ok: bool = (
		str(shipyard._current_design_id) == _validation_id
		and shipyard._design != null and bool(shipyard._validation.get("valid", false))
		and bool(shipyard._has_validation_state)
	)
	_record_check("Validation cue fixture opens in a valid state", validation_initial_ok)
	var validation_error_ok := false
	var validation_clear_ok := false
	if validation_initial_ok:
		var isolated_candidate = _find_isolated_node_candidate(editor)
		UiSfx.reset_telemetry()
		var isolated_result = editor.commit_placement_candidate(isolated_candidate) if isolated_candidate != null else null
		await _frames(1)
		var error_counts: Dictionary = UiSfx.get_event_counts()
		validation_error_ok = (
			isolated_result != null and bool(isolated_result.ok)
			and not bool(shipyard._validation.get("valid", true))
			and int(error_counts.get("validation_error", 0)) == 1
		)
		timeline.append({"phase": "validation_error", "events": error_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
		UiSfx.reset_telemetry()
		var undone: bool = editor.undo()
		await _frames(1)
		var clear_counts: Dictionary = UiSfx.get_event_counts()
		validation_clear_ok = (
			undone and bool(shipyard._validation.get("valid", false))
			and int(clear_counts.get("validation_clear", 0)) == 1
		)
		timeline.append({"phase": "validation_clear", "events": clear_counts.duplicate(true), "suppressed": UiSfx.get_suppressed_counts()})
	_record_check("Validation errors and clears play cues distinct from placement sounds", validation_error_ok and validation_clear_ok)

	UiSfx.reset_telemetry()
	for index in range(20):
		UiSfx.play_hover()
	var repeated_hover := int(UiSfx.get_event_counts().get("hover", 0))
	var suppressed_hover := int(UiSfx.get_suppressed_counts().get("hover", 0))
	var hover_suppressed_counts: Dictionary = UiSfx.get_suppressed_counts()
	UiSfx.reset_telemetry()
	for index in range(12):
		UiSfx.play_deny()
	var repeated_deny := int(UiSfx.get_event_counts().get("deny", 0))
	var suppressed_deny := int(UiSfx.get_suppressed_counts().get("deny", 0))
	var deny_suppressed_counts: Dictionary = UiSfx.get_suppressed_counts()
	var throttle_ok: bool = (
		repeated_hover == 1 and suppressed_hover == 19
		and repeated_deny == 1 and suppressed_deny == 11
	)
	_record_check("Repeated hover and deny cues are rate-limited during normal building", throttle_ok, "hover=%d/%d deny=%d/%d" % [repeated_hover, suppressed_hover, repeated_deny, suppressed_deny])

	var signal_counts: Dictionary = {}
	for raw_event in _sound_events:
		var event_name := str(raw_event)
		signal_counts[event_name] = int(signal_counts.get(event_name, 0)) + 1
	_audio_telemetry["timeline"] = timeline
	_audio_telemetry["signal_events"] = _sound_events.duplicate()
	_audio_telemetry["signal_event_counts"] = signal_counts
	_audio_telemetry["throttle_suppressed"] = {"hover": hover_suppressed_counts, "deny": deny_suppressed_counts}
	_audio_telemetry["flash_ids"] = flash_telemetry
	_audio_telemetry["ui_bus_volume_db"] = AudioServer.get_bus_volume_db(bus_index) if bus_index >= 0 else 0.0
	_audio_telemetry["ui_bus_muted"] = AudioServer.is_bus_mute(bus_index) if bus_index >= 0 else true
	_audio_telemetry["master_volume_db"] = UiSfx.master_volume_db
	_audio_telemetry["capture_note"] = "PNG captures show the placement and connection flash; procedural build audio is verified through sound_fired signals and rate-limit telemetry because screenshots cannot capture audio."
	_record_step("Observed audio telemetry", "Place, connect, deny, validation, and hover cues fired on their matching editor events; rapid repeats were suppressed.")
	await _frames(4)
	return fixture_ok

func _flow_starter_templates() -> bool:
	var shipyard = _main._current_screen
	if shipyard == null or shipyard._starter_modal == null:
		_record_check("Shipyard owns the Start From modal", false)
		return false
	if not _press_button(shipyard, "NEW DESIGN", "shipyard header", true):
		return false
	await _frames(6)
	var modal: StarterTemplateModal = shipyard._starter_modal
	var default_open_ok: bool = (
		modal.is_open() and str(modal.get_active_tab()) == "skeleton"
		and not str(modal.get_selected_item_id()).is_empty()
		and modal._create_button != null and not bool(modal._create_button.disabled)
		and modal.focus_mode == Control.FOCUS_ALL
	)
	_record_check("New Design opens the Start From modal on the default Class Skeleton tab", default_open_ok)
	if not default_open_ok:
		return false

	var skeleton_tab = modal._tab_buttons.get("skeleton", null)
	if skeleton_tab is Button:
		(skeleton_tab as Button).pressed.emit()
	await _frames(2)
	var skeleton_item = modal._item_buttons.get("bastion_frigate", null)
	if skeleton_item is Button:
		(skeleton_item as Button).pressed.emit()
	await _frames(2)
	_record_step("Clicked Class Skeleton / Bastion", "The Start From modal shows the Class Skeleton tab with Bastion selected and a volumetric hull description.")
	await _capture("test_loop_14_starter_class_skeleton.png")
	var skeleton_selected: bool = str(modal.get_active_tab()) == "skeleton" and str(modal.get_selected_item_id()) == "bastion_frigate"
	var skeleton_result: Dictionary = modal.create_selected() if skeleton_selected else {}
	var skeleton_record: Dictionary = skeleton_result.get("record", {}) if skeleton_result.get("record", {}) is Dictionary else {}
	var skeleton_id := str(skeleton_record.get("id", ""))
	var skeleton_model: ShipDesign = RosterStore.blueprint_record_to_model(skeleton_record, Catalog.shipbuilding) if not skeleton_record.is_empty() else null
	var expected_skeleton: Dictionary = HullTemplateGeneratorScript.generate_blueprint("bastion_frigate", Catalog.components, {"loadout": []})
	var skeleton_ok: bool = (
		bool(skeleton_result.get("ok", false)) and not skeleton_id.is_empty()
		and not RosterStore.is_stock_design(skeleton_id)
		and skeleton_model != null and skeleton_model.volumetric and skeleton_model.nodes.size() > 1
		and skeleton_model.modules.is_empty()
		and str(skeleton_model.hull_template) == "bastion_frigate"
		and str(skeleton_record.get("hull_class", "")) == "bastion_frigate"
		and not expected_skeleton.is_empty()
		and BlueprintSerializer.stringify(skeleton_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(expected_skeleton, false, Catalog.shipbuilding)
	)
	_record_check("Class Skeleton produces a fresh editable volumetric hull from HullTemplateGenerator with no stock modules", skeleton_ok)

	var stock_tab = modal._tab_buttons.get("stock", null)
	if stock_tab is Button:
		(stock_tab as Button).pressed.emit()
	await _frames(2)
	var stock_item = modal._item_buttons.get("stock_kestrel_corvette", null)
	if stock_item is Button:
		(stock_item as Button).pressed.emit()
	await _frames(2)
	_record_step("Clicked Stock Ship / Kestrel", "The Start From modal shows the Stock Ship tab with Kestrel Corvette selected.")
	await _capture("test_loop_15_starter_stock_ship.png")
	var stock_source_before: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var stock_selected: bool = str(modal.get_active_tab()) == "stock" and str(modal.get_selected_item_id()) == "stock_kestrel_corvette"
	var stock_result: Dictionary = modal.create_selected() if stock_selected else {}
	var stock_record: Dictionary = stock_result.get("record", {}) if stock_result.get("record", {}) is Dictionary else {}
	var stock_copy_id := str(stock_record.get("id", ""))
	var stock_source_after: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var stock_copy_ok: bool = (
		bool(stock_result.get("ok", false)) and not stock_copy_id.is_empty()
		and stock_copy_id != "stock_kestrel_corvette" and not RosterStore.is_stock_design(stock_copy_id)
		and not stock_source_before.is_empty() and bool(stock_source_after.get("is_stock", false))
		and BlueprintSerializer.stringify(stock_source_before.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(stock_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
		and BlueprintSerializer.stringify(stock_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(stock_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
	)
	_record_check("Stock Ship duplicates a stock design without modifying the read-only source", stock_copy_ok)

	var user_tab = modal._tab_buttons.get("user", null)
	if user_tab is Button:
		(user_tab as Button).pressed.emit()
	await _frames(2)
	var user_item = modal._item_buttons.get(_player_id, null)
	if user_item is Button:
		(user_item as Button).pressed.emit()
	await _frames(2)
	_record_step("Clicked Your Design / Sortie Dart", "The Start From modal shows the Your Design tab with the saved Sortie Dart selected.")
	await _capture("test_loop_16_starter_your_design.png")
	var user_source_before: Dictionary = RosterStore.get_design_record(_player_id)
	var user_selected: bool = str(modal.get_active_tab()) == "user" and str(modal.get_selected_item_id()) == _player_id
	var user_result: Dictionary = modal.create_selected() if user_selected else {}
	var user_record: Dictionary = user_result.get("record", {}) if user_result.get("record", {}) is Dictionary else {}
	var user_copy_id := str(user_record.get("id", ""))
	var user_source_after: Dictionary = RosterStore.get_design_record(_player_id)
	var user_copy_ok: bool = (
		bool(user_result.get("ok", false)) and not user_source_before.is_empty()
		and not user_copy_id.is_empty() and user_copy_id != _player_id
		and not RosterStore.is_stock_design(user_copy_id)
		and BlueprintSerializer.stringify(user_source_before.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(user_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
		and BlueprintSerializer.stringify(user_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(user_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
	)
	_record_check("Your Design clones a saved design under a fresh ID without altering the source", user_copy_ok)

	var empty_tab = modal._tab_buttons.get("empty", null)
	if empty_tab is Button:
		(empty_tab as Button).pressed.emit()
	await _frames(2)
	var empty_item = modal._item_buttons.get("kestrel_corvette", null)
	if empty_item is Button:
		(empty_item as Button).pressed.emit()
	await _frames(2)
	_record_step("Clicked Empty / Kestrel", "The Start From modal shows the Empty tab with Kestrel Corvette selected for a core-only start.")
	await _capture("test_loop_17_starter_empty.png")
	var empty_selected: bool = str(modal.get_active_tab()) == "empty" and str(modal.get_selected_item_id()) == "kestrel_corvette"
	var empty_result: Dictionary = modal.create_selected() if empty_selected else {}
	var empty_record: Dictionary = empty_result.get("record", {}) if empty_result.get("record", {}) is Dictionary else {}
	var empty_id := str(empty_record.get("id", ""))
	var empty_model: ShipDesign = RosterStore.blueprint_record_to_model(empty_record, Catalog.shipbuilding) if not empty_record.is_empty() else null
	var expected_empty: Dictionary = BlueprintSerializer.create_empty_blueprint("kestrel_corvette", Catalog.shipbuilding)
	var empty_ok: bool = (
		bool(empty_result.get("ok", false)) and not empty_id.is_empty()
		and not RosterStore.is_stock_design(empty_id)
		and empty_model != null and empty_model.nodes.size() == 1
		and empty_model.edges.is_empty() and empty_model.panels.is_empty() and empty_model.modules.is_empty()
		and BlueprintSerializer.stringify(empty_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(expected_empty, false, Catalog.shipbuilding)
	)
	_record_check("Empty produces the core-only blank blueprint and remains editable", empty_ok)

	var created_ids: Array[String] = [skeleton_id, stock_copy_id, user_copy_id, empty_id]
	var loaded_ok := true
	for raw_created_id in created_ids:
		var created_id := str(raw_created_id)
		if created_id.is_empty():
			loaded_ok = false
			continue
		shipyard.open_design(created_id)
		await _frames(3)
		if (
			shipyard._design == null or str(shipyard._current_design_id) != created_id
			or bool(shipyard._load_error_active) or shipyard._editor == null
			or shipyard._editor.read_only
		):
			loaded_ok = false
	_record_check("Every starter template option produces a design that opens editable in the shipyard", loaded_ok and skeleton_ok and stock_copy_ok and user_copy_ok and empty_ok)

	var final_skeleton_tab = modal._tab_buttons.get("skeleton", null)
	if final_skeleton_tab is Button:
		(final_skeleton_tab as Button).pressed.emit()
	await _frames(2)
	var final_skeleton_item = modal._item_buttons.get("kestrel_corvette", null)
	if final_skeleton_item is Button:
		(final_skeleton_item as Button).pressed.emit()
	await _frames(2)
	var current_before := str(shipyard._current_design_id)
	var create_ready: bool = modal.is_open() and modal._create_button != null and not bool(modal._create_button.disabled)
	if create_ready:
		modal._create_button.pressed.emit()
	await _frames(8)
	var integration_id := str(shipyard._current_design_id)
	var integration_ok: bool = (
		create_ready and not modal.is_open() and integration_id != current_before
		and not integration_id.is_empty() and not RosterStore.is_stock_design(integration_id)
		and shipyard._design != null and str(shipyard._design.hull_class) == "kestrel_corvette"
		and shipyard._editor != null and not shipyard._editor.read_only
	)
	_record_check("Creating a starter template through CREATE DESIGN closes the modal and loads the new editable design", integration_ok)
	_record_step("Clicked CREATE DESIGN", "The Start From modal closed and the shipyard opened the new Kestrel class-skeleton design.")
	await _capture("test_loop_18_starter_created_skeleton.png")

	var all_created_ids := created_ids.duplicate()
	if not integration_id.is_empty():
		all_created_ids.append(integration_id)
	_metrics["starter_template_created_ids"] = all_created_ids
	return default_open_ok

func _blueprint_source(nodes: Array, edges: Array, modules: Array = [], hull_class: String = "bastion_frigate") -> Dictionary:
	return {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": hull_class,
		"grid_unit": float(Catalog.shipbuilding.get("grid_unit", 0.5)),
		"nodes": nodes.duplicate(true),
		"edges": edges.duplicate(true),
		"panels": [],
		"modules": modules.duplicate(true),
		"links": [],
		"fatigue": {}
	}

func _network_node(node_id: String, x: float, y: float, z: float = 0.0) -> Dictionary:
	return {"id": node_id, "pos": [x, y, z]}

func _network_edge(edge_id: String, node_a: String, node_b: String) -> Dictionary:
	return {
		"id": edge_id,
		"a": node_a,
		"b": node_b,
		"material": "steel",
		"girder_type": "keel_beam",
		"section_rating": 0.0
	}

func _frame_editor_camera(editor: ShipyardEditor, center: Vector3, distance: float) -> void:
	if editor == null or editor._camera == null:
		return
	var camera: ShipyardCamera = editor._camera
	camera.set_preset("hero")
	camera.target = center
	camera.distance = maxf(distance, 0.5)
	camera.update_camera_transform()

func _find_empty_editor_screen(editor: ShipyardEditor) -> Vector2:
	if editor == null or editor._viewport == null:
		return Vector2(-1.0, -1.0)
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

func _find_part_editor_screen(editor: ShipyardEditor) -> Vector2:
	if editor == null or editor._camera == null or editor._viewport == null:
		return Vector2(-1.0, -1.0)
	var visual: Dictionary = editor.get_visual_result()
	for raw_map_key in ["module_nodes", "node_nodes", "edge_nodes", "panel_nodes", "link_nodes"]:
		var holder_map = visual.get(str(raw_map_key), {})
		if not (holder_map is Dictionary):
			continue
		for raw_id in (holder_map as Dictionary).keys():
			var holder = (holder_map as Dictionary).get(raw_id, null)
			if not (holder is Node3D) or not is_instance_valid(holder):
				continue
			var world_center := _holder_world_center(holder)
			var point := editor._camera.unproject_position(world_center)
			if _screen_in_editor_viewport(editor, point) and not editor.hit_test(point).is_empty():
				return point
	return Vector2(-1.0, -1.0)

func _holder_world_center(holder) -> Vector3:
	if not (holder is Node3D) or not is_instance_valid(holder):
		return Vector3.ZERO
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var found := false
	var stack: Array[Node] = [holder as Node3D]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_instance: MeshInstance3D = node
			if mesh_instance.mesh != null:
				var box: AABB = mesh_instance.global_transform * mesh_instance.mesh.get_aabb()
				minimum = minimum.min(box.position)
				maximum = maximum.max(box.end)
				found = true
		for child in node.get_children():
			stack.append(child)
	if not found:
		return (holder as Node3D).global_transform.origin
	return (minimum + maximum) * 0.5

func _screen_in_editor_viewport(editor: ShipyardEditor, point: Vector2) -> bool:
	if editor == null or editor._viewport == null:
		return false
	return Rect2(Vector2.ZERO, editor._viewport.size).has_point(point)

func _find_isolated_node_candidate(editor: ShipyardEditor) -> PlacementCandidate:
	if editor == null:
		return null
	var node_part: PartDefinition = PartCatalog.make_node_definition(Catalog.shipbuilding)
	for raw_y in [0.0, 0.5, -0.5]:
		for xi in range(6, -7, -1):
			for zi in range(3, -4, -1):
				var probe := Vector3(float(xi) * 0.5, float(raw_y), float(zi) * 0.5)
				var candidate = editor.preview_placement_context(node_part, {
					"action": "add_node",
					"position": probe,
					"orientation": []
				})
				if candidate != null and bool(candidate.valid):
					return candidate
	return null

func _on_sound_fired(kind: String) -> void:
	_sound_events.append(kind)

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

func _remove_previous_captures() -> void:
	var dir := DirAccess.open(OUT_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("test_loop_") and (file_name.ends_with(".png") or file_name == "test_loop_gui_report.json"):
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
		"metrics": _metrics,
		"audio_telemetry": _audio_telemetry
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("TEST LOOP GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("TEST LOOP GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	if UiSfx.sound_fired.is_connected(_on_sound_fired):
		UiSfx.sound_fired.disconnect(_on_sound_fired)
	UiSfx.set_enabled(_initial_ui_enabled)
	UiSfx.set_master_volume_db(_initial_ui_volume_db)
	UiSfx.reset_telemetry()
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
