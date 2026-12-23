class_name StructuralGeometry
extends RefCounted

const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const EPSILON := 0.000001
const KIND_PANEL := "panel"
const KIND_EDGE := "edge"
const KIND_MODULE := "module"

static func build_metrics(design, data: Dictionary, combat: Dictionary, components: Dictionary = {}) -> Dictionary:
	var node_combat: Dictionary = {}
	if design != null:
		for raw_node in design.nodes:
			if raw_node is Dictionary:
				var node: Dictionary = raw_node
				node_combat[str(node.get("id", ""))] = PanelSystemScript.graph_to_combat_vector(
					SkeletonGraphScript.array_to_vector(node.get("pos", []))
				)
	var panel_metrics := _build_panel_metrics(design, data, combat, node_combat)
	var edge_metrics := _build_edge_metrics(design, data, combat, node_combat, panel_metrics)
	var module_metrics := _build_module_metrics(design, data, combat, components)
	return {"edge_metrics": edge_metrics, "panel_metrics": panel_metrics, "module_metrics": module_metrics}

static func cast_ray(
		edge_metrics: Dictionary,
		panel_metrics: Dictionary,
		panel_states: Dictionary,
		active_edge_ids: Dictionary,
		origin: Vector3,
		direction: Vector3,
		max_distance: float,
		impact_arc: String = "",
		module_metrics: Dictionary = {},
		module_states: Dictionary = {}
	) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	if direction.length_squared() <= EPSILON or max_distance < 0.0:
		return hits
	var ray_direction := direction.normalized()
	for edge_id in _sorted_keys(edge_metrics):
		if not active_edge_ids.has(edge_id):
			continue
		var metric: Dictionary = edge_metrics[edge_id]
		var hit := ray_obb(
			origin,
			ray_direction,
			metric.get("center", Vector3.ZERO),
			metric.get("basis", Basis.IDENTITY),
			metric.get("half_extents", Vector3.ZERO),
			max_distance
		)
		if not hit.is_empty():
			hit["kind"] = KIND_EDGE
			hit["id"] = edge_id
			hit["metric"] = metric
			hits.append(hit)
	for panel_id in _sorted_keys(panel_metrics):
		if str(panel_states.get(panel_id, "intact")) == "destroyed":
			continue
		var metric: Dictionary = panel_metrics[panel_id]
		if not active_edge_ids.has(str(metric.get("edge", ""))):
			continue
		var hit := ray_obb(
			origin,
			ray_direction,
			metric.get("center", Vector3.ZERO),
			metric.get("basis", Basis.IDENTITY),
			metric.get("half_extents", Vector3.ZERO),
			max_distance
		)
		if not hit.is_empty():
			hit["kind"] = KIND_PANEL
			hit["id"] = panel_id
			hit["metric"] = metric
			hits.append(hit)
	for module_id in _sorted_keys(module_metrics):
		if not module_states.is_empty() and str(module_states.get(module_id, "intact")) == "destroyed":
			continue
		var metric: Dictionary = module_metrics[module_id]
		var hit := ray_obb(
			origin,
			ray_direction,
			metric.get("center", Vector3.ZERO),
			metric.get("basis", Basis.IDENTITY),
			metric.get("half_extents", Vector3.ZERO),
			max_distance
		)
		if not hit.is_empty():
			hit["kind"] = KIND_MODULE
			hit["id"] = module_id
			hit["metric"] = metric
			hits.append(hit)
	hits.sort_custom(func(first, second):
		var first_distance := float(first.get("distance", 0.0))
		var second_distance := float(second.get("distance", 0.0))
		if absf(first_distance - second_distance) > 0.0001:
			return first_distance < second_distance
		var first_priority := _kind_tie_priority(str(first.get("kind", "")))
		var second_priority := _kind_tie_priority(str(second.get("kind", "")))
		if first_priority != second_priority:
			return first_priority < second_priority
		if not impact_arc.is_empty():
			var first_arc := str((first.get("metric", {}) as Dictionary).get("primary_arc", ""))
			var second_arc := str((second.get("metric", {}) as Dictionary).get("primary_arc", ""))
			var first_match := first_arc == impact_arc
			var second_match := second_arc == impact_arc
			if first_match != second_match:
				return first_match
		return str(first.get("id", "")) < str(second.get("id", ""))
	)
	return hits

static func _kind_tie_priority(kind: String) -> int:
	if kind == KIND_PANEL:
		return 0
	if kind == KIND_MODULE:
		return 1
	return 2

