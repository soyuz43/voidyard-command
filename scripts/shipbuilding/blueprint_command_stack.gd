class_name BlueprintCommandStack
extends RefCounted

var revision: int = 0
var saved_fingerprint: String = ""
var _undo_entries: Array[Dictionary] = []
var _redo_entries: Array[Dictionary] = []

func reset(initial_fingerprint: String = "") -> void:
	revision = 0
	saved_fingerprint = initial_fingerprint
	_undo_entries.clear()
	_redo_entries.clear()

func record(before_snapshot: Dictionary, after_snapshot: Dictionary, label: String = "Edit") -> void:
	_undo_entries.append({
		"label": label,
		"before": before_snapshot.duplicate(true),
		"after": after_snapshot.duplicate(true)
	})
	if _undo_entries.size() > 100:
		_undo_entries.pop_front()
	_redo_entries.clear()
	revision += 1

func undo() -> Dictionary:
	if _undo_entries.is_empty():
		return {}
	var entry: Dictionary = _undo_entries.pop_back()
	_redo_entries.append(entry)
	revision += 1
	return {"snapshot": (entry.get("before", {}) as Dictionary).duplicate(true), "label": str(entry.get("label", "Edit"))}

func redo() -> Dictionary:
	if _redo_entries.is_empty():
		return {}
	var entry: Dictionary = _redo_entries.pop_back()
	_undo_entries.append(entry)
	revision += 1
	return {"snapshot": (entry.get("after", {}) as Dictionary).duplicate(true), "label": str(entry.get("label", "Edit"))}

func can_undo() -> bool:
	return not _undo_entries.is_empty()

func can_redo() -> bool:
	return not _redo_entries.is_empty()

func undo_label() -> String:
	if _undo_entries.is_empty():
		return ""
	return str((_undo_entries.back() as Dictionary).get("label", "Edit"))

func redo_label() -> String:
	if _redo_entries.is_empty():
		return ""
	return str((_redo_entries.back() as Dictionary).get("label", "Edit"))

func latest_label() -> String:
	if not _undo_entries.is_empty():
		return str((_undo_entries.back() as Dictionary).get("label", "Edit"))
	return ""

func mark_saved(fingerprint: String) -> void:
	saved_fingerprint = fingerprint

func is_dirty(current_fingerprint: String) -> bool:
	return not saved_fingerprint.is_empty() and current_fingerprint != saved_fingerprint

func undo_depth() -> int:
	return _undo_entries.size()

func redo_depth() -> int:
	return _redo_entries.size()
