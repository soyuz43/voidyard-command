class_name CompartmentSystem
extends RefCounted

## Pure, deterministic compartment derivation from static hull geometry.
## Builds a uniform cell graph from hull bounds + panel OBBs, flood-fills the
## exterior vacuum, and groups enclosed air cells into compartments. Pressure
## is seeded per module category from data/combat.json. Runtime-only: nothing
## here is ever written into blueprints or design records.

const EPSILON := 0.000001
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")

const BIT_POS_X := 1
const BIT_POS_Y := 2
const BIT_POS_Z := 4
const BIT_NEG_X := 8
const BIT_NEG_Y := 16
const BIT_NEG_Z := 32

static func pressure_config(state: Dictionary) -> Dictionary:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	var pressure = combat.get("pressure", {})
	return pressure if pressure is Dictionary else {}

static func dc_config(state: Dictionary) -> Dictionary:
	var combat: Dictionary = state.get("combat_config", {}) if state.get("combat_config", {}) is Dictionary else {}
	var dc = combat.get("damage_control_sim", {})
	return dc if dc is Dictionary else {}

static func dc_enabled(state: Dictionary) -> bool:
	return bool(dc_config(state).get("enabled", false))

static func _initial_oxygen_fraction(state: Dictionary, module_ids: Array[String], seeded: bool) -> float:
	if not seeded:
		return 0.0
	var oxygen_cfg: Dictionary = dc_config(state).get("oxygen", {}) if dc_config(state).get("oxygen", {}) is Dictionary else {}
	var categories: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var habitable_seeds: Array = oxygen_cfg.get("habitable_seed_categories", ["crew", "bridge"])
	var category_set: Dictionary = {}
	for raw_category in habitable_seeds:
		category_set[str(raw_category)] = true
	for module_id in module_ids:
		var record: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
		var component: Dictionary = categories.get(str(record.get("type", "")), {}) if categories.get(str(record.get("type", "")), {}) is Dictionary else {}
		if category_set.has(str(component.get("category", ""))):
			return maxf(float(oxygen_cfg.get("habitable_fraction", 0.21)), 0.0)
	return maxf(float(oxygen_cfg.get("inert_fraction", 0.0)), 0.0)

static func is_enabled(state: Dictionary) -> bool:
	return bool(pressure_config(state).get("enabled", false))

static func empty_topology() -> Dictionary:
	return {
		"enabled": false,
		"revision": 0,
		"grid": {},
		"compartments": {},
		"order": [],
		"exchange_links": [],
		"active_compartments": [],
		"gas_vented": 0.0,
		"peak_vent_rate": 0.0,
		"environment_kpa": 0.0
	}

static func ensure_topology(state: Dictionary) -> Dictionary:
	var existing = state.get("compartments", null)
	if existing is Dictionary and not (existing as Dictionary).is_empty():
		return existing
	var topology := derive(state, {})
	state["compartments"] = topology
	return topology

static func refresh(state: Dictionary) -> Dictionary:
	if state.is_empty():
		return empty_topology()
	var previous = state.get("compartments", {})
	if not (previous is Dictionary):
		previous = {}
	var topology := derive(state, previous)
	state["compartments"] = topology
	return topology

static func _geometry_signature(state: Dictionary) -> String:
	var active_edges: Dictionary = state.get("active_edge_ids", {}) if state.get("active_edge_ids", {}) is Dictionary else {}
	var edge_ids: Array[String] = []
	for raw_id in active_edges.keys():
		edge_ids.append(str(raw_id))
	edge_ids.sort()
	var panel_metrics = state.get("panel_metrics", {})
	var panel_ids: Array[String] = []
	if panel_metrics is Dictionary:
		for raw_id in (panel_metrics as Dictionary).keys():
			panel_ids.append(str(raw_id))
	panel_ids.sort()
	return "%s||%s" % [",".join(edge_ids), ",".join(panel_ids)]

