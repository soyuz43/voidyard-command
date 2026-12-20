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
const SHELL_SURFACE_FACES := {
	"top": "+y",
	"bottom": "-y",
	"port": "-z",
	"starboard": "+z",
	"bow": "+x",
	"stern": "-x"
}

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
	var live_evaluation: Dictionary = options.get("live_evaluation", {}) if options.get("live_evaluation", {}) is Dictionary else {}
	var stats := ShipCalculatorScript.calculate_design(hull, normalized, components, combat_config, data, live_evaluation)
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
	if str((result.operation as Dictionary).get("type", "")) == "add_module":
		ResourceNetwork.auto_route_missing(probe, components, config)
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
	var edge_by_id: Dictionary = {}
	var panel_keys: Dictionary = {}
	var panel_by_id: Dictionary = {}
	var limits: Dictionary = data.get("limits", {})
	for raw_edge in design.edges:
		var edge: Dictionary = raw_edge
		var edge_id := str(edge.get("id", ""))
		if edge_id.is_empty() or edge_ids.has(edge_id):
			issues.append({"code": "INVALID_EDGE_ID", "message": "Edge IDs must be present and unique.", "blocking": true, "path": "edges"})
			continue
		edge_ids[edge_id] = true
		edge_by_id[edge_id] = edge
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
		panel_by_id[panel_id] = panel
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
		var node_id := str(module.get("node", ""))
		var host_type := str(module.get("host_type", "node")).to_lower()
		var host_id := str(module.get("host_id", node_id))
		if host_type == "node" and host_id.is_empty():
			host_id = node_id
		var host_exists := false
		match host_type:
			"node":
				host_exists = node_by_id.has(host_id)
			"edge":
				host_exists = edge_by_id.has(host_id)
			"panel":
				host_exists = panel_by_id.has(host_id)
			"module":
				host_exists = module_ids.has(host_id) or not host_id.is_empty()
		if not host_exists:
			issues.append({"code": "INVALID_MODULE_REFERENCE", "message": "Module %s references a missing %s host %s." % [module_id, host_type, host_id], "blocking": true, "path": "modules"})
		if not components.has(str(module.get("type", ""))):
			issues.append({"code": "INVALID_MODULE_DEFINITION", "message": "Module %s uses an unknown component." % module_id, "blocking": true, "path": "modules"})
	var resolved_modules := ModuleMountSystemScript.resolve_modules(design, components, data)
	var accepted_modules: Array[Dictionary] = []
	var module_envelope_margin := float(data.get("mounting", {}).get("module_envelope_margin", 0.0))
	for raw_entry in resolved_modules:
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)):
			continue
		var module_id := str(entry.get("id", ""))
		if not bool(entry.get("port_valid", false)):
			issues.append({"code": "INVALID_MODULE_PORT", "message": "Module %s requires a compatible %s port on its host." % [module_id, ModuleMountSystemScript._required_host_port_type(entry.get("component", {}), data)], "blocking": true, "path": "modules"})
			continue
		var aabb_min: Vector3 = entry.get("aabb_min", Vector3.ZERO)
		var aabb_max: Vector3 = entry.get("aabb_max", Vector3.ZERO)
		for corner in [
			Vector3(aabb_min.x, aabb_min.y, aabb_min.z), Vector3(aabb_min.x, aabb_min.y, aabb_max.z),
			Vector3(aabb_min.x, aabb_max.y, aabb_min.z), Vector3(aabb_min.x, aabb_max.y, aabb_max.z),
			Vector3(aabb_max.x, aabb_min.y, aabb_min.z), Vector3(aabb_max.x, aabb_min.y, aabb_max.z),
			Vector3(aabb_max.x, aabb_max.y, aabb_min.z), Vector3(aabb_max.x, aabb_max.y, aabb_max.z)
		]:
			_validate_envelope(design, corner, data, hulls, issues, "Module %s footprint" % module_id, module_envelope_margin)
		accepted_modules.append(entry)
	var overlap_tolerance := float(data.get("routing", {}).get("overlap_tolerance", 0.025))
	for first_index in range(accepted_modules.size()):
		var first: Dictionary = accepted_modules[first_index]
		var first_min: Vector3 = first.get("aabb_min", Vector3.ZERO)
		var first_max: Vector3 = first.get("aabb_max", Vector3.ZERO)
		for second_index in range(first_index + 1, accepted_modules.size()):
			var second: Dictionary = accepted_modules[second_index]
			var second_min: Vector3 = second.get("aabb_min", Vector3.ZERO)
			var second_max: Vector3 = second.get("aabb_max", Vector3.ZERO)
			if (
				first_min.x < second_max.x - overlap_tolerance and first_max.x > second_min.x + overlap_tolerance
				and first_min.y < second_max.y - overlap_tolerance and first_max.y > second_min.y + overlap_tolerance
				and first_min.z < second_max.z - overlap_tolerance and first_max.z > second_min.z + overlap_tolerance
			):
				issues.append({"code": "GEOMETRY_OVERLAP", "message": "Modules %s and %s overlap in physical space." % [str(first.get("id", "")), str(second.get("id", ""))], "blocking": true, "path": "modules"})
	_validate_exposure(design, data, resolved_modules, issues)

