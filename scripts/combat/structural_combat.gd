class_name StructuralCombat
extends RefCounted

const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")

const EPSILON := 0.000001
const PANEL_INTACT := "intact"
const PANEL_BREACHED := "breached"
const PANEL_DESTROYED := "destroyed"
const MODULE_INTACT := "intact"
const MODULE_BREACHED := "breached"
const MODULE_DESTROYED := "destroyed"

static func initialize_state(
		design,
		load_result: Dictionary,
		shipbuilding_config: Dictionary,
		combat_config: Dictionary,
		hull: Dictionary,
		components: Dictionary,
		compiled_geometry: Dictionary = {}
	) -> Dictionary:
	var data: Dictionary = MaterialLibraryScript.load_config(shipbuilding_config)
	var structural_config: Dictionary = combat_config.get("structural", {})
	var integrity_config: Dictionary = structural_config.get("integrity", {})
	var overstressed: Dictionary = {}
	for raw_edge_id in load_result.get("overstressed_edges", []):
		overstressed[str(raw_edge_id)] = true
	var active_node_ids: Dictionary = {}
	var active_edge_ids: Dictionary = {}
	var active_panel_ids: Dictionary = {}
	var edge_records: Dictionary = {}
	var panel_records: Dictionary = {}
	var node_records: Dictionary = {}
	var module_records: Dictionary = {}
	var module_base_integrity: Dictionary = {}
	var module_integrity: Dictionary = {}
	var module_state: Dictionary = {}
	var module_last_damage: Dictionary = {}
	var edge_base_unmodified: Dictionary = {}
	var edge_base_integrity: Dictionary = {}
	var edge_overstress: Dictionary = {}
	var edge_damage: Dictionary = {}
	var edge_severed: Dictionary = {}
	var edge_last_damage: Dictionary = {}
	var panel_base_integrity: Dictionary = {}
	var panel_integrity: Dictionary = {}
	var panel_state: Dictionary = {}
	var panel_last_damage: Dictionary = {}
	if design != null:
		for raw_node in design.nodes:
			if raw_node is Dictionary:
				var node: Dictionary = raw_node
				var node_id := str(node.get("id", ""))
				if node_id.is_empty():
					continue
				active_node_ids[node_id] = true
				node_records[node_id] = node.duplicate(true)
		for raw_edge in design.edges:
			if not (raw_edge is Dictionary):
				continue
			var edge: Dictionary = raw_edge
			var edge_id := str(edge.get("id", ""))
			if edge_id.is_empty():
				continue
			active_edge_ids[edge_id] = true
			edge_records[edge_id] = edge.duplicate(true)
			var raw_base := _raw_edge_base(edge, data, integrity_config)
			var multiplier := 1.0
			if overstressed.has(edge_id):
				multiplier = float(integrity_config.get("overstress_multiplier", 1.0))
			edge_base_unmodified[edge_id] = raw_base
			edge_overstress[edge_id] = multiplier
			edge_base_integrity[edge_id] = raw_base * multiplier
			edge_damage[edge_id] = 0.0
			edge_severed[edge_id] = false
		for raw_panel in design.panels:
			if raw_panel is Dictionary:
				var panel: Dictionary = raw_panel
				var panel_id := str(panel.get("id", ""))
				if panel_id.is_empty():
					continue
				active_panel_ids[panel_id] = true
				panel_records[panel_id] = panel.duplicate(true)
				panel_state[panel_id] = PANEL_INTACT
		for raw_module in design.modules:
			if raw_module is Dictionary:
				var module: Dictionary = raw_module
				var module_id := str(module.get("id", ""))
				if not module_id.is_empty():
					module_records[module_id] = module.duplicate(true)
					module_state[module_id] = MODULE_INTACT
	var metrics: Dictionary = compiled_geometry if not compiled_geometry.is_empty() else StructuralGeometryScript.build_metrics(design, data, combat_config, components)
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	var module_metrics: Dictionary = metrics.get("module_metrics", {})
	var module_integrity_cfg: Dictionary = integrity_config.get("module_integrity", {}) if integrity_config.get("module_integrity", {}) is Dictionary else {}
	for module_id in _sorted_keys(module_metrics):
		var module_metric: Dictionary = module_metrics[module_id]
		var module_record: Dictionary = module_records.get(module_id, {})
		var base := _raw_module_integrity(module_record, module_metrics.get(module_id, {}), components, module_integrity_cfg)
		module_base_integrity[module_id] = base
		module_integrity[module_id] = base
	var panel_per_mass := maxf(float(integrity_config.get("panel_integrity_per_mass", 0.0)), 0.0)
	var minimum_panel := maxf(float(integrity_config.get("minimum_panel_integrity", 0.0)), 0.0)
	for panel_id in _sorted_keys(panel_metrics):
		var metric: Dictionary = panel_metrics[panel_id]
		var base := maxf(float(metric.get("mass", 0.0)) * panel_per_mass, minimum_panel)
		panel_base_integrity[panel_id] = base
		panel_integrity[panel_id] = base
	var core_id := MaterialLibraryScript.get_core_node_id(data)
	if not active_node_ids.has(core_id) and not active_node_ids.is_empty():
		var first_nodes := _sorted_keys(active_node_ids)
		core_id = first_nodes[0]
	var link_records: Array[Dictionary] = []
	if design != null:
		var raw_design_links = design.get("links")
		if raw_design_links is Array:
			for raw_link in raw_design_links:
				if raw_link is Dictionary:
					link_records.append((raw_link as Dictionary).duplicate(true))
	link_records.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	var initial_live: Dictionary = {}
	if design != null and _systems_enabled_from_config(combat_config):
		initial_live = ResourceNetworkScript.evaluate_live(design, link_records, components, data)
	var initial_state := {
		"design": design,
		"hull": hull,
		"components": components,
		"shipbuilding_config": shipbuilding_config,
		"combat_config": combat_config,
		"structural_config": structural_config,
		"load_result": load_result,
		"core_id": core_id,
		"active_node_ids": active_node_ids,
		"active_edge_ids": active_edge_ids,
		"active_panel_ids": active_panel_ids,
		"node_records": node_records,
		"edge_records": edge_records,
		"panel_records": panel_records,
		"module_records": module_records,
		"edge_metrics": metrics.get("edge_metrics", {}),
		"panel_metrics": panel_metrics,
		"module_metrics": module_metrics,
		"module_base_integrity": module_base_integrity,
		"module_integrity": module_integrity,
		"module_state": module_state,
		"module_last_damage": module_last_damage,
		"edge_base_unmodified": edge_base_unmodified,
		"edge_base_integrity": edge_base_integrity,
		"edge_overstress": edge_overstress,
		"edge_damage": edge_damage,
		"edge_severed": edge_severed,
		"edge_last_damage": edge_last_damage,
		"panel_base_integrity": panel_base_integrity,
		"panel_integrity": panel_integrity,
		"panel_state": panel_state,
		"panel_last_damage": panel_last_damage,
		"link_records": link_records,
		"live_evaluation": initial_live,
		"module_states": (initial_live.get("module_states", {}) as Dictionary).duplicate(true) if initial_live.get("module_states", {}) is Dictionary else {},
		"link_states": (initial_live.get("link_states", {}) as Dictionary).duplicate(true) if initial_live.get("link_states", {}) is Dictionary else {},
		"pending_severed": [],
		"last_islands": [],
		"event_sequence": 0,
		"next_section_serial": 0,
		"compartments": {},
		"pressure_dirty": false,
		"fuel_state": {},
		"ruptured_link_ids": {}
	}
	initial_state["compartments"] = CompartmentSystemScript.derive(initial_state, {})
	initial_state["fuel_state"] = FuelSystemScript.initialize_state(initial_state)
	DamageControlSystemScript.initialize_state(initial_state)
	return initial_state

static func _raw_edge_base(edge: Dictionary, data: Dictionary, integrity_config: Dictionary) -> float:
	var material := str(edge.get("material", ""))
	var girder_type := str(edge.get("girder_type", ""))
	var effective := MaterialLibraryScript.effective_girder(girder_type, material, data)
	var rating := float(edge.get("section_rating", 0.0))
	if rating <= 0.0:
		rating = float(effective.get("strength_rating", 0.0))
	var per_strength := maxf(float(integrity_config.get("per_strength_point", 0.0)), 0.0)
	var girder_multipliers: Dictionary = integrity_config.get("girder_multipliers", {})
	var material_multipliers: Dictionary = integrity_config.get("material_multipliers", {})
	var girder_multiplier := float(girder_multipliers.get(girder_type, 1.0))
	var material_multiplier := float(material_multipliers.get(material, 1.0))
	return maxf(rating, 0.0) * per_strength * girder_multiplier * material_multiplier

static func _raw_module_integrity(module_record: Dictionary, module_metric: Dictionary, components: Dictionary, config: Dictionary) -> float:
	var component_id := str(module_record.get("type", module_metric.get("type", "")))
	var component: Dictionary = components.get(component_id, {}) if components.get(component_id, {}) is Dictionary else {}
	var category := str(component.get("category", module_metric.get("category", "")))
	var mass := maxf(float(component.get("mass", 0.0)), 0.0)
	var per_mass := maxf(float(config.get("per_mass_point", 1.0)), 0.0)
	var multipliers: Dictionary = config.get("category_multipliers", {}) if config.get("category_multipliers", {}) is Dictionary else {}
	var category_multiplier := float(multipliers.get(category, multipliers.get("default", 1.0)))
	var module_multiplier := maxf(float(component.get("integrity_multiplier", 1.0)), 0.0)
	var minimum := maxf(float(config.get("minimum_module_integrity", 1.0)), 0.0)
	return maxf(mass * per_mass * category_multiplier * module_multiplier, minimum)

static func get_module_integrity_ratio(state: Dictionary, module_id: String) -> float:
	var base := float(state.get("module_base_integrity", {}).get(module_id, 0.0))
	if base <= EPSILON:
		return 0.0
	return clampf(float(state.get("module_integrity", {}).get(module_id, 0.0)) / base, 0.0, 1.0)

static func get_module_current_integrity(state: Dictionary, module_id: String) -> float:
	return maxf(float(state.get("module_integrity", {}).get(module_id, 0.0)), 0.0)

