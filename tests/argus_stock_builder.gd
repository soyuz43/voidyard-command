extends SceneTree

## Generates the two Argus stock designs and writes them into
## data/designs_stock.json. Run with:
##   godot --headless --path . --script res://tests/argus_stock_builder.gd

const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const BlueprintSerializerScript = preload("res://scripts/shipbuilding/blueprint_serializer.gd")

const STOCK_PATH := "res://data/designs_stock.json"

const CARRIER_LOADOUT := [
	"plasma_drive", "plasma_drive", "plasma_drive",
	"fusion_core", "fusion_core", "fusion_core", "antimatter_core",
	"plasma_battery", "point_defense", "point_defense", "pulse_laser",
	"deflector_mk2", "deflector_mk1",
	"targeting_uplink", "sensor_array", "damage_control", "capacitor_bank",
	"radiator_array", "vector_thrusters", "command_bridge", "crew_quarters",
	"crew_quarters", "vent_hatch", "vent_hatch", "vent_hatch",
	"composite_plating", "composite_plating", "ceramic_plating",
	"fuel_tank_large", "fuel_tank_large"
]

const SIEGE_LOADOUT := [
	"plasma_drive", "plasma_drive", "plasma_drive",
	"fusion_core", "fusion_core", "fusion_core", "antimatter_core",
	"rail_cannon", "rail_cannon", "rail_cannon", "plasma_battery", "plasma_battery",
	"point_defense", "pulse_laser", "pulse_laser",
	"deflector_mk2", "deflector_mk2", "aegis_array",
	"targeting_uplink", "sensor_array", "damage_control", "capacitor_bank",
	"radiator_array", "vector_thrusters", "command_bridge", "crew_quarters",
	"crew_quarters", "crew_quarters", "vent_hatch", "vent_hatch",
	"reactive_plating", "composite_plating", "composite_plating", "composite_plating",
	"fuel_tank_large", "fuel_tank_large"
]

var _components: Dictionary = {}
var _shipbuilding: Dictionary = {}
var _combat: Dictionary = {}
var _hulls: Dictionary = {}

func _initialize() -> void:
	_load_data()
	var carrier := _build_design("stock_argus_carrier", "Argus Carrier Flagship", CARRIER_LOADOUT, true)
	var siege := _build_design("stock_argus_siege", "Argus Siege Platform", SIEGE_LOADOUT, false)
	if carrier.is_empty() or siege.is_empty():
		print("ARGUS STOCK GENERATION FAILED")
		quit(1)
		return
	_write_stock_designs([carrier, siege])
	print("ARGUS STOCK DESIGNS WRITTEN")
	quit(0)

func _load_data() -> void:
	var comp_doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/components.json"))
	for raw_comp in (comp_doc as Dictionary).get("components", []):
		_components[str((raw_comp as Dictionary).get("id", ""))] = raw_comp
	_shipbuilding = JSON.parse_string(FileAccess.get_file_as_string("res://data/shipbuilding.json"))
	_combat = JSON.parse_string(FileAccess.get_file_as_string("res://data/combat.json"))
	var hull_doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/hulls.json"))
	for raw_hull in (hull_doc as Dictionary).get("hulls", []):
		_hulls[str((raw_hull as Dictionary).get("id", ""))] = raw_hull

