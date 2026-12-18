class_name PlacementRuleEngine
extends RefCounted

const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const PartDefinitionScript = preload("res://scripts/shipbuilding/part_definition.gd")
const PlacementCandidateScript = preload("res://scripts/shipbuilding/placement_candidate.gd")
const PlacementResultScript = preload("res://scripts/shipbuilding/placement_result.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ConnectivityCheckerScript = preload("res://scripts/shipbuilding/connectivity_checker.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")

const HULLS_PATH := "res://data/hulls.json"
const EPSILON := 0.000001

const ERR_INVALID_PART := "INVALID_PART"
const ERR_TARGET_REQUIRED := "TARGET_REQUIRED"
const ERR_TARGET_MISSING := "TARGET_MISSING"
const ERR_SAME_ENDPOINT := "SAME_ENDPOINT"
const ERR_DUPLICATE_EDGE := "DUPLICATE_EDGE"
const ERR_EDGE_TOO_SHORT := "EDGE_TOO_SHORT"
const ERR_EDGE_TOO_LONG := "EDGE_TOO_LONG"
const ERR_DUPLICATE_NODE := "DUPLICATE_NODE"
const ERR_DUPLICATE_PANEL := "DUPLICATE_PANEL"
const ERR_INVALID_FACE := "INVALID_FACE"
const ERR_FACE_PARALLEL := "FACE_PARALLEL_TO_EDGE"
const ERR_INVALID_COMPONENT := "INVALID_COMPONENT"
const ERR_PORT_OCCUPIED := "PORT_OCCUPIED"
const ERR_PORT_TYPE_MISMATCH := "PORT_TYPE_MISMATCH"
const ERR_OUTSIDE_ENVELOPE := "OUTSIDE_HULL_ENVELOPE"
const ERR_OVERLAP := "GEOMETRY_OVERLAP"
const ERR_CONNECTIVITY := "DISCONNECTED_STRUCTURE"
const ERR_BUDGET_NODES := "BUDGET_NODES"
const ERR_BUDGET_EDGES := "BUDGET_EDGES"
const ERR_BUDGET_MODULES := "BUDGET_MODULES"

static var _hull_cache: Dictionary = {}
static var _hull_cache_loaded: bool = false

static func evaluate(
		source,
		part: PartDefinition,
		context: Dictionary = {},
		config: Dictionary = {},
		components: Dictionary = {}
	) -> PlacementCandidate:
	var data := MaterialLibraryScript.load_config(config)
	var component_map := components if not components.is_empty() else _components_map()
	var candidate := PlacementCandidateScript.new()
	candidate.part = part
	candidate.part_id = part.id if part != null else str(context.get("part_id", ""))
	candidate.context = context.duplicate(true)
	candidate.action = str(context.get("action", ""))
	if candidate.action.is_empty() and part != null:
		candidate.action = _action_for_part(part)
	candidate.valid = true
	if part == null or not part.is_valid():
		candidate.add_reason(ERR_INVALID_PART, "Select a valid catalog part before placing it.")
		return candidate
	var graph := _graph_from_source(source, data)
	if graph == null:
		candidate.add_reason(ERR_TARGET_MISSING, "The blueprint could not be read for placement.")
		return candidate
	match candidate.action:
		"add_node":
			_evaluate_node(graph, part, context, data, candidate)
		"add_edge":
			_evaluate_girder(graph, part, context, data, component_map, candidate)
		"add_panel":
			_evaluate_panel(graph, part, context, data, candidate)
		"add_module":
			_evaluate_module(graph, part, context, data, component_map, candidate)
		_:
			candidate.add_reason(ERR_INVALID_PART, "Unknown placement action '%s'." % candidate.action)
	if candidate.valid:
		_validate_connected_after_commit(graph, candidate, data)
	return candidate

static func commit(
		source,
		candidate: PlacementCandidate,
		config: Dictionary = {},
		components: Dictionary = {}
	) -> PlacementResult:
	var result := PlacementResultScript.new()
	result.candidate = candidate
	if candidate == null or candidate.part == null:
		result.add_reason(ERR_INVALID_PART, "No placement candidate is available.")
		result.message = "Select a catalog part and a valid target."
		return result
	var data := MaterialLibraryScript.load_config(config)
	var component_map := components if not components.is_empty() else _components_map()
	var checked := evaluate(source, candidate.part, candidate.context, data, component_map)
	result.candidate = checked
	if not checked.valid:
		result.reasons = checked.reasons.duplicate(true)
		result.message = checked.message()
		return result
	var graph := _graph_from_source(source, data)
	var applied := _apply_candidate_to_graph(graph, checked)
	if not bool(applied.get("ok", false)):
		result.add_reason(str(applied.get("code", ERR_TARGET_MISSING)), str(applied.get("message", "Placement failed.")))
		result.message = str(result.reasons[0].get("message", "Placement failed."))
		return result
	_write_graph_to_source(source, graph, data)
	result.ok = true
	result.operation = {
		"type": checked.action,
		"part_id": checked.part_id,
		"parameters": checked.parameters.duplicate(true)
	}
	var changed_raw = applied.get("changed_ids", [])
	var changed_typed: Array[String] = []
	if changed_raw is Array:
		for raw_id in changed_raw:
			changed_typed.append(str(raw_id))
	result.changed_ids = changed_typed
	result.operation["changed_ids"] = changed_typed.duplicate()
	var applied_operation = applied.get("operation", {})
	if applied_operation is Dictionary:
		for key in (applied_operation as Dictionary).keys():
			result.operation[key] = (applied_operation as Dictionary)[key]
	result.message = _success_message(checked)
	return result

static func evaluate_and_commit(
		source,
		part: PartDefinition,
		context: Dictionary = {},
		config: Dictionary = {},
		components: Dictionary = {}
	) -> PlacementResult:
	var candidate := evaluate(source, part, context, config, components)
	return commit(source, candidate, config, components)

static func preview_girder(source, girder_id: String, material_id: String, anchor_id: String, end_position: Vector3, end_node_id: String = "", config: Dictionary = {}, components: Dictionary = {}) -> PlacementCandidate:
	var part := PartCatalogScript.get_part("girder:%s" % girder_id, config, components)
	return evaluate(source, part, {
		"action": "add_edge",
		"anchor_id": anchor_id,
		"end_node_id": end_node_id,
		"position": end_position,
		"material_id": material_id,
		"girder_type": girder_id
	}, config, components)

static func preview_panel(source, material_id: String, edge_id: String, face: String, thickness: float = -1.0, config: Dictionary = {}, components: Dictionary = {}) -> PlacementCandidate:
	var part := PartCatalogScript.get_part("panel:%s" % material_id, config, components)
	if thickness < 0.0:
		thickness = float(part.parameters.get("default_thickness", 0.1)) if part != null else 0.1
	return evaluate(source, part, {
		"action": "add_panel",
		"edge_id": edge_id,
		"face": face,
		"material_id": material_id,
		"thickness": thickness
	}, config, components)

static func preview_module(source, component_id: String, node_id: String, face: String = "", port_id: String = "", config: Dictionary = {}, components: Dictionary = {}) -> PlacementCandidate:
	var part := PartCatalogScript.get_part("module:%s" % component_id, config, components)
	return evaluate(source, part, {
		"action": "add_module",
		"component_id": component_id,
		"node_id": node_id,
		"normal": face,
		"port_id": port_id
	}, config, components)

static func preview_module_on_host(source, component_id: String, host_type: String, host_id: String, face: String = "", port_id: String = "", host_port: String = "", config: Dictionary = {}, components: Dictionary = {}) -> PlacementCandidate:
	var part := PartCatalogScript.get_part("module:%s" % component_id, config, components)
	var context := {
		"action": "add_module",
		"component_id": component_id,
		"host_type": host_type,
		"host_id": host_id,
		"normal": face,
		"port_id": port_id,
		"host_port": host_port
	}
	if host_type.to_lower() == "node":
		context["node_id"] = host_id
	return evaluate(source, part, context, config, components)

static func _evaluate_node(graph: SkeletonGraph, part: PartDefinition, context: Dictionary, data: Dictionary, candidate: PlacementCandidate) -> void:
	var precision := int(data.get("serialization_precision", 4))
	var position := SkeletonGraphScript.snap_position(context.get("position", Vector3.ZERO), graph.grid_unit, precision)
	candidate.transform = Transform3D(Basis.IDENTITY, position)
	candidate.target = {"type": "work_plane", "position": position}
	candidate.parameters = {
		"position": position,
		"new_node_id": SkeletonGraphScript.next_id("n", graph.nodes),
		"orientation": context.get("orientation", [])
	}
	for raw_node in graph.nodes:
		var node: Dictionary = raw_node
		if SkeletonGraphScript.array_to_vector(node.get("pos", [])).distance_to(position) <= EPSILON:
			var existing_id := str(node.get("id", ""))
			candidate.add_reason(ERR_DUPLICATE_NODE, "A structural joint already exists at this position (%s)." % existing_id)
			candidate.occupied_ids = [existing_id]
			break
	_validate_envelope(graph, position, data, candidate, "Joint")
	_validate_budget(graph, "nodes", 1, data, candidate, ERR_BUDGET_NODES)

static func _evaluate_girder(
		graph: SkeletonGraph,
		part: PartDefinition,
		context: Dictionary,
		data: Dictionary,
		components: Dictionary,
		candidate: PlacementCandidate
	) -> void:
	var girder_type := str(context.get("girder_type", part.girder_type))
	var material_id := str(context.get("material_id", part.material_id if not part.material_id.is_empty() else "steel"))
	candidate.parameters = {"girder_type": girder_type, "material_id": material_id}
	if MaterialLibraryScript.effective_girder(girder_type, material_id, data).is_empty():
		candidate.add_reason(ERR_INVALID_PART, "Girder '%s' or material '%s' is unavailable." % [girder_type, material_id])
		return
	var anchor_id := str(context.get("anchor_id", ""))
	if anchor_id.is_empty() or not graph.has_node(anchor_id):
		candidate.add_reason(ERR_TARGET_REQUIRED, "Choose an existing structural joint as the girder anchor.")
		return
	var anchor_position := SkeletonGraphScript.array_to_vector(graph.get_node(anchor_id).get("pos", []))
	var precision := int(data.get("serialization_precision", 4))
	var end_id := str(context.get("end_node_id", ""))
	var endpoint_position := SkeletonGraphScript.snap_position(context.get("position", anchor_position), graph.grid_unit, precision)
	if not end_id.is_empty() and graph.has_node(end_id):
		endpoint_position = SkeletonGraphScript.array_to_vector(graph.get_node(end_id).get("pos", []))
	else:
		end_id = _nearest_node_id(graph, endpoint_position, graph.grid_unit * 0.5)
		if not end_id.is_empty():
			endpoint_position = SkeletonGraphScript.array_to_vector(graph.get_node(end_id).get("pos", []))
	if endpoint_position.distance_to(anchor_position) <= EPSILON or end_id == anchor_id:
		candidate.add_reason(ERR_SAME_ENDPOINT, "The girder endpoint must be different from its anchor.")
		candidate.target = {"type": "node", "id": anchor_id, "position": anchor_position}
		candidate.parameters["anchor_id"] = anchor_id
		return
	var length := anchor_position.distance_to(endpoint_position)
	var limits: Dictionary = data.get("limits", {})
	var min_length := float(limits.get("min_edge_length", 0.0))
	var max_length := float(limits.get("max_edge_length", INF))
	if length < min_length - EPSILON:
		candidate.add_reason(ERR_EDGE_TOO_SHORT, "Girder length %.3f is below the minimum %.3f." % [length, min_length])
	if length > max_length + EPSILON:
		candidate.add_reason(ERR_EDGE_TOO_LONG, "Girder length %.3f exceeds the maximum %.3f." % [length, max_length])
	if not end_id.is_empty() and _has_edge_between(graph, anchor_id, end_id):
		candidate.add_reason(ERR_DUPLICATE_EDGE, "A girder already connects these two joints.")
	var is_new_endpoint := end_id.is_empty()
	var effective := MaterialLibraryScript.effective_girder(girder_type, material_id, data)
	var thickness := maxf(float(effective.get("visual_thickness", 0.12)), 0.02)
	var overlapping_edge := _overlapping_edge_id(graph, anchor_id, end_id, anchor_position, endpoint_position, thickness, data)
	if not overlapping_edge.is_empty():
		candidate.add_reason(ERR_OVERLAP, "This girder would overlap girders %s." % overlapping_edge)
	_validate_envelope(graph, endpoint_position, data, candidate, "Girder endpoint")
	_validate_budget(graph, "edges", 1, data, candidate, ERR_BUDGET_EDGES)
	if is_new_endpoint:
		_validate_budget(graph, "nodes", 1, data, candidate, ERR_BUDGET_NODES)
	candidate.target = {
		"type": "node" if not end_id.is_empty() else "grid_point",
		"id": end_id,
		"anchor_id": anchor_id,
		"position": endpoint_position
	}
	candidate.occupied_ids = [anchor_id]
	if not end_id.is_empty():
		candidate.occupied_ids.append(end_id)
	candidate.transform = ShipVisualBuilderScript.segment_transform(anchor_position, endpoint_position)
	candidate.parameters = {
		"girder_type": girder_type,
		"material_id": material_id,
		"anchor_id": anchor_id,
		"anchor_position": anchor_position,
		"end_node_id": end_id,
		"end_position": endpoint_position,
		"new_node_id": "" if not is_new_endpoint else SkeletonGraphScript.next_id("n", graph.nodes),
		"new_edge_id": SkeletonGraphScript.next_id("e", graph.edges),
		"length": length,
		"visual_thickness": thickness
	}
	candidate.preview = {
		"kind": "girder",
		"a": anchor_position,
		"b": endpoint_position,
		"girder_type": girder_type,
		"material_id": material_id,
		"new_endpoint": is_new_endpoint
	}

static func _evaluate_panel(graph: SkeletonGraph, part: PartDefinition, context: Dictionary, data: Dictionary, candidate: PlacementCandidate) -> void:
	var edge_id := str(context.get("edge_id", ""))
	var material_id := str(context.get("material_id", part.material_id))
	if edge_id.is_empty() or not graph.has_edge(edge_id):
		candidate.add_reason(ERR_TARGET_REQUIRED, "Choose an existing girder edge to plate (target type: edge).")
		return
	var edge := graph.get_edge(edge_id)
	var first := graph.get_node(str(edge.get("a", "")))
	var second := graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		candidate.add_reason(ERR_TARGET_MISSING, "The selected girder references a missing joint.")
		return
	var a := SkeletonGraphScript.array_to_vector(first.get("pos", []))
	var b := SkeletonGraphScript.array_to_vector(second.get("pos", []))
	var edge_vector := b - a
	if edge_vector.length() <= EPSILON:
		candidate.add_reason(ERR_TARGET_MISSING, "The selected girder has zero length.")
		return
	var face := SkeletonGraphScript.canonical_face_name(str(context.get("face", "")))
	if face.is_empty():
		face = _default_panel_face(edge_vector, data)
	var normal := SkeletonGraphScript.face_normal(face)
	if normal.length_squared() <= EPSILON:
		candidate.add_reason(ERR_INVALID_FACE, "Face '%s' is not a valid panel normal. Choose +x, -x, +y, -y, +z, or -z." % face)
		return
	var edge_dir := edge_vector.normalized()
	if absf(normal.dot(edge_dir)) > 0.92:
		candidate.add_reason(ERR_FACE_PARALLEL, "Panel normal %s is parallel to the selected girder. Choose a perpendicular face." % face)
	for raw_panel in graph.panels:
		var panel: Dictionary = raw_panel
		if str(panel.get("edge", "")) == edge_id and SkeletonGraphScript.canonical_face_name(str(panel.get("face", ""))) == face:
			candidate.add_reason(ERR_DUPLICATE_PANEL, "A panel already covers this edge on face %s." % face)
			candidate.occupied_ids.append(str(panel.get("id", "")))
			break
	var panel_config: Dictionary = data.get("panel", {})
	var min_thickness := float(panel_config.get("min_thickness", 0.0))
	var max_thickness := float(panel_config.get("max_thickness", 100.0))
	var requested_thickness := float(context.get("thickness", part.parameters.get("default_thickness", panel_config.get("default_thickness", 0.1))))
	var thickness := clampf(requested_thickness, min_thickness, max_thickness)
	var span := maxf(float(panel_config.get("span", 1.0)), 0.05)
	var center := (a + b) * 0.5
	var width_axis := normal.cross(edge_dir)
	if width_axis.length_squared() <= EPSILON:
		candidate.add_reason(ERR_FACE_PARALLEL, "Panel direction could not be resolved from this face.")
		return
	width_axis = width_axis.normalized()
	var corners: Array[Vector3] = [
		center - edge_dir * edge_vector.length() * 0.5 + width_axis * span * 0.5,
		center - edge_dir * edge_vector.length() * 0.5 - width_axis * span * 0.5,
		center + edge_dir * edge_vector.length() * 0.5 + width_axis * span * 0.5,
		center + edge_dir * edge_vector.length() * 0.5 - width_axis * span * 0.5
	]
	for corner in corners:
		_validate_envelope(graph, corner, data, candidate, "Panel corner")
	candidate.target = {"type": "edge", "id": edge_id, "position": center, "face": face}
	candidate.occupied_ids.append(edge_id)
	candidate.transform = Transform3D(Basis(edge_dir, width_axis, normal), center)
	candidate.parameters = {
		"edge_id": edge_id,
		"face": face,
		"material_id": material_id,
		"thickness": thickness,
		"requested_thickness": requested_thickness,
		"new_panel_id": SkeletonGraphScript.next_id("p", graph.panels),
		"span": span
	}
	candidate.preview = {
		"kind": "panel",
		"edge_id": edge_id,
		"face": face,
		"material_id": material_id,
		"thickness": thickness,
		"a": a,
		"b": b
	}

static func _evaluate_module(
		graph: SkeletonGraph,
		part: PartDefinition,
		context: Dictionary,
		data: Dictionary,
		components: Dictionary,
		candidate: PlacementCandidate
	) -> void:
	var component_id := str(context.get("component_id", part.component_id))
	var component: Dictionary = components.get(component_id, {})
	if component.is_empty():
		candidate.add_reason(ERR_INVALID_COMPONENT, "Component '%s' is not in the catalog." % component_id)
		return
	var host_type := str(context.get("host_type", "")).to_lower()
	var node_id := str(context.get("node_id", ""))
	var host_id := str(context.get("host_id", node_id))
	var port_face := SkeletonGraphScript.canonical_face_name(str(context.get("normal", context.get("face", ""))))
	var host_port_id := str(context.get("host_port", context.get("host_port_id", "")))
	var explicit_port := str(context.get("port_id", ""))
	var explicit_ordinal := int(context.get("port_ordinal", -1))
	if not explicit_port.is_empty():
		var parsed := _parse_port_id(explicit_port)
		if not parsed.is_empty():
			if parsed.has("host_type"):
				host_type = str(parsed.get("host_type", host_type))
			if parsed.has("host_id"):
				host_id = str(parsed.get("host_id", host_id))
			if parsed.has("node_id"):
				node_id = str(parsed.get("node_id", node_id))
			if parsed.has("host_port"):
				host_port_id = str(parsed.get("host_port", host_port_id))
		if not str(parsed.get("face", "")).is_empty():
			port_face = str(parsed.get("face", port_face))
		if parsed.has("ordinal"):
			explicit_ordinal = int(parsed.get("ordinal", -1))
	if host_type.is_empty():
		if context.has("edge_id") and not str(context.get("edge_id", "")).is_empty():
			host_type = "edge"
			host_id = str(context.get("edge_id", ""))
		elif context.has("panel_id") and not str(context.get("panel_id", "")).is_empty():
			host_type = "panel"
			host_id = str(context.get("panel_id", ""))
		else:
			host_type = "node"
	if host_type == "node" and host_id.is_empty():
		host_id = node_id
	if host_id.is_empty():
		candidate.add_reason(ERR_TARGET_REQUIRED, "Choose a visible mounting port on a structural host (target type: port).")
		return
	if not _module_host_exists(graph, host_type, host_id):
		candidate.add_reason(ERR_TARGET_REQUIRED, "The selected %s '%s' no longer exists." % [host_type, host_id])
		return
	if port_face.is_empty():
		port_face = str(part.parameters.get("default_normal", data.get("default_module_normals", {}).get(part.category, "+x")))
	var normal := SkeletonGraphScript.face_normal(port_face)
	if normal.length_squared() <= EPSILON:
		candidate.add_reason(ERR_INVALID_FACE, "Mount face '%s' is not valid." % port_face)
		return
	var required_port_type := _required_mount_port_type(part, component, data)
	var host_ports := ModuleMountSystemScript.host_ports(graph, host_type, host_id, components, data)
	var selected_port: Dictionary = {}
	var match_tolerance := float(data.get("mounting", {}).get("port_match_tolerance", 0.15))
	if not host_port_id.is_empty():
		for raw_port in host_ports:
			var port: Dictionary = raw_port
			if str(port.get("id", "")) != host_port_id:
				continue
			if str(port.get("type", "")) != required_port_type:
				candidate.add_reason(
					ERR_PORT_TYPE_MISMATCH,
					_structural_port_mismatch_message(part, component, host_type, host_id, required_port_type, graph, data)
				)
				return
			selected_port = port
			break
	if selected_port.is_empty() and host_port_id.is_empty():
		var best_dot := -2.0
		for raw_port in host_ports:
			var port: Dictionary = raw_port
			if str(port.get("type", "")) != required_port_type:
				continue
			var port_normal := SkeletonGraphScript.array_to_vector(port.get("normal_vector", port.get("normal", []))).normalized()
			var facing_dot := port_normal.dot(normal)
			if facing_dot < 1.0 - match_tolerance - EPSILON:
				continue
			if facing_dot > best_dot + EPSILON or (absf(facing_dot - best_dot) <= EPSILON and str(port.get("id", "")) < str(selected_port.get("id", "~"))):
				best_dot = facing_dot
				selected_port = port
	if selected_port.is_empty():
		candidate.add_reason(
			ERR_PORT_TYPE_MISMATCH,
			_structural_port_mismatch_message(part, component, host_type, host_id, required_port_type, graph, data)
		)
		return
	normal = SkeletonGraphScript.array_to_vector(selected_port.get("normal_vector", selected_port.get("normal", []))).normalized()
	if normal.length_squared() <= EPSILON:
		normal = SkeletonGraphScript.face_normal(port_face)
	var selected_host_port_id := str(selected_port.get("id", host_port_id))
	var host_port_position: Vector3 = selected_port.get("position_world", Vector3.ZERO)
	var resolved_modules := ModuleMountSystemScript.resolve_modules(graph, components, data)
	var used_ordinals: Dictionary = {}
	var stack_cursor_by_ordinal: Dictionary = {}
	for raw_entry in resolved_modules:
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)) or not bool(entry.get("port_valid", false)):
			continue
		if str(entry.get("host_type", "")) != host_type or str(entry.get("host_id", "")) != host_id or str(entry.get("host_port", "")) != selected_host_port_id:
			continue
		var entry_ordinal := int(entry.get("port_ordinal", 0))
		used_ordinals[entry_ordinal] = true
		stack_cursor_by_ordinal[entry_ordinal] = entry
	var ordinal := explicit_ordinal
	if ordinal < 0:
		ordinal = 0
		while used_ordinals.has(ordinal):
			ordinal += 1
	elif used_ordinals.has(ordinal):
		candidate.add_reason(ERR_PORT_OCCUPIED, "Mounting port %s:%s:%d is already occupied." % [host_id, selected_host_port_id, ordinal])
	var stack_clearance := float(data.get("mounting", {}).get("stack_clearance", 0.06))
	var stack_cursor := 0.0
	var sorted_existing: Array = stack_cursor_by_ordinal.values()
	sorted_existing.sort_custom(func(first, second): return int(first.get("port_ordinal", 0)) < int(second.get("port_ordinal", 0)))
	for raw_entry in sorted_existing:
		var entry: Dictionary = raw_entry
		if int(entry.get("port_ordinal", 0)) >= ordinal:
			break
		var entry_dimensions: Vector3 = entry.get("dimensions", Vector3.ONE)
		stack_cursor += ModuleMountSystemScript.extent_along_normal(entry_dimensions, normal) + stack_clearance
	var module_extent := ModuleMountSystemScript.extent_along_normal(part.dimensions, normal)
	var mount_basis := ModuleMountSystemScript.basis_for_forward(normal)
	var site_seat := ModuleMountSystemScript.site_seat_for_port(selected_port, component, module_extent, data)
	var center := ModuleMountSystemScript.mount_center(host_port_position, normal, module_extent, stack_cursor, site_seat)
	var half_extents := ModuleMountSystemScript.oriented_half_extents(part.dimensions, mount_basis)
	var candidate_min := center - half_extents
	var candidate_max := center + half_extents
	var overlap_tolerance := float(data.get("routing", {}).get("overlap_tolerance", 0.025))
	for raw_entry in resolved_modules:
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)):
			continue
		var other_min: Vector3 = entry.get("aabb_min", Vector3.ZERO)
		var other_max: Vector3 = entry.get("aabb_max", Vector3.ZERO)
		if _aabb_overlaps(candidate_min, candidate_max, other_min, other_max, overlap_tolerance):
			candidate.add_reason(
				ERR_OVERLAP,
				"Module footprint overlaps %s (%s). Move it to another port or host." % [
					str(entry.get("id", "")), str(entry.get("category", "module"))
				]
			)
			break
	var mount_corners: Array[Vector3] = [
		Vector3(candidate_min.x, candidate_min.y, candidate_min.z),
		Vector3(candidate_min.x, candidate_min.y, candidate_max.z),
		Vector3(candidate_min.x, candidate_max.y, candidate_min.z),
		Vector3(candidate_min.x, candidate_max.y, candidate_max.z),
		Vector3(candidate_max.x, candidate_min.y, candidate_min.z),
		Vector3(candidate_max.x, candidate_min.y, candidate_max.z),
		Vector3(candidate_max.x, candidate_max.y, candidate_min.z),
		Vector3(candidate_max.x, candidate_max.y, candidate_max.z)
	]
	for corner in mount_corners:
		_validate_envelope(graph, corner, data, candidate, "Module footprint", float(data.get("mounting", {}).get("module_envelope_margin", 0.0)))
	_validate_budget(graph, "modules", 1, data, candidate, ERR_BUDGET_MODULES)
	var port_id := _module_target_id(host_type, host_id, port_face, selected_host_port_id, ordinal)
	candidate.target = {
		"type": "port",
		"id": port_id,
		"host_type": host_type,
		"host_id": host_id,
		"host_port": selected_host_port_id,
		"node_id": host_id if host_type == "node" else "",
		"face": port_face,
		"ordinal": ordinal,
		"position": host_port_position,
		"center": center,
		"normal": normal
	}
	candidate.occupied_ids = [host_id, port_id]
	candidate.transform = Transform3D(mount_basis, center)
	candidate.parameters = {
		"node_id": host_id if host_type == "node" else "",
		"host_type": host_type,
		"host_id": host_id,
		"host_port": selected_host_port_id,
		"component_id": component_id,
		"face": port_face,
		"normal": normal,
		"normal_array": SkeletonGraphScript.vector_to_array(normal),
		"port_id": port_id,
		"port_ordinal": ordinal,
		"new_module_id": SkeletonGraphScript.next_id("m", graph.modules),
		"mount_point": host_port_position,
		"center": center,
		"site_seat": site_seat,
		"exposure": str(selected_port.get("exposure", "")),
		"surface": str(selected_port.get("surface", ""))
	}
	candidate.preview = {
		"kind": "module",
		"component_id": component_id,
		"category": part.category,
		"host_type": host_type,
		"host_id": host_id,
		"host_port": selected_host_port_id,
		"node_id": host_id if host_type == "node" else "",
		"normal": normal,
		"ordinal": ordinal,
		"port_id": port_id,
		"center": center
	}

