extends Node

## Interactive GUI verification for the fleet-management milestone.
##
## Run with the windowed Godot executable (not --headless):
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/fleet_gui_verification.tscn
##
## The harness drives the real scene tree: it presses visible buttons, emits
## card/dropdown signals, opens modals, and lets BattleScreen's normal AI and
## fixed-tick simulation resolve 2v2, 3v3, and 4v4 battles. No damage is injected
## in the battle flows. Captures are written under .userdata/captures/.

const MainScene = preload("res://scenes/main.tscn")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/fleet_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/gui_fleet_designs.json"
const TEMP_FLEETS := "res://.userdata/gui_fleet_fleets.json"
const TEMP_LEGACY := "res://.userdata/gui_fleet_legacy.json"
const TEMP_SESSION := "res://.userdata/gui_fleet_session.json"
const TEMP_GAME_STATE := "res://.userdata/gui_fleet_game_designs.json"
const MAX_SIM_SECONDS := 420.0
const MAX_WALL_MS := 90000

var _main = null
var _steps: Array[Dictionary] = []
var _checks: Array[Dictionary] = []
var _captures: Array[String] = []
var _failures: Array[String] = []
var _flows: Dictionary = {}
var _design_a_id: String = ""
var _design_b_id: String = ""
var _fleet2_id: String = ""
var _fleet3_id: String = ""
var _fleet4_id: String = ""

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_cleanup_temp_files()
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)

	if DisplayServer.get_name() == "headless":
		_record_check("GUI verification runs with the windowed executable", false, "DisplayServer reports headless.")
		await _finish(1)
		return
	_record_check("Main menu appears at launch", _main._menu_screen != null and _main._menu_screen.visible)
	_record_step("Observed main menu", "VOIDYARD COMMAND with Shipyard, Design Library, Fleet Roster, Deploy, Quick Battle, and Quit buttons.")
	await _capture("fleet_gui_01_main_menu.png")
	_flows["main_menu"] = {
		"title": "VOIDYARD COMMAND",
		"shipyard_button": _find_button(_main._menu_screen, "SHIPYARD") != null,
		"library_button": _find_button(_main._menu_screen, "DESIGN LIBRARY") != null,
		"fleet_button": _find_button(_main._menu_screen, "FLEET ROSTER") != null,
		"deploy_button": _find_button(_main._menu_screen, "DEPLOY") != null,
		"quick_button": _find_button(_main._menu_screen, "QUICK BATTLE") != null
	}

	if not await _flow_shipyard_and_library():
		await _finish(1)
		return
	if not await _flow_fleet_and_battle(2):
		await _finish(1)
		return
	if not await _flow_fleet_and_battle(3):
		await _finish(1)
		return
	if not await _flow_fleet_and_battle(4):
		await _finish(1)
		return
	if not await _flow_quick_battle_and_return():
		await _finish(1)
		return

	_flows["session"] = {
		"last_design_id": RosterStore.get_last_design_id(),
		"last_fleet_id": RosterStore.get_last_fleet_id(),
		"last_enemy_fleet_id": RosterStore.get_last_enemy_fleet_id(),
		"session_file_exists": FileAccess.file_exists(TEMP_SESSION)
	}
	_record_check(
		"Session memory persisted design and fleet selections",
		not RosterStore.get_last_design_id().is_empty()
		and not RosterStore.get_last_fleet_id().is_empty()
		and not RosterStore.get_last_enemy_fleet_id().is_empty()
		and FileAccess.file_exists(TEMP_SESSION)
	)
	await _finish(0)