func _build_design(design_id: String, design_name: String, loadout: Array, carrier: bool) -> Dictionary:
	HullTemplateGeneratorScript.last_error = ""
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("argus_dreadnought", _components, {"loadout": loadout, "design_id": design_id, "name": design_name})
	if blueprint.is_empty():
		push_error("Argus generation failed: %s" % HullTemplateGeneratorScript.last_error)
		return {}
	var hull: Dictionary = _hulls.get("argus_dreadnought", {})
	var design = ShipDesignScript.from_dict(blueprint, _shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, _components, _combat, _shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), _shipbuilding, _combat, hull, _components)
	var compartments: Dictionary = (state.get("compartments", {}) as Dictionary).get("compartments", {})
	# Placement is steered by the template's preferred_x_overrides, so the
	# layout is generated correctly and routed before anything is written.
	var final_design = ShipDesignScript.from_dict(blueprint, _shipbuilding)
	var final_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, final_design, _components, _combat, _shipbuilding)
	var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, final_stats, final_design, _shipbuilding)
	print("%s: nodes=%d edges=%d modules=%d mass=%.0f cost=%d crew=%d/%d thrust=%.0f speed=%.2f valid=%s" % [
		design_id,
		(blueprint.get("nodes", []) as Array).size(), (blueprint.get("edges", []) as Array).size(),
		(blueprint.get("modules", []) as Array).size(), float(final_stats.get("mass", 0.0)), int(final_stats.get("cost", 0)),
		int(final_stats.get("crew_used", 0)), int(final_stats.get("crew_capacity", 0)), float(final_stats.get("thrust", 0.0)),
		float(final_stats.get("max_speed", 0.0)), str(validation.get("valid", false))])
	for raw_warning in validation.get("warnings", []):
		print("    warning: %s" % str(raw_warning))
	for raw_error in validation.get("errors", []):
		print("    ERROR: %s" % str(raw_error))
	# Report the compartment layout so the hangar bay can be verified.
	var final_state: Dictionary = StructuralCombatScript.initialize_state(final_design, final_stats.get("load_result", {}), _shipbuilding, _combat, hull, _components)
	var final_topology: Dictionary = final_state.get("compartments", {})
	var final_compartments: Dictionary = final_topology.get("compartments", {})
	var hangar_label := ""
	var hangar_report_volume := 0.0
	var hangar_modules: Array[String] = []
	for raw_id in final_topology.get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = final_compartments.get(comp_id, {})
		var volume := float(comp.get("volume", 0.0))
		var module_labels: Array[String] = []
		for raw_mid in comp.get("module_ids", []):
			var mid := str(raw_mid)
			var record: Dictionary = (final_state.get("module_records", {}) as Dictionary).get(mid, {})
			module_labels.append(str(record.get("type", mid)))
		print("    compartment %s volume=%.1f seeded=%s pressure=%.0f modules=[%s]" % [
			comp_id, volume, str(comp.get("seeded", false)), float(comp.get("pressure", 0.0)), ", ".join(module_labels)])
		if volume > hangar_report_volume:
			hangar_report_volume = volume
			hangar_label = comp_id
			hangar_modules = module_labels
	print("    HANGAR: compartment=%s volume=%.1f modules=[%s]" % [hangar_label, hangar_report_volume, ", ".join(hangar_modules)])
	var connectivity: Dictionary = final_stats.get("connectivity", {})
	print("    offlines: modules=%s blocked_links=%s" % [
		str(final_stats.get("offline_modules", [])), str(connectivity.get("blocked_link_count", -1))])
	var hangar_has_crew := hangar_modules.has("crew_quarters")
	var hangar_has_vent := hangar_modules.has("vent_hatch")
	print("    HANGAR crew_pool=%s vent_hardware=%s" % [str(hangar_has_crew), str(hangar_has_vent)])
	return {
		"id": design_id,
		"name": design_name,
		"hull_class": "argus_dreadnought",
		"is_stock": true,
		"blueprint": blueprint,
		"tags": ["stock", "capital"],
		"notes": "",
		"favorite": false,
		"created_at": "2026-12-28T00:00:00",
		"updated_at": "2026-12-28T00:00:00"
	}

func _module_index(blueprint: Dictionary, module_id: String) -> int:
	var modules: Array = blueprint.get("modules", [])
	for index in range(modules.size()):
		if str((modules[index] as Dictionary).get("id", "")) == module_id:
			return index
	return 0

func _nodes_outside(state: Dictionary, excluded_compartment: String) -> Array[String]:
	var result: Array[String] = []
	var node_records: Dictionary = state.get("node_records", {}) if state.get("node_records", {}) is Dictionary else {}
	var node_ids: Array[String] = []
	for raw_id in node_records.keys():
		node_ids.append(str(raw_id))
	node_ids.sort()
	for node_id in node_ids:
		var record: Dictionary = node_records.get(node_id, {})
		var pos: Array = record.get("pos", []) if record.get("pos", []) is Array else []
		if pos.size() < 3:
			continue
		var graph_point := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var combat_point := Vector3(graph_point.z, graph_point.y, -graph_point.x)
		if CompartmentSystemScript.compartment_at_point(state, combat_point) != excluded_compartment:
			result.append(node_id)
	return result

func _write_stock_designs(new_designs: Array) -> void:
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STOCK_PATH))
	var kept: Array = []
	var previous: Array = payload.get("designs", [])
	for raw_design in previous:
		if not (raw_design is Dictionary):
			continue
		var record: Dictionary = raw_design
		# Drop any previous Argus entries (this script is re-runnable).
		if str(record.get("hull_class", "")) == "argus_dreadnought":
			continue
		kept.append(record)
	for raw_design in new_designs:
		kept.append(raw_design)
	payload["designs"] = kept
	var file := FileAccess.open(STOCK_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
