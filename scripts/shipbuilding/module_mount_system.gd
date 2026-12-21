class_name ModuleMountSystem
extends RefCounted

const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")

static func resolve_modules(source, components: Dictionary, config: Dictionary = {}) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	var stack_clearance := float(data.get("mounting", {}).get("stack_clearance", 0.06))
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panels: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary:
			panels[str((raw_panel as Dictionary).get("id", ""))] = raw_panel
	var raw_modules: Array = _extract(source, "modules").duplicate()
	raw_modules.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	var modules_by_id: Dictionary = {}
	for raw_module in raw_modules:
		if raw_module is Dictionary:
			var raw_dict: Dictionary = raw_module
			var raw_id := str(raw_dict.get("id", ""))
			if not raw_id.is_empty():
				modules_by_id[raw_id] = raw_dict
	var levels: Dictionary = {}
	for raw_module in raw_modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var depth := _module_host_depth(str(module.get("id", "")), modules_by_id, {})
		if not levels.has(depth):
			levels[depth] = []
		(levels[depth] as Array).append(module)
	var result: Array[Dictionary] = []
	var centers_by_module: Dictionary = {}
	var depth_keys: Array = levels.keys()
	depth_keys.sort()
	for raw_depth in depth_keys:
		var level_modules: Array = levels[raw_depth]
		level_modules.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
		var prepared: Array[Dictionary] = []
		for raw_module in level_modules:
			var module: Dictionary = raw_module
			var module_id := str(module.get("id", ""))
			var node_id := str(module.get("node", ""))
			var host_type := str(module.get("host_type", "node")).to_lower()
			var host_id := str(module.get("host_id", node_id))
			if host_type.is_empty():
				host_type = "node"
			if host_type == "node" and host_id.is_empty():
				host_id = node_id
			var host_port := str(module.get("host_port", ""))
			var explicit_port := str(module.get("port", ""))
			if host_port.is_empty() and explicit_port.contains(":") and host_type == "node":
				var parsed_target := _parse_target_port_id(explicit_port)
				if str(parsed_target.get("host_port", "")).is_empty() and parsed_target.has("face"):
					host_port = ""
			var component_id := str(module.get("type", ""))
			var component: Dictionary = components.get(component_id, {})
			var category := str(component.get("category", ""))
			var default_face := str(data.get("default_module_normals", {}).get(category, "+x"))
			var requested_normal := parse_normal(module.get("normal", default_face), SkeletonGraph.face_normal(default_face))
			var required_port_type := _required_host_port_type(component, data)
			var resolved_port := _host_port_world(edges, nodes, panels, centers_by_module, components, data, host_type, host_id, host_port, requested_normal, required_port_type)
			var host_valid := _host_exists(host_type, host_id, nodes, edges, panels, centers_by_module)
			var base_origin := _host_base_world(edges, nodes, panels, centers_by_module, host_type, host_id)
			var origin: Vector3 = resolved_port.get("position", base_origin)
			var normal := requested_normal
			if not resolved_port.is_empty():
				normal = resolved_port.get("normal", normal)
				host_port = str(resolved_port.get("host_port", host_port))
			var basis := basis_for_forward(normal)
			var sizes := PartCatalogScript.dimensions_from_data(component.get("dimensions", {}), Vector3.ONE * grid_unit)
			var footprint_cells := PartCatalogScript.footprint_cells_for(sizes, grid_unit)
			var extent := _extent_along_normal(sizes, normal)
			var protrusion_fraction := _protrusion_fraction_for(resolved_port, component, data)
			var protrusion := float(resolved_port.get("protrusion", -1.0))
			if protrusion < 0.0 and protrusion_fraction >= 0.0:
				protrusion = maxf(extent, 0.0) * clampf(protrusion_fraction, 0.0, 0.95)
			var site_seat := site_seat_for_port(resolved_port, component, extent, data)
			var stack_key := _stack_key(host_type, host_id, host_port, normal)
			prepared.append({
				"module": module,
				"module_id": module_id,
				"node_id": node_id,
				"component_id": component_id,
				"component": component,
				"category": category,
				"host_type": host_type,
				"host_id": host_id,
				"host_port": host_port,
				"origin": origin,
				"normal": normal,
				"basis": basis,
				"ordinal": int(module.get("port_ordinal", -1)),
				"stack_key": stack_key,
				"extent": extent,
				"sizes": sizes,
				"footprint_cells": footprint_cells,
				"site_seat": site_seat,
				"exposure": str(resolved_port.get("exposure", "")),
				"surface": str(resolved_port.get("surface", "")),
				"reference_site": str(resolved_port.get("reference_site", "")),
				"protrusion": protrusion,
				"protrusion_fraction": protrusion_fraction,
				"host_valid": host_valid,
				"port_valid": not resolved_port.is_empty()
			})
		var groups: Dictionary = {}
		for item in prepared:
			var key := str(item.get("stack_key", ""))
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(item)
		var cursors: Dictionary = {}
		for raw_key in (groups.keys() as Array):
			var key := str(raw_key)
			var group: Array = groups[key]
			group.sort_custom(func(first, second): return str(first.get("module_id", "")) < str(second.get("module_id", "")))
			var used: Dictionary = {}
			for item in group:
				var explicit_ordinal := int(item.get("ordinal", -1))
				if explicit_ordinal >= 0:
					used[explicit_ordinal] = true
			var next_ordinal := 0
			for item in group:
				var ordinal := int(item.get("ordinal", -1))
				if ordinal < 0:
					while used.has(next_ordinal):
						next_ordinal += 1
					ordinal = next_ordinal
					used[ordinal] = true
					next_ordinal += 1
				item["ordinal"] = ordinal
			group.sort_custom(func(first, second):
				var first_key := "%08d|%s" % [int(first.get("ordinal", 0)), str(first.get("module_id", ""))]
				var second_key := "%08d|%s" % [int(second.get("ordinal", 0)), str(second.get("module_id", ""))]
				return first_key < second_key
			)
			var cursor := float(cursors.get(key, 0.0))
			for item in group:
				var module: Dictionary = item.get("module", {})
				var component: Dictionary = item.get("component", {})
				var host_type := str(item.get("host_type", "node"))
				var host_id := str(item.get("host_id", ""))
				var host_port := str(item.get("host_port", ""))
				var node_id := str(item.get("node_id", ""))
				var normal: Vector3 = item.get("normal", Vector3.RIGHT)
				var basis: Basis = item.get("basis", basis_for_forward(normal))
				var extent := float(item.get("extent", 0.0))
				var sizes: Vector3 = item.get("sizes", Vector3.ONE)
				var origin: Vector3 = item.get("origin", Vector3.ZERO)
				var center := mount_center(origin, normal, extent, cursor, float(item.get("site_seat", 0.0)))
				cursor += extent + stack_clearance
				var half_extents := _oriented_half_extents(sizes, basis)
				var combat_origin := PanelSystem.graph_to_combat_vector(origin)
				var combat_center := PanelSystem.graph_to_combat_vector(center)
				var combat_normal := PanelSystem.graph_to_combat_vector(normal)
				var category := str(item.get("category", ""))
				var thrust_scalar := float(component.get("thrust", 0.0)) if category == "engine" else 0.0
				var exposure := str(item.get("exposure", "")).to_lower()
				var thrust_direction := -normal if thrust_scalar > 0.0 and exposure == "through_hull" else normal
				var entry := {
					"id": str(item.get("module_id", "")),
					"node": node_id,
					"type": str(item.get("component_id", "")),
					"category": category,
					"component": component,
					"port": str(module.get("port", "")),
					"port_ordinal": int(item.get("ordinal", 0)),
					"host_type": host_type,
					"host_id": host_id,
					"host_port": host_port,
					"origin": origin,
					"mount_origin": origin,
					"center": center,
					"dimensions": sizes,
					"footprint": sizes,
					"footprint_cells": item.get("footprint_cells", Vector3i.ONE),
					"half_extents": half_extents,
					"aabb_min": center - half_extents,
					"aabb_max": center + half_extents,
					"basis": basis,
					"conduit_capable": bool(component.get("conduit_capable", false)),
					"normal": normal,
					"normal_face": SkeletonGraph.normal_to_face(normal),
					"normal_array": SkeletonGraph.vector_to_array(normal),
					"site_seat": float(item.get("site_seat", 0.0)),
					"exposure": str(item.get("exposure", "")),
					"surface": str(item.get("surface", "")),
					"reference_site": str(item.get("reference_site", "")),
					"protrusion": float(item.get("protrusion", -1.0)),
					"protrusion_fraction": float(item.get("protrusion_fraction", -1.0)),
					"combat_origin": combat_origin,
					"combat_center": combat_center,
					"combat_normal": combat_normal,
					"node_valid": host_type == "node" and nodes.has(host_id),
					"host_valid": bool(item.get("host_valid", false)),
					"port_valid": bool(item.get("port_valid", false)),
					"component_valid": not component.is_empty(),
					"thrust": thrust_scalar,
					"thrust_direction": thrust_direction,
					"thrust_vector": thrust_direction * thrust_scalar
				}
				result.append(entry)
				centers_by_module[str(item.get("module_id", ""))] = entry
	result.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return result