static func _validate_exposure(design: ShipDesign, data: Dictionary, resolved_modules: Array[Dictionary], issues: Array[Dictionary]) -> void:
	var rules: Dictionary = data.get("exposure_rules", {})
	if rules.is_empty():
		return
	var required_surfaces: Array[String] = []
	for raw_surface in rules.get("shell_surfaces", []):
		var surface := str(raw_surface)
		if not surface.is_empty() and not required_surfaces.has(surface):
			required_surfaces.append(surface)
	var tolerance := maxf(float(rules.get("shell_edge_tolerance", 0.06)), 0.001)
	var intersection_epsilon := 0.001
	var blocking := design.volumetric or not design.hull_template.is_empty()
	var shell_panels := _build_shell_panels(design, data, required_surfaces)
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.001)
	for raw_entry in resolved_modules:
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)) or not bool(entry.get("port_valid", false)):
			continue
		var component: Dictionary = entry.get("component", {})
		var component_id := str(entry.get("type", component.get("id", "")))
		var expected := _required_exposure(component, component_id, rules)
		if expected.is_empty():
			continue
		var label := "Module %s (%s)" % [str(entry.get("id", "")), component_id]
		var actual_exposure := str(entry.get("exposure", "")).to_lower()
		var actual_surface := str(entry.get("surface", "")).to_lower()
		var reference_site := str(entry.get("reference_site", ""))
		var host_type := str(entry.get("host_type", "")).to_lower()
		var host_id := str(entry.get("host_id", ""))
		match expected:
			"internal":
				_validate_internal_exposure(label, actual_exposure, actual_surface, reference_site, entry, shell_panels, required_surfaces, tolerance, intersection_epsilon, grid_unit, data, blocking, issues)
			"through_hull":
				_validate_through_hull_exposure(label, component_id, component, actual_exposure, actual_surface, reference_site, host_type, host_id, required_surfaces, entry, shell_panels, rules, tolerance, intersection_epsilon, blocking, issues)
			"external":
				_validate_external_exposure(label, component_id, actual_exposure, actual_surface, reference_site, host_type, host_id, required_surfaces, entry, shell_panels, tolerance, intersection_epsilon, blocking, issues)
			"armor":
				_validate_armor_exposure(label, actual_exposure, actual_surface, reference_site, required_surfaces, entry, shell_panels, tolerance, intersection_epsilon, grid_unit, data, blocking, issues)