static func _validate_envelope(graph: SkeletonGraph, point: Vector3, data: Dictionary, candidate: PlacementCandidate, label: String, extra_margin: float = 0.0) -> void:
	if candidate.blocking_codes().has(ERR_OUTSIDE_ENVELOPE):
		return
	var hull := _find_hull(graph.hull_class)
	var dimensions: Dictionary = hull.get("dimensions", {})
	if dimensions.is_empty():
		return
	var half_length := float(dimensions.get("length", 0.0)) * 0.5
	var half_width := float(dimensions.get("width", 0.0)) * 0.5
	var half_height := float(dimensions.get("height", 0.0)) * 0.5
	if half_length <= 0.0 or half_height <= 0.0 or half_width <= 0.0:
		return
	var tolerance := maxf(float(data.get("grid_unit", 0.5)) * 0.5, 0.001) + maxf(extra_margin, 0.0)
	if absf(point.x) > half_length + tolerance or absf(point.y) > half_height + tolerance or absf(point.z) > half_width + tolerance:
		candidate.add_reason(
			ERR_OUTSIDE_ENVELOPE,
			"%s (%.2f, %.2f, %.2f) is outside the %s construction envelope." % [
				label, point.x, point.y, point.z, str(hull.get("name", graph.hull_class))
			]
		)