static func derive(state: Dictionary, previous_topology: Dictionary = {}) -> Dictionary:
	if state.is_empty() or not is_enabled(state):
		var disabled := empty_topology()
		if not previous_topology.is_empty():
			disabled["revision"] = int(previous_topology.get("revision", 0))
		return disabled
	var geometry_signature := _geometry_signature(state)
	if not previous_topology.is_empty() and bool(previous_topology.get("enabled", false)) and str(previous_topology.get("geometry_signature", "")) == geometry_signature:
		return previous_topology
	var panels := _barrier_panels(state)
	if panels.is_empty():
		var none := empty_topology()
		none["enabled"] = true
		none["revision"] = int(previous_topology.get("revision", 0)) + 1
		none["geometry_signature"] = geometry_signature
		return none
	var grid := _build_grid(state, panels, pressure_config(state))
	if int(grid.get("cell_count", 0)) <= 0:
		var fallback := empty_topology()
		fallback["enabled"] = true
		fallback["revision"] = int(previous_topology.get("revision", 0)) + 1
		fallback["geometry_signature"] = geometry_signature
		return fallback
	var masks := _build_blocked_masks(panels, grid)
	var solid := _build_solid_mask(panels, grid)
	var exterior := _flood_exterior(masks, solid, grid)
	var component_result := _build_components(masks, solid, exterior, grid)
	var components: Array = component_result.get("components", [])
	if components.is_empty():
		var compact := empty_topology()
		compact["enabled"] = true
		compact["revision"] = int(previous_topology.get("revision", 0)) + 1
		compact["grid"] = grid
		compact["geometry_signature"] = geometry_signature
		return compact
	var comp_of: PackedInt32Array = component_result.get("comp_of", PackedInt32Array())
	var module_assignments := _assign_modules(state, grid, comp_of)
	for index in range(components.size()):
		var component: Dictionary = components[index]
		var modules: Array[String] = []
		var raw_modules = module_assignments.get(index, [])
		if raw_modules is Array:
			for raw_module_id in (raw_modules as Array):
				modules.append(str(raw_module_id))
		component["module_ids"] = modules
		component["seeded"] = _is_seeded(state, modules)
	components.sort_custom(func(first, second): return _compare_components(first, second))
	var labels: Array[String] = []
	for index in range(components.size()):
		labels.append(_compartment_label(index))
	var previous_by_signature := _index_previous_compartments(previous_topology)
	var pressure_cfg := pressure_config(state)
	var initial_kpa := float(pressure_cfg.get("initial_kpa", 101.3))
	var topology := {
		"enabled": true,
		"revision": int(previous_topology.get("revision", 0)) + 1,
		"geometry_signature": geometry_signature,
		"grid": grid,
		"compartments": {},
		"order": [],
		"exchange_links": [],
		"active_compartments": [],
		"comp_of": comp_of,
		"vent_losses": {"fuel": 0.0, "gas": 0.0, "fire_lost": false},
		"gas_vented": float(previous_topology.get("gas_vented", 0.0)),
		"peak_vent_rate": float(previous_topology.get("peak_vent_rate", 0.0)),
		"environment_kpa": 0.0
	}
	var boundaries_by_comp := _build_component_boundaries(panels, grid, comp_of, components, labels)
	var exact_matched: Dictionary = {}
	for index in range(components.size()):
		var raw: Dictionary = components[index]
		var label := labels[index]
		var module_ids: Array[String] = []
		for raw_module_id in raw.get("module_ids", []):
			module_ids.append(str(raw_module_id))
		var seeded := bool(raw.get("seeded", false))
		var pressure := initial_kpa if seeded else 0.0
		var gas_mass := pressure * float(raw.get("volume", 0.0))
		var oxygen_fraction := _initial_oxygen_fraction(state, module_ids, seeded)
		var released_fuel := 0.0
		var heat := 0.0
		var fire_active := false
		var fire_burned := 0.0
		var fuel_venting := false
		var reported_breaches: Dictionary = {}
		var venting := false
		var last_explosive := false
		var compartments_snapshot: Array = raw.get("cells", [])
		var signature := _cells_signature(compartments_snapshot)
		var old = previous_by_signature.get(signature, null)
		if old is Dictionary:
			exact_matched[label] = true
			pressure = float((old as Dictionary).get("pressure", pressure))
			gas_mass = float((old as Dictionary).get("gas_mass", gas_mass))
			oxygen_fraction = float((old as Dictionary).get("oxygen_fraction", oxygen_fraction))
			released_fuel = float((old as Dictionary).get("released_fuel", released_fuel))
			heat = float((old as Dictionary).get("heat", heat))
			fire_active = bool((old as Dictionary).get("fire_active", false))
			fire_burned = float((old as Dictionary).get("fire_burned", 0.0))
			fuel_venting = bool((old as Dictionary).get("fuel_venting", false))
			reported_breaches = ((old as Dictionary).get("reported_breaches", {}) as Dictionary).duplicate(true)
			venting = bool((old as Dictionary).get("venting", false))
			last_explosive = bool((old as Dictionary).get("last_explosive", false))
		var boundary_entries: Array = boundaries_by_comp.get(index, [])
		var boundary_panel_ids: Array[String] = []
		var boundary_panel_areas: Dictionary = {}
		for raw_boundary in boundary_entries:
			if raw_boundary is Dictionary:
				var boundary_id := str((raw_boundary as Dictionary).get("panel_id", ""))
				boundary_panel_ids.append(boundary_id)
				boundary_panel_areas[boundary_id] = float((raw_boundary as Dictionary).get("area", 0.0))
		topology["compartments"][label] = {
			"id": label,
			"label": label,
			"cells": compartments_snapshot,
			"cell_count": (compartments_snapshot as Array).size(),
			"volume": float(raw.get("volume", 0.0)),
			"centroid": raw.get("centroid", Vector3.ZERO),
			"pressure": pressure,
			"gas_mass": gas_mass,
			"oxygen_fraction": oxygen_fraction,
			"released_fuel": released_fuel,
			"heat": heat,
			"fire_active": fire_active,
			"fire_burned": fire_burned,
			"fuel_venting": fuel_venting,
			"seeded": seeded,
			"module_ids": module_ids,
			"contained_module_ids": module_ids.duplicate(),
			"seed_categories": raw.get("seed_categories", []),
			"boundaries": boundary_entries,
			"boundary_panel_ids": boundary_panel_ids,
			"boundary_panel_areas": boundary_panel_areas,
			"reported_breaches": reported_breaches,
			"venting": venting,
			"last_explosive": last_explosive,
			"open_area": 0.0,
			"external_open_area": 0.0,
			"initial_drop_rate": 0.0,
			"flow_rate": 0.0,
			"openings": []
		}
		(topology["order"] as Array).append(label)
	_preserve_contents_on_topology_change(topology, previous_topology, grid, exact_matched)
	return topology

