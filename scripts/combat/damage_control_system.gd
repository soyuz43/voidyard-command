class_name DamageControlSystem
extends RefCounted

## Deterministic runtime damage-control model: localized fuel releases,
## compartment oxygen/fire state, powered incident response queue, local fuel
## isolation valves, and crew-zone procedure compatibility.
## Runtime-only: never serialized into blueprints or design records.

const EPSILON := 0.000001
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelBranchGraphScript = preload("res://scripts/combat/fuel_branch_graph.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")

static func dc_config(state: Dictionary) -> Dictionary:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	var cfg = combat.get("damage_control_sim", {})
	return cfg if cfg is Dictionary else {}

static func is_enabled(state: Dictionary) -> bool:
	return bool(dc_config(state).get("enabled", false))

static func fire_config(state: Dictionary) -> Dictionary:
	return dc_config(state).get("fire", {}) if dc_config(state).get("fire", {}) is Dictionary else {}

static func oxygen_config(state: Dictionary) -> Dictionary:
	return dc_config(state).get("oxygen", {}) if dc_config(state).get("oxygen", {}) is Dictionary else {}

static func teams_config(state: Dictionary) -> Dictionary:
	return dc_config(state).get("teams", {}) if dc_config(state).get("teams", {}) is Dictionary else {}

static func response_config(state: Dictionary) -> Dictionary:
	return dc_config(state).get("response", {}) if dc_config(state).get("response", {}) is Dictionary else {}

static func isolation_config(state: Dictionary) -> Dictionary:
	return dc_config(state).get("isolation", {}) if dc_config(state).get("isolation", {}) is Dictionary else {}

static func empty_state() -> Dictionary:
	return {
		"enabled": false,
		"teams": {},
		"valves": {},
		"incidents": {},
		"resolved": {},
		"jobs": {},
		"zone_labels": {},
		"isolated_link_ids": {},
		"vented_compartments": {},
		"sealed_panels": {},
		"sealed_compartments": {},
		"auto_vent_withheld": {},
		"job_serial": 0,
		"causal_log": [],
		"stats": {
			"jobs_total": 0,
			"jobs_local": 0,
			"jobs_reassigned": 0,
			"jobs_profile_match": 0,
			"setup_seconds_total": 0.0,
			"travel_seconds_total": 0.0,
			"cancelled_access_losses": 0
		}
	}

static func get_dc_state(state: Dictionary) -> Dictionary:
	var dc = state.get("damage_control_state", null)
	if dc is Dictionary and not (dc as Dictionary).is_empty():
		return dc
	var fresh := _build_initial_state(state)
	if is_enabled(state):
		state["damage_control_state"] = fresh
	return fresh

static func initialize_state(state: Dictionary) -> Dictionary:
	if state.is_empty() or not is_enabled(state):
		state["damage_control_state"] = empty_state()
		return state["damage_control_state"]
	var dc := _build_initial_state(state)
	state["damage_control_state"] = dc
	return dc

static func _build_initial_state(state: Dictionary) -> Dictionary:
	var dc := empty_state()
	dc["enabled"] = true
	var teams: Dictionary = {}
	var teams_cfg := teams_config(state)
	var component_profile_cfg: Dictionary = teams_cfg.get("component_profiles", {}) if teams_cfg.get("component_profiles", {}) is Dictionary else {}
	var team_component_ids: Array = teams_cfg.get("team_component_ids", []) if teams_cfg.get("team_component_ids", []) is Array else []
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var module_metrics: Dictionary = state.get("module_metrics", {}) if state.get("module_metrics", {}) is Dictionary else {}
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_ids: Array[String] = []
	for raw_id in module_records.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()
	for module_id in module_ids:
		var record: Dictionary = module_records.get(module_id, {})
		var component_id := str(record.get("type", ""))
		# Only components explicitly listed as team sources field a response team.
		# A module's crew cost is manpower to operate it, not a damage-control team.
		if not team_component_ids.has(component_id):
			continue
		if not component_profile_cfg.has(component_id):
			continue
		var component: Dictionary = components.get(component_id, {}) if components.get(component_id, {}) is Dictionary else {}
		var crew := int(component.get("crew", 0))
		if crew <= 0:
			crew = int(component.get("crew_capacity", 0))
		crew = maxi(crew, 1)
		var metric: Dictionary = module_metrics.get(module_id, {}) if module_metrics.get(module_id, {}) is Dictionary else {}
		var center: Vector3 = metric.get("center", Vector3.ZERO)
		var home_zone := CompartmentSystemScript.compartment_at_point(state, center)
		teams[module_id] = {
			"id": module_id,
			"module_id": module_id,
			"component_id": component_id,
			"profile": str(component_profile_cfg.get(component_id, "general")),
			"home_zone": home_zone,
			"available": true,
			"readiness": 1.0,
			"busy_job_id": "",
			"jobs_completed": 0,
			"crew": crew
		}
	dc["teams"] = teams
	dc["valves"] = {}
	dc["isolated_link_ids"] = {}
	return dc