static func apply_module_damage(state: Dictionary, module_id: String, amount: float, context: Dictionary = {}) -> Dictionary:
	if state.is_empty() or amount <= 0.0 or not (state.get("module_metrics", {}) as Dictionary).has(module_id):
		return {}
	if str(state.get("module_state", {}).get(module_id, MODULE_INTACT)) == MODULE_DESTROYED:
		return {"module_id": module_id, "damage": 0.0, "destroyed": true, "state": MODULE_DESTROYED, "events": [], "log_lines": [], "supply_changed": false}
	var before := float(state.get("module_integrity", {}).get(module_id, 0.0))
	var previous_state_name := str(state.get("module_state", {}).get(module_id, MODULE_INTACT))
	var after := maxf(before - amount, 0.0)
	state["module_integrity"][module_id] = after
	var state_name := MODULE_INTACT
	var ratio := get_module_integrity_ratio(state, module_id)
	var integrity_config: Dictionary = state.get("structural_config", {}).get("integrity", {})
	var module_cfg: Dictionary = integrity_config.get("module_integrity", {}) if integrity_config.get("module_integrity", {}) is Dictionary else {}
	var destroyed_ratio := float(module_cfg.get("destroyed_ratio", 0.0))
	var breach_ratio := float(module_cfg.get("breach_ratio", 0.6))
	if after <= EPSILON or ratio <= destroyed_ratio + EPSILON:
		state_name = MODULE_DESTROYED
		state["module_integrity"][module_id] = 0.0
	elif ratio <= breach_ratio + EPSILON:
		state_name = MODULE_BREACHED
	state["module_state"][module_id] = state_name
	var event := _damage_event(state, amount, context)
	state["module_last_damage"][module_id] = {
		"weapon": str(event.get("weapon", "unknown")),
		"weapon_id": str(event.get("weapon_id", "")),
		"source_id": str(event.get("source_id", "")),
		"cause": str(event.get("cause", "")),
		"tick": int(event.get("tick", 0)),
		"sequence": int(event.get("sequence", 0)),
		"amount": amount,
		"integrity_before": before,
		"integrity_after": float(state["module_integrity"][module_id]),
		"state": state_name
	}
	var result := {
		"module_id": module_id,
		"damage": minf(amount, before),
		"integrity_before": before,
		"integrity_after": float(state["module_integrity"][module_id]),
		"ratio": ratio,
		"destroyed": state_name == MODULE_DESTROYED,
		"breached": state_name == MODULE_BREACHED,
		"state_before": previous_state_name,
		"state": state_name,
		"events": [],
		"log_lines": [],
		"supply_changed": state_name == MODULE_DESTROYED
	}
	if state_name != previous_state_name:
		var category := _module_category(state, module_id)
		var cause_tag := "pressure_load" if str(context.get("cause", "")) == "pressure_load" else ("fire_heat" if str(context.get("cause", "")) == "fire_heat" else "weapon_impact")
		var tick := int(context.get("tick", 0))
		var module_event := {
			"kind": "module_destroyed" if state_name == MODULE_DESTROYED else "module_breached",
			"module_id": module_id,
			"category": category,
			"cause": cause_tag,
			"state": state_name,
			"integrity": float(state["module_integrity"][module_id]),
			"integrity_ratio": get_module_integrity_ratio(state, module_id),
			"tick": tick
		}
		(result["events"] as Array).append(module_event)
		if state_name == MODULE_DESTROYED:
			(result["log_lines"] as Array).append("Module %s (%s) destroyed by %s." % [module_id, category, cause_tag.replace("_", " ")])
		else:
			(result["log_lines"] as Array).append("Module %s (%s) breached by %s." % [module_id, category, cause_tag.replace("_", " ")])
		if category == "fuel_tank":
			var tank_result := FuelSystemScript.on_module_state_changed(state, module_id, previous_state_name, state_name, context)
			(result["events"] as Array).append_array(tank_result.get("events", []))
			(result["log_lines"] as Array).append_array(tank_result.get("log_lines", []))
			if bool(tank_result.get("supply_changed", false)):
				result["supply_changed"] = true
	return result

static func get_fatigue_modifier(state: Dictionary, edge_id: String) -> float:
	var integrity_config: Dictionary = state.get("structural_config", {}).get("integrity", {})
	var scale := maxf(float(integrity_config.get("fatigue_modifier_scale", 0.0)), 0.0)
	var cap := clampf(float(integrity_config.get("fatigue_modifier_cap", 0.0)), 0.0, 1.0)
	var design = state.get("design")
	var fatigue_value := 0.0
	if design != null:
		var fatigue = design.get("fatigue")
		if fatigue is Dictionary:
			fatigue_value = float((fatigue as Dictionary).get(edge_id, 0.0))
	return clampf(fatigue_value * scale, 0.0, cap)

static func get_edge_effective_integrity(state: Dictionary, edge_id: String) -> float:
	var base := float(state.get("edge_base_integrity", {}).get(edge_id, 0.0))
	var fatigue_modifier := get_fatigue_modifier(state, edge_id)
	return maxf(base * (1.0 - fatigue_modifier), 0.0)

static func get_edge_base_integrity(state: Dictionary, edge_id: String) -> float:
	return maxf(float(state.get("edge_base_integrity", {}).get(edge_id, 0.0)), 0.0)

static func get_edge_current_integrity(state: Dictionary, edge_id: String) -> float:
	var effective := get_edge_effective_integrity(state, edge_id)
	var damage := float(state.get("edge_damage", {}).get(edge_id, 0.0))
	return maxf(effective - damage, 0.0)

static func get_edge_integrity_ratio(state: Dictionary, edge_id: String) -> float:
	var effective := get_edge_effective_integrity(state, edge_id)
	if effective <= EPSILON:
		return 0.0
	return clampf(get_edge_current_integrity(state, edge_id) / effective, 0.0, 1.0)

static func get_panel_integrity_ratio(state: Dictionary, panel_id: String) -> float:
	var base := float(state.get("panel_base_integrity", {}).get(panel_id, 0.0))
	if base <= EPSILON:
		return 0.0
	return clampf(float(state.get("panel_integrity", {}).get(panel_id, 0.0)) / base, 0.0, 1.0)

static func apply_edge_damage(state: Dictionary, edge_id: String, amount: float, context: Dictionary = {}) -> Dictionary:
	if state.is_empty() or amount <= 0.0 or not state.get("active_edge_ids", {}).has(edge_id):
		return {}
	var before := get_edge_current_integrity(state, edge_id)
	state["edge_damage"][edge_id] = float(state.get("edge_damage", {}).get(edge_id, 0.0)) + amount
	var after := get_edge_current_integrity(state, edge_id)
	var threshold := float(state.get("structural_config", {}).get("integrity", {}).get("severing_threshold", 0.0))
	var severed := after <= threshold + EPSILON
	var event := _damage_event(state, amount, context)
	state["edge_last_damage"][edge_id] = {
		"weapon": str(event.get("weapon", "unknown")),
		"weapon_id": str(event.get("weapon_id", "")),
		"source_id": str(event.get("source_id", "")),
		"cause": str(event.get("cause", "")),
		"tick": int(event.get("tick", 0)),
		"sequence": int(event.get("sequence", 0)),
		"amount": amount,
		"integrity_before": before,
		"integrity_after": after,
		"severed": severed
	}
	if severed and not (state["pending_severed"] as Array).has(edge_id):
		(state["pending_severed"] as Array).append(edge_id)
	return {
		"edge_id": edge_id,
		"amount": amount,
		"integrity_before": before,
		"integrity_after": after,
		"severed": severed
	}

static func apply_panel_damage(state: Dictionary, panel_id: String, amount: float, context: Dictionary = {}) -> Dictionary:
	if state.is_empty() or amount <= 0.0 or not state.get("panel_metrics", {}).has(panel_id):
		return {}
	if str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)) == PANEL_DESTROYED:
		return {"panel_id": panel_id, "damage": 0.0, "destroyed": true, "state": PANEL_DESTROYED}
	var before := float(state.get("panel_integrity", {}).get(panel_id, 0.0))
	var previous_state_name := str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT))
	var after := maxf(before - amount, 0.0)
	state["panel_integrity"][panel_id] = after
	var state_name := PANEL_INTACT
	var ratio := get_panel_integrity_ratio(state, panel_id)
	var integrity_config: Dictionary = state.get("structural_config", {}).get("integrity", {})
	var destroyed_ratio := float(integrity_config.get("panel_destroyed_ratio", 0.0))
	var breach_ratio := float(integrity_config.get("panel_breach_ratio", 1.0))
	if after <= EPSILON or ratio <= destroyed_ratio + EPSILON:
		state_name = PANEL_DESTROYED
		state["panel_integrity"][panel_id] = 0.0
		state["active_panel_ids"].erase(panel_id)
	elif ratio <= breach_ratio + EPSILON:
		state_name = PANEL_BREACHED
	state["panel_state"][panel_id] = state_name
	if state_name != previous_state_name:
		state["pressure_dirty"] = true
	var event := _damage_event(state, amount, context)
	state["panel_last_damage"][panel_id] = {
		"weapon": str(event.get("weapon", "unknown")),
		"weapon_id": str(event.get("weapon_id", "")),
		"source_id": str(event.get("source_id", "")),
		"cause": str(event.get("cause", "")),
		"tick": int(event.get("tick", 0)),
		"sequence": int(event.get("sequence", 0)),
		"amount": amount,
		"integrity_before": before,
		"integrity_after": float(state["panel_integrity"][panel_id]),
		"state": state_name
	}
	return {
		"panel_id": panel_id,
		"damage": minf(amount, before),
		"integrity_before": before,
		"integrity_after": float(state["panel_integrity"][panel_id]),
		"destroyed": state_name == PANEL_DESTROYED,
		"state": state_name
	}

static func _damage_event(state: Dictionary, amount: float, context: Dictionary) -> Dictionary:
	state["event_sequence"] = int(state.get("event_sequence", 0)) + 1
	return {
		"weapon": str(context.get("weapon", context.get("weapon_id", "unknown"))),
		"weapon_id": str(context.get("weapon_id", "")),
		"source_id": str(context.get("source_id", "")),
		"cause": str(context.get("cause", "")),
		"tick": int(context.get("tick", 0)),
		"sequence": int(state.get("event_sequence", 0)),
		"amount": amount
	}

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in entries.keys():
		result.append(str(key))
	result.sort()
	return result