static func _preserve_contents_on_topology_change(topology: Dictionary, previous_topology: Dictionary, grid: Dictionary, exact_matched: Dictionary) -> void:
	if previous_topology.is_empty() or not bool(previous_topology.get("enabled", false)):
		return
	var old_compartments: Dictionary = previous_topology.get("compartments", {}) if previous_topology.get("compartments", {}) is Dictionary else {}
	if old_compartments.is_empty():
		return
	var new_compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	if new_compartments.is_empty():
		return
	var old_grid: Dictionary = previous_topology.get("grid", {}) if previous_topology.get("grid", {}) is Dictionary else {}
	var same_grid := int(old_grid.get("nx", -1)) == int(grid.get("nx", -2)) \
		and int(old_grid.get("ny", -1)) == int(grid.get("ny", -2)) \
		and int(old_grid.get("nz", -1)) == int(grid.get("nz", -2)) \
		and (old_grid.get("origin", Vector3.ZERO) as Vector3).is_equal_approx(grid.get("origin", Vector3(1, 1, 1))) \
		and absf(float(old_grid.get("cell_size", -1.0)) - float(grid.get("cell_size", -2.0))) < 0.0001
	var old_ids: Array[String] = []
	for raw_id in old_compartments.keys():
		old_ids.append(str(raw_id))
	old_ids.sort()
	var old_cells_total: Dictionary = {}
	for old_id in old_ids:
		var old_comp: Dictionary = old_compartments.get(old_id, {})
		var cells: Array = old_comp.get("cells", [])
		old_cells_total[old_id] = maxi(cells.size(), 1)
	if same_grid:
		var owner: Dictionary = {}
		for old_id in old_ids:
			for raw_cell in old_compartments[old_id].get("cells", []):
				owner[int(raw_cell)] = old_id
		var order: Array = topology.get("order", [])
		var cell_owner_new: Dictionary = {}
		for raw_new_id in order:
			var new_id := str(raw_new_id)
			for raw_cell in new_compartments[new_id].get("cells", []):
				cell_owner_new[int(raw_cell)] = new_id
		# Compute overlap fractions per new compartment from old cells.
		for raw_new_id in order:
			var new_id := str(raw_new_id)
			if exact_matched.has(new_id):
				continue
			var new_comp: Dictionary = new_compartments[new_id]
			var overlap: Dictionary = {}
			for raw_cell in new_comp.get("cells", []):
				var old_id = owner.get(int(raw_cell), null)
				if old_id == null:
					continue
				overlap[str(old_id)] = int(overlap.get(str(old_id), 0)) + 1
			var gas_mass := 0.0
			var oxy_weight := 0.0
			var oxy_sum := 0.0
			var heat_weight := 0.0
			var heat_sum := 0.0
			var released := 0.0
			var burned := 0.0
			var fire_active := false
			var fuel_venting := false
			var had_old := false
			for raw_old_id in overlap.keys():
				var old_id := str(raw_old_id)
				var old_comp: Dictionary = old_compartments.get(old_id, {})
				var fraction := float(int(overlap[old_id])) / float(old_cells_total.get(old_id, 1))
				var old_volume := maxf(float(old_comp.get("volume", 0.0)), 0.0)
				var weight := old_volume * fraction
				had_old = true
				gas_mass += float(old_comp.get("gas_mass", 0.0)) * fraction
				oxy_weight += weight
				oxy_sum += float(old_comp.get("oxygen_fraction", 0.0)) * weight
				heat_weight += weight
				heat_sum += float(old_comp.get("heat", 0.0)) * weight
				released += float(old_comp.get("released_fuel", 0.0)) * fraction
				burned += float(old_comp.get("fire_burned", 0.0)) * fraction
				if bool(old_comp.get("fire_active", false)):
					fire_active = true
				if bool(old_comp.get("fuel_venting", false)):
					fuel_venting = true
			if had_old:
				var volume := maxf(float(new_comp.get("volume", 0.0)), 0.000001)
				new_comp["gas_mass"] = gas_mass
				new_comp["pressure"] = gas_mass / volume
				new_comp["oxygen_fraction"] = (oxy_sum / oxy_weight) if oxy_weight > 0.0 else 0.0
				new_comp["heat"] = (heat_sum / heat_weight) if heat_weight > 0.0 else 0.0
				new_comp["released_fuel"] = released
				new_comp["fire_burned"] = burned
				new_comp["fire_active"] = fire_active
				new_comp["fuel_venting"] = fuel_venting
		# Any old cells that no longer belong to an enclosed compartment vent to vacuum.
		var vent_losses: Dictionary = topology.get("vent_losses", {}) if topology.get("vent_losses", {}) is Dictionary else {}
		var lost_fuel := 0.0
		var lost_gas := 0.0
		var fire_lost := false
		for old_id in old_ids:
			var old_comp: Dictionary = old_compartments.get(old_id, {})
			var total_cells := maxi((old_comp.get("cells", []) as Array).size(), 1)
			var lost_count := 0
			for raw_cell in old_comp.get("cells", []):
				if not cell_owner_new.has(int(raw_cell)):
					lost_count += 1
			if lost_count <= 0:
				continue
			var fraction := float(lost_count) / float(total_cells)
			lost_fuel += float(old_comp.get("released_fuel", 0.0)) * fraction
			lost_gas += float(old_comp.get("gas_mass", 0.0)) * fraction
			if bool(old_comp.get("fire_active", false)):
				fire_lost = true
		vent_losses["fuel"] = float(vent_losses.get("fuel", 0.0)) + lost_fuel
		vent_losses["gas"] = float(vent_losses.get("gas", 0.0)) + lost_gas
		if fire_lost:
			vent_losses["fire_lost"] = true
		topology["vent_losses"] = vent_losses
		if lost_gas > 0.0:
			topology["gas_vented"] = float(topology.get("gas_vented", 0.0)) + lost_gas
	else:
		# Different grid: map each old compartment's contents to the new compartment containing its centroid.
		for raw_new_id in topology.get("order", []):
			var new_id := str(raw_new_id)
			if exact_matched.has(new_id):
				continue
			var new_comp: Dictionary = new_compartments[new_id]
			var centroid: Vector3 = new_comp.get("centroid", Vector3.ZERO)
			for old_id in old_ids:
				var old_comp: Dictionary = old_compartments.get(old_id, {})
				var old_centroid: Vector3 = old_comp.get("centroid", Vector3.ZERO)
				if centroid.distance_to(old_centroid) > 0.25:
					continue
				if not exact_matched.has(new_id):
					new_comp["gas_mass"] = float(new_comp.get("gas_mass", 0.0)) + float(old_comp.get("gas_mass", 0.0))
					new_comp["pressure"] = float(new_comp.get("gas_mass", 0.0)) / maxf(float(new_comp.get("volume", 0.0)), 0.000001)
					new_comp["oxygen_fraction"] = maxf(float(new_comp.get("oxygen_fraction", 0.0)), float(old_comp.get("oxygen_fraction", 0.0)))
					new_comp["released_fuel"] = float(new_comp.get("released_fuel", 0.0)) + float(old_comp.get("released_fuel", 0.0))
					new_comp["heat"] = maxf(float(new_comp.get("heat", 0.0)), float(old_comp.get("heat", 0.0)))
					new_comp["fire_active"] = bool(new_comp.get("fire_active", false)) or bool(old_comp.get("fire_active", false))
					new_comp["fire_burned"] = float(new_comp.get("fire_burned", 0.0)) + float(old_comp.get("fire_burned", 0.0))
					break

