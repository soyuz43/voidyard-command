class_name PaletteData
extends RefCounted

const PALETTE_PATH := "res://data/palette.json"

static var _loaded: bool = false
static var _colors: Dictionary = {}
static var _exceptions: Dictionary = {}
static var _blue_margin: float = 0.015
static var _load_error: String = ""

static func reload() -> void:
	_loaded = false
	_colors.clear()
	_exceptions.clear()
	_blue_margin = 0.015
	_load_error = ""
	_ensure_loaded()

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(PALETTE_PATH):
		_load_error = "Missing palette file: %s" % PALETTE_PATH
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PALETTE_PATH))
	if not (parsed is Dictionary):
		_load_error = "Palette file is not a JSON object."
		return
	var root: Dictionary = parsed
	var raw_colors = root.get("colors", {})
	if raw_colors is Dictionary:
		for raw_key in (raw_colors as Dictionary).keys():
			_colors[str(raw_key)] = str((raw_colors as Dictionary)[raw_key])
	var guardrail: Dictionary = root.get("blue_guardrail", {}) if root.get("blue_guardrail", {}) is Dictionary else {}
	_blue_margin = float(guardrail.get("dominant_margin", 0.015))
	var raw_exceptions = guardrail.get("exceptions", {})
	if raw_exceptions is Dictionary:
		for raw_key in (raw_exceptions as Dictionary).keys():
			_exceptions[str(raw_key)] = str((raw_exceptions as Dictionary)[raw_key])

static func load_error() -> String:
	_ensure_loaded()
	return _load_error

static func token_names() -> Array[String]:
	_ensure_loaded()
	var names: Array[String] = []
	for raw_key in _colors.keys():
		names.append(str(raw_key))
	names.sort()
	return names

static func all_colors() -> Dictionary:
	_ensure_loaded()
	return _colors.duplicate(true)

static func blue_exceptions() -> Dictionary:
	_ensure_loaded()
	return _exceptions.duplicate(true)

static func blue_dominant_margin() -> float:
	_ensure_loaded()
	return _blue_margin

static func has_color(token: String) -> bool:
	_ensure_loaded()
	return _colors.has(token)

static func hex(token: String, fallback: String = "#ff00ff") -> String:
	_ensure_loaded()
	return str(_colors.get(token, fallback))

static func color(token: String, alpha_override: float = -1.0) -> Color:
	var value := Color.from_string(hex(token), Color.MAGENTA)
	if alpha_override >= 0.0:
		value.a = clampf(alpha_override, 0.0, 1.0)
	return value

static func resolve(raw_value: String, fallback: Color = Color.MAGENTA) -> Color:
	var text := raw_value.strip_edges()
	if text.begins_with("palette:"):
		return color(text.trim_prefix("palette:"), -1.0)
	if text.is_empty():
		return fallback
	return Color.from_string(text, fallback)

static func resolve_required(raw_value: String, context: String = "") -> Color:
	var text := raw_value.strip_edges()
	if text.begins_with("palette:"):
		return color(text.trim_prefix("palette:"), -1.0)
	if not text.is_empty():
		var parsed := Color.from_string(text, Color.MAGENTA)
		if parsed != Color.MAGENTA:
			return parsed
	var label := context if not context.is_empty() else "palette reference"
	push_error("Missing or invalid %s: %s" % [label, raw_value])
	return Color.MAGENTA

static func resolved_hex(raw_value: String, fallback: String = "#ff00ff") -> String:
	var text := raw_value.strip_edges()
	if text.begins_with("palette:"):
		return hex(text.trim_prefix("palette:"), fallback)
	return text if not text.is_empty() else fallback

static func with_alpha(source: Color, alpha: float) -> Color:
	var result := source
	result.a = clampf(alpha, 0.0, 1.0)
	return result
