class_name ResourceNetwork
extends RefCounted

const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const EPSILON := 0.000001

static var last_error := ""

static func analyze(source, components: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var modules := ModuleMountSystemScript.resolve_modules(source, component_map, data)
	var grid_unit := maxf(float(data.get("grid_unit", 0.0)), 0.0001)
	var cells := _build_structure_cells(source, modules, data, grid_unit)
	var module_map: Dictionary = {}
	for module in modules:
		module_map[str(module.get("id", ""))] = module
	var ports: Array[Dictionary] = []
	var ports_by_key: Dictionary = {}
	for module in modules:
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)) or not bool(module.get("port_valid", false)):
			continue
		var module_id := str(module.get("id", ""))
		var component: Dictionary = module.get("component", {})
		var category := str(component.get("category", ""))
		for raw_port in component.get("ports", []):
			if not (raw_port is Dictionary):
				continue
			var port: Dictionary = raw_port
			var port_id := str(port.get("id", ""))
			var port_type := str(port.get("type", ""))
			var resource_type := _resource_type_for_port(port_type, data)
			if resource_type.is_empty():
				continue
			var resolved_port := ModuleMountSystemScript.module_port_world(module, port)
			var record := {
				"key": "%s|%s" % [module_id, port_id],
				"module_id": module_id,
				"module_name": str(component.get("name", module_id)),
				"category": category,
				"port_id": port_id,
				"type": port_type,
				"resource_type": resource_type,
				"direction": "out" if port_type.ends_with("_out") else "in",
				"capacity": float(port.get("capacity", 0.0)),
				"position": resolved_port.get("position", Vector3.ZERO),
				"normal": resolved_port.get("normal", Vector3.UP)
			}
			ports.append(record)
			ports_by_key[record["key"]] = record
	ports.sort_custom(func(first, second):
		var first_key := "%s|%s" % [str(first.get("module_id", "")), str(first.get("port_id", ""))]
		var second_key := "%s|%s" % [str(second.get("module_id", "")), str(second.get("port_id", ""))]
		return first_key < second_key
	)

	var adjacency_tolerance := float(data.get("routing", {}).get("adjacency_tolerance", 0.0))
	var adjacent_connections := _adjacent_connections(ports, adjacency_tolerance, data)
	var active_links: Array[Dictionary] = []
	var blocked_links: Array[Dictionary] = []
	for raw_link in _extract(source, "links"):
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = (raw_link as Dictionary).duplicate(true)
		var validation := _validate_link(link, ports_by_key, cells, grid_unit, data)
		if bool(validation.get("active", false)):
			active_links.append(link)
		else:
			link["block_reason"] = str(validation.get("reason", "invalid endpoint"))
			blocked_links.append(link)
	active_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	blocked_links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))

	var port_graph: Dictionary = {}
	for record in ports:
		port_graph[str(record.get("key", ""))] = []
	for connection in adjacent_connections:
		_connect_port_keys(port_graph, str(connection.get("from_key", "")), str(connection.get("to_key", "")))
	for link in active_links:
		var from_key := "%s|%s" % [str(link.get("from_part", "")), str(link.get("from_port", ""))]
		var to_key := "%s|%s" % [str(link.get("to_part", "")), str(link.get("to_port", ""))]
		_connect_port_keys(port_graph, from_key, to_key)
	for module in modules:
		if not bool(module.get("conduit_capable", false)):
			continue
		var module_id := str(module.get("id", ""))
		for resource_type in ["power", "fuel"]:
			var in_key := ""
			var out_key := ""
			for record in ports:
				if str(record.get("module_id", "")) != module_id or str(record.get("resource_type", "")) != resource_type:
					continue
				if str(record.get("direction", "")) == "in":
					in_key = str(record.get("key", ""))
				elif str(record.get("direction", "")) == "out":
					out_key = str(record.get("key", ""))
			if not in_key.is_empty() and not out_key.is_empty():
				_connect_port_keys(port_graph, in_key, out_key)
	for key in port_graph.keys():
		(port_graph[key] as Array).sort()

	var reachable_by_supplier: Dictionary = {}
	var consumers_by_key: Dictionary = {}
	var suppliers_by_key: Dictionary = {}
	for record in ports:
		match str(record.get("direction", "")):
			"in":
				consumers_by_key[str(record.get("key", ""))] = record
			"out":
				suppliers_by_key[str(record.get("key", ""))] = record
	for supply_key in suppliers_by_key.keys():
		var supply: Dictionary = suppliers_by_key[supply_key]
		var resource_type := str(supply.get("resource_type", ""))
		var visited: Dictionary = {supply_key: true}
		var queue: Array[String] = [str(supply_key)]
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			for neighbor in port_graph.get(current, []):
				var next_key := str(neighbor)
				if visited.has(next_key):
					continue
				var next_record: Dictionary = ports_by_key.get(next_key, {})
				if str(next_record.get("resource_type", "")) != resource_type:
					continue
				visited[next_key] = true
				queue.append(next_key)
		reachable_by_supplier[str(supply_key)] = visited

	var unconnected_consumers: Array[Dictionary] = []
	var connected_consumer_keys: Dictionary = {}
	var connected_supplier_keys: Dictionary = {}
	var connected_supplier_modules: Dictionary = {}
	for consumer_key in consumers_by_key.keys():
		var consumer: Dictionary = consumers_by_key[consumer_key]
		var resource_type := str(consumer.get("resource_type", ""))
		var supplier_keys: Array[String] = []
		for supply_key in suppliers_by_key.keys():
			var supply: Dictionary = suppliers_by_key[supply_key]
			if str(supply.get("resource_type", "")) != resource_type:
				continue
			var reachable: Dictionary = reachable_by_supplier.get(supply_key, {})
			if bool(reachable.get(consumer_key, false)):
				supplier_keys.append(str(supply_key))
				connected_supplier_keys[str(supply_key)] = true
				connected_supplier_modules[str(supply.get("module_id", ""))] = true
		if supplier_keys.is_empty():
			var missing := consumer.duplicate(true)
			missing["required_type"] = "power_out" if resource_type == "power" else "fuel_out"
			missing["target_label"] = "a reactor" if resource_type == "power" else "a fuel tank"
			unconnected_consumers.append(missing)
		else:
			connected_consumer_keys[str(consumer_key)] = true

	var unconnected_consumer_modules: Dictionary = {}
	for consumer in unconnected_consumers:
		unconnected_consumer_modules["%s|%s" % [str(consumer.get("module_id", "")), str(consumer.get("resource_type", ""))]] = consumer
	var unloaded_suppliers: Array[Dictionary] = []
	for supply_key in suppliers_by_key.keys():
		if bool(connected_supplier_keys.get(supply_key, false)):
			continue
		var supply: Dictionary = (suppliers_by_key[supply_key] as Dictionary).duplicate(true)
		if bool(connected_supplier_modules.get(str(supply.get("module_id", "")), false)):
			continue
		unloaded_suppliers.append(supply)

	var consumer_warnings: Array[String] = []
	var sorted_unconnected: Array = unconnected_consumer_modules.values()
	sorted_unconnected.sort_custom(func(first, second):
		var first_key := "%s|%s|%s" % [str(first.get("module_id", "")), str(first.get("resource_type", "")), str(first.get("port_id", ""))]
		var second_key := "%s|%s|%s" % [str(second.get("module_id", "")), str(second.get("resource_type", "")), str(second.get("port_id", ""))]
		return first_key < second_key
	)
	for raw_consumer in sorted_unconnected:
		var consumer: Dictionary = raw_consumer
		consumer_warnings.append("%s (%s) has no %s connection — no route to %s." % [
			str(consumer.get("module_name", "Module")),
			str(consumer.get("module_id", "")),
			str(consumer.get("resource_type", "resource")),
			str(consumer.get("target_label", "supplier"))
		])

	var supplier_warnings: Array[String] = []
	var seen_supplier_modules: Dictionary = {}
	for supplier in unloaded_suppliers:
		var warning_key := "%s|%s" % [str(supplier.get("module_id", "")), str(supplier.get("resource_type", ""))]
		if seen_supplier_modules.has(warning_key):
			continue
		seen_supplier_modules[warning_key] = true
		supplier_warnings.append("Supply %s (%s) has no connected %s consumers." % [
			str(supplier.get("module_name", "Module")),
			str(supplier.get("module_id", "")),
			str(supplier.get("resource_type", "resource"))
		])

	var blocked_link_warnings: Array[String] = []
	for link in blocked_links:
		blocked_link_warnings.append("%s link %s (%s to %s) is blocked: %s." % [
			str(link.get("resource_type", "Resource")).capitalize(),
			str(link.get("id", "")),
			str(link.get("from_part", "")),
			str(link.get("to_part", "")),
			str(link.get("block_reason", "no route"))
		])

	var link_mass := 0.0
	var link_cost := 0.0
	var mass_per_metre := float(data.get("routing", {}).get("conduit_mass_per_metre", 0.0))
	var cost_per_metre := float(data.get("routing", {}).get("conduit_cost_per_metre", 0.0))
	for raw_link in _extract(source, "links"):
		if raw_link is Dictionary:
			var length := _path_length(raw_link.get("path", []))
			link_mass += length * mass_per_metre
			link_cost += length * cost_per_metre

	var total_fuel_capacity := 0.0
	for module in modules:
		if str(module.get("category", "")) != "fuel_tank" or not bool(module.get("component_valid", false)):
			continue
		var component: Dictionary = module.get("component", {})
		var capacity := float(component.get("fuel_capacity", 0.0))
		module["fuel_capacity"] = capacity
		total_fuel_capacity += capacity

	var engines: Array[Dictionary] = []
	for module in modules:
		if str(module.get("category", "")) == "engine" and bool(module.get("component_valid", false)):
			engines.append(module)
	var connected_engines := 0
	var connected_fuel_tanks: Dictionary = {}
	for engine in engines:
		var engine_id := str(engine.get("id", ""))
		var fuel_port_key := ""
		for record in ports:
			if str(record.get("module_id", "")) == engine_id and str(record.get("resource_type", "")) == "fuel" and str(record.get("direction", "")) == "in":
				fuel_port_key = str(record.get("key", ""))
				break
		if fuel_port_key.is_empty():
			continue
		var visited: Dictionary = {fuel_port_key: true}
		var queue: Array[String] = [fuel_port_key]
		var head := 0
		var engine_connected := false
		while head < queue.size():
			var current := queue[head]
			head += 1
			var current_record: Dictionary = ports_by_key.get(current, {})
			var current_module: Dictionary = module_map.get(str(current_record.get("module_id", "")), {})
			if str(current_module.get("category", "")) == "fuel_tank" and str(current_record.get("direction", "")) == "out":
				engine_connected = true
				connected_fuel_tanks[str(current_module.get("id", ""))] = true
			for neighbor in port_graph.get(current, []):
				var next_key := str(neighbor)
				if visited.has(next_key):
					continue
				var next_record: Dictionary = ports_by_key.get(next_key, {})
				if str(next_record.get("resource_type", "")) != "fuel":
					continue
				visited[next_key] = true
				queue.append(next_key)
		if engine_connected:
			connected_engines += 1

	var usable_fuel := 0.0
	for raw_module in modules:
		var module: Dictionary = raw_module
		if str(module.get("category", "")) != "fuel_tank" or not bool(module.get("component_valid", false)):
			continue
		if connected_fuel_tanks.has(str(module.get("id", ""))):
			usable_fuel += float(module.get("fuel_capacity", 0.0))

	var weighted_isp := 0.0
	var thrust_weight := 0.0
	for engine in engines:
		var component: Dictionary = engine.get("component", {})
		var thrust := maxf(float(component.get("thrust", 0.0)), 0.0)
		thrust_weight += thrust
		weighted_isp += thrust * float(component.get("isp", 0.0))
	if thrust_weight > EPSILON:
		weighted_isp /= thrust_weight

	var fuel_connected := not engines.is_empty() and connected_engines == engines.size() and usable_fuel > 0.0
	var all_warnings: Array[String] = []
	if not engines.is_empty() and total_fuel_capacity <= 0.0:
		all_warnings.append("No fuel tanks installed — engines have no usable fuel for delta-v.")
	all_warnings.append_array(consumer_warnings)
	all_warnings.append_array(supplier_warnings)
	all_warnings.append_array(blocked_link_warnings)

	var power_consumer_count := 0
	var powered_consumer_count := 0
	for record in ports:
		if str(record.get("resource_type", "")) != "power" or str(record.get("direction", "")) != "in":
			continue
		power_consumer_count += 1
		if connected_consumer_keys.has(str(record.get("key", ""))):
			powered_consumer_count += 1

	return {
		"modules": modules,
		"ports": ports,
		"cells": cells,
		"grid_unit": grid_unit,
		"adjacent_connections": adjacent_connections,
		"active_links": active_links,
		"blocked_links": blocked_links,
		"unconnected_consumers": sorted_unconnected,
		"unloaded_suppliers": unloaded_suppliers,
		"consumer_warnings": consumer_warnings,
		"supplier_warnings": supplier_warnings,
		"blocked_link_warnings": blocked_link_warnings,
		"warnings": all_warnings,
		"link_mass": link_mass,
		"link_cost": link_cost,
		"power_consumer_count": power_consumer_count,
		"powered_consumer_count": powered_consumer_count,
		"total_fuel_capacity": total_fuel_capacity,
		"fuel_capacity": total_fuel_capacity,
		"usable_fuel": usable_fuel,
		"fuel_connected": fuel_connected,
		"engine_count": engines.size(),
		"connected_engine_count": connected_engines,
		"weighted_isp": weighted_isp
	}

