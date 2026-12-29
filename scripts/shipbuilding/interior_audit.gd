class_name InteriorAudit
extends RefCounted

## Pure, deterministic interior engineering audit shared by the shipyard
## components mode (and tests). It never mutates the design and never feeds
## back into ShipCalculator: findings are read-only advisories about physical
## layout, resource routing clearance, and service access.

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const FuelRouteTopologyScript = preload("res://scripts/shipbuilding/fuel_route_topology.gd")

const EPSILON := 0.000001

const SEVERITY_ERROR := "error"
const SEVERITY_WARNING := "warning"

const RULE_POWER_FUEL_CROSSING := "power_fuel_crossing"
const RULE_CONDUIT_THROUGH_MODULE := "conduit_through_module"
const RULE_MODULE_NO_SERVICE_ACCESS := "module_no_service_access"
const RULE_BLOCKED_LINK := "blocked_link"
const RULE_SHARED_FUEL_TRUNK := "shared_fuel_trunk"

const DEFAULT_SERVICE_CATEGORIES := ["reactor", "fuel_tank", "bridge", "crew"]
const DEFAULT_SERVICE_COMPONENTS := ["damage_control", "capacitor_bank"]

## Data-driven per-rule marker shape table from interior_audit.marker_shapes.
static func marker_shapes(config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibraryScript.load_config(config)
	var block = data.get("interior_audit", {})
	if not (block is Dictionary):
		return {}
	var shapes = (block as Dictionary).get("marker_shapes", {})
	return shapes if shapes is Dictionary else {}

static func marker_spec(rule_id: String, config: Dictionary = {}) -> Dictionary:
	var shapes := marker_shapes(config)
	var raw = shapes.get(rule_id, {})
	if raw is Dictionary:
		return raw
	return {"shape": "ring", "tone": "warn", "color": "palette:shipyard.preview.warning"}

static func marker_shape(rule_id: String, config: Dictionary = {}) -> String:
	return str(marker_spec(rule_id, config).get("shape", "ring"))

static func marker_pick_radius(config: Dictionary = {}) -> float:
	var data := MaterialLibraryScript.load_config(config)
	var block = data.get("interior_audit", {})
	if block is Dictionary:
		return maxf(float((block as Dictionary).get("marker_pick_radius", 14.0)), 1.0)
	return 14.0

## Returns the interior layout report:
## {
##   "findings": Array[Dictionary] sorted by id,
##   "error_count": int,
##   "warning_count": int,
##   "metrics": Dictionary
## }
## Every finding carries {id, rule, severity, title, message, object_type,
## object_id, related_type, related_id, position, points}.
static func analyze(source, components: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibraryScript.load_config(config)
	var network: Dictionary = ResourceNetworkScript.analyze(source, components, data)
	var grid_unit := maxf(float(network.get("grid_unit", 0.0)), 0.0001)
	var modules: Array = network.get("modules", [])
	var active_links: Array = network.get("active_links", [])
	var blocked_links: Array = network.get("blocked_links", [])
	var interior_config: Dictionary = data.get("interior", {}) if data.get("interior", {}) is Dictionary else {}
	var margin := maxf(float(interior_config.get("penetration_margin", 0.0)), 0.0)

	var findings: Array[Dictionary] = []
	var path_cells_by_link: Dictionary = {}
	var link_cell_sets: Dictionary = {}
	var fuel_redundancy: Dictionary = {}

	for raw_link in active_links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if link_id.is_empty():
			continue
		var cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(link, data)
		var cell_set: Dictionary = {}
		for cell in cells:
			cell_set[cell] = true
		path_cells_by_link[link_id] = link
		link_cell_sets[link_id] = cell_set
		findings.append_array(_conduit_through_module_findings(link, modules, grid_unit, margin))

	findings.append_array(_power_fuel_crossing_findings(active_links, link_cell_sets, grid_unit))
	findings.append_array(_blocked_link_findings(blocked_links))
	var fuel_graph: Dictionary = FuelRouteTopologyScript.analyze_source(source, data, components)
	fuel_redundancy = fuel_graph.get("redundancy", {}) if fuel_graph.get("redundancy", {}) is Dictionary else {}
	findings.append_array(_shared_fuel_trunk_findings(fuel_graph, modules, grid_unit))
	var serviceable := _serviceable_modules(modules, interior_config)
	var occupancy := _occupancy_cells(source, network, modules, grid_unit)
	findings.append_array(_service_access_findings(serviceable, occupancy, grid_unit))

	sort_findings(findings)
	var error_count := 0
	var warning_count := 0
	for finding in findings:
		if str(finding.get("severity", "")) == SEVERITY_ERROR:
			error_count += 1
		else:
			warning_count += 1

	return {
		"findings": findings,
		"error_count": error_count,
		"warning_count": warning_count,
		"metrics": {
			"module_count": modules.size(),
			"serviceable_count": serviceable.size(),
			"link_count": active_links.size() + blocked_links.size(),
			"active_link_count": active_links.size(),
			"blocked_link_count": blocked_links.size(),
			"finding_count": findings.size(),
			"grid_unit": grid_unit,
			"fuel_redundancy": fuel_redundancy
		}
	}

static func sort_findings(findings: Array[Dictionary]) -> void:
	findings.sort_custom(func(first, second):
		var first_id := str(first.get("id", ""))
		var second_id := str(second.get("id", ""))
		if first_id != second_id:
			return first_id < second_id
		return str(first.get("message", "")) < str(second.get("message", ""))
	)

static func _power_fuel_crossing_findings(
		active_links: Array,
		link_cell_sets: Dictionary,
		grid_unit: float
	) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var power_links: Array[Dictionary] = []
	var fuel_links: Array[Dictionary] = []
	for raw_link in active_links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if not link_cell_sets.has(link_id):
			continue
		match str(link.get("resource_type", "")):
			"power":
				power_links.append(link)
			"fuel":
				fuel_links.append(link)
	power_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	fuel_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	for power_link in power_links:
		var power_id := str(power_link.get("id", ""))
		var power_cells: Dictionary = link_cell_sets.get(power_id, {})
		for fuel_link in fuel_links:
			var fuel_id := str(fuel_link.get("id", ""))
			var fuel_cells: Dictionary = link_cell_sets.get(fuel_id, {})
			var shared: Array[Vector3i] = []
			for cell in power_cells.keys():
				if fuel_cells.has(cell):
					shared.append(cell)
			if shared.is_empty():
				continue
			shared.sort_custom(func(first, second): return _cell_less(first, second))
			var point_sum := Vector3.ZERO
			for cell in shared:
				point_sum += Vector3(cell) * grid_unit
			var position := point_sum / float(shared.size())
			var pair_id := "%s|%s" % [power_id, fuel_id]
			findings.append({
				"id": "%s:%s" % [RULE_POWER_FUEL_CROSSING, pair_id],
				"rule": RULE_POWER_FUEL_CROSSING,
				"severity": SEVERITY_ERROR,
				"title": "POWER / FUEL SHARED CHANNEL",
				"message": "Power link %s and fuel link %s share %d raceway cell%s; separate them by at least one clear cell." % [
					power_id,
					fuel_id,
					shared.size(),
					"" if shared.size() == 1 else "s"
				],
				"object_type": "link",
				"object_id": power_id,
				"related_type": "link",
				"related_id": fuel_id,
				"related_name": fuel_id,
				"resource": "power/fuel",
				"shared_cells": shared.size(),
				"position": position,
				"points": _cell_points(shared, grid_unit)
			})
	return findings

static func _conduit_through_module_findings(
		link: Dictionary,
		modules: Array,
		grid_unit: float,
		margin: float
	) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var link_id := str(link.get("id", ""))
	var path: Array = link.get("path", []) if link.get("path", []) is Array else []
	if path.size() < 2:
		return findings
	var endpoint_ids: Dictionary = {
		str(link.get("from_part", "")): true,
		str(link.get("to_part", "")): true
	}
	var resource_type := str(link.get("resource_type", "resource"))
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)):
			continue
		var module_id := str(module.get("id", ""))
		if module_id.is_empty() or endpoint_ids.has(module_id):
			continue
		if str(module.get("category", "")) == "conduit":
			continue
		var hit_point := Vector3.ZERO
		var hit := false
		for index in range(path.size() - 1):
			var first := SkeletonGraphScript.array_to_vector(path[index])
			var second := SkeletonGraphScript.array_to_vector(path[index + 1])
			var distance := first.distance_to(second)
			var steps := maxi(1, ceili(distance / maxf(grid_unit * 0.25, 0.001)))
			for step in range(steps + 1):
				var sample := first.lerp(second, float(step) / float(steps))
				if _point_inside_module(sample, module, margin):
					hit_point = sample
					hit = true
					break
			if hit:
				break
		if not hit:
			continue
		var module_name := str(module.get("component", {}).get("name", module_id))
		findings.append({
			"id": "%s:%s:%s" % [RULE_CONDUIT_THROUGH_MODULE, link_id, module_id],
			"rule": RULE_CONDUIT_THROUGH_MODULE,
			"severity": SEVERITY_ERROR,
			"title": "CONDUIT THROUGH MODULE",
			"message": "%s link %s passes through %s (%s); re-route the conduit around the module shell." % [
				resource_type.capitalize(),
				link_id,
				module_name,
				module_id
			],
			"object_type": "link",
			"object_id": link_id,
			"related_type": "module",
			"related_id": module_id,
			"related_name": module_name,
			"resource": resource_type,
			"position": hit_point,
			"points": []
		})
	return findings

