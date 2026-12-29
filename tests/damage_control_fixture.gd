extends RefCounted

## Shared matched fixture for the damage-control simulation tests/demo.
## Layout: three adjacent pressure boxes (fuel bay / hangar / engineering).
## The only difference between shared and independent fixtures is the
## starboard fuel link path: it either crosses the hangar or uses a bypass spine.

const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")

static func combat_config_from(source: Dictionary) -> Dictionary:
	var cfg: Dictionary = source.duplicate(true)
	var dc: Dictionary = cfg.get("damage_control_sim", {}) if cfg.get("damage_control_sim", {}) is Dictionary else {}
	dc["enabled"] = true
	cfg["damage_control_sim"] = dc
	return cfg

static func combat_config() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/combat.json"))
	var base: Dictionary = parsed if parsed is Dictionary else {}
	return combat_config_from(base)

static func _box_records(prefix: String, cx: float, hx: float, hy: float, hz: float) -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	var panels: Array = []
	var top_a := {"id": prefix + "_top_a", "pos": [cx - hx, hy, 0.0]}
	var top_b := {"id": prefix + "_top_b", "pos": [cx + hx, hy, 0.0]}
	var bot_a := {"id": prefix + "_bot_a", "pos": [cx - hx, -hy, 0.0]}
	var bot_b := {"id": prefix + "_bot_b", "pos": [cx + hx, -hy, 0.0]}
	var sp_a := {"id": prefix + "_sp_a", "pos": [cx - hx, 0.0, hz]}
	var sp_b := {"id": prefix + "_sp_b", "pos": [cx + hx, 0.0, hz]}
	var sn_a := {"id": prefix + "_sn_a", "pos": [cx - hx, 0.0, -hz]}
	var sn_b := {"id": prefix + "_sn_b", "pos": [cx + hx, 0.0, -hz]}
	var bp_a := {"id": prefix + "_bp_a", "pos": [cx + hx, 0.0, -hz]}
	var bp_b := {"id": prefix + "_bp_b", "pos": [cx + hx, 0.0, hz]}
	var bs_a := {"id": prefix + "_bs_a", "pos": [cx - hx, 0.0, -hz]}
	var bs_b := {"id": prefix + "_bs_b", "pos": [cx - hx, 0.0, hz]}
	nodes.append_array([top_a, top_b, bot_a, bot_b, sp_a, sp_b, sn_a, sn_b, bp_a, bp_b, bs_a, bs_b])
	var defs: Array = [
		[top_a, top_b, "+y", 2.0 * hz], [bot_a, bot_b, "-y", 2.0 * hz],
		[sp_a, sp_b, "+z", 2.0 * hy], [sn_a, sn_b, "-z", 2.0 * hy],
		[bp_a, bp_b, "+x", 2.0 * hy], [bs_a, bs_b, "-x", 2.0 * hy]
	]
	var edge_index := 0
	var panel_index := 0
	for raw_def in defs:
		var entry: Array = raw_def
		var edge_id := "%s_e%d" % [prefix, edge_index]
		edge_index += 1
		edges.append({"id": edge_id, "a": str((entry[0] as Dictionary).id), "b": str((entry[1] as Dictionary).id), "material": "steel", "girder_type": "i_beam", "section_rating": 0.0})
		panels.append({"id": "%s_p%d" % [prefix, panel_index], "edge": edge_id, "face": str(entry[2]), "material": "steel", "thickness": 0.05, "span": float(entry[3]), "shell": true})
		panel_index += 1
	return {"nodes": nodes, "edges": edges, "panels": panels}

