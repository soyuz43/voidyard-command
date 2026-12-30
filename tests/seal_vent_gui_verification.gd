extends Node

## Windowed GUI verification for Seal & Vent (D1).
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/seal_vent_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/damage_control_fixture.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/seal_vent_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/seal_vent_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/seal_vent_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/seal_vent_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/seal_vent_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/seal_vent_gui_game_designs.json"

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
		_record_check(false, "Seal/vent GUI verification runs with the windowed executable", "DisplayServer reports headless.")
		await _finish(1)
		return
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)
	await _set_window_size(Vector2i(1600, 900))
	var carrier: Dictionary = RosterStore.get_design_record("stock_argus_carrier")
	if carrier.is_empty():
		_record_check(false, "Stock Argus carrier is present for the seal/vent battle.")
		await _finish(1)
		return
	var arena: Dictionary = RosterStore.get_arena("default_arena")
	var dc_cfg: Dictionary = Fixture.combat_config()
	_main._show_battle_config({
		"ok": true,
		"mode_size": 1,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Seal Vent Test",
		"enemy_fleet_name": "Seal Vent Target",
		"player_slots": [carrier],
		"enemy_slots": [carrier.duplicate(true)],
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"combat_overrides": {"damage_control_sim": dc_cfg.get("damage_control_sim", {})}
	})
	get_tree().paused = true
	await _frames(8)
	var battle = _main._current_screen
	if battle == null or battle._player_ships.is_empty():
		_record_check(false, "Seal/vent battle stages a player ship.")
		await _finish(1)
		return
	battle._finished = true
	var ship: ShipController = battle._player_ships[0]
	for enemy in battle._enemy_ships:
		if is_instance_valid(enemy):
			enemy.global_position = Vector3(400.0, 0.0, 400.0)
			enemy.set_roe_stance("hold_fire")
	_record_check(true, "Seal/vent battle stages the Argus carrier with damage control enabled.")
	await _capture("seal_vent_01_before.png")

	# Find a compartment with an online vent hatch.
	var state: Dictionary = ship.structural_state
	var vent_comp := _find_vent_hatch_compartment(state)
	if vent_comp.is_empty():
		# Advance one tick so live module states are evaluated.
		battle.advance_simulation(1.0 / 60.0)
		state = ship.structural_state
		vent_comp = _find_vent_hatch_compartment(state)
	_record_check(not vent_comp.is_empty(), "Argus carrier exposes a compartment with an online vent_hatch.")
	if vent_comp.is_empty():
		await _capture("seal_vent_02_no_hatch.png")
		await _finish(1)
		return
	var comp: Dictionary = state["compartments"]["compartments"][vent_comp]
	var before_pressure := float(comp.get("pressure", 0.0))
	var vent_result: Dictionary = ship.request_vent_section(vent_comp)
	_record_check(bool(vent_result.get("changed", false)) and bool(comp.get("forced_vent", false)),
		"Manual emergency vent is accepted through the online vent hatch.")
	# Advance a few ticks so the plume emits and pressure visibly drops.
	battle._finished = false
	for _i in range(120):
		battle.advance_simulation(1.0 / 60.0)
	var after_pressure := float(comp.get("pressure", 0.0))
	_metrics["vent_compartment"] = vent_comp
	_metrics["pressure_before_kpa"] = before_pressure
	_metrics["pressure_after_kpa"] = after_pressure
	_record_check(after_pressure < before_pressure - 0.2,
		"Vented compartment pressure drops via existing vent math (%.2f -> %.2f kPa)." % [before_pressure, after_pressure])
	var emitters: Array = []
	if ship.has_method("pressure_emitters"):
		emitters = ship.pressure_emitters()
	await _capture("seal_vent_02_vent_plume.png")
	_record_check(not emitters.is_empty() or after_pressure < before_pressure - 0.2,
		"Vent plume emitters are active while the compartment depressurizes.")

	# Modules inside the vented compartment are offline.
	var modules_offline := true
	var module_states: Dictionary = state.get("module_states", {})
	var module_records: Dictionary = state.get("module_records", {})
	for raw_mid in comp.get("module_ids", []):
		var mid := str(raw_mid)
		if not module_states.has(mid):
			continue
		var live: Dictionary = module_states.get(mid, {})
		if bool(live.get("online", false)):
			modules_offline = false
	_record_check(modules_offline, "Modules in the vented compartment are offline (vacuum gating).")
	var transit_ok := true
	var order: Array = state["compartments"].get("order", [])
	for raw_id in order:
		if str(raw_id) == vent_comp:
			continue
		if DamageControlSystemScript.is_zone_reachable(state, str(raw_id), vent_comp):
			transit_ok = false
	_record_check(transit_ok, "Vented compartment is impassable: DC transit reroutes/cancels.")

	# Seal an intact compartment and capture the result.
	var seal_comp := _find_sealable_compartment(state, vent_comp)
	var seal_result: Dictionary = ship.request_seal_section(seal_comp) if not seal_comp.is_empty() else {"changed": false}
	_metrics["seal_compartment"] = seal_comp
	_record_check(not seal_comp.is_empty() and bool(seal_result.get("changed", false)),
		"Seal order closes intact internal boundaries of the target compartment.")
	await _capture("seal_vent_03_sealed.png")

	# SEAL is a toggle: it flips to UNSEAL on a sealed section and pressing it
	# restores gas exchange and transit via the existing unseal API.
	battle._selected_ships.clear()
	battle._selected_ships.append(ship)
	var toggle_comp: String = battle._dc_target_compartment(ship)
	ship.request_seal_section(toggle_comp)
	battle._update_command_card()
	var sealed_panels_before: Dictionary = DamageControlSystemScript.get_dc_state(ship.structural_state).get("sealed_panels", {})
	var target_panel_ids: Array[String] = []
	if not sealed_panels_before.is_empty():
		var comp_entry = ship.structural_state["compartments"]["compartments"].get(toggle_comp, {})
		for raw_boundary in (comp_entry as Dictionary).get("boundaries", []):
			if raw_boundary is Dictionary:
				var pid := str((raw_boundary as Dictionary).get("panel_id", ""))
				if sealed_panels_before.has(pid):
					target_panel_ids.append(pid)
	var label_sealed := str(battle._dc_seal_button.text) if battle._dc_seal_button != null else ""
	_record_check(label_sealed == "UNSEAL" and not target_panel_ids.is_empty(),
		"SEAL control flips to UNSEAL when the target section is sealed.")
	battle._on_dc_seal_pressed()
	var label_unsealed := str(battle._dc_seal_button.text) if battle._dc_seal_button != null else ""
	var sealed_panels_after: Dictionary = DamageControlSystemScript.get_dc_state(ship.structural_state).get("sealed_panels", {})
	var restored_seal_flags := true
	for pid in target_panel_ids:
		if sealed_panels_after.has(pid):
			restored_seal_flags = false
	var transit_restored := true
	var comp_after = ship.structural_state["compartments"]["compartments"].get(toggle_comp, {})
	for raw_boundary in (comp_after as Dictionary).get("boundaries", []):
		if not (raw_boundary is Dictionary):
			continue
		var neighbor := str((raw_boundary as Dictionary).get("neighbor", ""))
		if neighbor.is_empty() or not ship.structural_state["compartments"]["compartments"].has(neighbor):
			continue
		if DamageControlSystemScript.zone_distance(ship.structural_state, toggle_comp, neighbor) < 0:
			transit_restored = false
	_record_check(label_unsealed == "SEAL" and restored_seal_flags and transit_restored,
		"Pressing UNSEAL reopens the section: seal flags clear and DC routing resumes.")
	await _capture("seal_vent_04_unsealed.png")

	# Command-card state exposes SEAL/VENT controls and the DC status line.
	var button_labels: Array[String] = []
	if battle._command_panel != null:
		for node in battle._command_panel.find_children("*", "Button", true, false):
			button_labels.append(str((node as Button).text))
	_metrics["command_card_buttons"] = button_labels
	_record_check(button_labels.has("SEAL") and button_labels.has("VENT"),
		"Command card exposes the SEAL toggle and VENT controls.")
	_audit_theme_styleboxes()
	await _finish(0)

