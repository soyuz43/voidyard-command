extends Node

const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")
const STOCK_DESIGNS_PATH := "res://data/designs_stock.json"
const STOCK_FLEETS_PATH := "res://data/fleets_stock.json"
const ARENAS_PATH := "res://data/arenas.json"
const DESIGNS_PATH := "user://designs.json"
const FLEETS_PATH := "user://fleets.json"
const LEGACY_DESIGNS_PATH := "user://shipyard_designs.json"
const SESSION_PATH := "user://session.json"
const DESIGN_SCHEMA_VERSION := 3
const FLEET_SCHEMA_VERSION := 1

var designs_path: String = DESIGNS_PATH
var fleets_path: String = FLEETS_PATH
var legacy_designs_path: String = LEGACY_DESIGNS_PATH
var session_path: String = SESSION_PATH

var stock_designs: Array[Dictionary] = []
var user_designs: Array[Dictionary] = []
var stock_fleets: Array[Dictionary] = []
var user_fleets: Array[Dictionary] = []
var arenas_payload: Dictionary = {}
var load_warnings: Array[String] = []
var last_error: String = ""
var migrated_from_legacy: bool = false

var _next_design_number: int = 1
var _next_fleet_number: int = 1
var _stock_favorites: Dictionary = {}
var _stock_fleet_favorites: Dictionary = {}
var _quick_battle_config: Dictionary = {}
var _evaluation_cache: Dictionary = {}
var _last_design_id: String = ""
var _last_fleet_id: String = ""
var _last_enemy_fleet_id: String = ""
var _last_test_matchup: Dictionary = {}
var _ui_sound_enabled: bool = true
var _ui_sound_volume_db: float = -6.0
var _command_card_state: Dictionary = {}
var _shipyard_view_prefs: Dictionary = {}

func _ready() -> void:
	reload_all()

func configure_storage(p_designs_path: String, p_fleets_path: String, p_legacy_designs_path: String = "", p_session_path: String = "") -> void:
	designs_path = p_designs_path
	fleets_path = p_fleets_path
	if not p_legacy_designs_path.is_empty():
		legacy_designs_path = p_legacy_designs_path
	if not p_session_path.is_empty():
		session_path = p_session_path
	reload_all()

func reset_to_default_paths() -> void:
	designs_path = DESIGNS_PATH
	fleets_path = FLEETS_PATH
	legacy_designs_path = LEGACY_DESIGNS_PATH
	session_path = SESSION_PATH
	reload_all()

func reload_all() -> void:
	load_warnings.clear()
	last_error = ""
	migrated_from_legacy = false
	_evaluation_cache.clear()
	_load_stock_data()
	_load_arenas()
	_load_session()
	_load_user_designs()
	_load_user_fleets()
	_refresh_load_warnings()

func _load_stock_data() -> void:
	stock_designs.clear()
	stock_fleets.clear()
	var design_payload := _read_json_dict(STOCK_DESIGNS_PATH)
	var raw_designs = design_payload.get("designs", [])
	if raw_designs is Array:
		for raw in raw_designs:
			if raw is Dictionary:
				var normalized := normalize_design_record(raw, true)
				if not str(normalized.get("id", "")).is_empty():
					stock_designs.append(normalized)
	var fleet_payload := _read_json_dict(STOCK_FLEETS_PATH)
	_quick_battle_config = (fleet_payload.get("quick_battle", {}) as Dictionary).duplicate(true) if fleet_payload.get("quick_battle", {}) is Dictionary else {}
	var raw_fleets = fleet_payload.get("fleets", [])
	if raw_fleets is Array:
		for raw in raw_fleets:
			if raw is Dictionary:
				var normalized := normalize_fleet_record(raw, true)
				if not str(normalized.get("id", "")).is_empty():
					stock_fleets.append(normalized)

func _load_arenas() -> void:
	arenas_payload = _read_json_dict(ARENAS_PATH)

func _load_session() -> void:
	_last_design_id = ""
	_last_fleet_id = ""
	_last_enemy_fleet_id = ""
	_last_test_matchup = {}
	_ui_sound_enabled = true
	_ui_sound_volume_db = -6.0
	_command_card_state = {}
	_shipyard_view_prefs = _normalize_shipyard_view_prefs({})
	if not FileAccess.file_exists(session_path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(session_path))
	if parsed is Dictionary:
		var session: Dictionary = parsed
		_last_design_id = str(session.get("last_design_id", ""))
		_last_fleet_id = str(session.get("last_fleet_id", ""))
		_last_enemy_fleet_id = str(session.get("last_enemy_fleet_id", ""))
		_ui_sound_enabled = bool(session.get("ui_sound_enabled", true))
		_ui_sound_volume_db = clampf(float(session.get("ui_sound_volume_db", -6.0)), -40.0, 0.0)
		if session.get("last_test_matchup", {}) is Dictionary:
			_last_test_matchup = _normalize_test_matchup(session.get("last_test_matchup", {}))
		if session.get("command_card", {}) is Dictionary:
			_command_card_state = _normalize_command_card_state(session.get("command_card", {}))
		if session.get("shipyard_view", {}) is Dictionary:
			_shipyard_view_prefs = _normalize_shipyard_view_prefs(session.get("shipyard_view", {}))

func _load_user_designs() -> void:
	user_designs.clear()
	_stock_favorites.clear()
	_next_design_number = 1
	if FileAccess.file_exists(designs_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(designs_path))
		if not (parsed is Dictionary):
			last_error = "Could not parse %s." % designs_path
			return
		var payload: Dictionary = parsed
		var stored_favorites = payload.get("stock_favorites", [])
		if stored_favorites is Array:
			for raw_id in stored_favorites:
				_stock_favorites[str(raw_id)] = true
		var raw_designs = payload.get("designs", [])
		if int(payload.get("version", 0)) == DESIGN_SCHEMA_VERSION and raw_designs is Array:
			var seen: Dictionary = {}
			for raw in raw_designs:
				if not (raw is Dictionary):
					continue
				var normalized := normalize_design_record(raw, false, Catalog.shipbuilding)
				var design_id := str(normalized.get("id", ""))
				if design_id.is_empty() or seen.has(design_id):
					continue
				seen[design_id] = true
				normalized["is_stock"] = false
				user_designs.append(normalized)
			_next_design_number = maxi(int(payload.get("next_design_number", 1)), _max_incrementing_suffix(user_designs, "design_") + 1)
		elif payload.has("designs"):
			user_designs = migrate_legacy_payload(payload, Catalog.shipbuilding, _hull_defaults())
			_next_design_number = _max_incrementing_suffix(user_designs, "design_") + 1
		else:
			last_error = "Unsupported design file schema in %s." % designs_path
	elif FileAccess.file_exists(legacy_designs_path):
		var legacy_parsed = JSON.parse_string(FileAccess.get_file_as_string(legacy_designs_path))
		if legacy_parsed is Dictionary:
			user_designs = migrate_legacy_payload(legacy_parsed, Catalog.shipbuilding, _hull_defaults())
			_next_design_number = _max_incrementing_suffix(user_designs, "design_") + 1
			migrated_from_legacy = true
			save_designs()
		else:
			last_error = "Could not parse legacy blueprint file %s." % legacy_designs_path
	_apply_stock_favorites()

func _load_user_fleets() -> void:
	user_fleets.clear()
	_stock_fleet_favorites.clear()
	_next_fleet_number = 1
	if FileAccess.file_exists(fleets_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(fleets_path))
		if parsed is Dictionary:
			var payload: Dictionary = parsed
			var stored_favorites = payload.get("stock_favorites", [])
			if stored_favorites is Array:
				for raw_id in stored_favorites:
					_stock_fleet_favorites[str(raw_id)] = true
			if int(payload.get("version", 0)) == FLEET_SCHEMA_VERSION and payload.get("fleets", []) is Array:
				var seen: Dictionary = {}
				for raw in payload.get("fleets", []):
					if not (raw is Dictionary):
						continue
					var normalized := normalize_fleet_record(raw, false)
					var fleet_id := str(normalized.get("id", ""))
					if fleet_id.is_empty() or seen.has(fleet_id):
						continue
					seen[fleet_id] = true
					normalized["is_stock"] = false
					user_fleets.append(normalized)
				_next_fleet_number = maxi(int(payload.get("next_fleet_number", 1)), _max_incrementing_suffix(user_fleets, "fleet_") + 1)
			else:
				last_error = "Unsupported fleet file schema in %s." % fleets_path
		else:
			last_error = "Could not parse %s." % fleets_path
	_apply_stock_fleet_favorites()

func _apply_stock_favorites() -> void:
	for record in stock_designs:
		var design_id := str(record.get("id", ""))
		record["favorite"] = bool(_stock_favorites.get(design_id, bool(record.get("favorite", false))))

func _apply_stock_fleet_favorites() -> void:
	for fleet in stock_fleets:
		var fleet_id := str(fleet.get("id", ""))
		fleet["favorite"] = bool(_stock_fleet_favorites.get(fleet_id, bool(fleet.get("favorite", false))))

func _refresh_load_warnings() -> void:
	for design in all_designs():
		var blueprint_error := str(design.get("load_error", ""))
		if not blueprint_error.is_empty():
			load_warnings.append("Design '%s' could not be loaded cleanly: %s" % [str(design.get("name", design.get("id", "Unknown"))), blueprint_error])
	for fleet in all_fleets():
		var fleet_name := str(fleet.get("name", "Unnamed Fleet"))
		var slots: Array = fleet.get("slots", [])
		var slot_count := int(fleet.get("slot_count", slots.size()))
		for index in range(slot_count):
			var design_id := str(slots[index]) if index < slots.size() and slots[index] != null else ""
			if not design_id.is_empty() and not has_design(design_id):
				load_warnings.append("Fleet '%s' slot %d references missing design '%s'." % [fleet_name, index + 1, design_id])

func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		last_error = "Missing data file: %s" % path
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		last_error = "Could not parse data file: %s" % path
		return {}
	return parsed

func _hull_defaults() -> Dictionary:
	var result: Dictionary = {}
	for hull_id in Catalog.hulls.keys():
		var hull: Dictionary = Catalog.get_hull(str(hull_id))
		result[str(hull_id)] = str(hull.get("default_name", hull.get("name", hull_id)))
	return result

func _now() -> String:
	return Time.get_datetime_string_from_system(true)

static func normalize_design_record(raw: Dictionary, force_stock: bool = false, shipbuilding_config: Dictionary = {}) -> Dictionary:
	var raw_blueprint = raw.get("blueprint", {})
	var blueprint: Dictionary = {}
	var load_error := str(raw.get("load_error", ""))
	if raw_blueprint is Dictionary:
		var validation := BlueprintSerializer.validate_payload(raw_blueprint, shipbuilding_config)
		if bool(validation.get("valid", false)):
			blueprint = _canonical_blueprint(raw_blueprint, str(raw.get("hull_class", "")), shipbuilding_config)
		elif load_error.is_empty():
			load_error = " | ".join(validation.get("errors", []))
	var hull_class := str(raw.get("hull_class", blueprint.get("hull_class", "")))
	var record_id := str(raw.get("id", raw.get("design_id", "")))
	var tags := _normalize_tags(raw.get("tags", []))
	var created_at := str(raw.get("created_at", ""))
	var updated_at := str(raw.get("updated_at", created_at))
	return {
		"id": record_id,
		"name": str(raw.get("name", "Unnamed Design")),
		"hull_class": hull_class,
		"is_stock": true if force_stock else bool(raw.get("is_stock", false)),
		"blueprint": blueprint,
		"tags": tags,
		"notes": str(raw.get("notes", "")),
		"favorite": bool(raw.get("favorite", false)),
		"load_error": load_error,
		"acknowledged_findings": InteriorWorkOrdersScript.normalize_acknowledged_keys(raw.get("acknowledged_findings", [])),
		"created_at": created_at,
		"updated_at": updated_at
	}