static func host_port_world(source, host_type: String, host_id: String, host_port_id: String, components: Dictionary, config: Dictionary = {}, preferred_normal: Vector3 = Vector3.ZERO, required_port_type: String = "") -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panels: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary:
			panels[str((raw_panel as Dictionary).get("id", ""))] = raw_panel
	var centers: Dictionary = {}
	for resolved in resolve_modules(source, components, data):
		centers[str(resolved.get("id", ""))] = resolved
	return _host_port_world(edges, nodes, panels, centers, components, data, host_type, host_id, host_port_id, preferred_normal, required_port_type)

static func host_port_definitions(source, host_type: String, host_id: String, components: Dictionary, config: Dictionary = {}) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panels: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary:
			panels[str((raw_panel as Dictionary).get("id", ""))] = raw_panel
	var centers: Dictionary = {}
	for resolved in resolve_modules(source, components, data):
		centers[str(resolved.get("id", ""))] = resolved
	return _host_port_definitions(edges, nodes, panels, centers, components, data, host_type, host_id)

static func host_ports(source, host_type: String, host_id: String, components: Dictionary, config: Dictionary = {}) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panels: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary:
			panels[str((raw_panel as Dictionary).get("id", ""))] = raw_panel
	var centers: Dictionary = {}
	for resolved in resolve_modules(source, components, data):
		centers[str(resolved.get("id", ""))] = resolved
	var result: Array[Dictionary] = []
	for port in _host_port_definitions(edges, nodes, panels, centers, components, data, host_type, host_id):
		var resolved := _host_port_world(edges, nodes, panels, centers, components, data, host_type, host_id, str(port.get("id", "")), Vector3.ZERO, "")
		if resolved.is_empty():
			continue
		var merged: Dictionary = port.duplicate(true)
		merged["position_world"] = resolved.get("position", Vector3.ZERO)
		merged["normal_vector"] = resolved.get("normal", Vector3.ZERO)
		merged["host_type"] = host_type
		merged["host_id"] = host_id
		merged["host_port"] = str(port.get("id", ""))
		result.append(merged)
	result.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	return result