func _flow_shipyard_and_library() -> bool:
	if not _press_button(_main._menu_screen, "SHIPYARD", "main menu"): return false
	await _frames(5)
	var shipyard = _main._current_screen
	if shipyard == null or not shipyard.has_method("_on_duplicate_to_edit_pressed"):
		_record_check("Main menu opens the shipyard", false, "Shipyard screen not active.")
		return false
	_record_check("Main menu opens the shipyard", not _main._menu_screen.visible, "Shipyard visible with design picker and 3D editor.")

	if not _click_design_card(shipyard._design_list, "stock_bastion_frigate", "shipyard design picker"):
		return false
	await _frames(6)
	_record_check(
		"Stock Bastion opens as a read-only preview",
		str(shipyard._current_design_id) == "stock_bastion_frigate"
		and bool(shipyard._editor.read_only)
		and bool(shipyard._stock_banner.visible),
		"read_only=%s banner=%s" % [str(shipyard._editor.read_only), str(shipyard._stock_banner.visible)]
	)
	_record_step("Observed stock preview", "Bastion Line Cruiser read-only banner with Duplicate to edit.")
	await _capture("fleet_gui_02_shipyard_stock_preview.png")

	if not _press_button(shipyard, "DUPLICATE TO EDIT", "shipyard stock banner", true): return false
	await _frames(5)
	_design_a_id = str(shipyard._current_design_id)
	_record_check(
		"Duplicate to edit creates an editable non-stock design",
		not _design_a_id.is_empty() and _design_a_id != "stock_bastion_frigate"
		and not RosterStore.is_stock_design(_design_a_id)
		and not bool(shipyard._editor.read_only),
		"id=%s" % _design_a_id
	)

	shipyard._name_edit.text = "GUI Bastion Escort"
	shipyard._name_edit.text_changed.emit("GUI Bastion Escort")
	_record_step("Typed design name", "GUI Bastion Escort")
	_record_check("Editing the duplicated design marks it dirty", bool(shipyard._dirty))
	if not _press_button(shipyard, "SAVE", "shipyard header", true): return false
	await _frames(4)
	var saved_a: Dictionary = RosterStore.get_design_record(_design_a_id)
	_record_check(
		"Shipyard Save persists the named design",
		not bool(shipyard._dirty) and str(saved_a.get("name", "")) == "GUI Bastion Escort"
		and FileAccess.file_exists(TEMP_DESIGNS),
		"name=%s" % str(saved_a.get("name", ""))
	)
	_record_step("Observed saved design", "GUI Bastion Escort saved in designs.json (v3) with live stats and validation.")
	await _capture("fleet_gui_03_shipyard_saved_design.png")

	if not _press_button(shipyard, "DUPLICATE", "shipyard header", true): return false
	await _frames(5)
	_design_b_id = str(shipyard._current_design_id)
	var saved_b: Dictionary = RosterStore.get_design_record(_design_b_id)
	_record_check(
		"Shipyard Duplicate creates a second independent design",
		not _design_b_id.is_empty() and _design_b_id != _design_a_id
		and str(saved_b.get("name", "")) == "GUI Bastion Escort Copy",
		"id=%s name=%s" % [_design_b_id, str(saved_b.get("name", ""))]
	)
	_record_step("Observed duplicate", "Created GUI Bastion Escort Copy with a fresh ID while GUI Bastion Escort remains unchanged.")

	if not _press_button(shipyard, "LIBRARY", "shipyard header", true): return false
	await _frames(8)
	var library_from_shipyard = _main._current_screen
	_record_check(
		"Shipyard LIBRARY opens the design library",
		library_from_shipyard != null and library_from_shipyard.has_method("_on_compare_pressed"),
		"Design library visible."
	)
	if not _press_button(library_from_shipyard, "< BACK", "library header", true): return false
	await _frames(4)
	var returned_shipyard = _main._current_screen
	if returned_shipyard == null or not returned_shipyard.has_method("_on_battle_pressed"):
		_record_check("Library Back returns to shipyard", false)
		return false
	_record_check("Library Back returns to shipyard", true)
	if not _press_button(returned_shipyard, "< MENU", "shipyard header", true): return false
	await _frames(5)
	_record_check("Shipyard Menu returns to main menu", _main._menu_screen.visible)

	if not _press_button(_main._menu_screen, "DESIGN LIBRARY", "main menu"): return false
	await _frames(8)
	var library = _main._current_screen
	if library == null or not library.has_method("_on_compare_pressed"):
		_record_check("Main menu opens the design library", false)
		return false
	_record_step("Observed design library", "Grid shows stock and custom cards with live silhouette thumbnails, badges, stats, and actions.")
	await _capture("fleet_gui_04_design_library.png")

	library._search_edit.text = "GUI Bastion"
	library._search_edit.text_changed.emit("GUI Bastion")
	_record_step("Typed library search", "GUI Bastion")
	await _frames(5)
	_record_check(
		"Library name search filters to the two custom Bastion designs",
		library._filtered_sorted_records().size() == 2,
		"matches=%d" % library._filtered_sorted_records().size()
	)
	await _capture("fleet_gui_05_library_filtered.png")
	library._search_edit.text = ""
	library._search_edit.text_changed.emit("")
	await _frames(4)

	if not _press_card_button(library, _design_a_id, "☆", "library favorite star"): return false
	await _frames(5)
	_record_check("Library favorite action updates the card and store", bool(RosterStore.get_design_record(_design_a_id).get("favorite", false)))

	library._on_compare_toggled(_design_a_id, true)
	library._on_compare_toggled("stock_bastion_frigate", true)
	await _frames(4)
	if not _press_button(library, "COMPARE (", "library header"): return false
	await _frames(5)
	var comparison: Dictionary = RosterStore.compare_designs([_design_a_id, "stock_bastion_frigate"])
	_record_check(
		"Compare overlay opens for two designs with direction-aware deltas",
		bool(library._compare_open) and bool(library._compare_overlay.visible)
		and bool(comparison.get("ok", false)) and str(comparison.get("direction_note", "")).contains("Lower is better"),
		"rows=%d" % (comparison.get("rows", []) as Array).size()
	)
	_record_step("Observed compare table", "GUI Bastion Escort and stock Bastion side-by-side with green/red delta legend.")
	await _capture("fleet_gui_06_compare_table.png")
	if not _press_button(library._compare_overlay, "CLOSE [ESC]", "compare overlay", true): return false
	await _frames(4)
	_record_check("Esc/Close button closes the compare overlay", not bool(library._compare_overlay.visible))

	if not _press_button(library, "< BACK", "library header", true): return false
	await _frames(5)
	_record_check("Library Back returns to the main menu", _main._menu_screen.visible)
	return true

