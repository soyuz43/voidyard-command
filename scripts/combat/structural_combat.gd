class_name StructuralCombat
extends RefCounted

const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")

const EPSILON := 0.000001
const PANEL_INTACT := "intact"
const PANEL_BREACHED := "breached"
const PANEL_DESTROYED := "destroyed"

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
	var metrics: Dictionary = compiled_geometry if not compiled_geometry.is_empty() else StructuralGeometryScript.build_metrics(design, data, combat_config)
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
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
	return {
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
		"pending_severed": [],
		"last_islands": [],
		"event_sequence": 0,
		"next_section_serial": 0
	}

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
	var event := _damage_event(state, amount, context)
	state["panel_last_damage"][panel_id] = {
		"weapon": str(event.get("weapon", "unknown")),
		"weapon_id": str(event.get("weapon_id", "")),
		"source_id": str(event.get("source_id", "")),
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
		"damage_remaining": 0.0,
		"first_hit_distance": INF,
		"penetrated": false,
		"stopped": false,
		"severed_edges": [],
		"detached_sections": [],
		"islands": [],
		"battle_log_lines": [],
		"has_detachment": false,
		"impact_events": []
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
			impact_arc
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
					remaining_damage = 0.0
					break
				var ap_after := maxf(0.0, ap_at_armor - armor_class)
				var retention := retention_floor
				if ap_at_armor > EPSILON:
					retention = clampf(ap_after / ap_at_armor, retention_floor, retention_cap)
				else:
					retention = clampf(0.0, retention_floor, retention_cap)
				var panel_result := apply_panel_damage(state, hit_id, remaining_damage, context)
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
		else:
			break
		var advance_local := local_exit + advance_epsilon
		if advance_local <= EPSILON or advance_local > remaining_distance:
			break
		distance_offset += advance_local
		remaining_distance -= advance_local
		ray_origin += ray_direction * advance_local
	summary["damage_remaining"] = remaining_damage
	if finalize and not (state.get("pending_severed", []) as Array).is_empty():
		var severing := finalize_pending_severing(state, context)
		summary["severed_edges"] = severing.get("severed_edges", [])
		summary["detached_sections"] = severing.get("detached_sections", [])
		summary["islands"] = severing.get("islands", [])
		summary["battle_log_lines"] = severing.get("battle_log_lines", [])
		summary["has_detachment"] = bool(severing.get("has_detachment", false))
		if severing.has("core_design"):
			summary["core_design"] = severing.get("core_design")
		if severing.has("core_stats"):
			summary["core_stats"] = severing.get("core_stats")
		if severing.has("core_compiled"):
			summary["core_compiled"] = severing.get("core_compiled")
		if severing.has("core_geometry"):
			summary["core_geometry"] = severing.get("core_geometry")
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

static func finalize_pending_severing(state: Dictionary, context: Dictionary = {}) -> Dictionary:
	var result := {
		"severed_edges": [],
		"islands": [],
		"detached_sections": [],
		"battle_log_lines": [],
		"has_detachment": false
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
		return result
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
		var core_compiled := _compile_island_design(core_design, state)
		var core_stats: Dictionary = core_compiled.get("stats", {})
		if core_stats.is_empty():
			core_stats = ShipCalculatorScript.calculate_design(
				state.get("hull", {}),
				core_design,
				state.get("components", {}),
				state.get("combat_config", {}),
				state.get("shipbuilding_config", {})
			)
		var core_geometry: Dictionary = core_compiled.get("geometry", {})
		result["core_design"] = core_design
		result["core_stats"] = core_stats
		result["core_compiled"] = core_compiled
		result["core_geometry"] = core_geometry
		_prune_state_to_core(state, core_island, core_design, core_stats, core_geometry, core_compiled)
	return result

static func _compile_island_design(design, state: Dictionary) -> Dictionary:
	if design == null:
		return {}
	var options := {
		"config": state.get("shipbuilding_config", {}),
		"components": state.get("components", {}),
		"combat_config": state.get("combat_config", {})
	}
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
