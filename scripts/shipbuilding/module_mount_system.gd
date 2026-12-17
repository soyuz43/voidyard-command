class_name ModuleMountSystem
extends RefCounted

static func resolve_modules(source, components: Dictionary, config: Dictionary = {}) -> Array[Dictionary]:
	var data := MaterialLibrary.load_config(config)
	var nodes: Dictionary = {}
	for raw_node in _extract(source, "nodes"):
		if raw_node is Dictionary:
			nodes[str((raw_node as Dictionary).get("id", ""))] = raw_node
	var raw_modules: Array = _extract(source, "modules").duplicate()
	raw_modules.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	var result: Array[Dictionary] = []
	for raw_module in raw_modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var module_id := str(module.get("id", ""))
		var node_id := str(module.get("node", ""))
		var component_id := str(module.get("type", ""))
		var component: Dictionary = components.get(component_id, {})
		var category := str(component.get("category", ""))
		var node: Dictionary = nodes.get(node_id, {})
		var origin := Vector3.ZERO
		if not node.is_empty():
			origin = SkeletonGraph.array_to_vector(node.get("pos", []))
		var default_face := str(data.get("default_module_normals", {}).get(category, "+x"))
		var normal := parse_normal(module.get("normal", default_face), SkeletonGraph.face_normal(default_face))
		var combat_normal := PanelSystem.graph_to_combat_vector(normal)
		var combat_origin := PanelSystem.graph_to_combat_vector(origin)
		result.append({
			"id": module_id,
			"node": node_id,
			"type": component_id,
			"category": category,
			"component": component,
			"port": str(module.get("port", "")),
			"port_ordinal": int(module.get("port_ordinal", -1)),
			"origin": origin,
			"normal": normal,
			"normal_face": SkeletonGraph.normal_to_face(normal),
			"normal_array": SkeletonGraph.vector_to_array(normal),
			"combat_origin": combat_origin,
			"combat_normal": combat_normal,
			"node_valid": not node.is_empty(),
			"component_valid": not component.is_empty(),
			"thrust": float(component.get("thrust", 0.0)) if category == "engine" else 0.0,
			"thrust_vector": normal * float(component.get("thrust", 0.0)) if category == "engine" else Vector3.ZERO
		})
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