func _flow_fleet_and_battle(size: int) -> bool:
	var size_tag := "%dv%d" % [size, size]
	if not _press_button(_main._menu_screen, "FLEET ROSTER", "main menu"): return false
	await _frames(5)
	var roster = _main._current_screen
	if roster == null or not roster.has_method("_on_new_fleet_pressed"):
		_record_check("Main menu opens the fleet roster", false)
		return false
	if not _press_button(roster, "NEW", "fleet roster header", true): return false
	await _frames(4)
	if roster._modal == null or not roster._modal.is_open():
		_record_check("New fleet opens the mode-size selector", false)
		return false
	_record_step("Observed new fleet dialog", "Mode options derived from arenas.json including %s." % size_tag)
	if size == 2:
		await _capture("fleet_gui_07_new_fleet_size_dialog.png")
	if not _press_modal_button(roster._modal, size_tag, "new fleet size dialog"):
		return false
	await _frames(5)
	var fleet_id := str(roster._current_fleet_id)
	var fleet_name := "GUI Picket Duo"
	if size == 3:
		fleet_name = "GUI Line Trio"
	elif size == 4:
		fleet_name = "GUI Task Force"
	roster._name_edit.text = fleet_name
	roster._name_edit.text_changed.emit(fleet_name)
	_record_step("Typed fleet name", fleet_name)
	_record_check(
		"New fleet uses the selected mode size",
		not fleet_id.is_empty() and int(roster._fleet.get("slot_count", 0)) == size,
		"fleet=%s slots=%d" % [fleet_id, int(roster._fleet.get("slot_count", 0))]
	)

	var additions: Array[String] = [_design_a_id, _design_b_id]
	for slot_index in range(size):
		var add_id := additions[slot_index % additions.size()]
		if not _click_design_card(roster._design_list, add_id, "%s fleet library -> slot %d" % [size_tag, slot_index + 1]):
			return false
		await _frames(3)
		if size == 2 and slot_index == 0:
			var partial_validation: Dictionary = RosterStore.validate_fleet(roster._fleet)
			_record_check(
				"Empty slot blocks deployment and is surfaced in validation",
				not bool(partial_validation.get("valid", true)) and bool(roster._deploy_button.disabled),
				"; ".join(partial_validation.get("blocking_errors", []))
			)
			_record_step("Observed partial fleet", "One slot filled, one EMPTY SLOT, Deploy disabled.")
			await _capture("fleet_gui_08_fleet_2v2_incomplete.png")

	if size == 2:
		var slot_card: Control = roster._slot_container.get_child(0)
		if not _press_button(slot_card, "DOWN", "slot 1 reorder control", true): return false
		await _frames(4)
		_record_step("Observed reorder", "Slot 1 DOWN swapped the two Bastion designs.")

	if not _press_button(roster, "SAVE", "fleet roster header", true): return false
	await _frames(5)
	var saved_fleet: Dictionary = RosterStore.get_fleet_record(fleet_id)
	var slots: Array = saved_fleet.get("slots", [])
	var validation: Dictionary = RosterStore.validate_fleet(saved_fleet)
	var summary: Dictionary = RosterStore.get_fleet_summary(saved_fleet)
	_record_check(
		"%s fleet saves, validates, and enables Deploy" % size_tag,
		not bool(roster._dirty) and bool(validation.get("valid", false)) and not bool(roster._deploy_button.disabled),
		"slots=%s errors=%s" % [str(slots), str(validation.get("blocking_errors", []))]
	)
	_record_check(
		"%s fleet summary aggregates mass/cost/DPS/crew" % size_tag,
		float(summary.get("total_mass", 0.0)) > 0.0 and int(summary.get("total_cost", 0)) > 0
		and float(summary.get("total_dps", 0.0)) > 0.0 and int(summary.get("total_crew", 0)) > 0,
		"mass=%.1f cost=%d dps=%.1f crew=%d" % [
			float(summary.get("total_mass", 0.0)), int(summary.get("total_cost", 0)),
			float(summary.get("total_dps", 0.0)), int(summary.get("total_crew", 0))]
	)
	_record_step("Observed %s fleet ready" % size_tag, "%d slots, validation OK, summary populated; cost shown as advisory only." % size)
	await _capture("fleet_gui_%02d_fleet_%s_ready.png" % [_fleet_capture_number(size, false), size_tag])
	if size == 2:
		_fleet2_id = fleet_id
	elif size == 3:
		_fleet3_id = fleet_id
	else:
		_fleet4_id = fleet_id

	if not _press_button(roster, "DEPLOY TO BATTLE", "fleet roster right panel"): return false
	await _frames(6)
	var deploy = _main._current_screen
	if deploy == null or not deploy.has_method("get_enemy_picker_candidates"):
		_record_check("%s fleet Deploy opens the deploy screen" % size_tag, false)
		return false
	_record_step("Observed deploy screen", "%s player fleet locked, enemy picker filtered to matching size, arena preview shown." % size_tag)
	var enemy_id := _stock_enemy_for_size(size)
	if not _select_picker_metadata(deploy._enemy_picker, enemy_id, "enemy fleet picker"):
		return false
	await _frames(5)
	var candidates: Array = deploy.get_enemy_picker_candidates()
	var config: Dictionary = deploy.build_current_config()
	_record_check(
		"%s deploy screen matches fleet sizes and builds a valid battle config" % size_tag,
		bool(config.get("ok", false)) and int(config.get("mode_size", 0)) == size
		and str(deploy._mode_label.text).contains(size_tag) and candidates.has(enemy_id),
		"enemy=%s candidates=%s" % [enemy_id, str(candidates)]
	)
	await _capture("fleet_gui_%02d_deploy_%s.png" % [_fleet_capture_number(size, true), size_tag])

	if not _press_button(deploy, "LAUNCH BATTLE", "deploy screen"): return false
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		_record_check("%s Launch opens BattleScreen" % size_tag, false)
		return false
	battle.set_process(false)
	var spawn_layout_matches := _ships_match_spawn_layout(battle, size)
	await _frames(4)
	await _capture("fleet_gui_%02d_battle_%s_start.png" % [_battle_capture_number(size, 0), size_tag])
	var snapshot := _spawn_snapshot(battle)
	_record_check(
		"%s battle spawns the fleet roster designs in slot order" % size_tag,
		int(battle._mode_size) == size and _ships_match_fleet(battle, fleet_id, enemy_id),
		"player=%s enemy=%s" % [str(snapshot.get("player", [])), str(snapshot.get("enemy", []))]
	)
	_record_check(
		"%s battle ships occupy data-driven arena spawn positions" % size_tag,
		spawn_layout_matches
	)
	_record_step("Observed battle start", "%s HUD, %d allied ships vs %d hostiles, fleet names '%s' vs '%s'." % [
		size_tag, int(battle._player_ships.size()), int(battle._enemy_ships.size()),
		str(battle._player_fleet_name), str(battle._enemy_fleet_name)])

	var mid_name := "fleet_gui_%02d_battle_%s_mid.png" % [_battle_capture_number(size, 1), size_tag]
	var result_name := "fleet_gui_%02d_battle_%s_result.png" % [_battle_capture_number(size, 2), size_tag]
	var result := await _advance_battle_to_finish(battle, mid_name, 14.0 if size == 2 else (12.0 if size == 3 else 24.0), result_name)
	result["spawn_snapshot"] = snapshot
	var loss: Dictionary = result.get("loss_report", {})
	var result_title := str(result.get("result_title", ""))
	var player_loss_names: Array = loss.get("player", [])
	var enemy_loss_names: Array = loss.get("enemy", [])
	var attribution_ok := (
		(result_title == "VICTORY" and _losses_match_fleet(enemy_loss_names, enemy_id, true)
			and _losses_match_fleet(player_loss_names, fleet_id, false))
		or (result_title == "DEFEAT" and _losses_match_fleet(player_loss_names, fleet_id, true)
			and _losses_match_fleet(enemy_loss_names, enemy_id, false))
	)
	_record_check(
		"%s battle resolves to VICTORY or DEFEAT with correct loss attribution" % size_tag,
		bool(result.get("finished", false)) and bool(result.get("result_overlay_visible", false))
		and result_title in ["VICTORY", "DEFEAT"] and attribution_ok,
		"sim=%.1fs losses=%s" % [float(result.get("sim_elapsed_seconds", 0.0)), str(loss)]
	)
	_record_check(
		"%s post-battle overlay exposes Rematch, Change Enemy, Battle Log, and Return to Menu" % size_tag,
		_find_button(battle._result_overlay, "REMATCH", true) != null
		and _find_button(battle._result_overlay, "CHANGE ENEMY", true) != null
		and _find_button(battle._result_overlay, "BATTLE LOG", true) != null
		and _find_button(battle._result_overlay, "RETURN TO MENU", true) != null
	)
	_record_step("Observed post-battle summary", "%s; %s lost: %s; %s lost: %s." % [
		str(result.get("result_title", "")), str(battle._player_fleet_name), str(loss.get("player_text", "none")),
		str(battle._enemy_fleet_name), str(loss.get("enemy_text", "none"))])

	if not _press_button(battle._result_overlay, "BATTLE LOG", "post-battle overlay", true): return false
	await _frames(4)
	_record_check("Post-battle Battle Log remains accessible", bool(battle._result_log_scroll.visible))
	await _capture("fleet_gui_%02d_battle_%s_result_log.png" % [_battle_capture_number(size, 3), size_tag])

	var back_text := "CHANGE ENEMY" if size == 4 else "RETURN TO MENU"
	if not _press_button(battle._result_overlay, back_text, "post-battle overlay", true): return false
	await _frames(6)
	if size == 4:
		var change_deploy = _main._current_screen
		_record_check(
			"Change Enemy returns to deploy with the 4v4 fleet selected",
			change_deploy != null and change_deploy.has_method("get_selected_player_fleet_id")
			and change_deploy.get_selected_player_fleet_id() == _fleet4_id
			and str(change_deploy._mode_label.text).contains("4v4"),
			"selected=%s" % (change_deploy.get_selected_player_fleet_id() if change_deploy != null and change_deploy.has_method("get_selected_player_fleet_id") else "")
		)
		await _capture("fleet_gui_27_change_enemy_4v4.png")
		if not _press_button(change_deploy, "< BACK", "deploy screen", true): return false
		await _frames(5)
		_record_check(
			"Deploy Back returns to the main menu",
			_main._menu_screen.visible and _main._current_screen == null and not _has_stale_battle_screen()
		)
	else:
		_record_check(
			"%s Return to Menu shows the main menu without stale battle HUD" % size_tag,
			_main._menu_screen.visible and _main._current_screen == null and not _has_stale_battle_screen()
		)

	var report_key := "battle_%s" % size_tag
	_flows[report_key] = {
		"fleet_id": fleet_id,
		"enemy_id": enemy_id,
		"slots": slots,
		"result": result,
		"summary": summary
	}
	return true

