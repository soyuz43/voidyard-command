extends Node

## Repeatable damage-control scenario / playable demo.
## Headless: runs matched shared-route, independent-route, crew-standardization,
## and deterministic repeat checks, then exits 0/1.
## Windowed: opens a sandbox battle with the damage-control simulation enabled
## and triggers the scripted hangar incident on the player ship so F3 can be
## inspected directly.

const Fixture = preload("res://tests/damage_control_fixture.gd")
const MainScene = preload("res://scenes/main.tscn")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")

var _checks: int = 0
var _failures: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var shared := _run_route_scenario(false)
	var independent := _run_route_scenario(true)
	_check(bool(shared.get("ok", false)), "Shared-route fixture initializes with sealed compartments and online engines.")
	_check(bool(independent.get("ok", false)), "Independent-route fixture initializes with sealed compartments and online engines.")
	print("SHARED ROUTE: engines_online=%d thrust=%.3f hull_hp=%.2f %s fire=%s" % [
		int(shared.get("engines_online", 0)), float(shared.get("thrust", 0.0)), float(shared.get("hull_hp", 0.0)),
		str(shared.get("valve_summary", "")), str(shared.get("fires", []))])
	print("INDEPENDENT ROUTE: engines_online=%d thrust=%.3f hull_hp=%.2f %s fire=%s" % [
		int(independent.get("engines_online", 0)), float(independent.get("thrust", 0.0)), float(independent.get("hull_hp", 0.0)),
		str(independent.get("valve_summary", "")), str(independent.get("fires", []))])
	_check(int(shared.get("engines_online", -1)) == 0 and float(shared.get("thrust", 1.0)) <= 0.001
		and float(shared.get("hull_max", 0.0)) - float(shared.get("hull_hp", 0.0)) < 0.01,
		"Shared route: hangar incident/response isolates both feeds; ship drifts with hull remaining.")
	_check(int(independent.get("engines_online", 0)) >= 1 and float(independent.get("thrust", 0.0)) > 0.0
		and not (independent.get("hangar_module_state", "") == "intact"),
		"Independent route: isolating the damaged hangar branch disables the hangar but preserves thrust through the surviving feed.")
	_check(shared.get("hangar_fire_lit", false) and independent.get("hangar_fire_lit", false),
		"Scripted hangar release ignites localized compartment fire in both fixtures.")
	_check(str(shared.get("redundancy_mode", "")) == "shared" and str(independent.get("redundancy_mode", "")) == "independent",
		"Feed redundancy is derived from physical routing: shared trunk versus independent bypass.")
	_check(shared.get("accounting_ok", false) and independent.get("accounting_ok", false),
		"Fuel accounting separates supply loss from retained and exterior-vented fuel without double counting.")
	_check(shared.get("logs", []) != independent.get("logs", []),
		"Shared and independent routes produce distinct causal transitions.")

	# Crew standardization comparison with identical layout, teams and damage.
	var compatible := _run_crew_case("fire")
	var unfamiliar := _run_crew_case("general")
	var local_mismatch := _run_crew_case("general", true)
	var local_crew := _run_crew_case("general", false, true)
	print("CREW COMPATIBLE BACKUP: assigned=%d started=%d travel=%.1fs setup=%.1fs hops=%d" % [
		int(compatible.get("assigned_tick", -1)), int(compatible.get("started_tick", -1)),
		float(compatible.get("travel_seconds", 0.0)), float(compatible.get("setup_seconds", 0.0)), int(compatible.get("hops", 0))])
	print("CREW UNFAMILIAR BACKUP: assigned=%d started=%d travel=%.1fs setup=%.1fs hops=%d" % [
		int(unfamiliar.get("assigned_tick", -1)), int(unfamiliar.get("started_tick", -1)),
		float(unfamiliar.get("travel_seconds", 0.0)), float(unfamiliar.get("setup_seconds", 0.0)), int(unfamiliar.get("hops", 0))])
	print("CREW LOCAL (in the zone): assigned=%d started=%d travel=%.1fs setup=%.1fs" % [
		int(local_mismatch.get("assigned_tick", -1)), int(local_mismatch.get("started_tick", -1)),
		float(local_mismatch.get("travel_seconds", 0.0)), float(local_mismatch.get("setup_seconds", 0.0))])
	print("CREW LOCAL CREW AVAILABLE: assigned=%d started=%d travel=%.1fs setup=%.1fs" % [
		int(local_crew.get("assigned_tick", -1)), int(local_crew.get("started_tick", -1)),
		float(local_crew.get("travel_seconds", 0.0)), float(local_crew.get("setup_seconds", 0.0))])
	_check(int(compatible.get("started_tick", -1)) >= 0
		and int(unfamiliar.get("started_tick", -1)) - int(compatible.get("started_tick", -1)) >= 115
		and absf(float(unfamiliar.get("setup_seconds", 0.0)) - float(compatible.get("setup_seconds", 0.0)) - 2.0) < 0.001,
		"Compatible backup team starts 2 s earlier than an unfamiliar team on the same job.")
	_check(int(local_mismatch.get("started_tick", -1)) == int(local_mismatch.get("assigned_tick", -1))
		and int(local_mismatch.get("hops", -1)) == 0,
		"A local team in its home zone pays no unfamiliarity penalty and no travel.")
	_check(int(local_crew.get("started_tick", -1)) <= int(compatible.get("started_tick", -1))
		and float(local_crew.get("travel_seconds", -1.0)) <= 0.001,
		"When the local crew is available it reaches the incident before any backup team.")
	_check(compatible.get("team_count", 0) == unfamiliar.get("team_count", -1)
		and compatible.get("module_count", 0) == unfamiliar.get("module_count", -1),
		"Crew comparison holds layout, team count, and installed equipment constant.")

	var repeat_a := _run_repeat_signature()
	var repeat_b := _run_repeat_signature()
	_check(JSON.stringify(repeat_a) == JSON.stringify(repeat_b),
		"Damage-control scenario replay is byte-identical across deterministic repeats.")
	if DisplayServer.get_name() == "headless":
		await _run_overlay_check()
		await _run_design_time_check()
	if _failures.is_empty():
		print("DAMAGE CONTROL SCENARIO OK: %d checks passed." % _checks)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("DAMAGE CONTROL SCENARIO FAILED: %d of %d checks failed." % [_failures.size(), _checks])
	if DisplayServer.get_name() == "headless":
		get_tree().quit(0 if _failures.is_empty() else 1)
	else:
		await _open_windowed_demo()

