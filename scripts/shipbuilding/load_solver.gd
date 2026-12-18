class_name LoadSolver
extends RefCounted

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")

static func solve(source, components: Dictionary, config: Dictionary = {}, combat_config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var precision := int(data.get("serialization_precision", 4))
	var nodes := _index_by_id(_extract(source, "nodes"))
	var edges := _index_by_id(_extract(source, "edges"))
	var module_entries := ModuleMountSystem.resolve_modules(source, components, data)
	var panel_result := PanelSystem.aggregate_panels(source, data, combat_config)
	var network := ResourceNetworkScript.analyze(source, components, data)

	var node_mass: Dictionary = {}
	var node_moment: Dictionary = {}
	for node_id in _sorted_keys(nodes):
		node_mass[node_id] = 0.0
		node_moment[node_id] = Vector3.ZERO
	var module_mass := 0.0
	var module_cost := 0.0
	for entry in module_entries:
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)):
			continue
		var component: Dictionary = entry.get("component", {})
		var mass := float(component.get("mass", 0.0))
		var center: Vector3 = entry.get("center", Vector3.ZERO)
		var node_id := _nearest_node_id(nodes, center)
		if node_id.is_empty() and str(entry.get("host_type", "")) == "node":
			node_id = str(entry.get("host_id", entry.get("node", "")))
		module_mass += mass
		module_cost += float(component.get("cost", 0.0))
		if not node_id.is_empty() and node_mass.has(node_id):
			node_mass[node_id] = float(node_mass.get(node_id, 0.0)) + mass
			node_moment[node_id] = (node_moment.get(node_id, Vector3.ZERO) as Vector3) + center * mass

	var panel_mass_by_edge: Dictionary = {}
	for panel in panel_result.get("panels", []):
		var edge_id := str(panel.get("edge", ""))
		panel_mass_by_edge[edge_id] = float(panel_mass_by_edge.get(edge_id, 0.0)) + float(panel.get("mass", 0.0))

	var edge_mass: Dictionary = {}
	var edge_total_mass: Dictionary = {}
	var edge_midpoint: Dictionary = {}
	var edge_cost: Dictionary = {}
	var edge_effective: Dictionary = {}
	var edge_length: Dictionary = {}
	var edge_mass_total := 0.0
	var edge_cost_total := 0.0
	for edge_id in _sorted_keys(edges):
		var edge: Dictionary = edges[edge_id]
		var first_node: Dictionary = nodes.get(str(edge.get("a", "")), {})
		var second_node: Dictionary = nodes.get(str(edge.get("b", "")), {})
		if first_node.is_empty() or second_node.is_empty():
			continue
		var first_pos := SkeletonGraph.array_to_vector(first_node.get("pos", []))
		var second_pos := SkeletonGraph.array_to_vector(second_node.get("pos", []))
		var length := first_pos.distance_to(second_pos)
		var effective := MaterialLibrary.effective_girder(str(edge.get("girder_type", "")), str(edge.get("material", "")), data)
		var girder_mass := length * float(effective.get("mass_per_length", 0.0))
		var total_edge_mass := girder_mass + float(panel_mass_by_edge.get(edge_id, 0.0))
		edge_length[edge_id] = length
		edge_mass[edge_id] = girder_mass
		edge_total_mass[edge_id] = total_edge_mass
		edge_midpoint[edge_id] = (first_pos + second_pos) * 0.5
		edge_cost[edge_id] = length * float(effective.get("cost_per_length", 0.0))
		edge_effective[edge_id] = effective
		edge_mass_total += girder_mass
		edge_cost_total += float(edge_cost[edge_id])

	var link_mass := float(network.get("link_mass", 0.0))
	var link_cost := float(network.get("link_cost", 0.0))
	var total_mass := edge_mass_total + float(panel_result.get("mass", 0.0)) + module_mass + link_mass
	var ship_com := Vector3.ZERO
	if total_mass > 0.0:
		var total_moment := Vector3.ZERO
		for node_id in _sorted_keys(nodes):
			total_moment += node_moment.get(node_id, Vector3.ZERO)
		for edge_id in _sorted_keys(edges):
			if edge_total_mass.has(edge_id):
				total_moment += (edge_midpoint[edge_id] as Vector3) * float(edge_total_mass[edge_id])
		for raw_link in _extract(source, "links"):
			if not (raw_link is Dictionary):
				continue
			var path: Array = (raw_link as Dictionary).get("path", []) if (raw_link as Dictionary).get("path", []) is Array else []
			if path.size() < 2:
				continue
			var path_length := 0.0
			var path_centroid := Vector3.ZERO
			for index in range(1, path.size()):
				var first := SkeletonGraph.array_to_vector(path[index - 1])
				var second := SkeletonGraph.array_to_vector(path[index])
				var segment_length := first.distance_to(second)
				path_length += segment_length
				path_centroid += (first + second) * 0.5 * segment_length
			if path_length > 0.000001:
				path_centroid /= path_length
				total_moment += path_centroid * (path_length * float(data.get("routing", {}).get("conduit_mass_per_metre", 0.0)))
		ship_com = total_moment / total_mass

	var thrust_sources := ModuleMountSystem.thrust_sources(module_entries)
	var total_thrust := Vector3.ZERO
	for source_entry in thrust_sources:
		total_thrust += source_entry.get("vector", Vector3.ZERO)
	var acceleration := Vector3.ZERO
	if total_mass > 0.0:
		acceleration = total_thrust / total_mass

	var graph_analysis := _spanning_tree(nodes, edges, node_mass, node_moment, edge_total_mass, edge_midpoint, data)
	var subtree_mass: Dictionary = graph_analysis["subtree_mass"]
	var subtree_moment: Dictionary = graph_analysis["subtree_moment"]
	var parent_node: Dictionary = graph_analysis["parent_node"]
	var parent_edge: Dictionary = graph_analysis["parent_edge"]
	var depth: Dictionary = graph_analysis["depth"]
	var tree_edges: Dictionary = graph_analysis["tree_edges"]

	var edge_results: Array[Dictionary] = []
	var overstressed_edges: Array[String] = []
	var marginal_edges: Array[String] = []
	var max_stress_ratio := 0.0
	for edge_id in _sorted_keys(edges):
		if not edge_length.has(edge_id):
			continue
		var edge: Dictionary = edges[edge_id]
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		var child_id := node_b
		var parent_id := node_a
		if tree_edges.has(edge_id):
			var tree_child := str(tree_edges[edge_id])
			child_id = tree_child
			parent_id = str(parent_node.get(child_id, node_a))
		elif int(depth.get(node_a, 0)) > int(depth.get(node_b, 0)) or (int(depth.get(node_a, 0)) == int(depth.get(node_b, 0)) and node_a > node_b):
			child_id = node_a
			parent_id = node_b
		var parent_pos := SkeletonGraph.array_to_vector(nodes[parent_id].get("pos", []))
		var child_pos := SkeletonGraph.array_to_vector(nodes[child_id].get("pos", []))
		var direction := child_pos - parent_pos
		if direction.length_squared() <= 0.000001:
			direction = Vector3.RIGHT
		direction = direction.normalized()

		var downstream_mass := float(subtree_mass.get(child_id, 0.0))
		var downstream_moment: Vector3 = subtree_moment.get(child_id, Vector3.ZERO)
		if tree_edges.has(edge_id):
			downstream_mass += float(edge_total_mass.get(edge_id, 0.0))
			downstream_moment += (edge_midpoint.get(edge_id, Vector3.ZERO) as Vector3) * float(edge_total_mass.get(edge_id, 0.0))
		var downstream_com := child_pos
		if downstream_mass > 0.000001:
			downstream_com = downstream_moment / downstream_mass

		var inertial_force := -acceleration * downstream_mass
		var axial_signed := inertial_force.dot(direction)
		var axial_force := absf(axial_signed)
		var transverse_vector := inertial_force - direction * axial_signed
		var transverse_force := transverse_vector.length()
		var lever_vector := downstream_com - parent_pos
		var lever_arm := absf(lever_vector.dot(direction))
		var bending_moment := transverse_force * lever_arm
		var effective: Dictionary = edge_effective.get(edge_id, {})
		var section_area := maxf(float(effective.get("section_area", 0.0)), 0.000001)
		var section_modulus := maxf(float(effective.get("section_modulus", 0.0)), 0.000001)
		var axial_stress := axial_force / section_area
		var bending_stress := bending_moment / section_modulus
		var stress := axial_stress + bending_stress
		var strength := maxf(float(effective.get("strength_rating", 0.0)), 0.000001)
		var stress_ratio := stress / strength
		var material_id := str(edge.get("material", ""))
		var classification := MaterialLibrary.classify_stress(material_id, stress_ratio, data)
		if classification == "overstressed":
			overstressed_edges.append(edge_id)
		elif classification == "marginal":
			marginal_edges.append(edge_id)
		max_stress_ratio = maxf(max_stress_ratio, stress_ratio)
		edge_results.append({
			"edge_id": edge_id,
			"material": material_id,
			"girder_type": str(edge.get("girder_type", "")),
			"length": SkeletonGraph.fixed_float(float(edge_length[edge_id]), precision),
			"mass": SkeletonGraph.fixed_float(float(edge_mass[edge_id]), precision),
			"panel_mass": float(panel_mass_by_edge.get(edge_id, 0.0)),
			"downstream_mass": downstream_mass,
			"downstream_com": downstream_com,
			"axial_force_signed": axial_signed,
			"axial_load": axial_force,
			"transverse_force": transverse_force,
			"lever_arm": lever_arm,
			"bending_moment": bending_moment,
			"axial_stress": axial_stress,
			"bending_stress": bending_stress,
			"stress": stress,
			"stress_ratio": stress_ratio,
			"strength_rating": strength,
			"stiffness": float(effective.get("stiffness", 0.0)),
			"classification": classification
		})

	var torque := Vector3.ZERO
	var max_off_axis_deg := 0.0
	var off_axis_engines: Array[String] = []
	var physics: Dictionary = data.get("physics", {})
	var off_axis_limit := float(physics.get("off_axis_angle_deg", 180.0))
	for source_entry in thrust_sources:
		var vector: Vector3 = source_entry.get("vector", Vector3.ZERO)
		var origin: Vector3 = source_entry.get("origin", Vector3.ZERO)
		torque += (origin - ship_com).cross(vector)
		if vector.length_squared() > 0.000001:
			var angle := rad_to_deg(Vector3.RIGHT.angle_to(vector.normalized()))
			max_off_axis_deg = maxf(max_off_axis_deg, angle)
			if angle > off_axis_limit:
				off_axis_engines.append(str(source_entry.get("module_id", "")))
	var torque_magnitude := torque.length()
	var torque_threshold := float(physics.get("torque_warning_threshold", INF))
	var core_id := MaterialLibrary.get_core_node_id(data)
	var balance_anchor := Vector3.ZERO
	if nodes.has(core_id):
		balance_anchor = SkeletonGraph.array_to_vector(nodes[core_id].get("pos", []))
	var balance_offset := ship_com.distance_to(balance_anchor)

	var warnings: Array[String] = []
	for edge_id in overstressed_edges:
		var detail := _edge_result(edge_results, edge_id)
		warnings.append("Overstressed girder %s (%s, ratio %.2f)." % [edge_id, str(detail.get("girder_type", "")), float(detail.get("stress_ratio", 0.0))])
	if torque_magnitude > torque_threshold:
		warnings.append("Off-axis thrust induces net torque (%.2f). Align engine mounts and placement." % torque_magnitude)
	if not off_axis_engines.is_empty():
		off_axis_engines.sort()
		warnings.append("Engine mount(s) off-axis: %s." % ", ".join(off_axis_engines))
	var balance_limit := float(physics.get("mass_balance_warning_distance", INF))
	if total_mass > 0.0 and balance_offset > balance_limit:
		warnings.append("Mass is unbalanced: center of mass is %.2f units from core." % balance_offset)

	return {
		"edge_results": edge_results,
		"overstressed_edges": overstressed_edges,
		"marginal_edges": marginal_edges,
		"max_stress_ratio": max_stress_ratio,
		"total_mass": total_mass,
		"edge_mass": edge_mass_total,
		"panel_mass": float(panel_result.get("mass", 0.0)),
		"module_mass": module_mass,
		"link_mass": link_mass,
		"panel_armor": float(panel_result.get("armor", 0.0)),
		"armor_by_facing": panel_result.get("armor_by_facing", {}),
		"panel_result": panel_result,
		"thrust_sources": thrust_sources,
		"total_thrust_vector": total_thrust,
		"acceleration": acceleration,
		"center_of_mass": ship_com,
		"balance_offset": balance_offset,
		"torque": torque,
		"torque_magnitude": torque_magnitude,
		"max_off_axis_deg": max_off_axis_deg,
		"off_axis_engines": off_axis_engines,
		"warnings": warnings,
		"edge_cost": edge_cost_total,
		"panel_cost": float(panel_result.get("cost", 0.0)),
		"module_cost": module_cost,
		"link_cost": link_cost,
		"resolved_modules": module_entries
	}