static func ray_obb(
		origin: Vector3,
		direction: Vector3,
		center: Vector3,
		basis: Basis,
		half_extents: Vector3,
		max_distance: float
	) -> Dictionary:
	if half_extents.x <= EPSILON or half_extents.y <= EPSILON or half_extents.z <= EPSILON:
		return {}
	var inverse := basis.transposed()
	var local_origin := inverse * (origin - center)
	var local_direction := inverse * direction
	var t_min := 0.0
	var t_max := max_distance
	var normal_axis := -1
	var normal_sign := 1.0
	for axis in range(3):
		var origin_value := local_origin[axis]
		var direction_value := local_direction[axis]
		var half_extent := half_extents[axis]
		if absf(direction_value) <= EPSILON:
			if origin_value < -half_extent or origin_value > half_extent:
				return {}
			continue
		var first := (-half_extent - origin_value) / direction_value
		var second := (half_extent - origin_value) / direction_value
		var near_value := minf(first, second)
		var far_value := maxf(first, second)
		if near_value > t_min:
			t_min = near_value
			normal_axis = axis
			normal_sign = -1.0 if direction_value > 0.0 else 1.0
		t_max = minf(t_max, far_value)
		if t_min > t_max:
			return {}
	if t_min > max_distance or t_max < 0.0:
		return {}
	var local_normal := Vector3.ZERO
	if normal_axis >= 0:
		local_normal[normal_axis] = normal_sign
	return {
		"distance": t_min,
		"exit_distance": t_max,
		"position": origin + direction * t_min,
		"normal": (basis * local_normal).normalized() if local_normal.length_squared() > EPSILON else -direction
	}

static func panel_corners(metric: Dictionary) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var basis: Basis = metric.get("basis", Basis.IDENTITY)
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
	var local_corners: Array[Vector3] = [
		Vector3(-half.x, -half.y, 0.0),
		Vector3(half.x, -half.y, 0.0),
		Vector3(half.x, half.y, 0.0),
		Vector3(-half.x, half.y, 0.0)
	]
	for local_corner in local_corners:
		result.append(center + basis * local_corner)
	return result

static func nearest_edge_to_ray(
		edge_metrics: Dictionary,
		active_edge_ids: Dictionary,
		origin: Vector3,
		direction: Vector3,
		max_distance: float
	) -> Dictionary:
	if direction.length_squared() <= EPSILON or max_distance <= 0.0:
		return {}
	var ray_direction := direction.normalized()
	var best_id := ""
	var best_distance := INF
	for edge_id in _sorted_keys(edge_metrics):
		if not active_edge_ids.has(edge_id):
			continue
		var metric: Dictionary = edge_metrics[edge_id]
		var distance := _ray_segment_distance(origin, ray_direction, metric.get("a", Vector3.ZERO), metric.get("b", Vector3.ZERO))
		if distance <= max_distance and distance < best_distance:
			best_distance = distance
			best_id = edge_id
	if best_id.is_empty():
		return {}
	return {"edge_id": best_id, "distance": best_distance}

static func _ray_segment_distance(origin: Vector3, direction: Vector3, a: Vector3, b: Vector3) -> float:
	var segment := b - a
	var segment_length := segment.length()
	if segment_length <= EPSILON:
		var offset := a - origin
		var along := maxf(0.0, offset.dot(direction))
		return (offset - direction * along).length()
	var segment_dir := segment / segment_length
	var w0 := origin - a
	var b_dot := direction.dot(segment_dir)
	var d := direction.dot(w0)
	var e := segment_dir.dot(w0)
	var denominator := 1.0 - b_dot * b_dot
	var ray_t := 0.0
	var segment_ratio := 0.0
	if absf(denominator) <= EPSILON:
		segment_ratio = clampf(e / segment_length, 0.0, 1.0)
	else:
		ray_t = maxf(0.0, (b_dot * e - d) / denominator)
		segment_ratio = clampf((e - b_dot * d) / denominator, 0.0, 1.0) / segment_length
		ray_t = maxf(0.0, direction.dot(a + segment * segment_ratio - origin))
	return (origin + direction * ray_t).distance_to(a + segment * segment_ratio)

