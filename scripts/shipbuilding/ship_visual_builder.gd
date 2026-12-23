class_name ShipVisualBuilder
extends RefCounted

const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")

const DETAIL_FULL := "full"
const DETAIL_REDUCED := "reduced"

const EPSILON := 0.000001

## Single graph-to-visual renderer shared by the shipyard editor, live battle
## ships, and detached sections. Everything is authored in ship-local combat
## space (the same space StructuralGeometry ray-casts against), so what the
## player sees is exactly what combat can hit.
static func build(parent: Node3D, options: Dictionary) -> Dictionary:
	var result := {
		"root": null,
		"edge_nodes": {},
		"panel_nodes": {},
		"module_nodes": {},
		"link_nodes": {},
		"node_nodes": {},
		"weapon_pivots": {},
		"signatures": {},
		"material_cache": {},
		"silhouette_node": null,
		"reused": 0,
		"rebuilt": 0,
		"centroid": Vector3.ZERO,
		"panel_metrics": {},
		"bounds_min": Vector3(INF, INF, INF),
		"bounds_max": Vector3(-INF, -INF, -INF),
		"counts": {"girders": 0, "panels": 0, "modules": 0, "links": 0, "joints": 0, "silhouette": 0}
	}
	if parent == null:
		return result
	var design = options.get("design", null)
	if design == null:
		return result
	var config: Dictionary = options.get("config", {})
	var combat_config: Dictionary = options.get("combat_config", {})
	var components: Dictionary = options.get("components", {})
	var detail := str(options.get("detail", DETAIL_FULL))
	var offset: Vector3 = options.get("offset", Vector3.ZERO)
	var team_color = options.get("team_color", null)
	var selection_type := str(options.get("selection_type", ""))
	var selection_id := str(options.get("selection_id", ""))
	var hover_type := str(options.get("hover_type", ""))
	var hover_id := str(options.get("hover_id", ""))
	var show_nodes := bool(options.get("show_nodes", true))
	var show_panels := bool(options.get("show_panels", true))
	var show_modules := bool(options.get("show_modules", true))
	var show_networks := bool(options.get("show_networks", false))
	var network_scale := maxf(float(options.get("network_scale", 1.0)), 0.1)
	var show_silhouette := bool(options.get("silhouette", false))
	var panel_states: Dictionary = options.get("panel_states", {}) if options.get("panel_states", {}) is Dictionary else {}
	var module_online: Dictionary = options.get("module_online", {}) if options.get("module_online", {}) is Dictionary else {}
	var live_link_states: Dictionary = options.get("link_states", {}) if options.get("link_states", {}) is Dictionary else {}
	var impact_fx_config: Dictionary = combat_config.get("impact_fx", {}) if combat_config.get("impact_fx", {}) is Dictionary else {}
	var scorch_config: Dictionary = impact_fx_config.get("scorch", {}) if impact_fx_config.get("scorch", {}) is Dictionary else {}
	var visuals: Dictionary = MaterialLibraryScript.load_config(config).get("visuals", {})

	var root := Node3D.new()
	root.name = str(options.get("name", "ShipVisuals"))
	parent.add_child(root)
	result["root"] = root

	var metrics: Dictionary = options.get("metrics", {})
	if metrics.is_empty():
		metrics = StructuralGeometryScript.build_metrics(design, config, combat_config)
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})

	for node_id in _sorted_keys(_node_positions(design)):
		var position: Vector3 = _node_positions(design)[node_id]
		_expand_bounds(result, position)

	var centroid := Vector3.ZERO
	var node_positions := _node_positions(design)
	if not node_positions.is_empty():
		for node_id in node_positions.keys():
			centroid += node_positions[node_id]
		centroid /= float(node_positions.size())
	result["centroid"] = centroid
	result["panel_metrics"] = panel_metrics

	var material_cache: Dictionary = {}
	result["material_cache"] = material_cache
	for edge_id in _sorted_keys(edge_metrics):
		var metric: Dictionary = edge_metrics[edge_id]
		var holder := _build_girder(metric, visuals, detail, team_color, offset, material_cache)
		if holder == null:
			continue
		var selected := selection_type == "edge" and selection_id == edge_id
		var hovered := hover_type == "edge" and hover_id == edge_id
		_apply_tint_state(holder, selected, hovered, visuals)
		root.add_child(holder)
		result["edge_nodes"][edge_id] = holder
		result["signatures"]["edge:" + edge_id] = _edge_signature(metric, selected, hovered, team_color)
		result["counts"]["girders"] = int(result["counts"]["girders"]) + 1
		result["rebuilt"] = int(result["rebuilt"]) + 1

	if show_panels:
		for panel_id in _sorted_keys(panel_metrics):
			var metric: Dictionary = panel_metrics[panel_id]
			var panel_state := str(panel_states.get(panel_id, "intact"))
			if panel_state == "destroyed":
				continue
			_expand_panel_bounds(result, metric)
			var holder := _build_panel(metric, visuals, detail, team_color, offset, centroid, material_cache, panel_state, scorch_config)
			if holder == null:
				continue
			var selected := selection_type == "panel" and selection_id == panel_id
			var hovered := hover_type == "panel" and hover_id == panel_id
			_apply_tint_state(holder, selected, hovered, visuals)
			root.add_child(holder)
			result["panel_nodes"][panel_id] = holder
			result["signatures"]["panel:" + panel_id] = _panel_signature(metric, centroid, selected, hovered, team_color, panel_state)
			result["counts"]["panels"] = int(result["counts"]["panels"]) + 1
			result["rebuilt"] = int(result["rebuilt"]) + 1

	var resolved_modules: Array = []
	if show_modules and not components.is_empty():
		resolved_modules = ModuleMountSystemScript.resolve_modules(design, components, config)
		var ordinals: Dictionary = {}
		for raw_module in resolved_modules:
			var module: Dictionary = raw_module
			if not bool(module.get("host_valid", false)) or not bool(module.get("component_valid", false)):
				continue
			var module_id := str(module.get("id", ""))
			var ordinal := _module_ordinal(module, ordinals)
			_expand_module_bounds(result, module, offset)
			var holder := _build_module(module, ordinal, visuals, detail, team_color, offset, material_cache)
			if holder == null:
				continue
			var selected := selection_type == "module" and selection_id == module_id
			var hovered := hover_type == "module" and hover_id == module_id
			var module_is_online := bool(module_online.get(module_id, true))
			_apply_module_tint(holder, selected, hovered, module_is_online, visuals)
			root.add_child(holder)
			result["module_nodes"][module_id] = holder
			result["signatures"]["module:" + module_id] = _module_signature(module, ordinal, selected, hovered, team_color, module_is_online)
			result["counts"]["modules"] = int(result["counts"]["modules"]) + 1
			result["rebuilt"] = int(result["rebuilt"]) + 1
			if str(module.get("category", "")) == "weapon":
				result["weapon_pivots"][module_id] = holder.get_meta("pivot_info", {})

	if show_networks and not components.is_empty():
		for entry in _link_entries(design, components, config, offset, live_link_states, network_scale):
			_expand_link_bounds(result, entry)
			var link_holder := _build_link(entry, material_cache)
			if link_holder == null:
				continue
			root.add_child(link_holder)
			result["link_nodes"][str(entry.get("id", ""))] = link_holder
			result["signatures"]["link:" + str(entry.get("id", ""))] = str(entry.get("signature", ""))
			result["counts"]["links"] = int(result["counts"]["links"]) + 1
			result["rebuilt"] = int(result["rebuilt"]) + 1

	if show_nodes:
		var joint_config: Dictionary = visuals.get("node_joint", {})
		var core_id := MaterialLibraryScript.get_core_node_id(config)
		for node_id in _sorted_keys(node_positions):
			var position: Vector3 = node_positions[node_id] - offset
			var selected := selection_type == "node" and selection_id == node_id
			var hovered := hover_type == "node" and hover_id == node_id
			var color := _joint_color(joint_config, node_id == core_id, selected, hovered, visuals)
			var joint := _make_joint(joint_config, color, detail)
			joint.position = position
			root.add_child(joint)
			result["node_nodes"][node_id] = joint
			result["signatures"]["node:" + node_id] = _node_signature(position, node_id == core_id, selected, hovered)
			result["counts"]["joints"] = int(result["counts"]["joints"]) + 1
			result["rebuilt"] = int(result["rebuilt"]) + 1

	if show_silhouette:
		var silhouette := _build_silhouette(node_positions, visuals, offset)
		if silhouette != null:
			root.add_child(silhouette)
			result["silhouette_node"] = silhouette
			result["signatures"]["silhouette"] = _silhouette_signature(node_positions)
			result["counts"]["silhouette"] = 1
			result["rebuilt"] = int(result["rebuilt"]) + 1

	return result