## Pure live-network evaluation shared by the shipyard, fleet summaries, and
## battle. Rebuilds adjacency from current module ports and validates every link
## against the current structure cells; never reuses design-time pairs.
static func evaluate_live(
		source,
		links = null,
		components: Dictionary = {},
		config: Dictionary = {},
		runtime_fuel: Dictionary = {},
		runtime_blocked_links: Dictionary = {}
	) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var modules := ModuleMountSystemScript.resolve_modules(source, component_map, data)
	modules.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	var grid_unit := maxf(float(data.get("grid_unit", 0.0)), 0.0001)
	var cells := _build_structure_cells(source, modules, data, grid_unit)
	var ports: Array[Dictionary] = []
	var ports_by_key: Dictionary = {}
	for module in modules:
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)) or not bool(module.get("port_valid", false)):
			continue
		var module_id := str(module.get("id", ""))
		var component: Dictionary = module.get("component", {})
		var category := str(component.get("category", ""))
		for raw_port in component.get("ports", []):
			if not (raw_port is Dictionary):
				continue
			var port: Dictionary = raw_port
			var port_id := str(port.get("id", ""))
			var port_type := str(port.get("type", ""))
			var resource_type := _resource_type_for_port(port_type, data)
			if resource_type.is_empty():
				continue
			var resolved_port := ModuleMountSystemScript.module_port_world(module, port)
			var record := {
				"key": "%s|%s" % [module_id, port_id],
				"module_id": module_id,
				"module_name": str(component.get("name", module_id)),
				"category": category,
				"port_id": port_id,
				"type": port_type,
				"resource_type": resource_type,
				"direction": "out" if port_type.ends_with("_out") else "in",
				"capacity": float(port.get("capacity", 0.0)),
				"position": resolved_port.get("position", Vector3.ZERO),
				"normal": resolved_port.get("normal", Vector3.UP)
			}
			ports.append(record)
			ports_by_key[record["key"]] = record
	ports.sort_custom(func(first, second): return str(first.get("key", "")) < str(second.get("key", "")))

	var adjacency_tolerance := float(data.get("routing", {}).get("adjacency_tolerance", 0.0))
	var adjacent_connections := _adjacent_connections(ports, adjacency_tolerance, data)
	var raw_links: Array = []
	if links == null:
		raw_links = _extract(source, "links")
	elif links is Array:
		raw_links = links
	var link_records: Array[Dictionary] = []
	for raw_link in raw_links:
		if raw_link is Dictionary:
			link_records.append((raw_link as Dictionary).duplicate(true))
	link_records.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))

	var link_states: Dictionary = {}
	var active_links: Array[Dictionary] = []
	for link in link_records:
		var link_id := str(link.get("id", ""))
		if link_id.is_empty():
			continue
		var from_key := "%s|%s" % [str(link.get("from_part", "")), str(link.get("from_port", ""))]
		var to_key := "%s|%s" % [str(link.get("to_part", "")), str(link.get("to_port", ""))]
		if not ports_by_key.has(from_key) or not ports_by_key.has(to_key):
			link_states[link_id] = "orphaned"
			continue
		if runtime_blocked_links.has(link_id):
			link_states[link_id] = "blocked"
			continue
		var validation := _validate_link(link, ports_by_key, cells, grid_unit, data)
		if bool(validation.get("active", false)):
			link_states[link_id] = "active"
			active_links.append(link)
		else:
			link_states[link_id] = "blocked"

	var port_graph: Dictionary = {}
	for record in ports:
		port_graph[str(record.get("key", ""))] = []
	for connection in adjacent_connections:
		_connect_port_keys(port_graph, str(connection.get("from_key", "")), str(connection.get("to_key", "")))
	for link in active_links:
		var from_key := "%s|%s" % [str(link.get("from_part", "")), str(link.get("from_port", ""))]
		var to_key := "%s|%s" % [str(link.get("to_part", "")), str(link.get("to_port", ""))]
		_connect_port_keys(port_graph, from_key, to_key)
	for module in modules:
		if not bool(module.get("conduit_capable", false)):
			continue
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)) or not bool(module.get("port_valid", false)):
			continue
		var module_id := str(module.get("id", ""))
		for resource_type in ["power", "fuel"]:
			var in_key := ""
			var out_key := ""
			for record in ports:
				if str(record.get("module_id", "")) != module_id or str(record.get("resource_type", "")) != resource_type:
					continue
				if str(record.get("direction", "")) == "in":
					in_key = str(record.get("key", ""))
				elif str(record.get("direction", "")) == "out":
					out_key = str(record.get("key", ""))
			if not in_key.is_empty() and not out_key.is_empty():
				_connect_port_keys(port_graph, in_key, out_key)
	for key in port_graph.keys():
		(port_graph[key] as Array).sort()

	var suppliers_by_resource: Dictionary = {}
	var consumers_by_resource: Dictionary = {}
	for record in ports:
		var resource_type := str(record.get("resource_type", ""))
		if str(record.get("direction", "")) == "out":
			if not suppliers_by_resource.has(resource_type):
				suppliers_by_resource[resource_type] = []
			(suppliers_by_resource[resource_type] as Array).append(record)
		elif str(record.get("direction", "")) == "in":
			if not consumers_by_resource.has(resource_type):
				consumers_by_resource[resource_type] = []
			(consumers_by_resource[resource_type] as Array).append(record)

	var supplies: Dictionary = {}
	var consumer_reachable: Dictionary = {}
	for resource_type in ["fuel", "power"]:
		var supply_module_ids: Array[String] = []
		var supplier_ports: Array = suppliers_by_resource.get(resource_type, [])
		for raw_supply in supplier_ports:
			var supply: Dictionary = raw_supply
			var supply_key := str(supply.get("key", ""))
			var module_id := str(supply.get("module_id", ""))
			if resource_type == "fuel" and not runtime_fuel.is_empty() and runtime_fuel.has(module_id):
				if float(runtime_fuel.get(module_id, 0.0)) <= EPSILON:
					continue
			var visited: Dictionary = {supply_key: true}
			var queue: Array[String] = [supply_key]
			var head := 0
			while head < queue.size():
				var current := queue[head]
				head += 1
				for neighbor in port_graph.get(current, []):
					var next_key := str(neighbor)
					if visited.has(next_key):
						continue
					var next_record: Dictionary = ports_by_key.get(next_key, {})
					if str(next_record.get("resource_type", "")) != resource_type:
						continue
					visited[next_key] = true
					queue.append(next_key)
			var reached_consumer := false
			for raw_consumer in consumers_by_resource.get(resource_type, []):
				var consumer_key := str((raw_consumer as Dictionary).get("key", ""))
				if bool(visited.get(consumer_key, false)):
					consumer_reachable[consumer_key] = true
					reached_consumer = true
			if reached_consumer and not module_id.is_empty() and not supply_module_ids.has(module_id):
				supply_module_ids.append(module_id)
		supply_module_ids.sort()
		supplies[resource_type] = supply_module_ids

	var module_states: Dictionary = {}
	for module in modules:
		var module_id := str(module.get("id", ""))
		if module_id.is_empty():
			continue
		var valid := bool(module.get("component_valid", false)) and bool(module.get("host_valid", false)) and bool(module.get("port_valid", false))
		var has_power_in := false
		var has_fuel_in := false
		var power_ok := false
		var fuel_ok := false
		for record in ports:
			if str(record.get("module_id", "")) != module_id or str(record.get("direction", "")) != "in":
				continue
			var resource_type := str(record.get("resource_type", ""))
			var reachable := bool(consumer_reachable.get(str(record.get("key", "")), false))
			if resource_type == "power":
				has_power_in = true
				power_ok = power_ok or reachable
			elif resource_type == "fuel":
				has_fuel_in = true
				fuel_ok = fuel_ok or reachable
		var power_state := true if not has_power_in else power_ok
		var fuel_state = null if not has_fuel_in else fuel_ok
		var online := valid and power_state and (fuel_state == null or bool(fuel_state))
		if not valid:
			power_state = false
		module_states[module_id] = {
			"power": power_state,
			"fuel": fuel_state,
			"online": online
		}

	return {
		"module_states": module_states,
		"link_states": link_states,
		"supplies": supplies
	}