static func _blocked_link_findings(blocked_links: Array) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for raw_link in blocked_links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if link_id.is_empty():
			continue
		var position := _path_midpoint(link.get("path", []))
		var reason := str(link.get("block_reason", "invalid route"))
		findings.append({
			"id": "%s:%s" % [RULE_BLOCKED_LINK, link_id],
			"rule": RULE_BLOCKED_LINK,
			"severity": SEVERITY_ERROR,
			"title": "BLOCKED CONDUIT",
			"message": "%s link %s is offline: %s." % [
				str(link.get("resource_type", "Resource")).capitalize(),
				link_id,
				reason
			],
			"object_type": "link",
			"object_id": link_id,
			"related_type": "",
			"related_id": "",
			"related_name": "",
			"resource": str(link.get("resource_type", "resource")),
			"block_reason": reason,
			"position": position,
			"points": _path_points(link.get("path", []))
		})
	return findings

## Flags fuel feeds that physically share a trunk, so one rupture would starve
## several engines at once. Uses the same topology definition as the runtime
## damage-control model (`FuelRouteTopology`).
static func _shared_fuel_trunk_findings(fuel_graph: Dictionary, modules: Array, grid_unit: float) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var names: Dictionary = {}
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var component: Dictionary = module.get("component", {}) if module.get("component", {}) is Dictionary else {}
		names[str(module.get("id", ""))] = str(component.get("name", module.get("id", "")))
	var graph_links: Dictionary = fuel_graph.get("links", {}) if fuel_graph.get("links", {}) is Dictionary else {}
	var graph_cells: Dictionary = fuel_graph.get("cells", {}) if fuel_graph.get("cells", {}) is Dictionary else {}
	var pairs: Array[Dictionary] = FuelRouteTopologyScript.shared_feed_pairs(fuel_graph)
	for raw_pair in pairs:
		if not (raw_pair is Dictionary):
			continue
		var pair: Dictionary = raw_pair
		var link_ids: Array = pair.get("links", [])
		if link_ids.size() < 2:
			continue
		var first_link: Dictionary = graph_links.get(str(link_ids[0]), {})
		var second_link: Dictionary = graph_links.get(str(link_ids[1]), {})
		var first_consumer := str(first_link.get("consumer_part", ""))
		var second_consumer := str(second_link.get("consumer_part", ""))
		if first_consumer.is_empty() or second_consumer.is_empty() or first_consumer == second_consumer:
			continue
		var points: Array[Vector3] = []
		var point_sum := Vector3.ZERO
		for raw_key in pair.get("cells", []):
			var cell_entry: Dictionary = graph_cells.get(str(raw_key), {})
			var cell: Vector3i = cell_entry.get("cell", Vector3i.ZERO)
			var point := Vector3(cell) * grid_unit
			point_sum += point
			points.append(point)
		if points.is_empty():
			continue
		var position := point_sum / float(points.size())
		var length_m := float(pair.get("length_cells", 0)) * grid_unit
		var first_name := str(names.get(first_consumer, first_consumer))
		var second_name := str(names.get(second_consumer, second_consumer))
		findings.append({
			"id": "%s:%s|%s" % [RULE_SHARED_FUEL_TRUNK, str(link_ids[0]), str(link_ids[1])],
			"rule": RULE_SHARED_FUEL_TRUNK,
			"severity": SEVERITY_WARNING,
			"title": "SHARED FUEL TRUNK",
			"message": "%s (%s) and %s (%s) share %.1f m of fuel routing; one rupture disables both feeds." % [
				first_name,
				first_consumer,
				second_name,
				second_consumer,
				length_m
			],
			"object_type": "link",
			"object_id": str(link_ids[0]),
			"related_type": "module",
			"related_id": second_consumer,
			"related_name": second_name,
			"resource": "fuel",
			"shared_cells": points.size(),
			"shared_meters": length_m,
			"first_consumer": first_consumer,
			"second_consumer": second_consumer,
			"first_link": str(link_ids[0]),
			"related_link": str(link_ids[1]),
			"position": position,
			"points": points
		})
	return findings

