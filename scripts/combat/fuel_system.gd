class_name FuelSystem
extends RefCounted

## Pure deterministic runtime fuel model: per-tank inventory, breach venting
## through the shared 0.13.0 orifice-area function, destroyed-tank dump burst,
## and fuel-link rupture state. Runtime-only; never serialized into blueprints
## or design records. No RNG draws and no new rigid bodies.

const EPSILON := 0.000001
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")

static func fuel_config(state: Dictionary) -> Dictionary:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	var fuel = combat.get("fuel_runtime", {})
	return fuel if fuel is Dictionary else {}

static func is_enabled(state: Dictionary) -> bool:
	return bool(fuel_config(state).get("enabled", false))

static func empty_state() -> Dictionary:
	return {
		"enabled": false,
		"tanks": {},
		"active_tanks": [],
		"link_ruptures": {},
		"total_vented": 0.0,
		"total_lost": 0.0,
		"line_vented": 0.0,
		"total_released": 0.0,
		"retained_in_compartments": 0.0,
		"vented_outside": 0.0
	}

static func initialize_state(state: Dictionary) -> Dictionary:
	if state.is_empty() or not is_enabled(state):
		return empty_state()
	var config := fuel_config(state)
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var module_base: Dictionary = state.get("module_base_integrity", {}) if state.get("module_base_integrity", {}) is Dictionary else {}
	var module_integrity: Dictionary = state.get("module_integrity", {}) if state.get("module_integrity", {}) is Dictionary else {}
	var tanks: Dictionary = {}
	var ids: Array[String] = []
	for raw_id in module_records.keys():
		ids.append(str(raw_id))
	ids.sort()
	for module_id in ids:
		var module: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
		var component: Dictionary = components.get(str(module.get("type", "")), {}) if components.get(str(module.get("type", "")), {}) is Dictionary else {}
		if str(component.get("category", "")) != "fuel_tank":
			continue
		var capacity := maxf(float(component.get("fuel_capacity", 0.0)), 0.0)
		var metric: Dictionary = module_metrics.get(module_id, {}) if module_metrics.get(module_id, {}) is Dictionary else {}
		var dimensions: Vector3 = metric.get("dimensions", Vector3(0.7, 0.35, 0.8))
		var full_area := maxf(dimensions.x * dimensions.y, maxf(dimensions.x * dimensions.z, dimensions.y * dimensions.z))
		full_area = maxf(full_area, 0.01)
		var base := maxf(float(module_base.get(module_id, 1.0)), 0.0)
		var current := maxf(float(module_integrity.get(module_id, base)), 0.0)
		tanks[module_id] = {
			"tank_id": module_id,
			"module_id": module_id,
			"capacity": capacity,
			"amount": capacity,
			"integrity": current,
			"integrity_base": base,
			"opening_area": 0.0,
			"full_area": full_area,
			"vented": 0.0,
			"reported_vented": 0.0,
			"venting": false,
			"destroyed": false,
			"ruptured": false
		}
	return {
		"enabled": true,
		"tanks": tanks,
		"active_tanks": [],
		"link_ruptures": {},
		"total_vented": 0.0,
		"total_lost": 0.0,
		"line_vented": 0.0,
		"total_released": 0.0,
		"retained_in_compartments": 0.0,
		"vented_outside": 0.0,
		"burned_in_fire": 0.0,
		"venting_end_tonnes": maxf(float(config.get("venting_end_tonnes", 0.0005)), 0.0)
	}

static func _release_point_for_tank(state: Dictionary, tank_id: String) -> Vector3:
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var metric: Dictionary = module_metrics.get(tank_id, {}) if module_metrics.get(tank_id, {}) is Dictionary else {}
	return metric.get("center", Vector3.ZERO) if metric is Dictionary else Vector3.ZERO

static func _release_point_for_link(state: Dictionary, link: Dictionary) -> Vector3:
	var data := MaterialLibraryScript.load_config(state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {})
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	var cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(link, data)
	if cells.is_empty():
		return Vector3.ZERO
	var cell: Vector3i = cells[cells.size() / 2]
	return Vector3(float(cell.z) * grid_unit, float(cell.y) * grid_unit, -float(cell.x) * grid_unit)