static func _validate_internal_exposure(
		label: String,
		actual_exposure: String,
		actual_surface: String,
		reference_site: String,
		entry: Dictionary,
		shell_panels: Array[Dictionary],
		required_surfaces: Array[String],
		tolerance: float,
		intersection_epsilon: float,
		grid_unit: float,
		data: Dictionary,
		blocking: bool,
		issues: Array[Dictionary]
	) -> void:
	if actual_exposure != "internal" or reference_site.is_empty():
		var found := " (found %s)" % actual_exposure if not actual_exposure.is_empty() else ""
		_append_exposure_issue(issues, "MISSING_EXPOSURE_SITE", "%s requires an internal exposure site%s." % [label, found], blocking)
	elif required_surfaces.has(actual_surface) or (not actual_surface.is_empty() and actual_surface != "interior"):
		_append_exposure_issue(issues, "EXPOSURE_MISMATCH", "%s uses a %s exposure surface; internal modules must be enclosed." % [label, actual_surface if not actual_surface.is_empty() else "missing"], blocking)
	var aabb := _entry_aabb(entry)
	_append_enclosure_violations(issues, label, aabb, shell_panels, required_surfaces, tolerance, intersection_epsilon, false, grid_unit, data, blocking)

static func _validate_through_hull_exposure(
		label: String,
		component_id: String,
		component: Dictionary,
		actual_exposure: String,
		actual_surface: String,
		reference_site: String,
		host_type: String,
		host_id: String,
		required_surfaces: Array[String],
		entry: Dictionary,
		shell_panels: Array[Dictionary],
		rules: Dictionary,
		tolerance: float,
		intersection_epsilon: float,
		blocking: bool,
		issues: Array[Dictionary]
	) -> void:
	if actual_exposure != "through_hull" or reference_site.is_empty():
		var found := " (found %s)" % actual_exposure if not actual_exposure.is_empty() else ""
		_append_exposure_issue(issues, "MISSING_EXPOSURE_SITE", "%s requires an aligned through-hull surface site%s." % [label, found], blocking)
	if host_type != "panel":
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s requires a through-hull site attached to a shell-tagged panel." % label, blocking)
		return
	var panel := _shell_panel_by_id(shell_panels, host_id)
	if panel.is_empty():
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s is not mounted on a shell-tagged panel." % label, blocking)
		return
	var panel_surface := str(panel.get("surface", ""))
	if not required_surfaces.has(actual_surface) or actual_surface != panel_surface:
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s site surface '%s' does not match shell panel surface '%s'." % [label, actual_surface, panel_surface], blocking)
	var module_normal: Vector3 = entry.get("normal", Vector3.ZERO)
	var panel_normal: Vector3 = panel.get("normal", Vector3.RIGHT)
	if module_normal.length_squared() > EPSILON and panel_normal.length_squared() > EPSILON:
		if module_normal.normalized().dot(panel_normal.normalized()) < 1.0 - tolerance:
			_append_exposure_issue(issues, "THROUGH_HULL_ALIGNMENT", "%s is not aligned with its shell surface normal." % label, blocking)
	var origin: Vector3 = entry.get("origin", Vector3.ZERO)
	if not _point_in_shell_panel(origin, panel, tolerance):
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s site lies outside its host shell panel." % label, blocking)
	var proj := _shell_projection(_entry_aabb(entry), panel)
	var lo := float(proj.get("normal_min", 0.0))
	var hi := float(proj.get("normal_max", 0.0))
	var extent := hi - lo
	if extent <= EPSILON:
		_append_exposure_issue(issues, "THROUGH_HULL_PROTRUSION", "%s has no measurable through-hull extent." % label, blocking)
		return
	var outward := hi
	var enclosed := -lo
	if outward <= intersection_epsilon:
		_append_exposure_issue(issues, "THROUGH_HULL_PROTRUSION", "%s does not protrude through the shell." % label, blocking)
	if enclosed < extent * 0.5 - intersection_epsilon:
		_append_exposure_issue(issues, "THROUGH_HULL_NOT_ENCLOSED", "%s body is not substantially enclosed by the hull." % label, blocking)
	var rule_fraction := _rule_protrusion_fraction(rules, component_id, str(component.get("category", "")))
	var site_fraction := float(entry.get("protrusion_fraction", -1.0))
	var fraction := rule_fraction
	if fraction < 0.0:
		fraction = site_fraction
	elif site_fraction >= 0.0:
		fraction = minf(fraction, site_fraction)
	var allowed_distance := -1.0
	if fraction >= 0.0:
		allowed_distance = maxf(extent, 0.0) * clampf(fraction, 0.0, 0.95)
	elif float(entry.get("protrusion", -1.0)) >= 0.0:
		allowed_distance = float(entry.get("protrusion", -1.0))
	if allowed_distance >= 0.0 and outward > allowed_distance + tolerance:
		_append_exposure_issue(issues, "THROUGH_HULL_PROTRUSION", "%s protrudes %.3f units (%.0f%% of its %.3f depth), exceeding the permitted %.0f%%." % [label, outward, 100.0 * outward / extent, extent, 100.0 * clampf(fraction, 0.0, 0.95)], blocking)

