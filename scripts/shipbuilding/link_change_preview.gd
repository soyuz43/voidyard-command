class_name LinkChangePreview
extends RefCounted

## Pure link-change preview for module relocation. Disposition (kept /
## reroute-eligible / dropped) derives cheaply from port definitions and
## existing link records. Full route evaluation runs on a trial copy and is
## cached by ShipyardEditor per revision + snap signature.

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")

const EPSILON := 0.000001

const DISPOSITION_REROUTED := "rerouted"
const DISPOSITION_REMOVED := "removed"
const DISPOSITION_DROPPED := "dropped"
const DISPOSITION_KEPT := "kept"
const DISPOSITION_REROUTE_ELIGIBLE := "reroute_eligible"

static func apply_relocation_parameters(module: Dictionary, parameters: Dictionary) -> void:
	var host_type := str(parameters.get("host_type", "node"))
	var host_id := str(parameters.get("host_id", parameters.get("node_id", "")))
	module["host_type"] = host_type
	module["host_id"] = host_id
	module["node"] = str(parameters.get("node_id", host_id if host_type == "node" else ""))
	module["host_port"] = str(parameters.get("host_port", ""))
	module["port"] = str(parameters.get("port_id", ""))
	module["port_ordinal"] = int(parameters.get("port_ordinal", 0))
	var normal_array = parameters.get("normal_array", [])
	if normal_array is Array and not (normal_array as Array).is_empty():
		module["normal"] = (normal_array as Array).duplicate()
	else:
		var normal_value = parameters.get("normal", Vector3.RIGHT)
		if normal_value is Vector3:
			module["normal"] = SkeletonGraphScript.vector_to_array(normal_value)