static func resolve_ray_damage(
		state: Dictionary,
		origin: Vector3,
		direction: Vector3,
		max_distance: float,
		amount: float,
		damage_profile: Dictionary = {},
		context: Dictionary = {},
		finalize: bool = true
	) -> Dictionary:
	var summary := {
		"hits": [],
		"panels_hit": [],
		"edges_hit": [],
		"modules_hit": [],
		"module_events": [],
		"fuel_events": [],
		"link_rupture_events": [],
		"module_state_changed": false,
		"fuel_supply_changed": false,
		"ruptured_links": [],
		"damage_remaining": 0.0,
		"first_hit_distance": INF,
		"penetrated": false,
		"stopped": false,
		"severed_edges": [],
		"detached_sections": [],
		"islands": [],
		"battle_log_lines": [],
		"system_events": [],
		"system_log_lines": [],
		"live_evaluation": {},
		"has_detachment": false,
		"impact_events": [],
		"pressure_events": [],
		"explosive_events": [],
		"pressure_loads": [],
		"pressure_consequences": []
	}
	if state.is_empty() or amount <= 0.0 or direction.length_squared() <= EPSILON:
		return summary
	if (state.get("active_edge_ids", {}) as Dictionary).is_empty():
		return summary
	var structural: Dictionary = state.get("structural_config", {})
	var penetration: Dictionary = structural.get("penetration", {})
	var geometry: Dictionary = structural.get("geometry", {})
	var ray_length := max_distance if max_distance > 0.0 else float(geometry.get("default_ray_length", 200.0))
	if ray_length <= 0.0:
		return summary
	var ray_direction := direction.normalized()
	var ray_origin := origin
	var remaining_distance := ray_length
	var distance_offset := 0.0
	var remaining_damage := amount
	var residual_ap := maxf(float(damage_profile.get("armor_penetration", 0.0)), 0.0)
	var retention_floor := clampf(float(penetration.get("retention_floor", 0.0)), 0.0, 1.0)
	var retention_cap := clampf(float(penetration.get("retention_cap", 1.0)), 0.0, 1.0)
	var stop_ratio := maxf(float(penetration.get("ap_stop_ratio", 1.0)), 0.0)
	var armor_scale := maxf(float(penetration.get("armor_class_scale", 1.0)), 0.0)
	var stopped_multiplier := maxf(float(penetration.get("stopped_panel_damage_multiplier", 0.0)), 0.0)
	var minimum_damage := maxf(float(penetration.get("minimum_penetrating_damage", 0.0)), 0.0)
	var edge_retention := clampf(float(penetration.get("edge_damage_retention", 0.0)), 0.0, 1.0)
	# One projectile only has so much energy to give: it damages at most this many
	# girders, nearest first, so sustained fire on one section severs a girder
	# instead of smearing damage down the whole frame.
	var max_edges_per_impact := int(penetration.get("max_edges_per_impact", 0))
	var edges_damaged := 0
	var gap_min_distance := maxf(float(penetration.get("spaced_gap_min_distance", 0.0)), 0.0)
	var gap_cost_per_unit := maxf(float(penetration.get("spaced_gap_ap_cost_per_unit", 0.0)), 0.0)
	var advance_epsilon := maxf(float(geometry.get("ray_advance_epsilon", 0.001)), 0.0001)
	var impact_arc := str(context.get("impact_arc", ""))
	var last_panel_exit := -1.0
	var panel_state_changed := false
	var module_cfg: Dictionary = structural.get("integrity", {}).get("module_integrity", {}) if structural.get("integrity", {}).get("module_integrity", {}) is Dictionary else {}
	var module_retention := clampf(float(module_cfg.get("ray_damage_retention", 0.25)), 0.0, 1.0)
	var direct_events: Array = []
	var direct_log_lines: Array = []
	var ray_end_distance := ray_length
	var ray_origin_start := origin
	var guard := 0
	while remaining_damage >= minimum_damage and remaining_distance > 0.0 and guard < 128:
		guard += 1
		var hits := StructuralGeometryScript.cast_ray(
			state.get("edge_metrics", {}),
			state.get("panel_metrics", {}),
			state.get("panel_state", {}),
			state.get("active_edge_ids", {}),
			ray_origin,
			ray_direction,
			remaining_distance,
			impact_arc,
			state.get("module_metrics", {}),
			state.get("module_state", {})
		)
		if hits.is_empty():
			break
		var hit: Dictionary = hits[0]
		var kind := str(hit.get("kind", ""))
		var hit_id := str(hit.get("id", ""))
		var local_distance := float(hit.get("distance", 0.0))
		var local_exit := float(hit.get("exit_distance", local_distance))
		var hit_distance := distance_offset + local_distance
		var exit_distance := distance_offset + local_exit
		if float(summary["first_hit_distance"]) == INF:
			summary["first_hit_distance"] = hit_distance
		var metric: Dictionary = hit.get("metric", {})
		if kind == StructuralGeometryScript.KIND_PANEL:
			var panel_state_name := str(state.get("panel_state", {}).get(hit_id, PANEL_INTACT))
			if panel_state_name == PANEL_DESTROYED:
				pass
			else:
				var breached_multiplier := 1.0
				if panel_state_name == PANEL_BREACHED:
					breached_multiplier = clampf(float(penetration.get("breached_armor_multiplier", 1.0)), 0.0, 1.0)
				var armor_class := maxf(float(metric.get("armor_class", 0.0)), 0.0) * armor_scale * breached_multiplier
				var stop_threshold := armor_class * stop_ratio
				var ap_at_entry := residual_ap
				var gap := 0.0
				var gap_penalty := 0.0
				if last_panel_exit >= 0.0:
					gap = maxf(0.0, hit_distance - last_panel_exit)
				if gap >= gap_min_distance and gap_cost_per_unit > 0.0:
					gap_penalty = gap * gap_cost_per_unit
					residual_ap = maxf(0.0, residual_ap - gap_penalty)
				var ap_at_armor := residual_ap
				var panel_hit := {
					"kind": "panel",
					"id": hit_id,
					"edge": str(metric.get("edge", "")),
					"primary_arc": str(metric.get("primary_arc", "")),
					"distance": hit_distance,
					"exit_distance": exit_distance,
					"armor_class": armor_class,
					"ap_before": ap_at_entry,
					"gap": gap,
					"gap_ap_cost": gap_penalty,
					"ap_at_armor": ap_at_armor,
					"ap_after": ap_at_armor,
					"damage_before": remaining_damage,
					"damage_after": 0.0,
					"damage_applied": 0.0,
					"retention": 0.0,
					"penetrated": false,
					"stopped": false,
					"destroyed": false
				}
				if ap_at_armor <= stop_threshold + EPSILON:
					var chip := remaining_damage * stopped_multiplier
					var panel_result := apply_panel_damage(state, hit_id, chip, context)
					if str(panel_result.get("state", PANEL_INTACT)) != panel_state_name:
						panel_state_changed = true
					panel_hit["stopped"] = true
					panel_hit["damage_applied"] = float(panel_result.get("damage", 0.0))
					panel_hit["destroyed"] = bool(panel_result.get("destroyed", false))
					panel_hit["panel_state"] = str(panel_result.get("state", PANEL_INTACT))
					panel_hit["damage_after"] = 0.0
					summary["stopped"] = true
					summary["hits"].append(panel_hit)
					summary["panels_hit"].append(panel_hit)
					var stopped_kind := "panel_stopped"
					if bool(panel_result.get("destroyed", false)):
						stopped_kind = "panel_destroyed"
					elif str(panel_result.get("state", PANEL_INTACT)) == PANEL_BREACHED and panel_state_name != PANEL_BREACHED:
						stopped_kind = "panel_breached"
					(summary["impact_events"] as Array).append(_impact_event(
						stopped_kind, hit_id, str(metric.get("edge", "")),
						hit, ray_direction, float(panel_result.get("damage", 0.0)),
						residual_ap, metric, context
					))
					ray_end_distance = minf(ray_end_distance, hit_distance)
					remaining_damage = 0.0
					break
				var ap_after := maxf(0.0, ap_at_armor - armor_class)
				var retention := retention_floor
				if ap_at_armor > EPSILON:
					retention = clampf(ap_after / ap_at_armor, retention_floor, retention_cap)
				else:
					retention = clampf(0.0, retention_floor, retention_cap)
				var panel_result := apply_panel_damage(state, hit_id, remaining_damage, context)
				if str(panel_result.get("state", PANEL_INTACT)) != panel_state_name:
					panel_state_changed = true
				var damage_before := remaining_damage
				residual_ap = ap_after
				remaining_damage *= retention
				panel_hit["penetrated"] = true
				panel_hit["retention"] = retention
				panel_hit["damage_before"] = damage_before
				panel_hit["damage_after"] = remaining_damage
				panel_hit["damage_applied"] = float(panel_result.get("damage", 0.0))
				panel_hit["destroyed"] = bool(panel_result.get("destroyed", false))
				panel_hit["panel_state"] = str(panel_result.get("state", PANEL_INTACT))
				panel_hit["ap_after"] = residual_ap
				last_panel_exit = exit_distance
				summary["penetrated"] = true
				summary["hits"].append(panel_hit)
				summary["panels_hit"].append(panel_hit)
				var penetrated_kind := "panel_penetrated"
				if bool(panel_result.get("destroyed", false)):
					penetrated_kind = "panel_destroyed"
				elif str(panel_result.get("state", PANEL_INTACT)) == PANEL_BREACHED and panel_state_name != PANEL_BREACHED:
					penetrated_kind = "panel_breached"
				(summary["impact_events"] as Array).append(_impact_event(
					penetrated_kind, hit_id, str(metric.get("edge", "")),
					hit, ray_direction, float(panel_result.get("damage", 0.0)),
					residual_ap, metric, context
				))
		elif kind == StructuralGeometryScript.KIND_EDGE:
			if max_edges_per_impact > 0 and edges_damaged >= max_edges_per_impact:
				break
			edges_damaged += 1
			var damage_before := remaining_damage
			var edge_result := apply_edge_damage(state, hit_id, damage_before, context)
			if edge_result.is_empty():
				pass
			else:
				remaining_damage *= edge_retention
				var edge_hit := {
					"kind": "edge",
					"id": hit_id,
					"distance": hit_distance,
					"exit_distance": exit_distance,
					"damage_before": damage_before,
					"damage_applied": float(edge_result.get("amount", 0.0)),
					"damage_after": remaining_damage,
					"integrity_before": float(edge_result.get("integrity_before", 0.0)),
					"integrity_after": float(edge_result.get("integrity_after", 0.0)),
					"severed": bool(edge_result.get("severed", false))
				}
				summary["hits"].append(edge_hit)
				summary["edges_hit"].append(edge_hit)
				var edge_kind := "edge_severed" if bool(edge_result.get("severed", false)) else "edge_hit"
				(summary["impact_events"] as Array).append(_impact_event(
					edge_kind, hit_id, hit_id, hit, ray_direction,
					float(edge_result.get("amount", 0.0)), residual_ap, metric, context
				))
		elif kind == StructuralGeometryScript.KIND_MODULE:
			var module_state_before := str(state.get("module_state", {}).get(hit_id, MODULE_INTACT))
			var module_damage_before := remaining_damage
			var module_result := apply_module_damage(state, hit_id, module_damage_before, context)
			if not module_result.is_empty():
				remaining_damage *= module_retention
				var module_hit := {
					"kind": "module",
					"id": hit_id,
					"module_id": hit_id,
					"category": _module_category(state, hit_id),
					"distance": hit_distance,
					"exit_distance": exit_distance,
					"damage_before": module_damage_before,
					"damage_applied": float(module_result.get("damage", 0.0)),
					"damage_after": remaining_damage,
					"integrity_before": float(module_result.get("integrity_before", 0.0)),
					"integrity_after": float(module_result.get("integrity_after", 0.0)),
					"ratio": float(module_result.get("ratio", 0.0)),
					"destroyed": bool(module_result.get("destroyed", false)),
					"state": str(module_result.get("state", MODULE_INTACT))
				}
				summary["hits"].append(module_hit)
				summary["modules_hit"].append(module_hit)
				if str(module_result.get("state", MODULE_INTACT)) != module_state_before:
					summary["module_state_changed"] = true
				for raw_module_event in module_result.get("events", []):
					if not (raw_module_event is Dictionary):
						continue
					var module_event: Dictionary = raw_module_event
					var event_kind := str(module_event.get("kind", ""))
					if event_kind == "tank_ruptured" or event_kind == "fuel_vented":
						(summary["fuel_events"] as Array).append(module_event.duplicate(true))
					else:
						(summary["module_events"] as Array).append(module_event.duplicate(true))
					direct_events.append(module_event.duplicate(true))
				direct_log_lines.append_array(module_result.get("log_lines", []))
				if bool(module_result.get("supply_changed", false)):
					summary["fuel_supply_changed"] = true
				var module_event_kind := "module_hit"
				if str(module_result.get("state", MODULE_INTACT)) == MODULE_DESTROYED:
					module_event_kind = "module_destroyed"
				elif str(module_result.get("state", MODULE_INTACT)) == MODULE_BREACHED and module_state_before != MODULE_BREACHED:
					module_event_kind = "module_breached"
				(summary["impact_events"] as Array).append(_impact_event(
					module_event_kind, hit_id, hit_id, hit, ray_direction,
					float(module_result.get("damage", 0.0)), residual_ap, metric, context
				))
		else:
			break
		if remaining_damage < minimum_damage:
			ray_end_distance = minf(ray_end_distance, exit_distance)
		var advance_local := local_exit + advance_epsilon
		if advance_local <= EPSILON or advance_local > remaining_distance:
			break
		distance_offset += advance_local
		remaining_distance -= advance_local
		ray_origin += ray_direction * advance_local
	var link_hits := FuelSystemScript.detect_ray_link_hits(state, ray_origin_start, ray_direction, ray_end_distance, context)
	if not (link_hits.get("ruptured_links", []) as Array).is_empty():
		summary["ruptured_links"] = (link_hits.get("ruptured_links", []) as Array).duplicate()
		summary["fuel_supply_changed"] = true
		(summary["link_rupture_events"] as Array).append_array(link_hits.get("events", []))
		direct_events.append_array(link_hits.get("events", []))
		direct_log_lines.append_array(link_hits.get("log_lines", []))
	summary["damage_remaining"] = remaining_damage
	if finalize and (panel_state_changed or not (state.get("pending_severed", []) as Array).is_empty() or bool(state.get("pressure_dirty", false))):
		var severing := finalize_pending_severing(state, context)
		summary["severed_edges"] = severing.get("severed_edges", [])
		summary["detached_sections"] = severing.get("detached_sections", [])
		summary["islands"] = severing.get("islands", [])
		summary["battle_log_lines"] = severing.get("battle_log_lines", [])
		summary["has_detachment"] = bool(severing.get("has_detachment", false))
		direct_events.append_array(severing.get("system_events", []))
		direct_log_lines.append_array(severing.get("system_log_lines", []))
		(summary["module_events"] as Array).append_array(severing.get("module_events", []))
		(summary["fuel_events"] as Array).append_array(severing.get("fuel_events", []))
		summary["live_evaluation"] = severing.get("live_evaluation", {})
		summary["pressure_events"] = severing.get("pressure_events", [])
		summary["explosive_events"] = severing.get("explosive_events", [])
		summary["pressure_loads"] = severing.get("pressure_loads", [])
		summary["pressure_consequences"] = severing.get("pressure_consequences", [])
		if severing.has("core_design"):
			summary["core_design"] = severing.get("core_design")
		if severing.has("core_stats"):
			summary["core_stats"] = severing.get("core_stats")
		if severing.has("core_compiled"):
			summary["core_compiled"] = severing.get("core_compiled")
		if severing.has("core_geometry"):
			summary["core_geometry"] = severing.get("core_geometry")
	summary["system_events"] = direct_events
	summary["system_log_lines"] = direct_log_lines
	return summary

