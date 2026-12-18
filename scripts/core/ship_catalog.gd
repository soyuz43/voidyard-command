extends Node

const HULLS_PATH := "res://data/hulls.json"
const COMPONENTS_PATH := "res://data/components.json"
const COMBAT_PATH := "res://data/combat.json"
const SHIPBUILDING_PATH := "res://data/shipbuilding.json"

var hulls: Dictionary = {}
var hull_order: Array[String] = []
var components: Dictionary = {}
var components_by_category: Dictionary = {}
var combat: Dictionary = {}
var shipbuilding: Dictionary = {}
var parts: Dictionary = {}
var part_order: Array[String] = []
var load_error: String = ""

func _ready() -> void:
	reload()

func reload() -> void:
	hulls.clear()
	hull_order.clear()
	components.clear()
	components_by_category.clear()
	combat.clear()
	shipbuilding.clear()
	parts.clear()
	part_order.clear()
	load_error = ""
	for category in ShipCalculator.CATEGORY_ORDER:
		components_by_category[category] = []

	var hull_doc = _read_json(HULLS_PATH)
	if hull_doc != null:
		_parse_hulls(hull_doc)
	var component_doc = _read_json(COMPONENTS_PATH)
	if component_doc != null:
		_parse_components(component_doc)
	var combat_doc = _read_json(COMBAT_PATH)
	if combat_doc != null:
		_parse_combat(combat_doc)
	var shipbuilding_doc = _read_json(SHIPBUILDING_PATH)
	if shipbuilding_doc != null:
		_parse_shipbuilding(shipbuilding_doc)
	_parse_parts()

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		load_error = "Missing data file: %s" % path
		push_error(load_error)
		return null
	var text := FileAccess.get_file_as_string(path)
	var parser := JSON.new()
	var err := parser.parse(text)
	if err != OK:
		load_error = "Invalid JSON in %s at line %d: %s" % [path, parser.get_error_line(), parser.get_error_message()]
		push_error(load_error)
		return null
	return parser.data

func _parse_hulls(data: Variant) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		load_error = "Hull catalog root must be an object."
		return
	var items = data.get("hulls", [])
	if typeof(items) != TYPE_ARRAY:
		load_error = "Hull catalog must contain a 'hulls' array."
		return
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var hull: Dictionary = raw
		var hull_id := str(hull.get("id", "")).strip_edges()
		if hull_id.is_empty() or hulls.has(hull_id):
			continue
		hulls[hull_id] = hull
		hull_order.append(hull_id)

func _parse_components(data: Variant) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		load_error = "Component catalog root must be an object."
		return
	var items = data.get("components", [])
	if typeof(items) != TYPE_ARRAY:
		load_error = "Component catalog must contain a 'components' array."
		return
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var component: Dictionary = raw
		var component_id := str(component.get("id", "")).strip_edges()
		if component_id.is_empty() or components.has(component_id):
			continue
		components[component_id] = component
		var category := str(component.get("category", ""))
		if not components_by_category.has(category):
			components_by_category[category] = []
		components_by_category[category].append(component)

func _parse_combat(data: Variant) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		load_error = "Combat configuration root must be an object."
		return
	combat = data

func _parse_shipbuilding(data: Variant) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		load_error = "Shipbuilding configuration root must be an object."
		return
	shipbuilding = data

func _parse_parts() -> void:
	for definition in PartCatalog.all_parts(shipbuilding, components, true):
		if definition == null or definition.id.is_empty():
			continue
		parts[definition.id] = definition
		part_order.append(definition.id)

func get_hull(hull_id: String) -> Dictionary:
	return hulls.get(hull_id, {})

func get_component(component_id: String) -> Dictionary:
	return components.get(component_id, {})

func get_part_definitions(include_reserved: bool = false) -> Array[PartDefinition]:
	var result: Array[PartDefinition] = []
	for part_id in part_order:
		var definition: PartDefinition = parts.get(part_id, null)
		if definition == null:
			continue
		if not include_reserved and definition.category == "panel" and not bool(MaterialLibrary.get_material(definition.material_id, shipbuilding).get("available", true)):
			continue
		result.append(definition)
	return result

func get_part_definition(part_id: String) -> PartDefinition:
	if parts.has(part_id):
		return parts[part_id]
	return PartCatalog.get_part(part_id, shipbuilding, components)

func get_parts_for_category(category: String) -> Array[PartDefinition]:
	var result: Array[PartDefinition] = []
	for definition in get_part_definitions(true):
		if definition.category == category:
			result.append(definition)
	return result

func get_components_for(category: String) -> Array:
	return components_by_category.get(category, [])

func get_combat_config() -> Dictionary:
	return combat

func get_shipbuilding_config() -> Dictionary:
	return shipbuilding

func get_hull_budget(hull_id: String) -> Dictionary:
	return MaterialLibrary.get_hull_budget(hull_id, shipbuilding)

func get_girder_types() -> Dictionary:
	return MaterialLibrary.get_girder_types(shipbuilding)

func get_available_materials() -> Dictionary:
	return MaterialLibrary.get_materials(shipbuilding, false)

func get_all_materials() -> Dictionary:
	return MaterialLibrary.get_materials(shipbuilding, true)

func get_formation_template(template_id: String) -> Dictionary:
	var formations: Dictionary = combat.get("formations", {})
	var templates: Dictionary = formations.get("templates", {})
	if templates.has(template_id):
		return templates[template_id]
	var default_id := str(formations.get("default_template", ""))
	return templates.get(default_id, {})

