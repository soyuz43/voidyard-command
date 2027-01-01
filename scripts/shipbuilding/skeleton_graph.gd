class_name SkeletonGraph
extends RefCounted

const SCHEMA_VERSION := 4
const FACE_VECTORS := {
	"+x": Vector3(1.0, 0.0, 0.0),
	"-x": Vector3(-1.0, 0.0, 0.0),
	"+y": Vector3(0.0, 1.0, 0.0),
	"-y": Vector3(0.0, -1.0, 0.0),
	"+z": Vector3(0.0, 0.0, 1.0),
	"-z": Vector3(0.0, 0.0, -1.0)
}

var version: int = SCHEMA_VERSION
var hull_class: String = ""
var grid_unit: float = 0.5
var nodes: Array[Dictionary] = []
var edges: Array[Dictionary] = []
var panels: Array[Dictionary] = []
var modules: Array[Dictionary] = []
var links: Array[Dictionary] = []
var fatigue: Dictionary = {}
var volumetric: bool = false
var hull_template: String = ""
var config: Dictionary = {}

func _init(p_config: Dictionary = {}) -> void:
	config = MaterialLibrary.load_config(p_config)
	grid_unit = MaterialLibrary.get_grid_unit(config)

func load_design(design) -> void:
	if design == null:
		return
	version = maxi(int(design.version), SCHEMA_VERSION)
	hull_class = str(design.hull_id)
	grid_unit = maxf(float(design.grid_unit), 0.0001)
	nodes = _duplicate_dict_array(design.nodes)
	edges = _duplicate_dict_array(design.edges)
	panels = _duplicate_dict_array(design.panels)
	modules = _duplicate_dict_array(design.modules)
	links = _duplicate_dict_array(design.links if design.links is Array else [])
	fatigue = design.fatigue.duplicate(true)
	volumetric = bool(design.volumetric)
	hull_template = str(design.hull_template)

func apply_to_design(design) -> void:
	if design == null:
		return
	design.version = SCHEMA_VERSION
	design.grid_unit = grid_unit
	design.nodes = _duplicate_dict_array(nodes)
	design.edges = _duplicate_dict_array(edges)
	design.panels = _duplicate_dict_array(panels)
	design.modules = _duplicate_dict_array(modules)
	design.links = _duplicate_dict_array(links)
	design.fatigue = fatigue.duplicate(true)
	design.volumetric = volumetric
	design.hull_template = hull_template
	design.hull_id = hull_class
	design.hull_class = hull_class