static func all_host_ports(source, components: Dictionary, config: Dictionary = {}) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panels: Dictionary = {}
	for raw_panel in _extract(source, "panels"):
		if raw_panel is Dictionary:
			panels[str((raw_panel as Dictionary).get("id", ""))] = raw_panel
	var centers: Dictionary = {}
	var resolved_modules := resolve_modules(source, components, data)
	for resolved in resolved_modules:
		centers[str(resolved.get("id", ""))] = resolved
	var host_refs: Array[Dictionary] = []
	for node_id in nodes.keys():
		host_refs.append({"type": "node", "id": str(node_id)})
	for edge_id in edges.keys():
		host_refs.append({"type": "edge", "id": str(edge_id)})
	for panel_id in panels.keys():
		host_refs.append({"type": "panel", "id": str(panel_id)})
	for resolved in resolved_modules:
		if not bool(resolved.get("host_valid", false)) or not bool(resolved.get("component_valid", false)) or not bool(resolved.get("port_valid", false)):
			continue
		host_refs.append({"type": "module", "id": str(resolved.get("id", ""))})
	host_refs.sort_custom(func(first, second):
		var first_key := "%s|%s" % [str(first.get("type", "")), str(first.get("id", ""))]
		var second_key := "%s|%s" % [str(second.get("type", "")), str(second.get("id", ""))]
		return first_key < second_key
	)
	var result: Array[Dictionary] = []
	for raw_ref in host_refs:
		var ref: Dictionary = raw_ref
		var host_type := str(ref.get("type", ""))
		var host_id := str(ref.get("id", ""))
		for port in _host_port_definitions(edges, nodes, panels, centers, components, data, host_type, host_id):
			var resolved := _port_world_position(edges, nodes, panels, centers, data, host_type, host_id, port)
			if resolved.is_empty():
				continue
			var merged: Dictionary = (port as Dictionary).duplicate(true)
			merged["position_world"] = resolved.get("position", Vector3.ZERO)
			merged["normal_vector"] = resolved.get("normal", Vector3.ZERO)
			merged["host_type"] = host_type
			merged["host_id"] = host_id
			merged["host_port"] = str(merged.get("id", ""))
			result.append(merged)
	result.sort_custom(func(first, second):
		var first_key := "%s|%s|%s" % [str(first.get("host_type", "")), str(first.get("host_id", "")), str(first.get("id", ""))]
		var second_key := "%s|%s|%s" % [str(second.get("host_type", "")), str(second.get("host_id", "")), str(second.get("id", ""))]
		return first_key < second_key
	)
	return result