## Update an existing visual tree in place. Unchanged part holders are reused
## and only parts whose geometry, detail, selection, or hover state changed are
## rebuilt, so committed edits do not recreate the whole ship.
static func refresh(parent: Node3D, previous: Dictionary, options: Dictionary) -> Dictionary:
	if parent == null:
		return build(parent, options)
	var previous_root = previous.get("root", null)
	if not (previous_root is Node3D) or not is_instance_valid(previous_root) or (previous_root as Node3D).get_parent() != parent:
		return build(parent, options)
	var design = options.get("design", null)
	if design == null:
		return build(parent, options)
	var root: Node3D = previous_root
	var result := {
		"root": root,
		"edge_nodes": {},
		"panel_nodes": {},
		"module_nodes": {},
		"link_nodes": {},
		"node_nodes": {},
		"weapon_pivots": {},
		"signatures": {},
		"material_cache": {},
		"silhouette_node": null,
		"reused": 0,
		"rebuilt": 0,
		"bounds_min": Vector3(INF, INF, INF),
		"bounds_max": Vector3(-INF, -INF, -INF),
		"counts": {"girders": 0, "panels": 0, "modules": 0, "links": 0, "joints": 0, "silhouette": 0}
	}
	var config: Dictionary = options.get("config", {})
	var combat_config: Dictionary = options.get("combat_config", {})
	var components: Dictionary = options.get("components", {})
	var detail := str(options.get("detail", DETAIL_FULL))
	var offset: Vector3 = options.get("offset", Vector3.ZERO)
	var team_color = options.get("team_color", null)
	var selection_type := str(options.get("selection_type", ""))
	var selection_id := str(options.get("selection_id", ""))
	var hover_type := str(options.get("hover_type", ""))
	var hover_id := str(options.get("hover_id", ""))
	var show_nodes := bool(options.get("show_nodes", true))
	var show_panels := bool(options.get("show_panels", true))
	var show_modules := bool(options.get("show_modules", true))
	var show_networks := bool(options.get("show_networks", false))
	var network_scale := maxf(float(options.get("network_scale", 1.0)), 0.1)
	var show_silhouette := bool(options.get("silhouette", false))
	var panel_states: Dictionary = options.get("panel_states", {}) if options.get("panel_states", {}) is Dictionary else {}
	var module_online: Dictionary = options.get("module_online", {}) if options.get("module_online", {}) is Dictionary else {}
	var live_link_states: Dictionary = options.get("link_states", {}) if options.get("link_states", {}) is Dictionary else {}
	var impact_fx_config: Dictionary = combat_config.get("impact_fx", {}) if combat_config.get("impact_fx", {}) is Dictionary else {}
	var scorch_config: Dictionary = impact_fx_config.get("scorch", {}) if impact_fx_config.get("scorch", {}) is Dictionary else {}
	var visuals: Dictionary = MaterialLibraryScript.load_config(config).get("visuals", {})
	var previous_signatures: Dictionary = previous.get("signatures", {})
	var material_cache: Dictionary = previous.get("material_cache", {})
	result["material_cache"] = material_cache
	var metrics: Dictionary = options.get("metrics", {})
	if metrics.is_empty():
		metrics = StructuralGeometryScript.build_metrics(design, config, combat_config)
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	var node_positions := _node_positions(design)
	for node_id in _sorted_keys(node_positions):
		_expand_bounds(result, node_positions[node_id])
	var centroid := Vector3.ZERO
	if not node_positions.is_empty():
		for node_id in node_positions.keys():
			centroid += node_positions[node_id]
		centroid /= float(node_positions.size())
	result["centroid"] = centroid
	result["panel_metrics"] = panel_metrics

	var previous_edges: Dictionary = previous.get("edge_nodes", {})
	for edge_id in _sorted_keys(edge_metrics):
		var metric: Dictionary = edge_metrics[edge_id]
		var selected := selection_type == "edge" and selection_id == edge_id
		var hovered := hover_type == "edge" and hover_id == edge_id
		var signature := _edge_signature(metric, selected, hovered, team_color)
		var holder = _take_reusable_holder(previous_edges.get(edge_id, null), str(previous_signatures.get("edge:" + edge_id, "")), signature, root)
		if holder == null:
			holder = _build_girder(metric, visuals, detail, team_color, offset, material_cache)
			if holder == null:
				continue
			_apply_tint_state(holder, selected, hovered, visuals)
			root.add_child(holder)
			result["rebuilt"] = int(result["rebuilt"]) + 1
		else:
			result["reused"] = int(result["reused"]) + 1
		result["edge_nodes"][edge_id] = holder
		result["signatures"]["edge:" + edge_id] = signature
		result["counts"]["girders"] = int(result["counts"]["girders"]) + 1
	_free_stale(previous_edges, result["edge_nodes"], root)

	var previous_panels: Dictionary = previous.get("panel_nodes", {})
	if show_panels:
		for panel_id in _sorted_keys(panel_metrics):
			var metric: Dictionary = panel_metrics[panel_id]
			var panel_state := str(panel_states.get(panel_id, "intact"))
			if panel_state == "destroyed":
				continue
			_expand_panel_bounds(result, metric)
			var selected := selection_type == "panel" and selection_id == panel_id
			var hovered := hover_type == "panel" and hover_id == panel_id
			var signature := _panel_signature(metric, centroid, selected, hovered, team_color, panel_state)
			var holder = _take_reusable_holder(previous_panels.get(panel_id, null), str(previous_signatures.get("panel:" + panel_id, "")), signature, root)
			if holder == null:
				holder = _build_panel(metric, visuals, detail, team_color, offset, centroid, material_cache, panel_state, scorch_config)
				if holder == null:
					continue
				_apply_tint_state(holder, selected, hovered, visuals)
				root.add_child(holder)
				result["rebuilt"] = int(result["rebuilt"]) + 1
			else:
				result["reused"] = int(result["reused"]) + 1
			result["panel_nodes"][panel_id] = holder
			result["signatures"]["panel:" + panel_id] = signature
			result["counts"]["panels"] = int(result["counts"]["panels"]) + 1
	_free_stale(previous_panels, result["panel_nodes"], root)

	var previous_modules: Dictionary = previous.get("module_nodes", {})
	if show_modules and not components.is_empty():
		var resolved_modules: Array = ModuleMountSystemScript.resolve_modules(design, components, config)
		var ordinals: Dictionary = {}
		for raw_module in resolved_modules:
			var module: Dictionary = raw_module
			if not bool(module.get("host_valid", false)) or not bool(module.get("component_valid", false)):
				continue
			var module_id := str(module.get("id", ""))
			var ordinal := _module_ordinal(module, ordinals)
			_expand_module_bounds(result, module, offset)
			var selected := selection_type == "module" and selection_id == module_id
			var hovered := hover_type == "module" and hover_id == module_id
			var module_is_online := bool(module_online.get(module_id, true))
			var signature := _module_signature(module, ordinal, selected, hovered, team_color, module_is_online)
			var holder = _take_reusable_holder(previous_modules.get(module_id, null), str(previous_signatures.get("module:" + module_id, "")), signature, root)
			if holder == null:
				holder = _build_module(module, ordinal, visuals, detail, team_color, offset, material_cache)
				if holder == null:
					continue
				_apply_module_tint(holder, selected, hovered, module_is_online, visuals)
				root.add_child(holder)
				result["rebuilt"] = int(result["rebuilt"]) + 1
			else:
				result["reused"] = int(result["reused"]) + 1
			result["module_nodes"][module_id] = holder
			result["signatures"]["module:" + module_id] = signature
			result["counts"]["modules"] = int(result["counts"]["modules"]) + 1
			if str(module.get("category", "")) == "weapon":
				result["weapon_pivots"][module_id] = holder.get_meta("pivot_info", {})
	_free_stale(previous_modules, result["module_nodes"], root)

	var previous_links: Dictionary = previous.get("link_nodes", {})
	if show_networks and not components.is_empty():
		for entry in _link_entries(design, components, config, offset, live_link_states, network_scale):
			_expand_link_bounds(result, entry)
			var link_id := str(entry.get("id", ""))
			var signature := str(entry.get("signature", ""))
			var holder = _take_reusable_holder(previous_links.get(link_id, null), str(previous_signatures.get("link:" + link_id, "")), signature, root)
			if holder == null:
				holder = _build_link(entry, material_cache)
				if holder == null:
					continue
				root.add_child(holder)
				result["rebuilt"] = int(result["rebuilt"]) + 1
			else:
				result["reused"] = int(result["reused"]) + 1
			result["link_nodes"][link_id] = holder
			result["signatures"]["link:" + link_id] = signature
			result["counts"]["links"] = int(result["counts"]["links"]) + 1
	_free_stale(previous_links, result["link_nodes"], root)

	var previous_nodes: Dictionary = previous.get("node_nodes", {})
	if show_nodes:
		var joint_config: Dictionary = visuals.get("node_joint", {})
		var core_id := MaterialLibraryScript.get_core_node_id(config)
		for node_id in _sorted_keys(node_positions):
			var position: Vector3 = node_positions[node_id] - offset
			var is_core := node_id == core_id
			var selected := selection_type == "node" and selection_id == node_id
			var hovered := hover_type == "node" and hover_id == node_id
			var signature := _node_signature(position, is_core, selected, hovered)
			var joint = _take_reusable_holder(previous_nodes.get(node_id, null), str(previous_signatures.get("node:" + node_id, "")), signature, root)
			if joint == null:
				joint = _make_joint(joint_config, _joint_color(joint_config, is_core, selected, hovered, visuals), detail)
				joint.position = position
				root.add_child(joint)
				result["rebuilt"] = int(result["rebuilt"]) + 1
			else:
				result["reused"] = int(result["reused"]) + 1
			result["node_nodes"][node_id] = joint
			result["signatures"]["node:" + node_id] = signature
			result["counts"]["joints"] = int(result["counts"]["joints"]) + 1
	_free_stale(previous_nodes, result["node_nodes"], root)

	var previous_silhouette = previous.get("silhouette_node", null)
	var silhouette_signature := _silhouette_signature(node_positions)
	if show_silhouette and node_positions.size() >= 3:
		var silhouette = _take_reusable_holder(previous_silhouette, str(previous_signatures.get("silhouette", "")), silhouette_signature, root)
		if silhouette == null:
			silhouette = _build_silhouette(node_positions, visuals, offset)
			if silhouette != null:
				root.add_child(silhouette)
				result["rebuilt"] = int(result["rebuilt"]) + 1
		else:
			result["reused"] = int(result["reused"]) + 1
		if silhouette != null:
			result["silhouette_node"] = silhouette
			result["signatures"]["silhouette"] = silhouette_signature
			result["counts"]["silhouette"] = 1
	elif previous_silhouette is Node3D and is_instance_valid(previous_silhouette) and (previous_silhouette as Node3D).get_parent() == root:
		root.remove_child(previous_silhouette)
		previous_silhouette.queue_free()

	return result