func _duplicate_dict_array(source: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw in source:
		if raw is Dictionary:
			result.append((raw as Dictionary).duplicate(true))
	return result

func add_node(position: Vector3, node_id: String = "") -> Dictionary:
	var snapped := snap_position(position, grid_unit, int(config.get("serialization_precision", 4)))
	if node_id.is_empty():
		node_id = next_id("n", nodes)
	if has_node(node_id):
		return {}
	var node := _make_node(node_id, snapped)
	_insert_sorted(nodes, node)
	return node

func add_node_exact(position: Vector3, node_id: String = "") -> Dictionary:
	var precision := int(config.get("serialization_precision", 4))
	var rounded := fixed_float(position.x, precision)
	var snapped := Vector3(
		rounded,
		fixed_float(position.y, precision),
		fixed_float(position.z, precision)
	)
	if node_id.is_empty():
		node_id = next_id("n", nodes)
	if has_node(node_id):
		return {}
	var node := _make_node(node_id, snapped)
	_insert_sorted(nodes, node)
	return node

func add_edge(node_a: String, node_b: String, material_id: String, girder_type: String, edge_id: String = "") -> Dictionary:
	if node_a == node_b or not has_node(node_a) or not has_node(node_b):
		return {}
	if edge_id.is_empty():
		edge_id = next_id("e", edges)
	if has_edge(edge_id):
		return {}
	var length := edge_length_for_nodes(node_a, node_b)
	var limits: Dictionary = config.get("limits", {})
	if length < float(limits.get("min_edge_length", 0.0)) - 0.0001 or length > float(limits.get("max_edge_length", INF)) + 0.0001:
		return {}
	if MaterialLibrary.effective_girder(girder_type, material_id, config).is_empty():
		return {}
	var effective := MaterialLibrary.effective_girder(girder_type, material_id, config)
	var edge := {
		"id": edge_id,
		"a": node_a,
		"b": node_b,
		"material": material_id,
		"girder_type": girder_type,
		"section_rating": float(effective.get("strength_rating", 0.0))
	}
	_insert_sorted(edges, edge)
	return edge

func add_panel(edge_id: String, face: String, material_id: String, thickness: float, panel_id: String = "") -> Dictionary:
	if not has_edge(edge_id):
		return {}
	var canonical_face := canonical_face_name(face)
	if not FACE_VECTORS.has(canonical_face):
		return {}
	if MaterialLibrary.get_material(material_id, config).is_empty():
		return {}
	var panel_config: Dictionary = config.get("panel", {})
	var clamped_thickness := clampf(
		thickness,
		float(panel_config.get("min_thickness", 0.0)),
		float(panel_config.get("max_thickness", thickness))
	)
	if panel_id.is_empty():
		panel_id = next_id("p", panels)
	if has_panel(panel_id):
		return {}
	var panel := {
		"id": panel_id,
		"edge": edge_id,
		"face": canonical_face,
		"material": material_id,
		"thickness": clamped_thickness
	}
	_insert_sorted(panels, panel)
	return panel

func add_module(node_id: String, component_id: String, normal: Vector3 = Vector3.ZERO, module_id: String = "") -> Dictionary:
	return add_module_on_host("node", node_id, component_id, normal, "", "", module_id)

func add_module_on_host(host_type: String, host_id: String, component_id: String, normal: Vector3 = Vector3.ZERO, host_port: String = "", port: String = "", module_id: String = "") -> Dictionary:
	var resolved_host_type := host_type.to_lower()
	var host_valid := false
	match resolved_host_type:
		"node":
			host_valid = has_node(host_id)
		"edge":
			host_valid = has_edge(host_id)
		"panel":
			host_valid = has_panel(host_id)
		"module":
			host_valid = has_module(host_id)
		_:
			host_valid = false
	if not host_valid:
		return {}
	if module_id.is_empty():
		module_id = next_id("m", modules)
	if has_module(module_id):
		return {}
	var resolved_normal := normal
	if resolved_normal.length_squared() <= 0.000001:
		resolved_normal = Vector3(1.0, 0.0, 0.0)
	resolved_normal = resolved_normal.normalized()
	var module := {
		"id": module_id,
		"node": host_id if resolved_host_type == "node" else "",
		"type": component_id,
		"normal": vector_to_array(resolved_normal),
		"host_type": resolved_host_type,
		"host_id": host_id
	}
	if not host_port.is_empty():
		module["host_port"] = host_port
	if not port.is_empty():
		module["port"] = port
	modules.append(module)
	sort_graph()
	return module

func add_link(
		from_part: String,
		from_port: String,
		to_part: String,
		to_port: String,
		resource_type: String,
		path: Array,
		manual: bool = false,
		link_id: String = ""
	) -> Dictionary:
	if from_part.is_empty() or to_part.is_empty() or from_port.is_empty() or to_port.is_empty():
		return {}
	if resource_type.is_empty() or not (path is Array) or (path as Array).size() < 2:
		return {}
	if link_id.is_empty():
		link_id = next_id("l", links)
	if has_link(link_id):
		return {}
	var normalized_path: Array = []
	for raw_point in path:
		normalized_path.append(vector_to_array(array_to_vector(raw_point)))
	var link := {
		"id": link_id,
		"from_part": from_part,
		"from_port": from_port,
		"to_part": to_part,
		"to_port": to_port,
		"resource_type": resource_type,
		"path": normalized_path,
		"manual": manual
	}
	links.append(link)
	sort_graph()
	return link

func delete_node(node_id: String, protect_core: bool = true) -> bool:
	if protect_core and node_id == MaterialLibrary.get_core_node_id(config):
		return false
	if not has_node(node_id):
		return false
	var edge_ids: Array[String] = []
	for edge in edges.duplicate():
		if str(edge.get("a", "")) == node_id or str(edge.get("b", "")) == node_id:
			edge_ids.append(str(edge.get("id", "")))
	for edge_id in edge_ids:
		delete_edge(edge_id)
	for module in modules.duplicate():
		if str(module.get("node", "")) == node_id:
			delete_module(str(module.get("id", "")))
	for index in range(nodes.size()):
		if str(nodes[index].get("id", "")) == node_id:
			nodes.remove_at(index)
			break
	sort_graph()
	return true

func delete_edge(edge_id: String) -> bool:
	if not has_edge(edge_id):
		return false
	for panel in panels.duplicate():
		if str(panel.get("edge", "")) == edge_id:
			delete_panel(str(panel.get("id", "")))
	for module in modules.duplicate():
		if str(module.get("host_type", "")) == "edge" and str(module.get("host_id", "")) == edge_id:
			delete_module(str(module.get("id", "")))
	for index in range(edges.size()):
		if str(edges[index].get("id", "")) == edge_id:
			edges.remove_at(index)
			break
	sort_graph()
	return true

func delete_panel(panel_id: String) -> bool:
	for module in modules.duplicate():
		if str(module.get("host_type", "")) == "panel" and str(module.get("host_id", "")) == panel_id:
			delete_module(str(module.get("id", "")))
	for index in range(panels.size()):
		if str(panels[index].get("id", "")) == panel_id:
			panels.remove_at(index)
			sort_graph()
			return true
	return false

func delete_module(module_id: String) -> bool:
	for index in range(modules.size()):
		if str(modules[index].get("id", "")) == module_id:
			for child in modules.duplicate():
				if str(child.get("host_type", "")) == "module" and str(child.get("host_id", "")) == module_id:
					delete_module(str(child.get("id", "")))
			modules.remove_at(index)
			var kept_links: Array[Dictionary] = []
			for link in links:
				if str(link.get("from_part", "")) == module_id or str(link.get("to_part", "")) == module_id:
					continue
				kept_links.append(link)
			links = kept_links
			sort_graph()
			return true
	return false

func _insert_sorted(records: Array[Dictionary], record: Dictionary) -> void:
	var record_id := str(record.get("id", ""))
	var low := 0
	var high := records.size()
	while low < high:
		var middle := (low + high) >> 1
		if str((records[middle] as Dictionary).get("id", "")) < record_id:
			low = middle + 1
		else:
			high = middle
	records.insert(low, record)

func _already_sorted(records: Array[Dictionary]) -> bool:
	var previous := ""
	for record in records:
		var record_id := str(record.get("id", ""))
		if record_id < previous:
			return false
		previous = record_id
	return true

## Records stay sorted by id as they are added (ids are unique), so the
## explicit sort only pays for arrays something appended to out of band.
func sort_graph() -> void:
	if not _already_sorted(nodes):
		nodes.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	if not _already_sorted(edges):
		edges.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	if not _already_sorted(panels):
		panels.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	if not _already_sorted(modules):
		modules.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	if not _already_sorted(links):
		links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))

