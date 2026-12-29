class_name FuelRouteTopology
extends RefCounted

## Pure fuel-routing topology shared by the shipyard (design time) and the
## runtime damage-control model (combat time).
##
## Both sides must agree on what a "shared fuel trunk" is, otherwise the
## advice a player gets in the yard would not match the isolation behavior in
## battle. This module owns that definition; it derives it from link paths and
## never mutates the design.
##
## Definitions:
## - A routing *cell* is one grid cell of a link path.
## - A cell used by more than one feed is *shared pipework*.
## - A maximal run of at least `shared_trunk_min_cells` shared cells is a
##   *shared trunk*: one incident there starves every feed in the run.

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const EPSILON := 0.000001
const DEFAULT_SHARED_TRUNK_MIN_CELLS := 2

static func cell_key(cell: Vector3i) -> String:
	return "%d_%d_%d" % [cell.x, cell.y, cell.z]

static func cell_from_key(key: String) -> Vector3i:
	var parts := str(key).split("_")
	if parts.size() != 3:
		return Vector3i.ZERO
	return Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))

static func grid_unit(config: Dictionary) -> float:
	return maxf(float(config.get("grid_unit", 0.5)), 0.0001)

## Minimum run of shared cells that counts as a physical trunk rather than a
## common origin (both feeds leaving the same tank valve, for example).
static func shared_trunk_min_cells(config: Dictionary) -> int:
	var interior: Dictionary = config.get("interior", {}) if config.get("interior", {}) is Dictionary else {}
	return maxi(int(interior.get("fuel_shared_trunk_min_cells", DEFAULT_SHARED_TRUNK_MIN_CELLS)), 1)

static func link_cells(link: Dictionary, config: Dictionary) -> Array[Vector3i]:
	return ResourceNetworkScript.link_path_cells(link, config)

## Builds the routing topology for a set of fuel links.
##
## `component_map` maps a module id to its component definition so the
## consumer/supplier ends of a link can be resolved by port *type* rather
## than link direction (auto-routing may store a link consumer-first or
## supplier-first; the port type is the only reliable signal).
static func build(links: Array, config: Dictionary, component_map: Dictionary = {}) -> Dictionary:
	var unit := grid_unit(config)
	var by_id: Dictionary = {}
	var cells: Dictionary = {}
	var sorted_links: Array[Dictionary] = []
	for raw_link in links:
		if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
			sorted_links.append(raw_link)
	sorted_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	for link in sorted_links:
		var link_id := str(link.get("id", ""))
		if link_id.is_empty():
			continue
		var cell_list := link_cells(link, config)
		var keys: Array[String] = []
		for cell in cell_list:
			var key := cell_key(cell)
			keys.append(key)
			if not cells.has(key):
				cells[key] = {"cell": cell, "links": [], "position": _graph_point(cell, unit)}
			var entry: Dictionary = cells[key]
			var link_ids: Array = entry.get("links", [])
			if not link_ids.has(link_id):
				link_ids.append(link_id)
			entry["links"] = link_ids
		var from_part := str(link.get("from_part", ""))
		var from_port := str(link.get("from_port", ""))
		var to_part := str(link.get("to_part", ""))
		var to_port := str(link.get("to_port", ""))
		var from_direction := _port_direction(component_map, from_part, from_port)
		var to_direction := _port_direction(component_map, to_part, to_port)
		var consumer_part := ""
		var consumer_port := ""
		var supplier_part := ""
		var supplier_port := ""
		if from_direction == "in":
			consumer_part = from_part
			consumer_port = from_port
		elif to_direction == "in":
			consumer_part = to_part
			consumer_port = to_port
		if from_direction == "out":
			supplier_part = from_part
			supplier_port = from_port
		elif to_direction == "out":
			supplier_part = to_part
			supplier_port = to_port
		by_id[link_id] = {
			"id": link_id,
			"from_part": from_part,
			"from_port": from_port,
			"to_part": to_part,
			"to_port": to_port,
			"consumer_part": consumer_part,
			"consumer_port": consumer_port,
			"supplier_part": supplier_part,
			"supplier_port": supplier_port,
			"cells": cell_list,
			"cell_keys": keys,
			"path": link.get("path", []).duplicate() if link.get("path", []) is Array else []
		}
	var shared: Array[String] = []
	var cell_ids: Array[String] = []
	for raw_key in cells.keys():
		cell_ids.append(str(raw_key))
	cell_ids.sort()
	for key in cell_ids:
		var entry: Dictionary = cells[key]
		var link_ids: Array = entry.get("links", [])
		link_ids.sort()
		entry["links"] = link_ids
		entry["shared"] = link_ids.size() > 1
		if bool(entry["shared"]):
			shared.append(key)
	var graph := {
		"grid_unit": unit,
		"links": by_id,
		"cells": cells,
		"shared_cells": shared,
		"shared_trunks": _compute_trunks(by_id, cells, shared_trunk_min_cells(config)),
		"min_shared_cells": shared_trunk_min_cells(config)
	}
	graph["redundancy"] = redundancy_from_graph(graph)
	return graph

