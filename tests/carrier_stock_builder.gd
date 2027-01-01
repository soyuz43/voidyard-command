extends SceneTree

## Generates the Pennant carrier stock design and writes it into
## data/designs_stock.json. Run with:
##   godot --headless --path . --script res://tests/carrier_stock_builder.gd
##
## The carrier frame comes straight from data/hull_templates.json: the stock
## loadout, per-entry station steering, and both pod loadouts are template data,
## so regenerating here reproduces exactly what the shipyard builds from the
## class skeleton.

const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")

const STOCK_PATH := "res://data/designs_stock.json"
const HULL_ID := "pennant_carrier"
const DESIGN_ID := "stock_pennant_carrier"
const DESIGN_NAME := "Pennant Fleet Carrier"

var _components: Dictionary = {}
var _shipbuilding: Dictionary = {}
var _combat: Dictionary = {}
var _hulls: Dictionary = {}

func _initialize() -> void:
	_load_data()
	HullTemplateGeneratorScript.last_error = ""
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(HULL_ID, _components, {"design_id": DESIGN_ID, "name": DESIGN_NAME})
	if blueprint.is_empty():
		print("CARRIER STOCK GENERATION FAILED: %s" % HullTemplateGeneratorScript.last_error)
		quit(1)
		return
	var hull: Dictionary = _hulls.get(HULL_ID, {})
	var design = ShipDesignScript.from_dict(blueprint, _shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, _components, _combat, _shipbuilding)
	var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stats, design, _shipbuilding)
	var connectivity: Dictionary = stats.get("connectivity", {})
	print("CARRIER nodes=%d edges=%d panels=%d modules=%d links=%d" % [
		(blueprint.get("nodes", []) as Array).size(), (blueprint.get("edges", []) as Array).size(),
		(blueprint.get("panels", []) as Array).size(), (blueprint.get("modules", []) as Array).size(),
		(blueprint.get("links", []) as Array).size()])
	print("CARRIER mass=%.0f cost=%d crew=%d/%d thrust=%.0f speed=%.2f delta_v=%.1f" % [
		float(stats.get("mass", 0.0)), int(stats.get("cost", 0)), int(stats.get("crew_used", 0)),
		int(stats.get("crew_capacity", 0)), float(stats.get("thrust", 0.0)), float(stats.get("max_speed", 0.0)),
		float(stats.get("delta_v", 0.0))])
	var load_result: Dictionary = stats.get("load_result", {})
	print("CARRIER com=%s balance=%.2f torque=%.2f" % [str(load_result.get("com", "")), float(load_result.get("balance_offset", 0.0)), float((load_result.get("torque", Vector3.ZERO) as Vector3).length())])
	print("CARRIER valid=%s offline=%d blocked=%d" % [
		str(validation.get("valid", false)), int(stats.get("offline_module_count", -1)),
		int(connectivity.get("blocked_link_count", -1))])
	for raw_warning in validation.get("warnings", []):
		print("    warning: %s" % str(raw_warning))
	for raw_error in validation.get("errors", []):
		print("    ERROR: %s" % str(raw_error))
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), _shipbuilding, _combat, hull, _components)
	var topology: Dictionary = state.get("compartments", {})
	var grid: Dictionary = topology.get("grid", {})
	print("CARRIER compartments=%d grid=%sx%sx%s cell_size=%.2f cells=%d" % [
		(topology.get("order", []) as Array).size(), str(grid.get("nx", "?")), str(grid.get("ny", "?")),
		str(grid.get("nz", "?")), float(grid.get("cell_size", 0.0)), int(grid.get("cell_count", 0))])
	var compartments: Dictionary = topology.get("compartments", {})
	for raw_id in topology.get("order", []):
		var comp: Dictionary = compartments.get(str(raw_id), {})
		var module_types: Array[String] = []
		for raw_mid in comp.get("module_ids", []):
			var record: Dictionary = (state.get("module_records", {}) as Dictionary).get(str(raw_mid), {})
			module_types.append(str(record.get("type", "")))
		print("    compartment %s volume=%.0f seeded=%s modules=[%s]" % [
			str(raw_id), float(comp.get("volume", 0.0)), str(comp.get("seeded", false)), ", ".join(module_types)])
	_write_stock_design({
		"id": DESIGN_ID,
		"name": DESIGN_NAME,
		"hull_class": HULL_ID,
		"is_stock": true,
		"blueprint": blueprint,
		"tags": ["stock", "carrier", "capital"],
		"notes": "Twin-pod super-capital carrier frame. Hangar pods are sized spaces only: no strike craft, docking, or launch systems exist.",
		"favorite": false,
		"created_at": "2026-12-28T00:00:00",
		"updated_at": "2026-12-28T00:00:00"
	})
	print("CARRIER STOCK DESIGN WRITTEN")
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

func _write_stock_design(new_design: Dictionary) -> void:
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STOCK_PATH))
	var kept: Array = []
	for raw_design in payload.get("designs", []):
		if not (raw_design is Dictionary):
			continue
		var record: Dictionary = raw_design
		if str(record.get("hull_class", "")) == HULL_ID:
			continue
		kept.append(record)
	kept.append(new_design)
	payload["designs"] = kept
	var file := FileAccess.open(STOCK_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload, "  "))
	file.close()