# Reserved service-life hook: records per-edge fatigue for a future milestone.
# It does not alter derived stats, combat damage, failure, repair, or lifespan yet.
static func accumulate_fatigue(source, load_result: Dictionary, time_delta: float, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var physics: Dictionary = data.get("physics", {})
	var fatigue_config: Dictionary = data.get("fatigue", {})
	var time_weight := float(fatigue_config.get("event_time_weight", 0.0))
	var exponent := maxf(float(fatigue_config.get("stress_exponent", 1.0)), 0.0)
	var aluminum_floor := float(fatigue_config.get("aluminum_floor_ratio", 0.0))
	var clamped_delta := clampf(time_delta, 0.0, float(physics.get("max_fatigue_sample_delta", time_delta)))
	var fatigue: Dictionary = {}
	if source is Dictionary:
		var existing = (source as Dictionary).get("fatigue", {})
		if existing is Dictionary:
			fatigue = (existing as Dictionary).duplicate(true)
	elif source != null:
		var existing = source.get("fatigue")
		if existing is Dictionary:
			fatigue = (existing as Dictionary).duplicate(true)
	var stress_config: Dictionary = data.get("stress", {})
	var epsilon := maxf(float(stress_config.get("zero_load_epsilon", 0.0)), 0.0)
	for raw_result in load_result.get("edge_results", []):
		var edge_result: Dictionary = raw_result
		var edge_id := str(edge_result.get("edge_id", ""))
		var ratio := maxf(float(edge_result.get("stress_ratio", 0.0)), 0.0)
		if ratio <= epsilon:
			continue
		var material := MaterialLibrary.get_material(str(edge_result.get("material", "")), data)
		var has_limit := bool(material.get("has_endurance_limit", false))
		var threshold := float(material.get("endurance_threshold", 0.0))
		if has_limit and ratio < threshold:
			continue
		var weighted_ratio := ratio
		if not has_limit:
			weighted_ratio = maxf(ratio, aluminum_floor)
		var increment := time_weight * clamped_delta * pow(weighted_ratio, exponent)
		var updated := float(fatigue.get(edge_id, 0.0)) + increment
		fatigue[edge_id] = updated
	if source is Dictionary:
		(source as Dictionary)["fatigue"] = fatigue
	elif source != null:
		source.set("fatigue", fatigue)
	return fatigue

static func get_edge_result(load_result: Dictionary, edge_id: String) -> Dictionary:
	return _edge_result(load_result.get("edge_results", []), edge_id)

static func _edge_result(edge_results: Array, edge_id: String) -> Dictionary:
	for raw in edge_results:
		if raw is Dictionary and str((raw as Dictionary).get("edge_id", "")) == edge_id:
			return raw
	return {}

static func _spanning_tree(nodes: Dictionary, edges: Dictionary, node_mass: Dictionary, node_moment: Dictionary, edge_total_mass: Dictionary, edge_midpoint: Dictionary, config: Dictionary) -> Dictionary:
	var adjacency: Dictionary = {}
	for node_id in nodes.keys():
		adjacency[str(node_id)] = []
	for edge_id in _sorted_keys(edges):
		if not edge_total_mass.has(edge_id):
			continue
		var edge: Dictionary = edges[edge_id]
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		adjacency[node_a].append({"to": node_b, "edge": edge_id})
		adjacency[node_b].append({"to": node_a, "edge": edge_id})
	for node_id in adjacency.keys():
		adjacency[node_id].sort_custom(func(first, second):
			if str(first["to"]) == str(second["to"]):
				return str(first["edge"]) < str(second["edge"])
			return str(first["to"]) < str(second["to"])
		)
	var local_mass: Dictionary = {}
	var local_moment: Dictionary = {}
	for node_id in _sorted_keys(nodes):
		local_mass[node_id] = float(node_mass.get(node_id, 0.0))
		local_moment[node_id] = node_moment.get(node_id, Vector3.ZERO)
	var parent_node: Dictionary = {}
	var parent_edge: Dictionary = {}
	var depth: Dictionary = {}
	var tree_edges: Dictionary = {}
	var order: Array[String] = []
	var roots: Array[String] = []
	var core_id := MaterialLibrary.get_core_node_id(config)
	if nodes.has(core_id):
		roots.append(core_id)
	for node_id in _sorted_keys(nodes):
		if not roots.has(node_id):
			roots.append(node_id)
	for root in roots:
		if depth.has(root):
			continue
		parent_node[root] = ""
		parent_edge[root] = ""
		depth[root] = 0
		var queue: Array[String] = [root]
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			order.append(current)
			for raw_neighbor in adjacency.get(current, []):
				var neighbor: Dictionary = raw_neighbor
				var next_id := str(neighbor.get("to", ""))
				if depth.has(next_id):
					continue
				var edge_id := str(neighbor.get("edge", ""))
				depth[next_id] = int(depth[current]) + 1
				parent_node[next_id] = current
				parent_edge[next_id] = edge_id
				tree_edges[edge_id] = next_id
				queue.append(next_id)
	for edge_id in _sorted_keys(edges):
		if tree_edges.has(edge_id) or not edge_total_mass.has(edge_id):
			continue
		var edge: Dictionary = edges[edge_id]
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		var child_id := node_b
		if int(depth.get(node_a, 0)) > int(depth.get(node_b, 0)) or (int(depth.get(node_a, 0)) == int(depth.get(node_b, 0)) and node_a > node_b):
			child_id = node_a
		local_mass[child_id] = float(local_mass.get(child_id, 0.0)) + float(edge_total_mass[edge_id])
		local_moment[child_id] = (local_moment.get(child_id, Vector3.ZERO) as Vector3) + (edge_midpoint[edge_id] as Vector3) * float(edge_total_mass[edge_id])
	var subtree_mass: Dictionary = local_mass.duplicate(true)
	var subtree_moment: Dictionary = local_moment.duplicate(true)
	for index in range(order.size() - 1, -1, -1):
		var node_id := order[index]
		var parent := str(parent_node.get(node_id, ""))
		if parent.is_empty():
			continue
		var edge_id := str(parent_edge.get(node_id, ""))
		var edge_weight := float(edge_total_mass.get(edge_id, 0.0))
		subtree_mass[parent] = float(subtree_mass.get(parent, 0.0)) + float(subtree_mass.get(node_id, 0.0)) + edge_weight
		subtree_moment[parent] = (subtree_moment.get(parent, Vector3.ZERO) as Vector3) + (subtree_moment.get(node_id, Vector3.ZERO) as Vector3) + (edge_midpoint.get(edge_id, Vector3.ZERO) as Vector3) * edge_weight
	return {
		"subtree_mass": subtree_mass,
		"subtree_moment": subtree_moment,
		"parent_node": parent_node,
		"parent_edge": parent_edge,
		"depth": depth,
		"tree_edges": tree_edges
	}

static func _extract(source, key: String) -> Array:
	if source == null:
		return []
	if source is Dictionary:
		var raw = (source as Dictionary).get(key, [])
		return raw if raw is Array else []
	var value = source.get(key)
	return value if value is Array else []

static func _index_by_id(entries: Array) -> Dictionary:
	var result: Dictionary = {}
	for raw in entries:
		if raw is Dictionary:
			result[str((raw as Dictionary).get("id", ""))] = raw
	return result

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in entries.keys():
		result.append(str(key))
	result.sort()
	return result

static func _nearest_node_id(nodes: Dictionary, point: Vector3) -> String:
	var best_id := ""
	var best_distance := INF
	for node_id in _sorted_keys(nodes):
		var node: Dictionary = nodes[node_id]
		var distance := SkeletonGraph.array_to_vector(node.get("pos", [])).distance_to(point)
		if distance < best_distance - 0.000001:
			best_distance = distance
			best_id = str(node_id)
	return best_id
