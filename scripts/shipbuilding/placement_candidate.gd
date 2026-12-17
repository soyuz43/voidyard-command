class_name PlacementCandidate
extends RefCounted

var part: PartDefinition = null
var part_id: String = ""
var action: String = ""
var target: Dictionary = {}
var transform: Transform3D = Transform3D.IDENTITY
var occupied_ids: Array[String] = []
var valid: bool = false
var reasons: Array[Dictionary] = []
var parameters: Dictionary = {}
var context: Dictionary = {}
var preview: Dictionary = {}

func add_reason(code: String, message: String, blocking: bool = true) -> void:
	reasons.append({
		"code": code,
		"message": message,
		"blocking": blocking
	})
	if blocking:
		valid = false

func has_errors() -> bool:
	for reason in reasons:
		if bool(reason.get("blocking", true)):
			return true
	return false

func blocking_codes() -> Array[String]:
	var result: Array[String] = []
	for reason in reasons:
		if bool(reason.get("blocking", true)):
			result.append(str(reason.get("code", "")))
	return result

func message() -> String:
	for reason in reasons:
		if bool(reason.get("blocking", true)):
			return str(reason.get("message", "Placement is blocked."))
	for reason in reasons:
		return str(reason.get("message", ""))
	return "Placement is valid."

func to_dict() -> Dictionary:
	return {
		"part_id": part_id,
		"action": action,
		"target": target.duplicate(true),
		"transform": transform,
		"occupied_ids": occupied_ids.duplicate(),
		"valid": valid,
		"reasons": reasons.duplicate(true),
		"parameters": parameters.duplicate(true),
		"preview": preview.duplicate(true)
	}