## Deterministic grid cell samples along a link path, shared by link geometry
## queries and the link validator's structural channel rules.
static func link_path_cells(link: Dictionary, config: Dictionary = {}) -> Array[Vector3i]:
	var data := MaterialLibrary.load_config(config)
	var grid_unit := maxf(float(data.get("grid_unit", 0.0)), 0.0001)
	var path: Array = link.get("path", []) if link.get("path", []) is Array else []
	var cells: Array[Vector3i] = []
	if path.size() < 2:
		return cells
	var seen: Dictionary = {}
	for index in range(path.size() - 1):
		var first := SkeletonGraphScript.array_to_vector(path[index])
		var second := SkeletonGraphScript.array_to_vector(path[index + 1])
		var distance := first.distance_to(second)
		var steps := maxi(1, ceili(distance / maxf(grid_unit * 0.5, 0.001)))
		for step in range(steps + 1):
			var sample := first.lerp(second, float(step) / float(steps))
			var cell := _cell_for_point(sample, grid_unit)
			if not seen.has(cell):
				seen[cell] = true
				cells.append(cell)
	return cells

## Returns true only when a destroyed panel's channel cells intersect at least
## one configured resource-link path, so panel destruction does not trigger a
## live-network evaluation unless a conduit actually ran across that panel.
static func panel_carries_link_path(source, panel_id: String, links = null, components: Dictionary = {}, config: Dictionary = {}) -> bool:
	var data := MaterialLibrary.load_config(config)
	var grid_unit := maxf(float(data.get("grid_unit", 0.0)), 0.0001)
	var panel_record: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary and str((raw_panel as Dictionary).get("id", "")) == panel_id:
			panel_record = raw_panel
			break
	if panel_record.is_empty():
		return false
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var edge: Dictionary = edges.get(str(panel_record.get("edge", "")), {})
	var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
	var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
	if first.is_empty() or second.is_empty():
		return false
	var a := SkeletonGraphScript.array_to_vector(first.get("pos", []))
	var b := SkeletonGraphScript.array_to_vector(second.get("pos", []))
	var edge_vector := b - a
	var length := edge_vector.length()
	if length <= EPSILON:
		return false
	var edge_direction := edge_vector / length
	var normal := SkeletonGraphScript.face_normal(SkeletonGraphScript.canonical_face_name(str(panel_record.get("face", "+z"))))
	if normal.length_squared() <= EPSILON:
		return false
	var width_axis := normal.cross(edge_direction)
	if width_axis.length_squared() <= EPSILON:
		return false
	width_axis = width_axis.normalized()
	var panel_config: Dictionary = data.get("panel", {})
	var panel_span := maxf(float(panel_config.get("span", grid_unit)), grid_unit)
	var panel_offset := float(panel_config.get("offset", 0.0))
	var thickness := float(panel_record.get("thickness", 0.0))
	var surface_center := (a + b) * 0.5 + normal * (panel_offset + thickness * 0.5)
	var panel_cells: Dictionary = {}
	var length_steps := maxi(1, ceili(length / maxf(grid_unit * 0.5, 0.001)))
	var width_steps := maxi(1, ceili(panel_span / maxf(grid_unit * 0.5, 0.001)))
	var cell_half := Vector3.ONE * (grid_unit * 0.5)
	for length_step in range(length_steps + 1):
		var along_t := float(length_step) / float(length_steps)
		var along_offset := edge_direction * ((along_t - 0.5) * length)
		for width_step in range(width_steps + 1):
			var across_t := float(width_step) / float(width_steps)
			var across_offset := width_axis * ((across_t - 0.5) * panel_span)
			_paint_cells(panel_cells, surface_center + along_offset + across_offset, cell_half, grid_unit)
	if panel_cells.is_empty():
		return false
	var raw_links: Array = []
	if links == null:
		raw_links = _extract(source, "links")
	elif links is Array:
		raw_links = links
	for raw_link in raw_links:
		if not (raw_link is Dictionary):
			continue
		var path: Array = (raw_link as Dictionary).get("path", []) if (raw_link as Dictionary).get("path", []) is Array else []
		if path.size() < 2:
			continue
		for index in range(path.size() - 1):
			var first_point := SkeletonGraphScript.array_to_vector(path[index])
			var second_point := SkeletonGraphScript.array_to_vector(path[index + 1])
			var distance := first_point.distance_to(second_point)
			var steps := maxi(1, ceili(distance / maxf(grid_unit * 0.25, 0.001)))
			for step in range(steps + 1):
				var sample := first_point.lerp(second_point, float(step) / float(steps))
				if panel_cells.has(_cell_for_point(sample, grid_unit)):
					return true
	return false