static func _module_ordinal(module: Dictionary, ordinals: Dictionary) -> int:
	var host_type := str(module.get("host_type", "node"))
	var host_id := str(module.get("host_id", module.get("node", "")))
	var host_port := str(module.get("host_port", ""))
	var normal_face := str(module.get("normal_face", ""))
	var key := "%s:%s:%s:%s" % [host_type, host_id, host_port, normal_face]
	var next_ordinal := int(ordinals.get(key, 0))
	var ordinal := int(module.get("port_ordinal", -1))
	if ordinal < 0:
		ordinal = next_ordinal
	ordinals[key] = maxi(next_ordinal, ordinal + 1)
	return ordinal

static func _combat_basis_from_graph(graph_basis: Basis) -> Basis:
	var graph_to_combat := Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))
	return (graph_to_combat * graph_basis).orthonormalized()

static func _expand_panel_bounds(result: Dictionary, metric: Dictionary) -> void:
	var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
	var basis: Basis = metric.get("basis", Basis.IDENTITY)
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var world_half := (basis.x.abs() * half.x + basis.y.abs() * half.y + basis.z.abs() * half.z)
	_expand_bounds(result, center - world_half)
	_expand_bounds(result, center + world_half)

static func _expand_module_bounds(result: Dictionary, module: Dictionary, offset: Vector3) -> void:
	var minimum: Vector3 = module.get("aabb_min", Vector3.ZERO)
	var maximum: Vector3 = module.get("aabb_max", Vector3.ZERO)
	for corner in [
		Vector3(minimum.x, minimum.y, minimum.z), Vector3(minimum.x, minimum.y, maximum.z),
		Vector3(minimum.x, maximum.y, minimum.z), Vector3(minimum.x, maximum.y, maximum.z),
		Vector3(maximum.x, minimum.y, minimum.z), Vector3(maximum.x, minimum.y, maximum.z),
		Vector3(maximum.x, maximum.y, minimum.z), Vector3(maximum.x, maximum.y, maximum.z)
	]:
		_expand_bounds(result, PanelSystemScript.graph_to_combat_vector(corner) - offset)

static func _expand_link_bounds(result: Dictionary, entry: Dictionary) -> void:
	var width := float(entry.get("width", 0.0)) * 0.5
	for raw_point in entry.get("points", []):
		var point: Vector3 = raw_point
		_expand_bounds(result, point - Vector3.ONE * width)
		_expand_bounds(result, point + Vector3.ONE * width)

