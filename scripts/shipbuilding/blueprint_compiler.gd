class_name BlueprintCompiler
extends RefCounted

const BlueprintSerializerScript = preload("res://scripts/shipbuilding/blueprint_serializer.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ConnectivityCheckerScript = preload("res://scripts/shipbuilding/connectivity_checker.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const PlacementRuleEngineScript = preload("res://scripts/shipbuilding/placement_rule_engine.gd")

const EPSILON := 0.000001
const HULLS_PATH := "res://data/hulls.json"

static var _hull_cache: Dictionary = {}

static func compile(source, options: Dictionary = {}) -> Dictionary:
	var data: Dictionary = options.get("config", {})
	data = MaterialLibraryScript.load_config(data)
	var hulls: Dictionary = options.get("hulls", {}) if options.get("hulls", {}) is Dictionary else {}
	var components: Dictionary = options.get("components", {})
	if components.is_empty():
		components = PartCatalogScript._load_components()
	var combat_config: Dictionary = options.get("combat_config", {})
	if combat_config.is_empty():
		combat_config = ShipCalculatorScript.get_combat_data()
	var normalized := _normalize_document(source, data)
	var issues: Array[Dictionary] = []
	if normalized == null:
		issues.append({"code": "MALFORMED_DOCUMENT", "message": "Blueprint data is malformed or unsupported.", "blocking": true, "path": ""})
		return _empty_result(issues)
	var hull := _find_hull(normalized.hull_id, hulls)
	_validate_parts(normalized, data, components, hulls, issues)
	var stats := ShipCalculatorScript.calculate_design(hull, normalized, components, combat_config, data)
	var base_validation := ShipCalculatorScript.validate_graph(hull, stats, normalized, data)
	for message in base_validation.get("errors", []):
		issues.append({"code": "VALIDATION_ERROR", "message": str(message), "blocking": true, "path": ""})
	for message in base_validation.get("warnings", []):
		issues.append({"code": "VALIDATION_WARNING", "message": str(message), "blocking": false, "path": ""})
	var connectivity := ConnectivityCheckerScript.analyze(normalized, data)
	var geometry := StructuralGeometryScript.build_metrics(normalized, data, combat_config)
	var document := BlueprintSerializerScript.to_dict(normalized, data)
	var errors := _messages(issues, true)
	var warnings := _messages(issues, false)
	return {
		"ok": errors.is_empty(),
		"valid": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"issues": issues,
		"design": normalized,
		"document": document,
		"fingerprint": JSON.stringify(document).sha256_text(),
		"stats": stats,
		"load_result": stats.get("load_result", {}),
		"validation": {
			"valid": errors.is_empty(),
			"errors": errors,
			"warnings": warnings,
			"connectivity": connectivity
		},
		"connectivity": connectivity,
		"geometry": geometry,
		"hull": hull
	}

static func compile_candidate(source, candidate, options: Dictionary = {}) -> Dictionary:
	if candidate == null:
		return {"ok": false, "errors": ["No placement candidate."], "issues": [{"code": "INVALID_PART", "message": "No placement candidate.", "blocking": true}]}
	var config: Dictionary = MaterialLibraryScript.load_config(options.get("config", {}))
	var probe = source
	if source is ShipDesignScript:
		probe = source.duplicate_design()
	elif source is Dictionary:
		probe = (source as Dictionary).duplicate(true)
	if not bool(candidate.valid):
		return {"ok": false, "errors": [candidate.message()], "issues": candidate.reasons.duplicate(true)}
	var components: Dictionary = options.get("components", {})
	var result := PlacementRuleEngineScript.commit(probe, candidate, config, components)
	if not result.ok:
		return {"ok": false, "errors": [result.message], "issues": result.reasons.duplicate(true)}
	return compile(probe, options)

static func _normalize_document(source, data: Dictionary) -> ShipDesign:
	if source == null:
		return null
	if source is ShipDesign:
		if source.version > BlueprintSerializerScript.CURRENT_VERSION or not source.load_error.is_empty():
			return null
		var canonical := BlueprintSerializerScript.to_dict(source, data)
		var normalized := ShipDesignScript.from_dict(canonical, data)
		normalized.design_id = source.design_id
		normalized.name = source.name
		return normalized
	if source is Dictionary:
		if not BlueprintSerializerScript.is_supported(source):
			return null
		var canonical_dict := BlueprintSerializerScript.from_dict(source, data)
		if not BlueprintSerializerScript.last_load_error.is_empty():
			return null
		return ShipDesignScript.from_dict(canonical_dict, data)
	return null

static func _validate_parts(design: ShipDesign, data: Dictionary, components: Dictionary, hulls: Dictionary, issues: Array[Dictionary]) -> void:
	var node_by_id: Dictionary = {}
	for raw_node in design.nodes:
		var node: Dictionary = raw_node
		var node_id := str(node.get("id", ""))
		if node_id.is_empty() or node_by_id.has(node_id):
			issues.append({"code": "INVALID_NODE_ID", "message": "Node IDs must be present and unique.", "blocking": true, "path": "nodes"})
			continue
		node_by_id[node_id] = node
		_validate_envelope(design, SkeletonGraph.array_to_vector(node.get("pos", [])), data, hulls, issues, "Node %s" % node_id)
	var edge_ids: Dictionary = {}
	var panel_keys: Dictionary = {}
	var limits: Dictionary = data.get("limits", {})
	for raw_edge in design.edges:
		var edge: Dictionary = raw_edge
		var edge_id := str(edge.get("id", ""))
		if edge_id.is_empty() or edge_ids.has(edge_id):
			issues.append({"code": "INVALID_EDGE_ID", "message": "Edge IDs must be present and unique.", "blocking": true, "path": "edges"})
			continue
		edge_ids[edge_id] = true
		var first_id := str(edge.get("a", ""))
		var second_id := str(edge.get("b", ""))
		if not node_by_id.has(first_id) or not node_by_id.has(second_id) or first_id == second_id:
			issues.append({"code": "INVALID_EDGE_ENDPOINTS", "message": "Edge %s references invalid or identical joints." % edge_id, "blocking": true, "path": "edges"})
			continue
		var first := SkeletonGraph.array_to_vector(node_by_id[first_id].get("pos", []))
		var second := SkeletonGraph.array_to_vector(node_by_id[second_id].get("pos", []))
		var length := first.distance_to(second)
		if length < float(limits.get("min_edge_length", 0.0)) - EPSILON or length > float(limits.get("max_edge_length", INF)) + EPSILON:
			issues.append({"code": "EDGE_LENGTH_OUT_OF_RANGE", "message": "Edge %s length %.3f is outside construction limits." % [edge_id, length], "blocking": true, "path": "edges"})
		if MaterialLibraryScript.effective_girder(str(edge.get("girder_type", "")), str(edge.get("material", "")), data).is_empty():
			issues.append({"code": "INVALID_GIRDER_DEFINITION", "message": "Edge %s uses an unknown girder or material." % edge_id, "blocking": true, "path": "edges"})
	for raw_panel in design.panels:
		var panel: Dictionary = raw_panel
		var panel_id := str(panel.get("id", ""))
		var edge_id := str(panel.get("edge", ""))
		if panel_id.is_empty() or not edge_ids.has(edge_id):
			issues.append({"code": "INVALID_PANEL_REFERENCE", "message": "Panel %s references a missing edge." % panel_id, "blocking": true, "path": "panels"})
			continue
		var face := SkeletonGraph.canonical_face_name(str(panel.get("face", "")))
		if SkeletonGraph.face_normal(face).length_squared() <= EPSILON:
			issues.append({"code": "INVALID_PANEL_FACE", "message": "Panel %s uses an invalid face." % panel_id, "blocking": true, "path": "panels"})
		var panel_key := "%s:%s" % [edge_id, face]
		if panel_keys.has(panel_key):
			issues.append({"code": "DUPLICATE_PANEL", "message": "Multiple panels occupy edge %s face %s." % [edge_id, face], "blocking": true, "path": "panels"})
		panel_keys[panel_key] = true
		if MaterialLibraryScript.get_material(str(panel.get("material", "")), data).is_empty():
			issues.append({"code": "INVALID_PANEL_MATERIAL", "message": "Panel %s uses an unknown material." % panel_id, "blocking": true, "path": "panels"})
	var module_ids: Dictionary = {}
	for raw_module in design.modules:
		var module: Dictionary = raw_module
		var module_id := str(module.get("id", ""))
		if module_id.is_empty() or module_ids.has(module_id):
			issues.append({"code": "INVALID_MODULE_ID", "message": "Module IDs must be present and unique.", "blocking": true, "path": "modules"})
			continue
		module_ids[module_id] = true
		if not node_by_id.has(str(module.get("node", ""))):
			issues.append({"code": "INVALID_MODULE_REFERENCE", "message": "Module %s references a missing joint." % module_id, "blocking": true, "path": "modules"})
		if not components.has(str(module.get("type", ""))):
			issues.append({"code": "INVALID_MODULE_DEFINITION", "message": "Module %s uses an unknown component." % module_id, "blocking": true, "path": "modules"})

static func _validate_envelope(design: ShipDesign, point: Vector3, data: Dictionary, hulls: Dictionary, issues: Array[Dictionary], label: String) -> void:
	var hull := _find_hull(design.hull_id, hulls)
	var dimensions: Dictionary = hull.get("dimensions", {})
	if dimensions.is_empty():
		return
	var tolerance := maxf(float(data.get("grid_unit", 0.5)) * 0.5, 0.001)
	if absf(point.x) > float(dimensions.get("length", 0.0)) * 0.5 + tolerance \
			or absf(point.y) > float(dimensions.get("width", 0.0)) * 0.5 + tolerance \
			or absf(point.z) > float(dimensions.get("height", 0.0)) * 0.5 + tolerance:
		issues.append({
			"code": "OUTSIDE_HULL_ENVELOPE",
			"message": "%s lies outside the %s construction envelope." % [label, str(hull.get("name", design.hull_id))],
			"blocking": true,
			"path": "nodes"
		})

static func _find_hull(hull_id: String, hulls: Dictionary = {}) -> Dictionary:
	if not hulls.is_empty():
		var supplied = hulls.get(hull_id, {})
		return supplied if supplied is Dictionary else {}
	if _hull_cache.is_empty() and FileAccess.file_exists(HULLS_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(HULLS_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			for raw in parsed.get("hulls", []):
				if raw is Dictionary:
					_hull_cache[str((raw as Dictionary).get("id", ""))] = raw
	return _hull_cache.get(hull_id, {})

static func _messages(issues: Array[Dictionary], blocking: bool) -> Array[String]:
	var result: Array[String] = []
	for issue in issues:
		if bool(issue.get("blocking", true)) == blocking:
			var message := str(issue.get("message", ""))
			if not result.has(message):
				result.append(message)
	return result

static func _empty_result(issues: Array[Dictionary]) -> Dictionary:
	var errors := _messages(issues, true)
	return {
		"ok": false,
		"valid": false,
		"errors": errors,
		"warnings": [],
		"issues": issues,
		"design": null,
		"document": {},
		"fingerprint": "",
		"stats": {},
		"load_result": {},
		"validation": {"valid": false, "errors": errors, "warnings": [], "connectivity": {}},
		"connectivity": {},
		"geometry": {"edge_metrics": {}, "panel_metrics": {}},
		"hull": {}
	}