static func compartment_at_point(state: Dictionary, point_local: Vector3) -> String:
	var topology = state.get("compartments", {})
	if not (topology is Dictionary) or not bool((topology as Dictionary).get("enabled", false)):
		return ""
	var grid: Dictionary = (topology as Dictionary).get("grid", {}) if (topology as Dictionary).get("grid", {}) is Dictionary else {}
	var raw_comp_of = (topology as Dictionary).get("comp_of", PackedInt32Array())
	var comp_of: PackedInt32Array = raw_comp_of if raw_comp_of is PackedInt32Array else PackedInt32Array()
	var order: Array = (topology as Dictionary).get("order", [])
	if grid.is_empty() or comp_of.is_empty() or order.is_empty():
		return ""
	var nx := int(grid.get("nx", 0))
	var ny := int(grid.get("ny", 0))
	var nz := int(grid.get("nz", 0))
	var ix := clampi(int(floor((point_local.x - float((grid.get("origin", Vector3.ZERO) as Vector3).x)) / float(grid.get("cell_size", 1.0)))), 0, nx - 1)
	var iy := clampi(int(floor((point_local.y - float((grid.get("origin", Vector3.ZERO) as Vector3).y)) / float(grid.get("cell_size", 1.0)))), 0, ny - 1)
	var iz := clampi(int(floor((point_local.z - float((grid.get("origin", Vector3.ZERO) as Vector3).z)) / float(grid.get("cell_size", 1.0)))), 0, nz - 1)
	var index := ix + iy * nx + iz * nx * ny
	var comp_index := int(comp_of[index])
	if comp_index >= 0 and comp_index < order.size():
		return str(order[comp_index])
	return ""

static func _pressure_config_from_state(state: Dictionary) -> Dictionary:
	return pressure_config(state)