static func _host_port_world(edges: Dictionary, nodes: Dictionary, panels: Dictionary, centers: Dictionary, components: Dictionary, data: Dictionary, host_type: String, host_id: String, host_port_id: String, preferred_normal: Vector3, required_port_type: String = "") -> Dictionary:
	var ports := _host_port_definitions(edges, nodes, panels, centers, components, data, host_type, host_id)
	if ports.is_empty():
		return {}
	var selected: Dictionary = {}
	if not host_port_id.is_empty():
		var requested_found := false
		for port in ports:
			if str(port.get("id", "")) != host_port_id:
				continue
			requested_found = true
			if required_port_type.is_empty() or str(port.get("type", "")) == required_port_type:
				selected = port
			break
		if not requested_found or selected.is_empty():
			return {}
		return _port_world_position(edges, nodes, panels, centers, data, host_type, host_id, selected)
	if selected.is_empty():
		var candidates: Array[Dictionary] = []
		for port in ports:
			if required_port_type.is_empty() or str(port.get("type", "")) == required_port_type:
				candidates.append(port)
		if candidates.is_empty():
			return {}
		if preferred_normal.length_squared() > 0.000001:
			var preferred := preferred_normal.normalized()
			var best_dot := -2.0
			for port in candidates:
				var port_normal := SkeletonGraph.array_to_vector(port.get("normal", []))
				var dot := port_normal.normalized().dot(preferred)
				if dot > best_dot:
					best_dot = dot
					selected = port
			if best_dot < 0.5:
				return {}
		else:
			selected = candidates[0]
	if selected.is_empty():
		return {}
	return _port_world_position(edges, nodes, panels, centers, data, host_type, host_id, selected)

static func _matching_host_port_definition(edges: Dictionary, nodes: Dictionary, panels: Dictionary, centers: Dictionary, components: Dictionary, data: Dictionary, host_type: String, host_id: String, host_port_id: String, preferred_normal: Vector3, required_port_type: String) -> Dictionary:
	var ports := _host_port_definitions(edges, nodes, panels, centers, components, data, host_type, host_id)
	for port in ports:
		if str(port.get("id", "")) == host_port_id:
			if required_port_type.is_empty() or str(port.get("type", "")) == required_port_type:
				return port
			return {}
	var best: Dictionary = {}
	var best_dot := 0.5
	for port in ports:
		if not required_port_type.is_empty() and str(port.get("type", "")) != required_port_type:
			continue
		if preferred_normal.length_squared() <= 0.000001:
			return port
		var dot := SkeletonGraph.array_to_vector(port.get("normal", [])).normalized().dot(preferred_normal.normalized())
		if dot > best_dot:
			best_dot = dot
			best = port
	return best