func _run_route_scenario(independent_route: bool) -> Dictionary:
	var instance: Dictionary = Fixture.build_state(independent_route)
	var state: Dictionary = instance.get("state", {})
	var cfg: Dictionary = instance.get("config", {})
	var hull: Dictionary = instance.get("hull", {})
	var topology: Dictionary = state.get("compartments", {})
	var hangar_comp := Fixture.hangar_compartment(state)
	var dc_state: Dictionary = DamageControlSystemScript.get_dc_state(state)
	var team_home := ""
	if (dc_state.get("teams", {}) as Dictionary).has("m_dc"):
		team_home = str(((dc_state.get("teams", {}) as Dictionary)["m_dc"] as Dictionary).get("home_zone", ""))
	var compartment_records: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	var initial_ok: bool = not compartment_records.is_empty() \
		and (topology.get("order", []) as Array).size() >= 3 \
		and not hangar_comp.is_empty() \
		and not team_home.is_empty() \
		and DamageControlSystemScript.is_zone_reachable(state, team_home, hangar_comp) \
		and _online_engine_count(state) == 2
	var incident: Dictionary = Fixture.scripted_hangar_incident(state, 1)
	var fire_lit := false
	for raw_event in incident.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "compartment_fire_ignited":
			fire_lit = true
	var fire_comp := Fixture.compartment_for_module(state, "hangar")
	var fuel_state: Dictionary = state.get("fuel_state", {})
	var accounting_ok := _fuel_accounting_ok(fuel_state)
	var log_lines: Array[String] = []
	for raw_line in incident.get("log_lines", []):
		log_lines.append(str(raw_line))
	for tick in range(2, 242):
		var step := _step_state(state, cfg, tick, 1.0 / 60.0)
		for raw_line in step.get("log_lines", []):
			log_lines.append(str(raw_line))
	var engine_count := _online_engine_count(state)
	var final_stats: Dictionary = ShipCalculatorScript.calculate_graph(hull, state.get("design"), Catalog.components, cfg, Catalog.shipbuilding, state.get("live_evaluation", {}))
	var fires: Array = []
	var comps: Dictionary = state.get("compartments", {}).get("compartments", {})
	for raw_id in state.get("compartments", {}).get("order", []):
		var cid := str(raw_id)
		if bool((comps.get(cid, {}) as Dictionary).get("fire_active", false)):
			fires.append(cid)
	var hangar_module_state := str((state.get("module_state", {}) as Dictionary).get("hangar", "intact"))
	var valve_snapshot: Dictionary = DamageControlSystemScript.valve_snapshot(state)
	var valve_cells: Dictionary = valve_snapshot.get("cells", {}) if valve_snapshot.get("cells", {}) is Dictionary else {}
	var valve_parts: Array[String] = []
	var valve_keys: Array[String] = []
	for raw_key in valve_cells.keys():
		valve_keys.append(str(raw_key))
	valve_keys.sort()
	for cell_key in valve_keys:
		var valve: Dictionary = valve_cells[cell_key]
		valve_parts.append("%s=%s%s" % [str(valve.get("label", cell_key)), str(valve.get("state", "open")), "/trunk" if bool(valve.get("shared", false)) else ""])
	var redundancy: Dictionary = valve_snapshot.get("redundancy", {}) if valve_snapshot.get("redundancy", {}) is Dictionary else {}
	return {
		"ok": initial_ok,
		"hangar_comp": fire_comp,
		"hangar_fire_lit": fire_lit,
		"engines_online": engine_count,
		"thrust": float(final_stats.get("thrust", 0.0)),
		"hull_hp": float(final_stats.get("hull_hp", 0.0)),
		"hull_max": float(final_stats.get("hull_hp", 0.0)),
		"valves": valve_snapshot,
		"valve_summary": "feed=%s trunks=%d valves=[%s]" % [
			str(redundancy.get("mode", "unknown")), int(redundancy.get("shared_trunk_count", 0)), ", ".join(valve_parts)],
		"redundancy_mode": str(redundancy.get("mode", "")),
		"fires": fires,
		"accounting_ok": accounting_ok,
		"hangar_module_state": hangar_module_state,
		"logs": log_lines
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _fuel_accounting_ok(fuel_state: Dictionary) -> bool:
	var total_lost := float(fuel_state.get("total_lost", 0.0))
	var retained := float(fuel_state.get("retained_in_compartments", 0.0))
	var outside := float(fuel_state.get("vented_outside", 0.0))
	var burned := float(fuel_state.get("burned_in_fire", 0.0))
	var purged := float(fuel_state.get("purged_in_branch", 0.0))
	var released := float(fuel_state.get("total_released", 0.0))
	return absf(total_lost - released) < 0.001 and total_lost + 0.001 >= retained + outside \
		and absf(total_lost - (retained + outside + burned + purged)) < 0.05

func _run_crew_case(profile: String, local_team: bool = false, local_crew_available: bool = false) -> Dictionary:
	var instance: Dictionary = Fixture.build_state(true)
	var state: Dictionary = instance.get("state", {})
	var cfg: Dictionary = instance.get("config", {})
	var dc_state: Dictionary = DamageControlSystemScript.get_dc_state(state)
	var teams: Dictionary = dc_state.get("teams", {})
	var team_count := teams.size()
	var module_count := (state.get("module_records", {}) as Dictionary).size()
	# Hold the available-team set constant: with the local crew committed
	# elsewhere, the damage-control team is the backup being compared.
	if not local_crew_available:
		for raw_team_id in teams.keys():
			if str(raw_team_id) != "m_dc":
				DamageControlSystemScript.set_team_available(state, str(raw_team_id), false)
	if teams.has("m_dc"):
		DamageControlSystemScript.set_team_profile(state, "m_dc", profile)
		if local_team:
			var hangar_comp := Fixture.hangar_compartment(state)
			(teams["m_dc"] as Dictionary)["home_zone"] = hangar_comp
	Fixture.scripted_hangar_incident(state, 1)
	var assigned_tick := -1
	var started_tick := -1
	var travel_seconds := 0.0
	var setup_seconds := 0.0
	var hops := 0
	for tick in range(2, 400):
		_step_state(state, cfg, tick, 1.0 / 60.0)
		var snapshot: Dictionary = DamageControlSystemScript.response_job_snapshot(state)
		for raw_job in snapshot.get("active_jobs", []):
			var job: Dictionary = raw_job
			if assigned_tick < 0 and int(job.get("assigned_tick", -1)) >= 0:
				assigned_tick = int(job.get("assigned_tick", -1))
				travel_seconds = float(job.get("travel_seconds", 0.0))
				setup_seconds = float(job.get("setup_seconds", 0.0))
				hops = int(job.get("hops", 0))
			started_tick = int(job.get("started_tick", -1))
		if assigned_tick >= 0 and started_tick >= 0:
			break
	return {
		"assigned_tick": assigned_tick,
		"started_tick": started_tick,
		"travel_seconds": travel_seconds,
		"setup_seconds": setup_seconds,
		"hops": hops,
		"team_count": team_count,
		"module_count": module_count
	}

func _run_repeat_signature() -> Dictionary:
	var instance: Dictionary = Fixture.build_state(false)
	var state: Dictionary = instance.get("state", {})
	var cfg: Dictionary = instance.get("config", {})
	Fixture.scripted_hangar_incident(state, 1)
	var events: Array = []
	for tick in range(2, 182):
		var step := _step_state(state, cfg, tick, 1.0 / 60.0)
		if step.get("events", []) is Array:
			events.append_array(step.get("events", []))
	return {
		"events": JSON.stringify(events),
		"engine_states": JSON.stringify(Fixture.engine_states(state)),
		"compartments": JSON.stringify(DamageControlSystemScript.compartment_snapshot(state)),
		"valves": JSON.stringify(DamageControlSystemScript.valve_snapshot(state)),
		"jobs": JSON.stringify(DamageControlSystemScript.response_job_snapshot(state)),
		"fuel": JSON.stringify(FuelSystemScript.get_snapshot(state))
	}

func _step_state(state: Dictionary, cfg: Dictionary, tick: int, delta: float) -> Dictionary:
	var events: Array = []
	var logs: Array = []
	PressureSystemScript.tick(state, delta, tick)
	FuelSystemScript.tick(state, delta, tick)
	var dc_tick: Dictionary = DamageControlSystemScript.tick(state, delta, tick)
	events.append_array(dc_tick.get("events", []))
	logs.append_array(dc_tick.get("log_lines", []))
	if not (dc_tick.get("damage_loads", []) as Array).is_empty():
		var fire_result: Dictionary = StructuralCombatScript.apply_fire_heat_loads(state, dc_tick.get("damage_loads", []), {"tick": tick})
		events.append_array(fire_result.get("events", []))
		logs.append_array(fire_result.get("log_lines", []))
	if not (dc_tick.get("valve_changes", []) as Array).is_empty():
		var live_update: Dictionary = StructuralCombatScript.refresh_live_state(state, {"tick": tick}, "isolated")
		events.append_array(live_update.get("system_events", []))
		logs.append_array(live_update.get("system_log_lines", []))
	return {"events": events, "log_lines": logs}

func _online_engine_count(state: Dictionary) -> int:
	var count := 0
	var module_states: Dictionary = state.get("module_states", {}) if state.get("module_states", {}) is Dictionary else {}
	for raw_id in ["engine_port", "engine_stbd"]:
		var live: Dictionary = module_states.get(str(raw_id), {}) if module_states.get(str(raw_id), {}) is Dictionary else {}
		if bool(live.get("online", true)):
			count += 1
	return count

func _run_overlay_check() -> void:
	RosterStore.configure_storage("res://.userdata/dc_test_designs.json", "res://.userdata/dc_test_fleets.json", "res://.userdata/dc_test_legacy.json", "res://.userdata/dc_test_session.json")
	GameState.save_path = "res://.userdata/dc_test_game_designs.json"
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var design = Fixture.build_design(true, Catalog.shipbuilding)
	var record: Dictionary = RosterStore.create_design_from_model(design, "Damage Control Overlay")
	var arena: Dictionary = RosterStore.get_arena("default_arena")
	var cfg: Dictionary = Fixture.combat_config()
	var battle_config := {
		"ok": true,
		"mode_size": 1,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Damage Control Overlay",
		"enemy_fleet_name": "Damage Control Overlay",
		"player_slots": [record],
		"enemy_slots": [record.duplicate(true)],
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"combat_overrides": {"damage_control_sim": cfg.get("damage_control_sim", {})}
	}
	main._show_battle_config(battle_config)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	if battle == null or battle._player_ships.is_empty():
		_check(false, "F3 overlay battle fixture spawns a player ship.")
		return
	get_tree().paused = true
	battle._finished = true
	var player = battle._player_ships[0]
	for enemy in battle._enemy_ships:
		if is_instance_valid(enemy):
			enemy.global_position = Vector3(400.0, 0.0, 400.0)
			enemy.set_roe_stance("hold_fire")
	Fixture.scripted_hangar_incident(player.structural_state, 1)
	battle._debug_enabled = true
	battle._debug_overlay.set_debug_enabled(true)
	battle._finished = false
	battle.advance_simulation(0.1)
	battle._debug_overlay.refresh()
	var f3_early: Dictionary = battle._debug_overlay.get_compartment_debug_state()
	battle.advance_simulation(1.2)
	battle._debug_overlay.refresh()
	var f3_late: Dictionary = battle._debug_overlay.get_compartment_debug_state()
	var hangar_comp := Fixture.hangar_compartment(player.structural_state)
	var ship_id: String = player._telemetry_id()
	var early_oxygen_map: Dictionary = ((f3_early.get("oxygen", {}) as Dictionary).get(ship_id, {}) as Dictionary) if (f3_early.get("oxygen", {}) as Dictionary).get(ship_id, {}) is Dictionary else {}
	var early_fuel_map: Dictionary = ((f3_early.get("released_fuel", {}) as Dictionary).get(ship_id, {}) as Dictionary) if (f3_early.get("released_fuel", {}) as Dictionary).get(ship_id, {}) is Dictionary else {}
	var early_has_oxygen := early_oxygen_map.has(hangar_comp)
	var early_has_fuel := early_fuel_map.has(hangar_comp) and float(early_fuel_map.get(hangar_comp, 0.0)) > 0.0
	var early_fire := ((f3_early.get("active_fires", {}) as Dictionary).get(ship_id, []) as Array).has(hangar_comp) if (f3_early.get("active_fires", {}) as Dictionary).get(ship_id, []) is Array else false
	var early_job := false
	for raw_key in (f3_early.get("response_jobs", {}) as Dictionary).keys():
		var job_info: Dictionary = (f3_early.get("response_jobs", {}) as Dictionary)[raw_key]
		if not (job_info.get("active_jobs", []) as Array).is_empty():
			early_job = true
	var valve_isolated := false
	var late_valves: Dictionary = ((f3_late.get("valves", {}) as Dictionary).get(ship_id, {}) as Dictionary) if (f3_late.get("valves", {}) as Dictionary).get(ship_id, {}) is Dictionary else {}
	for raw_cell in (late_valves.get("cells", {}) as Dictionary).values():
		if raw_cell is Dictionary and str((raw_cell as Dictionary).get("state", "")) == "isolated":
			valve_isolated = true
	var all_labels: Array = []
	all_labels.append_array(f3_early.get("labels", []))
	all_labels.append_array(f3_late.get("labels", []))
	var label_text := "\n".join(all_labels)
	var logs := "\n".join(battle.get_battle_log())
	_check(early_has_oxygen and early_has_fuel and early_fire and early_job and valve_isolated
		and label_text.contains("O2") and label_text.contains("FIRE") and label_text.contains("VALVE")
		and label_text.contains("FEEDS")
		and logs.contains("isolated") and (logs.contains("remain online") or logs.contains("engine feeds lost")),
		"F3 overlay exposes compartment oxygen, released fuel, active fire, valve state, response job, and feed redundancy, and logs causal isolation transitions.")
	get_tree().paused = false

func _run_design_time_check() -> void:
	RosterStore.configure_storage("res://.userdata/dc_design_designs.json", "res://.userdata/dc_design_fleets.json", "res://.userdata/dc_design_legacy.json", "res://.userdata/dc_design_session.json")
	GameState.save_path = "res://.userdata/dc_design_game_designs.json"
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard == null or not shipyard.has_method("open_design"):
		_check(false, "Shipyard opens for the design-time redundancy check.")
		return
	var shared_record: Dictionary = RosterStore.create_design_from_model(Fixture.build_design(false, Catalog.shipbuilding), "Shared Feed Design")
	shipyard.open_design(str(shared_record.get("id", "")))
	await get_tree().process_frame
	await get_tree().process_frame
	var editor = shipyard._editor
	var shared_label := ""
	if shipyard._stat_labels.has("fuel_feeds"):
		shared_label = str(shipyard._stat_labels["fuel_feeds"].text)
	var shared_report: Dictionary = editor.get_audit_report() if editor != null else {}
	var shared_findings := 0
	for raw_finding in shared_report.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == "shared_fuel_trunk":
			shared_findings += 1
	var independent_record: Dictionary = RosterStore.create_design_from_model(Fixture.build_design(true, Catalog.shipbuilding), "Independent Feed Design")
	shipyard.open_design(str(independent_record.get("id", "")))
	await get_tree().process_frame
	await get_tree().process_frame
	var independent_label := ""
	if shipyard._stat_labels.has("fuel_feeds"):
		independent_label = str(shipyard._stat_labels["fuel_feeds"].text)
	var independent_report: Dictionary = editor.get_audit_report() if editor != null else {}
	var independent_findings := 0
	for raw_finding in independent_report.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == "shared_fuel_trunk":
			independent_findings += 1
	_check(shared_label.contains("shared") and shared_findings >= 1
		and independent_label.contains("independent") and independent_findings == 0,
		"Design time reports feed redundancy in the shipyard stats and interior audit for shared and independent layouts.")
	main.queue_free()

func _open_windowed_demo() -> void:
	# Windowed mode: open the independent-route carrier fixture as a sandbox
	# battle with the feature enabled via combat_overrides and the incident
	# already running so F3 overlay readouts can be inspected live.
	var temp_designs := "res://.userdata/dc_demo_designs.json"
	var temp_fleets := "res://.userdata/dc_demo_fleets.json"
	var temp_legacy := "res://.userdata/dc_demo_legacy.json"
	var temp_session := "res://.userdata/dc_demo_session.json"
	RosterStore.configure_storage(temp_designs, temp_fleets, temp_legacy, temp_session)
	GameState.save_path = "res://.userdata/dc_demo_game_designs.json"
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	var design = Fixture.build_design(true, Catalog.shipbuilding)
	var record: Dictionary = RosterStore.create_design_from_model(design, "Damage Control Sandbox")
	var arena: Dictionary = RosterStore.get_arena("default_arena")
	var cfg: Dictionary = Fixture.combat_config()
	var battle_config := {
		"ok": true,
		"mode_size": 1,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Damage Control Sandbox",
		"enemy_fleet_name": "Damage Control Sandbox",
		"player_slots": [record],
		"enemy_slots": [record.duplicate(true)],
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"combat_overrides": {"damage_control_sim": cfg.get("damage_control_sim", {})}
	}
	main._show_battle_config(battle_config)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	if battle != null and battle._player_ships.size() > 0:
		var player = battle._player_ships[0]
		if battle._player_ships.size() > 1:
			battle._player_ships[1].queue_free()
		for enemy in battle._enemy_ships:
			if is_instance_valid(enemy):
				enemy.global_position = Vector3(400.0, 0.0, 400.0)
		Fixture.scripted_hangar_incident(player.structural_state, 1)
		battle._debug_enabled = true
		battle._debug_overlay.set_debug_enabled(true)
		print("Damage-control sandbox running. Press F3 to inspect compartment O2/fuel/fire, valve state, and response jobs.")