static func compute_delta_v(dry_mass: float, usable_fuel: float, weighted_isp: float, config: Dictionary = {}) -> float:
	var data := MaterialLibrary.load_config(config)
	var g0 := float(data.get("fuel", {}).get("g0", 0.0))
	if dry_mass <= EPSILON or usable_fuel <= EPSILON or weighted_isp <= EPSILON or g0 <= EPSILON:
		return 0.0
	return weighted_isp * g0 * log((dry_mass + usable_fuel) / dry_mass)

static func route_between_ports(
		source,
		from_part: String,
		from_port: String,
		to_part: String,
		to_port: String,
		components: Dictionary = {},
		config: Dictionary = {}
	) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var grid_unit := maxf(float(data.get("grid_unit", 0.0)), 0.0001)
	var modules := ModuleMountSystemScript.resolve_modules(source, component_map, data)
	var cells := _build_structure_cells(source, modules, data, grid_unit)
	var from_record := _resource_port_record(modules, from_part, from_port, data)
	var to_record := _resource_port_record(modules, to_part, to_port, data)
	if from_record.is_empty() or to_record.is_empty():
		return {"ok": false, "error": "Both endpoints must name existing resource ports.", "path": [], "length": 0.0, "mass": 0.0, "cost": 0.0}
	if str(from_record.get("resource_type", "")) != str(to_record.get("resource_type", "")):
		return {"ok": false, "error": "Resource ports do not carry the same resource type.", "path": [], "length": 0.0, "mass": 0.0, "cost": 0.0}
	if not _ports_compatible(from_record, to_record, data):
		return {"ok": false, "error": "Port types are not compatible.", "path": [], "length": 0.0, "mass": 0.0, "cost": 0.0}
	var obstacle_map := module_obstacle_cells(modules, data, grid_unit)
	var extra_blocked := opposite_resource_cells(_extract(source, "links"), str(from_record.get("resource_type", "")), data)
	return _route_records(from_record, to_record, cells, grid_unit, data, obstacle_map, [from_part, to_part], extra_blocked)

## Auto-routes missing resource links.
##
## `forbidden_cells` are routing cells a new route may never cross (used by
## damage control for branches the crew has deliberately isolated). `skip_consumers`
## suppresses routing for specific "<module_id>|<resource_type>" consumers whose
## loss was caused by an intentional isolation, so an automatic route can never
## undo a crew decision.
static func auto_route_missing(
		source,
		components: Dictionary = {},
		config: Dictionary = {},
		forbidden_cells: Dictionary = {},
		skip_consumers: Dictionary = {}
	) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var graph := _graph_from_source(source, data)
	if graph == null:
		return []
	var network := analyze(graph, component_map, data)
	var ports_by_key: Dictionary = {}
	for raw_port in network.get("ports", []):
		if raw_port is Dictionary:
			ports_by_key[str((raw_port as Dictionary).get("key", ""))] = raw_port
	var adjacent_port_keys: Dictionary = {}
	for raw_connection in network.get("adjacent_connections", []):
		if not (raw_connection is Dictionary):
			continue
		var connection: Dictionary = raw_connection
		adjacent_port_keys[str(connection.get("from_key", ""))] = true
		adjacent_port_keys[str(connection.get("to_key", ""))] = true
	var blocked_link_ids: Dictionary = {}
	for raw_blocked in network.get("blocked_links", []):
		if raw_blocked is Dictionary:
			blocked_link_ids[str((raw_blocked as Dictionary).get("id", ""))] = true
	var stale_kept_links: Array[Dictionary] = []
	var removed_stale := false
	for raw_link in graph.links:
		var link: Dictionary = raw_link
		if bool(link.get("manual", false)):
			stale_kept_links.append(link)
			continue
		if blocked_link_ids.has(str(link.get("id", ""))):
			stale_kept_links.append(link)
			continue
		var from_key := "%s|%s" % [str(link.get("from_part", "")), str(link.get("from_port", ""))]
		var to_key := "%s|%s" % [str(link.get("to_part", "")), str(link.get("to_port", ""))]
		var from_direction := str((ports_by_key.get(from_key, {}) as Dictionary).get("direction", ""))
		var to_direction := str((ports_by_key.get(to_key, {}) as Dictionary).get("direction", ""))
		var consumer_key := from_key if from_direction == "in" else (to_key if to_direction == "in" else "")
		if not consumer_key.is_empty() and bool(adjacent_port_keys.get(consumer_key, false)):
			removed_stale = true
			continue
		stale_kept_links.append(link)
	if removed_stale:
		graph.links = stale_kept_links
		network = analyze(graph, component_map, data)
	var consumers: Array = network.get("unconnected_consumers", []).duplicate()
	consumers.sort_custom(func(first, second):
		var first_key := "%s|%s|%s" % [str(first.get("module_id", "")), str(first.get("resource_type", "")), str(first.get("port_id", ""))]
		var second_key := "%s|%s|%s" % [str(second.get("module_id", "")), str(second.get("resource_type", "")), str(second.get("port_id", ""))]
		return first_key < second_key
	)
	var created: Array[Dictionary] = []
	var max_length := float(data.get("routing", {}).get("auto_route_max_length", 0.0))
	var obstacle_map := module_obstacle_cells(network.get("modules", []), data, float(network.get("grid_unit", 0.0)))
	var resource_cells := {"power": {}, "fuel": {}}
	for raw_active in network.get("active_links", []):
		if not (raw_active is Dictionary):
			continue
		var active_link: Dictionary = raw_active
		var active_type := str(active_link.get("resource_type", ""))
		if not resource_cells.has(active_type):
			continue
		var active_cells: Dictionary = resource_cells[active_type]
		for cell in link_path_cells(active_link, data):
			active_cells[cell] = true
	for raw_consumer in consumers:
		var consumer: Dictionary = raw_consumer
		var consumer_part := str(consumer.get("module_id", ""))
		var resource_type := str(consumer.get("resource_type", ""))
		if bool(skip_consumers.get("%s|%s" % [consumer_part, resource_type], false)):
			continue
		var has_manual_override := false
		for raw_link in graph.links:
			var link: Dictionary = raw_link
			if not bool(link.get("manual", false)) or str(link.get("resource_type", "")) != resource_type:
				continue
			if str(link.get("from_part", "")) == consumer_part or str(link.get("to_part", "")) == consumer_part:
				has_manual_override = true
				break
		if has_manual_override:
			continue
		var suppliers: Array[Dictionary] = []
		for raw_supplier in network.get("ports", []):
			var supplier: Dictionary = raw_supplier
			if str(supplier.get("direction", "")) != "out" or str(supplier.get("resource_type", "")) != str(consumer.get("resource_type", "")):
				continue
			if str(supplier.get("module_id", "")) == str(consumer.get("module_id", "")) or not _ports_compatible(consumer, supplier, data):
				continue
			suppliers.append(supplier)
		suppliers.sort_custom(func(first, second):
			return "%s|%s" % [str(first.get("module_id", "")), str(first.get("port_id", ""))] < "%s|%s" % [str(second.get("module_id", "")), str(second.get("port_id", ""))]
		)
		var best_route: Dictionary = {}
		var best_supplier: Dictionary = {}
		var opposite_type := "fuel" if resource_type == "power" else "power"
		var opposite_cells: Dictionary = resource_cells.get(opposite_type, {})
		for supplier in suppliers:
			var route := _route_records(consumer, supplier, network.get("cells", {}), float(network.get("grid_unit", 0.0)), data, obstacle_map, [consumer_part, str(supplier.get("module_id", ""))], opposite_cells, forbidden_cells)
			if not bool(route.get("ok", false)) or float(route.get("length", INF)) > max_length + EPSILON:
				continue
			if best_route.is_empty() or float(route.get("length", INF)) < float(best_route.get("length", INF)) - EPSILON:
				best_route = route
				best_supplier = supplier
			elif absf(float(route.get("length", INF)) - float(best_route.get("length", INF))) <= EPSILON \
					and "%s|%s" % [str(supplier.get("module_id", "")), str(supplier.get("port_id", ""))] \
					< "%s|%s" % [str(best_supplier.get("module_id", "")), str(best_supplier.get("port_id", ""))]:
				best_route = route
				best_supplier = supplier
		if best_route.is_empty():
			continue
		var kept_links: Array[Dictionary] = []
		for raw_link in graph.links:
			var existing: Dictionary = raw_link
			var same_consumer := str(existing.get("from_part", "")) == consumer_part or str(existing.get("to_part", "")) == consumer_part
			if same_consumer and str(existing.get("resource_type", "")) == resource_type and not bool(existing.get("manual", false)):
				continue
			kept_links.append(existing)
		graph.links = kept_links
		var link := graph.add_link(
			consumer_part,
			str(consumer.get("port_id", "")),
			str(best_supplier.get("module_id", "")),
			str(best_supplier.get("port_id", "")),
			resource_type,
			best_route.get("path", []),
			false
		)
		if not link.is_empty():
			created.append(link)
			if resource_cells.has(resource_type):
				var created_cells: Dictionary = resource_cells[resource_type]
				for cell in link_path_cells(link, data):
					created_cells[cell] = true
	if not created.is_empty() or removed_stale:
		_write_graph_to_source(source, graph, data)
	return created