## Accounts a tank/line release exactly once against supply loss. When damage
## control is enabled, the release is localized to a compartment (retained) or
## vented outside; retained->outside venting never increments total_lost again.
static func _account_release(state: Dictionary, fuel: Dictionary, amount: float, point_local: Vector3) -> Dictionary:
	if amount <= EPSILON:
		return {"compartment_id": "", "exterior": true, "amount": 0.0}
	fuel["total_lost"] = float(fuel.get("total_lost", 0.0)) + amount
	fuel["total_released"] = float(fuel.get("total_released", 0.0)) + amount
	if not DamageControlSystemScript.is_enabled(state):
		fuel["total_vented"] = float(fuel.get("total_vented", 0.0)) + amount
		fuel["vented_outside"] = float(fuel.get("vented_outside", 0.0)) + amount
		return {"compartment_id": "", "exterior": true, "amount": amount}
	var location: Dictionary = DamageControlSystemScript.localize_release(state, amount, point_local)
	if bool(location.get("exterior", true)):
		fuel["vented_outside"] = float(fuel.get("vented_outside", 0.0)) + amount
		fuel["total_vented"] = float(fuel.get("vented_outside", 0.0))
	else:
		fuel["retained_in_compartments"] = float(fuel.get("retained_in_compartments", 0.0)) + amount
	return location

static func _ignition_for_release(state: Dictionary, location: Dictionary, context: Dictionary) -> Dictionary:
	if not bool(context.get("ignition_event", false)):
		return {"events": [], "log_lines": []}
	if bool(location.get("exterior", true)):
		return {"events": [], "log_lines": []}
	var compartment_id := str(location.get("compartment_id", ""))
	if compartment_id.is_empty():
		return {"events": [], "log_lines": []}
	return DamageControlSystemScript.ignite_compartment(state, compartment_id, {
		"cause": str(context.get("cause", "weapon_impact")),
		"tick": int(context.get("tick", 0))
	})