static func _host_port_definitions(edges: Dictionary, nodes: Dictionary, panels: Dictionary, centers: Dictionary, components: Dictionary, data: Dictionary, host_type: String, host_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match host_type:
		"node":
			var node: Dictionary = nodes.get(host_id, {})
			if node.is_empty():
				return result
			for raw_port in data.get("node_definition", {}).get("ports", []):
				if raw_port is Dictionary:
					result.append((raw_port as Dictionary).duplicate(true))
			_append_site_ports(node, result, _node_default_normal(node), data)
		"edge":
			var edge: Dictionary = edges.get(host_id, {})
			if edge.is_empty():
				return result
			var girder: Dictionary = data.get("girder_types", {}).get(str(edge.get("girder_type", "")), {})
			for raw_port in girder.get("ports", []):
				if raw_port is Dictionary:
					result.append((raw_port as Dictionary).duplicate(true))
		"panel":
			var panel: Dictionary = panels.get(host_id, {})
			if panel.is_empty():
				return result
			var material: Dictionary = data.get("materials", {}).get(str(panel.get("material", "")), {})
			var panel_face := SkeletonGraph.canonical_face_name(str(panel.get("face", "+y")))
			var panel_normal := SkeletonGraph.face_normal(panel_face)
			var panel_thickness := float(panel.get("thickness", 0.1))
			var panel_offset := float(data.get("panel", {}).get("offset", 0.04)) + panel_thickness * 0.5
			for raw_port in material.get("ports", []):
				if raw_port is Dictionary:
					var port: Dictionary = (raw_port as Dictionary).duplicate(true)
					port["normal"] = SkeletonGraph.vector_to_array(panel_normal)
					port["position"] = SkeletonGraph.vector_to_array(panel_normal * panel_offset)
					result.append(port)
			_append_site_ports(panel, result, panel_normal, data)
		"module":
			var resolved: Dictionary = centers.get(host_id, {})
			if resolved.is_empty():
				return result
			var component: Dictionary = resolved.get("component", {})
			for raw_port in component.get("ports", []):
				if raw_port is Dictionary:
					result.append((raw_port as Dictionary).duplicate(true))
	return result

static func _append_site_ports(host: Dictionary, result: Array[Dictionary], default_normal: Vector3, data: Dictionary) -> void:
	var raw_sites = host.get("sites", [])
	if not (raw_sites is Array):
		return
	for raw_site in raw_sites:
		if not (raw_site is Dictionary):
			continue
		var site: Dictionary = (raw_site as Dictionary).duplicate(true)
		var site_id := str(site.get("id", ""))
		if site_id.is_empty():
			continue
		var port_type := str(site.get("port_type", site.get("type", "structural")))
		site["id"] = site_id
		site["type"] = port_type
		site["capacity"] = float(site.get("capacity", 1.0))
		var site_normal := SkeletonGraph.array_to_vector(site.get("normal", default_normal))
		if site_normal.length_squared() <= 0.000001:
			site_normal = default_normal
		site["normal"] = SkeletonGraph.vector_to_array(site_normal.normalized())
		var world_position = site.get("world_position", site.get("position", Vector3.ZERO))
		site["world_position"] = SkeletonGraph.vector_to_array(SkeletonGraph.array_to_vector(world_position))
		result.append(site)

static func _node_default_normal(node: Dictionary) -> Vector3:
	var orientation := str(node.get("orientation", ""))
	if not orientation.is_empty():
		return SkeletonGraph.face_normal(orientation)
	return Vector3.UP

static func _port_world_position(edges: Dictionary, nodes: Dictionary, panels: Dictionary, centers: Dictionary, data: Dictionary, host_type: String, host_id: String, port: Dictionary) -> Dictionary:
	if port.is_empty():
		return {}
	var port_normal := SkeletonGraph.array_to_vector(port.get("normal", [0.0, 1.0, 0.0]))
	if port_normal.length_squared() <= 0.000001:
		port_normal = Vector3.UP
	port_normal = port_normal.normalized()
	var position := Vector3.ZERO
	if port.has("world_position"):
		position = SkeletonGraph.array_to_vector(port.get("world_position", []))
		return _resolved_port_record(port, host_type, host_id, position, port_normal)
	match host_type:
		"node":
			var node: Dictionary = nodes.get(host_id, {})
			position = SkeletonGraph.array_to_vector(node.get("pos", [])) + SkeletonGraph.array_to_vector(port.get("position", []))
		"edge":
			var edge: Dictionary = edges.get(host_id, {})
			var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
			var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
			var a := SkeletonGraph.array_to_vector(first.get("pos", []))
			var b := SkeletonGraph.array_to_vector(second.get("pos", []))
			var port_id := str(port.get("id", ""))
			if port_id == "a":
				position = a
				port_normal = (b - a).normalized() if b.distance_to(a) > 0.000001 else Vector3.FORWARD
			elif port_id == "b":
				position = b
				port_normal = (a - b).normalized() if b.distance_to(a) > 0.000001 else Vector3.BACK
			else:
				var edge_direction := (b - a).normalized() if b.distance_to(a) > 0.000001 else Vector3.BACK
				var edge_basis := basis_for_forward(edge_direction)
				position = (a + b) * 0.5 + edge_basis * SkeletonGraph.array_to_vector(port.get("position", []))
				port_normal = edge_basis * port_normal
		"panel":
			var panel: Dictionary = panels.get(host_id, {})
			var edge: Dictionary = edges.get(str(panel.get("edge", "")), {})
			var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
			var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
			var midpoint := (SkeletonGraph.array_to_vector(first.get("pos", [])) + SkeletonGraph.array_to_vector(second.get("pos", []))) * 0.5
			var face := SkeletonGraph.canonical_face_name(str(panel.get("face", "+z")))
			port_normal = SkeletonGraph.face_normal(face)
			var thickness := float(panel.get("thickness", 0.1))
			position = midpoint + port_normal * (float(data.get("panel", {}).get("offset", 0.04)) + thickness * 0.5)
		"module":
			var resolved: Dictionary = centers.get(host_id, {})
			var host_basis: Basis = resolved.get("basis", basis_for_forward(resolved.get("normal", Vector3.RIGHT)))
			position = resolved.get("center", Vector3.ZERO) + host_basis * SkeletonGraph.array_to_vector(port.get("position", []))
			port_normal = host_basis * port_normal
	return _resolved_port_record(port, host_type, host_id, position, port_normal)

static func _resolved_port_record(port: Dictionary, host_type: String, host_id: String, position: Vector3, port_normal: Vector3) -> Dictionary:
	var resolved := {
		"id": str(port.get("id", "")),
		"type": str(port.get("type", "")),
		"capacity": float(port.get("capacity", 0.0)),
		"host_type": host_type,
		"host_id": host_id,
		"host_port": str(port.get("id", "")),
		"position": position,
		"position_world": position,
		"normal": port_normal,
		"normal_vector": port_normal
	}
	for key in ["exposure", "site_exposure", "surface", "reference_site", "protrusion", "protrusion_fraction"]:
		if port.has(key):
			resolved[key] = port.get(key)
	if port.has("world_position"):
		resolved["world_position"] = SkeletonGraph.array_to_vector(port.get("world_position", []))
	return resolved

static func module_port_world(entry: Dictionary, port: Dictionary) -> Dictionary:
	var center: Vector3 = entry.get("center", Vector3.ZERO)
	var local_position := SkeletonGraph.array_to_vector(port.get("position", []))
	var port_normal := SkeletonGraph.array_to_vector(port.get("normal", [0.0, 1.0, 0.0]))
	if port_normal.length_squared() > 0.000001:
		port_normal = port_normal.normalized()
	var basis: Basis = entry.get("basis", basis_for_forward(entry.get("normal", Vector3.RIGHT)))
	return {
		"id": str(port.get("id", "")),
		"type": str(port.get("type", "")),
		"capacity": float(port.get("capacity", 0.0)),
		"position": center + basis * local_position,
		"normal": (basis * port_normal).normalized()
	}

static func _required_host_port_type(component: Dictionary, data: Dictionary) -> String:
	var mount_type := str(component.get("mount_type", "structural"))
	var compatibility = data.get("port_compatibility", {}).get(mount_type, [])
	if compatibility is Array and not (compatibility as Array).is_empty():
		return str((compatibility as Array)[0])
	return mount_type

static func _stack_key(host_type: String, host_id: String, host_port: String, normal: Vector3) -> String:
	return "%s|%s|%s|%s" % [host_type, host_id, host_port, SkeletonGraph.normal_to_face(normal)]

static func _extent_along_normal(dimensions: Vector3, normal: Vector3) -> float:
	if normal.length_squared() <= 0.000001:
		return dimensions.z
	var axis := normal.normalized()
	var basis := basis_for_forward(axis)
	return absf(axis.dot(basis.x)) * dimensions.x + absf(axis.dot(basis.y)) * dimensions.y + absf(axis.dot(basis.z)) * dimensions.z

static func extent_along_normal(dimensions: Vector3, normal: Vector3) -> float:
	return _extent_along_normal(dimensions, normal)

static func site_seat_for_port(port: Dictionary, component: Dictionary, extent: float, data: Dictionary) -> float:
	if port.is_empty():
		return 0.0
	var exposure := str(port.get("exposure", port.get("site_exposure", ""))).to_lower()
	if exposure != "through_hull":
		return 0.0
	var fraction := _protrusion_fraction_for(port, component, data)
	var protrusion := -1.0
	if port.has("protrusion"):
		protrusion = float(port.get("protrusion", -1.0))
	if protrusion < 0.0 and fraction >= 0.0:
		protrusion = maxf(extent, 0.0) * clampf(fraction, 0.0, 0.95)
	if protrusion < 0.0:
		return 0.0
	protrusion = minf(protrusion, maxf(extent, 0.0))
	return protrusion - maxf(extent, 0.0)

static func _protrusion_fraction_for(port: Dictionary, component: Dictionary, data: Dictionary) -> float:
	var fraction := -1.0
	if port.has("protrusion_fraction"):
		fraction = float(port.get("protrusion_fraction", -1.0))
	var exposure := str(port.get("exposure", port.get("site_exposure", ""))).to_lower()
	if fraction < 0.0 and exposure == "through_hull":
		var rules: Dictionary = data.get("exposure_rules", {})
		var fractions: Dictionary = rules.get("protrusion_fraction", {})
		var component_id := str(component.get("id", ""))
		var category := str(component.get("category", ""))
		fraction = float(fractions.get(component_id, fractions.get(category, -1.0)))
	return fraction

static func mount_center(origin: Vector3, normal: Vector3, extent: float, cursor: float, site_seat: float) -> Vector3:
	var axis := normal.normalized() if normal.length_squared() > 0.000001 else Vector3.RIGHT
	return origin + axis * (cursor + site_seat + extent * 0.5)

static func _oriented_half_extents(dimensions: Vector3, basis: Basis) -> Vector3:
	return (basis.x.abs() * dimensions.x + basis.y.abs() * dimensions.y + basis.z.abs() * dimensions.z) * 0.5

static func oriented_half_extents(dimensions: Vector3, basis: Basis) -> Vector3:
	return _oriented_half_extents(dimensions, basis)

static func _module_host_depth(module_id: String, modules: Dictionary, visiting: Dictionary) -> int:
	if module_id.is_empty() or not modules.has(module_id) or visiting.has(module_id):
		return 0
	var module: Dictionary = modules.get(module_id, {})
	if str(module.get("host_type", "node")).to_lower() != "module":
		return 0
	var host_id := str(module.get("host_id", module.get("node", "")))
	if host_id.is_empty() or host_id == module_id or not modules.has(host_id):
		return 0
	visiting[module_id] = true
	var depth := 1 + _module_host_depth(host_id, modules, visiting)
	visiting.erase(module_id)
	return depth

static func _host_exists(host_type: String, host_id: String, nodes: Dictionary, edges: Dictionary, panels: Dictionary, centers: Dictionary) -> bool:
	match host_type:
		"node":
			return nodes.has(host_id)
		"edge":
			return edges.has(host_id)
		"panel":
			return panels.has(host_id)
		"module":
			return centers.has(host_id)
	return false

static func _host_base_world(edges: Dictionary, nodes: Dictionary, panels: Dictionary, centers: Dictionary, host_type: String, host_id: String) -> Vector3:
	match host_type:
		"node":
			var node: Dictionary = nodes.get(host_id, {})
			return SkeletonGraph.array_to_vector(node.get("pos", []))
		"edge":
			var edge: Dictionary = edges.get(host_id, {})
			var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
			var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
			return (SkeletonGraph.array_to_vector(first.get("pos", [])) + SkeletonGraph.array_to_vector(second.get("pos", []))) * 0.5
		"panel":
			var panel: Dictionary = panels.get(host_id, {})
			var edge: Dictionary = edges.get(str(panel.get("edge", "")), {})
			var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
			var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
			return (SkeletonGraph.array_to_vector(first.get("pos", [])) + SkeletonGraph.array_to_vector(second.get("pos", []))) * 0.5
		"module":
			var entry: Dictionary = centers.get(host_id, {})
			return entry.get("center", Vector3.ZERO)
	return Vector3.ZERO

static func _parse_target_port_id(port_id: String) -> Dictionary:
	var pieces := port_id.split(":")
	if pieces.size() < 2:
		return {}
	var result := {"host_id": str(pieces[0]), "face": SkeletonGraph.canonical_face_name(str(pieces[1]))}
	if pieces.size() >= 3 and str(pieces[2]).is_valid_int():
		result["ordinal"] = int(pieces[2])
	return result

static func thrust_sources(resolved_modules: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in resolved_modules:
		if str(entry.get("category", "")) != "engine":
			continue
		var thrust := float(entry.get("thrust", 0.0))
		if thrust <= 0.0:
			continue
		result.append({
			"module_id": str(entry.get("id", "")),
			"node": str(entry.get("node", "")),
			"origin": entry.get("origin", Vector3.ZERO),
			"normal": entry.get("normal", Vector3.RIGHT),
			"direction": entry.get("thrust_direction", entry.get("normal", Vector3.RIGHT)),
			"scalar": thrust,
			"vector": entry.get("thrust_vector", Vector3.ZERO)
		})
	return result

static func parse_normal(raw, fallback: Vector3 = Vector3.RIGHT) -> Vector3:
	if raw is Vector3:
		var vector: Vector3 = raw
		return vector.normalized() if vector.length_squared() > 0.000001 else fallback.normalized()
	if raw is Array and raw.size() >= 3:
		var vector := Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
		return vector.normalized() if vector.length_squared() > 0.000001 else fallback.normalized()
	if raw is String:
		var face_vector := SkeletonGraph.face_normal(str(raw))
		return face_vector if face_vector.length_squared() > 0.000001 else fallback.normalized()
	return fallback.normalized()

static func basis_for_forward(forward: Vector3) -> Basis:
	var direction := forward.normalized() if forward.length_squared() > 0.000001 else Vector3.FORWARD
	if direction.distance_to(Vector3.FORWARD) < 0.0001:
		return Basis.IDENTITY
	var up := Vector3.UP
	if absf(direction.dot(up)) > 0.999:
		up = Vector3.FORWARD
	return Basis.looking_at(direction, up)

## Vertical surface normals (top/bottom deck hardpoints) describe the mounting
## axis, not the resting gun direction. Combat is planar, so those mounts aim
## along ship-forward in their horizontal firing plane instead of straight up.
static func aim_forward_for_normal(normal: Vector3) -> Vector3:
	if normal.length_squared() <= 0.000001:
		return Vector3.FORWARD
	var direction := normal.normalized()
	if absf(direction.y) > 0.99:
		return Vector3.FORWARD
	return direction

static func supported_normal_faces(config: Dictionary = {}) -> Array[String]:
	var result: Array[String] = []
	for raw in MaterialLibrary.load_config(config).get("mount_normal_options", []):
		result.append(str(raw))
	return result

static func _extract(source, key: String) -> Array:
	if source == null:
		return []
	if source is Dictionary:
		var raw = (source as Dictionary).get(key, [])
		return raw if raw is Array else []
	var value = source.get(key)
	return value if value is Array else []
