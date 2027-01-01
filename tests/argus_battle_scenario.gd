extends Node

## Headless capital-hull battle scenario: resolves a 2v2 Argus engagement,
## records the resolution time for the tuning table, and proves the run is
## deterministic. Run with:
##   godot --headless --path . res://tests/argus_battle_scenario.tscn
##
## This is verification only: no strike craft, launch mechanics, or pilot AI
## exist; the hull is carrier-ready by layout alone.

const MainScene = preload("res://scenes/main.tscn")
const MAX_SIM_SECONDS := 900.0
const CHUNK_SECONDS := 2.0

var _checks: int = 0
var _failures: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	RosterStore.configure_storage("res://.userdata/argus_designs.json", "res://.userdata/argus_fleets.json", "res://.userdata/argus_legacy.json", "res://.userdata/argus_session.json")
	GameState.save_path = "res://.userdata/argus_game_designs.json"
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var first: Dictionary = await _run_battle(main, "stock_argus_carrier", "stock_argus_siege", "stock_argus_carrier", "stock_argus_siege")
	var second: Dictionary = await _run_battle(main, "stock_argus_carrier", "stock_argus_siege", "stock_argus_carrier", "stock_argus_siege")
	print("ARGUS 2v2: finished=%s seconds=%.1f result=%s hulls=%s" % [
		str(first.get("finished", false)), float(first.get("seconds", -1.0)), str(first.get("result", "")),
		str(first.get("hull_text", ""))])
	_check(bool(first.get("ok", false)), "Argus 2v2 battle stages with four capital ships.")
	_check(bool(first.get("finished", false)), "Argus 2v2 resolves inside the simulation cap.")
	_check(str(first.get("signature", "")) == str(second.get("signature", "")) and not str(first.get("signature", "")).is_empty(),
		"Argus 2v2 replay is byte-identical across two deterministic runs.")
	_check(int(first.get("ship_count", 0)) == 4 and int(first.get("carrier_compartments", 0)) >= 6,
		"Argus capital ships derive sealed compartments in battle.")
	if _failures.is_empty():
		print("ARGUS BATTLE SCENARIO OK: %d checks passed." % _checks)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("ARGUS BATTLE SCENARIO FAILED: %d of %d checks failed." % [_failures.size(), _checks])
	get_tree().quit(0 if _failures.is_empty() else 1)

func _run_battle(main, player_a: String, player_b: String, enemy_a: String, enemy_b: String) -> Dictionary:
	var player_records: Array = [RosterStore.get_design_record(player_a), RosterStore.get_design_record(player_b)]
	var enemy_records: Array = [RosterStore.get_design_record(enemy_a), RosterStore.get_design_record(enemy_b)]
	var all_records: Array = []
	all_records.append_array(player_records)
	all_records.append_array(enemy_records)
	var arena: Dictionary = RosterStore.arena_for_records(RosterStore.get_arena("default_arena"), all_records)
	var ok := true
	for record in player_records:
		if not (record is Dictionary) or (record as Dictionary).is_empty():
			ok = false
	for record in enemy_records:
		if not (record is Dictionary) or (record as Dictionary).is_empty():
			ok = false
	if not ok:
		return {"ok": false}
	main._show_battle_config({
		"ok": true,
		"mode_size": 2,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Argus Line",
		"enemy_fleet_name": "Argus Line",
		"player_slots": player_records,
		"enemy_slots": enemy_records,
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true
	})
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	if battle == null:
		return {"ok": false}
	if not get_tree().paused:
		battle._toggle_pause()
	var ship_count := 0
	var carrier_compartments := 0
	for ship in battle._player_ships:
		if ship == null or not is_instance_valid(ship):
			continue
		ship_count += 1
		var topology: Dictionary = ship.structural_state.get("compartments", {}) if not ship.structural_state.is_empty() else {}
		if topology is Dictionary:
			carrier_compartments = maxi(carrier_compartments, (topology.get("order", []) as Array).size())
	for ship in battle._enemy_ships:
		if ship != null and is_instance_valid(ship):
			ship_count += 1
	var simulated := 0.0
	while simulated < MAX_SIM_SECONDS and not bool(battle._finished):
		battle.advance_simulation(CHUNK_SECONDS)
		simulated += CHUNK_SECONDS
	var hull_parts: Array[String] = []
	for ship in battle._player_ships:
		if ship != null and is_instance_valid(ship):
			hull_parts.append("%s=%d/%d" % [ship.display_name, roundi(ship.hull_hp), roundi(ship.hull_max)])
	for ship in battle._enemy_ships:
		if ship != null and is_instance_valid(ship):
			hull_parts.append("%s=%d/%d" % [ship.display_name, roundi(ship.hull_hp), roundi(ship.hull_max)])
	var signature_parts := PackedStringArray()
	signature_parts.append(str(battle._simulation_tick))
	signature_parts.append("|".join(battle.get_battle_log()))
	signature_parts.append(JSON.stringify(battle.get_loss_report()))
	return {
		"ok": true,
		"finished": bool(battle._finished),
		"seconds": simulated,
		"result": str(battle._result_title.text) if battle._result_title != null else "",
		"hull_text": ", ".join(hull_parts),
		"signature": "\n".join(signature_parts),
		"ship_count": ship_count,
		"carrier_compartments": carrier_compartments
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