static func _impact_event(
		kind: String,
		part_id: String,
		edge_id: String,
		hit: Dictionary,
		direction: Vector3,
		amount: float,
		residual: float,
		metric: Dictionary,
		context: Dictionary
	) -> Dictionary:
	var raw_point = hit.get("position", Vector3.ZERO)
	var raw_normal = hit.get("normal", -direction)
	var point_local: Vector3 = raw_point if raw_point is Vector3 else Vector3.ZERO
	var normal_local: Vector3 = raw_normal if raw_normal is Vector3 else -direction
	return {
		"kind": kind,
		"part_id": part_id,
		"edge_id": edge_id,
		"point_local": point_local,
		"normal_local": normal_local,
		"direction_local": direction,
		"damage": maxf(amount, 0.0),
		"residual_ap": maxf(residual, 0.0),
		"weapon_id": str(context.get("weapon_id", context.get("weapon", ""))),
		"damage_type": str(context.get("damage_type", "")),
		"material": str(metric.get("material", "")),
		"tick": int(context.get("tick", 0))
	}

static func finalize_pending_severing(state: Dictionary, context: Dictionary = {}, cascade_depth: int = -1) -> Dictionary:
	var result := {
		"severed_edges": [],
		"islands": [],
		"detached_sections": [],
		"battle_log_lines": [],
		"system_events": [],
		"system_log_lines": [],
		"live_evaluation": {},
		"has_detachment": false,
		"pressure_events": [],
		"pressure_log_lines": [],
		"explosive_events": [],
		"pressure_loads": [],
		"pressure_consequences": [],
		"module_events": [],
		"fuel_events": []
	}
	if state.is_empty():
		return result
	var pending: Array[String] = []
	for raw_edge_id in state.get("pending_severed", []):
		var edge_id := str(raw_edge_id)
		if state.get("active_edge_ids", {}).has(edge_id) and not pending.has(edge_id):
			pending.append(edge_id)
	pending.sort()
	(state["pending_severed"] as Array).clear()
	if pending.is_empty():
		if bool(state.get("pressure_dirty", false)):
			_run_pressure_stage(state, context, result, maxi(cascade_depth, 0))
		return result
	state["pressure_dirty"] = true
	var weapon := str(context.get("weapon", context.get("weapon_id", "unknown")))
	var source_id := str(context.get("source_id", ""))
	var tick := int(context.get("tick", 0))
	var severed_info: Array[Dictionary] = []
	for edge_id in pending:
		var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
		state["active_edge_ids"].erase(edge_id)
		state["edge_severed"][edge_id] = true
		for panel_id in _sorted_keys(state.get("panel_records", {})):
			var panel_record: Dictionary = state.get("panel_records", {}).get(panel_id, {})
			if str(panel_record.get("edge", "")) != edge_id:
				continue
			var was_destroyed := str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)) == PANEL_DESTROYED
			state["panel_state"][panel_id] = PANEL_DESTROYED
			state["panel_integrity"][panel_id] = 0.0
			state["active_panel_ids"].erase(panel_id)
			if not was_destroyed:
				var event := _damage_event(state, 0.0, context)
				state["panel_last_damage"][panel_id] = {
					"weapon": str(event.get("weapon", weapon)),
					"weapon_id": str(event.get("weapon_id", "")),
					"source_id": source_id,
					"tick": tick,
					"sequence": int(event.get("sequence", 0)),
					"amount": 0.0,
					"integrity_before": float(state.get("panel_integrity", {}).get(panel_id, 0.0)),
					"integrity_after": 0.0,
					"state": PANEL_DESTROYED,
					"cause": "girder_severed"
				}
		var info := {
			"edge_id": edge_id,
			"material": str(record.get("material", "")),
			"girder_type": str(record.get("girder_type", "")),
			"a": str(record.get("a", "")),
			"b": str(record.get("b", "")),
			"weapon": weapon,
			"source_id": source_id,
			"tick": tick,
			"node_ids": []
		}
		severed_info.append(info)
		(result["severed_edges"] as Array).append(info)
	var islands := find_islands(state)
	state["last_islands"] = islands
	result["islands"] = islands
	var detached_islands: Array[Dictionary] = []
	for raw_island in islands:
		var island: Dictionary = raw_island
		if not bool(island.get("is_core", false)):
			detached_islands.append(island)
	detached_islands.sort_custom(func(first, second):
		return str((first.get("nodes", []) as Array)[0]) < str((second.get("nodes", []) as Array)[0])
	)
	result["has_detachment"] = not detached_islands.is_empty()
	var detached_serial := 0
	for island in detached_islands:
		var serial := int(state.get("next_section_serial", 0)) + 1
		state["next_section_serial"] = serial
		var suffix := "section_%d" % serial
		var island_design = build_island_design(state, island, suffix)
		var island_compiled := _compile_island_design(island_design, state)
		var island_stats: Dictionary = island_compiled.get("stats", {})
		if island_stats.is_empty():
			island_stats = ShipCalculatorScript.calculate_design(
				state.get("hull", {}),
				island_design,
				state.get("components", {}),
				state.get("combat_config", {}),
				state.get("shipbuilding_config", {})
			)
		var pivot_local := _island_pivot_local(state, island, island_stats)
		var separation_direction := _island_separation_direction(state, island, pivot_local, detached_serial)
		var offline_modules: Array[Dictionary] = []
		var module_ids: Array[String] = []
		for raw_module_id in island.get("modules", []):
			var module_id := str(raw_module_id)
			var module: Dictionary = state.get("module_records", {}).get(module_id, {})
			if module.is_empty():
				continue
			var component: Dictionary = state.get("components", {}).get(str(module.get("type", "")), {})
			module_ids.append(module_id)
			offline_modules.append({
				"module_id": module_id,
				"type": str(module.get("type", "")),
				"category": str(component.get("category", "")),
				"node": str(module.get("node", "")),
				"online": false
			})
		var edge_snapshots: Array[Dictionary] = []
		for raw_edge_id in island.get("edges", []):
			edge_snapshots.append(_edge_snapshot(state, str(raw_edge_id)))
		var panel_snapshots: Array[Dictionary] = []
		for raw_panel_id in island.get("panels", []):
			panel_snapshots.append(_panel_snapshot(state, str(raw_panel_id)))
		var destroyed_panel_ids: Array[String] = []
		for panel_id in _sorted_keys(state.get("panel_records", {})):
			var panel_record: Dictionary = state.get("panel_records", {}).get(panel_id, {})
			if not (island.get("edges", []) as Array).has(str(panel_record.get("edge", ""))):
				continue
			if str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)) == PANEL_DESTROYED:
				destroyed_panel_ids.append(panel_id)
		var source_design_id := "ship"
		if state.get("design") != null:
			source_design_id = str(state["design"].design_id)
			if source_design_id.is_empty():
				source_design_id = str(state["design"].name).replace(" ", "_").to_lower()
		var event := {
			"section_id": "%s_%s" % [source_design_id, suffix],
			"island_index": detached_serial,
			"island_serial": serial,
			"node_ids": (island.get("nodes", []) as Array).duplicate(),
			"edge_ids": (island.get("edges", []) as Array).duplicate(),
			"panel_ids": (island.get("panels", []) as Array).duplicate(),
			"module_ids": module_ids,
			"disabled_modules": offline_modules,
			"destroyed_panel_ids": destroyed_panel_ids,
			"design": island_design,
			"stats": island_stats,
			"compiled": island_compiled,
			"geometry": island_compiled.get("geometry", {}),
			"pivot_local": pivot_local,
			"separation_direction_local": separation_direction,
			"edge_snapshots": edge_snapshots,
			"panel_snapshots": panel_snapshots,
			"severed_edges": severed_info.duplicate(true)
		}
		(result["detached_sections"] as Array).append(event)
		detached_serial += 1
	var used_edges: Dictionary = {}
	for raw_event in result["detached_sections"]:
		var event: Dictionary = raw_event
		var island_nodes: Array = event.get("node_ids", [])
		var edge_id := _edge_for_island(island_nodes, severed_info)
		var info := _severed_info_for(severed_info, edge_id)
		if not edge_id.is_empty():
			used_edges[edge_id] = true
			info["node_ids"] = island_nodes.duplicate()
		(result["battle_log_lines"] as Array).append(format_battle_log_line(
			edge_id,
			str(info.get("material", "")),
			str(info.get("girder_type", "")),
			weapon,
			island_nodes
		))
	for info in severed_info:
		var edge_id := str(info.get("edge_id", ""))
		if used_edges.has(edge_id):
			continue
		used_edges[edge_id] = true
		(result["battle_log_lines"] as Array).append(format_battle_log_line(
			edge_id,
			str(info.get("material", "")),
			str(info.get("girder_type", "")),
			weapon,
			[]
		))
	var core_island: Dictionary = {}
	for raw_island in islands:
		var island: Dictionary = raw_island
		if bool(island.get("is_core", false)):
			core_island = island
			break
	if not core_island.is_empty():
		var core_design = build_island_design(state, core_island, "core")
		var live_update := refresh_live_state(state, context, "", core_design)
		var live_evaluation: Dictionary = live_update.get("live_evaluation", {})
		var core_compiled := _compile_island_design(core_design, state, {"live_evaluation": live_evaluation})
		var core_stats: Dictionary = core_compiled.get("stats", {})
		if core_stats.is_empty():
			core_stats = ShipCalculatorScript.calculate_design(
				state.get("hull", {}),
				core_design,
				state.get("components", {}),
				state.get("combat_config", {}),
				state.get("shipbuilding_config", {}),
				live_evaluation
			)
		var core_geometry: Dictionary = core_compiled.get("geometry", {})
		result["core_design"] = core_design
		result["core_stats"] = core_stats
		result["core_compiled"] = core_compiled
		result["core_geometry"] = core_geometry
		result["live_evaluation"] = live_evaluation
		result["system_events"] = live_update.get("system_events", [])
		result["system_log_lines"] = live_update.get("system_log_lines", [])
		_prune_state_to_core(state, core_island, core_design, core_stats, core_geometry, core_compiled)
	if bool(state.get("pressure_dirty", false)) or cascade_depth >= 0:
		_run_pressure_stage(state, context, result, maxi(cascade_depth, 0))
	return result