static func _link_entries(design, components: Dictionary, config: Dictionary, offset: Vector3, live_link_states: Dictionary = {}, network_scale: float = 1.0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if design == null or components.is_empty():
		return result
	var data := MaterialLibraryScript.load_config(config)
	var network: Dictionary = ResourceNetworkScript.analyze(design, components, data)
	var network_visuals: Dictionary = data.get("network_visuals", {})
	var width := maxf(float(network_visuals.get("link_width", 0.075)), 0.015) * maxf(network_scale, 0.1)
	var power_ref := str(network_visuals.get("power_color", "palette:ship.network.power"))
	var fuel_ref := str(network_visuals.get("fuel_color", "palette:ship.network.fuel"))
	var blocked_ref := str(network_visuals.get("blocked_color", "palette:ship.network.blocked"))
	var combined: Array[Dictionary] = []
	for raw_link in network.get("active_links", []):
		if raw_link is Dictionary:
			combined.append({"link": raw_link, "blocked": false})
	for raw_link in network.get("blocked_links", []):
		if raw_link is Dictionary:
			combined.append({"link": raw_link, "blocked": true})
	combined.sort_custom(func(first, second):
		var first_id := str((first.get("link", {}) as Dictionary).get("id", ""))
		var second_id := str((second.get("link", {}) as Dictionary).get("id", ""))
		if first_id != second_id:
			return first_id < second_id
		return bool(first.get("blocked", false)) and not bool(second.get("blocked", false)))
	for raw_entry in combined:
		var raw_link: Dictionary = raw_entry.get("link", {})
		var link_id := str(raw_link.get("id", ""))
		if link_id.is_empty():
			continue
		var blocked := bool(raw_entry.get("blocked", false))
		if live_link_states.has(link_id):
			blocked = str(live_link_states.get(link_id, "active")) != "active"
		var resource_type := str(raw_link.get("resource_type", "power"))
		var points: Array[Vector3] = []
		for raw_point in raw_link.get("path", []):
			points.append(PanelSystemScript.graph_to_combat_vector(SkeletonGraphScript.array_to_vector(raw_point)) - offset)
		if points.size() < 2:
			continue
		var color_ref := blocked_ref if blocked else (fuel_ref if resource_type == "fuel" else power_ref)
		var path_signature := ""
		for point in points:
			path_signature += "%s;" % str(point)
		var signature := "%s|%s|%s|%s|%.4f|%s" % [link_id, resource_type, color_ref, blocked, width, path_signature]
		result.append({
			"id": link_id,
			"resource_type": resource_type,
			"blocked": blocked,
			"points": points,
			"color_ref": color_ref,
			"width": width,
			"signature": signature
		})
	return result

static func _build_link(entry: Dictionary, cache: Dictionary) -> Node3D:
	var color_ref := str(entry.get("color_ref", "palette:ship.network.power"))
	var color := PaletteData.resolve(color_ref, PaletteData.color("ship.network.power"))
	var key := "link|%s" % color_ref
	var material: StandardMaterial3D = cache.get(key, null)
	if material == null:
		material = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.2
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache[key] = material
	var holder := Node3D.new()
	holder.name = "Link_%s" % str(entry.get("id", ""))
	var points: Array = entry.get("points", [])
	var width := maxf(float(entry.get("width", 0.075)), 0.015)
	for index in range(1, points.size()):
		var first: Vector3 = points[index - 1]
		var second: Vector3 = points[index]
		var length := first.distance_to(second)
		if length <= EPSILON:
			continue
		_add_box(holder, Vector3(width, width, length), _segment_transform(first, second), material)
	for index in range(1, points.size() - 1):
		var junction: Vector3 = points[index]
		_add_box(holder, Vector3.ONE * (width * 1.8), Transform3D(Basis.IDENTITY, junction), material)
	return holder

static func _joint_color(joint_config: Dictionary, is_core: bool, selected: bool, hovered: bool, visuals: Dictionary) -> Color:
	if selected:
		return _selection_color(visuals)
	if hovered:
		return PaletteData.color("ship.hover")
	if is_core:
		return PaletteData.resolve(str(joint_config.get("core_color", "palette:ship.joint.core")), PaletteData.color("ship.joint.core"))
	return PaletteData.resolve(str(joint_config.get("color", "palette:ship.joint")), PaletteData.color("ship.joint"))

static func _apply_tint_state(holder: Node3D, selected: bool, hovered: bool, visuals: Dictionary) -> void:
	if holder == null:
		return
	if selected:
		tint_holder(holder, _selection_color(visuals), float(visuals.get("selection", {}).get("emission", 1.0)))
	elif hovered:
		tint_holder(holder, PaletteData.color("ship.hover"), 0.9)

static func _apply_module_tint(holder: Node3D, selected: bool, hovered: bool, module_online: bool, visuals: Dictionary) -> void:
	if holder == null:
		return
	if selected:
		tint_holder(holder, _selection_color(visuals), float(visuals.get("selection", {}).get("emission", 1.0)))
	elif hovered:
		tint_holder(holder, PaletteData.color("ship.hover"), 0.9)
	elif not module_online:
		tint_holder(holder, PaletteData.color("ship.mount.offline"), 0.35)

static func _take_reusable_holder(old_holder, old_signature: String, new_signature: String, root: Node3D):
	if old_holder is Node3D and is_instance_valid(old_holder) and (old_holder as Node3D).get_parent() == root and old_signature == new_signature:
		return old_holder
	if old_holder is Node3D and is_instance_valid(old_holder) and (old_holder as Node3D).get_parent() == root:
		root.remove_child(old_holder)
		old_holder.queue_free()
	return null

static func _free_stale(previous: Dictionary, current: Dictionary, root: Node3D) -> void:
	for raw_id in previous.keys():
		var id := str(raw_id)
		if current.has(id):
			continue
		var old = previous[raw_id]
		if old is Node3D and is_instance_valid(old) and (old as Node3D).get_parent() == root:
			root.remove_child(old)
			old.queue_free()

static func _state_signature(selected: bool, hovered: bool) -> String:
	return "%s%s" % ["1" if selected else "0", "1" if hovered else "0"]

static func _edge_signature(metric: Dictionary, selected: bool, hovered: bool, team_color) -> String:
	var parts := PackedStringArray([
		str(metric.get("a", Vector3.ZERO)),
		str(metric.get("b", Vector3.ZERO)),
		str(metric.get("girder_type", "")),
		str(metric.get("material", "")),
		_state_signature(selected, hovered),
		str(team_color)
	])
	return "|".join(parts)

static func _panel_signature(metric: Dictionary, centroid: Vector3, selected: bool, hovered: bool, team_color, panel_state: String = "intact") -> String:
	var parts := PackedStringArray([
		str(metric.get("center", Vector3.ZERO)),
		str(metric.get("half_extents", Vector3.ZERO)),
		str(metric.get("basis", Basis.IDENTITY)),
		str(metric.get("material", "")),
		str(metric.get("shell", false)),
		str(metric.get("surface", "")),
		str(centroid),
		_state_signature(selected, hovered),
		str(team_color),
		panel_state
	])
	return "|".join(parts)

static func _module_signature(module: Dictionary, ordinal: int, selected: bool, hovered: bool, team_color, module_online: bool = true) -> String:
	var component: Dictionary = module.get("component", {})
	var parts := PackedStringArray([
		str(module.get("id", "")),
		str(module.get("host_type", "")),
		str(module.get("host_id", module.get("node", ""))),
		str(module.get("type", "")),
		str(module.get("category", "")),
		str(module.get("combat_center", Vector3.ZERO)),
		str(module.get("combat_normal", Vector3.ZERO)),
		str(module.get("dimensions", Vector3.ZERO)),
		str(module.get("basis", Basis.IDENTITY)),
		str(ordinal),
		str(component.get("damage", 0.0)),
		_state_signature(selected, hovered),
		str(team_color),
		str(module_online)
	])
	return "|".join(parts)

static func _node_signature(position: Vector3, is_core: bool, selected: bool, hovered: bool) -> String:
	var parts := PackedStringArray([
		str(position),
		str(is_core),
		_state_signature(selected, hovered)
	])
	return "|".join(parts)

static func _silhouette_signature(node_positions: Dictionary) -> String:
	var parts := PackedStringArray()
	for node_id in _sorted_keys(node_positions):
		parts.append("%s=%s" % [node_id, str(node_positions[node_id])])
	return "|".join(parts)

static func combat_to_graph_basis() -> Basis:
	return Basis(Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0))

static func _node_positions(design) -> Dictionary:
	var positions: Dictionary = {}
	if design == null:
		return positions
	for raw_node in design.nodes:
		if raw_node is Dictionary:
			var node: Dictionary = raw_node
			var node_id := str(node.get("id", ""))
			if node_id.is_empty():
				continue
			positions[node_id] = PanelSystemScript.graph_to_combat_vector(SkeletonGraphScript.array_to_vector(node.get("pos", [])))
	return positions