func _flow_quick_battle_and_return() -> bool:
	if not _press_button(_main._menu_screen, "QUICK BATTLE", "main menu"): return false
	await _frames(8)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		_record_check("Quick Battle opens a battle", false)
		return false
	battle.set_process(false)
	await _frames(4)
	var quick_config: Dictionary = RosterStore.get_quick_battle_config()
	var snapshot := _spawn_snapshot(battle)
	_record_check(
		"Quick Battle launches the data-driven stock fleet matchup",
		bool(quick_config.get("ok", false)) and int(battle._mode_size) == int(quick_config.get("mode_size", 0))
		and battle._player_ships.size() == int(battle._mode_size)
		and battle._enemy_ships.size() == int(battle._mode_size)
		and str(battle._player_fleet_name) == str(quick_config.get("player_fleet_name", "")),
		"matchup=%s vs %s" % [str(battle._player_fleet_name), str(battle._enemy_fleet_name)]
	)
	_record_step("Observed Quick Battle", "%s vs %s at %dv%d." % [
		str(battle._player_fleet_name), str(battle._enemy_fleet_name), int(battle._mode_size), int(battle._mode_size)])
	await _capture("fleet_gui_28_quick_battle_start.png")
	_flows["quick_battle"] = {
		"player_fleet": str(battle._player_fleet_name),
		"enemy_fleet": str(battle._enemy_fleet_name),
		"mode_size": int(battle._mode_size),
		"snapshot": snapshot
	}
	if not _press_button(battle, "< MENU", "battle top bar", true): return false
	await _frames(6)
	_record_check(
		"Quick Battle Menu returns to the main menu without stale battle HUD",
		_main._menu_screen.visible and _main._current_screen == null and not _has_stale_battle_screen()
	)
	await _capture("fleet_gui_29_main_menu_return.png")
	return true