## Online coordination modules (powered damage control) that can run the
## incident queue. Each coordinator provides `response.max_concurrent_jobs`
## concurrent jobs, so a ship with two of them can work two incidents at once.
static func online_coordinator_count(state: Dictionary) -> int:
	var coordinator_ids: Array = teams_config(state).get("coordinator_component_ids", ["damage_control"]) if teams_config(state).get("coordinator_component_ids", ["damage_control"]) is Array else ["damage_control"]
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var module_state: Dictionary = state.get("module_state", {}) if state.get("module_state", {}) is Dictionary else {}
	var live_states: Dictionary = state.get("module_states", {}) if state.get("module_states", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in module_records.keys():
		ids.append(str(raw_id))
	ids.sort()
	var count := 0
	for module_id in ids:
		var record: Dictionary = module_records.get(module_id, {})
		if not coordinator_ids.has(str(record.get("type", ""))):
			continue
		if str(module_state.get(module_id, "intact")) == "destroyed":
			continue
		var live: Dictionary = live_states.get(module_id, {}) if live_states.get(module_id, {}) is Dictionary else {}
		if live.is_empty() or bool(live.get("online", false)):
			count += 1
	return count

static func has_online_damage_control(state: Dictionary) -> bool:
	return online_coordinator_count(state) > 0

# --- Localized releases, oxygen, fire ---------------------------------------

static func resolve_release_location(state: Dictionary, point_local: Vector3) -> Dictionary:
	var compartment_id := CompartmentSystemScript.compartment_at_point(state, point_local)
	if compartment_id.is_empty():
		return {"compartment_id": "", "exterior": true}
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	if not compartments.has(compartment_id):
		return {"compartment_id": "", "exterior": true}
	return {"compartment_id": compartment_id, "exterior": false}

## Adds released fuel to the resolved compartment (or marks it exterior). The
## caller owns supply accounting so a release is never counted twice.
static func localize_release(state: Dictionary, amount: float, point_local: Vector3) -> Dictionary:
	var location := resolve_release_location(state, point_local)
	if amount <= EPSILON:
		return {"compartment_id": str(location.get("compartment_id", "")), "exterior": bool(location.get("exterior", true)), "amount": 0.0}
	if not bool(location.get("exterior", true)):
		var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
		var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
		var comp: Dictionary = compartments.get(str(location.get("compartment_id", "")), {})
		comp["released_fuel"] = float(comp.get("released_fuel", 0.0)) + amount
	location["amount"] = amount
	return location

static func compartment_oxygen_fraction(state: Dictionary, compartment_id: String) -> float:
	var comp := _compartment(state, compartment_id)
	return float(comp.get("oxygen_fraction", 0.0)) if not comp.is_empty() else 0.0

static func compartment_fire_active(state: Dictionary, compartment_id: String) -> bool:
	var comp := _compartment(state, compartment_id)
	return bool(comp.get("fire_active", false)) if not comp.is_empty() else false

static func _compartment(state: Dictionary, compartment_id: String) -> Dictionary:
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	var comp = compartments.get(compartment_id, null)
	return comp if comp is Dictionary else {}

static func ignite_compartment(state: Dictionary, compartment_id: String, context: Dictionary = {}) -> Dictionary:
	var result := {"ignited": false, "reason": "", "events": [], "log_lines": []}
	if not is_enabled(state):
		result["reason"] = "disabled"
		return result
	var comp := _compartment(state, compartment_id)
	if comp.is_empty():
		result["reason"] = "missing_compartment"
		return result
	var fire_cfg := fire_config(state)
	var oxygen_cfg := oxygen_config(state)
	var fuel := float(comp.get("released_fuel", 0.0))
	var min_fuel := maxf(float(fire_cfg.get("ignition_min_fuel_tonnes", 0.05)), 0.0)
	var oxygen := float(comp.get("oxygen_fraction", 0.0))
	var min_oxygen := maxf(float(fire_cfg.get("min_oxygen_fraction", 0.12)), 0.0)
	var min_pressure := maxf(float(oxygen_cfg.get("min_pressure_kpa", 5.0)), 0.0)
	var pressure := float(comp.get("pressure", 0.0))
	if fuel < min_fuel:
		result["reason"] = "no_fuel"
		return result
	if oxygen < min_oxygen:
		result["reason"] = "no_oxidizer"
		return result
	if pressure < min_pressure:
		result["reason"] = "vacuum"
		return result
	if bool(comp.get("fire_active", false)):
		result["ignited"] = true
		result["reason"] = "already_burning"
		return result
	comp["fire_active"] = true
	comp["heat"] = maxf(float(comp.get("heat", 0.0)), maxf(float(fire_cfg.get("damage_heat_threshold", 10.0)), 1.0))
	var label := zone_display_label(state, compartment_id)
	var tick := int(context.get("tick", 0))
	var event := {
		"kind": "compartment_fire_ignited",
		"compartment_id": compartment_id,
		"label": label,
		"cause": str(context.get("cause", "ignition")),
		"tick": tick
	}
	(result["events"] as Array).append(event)
	(result["log_lines"] as Array).append("%s fire ignited \u2014 fuel release burning in compartment %s." % [label, compartment_id])
	result["ignited"] = true
	return result

static func zone_display_label(state: Dictionary, compartment_id: String) -> String:
	var dc := get_dc_state(state)
	var labels: Dictionary = dc.get("zone_labels", {}) if dc.get("zone_labels", {}) is Dictionary else {}
	if labels.has(compartment_id) and not str(labels.get(compartment_id, "")).is_empty():
		return str(labels.get(compartment_id, compartment_id))
	var comp := _compartment(state, compartment_id)
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	for raw_id in comp.get("module_ids", []):
		var module_id := str(raw_id)
		var lower := module_id.to_lower()
		if lower.contains("hangar"):
			return "Hangar"
		var record: Dictionary = module_records.get(module_id, {})
		var component_id := str(record.get("type", ""))
		if component_id.contains("engine") or component_id.contains("drive"):
			return "Engine bay"
	return str(comp.get("label", compartment_id)) if not comp.is_empty() else compartment_id

static func set_zone_label(state: Dictionary, compartment_id: String, label: String) -> void:
	var dc := get_dc_state(state)
	var labels: Dictionary = dc.get("zone_labels", {}) if dc.get("zone_labels", {}) is Dictionary else {}
	labels[compartment_id] = label
	dc["zone_labels"] = labels

# --- Isolation valves --------------------------------------------------------
#
# A valve sits on a physical piece of fuel routing (a branch cell), not on a
# whole link. Cutting a shared run starves every feed that passes through it;
# cutting a private run only starves that feed. Reopening a valve never
# repairs a ruptured link and never re-pressurizes a purged branch.

static func is_link_ruptured(state: Dictionary, link_id: String) -> bool:
	var ruptured: Dictionary = state.get("ruptured_link_ids", {}) if state.get("ruptured_link_ids", {}) is Dictionary else {}
	if ruptured.has(link_id) and bool(ruptured.get(link_id, false)):
		return true
	var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var ruptures: Dictionary = fuel_state.get("link_ruptures", {}) if fuel_state.get("link_ruptures", {}) is Dictionary else {}
	return ruptures.has(link_id)

static func _valve_record(state: Dictionary, cell_key: String) -> Dictionary:
	var dc := get_dc_state(state)
	var valves: Dictionary = dc.get("valves", {}) if dc.get("valves", {}) is Dictionary else {}
	var valve: Dictionary = valves.get(cell_key, {})
	if valve.is_empty():
		var entry := FuelBranchGraphScript.cell_entry(state, cell_key)
		valve = {
			"cell_key": cell_key,
			"cell": entry.get("cell", Vector3i.ZERO),
			"position": entry.get("position", Vector3.ZERO),
			"shared": bool(entry.get("shared", false)),
			"links": FuelBranchGraphScript.links_for_cell(state, cell_key),
			"isolated": false,
			"purged": false,
			"state": "open"
		}
	valves[cell_key] = valve
	dc["valves"] = valves
	return valve

static func valve_state_name(valve: Dictionary) -> String:
	if bool(valve.get("purged", false)):
		return "purged"
	if bool(valve.get("isolated", false)):
		return "isolated"
	return "open"

## Resolves a command target (valve cell, fuel link, or compartment) to the
## physical cut points it addresses.
static func resolve_valve_targets(state: Dictionary, target: String) -> Array[String]:
	var result: Array[String] = []
	if target.is_empty():
		return result
	if not FuelBranchGraphScript.cell_entry(state, target).is_empty():
		result.append(target)
		return result
	if not FuelBranchGraphScript.link_entry(state, target).is_empty():
		var cell_key := FuelBranchGraphScript.representative_cell_for_link(state, target, "")
		if not cell_key.is_empty():
			result.append(cell_key)
		return result
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	if compartments.has(target):
		for cell_key in FuelBranchGraphScript.representative_cells_for_compartment(state, target):
			result.append(cell_key)
	return result

## Closes or opens the physical isolation valve(s) addressed by `target`.
static func set_valve_isolated(state: Dictionary, target: String, isolated: bool, context: Dictionary = {}) -> Dictionary:
	var result := {
		"changed": false,
		"isolated": isolated,
		"target": target,
		"cells": [],
		"links": [],
		"events": [],
		"log_lines": [],
		"ruptured": false
	}
	if state.is_empty() or not is_enabled(state) or target.is_empty():
		return result
	var isolation_cfg := isolation_config(state)
	if bool(isolation_cfg.get("valve_requires_damage_control", true)) and not has_online_damage_control(state):
		result["reason"] = "no_damage_control"
		return result
	var targets := resolve_valve_targets(state, target)
	if targets.is_empty():
		result["reason"] = "unknown_target"
		return result
	var tick := int(context.get("tick", 0))
	var affected_links: Array[String] = []
	var changed := false
	var ruptured := false
	for cell_key in targets:
		var valve := _valve_record(state, cell_key)
		if bool(valve.get("isolated", false)) == isolated:
			continue
		changed = true
		valve["isolated"] = isolated
		valve["state"] = valve_state_name(valve)
		for link_id in FuelBranchGraphScript.links_for_cell(state, cell_key):
			if not affected_links.has(link_id):
				affected_links.append(link_id)
			if is_link_ruptured(state, link_id):
				ruptured = true
		var branch_label := _branch_label(state, cell_key)
		if isolated:
			var event := {
				"kind": "fuel_branch_isolated",
				"cell_key": cell_key,
				"link_id": affected_links[0] if not affected_links.is_empty() else "",
				"links": affected_links.duplicate(),
				"shared": bool(valve.get("shared", false)),
				"tick": tick,
				"reason": str(context.get("reason", "damage_control"))
			}
			(result["events"] as Array).append(event)
			(result["log_lines"] as Array).append("Isolation valve closed \u2014 %s fuel branch isolated (%s)." % [
				branch_label,
				"shared trunk" if bool(valve.get("shared", false)) else "private run"])
		else:
			var event := {
				"kind": "fuel_branch_reopened",
				"cell_key": cell_key,
				"link_id": affected_links[0] if not affected_links.is_empty() else "",
				"links": affected_links.duplicate(),
				"shared": bool(valve.get("shared", false)),
				"ruptured": ruptured,
				"tick": tick
			}
			(result["events"] as Array).append(event)
			if ruptured:
				(result["log_lines"] as Array).append("Isolation valve opened \u2014 %s remains ruptured and blocked." % branch_label)
			else:
				(result["log_lines"] as Array).append("Isolation valve opened \u2014 %s fuel branch restored." % branch_label)
	result["changed"] = changed
	result["cells"] = targets
	result["links"] = affected_links
	result["ruptured"] = ruptured
	if not changed:
		result["reason"] = "unchanged"
	return result

static func reopen_valve(state: Dictionary, target: String, context: Dictionary = {}) -> Dictionary:
	return set_valve_isolated(state, target, false, context)

## Isolates every fuel branch that feeds a compartment (the incident response).
static func isolate_branch_in_compartment(state: Dictionary, compartment_id: String, context: Dictionary = {}) -> Dictionary:
	var targets := FuelBranchGraphScript.representative_cells_for_compartment(state, compartment_id)
	if targets.is_empty():
		return {"changed": false, "cells": [], "links": [], "events": [], "log_lines": [], "reason": "no_fuel_branch"}
	var result := {"changed": false, "cells": targets, "links": [], "events": [], "log_lines": []}
	var all_links: Array[String] = []
	for cell_key in targets:
		var cell_result := set_valve_isolated(state, cell_key, true, context)
		if bool(cell_result.get("changed", false)):
			result["changed"] = true
		(result["events"] as Array).append_array(cell_result.get("events", []))
		(result["log_lines"] as Array).append_array(cell_result.get("log_lines", []))
		for raw_link_id in cell_result.get("links", []):
			var link_id := str(raw_link_id)
			if not all_links.has(link_id):
				all_links.append(link_id)
	result["links"] = all_links
	return result

## CO2 purge of an already isolated branch: the branch is inerted and carries
## no usable fuel while purged. A purge never repairs a rupture.
static func purge_branch(state: Dictionary, target: String, context: Dictionary = {}) -> Dictionary:
	var result := {"changed": false, "cells": [], "links": [], "events": [], "log_lines": [], "purged_fuel": 0.0}
	if state.is_empty() or not is_enabled(state) or target.is_empty():
		return result
	var targets := resolve_valve_targets(state, target)
	if targets.is_empty():
		result["reason"] = "unknown_target"
		return result
	var tick := int(context.get("tick", 0))
	var purged_total := 0.0
	var affected_links: Array[String] = []
	for cell_key in targets:
		var valve := _valve_record(state, cell_key)
		if not bool(valve.get("isolated", false)):
			result["reason"] = "not_isolated"
			continue
		if bool(valve.get("purged", false)):
			continue
		valve["purged"] = true
		valve["state"] = valve_state_name(valve)
		result["changed"] = true
		for link_id in FuelBranchGraphScript.links_for_cell(state, cell_key):
			if not affected_links.has(link_id):
				affected_links.append(link_id)
		var compartment_id := FuelBranchGraphScript.cell_compartment(state, cell_key)
		if not compartment_id.is_empty():
			var comp := _compartment(state, compartment_id)
			var purged := float(comp.get("released_fuel", 0.0))
			if purged > EPSILON:
				comp["released_fuel"] = 0.0
				comp["fire_active"] = false
				comp["heat"] = float(comp.get("heat", 0.0)) * 0.25
				var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
				if not fuel_state.is_empty():
					var retained := maxf(float(fuel_state.get("retained_in_compartments", 0.0)), 0.0)
					var moved := minf(retained, purged)
					fuel_state["retained_in_compartments"] = retained - moved
					fuel_state["purged_in_branch"] = float(fuel_state.get("purged_in_branch", 0.0)) + moved
				purged_total += purged
		var branch_label := _branch_label(state, cell_key)
		(result["events"] as Array).append({
			"kind": "fuel_branch_purged",
			"cell_key": cell_key,
			"links": affected_links.duplicate(),
			"tick": tick
		})
		(result["log_lines"] as Array).append("CO2 purge \u2014 %s fuel branch inerted; branch carries no usable fuel." % branch_label)
	result["cells"] = targets
	result["links"] = affected_links
	result["purged_fuel"] = purged_total
	return result

static func unpurge_branch(state: Dictionary, target: String, context: Dictionary = {}) -> Dictionary:
	var result := {"changed": false, "cells": [], "events": [], "log_lines": []}
	var targets := resolve_valve_targets(state, target)
	for cell_key in targets:
		var valve := _valve_record(state, cell_key)
		if not bool(valve.get("purged", false)):
			continue
		valve["purged"] = false
		valve["state"] = valve_state_name(valve)
		result["changed"] = true
		(result["events"] as Array).append({"kind": "fuel_branch_unpurged", "cell_key": cell_key, "tick": int(context.get("tick", 0))})
		(result["log_lines"] as Array).append("CO2 purge lifted \u2014 %s fuel branch re-pressurized." % _branch_label(state, cell_key))
	result["cells"] = targets
	return result

static func _branch_label(state: Dictionary, cell_key: String) -> String:
	var compartment_id := FuelBranchGraphScript.cell_compartment(state, cell_key)
	if not compartment_id.is_empty():
		return zone_display_label(state, compartment_id)
	var entry := FuelBranchGraphScript.cell_entry(state, cell_key)
	var position: Vector3 = entry.get("position", Vector3.ZERO)
	return "run at %.1f, %.1f" % [position.x, position.z]

static func valve_cells(state: Dictionary) -> Dictionary:
	var dc := get_dc_state(state)
	var valves: Dictionary = dc.get("valves", {}) if dc.get("valves", {}) is Dictionary else {}
	var result: Dictionary = {}
	var keys: Array[String] = []
	for raw_key in valves.keys():
		keys.append(str(raw_key))
	keys.sort()
	for cell_key in keys:
		result[cell_key] = valves[cell_key]
	return result

## True when the feed is cut by a crew valve rather than by damage.
static func is_link_blocked_by_isolation(state: Dictionary, link_id: String) -> bool:
	var valves := valve_cells(state)
	for raw_key in valves.keys():
		var valve: Dictionary = valves[raw_key]
		if not bool(valve.get("isolated", false)) and not bool(valve.get("purged", false)):
			continue
		for raw_link_id in FuelBranchGraphScript.links_for_cell(state, str(raw_key)):
			if str(raw_link_id) == link_id:
				return true
	return false

static func runtime_blocked_links(state: Dictionary) -> Dictionary:
	var blocked: Dictionary = {}
	var ruptured: Dictionary = state.get("ruptured_link_ids", {}) if state.get("ruptured_link_ids", {}) is Dictionary else {}
	for raw_id in ruptured.keys():
		if bool(ruptured.get(raw_id, false)):
			blocked[str(raw_id)] = true
	var valves := valve_cells(state)
	var valve_keys: Array[String] = []
	for raw_key in valves.keys():
		valve_keys.append(str(raw_key))
	valve_keys.sort()
	for cell_key in valve_keys:
		var valve: Dictionary = valves[cell_key]
		if not bool(valve.get("isolated", false)) and not bool(valve.get("purged", false)):
			continue
		for raw_link_id in FuelBranchGraphScript.links_for_cell(state, cell_key):
			blocked[str(raw_link_id)] = true
	return blocked

## Routing cells the crew has closed; new routes must not cross them.
static func isolated_cells(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var valves := valve_cells(state)
	var valve_keys: Array[String] = []
	for raw_key in valves.keys():
		valve_keys.append(str(raw_key))
	valve_keys.sort()
	for cell_key in valve_keys:
		var valve: Dictionary = valves[cell_key]
		if not bool(valve.get("isolated", false)) and not bool(valve.get("purged", false)):
			continue
		var entry := FuelBranchGraphScript.cell_entry(state, cell_key)
		if entry.is_empty():
			continue
		result[entry.get("cell", Vector3i.ZERO)] = true
	return result

## Consumers whose fuel was deliberately cut, so no automatic reroute may be
## built to bypass the crew's decision.
static func isolation_skipped_consumers(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var graph := FuelBranchGraphScript.get_graph(state)
	var links: Dictionary = graph.get("links", {})
	var link_ids: Array[String] = []
	for raw_id in links.keys():
		link_ids.append(str(raw_id))
	link_ids.sort()
	for link_id in link_ids:
		if not is_link_blocked_by_isolation(state, link_id):
			continue
		var entry: Dictionary = links[link_id]
		var consumer := _link_consumer_part(state, entry)
		if consumer.is_empty():
			continue
		result["%s|fuel" % consumer] = true
	return result

static func _link_consumer_part(state: Dictionary, entry: Dictionary) -> String:
	# The topology already resolved the consumer end by port type.
	var consumer := str(entry.get("consumer_part", ""))
	if not consumer.is_empty():
		return consumer
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	for endpoint in [["from_part", "from_port"], ["to_part", "to_port"]]:
		var part_id := str(entry.get(str(endpoint[0]), ""))
		var port_id := str(entry.get(str(endpoint[1]), ""))
		var record: Dictionary = module_records.get(part_id, {}) if module_records.get(part_id, {}) is Dictionary else {}
		var component: Dictionary = components.get(str(record.get("type", "")), {}) if components.get(str(record.get("type", "")), {}) is Dictionary else {}
		for raw_port in component.get("ports", []):
			if raw_port is Dictionary and str((raw_port as Dictionary).get("id", "")) == port_id:
				if str((raw_port as Dictionary).get("type", "")).ends_with("_in"):
					return part_id
	return ""

static func valve_snapshot(state: Dictionary) -> Dictionary:
	var valves := valve_cells(state)
	var graph := FuelBranchGraphScript.get_graph(state)
	var links: Dictionary = graph.get("links", {})
	var cells_result: Dictionary = {}
	var link_result: Dictionary = {}
	var valve_keys: Array[String] = []
	for raw_key in valves.keys():
		valve_keys.append(str(raw_key))
	valve_keys.sort()
	for cell_key in valve_keys:
		var valve: Dictionary = valves[cell_key]
		var affected := FuelBranchGraphScript.links_for_cell(state, cell_key)
		var ruptured := false
		for link_id in affected:
			if is_link_ruptured(state, link_id):
				ruptured = true
		cells_result[cell_key] = {
			"cell_key": cell_key,
			"state": valve_state_name(valve),
			"isolated": bool(valve.get("isolated", false)),
			"purged": bool(valve.get("purged", false)),
			"shared": bool(valve.get("shared", false)),
			"links": affected.duplicate(),
			"position": valve.get("position", Vector3.ZERO),
			"label": _branch_label(state, cell_key),
			"ruptured": ruptured
		}
	var link_ids: Array[String] = []
	for raw_id in links.keys():
		link_ids.append(str(raw_id))
	link_ids.sort()
	for link_id in link_ids:
		var isolated := is_link_blocked_by_isolation(state, link_id)
		var ruptured := is_link_ruptured(state, link_id)
		var state_name := "open"
		if isolated and ruptured:
			state_name = "isolated_ruptured"
		elif isolated:
			state_name = "isolated"
		elif ruptured:
			state_name = "ruptured"
		link_result[link_id] = {
			"state": state_name,
			"isolated": isolated,
			"ruptured": ruptured,
			"label": _link_label(link_id)
		}
	return {
		"cells": cells_result,
		"links": link_result,
		"shared_trunk_cells": FuelBranchGraphScript.shared_cells(state),
		"redundancy": FuelBranchGraphScript.redundancy_summary(state)
	}

static func _link_record(state: Dictionary, link_id: String) -> Dictionary:
	var raw_links = state.get("link_records", [])
	if raw_links is Array:
		for raw_link in raw_links:
			if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == link_id:
				return raw_link
	return {}

static func link_display_label(link_id: String) -> String:
	var label := link_id
	if label.begins_with("l_"):
		label = label.substr(2)
	if label.begins_with("fuel_"):
		label = label.substr(5)
	return label.replace("_", " ")

static func _link_label(link_id: String) -> String:
	return link_display_label(link_id)

## Feed ids that physically pass through a compartment (used for reporting).
static func links_in_compartment(state: Dictionary, compartment_id: String) -> Array[String]:
	var result: Array[String] = []
	if compartment_id.is_empty():
		return result
	var graph := FuelBranchGraphScript.get_graph(state)
	var links: Dictionary = graph.get("links", {})
	var link_ids: Array[String] = []
	for raw_id in links.keys():
		link_ids.append(str(raw_id))
	link_ids.sort()
	for link_id in link_ids:
		for cell_key in FuelBranchGraphScript.link_cell_keys(state, link_id):
			if FuelBranchGraphScript.cell_compartment(state, cell_key) == compartment_id:
				result.append(link_id)
				break
	return result

# --- Teams and standardization ----------------------------------------------

static func set_team_profile(state: Dictionary, team_id: String, profile: String) -> bool:
	var dc := get_dc_state(state)
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	if not teams.has(team_id):
		return false
	var team: Dictionary = teams[team_id]
	team["profile"] = profile
	return true

static func set_team_available(state: Dictionary, team_id: String, available: bool) -> bool:
	var dc := get_dc_state(state)
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	if not teams.has(team_id):
		return false
	(teams[team_id] as Dictionary)["available"] = available
	return true

static func team_snapshot(state: Dictionary) -> Dictionary:
	var dc := get_dc_state(state)
	return (dc.get("teams", {}) as Dictionary).duplicate(true) if dc.get("teams", {}) is Dictionary else {}

static func is_zone_reachable(state: Dictionary, from_zone: String, to_zone: String) -> bool:
	return zone_distance(state, from_zone, to_zone) >= 0

## Compartment hops between two zones, or -1 when the route is cut.
## Destroyed bulkheads break the route: access is never bypassed.
static func zone_distance(state: Dictionary, from_zone: String, to_zone: String) -> int:
	if from_zone.is_empty() or to_zone.is_empty():
		return -1
	if from_zone == to_zone:
		return 0
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	if not compartments.has(from_zone) or not compartments.has(to_zone):
		return -1
	var panel_state: Dictionary = state.get("panel_state", {}) if state.get("panel_state", {}) is Dictionary else {}
	var destroy_blocks := bool(teams_config(state).get("damage_access_destroys_route", true))
	var distances: Dictionary = {from_zone: 0}
	var queue: Array[String] = [from_zone]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var current_distance := int(distances.get(current, 0))
		var comp: Dictionary = compartments.get(current, {})
		var boundaries: Array = comp.get("boundaries", [])
		for raw_boundary in boundaries:
			if not (raw_boundary is Dictionary):
				continue
			var boundary: Dictionary = raw_boundary
			var neighbor := str(boundary.get("neighbor", ""))
			if neighbor.is_empty() or not compartments.has(neighbor) or distances.has(neighbor):
				continue
			var panel_id := str(boundary.get("panel_id", ""))
			if destroy_blocks and str(panel_state.get(panel_id, "intact")) == "destroyed":
				continue
			var transit_dc: Dictionary = state.get("damage_control_state", {}) if state.get("damage_control_state", {}) is Dictionary else {}
			var transit_sealed: Dictionary = transit_dc.get("sealed_panels", {}) if transit_dc.get("sealed_panels", {}) is Dictionary else {}
			var transit_vented: Dictionary = transit_dc.get("vented_compartments", {}) if transit_dc.get("vented_compartments", {}) is Dictionary else {}
			if transit_sealed.has(panel_id):
				continue
			if transit_vented.has(current) or transit_vented.has(neighbor):
				continue
			distances[neighbor] = current_distance + 1
			queue.append(neighbor)
	if not distances.has(to_zone):
		return -1
	return int(distances.get(to_zone, -1))

## Seconds a team needs to move between two zones (0 when already there).
static func travel_seconds(state: Dictionary, from_zone: String, to_zone: String) -> float:
	var hops := zone_distance(state, from_zone, to_zone)
	if hops <= 0:
		return 0.0
	var per_hop := maxf(float(teams_config(state).get("travel_seconds_per_hop", 1.5)), 0.0)
	return float(hops) * per_hop

# --- Seal & vent --------------------------------------------------------------

## True when the compartment contains at least one online vent_hatch module.
static func compartment_has_online_vent_hatch(state: Dictionary, compartment_id: String) -> bool:
	var comp := _compartment(state, compartment_id)
	if comp.is_empty():
		return false
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var module_states: Dictionary = state.get("module_states", {}) if state.get("module_states", {}) is Dictionary else {}
	var module_state: Dictionary = state.get("module_state", {}) if state.get("module_state", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in comp.get("module_ids", []):
		ids.append(str(raw_id))
	ids.sort()
	for module_id in ids:
		var record: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
		if str(record.get("type", "")) != "vent_hatch":
			continue
		if str(module_state.get(module_id, "intact")) == "destroyed":
			continue
		if module_states.is_empty():
			return true
		var live: Dictionary = module_states.get(module_id, {}) if module_states.get(module_id, {}) is Dictionary else {}
		if bool(live.get("online", false)):
			return true
	return false

## True when a crew/response team is stationed in the compartment (evacuation race is D2).
static func compartment_crew_present(state: Dictionary, compartment_id: String) -> bool:
	var dc := get_dc_state(state)
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in teams.keys():
		ids.append(str(raw_id))
	ids.sort()
	for team_id in ids:
		var team: Dictionary = teams.get(team_id, {}) if teams.get(team_id, {}) is Dictionary else {}
		if str(team.get("home_zone", "")) == compartment_id:
			return true
	return false

## Manual/automatic emergency vent. Requires an online vent_hatch in the zone.
## Irreversible; runtime-only state, no RNG.
static func vent_section(state: Dictionary, compartment_id: String, context: Dictionary = {}) -> Dictionary:
	var result := {"changed": false, "reason": "", "events": [], "log_lines": [], "compartment_id": compartment_id}
	if state.is_empty() or not is_enabled(state):
		result["reason"] = "disabled"
		return result
	var comp := _compartment(state, compartment_id)
	if comp.is_empty():
		result["reason"] = "unknown_compartment"
		return result
	var dc := get_dc_state(state)
	var vented: Dictionary = dc.get("vented_compartments", {}) if dc.get("vented_compartments", {}) is Dictionary else {}
	if vented.has(compartment_id) or bool(comp.get("forced_vent", false)):
		result["reason"] = "already_vented"
		return result
	if not compartment_has_online_vent_hatch(state, compartment_id):
		result["reason"] = "no_vent_hatch"
		var label := zone_display_label(state, compartment_id)
		(result["log_lines"] as Array).append("Cannot vent %s — no online emergency vent hatch in that compartment." % label)
		return result
	var tick := int(context.get("tick", 0))
	var pressure_cfg := PressureSystemScript.pressure_config(state)
	var forced_area := maxf(float(pressure_cfg.get("forced_vent_area", 0.22)), 0.0)
	var centroid: Vector3 = comp.get("centroid", Vector3.ZERO)
	comp["forced_vent"] = true
	comp["forced_vent_area"] = forced_area
	comp["forced_vent_center"] = centroid
	comp["forced_vent_normal"] = Vector3.UP
	if not (dc.get("vented_compartments", {}) is Dictionary):
		dc["vented_compartments"] = {}
	(dc["vented_compartments"] as Dictionary)[compartment_id] = true
	var label := zone_display_label(state, compartment_id)
	var event := {
		"kind": "section_vented",
		"compartment_id": compartment_id,
		"label": label,
		"reason": str(context.get("reason", "manual_command")),
		"opening_area": forced_area,
		"tick": tick
	}
	(result["events"] as Array).append(event)
	(result["log_lines"] as Array).append("EMERGENCY VENT — %s opened to vacuum via vent hatch (%.2f m²). Irreversible." % [label, forced_area])
	var pressure_eval := PressureSystemScript.evaluate_topology(state, context)
	for raw_event in pressure_eval.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("compartment_id", "")) == compartment_id:
			(result["events"] as Array).append((raw_event as Dictionary).duplicate(true))
	for raw_line in pressure_eval.get("log_lines", []):
		if str(raw_line).contains(label):
			(result["log_lines"] as Array).append(str(raw_line))
	result["changed"] = true
	return result

## Seals the compartment's intact internal boundaries: blocks gas exchange and
## crew transit. Breached boundaries cannot be door-sealed (patch deferred).
static func seal_section(state: Dictionary, compartment_id: String, context: Dictionary = {}) -> Dictionary:
	var result := {"changed": false, "reason": "", "events": [], "log_lines": [], "sealed_panels": [], "compartment_id": compartment_id}
	if state.is_empty() or not is_enabled(state):
		result["reason"] = "disabled"
		return result
	var comp := _compartment(state, compartment_id)
	if comp.is_empty():
		result["reason"] = "unknown_compartment"
		return result
	var dc := get_dc_state(state)
	if not (dc.get("sealed_panels", {}) is Dictionary):
		dc["sealed_panels"] = {}
	if not (dc.get("sealed_compartments", {}) is Dictionary):
		dc["sealed_compartments"] = {}
	var sealed_panels: Dictionary = dc["sealed_panels"]
	var panel_state: Dictionary = state.get("panel_state", {}) if state.get("panel_state", {}) is Dictionary else {}
	var boundaries: Array = comp.get("boundaries", [])
	var sealed_ids: Array[String] = []
	var breached := 0
	var panel_ids: Array[String] = []
	for raw_boundary in boundaries:
		if not (raw_boundary is Dictionary):
			continue
		var boundary: Dictionary = raw_boundary
		if str(boundary.get("neighbor", "")).is_empty():
			continue
		panel_ids.append(str(boundary.get("panel_id", "")))
	panel_ids.sort()
	for panel_id in panel_ids:
		if panel_id.is_empty():
			continue
		var pstate := str(panel_state.get(panel_id, "intact"))
		if pstate == "breached" or pstate == "destroyed":
			breached += 1
			continue
		if not sealed_panels.has(panel_id):
			sealed_panels[panel_id] = true
			sealed_ids.append(panel_id)
	var label := zone_display_label(state, compartment_id)
	if sealed_ids.is_empty():
		result["reason"] = "breached_boundary" if breached > 0 else "no_boundaries"
		(result["log_lines"] as Array).append("Cannot seal %s — no intact internal bulkhead can be closed (breached bulkheads need patching)." % label)
		return result
	(dc["sealed_compartments"] as Dictionary)[compartment_id] = true
	var tick := int(context.get("tick", 0))
	var event := {
		"kind": "section_sealed",
		"compartment_id": compartment_id,
		"label": label,
		"panels": sealed_ids,
		"breached_skipped": breached,
		"tick": tick
	}
	(result["events"] as Array).append(event)
	(result["log_lines"] as Array).append("SEALED — %s bulkheads closed; gas exchange and crew transit blocked." % label)
	if breached > 0:
		(result["log_lines"] as Array).append("Breached bulkhead in %s cannot be door-sealed — patch job deferred." % label)
	result["sealed_panels"] = sealed_ids
	PressureSystemScript.evaluate_topology(state, context)
	result["changed"] = true
	return result

static func unseal_section(state: Dictionary, compartment_id: String, context: Dictionary = {}) -> Dictionary:
	var result := {"changed": false, "reason": "", "events": [], "log_lines": [], "compartment_id": compartment_id}
	if state.is_empty() or not is_enabled(state):
		result["reason"] = "disabled"
		return result
	var comp := _compartment(state, compartment_id)
	if comp.is_empty():
		result["reason"] = "unknown_compartment"
		return result
	var dc := get_dc_state(state)
	var sealed_panels: Dictionary = dc.get("sealed_panels", {}) if dc.get("sealed_panels", {}) is Dictionary else {}
	var removed := 0
	for raw_boundary in comp.get("boundaries", []):
		if raw_boundary is Dictionary:
			var panel_id := str((raw_boundary as Dictionary).get("panel_id", ""))
			if sealed_panels.has(panel_id):
				sealed_panels.erase(panel_id)
				removed += 1
	if removed <= 0:
		result["reason"] = "not_sealed"
		return result
	if dc.get("sealed_compartments", {}) is Dictionary:
		(dc["sealed_compartments"] as Dictionary).erase(compartment_id)
	result["changed"] = true
	var tick := int(context.get("tick", 0))
	(result["events"] as Array).append({"kind": "section_unsealed", "compartment_id": compartment_id, "label": zone_display_label(state, compartment_id), "tick": tick})
	(result["log_lines"] as Array).append("Unsealed — %s bulkheads reopened." % zone_display_label(state, compartment_id))
	PressureSystemScript.evaluate_topology(state, context)
	return result

## Automatic DC vent: online vent_hatch + powered coordinator + no crew pool in zone.
static func _auto_vent_fires(state: Dictionary, result: Dictionary, tick_index: int) -> void:
	var coordinator_count := online_coordinator_count(state)
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	var dc := get_dc_state(state)
	if not (dc.get("auto_vent_withheld", {}) is Dictionary):
		dc["auto_vent_withheld"] = {}
	var withheld: Dictionary = dc["auto_vent_withheld"]
	var ids: Array[String] = []
	for raw_id in topology.get("order", []):
		ids.append(str(raw_id))
	ids.sort()
	for comp_id in ids:
		var comp = compartments.get(comp_id, null)
		if not (comp is Dictionary):
			continue
		if not bool((comp as Dictionary).get("fire_active", false)):
			withheld.erase(comp_id)
			continue
		var vented: Dictionary = dc.get("vented_compartments", {}) if dc.get("vented_compartments", {}) is Dictionary else {}
		if vented.has(comp_id):
			withheld.erase(comp_id)
			continue
		var reason := ""
		if coordinator_count <= 0:
			reason = "no_online_coordinator"
		elif not compartment_has_online_vent_hatch(state, comp_id):
			reason = "no_online_vent_hatch"
		elif compartment_crew_present(state, comp_id):
			reason = "crew_pool_present"
		if not reason.is_empty():
			# Throttled: one line per compartment per reason until the reason changes.
			if str(withheld.get(comp_id, "")) != reason:
				withheld[comp_id] = reason
				var label := zone_display_label(state, comp_id)
				var detail := ""
				match reason:
					"no_online_coordinator":
						detail = "no online damage-control coordinator"
					"no_online_vent_hatch":
						detail = "no online vent hatch in the zone"
					"crew_pool_present":
						detail = "crew pool present in the zone"
					_:
						detail = reason
				var withheld_event := {
					"kind": "auto_vent_withheld",
					"compartment_id": comp_id,
					"label": label,
					"reason": reason,
					"tick": tick_index
				}
				(result["events"] as Array).append(withheld_event)
				(result["log_lines"] as Array).append("Auto-vent withheld \u2014 %s fire: %s." % [label, detail])
			continue
		withheld.erase(comp_id)
		var vent := vent_section(state, comp_id, {"tick": tick_index, "reason": "auto_fire_suppression"})
		if bool(vent.get("changed", false)):
			(result["events"] as Array).append_array(vent.get("events", []))
			(result["log_lines"] as Array).append_array(vent.get("log_lines", []))
			if not result.has("vent_changes"):
				result["vent_changes"] = []
			(result["vent_changes"] as Array).append(comp_id)

# --- Tick --------------------------------------------------------------------

static func tick(state: Dictionary, delta: float, tick_index: int = 0) -> Dictionary:
	var result := {
		"events": [],
		"log_lines": [],
		"damage_loads": [],
		"valve_changes": [],
		"vent_changes": []
	}
	if state.is_empty() or delta <= 0.0 or not is_enabled(state):
		return result
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	if topology.is_empty() or not bool(topology.get("enabled", false)):
		return result
	var dc := get_dc_state(state)
	_consume_vent_losses(state, result, tick_index)
	_auto_vent_fires(state, result, tick_index)
	_transfer_and_vent(state, delta, result, tick_index)
	_update_fires(state, delta, result, tick_index)
	_generate_fire_damage(state, delta, result, tick_index)
	_update_response_queue(state, delta, result, tick_index)
	return result

static func _consume_vent_losses(state: Dictionary, result: Dictionary, tick_index: int) -> void:
	var topology: Dictionary = state.get("compartments", {})
	var losses: Dictionary = topology.get("vent_losses", {}) if topology.get("vent_losses", {}) is Dictionary else {}
	var lost_fuel := float(losses.get("fuel", 0.0))
	var lost_gas := float(losses.get("gas", 0.0))
	var fire_lost := bool(losses.get("fire_lost", false))
	if lost_fuel <= EPSILON and lost_gas <= EPSILON and not fire_lost:
		return
	if lost_fuel > EPSILON:
		var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
		if not fuel_state.is_empty():
			var retained := maxf(float(fuel_state.get("retained_in_compartments", 0.0)), 0.0)
			var moved := minf(retained, lost_fuel)
			fuel_state["retained_in_compartments"] = retained - moved
			fuel_state["vented_outside"] = float(fuel_state.get("vented_outside", 0.0)) + moved
			fuel_state["total_vented"] = float(fuel_state.get("vented_outside", 0.0))
	topology["vent_losses"] = {"fuel": 0.0, "gas": 0.0, "fire_lost": false}
	var event := {
		"kind": "compartment_boundary_loss",
		"fuel_vented": lost_fuel,
		"gas_vented": lost_gas,
		"fire_vented": fire_lost,
		"tick": tick_index
	}
	(result["events"] as Array).append(event)
	if lost_fuel > EPSILON or fire_lost:
		(result["log_lines"] as Array).append("Compartment boundary lost \u2014 %.2f t released fuel vented to vacuum." % lost_fuel)

static func _transfer_and_vent(state: Dictionary, delta: float, result: Dictionary, tick_index: int) -> void:
	var topology: Dictionary = state.get("compartments", {})
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	var fire_cfg := fire_config(state)
	var conductance := maxf(float(fire_cfg.get("vent_conductance", 12.0)), 0.0)
	var oxygen_cfg := oxygen_config(state)
	var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	# Vent from compartments with external openings.
	for raw_id in order:
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		var external_area := float(comp.get("external_open_area", 0.0))
		var released := maxf(float(comp.get("released_fuel", 0.0)), 0.0)
		if external_area <= EPSILON:
			if bool(comp.get("fuel_venting", false)) and released <= EPSILON:
				comp["fuel_venting"] = false
			continue
		var volume := maxf(float(comp.get("volume", 0.0)), EPSILON)
		var decay := exp(-conductance * external_area / volume * delta)
		var removed := released * (1.0 - decay)
		if removed > EPSILON:
			comp["released_fuel"] = maxf(released - removed, 0.0)
			if not fuel_state.is_empty():
				var retained := maxf(float(fuel_state.get("retained_in_compartments", 0.0)), 0.0)
				var moved := minf(retained, removed)
				fuel_state["retained_in_compartments"] = retained - moved
				fuel_state["vented_outside"] = float(fuel_state.get("vented_outside", 0.0)) + moved
				fuel_state["total_vented"] = float(fuel_state.get("vented_outside", 0.0))
			if not bool(comp.get("fuel_venting", false)):
				comp["fuel_venting"] = true
				var label := zone_display_label(state, comp_id)
				var event := {
					"kind": "compartment_fuel_venting",
					"compartment_id": comp_id,
					"label": label,
					"amount": removed,
					"tick": tick_index
				}
				(result["events"] as Array).append(event)
				(result["log_lines"] as Array).append("%s released fuel venting to vacuum through hull breach." % label)
	# Exchange fuel/oxygen/heat across breached internal openings only.
	var links: Array = topology.get("exchange_links", [])
	var sorted_links: Array[Dictionary] = []
	for raw_link in links:
		if raw_link is Dictionary:
			sorted_links.append(raw_link)
	sorted_links.sort_custom(func(first, second):
		var first_key := "%s|%s|%s" % [str(first.get("a", "")), str(first.get("b", "")), str(first.get("panel_id", ""))]
		var second_key := "%s|%s|%s" % [str(second.get("a", "")), str(second.get("b", "")), str(second.get("panel_id", ""))]
		return first_key < second_key
	)
	for link in sorted_links:
		var area := float(link.get("area", 0.0))
		if area <= EPSILON:
			continue
		var comp_a = compartments.get(str(link.get("a", "")), null)
		var comp_b = compartments.get(str(link.get("b", "")), null)
		if not (comp_a is Dictionary) or not (comp_b is Dictionary):
			continue
		var volume_a := maxf(float((comp_a as Dictionary).get("volume", 0.0)), EPSILON)
		var volume_b := maxf(float((comp_b as Dictionary).get("volume", 0.0)), EPSILON)
		var denominator := (1.0 / volume_a) + (1.0 / volume_b)
		var lambda := conductance * area * denominator
		var factor := 1.0 - exp(-lambda * delta)
		# Fuel transfer
		var fuel_a := float((comp_a as Dictionary).get("released_fuel", 0.0))
		var fuel_b := float((comp_b as Dictionary).get("released_fuel", 0.0))
		var fuel_diff := (fuel_b / volume_b) - (fuel_a / volume_a)
		if absf(fuel_diff) > EPSILON:
			var transfer := fuel_diff * factor / denominator
			transfer = minf(transfer, fuel_b) if transfer > 0.0 else -minf(-transfer, fuel_a)
			if absf(transfer) > EPSILON:
				(comp_a as Dictionary)["released_fuel"] = maxf(fuel_a + transfer, 0.0)
				(comp_b as Dictionary)["released_fuel"] = maxf(fuel_b - transfer, 0.0)
		# Oxygen fraction exchange (conservative oxygen mass)
		var ox_a := float((comp_a as Dictionary).get("oxygen_fraction", 0.0))
		var ox_b := float((comp_b as Dictionary).get("oxygen_fraction", 0.0))
		var ox_diff := ox_b - ox_a
		if absf(ox_diff) > EPSILON:
			var ox_transfer := ox_diff * factor / denominator
			ox_transfer = minf(ox_transfer, ox_b * volume_b) if ox_transfer > 0.0 else -minf(-ox_transfer, ox_a * volume_a)
			if absf(ox_transfer) > EPSILON:
				(comp_a as Dictionary)["oxygen_fraction"] = maxf((ox_a * volume_a + ox_transfer) / volume_a, 0.0)
				(comp_b as Dictionary)["oxygen_fraction"] = maxf((ox_b * volume_b - ox_transfer) / volume_b, 0.0)
		# Heat exchange (intensive, volume weighted)
		var heat_a := float((comp_a as Dictionary).get("heat", 0.0))
		var heat_b := float((comp_b as Dictionary).get("heat", 0.0))
		var heat_diff := heat_b - heat_a
		if absf(heat_diff) > EPSILON:
			var heat_transfer := heat_diff * factor / denominator
			heat_transfer = minf(heat_transfer, maxf(heat_b * volume_b, 0.0)) if heat_transfer > 0.0 else -minf(-heat_transfer, maxf(heat_a * volume_a, 0.0))
			if absf(heat_transfer) > EPSILON:
				(comp_a as Dictionary)["heat"] = maxf(heat_a + heat_transfer / volume_a, 0.0)
				(comp_b as Dictionary)["heat"] = maxf(heat_b - heat_transfer / volume_b, 0.0)

static func _update_fires(state: Dictionary, delta: float, result: Dictionary, tick_index: int) -> void:
	var topology: Dictionary = state.get("compartments", {})
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	var fire_cfg := fire_config(state)
	var oxygen_cfg := oxygen_config(state)
	var min_fuel := maxf(float(fire_cfg.get("ignition_min_fuel_tonnes", 0.05)), 0.0)
	var min_oxygen := maxf(float(fire_cfg.get("min_oxygen_fraction", 0.12)), 0.0)
	var min_pressure := maxf(float(oxygen_cfg.get("min_pressure_kpa", 5.0)), 0.0)
	var burn_rate := maxf(float(fire_cfg.get("fuel_burn_rate_per_s", 0.15)), 0.0)
	var oxygen_per_fuel := maxf(float(fire_cfg.get("oxygen_consumption_per_fuel", 0.12)), 0.0)
	var heat_gain := maxf(float(fire_cfg.get("heat_gain_per_s", 30.0)), 0.0)
	var heat_loss := maxf(float(fire_cfg.get("heat_loss_per_s", 4.0)), 0.0)
	var max_heat := maxf(float(fire_cfg.get("max_heat", 100.0)), 1.0)
	var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	for raw_id in order:
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		if not bool(comp.get("fire_active", false)):
			comp["heat"] = maxf(float(comp.get("heat", 0.0)) - heat_loss * delta, 0.0)
			continue
		var released := float(comp.get("released_fuel", 0.0))
		var oxygen := float(comp.get("oxygen_fraction", 0.0))
		var pressure := float(comp.get("pressure", 0.0))
		var fuel_ok := released >= min_fuel
		var oxygen_ok := oxygen >= min_oxygen and pressure >= min_pressure
		if not fuel_ok or not oxygen_ok:
			comp["fire_active"] = false
			var label := zone_display_label(state, comp_id)
			var reason := "fuel exhausted" if not fuel_ok else "oxidizer unavailable"
			var event := {
				"kind": "compartment_fire_out",
				"compartment_id": comp_id,
				"label": label,
				"reason": reason,
				"tick": tick_index
			}
			(result["events"] as Array).append(event)
			(result["log_lines"] as Array).append("%s fire out \u2014 %s." % [label, reason])
			continue
		var burn := minf(released, burn_rate * delta)
		comp["released_fuel"] = maxf(released - burn, 0.0)
		comp["fire_burned"] = float(comp.get("fire_burned", 0.0)) + burn
		comp["oxygen_fraction"] = maxf(oxygen - burn * oxygen_per_fuel, 0.0)
		if not fuel_state.is_empty():
			var retained := maxf(float(fuel_state.get("retained_in_compartments", 0.0)), 0.0)
			fuel_state["retained_in_compartments"] = maxf(retained - minf(retained, burn), 0.0)
			fuel_state["burned_in_fire"] = float(fuel_state.get("burned_in_fire", 0.0)) + burn
		var heat := float(comp.get("heat", 0.0))
		comp["heat"] = clampf(heat + (heat_gain - heat_loss) * delta, 0.0, max_heat)

static func _generate_fire_damage(state: Dictionary, delta: float, result: Dictionary, tick_index: int) -> void:
	var topology: Dictionary = state.get("compartments", {})
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	var fire_cfg := fire_config(state)
	var threshold := maxf(float(fire_cfg.get("damage_heat_threshold", 10.0)), 0.0)
	var scale := maxf(float(fire_cfg.get("damage_scale_per_heat", 0.35)), 0.0)
	var max_damage := maxf(float(fire_cfg.get("max_damage_per_tick", 0.25)), 0.0)
	var max_targets := maxi(int(fire_cfg.get("max_targets_per_tick", 6)), 0)
	if max_targets <= 0 or max_damage <= 0.0:
		return
	var module_state: Dictionary = state.get("module_state", {}) if state.get("module_state", {}) is Dictionary else {}
	var panel_state: Dictionary = state.get("panel_state", {}) if state.get("panel_state", {}) is Dictionary else {}
	var loads: Array = result["damage_loads"]
	for raw_id in order:
		if loads.size() >= max_targets:
			break
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		if not bool(comp.get("fire_active", false)):
			continue
		var heat := float(comp.get("heat", 0.0))
		if heat < threshold:
			continue
		var amount := minf(max_damage, (heat - threshold) * scale * delta)
		if amount <= EPSILON:
			continue
		var module_ids: Array[String] = []
		for raw_module_id in comp.get("module_ids", []):
			module_ids.append(str(raw_module_id))
		module_ids.sort()
		for module_id in module_ids:
			if loads.size() >= max_targets:
				break
			if str(module_state.get(module_id, "intact")) == "destroyed":
				continue
			loads.append({
				"kind": "module",
				"id": module_id,
				"amount": amount,
				"compartment_id": comp_id,
				"cause": "fire_heat",
				"tick": tick_index
			})
		var panel_ids: Array[String] = []
		for raw_boundary in comp.get("boundaries", []):
			if raw_boundary is Dictionary:
				var panel_id := str((raw_boundary as Dictionary).get("panel_id", ""))
				if not panel_id.is_empty() and not panel_ids.has(panel_id):
					panel_ids.append(panel_id)
		panel_ids.sort()
		for panel_id in panel_ids:
			if loads.size() >= max_targets:
				break
			if str(panel_state.get(panel_id, "intact")) == "destroyed":
				continue
			loads.append({
				"kind": "panel",
				"id": panel_id,
				"amount": amount,
				"compartment_id": comp_id,
				"cause": "fire_heat",
				"tick": tick_index
			})

# --- Incident queue and teams ------------------------------------------------

## Fixed priority policy: incidents are ordered by response.priority_order
## (default fire > fuel_release > link_rupture), then stable ID.
##
## Capacity is `online coordinators x response.max_concurrent_jobs`. A team is
## assigned only when it can actually reach the incident zone through intact
## bulkheads; the crew then travels (travel_seconds_per_hop per compartment
## hop), sets up (procedure familiarity), and works the incident. The team that
## can start work soonest wins the job, so a local crew with the right gear
## beats a remote one, and a standardized backup beats a mismatched one.
static func _update_response_queue(state: Dictionary, delta: float, result: Dictionary, tick_index: int) -> void:
	var dc := get_dc_state(state)
	var coordinator_count := online_coordinator_count(state)
	if coordinator_count <= 0:
		return
	var response_cfg := response_config(state)
	var teams_cfg := teams_config(state)
	var incident_profiles: Dictionary = teams_cfg.get("incident_profiles", {}) if teams_cfg.get("incident_profiles", {}) is Dictionary else {}
	var readiness_cfg: Dictionary = teams_cfg.get("readiness", {}) if teams_cfg.get("readiness", {}) is Dictionary else {}
	var max_jobs := coordinator_count * maxi(int(response_cfg.get("max_concurrent_jobs", 1)), 1)
	var job_duration := maxf(float(response_cfg.get("job_duration_seconds", 0.75)), 0.0)
	var priority_order: Array = response_cfg.get("priority_order", ["fire", "fuel_release", "link_rupture"])
	var priority_by_kind: Dictionary = {}
	for index in range(priority_order.size()):
		priority_by_kind[str(priority_order[index])] = index
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	var module_state: Dictionary = state.get("module_state", {}) if state.get("module_state", {}) is Dictionary else {}
	var job_state: Dictionary = dc.get("jobs", {}) if dc.get("jobs", {}) is Dictionary else {}
	var incidents: Dictionary = dc.get("incidents", {}) if dc.get("incidents", {}) is Dictionary else {}
	var stats: Dictionary = dc.get("stats", {}) if dc.get("stats", {}) is Dictionary else {}
	var recovery_per_second := maxf(float(readiness_cfg.get("recovery_per_second", 0.08)), 0.0)
	# Refresh team module status and recover readiness.
	for raw_team_id in teams.keys():
		var team_id := str(raw_team_id)
		var team: Dictionary = teams[team_id]
		if str(module_state.get(team_id, "intact")) == "destroyed":
			team["available"] = false
			team["readiness"] = 0.0
			if not str(team.get("busy_job_id", "")).is_empty():
				job_state.erase(str(team.get("busy_job_id", "")))
				team["busy_job_id"] = ""
			continue
		var readiness := float(team.get("readiness", 1.0))
		if readiness < 1.0:
			team["readiness"] = minf(1.0, readiness + recovery_per_second * delta)
	# Detect current incidents.
	var detected: Dictionary = {}
	var topology: Dictionary = state.get("compartments", {})
	for raw_comp_id in topology.get("order", []):
		var comp_id := str(raw_comp_id)
		var comp: Dictionary = (topology.get("compartments", {}) as Dictionary).get(comp_id, {})
		if bool(comp.get("fire_active", false)):
			detected["fire:%s" % comp_id] = {"kind": "fire", "compartment_id": comp_id}
		elif float(comp.get("released_fuel", 0.0)) >= maxf(float(fire_config(state).get("ignition_min_fuel_tonnes", 0.05)), 0.0):
			detected["fuel_release:%s" % comp_id] = {"kind": "fuel_release", "compartment_id": comp_id}
	var fuel_state: Dictionary = state.get("fuel_state", {}) if state.get("fuel_state", {}) is Dictionary else {}
	var ruptures: Dictionary = fuel_state.get("link_ruptures", {}) if fuel_state.get("link_ruptures", {}) is Dictionary else {}
	var rupture_ids: Array[String] = []
	for raw_link_id in ruptures.keys():
		rupture_ids.append(str(raw_link_id))
	rupture_ids.sort()
	for link_id in rupture_ids:
		detected["link_rupture:%s" % link_id] = {"kind": "link_rupture", "link_id": link_id, "compartment_id": ""}
	# Prune stale incidents and cancel stale jobs.
	var resolved: Dictionary = dc.get("resolved", {}) if dc.get("resolved", {}) is Dictionary else {}
	for raw_incident_id in incidents.keys():
		var incident_id := str(raw_incident_id)
		if detected.has(incident_id):
			continue
		incidents.erase(incident_id)
		resolved.erase(incident_id)
		if job_state.has(incident_id):
			var job: Dictionary = job_state[incident_id]
			var team_id := str(job.get("team_id", ""))
			if teams.has(team_id):
				(teams[team_id] as Dictionary)["busy_job_id"] = ""
			job_state.erase(incident_id)
	for raw_incident_id in resolved.keys():
		if not detected.has(str(raw_incident_id)):
			resolved.erase(raw_incident_id)
	dc["incidents"] = incidents
	dc["jobs"] = job_state
	# Add new incidents not already resolved.
	var detected_ids: Array[String] = []
	for raw_id in detected.keys():
		detected_ids.append(str(raw_id))
	detected_ids.sort()
	for incident_id in detected_ids:
		var info: Dictionary = detected[incident_id]
		var signature := _incident_signature(state, incident_id, info)
		if resolved.get(incident_id, "") == signature:
			continue
		if incidents.has(incident_id):
			continue
		incidents[incident_id] = {
			"id": incident_id,
			"kind": str(info.get("kind", "")),
			"compartment_id": str(info.get("compartment_id", "")),
			"link_id": str(info.get("link_id", "")),
			"priority": int(priority_by_kind.get(str(info.get("kind", "")), 99)),
			"created_tick": tick_index
		}
		var event := {
			"kind": "response_incident_queued",
			"incident_id": incident_id,
			"incident_kind": str(info.get("kind", "")),
			"compartment_id": str(info.get("compartment_id", "")),
			"link_id": str(info.get("link_id", "")),
			"tick": tick_index
		}
		(result["events"] as Array).append(event)
		var label := zone_display_label(state, str(info.get("compartment_id", "")))
		if label.is_empty() and not str(info.get("link_id", "")).is_empty():
			label = _link_label(str(info.get("link_id", "")))
		(result["log_lines"] as Array).append("Damage control queued %s response for %s." % [str(info.get("kind", "")).replace("_", " "), label])
	# Advance active jobs: travel -> setup -> work.
	var job_ids: Array[String] = []
	for raw_id in job_state.keys():
		job_ids.append(str(raw_id))
	job_ids.sort()
	for job_id in job_ids:
		var job: Dictionary = job_state[job_id]
		var job_team_id := str(job.get("team_id", ""))
		if not incidents.has(job_id):
			if teams.has(job_team_id):
				(teams[job_team_id] as Dictionary)["busy_job_id"] = ""
			job_state.erase(job_id)
			continue
		# Access lost mid-response: the route can be cut while the crew is moving.
		if str(job.get("phase", "work")) != "work":
			var target_zone := str(job.get("compartment_id", ""))
			var home_zone := ""
			if teams.has(job_team_id):
				home_zone = str((teams[job_team_id] as Dictionary).get("home_zone", ""))
			if not target_zone.is_empty() and not home_zone.is_empty() and zone_distance(state, home_zone, target_zone) < 0:
				if teams.has(job_team_id):
					(teams[job_team_id] as Dictionary)["busy_job_id"] = ""
				job_state.erase(job_id)
				resolved.erase(job_id)
				stats["cancelled_access_losses"] = int(stats.get("cancelled_access_losses", 0)) + 1
				(result["events"] as Array).append({
					"kind": "response_job_cancelled",
					"job_id": job_id,
					"team_id": job_team_id,
					"reason": "access_lost",
					"tick": tick_index
				})
				(result["log_lines"] as Array).append("Damage control team %s lost access to %s \u2014 response cancelled." % [
					job_team_id, zone_display_label(state, target_zone)])
				continue
		if str(job.get("phase", "work")) == "travel":
			job["travel_remaining"] = maxf(float(job.get("travel_remaining", 0.0)) - delta, 0.0)
			if float(job.get("travel_remaining", 0.0)) > 0.0001:
				continue
			job["phase"] = "setup"
			job["arrived_tick"] = tick_index
			(result["log_lines"] as Array).append("Damage control team %s reached %s." % [
				job_team_id, zone_display_label(state, str(job.get("compartment_id", "")))])
		if str(job.get("phase", "work")) == "setup":
			if float(job.get("setup_remaining", 0.0)) > 0.0:
				job["setup_remaining"] = maxf(float(job.get("setup_remaining", 0.0)) - delta, 0.0)
				if float(job.get("setup_remaining", 0.0)) > 0.0001:
					continue
			job["phase"] = "work"
			job["started_tick"] = tick_index
			var started_event := {
				"kind": "response_job_started",
				"job_id": job_id,
				"team_id": job_team_id,
				"compartment_id": str(job.get("compartment_id", "")),
				"incident_kind": str(job.get("incident_kind", "")),
				"tick": tick_index
			}
			(result["events"] as Array).append(started_event)
			(result["log_lines"] as Array).append("Damage control team %s started %s response in %s." % [
				job_team_id,
				str(job.get("incident_kind", "")).replace("_", " "),
				zone_display_label(state, str(job.get("compartment_id", "")))])
			continue
		job["work_remaining"] = float(job.get("work_remaining", job_duration)) - delta
		if float(job["work_remaining"]) <= 0.0001:
			job["complete_tick"] = tick_index
			_complete_job(state, job, job_id, result, tick_index)
			if teams.has(job_team_id):
				(teams[job_team_id] as Dictionary)["busy_job_id"] = ""
				(teams[job_team_id] as Dictionary)["jobs_completed"] = int((teams[job_team_id] as Dictionary).get("jobs_completed", 0)) + 1
			job_state.erase(job_id)
			incidents.erase(job_id)
			var info_for_resolve: Dictionary = detected.get(job_id, {})
			if not info_for_resolve.is_empty():
				resolved[job_id] = _incident_signature(state, job_id, info_for_resolve)
			stats["jobs_total"] = int(stats.get("jobs_total", 0)) + 1
			if bool(job.get("local", false)):
				stats["jobs_local"] = int(stats.get("jobs_local", 0)) + 1
			else:
				stats["jobs_reassigned"] = int(stats.get("jobs_reassigned", 0)) + 1
			if bool(job.get("profile_match", false)):
				stats["jobs_profile_match"] = int(stats.get("jobs_profile_match", 0)) + 1
			stats["setup_seconds_total"] = float(stats.get("setup_seconds_total", 0.0)) + float(job.get("setup_seconds", 0.0))
			stats["travel_seconds_total"] = float(stats.get("travel_seconds_total", 0.0)) + float(job.get("travel_seconds", 0.0))
	dc["jobs"] = job_state
	dc["incidents"] = incidents
	dc["resolved"] = resolved
	dc["stats"] = stats
	# Assign pending incidents within capacity.
	if job_state.size() >= max_jobs:
		return
	var pending: Array[Dictionary] = []
	for raw_id in incidents.keys():
		var incident_id := str(raw_id)
		if job_state.has(incident_id):
			continue
		pending.append(incidents[incident_id])
	pending.sort_custom(func(first, second):
		var fp := int(first.get("priority", 99))
		var sp := int(second.get("priority", 99))
		if fp != sp:
			return fp < sp
		return str(first.get("id", "")) < str(second.get("id", ""))
	)
	for incident in pending:
		if job_state.size() >= max_jobs:
			break
		var incident_id := str(incident.get("id", ""))
		var comp_id := str(incident.get("compartment_id", ""))
		if comp_id.is_empty() and not str(incident.get("link_id", "")).is_empty():
			var link := _link_record(state, str(incident.get("link_id", "")))
			if not link.is_empty():
				comp_id = _link_compartment(state, link)
		var required_profile := str(incident_profiles.get(str(incident.get("kind", "")), "general"))
		var chosen_team := _select_team(state, teams, comp_id, required_profile)
		if chosen_team.is_empty():
			continue
		var team_id := str(chosen_team.get("id", ""))
		var team: Dictionary = teams[team_id]
		var local := bool(chosen_team.get("local", false))
		var profile := str(team.get("profile", "general"))
		var hops := int(chosen_team.get("hops", 0))
		var travel := float(chosen_team.get("travel_seconds", 0.0))
		var setup_seconds := float(chosen_team.get("setup_seconds", 0.0))
		var duration_multiplier := float(chosen_team.get("duration_multiplier", 1.0))
		var duration := job_duration * maxf(duration_multiplier, 1.0)
		var serial := int(dc.get("job_serial", 0)) + 1
		dc["job_serial"] = serial
		var action := _job_action_for(state, incident)
		var phase := "travel"
		var started_tick := -1
		if travel <= 0.0001:
			phase = "setup"
			if setup_seconds <= 0.0001:
				phase = "work"
				started_tick = tick_index
		var job := {
			"job_id": incident_id,
			"incident_id": incident_id,
			"incident_kind": str(incident.get("kind", "")),
			"compartment_id": comp_id,
			"link_id": str(incident.get("link_id", "")),
			"team_id": team_id,
			"profile_match": profile == required_profile,
			"local": local,
			"hops": hops,
			"travel_seconds": travel,
			"setup_seconds": setup_seconds,
			"action": action,
			"phase": phase,
			"assigned_tick": tick_index,
			"arrived_tick": tick_index if travel <= 0.0001 else -1,
			"travel_remaining": maxf(travel, 0.0),
			"setup_remaining": maxf(setup_seconds, 0.0),
			"work_remaining": duration,
			"started_tick": started_tick,
			"complete_tick": -1,
			"serial": serial
		}
		job_state[incident_id] = job
		team["busy_job_id"] = incident_id
		var assign_event := {
			"kind": "response_job_assigned",
			"job_id": incident_id,
			"team_id": team_id,
			"incident_kind": str(incident.get("kind", "")),
			"compartment_id": comp_id,
			"travel_seconds": travel,
			"hops": hops,
			"setup_seconds": setup_seconds,
			"assigned_tick": tick_index,
			"started_tick": started_tick
		}
		(result["events"] as Array).append(assign_event)
		var label := zone_display_label(state, comp_id)
		if travel > 0.0:
			(result["log_lines"] as Array).append("Damage control team %s moving to %s \u2014 %.1f s travel over %d compartment hop(s)." % [
				team_id, label, travel, hops])
		if setup_seconds > 0.0:
			(result["log_lines"] as Array).append("Damage control team %s needs %.1f s procedure setup for %s." % [
				team_id, setup_seconds, label])
		if started_tick == tick_index:
			(result["events"] as Array).append({
				"kind": "response_job_started",
				"job_id": incident_id,
				"team_id": team_id,
				"compartment_id": comp_id,
				"incident_kind": str(incident.get("kind", "")),
				"tick": tick_index
			})

static func _incident_signature(state: Dictionary, incident_id: String, info: Dictionary) -> String:
	var kind := str(info.get("kind", ""))
	var comp_id := str(info.get("compartment_id", ""))
	if kind == "fire":
		return "fire:%s" % comp_id
	if kind == "fuel_release":
		return "fuel_release:%s" % comp_id
	if kind == "link_rupture":
		return "link_rupture:%s" % str(info.get("link_id", ""))
	return "%s:%s" % [kind, incident_id]

## Picks the team that can start work soonest.
##
## Cost model per candidate: travel (compartment hops) + setup (procedure
## familiarity), both inflated when the team is fatigued. The winner is the
## earliest starter; ties break on work multiplier, then team id. A team that
## cannot reach the zone at all is never a candidate.
static func _select_team(state: Dictionary, teams: Dictionary, compartment_id: String, required_profile: String) -> Dictionary:
	var teams_cfg := teams_config(state)
	var readiness_cfg: Dictionary = teams_cfg.get("readiness", {}) if teams_cfg.get("readiness", {}) is Dictionary else {}
	var degraded_threshold := maxf(float(readiness_cfg.get("degraded_threshold", 0.75)), 0.0)
	var degraded_setup_multiplier := maxf(float(readiness_cfg.get("degraded_setup_multiplier", 1.5)), 1.0)
	var degraded_work_multiplier := maxf(float(readiness_cfg.get("degraded_work_multiplier", 1.35)), 1.0)
	var candidates: Array[Dictionary] = []
	var team_ids: Array[String] = []
	for raw_id in teams.keys():
		team_ids.append(str(raw_id))
	team_ids.sort()
	for team_id in team_ids:
		var team: Dictionary = teams[team_id]
		if not bool(team.get("available", false)):
			continue
		if not str(team.get("busy_job_id", "")).is_empty():
			continue
		var readiness := float(team.get("readiness", 1.0))
		if readiness <= 0.0:
			continue
		var home_zone := str(team.get("home_zone", ""))
		if compartment_id.is_empty() or home_zone.is_empty():
			continue
		var hops := zone_distance(state, home_zone, compartment_id)
		if hops < 0:
			continue
		var local := hops == 0
		var matched := str(team.get("profile", "general")) == required_profile
		var setup_seconds := float(teams_cfg.get("compatible_setup_seconds", 0.0))
		var duration_multiplier := float(teams_cfg.get("compatible_duration_multiplier", 1.0))
		if local:
			setup_seconds = float(teams_cfg.get("local_setup_seconds", 0.0))
			duration_multiplier = float(teams_cfg.get("local_duration_multiplier", 1.0))
		elif not matched:
			setup_seconds = float(teams_cfg.get("mismatch_setup_seconds", 2.0))
			duration_multiplier = float(teams_cfg.get("mismatch_duration_multiplier", 1.1))
		var travel := travel_seconds(state, home_zone, compartment_id)
		if readiness < degraded_threshold:
			setup_seconds *= degraded_setup_multiplier
			duration_multiplier *= degraded_work_multiplier
		candidates.append({
			"id": team_id,
			"team": team,
			"local": local,
			"hops": hops,
			"travel_seconds": travel,
			"setup_seconds": setup_seconds,
			"duration_multiplier": duration_multiplier,
			"start_delay": travel + setup_seconds
		})
	candidates.sort_custom(func(first, second):
		var fd := float(first.get("start_delay", INF))
		var sd := float(second.get("start_delay", INF))
		if absf(fd - sd) > 0.0001:
			return fd < sd
		var fw := float(first.get("duration_multiplier", 1.0))
		var sw := float(second.get("duration_multiplier", 1.0))
		if absf(fw - sw) > 0.0001:
			return fw < sw
		return str(first.get("id", "")) < str(second.get("id", ""))
	)
	if candidates.is_empty():
		return {}
	return candidates[0]

static func _job_action_for(state: Dictionary, incident: Dictionary) -> String:
	var kind := str(incident.get("kind", ""))
	var response_cfg := response_config(state)
	if kind == "fire":
		if bool(response_cfg.get("isolate_affected_branch", true)):
			var branch_cells := FuelBranchGraphScript.representative_cells_for_compartment(state, str(incident.get("compartment_id", "")))
			if not branch_cells.is_empty():
				return "isolate_branch"
		return "suppress_fire"
	if kind == "fuel_release":
		return "isolate_branch"
	if kind == "link_rupture":
		return "close_valve"
	return "suppress_fire"

static func _complete_job(state: Dictionary, job: Dictionary, incident_id: String, result: Dictionary, tick_index: int) -> void:
	var action := str(job.get("action", ""))
	var comp_id := str(job.get("compartment_id", ""))
	var dc := get_dc_state(state)
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	var team: Dictionary = teams.get(str(job.get("team_id", "")), {})
	var causes: Dictionary = {"reason": "damage_control_response", "tick": tick_index}
	match action:
		"isolate_branch":
			var branch_result := isolate_branch_in_compartment(state, comp_id, causes)
			if bool(branch_result.get("changed", false)):
				(result["events"] as Array).append_array(branch_result.get("events", []))
				(result["log_lines"] as Array).append_array(branch_result.get("log_lines", []))
				for raw_link_id in branch_result.get("links", []):
					(result["valve_changes"] as Array).append(str(raw_link_id))
		"close_valve":
			var link_id := str(job.get("link_id", ""))
			if not link_id.is_empty():
				var valve_result := set_valve_isolated(state, link_id, true, causes)
				if bool(valve_result.get("changed", false)):
					(result["events"] as Array).append_array(valve_result.get("events", []))
					(result["log_lines"] as Array).append_array(valve_result.get("log_lines", []))
					(result["valve_changes"] as Array).append(link_id)
		"suppress_fire":
			var comp := _compartment(state, comp_id)
			if not comp.is_empty():
				comp["fire_active"] = false
				comp["heat"] = float(comp.get("heat", 0.0)) * 0.25
				var label := zone_display_label(state, comp_id)
				var event := {
					"kind": "compartment_fire_suppressed",
					"compartment_id": comp_id,
					"label": label,
					"tick": tick_index
				}
				(result["events"] as Array).append(event)
				(result["log_lines"] as Array).append("Damage control team %s suppressed %s fire." % [str(job.get("team_id", "")), label])
	var completed_event := {
		"kind": "response_job_completed",
		"job_id": incident_id,
		"team_id": str(job.get("team_id", "")),
		"action": action,
		"compartment_id": comp_id,
		"started_tick": int(job.get("started_tick", -1)),
		"complete_tick": tick_index
	}
	(result["events"] as Array).append(completed_event)
	# Working an incident tires the crew: readiness drops and recovers over time.
	var readiness_cfg: Dictionary = teams_config(state).get("readiness", {}) if teams_config(state).get("readiness", {}) is Dictionary else {}
	var fatigue := maxf(float(readiness_cfg.get("fatigue_after_job", 0.35)), 0.0)
	var team_id := str(job.get("team_id", ""))
	if not team_id.is_empty() and teams.has(team_id):
		var team_ref: Dictionary = teams[team_id]
		team_ref["readiness"] = maxf(float(team_ref.get("readiness", 1.0)) - fatigue, 0.0)

static func _link_compartment(state: Dictionary, link: Dictionary) -> String:
	var data := MaterialLibraryScript.load_config(state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {})
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	var cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(link, data)
	if cells.is_empty():
		return ""
	var cell: Vector3i = cells[cells.size() / 2]
	var graph_point := Vector3(float(cell.x), float(cell.y), float(cell.z)) * grid_unit
	var combat_point := Vector3(graph_point.z, graph_point.y, -graph_point.x)
	return CompartmentSystemScript.compartment_at_point(state, combat_point)

# --- Snapshot helpers --------------------------------------------------------

static func response_job_snapshot(state: Dictionary) -> Dictionary:
	var dc := get_dc_state(state)
	var result := {
		"active_jobs": [],
		"pending_incidents": [],
		"teams": {}
	}
	var jobs: Dictionary = dc.get("jobs", {}) if dc.get("jobs", {}) is Dictionary else {}
	var incidents: Dictionary = dc.get("incidents", {}) if dc.get("incidents", {}) is Dictionary else {}
	var job_ids: Array[String] = []
	for raw_id in jobs.keys():
		job_ids.append(str(raw_id))
	job_ids.sort()
	for job_id in job_ids:
		var job: Dictionary = jobs[job_id]
		result["active_jobs"].append({
			"job_id": job_id,
			"incident_kind": str(job.get("incident_kind", "")),
			"team_id": str(job.get("team_id", "")),
			"compartment_id": str(job.get("compartment_id", "")),
			"action": str(job.get("action", "")),
			"phase": str(job.get("phase", "work")),
			"hops": int(job.get("hops", 0)),
			"travel_seconds": float(job.get("travel_seconds", 0.0)),
			"setup_seconds": float(job.get("setup_seconds", 0.0)),
			"assigned_tick": int(job.get("assigned_tick", -1)),
			"arrived_tick": int(job.get("arrived_tick", -1)),
			"started_tick": int(job.get("started_tick", -1)),
			"complete_tick": int(job.get("complete_tick", -1)),
			"profile_match": bool(job.get("profile_match", false)),
			"local": bool(job.get("local", false)),
			"travel_remaining": float(job.get("travel_remaining", 0.0)),
			"setup_remaining": float(job.get("setup_remaining", 0.0)),
			"work_remaining": float(job.get("work_remaining", 0.0))
		})
	var pending_ids: Array[String] = []
	for raw_id in incidents.keys():
		var incident_id := str(raw_id)
		if not jobs.has(incident_id):
			pending_ids.append(incident_id)
	pending_ids.sort()
	for incident_id in pending_ids:
		var incident: Dictionary = incidents[incident_id]
		result["pending_incidents"].append({
			"id": incident_id,
			"kind": str(incident.get("kind", "")),
			"compartment_id": str(incident.get("compartment_id", "")),
			"link_id": str(incident.get("link_id", "")),
			"priority": int(incident.get("priority", 99))
		})
	result["teams"] = team_snapshot(state)
	result["capacity"] = online_coordinator_count(state) * maxi(int(response_config(state).get("max_concurrent_jobs", 1)), 1)
	result["metrics"] = readiness_metrics(state)
	return result

## Damage-control readiness: who can respond, how fast, and what happened.
static func readiness_snapshot(state: Dictionary) -> Dictionary:
	var dc := get_dc_state(state)
	var teams: Dictionary = dc.get("teams", {}) if dc.get("teams", {}) is Dictionary else {}
	var readiness_cfg: Dictionary = teams_config(state).get("readiness", {}) if teams_config(state).get("readiness", {}) is Dictionary else {}
	var degraded_threshold := maxf(float(readiness_cfg.get("degraded_threshold", 0.75)), 0.0)
	var team_ids: Array[String] = []
	for raw_id in teams.keys():
		team_ids.append(str(raw_id))
	team_ids.sort()
	var team_out: Dictionary = {}
	var readiness_sum := 0.0
	var available_count := 0
	for team_id in team_ids:
		var team: Dictionary = teams[team_id]
		var readiness := float(team.get("readiness", 1.0))
		readiness_sum += readiness
		var available := bool(team.get("available", false)) and readiness > 0.0
		if available:
			available_count += 1
		team_out[team_id] = {
			"id": team_id,
			"profile": str(team.get("profile", "general")),
			"home_zone": str(team.get("home_zone", "")),
			"home_label": zone_display_label(state, str(team.get("home_zone", ""))),
			"crew": int(team.get("crew", 0)),
			"readiness": readiness,
			"degraded": readiness < degraded_threshold,
			"available": available,
			"busy": not str(team.get("busy_job_id", "")).is_empty(),
			"jobs_completed": int(team.get("jobs_completed", 0))
		}
	return {
		"teams": team_out,
		"team_count": team_ids.size(),
		"available_count": available_count,
		"readiness": (readiness_sum / float(team_ids.size())) if not team_ids.is_empty() else 0.0,
		"metrics": readiness_metrics(state),
		"capacity": online_coordinator_count(state) * maxi(int(response_config(state).get("max_concurrent_jobs", 1)), 1),
		"active_jobs": (dc.get("jobs", {}) as Dictionary).size() if dc.get("jobs", {}) is Dictionary else 0,
		"pending_incidents": _pending_incident_count(state)
	}

## Aggregate response history: local vs reassigned work, setup and travel cost.
static func readiness_metrics(state: Dictionary) -> Dictionary:
	var dc := get_dc_state(state)
	var stats: Dictionary = dc.get("stats", {}) if dc.get("stats", {}) is Dictionary else {}
	var jobs_total := int(stats.get("jobs_total", 0))
	return {
		"jobs_total": jobs_total,
		"jobs_local": int(stats.get("jobs_local", 0)),
		"jobs_reassigned": int(stats.get("jobs_reassigned", 0)),
		"jobs_profile_match": int(stats.get("jobs_profile_match", 0)),
		"avg_setup_seconds": (float(stats.get("setup_seconds_total", 0.0)) / float(jobs_total)) if jobs_total > 0 else 0.0,
		"avg_travel_seconds": (float(stats.get("travel_seconds_total", 0.0)) / float(jobs_total)) if jobs_total > 0 else 0.0,
		"profile_match_rate": (float(stats.get("jobs_profile_match", 0)) / float(jobs_total)) if jobs_total > 0 else 0.0,
		"cancelled_access_losses": int(stats.get("cancelled_access_losses", 0))
	}

static func _pending_incident_count(state: Dictionary) -> int:
	var dc := get_dc_state(state)
	var jobs: Dictionary = dc.get("jobs", {}) if dc.get("jobs", {}) is Dictionary else {}
	var incidents: Dictionary = dc.get("incidents", {}) if dc.get("incidents", {}) is Dictionary else {}
	var count := 0
	for raw_id in incidents.keys():
		if not jobs.has(str(raw_id)):
			count += 1
	return count

static func compartment_snapshot(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var topology: Dictionary = state.get("compartments", {}) if state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	for raw_id in topology.get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		out[comp_id] = {
			"label": zone_display_label(state, comp_id),
			"pressure": float(comp.get("pressure", 0.0)),
			"oxygen_fraction": float(comp.get("oxygen_fraction", 0.0)),
			"released_fuel": float(comp.get("released_fuel", 0.0)),
			"heat": float(comp.get("heat", 0.0)),
			"fire_active": bool(comp.get("fire_active", false)),
			"module_ids": (comp.get("module_ids", []) as Array).duplicate()
		}
	return out