static func _barrier_panels(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var panel_metrics = state.get("panel_metrics", {})
	if not (panel_metrics is Dictionary):
		return result
	var active_edges: Dictionary = state.get("active_edge_ids", {}) if state.get("active_edge_ids", {}) is Dictionary else {}
	if active_edges.is_empty():
		return result
	var panel_records: Dictionary = state.get("panel_records", {}) if state.get("panel_records", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in (panel_metrics as Dictionary).keys():
		ids.append(str(raw_id))
	ids.sort()
	for panel_id in ids:
		var metric = (panel_metrics as Dictionary).get(panel_id, null)
		if not (metric is Dictionary):
			continue
		var edge_id := str((metric as Dictionary).get("edge", ""))
		if not active_edges.has(edge_id):
			continue
		if not panel_records.is_empty() and not panel_records.has(panel_id):
			continue
		result.append(metric)
	return result

static func _bounds_for(state: Dictionary, panels: Array[Dictionary]) -> AABB:
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var got_any := false
	for panel in panels:
		var corners := _obb_corners(panel)
		for corner in corners:
			minimum = Vector3(minf(minimum.x, corner.x), minf(minimum.y, corner.y), minf(minimum.z, corner.z))
			maximum = Vector3(maxf(maximum.x, corner.x), maxf(maximum.y, corner.y), maxf(maximum.z, corner.z))
			got_any = true
	# Include active node positions so modules mounted near the skin stay inside.
	var node_records: Dictionary = state.get("node_records", {}) if state.get("node_records", {}) is Dictionary else {}
	var active_nodes: Dictionary = state.get("active_node_ids", {}) if state.get("active_node_ids", {}) is Dictionary else {}
	var node_ids: Array[String] = []
	for raw_node_id in active_nodes.keys():
		node_ids.append(str(raw_node_id))
	node_ids.sort()
	for node_id in node_ids:
		var node = node_records.get(node_id, null)
		if not (node is Dictionary):
			continue
		var point := PanelSystemScript.graph_to_combat_vector(
			SkeletonGraphScript.array_to_vector((node as Dictionary).get("pos", []))
		)
		minimum = Vector3(minf(minimum.x, point.x), minf(minimum.y, point.y), minf(minimum.z, point.z))
		maximum = Vector3(maxf(maximum.x, point.x), maxf(maximum.y, point.y), maxf(maximum.z, point.z))
		got_any = true
	if not got_any:
		return AABB(Vector3(-1.0, -1.0, -1.0), Vector3(2.0, 2.0, 2.0))
	return AABB(minimum, maximum - minimum)

static func _build_grid(state: Dictionary, panels: Array[Dictionary], pressure_cfg: Dictionary) -> Dictionary:
	var bounds := _bounds_for(state, panels)
	var requested_size := maxf(float(pressure_cfg.get("cell_size", 1.0)), 0.1)
	var margin_factor := maxf(float(pressure_cfg.get("bounds_margin", 1.0)), 0.0)
	var max_cells := maxi(int(pressure_cfg.get("max_cells", 4096)), 1)
	var cell_size := requested_size
	var min_point := bounds.position
	var max_point := bounds.position + bounds.size
	var nx := 1
	var ny := 1
	var nz := 1
	var guard := 0
	while guard < 64:
		guard += 1
		# The margin scales with the cell size actually used, so a hull that
		# forces a coarser grid still keeps one full exterior layer around the
		# shell. Hulls that keep the requested cell size are unchanged.
		var margin := margin_factor * cell_size
		min_point = bounds.position - Vector3.ONE * margin
		max_point = bounds.position + bounds.size + Vector3.ONE * margin
		var span := max_point - min_point
		nx = maxi(int(ceil(span.x / cell_size)), 1)
		ny = maxi(int(ceil(span.y / cell_size)), 1)
		nz = maxi(int(ceil(span.z / cell_size)), 1)
		if nx * ny * nz <= max_cells:
			break
		cell_size *= 1.2
	return {
		"origin": min_point,
		"cell_size": cell_size,
		"nx": nx,
		"ny": ny,
		"nz": nz,
		"cell_count": nx * ny * nz
	}

static func _build_blocked_masks(panels: Array[Dictionary], grid: Dictionary) -> PackedByteArray:
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var origin: Vector3 = grid.origin
	var cell_size := float(grid.cell_size)
	var masks := PackedByteArray()
	masks.resize(int(grid.cell_count))
	for panel in panels:
		var corners := _obb_corners(panel)
		var aabb_min := corners[0]
		var aabb_max := corners[0]
		for corner in corners:
			aabb_min = Vector3(minf(aabb_min.x, corner.x), minf(aabb_min.y, corner.y), minf(aabb_min.z, corner.z))
			aabb_max = Vector3(maxf(aabb_max.x, corner.x), maxf(aabb_max.y, corner.y), maxf(aabb_max.z, corner.z))
		var expand := cell_size * 0.75
		var ix0 := clampi(int(floor((aabb_min.x - expand - origin.x) / cell_size)), 0, nx - 1)
		var iy0 := clampi(int(floor((aabb_min.y - expand - origin.y) / cell_size)), 0, ny - 1)
		var iz0 := clampi(int(floor((aabb_min.z - expand - origin.z) / cell_size)), 0, nz - 1)
		var ix1 := clampi(int(floor((aabb_max.x + expand - origin.x) / cell_size)), 0, nx - 1)
		var iy1 := clampi(int(floor((aabb_max.y + expand - origin.y) / cell_size)), 0, ny - 1)
		var iz1 := clampi(int(floor((aabb_max.z + expand - origin.z) / cell_size)), 0, nz - 1)
		var panel_center: Vector3 = panel.get("center", Vector3.ZERO)
		var panel_normal: Vector3 = panel.get("normal", Vector3.UP)
		if panel_normal.length_squared() <= EPSILON:
			panel_normal = Vector3.UP
		panel_normal = panel_normal.normalized()
		var half_thickness := maxf(float((panel.get("half_extents", Vector3.ZERO) as Vector3).z), 0.0)
		for iz in range(iz0, iz1 + 1):
			for iy in range(iy0, iy1 + 1):
				for ix in range(ix0, ix1 + 1):
					var index := ix + iy * nx + iz * nx * ny
					var center := _cell_center(ix, iy, iz, origin, cell_size)
					var signed_center := (center - panel_center).dot(panel_normal)
					if absf(signed_center) <= half_thickness + 0.0005:
						continue
					if ix + 1 < nx:
						var neighbor := center + Vector3(cell_size, 0.0, 0.0)
						var signed_neighbor := (neighbor - panel_center).dot(panel_normal)
						if signed_center * signed_neighbor < 0.0 and _segment_hits_obb(center, neighbor, panel):
							masks[index] = masks[index] | BIT_POS_X
							masks[index + 1] = masks[index + 1] | BIT_NEG_X
					if iy + 1 < ny:
						var neighbor := center + Vector3(0.0, cell_size, 0.0)
						var signed_neighbor := (neighbor - panel_center).dot(panel_normal)
						if signed_center * signed_neighbor < 0.0 and _segment_hits_obb(center, neighbor, panel):
							masks[index] = masks[index] | BIT_POS_Y
							masks[index + nx] = masks[index + nx] | BIT_NEG_Y
					if iz + 1 < nz:
						var neighbor := center + Vector3(0.0, 0.0, cell_size)
						var signed_neighbor := (neighbor - panel_center).dot(panel_normal)
						if signed_center * signed_neighbor < 0.0 and _segment_hits_obb(center, neighbor, panel):
							masks[index] = masks[index] | BIT_POS_Z
							masks[index + nx * ny] = masks[index + nx * ny] | BIT_NEG_Z
	return masks

static func _build_solid_mask(panels: Array[Dictionary], grid: Dictionary) -> PackedByteArray:
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var origin: Vector3 = grid.origin
	var cell_size := float(grid.cell_size)
	var solid := PackedByteArray()
	solid.resize(int(grid.cell_count))
	for panel in panels:
		var center: Vector3 = panel.get("center", Vector3.ZERO)
		var basis: Basis = panel.get("basis", Basis.IDENTITY)
		var half: Vector3 = panel.get("half_extents", Vector3.ZERO)
		var inverse := basis.transposed()
		var corners := _obb_corners(panel)
		var aabb_min := corners[0]
		var aabb_max := corners[0]
		for corner in corners:
			aabb_min = Vector3(minf(aabb_min.x, corner.x), minf(aabb_min.y, corner.y), minf(aabb_min.z, corner.z))
			aabb_max = Vector3(maxf(aabb_max.x, corner.x), maxf(aabb_max.y, corner.y), maxf(aabb_max.z, corner.z))
		var expand := 0.0005
		var ix0 := clampi(int(floor((aabb_min.x - origin.x) / cell_size)), 0, nx - 1)
		var iy0 := clampi(int(floor((aabb_min.y - origin.y) / cell_size)), 0, ny - 1)
		var iz0 := clampi(int(floor((aabb_min.z - origin.z) / cell_size)), 0, nz - 1)
		var ix1 := clampi(int(floor((aabb_max.x - origin.x) / cell_size)), 0, nx - 1)
		var iy1 := clampi(int(floor((aabb_max.y - origin.y) / cell_size)), 0, ny - 1)
		var iz1 := clampi(int(floor((aabb_max.z - origin.z) / cell_size)), 0, nz - 1)
		for iz in range(iz0, iz1 + 1):
			for iy in range(iy0, iy1 + 1):
				for ix in range(ix0, ix1 + 1):
					var index := ix + iy * nx + iz * nx * ny
					if solid[index] != 0:
						continue
					var point := _cell_center(ix, iy, iz, origin, cell_size)
					var local := inverse * (point - center)
					if absf(local.x) <= half.x + expand and absf(local.y) <= half.y + expand and absf(local.z) <= half.z + expand:
						solid[index] = 1
	return solid

static func _flood_exterior(masks: PackedByteArray, solid: PackedByteArray, grid: Dictionary) -> PackedByteArray:
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var total := nx * ny * nz
	var exterior := PackedByteArray()
	exterior.resize(total)
	var queue := PackedInt32Array()
	for iz in range(nz):
		for iy in range(ny):
			for ix in range(nx):
				if ix == 0 or ix == nx - 1 or iy == 0 or iy == ny - 1 or iz == 0 or iz == nz - 1:
					var index := ix + iy * nx + iz * nx * ny
					if solid[index] != 0:
						exterior[index] = 2
						continue
					if exterior[index] == 0:
						exterior[index] = 1
						queue.append(index)
	var stride_y := nx
	var stride_z := nx * ny
	var head := 0
	while head < queue.size():
		var index := queue[head]
		head += 1
		var mask := int(masks[index])
		var ix := index % nx
		var iy := (index / nx) % ny
		var iz := index / stride_z
		if ix + 1 < nx and (mask & BIT_POS_X) == 0:
			var neighbor := index + 1
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_NEG_X) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
		if ix > 0 and (mask & BIT_NEG_X) == 0:
			var neighbor := index - 1
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_POS_X) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
		if iy + 1 < ny and (mask & BIT_POS_Y) == 0:
			var neighbor := index + stride_y
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_NEG_Y) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
		if iy > 0 and (mask & BIT_NEG_Y) == 0:
			var neighbor := index - stride_y
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_POS_Y) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
		if iz + 1 < nz and (mask & BIT_POS_Z) == 0:
			var neighbor := index + stride_z
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_NEG_Z) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
		if iz > 0 and (mask & BIT_NEG_Z) == 0:
			var neighbor := index - stride_z
			if exterior[neighbor] == 0 and solid[neighbor] == 0:
				if (int(masks[neighbor]) & BIT_POS_Z) == 0:
					exterior[neighbor] = 1
					queue.append(neighbor)
	for index in range(total):
		if solid[index] != 0 and exterior[index] == 0:
			exterior[index] = 2
	return exterior