static func _expand_bounds(result: Dictionary, point: Vector3) -> void:
	result["bounds_min"] = (result["bounds_min"] as Vector3).min(point)
	result["bounds_max"] = (result["bounds_max"] as Vector3).max(point)

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for key in entries.keys():
		keys.append(str(key))
	keys.sort()
	return keys

static func _selection_color(visuals: Dictionary) -> Color:
	return PaletteData.resolve(str(visuals.get("selection", {}).get("color", "palette:ship.selection")), PaletteData.color("ship.selection"))

static func _girder_profile(visuals: Dictionary, girder_type: String) -> Dictionary:
	var profiles: Dictionary = visuals.get("girder_profiles", {})
	if profiles.has(girder_type):
		return profiles[girder_type]
	return profiles.get("i_beam", {"shape": "box", "width": 0.2, "depth": 0.2, "color": "palette:ship.girder.i_beam"})

static func _material_treatment(visuals: Dictionary, material_id: String) -> Dictionary:
	var treatments: Dictionary = visuals.get("material_treatments", {})
	if treatments.has(material_id):
		return treatments[material_id]
	return treatments.get("steel", {"tint": "palette:ship.material.steel", "tint_strength": 0.3, "brightness": 0.85, "metallic": 0.7, "roughness": 0.45})

static func girder_color(visuals: Dictionary, girder_type: String, material_id: String, team_color = null) -> Color:
	var profile := _girder_profile(visuals, girder_type)
	var treatment := _material_treatment(visuals, material_id)
	var base := PaletteData.resolve(str(profile.get("color", "palette:ship.girder.i_beam")), PaletteData.color("ship.girder.i_beam"))
	var tint := PaletteData.resolve(str(treatment.get("tint", "palette:ship.material.steel")), PaletteData.color("ship.material.steel"))
	var color := base.lerp(tint, clampf(float(treatment.get("tint_strength", 0.3)), 0.0, 1.0))
	# Adjust value and saturation in HSV so the girder type keeps its hue: a
	# bright aluminum girder must still read as the same girder type as its
	# steel twin, only lighter and shinier.
	var brightness := maxf(float(treatment.get("brightness", 1.0)), 0.0)
	var saturation := maxf(float(treatment.get("saturation", 1.0)), 0.0)
	color = Color.from_hsv(color.h, clampf(color.s * saturation, 0.0, 1.0), clampf(color.v * brightness, 0.0, 1.0), color.a)
	if team_color is Color:
		var strength := clampf(float(visuals.get("team", {}).get("tint_strength", 0.4)), 0.0, 1.0)
		color = color.lerp(team_color, strength)
	return color

static func team_color(config: Dictionary, team: int) -> Color:
	var visuals: Dictionary = MaterialLibraryScript.load_config(config).get("visuals", {})
	var team_config: Dictionary = visuals.get("team", {})
	var fallback := PaletteData.color("ship.team.player") if team == 0 else PaletteData.color("ship.team.enemy")
	var key := "player_color" if team == 0 else "enemy_color"
	var raw := str(team_config.get(key, ""))
	if raw.is_empty():
		return fallback
	return PaletteData.resolve(raw, fallback)

static func team_label_color(visuals: Dictionary, team: int) -> Color:
	var team_config: Dictionary = visuals.get("team", {})
	var fallback := PaletteData.color("ship.team.player.label") if team == 0 else PaletteData.color("ship.team.enemy.label")
	var key := "player_label_color" if team == 0 else "enemy_label_color"
	var raw := str(team_config.get(key, ""))
	if raw.is_empty():
		return fallback
	return PaletteData.resolve(raw, fallback)

static func _material_for(visuals: Dictionary, girder_type: String, material_id: String, team_color, cache: Dictionary) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [girder_type, material_id, str(team_color)]
	if cache.has(key):
		return cache[key]
	var profile := _girder_profile(visuals, girder_type)
	var treatment := _material_treatment(visuals, material_id)
	var material := StandardMaterial3D.new()
	material.albedo_color = girder_color(visuals, girder_type, material_id, team_color)
	material.metallic = clampf(float(treatment.get("metallic", 0.7)), 0.0, 1.0)
	material.roughness = clampf(float(treatment.get("roughness", 0.45)), 0.0, 1.0)
	var emission := float(profile.get("emission", 0.0))
	if team_color is Color:
		emission += float(visuals.get("team", {}).get("emission_strength", 0.0))
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = emission
	cache[key] = material
	return material

static func _build_girder(metric: Dictionary, visuals: Dictionary, detail: String, team_color, offset: Vector3, cache: Dictionary) -> Node3D:
	var a: Vector3 = metric.get("a", Vector3.ZERO)
	var b: Vector3 = metric.get("b", Vector3.ZERO)
	var delta := b - a
	var length := delta.length()
	if length <= EPSILON:
		return null
	var girder_type := str(metric.get("girder_type", "i_beam"))
	var material_id := str(metric.get("material", "steel"))
	var profile := _girder_profile(visuals, girder_type)
	var basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var center: Vector3 = metric.get("center", (a + b) * 0.5)
	var holder := Node3D.new()
	holder.name = "Girder_%s" % str(metric.get("id", ""))
	holder.transform = Transform3D(basis, center - offset)
	var material := _material_for(visuals, girder_type, material_id, team_color, cache)
	var width := maxf(float(profile.get("width", 0.2)), 0.02)
	var depth := maxf(float(profile.get("depth", 0.2)), 0.02)
	var shape := str(profile.get("shape", "box"))
	if detail == DETAIL_REDUCED or shape == "box":
		_add_box(holder, Vector3(length, width, depth), Transform3D.IDENTITY, material)
		return holder
	match shape:
		"i_profile":
			var flange := clampf(float(profile.get("flange", 0.07)), 0.01, depth * 0.45)
			var web := clampf(float(profile.get("web", 0.06)), 0.01, width * 0.9)
			_add_box(holder, Vector3(length, width, flange), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, depth * 0.5 - flange * 0.5)), material)
			_add_box(holder, Vector3(length, width, flange), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5 + flange * 0.5)), material)
			_add_box(holder, Vector3(length, web, maxf(depth - flange * 2.0, 0.01)), Transform3D.IDENTITY, material)
		"lattice":
			var member := clampf(float(profile.get("member", 0.04)), 0.01, width * 0.5)
			var bays := maxi(int(profile.get("bays", 4)), 1)
			_add_box(holder, Vector3(length, member, member), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, depth * 0.5 - member * 0.5)), material)
			_add_box(holder, Vector3(length, member, member), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5 + member * 0.5)), material)
			var bay_length := length / float(bays)
			for index in range(bays):
				var x_start := -length * 0.5 + bay_length * float(index)
				var z_start := depth * 0.5 - member * 0.5
				var z_end := -depth * 0.5 + member * 0.5
				if index % 2 == 1:
					var swap := z_start
					z_start = z_end
					z_end = swap
				var from := Vector3(x_start, 0.0, z_start)
				var to := Vector3(x_start + bay_length, 0.0, z_end)
				_add_box(holder, Vector3(member, member, from.distance_to(to)), _segment_transform(from, to), material)
		"crossed":
			var rod := clampf(float(profile.get("member", 0.038)), 0.01, width * 0.5)
			var half := maxf(width * 0.5 - rod * 0.5, 0.01)
			_add_box(holder, Vector3(length, rod, rod), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(45.0)), Vector3(0.0, half * 0.7071, half * 0.7071)), material)
			_add_box(holder, Vector3(length, rod, rod), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-45.0)), Vector3(0.0, -half * 0.7071, half * 0.7071)), material)
		_:
			_add_box(holder, Vector3(length, width, depth), Transform3D.IDENTITY, material)
	return holder

static func _segment_transform(from: Vector3, to: Vector3) -> Transform3D:
	var delta := to - from
	var length := delta.length()
	if length <= EPSILON:
		return Transform3D(Basis.IDENTITY, from)
	var direction := delta / length
	var up := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := up.cross(direction).normalized()
	var y_axis := direction.cross(x_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis, direction), (from + to) * 0.5)