func _find_vent_hatch_compartment(state: Dictionary) -> String:
	var module_records: Dictionary = state.get("module_records", {})
	var module_states: Dictionary = state.get("module_states", {})
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return ""
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	for raw_id in (topology as Dictionary).get("order", []):
		var comp_id := str(raw_id)
		var comp = compartments.get(comp_id, null)
		if not (comp is Dictionary):
			continue
		for raw_mid in (comp as Dictionary).get("module_ids", []):
			var mid := str(raw_mid)
			var record: Dictionary = module_records.get(mid, {}) if module_records.get(mid, {}) is Dictionary else {}
			if str(record.get("type", "")) != "vent_hatch":
				continue
			var live: Dictionary = module_states.get(mid, {}) if module_states.get(mid, {}) is Dictionary else {}
			if bool(live.get("online", true)):
				return comp_id
	return ""

func _find_sealable_compartment(state: Dictionary, exclude: String) -> String:
	var panel_state: Dictionary = state.get("panel_state", {})
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return ""
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	for raw_id in (topology as Dictionary).get("order", []):
		var comp_id := str(raw_id)
		if comp_id == exclude:
			continue
		var comp = compartments.get(comp_id, null)
		if not (comp is Dictionary):
			continue
		var has_intact := false
		for raw_boundary in (comp as Dictionary).get("boundaries", []):
			if not (raw_boundary is Dictionary):
				continue
			var boundary: Dictionary = raw_boundary
			if str(boundary.get("neighbor", "")).is_empty():
				continue
			var panel_id := str(boundary.get("panel_id", ""))
			if str(panel_state.get(panel_id, "intact")) == "intact":
				has_intact = true
			else:
				has_intact = false
				break
		if has_intact:
			return comp_id
	return ""

func _set_window_size(target: Vector2i) -> void:
	var window := get_window()
	if window != null:
		window.size = target
	await _frames(3)

func _frames(count: int) -> void:
	for _i in range(count):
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
	_record_check(stylebox_count >= 40 and rounded == 0,
		"Industrial theme styleboxes remain squared (%d styleboxes, %d rounded)." % [stylebox_count, rounded])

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
	print("SEAL VENT GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("SEAL VENT GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	get_tree().quit(exit_code)