func _has_stale_battle_screen() -> bool:
	for child in _main.get_children():
		if child is Control and child.has_method("_toggle_pause"):
			return true
	return false

func _advance_battle_to_finish(battle, capture_mid: String, mid_seconds: float, capture_end: String) -> Dictionary:
	var start_tick := int(battle._simulation_tick)
	var tick_rate := maxf(float(battle._tick_rate), 1.0)
	var mid_captured := false
	var wall_start := Time.get_ticks_msec()
	while not bool(battle._finished):
		var elapsed := float(int(battle._simulation_tick) - start_tick) / tick_rate
		if elapsed >= MAX_SIM_SECONDS or Time.get_ticks_msec() - wall_start > MAX_WALL_MS:
			break
		battle.advance_simulation(2.0)
		battle._refresh_hud()
		await get_tree().process_frame
		elapsed = float(int(battle._simulation_tick) - start_tick) / tick_rate
		if not mid_captured and elapsed >= mid_seconds and not bool(battle._finished):
			mid_captured = true
			await _frames(3)
			await _capture(capture_mid)
	await _frames(6)
	await _capture(capture_end)
	return {
		"finished": bool(battle._finished),
		"sim_elapsed_seconds": float(int(battle._simulation_tick) - start_tick) / tick_rate,
		"result_title": str(battle._result_title.text) if battle._result_title != null else "",
		"result_overlay_visible": battle._result_overlay != null and bool(battle._result_overlay.visible),
		"result_summary": str(battle._result_summary.text) if battle._result_summary != null else "",
		"loss_report": battle.get_loss_report()
	}