static func _validate_budget(graph: SkeletonGraph, bucket: String, addition: int, data: Dictionary, candidate: PlacementCandidate, code: String) -> void:
	var budget := MaterialLibraryScript.get_hull_budget(graph.hull_class, data)
	if budget.is_empty():
		return
	match bucket:
		"nodes":
			var limit := int(budget.get("max_nodes", 0))
			if limit > 0 and graph.nodes.size() + addition > limit:
				candidate.add_reason(code, "Hull node budget reached (%d/%d)." % [graph.nodes.size(), limit])
		"edges":
			var limit := int(budget.get("max_edges", 0))
			if limit > 0 and graph.edges.size() + addition > limit:
				candidate.add_reason(code, "Hull girder budget reached (%d/%d)." % [graph.edges.size(), limit])
		"modules":
			var limit := int(budget.get("max_module_slots", 0))
			if limit > 0 and graph.modules.size() + addition > limit:
				candidate.add_reason(code, "Hull module budget reached (%d/%d)." % [graph.modules.size(), limit])

static func _validate_connected_after_commit(graph: SkeletonGraph, candidate: PlacementCandidate, data: Dictionary) -> void:
	if candidate.action == "add_node":
		return
	var trial := _clone_graph(graph, data)
	var applied := _apply_candidate_to_graph(trial, candidate)
	if not bool(applied.get("ok", false)):
		return
	var connectivity := ConnectivityCheckerScript.analyze(trial, data)
	if not bool(connectivity.get("core_present", false)):
		return
	var operation: Dictionary = applied.get("operation", {})
	var disconnected := false
	match candidate.action:
		"add_edge":
			disconnected = (connectivity.get("orphan_edges", []) as Array).has(str(operation.get("edge_id", "")))
		"add_panel":
			disconnected = (connectivity.get("orphan_panels", []) as Array).has(str(operation.get("panel_id", "")))
		"add_module":
			disconnected = (connectivity.get("orphan_modules", []) as Array).has(str(operation.get("module_id", "")))
	if disconnected:
		candidate.add_reason(ERR_CONNECTIVITY, "This part would remain disconnected from the core structure.")