static func apply_fire_heat_loads(state: Dictionary, loads: Array, context: Dictionary = {}) -> Dictionary:
	var result := {"applied_loads": [], "events": [], "log_lines": [], "module_events": [], "fuel_events": []}
	var tick := int(context.get("tick", 0))
	for raw_load in loads:
		if not (raw_load is Dictionary):
			continue
		var load: Dictionary = raw_load
		var kind := str(load.get("kind", ""))
		var load_id := str(load.get("id", ""))
		var amount := float(load.get("amount", 0.0))
		if amount <= EPSILON or load_id.is_empty():
			continue
		var damage_context := {
			"weapon": "Fire",
			"weapon_id": "fire_heat",
			"source_id": str(load.get("compartment_id", "")),
			"cause": "fire_heat",
			"tick": tick
		}
		var applied := 0.0
		if kind == "panel":
			applied = float(apply_panel_damage(state, load_id, amount, damage_context).get("damage", 0.0))
		elif kind == "edge":
			applied = float(apply_edge_damage(state, load_id, amount, damage_context).get("amount", 0.0))
		elif kind == "module":
			var module_result := apply_module_damage(state, load_id, amount, damage_context)
			applied = float(module_result.get("damage", 0.0))
			for raw_event in module_result.get("events", []):
				if not (raw_event is Dictionary):
					continue
				var event: Dictionary = raw_event
				var event_kind := str(event.get("kind", ""))
				if event_kind == "tank_ruptured" or event_kind == "fuel_vented":
					(result["fuel_events"] as Array).append(event.duplicate(true))
				else:
					(result["module_events"] as Array).append(event.duplicate(true))
				(result["events"] as Array).append(event.duplicate(true))
			for raw_line in module_result.get("log_lines", []):
				(result["log_lines"] as Array).append(str(raw_line))
		if applied > EPSILON or kind == "panel":
			var record: Dictionary = load.duplicate(true)
			record["applied"] = applied
			(result["applied_loads"] as Array).append(record)
	return result

static func _max_cascade_depth(state: Dictionary) -> int:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	var pressure: Dictionary = combat.get("pressure", {}) if combat.get("pressure", {}) is Dictionary else {}
	return maxi(int(pressure.get("max_cascade_depth", 0)), 0)

static func _merge_finalize_results(result: Dictionary, nested: Dictionary) -> void:
	for key in ["severed_edges", "islands", "detached_sections", "battle_log_lines", "system_events", "system_log_lines", "pressure_events", "pressure_log_lines", "explosive_events", "pressure_loads", "pressure_consequences", "module_events", "fuel_events"]:
		if nested.get(key, null) is Array:
			(result[key] as Array).append_array(nested.get(key, []))
	for key in ["core_design", "core_stats", "core_compiled", "core_geometry", "live_evaluation"]:
		if nested.has(key):
			result[key] = nested.get(key)
	if bool(nested.get("has_detachment", false)):
		result["has_detachment"] = true

static func _run_pressure_stage(state: Dictionary, context: Dictionary, result: Dictionary, depth: int) -> void:
	if not PressureSystemScript.is_enabled(state):
		state["pressure_dirty"] = false
		return
	var max_depth := _max_cascade_depth(state)
	if depth > max_depth:
		state["pressure_dirty"] = false
		return
	state["pressure_dirty"] = false
	var topology := CompartmentSystemScript.refresh(state)
	if not bool(topology.get("enabled", false)):
		return
	var evaluation := PressureSystemScript.evaluate_topology(state, context)
	var events: Array = evaluation.get("events", [])
	var log_lines: Array = evaluation.get("log_lines", [])
	(result["pressure_events"] as Array).append_array(events)
	(result["pressure_log_lines"] as Array).append_array(log_lines)
	(result["system_events"] as Array).append_array(events)
	(result["system_log_lines"] as Array).append_array(log_lines)
	var explosives: Array = evaluation.get("explosives", [])
	for raw_descriptor in explosives:
		if not (raw_descriptor is Dictionary):
			continue
		var descriptor: Dictionary = raw_descriptor
		var consequence_copy: Dictionary = descriptor.duplicate(true)
		consequence_copy["cascade_depth"] = depth
		(result["explosive_events"] as Array).append(descriptor.duplicate(true))
		(result["pressure_consequences"] as Array).append(consequence_copy)
		var loads := PressureSystemScript.build_pressure_loads(state, descriptor, context)
		for raw_load in loads:
			if not (raw_load is Dictionary):
				continue
			var load: Dictionary = raw_load
			var kind := str(load.get("kind", ""))
			var load_id := str(load.get("id", ""))
			var amount := float(load.get("amount", 0.0))
			if amount <= 0.0:
				continue
			var damage_context := {
				"weapon": "Pressure load",
				"weapon_id": "pressure_load",
				"source_id": str(descriptor.get("compartment_id", "")),
				"cause": "pressure_load",
				"tick": int(context.get("tick", 0))
			}
			var applied := 0.0
			if kind == "panel":
				var panel_result := apply_panel_damage(state, load_id, amount, damage_context)
				applied = float(panel_result.get("damage", 0.0))
			elif kind == "edge":
				var edge_result := apply_edge_damage(state, load_id, amount, damage_context)
				applied = float(edge_result.get("amount", 0.0))
			elif kind == "module":
				var module_result := apply_module_damage(state, load_id, amount, damage_context)
				applied = float(module_result.get("damage", 0.0))
				for raw_module_event in module_result.get("events", []):
					if not (raw_module_event is Dictionary):
						continue
					var module_event: Dictionary = raw_module_event
					var event_kind := str(module_event.get("kind", ""))
					if event_kind == "tank_ruptured" or event_kind == "fuel_vented":
						(result["fuel_events"] as Array).append(module_event.duplicate(true))
					else:
						(result["module_events"] as Array).append(module_event.duplicate(true))
					(result["system_events"] as Array).append(module_event.duplicate(true))
				for raw_line in module_result.get("log_lines", []):
					(result["system_log_lines"] as Array).append(str(raw_line))
			if applied <= 0.0 and kind != "panel":
				continue
			var load_record: Dictionary = load.duplicate(true)
			load_record["applied"] = applied
			load_record["cascade_depth"] = depth
			(result["pressure_loads"] as Array).append(load_record)
	var has_pending := not (state.get("pending_severed", []) as Array).is_empty()
	if has_pending or bool(state.get("pressure_dirty", false)):
		if depth < max_depth or has_pending:
			var nested := finalize_pending_severing(state, context, depth + 1)
			_merge_finalize_results(result, nested)

static func _systems_enabled_from_config(combat_config: Dictionary) -> bool:
	var systems: Dictionary = combat_config.get("systems", {}) if combat_config.get("systems", {}) is Dictionary else {}
	return bool(systems.get("enabled", true))

static func _systems_config(state: Dictionary) -> Dictionary:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	return combat.get("systems", {}) if combat.get("systems", {}) is Dictionary else {}

static func build_live_snapshot(state: Dictionary) -> ShipDesign:
	var design := ShipDesign.new()
	var source = state.get("design")
	if source != null:
		design.version = source.version
		design.hull_id = source.hull_id
		design.hull_class = source.hull_class
		design.grid_unit = source.grid_unit
		design.design_id = source.design_id
		design.name = source.name
		design.volumetric = source.volumetric
		design.hull_template = source.hull_template
		var source_fatigue = source.get("fatigue")
		if source_fatigue is Dictionary:
			design.fatigue = (source_fatigue as Dictionary).duplicate(true)
	var node_records: Dictionary = state.get("node_records", {})
	for node_id in _sorted_keys(state.get("active_node_ids", {})):
		var node: Dictionary = node_records.get(node_id, {})
		if not node.is_empty():
			design.nodes.append((node as Dictionary).duplicate(true))
	var edge_records: Dictionary = state.get("edge_records", {})
	for edge_id in _sorted_keys(state.get("active_edge_ids", {})):
		var edge: Dictionary = edge_records.get(edge_id, {})
		if not edge.is_empty():
			design.edges.append((edge as Dictionary).duplicate(true))
	var panel_records: Dictionary = state.get("panel_records", {})
	for panel_id in _sorted_keys(state.get("active_panel_ids", {})):
		if str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)) == PANEL_DESTROYED:
			continue
		var panel: Dictionary = panel_records.get(panel_id, {})
		if not panel.is_empty():
			design.panels.append((panel as Dictionary).duplicate(true))
	var module_states: Dictionary = state.get("module_state", {}) if state.get("module_state", {}) is Dictionary else {}
	var node_set: Dictionary = state.get("active_node_ids", {})
	if source != null:
		for raw_module in source.modules:
			if raw_module is Dictionary:
				var source_module: Dictionary = raw_module
				var source_module_id := str(source_module.get("id", ""))
				if str(module_states.get(source_module_id, MODULE_INTACT)) == MODULE_DESTROYED:
					continue
				design.modules.append(source_module.duplicate(true))
	else:
		var module_records: Dictionary = state.get("module_records", {})
		for module_id in _sorted_keys(module_records):
			var module: Dictionary = module_records.get(module_id, {})
			if str(module_states.get(module_id, MODULE_INTACT)) == MODULE_DESTROYED:
				continue
			if not module.is_empty() and node_set.has(str(module.get("node", ""))):
				design.modules.append((module as Dictionary).duplicate(true))
	var link_records: Dictionary = state.get("link_records", {}) if state.get("link_records", {}) is Dictionary else {}
	var raw_links = state.get("link_records", [])
	if raw_links is Array:
		for raw_link in raw_links:
			if raw_link is Dictionary:
				design.links.append((raw_link as Dictionary).duplicate(true))
	design.links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return design

## Vented compartments cannot support powered modules: force online gating off
## for every module located in a vented compartment (runtime-only, deterministic).
static func _apply_vacuum_gating(state: Dictionary, evaluation: Dictionary) -> void:
	var dc = state.get("damage_control_state", null)
	if not (dc is Dictionary):
		return
	var vented: Dictionary = (dc as Dictionary).get("vented_compartments", {}) if (dc as Dictionary).get("vented_compartments", {}) is Dictionary else {}
	if vented.is_empty():
		return
	var module_states: Dictionary = evaluation.get("module_states", {}) if evaluation.get("module_states", {}) is Dictionary else {}
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	var module_compartment: Dictionary = {}
	for raw_compartment_id in topology.get("order", []):
		var compartment_id := str(raw_compartment_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		for raw_module_id in (comp as Dictionary).get("module_ids", []):
			module_compartment[str(raw_module_id)] = compartment_id
	var ids: Array[String] = []
	for raw_id in module_states.keys():
		ids.append(str(raw_id))
	ids.sort()
	for module_id in ids:
		var live = module_states.get(module_id, null)
		if not (live is Dictionary):
			continue
		var compartment_id := str(module_compartment.get(module_id, ""))
		if compartment_id.is_empty() or not vented.has(compartment_id):
			continue
		(live as Dictionary)["online"] = false
		(live as Dictionary)["vacuum"] = true

## Re-evaluates the live resource network on a structural mutation batch and
## emits deterministic offline/online transition events plus grouped log lines.
static func refresh_live_state(state: Dictionary, context: Dictionary = {}, cause_hint: String = "", snapshot = null) -> Dictionary:
	var result := {
		"live_evaluation": state.get("live_evaluation", {}) if state.get("live_evaluation", {}) is Dictionary else {},
		"system_events": [],
		"system_log_lines": []
	}
	if state.is_empty() or not _systems_enabled_from_config(state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}):
		return result
	var live_design = snapshot if snapshot is ShipDesign else build_live_snapshot(state)
	if live_design == null:
		return result
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var data := MaterialLibraryScript.load_config(state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {})
	var eval_links = state.get("link_records", [])
	if not (eval_links is Array):
		eval_links = live_design.links
	var runtime_fuel := FuelSystemScript.fuel_supply_map(state)
	var runtime_blocked: Dictionary = DamageControlSystemScript.runtime_blocked_links(state)
	var evaluation: Dictionary = ResourceNetworkScript.evaluate_live(live_design, eval_links, components, data, runtime_fuel, runtime_blocked)
	_apply_vacuum_gating(state, evaluation)
	var old_states: Dictionary = state.get("module_states", {}) if state.get("module_states", {}) is Dictionary else {}
	var old_links: Dictionary = state.get("link_states", {}) if state.get("link_states", {}) is Dictionary else {}
	var new_link_states: Dictionary = evaluation.get("link_states", {}) if evaluation.get("link_states", {}) is Dictionary else {}
	var fuel_events: Array = []
	var fuel_log_lines: Array = []
	# Structure loss that newly blocks a fuel link ruptures it once (vents line volume + emits event).
	var fuel_links: Array[Dictionary] = []
	var raw_links_for_rupture = state.get("link_records", [])
	if raw_links_for_rupture is Array:
		for raw_link in raw_links_for_rupture:
			if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
				fuel_links.append(raw_link)
	fuel_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	for link in fuel_links:
		var link_id := str(link.get("id", ""))
		if str(old_links.get(link_id, "")) != "active" or str(new_link_states.get(link_id, "")) != "blocked":
			continue
		if DamageControlSystemScript.is_link_blocked_by_isolation(state, link_id):
			continue
		var rupture := FuelSystemScript.rupture_link(state, link_id, {"cause": "structure_loss", "tick": int(context.get("tick", 0))})
		if bool(rupture.get("supply_changed", false)):
			fuel_events.append_array(rupture.get("events", []))
			fuel_log_lines.append_array(rupture.get("log_lines", []))
	var transition := _build_system_transitions(state, live_design, old_states, old_links, evaluation, context, cause_hint)
	state["design"] = live_design
	state["live_evaluation"] = evaluation.duplicate(true)
	state["module_states"] = (evaluation.get("module_states", {}) as Dictionary).duplicate(true)
	state["link_states"] = (evaluation.get("link_states", {}) as Dictionary).duplicate(true)
	result["live_evaluation"] = evaluation
	result["fuel_events"] = fuel_events
	var combined_events: Array = fuel_events.duplicate()
	combined_events.append_array(transition.get("system_events", []))
	var combined_logs: Array = fuel_log_lines.duplicate()
	combined_logs.append_array(transition.get("system_log_lines", []))
	result["system_events"] = combined_events
	result["system_log_lines"] = combined_logs
	return result