static func segment_transform(from: Vector3, to: Vector3) -> Transform3D:
	return _segment_transform(from, to)

static func _build_panel(metric: Dictionary, visuals: Dictionary, detail: String, team_color, offset: Vector3, centroid: Vector3, cache: Dictionary, panel_state: String = "intact", scorch_config: Dictionary = {}) -> Node3D:
	var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
	if half.x <= EPSILON or half.y <= EPSILON:
		return null
	var panel_id := str(metric.get("id", ""))
	var is_shell := bool(metric.get("shell", false))
	var surface := str(metric.get("surface", ""))
	var scorched := panel_state == "breached"
	var panel_config: Dictionary = visuals.get("panel", {})
	var thickness := maxf(float(panel_config.get("visual_thickness", 0.09)), float(panel_config.get("min_visual_thickness", 0.045)))
	var half_width := maxf(half.y, 0.04)
	var basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var normal: Vector3 = metric.get("normal", basis.z)
	var outward := (center - centroid).dot(normal) >= 0.0
	var material_id := str(metric.get("material", "steel"))
	var treatment := _material_treatment(visuals, material_id)
	var tags: Array[String] = ["interior"]
	if is_shell:
		tags = ["shell", "enclosure", "cutaway", "explode", "surface_mount"]
	var rest_position := center - offset
	var holder := Node3D.new()
	holder.name = "Panel_%s" % panel_id
	holder.transform = Transform3D(basis, rest_position)
	holder.set_meta("panel_id", panel_id)
	holder.set_meta("shell", is_shell)
	holder.set_meta("surface", surface)
	holder.set_meta("panel_tags", tags.duplicate())
	holder.set_meta("rest_position", rest_position)
	holder.set_meta("explode_normal", normal)
	holder.set_meta("explode_offset", 0.0)
	holder.set_meta("cutaway", is_shell)
	holder.set_meta("surface_mount", is_shell)
	holder.set_meta("panel_span", half.y * 2.0)
	holder.set_meta("panel_state", panel_state)
	holder.set_meta("scorched", scorched)
	var key := "panel|%s|%s|%s|%s" % [material_id, str(outward), str(team_color), str(scorched)]
	var material: StandardMaterial3D = cache.get(key, null)
	if material == null:
		material = StandardMaterial3D.new()
		var base := PaletteData.resolve(str(panel_config.get("outer_color" if outward else "inner_color", "palette:ship.panel.outer")), PaletteData.color("ship.panel.outer"))
		var tint := PaletteData.resolve(str(treatment.get("tint", "palette:ship.material.steel")), PaletteData.color("ship.material.steel"))
		var color := base.lerp(tint, clampf(float(treatment.get("tint_strength", 0.3)) * 0.6, 0.0, 1.0))
		if team_color is Color:
			color = color.lerp(team_color, clampf(float(visuals.get("team", {}).get("tint_strength", 0.4)) * 0.8, 0.0, 1.0))
		material.metallic = clampf(float(panel_config.get("metallic", 0.58)), 0.0, 1.0)
		material.roughness = clampf(float(panel_config.get("roughness", 0.44)), 0.0, 1.0)
		if scorched:
			var scorch_color := PaletteData.resolve(str(scorch_config.get("color", "palette:fx.scorch")), PaletteData.color("fx.scorch"))
			var scorch_strength := clampf(float(scorch_config.get("tint_strength", 0.72)), 0.0, 1.0)
			color = color.lerp(scorch_color, scorch_strength)
			material.metallic = clampf(lerpf(material.metallic, float(scorch_config.get("metallic", 0.22)), scorch_strength), 0.0, 1.0)
			material.roughness = clampf(lerpf(material.roughness, float(scorch_config.get("roughness", 0.86)), scorch_strength), 0.0, 1.0)
		material.albedo_color = color
		cache[key] = material
	var body := _add_box(holder, Vector3(half.x * 2.0, half_width * 2.0, thickness), Transform3D.IDENTITY, material)
	body.set_meta("panel_id", panel_id)
	body.set_meta("shell", is_shell)
	body.set_meta("surface", surface)
	body.set_meta("panel_tags", tags.duplicate())
	body.set_meta("explode_normal", normal)
	body.set_meta("scorched", scorched)
	if outward and detail == DETAIL_FULL and not scorched:
		var skin_thickness := maxf(float(panel_config.get("outer_skin_thickness", 0.014)), 0.004)
		var skin_key := "skin|%s" % str(team_color)
		var skin_material: StandardMaterial3D = cache.get(skin_key, null)
		if skin_material == null:
			skin_material = StandardMaterial3D.new()
			var skin_color := PaletteData.resolve(str(panel_config.get("outer_skin_color", "palette:ship.panel.skin")), PaletteData.color("ship.panel.skin"))
			if team_color is Color:
				skin_color = skin_color.lerp(team_color, 0.35)
			skin_material.albedo_color = skin_color
			skin_material.metallic = 0.75
			skin_material.roughness = 0.22
			skin_material.emission_enabled = true
			skin_material.emission = skin_color
			skin_material.emission_energy_multiplier = 0.35
			cache[skin_key] = skin_material
		var inset := 0.86
		var skin := _add_box(holder, Vector3(half.x * 2.0 * inset, half_width * 2.0 * inset, skin_thickness), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, (thickness + skin_thickness) * 0.5)), skin_material)
		skin.set_meta("panel_id", panel_id)
		skin.set_meta("shell", is_shell)
		skin.set_meta("surface", surface)
		skin.set_meta("panel_tags", tags.duplicate())
		skin.set_meta("explode_normal", normal)
	return holder

static func apply_panel_offsets(result: Dictionary, offsets: Dictionary) -> int:
	var applied := 0
	var panel_nodes: Dictionary = result.get("panel_nodes", {})
	for raw_id in panel_nodes.keys():
		var holder = panel_nodes[raw_id]
		if not (holder is Node3D) or not is_instance_valid(holder):
			continue
		var holder_node: Node3D = holder
		if not bool(holder_node.get_meta("shell", false)):
			continue
		var panel_id := str(raw_id)
		var rest_position: Vector3 = holder_node.get_meta("rest_position", holder_node.position)
		var raw_offset = offsets.get(panel_id, Vector3.ZERO)
		var displacement: Vector3 = raw_offset if raw_offset is Vector3 else Vector3.ZERO
		holder_node.position = rest_position + displacement
		holder_node.set_meta("explode_offset", displacement.length())
		applied += 1
	return applied