static func _apply_candidate_to_graph(graph: SkeletonGraph, candidate: PlacementCandidate) -> Dictionary:
	if graph == null or candidate == null or not candidate.valid:
		return {"ok": false, "code": ERR_TARGET_MISSING, "message": "Placement rules did not pass."}
	match candidate.action:
		"add_node":
			var node := graph.add_node(candidate.parameters.get("position", Vector3.ZERO), str(candidate.parameters.get("new_node_id", "")))
			if node.is_empty():
				return {"ok": false, "code": ERR_DUPLICATE_NODE, "message": "The joint could not be created."}
			var orientation = candidate.parameters.get("orientation", [])
			if orientation is Array and not (orientation as Array).is_empty():
				node["orientation"] = orientation.duplicate()
			return {"ok": true, "changed_ids": [str(node.get("id", ""))], "operation": {"node_id": str(node.get("id", ""))}}
		"add_edge":
			var anchor_id := str(candidate.parameters.get("anchor_id", ""))
			var end_id := str(candidate.parameters.get("end_node_id", ""))
			var changed: Array[String] = []
			if end_id.is_empty():
				var new_node := graph.add_node(candidate.parameters.get("end_position", Vector3.ZERO), str(candidate.parameters.get("new_node_id", "")))
				if new_node.is_empty():
					return {"ok": false, "code": ERR_DUPLICATE_NODE, "message": "The girder endpoint joint could not be created."}
				end_id = str(new_node.get("id", ""))
				changed.append(end_id)
			var edge := graph.add_edge(
				anchor_id,
				end_id,
				str(candidate.parameters.get("material_id", "steel")),
				str(candidate.parameters.get("girder_type", "i_beam")),
				str(candidate.parameters.get("new_edge_id", ""))
			)
			if edge.is_empty():
				return {"ok": false, "code": ERR_DUPLICATE_EDGE, "message": "The girder could not be created."}
			changed.append(str(edge.get("id", "")))
			return {"ok": true, "changed_ids": changed, "operation": {"anchor_id": anchor_id, "end_node_id": end_id, "edge_id": str(edge.get("id", ""))}}
		"add_panel":
			var panel := graph.add_panel(
				str(candidate.parameters.get("edge_id", "")),
				str(candidate.parameters.get("face", "")),
				str(candidate.parameters.get("material_id", "steel")),
				float(candidate.parameters.get("thickness", 0.1)),
				str(candidate.parameters.get("new_panel_id", ""))
			)
			if panel.is_empty():
				return {"ok": false, "code": ERR_DUPLICATE_PANEL, "message": "The panel could not be created."}
			return {"ok": true, "changed_ids": [str(panel.get("id", ""))], "operation": {"panel_id": str(panel.get("id", ""))}}
		"add_module":
			var module := graph.add_module_on_host(
				str(candidate.parameters.get("host_type", "node")),
				str(candidate.parameters.get("host_id", candidate.parameters.get("node_id", ""))),
				str(candidate.parameters.get("component_id", "")),
				candidate.parameters.get("normal", Vector3.RIGHT),
				str(candidate.parameters.get("host_port", "")),
				str(candidate.parameters.get("port_id", "")),
				str(candidate.parameters.get("new_module_id", ""))
			)
			if module.is_empty():
				return {"ok": false, "code": ERR_INVALID_COMPONENT, "message": "The module could not be mounted."}
			if not module.has("port"):
				module["port"] = str(candidate.parameters.get("port_id", ""))
			module["port_ordinal"] = int(candidate.parameters.get("port_ordinal", 0))
			return {"ok": true, "changed_ids": [str(module.get("id", ""))], "operation": {"module_id": str(module.get("id", "")), "port": str(module.get("port", ""))}}
	return {"ok": false, "code": ERR_INVALID_PART, "message": "Unsupported placement action."}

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
	var design = source
	if source is Dictionary:
		design = ShipDesignScript.from_dict(source, data)
	graph.load_design(design)
	return graph