static func _service_access_findings(
		serviceable: Array[Dictionary],
		occupancy: Dictionary,
		grid_unit: float
	) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for module in serviceable:
		var module_id := str(module.get("id", ""))
		if module_id.is_empty():
			continue
		var center: Vector3 = module.get("center", Vector3.ZERO)
		var half_extents: Vector3 = module.get("half_extents", Vector3.ZERO)
		var bounds := _cell_bounds(center, half_extents, grid_unit)
		var free_faces := 0
		for face in _module_face_cells(bounds):
			var blocked := false
			for cell in face:
				if occupancy.has(cell):
					blocked = true
					break
			if not blocked:
				free_faces += 1
		if free_faces > 0:
			continue
		var module_name := str(module.get("component", {}).get("name", module_id))
		findings.append({
			"id": "%s:%s" % [RULE_MODULE_NO_SERVICE_ACCESS, module_id],
			"rule": RULE_MODULE_NO_SERVICE_ACCESS,
			"severity": SEVERITY_WARNING,
			"title": "NO SERVICE ACCESS",
			"message": "%s (%s) is enclosed on all six faces; leave one clear %.2f m cell for maintenance access." % [
				module_name,
				module_id,
				grid_unit
			],
			"object_type": "module",
			"object_id": module_id,
			"related_type": "",
			"related_id": "",
			"related_name": module_name,
			"resource": "",
			"position": center,
			"points": []
		})
	return findings