static func create_manual_link(
		source,
		from_part: String,
		from_port: String,
		to_part: String,
		to_port: String,
		components: Dictionary = {},
		config: Dictionary = {}
	) -> Dictionary:
	last_error = ""
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var graph := _graph_from_source(source, data)
	if graph == null:
		last_error = "The blueprint could not be read."
		return {}
	var route := route_between_ports(graph, from_part, from_port, to_part, to_port, component_map, data)
	if not bool(route.get("ok", false)):
		last_error = str(route.get("error", "No route could be found between the selected ports."))
		return {}
	var modules := ModuleMountSystemScript.resolve_modules(graph, component_map, data)
	var from_record := _resource_port_record(modules, from_part, from_port, data)
	var to_record := _resource_port_record(modules, to_part, to_port, data)
	var from_direction := str(from_record.get("direction", ""))
	var to_direction := str(to_record.get("direction", ""))
	if from_direction == to_direction or from_part == to_part:
		last_error = "A resource link must join a supplier port to a consumer port."
		return {}
	var consumer_part := from_part if str(from_record.get("direction", "")) == "in" else to_part
	var resource_type := str(from_record.get("resource_type", ""))
	var kept: Array[Dictionary] = []
	for raw_link in graph.links:
		var link: Dictionary = raw_link
		var same_consumer := str(link.get("from_part", "")) == consumer_part or str(link.get("to_part", "")) == consumer_part
		if same_consumer and str(link.get("resource_type", "")) == resource_type:
			continue
		if str(link.get("from_part", "")) == from_part and str(link.get("from_port", "")) == from_port \
				and str(link.get("to_part", "")) == to_part and str(link.get("to_port", "")) == to_port:
			continue
		kept.append(link)
	graph.links = kept
	var manual_link := graph.add_link(from_part, from_port, to_part, to_port, resource_type, route.get("path", []), true)
	if manual_link.is_empty():
		last_error = "The manual link could not be added."
		return {}
	_write_graph_to_source(source, graph, data)
	return manual_link

## Grid cells whose centers lie strictly inside non-conduit module footprints.
## Auto-routing treats these cells as obstacles so conduits route around
## modules whenever an alternate structural channel exists; endpoints are
## excluded per route because their own ports sit on the module shell.
static func module_obstacle_cells(modules: Array, data: Dictionary, grid_unit: float) -> Dictionary:
	var result: Dictionary = {}
	var margin := maxf(float(data.get("routing", {}).get("module_obstacle_margin", 0.0)), 0.0)
	var shrink := Vector3.ONE * 0.001
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)):
			continue
		if bool(module.get("conduit_capable", false)) or str(module.get("category", "")) == "conduit":
			continue
		var module_id := str(module.get("id", ""))
		if module_id.is_empty():
			continue
		var center: Vector3 = module.get("center", Vector3.ZERO)
		var half_extents: Vector3 = module.get("half_extents", Vector3.ZERO) + Vector3.ONE * margin - shrink
		if half_extents.x < 0.0 or half_extents.y < 0.0 or half_extents.z < 0.0:
			continue
		var cells: Dictionary = {}
		_paint_cells(cells, center, half_extents, grid_unit)
		if not cells.is_empty():
			result[module_id] = cells
	return result

static func _route_blocked_cells(obstacle_cells_by_module: Dictionary, exclude_module_ids: Array) -> Dictionary:
	var blocked: Dictionary = {}
	for raw_module_id in obstacle_cells_by_module.keys():
		var module_id := str(raw_module_id)
		if exclude_module_ids.has(module_id):
			continue
		var cells = obstacle_cells_by_module[raw_module_id]
		if not (cells is Dictionary):
			continue
		for cell in (cells as Dictionary).keys():
			blocked[cell] = true
	return blocked

