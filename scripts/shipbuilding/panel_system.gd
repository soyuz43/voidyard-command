class_name PanelSystem
extends RefCounted

const COMBAT_DATA_PATH := "res://data/combat.json"
static var _combat_cache: Dictionary = {}

static func graph_to_combat_vector(value: Vector3) -> Vector3:
	return Vector3(value.z, value.y, -value.x)

static func panel_normal(panel: Dictionary) -> Vector3:
	return SkeletonGraph.face_normal(str(panel.get("face", "")))

static func panel_metrics(panel: Dictionary, edge: Dictionary, nodes: Dictionary, config: Dictionary = {}) -> Dictionary:
	var edge_id := str(panel.get("edge", ""))
	var material_id := str(panel.get("material", ""))
	var thickness := float(panel.get("thickness", 0.0))
	var length := 0.0
	var center := Vector3.ZERO
	if not edge.is_empty():
		var first: Dictionary = nodes.get(str(edge.get("a", "")), {})
		var second: Dictionary = nodes.get(str(edge.get("b", "")), {})
		if not first.is_empty() and not second.is_empty():
			var first_pos := SkeletonGraph.array_to_vector(first.get("pos", []))
			var second_pos := SkeletonGraph.array_to_vector(second.get("pos", []))
			length = first_pos.distance_to(second_pos)
			center = (first_pos + second_pos) * 0.5
	var span := maxf(float(panel.get("span", config.get("panel", {}).get("span", 1.0))), 0.0)
	var properties := MaterialLibrary.panel_properties(material_id, thickness, length, config, span)
	var normal := panel_normal(panel)
	return {
		"id": str(panel.get("id", "")),
		"edge": edge_id,
		"face": str(panel.get("face", "")),
		"material": material_id,
		"thickness": thickness,
		"length": length,
		"center": center,
		"normal": normal,
		"normal_array": SkeletonGraph.vector_to_array(normal),
		"mass": float(properties.get("mass", 0.0)),
		"armor": float(properties.get("armor", 0.0)),
		"cost": float(properties.get("cost", 0.0)),
		"area": float(properties.get("area", 0.0)),
		"span": span,
		"color": str(properties.get("color", "palette:ship.material.steel"))
	}

static func aggregate_panels(source, config: Dictionary = {}, combat_config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var combat := _combat_data(combat_config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var edges: Dictionary = {}
	for raw_edge in _extract(source, "edges"):
		if raw_edge is Dictionary:
			edges[str((raw_edge as Dictionary).get("id", ""))] = raw_edge
	var raw_panels: Array = _extract(source, "panels").duplicate()
	raw_panels.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	var metrics: Array[Dictionary] = []
	var armor_by_facing: Dictionary = {}
	for raw_arc in combat.get("defense", {}).get("arcs", []):
		armor_by_facing[str((raw_arc as Dictionary).get("id", ""))] = 0.0
	var total_mass := 0.0
	var total_armor := 0.0
	var total_cost := 0.0
	var total_area := 0.0
	for raw_panel in raw_panels:
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		var edge: Dictionary = edges.get(str(panel.get("edge", "")), {})
		var entry := panel_metrics(panel, edge, nodes, data)
		var weights := arc_weights_for_normal(entry["normal"], combat, data)
		entry["arc_weights"] = weights
		var panel_armor := float(entry["armor"])
		for arc_id in weights.keys():
			armor_by_facing[arc_id] = float(armor_by_facing.get(arc_id, 0.0)) + panel_armor * float(weights[arc_id])
		total_mass += float(entry["mass"])
		total_armor += panel_armor
		total_cost += float(entry["cost"])
		total_area += float(entry["area"])
		metrics.append(entry)
	return {
		"panels": metrics,
		"panel_count": metrics.size(),
		"mass": total_mass,
		"armor": total_armor,
		"cost": total_cost,
		"area": total_area,
		"armor_by_facing": armor_by_facing
	}

static func arc_weights_for_normal(graph_normal: Vector3, combat_config: Dictionary, config: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	var arcs: Array = combat_config.get("defense", {}).get("arcs", [])
	for raw_arc in arcs:
		result[str((raw_arc as Dictionary).get("id", ""))] = 0.0
	if arcs.is_empty() or graph_normal.length_squared() <= 0.000001:
		return result
	var normal := graph_normal.normalized()
	var absolute := normal.abs()
	if absolute.y > maxf(absolute.x, absolute.z):
		var share := float(MaterialLibrary.load_config(config).get("panel", {}).get("vertical_armor_share", 0.0))
		for arc_id in result.keys():
			result[arc_id] = share
		return result
	var combat_normal := graph_to_combat_vector(normal)
	var angle_deg := rad_to_deg(atan2(combat_normal.x, -combat_normal.z))
	var best_id := ""
	var best_difference := INF
	for raw_arc in arcs:
		var arc: Dictionary = raw_arc
		var center := float(arc.get("center_deg", 0.0))
		var difference := absf(wrapf(angle_deg - center, -180.0, 180.0))
		if difference < best_difference:
			best_difference = difference
			best_id = str(arc.get("id", ""))
	if not best_id.is_empty():
		result[best_id] = 1.0
	return result

static func _extract(source, key: String) -> Array:
	if source == null:
		return []
	if source is Dictionary:
		var raw = (source as Dictionary).get(key, [])
		return raw if raw is Array else []
	var value = source.get(key)
	return value if value is Array else []

static func _combat_data(combat_config: Dictionary = {}) -> Dictionary:
	if not combat_config.is_empty():
		return combat_config
	if _combat_cache.is_empty() and FileAccess.file_exists(COMBAT_DATA_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(COMBAT_DATA_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			_combat_cache = parsed
	return _combat_cache