static func _graph_point(cell: Vector3i, unit: float) -> Vector3:
	return Vector3(float(cell.x) * unit, float(cell.y) * unit, float(cell.z) * unit)

## Module id -> component definition map from resolved module entries.
static func module_component_map(modules: Array) -> Dictionary:
	var result: Dictionary = {}
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var component: Dictionary = module.get("component", {}) if module.get("component", {}) is Dictionary else {}
		if not component.is_empty():
			result[str(module.get("id", ""))] = component
	return result

## Port direction ("in" / "out") of a module port, resolved from the component
## definition when available and from the catalog port naming otherwise.
static func _port_direction(component_map: Dictionary, module_id: String, port_id: String) -> String:
	var component: Dictionary = component_map.get(module_id, {}) if component_map.get(module_id, {}) is Dictionary else {}
	for raw_port in component.get("ports", []):
		if raw_port is Dictionary and str((raw_port as Dictionary).get("id", "")) == port_id:
			var port_type := str((raw_port as Dictionary).get("type", ""))
			if port_type.ends_with("_in"):
				return "in"
			if port_type.ends_with("_out"):
				return "out"
			return ""
	var lowered := port_id.to_lower()
	if lowered.contains("_out"):
		return "out"
	if lowered.contains("_in"):
		return "in"
	return ""

static func _compute_trunks(links: Dictionary, cells: Dictionary, min_cells: int) -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	var link_ids: Array[String] = []
	for raw_id in links.keys():
		link_ids.append(str(raw_id))
	link_ids.sort()
	for link_id in link_ids:
		var entry: Dictionary = links[link_id]
		var run: Array[String] = []
		var run_links: Array[String] = []
		for raw_key in entry.get("cell_keys", []):
			var cell_key := str(raw_key)
			var cell_entry: Dictionary = cells.get(cell_key, {})
			if not bool(cell_entry.get("shared", false)):
				if not run.is_empty():
					runs.append({"cells": run.duplicate(), "links": run_links.duplicate()})
					run = []
					run_links = []
				continue
			run.append(cell_key)
			for raw_link_id in cell_entry.get("links", []):
				var other := str(raw_link_id)
				if not run_links.has(other):
					run_links.append(other)
		if not run.is_empty():
			runs.append({"cells": run.duplicate(), "links": run_links.duplicate()})
	var trunks: Array[Dictionary] = []
	var seen: Dictionary = {}
	for raw_run in runs:
		var run: Dictionary = raw_run
		var cells_in_run: Array = run.get("cells", [])
		if cells_in_run.size() < min_cells:
			continue
		var cell_keys: Array[String] = []
		for raw_key in cells_in_run:
			cell_keys.append(str(raw_key))
		var trunk_key := "|".join(cell_keys)
		if seen.has(trunk_key):
			continue
		seen[trunk_key] = true
		trunks.append({
			"cells": cell_keys,
			"links": (run.get("links", []) as Array).duplicate(),
			"length_cells": cells_in_run.size()
		})
	trunks.sort_custom(func(first, second):
		var first_cells: Array = (first as Dictionary).get("cells", [])
		var second_cells: Array = (second as Dictionary).get("cells", [])
		if first_cells.size() != second_cells.size():
			return first_cells.size() > second_cells.size()
		return str(first_cells[0]) < str(second_cells[0])
	)
	return trunks