static func _build_components(masks: PackedByteArray, solid: PackedByteArray, exterior: PackedByteArray, grid: Dictionary) -> Dictionary:
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var total := int(grid.cell_count)
	var cell_size := float(grid.cell_size)
	var origin: Vector3 = grid.origin
	var cell_volume := cell_size * cell_size * cell_size
	var comp_of := PackedInt32Array()
	comp_of.resize(total)
	for index in range(total):
		comp_of[index] = -2
	var components: Array[Dictionary] = []
	var stride_y := nx
	var stride_z := nx * ny
	for start in range(total):
		if exterior[start] != 0 or comp_of[start] != -2:
			continue
		var component_index := components.size()
		var cells: Array[int] = []
		var centroid_sum := Vector3.ZERO
		var queue := PackedInt32Array()
		queue.append(start)
		comp_of[start] = component_index
		var head := 0
		while head < queue.size():
			var index := queue[head]
			head += 1
			cells.append(index)
			var ix := index % nx
			var iy := (index / nx) % ny
			var iz := index / stride_z
			var center := _cell_center(ix, iy, iz, origin, cell_size)
			centroid_sum += center
			var mask := int(masks[index])
			if ix + 1 < nx and (mask & BIT_POS_X) == 0:
				var neighbor := index + 1
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_NEG_X) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
			if ix > 0 and (mask & BIT_NEG_X) == 0:
				var neighbor := index - 1
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_POS_X) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
			if iy + 1 < ny and (mask & BIT_POS_Y) == 0:
				var neighbor := index + stride_y
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_NEG_Y) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
			if iy > 0 and (mask & BIT_NEG_Y) == 0:
				var neighbor := index - stride_y
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_POS_Y) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
			if iz + 1 < nz and (mask & BIT_POS_Z) == 0:
				var neighbor := index + stride_z
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_NEG_Z) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
			if iz > 0 and (mask & BIT_NEG_Z) == 0:
				var neighbor := index - stride_z
				if exterior[neighbor] == 0 and comp_of[neighbor] == -2 and (int(masks[neighbor]) & BIT_POS_Z) == 0:
					comp_of[neighbor] = component_index
					queue.append(neighbor)
		if cells.is_empty():
			continue
		cells.sort()
		var volume := float(cells.size()) * cell_volume
		components.append({
			"cells": cells,
			"volume": volume,
			"centroid": centroid_sum / float(cells.size()),
			"seed_categories": [],
			"module_ids": [],
			"seeded": false
		})
	return {"components": components, "comp_of": comp_of}

static func _assign_modules(state: Dictionary, grid: Dictionary, comp_of: PackedInt32Array) -> Dictionary:
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var origin: Vector3 = grid.origin
	var cell_size := float(grid.cell_size)
	var result: Dictionary = {}
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var node_records: Dictionary = state.get("node_records", {}) if state.get("node_records", {}) is Dictionary else {}
	var components_map: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	var module_ids: Array[String] = []
	for raw_id in module_records.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()
	for module_id in module_ids:
		var module = module_records.get(module_id, null)
		if not (module is Dictionary):
			continue
		var node_id := str((module as Dictionary).get("node", ""))
		var node = node_records.get(node_id, null)
		if not (node is Dictionary):
			continue
		var point := PanelSystemScript.graph_to_combat_vector(
			SkeletonGraphScript.array_to_vector((node as Dictionary).get("pos", []))
		)
		var comp_index := _compartment_at_point(point, nx, ny, nz, origin, cell_size, comp_of)
		if comp_index < 0:
			continue
		var existing = result.get(comp_index, null)
		if existing is Array:
			(existing as Array).append(module_id)
		else:
			result[comp_index] = [module_id]
	return result

static func _compartment_at_point(point: Vector3, nx: int, ny: int, nz: int, origin: Vector3, cell_size: float, comp_of: PackedInt32Array) -> int:
	var ix := clampi(int(floor((point.x - origin.x) / cell_size)), 0, nx - 1)
	var iy := clampi(int(floor((point.y - origin.y) / cell_size)), 0, ny - 1)
	var iz := clampi(int(floor((point.z - origin.z) / cell_size)), 0, nz - 1)
	var index := ix + iy * nx + iz * nx * ny
	var direct := int(comp_of[index])
	if direct >= 0:
		return direct
	var best := -1
	var best_distance := INF
	for dz in range(-2, 3):
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var sx := ix + dx
				var sy := iy + dy
				var sz := iz + dz
				if sx < 0 or sx >= nx or sy < 0 or sy >= ny or sz < 0 or sz >= nz:
					continue
				var candidate_index := sx + sy * nx + sz * nx * ny
				var value := int(comp_of[candidate_index])
				if value < 0:
					continue
				var center := _cell_center(sx, sy, sz, origin, cell_size)
				var distance := center.distance_squared_to(point)
				if distance < best_distance:
					best_distance = distance
					best = value
	return best

static func _is_seeded(state: Dictionary, module_ids: Array[String]) -> bool:
	var seeds = pressure_config(state).get("pressurized_seeds", [])
	if not (seeds is Array):
		return false
	var seed_set: Dictionary = {}
	for raw_seed in (seeds as Array):
		seed_set[str(raw_seed)] = true
	if seed_set.is_empty():
		return false
	var module_records: Dictionary = state.get("module_records", {}) if state.get("module_records", {}) is Dictionary else {}
	var components: Dictionary = state.get("components", {}) if state.get("components", {}) is Dictionary else {}
	for module_id in module_ids:
		var module = module_records.get(module_id, null)
		if not (module is Dictionary):
			continue
		var component_id := str((module as Dictionary).get("type", ""))
		var component = components.get(component_id, null)
		if not (component is Dictionary):
			continue
		if seed_set.has(str((component as Dictionary).get("category", ""))):
			return true
	return false

