class_name ShipyardBindings
extends RefCounted

## Single data-driven input binding table for the shipyard (data/shipyard_bindings.json).
## Pure validation guarantees there are no key/mouse collisions; the shipyard key
## handler and the smoke/runtime tests read this same table.

const TABLE_PATH := "res://data/shipyard_bindings.json"

const KEY_NAMES := {
	"KEY_1": KEY_1, "KEY_2": KEY_2, "KEY_3": KEY_3, "KEY_4": KEY_4,
	"KEY_5": KEY_5, "KEY_6": KEY_6, "KEY_7": KEY_7,
	"KEY_ESCAPE": KEY_ESCAPE, "KEY_DELETE": KEY_DELETE, "KEY_BACKSPACE": KEY_BACKSPACE,
	"KEY_F2": KEY_F2, "KEY_F3": KEY_F3, "KEY_S": KEY_S, "KEY_F": KEY_F,
	"KEY_D": KEY_D, "KEY_Z": KEY_Z, "KEY_Y": KEY_Y, "KEY_N": KEY_N,
	"KEY_P": KEY_P, "KEY_H": KEY_H, "KEY_I": KEY_I, "KEY_E": KEY_E,
	"KEY_Q": KEY_Q, "KEY_BRACKETLEFT": KEY_BRACKETLEFT, "KEY_BRACKETRIGHT": KEY_BRACKETRIGHT
}

const MOUSE_BUTTON_NAMES := {
	"MOUSE_BUTTON_LEFT": MOUSE_BUTTON_LEFT,
	"MOUSE_BUTTON_RIGHT": MOUSE_BUTTON_RIGHT,
	"MOUSE_BUTTON_MIDDLE": MOUSE_BUTTON_MIDDLE,
	"MOUSE_BUTTON_WHEEL": MOUSE_BUTTON_WHEEL_UP
}

static var _cached_table: Dictionary = {}

static func load_table(path: String = TABLE_PATH, force_reload: bool = false) -> Dictionary:
	if not force_reload and not _cached_table.is_empty():
		return _cached_table.duplicate(true)
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {}
	_cached_table = parsed
	return parsed.duplicate(true)

static func actions(table: Dictionary) -> Array:
	var raw = table.get("actions", [])
	return raw if raw is Array else []

static func find_action(table: Dictionary, action_id: String) -> Dictionary:
	for raw in actions(table):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == action_id:
			return raw
	return {}

static func _modifiers_of(raw) -> Array[String]:
	var result: Array[String] = []
	if raw is Array:
		for entry in raw:
			var modifier := str(entry).to_lower()
			if not modifier.is_empty():
				result.append(modifier)
	result.sort()
	return result

static func _combo_key(binding: Dictionary) -> String:
	var kind := str(binding.get("kind", ""))
	var gesture := str(binding.get("gesture", ""))
	var target := str(binding.get("key", ""))
	if kind == "mouse":
		target = str(binding.get("button", ""))
	var modifiers := _modifiers_of(binding.get("modifiers", []))
	return "%s|%s|%s|%s" % [kind, target, gesture, "+".join(modifiers)]

static func validate(table: Dictionary) -> Dictionary:
	var seen: Dictionary = {}
	var collisions: Array[String] = []
	var unknown_keys: Array[String] = []
	var unknown_buttons: Array[String] = []
	for raw_action in actions(table):
		if not (raw_action is Dictionary):
			continue
		var action: Dictionary = raw_action
		var action_id := str(action.get("id", ""))
		var bindings = action.get("bindings", [])
		if not (bindings is Array):
			continue
		for raw_binding in bindings:
			if not (raw_binding is Dictionary):
				continue
			var binding: Dictionary = raw_binding
			var kind := str(binding.get("kind", ""))
			var gesture := str(binding.get("gesture", ""))
			var combo := _combo_key(binding)
			if kind == "key":
				var key_name := str(binding.get("key", ""))
				if not KEY_NAMES.has(key_name):
					unknown_keys.append("%s:%s" % [action_id, key_name])
				if gesture.is_empty():
					gesture = "press"
					combo = _combo_key({"kind": kind, "key": key_name, "gesture": gesture, "modifiers": binding.get("modifiers", [])})
			elif kind == "mouse":
				var button_name := str(binding.get("button", ""))
				if not MOUSE_BUTTON_NAMES.has(button_name):
					unknown_buttons.append("%s:%s" % [action_id, button_name])
			if kind == "key" or kind == "mouse":
				if seen.has(combo):
					collisions.append("%s conflicts with %s (%s)" % [action_id, str(seen[combo]), combo])
				else:
					seen[combo] = action_id
			elif kind == "widget":
				var widget_key := "widget|%s|%s" % [str(binding.get("control", "")), gesture]
				if seen.has(widget_key):
					collisions.append("%s conflicts with %s (%s)" % [action_id, str(seen[widget_key]), widget_key])
				else:
					seen[widget_key] = action_id
	return {
		"ok": collisions.is_empty() and unknown_keys.is_empty() and unknown_buttons.is_empty(),
		"collisions": collisions,
		"unknown_keys": unknown_keys,
		"unknown_buttons": unknown_buttons,
		"binding_count": seen.size()
	}

static func _modifier_flags(ctrl: bool, shift: bool, alt: bool) -> Array[String]:
	var result: Array[String] = []
	if ctrl:
		result.append("ctrl")
	if shift:
		result.append("shift")
	if alt:
		result.append("alt")
	result.sort()
	return result

static func _key_name_for_code(keycode: int) -> String:
	for raw_name in KEY_NAMES.keys():
		if int(KEY_NAMES[raw_name]) == keycode:
			return str(raw_name)
	return ""

static func action_for_key(table: Dictionary, keycode: int, ctrl: bool, shift: bool, alt: bool) -> String:
	var key_name := _key_name_for_code(keycode)
	if key_name.is_empty():
		return ""
	var flags := _modifier_flags(ctrl, shift, alt)
	for raw_action in actions(table):
		if not (raw_action is Dictionary):
			continue
		var action: Dictionary = raw_action
		for raw_binding in action.get("bindings", []):
			if not (raw_binding is Dictionary):
				continue
			var binding: Dictionary = raw_binding
			if str(binding.get("kind", "")) != "key":
				continue
			if str(binding.get("key", "")) != key_name:
				continue
			if _modifiers_of(binding.get("modifiers", [])) == flags:
				return str(action.get("id", ""))
	return ""

static func action_for_mouse(table: Dictionary, button_name: String, gesture: String, ctrl: bool, shift: bool, alt: bool) -> String:
	var flags := _modifier_flags(ctrl, shift, alt)
	for raw_action in actions(table):
		if not (raw_action is Dictionary):
			continue
		var action: Dictionary = raw_action
		for raw_binding in action.get("bindings", []):
			if not (raw_binding is Dictionary):
				continue
			var binding: Dictionary = raw_binding
			if str(binding.get("kind", "")) != "mouse":
				continue
			if str(binding.get("button", "")) != button_name or str(binding.get("gesture", "")) != gesture:
				continue
			if _modifiers_of(binding.get("modifiers", [])) == flags:
				return str(action.get("id", ""))
	return ""

static func action_param(table: Dictionary, action_id: String, key: String, fallback: String = "") -> String:
	var action := find_action(table, action_id)
	return str(action.get(key, fallback))

static func action_ids(table: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for raw_action in actions(table):
		if raw_action is Dictionary:
			result.append(str((raw_action as Dictionary).get("id", "")))
	return result
