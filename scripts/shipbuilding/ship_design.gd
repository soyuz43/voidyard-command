class_name ShipDesign
extends RefCounted

var version: int = 4
var design_id: String = ""
var name: String = "Unnamed Design"
var hull_id: String = ""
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
var assignments: Dictionary = {}
var load_error: String = ""

func duplicate_design() -> ShipDesign:
	var copy := ShipDesign.new()
	copy.version = version
	copy.design_id = design_id
	copy.name = name
	copy.hull_id = hull_id
	copy.hull_class = hull_class
	copy.grid_unit = grid_unit
	copy.nodes = _duplicate_dict_array(nodes)
	copy.edges = _duplicate_dict_array(edges)
	copy.panels = _duplicate_dict_array(panels)
	copy.modules = _duplicate_dict_array(modules)
	copy.links = _duplicate_dict_array(links)
	copy.fatigue = fatigue.duplicate(true)
	copy.volumetric = volumetric
	copy.hull_template = hull_template
	copy.assignments = assignments.duplicate(true)
	copy.load_error = load_error
	return copy

func to_dict(config: Dictionary = {}) -> Dictionary:
	var is_legacy_assignment_fixture := nodes.is_empty() and not assignments.is_empty()
	if is_legacy_assignment_fixture:
		return {
			"version": 1,
			"design_id": design_id,
			"name": name,
			"hull_id": hull_id,
			"assignments": assignments.duplicate(true)
		}
	return BlueprintSerializer.to_dict(self, config)

func to_storage_dict(config: Dictionary = {}) -> Dictionary:
	if nodes.is_empty() and not assignments.is_empty():
		return to_dict(config)
	return BlueprintSerializer.to_storage_dict(self, config)

static func from_dict(data: Dictionary, config: Dictionary = {}) -> ShipDesign:
	var parsed: Dictionary
	var was_v1 := BlueprintSerializer.is_v1_blueprint(data)
	var raw_assignments: Dictionary = {}
	if data.has("assignments") and data["assignments"] is Dictionary:
		raw_assignments = (data["assignments"] as Dictionary).duplicate(true)
	if data.has("blueprint") and data["blueprint"] is Dictionary:
		parsed = BlueprintSerializer.from_storage_dict(data, config)
	else:
		parsed = BlueprintSerializer.from_dict(data, config)
	var design := ShipDesign.new()
	design.load_error = BlueprintSerializer.last_load_error
	design.version = int(parsed.get("version", BlueprintSerializer.CURRENT_VERSION))
	design.design_id = str(parsed.get("design_id", data.get("design_id", "")))
	design.name = str(parsed.get("name", data.get("name", "Unnamed Design")))
	design.hull_id = str(parsed.get("hull_class", parsed.get("hull_id", data.get("hull_id", ""))))
	design.hull_class = design.hull_id
	design.grid_unit = maxf(float(parsed.get("grid_unit", MaterialLibrary.get_grid_unit(config))), 0.0001)
	design.nodes = _to_dict_array(parsed.get("nodes", []))
	design.edges = _to_dict_array(parsed.get("edges", []))
	design.panels = _to_dict_array(parsed.get("panels", []))
	design.modules = _to_dict_array(parsed.get("modules", []))
	design.links = _to_dict_array(parsed.get("links", []))
	design.volumetric = bool(parsed.get("volumetric", false))
	design.hull_template = str(parsed.get("hull_template", ""))
	var parsed_fatigue = parsed.get("fatigue", {})
	if parsed_fatigue is Dictionary:
		design.fatigue = (parsed_fatigue as Dictionary).duplicate(true)
	if was_v1:
		design.assignments = raw_assignments
	return design

static func from_storage_dict(data: Dictionary, config: Dictionary = {}) -> ShipDesign:
	if data.has("blueprint") and data["blueprint"] is Dictionary:
		var wrapper: Dictionary = data.duplicate(true)
		wrapper["hull_id"] = str((data["blueprint"] as Dictionary).get("hull_class", data.get("hull_id", "")))
		wrapper["blueprint"] = (data["blueprint"] as Dictionary).duplicate(true)
		return from_dict(wrapper, config)
	return from_dict(data, config)

static func _to_dict_array(raw) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if raw is Array:
		for item in raw:
			if item is Dictionary:
				result.append((item as Dictionary).duplicate(true))
	return result

func _duplicate_dict_array(source: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in source:
		result.append(entry.duplicate(true))
	return result