static func _build_module(module: Dictionary, ordinal: int, visuals: Dictionary, detail: String, team_color, offset: Vector3, cache: Dictionary) -> Node3D:
	var category := str(module.get("category", "utility"))
	var shapes: Dictionary = visuals.get("modules", {})
	var spec: Dictionary = shapes.get(category, shapes.get("utility", {"shape": "slab", "size": [0.24, 0.24, 0.24], "color": "palette:ship.module.utility"}))
	var size_array: Array = spec.get("size", [0.24, 0.24, 0.24])
	var legacy_size := Vector3(float(size_array[0]), float(size_array[1]), float(size_array[2]))
	var size: Vector3 = module.get("dimensions", legacy_size)
	if size.x <= EPSILON or size.y <= EPSILON or size.z <= EPSILON:
		size = legacy_size
	var color := PaletteData.resolve(str(spec.get("color", "palette:ship.module.utility")), PaletteData.color("ship.module.utility"))
	if team_color is Color and category != "weapon":
		color = color.lerp(team_color, 0.25)
	var key := "module|%s|%s" % [category, str(team_color)]
	var material: StandardMaterial3D = cache.get(key, null)
	if material == null:
		material = StandardMaterial3D.new()
		material.albedo_color = color
		material.metallic = 0.55
		material.roughness = 0.32
		var emission := float(spec.get("emission", 0.0))
		if emission > 0.0:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = emission
		if bool(spec.get("transparent", false)):
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.albedo_color.a = 0.72
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache[key] = material
	var center: Vector3 = module.get("combat_center", module.get("combat_origin", Vector3.ZERO))
	var graph_basis: Basis = module.get("basis", Basis.IDENTITY)
	var holder := Node3D.new()
	holder.name = "Module_%s" % str(module.get("id", ""))
	var holder_basis := _combat_basis_from_graph(graph_basis)
	holder.transform = Transform3D(holder_basis, center - offset)
	var shape := str(spec.get("shape", "slab"))
	var pivot_info := {}
	match shape:
		"octa":
			var mesh := SphereMesh.new()
			mesh.radius = 0.5
			mesh.height = 1.0
			mesh.radial_segments = 4
			mesh.rings = 2
			_add_mesh(holder, mesh, Transform3D(Basis.from_scale(size), Vector3.ZERO), material)
		"cone":
			var mesh := CylinderMesh.new()
			mesh.top_radius = 0.5
			mesh.bottom_radius = 0.12
			mesh.height = 1.0
			mesh.radial_segments = 10
			mesh.rings = 1
			var basis := Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(size.x, size.z, size.y))
			_add_mesh(holder, mesh, Transform3D(basis, Vector3.ZERO), material)
		"dome":
			var mesh := SphereMesh.new()
			mesh.radius = 0.5
			mesh.height = 1.0
			mesh.is_hemisphere = false
			mesh.radial_segments = 12
			mesh.rings = 6
			_add_mesh(holder, mesh, Transform3D(Basis.from_scale(size), Vector3.ZERO), material)
		"turret":
			var base_depth := size.z * 0.50
			var base := _add_box(holder, Vector3(size.x, size.y * 0.56, base_depth), Transform3D(Basis.IDENTITY, Vector3(0.0, -size.y * 0.16, size.z * 0.22)), material)
			var pivot := Node3D.new()
			pivot.name = "MountPivot"
			pivot.position = Vector3(0.0, size.y * 0.06, size.z * 0.14)
			holder.add_child(pivot)
			var barrel_length := maxf(size.z * 0.64, size.z * 0.34)
			var barrel := _add_box(pivot, Vector3(size.x * 0.28, maxf(size.y * 0.30, 0.05), barrel_length), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -barrel_length * 0.42)), material)
			# The holder carries the mount-normal placement, while the pivot's rest
			# basis points the barrel along the combat aim forward. Top/bottom deck
			# mounts aim horizontally (ship-forward) instead of straight up.
			var combat_normal: Vector3 = module.get("combat_normal", Vector3(0.0, 0.0, -1.0))
			var aim_basis := ModuleMountSystem.basis_for_forward(ModuleMountSystem.aim_forward_for_normal(combat_normal))
			pivot_info = {
				"pivot": pivot,
				"base_basis": holder_basis.inverse() * aim_basis,
				"muzzle_offset": Vector3(0.0, 0.0, -barrel_length * 0.92),
				"base_node": base,
				"barrel_node": barrel,
				"holder": holder
			}
			holder.set_meta("pivot_info", pivot_info)
		"mast":
			var mesh := CylinderMesh.new()
			mesh.top_radius = 0.28
			mesh.bottom_radius = 0.5
			mesh.height = 1.0
			mesh.radial_segments = 8
			var basis := Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(size.x, size.z, size.y))
			_add_mesh(holder, mesh, Transform3D(basis, Vector3.ZERO), material)
		"tank":
			var mesh := CylinderMesh.new()
			mesh.top_radius = 0.5
			mesh.bottom_radius = 0.5
			mesh.height = 1.0
			mesh.radial_segments = 14
			mesh.rings = 2
			var basis := Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(size.x, size.z, size.y))
			_add_mesh(holder, mesh, Transform3D(basis, Vector3.ZERO), material)
		_:
			_add_box(holder, size, Transform3D.IDENTITY, material)
	return holder

static func build_part_preview(parent: Node3D, candidate, options: Dictionary = {}) -> Node3D:
	if parent == null or candidate == null or candidate.part == null:
		return null
	var config: Dictionary = options.get("config", {})
	var data := MaterialLibraryScript.load_config(config)
	var combat_config: Dictionary = options.get("combat_config", {})
	if combat_config.is_empty():
		combat_config = ShipCalculator.get_combat_data()
	var components: Dictionary = options.get("components", {})
	var visuals: Dictionary = data.get("visuals", {})
	var temp := ShipDesignScript.new()
	temp.version = SkeletonGraphScript.SCHEMA_VERSION
	temp.grid_unit = maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	temp.hull_id = str(options.get("hull_id", ""))
	temp.hull_class = temp.hull_id
	var preview: Dictionary = candidate.preview
	var kind := str(preview.get("kind", ""))
	var cache: Dictionary = {}
	var part_holder: Node3D = null
	var centroid := Vector3.ZERO
	match kind:
		"girder":
			var a: Vector3 = preview.get("a", Vector3.ZERO)
			var b: Vector3 = preview.get("b", Vector3(0.5, 0.0, 0.0))
			if a.distance_to(b) <= EPSILON:
				return null
			temp.nodes.append(SkeletonGraphScript._make_node("preview_a", a))
			temp.nodes.append(SkeletonGraphScript._make_node("preview_b", b))
			temp.edges.append({
				"id": "preview_edge",
				"a": "preview_a",
				"b": "preview_b",
				"material": str(preview.get("material_id", "steel")),
				"girder_type": str(preview.get("girder_type", "i_beam")),
				"section_rating": 0.0
			})
			centroid = (a + b) * 0.5
			var metrics := StructuralGeometryScript.build_metrics(temp, data, combat_config)
			part_holder = _build_girder(metrics.get("edge_metrics", {}).get("preview_edge", {}), visuals, DETAIL_FULL, null, Vector3.ZERO, cache)
		"panel":
			var a: Vector3 = preview.get("a", Vector3(-0.5, 0.0, 0.0))
			var b: Vector3 = preview.get("b", Vector3(0.5, 0.0, 0.0))
			temp.nodes.append(SkeletonGraphScript._make_node("preview_a", a))
			temp.nodes.append(SkeletonGraphScript._make_node("preview_b", b))
			temp.edges.append({
				"id": "preview_edge",
				"a": "preview_a",
				"b": "preview_b",
				"material": "steel",
				"girder_type": "i_beam",
				"section_rating": 0.0
			})
			temp.panels.append({
				"id": "preview_panel",
				"edge": "preview_edge",
				"face": str(preview.get("face", "+z")),
				"material": str(preview.get("material_id", "steel")),
				"thickness": float(preview.get("thickness", 0.1))
			})
			centroid = PanelSystemScript.graph_to_combat_vector((a + b) * 0.5)
			var metrics := StructuralGeometryScript.build_metrics(temp, data, combat_config)
			part_holder = _build_panel(metrics.get("panel_metrics", {}).get("preview_panel", {}), visuals, DETAIL_FULL, null, Vector3.ZERO, centroid, cache)
		"module":
			var node_id := str(preview.get("node_id", "preview_node"))
			temp.nodes.append(SkeletonGraphScript._make_node(node_id, Vector3.ZERO))
			temp.modules.append({
				"id": "preview_module",
				"node": node_id,
				"type": str(preview.get("component_id", "")),
				"normal": SkeletonGraphScript.vector_to_array(preview.get("normal", Vector3.RIGHT)),
				"port_ordinal": int(preview.get("ordinal", 0))
			})
			var resolved := ModuleMountSystemScript.resolve_modules(temp, components, data)
			if resolved.is_empty():
				return null
			part_holder = _build_module(resolved[0], int(preview.get("ordinal", 0)), visuals, DETAIL_FULL, null, Vector3.ZERO, cache)
			if part_holder != null:
				part_holder.position = Vector3.ZERO
		"node":
			var node_joint: Dictionary = visuals.get("node_joint", {})
			var joint_color := PaletteData.resolve(str(node_joint.get("color", "palette:ship.joint")), PaletteData.color("ship.joint"))
			part_holder = Node3D.new()
			part_holder.add_child(_make_joint(node_joint, joint_color, DETAIL_FULL))
		_:
			return null
	if part_holder == null:
		return null
	var holder := Node3D.new()
	holder.name = "ActualPartPreview"
	holder.basis = combat_to_graph_basis()
	if kind == "module":
		holder.position = candidate.target.get("center", candidate.target.get("position", Vector3.ZERO))
	parent.add_child(holder)
	holder.add_child(part_holder)
	return holder

