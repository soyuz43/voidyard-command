extends Node

## Scripted focus-fire scenario.
##
## Part 1 spawns a stock capital ship in the real battle screen and applies
## sustained fire from ONE real heavy weapon along a single aim line, so the
## structural constants in data/combat.json can be tuned against measured
## numbers instead of guesses.
##
## Part 2 compares a single-hull and a double-hull build of equal panel mass and
## reports how much fire it takes to reach the girder behind the plating.
##
## Run headless:
##   Godot_..._console.exe --headless --path . res://tests/focus_fire_probe.tscn

const MainScene = preload("res://scenes/main.tscn")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")

const HEAVY_WEAPON_ID := "rail_cannon"
const CAPITAL_HULL_ID := "leviathan_destroyer"
const MAX_SECONDS := 90.0

var _main = null

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.save_path = "res://.userdata/focus_fire_designs.json"
	_main = MainScene.instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	print("FOCUS-FIRE PROBE  weapon=%s  hull=%s" % [HEAVY_WEAPON_ID, CAPITAL_HULL_ID])
	for keel_material in ["steel", "aluminum"]:
		await _run_scenario(CAPITAL_HULL_ID, keel_material)
	_run_hull_layer_comparison()
	await _run_stock_2v2_timings()
	get_tree().quit()