static func _validate_external_exposure(
		label: String,
		component_id: String,
		actual_exposure: String,
		actual_surface: String,
		reference_site: String,
		host_type: String,
		host_id: String,
		required_surfaces: Array[String],
		entry: Dictionary,
		shell_panels: Array[Dictionary],
		tolerance: float,
		intersection_epsilon: float,
		blocking: bool,
		issues: Array[Dictionary]
	) -> void:
	if actual_exposure != "external" or reference_site.is_empty():
		var found := " (found %s)" % actual_exposure if not actual_exposure.is_empty() else ""
		_append_exposure_issue(issues, "MISSING_EXPOSURE_SITE", "%s requires an exterior surface site%s." % [label, found], blocking)
	if host_type != "panel":
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s requires an exterior site attached to a shell-tagged panel." % label, blocking)
		return
	var panel := _shell_panel_by_id(shell_panels, host_id)
	if panel.is_empty():
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s is not mounted on a shell-tagged panel." % label, blocking)
		return
	var panel_surface := str(panel.get("surface", ""))
	if not required_surfaces.has(actual_surface) or actual_surface != panel_surface:
		_append_exposure_issue(issues, "INVALID_EXPOSURE_SITE", "%s site surface '%s' does not match shell panel surface '%s'." % [label, actual_surface, panel_surface], blocking)
	var module_normal: Vector3 = entry.get("normal", Vector3.ZERO)
	var panel_normal: Vector3 = panel.get("normal", Vector3.RIGHT)
	if module_normal.length_squared() > EPSILON and panel_normal.length_squared() > EPSILON:
		if module_normal.normalized().dot(panel_normal.normalized()) < 1.0 - tolerance:
			_append_exposure_issue(issues, "EXTERNAL_ALIGNMENT", "%s is not aligned with its exterior shell surface normal." % label, blocking)
	var proj := _shell_projection(_entry_aabb(entry), panel)
	var lo := float(proj.get("normal_min", 0.0))
	var hi := float(proj.get("normal_max", 0.0))
	var extent := hi - lo
	var is_radiator := component_id == "radiator_array"
	if extent <= EPSILON or lo < -tolerance or lo > tolerance or hi < extent - tolerance or hi <= intersection_epsilon:
		var message := "%s must deploy outside the shell." % label if is_radiator else "%s must sit on the exterior of the shell." % label
		_append_exposure_issue(issues, "EXTERNAL_DEPLOYMENT" if is_radiator else "EXTERNAL_INSIDE_SHELL", message, blocking)

static func _validate_armor_exposure(
		label: String,
		actual_exposure: String,
		actual_surface: String,
		reference_site: String,
		required_surfaces: Array[String],
		entry: Dictionary,
		shell_panels: Array[Dictionary],
		tolerance: float,
		intersection_epsilon: float,
		grid_unit: float,
		data: Dictionary,
		blocking: bool,
		issues: Array[Dictionary]
	) -> void:
	if actual_exposure != "armor" or reference_site.is_empty():
		var found := " (found %s)" % actual_exposure if not actual_exposure.is_empty() else ""
		_append_exposure_issue(issues, "MISSING_EXPOSURE_SITE", "%s requires an armor under-skin site%s." % [label, found], blocking)
	elif actual_surface != "under_skin":
		_append_exposure_issue(issues, "ARMOR_NOT_CONCEALED", "%s must be mounted under the skin, not on '%s'." % [label, actual_surface if not actual_surface.is_empty() else "missing"], blocking)
	var aabb := _entry_aabb(entry)
	_append_enclosure_violations(issues, label, aabb, shell_panels, required_surfaces, tolerance, intersection_epsilon, true, grid_unit, data, blocking)