static func apply_preview_material(holder: Node3D, color: Color, alpha: float, emission: float = 0.35) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	for raw_child in holder.find_children("*", "MeshInstance3D", true, false):
		var instance := raw_child as MeshInstance3D
		if instance == null:
			continue
		var material := StandardMaterial3D.new()
		material.albedo_color = PaletteData.with_alpha(color, alpha)
		material.metallic = 0.35
		material.roughness = 0.38
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _make_joint(joint_config: Dictionary, color: Color, detail: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = maxf(float(joint_config.get("radius", 0.135)), 0.02)
	mesh.height = mesh.radius * 2.0
	mesh.radial_segments = maxi(int(joint_config.get("radial_segments", 12)), 4)
	mesh.rings = maxi(int(joint_config.get("rings", 6)), 2)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.5
	material.roughness = 0.35
	var emission := float(joint_config.get("emission", 0.45))
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

static func _build_silhouette(node_positions: Dictionary, visuals: Dictionary, offset: Vector3) -> Node3D:
	if node_positions.size() < 3:
		return null
	var config: Dictionary = visuals.get("hull_silhouette", {})
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	for node_id in node_positions.keys():
		var point: Vector3 = node_positions[node_id]
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	var extents := maximum - minimum
	# Project onto the ship's two dominant axes so the outline reads as a profile.
	var long_axis := Vector3.FORWARD if extents.z >= extents.x else Vector3.RIGHT
	var vertical_axis := Vector3.UP
	var points_2d: Array[Vector2] = []
	for node_id in node_positions.keys():
		var point: Vector3 = node_positions[node_id]
		points_2d.append(Vector2(point.dot(long_axis), point.dot(vertical_axis)))
	var hull := _convex_hull(points_2d)
	if hull.size() < 3:
		return null
	var holder := Node3D.new()
	holder.name = "HullSilhouette"
	var center := (minimum + maximum) * 0.5
	var width_axis := long_axis.cross(vertical_axis).normalized()
	var fill_mesh := ImmediateMesh.new()
	var fill_material := StandardMaterial3D.new()
	fill_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fill_color := PaletteData.resolve(str(config.get("fill_color", "palette:ship.hull.fill")), PaletteData.color("ship.hull.fill"))
	fill_material.albedo_color = PaletteData.with_alpha(fill_color, float(config.get("fill_alpha", 0.38)))
	fill_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fill_material)
	for index in range(1, hull.size() - 1):
		for corner in [hull[0], hull[index], hull[index + 1]]:
			fill_mesh.surface_add_vertex(_silhouette_point(corner, long_axis, vertical_axis, width_axis, center, offset, 0.0))
	fill_mesh.surface_end()
	var fill_instance := MeshInstance3D.new()
	fill_instance.mesh = fill_mesh
	fill_instance.material_override = fill_material
	fill_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(fill_instance)

	var outline_mesh := ImmediateMesh.new()
	var outline_material := StandardMaterial3D.new()
	outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var outline_color := PaletteData.resolve(str(config.get("outline_color", "palette:ship.hull.outline")), PaletteData.color("ship.hull.outline"))
	outline_material.albedo_color = PaletteData.with_alpha(outline_color, float(config.get("outline_alpha", 0.95)))
	outline_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var band := maxf(float(config.get("outline_width", 0.07)), 0.01)
	var outline_lift := maxf(float(config.get("outline_lift", 0.24)), 0.02)
	outline_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, outline_material)
	for index in range(hull.size()):
		var first: Vector2 = hull[index]
		var second: Vector2 = hull[(index + 1) % hull.size()]
		var edge := (second - first)
		if edge.length() <= EPSILON:
			continue
		var outward := Vector2(edge.y, -edge.x).normalized() * band
		var quad := [first - outward, first + outward, second + outward, second - outward]
		# Draw the outline on both faces so it is never hidden behind the hull
		# panels, whichever side the camera is on.
		for side in [1.0, -1.0]:
			for triangle in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]]:
				for corner in triangle:
					outline_mesh.surface_add_vertex(_silhouette_point(corner, long_axis, vertical_axis, width_axis, center, offset, side * outline_lift))
	outline_mesh.surface_end()
	var outline_instance := MeshInstance3D.new()
	outline_instance.mesh = outline_mesh
	outline_instance.material_override = outline_material
	outline_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(outline_instance)
	return holder

static func _silhouette_point(corner: Vector2, long_axis: Vector3, vertical_axis: Vector3, width_axis: Vector3, center: Vector3, offset: Vector3, lift: float) -> Vector3:
	var point := center + long_axis * corner.x + vertical_axis * corner.y
	return point - offset + width_axis * lift

static func _convex_hull(points: Array[Vector2]) -> Array[Vector2]:
	var sorted := points.duplicate()
	sorted.sort_custom(func(first, second):
		if absf(first.x - second.x) > EPSILON:
			return first.x < second.x
		return first.y < second.y)
	var unique: Array[Vector2] = []
	for point in sorted:
		if unique.is_empty() or unique[unique.size() - 1].distance_to(point) > EPSILON:
			unique.append(point)
	if unique.size() < 3:
		return unique
	var lower: Array[Vector2] = []
	for point in unique:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], point) <= 0.0:
			lower.pop_back()
		lower.append(point)
	var upper: Array[Vector2] = []
	for index in range(unique.size() - 1, -1, -1):
		var point: Vector2 = unique[index]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], point) <= 0.0:
			upper.pop_back()
		upper.append(point)
	lower.pop_back()
	upper.pop_back()
	var hull: Array[Vector2] = []
	hull.append_array(lower)
	hull.append_array(upper)
	return hull

static func _cross(origin: Vector2, first: Vector2, second: Vector2) -> float:
	return (first.x - origin.x) * (second.y - origin.y) - (first.y - origin.y) * (second.x - origin.x)

static func _weapon_scale(spec: Dictionary, module: Dictionary) -> float:
	var scaling: Dictionary = spec.get("damage_scale", {})
	if scaling.is_empty():
		return 1.0
	var component: Dictionary = module.get("component", {})
	var damage := float(component.get("damage", 0.0))
	var value := float(scaling.get("base", 1.0)) + damage * float(scaling.get("per_damage", 0.0))
	return clampf(value, float(scaling.get("min", 0.6)), float(scaling.get("max", 1.8)))

static func _add_box(parent: Node3D, size: Vector3, transform: Transform3D, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(maxf(size.x, 0.005), maxf(size.y, 0.005), maxf(size.z, 0.005))
	return _add_mesh(parent, mesh, transform, material)

static func _add_mesh(parent: Node3D, mesh: Mesh, transform: Transform3D, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.transform = transform
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

static func tint_holder(holder: Node3D, color: Color, emission: float) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	for child in holder.get_children():
		if child is MeshInstance3D:
			var material := StandardMaterial3D.new()
			material.albedo_color = color
			material.metallic = 0.4
			material.roughness = 0.3
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = emission
			(child as MeshInstance3D).material_override = material
		elif child is Node3D:
			tint_holder(child, color, emission)
