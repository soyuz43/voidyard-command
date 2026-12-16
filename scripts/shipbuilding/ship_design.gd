class_name ShipDesign
extends RefCounted

var design_id: String = ""
var name: String = "Unnamed Design"
var hull_id: String = ""
var assignments: Dictionary = {}

func duplicate_design() -> ShipDesign:
	var copy := ShipDesign.new()
	copy.design_id = design_id
	copy.name = name
	copy.hull_id = hull_id
	copy.assignments = assignments.duplicate(true)
	return copy

func to_dict() -> Dictionary:
	return {
		"design_id": design_id,
		"name": name,
		"hull_id": hull_id,
		"assignments": assignments.duplicate(true)
	}

static func from_dict(data: Dictionary) -> ShipDesign:
	var design := ShipDesign.new()
	design.design_id = str(data.get("design_id", ""))
	design.name = str(data.get("name", "Unnamed Design"))
	design.hull_id = str(data.get("hull_id", ""))
	var raw_assignments = data.get("assignments", {})
	if raw_assignments is Dictionary:
		for key in raw_assignments.keys():
			var component_id := str(raw_assignments[key]).strip_edges()
			if not component_id.is_empty():
				design.assignments[str(key)] = component_id
	return design

