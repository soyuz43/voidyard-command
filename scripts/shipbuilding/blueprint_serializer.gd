class_name BlueprintSerializer
extends RefCounted

const HULLS_PATH := "res://data/hulls.json"
const COMPONENTS_PATH := "res://data/components.json"
const CURRENT_VERSION := 4
const MIN_SUPPORTED_VERSION := 1
const VALID_FACES := ["+x", "-x", "+y", "-y", "+z", "-z"]

static var last_load_error := ""

static func to_dict(source, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var precision := int(data.get("serialization_precision", 4))
	var grid_unit := maxf(float(_read(source, "grid_unit", data.get("grid_unit", 0.5))), 0.0001)
	var hull_class := str(_read(source, "hull_class", _read(source, "hull_id", "")))
	var nodes: Array = _canonical_nodes(_read(source, "nodes", []), precision)
	var edges: Array = _canonical_edges(_read(source, "edges", []), precision)
	var panels: Array = _canonical_panels(_read(source, "panels", []), precision)
	var modules: Array = _canonical_modules(_read(source, "modules", []), precision)
	var links: Array = _canonical_links(_read(source, "links", []), precision)
	var fatigue := _canonical_fatigue(_read(source, "fatigue", {}), precision)
	var result := {
		"version": CURRENT_VERSION,
		"hull_class": hull_class,
		"grid_unit": SkeletonGraph.fixed_float(grid_unit, precision),
		"nodes": nodes,
		"edges": edges,
		"panels": panels,
		"modules": modules,
		"links": links,
		"fatigue": fatigue
	}
	if bool(_read(source, "volumetric", false)):
		result["volumetric"] = true
	var template_id := str(_read(source, "hull_template", ""))
	if not template_id.is_empty():
		result["hull_template"] = template_id
	return result

static func stringify(source, pretty: bool = true, config: Dictionary = {}) -> String:
	var canonical := to_dict(source, config)
	return JSON.stringify(canonical, "\t" if pretty else "")

static func to_storage_dict(source, config: Dictionary = {}) -> Dictionary:
	return {
		"design_id": str(_read(source, "design_id", "")),
		"name": str(_read(source, "name", "Unnamed Design")),
		"blueprint": to_dict(source, config)
	}

static func from_storage_dict(storage: Dictionary, config: Dictionary = {}) -> Dictionary:
	var raw = storage
	var metadata: Dictionary = {}
	if storage.has("blueprint") and storage["blueprint"] is Dictionary:
		raw = storage["blueprint"]
		metadata = storage
	else:
		metadata = storage
	var blueprint := from_dict(raw, config)
	blueprint["design_id"] = str(metadata.get("design_id", _read(raw, "design_id", "")))
	blueprint["name"] = str(metadata.get("name", _read(raw, "name", "Unnamed Design")))
	blueprint["hull_id"] = str(blueprint.get("hull_class", ""))
	return blueprint

static func from_dict(data: Dictionary, config: Dictionary = {}) -> Dictionary:
	last_load_error = ""
	if is_v1_blueprint(data):
		return migrate_v1(data, config)
	if not is_supported(data):
		last_load_error = "Unsupported blueprint version %s." % str(data.get("version", "unknown"))
		return {}
	var validation := validate_payload(data)
	if not bool(validation.get("valid", false)):
		last_load_error = " | ".join(validation.get("errors", []))
		return {}
	var metadata := {
		"design_id": str(data.get("design_id", "")),
		"name": str(data.get("name", "Unnamed Design"))
	}
	var canonical := to_dict(data, config)
	canonical["design_id"] = metadata["design_id"]
	canonical["name"] = metadata["name"]
	canonical["hull_id"] = str(canonical.get("hull_class", ""))
	return canonical

static func is_v1_blueprint(data: Dictionary) -> bool:
	if data.has("assignments"):
		return true
	return int(data.get("version", 0)) == 1

static func is_supported(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	if is_v1_blueprint(data):
		return true
	var version := int(data.get("version", 0))
	if version >= MIN_SUPPORTED_VERSION and version <= CURRENT_VERSION:
		return true
	return version == 0 and data.has("nodes")

static func validate_payload(data: Dictionary, config: Dictionary = {}) -> Dictionary:
	var errors: Array[String] = []
	if data.is_empty():
		errors.append("Blueprint data is empty.")
	elif not is_supported(data):
		errors.append("Unsupported blueprint version %s; supported versions are 1 through %d." % [str(data.get("version", "unknown")), CURRENT_VERSION])
	elif not is_v1_blueprint(data):
		if not data.has("nodes") or not (data.get("nodes", []) is Array):
			errors.append("Blueprint 'nodes' must be an array.")
		if data.has("edges") and not (data.get("edges", []) is Array):
			errors.append("Blueprint 'edges' must be an array.")
		if data.has("panels") and not (data.get("panels", []) is Array):
			errors.append("Blueprint 'panels' must be an array.")
		if data.has("modules") and not (data.get("modules", []) is Array):
			errors.append("Blueprint 'modules' must be an array.")
		if data.has("links") and not (data.get("links", []) is Array):
			errors.append("Blueprint 'links' must be an array.")
		if data.has("fatigue") and not (data.get("fatigue", {}) is Dictionary):
			errors.append("Blueprint 'fatigue' must be an object.")
		if data.has("volumetric") and not (data.get("volumetric") is bool):
			errors.append("Blueprint 'volumetric' must be boolean.")
		if data.has("hull_template") and not (data.get("hull_template") is String):
			errors.append("Blueprint 'hull_template' must be a string.")
		var node_ids: Dictionary = {}
		for raw_node in data.get("nodes", []):
			if not (raw_node is Dictionary):
				errors.append("Blueprint contains a non-object node entry.")
				continue
			var node: Dictionary = raw_node
			var node_id := str(node.get("id", ""))
			if node_id.is_empty():
				errors.append("Blueprint contains a node without an ID.")
			elif node_ids.has(node_id):
				errors.append("Blueprint contains duplicate node ID '%s'." % node_id)
			node_ids[node_id] = true
			var pos = node.get("pos", [])
			if not (pos is Array) or (pos as Array).size() < 3:
				errors.append("Node '%s' has an invalid position." % node_id)
		var edge_ids: Dictionary = {}
		for raw_edge in data.get("edges", []):
			if not (raw_edge is Dictionary):
				errors.append("Blueprint contains a non-object edge entry.")
				continue
			var edge: Dictionary = raw_edge
			var edge_id := str(edge.get("id", ""))
			if edge_id.is_empty() or edge_ids.has(edge_id):
				errors.append("Blueprint contains a missing or duplicate edge ID.")
			edge_ids[edge_id] = true
			if not node_ids.has(str(edge.get("a", ""))) or not node_ids.has(str(edge.get("b", ""))):
				errors.append("Edge '%s' references a missing node." % edge_id)
		for raw_panel in data.get("panels", []):
			if not (raw_panel is Dictionary):
				errors.append("Blueprint contains a non-object panel entry.")
				continue
			var panel: Dictionary = raw_panel
			var face := SkeletonGraph.canonical_face_name(str(panel.get("face", "")))
			if not VALID_FACES.has(face):
				errors.append("Panel '%s' has an invalid face '%s'." % [str(panel.get("id", "")), face])
			if not edge_ids.has(str(panel.get("edge", ""))):
				errors.append("Panel '%s' references a missing edge." % str(panel.get("id", "")))
			if panel.has("shell") and not (panel.get("shell") is bool):
				errors.append("Panel '%s' shell flag must be boolean." % str(panel.get("id", "")))
			if panel.has("surface") and not (panel.get("surface") is String):
				errors.append("Panel '%s' surface must be a string." % str(panel.get("id", "")))
			if panel.has("span"):
				var raw_span = panel.get("span")
				if not (raw_span is float or raw_span is int) or float(raw_span) <= 0.0:
					errors.append("Panel '%s' span must be a positive number." % str(panel.get("id", "")))
			if panel.has("sites") and not (panel.get("sites") is Array):
				errors.append("Panel '%s' sites must be an array." % str(panel.get("id", "")))
		var module_ids: Dictionary = {}
		for raw_module in data.get("modules", []):
			if not (raw_module is Dictionary):
				errors.append("Blueprint contains a non-object module entry.")
				continue
			var module: Dictionary = raw_module
			var module_id := str(module.get("id", ""))
			if module_id.is_empty() or module_ids.has(module_id):
				errors.append("Blueprint contains a missing or duplicate module ID.")
			module_ids[module_id] = true
		var link_ids: Dictionary = {}
		for raw_link in data.get("links", []):
			if not (raw_link is Dictionary):
				errors.append("Blueprint contains a non-object link entry.")
				continue
			var link: Dictionary = raw_link
			var link_id := str(link.get("id", ""))
			if link_id.is_empty() or link_ids.has(link_id):
				errors.append("Blueprint contains a missing or duplicate link ID.")
			link_ids[link_id] = true
			if not module_ids.has(str(link.get("from_part", ""))) or not module_ids.has(str(link.get("to_part", ""))):
				errors.append("Link '%s' references a missing module." % link_id)
			if str(link.get("from_port", "")).is_empty() or str(link.get("to_port", "")).is_empty():
				errors.append("Link '%s' must name both endpoint ports." % link_id)
			var resource_type := str(link.get("resource_type", ""))
			if resource_type != "power" and resource_type != "fuel":
				errors.append("Link '%s' has an invalid resource type '%s'." % [link_id, resource_type])
			var path = link.get("path", [])
			if not (path is Array) or (path as Array).size() < 2:
				errors.append("Link '%s' must carry a path with at least two points." % link_id)
			else:
				for raw_point in path:
					if not (raw_point is Array) or (raw_point as Array).size() < 3:
						errors.append("Link '%s' contains an invalid path point." % link_id)
						break
			if link.has("manual") and not (link.get("manual") is bool):
				errors.append("Link '%s' manual flag must be boolean." % link_id)
	return {"valid": errors.is_empty(), "errors": errors}

static func migrate_v1(payload: Dictionary, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var hull_id := str(payload.get("hull_id", payload.get("hull_class", "")))
	var hull := _find_hull(hull_id)
	var components := _load_components()
	var assignments = payload.get("assignments", {})
	if not (assignments is Dictionary):
		assignments = {}
	var blueprint := create_default_blueprint(hull_id, hull, components, data, assignments)
	blueprint["design_id"] = str(payload.get("design_id", hull_id))
	blueprint["name"] = str(payload.get("name", hull.get("default_name", hull.get("name", "Migrated Design"))))
	blueprint["hull_id"] = hull_id
	return blueprint

static func create_default_blueprint(hull_id: String, hull: Dictionary, components: Dictionary, config: Dictionary = {}, loadout_override: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	if hull.is_empty():
		hull = _find_hull(hull_id)
	if components.is_empty():
		components = _load_components()
	var frame: Dictionary = data.get("default_frames", {}).get(hull_id, {})
	if frame.is_empty():
		return create_empty_blueprint(hull_id, data)
	var grid_unit := MaterialLibrary.get_grid_unit(data)
	var core_id := MaterialLibrary.get_core_node_id(data)
	var graph := SkeletonGraph.new(data)
	graph.hull_class = hull_id
	graph.grid_unit = grid_unit
	graph.add_node(Vector3.ZERO, core_id)

	var stations: Array = frame.get("stations", [])
	var half_height := float(frame.get("half_height", 0.0))
	var top_nodes: Array[String] = []
	var bottom_nodes: Array[String] = []
	var station_top: Dictionary = {}
	var station_bottom: Dictionary = {}
	# Optional bow taper: the last stations shrink vertically so the frame reads
	# as a hull with a bow rather than a rectangular ladder.
	var bow_taper: Array = frame.get("bow_taper", [])
	for station_index in range(stations.size()):
		var raw_station = stations[station_index]
		var x := SkeletonGraph.fixed_float(float(raw_station), int(data.get("serialization_precision", 4)))
		var station_height := half_height
		var from_bow := stations.size() - 1 - station_index
		if from_bow >= 0 and from_bow < bow_taper.size():
			station_height = half_height * float(bow_taper[from_bow])
		var top := graph.add_node(Vector3(x, station_height, 0.0))
		var bottom := graph.add_node(Vector3(x, -station_height, 0.0))
		var top_id := str(top.get("id", ""))
		var bottom_id := str(bottom.get("id", ""))
		top_nodes.append(top_id)
		bottom_nodes.append(bottom_id)
		station_top[x] = top_id
		station_bottom[x] = bottom_id
	if stations.is_empty():
		var top := graph.add_node(Vector3(0.0, half_height, 0.0))
		var bottom := graph.add_node(Vector3(0.0, -half_height, 0.0))
		top_nodes.append(str(top.get("id", "")))
		bottom_nodes.append(str(bottom.get("id", "")))

	var min_station := float(stations[0]) if not stations.is_empty() else 0.0
	var max_station := float(stations[stations.size() - 1]) if not stations.is_empty() else 0.0
	var aft_center_base := graph.add_node(Vector3(min_station, 0.0, 0.0))
	var aft_center := str(aft_center_base.get("id", ""))
	var outer_girder := str(frame.get("outer_girder", "i_beam"))
	var brace_girder := str(frame.get("brace_girder", "cross_brace"))
	var outer_material := str(frame.get("outer_material", "steel"))
	var brace_material := str(frame.get("brace_material", "aluminum"))

	var center_index := _nearest_station_index(stations, 0.0)
	var cut_config: Dictionary = frame.get("structural_cut", {})
	var cut_index := -1
	if bool(cut_config.get("enabled", false)):
		cut_index = center_index - int(cut_config.get("aft_stations", 1))
	var cut_skip_side := str(cut_config.get("skip", "bottom")).to_lower()
	var ring_edges: Array[String] = []
	for index in range(top_nodes.size() - 1):
		var skip_side := cut_skip_side if index == cut_index else ""
		if skip_side != "top":
			var top_edge := graph.add_edge(top_nodes[index], top_nodes[index + 1], outer_material, outer_girder)
			ring_edges.append(str(top_edge.get("id", "")))
		if skip_side != "bottom":
			var bottom_edge := graph.add_edge(bottom_nodes[index], bottom_nodes[index + 1], outer_material, outer_girder)
			ring_edges.append(str(bottom_edge.get("id", "")))
	var vertical_indices: Array[int] = _vertical_indices(stations.size(), int(frame.get("vertical_every", 2)))
	for station_index in vertical_indices:
		graph.add_edge(top_nodes[station_index], bottom_nodes[station_index], outer_material, outer_girder)

	var aft_top_id := top_nodes[0] if not top_nodes.is_empty() else ""
	var aft_bottom_id := bottom_nodes[0] if not bottom_nodes.is_empty() else ""
	if not aft_top_id.is_empty():
		graph.add_edge(aft_center, aft_top_id, brace_material, brace_girder)
	if not aft_bottom_id.is_empty():
		graph.add_edge(aft_center, aft_bottom_id, brace_material, brace_girder)
	if center_index >= 0:
		graph.add_edge(core_id, top_nodes[center_index], brace_material, brace_girder)
		graph.add_edge(core_id, bottom_nodes[center_index], brace_material, brace_girder)

	var panel_material := str(frame.get("panel_material", "steel"))
	var panel_thickness := float(frame.get("panel_thickness", data.get("panel", {}).get("default_thickness", 0.1)))
	var plate_edges: Array[String] = ring_edges.duplicate()
	if not top_nodes.is_empty():
		var aft_vertical := _find_edge_id(graph.edges, top_nodes[0], bottom_nodes[0])
		var fore_vertical := _find_edge_id(graph.edges, top_nodes[top_nodes.size() - 1], bottom_nodes[bottom_nodes.size() - 1])
		for raw_station_edge in graph.edges:
			var candidate: Dictionary = raw_station_edge
			var edge_id := str(candidate.get("id", ""))
			if edge_id == aft_vertical or edge_id == fore_vertical:
				plate_edges.append(edge_id)
		plate_edges.sort()
		for raw_edge in graph.edges:
			var edge: Dictionary = raw_edge
			var edge_id := str(edge.get("id", ""))
			if not plate_edges.has(edge_id):
				continue
			var is_vertical := _is_vertical_edge(edge, graph)
			if is_vertical:
				var a_node := graph.get_node(str(edge.get("a", "")))
				var x := SkeletonGraph.array_to_vector(a_node.get("pos", [])).x
				var face := "+x" if absf(x - max_station) <= absf(x - min_station) else "-x"
				graph.add_panel(edge_id, face, panel_material, panel_thickness)
			else:
				graph.add_panel(edge_id, "+z", panel_material, panel_thickness)
				graph.add_panel(edge_id, "-z", panel_material, panel_thickness)

	var loadout: Dictionary = loadout_override if not loadout_override.is_empty() else hull.get("default_loadout", {})
	var slot_keys: Array[String] = []
	for raw_key in loadout.keys():
		slot_keys.append(str(raw_key))
	slot_keys.sort()
	var category_ordinals: Dictionary = {}
	var top_forward: Array[String] = top_nodes.duplicate()
	top_forward.reverse()
	var top_back: Array[String] = top_nodes.duplicate()
	var bottom_back: Array[String] = bottom_nodes.duplicate()
	var desired_modules: Array[Dictionary] = []
	var module_index := 1
	for slot_key in slot_keys:
		var component_id := str(loadout.get(slot_key, ""))
		var component: Dictionary = components.get(component_id, {})
		if component.is_empty():
			continue
		var category := str(component.get("category", slot_key.get_slice("_", 0)))
		var ordinal := int(category_ordinals.get(category, 0))
		category_ordinals[category] = ordinal + 1
		var node_id := _mount_node_for_category(category, ordinal, core_id, aft_center, top_forward, top_back, bottom_back)
		var face := str(data.get("default_module_normals", {}).get(category, "+x"))
		desired_modules.append({
			"id": "m%03d" % module_index,
			"node": node_id,
			"host_type": "node",
			"host_id": node_id,
			"type": component_id,
			"normal": SkeletonGraph.vector_to_array(SkeletonGraph.face_normal(face))
		})
		module_index += 1
	_solve_module_layout(graph, desired_modules, components, data)

	return to_dict(graph, data)

static func relayout_blueprint(source, components: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var component_map := components if not components.is_empty() else _load_components()
	if source is Dictionary and not is_supported(source):
		return {}
	var canonical := to_dict(source, data)
	var graph := SkeletonGraph.new(data)
	var design := ShipDesign.from_dict(canonical, data)
	if design == null:
		return {}
	graph.load_design(design)
	var desired_modules: Array[Dictionary] = []
	for raw_module in graph.modules:
		if raw_module is Dictionary:
			desired_modules.append((raw_module as Dictionary).duplicate(true))
	_solve_module_layout(graph, desired_modules, component_map, data)
	return to_dict(graph, data)

static func _solve_module_layout(graph: SkeletonGraph, desired_modules: Array[Dictionary], components: Dictionary, data: Dictionary) -> void:
	graph.modules.clear()
	graph.links.clear()
	var node_ids: Array[String] = []
	for raw_node in graph.nodes:
		if raw_node is Dictionary:
			node_ids.append(str((raw_node as Dictionary).get("id", "")))
	node_ids.sort()
	var solver: Dictionary = data.get("layout_solver", {})
	var priority: Array = solver.get("module_priority", [])
	var mount_faces: Array = data.get("mount_normal_options", ["+x", "-x", "+y", "-y", "+z", "-z"])
	var allow_face_fallback := bool(solver.get("allow_face_fallback", true))
	var fallback_to_all_nodes := bool(solver.get("fallback_to_all_nodes", true))
	var ordered_modules: Array[Dictionary] = desired_modules.duplicate(true)
	ordered_modules.sort_custom(func(first, second):
		var first_component: Dictionary = components.get(str(first.get("type", "")), {})
		var second_component: Dictionary = components.get(str(second.get("type", "")), {})
		var first_category := str(first_component.get("category", ""))
		var second_category := str(second_component.get("category", ""))
		var first_rank := priority.find(first_category)
		var second_rank := priority.find(second_category)
		if first_rank != second_rank:
			if first_rank < 0:
				return false
			if second_rank < 0:
				return true
			return first_rank < second_rank
		return str(first.get("id", "")) < str(second.get("id", "")))
	for raw_module in ordered_modules:
		var module: Dictionary = raw_module
		var component_id := str(module.get("type", ""))
		var component: Dictionary = components.get(component_id, {})
		if component.is_empty():
			graph.modules.append(module.duplicate(true))
			continue
		var category := str(component.get("category", ""))
		var default_face := str(data.get("default_module_normals", {}).get(category, "+x"))
		var requested_normal := ModuleMountSystem.parse_normal(module.get("normal", default_face), SkeletonGraph.face_normal(default_face))
		var preferred_face := SkeletonGraph.normal_to_face(requested_normal)
		var faces: Array[String] = [preferred_face]
		if allow_face_fallback:
			for raw_face in mount_faces:
				if not faces.has(str(raw_face)):
					faces.append(str(raw_face))
		var preferred_node := str(module.get("node", module.get("host_id", "")))
		var ordered_nodes: Array[String] = []
		if node_ids.has(preferred_node):
			ordered_nodes.append(preferred_node)
		if fallback_to_all_nodes:
			for node_id in node_ids:
				if not ordered_nodes.has(node_id):
					ordered_nodes.append(node_id)
		var placed := false
		for face in faces:
			for node_id in ordered_nodes:
				var candidate = PlacementRuleEngine.preview_module(graph, component_id, node_id, face, "", data, components)
				if candidate == null or not candidate.valid:
					continue
				var desired_id := str(module.get("id", ""))
				if not desired_id.is_empty():
					candidate.parameters["new_module_id"] = desired_id
				var result = PlacementRuleEngine.commit(graph, candidate, data, components)
				if result.ok:
					placed = true
					break
			if placed:
				break
		if not placed:
			graph.modules.append(module.duplicate(true))
	graph.sort_graph()

static func create_empty_blueprint(hull_id: String, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var graph := SkeletonGraph.new(data)
	graph.hull_class = hull_id
	graph.grid_unit = MaterialLibrary.get_grid_unit(data)
	graph.add_node(Vector3.ZERO, MaterialLibrary.get_core_node_id(data))
	return to_dict(graph, data)

static func _canonical_nodes(raw_nodes, precision: int) -> Array:
	var result: Array = []
	if not (raw_nodes is Array):
		return result
	var sorted: Array = (raw_nodes as Array).duplicate()
	sorted.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for raw in sorted:
		if not (raw is Dictionary):
			continue
		var node: Dictionary = raw
		var pos := SkeletonGraph.array_to_vector(node.get("pos", []))
		var canonical := {
			"id": str(node.get("id", "")),
			"pos": SkeletonGraph.vector_to_array(pos, precision)
		}
		if node.has("orientation"):
			canonical["orientation"] = _canonical_vector_or_face(node.get("orientation"), precision)
		if node.has("sites") and node.get("sites") is Array:
			canonical["sites"] = _canonical_sites(node.get("sites"), precision)
		result.append(canonical)
	return result

static func _canonical_edges(raw_edges, precision: int) -> Array:
	var result: Array = []
	if not (raw_edges is Array):
		return result
	var sorted: Array = (raw_edges as Array).duplicate()
	sorted.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for raw in sorted:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var canonical := {
			"id": str(edge.get("id", "")),
			"a": str(edge.get("a", "")),
			"b": str(edge.get("b", "")),
			"material": str(edge.get("material", "")),
			"girder_type": str(edge.get("girder_type", "")),
			"section_rating": SkeletonGraph.fixed_float(float(edge.get("section_rating", 0.0)), precision)
		}
		if edge.has("orientation"):
			canonical["orientation"] = _canonical_vector_or_face(edge.get("orientation"), precision)
		result.append(canonical)
	return result

static func _canonical_panels(raw_panels, precision: int) -> Array:
	var result: Array = []
	if not (raw_panels is Array):
		return result
	var sorted: Array = (raw_panels as Array).duplicate()
	sorted.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for raw in sorted:
		if not (raw is Dictionary):
			continue
		var panel: Dictionary = raw
		var canonical := {
			"id": str(panel.get("id", "")),
			"edge": str(panel.get("edge", "")),
			"face": SkeletonGraph.canonical_face_name(str(panel.get("face", ""))),
			"material": str(panel.get("material", "")),
			"thickness": SkeletonGraph.fixed_float(float(panel.get("thickness", 0.0)), precision)
		}
		if panel.has("port"):
			canonical["port"] = str(panel.get("port", ""))
		if panel.has("span"):
			canonical["span"] = SkeletonGraph.fixed_float(float(panel.get("span", 1.0)), precision)
		if panel.has("shell"):
			canonical["shell"] = bool(panel.get("shell", false))
		if panel.has("surface") and not str(panel.get("surface", "")).is_empty():
			canonical["surface"] = str(panel.get("surface", ""))
		if panel.has("sites") and panel.get("sites") is Array:
			canonical["sites"] = _canonical_sites(panel.get("sites"), precision)
		result.append(canonical)
	return result

static func _canonical_sites(raw_sites, precision: int) -> Array:
	var result: Array = []
	if not (raw_sites is Array):
		return result
	for raw in raw_sites:
		if not (raw is Dictionary):
			continue
		var site: Dictionary = (raw as Dictionary).duplicate(true)
		for vector_key in ["normal", "position", "world_position", "offset"]:
			if site.has(vector_key):
				if site.get(vector_key) is Array and (site.get(vector_key) as Array).size() >= 3:
					site[vector_key] = SkeletonGraph.vector_to_array(SkeletonGraph.array_to_vector(site.get(vector_key)), precision)
				elif site.get(vector_key) is Vector3:
					site[vector_key] = SkeletonGraph.vector_to_array(site.get(vector_key), precision)
		for numeric_key in ["capacity", "protrusion", "protrusion_fraction", "span"]:
			if site.has(numeric_key):
				site[numeric_key] = SkeletonGraph.fixed_float(float(site.get(numeric_key, 0.0)), precision)
		result.append(site)
	result.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	return result

static func _canonical_modules(raw_modules, precision: int) -> Array:
	var result: Array = []
	if not (raw_modules is Array):
		return result
	var sorted: Array = (raw_modules as Array).duplicate()
	sorted.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for raw in sorted:
		if not (raw is Dictionary):
			continue
		var module: Dictionary = raw
		var normal := ModuleMountSystem.parse_normal(module.get("normal", "+x"))
		var canonical := {
			"id": str(module.get("id", "")),
			"node": str(module.get("node", "")),
			"type": str(module.get("type", "")),
			"normal": SkeletonGraph.vector_to_array(normal, precision)
		}
		if module.has("port"):
			canonical["port"] = str(module.get("port", ""))
		if module.has("port_ordinal"):
			canonical["port_ordinal"] = int(module.get("port_ordinal", 0))
		if module.has("host_type"):
			canonical["host_type"] = str(module.get("host_type", ""))
		if module.has("host_id"):
			canonical["host_id"] = str(module.get("host_id", ""))
		if module.has("host_port"):
			canonical["host_port"] = str(module.get("host_port", ""))
		if module.has("position") and module.get("position") is Array and (module.get("position") as Array).size() >= 3:
			canonical["position"] = SkeletonGraph.vector_to_array(SkeletonGraph.array_to_vector(module.get("position")), precision)
		if module.has("orientation"):
			canonical["orientation"] = _canonical_vector_or_face(module.get("orientation"), precision)
		result.append(canonical)
	return result

static func _canonical_links(raw_links, precision: int) -> Array:
	var result: Array = []
	if not (raw_links is Array):
		return result
	var sorted: Array = (raw_links as Array).duplicate()
	sorted.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for raw in sorted:
		if not (raw is Dictionary):
			continue
		var link: Dictionary = raw
		var path: Array = []
		if link.get("path", []) is Array:
			for raw_point in link.get("path", []):
				if raw_point is Array and (raw_point as Array).size() >= 3:
					path.append(SkeletonGraph.vector_to_array(SkeletonGraph.array_to_vector(raw_point), precision))
		result.append({
			"id": str(link.get("id", "")),
			"from_part": str(link.get("from_part", "")),
			"from_port": str(link.get("from_port", "")),
			"to_part": str(link.get("to_part", "")),
			"to_port": str(link.get("to_port", "")),
			"resource_type": str(link.get("resource_type", "")),
			"path": path,
			"manual": bool(link.get("manual", false))
		})
	return result

static func _canonical_vector_or_face(raw, precision: int):
	if raw is Array and (raw as Array).size() >= 3:
		return SkeletonGraph.vector_to_array(SkeletonGraph.array_to_vector(raw), precision)
	if raw is Vector3:
		return SkeletonGraph.vector_to_array(raw, precision)
	return SkeletonGraph.canonical_face_name(str(raw))

static func _canonical_fatigue(raw_fatigue, precision: int) -> Dictionary:
	var result: Dictionary = {}
	if not (raw_fatigue is Dictionary):
		return result
	var keys: Array[String] = []
	for key in (raw_fatigue as Dictionary).keys():
		keys.append(str(key))
	keys.sort()
	for key in keys:
		result[key] = SkeletonGraph.fixed_float(float(raw_fatigue.get(key, 0.0)), precision)
	return result

static func _read(source, key: String, fallback):
	if source == null:
		return fallback
	if source is Dictionary:
		return (source as Dictionary).get(key, fallback)
	var value = source.get(key)
	return fallback if value == null else value

static func _vertical_indices(station_count: int, vertical_every: int) -> Array[int]:
	var result: Array[int] = []
	if station_count <= 0:
		return result
	var step := maxi(vertical_every, 1)
	for index in range(station_count):
		if index == 0 or index == station_count - 1 or index % step == 0:
			result.append(index)
	return result

static func _nearest_station_index(stations: Array, target: float) -> int:
	if stations.is_empty():
		return -1
	var best_index := 0
	var best_distance := INF
	for index in range(stations.size()):
		var distance := absf(float(stations[index]) - target)
		if distance < best_distance:
			best_distance = distance
			best_index = index
	return best_index

static func _find_edge_id(edges: Array, first_node: String, second_node: String) -> String:
	for raw_edge in edges:
		var edge: Dictionary = raw_edge
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		if (node_a == first_node and node_b == second_node) or (node_a == second_node and node_b == first_node):
			return str(edge.get("id", ""))
	return ""

static func _is_vertical_edge(edge: Dictionary, graph: SkeletonGraph) -> bool:
	var first := graph.get_node(str(edge.get("a", "")))
	var second := graph.get_node(str(edge.get("b", "")))
	if first.is_empty() or second.is_empty():
		return false
	return absf(SkeletonGraph.array_to_vector(first.get("pos", [])).x - SkeletonGraph.array_to_vector(second.get("pos", [])).x) < 0.0001

static func _mount_node_for_category(category: String, ordinal: int, core_id: String, aft_center: String, top_forward: Array[String], top_back: Array[String], bottom_back: Array[String]) -> String:
	match category:
		"engine":
			return aft_center
		"reactor":
			return core_id
		"weapon":
			if not top_forward.is_empty():
				return top_forward[ordinal % top_forward.size()]
			return core_id
		"shield":
			if not top_back.is_empty():
				return top_back[ordinal % top_back.size()]
			return core_id
		"armor":
			if not bottom_back.is_empty():
				return bottom_back[ordinal % bottom_back.size()]
			return core_id
		"utility":
			if not top_back.is_empty():
				return top_back[(ordinal + top_back.size() / 2) % top_back.size()]
			return core_id
		_:
			return core_id

static func _find_hull(hull_id: String) -> Dictionary:
	if not FileAccess.file_exists(HULLS_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(HULLS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	for raw in parsed.get("hulls", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == hull_id:
			return raw
	return {}

static func _load_components() -> Dictionary:
	var result: Dictionary = {}
	if not FileAccess.file_exists(COMPONENTS_PATH):
		return result
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(COMPONENTS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return result
	for raw in parsed.get("components", []):
		if raw is Dictionary:
			result[str((raw as Dictionary).get("id", ""))] = raw
	return result