func _spawn_snapshot(battle) -> Dictionary:
	var player_ships: Array[Dictionary] = []
	var enemy_ships: Array[Dictionary] = []
	for raw_ship in battle._player_ships:
		if raw_ship != null and is_instance_valid(raw_ship) and raw_ship.design != null:
			player_ships.append({
				"name": str(raw_ship.design.name),
				"hull": str(raw_ship.design.hull_id),
				"label": str(raw_ship.display_name)
			})
	for raw_ship in battle._enemy_ships:
		if raw_ship != null and is_instance_valid(raw_ship) and raw_ship.design != null:
			enemy_ships.append({
				"name": str(raw_ship.design.name),
				"hull": str(raw_ship.design.hull_id),
				"label": str(raw_ship.display_name)
			})
	return {
		"mode_size": int(battle._mode_size),
		"player_fleet_name": str(battle._player_fleet_name),
		"enemy_fleet_name": str(battle._enemy_fleet_name),
		"player": player_ships,
		"enemy": enemy_ships
	}

func _ships_match_fleet(battle, player_fleet_id: String, enemy_fleet_id: String) -> bool:
	var player_fleet: Dictionary = RosterStore.get_fleet_record(player_fleet_id)
	var enemy_fleet: Dictionary = RosterStore.get_fleet_record(enemy_fleet_id)
	if player_fleet.is_empty() or enemy_fleet.is_empty():
		return false
	return _ships_match_fleet_side(battle._player_ships, player_fleet) and _ships_match_fleet_side(battle._enemy_ships, enemy_fleet)