static func _route_records(
		from_record: Dictionary,
		to_record: Dictionary,
		cells: Dictionary,
		grid_unit: float,
		data: Dictionary,
		obstacle_cells_by_module: Dictionary = {},
		exclude_module_ids: Array = [],
		extra_blocked_cells: Dictionary = {},
		forbidden_cells: Dictionary = {}
	) -> Dictionary:
	var module_blocked := _route_blocked_cells(obstacle_cells_by_module, exclude_module_ids)
	var combined: Dictionary = module_blocked.duplicate()
	for cell in extra_blocked_cells.keys():
		combined[cell] = true
	if not combined.is_empty():
		var clear_route := _route_records_with_blocked(from_record, to_record, cells, grid_unit, data, combined)
		if bool(clear_route.get("ok", false)) and not _route_crosses_forbidden(clear_route, forbidden_cells):
			clear_route["fallback_through_module"] = false
			clear_route["fallback_shared_channel"] = false
			return clear_route
	if not module_blocked.is_empty():
		var module_clear_route := _route_records_with_blocked(from_record, to_record, cells, grid_unit, data, module_blocked)
		if bool(module_clear_route.get("ok", false)) and not _route_crosses_forbidden(module_clear_route, forbidden_cells):
			module_clear_route["fallback_through_module"] = false
			module_clear_route["fallback_shared_channel"] = not extra_blocked_cells.is_empty()
			return module_clear_route
	var fallback_route := _route_records_with_blocked(from_record, to_record, cells, grid_unit, data, {})
	if bool(fallback_route.get("ok", false)) and not _route_crosses_forbidden(fallback_route, forbidden_cells):
		fallback_route["fallback_through_module"] = not module_blocked.is_empty()
		fallback_route["fallback_shared_channel"] = not extra_blocked_cells.is_empty()
		return fallback_route
	return {
		"ok": false,
		"error": "No route avoids the isolated branches." if not forbidden_cells.is_empty() else "No structural route connects the two ports.",
		"path": [],
		"length": 0.0,
		"mass": 0.0,
		"cost": 0.0,
		"resource_type": str(from_record.get("resource_type", ""))
	}

## True when a candidate route crosses a cell the crew has isolated.
static func _route_crosses_forbidden(route: Dictionary, forbidden_cells: Dictionary) -> bool:
	if forbidden_cells.is_empty():
		return false
	var route_cells: Array = route.get("cells", []) if route.get("cells", []) is Array else []
	for raw_cell in route_cells:
		if forbidden_cells.has(raw_cell):
			return true
	return false

