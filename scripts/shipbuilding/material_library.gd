class_name MaterialLibrary
extends RefCounted

const DATA_PATH := "res://data/shipbuilding.json"

static var _cache: Dictionary = {}

static func load_config(config: Dictionary = {}) -> Dictionary:
	if not config.is_empty():
		return config
	if _cache.is_empty() and FileAccess.file_exists(DATA_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			_cache = parsed
	return _cache

static func get_grid_unit(config: Dictionary = {}) -> float:
	var data := load_config(config)
	return maxf(float(data.get("grid_unit", 0.0)), 0.0001)

static func get_core_node_id(config: Dictionary = {}) -> String:
	var data := load_config(config)
	return str(data.get("core_node_id", "core"))

static func get_girder_types(config: Dictionary = {}) -> Dictionary:
	return load_config(config).get("girder_types", {})

static func get_girder_type(girder_type: String, config: Dictionary = {}) -> Dictionary:
	return get_girder_types(config).get(girder_type, {})

static func get_materials(config: Dictionary = {}, include_reserved: bool = false) -> Dictionary:
	var result: Dictionary = {}
	var raw: Dictionary = load_config(config).get("materials", {})
	for material_id in raw.keys():
		var material: Dictionary = raw[material_id]
		if include_reserved or bool(material.get("available", false)):
			result[str(material_id)] = material
	return result

static func get_material(material_id: String, config: Dictionary = {}) -> Dictionary:
	return load_config(config).get("materials", {}).get(material_id, {})

static func get_hull_budget(hull_class: String, config: Dictionary = {}) -> Dictionary:
	return load_config(config).get("hull_budgets", {}).get(hull_class, {})

static func effective_girder(girder_type: String, material_id: String, config: Dictionary = {}) -> Dictionary:
	var girder := get_girder_type(girder_type, config)
	var material := get_material(material_id, config)
	if girder.is_empty() or material.is_empty():
		return {}
	var mass_multiplier := float(material.get("mass_multiplier", 0.0))
	var strength_multiplier := float(material.get("strength_multiplier", 0.0))
	var stiffness_multiplier := float(material.get("stiffness_multiplier", 0.0))
	return {
		"girder_type": girder_type,
		"material": material_id,
		"label": str(girder.get("label", girder_type)),
		"mass_per_length": float(girder.get("mass_per_length", 0.0)) * mass_multiplier,
		"strength_rating": float(girder.get("strength_rating", 0.0)) * strength_multiplier,
		"section_area": float(girder.get("section_area", 0.0)),
		"section_modulus": float(girder.get("section_modulus", 0.0)),
		"stiffness": float(girder.get("stiffness", 0.0)) * stiffness_multiplier,
		"cost_per_length": float(girder.get("cost_per_length", 0.0)) * float(material.get("cost_multiplier", 0.0)),
		"mass_multiplier": mass_multiplier,
		"strength_multiplier": strength_multiplier,
		"stiffness_multiplier": stiffness_multiplier,
		"has_endurance_limit": bool(material.get("has_endurance_limit", false)),
		"endurance_threshold": float(material.get("endurance_threshold", 0.0)),
		"color": PaletteData.resolved_hex(str(girder.get("color", material.get("color", "palette:ship.material.steel"))), PaletteData.hex("ship.material.steel")),
		"material_color": PaletteData.resolved_hex(str(material.get("color", "palette:ship.material.steel")), PaletteData.hex("ship.material.steel")),
		"visual_thickness": float(girder.get("visual_thickness", 0.1))
	}

static func panel_properties(material_id: String, thickness: float, length: float, config: Dictionary = {}, span_override: float = -1.0) -> Dictionary:
	var data := load_config(config)
	var material := get_material(material_id, config)
	var panel_config: Dictionary = data.get("panel", {})
	var span := maxf(float(panel_config.get("span", 1.0)), 0.0)
	if span_override > 0.0:
		span = span_override
	var clamped_thickness := maxf(thickness, 0.0)
	var area := maxf(length, 0.0) * span
	var mass := area * clamped_thickness * float(material.get("panel_density", 0.0))
	var armor := area * clamped_thickness * float(material.get("panel_armor_density", 0.0))
	var cost := mass * float(material.get("cost_multiplier", 0.0))
	return {
		"material": material_id,
		"thickness": clamped_thickness,
		"area": area,
		"mass": mass,
		"armor": armor,
		"cost": cost,
		"color": PaletteData.resolved_hex(str(material.get("color", "palette:ship.material.steel")), PaletteData.hex("ship.material.steel"))
	}

static func classify_stress(material_id: String, stress_ratio: float, config: Dictionary = {}) -> String:
	var data := load_config(config)
	var material := get_material(material_id, config)
	var stress_config: Dictionary = data.get("stress", {})
	var overstressed_ratio := float(stress_config.get("overstressed_ratio", 1.0))
	var epsilon := maxf(float(stress_config.get("zero_load_epsilon", 0.0)), 0.0)
	if stress_ratio >= overstressed_ratio - epsilon:
		return "overstressed"
	if stress_ratio <= epsilon:
		return "safe"
	if bool(material.get("has_endurance_limit", false)) and stress_ratio < float(material.get("endurance_threshold", 0.0)):
		return "safe"
	return "marginal"

static func stress_color(classification: String, config: Dictionary = {}) -> Color:
	var stress_config: Dictionary = load_config(config).get("stress", {})
	match classification:
		"safe":
			return PaletteData.resolve(str(stress_config.get("safe_color", "palette:ship.stress.safe")), PaletteData.color("ship.stress.safe"))
		"marginal":
			return PaletteData.resolve(str(stress_config.get("marginal_color", "palette:ship.stress.marginal")), PaletteData.color("ship.stress.marginal"))
		"overstressed":
			return PaletteData.resolve(str(stress_config.get("overstressed_color", "palette:ship.stress.overstressed")), PaletteData.color("ship.stress.overstressed"))
		_:
			return PaletteData.color("ui.text")

static func fatigue_config(config: Dictionary = {}) -> Dictionary:
	return load_config(config).get("fatigue", {})