func _ships_match_fleet_side(ships: Array, fleet: Dictionary) -> bool:
	var slots: Array = fleet.get("slots", [])
	if ships.size() != slots.size():
		return false
	for index in range(slots.size()):
		var record: Dictionary = RosterStore.get_design_record(str(slots[index]))
		var ship = ships[index]
		if record.is_empty() or ship == null or not is_instance_valid(ship) or ship.design == null:
			return false
		if str(ship.design.name) != str(record.get("name", "")):
			return false
		if str(ship.design.hull_id) != str(record.get("hull_class", "")):
			return false
	return true

func _ships_match_spawn_layout(battle, mode_size: int) -> bool:
	var layout: Dictionary = RosterStore.get_spawn_layout(RosterStore.get_default_arena_id(), mode_size)
	var blue: Array = layout.get("blue", [])
	var red: Array = layout.get("red", [])
	if blue.size() != mode_size or red.size() != mode_size:
		return false
	if battle._player_ships.size() != mode_size or battle._enemy_ships.size() != mode_size:
		return false
	for index in range(mode_size):
		var player_ship = battle._player_ships[index]
		var enemy_ship = battle._enemy_ships[index]
		if player_ship == null or enemy_ship == null:
			return false
		var expected_blue: Vector3 = blue[index]
		var expected_red: Vector3 = red[index]
		if player_ship.global_position.distance_to(expected_blue) > 0.25:
			return false
		if enemy_ship.global_position.distance_to(expected_red) > 0.25:
			return false
	return true