## Cells already used by links of the opposite resource type, used as a soft
## obstacle so power and fuel conduits prefer separate raceway channels.
static func opposite_resource_cells(links: Array, resource_type: String, data: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for raw_link in links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var link_type := str(link.get("resource_type", ""))
		if link_type.is_empty() or link_type == resource_type:
			continue
		if link_type != "power" and link_type != "fuel":
			continue
		for cell in link_path_cells(link, data):
			result[cell] = true
	return result

static func _route_records_with_blocked(
		from_record: Dictionary,
		to_record: Dictionary,
		cells: Dictionary,
		grid_unit: float,
		data: Dictionary,
		blocked_cells: Dictionary
	) -> Dictionary:
	var start_position: Vector3 = from_record.get("position", Vector3.ZERO)
	var end_position: Vector3 = to_record.get("position", Vector3.ZERO)
	var search_radius := int(data.get("routing", {}).get("channel_search_radius_cells", 0))
	var start_cell_result := _nearest_channel_cell(start_position, cells, grid_unit, search_radius, blocked_cells)
	var end_cell_result := _nearest_channel_cell(end_position, cells, grid_unit, search_radius, blocked_cells)
	if not bool(start_cell_result.get("found", false)) or not bool(end_cell_result.get("found", false)):
		return {"ok": false, "error": "No conduit channel reaches one of the ports.", "path": [], "length": 0.0, "mass": 0.0, "cost": 0.0, "resource_type": str(from_record.get("resource_type", ""))}
	var cell_path := _find_cell_path(start_cell_result["cell"], end_cell_result["cell"], cells, grid_unit, data, blocked_cells)
	if cell_path.is_empty():
		return {"ok": false, "error": "No structural route connects the two ports.", "path": [], "length": 0.0, "mass": 0.0, "cost": 0.0, "resource_type": str(from_record.get("resource_type", ""))}
	var path: Array = [start_position]
	for cell in cell_path:
		var point := Vector3(cell) * grid_unit
		if point.distance_to(path[path.size() - 1]) > EPSILON:
			path.append(point)
	if end_position.distance_to(path[path.size() - 1]) > EPSILON:
		path.append(end_position)
	if path.size() < 2:
		path.append(end_position)
	var length := _path_length(path)
	var mass_per_metre := float(data.get("routing", {}).get("conduit_mass_per_metre", 0.0))
	var cost_per_metre := float(data.get("routing", {}).get("conduit_cost_per_metre", 0.0))
	return {
		"ok": true,
		"path": path,
		"length": length,
		"mass": length * mass_per_metre,
		"cost": length * cost_per_metre,
		"resource_type": str(from_record.get("resource_type", "")),
		"cells": cell_path
	}

static func _find_cell_path(start_cell: Vector3i, target_cell: Vector3i, cells: Dictionary, grid_unit: float, data: Dictionary, blocked_cells: Dictionary = {}) -> Array[Vector3i]:
	if blocked_cells.has(start_cell) or blocked_cells.has(target_cell):
		return []
	if start_cell == target_cell:
		return [start_cell]
	var neighbor_order: Array = data.get("routing", {}).get("neighbor_order", [])
	var open: Array[Dictionary] = []
	var g_score: Dictionary = {start_cell: 0.0}
	var came_from: Dictionary = {}
	_heap_push(open, {"cell": start_cell, "f": _cell_distance(start_cell, target_cell), "g": 0.0})
	var closed: Dictionary = {}
	while not open.is_empty():
		var current := _heap_pop(open)
		var current_cell: Vector3i = current.get("cell", Vector3i.ZERO)
		if closed.has(current_cell):
			continue
		closed[current_cell] = true
		if current_cell == target_cell:
			var reversed: Array[Vector3i] = [current_cell]
			var trace := current_cell
			while came_from.has(trace):
				trace = came_from[trace]
				reversed.append(trace)
			reversed.reverse()
			return reversed
		for raw_direction in neighbor_order:
			if not (raw_direction is Array) or (raw_direction as Array).size() < 3:
				continue
			var direction := Vector3i(int(raw_direction[0]), int(raw_direction[1]), int(raw_direction[2]))
			var neighbor := current_cell + direction
			if not cells.has(neighbor) or blocked_cells.has(neighbor) or closed.has(neighbor):
				continue
			var tentative := float(g_score.get(current_cell, INF)) + 1.0
			if tentative >= float(g_score.get(neighbor, INF)) - EPSILON:
				continue
			g_score[neighbor] = tentative
			came_from[neighbor] = current_cell
			_heap_push(open, {"cell": neighbor, "f": tentative + _cell_distance(neighbor, target_cell), "g": tentative})
	return []

static func _cell_distance(first: Vector3i, second: Vector3i) -> float:
	return float(absi(first.x - second.x) + absi(first.y - second.y) + absi(first.z - second.z))

static func _heap_push(heap: Array[Dictionary], item: Dictionary) -> void:
	heap.append(item)
	var index := heap.size() - 1
	while index > 0:
		var parent := (index - 1) / 2
		if not _heap_less(heap[index], heap[parent]):
			break
		var swap := heap[index]
		heap[index] = heap[parent]
		heap[parent] = swap
		index = parent

static func _heap_pop(heap: Array[Dictionary]) -> Dictionary:
	if heap.is_empty():
		return {}
	var top := heap[0]
	var last: Dictionary = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var index := 0
	var size := heap.size()
	while true:
		var left := index * 2 + 1
		var right := left + 1
		var smallest := index
		if left < size and _heap_less(heap[left], heap[smallest]):
			smallest = left
		if right < size and _heap_less(heap[right], heap[smallest]):
			smallest = right
		if smallest == index:
			break
		var swap := heap[index]
		heap[index] = heap[smallest]
		heap[smallest] = swap
		index = smallest
	return top

static func _heap_less(first: Dictionary, second: Dictionary) -> bool:
	var first_f := float(first.get("f", 0.0))
	var second_f := float(second.get("f", 0.0))
	if absf(first_f - second_f) > EPSILON:
		return first_f < second_f
	var first_g := float(first.get("g", 0.0))
	var second_g := float(second.get("g", 0.0))
	if absf(first_g - second_g) > EPSILON:
		return first_g > second_g
	var first_cell: Vector3i = first.get("cell", Vector3i.ZERO)
	var second_cell: Vector3i = second.get("cell", Vector3i.ZERO)
	if first_cell.x != second_cell.x:
		return first_cell.x < second_cell.x
	if first_cell.y != second_cell.y:
		return first_cell.y < second_cell.y
	return first_cell.z < second_cell.z

static func _build_structure_cells(source, modules: Array, data: Dictionary, grid_unit: float) -> Dictionary:
	var cells: Dictionary = {}
	var max_cells := int(data.get("routing", {}).get("max_grid_cells", 0))
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	for edge_id in edges.keys():
		var edge: Dictionary = edges[edge_id]
		var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
		var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
		if first.is_empty() or second.is_empty():
			continue
		var a := SkeletonGraphScript.array_to_vector(first.get("pos", []))
		var b := SkeletonGraphScript.array_to_vector(second.get("pos", []))
		var girder: Dictionary = data.get("girder_types", {}).get(str(edge.get("girder_type", "")), {})
		var dimensions := Vector3(grid_unit, grid_unit, grid_unit)
		if girder.get("dimensions", {}) is Dictionary:
			dimensions = PartCatalogScript.dimensions_from_data(girder.get("dimensions", {}), dimensions)
		var edge_direction := (b - a).normalized() if b.distance_to(a) > EPSILON else Vector3.BACK
		var edge_basis := ModuleMountSystemScript.basis_for_forward(edge_direction)
		var half_extents := ModuleMountSystemScript.oriented_half_extents(dimensions, edge_basis)
		half_extents = Vector3(
			maxf(half_extents.x, grid_unit * 0.5),
			maxf(half_extents.y, grid_unit * 0.5),
			maxf(half_extents.z, grid_unit * 0.5)
		)
		var length := a.distance_to(b)
		var steps := maxi(1, ceili(length / maxf(grid_unit * 0.5, 0.001)))
		for step in range(steps + 1):
			var t := float(step) / float(steps)
			_paint_cells(cells, a.lerp(b, t), half_extents, grid_unit, max_cells)
	var panel_config: Dictionary = data.get("panel", {})
	var panel_span := maxf(float(panel_config.get("span", grid_unit)), grid_unit)
	var panel_offset := float(panel_config.get("offset", 0.0))
	for raw_panel in _extract(source, "panels"):
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		var edge: Dictionary = edges.get(str(panel.get("edge", "")), {})
		var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
		var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
		if first.is_empty() or second.is_empty():
			continue
		var a := SkeletonGraphScript.array_to_vector(first.get("pos", []))
		var b := SkeletonGraphScript.array_to_vector(second.get("pos", []))
		var edge_vector := b - a
		var length := edge_vector.length()
		if length <= EPSILON:
			continue
		var edge_direction := edge_vector / length
		var normal := SkeletonGraphScript.face_normal(SkeletonGraphScript.canonical_face_name(str(panel.get("face", "+z"))))
		if normal.length_squared() <= EPSILON:
			continue
		var width_axis := normal.cross(edge_direction)
		if width_axis.length_squared() <= EPSILON:
			continue
		width_axis = width_axis.normalized()
		var thickness := float(panel.get("thickness", 0.0))
		var surface_center := (a + b) * 0.5 + normal * (panel_offset + thickness * 0.5)
		var length_steps := maxi(1, ceili(length / maxf(grid_unit * 0.5, 0.001)))
		var width_steps := maxi(1, ceili(panel_span / maxf(grid_unit * 0.5, 0.001)))
		var cell_half := Vector3.ONE * (grid_unit * 0.5)
		for length_step in range(length_steps + 1):
			var along_t := float(length_step) / float(length_steps)
			var along_offset := edge_direction * ((along_t - 0.5) * length)
			for width_step in range(width_steps + 1):
				var across_t := float(width_step) / float(width_steps)
				var across_offset := width_axis * ((across_t - 0.5) * panel_span)
				_paint_cells(cells, surface_center + along_offset + across_offset, cell_half, grid_unit, max_cells)
	for module in modules:
		if not bool(module.get("conduit_capable", false)) or not bool(module.get("host_valid", false)) or not bool(module.get("port_valid", false)):
			continue
		var center: Vector3 = module.get("center", Vector3.ZERO)
		var half_extents: Vector3 = module.get("half_extents", Vector3.ONE * grid_unit * 0.5)
		_paint_cells(cells, center, half_extents, grid_unit, max_cells)
	return cells

static func _paint_cells(cells: Dictionary, point: Vector3, half_extents: Vector3, grid_unit: float, max_cells: int = 0) -> void:
	var minimum := point - half_extents
	var maximum := point + half_extents
	var min_x := ceili(minimum.x / grid_unit - EPSILON)
	var max_x := floori(maximum.x / grid_unit + EPSILON)
	var min_y := ceili(minimum.y / grid_unit - EPSILON)
	var max_y := floori(maximum.y / grid_unit + EPSILON)
	var min_z := ceili(minimum.z / grid_unit - EPSILON)
	var max_z := floori(maximum.z / grid_unit + EPSILON)
	if min_x > max_x:
		var fallback_x := roundi(point.x / grid_unit)
		min_x = fallback_x
		max_x = fallback_x
	if min_y > max_y:
		var fallback_y := roundi(point.y / grid_unit)
		min_y = fallback_y
		max_y = fallback_y
	if min_z > max_z:
		var fallback_z := roundi(point.z / grid_unit)
		min_z = fallback_z
		max_z = fallback_z
	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			for z in range(min_z, max_z + 1):
				if max_cells > 0 and cells.size() >= max_cells:
					return
				cells[Vector3i(x, y, z)] = true

static func _nearest_channel_cell(point: Vector3, cells: Dictionary, grid_unit: float, max_radius_cells: int, blocked_cells: Dictionary = {}) -> Dictionary:
	var center := Vector3i(roundi(point.x / grid_unit), roundi(point.y / grid_unit), roundi(point.z / grid_unit))
	var best_cell := Vector3i.ZERO
	var best_distance := INF
	var found := false
	for radius in range(max_radius_cells + 1):
		# A cell on Chebyshev shell r sits at least (r - 0.5) * grid_unit from the
		# query point, so once that lower bound exceeds the best distance already
		# found no later shell can hold a closer cell.
		if found and (float(radius) - 0.5) * grid_unit > best_distance + EPSILON:
			break
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				for z in range(-radius, radius + 1):
					if maxi(absi(x), maxi(absi(y), absi(z))) != radius:
						continue
					var candidate := center + Vector3i(x, y, z)
					if not cells.has(candidate) or blocked_cells.has(candidate):
						continue
					var candidate_point := Vector3(candidate) * grid_unit
					var distance := candidate_point.distance_to(point)
					if distance < best_distance - EPSILON or (absf(distance - best_distance) <= EPSILON and _cell_less(candidate, best_cell)):
						best_distance = distance
						best_cell = candidate
						found = true
	return {"found": found, "cell": best_cell, "distance": best_distance}

static func _cell_less(first: Vector3i, second: Vector3i) -> bool:
	if first.x != second.x:
		return first.x < second.x
	if first.y != second.y:
		return first.y < second.y
	return first.z < second.z

static func _adjacent_connections(ports: Array[Dictionary], tolerance: float, data: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_out in ports:
		var out_port: Dictionary = raw_out
		if str(out_port.get("direction", "")) != "out":
			continue
		for raw_in in ports:
			var in_port: Dictionary = raw_in
			if str(in_port.get("direction", "")) != "in":
				continue
			if str(out_port.get("resource_type", "")) != str(in_port.get("resource_type", "")):
				continue
			if str(out_port.get("module_id", "")) == str(in_port.get("module_id", "")):
				continue
			if not _ports_compatible(out_port, in_port, data):
				continue
			var distance: float = (out_port.get("position", Vector3.ZERO) as Vector3).distance_to(in_port.get("position", Vector3.ZERO))
			if distance > tolerance + EPSILON:
				continue
			var facing: float = (out_port.get("normal", Vector3.ZERO) as Vector3).dot(in_port.get("normal", Vector3.ZERO))
			if facing > -0.25:
				continue
			result.append({
				"kind": "adjacent",
				"from_key": str(out_port.get("key", "")),
				"to_key": str(in_port.get("key", "")),
				"from_part": str(out_port.get("module_id", "")),
				"from_port": str(out_port.get("port_id", "")),
				"to_part": str(in_port.get("module_id", "")),
				"to_port": str(in_port.get("port_id", "")),
				"resource_type": str(out_port.get("resource_type", "")),
				"distance": distance
			})
	result.sort_custom(func(first, second):
		return "%s|%s|%s|%s" % [str(first.get("from_part", "")), str(first.get("from_port", "")), str(first.get("to_part", "")), str(first.get("to_port", ""))] \
			< "%s|%s|%s|%s" % [str(second.get("from_part", "")), str(second.get("from_port", "")), str(second.get("to_part", "")), str(second.get("to_port", ""))]
	)
	return result

static func _validate_link(link: Dictionary, ports_by_key: Dictionary, cells: Dictionary, grid_unit: float, data: Dictionary) -> Dictionary:
	var from_key := "%s|%s" % [str(link.get("from_part", "")), str(link.get("from_port", ""))]
	var to_key := "%s|%s" % [str(link.get("to_part", "")), str(link.get("to_port", ""))]
	if not ports_by_key.has(from_key) or not ports_by_key.has(to_key):
		return {"active": false, "reason": "missing endpoint port"}
	var from_record: Dictionary = ports_by_key[from_key]
	var to_record: Dictionary = ports_by_key[to_key]
	if str(from_record.get("resource_type", "")) != str(link.get("resource_type", "")) or str(to_record.get("resource_type", "")) != str(link.get("resource_type", "")):
		return {"active": false, "reason": "resource type mismatch"}
	if str(from_record.get("direction", "")) == str(to_record.get("direction", "")):
		return {"active": false, "reason": "link must join supply to demand"}
	if not _ports_compatible(from_record, to_record, data):
		return {"active": false, "reason": "incompatible port types"}
	var path: Array = link.get("path", []) if link.get("path", []) is Array else []
	if path.size() < 2:
		return {"active": false, "reason": "empty route"}
	if path.size() == 2:
		var direct_distance := SkeletonGraphScript.array_to_vector(path[0]).distance_to(SkeletonGraphScript.array_to_vector(path[1]))
		if direct_distance > float(data.get("routing", {}).get("adjacency_tolerance", 0.0)) + EPSILON:
			return {"active": false, "reason": "route has no structural channel"}
		return {"active": true, "reason": ""}
	for index in range(1, path.size() - 1):
		var point := SkeletonGraphScript.array_to_vector(path[index])
		var cell := _cell_for_point(point, grid_unit)
		if not cells.has(cell):
			return {"active": false, "reason": "route structure removed"}
	for index in range(1, path.size() - 2):
		var first := SkeletonGraphScript.array_to_vector(path[index])
		var second := SkeletonGraphScript.array_to_vector(path[index + 1])
		var distance := first.distance_to(second)
		var steps := maxi(1, ceili(distance / maxf(grid_unit * 0.5, 0.001)))
		for step in range(steps + 1):
			var sample := first.lerp(second, float(step) / float(steps))
			if not cells.has(_cell_for_point(sample, grid_unit)):
				return {"active": false, "reason": "route structure removed"}
	return {"active": true, "reason": ""}

static func _cell_for_point(point: Vector3, grid_unit: float) -> Vector3i:
	return Vector3i(roundi(point.x / grid_unit), roundi(point.y / grid_unit), roundi(point.z / grid_unit))

static func _resource_port_record(modules: Array, module_id: String, port_id: String, data: Dictionary) -> Dictionary:
	for module in modules:
		if str(module.get("id", "")) != module_id:
			continue
		if not bool(module.get("component_valid", false)) or not bool(module.get("host_valid", false)) or not bool(module.get("port_valid", false)):
			return {}
		var component: Dictionary = module.get("component", {})
		for raw_port in component.get("ports", []):
			if not (raw_port is Dictionary) or str((raw_port as Dictionary).get("id", "")) != port_id:
				continue
			var port: Dictionary = raw_port
			var port_type := str(port.get("type", ""))
			var resource_type := _resource_type_for_port(port_type, data)
			if resource_type.is_empty():
				return {}
			var resolved := ModuleMountSystemScript.module_port_world(module, port)
			return {
				"module_id": module_id,
				"module_name": str(component.get("name", module_id)),
				"port_id": port_id,
				"type": port_type,
				"resource_type": resource_type,
				"direction": "out" if port_type.ends_with("_out") else "in",
				"position": resolved.get("position", Vector3.ZERO),
				"normal": resolved.get("normal", Vector3.UP)
			}
	return {}

static func _ports_compatible(first: Dictionary, second: Dictionary, data: Dictionary) -> bool:
	var first_type := str(first.get("type", ""))
	var second_type := str(second.get("type", ""))
	var compatibility: Dictionary = data.get("port_compatibility", {})
	var allowed: Array = compatibility.get(first_type, [])
	if not allowed.has(second_type):
		return false
	var first_direction := str(first.get("direction", ""))
	var second_direction := str(second.get("direction", ""))
	return first_direction != second_direction or str(first.get("module_id", "")) == str(second.get("module_id", ""))

static func _resource_type_for_port(port_type: String, data: Dictionary) -> String:
	return str(data.get("resource_types", {}).get(port_type, ""))

static func _connect_port_keys(graph: Dictionary, first: String, second: String) -> void:
	if first.is_empty() or second.is_empty() or not graph.has(first) or not graph.has(second):
		return
	if not (graph[first] as Array).has(second):
		(graph[first] as Array).append(second)
	if not (graph[second] as Array).has(first):
		(graph[second] as Array).append(first)

static func _path_length(path) -> float:
	if not (path is Array) or (path as Array).size() < 2:
		return 0.0
	var total := 0.0
	for index in range(1, path.size()):
		total += SkeletonGraphScript.array_to_vector(path[index - 1]).distance_to(SkeletonGraphScript.array_to_vector(path[index]))
	return total

static func _graph_from_source(source, data: Dictionary) -> SkeletonGraph:
	var graph := SkeletonGraphScript.new(data)
	if source == null:
		return null
	if source is SkeletonGraph:
		graph.version = source.version
		graph.hull_class = source.hull_class
		graph.grid_unit = source.grid_unit
		graph.volumetric = source.volumetric
		graph.hull_template = source.hull_template
		graph.nodes = _duplicate_dict_array(source.nodes)
		graph.edges = _duplicate_dict_array(source.edges)
		graph.panels = _duplicate_dict_array(source.panels)
		graph.modules = _duplicate_dict_array(source.modules)
		graph.links = _duplicate_dict_array(source.links)
		graph.fatigue = source.fatigue.duplicate(true)
		return graph
	if source is Dictionary:
		graph.load_design(ShipDesignScript.from_dict(source, data))
		return graph
	graph.load_design(source)
	return graph

static func _write_graph_to_source(source, graph: SkeletonGraph, data: Dictionary) -> void:
	if source is SkeletonGraph:
		source.version = SkeletonGraphScript.SCHEMA_VERSION
		source.hull_class = graph.hull_class
		source.grid_unit = graph.grid_unit
		source.volumetric = graph.volumetric
		source.hull_template = graph.hull_template
		source.links = graph.links.duplicate(true)
		return
	if source is Dictionary:
		source["version"] = SkeletonGraphScript.SCHEMA_VERSION
		source["hull_class"] = graph.hull_class
		source["grid_unit"] = graph.grid_unit
		if graph.volumetric:
			source["volumetric"] = true
		else:
			source.erase("volumetric")
		if graph.hull_template.is_empty():
			source.erase("hull_template")
		else:
			source["hull_template"] = graph.hull_template
		source["links"] = graph.links.duplicate(true)
		return
	if source is ShipDesign:
		source.volumetric = graph.volumetric
		source.hull_template = graph.hull_template
		source.links = graph.links.duplicate(true)

static func _duplicate_dict_array(source: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw in source:
		if raw is Dictionary:
			result.append((raw as Dictionary).duplicate(true))
	return result

static func _extract(source, key: String) -> Array:
	if source == null:
		return []
	if source is Dictionary:
		var raw = (source as Dictionary).get(key, [])
		return raw if raw is Array else []
	var value = source.get(key)
	return value if value is Array else []
