extends Node

const SAVE_PATH := "user://shipyard_designs.json"
const SAVE_VERSION := 2

var designs: Dictionary = {}
var pending_battle: Dictionary = {}
var save_error: String = ""
var save_path: String = SAVE_PATH

func _ready() -> void:
	_load_saved_designs()

func get_design_for_hull(hull_id: String) -> ShipDesign:
	if designs.has(hull_id):
		var saved = designs[hull_id]
		if saved is ShipDesign:
			return saved.duplicate_design()
	return Catalog.make_default_design(hull_id)

func save_design(design: ShipDesign) -> bool:
	if design == null or not Catalog.hulls.has(design.hull_id):
		return false
	designs[design.hull_id] = design.duplicate_design()
	return _write_saved_designs()

func reset_design(hull_id: String) -> void:
	designs.erase(hull_id)
	_write_saved_designs()

func set_battle_design(design: ShipDesign) -> void:
	if design == null:
		pending_battle = {}
		return
	pending_battle = {
		"design_id": design.design_id,
		"name": design.name,
		"hull_id": design.hull_id,
		"blueprint": BlueprintSerializer.to_dict(design, Catalog.shipbuilding)
	}

func get_battle_design() -> ShipDesign:
	if not pending_battle.is_empty():
		var carrier := {
			"design_id": str(pending_battle.get("design_id", "")),
			"name": str(pending_battle.get("name", "Unnamed Design")),
			"blueprint": pending_battle.get("blueprint", pending_battle)
		}
		var design := ShipDesign.from_storage_dict(carrier, Catalog.shipbuilding)
		if Catalog.hulls.has(design.hull_id):
			return design
	var fallback_hull := "kestrel_corvette"
	if not Catalog.hull_order.is_empty():
		fallback_hull = Catalog.hull_order[0]
	return Catalog.make_default_design(fallback_hull)

func _load_saved_designs() -> void:
	designs.clear()
	if not FileAccess.file_exists(save_path):
		return
	var text := FileAccess.get_file_as_string(save_path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var raw_designs = parsed.get("designs", {})
	if typeof(raw_designs) != TYPE_DICTIONARY:
		return
	var hull_keys: Array[String] = []
	for hull_id in raw_designs.keys():
		hull_keys.append(str(hull_id))
	hull_keys.sort()
	for hull_id in hull_keys:
		var raw_design = raw_designs[hull_id]
		if typeof(raw_design) != TYPE_DICTIONARY:
			continue
		var design := ShipDesign.from_dict(raw_design, Catalog.shipbuilding)
		if design.hull_id.is_empty():
			design.hull_id = hull_id
			design.hull_class = hull_id
		if design.design_id.is_empty():
			design.design_id = hull_id
		if Catalog.hulls.has(design.hull_id):
			designs[design.hull_id] = design

func _write_saved_designs() -> bool:
	var payload := {
		"version": SAVE_VERSION,
		"designs": {}
	}
	var hull_keys: Array[String] = []
	for hull_id in designs.keys():
		hull_keys.append(str(hull_id))
	hull_keys.sort()
	for hull_id in hull_keys:
		var design: ShipDesign = designs[hull_id]
		var storage := {
			"design_id": design.design_id,
			"name": design.name,
			"blueprint": BlueprintSerializer.to_dict(design, Catalog.shipbuilding)
		}
		payload["designs"][hull_id] = storage
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		save_error = "Could not write %s (error %d)." % [save_path, FileAccess.get_open_error()]
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	save_error = ""
	return true