## Cheap disposition derived only from existing link records and module port
## definitions. No structure grid, A* search, compile, or audit runs here.
static func cheap_disposition(source, module_id: String, components: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var result := {
		"kept": [],
		"dropped": [],
		"reroute_eligible": [],
		"links": [],
		"counts": {"kept": 0, "dropped": 0, "reroute_eligible": 0}
	}
	if module_id.is_empty():
		return result
	var source_dict := InteriorWorkOrdersScript.source_to_dict(source)
	if source_dict.is_empty():
		return result
	var component_map := components if not components.is_empty() else {}
	var data := MaterialLibraryScript.load_config(config)
	var resource_types: Dictionary = data.get("resource_types", {}) if data.get("resource_types", {}) is Dictionary else {}
	var modules_by_id: Dictionary = {}
	for raw_module in source_dict.get("modules", []):
		if raw_module is Dictionary:
			modules_by_id[str((raw_module as Dictionary).get("id", ""))] = raw_module
	var kept: Array[String] = []
	var dropped: Array[String] = []
	var reroute: Array[String] = []
	for raw_link in source_dict.get("links", []):
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if link_id.is_empty():
			continue
		var touching := str(link.get("from_part", "")) == module_id or str(link.get("to_part", "")) == module_id
		var disposition := DISPOSITION_KEPT
		if touching:
			disposition = DISPOSITION_DROPPED
			if not bool(link.get("manual", false)):
				var resource_type := _link_resource_type(link, modules_by_id, component_map, resource_types)
				var consumer := _link_consumer(link, modules_by_id, component_map, resource_types)
				if not resource_type.is_empty() and not consumer.is_empty() and _has_supplier(modules_by_id, component_map, resource_types, str(consumer.get("module_id", "")), str(consumer.get("port_type", "")), resource_type, data):
					disposition = DISPOSITION_REROUTE_ELIGIBLE
		match disposition:
			DISPOSITION_KEPT:
				kept.append(link_id)
			DISPOSITION_REROUTE_ELIGIBLE:
				reroute.append(link_id)
			_:
				dropped.append(link_id)
		(result["links"] as Array).append({
			"id": link_id,
			"disposition": disposition,
			"touching_module": touching
		})
	kept.sort()
	dropped.sort()
	reroute.sort()
	result["kept"] = kept
	result["dropped"] = dropped
	result["reroute_eligible"] = reroute
	result["counts"] = {
		"kept": kept.size(),
		"dropped": dropped.size(),
		"reroute_eligible": reroute.size()
	}
	return result

## Full route evaluation on a trial copy. Never mutates the source. Returns
## kept / rerouted / removed link entries with per-link and total mass/cost
## deltas plus the routed after_source for compile/audit preview.
static func evaluate_relocation(
		source,
		module_id: String,
		parameters: Dictionary,
		components: Dictionary = {},
		config: Dictionary = {}
	) -> Dictionary:
	var empty_result := {
		"ok": false,
		"module_id": module_id,
		"links": [],
		"rerouted": [],
		"removed": [],
		"dropped": [],
		"kept": [],
		"counts": {"rerouted": 0, "removed": 0, "dropped": 0, "kept": 0},
		"link_mass_before": 0.0,
		"link_mass_after": 0.0,
		"link_mass_delta": 0.0,
		"link_cost_before": 0.0,
		"link_cost_after": 0.0,
		"link_cost_delta": 0.0,
		"summary": "0 rerouted · 0 dropped · +0.0 t",
		"after_source": {}
	}
	if module_id.is_empty():
		return empty_result
	var old_source := InteriorWorkOrdersScript.source_to_dict(source)
	if old_source.is_empty():
		return empty_result
	var data := MaterialLibraryScript.load_config(config)
	var component_map := components if not components.is_empty() else {}
	var resource_types: Dictionary = data.get("resource_types", {}) if data.get("resource_types", {}) is Dictionary else {}
	var trial: Dictionary = old_source.duplicate(true)
	var module_found := false
	var modules: Array = trial.get("modules", [])
	for index in range(modules.size()):
		if not (modules[index] is Dictionary):
			continue
		var module: Dictionary = modules[index]
		if str(module.get("id", "")) != module_id:
			continue
		apply_relocation_parameters(module, parameters)
		modules[index] = module
		module_found = true
		break
	if not module_found:
		return empty_result
	trial["modules"] = modules
	var old_modules_by_id: Dictionary = _module_map(old_source)
	var old_links: Array = []
	var trial_kept_links: Array = []
	for raw_link in old_source.get("links", []):
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		old_links.append(link.duplicate(true))
		if str(link.get("from_part", "")) == module_id or str(link.get("to_part", "")) == module_id:
			continue
		trial_kept_links.append(link.duplicate(true))
	trial["links"] = trial_kept_links
	var created_links: Array = ResourceNetworkScript.auto_route_missing(trial, component_map, config)
	var created_ids: Dictionary = {}
	for raw_created in created_links:
		if raw_created is Dictionary:
			created_ids[str((raw_created as Dictionary).get("id", ""))] = true
	var new_links: Array = []
	for raw_link in trial.get("links", []):
		if raw_link is Dictionary:
			new_links.append(raw_link)
	var new_by_id: Dictionary = {}
	for raw_link in new_links:
		new_by_id[str((raw_link as Dictionary).get("id", ""))] = raw_link
	var old_by_id: Dictionary = {}
	for raw_link in old_links:
		old_by_id[str((raw_link as Dictionary).get("id", ""))] = raw_link
	var mass_per_metre := float(data.get("routing", {}).get("conduit_mass_per_metre", 0.0))
	var cost_per_metre := float(data.get("routing", {}).get("conduit_cost_per_metre", 0.0))
	var old_mass_total := _links_mass(old_links, mass_per_metre)
	var old_cost_total := _links_cost(old_links, cost_per_metre)
	var new_mass_total := _links_mass(new_links, mass_per_metre)
	var new_cost_total := _links_cost(new_links, cost_per_metre)

	# Index newly created links by consumer endpoint so old links that were
	# dropped from the moved module can be matched to their rerouted route.
	var new_by_consumer: Dictionary = {}
	var new_by_id_consumed: Dictionary = {}
	var trial_modules_by_id: Dictionary = _module_map(trial)
	for raw_link in new_links:
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if not created_ids.has(link_id):
			continue
		var consumer := _link_consumer(link, trial_modules_by_id, component_map, resource_types)
		if consumer.is_empty():
			continue
		var consumer_key := _consumer_key(link, consumer)
		if not new_by_consumer.has(consumer_key):
			new_by_consumer[consumer_key] = []
		(new_by_consumer[consumer_key] as Array).append(link_id)

	var rerouted_entries: Array[Dictionary] = []
	var removed_entries: Array[Dictionary] = []
	var kept_entries: Array[Dictionary] = []
	var consumed_new: Dictionary = {}
	for raw_link in old_links:
		var old_link: Dictionary = raw_link
		var old_id := str(old_link.get("id", ""))
		var touching := str(old_link.get("from_part", "")) == module_id or str(old_link.get("to_part", "")) == module_id
		if not touching and new_by_id.has(old_id) and not created_ids.has(old_id):
			kept_entries.append(_entry_for_kept(old_link, mass_per_metre, cost_per_metre))
			continue
		if touching and not bool(old_link.get("manual", false)):
			var consumer := _link_consumer(old_link, old_modules_by_id, component_map, resource_types)
			var key := _consumer_key(old_link, consumer) if not consumer.is_empty() else ""
			var match_id := ""
			if not key.is_empty():
				for candidate_id in new_by_consumer.get(key, []):
					if not consumed_new.has(str(candidate_id)):
						match_id = str(candidate_id)
						break
			if not match_id.is_empty():
				consumed_new[match_id] = true
				var new_link: Dictionary = new_by_id.get(match_id, {})
				rerouted_entries.append(_entry_for_pair(old_link, new_link, mass_per_metre, cost_per_metre))
				continue
		removed_entries.append(_entry_for_removed(old_link, mass_per_metre, cost_per_metre))

	for raw_link in new_links:
		var new_link: Dictionary = raw_link
		var new_id := str(new_link.get("id", ""))
		if not created_ids.has(new_id) or consumed_new.has(new_id):
			continue
		rerouted_entries.append(_entry_for_pair({}, new_link, mass_per_metre, cost_per_metre))

	_sort_entries(rerouted_entries)
	_sort_entries(removed_entries)
	_sort_entries(kept_entries)
	var entries: Array[Dictionary] = []
	entries.append_array(rerouted_entries)
	entries.append_array(removed_entries)
	entries.append_array(kept_entries)
	var link_mass_delta := new_mass_total - old_mass_total
	var link_cost_delta := new_cost_total - old_cost_total
	var summary := "%d rerouted · %d dropped · %+.1f t" % [
		rerouted_entries.size(), removed_entries.size(), link_mass_delta]
	return {
		"ok": true,
		"module_id": module_id,
		"links": entries,
		"rerouted": rerouted_entries,
		"removed": removed_entries,
		"dropped": removed_entries,
		"kept": kept_entries,
		"counts": {
			"rerouted": rerouted_entries.size(),
			"removed": removed_entries.size(),
			"dropped": removed_entries.size(),
			"kept": kept_entries.size()
		},
		"link_mass_before": old_mass_total,
		"link_mass_after": new_mass_total,
		"link_mass_delta": link_mass_delta,
		"link_cost_before": old_cost_total,
		"link_cost_after": new_cost_total,
		"link_cost_delta": link_cost_delta,
		"summary": summary,
		"after_source": trial
	}

static func link_dispositions(source, module_id: String, components: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	return cheap_disposition(source, module_id, components, config)

static func preview_relocation(
		source,
		module_id: String,
		parameters: Dictionary,
		components: Dictionary = {},
		config: Dictionary = {}
	) -> Dictionary:
	return evaluate_relocation(source, module_id, parameters, components, config)

static func _module_map(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for raw_module in source.get("modules", []):
		if raw_module is Dictionary:
			result[str((raw_module as Dictionary).get("id", ""))] = raw_module
	return result

static func _entry_for_kept(link: Dictionary, mass_per_metre: float, cost_per_metre: float) -> Dictionary:
	var link_id := str(link.get("id", ""))
	return {
		"id": link_id,
		"old_link_id": link_id,
		"new_link_id": link_id,
		"disposition": DISPOSITION_KEPT,
		"status": DISPOSITION_KEPT,
		"resource_type": str(link.get("resource_type", "")),
		"from_part": str(link.get("from_part", "")),
		"from_port": str(link.get("from_port", "")),
		"to_part": str(link.get("to_part", "")),
		"to_port": str(link.get("to_port", "")),
		"mass_delta": 0.0,
		"cost_delta": 0.0,
		"display_text": "KEPT %s | +0.0 t | +0 cr" % link_id
	}

static func _entry_for_removed(link: Dictionary, mass_per_metre: float, cost_per_metre: float) -> Dictionary:
	var link_id := str(link.get("id", ""))
	var length := _path_length(link.get("path", []))
	return {
		"id": link_id,
		"old_link_id": link_id,
		"new_link_id": "",
		"disposition": DISPOSITION_REMOVED,
		"status": DISPOSITION_DROPPED,
		"resource_type": str(link.get("resource_type", "")),
		"from_part": str(link.get("from_part", "")),
		"from_port": str(link.get("from_port", "")),
		"to_part": str(link.get("to_part", "")),
		"to_port": str(link.get("to_port", "")),
		"mass_delta": -length * mass_per_metre,
		"cost_delta": -length * cost_per_metre,
		"display_text": "REMOVED %s" % link_id
	}

static func _entry_for_pair(old_link: Dictionary, new_link: Dictionary, mass_per_metre: float, cost_per_metre: float) -> Dictionary:
	var old_id := str(old_link.get("id", ""))
	var new_id := str(new_link.get("id", ""))
	var old_length := _path_length(old_link.get("path", [])) if not old_link.is_empty() else 0.0
	var new_length := _path_length(new_link.get("path", [])) if not new_link.is_empty() else 0.0
	var mass_delta := (new_length - old_length) * mass_per_metre
	var cost_delta := (new_length - old_length) * cost_per_metre
	var label := "REROUTED %s → %s" % [old_id, new_id] if not old_id.is_empty() else "ADDED %s" % new_id
	return {
		"id": old_id if not old_id.is_empty() else new_id,
		"old_link_id": old_id,
		"new_link_id": new_id,
		"disposition": DISPOSITION_REROUTED,
		"status": DISPOSITION_REROUTED,
		"resource_type": str(new_link.get("resource_type", old_link.get("resource_type", ""))),
		"from_part": str(new_link.get("from_part", old_link.get("from_part", ""))),
		"from_port": str(new_link.get("from_port", old_link.get("from_port", ""))),
		"to_part": str(new_link.get("to_part", old_link.get("to_part", ""))),
		"to_port": str(new_link.get("to_port", old_link.get("to_port", ""))),
		"mass_delta": mass_delta,
		"cost_delta": cost_delta,
		"display_text": "%s | %+.1f t | %+d cr" % [label, mass_delta, roundi(cost_delta)]
	}

static func _sort_entries(entries: Array[Dictionary]) -> void:
	entries.sort_custom(func(first, second):
		var first_id := str(first.get("id", ""))
		var second_id := str(second.get("id", ""))
		if first_id != second_id:
			return first_id < second_id
		return str(first.get("new_link_id", "")) < str(second.get("new_link_id", ""))
	)

static func _link_resource_type(link: Dictionary, modules_by_id: Dictionary, components: Dictionary, resource_types: Dictionary) -> String:
	var resource_type := str(link.get("resource_type", ""))
	if not resource_type.is_empty():
		return resource_type
	var from_type := _port_type(str(link.get("from_part", "")), str(link.get("from_port", "")), modules_by_id, components)
	var to_type := _port_type(str(link.get("to_part", "")), str(link.get("to_port", "")), modules_by_id, components)
	var resolved := str(resource_types.get(from_type, resource_types.get(to_type, "")))
	return resolved

static func _link_consumer(link: Dictionary, modules_by_id: Dictionary, components: Dictionary, resource_types: Dictionary) -> Dictionary:
	for pair in [["from", "from_part", "from_port"], ["to", "to_part", "to_port"]]:
		var module_id := str(link.get(pair[1], ""))
		var port_id := str(link.get(pair[2], ""))
		var port_type := _port_type(module_id, port_id, modules_by_id, components)
		if port_type.is_empty() or not port_type.ends_with("_in"):
			continue
		var resource_type := str(resource_types.get(port_type, ""))
		if resource_type.is_empty():
			continue
		return {
			"module_id": module_id,
			"port_id": port_id,
			"port_type": port_type,
			"resource_type": resource_type
		}
	return {}

static func _consumer_key(link: Dictionary, consumer: Dictionary) -> String:
	if consumer.is_empty():
		return ""
	var resource_type := str(link.get("resource_type", consumer.get("resource_type", "")))
	return "%s|%s|%s" % [resource_type, str(consumer.get("module_id", "")), str(consumer.get("port_id", ""))]

static func _has_supplier(
		modules_by_id: Dictionary,
		components: Dictionary,
		resource_types: Dictionary,
		consumer_module_id: String,
		consumer_port_type: String,
		resource_type: String,
		data: Dictionary
	) -> bool:
	var compatibility: Dictionary = data.get("port_compatibility", {}) if data.get("port_compatibility", {}) is Dictionary else {}
	for raw_module_id in modules_by_id.keys():
		var module_id := str(raw_module_id)
		if module_id == consumer_module_id:
			continue
		var module: Dictionary = modules_by_id[raw_module_id]
		var component_id := str(module.get("type", ""))
		var component = components.get(component_id, {})
		if not (component is Dictionary):
			continue
		for raw_port in (component as Dictionary).get("ports", []):
			if not (raw_port is Dictionary):
				continue
			var port: Dictionary = raw_port
			var port_type := str(port.get("type", ""))
			if str(resource_types.get(port_type, "")) != resource_type:
				continue
			if not port_type.ends_with("_out"):
				continue
			if not compatibility.is_empty() and compatibility.has(port_type):
				var compatible = compatibility.get(port_type, [])
				if compatible is Array and not (compatible as Array).is_empty() and not (compatible as Array).has(consumer_port_type):
					continue
			return true
	return false

static func _port_type(module_id: String, port_id: String, modules_by_id: Dictionary, components: Dictionary) -> String:
	if module_id.is_empty() or port_id.is_empty():
		return ""
	var module = modules_by_id.get(module_id, {})
	if not (module is Dictionary):
		return ""
	var component_id := str((module as Dictionary).get("type", ""))
	var component = components.get(component_id, {})
	if not (component is Dictionary):
		return ""
	for raw_port in (component as Dictionary).get("ports", []):
		if raw_port is Dictionary and str((raw_port as Dictionary).get("id", "")) == port_id:
			return str((raw_port as Dictionary).get("type", ""))
	return ""

static func _path_length(raw_path) -> float:
	var length := 0.0
	if not (raw_path is Array):
		return 0.0
	var points: Array = raw_path
	for index in range(points.size() - 1):
		var first := SkeletonGraphScript.array_to_vector(points[index])
		var second := SkeletonGraphScript.array_to_vector(points[index + 1])
		length += first.distance_to(second)
	return length

static func _links_mass(links: Array, mass_per_metre: float) -> float:
	var total := 0.0
	for raw_link in links:
		if raw_link is Dictionary:
			total += _path_length((raw_link as Dictionary).get("path", [])) * mass_per_metre
	return total

static func _links_cost(links: Array, cost_per_metre: float) -> float:
	var total := 0.0
	for raw_link in links:
		if raw_link is Dictionary:
			total += _path_length((raw_link as Dictionary).get("path", [])) * cost_per_metre
	return total
