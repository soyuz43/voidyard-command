class_name FuelBranchGraph
extends RefCounted

## Runtime view of the physical fuel-branch topology.
##
## The topology itself is owned by `FuelRouteTopology` (shipbuilding side) so
## the shipyard audit and the battle simulation always agree on what a shared
## trunk is. This module adds the combat concerns: mapping routing cells to
## compartments, caching the derived graph on the live state, and choosing the
## physical cut point for an isolation valve.

const FuelRouteTopologyScript = preload("res://scripts/shipbuilding/fuel_route_topology.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")

const EPSILON := 0.000001

static func cell_key(cell: Vector3i) -> String:
	return FuelRouteTopologyScript.cell_key(cell)

static func grid_unit(state: Dictionary) -> float:
	var config: Dictionary = state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {}
	return FuelRouteTopologyScript.grid_unit(config)

## Graph-space routing cell -> ship-local combat-space point.
static func combat_point(cell: Vector3i, unit: float) -> Vector3:
	return Vector3(float(cell.z) * unit, float(cell.y) * unit, -float(cell.x) * unit)

static func link_cells(link: Dictionary, config: Dictionary) -> Array[Vector3i]:
	return FuelRouteTopologyScript.link_cells(link, config)

## Module id -> component definition map from the live structural state.
static func _component_map(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_ids: Array[String] = []
	for raw_id in module_records.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()
	for module_id in module_ids:
		var record: Dictionary = module_records.get(module_id, {})
		var component: Dictionary = components.get(str(record.get("type", "")), {}) if components.get(str(record.get("type", "")), {}) is Dictionary else {}
		if not component.is_empty():
			result[module_id] = component
	return result

## Stable signature of the current fuel routing, used to invalidate the cache.
static func signature(state: Dictionary) -> String:
	var parts := PackedStringArray()
	var raw_links = state.get("link_records", [])
	if raw_links is Array:
		var links: Array[Dictionary] = []
		for raw_link in raw_links:
			if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
				links.append(raw_link)
		links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
		for link in links:
			var path: Array = link.get("path", []) if link.get("path", []) is Array else []
			parts.append("%s:%d" % [str(link.get("id", "")), path.size()])
	return "|".join(parts)

## Builds the combat-side view (shared topology plus combat-space positions).
static func build(state: Dictionary) -> Dictionary:
	var config: Dictionary = state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {}
	var raw_links = state.get("link_records", [])
	var links: Array = raw_links if raw_links is Array else []
	var graph: Dictionary = FuelRouteTopologyScript.build(links, config, _component_map(state))
	var unit := grid_unit(state)
	var cells: Dictionary = graph.get("cells", {})
	for raw_key in cells.keys():
		var entry: Dictionary = cells[raw_key]
		var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
		entry["position"] = combat_point(cell, unit)
	var link_map: Dictionary = graph.get("links", {})
	for raw_id in link_map.keys():
		var entry: Dictionary = link_map[raw_id]
		var cell_keys: Array = entry.get("cell_keys", [])
		var midpoint := Vector3.ZERO
		if not cell_keys.is_empty():
			var mid_cell: Dictionary = cells.get(str(cell_keys[cell_keys.size() / 2]), {})
			var cell: Vector3i = mid_cell.get("cell", Vector3i.ZERO)
			midpoint = combat_point(cell, unit)
		entry["position"] = midpoint
	graph["signature"] = signature(state)
	return graph

## Cached topology for the current routing; rebuilt when links change.
static func get_graph(state: Dictionary) -> Dictionary:
	var current_signature := signature(state)
	var cached = state.get("fuel_branch_graph", null)
	if cached is Dictionary:
		var cached_signature := str((cached as Dictionary).get("signature", ""))
		if cached_signature == current_signature:
			return cached
	var graph := build(state)
	state["fuel_branch_graph"] = graph
	return graph

static func link_entry(state: Dictionary, link_id: String) -> Dictionary:
	var graph := get_graph(state)
	var links: Dictionary = graph.get("links", {})
	var entry = links.get(link_id, null)
	return entry if entry is Dictionary else {}

static func cell_entry(state: Dictionary, cell_key: String) -> Dictionary:
	var graph := get_graph(state)
	var cells: Dictionary = graph.get("cells", {})
	var entry = cells.get(cell_key, null)
	return entry if entry is Dictionary else {}

static func links_for_cell(state: Dictionary, cell_key: String) -> Array[String]:
	var entry := cell_entry(state, cell_key)
	var result: Array[String] = []
	for raw_id in entry.get("links", []):
		result.append(str(raw_id))
	result.sort()
	return result

static func is_shared_cell(state: Dictionary, cell_key: String) -> bool:
	var entry := cell_entry(state, cell_key)
	return bool(entry.get("shared", false))

static func cell_compartment(state: Dictionary, cell_key: String) -> String:
	var entry := cell_entry(state, cell_key)
	if entry.is_empty():
		return ""
	var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
	return CompartmentSystemScript.compartment_at_point(state, combat_point(cell, grid_unit(state)))

static func shared_cells(state: Dictionary) -> Array[String]:
	var graph := get_graph(state)
	var result: Array[String] = []
	for raw_key in graph.get("shared_cells", []):
		result.append(str(raw_key))
	result.sort()
	return result

static func shared_trunks(state: Dictionary) -> Array[Dictionary]:
	var graph := get_graph(state)
	var result: Array[Dictionary] = []
	for raw_trunk in graph.get("shared_trunks", []):
		if raw_trunk is Dictionary:
			result.append((raw_trunk as Dictionary).duplicate(true))
	return result

## Ordered list of routing cells of one link, upstream first.
static func link_cell_keys(state: Dictionary, link_id: String) -> Array[String]:
	var entry := link_entry(state, link_id)
	var result: Array[String] = []
	for raw_key in entry.get("cell_keys", []):
		result.append(str(raw_key))
	return result

## Cells of every fuel link that fall inside one compartment.
static func cells_for_compartment(state: Dictionary, compartment_id: String) -> Array[String]:
	if compartment_id.is_empty():
		return []
	var graph := get_graph(state)
	var cells: Dictionary = graph.get("cells", {})
	var unit := grid_unit(state)
	var result: Array[String] = []
	var cell_ids: Array[String] = []
	for raw_key in cells.keys():
		cell_ids.append(str(raw_key))
	cell_ids.sort()
	for key in cell_ids:
		var entry: Dictionary = cells[key]
		var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
		if CompartmentSystemScript.compartment_at_point(state, combat_point(cell, unit)) == compartment_id:
			result.append(key)
	return result

## Picks the physical cell that best represents "cut this branch".
##
## Branch-specific (unshared) cells are preferred, because a local isolation
## valve on a private run only starves its own equipment. When every cell of
## the branch is shared, the trunk itself is the honest cut point.
## `compartment_id` restricts the choice to cells inside that compartment and
## then prefers the most upstream (entry) cell so the feed into the section is
## what gets cut.
static func representative_cell_for_link(state: Dictionary, link_id: String, compartment_id: String = "") -> String:
	var entry := link_entry(state, link_id)
	if entry.is_empty():
		return ""
	var ordered: Array[String] = []
	for raw_key in entry.get("cell_keys", []):
		ordered.append(str(raw_key))
	var candidates: Array[String] = []
	for key in ordered:
		if not compartment_id.is_empty():
			if cell_compartment(state, key) != compartment_id:
				continue
		candidates.append(key)
	if candidates.is_empty():
		return ""
	var unique: Array[String] = []
	var shared: Array[String] = []
	for key in candidates:
		if is_shared_cell(state, key):
			shared.append(key)
		else:
			unique.append(key)
	var pool: Array[String] = unique if not unique.is_empty() else shared
	if pool.is_empty():
		return ""
	if not compartment_id.is_empty():
		# Cut where the branch enters the affected compartment.
		for key in ordered:
			if pool.has(key):
				return key
		return ""
	# Cut at the branch-specific valve nearest the consumer.
	for index in range(ordered.size() - 1, -1, -1):
		if pool.has(ordered[index]):
			return ordered[index]
	return ""

## Representative cut points for every branch feeding a compartment.
static func representative_cells_for_compartment(state: Dictionary, compartment_id: String) -> Array[String]:
	var graph := get_graph(state)
	var links: Dictionary = graph.get("links", {})
	var link_ids: Array[String] = []
	for raw_id in links.keys():
		link_ids.append(str(raw_id))
	link_ids.sort()
	var result: Array[String] = []
	for link_id in link_ids:
		var key := representative_cell_for_link(state, link_id, compartment_id)
		if key.is_empty():
			continue
		if not result.has(key):
			result.append(key)
	result.sort()
	return result

## Feed redundancy summary used by design-time reporting and telemetry.
static func redundancy_summary(state: Dictionary) -> Dictionary:
	var graph := get_graph(state)
	var summary = graph.get("redundancy", null)
	if summary is Dictionary:
		return (summary as Dictionary).duplicate(true)
	return FuelRouteTopologyScript.redundancy_from_graph(graph)