static func _serviceable_modules(modules: Array, interior_config: Dictionary) -> Array[Dictionary]:
	var data_rules: Dictionary = {}
	var service_categories: Array = interior_config.get("service_categories", DEFAULT_SERVICE_CATEGORIES) if interior_config.get("service_categories", DEFAULT_SERVICE_CATEGORIES) is Array else DEFAULT_SERVICE_CATEGORIES
	var service_components: Array = interior_config.get("service_components", DEFAULT_SERVICE_COMPONENTS) if interior_config.get("service_components", DEFAULT_SERVICE_COMPONENTS) is Array else DEFAULT_SERVICE_COMPONENTS
	var result: Array[Dictionary] = []
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)):
			continue
		var category := str(module.get("category", ""))
		var component_id := str(module.get("type", ""))
		if _text_array_contains(service_categories, category) or _text_array_contains(service_components, component_id):
			result.append(module)
	result.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return result

static func _occupancy_cells(source, network: Dictionary, modules: Array, grid_unit: float) -> Dictionary:
	var occupancy: Dictionary = {}
	var network_cells = network.get("cells", {})
	if network_cells is Dictionary:
		for cell in (network_cells as Dictionary).keys():
			occupancy[cell] = true
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)):
			continue
		var center: Vector3 = module.get("center", Vector3.ZERO)
		var half_extents: Vector3 = module.get("half_extents", Vector3.ZERO)
		_paint_cells(occupancy, center, half_extents, grid_unit)
	return occupancy

static func _paint_cells(cells: Dictionary, point: Vector3, half_extents: Vector3, grid_unit: float) -> void:
	var minimum := point - half_extents
	var maximum := point + half_extents
	var min_x := ceili(minimum.x / grid_unit - EPSILON)
	var max_x := floori(maximum.x / grid_unit + EPSILON)
	var min_y := ceili(minimum.y / grid_unit - EPSILON)
	var max_y := floori(maximum.y / grid_unit + EPSILON)
	var min_z := ceili(minimum.z / grid_unit - EPSILON)
	var max_z := floori(maximum.z / grid_unit + EPSILON)
	if min_x > max_x:
		min_x = roundi(point.x / grid_unit)
		max_x = min_x
	if min_y > max_y:
		min_y = roundi(point.y / grid_unit)
		max_y = min_y
	if min_z > max_z:
		min_z = roundi(point.z / grid_unit)
		max_z = min_z
	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			for z in range(min_z, max_z + 1):
				cells[Vector3i(x, y, z)] = true