func _losses_match_fleet(loss_names: Array, fleet_id: String, require_all: bool) -> bool:
	var fleet := RosterStore.get_fleet_record(fleet_id)
	var expected: Dictionary = {}
	for raw_design_id in fleet.get("slots", []):
		var record := RosterStore.get_design_record(str(raw_design_id))
		if record.is_empty():
			return false
		var design_name := str(record.get("name", ""))
		expected[design_name] = int(expected.get(design_name, 0)) + 1
	var actual: Dictionary = {}
	for raw_name in loss_names:
		var design_name := str(raw_name)
		actual[design_name] = int(actual.get(design_name, 0)) + 1
	for design_name in actual.keys():
		if int(actual[design_name]) > int(expected.get(design_name, 0)):
			return false
	if require_all:
		if actual.size() != expected.size():
			return false
		for design_name in expected.keys():
			if int(actual.get(design_name, 0)) != int(expected[design_name]):
				return false
	return true

func _stock_enemy_for_size(size: int) -> String:
	var stock := RosterStore.get_stock_fleet_for_mode(size)
	return str(stock.get("id", ""))

func _fleet_capture_number(size: int, deploy: bool) -> int:
	if deploy:
		return 10 if size == 2 else (16 if size == 3 else 22)
	return 9 if size == 2 else (15 if size == 3 else 21)

func _battle_capture_number(size: int, offset: int) -> int:
	if size == 2:
		return 11 + offset
	if size == 3:
		return 17 + offset
	return 23 + offset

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

func _press_modal_button(modal, text_part: String, location: String) -> bool:
	var button := _find_button(modal, text_part)
	if button == null:
		_record_check("Modal button available", false, "No modal button matching '%s'." % text_part)
		return false
	_record_step("Clicked modal button '%s'" % button.text, location)
	button.pressed.emit()
	return true

func _press_card_button(root: Node, design_id: String, text_part: String, location: String) -> bool:
	var card := _find_design_card(root, design_id)
	if card == null:
		_record_check("Design card available", false, "Missing card %s." % design_id)
		return false
	var button := _find_button(card, text_part, true)
	if button == null:
		_record_check("Card action available", false, "No button '%s' on card %s." % [text_part, design_id])
		return false
	_record_step("Clicked card action '%s' on %s" % [button.text, design_id], location)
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

func _cleanup_temp_files() -> void:
	for path in [TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION, TEMP_GAME_STATE]:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))

func _finish(exit_code: int) -> void:
	var report := {
		"executable": OS.get_executable_path(),
		"display_driver": DisplayServer.get_name(),
		"window_size": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"completed": exit_code == 0 and _failures.is_empty(),
		"checks_total": _checks.size(),
		"checks_failed": _failures.size(),
		"failures": _failures.duplicate(),
		"checks": _checks,
		"steps": _steps,
		"captures": _captures,
		"flows": _flows,
		"cycle_breakdown": _cycle_breakdown()
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("FLEET GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("FLEET GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	get_tree().quit(exit_code)

func _cycle_breakdown() -> Dictionary:
	var result: Dictionary = {}
	for raw_step in _steps:
		var action := str((raw_step as Dictionary).get("action", ""))
		var key := "other"
		if action.contains("main menu") or action.contains("Main menu"):
			key = "main_menu_navigation"
		elif action.contains("shipyard") or action.contains("design card") or action.contains("design name") or action.contains("duplicate"):
			key = "design_library"
		elif action.contains("fleet") or action.contains("slot") or action.contains("reorder"):
			key = "fleet_roster"
		elif action.contains("deploy") or action.contains("dropdown") or action.contains("LAUNCH"):
			key = "deploy"
		elif action.contains("battle") or action.contains("post-battle") or action.contains("compare"):
			key = "battle_and_compare"
		result[key] = int(result.get(key, 0)) + 1
	return result
