class_name ConnectivityChecker
extends RefCounted

static func analyze(source, config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(config)
	var core_id := MaterialLibrary.get_core_node_id(data)
	var nodes: Dictionary = _index_by_id(_extract(source, "nodes"))
	var edges: Dictionary = _index_by_id(_extract(source, "edges"))
	var panels: Array = _extract(source, "panels")
	var modules: Array = _extract(source, "modules")

	var core_present := nodes.has(core_id)
	var adjacency: Dictionary = {}
	for node_id in nodes.keys():
		adjacency[str(node_id)] = []
	for edge_id in edges.keys():
		var edge: Dictionary = edges[edge_id]
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		if not nodes.has(node_a) or not nodes.has(node_b):
			continue
		adjacency[node_a].append(node_b)
		adjacency[node_b].append(node_a)
	for node_id in adjacency.keys():
		var neighbors: Array = adjacency[node_id]
		neighbors.sort()

	var reachable: Dictionary = {}
	if core_present:
		var queue: Array[String] = [core_id]
		reachable[core_id] = true
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			for neighbor in adjacency.get(current, []):
				var next_id := str(neighbor)
				if not reachable.has(next_id):
					reachable[next_id] = true
					queue.append(next_id)

	var reachable_nodes: Array[String] = []
	var orphan_nodes: Array[String] = []
	for node_id in _sorted_keys(nodes):
		if reachable.has(node_id):
			reachable_nodes.append(node_id)
		else:
			orphan_nodes.append(node_id)

	var orphan_edges: Array[String] = []
	var invalid_edges: Array[String] = []
	for edge_id in _sorted_keys(edges):
		var edge: Dictionary = edges[edge_id]
		var node_a := str(edge.get("a", ""))
		var node_b := str(edge.get("b", ""))
		if not nodes.has(node_a) or not nodes.has(node_b):
			invalid_edges.append(edge_id)
			orphan_edges.append(edge_id)
		elif not reachable.has(node_a) or not reachable.has(node_b):
			orphan_edges.append(edge_id)

	var orphan_panels: Array[String] = []
	for raw_panel in panels:
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		var panel_id := str(panel.get("id", ""))
		var edge_id := str(panel.get("edge", ""))
		if not edges.has(edge_id) or orphan_edges.has(edge_id):
			orphan_panels.append(panel_id)
	orphan_panels.sort()

	var orphan_modules: Array[String] = []
	for raw_module in modules:
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var module_id := str(module.get("id", ""))
		var node_id := str(module.get("node", ""))
		if not nodes.has(node_id) or not reachable.has(node_id):
			orphan_modules.append(module_id)
	orphan_modules.sort()

	return {
		"core_id": core_id,
		"core_present": core_present,
		"connected": core_present and orphan_nodes.is_empty(),
		"reachable_nodes": reachable_nodes,
		"orphan_nodes": orphan_nodes,
		"orphan_edges": orphan_edges,
		"orphan_panels": orphan_panels,
		"orphan_modules": orphan_modules,
		"invalid_edges": invalid_edges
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
			var entry: Dictionary = raw
			result[str(entry.get("id", ""))] = entry
	return result

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in entries.keys():
		result.append(str(key))
	result.sort()
	return result