static func _duplicate_links(links: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_link in links:
		if raw_link is Dictionary:
			result.append((raw_link as Dictionary).duplicate(true))
	result.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return result

static func _module_category(state: Dictionary, module_id: String) -> String:
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var module: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
	var component_id := str(module.get("type", ""))
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var component: Dictionary = components.get(component_id, {}) if components.get(component_id, {}) is Dictionary else {}
	return str(component.get("category", "utility"))

static func _family_label(category: String) -> String:
	match category:
		"weapon":
			return "Battery"
		"engine":
			return "Drive"
		"shield":
			return "Shield"
		"reactor":
			return "Reactor"
		"fuel_tank":
			return "Fuel tank"
		"crew":
			return "Life support"
		"bridge":
			return "Bridge"
		"armor":
			return "Armor"
		"hardpoint":
			return "Hardpoint"
		"conduit":
			return "Conduit"
		_:
			return "System"

static func _build_system_transitions(state: Dictionary, live_design: ShipDesign, old_states: Dictionary, old_links: Dictionary, evaluation: Dictionary, context: Dictionary, cause_hint: String) -> Dictionary:
	var events: Array[Dictionary] = []
	var event_details: Array[Dictionary] = []
	var new_states: Dictionary = evaluation.get("module_states", {}) if evaluation.get("module_states", {}) is Dictionary else {}
	var new_links: Dictionary = evaluation.get("link_states", {}) if evaluation.get("link_states", {}) is Dictionary else {}
	var tick := int(context.get("tick", 0))
	var link_resource_by_id: Dictionary = {}
	for raw_link in live_design.links:
		if raw_link is Dictionary:
			link_resource_by_id[str((raw_link as Dictionary).get("id", ""))] = str((raw_link as Dictionary).get("resource_type", ""))
	var changed_links: Array[Dictionary] = []
	var new_active_links: Array[Dictionary] = []
	var all_link_ids: Array[String] = []
	for id in old_links.keys():
		all_link_ids.append(str(id))
	for id in new_links.keys():
		if not all_link_ids.has(str(id)):
			all_link_ids.append(str(id))
	all_link_ids.sort()
	for link_id in all_link_ids:
		var old_status := str(old_links.get(link_id, ""))
		var new_status := str(new_links.get(link_id, ""))
		if old_status == new_status:
			continue
		var resource := str(link_resource_by_id.get(link_id, ""))
		if old_status == "active" and new_status == "blocked":
			changed_links.append({"id": link_id, "resource_type": resource})
		if new_status == "active" and old_status != "active":
			new_active_links.append({"id": link_id, "resource_type": resource})
	var module_ids: Array[String] = []
	for id in old_states.keys():
		module_ids.append(str(id))
	for id in new_states.keys():
		if not module_ids.has(str(id)):
			module_ids.append(str(id))
	module_ids.sort()
	for module_id in module_ids:
		var old_state: Dictionary = old_states.get(module_id, {}) if old_states.get(module_id, {}) is Dictionary else {}
		var new_state: Dictionary = new_states.get(module_id, {}) if new_states.get(module_id, {}) is Dictionary else {}
		var old_online := bool(old_state.get("online", false)) if not old_state.is_empty() else false
		var new_online := bool(new_state.get("online", false)) if not new_state.is_empty() else false
		if old_online == new_online:
			continue
		if str(state.get("module_state", {}).get(module_id, MODULE_INTACT)) == MODULE_DESTROYED:
			continue
		var category := _module_category(state, module_id)
		var cause := ""
		var link_id := ""
		var resource := ""
		if old_online and not new_online:
			if new_state.is_empty():
				cause = "detached"
			else:
				var lost_power := bool(old_state.get("power", true)) and not bool(new_state.get("power", true))
				var old_fuel = old_state.get("fuel", null)
				var new_fuel = new_state.get("fuel", null)
				var lost_fuel: bool = old_fuel is bool and bool(old_fuel) and not (new_fuel is bool and bool(new_fuel))
				var lost_resources: Array[String] = []
				if lost_power:
					lost_resources.append("power")
				if lost_fuel:
					lost_resources.append("fuel")
				var chosen: Dictionary = {}
				for resource_candidate in lost_resources:
					for raw_changed in changed_links:
						var changed: Dictionary = raw_changed
						if str(changed.get("resource_type", "")) != resource_candidate:
							continue
						var link_record: Dictionary = {}
						for raw_link in live_design.links:
							if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == str(changed.get("id", "")):
								link_record = raw_link
								break
						if not link_record.is_empty() and (str(link_record.get("from_part", "")) == module_id or str(link_record.get("to_part", "")) == module_id):
							chosen = changed
							break
					if not chosen.is_empty():
						break
				if chosen.is_empty() and not changed_links.is_empty():
					for resource_candidate in lost_resources:
						for raw_changed in changed_links:
							if str((raw_changed as Dictionary).get("resource_type", "")) == resource_candidate:
								chosen = raw_changed
								break
						if not chosen.is_empty():
							break
				if not chosen.is_empty():
					cause = "route_severed"
					link_id = str(chosen.get("id", ""))
					resource = str(chosen.get("resource_type", ""))
				else:
					cause = "supply_lost"
					resource = lost_resources[0] if not lost_resources.is_empty() else ("fuel" if lost_fuel else "power")
				if cause_hint == "isolated" and resource == "fuel":
					cause = "branch_isolated"
		else:
			cause = "rerouted"
			if cause_hint == "reopened":
				cause = "branch_reopened"
			if cause_hint == "rerouted" and not new_active_links.is_empty():
				for raw_candidate in new_active_links:
					var candidate: Dictionary = raw_candidate
					var link_record: Dictionary = {}
					for raw_link in live_design.links:
						if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == str(candidate.get("id", "")):
							link_record = raw_link
							break
					if not link_record.is_empty() and (str(link_record.get("from_part", "")) == module_id or str(link_record.get("to_part", "")) == module_id):
						link_id = str(candidate.get("id", ""))
						resource = str(candidate.get("resource_type", ""))
						break
		var event := {
			"kind": "module_online" if new_online else "module_offline",
			"module_id": module_id,
			"category": category,
			"cause": cause,
			"tick": tick
		}
		if not link_id.is_empty():
			event["link_id"] = link_id
		events.append(event)
		event_details.append({"event": event, "category": category, "cause": cause, "link_id": link_id, "resource": resource, "online": new_online})
	var systems := _systems_config(state)
	var log_lines: Array[String] = []
	if bool(systems.get("log_transitions", true)):
		var groups: Array[Dictionary] = []
		var group_by_key: Dictionary = {}
		for raw_detail in event_details:
			var detail: Dictionary = raw_detail
			var category_family := _family_label(str(detail.get("category", "")))
			var cause := str(detail.get("cause", ""))
			var link_id := str(detail.get("link_id", ""))
			var online_flag := bool(detail.get("online", false))
			var key := "%s|%s|%s|%s|%s" % ["on" if online_flag else "off", category_family, cause, link_id, str(detail.get("resource", ""))]
			if not group_by_key.has(key):
				var group := {
					"label": category_family,
					"online": online_flag,
					"cause": cause,
					"link_id": link_id,
					"resource": str(detail.get("resource", "")),
					"module_ids": []
				}
				groups.append(group)
				group_by_key[key] = group
			var group_ref: Dictionary = group_by_key[key]
			(group_ref["module_ids"] as Array).append(str((detail.get("event", {}) as Dictionary).get("module_id", "")))
		for raw_group in groups:
			var group: Dictionary = raw_group
			var ids: Array = group.get("module_ids", [])
			ids.sort()
			var label := str(group.get("label", "System"))
			var online_flag := bool(group.get("online", false))
			var cause := str(group.get("cause", ""))
			var resource := str(group.get("resource", ""))
			var link_id := str(group.get("link_id", ""))
			var cause_text := ""
			if online_flag:
				cause_text = "fuel branch reopened" if cause == "branch_reopened" else "damage-control reroute"
			elif cause == "branch_isolated":
				cause_text = "fuel branch isolated by damage control"
			elif cause == "route_severed":
				if resource == "fuel":
					cause_text = "fuel route severed"
				elif not link_id.is_empty():
					cause_text = "power trunk %s severed" % link_id
				else:
					cause_text = "power route severed"
			elif cause == "supply_lost":
				cause_text = "fuel supply lost" if resource == "fuel" else "power supply lost"
			elif cause == "detached":
				cause_text = "section detached"
			else:
				cause_text = "damage-control reroute"
			var state_word := "online" if online_flag else "offline"
			if ids.size() > 1:
				log_lines.append("%s %s: %s \u2014 %s." % [label, state_word, ", ".join(ids), cause_text])
			else:
				log_lines.append("%s %s \u2014 %s." % [label, state_word, cause_text])
	return {"system_events": events, "system_log_lines": log_lines}

static func _compile_island_design(design, state: Dictionary, extra_options: Dictionary = {}) -> Dictionary:
	if design == null:
		return {}
	var options := {
		"config": state.get("shipbuilding_config", {}),
		"components": state.get("components", {}),
		"combat_config": state.get("combat_config", {})
	}
	for key in extra_options.keys():
		options[key] = extra_options[key]
	var hull = state.get("hull", {})
	if hull is Dictionary and not (hull as Dictionary).is_empty():
		var hull_id := str(design.hull_id)
		if hull_id.is_empty():
			hull_id = str((hull as Dictionary).get("id", ""))
		options["hulls"] = {hull_id: hull}
	return BlueprintCompilerScript.compile(design, options)

static func find_islands(state: Dictionary) -> Array[Dictionary]:
	var islands: Array[Dictionary] = []
	if state.is_empty():
		return islands
	var active_nodes: Dictionary = state.get("active_node_ids", {})
	var adjacency: Dictionary = {}
	for node_id in _sorted_keys(active_nodes):
		adjacency[node_id] = []
	for edge_id in _sorted_keys(state.get("active_edge_ids", {})):
		var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
		var node_a := str(record.get("a", ""))
		var node_b := str(record.get("b", ""))
		if not adjacency.has(node_a) or not adjacency.has(node_b):
			continue
		(adjacency[node_a] as Array).append(node_b)
		(adjacency[node_b] as Array).append(node_a)
	for node_id in adjacency.keys():
		(adjacency[node_id] as Array).sort()
	var visited: Dictionary = {}
	var core_id := str(state.get("core_id", ""))
	if adjacency.has(core_id):
		var core_nodes := _bfs_nodes(core_id, adjacency, visited)
		islands.append(_island_for_nodes(state, core_nodes, true))
	var remaining := _sorted_keys(active_nodes)
	for seed in remaining:
		if visited.has(seed):
			continue
		var component := _bfs_nodes(seed, adjacency, visited)
		islands.append(_island_for_nodes(state, component, false))
	return islands

static func _bfs_nodes(start_id: String, adjacency: Dictionary, visited: Dictionary) -> Array[String]:
	var nodes: Array[String] = []
	var queue: Array[String] = [start_id]
	visited[start_id] = true
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		nodes.append(current)
		for raw_neighbor in adjacency.get(current, []):
			var neighbor := str(raw_neighbor)
			if not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)
	nodes.sort()
	return nodes