static func normalize_fleet_record(raw: Dictionary, force_stock: bool = false) -> Dictionary:
	var slot_count := maxi(int(raw.get("slot_count", 0)), 0)
	var raw_slots = raw.get("slots", [])
	var slots: Array = []
	if raw_slots is Array:
		for index in range(slot_count):
			if index < (raw_slots as Array).size():
				var entry = raw_slots[index]
				if entry == null:
					slots.append(null)
				else:
					var design_id := str(entry).strip_edges()
					slots.append(design_id if not design_id.is_empty() else null)
			else:
				slots.append(null)
	else:
		for _index in range(slot_count):
			slots.append(null)
	var created_at := str(raw.get("created_at", ""))
	var updated_at := str(raw.get("updated_at", created_at))
	return {
		"id": str(raw.get("id", "")),
		"name": str(raw.get("name", "Unnamed Fleet")),
		"is_stock": true if force_stock else bool(raw.get("is_stock", false)),
		"slot_count": slot_count,
		"slots": slots,
		"notes": str(raw.get("notes", "")),
		"favorite": bool(raw.get("favorite", false)),
		"created_at": created_at,
		"updated_at": updated_at
	}

static func _canonical_blueprint(raw_blueprint: Dictionary, hull_class: String, shipbuilding_config: Dictionary) -> Dictionary:
	if raw_blueprint.is_empty():
		return {}
	var design := ShipDesign.from_dict(raw_blueprint, shipbuilding_config)
	if not design.load_error.is_empty():
		return {}
	var canonical := BlueprintSerializer.to_dict(design, shipbuilding_config)
	if str(canonical.get("hull_class", "")).is_empty():
		canonical["hull_class"] = hull_class
	return canonical

static func _normalize_tags(raw) -> Array:
	var result: Array = []
	if raw is Array:
		for item in raw:
			var tag := str(item).strip_edges()
			if not tag.is_empty() and not result.has(tag):
				result.append(tag)
	elif raw is String:
		for piece in str(raw).split(",", false):
			var tag := piece.strip_edges()
			if not tag.is_empty() and not result.has(tag):
				result.append(tag)
	return result