static func _clone_graph(graph: SkeletonGraph, data: Dictionary) -> SkeletonGraph:
	var clone := SkeletonGraphScript.new(data)
	clone.version = graph.version
	clone.hull_class = graph.hull_class
	clone.grid_unit = graph.grid_unit
	clone.volumetric = graph.volumetric
	clone.hull_template = graph.hull_template
	clone.nodes = _duplicate_dict_array(graph.nodes)
	clone.edges = _duplicate_dict_array(graph.edges)
	clone.panels = _duplicate_dict_array(graph.panels)
	clone.modules = _duplicate_dict_array(graph.modules)
	clone.links = _duplicate_dict_array(graph.links)
	clone.fatigue = graph.fatigue.duplicate(true)
	return clone

static func _write_graph_to_source(source, graph: SkeletonGraph, data: Dictionary) -> void:
	if source is SkeletonGraph:
		source.version = SkeletonGraphScript.SCHEMA_VERSION
		source.hull_class = graph.hull_class
		source.grid_unit = graph.grid_unit
		source.volumetric = graph.volumetric
		source.hull_template = graph.hull_template
		source.nodes = _duplicate_dict_array(graph.nodes)
		source.edges = _duplicate_dict_array(graph.edges)
		source.panels = _duplicate_dict_array(graph.panels)
		source.modules = _duplicate_dict_array(graph.modules)
		source.links = _duplicate_dict_array(graph.links)
		source.fatigue = graph.fatigue.duplicate(true)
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
		source["nodes"] = _duplicate_dict_array(graph.nodes)
		source["edges"] = _duplicate_dict_array(graph.edges)
		source["panels"] = _duplicate_dict_array(graph.panels)
		source["modules"] = _duplicate_dict_array(graph.modules)
		source["links"] = _duplicate_dict_array(graph.links)
		source["fatigue"] = graph.fatigue.duplicate(true)
		return
	if source is ShipDesignScript:
		graph.apply_to_design(source)