static func _append_enclosure_violations(
		issues: Array[Dictionary],
		label: String,
		aabb: Dictionary,
		shell_panels: Array[Dictionary],
		required_surfaces: Array[String],
		tolerance: float,
		intersection_epsilon: float,
		require_under_skin: bool,
		grid_unit: float,
		data: Dictionary,
		blocking: bool
	) -> void:
	var center: Vector3 = aabb.get("center", Vector3.ZERO)
	var half: Vector3 = aabb.get("half", Vector3.ZERO)
	var present_surfaces: Dictionary = {}
	for panel in shell_panels:
		present_surfaces[str(panel.get("surface", ""))] = true
	var missing_surfaces: Array[String] = []
	for surface in required_surfaces:
		if not present_surfaces.has(surface):
			missing_surfaces.append(surface)
	if not missing_surfaces.is_empty():
		_append_exposure_issue(issues, "INCOMPLETE_ENCLOSURE", "%s is not completely enclosed; shell is missing %s." % [label, ", ".join(missing_surfaces)], blocking)
	var overlapped_surfaces: Dictionary = {}
	var crossed_panel := ""
	var nearest_gap := INF
	for panel in shell_panels:
		var proj := _shell_projection(aabb, panel)
		if not _shell_footprint_overlaps(proj, panel, intersection_epsilon):
			continue
		var surface := str(panel.get("surface", ""))
		overlapped_surfaces[surface] = true
		var normal_max := float(proj.get("normal_max", 0.0))
		if normal_max > intersection_epsilon:
			if crossed_panel.is_empty():
				crossed_panel = str(panel.get("id", ""))
		else:
			nearest_gap = minf(nearest_gap, -normal_max)
	if not crossed_panel.is_empty():
		_append_exposure_issue(issues, "SHELL_INTERSECTION", "%s intersects shell panel %s." % [label, crossed_panel], blocking)
	var bow_x := -INF
	var stern_x := INF
	for panel in shell_panels:
		var surface := str(panel.get("surface", ""))
		var panel_center: Vector3 = panel.get("center", Vector3.ZERO)
		if surface == "bow":
			bow_x = maxf(bow_x, panel_center.x)
		elif surface == "stern":
			stern_x = minf(stern_x, panel_center.x)
	if bow_x > -INF * 0.5 and center.x + half.x > bow_x + intersection_epsilon:
		_append_exposure_issue(issues, "SHELL_INTERSECTION", "%s extends beyond the bow shell panel." % label, blocking)
	if stern_x < INF * 0.5 and center.x - half.x < stern_x - intersection_epsilon:
		_append_exposure_issue(issues, "SHELL_INTERSECTION", "%s extends beyond the stern shell panel." % label, blocking)
	if missing_surfaces.is_empty():
		var uncovered: Array[String] = []
		for surface in required_surfaces:
			if surface == "bow" or surface == "stern":
				continue
			if not overlapped_surfaces.has(surface):
				uncovered.append(surface)
		if not uncovered.is_empty():
			_append_exposure_issue(issues, "INCOMPLETE_ENCLOSURE", "%s is not enclosed by shell coverage on %s." % [label, ", ".join(uncovered)], blocking)
	if require_under_skin and missing_surfaces.is_empty() and crossed_panel.is_empty() and nearest_gap < INF:
		var skin_limit := maxf(grid_unit * 0.5, 0.1)
		if nearest_gap > skin_limit + intersection_epsilon:
			_append_exposure_issue(issues, "ARMOR_NOT_CONCEALED", "%s sits %.2f units inside the shell; armor must be concealed under the skin." % [label, nearest_gap], blocking)