static func _build_panel_metrics(design, data: Dictionary, combat: Dictionary, node_combat: Dictionary) -> Dictionary:
	var metrics: Dictionary = {}
	if design == null:
		return metrics
	var edge_by_id: Dictionary = {}
	for raw_edge in design.edges:
		if raw_edge is Dictionary:
			edge_by_id[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var panel_config: Dictionary = data.get("panel", {})
	var span := maxf(float(panel_config.get("span", 0.0)), EPSILON)
	var offset := float(panel_config.get("offset", 0.0))
	var structural: Dictionary = combat.get("structural", {})
	var armor_class_scale := float(structural.get("penetration", {}).get("armor_class_scale", 0.0))
	for raw_panel in design.panels:
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		var panel_id := str(panel.get("id", ""))
		var edge_id := str(panel.get("edge", ""))
		var edge: Dictionary = edge_by_id.get(edge_id, {})
		if edge.is_empty():
			continue
		var a_id := str(edge.get("a", ""))
		var b_id := str(edge.get("b", ""))
		if not node_combat.has(a_id) or not node_combat.has(b_id):
			continue
		var a: Vector3 = node_combat[a_id]
		var b: Vector3 = node_combat[b_id]
		var edge_vector := b - a
		var edge_length := edge_vector.length()
		if edge_length <= EPSILON:
			continue
		var edge_dir := edge_vector / edge_length
		var normal_graph := SkeletonGraphScript.face_normal(str(panel.get("face", "")))
		var normal_combat := PanelSystemScript.graph_to_combat_vector(normal_graph)
		var normal_ortho := normal_combat - edge_dir * normal_combat.dot(edge_dir)
		if normal_ortho.length_squared() <= EPSILON:
			continue
		normal_ortho = normal_ortho.normalized()
		var width_dir := normal_ortho.cross(edge_dir)
		if width_dir.length_squared() <= EPSILON:
			continue
		width_dir = width_dir.normalized()
		var thickness := maxf(float(panel.get("thickness", 0.0)), 0.0)
		var panel_span := maxf(float(panel.get("span", span)), EPSILON)
		var material_id := str(panel.get("material", ""))
		var material := MaterialLibraryScript.get_material(material_id, data)
		var armor_class := thickness * float(material.get("panel_armor_density", 0.0)) * armor_class_scale
		var properties := MaterialLibraryScript.panel_properties(material_id, thickness, edge_length, data, panel_span)
		var center := (a + b) * 0.5 + normal_ortho * (offset + thickness * 0.5)
		var size := Vector3(edge_length, panel_span, maxf(thickness, EPSILON))
		var arc_weights := PanelSystemScript.arc_weights_for_normal(normal_graph, combat, data)
		var primary_arc := ""
		var best_weight := -INF
		for arc_id in arc_weights.keys():
			if float(arc_weights[arc_id]) > best_weight:
				best_weight = float(arc_weights[arc_id])
				primary_arc = str(arc_id)
		metrics[panel_id] = {
			"id": panel_id,
			"edge": edge_id,
			"face": str(panel.get("face", "")),
			"material": material_id,
			"thickness": thickness,
			"span": panel_span,
			"shell": bool(panel.get("shell", false)),
			"surface": str(panel.get("surface", "")),
			"armor_class": armor_class,
			"armor_rating": float(properties.get("armor", 0.0)),
			"mass": float(properties.get("mass", 0.0)),
			"length": edge_length,
			"center": center,
			"basis": Basis(edge_dir, width_dir, normal_ortho),
			"half_extents": size * 0.5,
			"normal": normal_ortho,
			"edge_dir": edge_dir,
			"width_dir": width_dir,
			"arc_weights": arc_weights,
			"primary_arc": primary_arc
		}
	return metrics

static func _build_edge_metrics(
		design,
		data: Dictionary,
		combat: Dictionary,
		node_combat: Dictionary,
		panel_metrics: Dictionary
	) -> Dictionary:
	var metrics: Dictionary = {}
	if design == null:
		return metrics
	var structural: Dictionary = combat.get("structural", {})
	var geometry: Dictionary = structural.get("geometry", {})
	var radius_multiplier := float(geometry.get("edge_hit_radius_multiplier", 1.0))
	var envelope_factor := float(geometry.get("edge_panel_hit_envelope_factor", 1.0))
	var panel_span := maxf(float(data.get("panel", {}).get("span", 0.0)), 0.0)
	var panels_by_edge: Dictionary = {}
	for panel_id in _sorted_keys(panel_metrics):
		var panel_metric: Dictionary = panel_metrics[panel_id]
		var edge_id := str(panel_metric.get("edge", ""))
		if not panels_by_edge.has(edge_id):
			panels_by_edge[edge_id] = []
		(panels_by_edge[edge_id] as Array).append(panel_metric)
	for raw_edge in design.edges:
		if not (raw_edge is Dictionary):
			continue
		var edge: Dictionary = raw_edge
		var edge_id := str(edge.get("id", ""))
		var a_id := str(edge.get("a", ""))
		var b_id := str(edge.get("b", ""))
		if not node_combat.has(a_id) or not node_combat.has(b_id):
			continue
		var a: Vector3 = node_combat[a_id]
		var b: Vector3 = node_combat[b_id]
		var edge_vector := b - a
		var length := edge_vector.length()
		if length <= EPSILON:
			continue
		var edge_dir := edge_vector / length
		var effective := MaterialLibraryScript.effective_girder(
			str(edge.get("girder_type", "")),
			str(edge.get("material", "")),
			data
		)
		var base_half := maxf(float(effective.get("visual_thickness", 0.0)) * 0.5 * radius_multiplier, EPSILON)
		var reference_normal := Vector3.ZERO
		for raw_panel_metric in panels_by_edge.get(edge_id, []):
			var candidate: Vector3 = (raw_panel_metric as Dictionary).get("normal", Vector3.ZERO)
			var orthogonal := candidate - edge_dir * candidate.dot(edge_dir)
			if orthogonal.length_squared() > EPSILON:
				reference_normal = orthogonal.normalized()
				break
		var width_half := base_half
		var basis: Basis
		if reference_normal.length_squared() > EPSILON:
			var width_dir := reference_normal.cross(edge_dir)
			if width_dir.length_squared() <= EPSILON:
				basis = _basis_along_x(edge_dir)
				reference_normal = basis.z
			else:
				width_dir = width_dir.normalized()
				basis = Basis(edge_dir, width_dir, reference_normal)
			width_half = maxf(base_half, panel_span * 0.5 * envelope_factor)
		else:
			basis = _basis_along_x(edge_dir)
			reference_normal = basis.z
		var size := Vector3(length, width_half * 2.0, base_half * 2.0)
		metrics[edge_id] = {
			"id": edge_id,
			"a": a,
			"b": b,
			"material": str(edge.get("material", "")),
			"girder_type": str(edge.get("girder_type", "")),
			"center": (a + b) * 0.5,
			"basis": basis,
			"half_extents": size * 0.5,
			"size": size,
			"length": length,
			"edge_dir": edge_dir,
			"reference_normal": reference_normal
		}
	return metrics

static func _build_module_metrics(design, data: Dictionary, combat: Dictionary, components: Dictionary) -> Dictionary:
	var metrics: Dictionary = {}
	if design == null:
		return metrics
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var resolved := ModuleMountSystemScript.resolve_modules(design, component_map, data)
	for raw_entry in resolved:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)):
			continue
		var module_id := str(entry.get("id", ""))
		if module_id.is_empty():
			continue
		var center: Vector3 = entry.get("combat_center", Vector3.ZERO)
		var basis: Basis = entry.get("basis", Basis.IDENTITY)
		var combat_basis := Basis(
			PanelSystemScript.graph_to_combat_vector(basis.x),
			PanelSystemScript.graph_to_combat_vector(basis.y),
			PanelSystemScript.graph_to_combat_vector(basis.z)
		)
		var dimensions: Vector3 = entry.get("dimensions", Vector3.ONE * 0.5)
		var half_extents := Vector3(
			maxf(dimensions.x * 0.5, EPSILON),
			maxf(dimensions.y * 0.5, EPSILON),
			maxf(dimensions.z * 0.5, EPSILON)
		)
		var graph_normal: Vector3 = entry.get("normal", Vector3.RIGHT)
		var arc_weights := PanelSystemScript.arc_weights_for_normal(graph_normal, combat, data)
		var primary_arc := ""
		var best_weight := -INF
		for arc_id in arc_weights.keys():
			if float(arc_weights[arc_id]) > best_weight:
				best_weight = float(arc_weights[arc_id])
				primary_arc = str(arc_id)
		metrics[module_id] = {
			"id": module_id,
			"module_id": module_id,
			"node": str(entry.get("node", "")),
			"type": str(entry.get("type", "")),
			"category": str(entry.get("category", "")),
			"center": center,
			"basis": combat_basis,
			"half_extents": half_extents,
			"dimensions": dimensions,
			"normal": PanelSystemScript.graph_to_combat_vector(graph_normal),
			"arc_weights": arc_weights,
			"primary_arc": primary_arc
		}
	return metrics

static func _basis_along_x(direction: Vector3) -> Basis:
	var x_axis := direction.normalized() if direction.length_squared() > EPSILON else Vector3.RIGHT
	var reference := Vector3.UP
	if absf(x_axis.dot(reference)) > 0.95:
		reference = Vector3.RIGHT
	var z_axis := x_axis.cross(reference)
	if z_axis.length_squared() <= EPSILON:
		z_axis = x_axis.cross(Vector3.FORWARD)
	z_axis = z_axis.normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis)

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in entries.keys():
		result.append(str(key))
	result.sort()
	return result
