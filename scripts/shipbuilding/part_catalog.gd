class_name PartCatalog
extends RefCounted

const PartDefinitionScript = preload("res://scripts/shipbuilding/part_definition.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const COMPONENTS_PATH := "res://data/components.json"
const LEGACY_CATEGORY_ORDER := ["girder", "panel", "reactor", "engine", "shield", "weapon", "armor", "utility"]

static var _components_cache: Dictionary = {}

static func category_order(config: Dictionary = {}) -> Array[String]:
	var data := MaterialLibraryScript.load_config(config)
	var raw: Array = data.get("part_categories", LEGACY_CATEGORY_ORDER)
	var result: Array[String] = []
	for entry in raw:
		var category := str(entry)
		if not category.is_empty() and not result.has(category):
			result.append(category)
	for category in LEGACY_CATEGORY_ORDER:
		if not result.has(category):
			result.append(category)
	return result

static func all_parts(config: Dictionary = {}, components: Dictionary = {}, include_reserved: bool = false) -> Array[PartDefinition]:
	var data := MaterialLibraryScript.load_config(config)
	var component_map := components if not components.is_empty() else _load_components()
	var result: Array[PartDefinition] = []
	for girder_id in _sorted_keys(data.get("girder_types", {})):
		result.append(_make_girder_definition(girder_id, data))
	if include_reserved:
		var visuals: Dictionary = data.get("visuals", {})
		result.append(_make_panel_definition("steel", data, visuals))
		for material_id in _sorted_keys(data.get("materials", {})):
			if material_id == "steel":
				continue
			result.append(_make_panel_definition(material_id, data, visuals))
	else:
		for material_id in _sorted_keys(MaterialLibraryScript.get_materials(data, false)):
			result.append(_make_panel_definition(material_id, data, data.get("visuals", {})))
	for component_id in _sorted_keys(component_map):
		result.append(_make_module_definition(component_id, component_map[component_id], data))
	var order := category_order(data)
	result.sort_custom(func(first: PartDefinition, second: PartDefinition) -> bool:
		var first_index := order.find(first.category)
		var second_index := order.find(second.category)
		if first_index != second_index:
			return first_index < second_index
		return first.id < second.id)
	return result

static func get_part(part_id: String, config: Dictionary = {}, components: Dictionary = {}) -> PartDefinition:
	var normalized := part_id.strip_edges()
	if normalized.is_empty():
		return null
	for definition in all_parts(config, components, true):
		if definition.id == normalized or definition.source_id == normalized:
			return definition
	match normalized:
		"node", "joint", "node:joint":
			return make_node_definition(config)
	return null

static func get_parts_for_category(category: String, config: Dictionary = {}, components: Dictionary = {}, include_reserved: bool = false) -> Array[PartDefinition]:
	var result: Array[PartDefinition] = []
	for definition in all_parts(config, components, include_reserved):
		if definition.category == category:
			result.append(definition)
	return result

static func make_node_definition(config: Dictionary = {}) -> PartDefinition:
	var data := MaterialLibraryScript.load_config(config)
	var node_config: Dictionary = data.get("node_definition", {})
	var joint_config: Dictionary = data.get("visuals", {}).get("node_joint", {})
	var fallback_size := Vector3.ONE * maxf(float(joint_config.get("radius", 0.15)) * 2.0, 0.05)
	var dimensions := dimensions_from_data(node_config.get("dimensions", {}), fallback_size)
	var definition := PartDefinitionScript.new()
	definition.id = "node:joint"
	definition.source_id = "node"
	definition.name = "Structural Joint"
	definition.label = "Joint"
	definition.category = "node"
	definition.description = "A freeform structural endpoint or girder anchor."
	definition.icon = "node"
	definition.placement_behavior = PartDefinitionScript.PLACEMENT_NODE
	definition.allowed_targets = ["work_plane"]
	definition.dimensions = dimensions
	definition.footprint = dimensions
	definition.footprint_cells = footprint_cells_for(dimensions, float(data.get("grid_unit", 0.5)))
	definition.mount_type = "structural"
	definition.connection_ports = _normalize_ports(node_config.get("ports", []))
	definition.ports = definition.connection_ports.duplicate(true)
	definition.validation_requirements = ["unique_position", "envelope"]
	definition.visual_profile_id = "node:joint"
	return definition

static func _make_girder_definition(girder_id: String, data: Dictionary) -> PartDefinition:
	var girder: Dictionary = data.get("girder_types", {}).get(girder_id, {})
	var profile: Dictionary = data.get("visuals", {}).get("girder_profiles", {}).get(girder_id, {})
	var thickness := maxf(float(girder.get("visual_thickness", profile.get("width", 0.14))), 0.03)
	var definition := PartDefinitionScript.new()
	definition.id = "girder:%s" % girder_id
	definition.source_id = girder_id
	definition.name = str(girder.get("label", girder_id))
	definition.label = definition.name
	definition.category = "girder"
	definition.description = "%.1f t/m | %.0f strength | %.0f cr/m" % [
		float(girder.get("mass_per_length", 0.0)),
		float(girder.get("strength_rating", 0.0)),
		float(girder.get("cost_per_length", 0.0))
	]
	definition.icon = "girder"
	definition.placement_behavior = PartDefinitionScript.PLACEMENT_GIRDER
	definition.allowed_targets = ["node", "grid_point"]
	var fallback_dimensions := Vector3(thickness, thickness, maxf(float(data.get("grid_unit", 0.5)), 0.01) * 4.0)
	var dimensions := dimensions_from_data(girder.get("dimensions", {}), fallback_dimensions)
	definition.connection_ports = [
		{"id": "a", "role": "anchor"},
		{"id": "b", "role": "endpoint"}
	]
	definition.ports = _normalize_ports(girder.get("ports", []))
	definition.dimensions = dimensions
	definition.footprint = dimensions
	definition.footprint_cells = footprint_cells_for(dimensions, float(data.get("grid_unit", 0.5)))
	definition.mount_type = "structural"
	definition.conduit_capable = bool(girder.get("conduit_capable", true))
	definition.validation_requirements = [
		"material_available", "endpoints_exist", "endpoints_distinct", "length_limits",
		"no_duplicate_edge", "collision", "envelope", "budget"
	]
	definition.gameplay_stats = girder.duplicate(true)
	definition.visual_profile_id = "girder:%s" % girder_id
	definition.girder_type = girder_id
	definition.parameters = {"visual_thickness": thickness, "nominal_length": dimensions.z}
	return definition

static func _make_panel_definition(material_id: String, data: Dictionary, visuals: Dictionary) -> PartDefinition:
	var material: Dictionary = data.get("materials", {}).get(material_id, {})
	var panel_config: Dictionary = data.get("panel", {})
	var panel_visual: Dictionary = visuals.get("panel", {})
	var definition := PartDefinitionScript.new()
	definition.id = "panel:%s" % material_id
	definition.source_id = material_id
	definition.name = "%s Panel" % str(material.get("label", material_id))
	definition.label = definition.name
	definition.category = "panel"
	definition.description = "Armor %.0f density | %.2f mass x | %.2f cost x" % [
		float(material.get("panel_armor_density", 0.0)),
		float(material.get("mass_multiplier", 1.0)),
		float(material.get("cost_multiplier", 1.0))
	]
	definition.icon = "panel"
	definition.placement_behavior = PartDefinitionScript.PLACEMENT_PANEL
	definition.allowed_targets = ["edge"]
	var fallback_dimensions := Vector3(
		maxf(float(panel_config.get("span", 1.0)), 0.05),
		maxf(float(panel_visual.get("visual_thickness", 0.09)), 0.02),
		maxf(float(panel_config.get("span", 1.0)), 0.05)
	)
	var dimensions := dimensions_from_data(material.get("dimensions", {}), fallback_dimensions)
	definition.ports = _normalize_ports(material.get("ports", []))
	definition.dimensions = dimensions
	definition.footprint = dimensions
	definition.footprint_cells = footprint_cells_for(dimensions, float(data.get("grid_unit", 0.5)))
	definition.mount_type = "structural"
	definition.conduit_capable = bool(material.get("conduit_capable", true))
	definition.validation_requirements = [
		"edge_exists", "face_valid", "face_not_parallel", "no_duplicate_panel",
		"collision", "envelope", "budget"
	]
	definition.gameplay_stats = material.duplicate(true)
	definition.visual_profile_id = "panel:%s" % material_id
	definition.material_id = material_id
	definition.parameters = {
		"default_thickness": float(panel_config.get("default_thickness", 0.1)),
		"min_thickness": float(panel_config.get("min_thickness", 0.05)),
		"max_thickness": float(panel_config.get("max_thickness", 0.3)),
		"allowed_faces": panel_config.get("allowed_faces", ["+x", "-x", "+y", "-y", "+z", "-z"]).duplicate()
	}
	return definition

static func _make_module_definition(component_id: String, component: Dictionary, data: Dictionary) -> PartDefinition:
	var category := str(component.get("category", "utility"))
	var module_visual: Dictionary = data.get("visuals", {}).get("modules", {}).get(category, {})
	var raw_size = module_visual.get("size", [0.24, 0.24, 0.24])
	var size := Vector3(0.24, 0.24, 0.24)
	if raw_size is Array and (raw_size as Array).size() >= 3:
		size = Vector3(float(raw_size[0]), float(raw_size[1]), float(raw_size[2]))
	var dimensions := dimensions_from_data(component.get("dimensions", {}), size)
	var normal_options: Array = data.get("mount_normal_options", ["+x", "-x", "+y", "-y", "+z", "-z"])
	var default_normal := str(data.get("default_module_normals", {}).get(category, "+x"))
	var ports: Array[Dictionary] = []
	for face in normal_options:
		ports.append({
			"id": "mount",
			"face": str(face),
			"normal": str(face),
			"default": str(face) == default_normal
		})
	var definition := PartDefinitionScript.new()
	definition.id = "module:%s" % component_id
	definition.source_id = component_id
	definition.name = str(component.get("name", component_id))
	definition.label = definition.name
	definition.category = category
	definition.description = str(component.get("description", ""))
	definition.icon = category
	definition.placement_behavior = PartDefinitionScript.PLACEMENT_MODULE
	definition.allowed_targets = ["port"]
	definition.connection_ports = ports
	definition.ports = _normalize_ports(component.get("ports", []))
	definition.dimensions = dimensions
	definition.footprint = dimensions
	definition.footprint_cells = footprint_cells_for(dimensions, float(data.get("grid_unit", 0.5)))
	definition.mount_type = str(component.get("mount_type", "structural"))
	definition.conduit_capable = bool(component.get("conduit_capable", false))
	definition.validation_requirements = [
		"node_exists", "component_valid", "port_available", "collision", "envelope", "budget"
	]
	definition.gameplay_stats = component.duplicate(true)
	definition.visual_profile_id = "module:%s:%s" % [category, component_id]
	definition.component_id = component_id
	definition.parameters = {
		"default_normal": default_normal,
		"mount_type": str(component.get("mount_type", "structural")),
		"stackable": bool(component.get("stackable", false))
	}
	return definition

static func dimensions_from_data(raw, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if raw is Vector3:
		return raw
	if raw is Dictionary:
		return Vector3(
			maxf(float(raw.get("width", raw.get("x", fallback.x))), 0.01),
			maxf(float(raw.get("height", raw.get("y", fallback.y))), 0.01),
			maxf(float(raw.get("depth", raw.get("z", fallback.z))), 0.01)
		)
	if raw is Array and (raw as Array).size() >= 3:
		return Vector3(
			maxf(float(raw[0]), 0.01),
			maxf(float(raw[1]), 0.01),
			maxf(float(raw[2]), 0.01)
		)
	return fallback

static func footprint_cells_for(dimensions: Vector3, grid_unit: float) -> Vector3i:
	var unit := maxf(grid_unit, 0.0001)
	return Vector3i(
		maxi(1, ceili(maxf(dimensions.x, 0.0) / unit)),
		maxi(1, ceili(maxf(dimensions.y, 0.0) / unit)),
		maxi(1, ceili(maxf(dimensions.z, 0.0) / unit))
	)

static func _normalize_ports(raw_ports) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not (raw_ports is Array):
		return result
	for raw in raw_ports:
		if not (raw is Dictionary):
			continue
		var port: Dictionary = (raw as Dictionary).duplicate(true)
		if not port.has("id") or not port.has("type"):
			continue
		port["id"] = str(port.get("id", ""))
		port["type"] = str(port.get("type", ""))
		port["position"] = _vector_array(port.get("position", [0.0, 0.0, 0.0]))
		port["normal"] = _vector_array(port.get("normal", [0.0, 1.0, 0.0]))
		if port.has("capacity"):
			port["capacity"] = float(port.get("capacity", 0.0))
		result.append(port)
	return result

static func _vector_array(raw) -> Array:
	if raw is Vector3:
		return [raw.x, raw.y, raw.z]
	if raw is Array and (raw as Array).size() >= 3:
		return [float(raw[0]), float(raw[1]), float(raw[2])]
	return [0.0, 0.0, 0.0]

static func _load_components() -> Dictionary:
	if not _components_cache.is_empty():
		return _components_cache
	if not FileAccess.file_exists(COMPONENTS_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(COMPONENTS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	for raw in parsed.get("components", []):
		if raw is Dictionary:
			var component: Dictionary = raw
			_components_cache[str(component.get("id", ""))] = component
	return _components_cache

static func _sorted_keys(source: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in source.keys():
		result.append(str(key))
	result.sort()
	return result