func _run_scenario(hull_id: String, keel_material: String) -> void:
	var design: ShipDesign = Catalog.make_default_design(hull_id)
	if keel_material != "steel":
		design = _retint_keel(design, keel_material)
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	_main._show_battle(design)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = _main._current_screen
	if not get_tree().paused:
		battle._toggle_pause()

	var target: ShipController = battle._player_ships[0]
	for other in [battle._player_ships[1], battle._enemy_ships[0], battle._enemy_ships[1]]:
		other.global_position = Vector3(400.0, 0.0, 400.0)
		other.max_speed = 0.0
		other.sensor_range = 0.0
		other.set_roe_stance("hold_fire")
	target.global_position = Vector3.ZERO
	target.rotation.y = 0.0
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")

	var component: Dictionary = Catalog.get_component(HEAVY_WEAPON_ID)
	var damage := float(component.get("damage", 0.0))
	var fire_rate := float(component.get("fire_rate", 0.0))
	var accuracy := float(component.get("accuracy", 0.0))
	var profile: Dictionary = target._damage_profile_from_spec(_weapon_spec(component))
	var geometry: Dictionary = (target.combat_config.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	# One aim line only: a broadside shot at the upper rail's mid-ship station,
	# which is the automatic aim band the first mount uses in real play.
	var aim_height := height * float((geometry.get("aim_height_fractions", [0.45]) as Array)[0])
	var aim_station_z := -0.5
	var aim_point := target.global_position + Vector3(0.0, aim_height, aim_station_z)
	var muzzle := target.global_position + Vector3(40.0, aim_height, aim_station_z)
	var direction := Vector3(-1.0, 0.0, 0.0)

	print("\n=== SUSTAINED FOCUS FIRE: %s, keel %s, %s ===" % [hull_id, keel_material, str(component.get("name", HEAVY_WEAPON_ID))])
	print("  damage/hit=%.1f fire_rate=%.2f/s accuracy=%.2f nominal_dps=%.1f aim_height=%.2f aim_station_z=%.2f arc=%s" % [
		damage, fire_rate, accuracy, damage * fire_rate, aim_height,
		aim_station_z,
		target.defense.arc_id_for_impact(direction, target.global_transform.basis)])

	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var cycle := 1.0 / maxf(fire_rate, 0.001)
	var dt := 1.0 / 60.0
	var elapsed := 0.0
	var next_shot := 0.0
	var shots := 0
	var hits := 0
	while elapsed < MAX_SECONDS and target.alive:
		battle.advance_simulation(dt)
		if elapsed >= next_shot:
			next_shot += cycle
			shots += 1
			if rng.randf() <= accuracy:
				hits += 1
				target.apply_damage(damage, aim_point, direction, str(component.get("damage_type", "kinetic")), profile, null, muzzle)
		elapsed += dt

	if target.alive:
		_module_fuel_probe(target)
	print("  shots_fired=%d hits=%d simulated=%.1fs target_alive=%s hull=%.0f/%.0f" % [
		shots, hits, elapsed, str(target.alive), target.hull_hp, target.hull_max])
	print("  first severed girder: %s" % _describe_first_sever(battle, target))
	print("  battle log:")
	for line in battle.get_battle_log():
		print("    %s" % str(line))
	var fx_counters: Dictionary = battle.get_impact_fx_counters()
	print("  impact_fx: spawned=%d despawned=%d peak_live=%d evictions=%d live=%d by_kind=%s" % [
		int(fx_counters.get("spawned", 0)), int(fx_counters.get("despawned", 0)),
		int(fx_counters.get("peak_live", 0)), int(fx_counters.get("evictions", 0)),
		int(fx_counters.get("live", 0)), str(fx_counters.get("by_kind", {}))])
	print(battle.telemetry.format_report())
	var target_record: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var cascade_durations: Dictionary = target_record.get("module_offline_duration", {})
	print("  live systems: time_to_first_offline=%.2fs offline_count=%d durations=%s reroutes=%d/%d" % [
		float(target_record.get("time_to_first_offline", -1.0)),
		int(target_record.get("offline_count", 0)),
		str(cascade_durations),
		int(target_record.get("reroute_attempts", 0)),
		int(target_record.get("reroute_successes", 0))])
	print("  pressure: compartments_breached=%d explosive_count=%d time_to_first_decompression=%s peak_vent_rate=%.1f gas_vented=%.1f loads=%d" % [
		int(target_record.get("compartments_breached", 0)),
		int(target_record.get("explosive_count", 0)),
		("%.2fs" % float(target_record.get("time_to_first_decompression", 0.0))) if float(target_record.get("time_to_first_decompression", -1.0)) >= 0.0 else "never",
		float(target_record.get("peak_vent_rate", 0.0)),
		float(target_record.get("gas_vented", 0.0)),
		int(target_record.get("pressure_load_count", 0))])
	var module_kills: Dictionary = target_record.get("module_kills_by_category", {}) if target_record.get("module_kills_by_category", {}) is Dictionary else {}
	var module_states: Dictionary = target.structural_state.get("module_state", {}) if target.structural_state.get("module_state", {}) is Dictionary else {}
	var damaged_modules := 0
	for raw_module_id in module_states.keys():
		if str(module_states[raw_module_id]) != "intact":
			damaged_modules += 1
	print("  modules: kills_by_category=%s first_module_kill=%s damaged_modules=%d tanks=%s" % [
		str(module_kills),
		("%.2fs" % float(target_record.get("time_to_first_module_kill", 0.0))) if float(target_record.get("time_to_first_module_kill", -1.0)) >= 0.0 else "never",
		damaged_modules, str(target.structural_state.get("fuel_state", {}).get("tanks", {}))])
	print("  fuel: vented=%.2f lost=%.2f link_ruptures=%d reroutes_after_rupture=%d" % [
		float(target_record.get("fuel_vented", 0.0)), float(target_record.get("fuel_lost", 0.0)),
		int(target_record.get("link_ruptures", 0)), int(target_record.get("reroutes_after_rupture", 0))])
	_run_keel_module_fuel_probe(hull_id, keel_material)

func _module_fuel_probe(target: ShipController) -> void:
	var state: Dictionary = target.structural_state
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var chosen_id := ""
	var ids: Array[String] = []
	for raw_id in module_metrics.keys():
		ids.append(str(raw_id))
	ids.sort()
	for wanted_category in ["fuel_tank", "weapon", "shield", "utility"]:
		for module_id in ids:
			var record: Dictionary = state.get("module_records", {}).get(module_id, {})
			var comp: Dictionary = Catalog.components.get(str(record.get("type", "")), {})
			if str(comp.get("category", "")) == wanted_category:
				chosen_id = module_id
				break
		if not chosen_id.is_empty():
			break
	if chosen_id.is_empty():
		return
	var metric: Dictionary = module_metrics.get(chosen_id, {})
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var normal: Vector3 = metric.get("normal", Vector3.UP)
	if normal.length_squared() <= 0.000001:
		normal = Vector3.UP
	normal = normal.normalized()
	var local_origin := center + normal * 5.0
	var world_origin := target.to_global(local_origin)
	var world_point := target.to_global(center)
	var world_direction := (target.global_transform.basis * (-normal)).normalized()
	var profile := {
		"shield_penetration": 1.0,
		"armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Module/Fuel Probe",
		"weapon_id": "module_fuel_probe"
	}
	if target.defense != null:
		target.defense.clear_shields()
		target._refresh_defense_mirror()
	var result: Dictionary = {}
	target._resolve_structural_impact(999.0, world_point, world_direction, "kinetic", profile, null, world_origin, result, 999.0)

func _run_keel_module_fuel_probe(hull_id: String, keel_material: String) -> void:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	var graph := {
		"version": 4,
		"hull_class": hull_id,
		"grid_unit": 0.5,
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]},
			{"id": "n2", "pos": [2.0, 0.0, 2.0]},
			{"id": "n3", "pos": [0.0, 0.0, 2.0]}
		],
		"edges": [
			{"id": "e000", "a": "core", "b": "n1", "material": keel_material, "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e001", "a": "n1", "b": "n2", "material": keel_material, "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e002", "a": "n2", "b": "n3", "material": keel_material, "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e003", "a": "n3", "b": "core", "material": keel_material, "girder_type": "keel_beam", "section_rating": 0.0}
		],
		"panels": [],
		"modules": [
			{"id": "m_reactor", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_engine", "node": "n1", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_tank", "node": "n3", "type": "fuel_tank_large", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_weapon", "node": "n2", "type": "rail_cannon", "normal": [1.0, 0.0, 0.0]}
		],
		"fatigue": {}
	}
	var design = ShipDesignScript.from_dict(graph, Catalog.shipbuilding)
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, Catalog.components, Catalog.get_combat_config(), Catalog.shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), Catalog.shipbuilding, Catalog.get_combat_config(), hull, Catalog.components)
	var weapon_base := float(state.get("module_base_integrity", {}).get("m_weapon", 0.0))
	var weapon_result: Dictionary = StructuralCombatScript.apply_module_damage(state, "m_weapon", weapon_base * 2.0, {"tick": 1, "cause": "weapon_impact"})
	var kill_events: Array = []
	for raw_event in weapon_result.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_destroyed":
			kill_events.append(str((raw_event as Dictionary).get("module_id", "")))
	var tank_base := float(state.get("module_base_integrity", {}).get("m_tank", 0.0))
	StructuralCombatScript.apply_module_damage(state, "m_tank", tank_base * 0.45, {"tick": 2, "cause": "weapon_impact"})
	for step in range(1200):
		FuelSystemScript.tick(state, 1.0 / 60.0, 3 + step)
	var fuel_snapshot: Dictionary = FuelSystemScript.get_snapshot(state)
	print("  module/fuel probe: keel=%s module_kills=%s fuel_vented=%.2f fuel_lost=%.2f" % [
		keel_material, str(kill_events), float(fuel_snapshot.get("total_vented", 0.0)),
		float(fuel_snapshot.get("total_lost", 0.0))])