func get_roe_states() -> Dictionary:
	return combat.get("roe", {}).get("states", {})

func make_default_design(hull_id: String) -> ShipDesign:
	var hull: Dictionary = get_hull(hull_id)
	var blueprint := BlueprintSerializer.create_default_blueprint(hull_id, hull, components, shipbuilding)
	var storage := {
		"design_id": hull_id,
		"name": str(hull.get("default_name", hull.get("name", "Unnamed Design"))),
		"blueprint": blueprint
	}
	var design := ShipDesign.from_storage_dict(storage, shipbuilding)
	return design

func make_empty_design(hull_id: String) -> ShipDesign:
	var hull: Dictionary = get_hull(hull_id)
	var blueprint := BlueprintSerializer.create_empty_blueprint(hull_id, shipbuilding)
	var storage := {
		"design_id": hull_id,
		"name": "%s Custom" % str(hull.get("name", "Custom Hull")),
		"blueprint": blueprint
	}
	return ShipDesign.from_storage_dict(storage, shipbuilding)

func component_summary(component: Dictionary) -> String:
	var category := str(component.get("category", ""))
	var parts := PackedStringArray()
	var dimensions = component.get("dimensions", {})
	if dimensions is Dictionary:
		parts.append("%.1f x %.1f x %.1f m" % [
			float((dimensions as Dictionary).get("width", 0.0)),
			float((dimensions as Dictionary).get("height", 0.0)),
			float((dimensions as Dictionary).get("depth", 0.0))
		])
	match category:
		"reactor":
			parts.append("+%d PWR" % int(component.get("power_generated", 0)))
		"engine":
			parts.append("%d THRUST" % int(component.get("thrust", 0)))
			parts.append("Isp %.0f s" % float(component.get("isp", 0.0)))
			parts.append("%.3f FUEL/s" % float(component.get("fuel_burn_rate", 0.0)))
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
		"fuel_tank":
			parts.append("%.0f t FUEL" % float(component.get("fuel_capacity", 0.0)))
		"shield":
			parts.append("%d SHIELD" % int(component.get("shield_capacity", 0)))
			parts.append("%.1f REGEN/s" % float(component.get("shield_regen", 0.0)))
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
		"weapon":
			parts.append("%d DMG x %.2f/s" % [int(component.get("damage", 0)), float(component.get("fire_rate", 0.0))])
			parts.append("RNG %d" % int(component.get("range", 0)))
			var mount_class := str(component.get("mount_class", "fixed_forward"))
			if not mount_class.is_empty():
				parts.append("%s %.0f deg/s" % [mount_class.replace("_", " ").to_upper(), float(component.get("traversal_deg_per_sec", 0.0))])
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
		"armor":
			parts.append("+%d ARMOR" % int(component.get("armor", 0)))
		"crew":
			parts.append("+%d BERTHS" % int(component.get("crew_capacity", 0)))
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
		"bridge":
			parts.append("%d CREW" % int(component.get("crew", 0)))
			parts.append("+%d BERTHS" % int(component.get("crew_capacity", 0)))
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
		"hardpoint":
			parts.append("WEAPON / SENSOR MOUNT")
		"conduit":
			var resource_label := "POWER"
			for raw_port in component.get("ports", []):
				if raw_port is Dictionary and str((raw_port as Dictionary).get("type", "")).begins_with("fuel"):
					resource_label = "FUEL"
					break
			parts.append("%s LINK" % resource_label)
			for raw_port in component.get("ports", []):
				if raw_port is Dictionary and float((raw_port as Dictionary).get("capacity", 0.0)) > 0.0:
					parts.append("%.0f CAP" % float((raw_port as Dictionary).get("capacity", 0.0)))
					break
		"utility":
			if float(component.get("accuracy_bonus", 0.0)) > 0.0:
				parts.append("+%d%% ACC" % roundi(float(component.get("accuracy_bonus", 0.0)) * 100.0))
			if float(component.get("range_bonus", 0.0)) > 0.0:
				parts.append("+%d%% RNG" % roundi(float(component.get("range_bonus", 0.0)) * 100.0))
			if float(component.get("hull_repair", 0.0)) > 0.0:
				parts.append("+%.0f HULL/s" % float(component.get("hull_repair", 0.0)))
			if float(component.get("shield_regen_bonus", 0.0)) > 0.0:
				parts.append("+%d%% SHIELD REGEN" % roundi(float(component.get("shield_regen_bonus", 0.0)) * 100.0))
			if float(component.get("turn_rate_bonus", 0.0)) > 0.0:
				parts.append("+%d%% TURN" % roundi(float(component.get("turn_rate_bonus", 0.0)) * 100.0))
			if float(component.get("power_storage", 0.0)) > 0.0:
				parts.append("%.0f POWER STORAGE" % float(component.get("power_storage", 0.0)))
			if float(component.get("heat_dissipation", 0.0)) > 0.0:
				parts.append("%.0f HEAT" % float(component.get("heat_dissipation", 0.0)))
			parts.append("%d PWR" % int(component.get("power_draw", 0)))
	parts.append("%dt" % roundi(float(component.get("mass", 0.0))))
	parts.append("%dcr" % int(component.get("cost", 0)))
	return "%s | %s" % [str(component.get("name", "Unknown")), " | ".join(parts)]

func component_tooltip(component: Dictionary) -> String:
	var description := str(component.get("description", ""))
	if description.is_empty():
		return component_summary(component)
	return "%s\n%s" % [description, component_summary(component)]