static func tank_amount_snapshot(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in tanks.keys():
		ids.append(str(raw_id))
	ids.sort()
	for tank_id in ids:
		var tank: Dictionary = tanks.get(tank_id, {}) if tanks.get(tank_id, {}) is Dictionary else {}
		result[tank_id] = maxf(float(tank.get("amount", 0.0)), 0.0)
	return result

static func fuel_supply_map(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	for raw_id in tanks.keys():
		var tank: Dictionary = tanks.get(raw_id, {}) if tanks.get(raw_id, {}) is Dictionary else {}
		if bool(tank.get("destroyed", false)):
			result[str(raw_id)] = 0.0
		else:
			result[str(raw_id)] = maxf(float(tank.get("amount", 0.0)), 0.0)
	return result

static func _add_active_tank(fuel: Dictionary, tank_id: String) -> void:
	var active: Array = fuel.get("active_tanks", [])
	if active.has(tank_id):
		return
	active.append(tank_id)
	active.sort()
	fuel["active_tanks"] = active

static func _remove_active_tank(fuel: Dictionary, tank_id: String) -> void:
	var active: Array = fuel.get("active_tanks", [])
	var index := active.find(tank_id)
	if index >= 0:
		active.remove_at(index)
	fuel["active_tanks"] = active

static func on_module_state_changed(
		state: Dictionary,
		module_id: String,
		previous_state: String,
		new_state: String,
		context: Dictionary = {}
	) -> Dictionary:
	var result := {"events": [], "log_lines": [], "supply_changed": false}
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	if fuel.is_empty():
		return result
	var tanks = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	if not tanks.has(module_id):
		return result
	var tank: Dictionary = tanks.get(module_id, {})
	var config := fuel_config(state)
	var tick := int(context.get("tick", 0))
	var cause := "pressure_load" if str(context.get("cause", "")) == "pressure_load" else "weapon_impact"
	var module_integrity: Dictionary = state.get("module_integrity", {}) if state.get("module_integrity", {}) is Dictionary else {}
	var integrity := maxf(float(module_integrity.get(module_id, tank.get("integrity", 0.0))), 0.0)
	tank["integrity"] = integrity
	var ending := maxf(float(fuel.get("venting_end_tonnes", config.get("venting_end_tonnes", 0.0005))), 0.0)
	if new_state == "destroyed":
		var full_area := maxf(float(tank.get("full_area", 0.0)), 0.01)
		if not bool(tank.get("ruptured", false)):
			tank["ruptured"] = true
			(result["events"] as Array).append({
				"kind": "tank_ruptured",
				"module_id": module_id,
				"tank_id": module_id,
				"category": "fuel_tank",
				"cause": cause,
				"opening_area": full_area,
				"amount": float(tank.get("amount", 0.0)),
				"capacity": float(tank.get("capacity", 0.0)),
				"tick": tick
			})
		var dumped := maxf(float(tank.get("amount", 0.0)), 0.0)
		tank["amount"] = 0.0
		tank["opening_area"] = full_area
		tank["destroyed"] = true
		tank["venting"] = false
		tank["vented"] = float(tank.get("vented", 0.0)) + dumped
		tank["reported_vented"] = float(tank.get("vented", 0.0))
		_remove_active_tank(fuel, module_id)
		var burst_location := _account_release(state, fuel, dumped, _release_point_for_tank(state, module_id))
		var burst_ignited := _ignition_for_release(state, burst_location, context)
		if dumped > EPSILON:
			var burst_event := {
				"kind": "fuel_vented",
				"phase": "burst",
				"loss_kind": "burst",
				"module_id": module_id,
				"tank_id": module_id,
				"amount": dumped,
				"remaining": 0.0,
				"vented": float(tank.get("vented", 0.0)),
				"total_vented": float(fuel.get("total_vented", 0.0)),
				"total_lost": float(fuel.get("total_lost", 0.0)),
				"release_location": str(burst_location.get("compartment_id", "")),
				"disposition": "exterior" if bool(burst_location.get("exterior", true)) else "retained",
				"tick": tick
			}
			(result["events"] as Array).append(burst_event)
			(result["log_lines"] as Array).append("Fuel tank %s destroyed \u2014 dumped %.2f t fuel (%s)." % [module_id, dumped, "vented outside" if bool(burst_location.get("exterior", true)) else "retained in compartment %s" % str(burst_location.get("compartment_id", ""))])
			(result["events"] as Array).append_array(burst_ignited.get("events", []))
			(result["log_lines"] as Array).append_array(burst_ignited.get("log_lines", []))
		else:
			(result["events"] as Array).append_array(burst_ignited.get("events", []))
			(result["log_lines"] as Array).append_array(burst_ignited.get("log_lines", []))
		result["supply_changed"] = true
	elif new_state == "breached":
		var base := maxf(float(tank.get("integrity_base", 0.0)), 0.0)
		var damage_fraction := 1.0 if base <= EPSILON else clampf(1.0 - integrity / base, 0.0, 1.0)
		var full_area := maxf(float(tank.get("full_area", 0.0)), 0.01)
		var area := PressureSystemScript.breach_opening_area(full_area, damage_fraction, config)
		tank["opening_area"] = area
		if previous_state == "intact" or not bool(tank.get("ruptured", false)):
			tank["ruptured"] = true
			var tank_location := DamageControlSystemScript.resolve_release_location(state, _release_point_for_tank(state, module_id))
			(result["events"] as Array).append({
				"kind": "tank_ruptured",
				"module_id": module_id,
				"tank_id": module_id,
				"category": "fuel_tank",
				"cause": cause,
				"opening_area": area,
				"amount": float(tank.get("amount", 0.0)),
				"capacity": float(tank.get("capacity", 0.0)),
				"release_location": str(tank_location.get("compartment_id", "")),
				"tick": tick
			})
			if float(tank.get("amount", 0.0)) > ending:
				tank["venting"] = true
				_add_active_tank(fuel, module_id)
				var start_ignition := _ignition_for_release(state, tank_location, context)
				(result["events"] as Array).append({
					"kind": "fuel_vented",
					"phase": "start",
					"loss_kind": "start",
					"module_id": module_id,
					"tank_id": module_id,
					"amount": 0.0,
					"remaining": float(tank.get("amount", 0.0)),
					"opening_area": area,
					"vented": float(tank.get("vented", 0.0)),
					"total_vented": float(fuel.get("total_vented", 0.0)),
					"total_lost": float(fuel.get("total_lost", 0.0)),
					"release_location": str(tank_location.get("compartment_id", "")),
					"tick": tick
				})
				(result["events"] as Array).append_array(start_ignition.get("events", []))
				(result["log_lines"] as Array).append("Fuel tank %s ruptured \u2014 venting started (opening %.2f m2)." % [module_id, area])
				(result["log_lines"] as Array).append_array(start_ignition.get("log_lines", []))
			else:
				(result["log_lines"] as Array).append("Fuel tank %s ruptured (opening %.2f m2)." % [module_id, area])
	return result

static func tick(state: Dictionary, delta: float, tick_index: int = 0) -> Dictionary:
	var result := {"events": [], "log_lines": [], "supply_changed": false}
	if state.is_empty() or delta <= 0.0 or not is_enabled(state):
		return result
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	if fuel.is_empty():
		return result
	var active: Array = fuel.get("active_tanks", []) if fuel.get("active_tanks", []) is Array else []
	if active.is_empty():
		return result
	var tanks: Dictionary = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	var config := fuel_config(state)
	var conductance := maxf(float(config.get("tank_conductance", 0.0)), 0.0)
	var ending := maxf(float(fuel.get("venting_end_tonnes", config.get("venting_end_tonnes", 0.0005))), 0.0)
	var empty_eps := maxf(float(config.get("empty_epsilon", 0.0001)), 0.0)
	var finished: Array[String] = []
	var active_ids: Array[String] = []
	for raw_id in active:
		active_ids.append(str(raw_id))
	active_ids.sort()
	for tank_id in active_ids:
		var tank = tanks.get(tank_id, null)
		if not (tank is Dictionary):
			finished.append(tank_id)
			continue
		var tank_ref: Dictionary = tank
		if bool(tank_ref.get("destroyed", false)) or not bool(tank_ref.get("venting", false)):
			finished.append(tank_id)
			continue
		var opening_area := maxf(float(tank_ref.get("opening_area", 0.0)), 0.0)
		var capacity := maxf(float(tank_ref.get("capacity", 0.0)), EPSILON)
		var amount := maxf(float(tank_ref.get("amount", 0.0)), 0.0)
		if opening_area <= EPSILON or amount <= ending:
			_finish_venting_tank(state, fuel, tank_ref, tank_id, tick_index, ending, empty_eps, result)
			finished.append(tank_id)
			continue
		var next_amount := amount * exp(-conductance * opening_area / capacity * delta)
		var removed := maxf(amount - next_amount, 0.0)
		tank_ref["amount"] = next_amount
		tank_ref["vented"] = float(tank_ref.get("vented", 0.0)) + removed
		_account_release(state, fuel, removed, _release_point_for_tank(state, tank_id))
		if next_amount <= ending:
			tank_ref["amount"] = 0.0
			_finish_venting_tank(state, fuel, tank_ref, tank_id, tick_index, ending, empty_eps, result)
			finished.append(tank_id)
	for tank_id in finished:
		_remove_active_tank(fuel, tank_id)
	return result

static func _finish_venting_tank(
		state: Dictionary,
		fuel: Dictionary,
		tank: Dictionary,
		tank_id: String,
		tick_index: int,
		ending: float,
		empty_eps: float,
		result: Dictionary
	) -> void:
	tank["venting"] = false
	if float(tank.get("amount", 0.0)) <= ending + empty_eps:
		var leftover := maxf(float(tank.get("amount", 0.0)), 0.0)
		if leftover > EPSILON:
			tank["amount"] = 0.0
			tank["vented"] = float(tank.get("vented", 0.0)) + leftover
			_account_release(state, fuel, leftover, _release_point_for_tank(state, tank_id))
		tank["amount"] = 0.0
		var vented_total := float(tank.get("vented", 0.0))
		var delta_reported := maxf(vented_total - float(tank.get("reported_vented", 0.0)), 0.0)
		tank["reported_vented"] = vented_total
		var end_location := DamageControlSystemScript.resolve_release_location(state, _release_point_for_tank(state, tank_id))
		(result["events"] as Array).append({
			"kind": "fuel_vented",
			"phase": "end",
			"loss_kind": "vent",
			"module_id": tank_id,
			"tank_id": tank_id,
			"amount": delta_reported,
			"remaining": 0.0,
			"vented": vented_total,
			"total_vented": float(fuel.get("total_vented", 0.0)),
			"total_lost": float(fuel.get("total_lost", 0.0)),
			"release_location": str(end_location.get("compartment_id", "")),
			"tick": tick_index
		})
		(result["log_lines"] as Array).append("Fuel tank %s vented dry \u2014 %.2f t lost." % [tank_id, vented_total])
		result["supply_changed"] = true

static func rupture_link(state: Dictionary, link_id: String, context: Dictionary = {}) -> Dictionary:
	var result := {"events": [], "log_lines": [], "supply_changed": false}
	if state.is_empty() or link_id.is_empty() or not is_enabled(state):
		return result
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	if fuel.is_empty():
		return result
	var ruptures: Dictionary = fuel.get("link_ruptures", {}) if fuel.get("link_ruptures", {}) is Dictionary else {}
	if ruptures.has(link_id):
		return result
	var link: Dictionary = {}
	var raw_links = state.get("link_records", [])
	if raw_links is Array:
		for raw_link in raw_links:
			if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == link_id:
				link = raw_link
				break
	if link.is_empty():
		return result
	var config := fuel_config(state)
	var tick := int(context.get("tick", 0))
	var cause := str(context.get("cause", "ray_impact"))
	var line_volume := maxf(float(config.get("line_volume_tonnes", 0.0)), 0.0)
	ruptures[link_id] = {
		"link_id": link_id,
		"resource_type": str(link.get("resource_type", "")),
		"cause": cause,
		"tick": tick,
		"amount": line_volume
	}
	fuel["link_ruptures"] = ruptures
	fuel["line_vented"] = float(fuel.get("line_vented", 0.0)) + line_volume
	var line_location := _account_release(state, fuel, line_volume, _release_point_for_link(state, link))
	var line_ignition := _ignition_for_release(state, line_location, {
		"ignition_event": str(cause) == "ray_impact" or str(cause) == "weapon_impact",
		"cause": cause,
		"tick": tick
	})
	var blocked: Dictionary = state.get("ruptured_link_ids", {}) if state.get("ruptured_link_ids", {}) is Dictionary else {}
	blocked[link_id] = true
	state["ruptured_link_ids"] = blocked
	(result["events"] as Array).append({
		"kind": "fuel_link_ruptured",
		"link_id": link_id,
		"resource_type": str(link.get("resource_type", "fuel")),
		"cause": cause,
		"amount": line_volume,
		"release_location": str(line_location.get("compartment_id", "")),
		"disposition": "exterior" if bool(line_location.get("exterior", true)) else "retained",
		"tick": tick
	})
	if line_volume > EPSILON:
		(result["events"] as Array).append({
			"kind": "fuel_vented",
			"phase": "link",
			"loss_kind": "link",
			"link_id": link_id,
			"amount": line_volume,
			"remaining": 0.0,
			"total_vented": float(fuel.get("total_vented", 0.0)),
			"total_lost": float(fuel.get("total_lost", 0.0)),
			"release_location": str(line_location.get("compartment_id", "")),
			"disposition": "exterior" if bool(line_location.get("exterior", true)) else "retained",
			"tick": tick
		})
	(result["events"] as Array).append_array(line_ignition.get("events", []))
	(result["log_lines"] as Array).append("Fuel link %s ruptured \u2014 vented %.2f t; route blocked." % [link_id, line_volume])
	(result["log_lines"] as Array).append_array(line_ignition.get("log_lines", []))
	result["supply_changed"] = true
	return result

static func detect_ray_link_hits(
		state: Dictionary,
		origin_local: Vector3,
		direction_local: Vector3,
		max_distance: float,
		context: Dictionary = {}
	) -> Dictionary:
	var result := {"events": [], "log_lines": [], "ruptured_links": []}
	if state.is_empty() or max_distance <= 0.0 or direction_local.length_squared() <= EPSILON or not is_enabled(state):
		return result
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	if fuel.is_empty():
		return result
	# Graph space and combat space share the same metric distance; transform the
	# local ray back into blueprint coordinates for path cell checks.
	var graph_origin := Vector3(-origin_local.z, origin_local.y, origin_local.x)
	var graph_direction := Vector3(-direction_local.z, direction_local.y, direction_local.x).normalized()
	var data := MaterialLibraryScript.load_config(state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {})
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	var half_extents := Vector3.ONE * (grid_unit * 0.5)
	var link_states: Dictionary = state.get("link_states", {}) if state.get("link_states", {}) is Dictionary else {}
	var raw_links = state.get("link_records", [])
	if not (raw_links is Array):
		return result
	var link_records: Array[Dictionary] = []
	for raw_link in raw_links:
		if raw_link is Dictionary:
			link_records.append(raw_link)
	link_records.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	var hits: Array[Dictionary] = []
	for link in link_records:
		var link_id := str(link.get("id", ""))
		if link_id.is_empty() or str(link.get("resource_type", "")) != "fuel":
			continue
		if str(link_states.get(link_id, "active")) != "active":
			continue
		var cells := ResourceNetworkScript.link_path_cells(link, data)
		var best_distance := INF
		for cell in cells:
			var cell_center := Vector3(float(cell.x), float(cell.y), float(cell.z)) * grid_unit
			var hit := StructuralGeometryScript.ray_obb(
				graph_origin, graph_direction, cell_center, Basis.IDENTITY, half_extents, max_distance
			)
			if hit.is_empty():
				continue
			best_distance = minf(best_distance, float(hit.get("distance", INF)))
		if best_distance < INF:
			hits.append({"link_id": link_id, "distance": best_distance})
	hits.sort_custom(func(first, second):
		if absf(float(first.get("distance", 0.0)) - float(second.get("distance", 0.0))) > 0.0001:
			return float(first.get("distance", 0.0)) < float(second.get("distance", 0.0))
		return str(first.get("link_id", "")) < str(second.get("link_id", ""))
	)
	for raw_hit in hits:
		var link_id := str((raw_hit as Dictionary).get("link_id", ""))
		if (result["ruptured_links"] as Array).has(link_id):
			continue
		var rupture := rupture_link(state, link_id, {"cause": "ray_impact", "tick": int(context.get("tick", 0))})
		if bool(rupture.get("supply_changed", false)):
			(result["ruptured_links"] as Array).append(link_id)
			(result["events"] as Array).append_array(rupture.get("events", []))
			(result["log_lines"] as Array).append_array(rupture.get("log_lines", []))
	return result

static func get_emitters(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks: Dictionary = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	var active: Array = fuel.get("active_tanks", []) if fuel.get("active_tanks", []) is Array else []
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var ending := maxf(float((fuel as Dictionary).get("venting_end_tonnes", 0.0005)), 0.0)
	for raw_id in active:
		var tank_id := str(raw_id)
		var tank = tanks.get(tank_id, null)
		if not (tank is Dictionary):
			continue
		var tank_ref: Dictionary = tank
		var amount := float(tank_ref.get("amount", 0.0))
		var area := float(tank_ref.get("opening_area", 0.0))
		if amount <= ending or area <= EPSILON:
			continue
		var metric: Dictionary = module_metrics.get(tank_id, {}) if module_metrics.get(tank_id, {}) is Dictionary else {}
		var center: Vector3 = metric.get("center", Vector3.ZERO)
		var normal: Vector3 = metric.get("normal", Vector3.UP)
		if normal.length_squared() <= EPSILON:
			normal = Vector3.UP
		normal = normal.normalized()
		var capacity := maxf(float(tank_ref.get("capacity", 0.0)), EPSILON)
		result.append({
			"tank_id": tank_id,
			"module_id": tank_id,
			"position_local": center,
			"normal_local": normal,
			"opening_area": area,
			"flow": area * clampf(amount / capacity, 0.0, 1.0),
			"amount": amount,
			"capacity": capacity
		})
	return result

static func runtime_fuel_summary(state: Dictionary, live_evaluation = null) -> Dictionary:
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks: Dictionary = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	var summary := {
		"usable_remaining": 0.0,
		"total_remaining": 0.0,
		"total_capacity": 0.0,
		"connected_tanks": [],
		"tank_amounts": {}
	}
	if tanks.is_empty():
		return summary
	var eval: Dictionary = {}
	if live_evaluation is Dictionary:
		eval = live_evaluation
	else:
		var raw_eval = state.get("live_evaluation", {})
		if raw_eval is Dictionary:
			eval = raw_eval
	var supplies = eval.get("supplies", {}) if eval.get("supplies", {}) is Dictionary else {}
	var fuel_supply_ids: Array = supplies.get("fuel", []) if supplies.get("fuel", []) is Array else []
	var connected: Dictionary = {}
	for raw_id in fuel_supply_ids:
		connected[str(raw_id)] = true
	var ids: Array[String] = []
	for raw_id in tanks.keys():
		ids.append(str(raw_id))
	ids.sort()
	for tank_id in ids:
		var tank: Dictionary = tanks.get(tank_id, {}) if tanks.get(tank_id, {}) is Dictionary else {}
		var amount := maxf(float(tank.get("amount", 0.0)), 0.0)
		var capacity := maxf(float(tank.get("capacity", 0.0)), 0.0)
		summary["total_capacity"] = float(summary["total_capacity"]) + capacity
		summary["total_remaining"] = float(summary["total_remaining"]) + amount
		(summary["tank_amounts"] as Dictionary)[tank_id] = amount
		if connected.has(tank_id) and amount > EPSILON and not bool(tank.get("destroyed", false)):
			(summary["connected_tanks"] as Array).append(tank_id)
			summary["usable_remaining"] = float(summary["usable_remaining"]) + amount
	return summary

static func get_snapshot(state: Dictionary) -> Dictionary:
	var fuel = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var tanks: Dictionary = fuel.get("tanks", {}) if fuel.get("tanks", {}) is Dictionary else {}
	var venting_count := 0
	var destroyed_count := 0
	var ruptured_count := 0
	for raw_id in tanks.keys():
		var tank: Dictionary = tanks.get(raw_id, {}) if tanks.get(raw_id, {}) is Dictionary else {}
		if bool(tank.get("venting", false)):
			venting_count += 1
		if bool(tank.get("destroyed", false)):
			destroyed_count += 1
		if bool(tank.get("ruptured", false)):
			ruptured_count += 1
	var summary := runtime_fuel_summary(state)
	return {
		"tank_count": tanks.size(),
		"venting_count": venting_count,
		"destroyed_count": destroyed_count,
		"ruptured_count": ruptured_count,
		"total_vented": float(fuel.get("total_vented", 0.0)),
		"total_lost": float(fuel.get("total_lost", 0.0)),
		"link_rupture_count": (fuel.get("link_ruptures", {}) as Dictionary).size() if fuel.get("link_ruptures", {}) is Dictionary else 0,
		"usable_remaining": float(summary.get("usable_remaining", 0.0)),
		"total_remaining": float(summary.get("total_remaining", 0.0)),
		"total_capacity": float(summary.get("total_capacity", 0.0)),
		"retained_in_compartments": float(fuel.get("retained_in_compartments", 0.0)),
		"vented_outside": float(fuel.get("vented_outside", 0.0)),
		"total_released": float(fuel.get("total_released", 0.0))
	}