static func _island_for_nodes(state: Dictionary, nodes: Array[String], is_core: bool) -> Dictionary:
	var node_set: Dictionary = {}
	for node_id in nodes:
		node_set[node_id] = true
	var edges: Array[String] = []
	for edge_id in _sorted_keys(state.get("active_edge_ids", {})):
		var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
		if node_set.has(str(record.get("a", ""))) and node_set.has(str(record.get("b", ""))):
			edges.append(edge_id)
	var edge_set: Dictionary = {}
	for edge_id in edges:
		edge_set[edge_id] = true
	var panels: Array[String] = []
	for panel_id in _sorted_keys(state.get("active_panel_ids", {})):
		var panel_record: Dictionary = state.get("panel_records", {}).get(panel_id, {})
		if edge_set.has(str(panel_record.get("edge", ""))):
			panels.append(panel_id)
	var modules: Array[String] = []
	for module_id in _sorted_keys(state.get("module_records", {})):
		var module: Dictionary = state.get("module_records", {}).get(module_id, {})
		if node_set.has(str(module.get("node", ""))):
			modules.append(module_id)
	return {
		"is_core": is_core,
		"nodes": nodes,
		"node_set": node_set,
		"edges": edges,
		"panels": panels,
		"modules": modules
	}

static func build_island_design(state: Dictionary, island: Dictionary, suffix: String):
	var source = state.get("design")
	var design := ShipDesignScript.new()
	if source != null:
		design.version = source.version
		design.hull_id = source.hull_id
		design.hull_class = source.hull_class
		design.grid_unit = source.grid_unit
		design.design_id = source.design_id if suffix == "core" else "%s_%s" % [source.design_id, suffix]
		design.name = source.name if suffix == "core" else "%s %s" % [source.name, suffix.capitalize()]
	design.assignments = {}
	var nodes: Array[Dictionary] = []
	for raw_node_id in island.get("nodes", []):
		var node_id := str(raw_node_id)
		var node: Dictionary = state.get("node_records", {}).get(node_id, {})
		if not node.is_empty():
			nodes.append(node.duplicate(true))
	nodes.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	design.nodes = nodes
	var edges: Array[Dictionary] = []
	for raw_edge_id in island.get("edges", []):
		var edge_id := str(raw_edge_id)
		var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
		if not record.is_empty():
			edges.append(record.duplicate(true))
	edges.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	design.edges = edges
	var panels: Array[Dictionary] = []
	for raw_panel_id in island.get("panels", []):
		var panel_id := str(raw_panel_id)
		if str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)) == PANEL_DESTROYED:
			continue
		var record: Dictionary = state.get("panel_records", {}).get(panel_id, {})
		if not record.is_empty():
			panels.append(record.duplicate(true))
	panels.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	design.panels = panels
	var modules: Array[Dictionary] = []
	for raw_module_id in island.get("modules", []):
		var module_id := str(raw_module_id)
		if str(state.get("module_state", {}).get(module_id, MODULE_INTACT)) == MODULE_DESTROYED:
			continue
		var record: Dictionary = state.get("module_records", {}).get(module_id, {})
		if not record.is_empty():
			modules.append(record.duplicate(true))
	modules.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	design.modules = modules
	var fatigue: Dictionary = {}
	if source != null:
		var source_fatigue = source.get("fatigue")
		if source_fatigue is Dictionary:
			for edge_id in island.get("edges", []):
				var key := str(edge_id)
				if (source_fatigue as Dictionary).has(key):
					fatigue[key] = float((source_fatigue as Dictionary)[key])
	design.fatigue = fatigue
	var island_modules: Dictionary = {}
	for raw_module in modules:
		island_modules[str((raw_module as Dictionary).get("id", ""))] = true
	var raw_links = state.get("link_records", [])
	if raw_links is Array:
		for raw_link in raw_links:
			if not (raw_link is Dictionary):
				continue
			var link: Dictionary = raw_link
			var from_part := str(link.get("from_part", ""))
			var to_part := str(link.get("to_part", ""))
			if not island_modules.has(from_part) or not island_modules.has(to_part):
				continue
			design.links.append(link.duplicate(true))
	design.links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return design

static func _island_pivot_local(state: Dictionary, island: Dictionary, island_stats: Dictionary) -> Vector3:
	var mass := float(island_stats.get("mass", 0.0))
	if mass > 0.0:
		var center_of_mass: Vector3 = island_stats.get("center_of_mass", Vector3.ZERO)
		return PanelSystemScript.graph_to_combat_vector(center_of_mass)
	var pivot := Vector3.ZERO
	var count := 0
	for raw_node_id in island.get("nodes", []):
		var node: Dictionary = state.get("node_records", {}).get(str(raw_node_id), {})
		if node.is_empty():
			continue
		var graph_position := SkeletonGraphScript.array_to_vector(node.get("pos", []))
		pivot += PanelSystemScript.graph_to_combat_vector(graph_position)
		count += 1
	if count > 0:
		pivot /= float(count)
	return pivot

static func _island_separation_direction(state: Dictionary, island: Dictionary, pivot_local: Vector3, island_index: int) -> Vector3:
	var flat_pivot := Vector3(pivot_local.x, 0.0, pivot_local.z)
	if flat_pivot.length_squared() > 0.0001:
		return flat_pivot.normalized()
	var detachment: Dictionary = state.get("structural_config", {}).get("detachment", {})
	var fallbacks: Array = detachment.get("fallback_separation_directions", [])
	if not fallbacks.is_empty():
		var raw: Array = fallbacks[island_index % fallbacks.size()]
		var direction := _vector_from_raw(raw, Vector3(0.0, 0.0, 1.0))
		if direction.length_squared() > 0.0001:
			return direction.normalized()
	return Vector3(0.0, 0.0, 1.0)

static func _prune_state_to_core(
		state: Dictionary,
		core_island: Dictionary,
		core_design,
		core_stats: Dictionary,
		compiled_geometry: Dictionary = {},
		core_compiled: Dictionary = {}
	) -> void:
	state["design"] = core_design
	state["load_result"] = core_stats.get("load_result", {})
	if not core_compiled.is_empty():
		state["compiled"] = core_compiled
	state["active_node_ids"] = (core_island.get("node_set", {}) as Dictionary).duplicate()
	var active_edges: Dictionary = {}
	for raw_edge_id in core_island.get("edges", []):
		active_edges[str(raw_edge_id)] = true
	state["active_edge_ids"] = active_edges
	var active_panels: Dictionary = {}
	for raw_panel_id in core_island.get("panels", []):
		active_panels[str(raw_panel_id)] = true
	state["active_panel_ids"] = active_panels
	var metrics: Dictionary = compiled_geometry
	if metrics.is_empty():
		metrics = StructuralGeometryScript.build_metrics(
			core_design,
			state.get("shipbuilding_config", {}),
			state.get("combat_config", {})
		)
	state["compiled_geometry"] = metrics
	var new_edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var merged_edge_metrics: Dictionary = (state.get("edge_metrics", {}) as Dictionary).duplicate()
	for edge_id in _sorted_keys(new_edge_metrics):
		merged_edge_metrics[edge_id] = new_edge_metrics[edge_id]
	for edge_id in _sorted_keys(merged_edge_metrics):
		if not new_edge_metrics.has(edge_id) and not bool(state.get("edge_severed", {}).get(edge_id, false)):
			merged_edge_metrics.erase(edge_id)
	state["edge_metrics"] = merged_edge_metrics
	var new_panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	var merged_panel_metrics: Dictionary = (state.get("panel_metrics", {}) as Dictionary).duplicate()
	for panel_id in _sorted_keys(new_panel_metrics):
		merged_panel_metrics[panel_id] = new_panel_metrics[panel_id]
	for panel_id in _sorted_keys(merged_panel_metrics):
		var metric: Dictionary = merged_panel_metrics[panel_id]
		if not merged_edge_metrics.has(str(metric.get("edge", ""))):
			merged_panel_metrics.erase(panel_id)
	state["panel_metrics"] = merged_panel_metrics
	var new_module_metrics: Dictionary = metrics.get("module_metrics", {})
	var merged_module_metrics: Dictionary = (state.get("module_metrics", {}) as Dictionary).duplicate()
	for module_id in _sorted_keys(new_module_metrics):
		merged_module_metrics[module_id] = new_module_metrics[module_id]
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var active_node_set: Dictionary = state.get("active_node_ids", {}) if state.get("active_node_ids", {}) is Dictionary else {}
	for module_id in _sorted_keys(merged_module_metrics):
		var module_record: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
		if not module_record.is_empty() and not active_node_set.has(str(module_record.get("node", ""))):
			merged_module_metrics.erase(module_id)
	state["module_metrics"] = merged_module_metrics
	var overstressed: Dictionary = {}
	for raw_edge_id in state.get("load_result", {}).get("overstressed_edges", []):
		overstressed[str(raw_edge_id)] = true
	var integrity_config: Dictionary = state.get("structural_config", {}).get("integrity", {})
	var overstress_multiplier := float(integrity_config.get("overstress_multiplier", 1.0))
	for edge_id in active_edges.keys():
		var unmodified := float(state.get("edge_base_unmodified", {}).get(edge_id, 0.0))
		var factor := overstress_multiplier if overstressed.has(edge_id) else 1.0
		state["edge_overstress"][edge_id] = factor
		state["edge_base_integrity"][edge_id] = unmodified * factor

static func _edge_for_island(island_nodes: Array, severed_info: Array[Dictionary]) -> String:
	var node_set: Dictionary = {}
	for raw_node_id in island_nodes:
		node_set[str(raw_node_id)] = true
	for info in severed_info:
		var a_in := node_set.has(str(info.get("a", "")))
		var b_in := node_set.has(str(info.get("b", "")))
		if a_in != b_in:
			return str(info.get("edge_id", ""))
	for info in severed_info:
		if node_set.has(str(info.get("a", ""))) or node_set.has(str(info.get("b", ""))):
			return str(info.get("edge_id", ""))
	return ""

static func _severed_info_for(severed_info: Array[Dictionary], edge_id: String) -> Dictionary:
	for info in severed_info:
		if str(info.get("edge_id", "")) == edge_id:
			return info
	if not severed_info.is_empty():
		return severed_info[0]
	return {}

