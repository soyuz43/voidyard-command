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
var ports: Array[Dictionary] = []
var dimensions: Vector3 = Vector3.ZERO
var footprint: Vector3 = Vector3.ZERO
var footprint_cells: Vector3i = Vector3i.ZERO
var mount_type: String = "structural"
var conduit_capable: bool = false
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
	var size_text := "%.2f x %.2f x %.2f m" % [dimensions.x, dimensions.y, dimensions.z]
	var port_types := PackedStringArray()
	for port in ports:
		var port_type := str(port.get("type", ""))
		if not port_type.is_empty() and not port_types.has(port_type):
			port_types.append(port_type)
	var port_text := "Ports: %s" % ", ".join(port_types) if not port_types.is_empty() else "No typed ports"
	match placement_behavior:
		PLACEMENT_NODE:
			return "%s | Places a structural joint on the active work plane | %s" % [size_text, port_text]
		PLACEMENT_GIRDER:
			return "%s | Girder segment cross-section; choose an anchor joint, then an endpoint | %s" % [size_text, port_text]
		PLACEMENT_PANEL:
			return "%s | Panel thickness; choose a girder edge and a non-parallel face | %s" % [size_text, port_text]
		PLACEMENT_MODULE:
			return "%s | Requires a %s port | %s" % [size_text, mount_type, port_text]
	return "%s | Select a valid target in the shipyard | %s" % [size_text, port_text]

func to_dict() -> Dictionary:
	var ports: Array = []
	for port in connection_ports:
		ports.append(port.duplicate(true))
	var typed_ports: Array = []
	for port in self.ports:
		typed_ports.append(port.duplicate(true))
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
		"ports": typed_ports,
		"dimensions": [dimensions.x, dimensions.y, dimensions.z],
		"footprint": [footprint.x, footprint.y, footprint.z],
		"footprint_cells": [footprint_cells.x, footprint_cells.y, footprint_cells.z],
		"mount_type": mount_type,
		"conduit_capable": conduit_capable,
		"validation_requirements": validation_requirements.duplicate(),
		"gameplay_stats": gameplay_stats.duplicate(true),
		"visual_profile_id": visual_profile_id,
		"material_id": material_id,
		"girder_type": girder_type,
		"component_id": component_id,
		"parameters": parameters.duplicate(true)
	}