static func migrate_legacy_payload(legacy_payload: Dictionary, shipbuilding_config: Dictionary, hull_defaults: Dictionary = {}, timestamp: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var raw_designs = legacy_payload.get("designs", {})
	if not (raw_designs is Dictionary):
		return result
	var stamp := timestamp if not timestamp.is_empty() else Time.get_datetime_string_from_system(true)
	var hull_keys: Array[String] = []
	for raw_key in (raw_designs as Dictionary).keys():
		hull_keys.append(str(raw_key))
	hull_keys.sort()
	var seen_ids: Dictionary = {}
	for hull_key in hull_keys:
		var raw_design = raw_designs.get(hull_key, {})
		if not (raw_design is Dictionary):
			continue
		var source: Dictionary = raw_design
		var parsed := ShipDesign.from_storage_dict(source, shipbuilding_config) if source.has("blueprint") else ShipDesign.from_dict(source, shipbuilding_config)
		if parsed.hull_id.is_empty():
			parsed.hull_id = hull_key
			parsed.hull_class = hull_key
		if parsed.design_id.is_empty():
			parsed.design_id = hull_key
		var hull_class := parsed.hull_id
		var display_name := str(parsed.name).strip_edges()
		if display_name.is_empty() or display_name == "Unnamed Design":
			display_name = str(hull_defaults.get(hull_class, hull_class.capitalize()))
		var record_id := "migrated_%s" % hull_class
		var suffix := 2
		while seen_ids.has(record_id):
			record_id = "migrated_%s_%d" % [hull_class, suffix]
			suffix += 1
		seen_ids[record_id] = true
		var blueprint := BlueprintSerializer.to_dict(parsed, shipbuilding_config)
		if str(blueprint.get("hull_class", "")).is_empty():
			blueprint["hull_class"] = hull_class
		var record := normalize_design_record({
			"id": record_id,
			"name": display_name,
			"hull_class": hull_class,
			"is_stock": false,
			"blueprint": blueprint,
			"tags": ["migrated"],
			"notes": "Migrated from legacy shipyard_designs.json (v2 per-hull blueprint).",
			"favorite": false,
			"created_at": stamp,
			"updated_at": stamp
		}, false, shipbuilding_config)
		result.append(record)
	return result

static func merge_design_records(existing: Array, incoming: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen: Dictionary = {}
	for raw in existing:
		if raw is Dictionary:
			var record: Dictionary = (raw as Dictionary).duplicate(true)
			var record_id := str(record.get("id", ""))
			if record_id.is_empty() or seen.has(record_id):
				continue
			seen[record_id] = true
			result.append(record)
	for raw in incoming:
		if raw is Dictionary:
			var record: Dictionary = (raw as Dictionary).duplicate(true)
			var record_id := str(record.get("id", ""))
			if record_id.is_empty() or seen.has(record_id):
				continue
			seen[record_id] = true
			result.append(record)
	return result

static func blueprint_record_to_model(record: Dictionary, shipbuilding_config: Dictionary = {}) -> ShipDesign:
	var wrapper := {
		"design_id": str(record.get("id", "")),
		"name": str(record.get("name", "Unnamed Design")),
		"hull_class": str(record.get("hull_class", "")),
		"blueprint": (record.get("blueprint", {}) as Dictionary).duplicate(true) if record.get("blueprint", {}) is Dictionary else {}
	}
	var model := ShipDesign.from_storage_dict(wrapper, shipbuilding_config)
	model.design_id = str(record.get("id", ""))
	model.name = str(record.get("name", "Unnamed Design"))
	model.hull_id = str(record.get("hull_class", ""))
	model.hull_class = model.hull_id
	model.load_error = str(record.get("load_error", ""))
	return model

static func evaluate_blueprint(record: Dictionary, hulls: Dictionary, components: Dictionary, combat_config: Dictionary = {}, shipbuilding_config: Dictionary = {}) -> Dictionary:
	var hull_class := str(record.get("hull_class", ""))
	var hull: Dictionary = hulls.get(hull_class, {})
	if not str(record.get("load_error", "")).is_empty():
		return {
			"hull": hull,
			"model": null,
			"stats": {},
			"validation": {"valid": false, "errors": [str(record.get("load_error", "Malformed blueprint."))], "warnings": []},
			"compiled": {},
			"work_orders": _empty_work_order_summary()
		}
	if hull.is_empty():
		return {
			"hull": {},
			"model": null,
			"stats": {},
			"validation": {"valid": false, "errors": ["Unknown hull class '%s'." % hull_class], "warnings": []},
			"compiled": {},
			"work_orders": _empty_work_order_summary()
		}
	var model := blueprint_record_to_model(record, shipbuilding_config)
	var compiled := BlueprintCompiler.compile(model, {
		"config": shipbuilding_config,
		"components": components,
		"combat_config": combat_config,
		"hulls": hulls
	})
	var compiled_hull: Dictionary = compiled.get("hull", {})
	if compiled_hull.is_empty():
		compiled_hull = hull
	var compiled_model = compiled.get("design", model)
	var evaluated_source = compiled_model if compiled_model != null else model
	var audit_report: Dictionary = InteriorAuditScript.analyze(evaluated_source, components, shipbuilding_config) if evaluated_source != null else {"findings": []}
	var work_orders: Dictionary = InteriorWorkOrdersScript.build(audit_report, record.get("acknowledged_findings", []), shipbuilding_config, components)
	return {
		"hull": compiled_hull,
		"model": compiled_model,
		"stats": compiled.get("stats", {}),
		"validation": compiled.get("validation", {}),
		"compiled": compiled,
		"work_orders": work_orders
	}

static func _empty_work_order_summary() -> Dictionary:
	return {
		"orders": [], "open": [], "acknowledged": [],
		"open_count": 0, "acknowledged_count": 0,
		"unmapped_rules": [], "rule_table_present": false
	}

static func _work_order_counts(evaluation: Dictionary) -> Dictionary:
	var work_orders = evaluation.get("work_orders", {})
	if not (work_orders is Dictionary):
		return {"open_count": 0, "acknowledged_count": 0, "open_errors": 0, "open_warnings": 0}
	var open_orders = (work_orders as Dictionary).get("open", [])
	var acknowledged_orders = (work_orders as Dictionary).get("acknowledged", [])
	var open_errors := 0
	var open_warnings := 0
	if open_orders is Array:
		for raw_order in open_orders:
			if raw_order is Dictionary and str((raw_order as Dictionary).get("severity", "")) == "error":
				open_errors += 1
			else:
				open_warnings += 1
	return {
		"open_count": (open_orders as Array).size() if open_orders is Array else 0,
		"acknowledged_count": (acknowledged_orders as Array).size() if acknowledged_orders is Array else 0,
		"open_errors": open_errors,
		"open_warnings": open_warnings
	}

static func validate_fleet_with_evaluations(fleet: Dictionary, design_records: Dictionary, evaluations: Dictionary, supported_sizes: Array) -> Dictionary:
	var blocking_errors: Array[String] = []
	var warnings: Array[String] = []
	var slot_states: Array[Dictionary] = []
	var slot_count := int(fleet.get("slot_count", 0))
	var slots: Array = fleet.get("slots", []) if fleet.get("slots", []) is Array else []
	var supported := false
	for raw_size in supported_sizes:
		if int(raw_size) == slot_count:
			supported = true
			break
	if not supported:
		blocking_errors.append("Unsupported mode size %d." % slot_count)
	if slots.size() != slot_count:
		blocking_errors.append("Fleet has %d slot entries but its mode size is %d." % [slots.size(), slot_count])
	var filled_count := 0
	var weapon_bearing_count := 0
	for index in range(slot_count):
		var raw_entry = slots[index] if index < slots.size() else null
		var design_id := str(raw_entry).strip_edges() if raw_entry != null else ""
		if design_id.is_empty():
			blocking_errors.append("Slot %d is empty." % (index + 1))
			slot_states.append({"index": index, "design_id": "", "design_name": "", "hull_class": "", "status": "empty", "blocking_errors": ["Slot is empty."], "warnings": [], "stats": {}})
			continue
		filled_count += 1
		if not design_records.has(design_id):
			blocking_errors.append("Slot %d references missing design '%s'." % [index + 1, design_id])
			slot_states.append({"index": index, "design_id": design_id, "design_name": "", "hull_class": "", "status": "missing", "blocking_errors": ["Missing design '%s'." % design_id], "warnings": [], "stats": {}})
			continue
		var record: Dictionary = design_records[design_id]
		var design_name := str(record.get("name", design_id))
		var evaluation: Dictionary = evaluations.get(design_id, {})
		var stats: Dictionary = evaluation.get("stats", {})
		var validation: Dictionary = evaluation.get("validation", {})
		var design_errors: Array = validation.get("errors", [])
		var design_warnings: Array = validation.get("warnings", [])
		var work_order_counts := _work_order_counts(evaluation)
		var interior_open := int(work_order_counts.get("open_count", 0))
		var interior_acknowledged := int(work_order_counts.get("acknowledged_count", 0))
		var interior_open_errors := int(work_order_counts.get("open_errors", 0))
		var interior_open_warnings := int(work_order_counts.get("open_warnings", 0))
		if interior_open > 0:
			warnings.append("Slot %d '%s': %d interior work order(s) open (%d error, %d warning)." % [
				index + 1, design_name, interior_open, interior_open_errors, interior_open_warnings])
		var slot_interior := {
			"interior_open_count": interior_open,
			"interior_acknowledged_count": interior_acknowledged,
			"interior_open_errors": interior_open_errors,
			"interior_open_warnings": interior_open_warnings
		}
		if not bool(validation.get("valid", false)):
			var details := PackedStringArray()
			for raw_error in design_errors:
				details.append(str(raw_error))
			var suffix := "; ".join(details) if not details.is_empty() else "design failed validation"
			blocking_errors.append("Slot %d '%s' is blocked: %s" % [index + 1, design_name, suffix])
			var blocked_state := {
				"index": index, "design_id": design_id, "design_name": design_name, "hull_class": str(record.get("hull_class", "")),
				"status": "blocked", "blocking_errors": design_errors, "warnings": design_warnings, "stats": stats
			}
			blocked_state.merge(slot_interior)
			slot_states.append(blocked_state)
		elif not design_warnings.is_empty() or interior_open > 0:
			for raw_warning in design_warnings:
				warnings.append("Slot %d '%s': %s" % [index + 1, design_name, str(raw_warning)])
			var warning_state := {
				"index": index, "design_id": design_id, "design_name": design_name, "hull_class": str(record.get("hull_class", "")),
				"status": "warning", "blocking_errors": [], "warnings": design_warnings, "stats": stats
			}
			warning_state.merge(slot_interior)
			slot_states.append(warning_state)
		else:
			var ok_state := {
				"index": index, "design_id": design_id, "design_name": design_name, "hull_class": str(record.get("hull_class", "")),
				"status": "ok", "blocking_errors": [], "warnings": [], "stats": stats
			}
			ok_state.merge(slot_interior)
			slot_states.append(ok_state)
		if int(stats.get("weapon_count", 0)) > 0:
			weapon_bearing_count += 1
	if filled_count > 0 and weapon_bearing_count == 0:
		warnings.append("Fleet has no weapon-bearing ships.")
	return {
		"valid": blocking_errors.is_empty(),
		"blocking_errors": blocking_errors,
		"warnings": warnings,
		"slots": slot_states,
		"mode_size": slot_count
	}

static func summarize_fleet_with_evaluations(fleet: Dictionary, evaluations: Dictionary) -> Dictionary:
	var total_mass := 0.0
	var total_cost := 0
	var total_dps := 0.0
	var total_effective_dps := 0.0
	var total_crew := 0
	var ship_count := 0
	var total_delta_v := 0.0
	var min_delta_v := INF
	var total_fuel_capacity := 0.0
	var total_usable_fuel := 0.0
	var connected_ships := 0
	var total_active_links := 0
	var total_blocked_links := 0
	var total_interior_open := 0
	var total_interior_acknowledged := 0
	var slots: Array = fleet.get("slots", []) if fleet.get("slots", []) is Array else []
	for raw_entry in slots:
		if raw_entry == null:
			continue
		var design_id := str(raw_entry).strip_edges()
		if design_id.is_empty() or not evaluations.has(design_id):
			continue
		var evaluation: Dictionary = evaluations[design_id]
		var stats: Dictionary = evaluation.get("stats", {})
		if stats.is_empty():
			continue
		total_mass += float(stats.get("mass", 0.0))
		total_cost += int(stats.get("cost", 0))
		total_dps += float(stats.get("weapon_dps", 0.0))
		total_effective_dps += float(stats.get("weapon_effective_dps", 0.0))
		total_crew += int(stats.get("crew_used", 0))
		var delta_v := float(stats.get("delta_v", 0.0))
		total_delta_v += delta_v
		min_delta_v = minf(min_delta_v, delta_v)
		total_fuel_capacity += float(stats.get("fuel_capacity", 0.0))
		total_usable_fuel += float(stats.get("usable_fuel", 0.0))
		var connectivity: Dictionary = stats.get("connectivity", {})
		var power_ok := int(connectivity.get("powered_consumer_count", 0)) >= int(connectivity.get("power_consumer_count", 0))
		var engine_count := int(connectivity.get("engine_count", 0))
		var fuel_ok := engine_count == 0 or int(connectivity.get("connected_engine_count", 0)) >= engine_count
		if power_ok and fuel_ok and int(connectivity.get("blocked_link_count", 0)) == 0:
			connected_ships += 1
		total_active_links += int(connectivity.get("active_link_count", 0))
		total_blocked_links += int(connectivity.get("blocked_link_count", 0))
		var work_order_counts := _work_order_counts(evaluation)
		total_interior_open += int(work_order_counts.get("open_count", 0))
		total_interior_acknowledged += int(work_order_counts.get("acknowledged_count", 0))
		ship_count += 1
	if ship_count == 0:
		min_delta_v = 0.0
	if is_inf(min_delta_v):
		min_delta_v = 0.0
	return {
		"total_mass": total_mass,
		"total_cost": total_cost,
		"total_dps": total_dps,
		"total_effective_dps": total_effective_dps,
		"total_crew": total_crew,
		"total_delta_v": total_delta_v,
		"average_delta_v": total_delta_v / float(ship_count) if ship_count > 0 else 0.0,
		"min_delta_v": min_delta_v,
		"total_fuel_capacity": total_fuel_capacity,
		"total_usable_fuel": total_usable_fuel,
		"connected_ships": connected_ships,
		"total_active_links": total_active_links,
		"total_blocked_links": total_blocked_links,
		"interior_open_count": total_interior_open,
		"interior_acknowledged_count": total_interior_acknowledged,
		"ship_count": ship_count
	}

static func remove_design_from_slots(slots: Array, design_id: String) -> Array:
	var result: Array = []
	for raw_entry in slots:
		if raw_entry != null and str(raw_entry) == design_id:
			result.append(null)
		else:
			result.append(raw_entry)
	return result

static func referencing_fleets(design_id: String, fleets: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_fleet in fleets:
		if not (raw_fleet is Dictionary):
			continue
		var fleet: Dictionary = raw_fleet
		var slots: Array = fleet.get("slots", []) if fleet.get("slots", []) is Array else []
		for raw_entry in slots:
			if raw_entry != null and str(raw_entry) == design_id:
				result.append(fleet)
				break
	return result

static func higher_is_better(stat_key: String) -> bool:
	return not (stat_key in ["mass", "cost", "crew_used"])

static func compare_delta(stat_key: String, base_value: float, candidate_value: float) -> Dictionary:
	var delta := candidate_value - base_value
	var improvement := delta if higher_is_better(stat_key) else -delta
	var verdict := "even"
	if improvement > 0.000001:
		verdict = "better"
	elif improvement < -0.000001:
		verdict = "worse"
	return {
		"delta": delta,
		"improvement": improvement,
		"verdict": verdict,
		"higher_is_better": higher_is_better(stat_key)
	}

static func _stat_value_for_compare(stats: Dictionary, key: String) -> float:
	match key:
		"mass":
			return float(stats.get("mass", 0.0))
		"cost":
			return float(stats.get("cost", 0.0))
		"twr":
			return float(stats.get("twr", 0.0))
		"power_balance":
			return float(stats.get("power_balance", 0.0))
		"crew_used":
			return float(stats.get("crew_used", 0))
		"delta_v":
			return float(stats.get("delta_v", 0.0))
		"usable_fuel":
			return float(stats.get("usable_fuel", 0.0))
		"weapon_dps":
			return float(stats.get("weapon_dps", 0.0))
		"max_weapon_range":
			return float(stats.get("max_weapon_range", 0.0))
		"average_accuracy":
			return float(stats.get("average_accuracy", 0.0))
		"armor":
			return float(stats.get("armor", 0.0))
	if key.begins_with("armor_"):
		var arc_id := key.substr(6)
		for raw_arc in stats.get("defense_facings", []):
			if raw_arc is Dictionary and str((raw_arc as Dictionary).get("id", "")) == arc_id:
				return float((raw_arc as Dictionary).get("armor", 0.0))
		return 0.0
	return 0.0

static func compare_stat_rows(entries: Array) -> Array[Dictionary]:
	var row_definitions := [
		{"key": "mass", "label": "Mass", "format": "mass"},
		{"key": "cost", "label": "Cost", "format": "cost"},
		{"key": "twr", "label": "Thrust / Weight", "format": "twr"},
		{"key": "power_balance", "label": "Power Balance", "format": "signed"},
		{"key": "delta_v", "label": "Delta-v", "format": "delta_v"},
		{"key": "usable_fuel", "label": "Usable Fuel", "format": "fuel"},
		{"key": "crew_used", "label": "Crew Used", "format": "crew"},
		{"key": "weapon_dps", "label": "Weapon DPS", "format": "dps"},
		{"key": "max_weapon_range", "label": "Max Range", "format": "range"},
		{"key": "average_accuracy", "label": "Average Accuracy", "format": "percent"},
		{"key": "armor", "label": "Total Armor", "format": "armor"}
	]
	var arc_definitions: Array[Dictionary] = []
	if not entries.is_empty():
		var first_stats: Dictionary = (entries[0] as Dictionary).get("stats", {})
		for raw_arc in first_stats.get("defense_facings", []):
			if raw_arc is Dictionary:
				var arc_id := str((raw_arc as Dictionary).get("id", ""))
				arc_definitions.append({"key": "armor_%s" % arc_id, "label": "Armor: %s" % str((raw_arc as Dictionary).get("label", arc_id.capitalize())), "format": "armor"})
	for arc_def in arc_definitions:
		row_definitions.append(arc_def)
	var rows: Array[Dictionary] = []
	for definition in row_definitions:
		var key := str(definition.get("key", ""))
		var values: Array[float] = []
		var displays: Array[String] = []
		var deltas: Array[float] = []
		var verdicts: Array[String] = []
		var base_value := 0.0
		for index in range(entries.size()):
			var stats: Dictionary = (entries[index] as Dictionary).get("stats", {})
			var value := _stat_value_for_compare(stats, key)
			values.append(value)
			displays.append(_format_compare_value(stats, key, value, str(definition.get("format", ""))))
			if index == 0:
				base_value = value
				deltas.append(0.0)
				verdicts.append("base")
			else:
				var compared := compare_delta(key, base_value, value)
				deltas.append(float(compared.get("delta", 0.0)))
				verdicts.append(str(compared.get("verdict", "even")))
		rows.append({
			"key": key,
			"label": str(definition.get("label", key)),
			"higher_is_better": higher_is_better(key),
			"values": values,
			"displays": displays,
			"deltas": deltas,
			"verdicts": verdicts
		})
	return rows

static func _format_compare_value(stats: Dictionary, _key: String, value: float, format: String) -> String:
	match format:
		"mass":
			return "%.1f t" % value
		"cost":
			return "%d cr" % roundi(value)
		"twr":
			return "%.3f" % value
		"signed":
			return "%+d" % roundi(value)
		"crew":
			return "%d / %d" % [roundi(value), int(stats.get("crew_capacity", 0))]
		"delta_v":
			return "%.0f m/s" % value
		"fuel":
			return "%.1f t" % value
		"dps":
			return "%.1f" % value
		"range":
			return "%.0f" % value
		"percent":
			return "%.0f%%" % (value * 100.0)
		"armor":
			return "%.1f" % value
	return "%.2f" % value

static func extract_spawn_points(raw) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if raw is Array:
		for item in raw:
			if item is Vector3:
				result.append(item)
			elif item is Array and (item as Array).size() >= 3:
				result.append(Vector3(float((item as Array)[0]), float((item as Array)[1]), float((item as Array)[2])))
			elif item is Array and (item as Array).size() >= 2:
				result.append(Vector3(float((item as Array)[0]), 0.0, float((item as Array)[1])))
	return result

## Longest hull in a set of design records, used to decide whether an arena
## needs its capital (point-blank) spawn layout.
static func capital_length_for_records(records: Array) -> float:
	var longest := 0.0
	for raw_record in records:
		if not (raw_record is Dictionary):
			continue
		var record: Dictionary = raw_record
		var hull_id := str(record.get("hull_class", ""))
		if hull_id.is_empty():
			continue
		var hull: Dictionary = Catalog.get_hull(hull_id)
		var dimensions: Dictionary = hull.get("dimensions", {}) if hull.get("dimensions", {}) is Dictionary else {}
		longest = maxf(longest, float(dimensions.get("length", 0.0)))
	return longest

## Returns a copy of the arena that uses its capital spawn layouts when any
## participating hull is longer than the arena's capital threshold, and applies
## the arena/mode engagement similarity transform (k) to spatial arena data.
## Small modes (k=1) and hulls under the threshold are untouched.
static func arena_for_records(arena: Dictionary, records: Array) -> Dictionary:
	if arena.is_empty():
		return arena
	var rules = arena.get("capital_spawn_rules", {})
	if not (rules is Dictionary):
		rules = {}
	var has_rules := not (rules as Dictionary).is_empty()
	var threshold := float((rules as Dictionary).get("length_threshold", INF)) if has_rules else INF
	var is_capital := has_rules and capital_length_for_records(records) > threshold
	var arena_scale := maxf(float(arena.get("engagement_scale", 1.0)), 0.0)
	if arena_scale <= 0.0:
		arena_scale = 1.0
	var scale := arena_scale
	if is_capital:
		scale = maxf(float((rules as Dictionary).get("engagement_scale", arena_scale)), 0.0)
		if scale <= 0.0:
			scale = arena_scale
	if not is_capital and is_equal_approx(scale, 1.0):
		return arena
	var resolved: Dictionary = arena.duplicate(true)
	if is_capital:
		var capital_layouts = (rules as Dictionary).get("spawn_layouts", {})
		if capital_layouts is Dictionary:
			resolved["spawn_layouts"] = (capital_layouts as Dictionary).duplicate(true)
		var capital_test = (rules as Dictionary).get("test_sortie_spawn_layout", {})
		if capital_test is Dictionary and not (capital_test as Dictionary).is_empty():
			resolved["test_sortie_spawn_layout"] = (capital_test as Dictionary).duplicate(true)
		resolved["half_x"] = float((rules as Dictionary).get("half_x", 0.0))
		resolved["half_z"] = float((rules as Dictionary).get("half_z", 0.0))
		resolved["half_y"] = float((rules as Dictionary).get("half_y", arena.get("half_y", 0.0)))
		resolved["capital"] = true
	if not is_equal_approx(scale, 1.0):
		for key in ["half_x", "half_z", "half_y"]:
			if resolved.has(key):
				resolved[key] = float(resolved[key]) * scale
		if resolved.get("spawn_layouts", {}) is Dictionary:
			resolved["spawn_layouts"] = _scale_spawn_layouts(resolved.get("spawn_layouts", {}), scale)
		if resolved.get("test_sortie_spawn_layout", {}) is Dictionary:
			resolved["test_sortie_spawn_layout"] = _scale_spawn_layout(resolved.get("test_sortie_spawn_layout", {}), scale)
	resolved["engagement_scale"] = scale
	return resolved

static func _scale_spawn_layouts(raw_layouts: Dictionary, scale: float) -> Dictionary:
	var result: Dictionary = {}
	for raw_key in raw_layouts.keys():
		var layout = raw_layouts[raw_key]
		if layout is Dictionary:
			result[str(raw_key)] = _scale_spawn_layout(layout, scale)
		else:
			result[raw_key] = layout
	return result

static func _scale_spawn_layout(raw_layout: Dictionary, scale: float) -> Dictionary:
	var result: Dictionary = raw_layout.duplicate(true)
	for key in ["blue", "red"]:
		var raw_points = result.get(key, [])
		if not (raw_points is Array):
			continue
		var scaled_points: Array = []
		for raw_point in raw_points:
			if raw_point is Vector3:
				var point: Vector3 = raw_point
				scaled_points.append([point.x * scale, point.y * scale, point.z * scale])
			elif raw_point is Array and (raw_point as Array).size() >= 3:
				scaled_points.append([float((raw_point as Array)[0]) * scale, float((raw_point as Array)[1]) * scale, float((raw_point as Array)[2]) * scale])
			elif raw_point is Array and (raw_point as Array).size() >= 2:
				scaled_points.append([float((raw_point as Array)[0]) * scale, float((raw_point as Array)[1]) * scale])
		result[key] = scaled_points
	return result

## Resolves the arena half height (3D-ready schema; 0 is the planar slab).
static func arena_half_y(arena: Dictionary) -> float:
	return maxf(float(arena.get("half_y", 0.0)), 0.0)

## Applies the engagement similarity transform to one battle's combat config.
## Returns the input unchanged when k == 1 so small modes stay byte-identical.
## Only spatial engagement constants scale; turn rates (rad/s), ship geometry,
## structural ray ranges, damage, fire rates, and fractions stay unscaled.
static func build_engagement_scaled_combat_config(combat_config: Dictionary, scale: float) -> Dictionary:
	if combat_config.is_empty():
		return combat_config
	var k := float(scale)
	if not is_finite(k) or k <= 0.0:
		k = 1.0
	if is_equal_approx(k, 1.0):
		return combat_config
	var resolved: Dictionary = combat_config.duplicate(true)
	resolved["engagement_scale"] = k
	var simulation: Dictionary = _scaled_section(resolved, "simulation")
	for key in ["arena_half_x", "arena_half_z", "arena_half_y", "arena_grid_step", "arrival_radius"]:
		if simulation.has(key):
			simulation[key] = float(simulation[key]) * k
	if simulation.get("obstacles", []) is Array:
		var scaled_obstacles: Array = []
		for raw_obstacle in simulation.get("obstacles", []):
			if not (raw_obstacle is Dictionary):
				continue
			var obstacle: Dictionary = (raw_obstacle as Dictionary).duplicate(true)
			var raw_position = obstacle.get("position", [])
			if raw_position is Vector3:
				var point: Vector3 = raw_position
				obstacle["position"] = [point.x * k, point.y * k, point.z * k]
			elif raw_position is Array and (raw_position as Array).size() >= 3:
				obstacle["position"] = [float((raw_position as Array)[0]) * k, float((raw_position as Array)[1]) * k, float((raw_position as Array)[2]) * k]
			elif raw_position is Array and (raw_position as Array).size() >= 2:
				obstacle["position"] = [float((raw_position as Array)[0]) * k, float((raw_position as Array)[1]) * k]
			if obstacle.has("radius"):
				obstacle["radius"] = float(obstacle["radius"]) * k
			scaled_obstacles.append(obstacle)
		simulation["obstacles"] = scaled_obstacles
	if simulation.get("scenario", {}) is Dictionary:
		var scenario: Dictionary = simulation.get("scenario", {})
		for key in ["player_spawns", "enemy_spawns"]:
			var raw_points = scenario.get(key, [])
			if raw_points is Array:
				var scaled_points: Array = []
				for raw_point in raw_points:
					if raw_point is Vector3:
						var point: Vector3 = raw_point
						scaled_points.append([point.x * k, point.y * k, point.z * k])
					elif raw_point is Array and (raw_point as Array).size() >= 3:
						scaled_points.append([float((raw_point as Array)[0]) * k, float((raw_point as Array)[1]) * k, float((raw_point as Array)[2]) * k])
					elif raw_point is Array and (raw_point as Array).size() >= 2:
						scaled_points.append([float((raw_point as Array)[0]) * k, float((raw_point as Array)[1]) * k])
				scenario[key] = scaled_points
				simulation["scenario"] = scenario
	resolved["simulation"] = simulation
	var engagement: Dictionary = _scaled_section(resolved, "engagement")
	for key in ["target_scan_los_penalty", "min_retreat_distance"]:
		if engagement.has(key):
			engagement[key] = float(engagement[key]) * k
	resolved["engagement"] = engagement
	var steering: Dictionary = _scaled_section(resolved, "steering")
	for key in [
		"max_acceleration", "stop_deceleration", "arrival_radius", "slowdown_radius",
		"neighbor_radius", "separation_padding", "obstacle_lookahead", "obstacle_margin"
	]:
		if steering.has(key):
			steering[key] = float(steering[key]) * k
	resolved["steering"] = steering
	if resolved.get("orders", {}) is Dictionary:
		var orders_cfg: Dictionary = _scaled_section(resolved, "orders")
		for key in ["altitude_sensitivity", "altitude_disc_radius", "altitude_label_pixel_size", "altitude_label_height_offset", "altitude_field_step"]:
			if orders_cfg.has(key):
				orders_cfg[key] = float(orders_cfg[key]) * k
		resolved["orders"] = orders_cfg
	if resolved.get("ai_commander", {}) is Dictionary:
		var ai_cfg: Dictionary = _scaled_section(resolved, "ai_commander")
		if ai_cfg.has("min_vertical_offset"):
			ai_cfg["min_vertical_offset"] = float(ai_cfg["min_vertical_offset"]) * k
		resolved["ai_commander"] = ai_cfg
	if resolved.get("formations", {}) is Dictionary:
		var formations: Dictionary = resolved.get("formations", {})
		if formations.has("footprint_clearance"):
			formations["footprint_clearance"] = float(formations["footprint_clearance"]) * k
		if formations.get("templates", {}) is Dictionary:
			var templates: Dictionary = formations.get("templates", {})
			for template_id in templates.keys():
				var template = templates[template_id]
				if not (template is Dictionary):
					continue
				for key in ["spacing", "row_spacing"]:
					if (template as Dictionary).has(key):
						(template as Dictionary)[key] = float((template as Dictionary)[key]) * k
		resolved["formations"] = formations
	if resolved.get("roe", {}) is Dictionary:
		var roe: Dictionary = resolved.get("roe", {})
		if roe.get("states", {}) is Dictionary:
			var states: Dictionary = roe.get("states", {})
			for stance_id in states.keys():
				var stance = states[stance_id]
				if not (stance is Dictionary):
					continue
				for key in ["guard_pursuit_radius", "idle_leash_radius", "attack_move_pursuit_radius"]:
					if (stance as Dictionary).has(key):
						(stance as Dictionary)[key] = float((stance as Dictionary)[key]) * k
		resolved["roe"] = roe
	var camera: Dictionary = _scaled_section(resolved, "camera")
	for key in [
		"distance", "min_distance", "max_distance", "far",
		"bounds_x", "bounds_z", "bounds_margin", "zoom_step_min"
	]:
		if camera.has(key):
			camera[key] = float(camera[key]) * k
	resolved["camera"] = camera
	var debug: Dictionary = _scaled_section(resolved, "debug")
	for key in ["arc_preview_radius", "armor_tick_scale", "order_marker_radius", "formation_slot_radius"]:
		if debug.has(key):
			debug[key] = float(debug[key]) * k
	if debug.has("steering_vector_scale"):
		# Velocity arrows draw world velocities that already scale with k, so
		# steering_vector_scale itself stays unchanged (no k^2 arrow growth).
		# Unit-length steering direction vectors get their own k-scaled factor.
		debug["steering_direction_scale"] = float(debug["steering_vector_scale"]) * k
	resolved["debug"] = debug
	if resolved.get("structural", {}) is Dictionary:
		var structural: Dictionary = resolved.get("structural", {})
		if structural.get("debug", {}) is Dictionary:
			var structural_debug: Dictionary = structural.get("debug", {})
			for key in ["hover_max_distance", "island_marker_radius"]:
				if structural_debug.has(key):
					structural_debug[key] = float(structural_debug[key]) * k
			structural["debug"] = structural_debug
		resolved["structural"] = structural
	return resolved

static func _scaled_section(container: Dictionary, key: String) -> Dictionary:
	var raw = container.get(key, {})
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}

static func extract_spawn_layout(arena: Dictionary, mode_size: int) -> Dictionary:
	var layouts = arena.get("spawn_layouts", {})
	if not (layouts is Dictionary):
		return {}
	var raw_layout = (layouts as Dictionary).get(str(mode_size), null)
	if raw_layout == null:
		raw_layout = (layouts as Dictionary).get(mode_size, null)
	if not (raw_layout is Dictionary):
		return {}
	var layout: Dictionary = raw_layout
	return {
		"blue": extract_spawn_points(layout.get("blue", [])),
		"red": extract_spawn_points(layout.get("red", [])),
		"blue_yaw_deg": float(arena.get("blue_yaw_deg", 0.0)),
		"red_yaw_deg": float(arena.get("red_yaw_deg", 180.0))
	}

static func validate_spawn_layouts(arena: Dictionary, required_sizes: Array) -> Dictionary:
	var errors: Array[String] = []
	var layouts = arena.get("spawn_layouts", {})
	if not (layouts is Dictionary):
		return {"valid": false, "errors": ["Arena has no spawn_layouts dictionary."]}
	for raw_size in required_sizes:
		var size := int(raw_size)
		var key := str(size)
		if not (layouts as Dictionary).has(key):
			errors.append("Missing spawn layout for mode size %d." % size)
			continue
		var layout = (layouts as Dictionary)[key]
		if not (layout is Dictionary):
			errors.append("Spawn layout %d is not an object." % size)
			continue
		var blue := extract_spawn_points((layout as Dictionary).get("blue", []))
		var red := extract_spawn_points((layout as Dictionary).get("red", []))
		if blue.size() != size:
			errors.append("Layout %d provides %d blue spawns, expected %d." % [size, blue.size(), size])
		if red.size() != size:
			errors.append("Layout %d provides %d red spawns, expected %d." % [size, red.size(), size])
	return {"valid": errors.is_empty(), "errors": errors}

func all_designs() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.append_array(stock_designs)
	result.append_array(user_designs)
	return result

func all_fleets() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.append_array(stock_fleets)
	result.append_array(user_fleets)
	return result

func get_stock_designs() -> Array[Dictionary]:
	return stock_designs.duplicate()

func get_test_sortie_enemy_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	# Every stock design is selectable, so a hull class may offer more than one
	# role (for example a carrier-ready and a siege build of the same class).
	for raw_stock in stock_designs:
		if not (raw_stock is Dictionary):
			continue
		var stock: Dictionary = raw_stock
		var stock_id := str(stock.get("id", ""))
		if stock_id.is_empty() or seen_ids.has(stock_id):
			continue
		seen_ids[stock_id] = true
		options.append({
			"id": stock_id,
			"name": str(stock.get("name", stock_id)),
			"hull_class": str(stock.get("hull_class", "")),
			"is_dummy": false,
			"passive": false
		})
	options.append({
		"id": "dummy",
		"name": "Dummy Target",
		"hull_class": "bastion_frigate",
		"is_dummy": true,
		"passive": true
	})
	return options

func get_test_sortie_player_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	for raw_design in user_designs:
		if raw_design is Dictionary:
			options.append((raw_design as Dictionary).duplicate(true))
	for raw_design in stock_designs:
		if raw_design is Dictionary:
			options.append((raw_design as Dictionary).duplicate(true))
	return options

func get_user_designs() -> Array[Dictionary]:
	return user_designs.duplicate()

func get_user_fleets() -> Array[Dictionary]:
	return user_fleets.duplicate()

func get_design_record(design_id: String) -> Dictionary:
	for record in stock_designs:
		if str(record.get("id", "")) == design_id:
			return record
	for record in user_designs:
		if str(record.get("id", "")) == design_id:
			return record
	return {}

func get_fleet_record(fleet_id: String) -> Dictionary:
	for fleet in stock_fleets:
		if str(fleet.get("id", "")) == fleet_id:
			return fleet
	for fleet in user_fleets:
		if str(fleet.get("id", "")) == fleet_id:
			return fleet
	return {}

func has_design(design_id: String) -> bool:
	return not get_design_record(design_id).is_empty()

func has_fleet(fleet_id: String) -> bool:
	return not get_fleet_record(fleet_id).is_empty()

func is_stock_design(design_id: String) -> bool:
	var record := get_design_record(design_id)
	return not record.is_empty() and bool(record.get("is_stock", false))

func is_stock_fleet(fleet_id: String) -> bool:
	var fleet := get_fleet_record(fleet_id)
	return not fleet.is_empty() and bool(fleet.get("is_stock", false))

func get_stock_design_for_hull(hull_class: String) -> Dictionary:
	for record in stock_designs:
		if str(record.get("hull_class", "")) == hull_class:
			return record
	return {}

func get_design_model(design_id: String) -> ShipDesign:
	var record := get_design_record(design_id)
	if record.is_empty():
		return null
	return blueprint_record_to_model(record, Catalog.shipbuilding)

func get_design_evaluation(design_id: String) -> Dictionary:
	var record := get_design_record(design_id)
	if record.is_empty():
		return {"hull": {}, "model": null, "stats": {}, "validation": {"valid": false, "errors": ["Design not found."], "warnings": []}, "work_orders": _empty_work_order_summary()}
	if _evaluation_cache.has(design_id):
		return _evaluation_cache[design_id]
	var evaluation := evaluate_blueprint(record, Catalog.hulls, Catalog.components, Catalog.get_combat_config(), Catalog.shipbuilding)
	evaluation["record"] = record
	_evaluation_cache[design_id] = evaluation
	return evaluation

func get_design_work_orders(design_id: String) -> Dictionary:
	var evaluation := get_design_evaluation(design_id)
	var work_orders = evaluation.get("work_orders", {})
	return work_orders if work_orders is Dictionary else _empty_work_order_summary()

func get_acknowledged_findings(design_id: String) -> Array:
	var record := get_design_record(design_id)
	if record.is_empty():
		return []
	return InteriorWorkOrdersScript.normalize_acknowledged_keys(record.get("acknowledged_findings", []))

func acknowledge_finding(design_id: String, finding_key: String) -> bool:
	var key := str(finding_key).strip_edges()
	if key.is_empty():
		return false
	if is_stock_design(design_id):
		last_error = "Stock designs are read-only. Duplicate to edit or acknowledge work orders."
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty():
		last_error = "Design '%s' was not found." % design_id
		return false
	var keys: Array = InteriorWorkOrdersScript.normalize_acknowledged_keys(record.get("acknowledged_findings", []))
	if not keys.has(key):
		keys.append(key)
		keys.sort()
	record["acknowledged_findings"] = keys
	record["updated_at"] = _now()
	_evaluation_cache.erase(design_id)
	return save_designs()

func restore_acknowledged_finding(design_id: String, finding_key: String) -> bool:
	if is_stock_design(design_id):
		last_error = "Stock designs are read-only."
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty():
		last_error = "Design '%s' was not found." % design_id
		return false
	var key := str(finding_key).strip_edges()
	var kept: Array = []
	for raw_key in InteriorWorkOrdersScript.normalize_acknowledged_keys(record.get("acknowledged_findings", [])):
		if str(raw_key) != key:
			kept.append(str(raw_key))
	record["acknowledged_findings"] = kept
	record["updated_at"] = _now()
	_evaluation_cache.erase(design_id)
	return save_designs()

func prune_acknowledged_findings(design_id: String, active_keys: Array, save_now: bool = true) -> bool:
	if is_stock_design(design_id):
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty():
		return false
	var active: Dictionary = {}
	for raw_key in active_keys:
		active[str(raw_key)] = true
	var kept: Array = []
	for raw_key in InteriorWorkOrdersScript.normalize_acknowledged_keys(record.get("acknowledged_findings", [])):
		if active.has(str(raw_key)):
			kept.append(str(raw_key))
	var previous = record.get("acknowledged_findings", [])
	if JSON.stringify(previous) == JSON.stringify(kept):
		return true
	record["acknowledged_findings"] = kept
	record["updated_at"] = _now()
	_evaluation_cache.erase(design_id)
	return save_designs() if save_now else true

func get_design_validation_badge(design_id: String) -> Dictionary:
	var evaluation := get_design_evaluation(design_id)
	var validation: Dictionary = evaluation.get("validation", {})
	var errors: Array = validation.get("errors", [])
	var warnings: Array = validation.get("warnings", [])
	if not bool(validation.get("valid", false)):
		return {"status": "blocked", "label": "BLOCKED", "errors": errors, "warnings": warnings}
	if not warnings.is_empty():
		return {"status": "warning", "label": "WARN %d" % warnings.size(), "errors": errors, "warnings": warnings}
	return {"status": "ok", "label": "OK", "errors": errors, "warnings": warnings}

func _allocate_design_id() -> String:
	while true:
		var candidate := "design_%04d" % _next_design_number
		_next_design_number += 1
		if not has_design(candidate):
			return candidate
	return "design_0001"

func _allocate_fleet_id() -> String:
	while true:
		var candidate := "fleet_%04d" % _next_fleet_number
		_next_fleet_number += 1
		if not has_fleet(candidate):
			return candidate
	return "fleet_0001"

static func _max_incrementing_suffix(records: Array, prefix: String) -> int:
	var best := 0
	for raw in records:
		if not (raw is Dictionary):
			continue
		var record_id := str((raw as Dictionary).get("id", ""))
		if not record_id.begins_with(prefix):
			continue
		var suffix := record_id.substr(prefix.length())
		if suffix.is_valid_int():
			best = maxi(best, int(suffix))
	return best

func create_design(hull_class: String, display_name: String = "", blueprint: Dictionary = {}, template_design_id: String = "") -> Dictionary:
	var hull: Dictionary = Catalog.get_hull(hull_class)
	if hull.is_empty():
		last_error = "Unknown hull class '%s'." % hull_class
		return {}
	var resolved_blueprint := blueprint.duplicate(true) if not blueprint.is_empty() else {}
	if resolved_blueprint.is_empty() and not template_design_id.is_empty():
		var template := get_design_record(template_design_id)
		if template.is_empty():
			last_error = "Template design '%s' was not found." % template_design_id
			return {}
		resolved_blueprint = (template.get("blueprint", {}) as Dictionary).duplicate(true)
	if resolved_blueprint.is_empty():
		resolved_blueprint = BlueprintSerializer.create_default_blueprint(hull_class, hull, Catalog.components, Catalog.shipbuilding)
	var resolved_name := display_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = str(hull.get("default_name", hull.get("name", "New Design")))
	var stamp := _now()
	var record := normalize_design_record({
		"id": _allocate_design_id(),
		"name": resolved_name,
		"hull_class": hull_class,
		"is_stock": false,
		"blueprint": resolved_blueprint,
		"tags": [],
		"notes": "",
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false, Catalog.shipbuilding)
	record["is_stock"] = false
	user_designs.append(record)
	_evaluation_cache.erase(str(record.get("id", "")))
	save_designs()
	remember_design(str(record.get("id", "")))
	return record

func create_design_from_model(model: ShipDesign, display_name: String = "", source_id: String = "") -> Dictionary:
	if model == null or Catalog.get_hull(model.hull_id).is_empty():
		last_error = "Design model has no valid hull."
		return {}
	var hull_class := model.hull_id
	var resolved_name := display_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = model.name.strip_edges()
	if resolved_name.is_empty():
		var hull: Dictionary = Catalog.get_hull(hull_class)
		resolved_name = str(hull.get("default_name", "New Design"))
	var blueprint := BlueprintSerializer.to_dict(model, Catalog.shipbuilding)
	var stamp := _now()
	var tags: Array = []
	var notes := ""
	if not source_id.is_empty():
		var source := get_design_record(source_id)
		if not source.is_empty():
			tags = _normalize_tags(source.get("tags", []))
			notes = str(source.get("notes", ""))
	var record := normalize_design_record({
		"id": _allocate_design_id(),
		"name": resolved_name,
		"hull_class": hull_class,
		"is_stock": false,
		"blueprint": blueprint,
		"tags": tags,
		"notes": notes,
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false, Catalog.shipbuilding)
	record["is_stock"] = false
	user_designs.append(record)
	_evaluation_cache.erase(str(record.get("id", "")))
	save_designs()
	remember_design(str(record.get("id", "")))
	return record

func update_design_model(design_id: String, model: ShipDesign) -> bool:
	if is_stock_design(design_id):
		last_error = "Stock designs are read-only. Duplicate to edit."
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty() or model == null:
		last_error = "Design '%s' was not found." % design_id
		return false
	if Catalog.get_hull(model.hull_id).is_empty():
		last_error = "Invalid hull class '%s'." % model.hull_id
		return false
	var name := model.name.strip_edges()
	if name.is_empty():
		name = "Unnamed Design"
	record["name"] = name
	record["hull_class"] = model.hull_id
	var blueprint := BlueprintSerializer.to_dict(model, Catalog.shipbuilding)
	blueprint["hull_class"] = model.hull_id
	record["blueprint"] = blueprint
	record["updated_at"] = _now()
	_evaluation_cache.erase(design_id)
	return save_designs()

func rename_design(design_id: String, new_name: String) -> bool:
	if is_stock_design(design_id):
		last_error = "Stock designs are read-only. Duplicate to edit."
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty():
		return false
	var resolved := new_name.strip_edges()
	if resolved.is_empty():
		return false
	record["name"] = resolved
	record["updated_at"] = _now()
	_evaluation_cache.erase(design_id)
	return save_designs()

func update_design_metadata(design_id: String, notes: String, tags: Array) -> bool:
	if is_stock_design(design_id):
		last_error = "Stock designs are read-only. Duplicate to edit."
		return false
	var record := _find_user_design_ref(design_id)
	if record.is_empty():
		return false
	record["notes"] = notes
	record["tags"] = _normalize_tags(tags)
	record["updated_at"] = _now()
	return save_designs()

func duplicate_design(design_id: String, new_name: String = "") -> Dictionary:
	var source := get_design_record(design_id)
	if source.is_empty():
		last_error = "Design '%s' was not found." % design_id
		return {}
	var source_is_stock := bool(source.get("is_stock", false))
	var resolved_name := new_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = "%s Copy" % str(source.get("name", "Design"))
	var copied_tags := _normalize_tags(source.get("tags", []))
	var copied_notes := str(source.get("notes", ""))
	if source_is_stock:
		copied_tags = copied_tags.filter(func(tag): return str(tag) != "stock")
		if copied_notes.begins_with("Read-only stock design"):
			copied_notes = "Custom design" + copied_notes.trim_prefix("Read-only stock design")
	var stamp := _now()
	var record := normalize_design_record({
		"id": _allocate_design_id(),
		"name": resolved_name,
		"hull_class": str(source.get("hull_class", "")),
		"is_stock": false,
		"blueprint": (source.get("blueprint", {}) as Dictionary).duplicate(true),
		"tags": copied_tags,
		"notes": copied_notes,
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false, Catalog.shipbuilding)
	record["is_stock"] = false
	user_designs.append(record)
	_evaluation_cache.erase(str(record.get("id", "")))
	save_designs()
	remember_design(str(record.get("id", "")))
	return record

func toggle_favorite_design(design_id: String) -> bool:
	var record := get_design_record(design_id)
	if record.is_empty():
		return false
	var next := not bool(record.get("favorite", false))
	record["favorite"] = next
	if bool(record.get("is_stock", false)):
		_stock_favorites[design_id] = next
	else:
		record["updated_at"] = _now()
	return save_designs()

func get_fleets_referencing_design(design_id: String) -> Array[Dictionary]:
	return referencing_fleets(design_id, all_fleets())

func delete_design(design_id: String) -> Dictionary:
	if is_stock_design(design_id):
		return {
			"ok": false, "blocked": true, "stock": true,
			"message": "Stock designs cannot be deleted. Duplicate one to create an editable copy.",
			"referencing_fleets": []
		}
	var record_index := _find_user_design_index(design_id)
	if record_index < 0:
		return {"ok": false, "blocked": false, "message": "Design '%s' was not found." % design_id, "referencing_fleets": []}
	var refs := get_fleets_referencing_design(design_id)
	if not refs.is_empty():
		var names := PackedStringArray()
		for raw_fleet in refs:
			names.append(str((raw_fleet as Dictionary).get("name", "Unnamed Fleet")))
		return {
			"ok": false, "blocked": true, "stock": false,
			"message": "Design is referenced by fleet(s): %s. Remove it from those fleets before deleting." % ", ".join(names),
			"referencing_fleets": refs
		}
	user_designs.remove_at(record_index)
	_evaluation_cache.erase(design_id)
	save_designs()
	return {"ok": true, "blocked": false, "referencing_fleets": []}

func delete_design_and_remove_from_fleets(design_id: String) -> Dictionary:
	if is_stock_design(design_id):
		return {"ok": false, "blocked": true, "message": "Stock designs cannot be deleted.", "changed_fleets": []}
	var record_index := _find_user_design_index(design_id)
	if record_index < 0:
		return {"ok": false, "blocked": false, "message": "Design '%s' was not found." % design_id, "changed_fleets": []}
	var changed: Array[String] = []
	for fleet in user_fleets:
		var slots: Array = fleet.get("slots", [])
		var updated_slots := remove_design_from_slots(slots, design_id)
		var changed_this := false
		for index in range(mini(slots.size(), updated_slots.size())):
			if slots[index] != updated_slots[index]:
				changed_this = true
				break
		if changed_this:
			fleet["slots"] = updated_slots
			fleet["updated_at"] = _now()
			changed.append(str(fleet.get("name", fleet.get("id", ""))))
	if not changed.is_empty():
		save_fleets()
	user_designs.remove_at(record_index)
	_evaluation_cache.erase(design_id)
	save_designs()
	return {"ok": true, "blocked": false, "changed_fleets": changed}

func create_fleet(display_name: String, slot_count: int) -> Dictionary:
	if not supported_mode_sizes().has(slot_count):
		last_error = "Mode size %d is not supported by arena data." % slot_count
		return {}
	var resolved_name := display_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = "New Fleet %d" % _next_fleet_number
	var slots: Array = []
	for _index in range(slot_count):
		slots.append(null)
	var stamp := _now()
	var fleet := normalize_fleet_record({
		"id": _allocate_fleet_id(),
		"name": resolved_name,
		"is_stock": false,
		"slot_count": slot_count,
		"slots": slots,
		"notes": "",
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false)
	fleet["is_stock"] = false
	user_fleets.append(fleet)
	save_fleets()
	remember_fleet(str(fleet.get("id", "")))
	return fleet

func update_fleet_record(fleet_id: String, updated: Dictionary) -> bool:
	if is_stock_fleet(fleet_id):
		last_error = "Stock fleets are read-only. Duplicate to edit."
		return false
	var fleet := _find_user_fleet_ref(fleet_id)
	if fleet.is_empty():
		last_error = "Fleet '%s' was not found." % fleet_id
		return false
	var slot_count := int(updated.get("slot_count", fleet.get("slot_count", 0)))
	var normalized := normalize_fleet_record({
		"id": fleet_id,
		"name": str(updated.get("name", fleet.get("name", "Unnamed Fleet"))).strip_edges(),
		"is_stock": false,
		"slot_count": slot_count,
		"slots": updated.get("slots", fleet.get("slots", [])),
		"notes": str(updated.get("notes", fleet.get("notes", ""))),
		"favorite": bool(updated.get("favorite", fleet.get("favorite", false))),
		"created_at": str(fleet.get("created_at", "")),
		"updated_at": _now()
	}, false)
	if str(normalized.get("name", "")).is_empty():
		normalized["name"] = "Unnamed Fleet"
	for key in ["name", "slot_count", "slots", "notes", "favorite", "updated_at"]:
		fleet[key] = normalized.get(key)
	return save_fleets()

func rename_fleet(fleet_id: String, new_name: String) -> bool:
	if is_stock_fleet(fleet_id):
		last_error = "Stock fleets are read-only. Duplicate to edit."
		return false
	var fleet := _find_user_fleet_ref(fleet_id)
	if fleet.is_empty():
		return false
	var resolved := new_name.strip_edges()
	if resolved.is_empty():
		return false
	fleet["name"] = resolved
	fleet["updated_at"] = _now()
	return save_fleets()

func duplicate_fleet(fleet_id: String, new_name: String = "") -> Dictionary:
	var source := get_fleet_record(fleet_id)
	if source.is_empty():
		last_error = "Fleet '%s' was not found." % fleet_id
		return {}
	var resolved_name := new_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = "%s Copy" % str(source.get("name", "Fleet"))
	var stamp := _now()
	var fleet := normalize_fleet_record({
		"id": _allocate_fleet_id(),
		"name": resolved_name,
		"is_stock": false,
		"slot_count": int(source.get("slot_count", 0)),
		"slots": (source.get("slots", []) as Array).duplicate(),
		"notes": str(source.get("notes", "")),
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false)
	fleet["is_stock"] = false
	user_fleets.append(fleet)
	save_fleets()
	remember_fleet(str(fleet.get("id", "")))
	return fleet

func toggle_favorite_fleet(fleet_id: String) -> bool:
	var fleet := get_fleet_record(fleet_id)
	if fleet.is_empty():
		return false
	var next := not bool(fleet.get("favorite", false))
	fleet["favorite"] = next
	if bool(fleet.get("is_stock", false)):
		_stock_fleet_favorites[fleet_id] = next
	else:
		fleet["updated_at"] = _now()
	return save_fleets()

func delete_fleet(fleet_id: String) -> Dictionary:
	if is_stock_fleet(fleet_id):
		return {"ok": false, "blocked": true, "message": "Stock fleets cannot be deleted. Duplicate one to edit."}
	var index := _find_user_fleet_index(fleet_id)
	if index < 0:
		return {"ok": false, "blocked": false, "message": "Fleet '%s' was not found." % fleet_id}
	user_fleets.remove_at(index)
	save_fleets()
	return {"ok": true, "blocked": false}

func remove_design_from_all_fleets(design_id: String) -> Array[String]:
	var changed: Array[String] = []
	for fleet in user_fleets:
		var slots: Array = fleet.get("slots", [])
		var updated := remove_design_from_slots(slots, design_id)
		var changed_this := false
		for index in range(mini(slots.size(), updated.size())):
			if slots[index] != updated[index]:
				changed_this = true
				break
		if changed_this:
			fleet["slots"] = updated
			fleet["updated_at"] = _now()
			changed.append(str(fleet.get("name", fleet.get("id", ""))))
	if not changed.is_empty():
		save_fleets()
	return changed

func _evaluations_lookup() -> Dictionary:
	var result: Dictionary = {}
	for record in all_designs():
		var design_id := str(record.get("id", ""))
		if not design_id.is_empty():
			result[design_id] = get_design_evaluation(design_id)
	return result

func _design_records_lookup() -> Dictionary:
	var result: Dictionary = {}
	for record in all_designs():
		var design_id := str(record.get("id", ""))
		if not design_id.is_empty():
			result[design_id] = record
	return result

func validate_fleet(fleet_or_id) -> Dictionary:
	var fleet: Dictionary = fleet_or_id if fleet_or_id is Dictionary else get_fleet_record(str(fleet_or_id))
	if fleet.is_empty():
		return {"valid": false, "blocking_errors": ["Fleet not found."], "warnings": [], "slots": [], "mode_size": 0}
	return validate_fleet_with_evaluations(fleet, _design_records_lookup(), _evaluations_lookup(), supported_mode_sizes())

func get_fleet_summary(fleet_or_id) -> Dictionary:
	var fleet: Dictionary = fleet_or_id if fleet_or_id is Dictionary else get_fleet_record(str(fleet_or_id))
	if fleet.is_empty():
		return {
			"total_mass": 0.0, "total_cost": 0, "total_dps": 0.0, "total_effective_dps": 0.0,
			"total_crew": 0, "total_delta_v": 0.0, "average_delta_v": 0.0, "min_delta_v": 0.0,
			"total_fuel_capacity": 0.0, "total_usable_fuel": 0.0, "connected_ships": 0,
			"total_active_links": 0, "total_blocked_links": 0,
			"interior_open_count": 0, "interior_acknowledged_count": 0, "ship_count": 0
		}
	return summarize_fleet_with_evaluations(fleet, _evaluations_lookup())

func compare_designs(design_ids: Array) -> Dictionary:
	if design_ids.size() < 2 or design_ids.size() > 3:
		return {"ok": false, "error": "Select 2-3 designs to compare.", "rows": [], "designs": []}
	var entries: Array = []
	var design_meta: Array = []
	for raw_id in design_ids:
		var design_id := str(raw_id)
		var record := get_design_record(design_id)
		if record.is_empty():
			return {"ok": false, "error": "Design '%s' was not found." % design_id, "rows": [], "designs": []}
		var evaluation := get_design_evaluation(design_id)
		entries.append({"id": design_id, "name": str(record.get("name", "")), "hull_class": str(record.get("hull_class", "")), "stats": evaluation.get("stats", {})})
		design_meta.append({"id": design_id, "name": str(record.get("name", "")), "hull_class": str(record.get("hull_class", "")), "validation": evaluation.get("validation", {})})
	return {
		"ok": true,
		"error": "",
		"designs": design_meta,
		"rows": compare_stat_rows(entries),
		"direction_note": "Green = better than the first selected design. Lower is better for mass, cost, and crew used; higher is better for TWR, power balance, delta-v, fuel, DPS, range, accuracy, and armor."
	}

func get_default_arena_id() -> String:
	var arena_id := str(arenas_payload.get("default_arena_id", ""))
	if arena_id.is_empty():
		var arenas = arenas_payload.get("arenas", {})
		if arenas is Dictionary and not (arenas as Dictionary).is_empty():
			arena_id = str((arenas as Dictionary).keys()[0])
	return arena_id

func get_arena(arena_id: String = "") -> Dictionary:
	var resolved_id := arena_id if not arena_id.is_empty() else get_default_arena_id()
	var arenas = arenas_payload.get("arenas", {})
	if arenas is Dictionary and (arenas as Dictionary).get(resolved_id, null) is Dictionary:
		return ((arenas as Dictionary)[resolved_id] as Dictionary).duplicate(true)
	return {}

func get_default_arena() -> Dictionary:
	return get_arena(get_default_arena_id())

func supported_mode_sizes() -> Array[int]:
	var result: Array[int] = []
	var arena := get_default_arena()
	var layouts = arena.get("spawn_layouts", {})
	if layouts is Dictionary:
		for raw_key in (layouts as Dictionary).keys():
			var text := str(raw_key)
			if text.is_valid_int():
				var size := int(text)
				if not result.has(size):
					result.append(size)
	result.sort()
	return result

func supported_mode_list_label() -> String:
	return format_mode_size_list(supported_mode_sizes())

static func format_mode_size_list(sizes: Array) -> String:
	var ordered: Array[int] = []
	for raw_size in sizes:
		var size := int(raw_size)
		if not ordered.has(size):
			ordered.append(size)
	ordered.sort()
	if ordered.is_empty():
		return ""
	if ordered.size() == 1:
		return str(ordered[0])
	var parts := PackedStringArray()
	for index in range(ordered.size() - 1):
		parts.append(str(ordered[index]))
	var joined := ", ".join(parts)
	if ordered.size() > 2:
		joined += ","
	return "%s or %d" % [joined, ordered[ordered.size() - 1]]

func mode_description(mode_size: int) -> String:
	var arena := get_default_arena()
	var descriptions: Dictionary = arena.get("mode_descriptions", {}) if arena.get("mode_descriptions", {}) is Dictionary else {}
	return str(descriptions.get(str(mode_size), "%dv%d engagement." % [mode_size, mode_size]))

func get_spawn_layout(arena_id: String, mode_size: int) -> Dictionary:
	return extract_spawn_layout(get_arena(arena_id), mode_size)

func get_fleets_for_mode(slot_count: int, include_user: bool = true, stock_only: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for fleet in stock_fleets:
		if int(fleet.get("slot_count", 0)) == slot_count:
			result.append(fleet)
	if include_user and not stock_only:
		for fleet in user_fleets:
			if int(fleet.get("slot_count", 0)) == slot_count:
				result.append(fleet)
	return result

func get_stock_fleet_for_mode(slot_count: int) -> Dictionary:
	var candidates := get_fleets_for_mode(slot_count, false, true)
	return candidates[0] if not candidates.is_empty() else {}

func build_battle_config(player_fleet_id: String, enemy_fleet_id: String, arena_id: String = "") -> Dictionary:
	var player_fleet := get_fleet_record(player_fleet_id)
	var enemy_fleet := get_fleet_record(enemy_fleet_id)
	if player_fleet.is_empty() or enemy_fleet.is_empty():
		return {"ok": false, "error": "Select both a player fleet and an enemy fleet."}
	var player_validation := validate_fleet(player_fleet)
	var enemy_validation := validate_fleet(enemy_fleet)
	if not bool(player_validation.get("valid", false)):
		return {"ok": false, "error": "Player fleet is not deployable: %s" % "; ".join(player_validation.get("blocking_errors", []))}
	if not bool(enemy_validation.get("valid", false)):
		return {"ok": false, "error": "Enemy fleet is not deployable: %s" % "; ".join(enemy_validation.get("blocking_errors", []))}
	var player_slots := int(player_fleet.get("slot_count", 0))
	var enemy_slots := int(enemy_fleet.get("slot_count", 0))
	if player_slots != enemy_slots:
		return {"ok": false, "error": "Fleet sizes must match (%dv%d vs %dv%d)." % [player_slots, player_slots, enemy_slots, enemy_slots]}
	var resolved_arena_id := arena_id if not arena_id.is_empty() else get_default_arena_id()
	var layout := get_spawn_layout(resolved_arena_id, player_slots)
	if layout.is_empty() or (layout.get("blue", []) as Array).size() != player_slots or (layout.get("red", []) as Array).size() != player_slots:
		return {"ok": false, "error": "Arena '%s' has no valid %dv%d spawn layout." % [resolved_arena_id, player_slots, player_slots]}
	var player_slots_array: Array = player_fleet.get("slots", [])
	var enemy_slots_array: Array = enemy_fleet.get("slots", [])
	var player_designs: Array[Dictionary] = []
	var enemy_designs: Array[Dictionary] = []
	for index in range(player_slots):
		var player_record := get_design_record(str(player_slots_array[index]))
		var enemy_record := get_design_record(str(enemy_slots_array[index]))
		if player_record.is_empty() or enemy_record.is_empty():
			return {"ok": false, "error": "A fleet slot references a missing design."}
		player_designs.append(player_record.duplicate(true))
		enemy_designs.append(enemy_record.duplicate(true))
	remember_fleet(player_fleet_id)
	remember_enemy_fleet(enemy_fleet_id)
	var all_designs: Array = []
	all_designs.append_array(player_designs)
	all_designs.append_array(enemy_designs)
	var resolved_arena: Dictionary = arena_for_records(get_arena(resolved_arena_id), all_designs)
	return {
		"ok": true,
		"mode_size": player_slots,
		"arena_id": resolved_arena_id,
		"arena": resolved_arena,
		"player_fleet_id": player_fleet_id,
		"player_fleet_name": str(player_fleet.get("name", "Player Fleet")),
		"enemy_fleet_id": enemy_fleet_id,
		"enemy_fleet_name": str(enemy_fleet.get("name", "Enemy Fleet")),
		"player_slots": player_designs,
		"enemy_slots": enemy_designs,
		"player_summary": get_fleet_summary(player_fleet),
		"enemy_summary": get_fleet_summary(enemy_fleet)
	}

func build_scenario_battle_config(scenario_id: String) -> Dictionary:
	var player_record := get_design_record("stock_argus_carrier")
	var enemy_record := get_design_record("stock_bastion_frigate")
	if player_record.is_empty() or enemy_record.is_empty():
		return {"ok": false, "error": "Scenario stock designs are unavailable."}
	var arena: Dictionary = arena_for_records(get_arena("default_arena"), [player_record, enemy_record])
	var combat: Dictionary = Catalog.get_combat_config()
	var dc = combat.get("damage_control_sim", null)
	if not (dc is Dictionary):
		return {"ok": false, "error": "Damage-control config is unavailable."}
	var dc_override: Dictionary = (dc as Dictionary).duplicate(true)
	dc_override["enabled"] = true
	return {
		"ok": true,
		"mode_size": 1,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "Relief Command",
		"enemy_fleet_name": "Raider Clans",
		"player_slots": [player_record],
		"enemy_slots": [enemy_record],
		"player_summary": {},
		"enemy_summary": {},
		"scenario_id": scenario_id,
		"return_target": "menu",
		"combat_overrides": {"damage_control_sim": dc_override}
	}

func get_quick_battle_config() -> Dictionary:
	var player_id := str(_quick_battle_config.get("player_fleet_id", ""))
	var enemy_id := str(_quick_battle_config.get("enemy_fleet_id", ""))
	if player_id.is_empty() or enemy_id.is_empty():
		var sizes := supported_mode_sizes()
		if not sizes.is_empty():
			var player_fleet := get_stock_fleet_for_mode(sizes[0])
			player_id = str(player_fleet.get("id", ""))
			enemy_id = player_id
	var config := build_battle_config(player_id, enemy_id)
	if bool(config.get("ok", false)):
		config["quick_battle"] = true
		config["return_target"] = "menu"
	return config

func build_legacy_trial_config(design: ShipDesign) -> Dictionary:
	if design == null:
		return {"ok": false, "error": "No design supplied for trial."}
	var sizes := supported_mode_sizes()
	var quick_player := get_fleet_record(str(_quick_battle_config.get("player_fleet_id", "")))
	var mode_size := int(quick_player.get("slot_count", sizes[0] if not sizes.is_empty() else 0))
	if mode_size <= 0:
		return {"ok": false, "error": "No data-driven mode size is available for the trial."}
	var hull_class := design.hull_id if not design.hull_id.is_empty() else design.hull_class
	var stock_enemy := get_stock_design_for_hull(hull_class)
	if stock_enemy.is_empty() and not Catalog.hull_order.is_empty():
		stock_enemy = get_stock_design_for_hull(str(Catalog.hull_order[0]))
	if stock_enemy.is_empty():
		return {"ok": false, "error": "No stock design is available for the trial enemy."}
	var stamp := _now()
	var player_record := normalize_design_record({
		"id": design.design_id if not design.design_id.is_empty() else "trial_design",
		"name": design.name,
		"hull_class": hull_class,
		"is_stock": false,
		"blueprint": BlueprintSerializer.to_dict(design, Catalog.shipbuilding),
		"tags": ["trial"],
		"notes": "",
		"favorite": false,
		"created_at": stamp,
		"updated_at": stamp
	}, false, Catalog.shipbuilding)
	var player_slots: Array[Dictionary] = []
	var enemy_slots: Array[Dictionary] = []
	for _index in range(mode_size):
		player_slots.append(player_record.duplicate(true))
		enemy_slots.append(stock_enemy.duplicate(true))
	var arena_id := get_default_arena_id()
	# A trial stages the submitted design against stock designs, so it resolves
	# the arena's capital spawn rules exactly like a fleet battle does; otherwise
	# a super-capital hull spawns inside the small-hull layout.
	var trial_designs: Array = []
	trial_designs.append_array(player_slots)
	trial_designs.append_array(enemy_slots)
	return {
		"ok": true,
		"mode_size": mode_size,
		"arena_id": arena_id,
		"arena": arena_for_records(get_arena(arena_id), trial_designs),
		"player_fleet_id": "",
		"player_fleet_name": "%s Trial" % design.name,
		"enemy_fleet_id": "",
		"enemy_fleet_name": "Stock %s" % str(stock_enemy.get("name", "Design")),
		"player_slots": player_slots,
		"enemy_slots": enemy_slots,
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"return_target": "shipyard"
	}

static func extract_test_sortie_spawn_layout(arena: Dictionary) -> Dictionary:
	var raw_layout = arena.get("test_sortie_spawn_layout", {})
	if not (raw_layout is Dictionary):
		return {}
	var layout: Dictionary = raw_layout
	return {
		"blue": extract_spawn_points(layout.get("blue", [])),
		"red": extract_spawn_points(layout.get("red", [])),
		"blue_yaw_deg": float(arena.get("blue_yaw_deg", 0.0)),
		"red_yaw_deg": float(arena.get("red_yaw_deg", 180.0))
	}

func get_test_sortie_spawn_layout(arena_id: String = "") -> Dictionary:
	var resolved_id := arena_id if not arena_id.is_empty() else get_default_arena_id()
	var arena := get_arena(resolved_id)
	var raw_layout = arena.get("test_sortie_spawn_layout", {})
	if raw_layout is Dictionary and not (raw_layout as Dictionary).is_empty():
		var layout: Dictionary = raw_layout
		var blue := extract_spawn_points(layout.get("blue", []))
		var red := extract_spawn_points(layout.get("red", []))
		if blue.size() >= 1 and red.size() >= 1:
			return {
				"blue": blue,
				"red": red,
				"blue_yaw_deg": float(arena.get("blue_yaw_deg", 0.0)),
				"red_yaw_deg": float(arena.get("red_yaw_deg", 180.0))
			}
	return {
		"blue": [Vector3(0.0, 0.0, 28.0)],
		"red": [Vector3(0.0, 0.0, -28.0)],
		"blue_yaw_deg": float(arena.get("blue_yaw_deg", 0.0)),
		"red_yaw_deg": float(arena.get("red_yaw_deg", 180.0))
	}

func build_test_sortie_config(player_design_id: String, enemy_design_id: String, arena_id: String = "") -> Dictionary:
	var player_record := get_design_record(player_design_id)
	if player_record.is_empty():
		return {"ok": false, "error": "Select a saved player design for Test Sortie."}
	var player_evaluation := get_design_evaluation(player_design_id)
	var player_validation: Dictionary = player_evaluation.get("validation", {})
	if not bool(player_validation.get("valid", false)):
		var errors: Array = player_validation.get("errors", [])
		return {
			"ok": false,
			"error": "Design '%s' is not flight-ready: %s" % [
				str(player_record.get("name", player_design_id)),
				str(errors[0] if not errors.is_empty() else "Blueprint validation failed.")
			]
		}
	var resolved_enemy_id := enemy_design_id.strip_edges()
	var dummy_enemy := resolved_enemy_id == "dummy"
	var enemy_record: Dictionary = {}
	if dummy_enemy:
		enemy_record = get_design_record("stock_bastion_frigate").duplicate(true)
		if enemy_record.is_empty():
			enemy_record = get_stock_design_for_hull("bastion_frigate").duplicate(true)
		if enemy_record.is_empty():
			return {"ok": false, "error": "No stock hull is available for the dummy target."}
		enemy_record["id"] = "dummy"
		enemy_record["name"] = "Dummy Target"
		enemy_record["is_stock"] = true
	else:
		enemy_record = get_design_record(resolved_enemy_id).duplicate(true)
		if enemy_record.is_empty():
			return {"ok": false, "error": "Select a stock enemy design for Test Sortie."}
		if not bool(enemy_record.get("is_stock", false)):
			return {"ok": false, "error": "Test Sortie enemies must use stock designs."}
		var enemy_validation: Dictionary = get_design_evaluation(resolved_enemy_id).get("validation", {})
		if not bool(enemy_validation.get("valid", false)):
			var enemy_errors: Array = enemy_validation.get("errors", [])
			return {
				"ok": false,
				"error": "Stock enemy '%s' is not flight-ready: %s" % [
					str(enemy_record.get("name", resolved_enemy_id)),
					str(enemy_errors[0] if not enemy_errors.is_empty() else "Blueprint validation failed.")
				]
			}
	var resolved_arena_id := arena_id if not arena_id.is_empty() else get_default_arena_id()
	var sortie_arena: Dictionary = arena_for_records(get_arena(resolved_arena_id), [player_record, enemy_record])
	var spawn_layout := extract_test_sortie_spawn_layout(sortie_arena)
	if (spawn_layout.get("blue", []) as Array).is_empty() or (spawn_layout.get("red", []) as Array).is_empty():
		return {"ok": false, "error": "Arena '%s' has no Test Sortie spawn layout." % resolved_arena_id}
	remember_design(player_design_id)
	remember_test_matchup(player_design_id, resolved_enemy_id, resolved_arena_id)
	return {
		"ok": true,
		"mode_size": 1,
		"arena_id": resolved_arena_id,
		"arena": sortie_arena,
		"spawn_layout": spawn_layout,
		"player_fleet_id": "",
		"player_fleet_name": str(player_record.get("name", "Player Design")),
		"enemy_fleet_id": "",
		"enemy_fleet_name": str(enemy_record.get("name", "Stock Enemy")),
		"player_slots": [player_record.duplicate(true)],
		"enemy_slots": [enemy_record.duplicate(true)],
		"player_summary": {},
		"enemy_summary": {},
		"player_design_id": player_design_id,
		"enemy_design_id": resolved_enemy_id,
		"test_sortie": true,
		"enemy_passive": dummy_enemy,
		"return_target": "test_sortie"
	}

func save_designs() -> bool:
	var records: Array = []
	for record in user_designs:
		var copy := record.duplicate(true)
		copy["is_stock"] = false
		records.append(copy)
	var stock_favorites: Array[String] = []
	for raw_id in _stock_favorites.keys():
		if bool(_stock_favorites[raw_id]):
			stock_favorites.append(str(raw_id))
	stock_favorites.sort()
	var payload := {
		"version": DESIGN_SCHEMA_VERSION,
		"next_design_number": _next_design_number,
		"stock_favorites": stock_favorites,
		"designs": records
	}
	return _write_json(designs_path, payload)

func save_fleets() -> bool:
	var records: Array = []
	for fleet in user_fleets:
		var copy := fleet.duplicate(true)
		copy["is_stock"] = false
		records.append(copy)
	var stock_favorites: Array[String] = []
	for raw_id in _stock_fleet_favorites.keys():
		if bool(_stock_fleet_favorites[raw_id]):
			stock_favorites.append(str(raw_id))
	stock_favorites.sort()
	var payload := {
		"version": FLEET_SCHEMA_VERSION,
		"next_fleet_number": _next_fleet_number,
		"stock_favorites": stock_favorites,
		"fleets": records
	}
	return _write_json(fleets_path, payload)

func save_session() -> bool:
	return _write_json(session_path, {
		"last_design_id": _last_design_id,
		"last_fleet_id": _last_fleet_id,
		"last_enemy_fleet_id": _last_enemy_fleet_id,
		"last_test_matchup": _last_test_matchup.duplicate(true),
		"ui_sound_enabled": _ui_sound_enabled,
		"ui_sound_volume_db": _ui_sound_volume_db,
		"command_card": _command_card_state.duplicate(true),
		"shipyard_view": _shipyard_view_prefs.duplicate(true)
	})

func get_shipyard_view_prefs() -> Dictionary:
	return _normalize_shipyard_view_prefs(_shipyard_view_prefs)

func set_shipyard_view_prefs(prefs: Dictionary, persist: bool = true) -> void:
	_shipyard_view_prefs = _normalize_shipyard_view_prefs(prefs)
	if persist:
		save_session()

func set_shipyard_explode_enabled(enabled: bool, persist: bool = true) -> void:
	_shipyard_view_prefs = _normalize_shipyard_view_prefs(_shipyard_view_prefs)
	_shipyard_view_prefs["explode_enabled"] = enabled
	_shipyard_view_prefs["explode_enabled_user_set"] = true
	if persist:
		save_session()

func set_shipyard_explode(amount: float, persist: bool = true) -> void:
	_shipyard_view_prefs = _normalize_shipyard_view_prefs(_shipyard_view_prefs)
	_shipyard_view_prefs["explode"] = clampf(amount, 0.0, 2.0)
	_shipyard_view_prefs["explode_user_set"] = true
	if persist:
		save_session()

func _normalize_shipyard_view_prefs(raw: Dictionary) -> Dictionary:
	# Normalize against the live shipbuilding config so the persisted audit-rule
	# filter set follows the data-driven marker table instead of a stale copy.
	return WorkspaceStateScript.normalize_workspace(raw, Catalog.shipbuilding)

func get_workspace_prefs() -> Dictionary:
	return _normalize_shipyard_view_prefs(_shipyard_view_prefs)

func set_workspace_prefs(prefs: Dictionary, persist: bool = true) -> void:
	_shipyard_view_prefs = _normalize_shipyard_view_prefs(prefs)
	if persist:
		save_session()

func update_workspace_prefs(patch: Dictionary, persist: bool = true) -> Dictionary:
	var merged := _normalize_shipyard_view_prefs(_shipyard_view_prefs)
	for raw_key in patch.keys():
		var key := str(raw_key)
		if key == "layers" and patch[key] is Dictionary:
			var layers: Dictionary = (merged.get("layers", {}) as Dictionary).duplicate(true)
			var patch_layers: Dictionary = patch[key]
			for layer_key in patch_layers.keys():
				layers[str(layer_key)] = patch_layers[layer_key]
			merged["layers"] = layers
		elif key == "panel_collapsed" and patch[key] is Dictionary:
			var panels: Dictionary = (merged.get("panel_collapsed", {}) as Dictionary).duplicate(true)
			var patch_panels: Dictionary = patch[key]
			for panel_key in patch_panels.keys():
				panels[str(panel_key)] = patch_panels[panel_key]
			merged["panel_collapsed"] = panels
		else:
			merged[key] = patch[key]
	_shipyard_view_prefs = _normalize_shipyard_view_prefs(merged)
	if persist:
		save_session()
	return _shipyard_view_prefs.duplicate(true)

func get_command_card_state() -> Dictionary:
	return _command_card_state.duplicate(true)

func set_command_card_state(state: Dictionary, persist: bool = true) -> void:
	_command_card_state = _normalize_command_card_state(state)
	if persist:
		save_session()

func _normalize_command_card_state(raw_state: Dictionary) -> Dictionary:
	if raw_state.is_empty():
		return {}
	var result: Dictionary = {}
	var raw_position = raw_state.get("position", null)
	if raw_position is Array and (raw_position as Array).size() == 2:
		result["position"] = [float(raw_position[0]), float(raw_position[1])]
	var raw_size = raw_state.get("size", null)
	if raw_size is Array and (raw_size as Array).size() == 2:
		result["size"] = [maxf(float(raw_size[0]), 1.0), maxf(float(raw_size[1]), 1.0)]
	result["collapsed"] = bool(raw_state.get("collapsed", false))
	result["visible"] = bool(raw_state.get("visible", true))
	result["anchored"] = bool(raw_state.get("anchored", false))
	return result

func remember_design(design_id: String) -> void:
	if design_id.is_empty() or not has_design(design_id):
		return
	if _last_design_id != design_id:
		_last_design_id = design_id
		save_session()

func remember_fleet(fleet_id: String) -> void:
	if fleet_id.is_empty() or not has_fleet(fleet_id):
		return
	if _last_fleet_id != fleet_id:
		_last_fleet_id = fleet_id
		save_session()

func remember_enemy_fleet(fleet_id: String) -> void:
	if fleet_id.is_empty() or not has_fleet(fleet_id):
		return
	if _last_enemy_fleet_id != fleet_id:
		_last_enemy_fleet_id = fleet_id
		save_session()

func remember_test_matchup(player_design_id: String, enemy_design_id: String, arena_id: String = "") -> void:
	var normalized := _normalize_test_matchup({
		"player_design_id": player_design_id,
		"enemy_design_id": enemy_design_id,
		"arena_id": arena_id if not arena_id.is_empty() else get_default_arena_id()
	})
	if normalized == _last_test_matchup:
		return
	_last_test_matchup = normalized
	save_session()

func get_last_test_matchup() -> Dictionary:
	return _last_test_matchup.duplicate(true)

func _normalize_test_matchup(raw: Dictionary) -> Dictionary:
	var player_id := str(raw.get("player_design_id", ""))
	var enemy_id := str(raw.get("enemy_design_id", ""))
	var arena_id := str(raw.get("arena_id", ""))
	if player_id.is_empty() and enemy_id.is_empty() and arena_id.is_empty():
		return {}
	return {
		"player_design_id": player_id,
		"enemy_design_id": enemy_id,
		"arena_id": arena_id if not arena_id.is_empty() else get_default_arena_id()
	}

func get_ui_sound_enabled() -> bool:
	return _ui_sound_enabled

func set_ui_sound_enabled(enabled: bool) -> void:
	if _ui_sound_enabled == enabled:
		return
	_ui_sound_enabled = enabled
	save_session()

func get_ui_sound_volume_db() -> float:
	return _ui_sound_volume_db

func set_ui_sound_volume_db(value: float) -> void:
	var clamped := clampf(value, -40.0, 0.0)
	if is_equal_approx(_ui_sound_volume_db, clamped):
		return
	_ui_sound_volume_db = clamped
	save_session()

func get_last_design_id() -> String:
	return _last_design_id if has_design(_last_design_id) else ""

func get_last_fleet_id() -> String:
	return _last_fleet_id if has_fleet(_last_fleet_id) else ""

func get_last_enemy_fleet_id() -> String:
	return _last_enemy_fleet_id if has_fleet(_last_enemy_fleet_id) else ""

func _find_user_design_index(design_id: String) -> int:
	for index in range(user_designs.size()):
		if str(user_designs[index].get("id", "")) == design_id:
			return index
	return -1

func _find_user_design_ref(design_id: String) -> Dictionary:
	var index := _find_user_design_index(design_id)
	return user_designs[index] if index >= 0 else {}

func _find_user_fleet_index(fleet_id: String) -> int:
	for index in range(user_fleets.size()):
		if str(user_fleets[index].get("id", "")) == fleet_id:
			return index
	return -1

func _find_user_fleet_ref(fleet_id: String) -> Dictionary:
	var index := _find_user_fleet_index(fleet_id)
	return user_fleets[index] if index >= 0 else {}

func _write_json(path: String, payload: Dictionary) -> bool:
	_ensure_parent_dir(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		last_error = "Could not write %s (error %d)." % [path, FileAccess.get_open_error()]
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return true

func _ensure_parent_dir(path: String) -> void:
	if path.begins_with("user://") or path.begins_with("res://"):
		var absolute := ProjectSettings.globalize_path(path)
		var parent := absolute.get_base_dir()
		if not parent.is_empty() and not DirAccess.dir_exists_absolute(parent):
			DirAccess.make_dir_recursive_absolute(parent)