static func _required_exposure(component: Dictionary, component_id: String, rules: Dictionary) -> String:
	var category := str(component.get("category", ""))
	if _name_in_list(rules.get("internal_categories", []), category) or _name_in_list(rules.get("internal_components", []), component_id):
		return "internal"
	if _name_in_list(rules.get("through_hull_categories", []), category) or _name_in_list(rules.get("through_hull_components", []), component_id):
		return "through_hull"
	if _name_in_list(rules.get("external_components", []), component_id):
		return "external"
	if _name_in_list(rules.get("armor_categories", []), category):
		return "armor"
	return ""

static func _name_in_list(raw, value: String) -> bool:
	if raw is Array:
		for entry in raw:
			if str(entry) == value:
				return true
	return false

static func _rule_protrusion_fraction(rules: Dictionary, component_id: String, category: String) -> float:
	var fractions: Dictionary = rules.get("protrusion_fraction", {})
	if fractions.has(component_id):
		return float(fractions.get(component_id, -1.0))
	if fractions.has(category):
		return float(fractions.get(category, -1.0))
	return -1.0

static func _entry_aabb(entry: Dictionary) -> Dictionary:
	var aabb_min: Vector3 = entry.get("aabb_min", Vector3.ZERO)
	var aabb_max: Vector3 = entry.get("aabb_max", Vector3.ZERO)
	return {
		"center": (aabb_min + aabb_max) * 0.5,
		"half": (aabb_max - aabb_min).abs() * 0.5
	}

static func _build_shell_panels(design: ShipDesign, data: Dictionary, required_surfaces: Array[String]) -> Array[Dictionary]:
	var node_by_id: Dictionary = {}
	for raw_node in design.nodes:
		if raw_node is Dictionary:
			var node: Dictionary = raw_node
			node_by_id[str(node.get("id", ""))] = node
	var edge_by_id: Dictionary = {}
	for raw_edge in design.edges:
		if raw_edge is Dictionary:
			var edge: Dictionary = raw_edge
			edge_by_id[str(edge.get("id", ""))] = edge
	var shell_panels: Array[Dictionary] = []
	for raw_panel in design.panels:
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		if not bool(panel.get("shell", false)):
			continue
		var surface := str(panel.get("surface", ""))
		if not required_surfaces.has(surface):
			continue
		var edge: Dictionary = edge_by_id.get(str(panel.get("edge", "")), {})
		if edge.is_empty():
			continue
		var first: Dictionary = node_by_id.get(str(edge.get("a", "")), {})
		var second: Dictionary = node_by_id.get(str(edge.get("b", "")), {})
		if first.is_empty() or second.is_empty():
			continue
		var a := SkeletonGraph.array_to_vector(first.get("pos", []))
		var b := SkeletonGraph.array_to_vector(second.get("pos", []))
		var edge_vector := b - a
		var length := edge_vector.length()
		if length <= EPSILON:
			continue
		var edge_dir := edge_vector / length
		var face := SkeletonGraph.canonical_face_name(str(panel.get("face", "")))
		var expected_face := str(SHELL_SURFACE_FACES.get(surface, ""))
		if not expected_face.is_empty() and face != expected_face:
			continue
		var raw_normal := SkeletonGraph.face_normal(face)
		if raw_normal.length_squared() <= EPSILON:
			continue
		var normal_ortho := raw_normal - edge_dir * raw_normal.dot(edge_dir)
		if normal_ortho.length_squared() <= EPSILON:
			continue
		normal_ortho = normal_ortho.normalized()
		var width_dir := normal_ortho.cross(edge_dir)
		if width_dir.length_squared() <= EPSILON:
			continue
		width_dir = width_dir.normalized()
		var span := maxf(float(panel.get("span", data.get("panel", {}).get("span", 1.0))), 0.01)
		shell_panels.append({
			"id": str(panel.get("id", "")),
			"surface": surface,
			"face": face,
			"normal": normal_ortho,
			"edge_dir": edge_dir,
			"width_dir": width_dir,
			"center": (a + b) * 0.5,
			"half_length": length * 0.5,
			"half_span": span * 0.5,
			"thickness": float(panel.get("thickness", 0.0))
		})
	return shell_panels