func has_node(node_id: String) -> bool:
	for node in nodes:
		if str(node.get("id", "")) == node_id:
			return true
	return false

func has_edge(edge_id: String) -> bool:
	for edge in edges:
		if str(edge.get("id", "")) == edge_id:
			return true
	return false

func has_panel(panel_id: String) -> bool:
	for panel in panels:
		if str(panel.get("id", "")) == panel_id:
			return true
	return false

func has_module(module_id: String) -> bool:
	for module in modules:
		if str(module.get("id", "")) == module_id:
			return true
	return false

func has_link(link_id: String) -> bool:
	for link in links:
		if str(link.get("id", "")) == link_id:
			return true
	return false

func get_node(node_id: String) -> Dictionary:
	for node in nodes:
		if str(node.get("id", "")) == node_id:
			return node
	return {}

func get_edge(edge_id: String) -> Dictionary:
	for edge in edges:
		if str(edge.get("id", "")) == edge_id:
			return edge
	return {}

func get_link(link_id: String) -> Dictionary:
	for link in links:
		if str(link.get("id", "")) == link_id:
			return link
	return {}

func node_map() -> Dictionary:
	var result: Dictionary = {}
	for node in nodes:
		result[str(node.get("id", ""))] = node
	return result

func edge_map() -> Dictionary:
	var result: Dictionary = {}
	for edge in edges:
		result[str(edge.get("id", ""))] = edge
	return result