static func compute_detached_motion(
		parent_velocity: Vector3,
		parent_angular_velocity: Vector3,
		parent_origin: Vector3,
		pivot_world: Vector3,
		parent_basis: Basis,
		separation_direction_local: Vector3,
		combat_config: Dictionary,
		island_index: int = 0
	) -> Dictionary:
	var detachment: Dictionary = combat_config.get("structural", {}).get("detachment", {})
	var inherited_linear := parent_velocity + parent_angular_velocity.cross(pivot_world - parent_origin)
	var local_direction := separation_direction_local
	if local_direction.length_squared() <= 0.0001:
		local_direction = Vector3(0.0, 0.0, 1.0)
	local_direction = local_direction.normalized()
	var world_direction := parent_basis * local_direction
	if world_direction.length_squared() <= 0.0001:
		world_direction = local_direction
	world_direction = world_direction.normalized()
	var impulse_speed := maxf(float(detachment.get("separation_impulse", 0.0)), 0.0)
	var separation_velocity := world_direction * impulse_speed
	var axis_raw = detachment.get("separation_spin_axis", [0.35, 0.55, 0.2])
	var spin_axis := _vector_from_raw(axis_raw, Vector3.UP)
	if spin_axis.length_squared() <= 0.0001:
		spin_axis = Vector3.UP
	var world_spin_axis := parent_basis * spin_axis.normalized()
	if world_spin_axis.length_squared() <= 0.0001:
		world_spin_axis = spin_axis.normalized()
	world_spin_axis = world_spin_axis.normalized()
	var spin_sign := 1.0 if island_index % 2 == 0 else -1.0
	var spin_magnitude := maxf(float(detachment.get("separation_spin_rad_per_sec", 0.0)), 0.0) * spin_sign
	var separation_spin := world_spin_axis * spin_magnitude
	return {
		"pivot_world": pivot_world,
		"inherited_linear_velocity": inherited_linear,
		"inherited_angular_velocity": parent_angular_velocity,
		"separation_velocity": separation_velocity,
		"separation_angular_velocity": separation_spin,
		"linear_velocity": inherited_linear + separation_velocity,
		"angular_velocity": parent_angular_velocity + separation_spin
	}

static func format_battle_log_line(
		edge_id: String,
		material: String,
		girder_type: String,
		weapon: String,
		node_ids: Array
	) -> String:
	var node_text := "none"
	if not node_ids.is_empty():
		var sorted_nodes: Array[String] = []
		for raw_node_id in node_ids:
			sorted_nodes.append(str(raw_node_id))
		sorted_nodes.sort()
		node_text = ",".join(sorted_nodes)
	return "Girder %s (%s %s) severed by %s \u2014 section detached: %s" % [
		edge_id, material, girder_type, weapon, node_text
	]

static func format_edge_hover(state: Dictionary, edge_id: String) -> String:
	if state.is_empty() or not state.get("edge_records", {}).has(edge_id):
		return ""
	var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
	var material := str(record.get("material", ""))
	var girder_type := str(record.get("girder_type", ""))
	var base := get_edge_base_integrity(state, edge_id)
	var effective := get_edge_effective_integrity(state, edge_id)
	var current := get_edge_current_integrity(state, edge_id)
	var fatigue_modifier := get_fatigue_modifier(state, edge_id)
	var status := "detached"
	if bool(state.get("edge_severed", {}).get(edge_id, false)):
		status = "severed"
	elif state.get("active_edge_ids", {}).has(edge_id):
		status = "active"
	var last_text := "none"
	var last: Dictionary = state.get("edge_last_damage", {}).get(edge_id, {})
	if not last.is_empty():
		last_text = "%s %.1f dmg" % [str(last.get("weapon", "unknown")), float(last.get("amount", 0.0))]
		var source_id := str(last.get("source_id", ""))
		if not source_id.is_empty():
			last_text += " (%s)" % source_id
	return "Girder %s: material %s, type %s | %s | integrity %.1f / %.1f effective (base %.1f, fatigue -%.0f%%) | last damage: %s" % [
		edge_id,
		material,
		girder_type,
		status,
		current,
		effective,
		base,
		fatigue_modifier * 100.0,
		last_text
	]

static func find_edge_for_ray(state: Dictionary, origin: Vector3, direction: Vector3, max_distance: float) -> Dictionary:
	if state.is_empty() or direction.length_squared() <= EPSILON:
		return {}
	var ray_length := max_distance if max_distance > 0.0 else float(state.get("structural_config", {}).get("geometry", {}).get("default_ray_length", 200.0))
	var hits := StructuralGeometryScript.cast_ray(
		state.get("edge_metrics", {}),
		state.get("panel_metrics", {}),
		state.get("panel_state", {}),
		state.get("active_edge_ids", {}),
		origin,
		direction,
		ray_length
	)
	for raw_hit in hits:
		var hit: Dictionary = raw_hit
		if str(hit.get("kind", "")) == StructuralGeometryScript.KIND_EDGE:
			return {
				"edge_id": str(hit.get("id", "")),
				"distance": float(hit.get("distance", 0.0)),
				"hit": hit
			}
	return {}

static func _edge_snapshot(state: Dictionary, edge_id: String) -> Dictionary:
	return {
		"edge_id": edge_id,
		"active": state.get("active_edge_ids", {}).has(edge_id),
		"severed": bool(state.get("edge_severed", {}).get(edge_id, false)),
		"material": str(state.get("edge_records", {}).get(edge_id, {}).get("material", "")),
		"girder_type": str(state.get("edge_records", {}).get(edge_id, {}).get("girder_type", "")),
		"base_integrity": get_edge_base_integrity(state, edge_id),
		"effective_integrity": get_edge_effective_integrity(state, edge_id),
		"current_integrity": get_edge_current_integrity(state, edge_id),
		"fatigue_modifier": get_fatigue_modifier(state, edge_id),
		"last_damage": (state.get("edge_last_damage", {}).get(edge_id, {}) as Dictionary).duplicate(true)
	}

static func _panel_snapshot(state: Dictionary, panel_id: String) -> Dictionary:
	return {
		"panel_id": panel_id,
		"state": str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)),
		"integrity": float(state.get("panel_integrity", {}).get(panel_id, 0.0)),
		"base_integrity": float(state.get("panel_base_integrity", {}).get(panel_id, 0.0)),
		"last_damage": (state.get("panel_last_damage", {}).get(panel_id, {}) as Dictionary).duplicate(true)
	}

static func get_edge_debug_data(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state.is_empty():
		return result
	var metrics: Dictionary = state.get("edge_metrics", {})
	for edge_id in _sorted_keys(metrics):
		var metric: Dictionary = metrics[edge_id]
		result.append({
			"edge_id": edge_id,
			"active": state.get("active_edge_ids", {}).has(edge_id),
			"severed": bool(state.get("edge_severed", {}).get(edge_id, false)),
			"a": metric.get("a", Vector3.ZERO),
			"b": metric.get("b", Vector3.ZERO),
			"center": metric.get("center", Vector3.ZERO),
			"basis": metric.get("basis", Basis.IDENTITY),
			"half_extents": metric.get("half_extents", Vector3.ZERO),
			"material": str(metric.get("material", state.get("edge_records", {}).get(edge_id, {}).get("material", ""))),
			"girder_type": str(metric.get("girder_type", state.get("edge_records", {}).get(edge_id, {}).get("girder_type", ""))),
			"base_integrity": get_edge_base_integrity(state, edge_id),
			"effective_integrity": get_edge_effective_integrity(state, edge_id),
			"current_integrity": get_edge_current_integrity(state, edge_id),
			"ratio": get_edge_integrity_ratio(state, edge_id),
			"fatigue_modifier": get_fatigue_modifier(state, edge_id),
			"last_damage": (state.get("edge_last_damage", {}).get(edge_id, {}) as Dictionary).duplicate(true)
		})
	return result

static func get_panel_debug_data(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state.is_empty():
		return result
	var metrics: Dictionary = state.get("panel_metrics", {})
	for panel_id in _sorted_keys(metrics):
		var metric: Dictionary = metrics[panel_id]
		result.append({
			"panel_id": panel_id,
			"edge": str(metric.get("edge", "")),
			"state": str(state.get("panel_state", {}).get(panel_id, PANEL_INTACT)),
			"integrity": float(state.get("panel_integrity", {}).get(panel_id, 0.0)),
			"base_integrity": float(state.get("panel_base_integrity", {}).get(panel_id, 0.0)),
			"ratio": get_panel_integrity_ratio(state, panel_id),
			"center": metric.get("center", Vector3.ZERO),
			"normal": metric.get("normal", Vector3.FORWARD),
			"primary_arc": str(metric.get("primary_arc", "")),
			"corners": StructuralGeometryScript.panel_corners(metric),
			"last_damage": (state.get("panel_last_damage", {}).get(panel_id, {}) as Dictionary).duplicate(true)
		})
	return result

static func get_module_debug_data(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state.is_empty():
		return result
	var metrics: Dictionary = state.get("module_metrics", {})
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	for module_id in _sorted_keys(metrics):
		var metric: Dictionary = metrics[module_id]
		var module_state_name := str(state.get("module_state", {}).get(module_id, MODULE_INTACT))
		var entry := {
			"module_id": module_id,
			"node": str(metric.get("node", "")),
			"type": str(metric.get("type", "")),
			"category": str(metric.get("category", _module_category(state, module_id))),
			"state": module_state_name,
			"integrity": float(state.get("module_integrity", {}).get(module_id, 0.0)),
			"base_integrity": float(state.get("module_base_integrity", {}).get(module_id, 0.0)),
			"ratio": get_module_integrity_ratio(state, module_id),
			"center": metric.get("center", Vector3.ZERO),
			"basis": metric.get("basis", Basis.IDENTITY),
			"half_extents": metric.get("half_extents", Vector3.ZERO),
			"primary_arc": str(metric.get("primary_arc", "")),
			"last_damage": (state.get("module_last_damage", {}).get(module_id, {}) as Dictionary).duplicate(true)
		}
		if tanks.has(module_id):
			var tank: Dictionary = tanks.get(module_id, {})
			entry["tank"] = {
				"amount": float(tank.get("amount", 0.0)),
				"capacity": float(tank.get("capacity", 0.0)),
				"opening_area": float(tank.get("opening_area", 0.0)),
				"venting": bool(tank.get("venting", false)),
				"destroyed": bool(tank.get("destroyed", false))
			}
		result.append(entry)
	return result

static func get_island_debug_data(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state.is_empty():
		return result
	var node_positions: Dictionary = {}
	var node_records: Dictionary = state.get("node_records", {})
	for raw_node_id in _sorted_keys(node_records):
		var node_id := str(raw_node_id)
		var node: Dictionary = node_records[node_id]
		node_positions[node_id] = PanelSystemScript.graph_to_combat_vector(
			SkeletonGraphScript.array_to_vector(node.get("pos", []))
		)
	for raw_island in state.get("last_islands", []):
		if not (raw_island is Dictionary):
			continue
		var island: Dictionary = raw_island
		var nodes: Array[Dictionary] = []
		for raw_node_id in island.get("nodes", []):
			var node_id := str(raw_node_id)
			var position: Vector3 = node_positions.get(node_id, Vector3.ZERO)
			nodes.append({"node_id": node_id, "position": position})
		var edges: Array[Dictionary] = []
		for raw_edge_id in island.get("edges", []):
			var edge_id := str(raw_edge_id)
			var record: Dictionary = state.get("edge_records", {}).get(edge_id, {})
			var a_id := str(record.get("a", ""))
			var b_id := str(record.get("b", ""))
			if not node_positions.has(a_id) or not node_positions.has(b_id):
				continue
			edges.append({
				"edge_id": edge_id,
				"a": node_positions[a_id],
				"b": node_positions[b_id]
			})
		result.append({
			"index": result.size(),
			"is_core": bool(island.get("is_core", false)),
			"node_ids": (island.get("nodes", []) as Array).duplicate(),
			"nodes": nodes,
			"edges": edges
		})
	return result

static func _vector_from_raw(raw, fallback: Vector3) -> Vector3:
	if raw is Vector3:
		return raw
	if raw is Array and raw.size() >= 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return fallback