static func _shell_panel_by_id(shell_panels: Array[Dictionary], panel_id: String) -> Dictionary:
	for panel in shell_panels:
		if str(panel.get("id", "")) == panel_id:
			return panel
	return {}

static func _shell_projection(aabb: Dictionary, panel: Dictionary) -> Dictionary:
	var center: Vector3 = aabb.get("center", Vector3.ZERO)
	var half: Vector3 = aabb.get("half", Vector3.ZERO)
	var panel_center: Vector3 = panel.get("center", Vector3.ZERO)
	var rel := center - panel_center
	var normal: Vector3 = panel.get("normal", Vector3.RIGHT)
	var edge_dir: Vector3 = panel.get("edge_dir", Vector3.RIGHT)
	var width_dir: Vector3 = panel.get("width_dir", Vector3.BACK)
	var normal_c := rel.dot(normal)
	var normal_h := absf(normal.x) * half.x + absf(normal.y) * half.y + absf(normal.z) * half.z
	var edge_c := rel.dot(edge_dir)
	var edge_h := absf(edge_dir.x) * half.x + absf(edge_dir.y) * half.y + absf(edge_dir.z) * half.z
	var width_c := rel.dot(width_dir)
	var width_h := absf(width_dir.x) * half.x + absf(width_dir.y) * half.y + absf(width_dir.z) * half.z
	return {
		"normal_min": normal_c - normal_h,
		"normal_max": normal_c + normal_h,
		"edge_min": edge_c - edge_h,
		"edge_max": edge_c + edge_h,
		"width_min": width_c - width_h,
		"width_max": width_c + width_h
	}

static func _shell_footprint_overlaps(proj: Dictionary, panel: Dictionary, tolerance: float) -> bool:
	var half_length := float(panel.get("half_length", 0.0)) + tolerance
	var half_span := float(panel.get("half_span", 0.0)) + tolerance
	if float(proj.get("edge_max", 0.0)) < -half_length or float(proj.get("edge_min", 0.0)) > half_length:
		return false
	if float(proj.get("width_max", 0.0)) < -half_span or float(proj.get("width_min", 0.0)) > half_span:
		return false
	return true

static func _point_in_shell_panel(point: Vector3, panel: Dictionary, tolerance: float) -> bool:
	var panel_center: Vector3 = panel.get("center", Vector3.ZERO)
	var rel := point - panel_center
	var edge_dir: Vector3 = panel.get("edge_dir", Vector3.RIGHT)
	var width_dir: Vector3 = panel.get("width_dir", Vector3.BACK)
	var normal: Vector3 = panel.get("normal", Vector3.RIGHT)
	var u := rel.dot(edge_dir)
	var v := rel.dot(width_dir)
	var w := rel.dot(normal)
	return absf(u) <= float(panel.get("half_length", 0.0)) + tolerance \
		and absf(v) <= float(panel.get("half_span", 0.0)) + tolerance \
		and absf(w) <= tolerance + float(panel.get("thickness", 0.0))

static func _append_exposure_issue(issues: Array[Dictionary], code: String, message: String, blocking: bool) -> void:
	issues.append({"code": code, "message": message, "blocking": blocking, "path": "modules"})

static func _validate_envelope(design: ShipDesign, point: Vector3, data: Dictionary, hulls: Dictionary, issues: Array[Dictionary], label: String, extra_margin: float = 0.0) -> void:
	var hull := _find_hull(design.hull_id, hulls)
	var dimensions: Dictionary = hull.get("dimensions", {})
	if dimensions.is_empty():
		return
	var tolerance := maxf(float(data.get("grid_unit", 0.5)) * 0.5, 0.001) + maxf(extra_margin, 0.0)
	if absf(point.x) > float(dimensions.get("length", 0.0)) * 0.5 + tolerance \
			or absf(point.y) > float(dimensions.get("height", 0.0)) * 0.5 + tolerance \
			or absf(point.z) > float(dimensions.get("width", 0.0)) * 0.5 + tolerance:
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