func edge_length_for_nodes(node_a: String, node_b: String) -> float:
	var first := get_node(node_a)
	var second := get_node(node_b)
	if first.is_empty() or second.is_empty():
		return 0.0
	return array_to_vector(first.get("pos", [0.0, 0.0, 0.0])).distance_to(array_to_vector(second.get("pos", [0.0, 0.0, 0.0])))

static func _make_node(node_id: String, snapped_position: Vector3) -> Dictionary:
	return {
		"id": node_id,
		"pos": vector_to_array(snapped_position)
	}

static func next_id(prefix: String, entries: Array, existing_extra: Array = []) -> String:
	var highest := 0
	for raw in entries:
		if raw is Dictionary:
			var entry_id := str((raw as Dictionary).get("id", ""))
			if entry_id.begins_with(prefix):
				var suffix := entry_id.substr(prefix.length())
				if suffix.is_valid_int():
					highest = maxi(highest, int(suffix))
	for raw_id in existing_extra:
		var entry_id := str(raw_id)
		if entry_id.begins_with(prefix):
			var suffix := entry_id.substr(prefix.length())
			if suffix.is_valid_int():
				highest = maxi(highest, int(suffix))
	return "%s%03d" % [prefix, highest + 1]

static func snap_position(position: Vector3, unit: float, precision: int = 4) -> Vector3:
	var safe_unit := maxf(unit, 0.0001)
	var snapped := Vector3(
		roundf(position.x / safe_unit) * safe_unit,
		roundf(position.y / safe_unit) * safe_unit,
		roundf(position.z / safe_unit) * safe_unit
	)
	return Vector3(fixed_float(snapped.x, precision), fixed_float(snapped.y, precision), fixed_float(snapped.z, precision))

static func fixed_float(value: float, precision: int = 4) -> float:
	var factor := pow(10.0, float(maxi(precision, 0)))
	var rounded := roundf(value * factor) / factor
	if absf(rounded) <= 0.0000001:
		return 0.0
	return rounded

static func vector_to_array(value: Vector3, precision: int = 4) -> Array:
	return [fixed_float(value.x, precision), fixed_float(value.y, precision), fixed_float(value.z, precision)]

static func array_to_vector(value) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO

static func canonical_face_name(face: String) -> String:
	return face.strip_edges().to_lower()

static func face_normal(face: String) -> Vector3:
	return FACE_VECTORS.get(canonical_face_name(face), Vector3.ZERO)

static func normal_to_face(normal: Vector3) -> String:
	if normal.length_squared() <= 0.000001:
		return "+x"
	var best_face := "+x"
	var best_dot := -INF
	for face in FACE_VECTORS.keys():
		var dot_value := normal.normalized().dot(FACE_VECTORS[face])
		if dot_value > best_dot:
			best_dot = dot_value
			best_face = face
	return best_face