static func _duplicate_dict_array(source: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw in source:
		if raw is Dictionary:
			result.append((raw as Dictionary).duplicate(true))
	return result

static func _components_map() -> Dictionary:
	return PartCatalogScript._load_components().duplicate(true)

static func _find_hull(hull_id: String) -> Dictionary:
	if not _hull_cache_loaded:
		_hull_cache_loaded = true
		if FileAccess.file_exists(HULLS_PATH):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(HULLS_PATH))
			if typeof(parsed) == TYPE_DICTIONARY:
				for raw in parsed.get("hulls", []):
					if raw is Dictionary:
						_hull_cache[str((raw as Dictionary).get("id", ""))] = raw
	return _hull_cache.get(hull_id, {})

static func _nearest_node_id(graph: SkeletonGraph, point: Vector3, max_distance: float) -> String:
	var best_id := ""
	var best_distance := max_distance
	for raw_node in graph.nodes:
		var node: Dictionary = raw_node
		var distance := SkeletonGraphScript.array_to_vector(node.get("pos", [])).distance_to(point)
		if distance <= best_distance:
			best_distance = distance
			best_id = str(node.get("id", ""))
	return best_id

static func _has_edge_between(graph: SkeletonGraph, first_id: String, second_id: String) -> bool:
	for raw_edge in graph.edges:
		var edge: Dictionary = raw_edge
		var a := str(edge.get("a", ""))
		var b := str(edge.get("b", ""))
		if (a == first_id and b == second_id) or (a == second_id and b == first_id):
			return true
	return false