## Feed redundancy summary derived from a built graph.
static func redundancy_from_graph(graph: Dictionary) -> Dictionary:
	var links: Dictionary = graph.get("links", {})
	var shared: Array = graph.get("shared_cells", [])
	var trunks: Array = graph.get("shared_trunks", [])
	var consumers: Dictionary = {}
	var fuel_consumers: Dictionary = {}
	for raw_id in links.keys():
		var link_id := str(raw_id)
		var entry: Dictionary = links[link_id]
		var consumer_part := str(entry.get("consumer_part", ""))
		var consumer_port := str(entry.get("consumer_port", ""))
		var consumer := "%s|%s" % [consumer_part, consumer_port]
		if consumer_part.is_empty():
			consumer = "%s|%s" % [str(entry.get("to_part", "")), str(entry.get("to_port", ""))]
		if not consumers.has(consumer):
			consumers[consumer] = []
		(consumers[consumer] as Array).append(link_id)
		if consumer_port.to_lower().contains("fuel") and consumer_port.to_lower().contains("_in"):
			fuel_consumers[consumer_part] = true
	var shared_consumer_groups := 0
	for raw_consumer in consumers.keys():
		var ids: Array = consumers[raw_consumer]
		if ids.size() > 1:
			shared_consumer_groups += 1
	var unit := float(graph.get("grid_unit", 0.5))
	return {
		"link_count": links.size(),
		"consumer_count": consumers.size(),
		"engine_feed_count": fuel_consumers.size(),
		"shared_cell_count": shared.size(),
		"shared_cells": shared.duplicate(),
		"shared_trunk_count": trunks.size(),
		"shared_trunks": trunks.duplicate(true),
		"shared_consumer_groups": shared_consumer_groups,
		"redundant": fuel_consumers.size() <= 1 or trunks.is_empty(),
		"mode": "independent" if trunks.is_empty() else "shared"
	}

## Pairs of feeds that share at least one trunk, with the shared run.
static func shared_feed_pairs(graph: Dictionary) -> Array[Dictionary]:
	var pairs: Dictionary = {}
	var trunks: Array = graph.get("shared_trunks", [])
	for raw_trunk in trunks:
		if not (raw_trunk is Dictionary):
			continue
		var trunk: Dictionary = raw_trunk
		var link_ids: Array[String] = []
		for raw_link_id in trunk.get("links", []):
			link_ids.append(str(raw_link_id))
		link_ids.sort()
		for first_index in range(link_ids.size()):
			for second_index in range(first_index + 1, link_ids.size()):
				var first_id := link_ids[first_index]
				var second_id := link_ids[second_index]
				var pair_key := "%s|%s" % [first_id, second_id]
				if not pairs.has(pair_key):
					pairs[pair_key] = {
						"links": [first_id, second_id],
						"cells": [],
						"length_cells": 0
					}
				var pair: Dictionary = pairs[pair_key]
				var merged: Array = pair.get("cells", [])
				for raw_key in trunk.get("cells", []):
					if not merged.has(raw_key):
						merged.append(raw_key)
				pair["cells"] = merged
				pair["length_cells"] = merged.size()
	var result: Array[Dictionary] = []
	var pair_keys: Array[String] = []
	for raw_key in pairs.keys():
		pair_keys.append(str(raw_key))
	pair_keys.sort()
	for pair_key in pair_keys:
		var pair: Dictionary = pairs[pair_key]
		pair["length_m"] = float(pair.get("length_cells", 0)) * float(graph.get("grid_unit", 0.5))
		result.append(pair)
	return result

## Convenience: build the topology straight from a design source.
static func analyze_source(source, config: Dictionary, components: Dictionary = {}) -> Dictionary:
	var network := ResourceNetworkScript.analyze(source, components, config)
	return build(network.get("active_links", []), config, module_component_map(network.get("modules", [])))