func _run_stock_2v2_timings() -> void:
	print("\n=== STOCK 2v2 TRIALS (same-class, deterministic fixed ticks) ===")
	for hull_id in ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer"]:
		var record: Dictionary = RosterStore.get_stock_design_for_hull(hull_id)
		if record.is_empty():
			print("  %s: missing stock design" % hull_id)
			continue
		var arena_id: String = RosterStore.get_default_arena_id()
		var config := {
			"ok": true,
			"mode_size": 2,
			"arena_id": arena_id,
			"arena": RosterStore.get_arena(arena_id),
			"player_fleet_id": "",
			"player_fleet_name": "Stock %s Line" % hull_id,
			"enemy_fleet_id": "",
			"enemy_fleet_name": "Stock %s Line" % hull_id,
			"player_slots": [record.duplicate(true), record.duplicate(true)],
			"enemy_slots": [record.duplicate(true), record.duplicate(true)],
			"player_summary": {},
			"enemy_summary": {}
		}
		_main._show_battle_config(config)
		get_tree().paused = true
		await get_tree().process_frame
		await get_tree().process_frame
		var battle = _main._current_screen
		if battle == null or not battle.has_method("advance_simulation"):
			print("  %s: battle fixture unavailable" % hull_id)
			continue
		var ticks := 0
		var max_ticks := 400 * 60
		while not battle._finished and ticks < max_ticks:
			battle.advance_simulation(1.0 / 60.0)
			ticks += 1
		var report: Dictionary = battle.telemetry.report()
		var pressure_summary: Dictionary = report.get("pressure", {}) if report.get("pressure", {}) is Dictionary else {}
		var module_summary: Dictionary = report.get("modules", {}) if report.get("modules", {}) is Dictionary else {}
		var fuel_summary: Dictionary = report.get("fuel", {}) if report.get("fuel", {}) is Dictionary else {}
		print("  %-18s resolved=%s time=%.2fs title=%s explosive=%d first_decompression=%s breached=%d peak_vent_rate=%.1f gas_vented=%.1f module_kills=%s fuel_vented=%.2f link_ruptures=%d reroutes_after_rupture=%d" % [
			hull_id, str(battle._finished), float(ticks) / 60.0, str(battle._result_title.text),
			int(pressure_summary.get("explosive_count", 0)),
			("%.2fs" % float(pressure_summary.get("time_to_first_decompression", 0.0))) if float(pressure_summary.get("time_to_first_decompression", -1.0)) >= 0.0 else "never",
			int(pressure_summary.get("compartments_breached", 0)),
			float(pressure_summary.get("peak_vent_rate", 0.0)),
			float(pressure_summary.get("gas_vented", 0.0)),
			str(module_summary.get("kills_by_category", {})),
			float(fuel_summary.get("vented", 0.0)),
			int(fuel_summary.get("link_ruptures", 0)),
			int(fuel_summary.get("reroutes_after_rupture", 0))])
		battle._on_back_pressed()
		await get_tree().process_frame