static func _graph(independent_route: bool, extra_coordinator: bool = false) -> Dictionary:
	var graph := {
		"version": 4,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [],
		"edges": [],
		"panels": [],
		"modules": [],
		"links": [],
		"fatigue": {}
	}
	for spec in [["a", -4.0, 2.0], ["b", 0.0, 2.0], ["c", 4.0, 2.0]]:
		var box := _box_records(str(spec[0]), float(spec[1]), float(spec[2]), 1.5, 1.5)
		(graph["nodes"] as Array).append_array(box["nodes"])
		(graph["edges"] as Array).append_array(box["edges"])
		(graph["panels"] as Array).append_array(box["panels"])
	var extra_nodes: Array = [
		{"id": "a_c", "pos": [-4.0, 0.0, 0.0]},
		{"id": "b_c", "pos": [0.0, 0.0, 0.0]},
		{"id": "b_aux", "pos": [0.0, 0.0, 1.0]},
		{"id": "c_reactor", "pos": [3.2, 0.0, 0.0]},
		{"id": "c_dc", "pos": [3.8, 0.0, 0.0]},
		{"id": "c_eng_port", "pos": [4.4, 0.0, 0.0]},
		{"id": "c_eng_stbd", "pos": [5.0, 0.0, 0.0]},
		{"id": "bypass_l", "pos": [-4.0, 3.0, 0.0]},
		{"id": "bypass_r", "pos": [4.0, 3.0, 0.0]}
	]
	(graph["nodes"] as Array).append_array(extra_nodes)
	var extra_edges: Array = [
		{"id": "x_center_a_b", "a": "a_c", "b": "b_c", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_center_b_r", "a": "b_c", "b": "c_reactor", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_aux", "a": "b_c", "b": "b_aux", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_p1", "a": "c_reactor", "b": "c_dc", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_p2", "a": "c_dc", "b": "c_eng_port", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_p3", "a": "c_eng_port", "b": "c_eng_stbd", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
		{"id": "x_bypass_a", "a": "a_c", "b": "bypass_l", "material": "steel", "girder_type": "truss_strut", "section_rating": 0.0},
		{"id": "x_bypass_mid", "a": "bypass_l", "b": "bypass_r", "material": "steel", "girder_type": "truss_strut", "section_rating": 0.0},
		{"id": "x_bypass_c", "a": "bypass_r", "b": "c_eng_stbd", "material": "steel", "girder_type": "truss_strut", "section_rating": 0.0}
	]
	(graph["edges"] as Array).append_array(extra_edges)
	(graph["modules"] as Array).append_array([
		{"id": "main_tank", "node": "a_c", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
		{"id": "hangar", "node": "b_c", "type": "crew_quarters", "normal": [0.0, 1.0, 0.0]},
		{"id": "hangar_tank", "node": "b_aux", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_reactor", "node": "c_reactor", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_dc", "node": "c_dc", "type": "damage_control", "normal": [0.0, 1.0, 0.0]},
		{"id": "engine_port", "node": "c_eng_port", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
		{"id": "engine_stbd", "node": "c_eng_stbd", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]}
	])
	if extra_coordinator:
		(graph["modules"] as Array).append({"id": "m_dc2", "node": "c_dc", "type": "damage_control", "normal": [0.0, -1.0, 0.0]})
	var stbd_fuel_path: Array = [[-4.0, 0.0, 0.0], [-4.0, 3.0, 0.0], [4.0, 3.0, 0.0], [5.0, 0.0, 0.0]] if independent_route else [[-4.0, 0.0, 0.0], [0.0, 0.0, 0.0], [5.0, 0.0, 0.0]]
	(graph["links"] as Array).append_array([
		{"id": "l_fuel_port", "from_part": "main_tank", "from_port": "fuel_out_port", "to_part": "engine_port", "to_port": "fuel_in", "resource_type": "fuel", "path": [[-4.0, 0.0, 0.0], [0.0, 0.0, 0.0], [4.4, 0.0, 0.0]], "manual": false},
		{"id": "l_fuel_stbd", "from_part": "main_tank", "from_port": "fuel_out_starboard", "to_part": "engine_stbd", "to_port": "fuel_in", "resource_type": "fuel", "path": stbd_fuel_path, "manual": false},
		{"id": "l_pwr_dc", "from_part": "m_reactor", "from_port": "power_out_port", "to_part": "m_dc", "to_port": "power_in", "resource_type": "power", "path": [[3.2, 0.0, 0.0], [3.5, 0.0, 0.0], [3.8, 0.0, 0.0]], "manual": false},
		{"id": "l_pwr_port", "from_part": "m_reactor", "from_port": "power_out_port", "to_part": "engine_port", "to_port": "power_in", "resource_type": "power", "path": [[3.2, 0.0, 0.0], [3.8, 0.0, 0.0], [4.4, 0.0, 0.0]], "manual": false},
		{"id": "l_pwr_stbd", "from_part": "m_reactor", "from_port": "power_out_starboard", "to_part": "engine_stbd", "to_port": "power_in", "resource_type": "power", "path": [[3.2, 0.0, 0.0], [4.4, 0.0, 0.0], [5.0, 0.0, 0.0]], "manual": false}
	])
	if extra_coordinator:
		(graph["links"] as Array).append({"id": "l_pwr_dc2", "from_part": "m_reactor", "from_port": "power_out_starboard", "to_part": "m_dc2", "to_port": "power_in", "resource_type": "power", "path": [[3.2, 0.0, 0.0], [3.5, 0.0, 0.0], [3.8, 0.0, 0.0]], "manual": false})
	return graph

static func build_design(independent_route: bool = false, shipbuilding: Dictionary = {}, extra_coordinator: bool = false):
	return ShipDesignScript.from_dict(_graph(independent_route, extra_coordinator), shipbuilding)

static func build_state_with(hull: Dictionary, components: Dictionary, shipbuilding: Dictionary, cfg: Dictionary, independent_route: bool = false, extra_coordinator: bool = false) -> Dictionary:
	var design = build_design(independent_route, shipbuilding, extra_coordinator)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, cfg, shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, cfg, hull, components)
	return {"design": design, "stats": stats, "state": state, "hull": hull, "config": cfg}

static func build_state(independent_route: bool = false, combat_cfg: Dictionary = {}) -> Dictionary:
	var cfg: Dictionary = combat_cfg if not combat_cfg.is_empty() else combat_config()
	var hull_doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/hulls.json"))
	var comp_doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/components.json"))
	var sb_doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/shipbuilding.json"))
	var hull: Dictionary = {}
	if hull_doc is Dictionary:
		for raw_hull in (hull_doc as Dictionary).get("hulls", []):
			if raw_hull is Dictionary and str((raw_hull as Dictionary).get("id", "")) == "bastion_frigate":
				hull = raw_hull
	var components: Dictionary = {}
	if comp_doc is Dictionary:
		for raw_comp in (comp_doc as Dictionary).get("components", []):
			if raw_comp is Dictionary:
				components[str((raw_comp as Dictionary).get("id", ""))] = raw_comp
	var shipbuilding: Dictionary = sb_doc if sb_doc is Dictionary else {}
	return build_state_with(hull, components, shipbuilding, cfg, independent_route)

static func compartment_for_module(state: Dictionary, module_id: String) -> String:
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var metric: Dictionary = module_metrics.get(module_id, {}) if module_metrics.get(module_id, {}) is Dictionary else {}
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	return CompartmentSystemScript.compartment_at_point(state, center)

static func hangar_compartment(state: Dictionary) -> String:
	return compartment_for_module(state, "hangar")

static func scripted_hangar_incident(state: Dictionary, tick: int = 0) -> Dictionary:
	var result: Dictionary = FuelSystemScript.on_module_state_changed(
		state, "hangar_tank", "intact", "destroyed",
		{"cause": "weapon_impact", "tick": tick, "ignition_event": true}
	)
	return result

static func engine_states(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var module_states: Dictionary = state.get("module_states", {}) if state.get("module_states", {}) is Dictionary else {}
	for raw_id in ["engine_port", "engine_stbd"]:
		var id := str(raw_id)
		var live: Dictionary = module_states.get(id, {}) if module_states.get(id, {}) is Dictionary else {}
		out[id] = {
			"online": bool(live.get("online", true)),
			"fuel": live.get("fuel", null),
			"power": bool(live.get("power", true))
		}
	return out