static func _cell_bounds(center: Vector3, half_extents: Vector3, grid_unit: float) -> Dictionary:
	var minimum := center - half_extents
	var maximum := center + half_extents
	var min_x := ceili(minimum.x / grid_unit - EPSILON)
	var max_x := floori(maximum.x / grid_unit + EPSILON)
	var min_y := ceili(minimum.y / grid_unit - EPSILON)
	var max_y := floori(maximum.y / grid_unit + EPSILON)
	var min_z := ceili(minimum.z / grid_unit - EPSILON)
	var max_z := floori(maximum.z / grid_unit + EPSILON)
	if min_x > max_x:
		min_x = roundi(center.x / grid_unit)
		max_x = min_x
	if min_y > max_y:
		min_y = roundi(center.y / grid_unit)
		max_y = min_y
	if min_z > max_z:
		min_z = roundi(center.z / grid_unit)
		max_z = min_z
	return {
		"min_x": min_x,
		"max_x": max_x,
		"min_y": min_y,
		"max_y": max_y,
		"min_z": min_z,
		"max_z": max_z
	}

static func _module_face_cells(bounds: Dictionary) -> Array[Array]:
	var min_x := int(bounds.get("min_x", 0))
	var max_x := int(bounds.get("max_x", 0))
	var min_y := int(bounds.get("min_y", 0))
	var max_y := int(bounds.get("max_y", 0))
	var min_z := int(bounds.get("min_z", 0))
	var max_z := int(bounds.get("max_z", 0))
	var faces: Array[Array] = []
	for x_edge in [min_x - 1, max_x + 1]:
		var strip: Array = []
		for y in range(min_y, max_y + 1):
			for z in range(min_z, max_z + 1):
				strip.append(Vector3i(x_edge, y, z))
		faces.append(strip)
	for y_edge in [min_y - 1, max_y + 1]:
		var strip: Array = []
		for x in range(min_x, max_x + 1):
			for z in range(min_z, max_z + 1):
				strip.append(Vector3i(x, y_edge, z))
		faces.append(strip)
	for z_edge in [min_z - 1, max_z + 1]:
		var strip: Array = []
		for x in range(min_x, max_x + 1):
			for y in range(min_y, max_y + 1):
				strip.append(Vector3i(x, y, z_edge))
		faces.append(strip)
	return faces

static func _point_inside_module(point: Vector3, module: Dictionary, margin: float) -> bool:
	var center: Vector3 = module.get("center", Vector3.ZERO)
	var basis = module.get("basis", Basis.IDENTITY)
	var sizes = module.get("dimensions", module.get("sizes", Vector3.ONE))
	if not (basis is Basis) or not (sizes is Vector3):
		return false
	var local := (basis as Basis).inverse() * (point - center)
	var half := (sizes as Vector3) * 0.5 + Vector3.ONE * margin
	return absf(local.x) <= half.x + EPSILON and absf(local.y) <= half.y + EPSILON and absf(local.z) <= half.z + EPSILON

static func _cell_points(cells: Array[Vector3i], grid_unit: float) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for cell in cells:
		points.append(Vector3(cell) * grid_unit)
	return points

static func _path_points(raw_path) -> Array[Vector3]:
	var points: Array[Vector3] = []
	if raw_path is Array:
		for raw_point in raw_path:
			points.append(SkeletonGraphScript.array_to_vector(raw_point))
	return points

static func _path_midpoint(raw_path) -> Vector3:
	var points := _path_points(raw_path)
	if points.is_empty():
		return Vector3.ZERO
	return points[points.size() / 2]

static func _cell_less(first: Vector3i, second: Vector3i) -> bool:
	if first.x != second.x:
		return first.x < second.x
	if first.y != second.y:
		return first.y < second.y
	return first.z < second.z

static func _text_array_contains(raw_values, needle: String) -> bool:
	if needle.is_empty() or not (raw_values is Array):
		return false
	for raw_value in raw_values:
		if str(raw_value) == needle:
			return true
	return false