func _describe_first_sever(battle, target: ShipController) -> String:
	var record: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var severed: Array = record.get("severed_edges", [])
	if severed.is_empty():
		return "none"
	var first_id := str(severed[0])
	var metrics: Dictionary = target.structural_state.get("edge_metrics", {})
	var metric: Dictionary = metrics.get(first_id, {})
	var record_edge: Dictionary = {}
	for raw_entry in record.get("severed_edge_details", []):
		if str((raw_entry as Dictionary).get("edge_id", "")) == first_id:
			record_edge = raw_entry
	return "%s %s/%s at %s" % [
		first_id, str(record_edge.get("material", "?")), str(record_edge.get("girder_type", "?")),
		str((metric.get("center", Vector3.ZERO) as Vector3).snapped(Vector3.ONE * 0.01))]

func _weapon_spec(component: Dictionary) -> Dictionary:
	var damage_types: Dictionary = Catalog.get_combat_config().get("damage_types", {})
	var definition: Dictionary = damage_types.get(str(component.get("damage_type", "kinetic")), {})
	return {
		"name": str(component.get("name", "")),
		"component_id": str(component.get("id", "")),
		"shield_penetration": clampf(float(definition.get("shield_penetration", 0.0)) + float(component.get("shield_penetration_bonus", 0.0)), 0.0, 0.95),
		"armor_penetration": maxf(0.0, float(definition.get("armor_penetration", 0.0)) + float(component.get("armor_penetration_bonus", 0.0))),
		"shield_damage_multiplier": float(definition.get("shield_damage_multiplier", 1.0)),
		"armor_damage_multiplier": float(definition.get("armor_damage_multiplier", 1.0))
	}

## Rebuilds the stock frame with a different keel material. The section rating
## is baked into each edge when the frame is generated, so it has to be
## recomputed or the girder keeps the old material's strength.
func _retint_keel(design: ShipDesign, material_id: String) -> ShipDesign:
	var copy: ShipDesign = design.duplicate_design()
	var data: Dictionary = MaterialLibraryScript.load_config(Catalog.shipbuilding)
	for raw_edge in copy.edges:
		var edge: Dictionary = raw_edge
		if str(edge.get("girder_type", "")) != "keel_beam":
			continue
		edge["material"] = material_id
		var effective: Dictionary = MaterialLibraryScript.effective_girder("keel_beam", material_id, data)
		edge["section_rating"] = float(effective.get("strength_rating", 0.0))
	return copy