static func _compare_components(first: Dictionary, second: Dictionary) -> bool:
	var first_center: Vector3 = first.get("centroid", Vector3.ZERO)
	var second_center: Vector3 = second.get("centroid", Vector3.ZERO)
	var fx := snappedf(first_center.x, 0.001)
	var fy := snappedf(first_center.y, 0.001)
	var fz := snappedf(first_center.z, 0.001)
	var sx := snappedf(second_center.x, 0.001)
	var sy := snappedf(second_center.y, 0.001)
	var sz := snappedf(second_center.z, 0.001)
	if absf(fy - sy) > 0.0000001:
		return fy < sy
	if absf(fx - sx) > 0.0000001:
		return fx < sx
	if absf(fz - sz) > 0.0000001:
		return fz < sz
	var first_cells: Array = first.get("cells", [])
	var second_cells: Array = second.get("cells", [])
	if first_cells.is_empty():
		return first_cells.size() < second_cells.size()
	if second_cells.is_empty():
		return false
	if int(first_cells[0]) != int(second_cells[0]):
		return int(first_cells[0]) < int(second_cells[0])
	return first_cells.size() < second_cells.size()

static func _cells_signature(cells: Array) -> String:
	var parts := PackedStringArray()
	for raw_cell in cells:
		parts.append(str(int(raw_cell)))
	return "|".join(parts)

