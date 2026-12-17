class_name PartDefinition
extends RefCounted

const PLACEMENT_NODE := "anchor_node"
const PLACEMENT_GIRDER := "anchor_endpoint"
const PLACEMENT_PANEL := "edge_face"
const PLACEMENT_MODULE := "mount_port"

var id: String = ""
var source_id: String = ""
var name: String = ""
var label: String = ""
var category: String = ""
var description: String = ""
var icon: String = ""
var placement_behavior: String = ""
var allowed_targets: Array[String] = []
var connection_ports: Array[Dictionary] = []
var footprint: Vector3 = Vector3.ZERO
var validation_requirements: Array[String] = []
var gameplay_stats: Dictionary = {}
var visual_profile_id: String = ""
var material_id: String = ""
var girder_type: String = ""
var component_id: String = ""
var parameters: Dictionary = {}

func is_valid() -> bool:
	return not id.is_empty() and not category.is_empty() and not placement_behavior.is_empty()

func is_module() -> bool:
	return category != "girder" and category != "panel" and not component_id.is_empty()

func display_name() -> String:
	if not label.is_empty():
		return label
	if not name.is_empty():
		return name
	return source_id if not source_id.is_empty() else id

func constraint_summary() -> String:
	match placement_behavior:
		PLACEMENT_NODE:
			return "Places a structural joint on the active work plane."
		PLACEMENT_GIRDER:
			return "Choose an anchor joint, then an endpoint joint or grid position."
		PLACEMENT_PANEL:
			return "Choose a girder edge and a face normal that is not parallel to it."
		PLACEMENT_MODULE:
			return "Choose a visible mounting port on a structural joint."
	return "Select a valid target in the shipyard."

func to_dict() -> Dictionary:
	var ports: Array = []
	for port in connection_ports:
		ports.append(port.duplicate(true))
	return {
		"id": id,
		"source_id": source_id,
		"name": name,
		"label": label,
		"category": category,
		"description": description,
		"icon": icon,
		"placement_behavior": placement_behavior,
		"allowed_targets": allowed_targets.duplicate(),
		"connection_ports": ports,
		"footprint": [footprint.x, footprint.y, footprint.z],
		"validation_requirements": validation_requirements.duplicate(),
		"gameplay_stats": gameplay_stats.duplicate(true),
		"visual_profile_id": visual_profile_id,
		"material_id": material_id,
		"girder_type": girder_type,
		"component_id": component_id,
		"parameters": parameters.duplicate(true)
	}