## Equal-panel-mass comparison on a controlled fixture: one 0.2 plate over a
## single girder against two 0.1 plates separated by a 2.0 void (outer frame +
## inner frame). Reports how much fire reaches the inner girder behind them.
func _run_hull_layer_comparison() -> void:
	var hull: Dictionary = Catalog.get_hull(CAPITAL_HULL_ID)
	var combat: Dictionary = Catalog.get_combat_config()
	var component: Dictionary = Catalog.get_component(HEAVY_WEAPON_ID)
	var spec := _weapon_spec(component)
	var damage := float(component.get("damage", 0.0))
	var shots := 12
	print("\n=== HULL LAYER COMPARISON (equal panel mass, %d x %.0f damage, AP %.0f broadside) ===" % [shots, damage, float(spec.get("armor_penetration", 0.0))])
	for variant in ["single_hull", "double_hull"]:
		var design: ShipDesign = _build_layer_variant(hull, variant)
		var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, Catalog.components, combat, Catalog.shipbuilding)
		var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), Catalog.shipbuilding, combat, hull, Catalog.components)
		var target_id := "e000" if variant == "single_hull" else "e002"
		var outer_id := "e000"
		var total_target_damage := 0.0
		var first_damage_shot := -1
		var first_sever_shot := -1
		var outer_sever_shot := -1
		var panels_destroyed_at_first_damage := -1
		for shot in range(shots):
			var result: Dictionary = StructuralCombatScript.resolve_ray_damage(
				state, Vector3(30.0, 0.0, -2.0), Vector3(-1.0, 0.0, 0.0), 60.0, damage, spec,
				{"weapon": str(component.get("name", "")), "weapon_id": HEAVY_WEAPON_ID, "impact_arc": "starboard"})
			var applied := _edge_applied_damage(result, target_id)
			total_target_damage += applied
			if applied > 0.0 and first_damage_shot < 0:
				first_damage_shot = shot + 1
				panels_destroyed_at_first_damage = _destroyed_panel_count(state)
			if first_sever_shot < 0 and bool(state.edge_severed.get(target_id, false)):
				first_sever_shot = shot + 1
			if outer_sever_shot < 0 and bool(state.edge_severed.get(outer_id, false)):
				outer_sever_shot = shot + 1
		var target_remaining := float(StructuralCombatScript.get_edge_current_integrity(state, target_id))
		var target_base := float(StructuralCombatScript.get_edge_base_integrity(state, target_id))
		print("  %-12s panel_mass=%.1f target=%s first_inner_girder_damage_shot=%s inner_girder_sever_shot=%s outer_girder_sever_shot=%s inner_damage_after_%d_shots=%.1f inner_integrity=%.1f/%.1f" % [
			variant, float(stats.get("panel_mass", 0.0)), target_id,
			str(first_damage_shot) if first_damage_shot > 0 else "never",
			str(first_sever_shot) if first_sever_shot > 0 else "never",
			str(outer_sever_shot) if outer_sever_shot > 0 else "never",
			shots, total_target_damage, target_remaining, target_base])
		if variant == "double_hull":
			print("    panels_destroyed_when_inner_girder_first_damaged=%d" % panels_destroyed_at_first_damage)

func _edge_applied_damage(result: Dictionary, edge_id: String) -> float:
	var applied := 0.0
	for raw_hit in result.get("edges_hit", []):
		var hit: Dictionary = raw_hit
		if str(hit.get("id", "")) == edge_id:
			applied += float(hit.get("damage_applied", 0.0))
	return applied

func _destroyed_panel_count(state: Dictionary) -> int:
	var count := 0
	for raw_id in (state.get("panel_state", {}) as Dictionary).keys():
		if str(state["panel_state"][raw_id]) == "destroyed":
			count += 1
	return count

func _build_layer_variant(_hull: Dictionary, variant: String) -> ShipDesign:
	var spaced := variant == "double_hull"
	var nodes: Array = [
		{"id": "e000_a", "pos": [0.0, 0.0, 0.0]},
		{"id": "e000_b", "pos": [4.0, 0.0, 0.0]}
	]
	var edges: Array = [
		{"id": "e000", "a": "e000_a", "b": "e000_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0}
	]
	var panels: Array = []
	if spaced:
		nodes.append({"id": "e001_a", "pos": [0.0, 0.0, -2.0]})
		nodes.append({"id": "e001_b", "pos": [4.0, 0.0, -2.0]})
		edges.append({"id": "e001", "a": "e000_a", "b": "e001_a", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		edges.append({"id": "e002", "a": "e001_a", "b": "e001_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		edges.append({"id": "e003", "a": "e000_b", "b": "e001_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		panels.append({"id": "p_outer", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.1})
		panels.append({"id": "p_inner", "edge": "e002", "face": "+z", "material": "steel", "thickness": 0.1})
	else:
		panels.append({"id": "p000", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.2})
	var graph := {
		"version": 2,
		"hull_class": CAPITAL_HULL_ID,
		"grid_unit": 0.5,
		"nodes": nodes,
		"edges": edges,
		"panels": panels,
		"modules": [],
		"fatigue": {}
	}
	return ShipDesign.from_dict(graph, Catalog.shipbuilding)

func _array_to_vector(raw) -> Vector3:
	if raw is Array and (raw as Array).size() >= 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return Vector3.ZERO