static func _index_previous_compartments(previous_topology: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	if previous_topology.is_empty():
		return result
	var compartments = previous_topology.get("compartments", {})
	if not (compartments is Dictionary):
		return result
	var ids: Array[String] = []
	for raw_id in (compartments as Dictionary).keys():
		ids.append(str(raw_id))
	ids.sort()
	for compartment_id in ids:
		var old = (compartments as Dictionary).get(compartment_id, null)
		if not (old is Dictionary):
			continue
		var cells = (old as Dictionary).get("cells", [])
		if not (cells is Array):
			continue
		result[_cells_signature(cells)] = old
	return result

static func _build_component_boundaries(panels: Array[Dictionary], grid: Dictionary, comp_of: PackedInt32Array, components: Array, labels: Array) -> Dictionary:
	var result: Dictionary = {}
	for index in range(components.size()):
		result[index] = []
	var nx := int(grid.nx)
	var ny := int(grid.ny)
	var nz := int(grid.nz)
	var origin: Vector3 = grid.origin
	var cell_size := float(grid.cell_size)
	for panel in panels:
		var sides := _panel_side_compartment_ids(panel, nx, ny, nz, origin, cell_size, comp_of)
		var neg_comp := int(sides.get("negative", -1))
		var pos_comp := int(sides.get("positive", -1))
		if neg_comp < 0 and pos_comp < 0:
			continue
		if neg_comp == pos_comp:
			continue
		var area := maxf(float(panel.get("length", 0.0)) * float(panel.get("span", 0.0)), 0.0)
		if area <= EPSILON:
			var half: Vector3 = panel.get("half_extents", Vector3.ZERO)
			area = maxf(half.x * 2.0 * half.y * 2.0, 0.01)
		var center: Vector3 = panel.get("center", Vector3.ZERO)
		var normal: Vector3 = panel.get("normal", Vector3.UP)
		if normal.length_squared() <= EPSILON:
			normal = Vector3.UP
		normal = normal.normalized()
		var panel_id := str(panel.get("id", ""))
		if neg_comp >= 0:
			(result[neg_comp] as Array).append({
				"panel_id": panel_id,
				"area": area,
				"neighbor": labels[pos_comp] if pos_comp >= 0 else "",
				"neighbor_index": pos_comp,
				"outward_normal": normal,
				"panel_normal": normal,
				"center": center,
				"side": -1
			})
		if pos_comp >= 0:
			(result[pos_comp] as Array).append({
				"panel_id": panel_id,
				"area": area,
				"neighbor": labels[neg_comp] if neg_comp >= 0 else "",
				"neighbor_index": neg_comp,
				"outward_normal": -normal,
				"panel_normal": normal,
				"center": center,
				"side": 1
			})
	for key in result.keys():
		var entries: Array = result[key]
		entries.sort_custom(func(first, second):
			var first_id := str((first as Dictionary).get("panel_id", ""))
			var second_id := str((second as Dictionary).get("panel_id", ""))
			if first_id == second_id:
				return int((first as Dictionary).get("side", 0)) < int((second as Dictionary).get("side", 0))
			return first_id < second_id
		)
	return result

static func _panel_side_compartment_ids(panel: Dictionary, nx: int, ny: int, nz: int, origin: Vector3, cell_size: float, comp_of: PackedInt32Array) -> Dictionary:
	var center: Vector3 = panel.get("center", Vector3.ZERO)
	var basis: Basis = panel.get("basis", Basis.IDENTITY)
	var half: Vector3 = panel.get("half_extents", Vector3.ZERO)
	var normal: Vector3 = panel.get("normal", Vector3.UP)
	if normal.length_squared() <= EPSILON:
		normal = Vector3.UP
	normal = normal.normalized()
	var inverse := basis.transposed()
	var base_ix := clampi(int(floor((center.x - origin.x) / cell_size)), 0, nx - 1)
	var base_iy := clampi(int(floor((center.y - origin.y) / cell_size)), 0, ny - 1)
	var base_iz := clampi(int(floor((center.z - origin.z) / cell_size)), 0, nz - 1)
	var best_pos := INF
	var best_neg := INF
	var pos_comp := -1
	var neg_comp := -1
	var got_pos := false
	var got_neg := false
	for dz in range(-1, 2):
		var iz := base_iz + dz
		if iz < 0 or iz >= nz:
			continue
		for dy in range(-1, 2):
			var iy := base_iy + dy
			if iy < 0 or iy >= ny:
				continue
			for dx in range(-1, 2):
				var ix := base_ix + dx
				if ix < 0 or ix >= nx:
					continue
				var cell_center := _cell_center(ix, iy, iz, origin, cell_size)
				var offset := cell_center - center
				var local := inverse * offset
				if absf(local.x) > half.x + 0.12 or absf(local.y) > half.y + 0.12:
					continue
				var distance_along := offset.dot(normal)
				if absf(distance_along) <= maxf(float(half.z), 0.0) + 0.0005:
					continue
				var index := ix + iy * nx + iz * nx * ny
				var comp_value := int(comp_of[index])
				if distance_along > 0.0:
					if distance_along < best_pos:
						best_pos = distance_along
						pos_comp = comp_value if comp_value >= 0 else -1
						got_pos = true
				else:
					var magnitude := -distance_along
					if magnitude < best_neg:
						best_neg = magnitude
						neg_comp = comp_value if comp_value >= 0 else -1
						got_neg = true
	if not got_pos or not got_neg:
		var thickness := maxf(half.z, 0.01)
		var offset_distance := thickness + cell_size * 0.55
		if not got_pos:
			pos_comp = _compartment_at_point(center + normal * offset_distance, nx, ny, nz, origin, cell_size, comp_of)
		if not got_neg:
			neg_comp = _compartment_at_point(center - normal * offset_distance, nx, ny, nz, origin, cell_size, comp_of)
	return {"positive": pos_comp, "negative": neg_comp}

static func _cell_center(ix: int, iy: int, iz: int, origin: Vector3, cell_size: float) -> Vector3:
	return Vector3(
		origin.x + (float(ix) + 0.5) * cell_size,
		origin.y + (float(iy) + 0.5) * cell_size,
		origin.z + (float(iz) + 0.5) * cell_size
	)

static func _obb_corners(panel: Dictionary) -> Array[Vector3]:
	var basis: Basis = panel.get("basis", Basis.IDENTITY)
	var center: Vector3 = panel.get("center", Vector3.ZERO)
	var half: Vector3 = panel.get("half_extents", Vector3.ZERO)
	var result: Array[Vector3] = []
	for sx in range(-1, 2, 2):
		for sy in range(-1, 2, 2):
			for sz in range(-1, 2, 2):
				result.append(center + basis * Vector3(half.x * float(sx), half.y * float(sy), half.z * float(sz)))
	return result

static func _segment_hits_obb(start: Vector3, finish: Vector3, panel: Dictionary) -> bool:
	var center: Vector3 = panel.get("center", Vector3.ZERO)
	var basis: Basis = panel.get("basis", Basis.IDENTITY)
	var half: Vector3 = panel.get("half_extents", Vector3.ZERO)
	var inverse := basis.transposed()
	var local_start := inverse * (start - center)
	var local_finish := inverse * (finish - center)
	var delta := local_finish - local_start
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(3):
		var half_extent := float(half[axis]) + (0.0005 if axis == 2 else 0.12)
		var origin_value := float(local_start[axis])
		var direction_value := float(delta[axis])
		if absf(direction_value) <= EPSILON:
			if origin_value < -half_extent or origin_value > half_extent:
				return false
			continue
		var first := (-half_extent - origin_value) / direction_value
		var second := (half_extent - origin_value) / direction_value
		var near_value := minf(first, second)
		var far_value := maxf(first, second)
		t_min = maxf(t_min, near_value)
		t_max = minf(t_max, far_value)
		if t_min > t_max:
			return false
	return t_min <= t_max

static func _compartment_label(index: int) -> String:
	var value := index
	var suffix := ""
	while value >= 0:
		suffix = String.chr(65 + (value % 26)) + suffix
		value = (value / 26) - 1
		if value < 0:
			break
	return suffix

## Returns deterministic world/local render boxes for one compartment's cells.
static func get_compartment_cell_boxes(state: Dictionary, compartment_id: String) -> Array[AABB]:
	var result: Array[AABB] = []
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return result
	var compartments = (topology as Dictionary).get("compartments", {})
	if not (compartments is Dictionary) or not (compartments as Dictionary).has(compartment_id):
		return result
	var grid: Dictionary = (topology as Dictionary).get("grid", {}) if (topology as Dictionary).get("grid", {}) is Dictionary else {}
	if grid.is_empty():
		return result
	var nx := int(grid.get("nx", 0))
	var ny := int(grid.get("ny", 0))
	var size := float(grid.get("cell_size", 1.0))
	var origin: Vector3 = grid.get("origin", Vector3.ZERO)
	var compartment: Dictionary = (compartments as Dictionary)[compartment_id]
	for raw_cell in compartment.get("cells", []):
		var index := int(raw_cell)
		var ix := index % nx
		var iy := (index / nx) % ny
		var iz := index / (nx * ny)
		var min_point := Vector3(origin.x + float(ix) * size, origin.y + float(iy) * size, origin.z + float(iz) * size)
		result.append(AABB(min_point, Vector3.ONE * size))
	return result

## Runtime snapshot of compartment pressures for wreck/detached-section handoff.
## Snapshot-only: wrecks never simulate pressure.
static func pressure_snapshot(state: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return result
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {}) if (topology as Dictionary).get("compartments", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in compartments.keys():
		ids.append(str(raw_id))
	ids.sort()
	for compartment_id in ids:
		var comp = compartments.get(compartment_id, null)
		if comp is Dictionary:
			result[compartment_id] = float((comp as Dictionary).get("pressure", 0.0))
	return result

static func get_opening_emitters(state: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return result
	var compartments = (topology as Dictionary).get("compartments", {})
	if not (compartments is Dictionary):
		return result
	var config := pressure_config(state)
	var k := maxf(float(config.get("discharge_coefficient", 0.0)), 0.0)
	var initial_kpa := maxf(float(config.get("initial_kpa", 101.3)), 0.001)
	var order: Array = (topology as Dictionary).get("order", [])
	for raw_id in order:
		var compartment_id := str(raw_id)
		var compartment = (compartments as Dictionary).get(compartment_id, null)
		if not (compartment is Dictionary):
			continue
		var pressure := float((compartment as Dictionary).get("pressure", 0.0))
		if pressure <= EPSILON:
			continue
		var openings: Array = (compartment as Dictionary).get("openings", [])
		for raw_opening in openings:
			if not (raw_opening is Dictionary):
				continue
			var opening: Dictionary = raw_opening
			if not str(opening.get("neighbor", "")).is_empty():
				continue
			var area := float(opening.get("area", 0.0))
			if area <= EPSILON:
				continue
			var flow := k * area * clampf(pressure / initial_kpa, 0.0, 1.25)
			if flow <= EPSILON:
				continue
			result.append({
				"compartment_id": compartment_id,
				"panel_id": str(opening.get("panel_id", "")),
				"opening_area": area,
				"pressure_kpa": pressure,
				"flow": flow,
				"position_local": opening.get("center", Vector3.ZERO),
				"normal_local": opening.get("outward_normal", Vector3.UP),
				"drop_rate": float((compartment as Dictionary).get("initial_drop_rate", 0.0))
			})
	return result