static func _overlapping_edge_id(
		graph: SkeletonGraph,
		anchor_id: String,
		end_id: String,
		a: Vector3,
		b: Vector3,
		thickness: float,
		data: Dictionary
	) -> String:
	var candidate_dir := (b - a).normalized()
	for raw_edge in graph.edges:
		var edge: Dictionary = raw_edge
		var edge_id := str(edge.get("id", ""))
		var old_a_id := str(edge.get("a", ""))
		var old_b_id := str(edge.get("b", ""))
		if not graph.has_node(old_a_id) or not graph.has_node(old_b_id):
			continue
		var c := SkeletonGraphScript.array_to_vector(graph.get_node(old_a_id).get("pos", []))
		var d := SkeletonGraphScript.array_to_vector(graph.get_node(old_b_id).get("pos", []))
		var old_dir := (d - c).normalized()
		if absf(candidate_dir.dot(old_dir)) < 0.985:
			continue
		var old_effective := MaterialLibraryScript.effective_girder(str(edge.get("girder_type", "")), str(edge.get("material", "")), data)
		var overlap_radius := maxf((thickness + float(old_effective.get("visual_thickness", 0.12))) * 0.35, 0.02)
		if _point_segment_distance(a, c, d) <= overlap_radius or _point_segment_distance(b, c, d) <= overlap_radius:
			var shares_endpoint := old_a_id == anchor_id or old_b_id == anchor_id or (not end_id.is_empty() and (old_a_id == end_id or old_b_id == end_id))
			if not shares_endpoint or _segments_project_overlap(a, b, c, d) > overlap_radius:
				return edge_id
	return ""

