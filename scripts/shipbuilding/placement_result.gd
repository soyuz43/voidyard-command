class_name PlacementResult
extends RefCounted

var ok: bool = false
var operation: Dictionary = {}
var reasons: Array[Dictionary] = []
var message: String = ""
var candidate: PlacementCandidate = null
var changed_ids: Array[String] = []

func add_reason(code: String, text: String, blocking: bool = true) -> void:
	reasons.append({
		"code": code,
		"message": text,
		"blocking": blocking
	})

func error_codes() -> Array[String]:
	var result: Array[String] = []
	for reason in reasons:
		if bool(reason.get("blocking", true)):
			result.append(str(reason.get("code", "")))
	return result

func to_dict() -> Dictionary:
	return {
		"ok": ok,
		"operation": operation.duplicate(true),
		"reasons": reasons.duplicate(true),
		"message": message,
		"changed_ids": changed_ids.duplicate()
	}
