extends Node

## Headless thin gameplay loop check: Hold the Line scenario.
## Verifies objective staging, enemy wave pressure, command-link consequence,
## victory at hold time, and deterministic replay.

const MainScene = preload("res://scenes/main.tscn")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")

var _checks: int = 0
var _failures: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	RosterStore.configure_storage("res://.userdata/gameplay_designs.json", "res://.userdata/gameplay_fleets.json", "res://.userdata/gameplay_legacy.json", "res://.userdata/gameplay_session.json")
	GameState.save_path = "res://.userdata/gameplay_game_designs.json"
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var first: Dictionary = await _run_scenario(main, 70.0, false)
	print("GAMEPLAY LOOP: finished=%s seconds=%.1f result=%s waves=%d enemies=%d hull=%s" % [
		str(first.get("finished", false)), float(first.get("seconds", -1.0)), str(first.get("result", "")),
		int(first.get("waves_spawned", 0)), int(first.get("enemy_count", 0)), str(first.get("hull", ""))])
	_check(bool(first.get("ok", false)) and str(first.get("scenario_id", "")) == "hold_the_line",
		"Hold the Line scenario stages with the gameplay objective active.")
	_check(int(first.get("waves_spawned", 0)) >= 3 and int(first.get("enemy_peak", 0)) >= 1,
		"Enemy pressure arrives as timed raider waves.")
	_check(bool(first.get("finished", false)) and str(first.get("result", "")) == "OBJECTIVE HELD",
		"Objective completes with OBJECTIVE HELD when relief arrives.")
	_check(bool(first.get("wave_announced", false)), "Wave arrivals are announced in the battle log.")

	var second: Dictionary = await _run_scenario(main, 70.0, false)
	_check(str(first.get("signature", "")) == str(second.get("signature", "")) and not str(first.get("signature", "")).is_empty(),
		"Hold the Line replay is byte-identical across two deterministic runs.")

	var command_fail: Dictionary = await _run_scenario(main, 2.0, true)
	_check(bool(command_fail.get("finished", false)) and str(command_fail.get("result", "")) == "OBJECTIVE FAILED"
		and str(command_fail.get("reason", "")).contains("COMMAND LINK LOST"),
		"Losing the command module fails the objective (venting/damage consequence).")

	if _failures.is_empty():
		print("GAMEPLAY LOOP SCENARIO OK: %d checks passed." % _checks)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("GAMEPLAY LOOP SCENARIO FAILED: %d of %d checks failed." % [_failures.size(), _checks])
	get_tree().quit(0 if _failures.is_empty() else 1)

func _run_scenario(main, max_seconds: float, break_command: bool) -> Dictionary:
	var config: Dictionary = RosterStore.build_scenario_battle_config("hold_the_line")
	if not bool(config.get("ok", false)):
		return {"ok": false}
	main._show_battle_config(config)
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	if battle == null:
		return {"ok": false}
	var enemy_peak := 0
	var simulated := 0.0
	var wave_announced := false
	if break_command:
		battle.advance_simulation(1.0)
		simulated += 1.0
		for ship in battle._player_ships:
			if ship == null or not is_instance_valid(ship):
				continue
			var module_records: Dictionary = ship.structural_state.get("module_records", {})
			var module_states: Dictionary = ship.structural_state.get("module_states", {})
			for raw_id in module_records.keys():
				var mid := str(raw_id)
				if str((module_records[mid] as Dictionary).get("type", "")) == "command_bridge" and module_states.has(mid):
					(module_states[mid] as Dictionary)["online"] = false
					break
	while simulated < max_seconds and not bool(battle._finished):
		battle.advance_simulation(0.5)
		simulated += 0.5
		if not wave_announced and "|".join(battle.get_battle_log()).contains("WAVE 1/3"):
			wave_announced = true
		var alive := 0
		for ship in battle._enemy_ships:
			if ship != null and is_instance_valid(ship) and ship.alive:
				alive += 1
		enemy_peak = maxi(enemy_peak, alive)
	var hull_parts: Array[String] = []
	for ship in battle._player_ships:
		if ship != null and is_instance_valid(ship):
			hull_parts.append("%s=%d/%d" % [ship.display_name, roundi(ship.hull_hp), roundi(ship.hull_max)])
	var signature := "%d|%s|%s|%s" % [int(battle._simulation_tick), "|".join(battle.get_battle_log()), JSON.stringify(battle.get_loss_report()), str(battle._result_title.text)]
	return {
		"ok": true,
		"scenario_id": str(battle._scenario_id),
		"finished": bool(battle._finished),
		"seconds": simulated,
		"result": str(battle._result_title.text) if battle._result_title != null else "",
		"reason": str(battle._scenario_result_reason),
		"waves_spawned": int(battle._scenario_next_wave),
		"enemy_count": battle._enemy_ships.size(),
		"enemy_peak": enemy_peak,
		"hull": ", ".join(hull_parts),
		"log": "|".join(battle.get_battle_log()),
		"wave_announced": wave_announced,
		"signature": signature
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