static func _segments_project_overlap(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	var dir := (b - a).normalized()
	var c_center := (c + d) * 0.5
	var d_center := (a + b) * 0.5
	var old_half := (d - c).length() * 0.5
	var new_half := (b - a).length() * 0.5
	var center_offset := absf((c_center - d_center).dot(dir))
	return maxf(0.0, old_half + new_half - center_offset)

static func _point_segment_distance(point: Vector3, a: Vector3, b: Vector3) -> float:
	var segment := b - a
	var length_squared := segment.length_squared()
	if length_squared <= EPSILON:
		return point.distance_to(a)
	var t := clampf((point - a).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(a + segment * t)

static func _default_panel_face(edge_vector: Vector3, data: Dictionary) -> String:
	var preferred := SkeletonGraphScript.canonical_face_name(str(data.get("panel", {}).get("default_face", "+z")))
	var preferred_normal := SkeletonGraphScript.face_normal(preferred)
	var edge_dir := edge_vector.normalized()
	if preferred_normal.length_squared() > EPSILON and absf(preferred_normal.dot(edge_dir)) < 0.92:
		return preferred
	for face in ["+z", "-z", "+y", "-y", "+x", "-x"]:
		var normal := SkeletonGraphScript.face_normal(face)
		if absf(normal.dot(edge_dir)) < 0.92:
			return face
	return preferred

static func _parse_port_id(port_id: String) -> Dictionary:
	var pieces := port_id.split(":")
	if pieces.size() < 2:
		return {}
	var prefix := str(pieces[0]).to_lower()
	if prefix in ["edge", "panel", "module"] and pieces.size() >= 3:
		var result := {
			"host_type": prefix,
			"host_id": str(pieces[1]),
			"host_port": str(pieces[2])
		}
		if pieces.size() >= 4 and str(pieces[3]).is_valid_int():
			result["ordinal"] = int(pieces[3])
		return result
	var result := {"node_id": str(pieces[0]), "face": SkeletonGraphScript.canonical_face_name(str(pieces[1]))}
	if pieces.size() >= 3 and str(pieces[2]).is_valid_int():
		result["ordinal"] = int(pieces[2])
	return result

static func _module_target_id(host_type: String, host_id: String, face: String, host_port_id: String, ordinal: int) -> String:
	if host_type == "node":
		return "%s:%s:%d" % [host_id, face, ordinal]
	return "%s:%s:%s:%d" % [host_type, host_id, host_port_id, ordinal]

static func _module_host_exists(graph: SkeletonGraph, host_type: String, host_id: String) -> bool:
	match host_type:
		"node":
			return graph.has_node(host_id)
		"edge":
			return graph.has_edge(host_id)
		"panel":
			return graph.has_panel(host_id)
		"module":
			return graph.has_module(host_id)
	return false

static func _required_mount_port_type(part: PartDefinition, component: Dictionary, data: Dictionary) -> String:
	var mount_type := str(part.mount_type)
	if mount_type.is_empty() or mount_type == "structural" and str(component.get("mount_type", "")).is_empty():
		mount_type = str(component.get("mount_type", "structural"))
	var compatibility = data.get("port_compatibility", {}).get(mount_type, [])
	if compatibility is Array and not (compatibility as Array).is_empty():
		return str((compatibility as Array)[0])
	return mount_type

static func _aabb_overlaps(first_min: Vector3, first_max: Vector3, second_min: Vector3, second_max: Vector3, tolerance: float) -> bool:
	return (
		first_min.x < second_max.x - tolerance and first_max.x > second_min.x + tolerance
		and first_min.y < second_max.y - tolerance and first_max.y > second_min.y + tolerance
		and first_min.z < second_max.z - tolerance and first_max.z > second_min.z + tolerance
	)

static func _structural_port_mismatch_message(part: PartDefinition, component: Dictionary, host_type: String, host_id: String, required_port_type: String, graph: SkeletonGraph, data: Dictionary) -> String:
	var target_label := _host_display_label(host_type, host_id, graph, data)
	var item_name := str(component.get("name", part.category.capitalize()))
	return "No %s port on target %s — mount this %s on %s." % [
		required_port_type,
		target_label,
		item_name.to_lower(),
		_mount_destination_hint(required_port_type)
	]

static func _host_display_label(host_type: String, host_id: String, graph: SkeletonGraph, data: Dictionary) -> String:
	match host_type:
		"node":
			return "joint %s (%s)" % [host_id, "structural joint"]
		"edge":
			var edge := graph.get_edge(host_id)
			var girder_id := str(edge.get("girder_type", ""))
			var girder: Dictionary = data.get("girder_types", {}).get(girder_id, {})
			return "girder %s (%s)" % [host_id, str(girder.get("label", girder_id))]
		"panel":
			var material_id := ""
			for raw_panel in graph.panels:
				var panel: Dictionary = raw_panel
				if str(panel.get("id", "")) == host_id:
					material_id = str(panel.get("material", ""))
					break
			var material: Dictionary = data.get("materials", {}).get(material_id, {})
			return "panel %s (%s)" % [host_id, str(material.get("label", material_id))]
		"module":
			for raw_module in graph.modules:
				var module: Dictionary = raw_module
				if str(module.get("id", "")) == host_id:
					return "module %s (%s)" % [host_id, str(module.get("type", ""))]
			return "module %s" % host_id
	return "%s %s" % [host_type, host_id]

static func _mount_destination_hint(required_port_type: String) -> String:
	match required_port_type:
		"weapon_mount":
			return "a hull module or a weapon hardpoint"
		"sensor_mount":
			return "a hull module or a sensor hardpoint"
		"structural":
			return "a compatible structural hardpoint"
	return "a compatible %s hardpoint" % required_port_type.replace("_", " ")

static func _action_for_part(part: PartDefinition) -> String:
	match part.placement_behavior:
		PartDefinitionScript.PLACEMENT_NODE:
			return "add_node"
		PartDefinitionScript.PLACEMENT_GIRDER:
			return "add_edge"
		PartDefinitionScript.PLACEMENT_PANEL:
			return "add_panel"
		PartDefinitionScript.PLACEMENT_MODULE:
			return "add_module"
	return ""

static func _success_message(candidate: PlacementCandidate) -> String:
	match candidate.action:
		"add_node":
			return "Structural joint placed. Click again to repeat, or press Escape for selection mode."
		"add_edge":
			return "Girder placed. Choose another anchor to repeat, or press Escape for selection mode."
		"add_panel":
			return "Panel attached on %s. Choose another edge to repeat, or press Escape for selection mode." % str(candidate.parameters.get("face", ""))
		"add_module":
			return "Module mounted on port %s. Choose another port to repeat, or press Escape for selection mode." % str(candidate.parameters.get("port_id", ""))
	return "Placement complete."
