class_name BulkReroutePreview
extends RefCounted

## Pure pre-apply summary for REROUTE AUTO CONDUITS. Computes every reroute on
## ONE trial copy of the blueprint (never mutates the source), using the same
## ResourceNetwork.route_between_ports path as Apply, and derives mass/cost
## deltas from the compiled trial copy. Apply commits the exact trial links as
## one undoable composite command.

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")

const EPSILON := 0.000001

static func _path_points(raw_path) -> Array:
	var result: Array = []
	if raw_path is Array:
		for raw_point in raw_path:
			var vec = InteriorWorkOrdersScript.normalize_path([raw_point])
			if not vec.is_empty():
				result.append(vec[0])
	return result

static func _paths_equal(first, second) -> bool:
	if not (first is Array) or not (second is Array):
		return false
	var a := _path_points(first)
	var b := _path_points(second)
	if a.size() != b.size():
		return false
	for index in range(a.size()):
		if (a[index] as Array).size() != 3 or (b[index] as Array).size() != 3:
			return false
		for axis in range(3):
			if absf(float(a[index][axis]) - float(b[index][axis])) > 0.0001:
				return false
	return true

static func build(source, components: Dictionary = {}, config: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var source_dict := InteriorWorkOrdersScript.source_to_dict(source)
	var empty := {
		"ok": false,
		"rerouted": 0,
		"changed": 0,
		"fallback": 0,
		"failed": 0,
		"still_cross_modules": 0,
		"mass_delta": 0.0,
		"cost_delta": 0.0,
		"summary": "0 links re-routed · 0 still cross modules · mass +0.0 t · cost +0 cr",
		"affected_links": [],
		"trial_source": {},
		"base_fingerprint": "",
		"findings_after": {},
		"stats_before": {},
		"stats_after": {}
	}
	if source_dict.is_empty():
		return empty
	var data := MaterialLibraryScript.load_config(config)
	var component_map := components if not components.is_empty() else {}
	var trial_source: Dictionary = source_dict.duplicate(true)
	var affected: Array[Dictionary] = []
	var rerouted := 0
	var changed := 0
	var fallback := 0
	var failed := 0
	var trial_links: Array = trial_source.get("links", [])
	for index in range(trial_links.size()):
		if not (trial_links[index] is Dictionary):
			continue
		var link: Dictionary = trial_links[index]
		if bool(link.get("manual", false)):
			continue
		var before_path = link.get("path", [])
		var before_normalized := InteriorWorkOrdersScript.normalize_path(before_path)
		var route := ResourceNetworkScript.route_between_ports(
			trial_source,
			str(link.get("from_part", "")),
			str(link.get("from_port", "")),
			str(link.get("to_part", "")),
			str(link.get("to_port", "")),
			component_map,
			data
		)
		var entry := {
			"id": str(link.get("id", "")),
			"from_part": str(link.get("from_part", "")),
			"to_part": str(link.get("to_part", "")),
			"resource": str(link.get("resource_type", "")),
			"before_path": before_normalized.duplicate(true),
			"after_path": before_normalized.duplicate(true),
			"rerouted": false,
			"changed": false,
			"fallback": false,
			"failed": false
		}
		if not bool(route.get("ok", false)):
			failed += 1
			entry["failed"] = true
			affected.append(entry)
			continue
		var after_normalized: Array = InteriorWorkOrdersScript.normalize_path(route.get("path", []))
		link["path"] = after_normalized.duplicate(true)
		trial_links[index] = link
		rerouted += 1
		var path_changed := not _paths_equal(before_normalized, after_normalized)
		if path_changed:
			changed += 1
		var has_fallback := bool(route.get("fallback_through_module", false))
		if has_fallback:
			fallback += 1
		entry["after_path"] = after_normalized.duplicate(true)
		entry["rerouted"] = true
		entry["changed"] = path_changed
		entry["fallback"] = has_fallback
		entry["failed"] = false
		affected.append(entry)
	trial_source["links"] = trial_links
	var report_after: Dictionary = InteriorAuditScript.analyze(trial_source, component_map, data)
	var cross_links: Dictionary = {}
	for raw_finding in report_after.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE:
			var object_id := str((raw_finding as Dictionary).get("object_id", ""))
			if not object_id.is_empty():
				cross_links[object_id] = true
	var still_cross := cross_links.size()
	var compile_options := {
		"config": data,
		"components": component_map,
		"combat_config": options.get("combat_config", {}),
		"hulls": options.get("hulls", {})
	}
	var compiled_before := BlueprintCompilerScript.compile(source_dict, compile_options)
	var compiled_after := BlueprintCompilerScript.compile(trial_source, compile_options)
	var stats_before: Dictionary = compiled_before.get("stats", {}) if compiled_before.get("stats", {}) is Dictionary else {}
	var stats_after: Dictionary = compiled_after.get("stats", {}) if compiled_after.get("stats", {}) is Dictionary else {}
	var mass_delta := float(stats_after.get("mass", 0.0)) - float(stats_before.get("mass", 0.0))
	var cost_delta := float(stats_after.get("cost", 0.0)) - float(stats_before.get("cost", 0.0))
	var summary := "%d link%s re-routed · %d still cross modules · mass %s t · cost %s cr" % [
		rerouted,
		"" if rerouted == 1 else "s",
		still_cross,
		_signed_float(mass_delta),
		_signed_int(cost_delta)
	]
	var base_document: Dictionary = compiled_before.get("document", {}) if compiled_before.get("document", {}) is Dictionary else {}
	return {
		"ok": rerouted > 0 or (rerouted == 0 and failed == 0),
		"rerouted": rerouted,
		"changed": changed,
		"fallback": fallback,
		"failed": failed,
		"still_cross_modules": still_cross,
		"mass_delta": mass_delta,
		"cost_delta": cost_delta,
		"summary": summary,
		"affected_links": affected,
		"trial_source": trial_source,
		"base_fingerprint": JSON.stringify(base_document).sha256_text() if not base_document.is_empty() else "",
		"findings_after": report_after,
		"stats_before": stats_before,
		"stats_after": stats_after
	}

static func _signed_float(value: float) -> String:
	if value >= 0.0:
		return "+%.3f" % value
	return "%.3f" % value

static func _signed_int(value: float) -> String:
	var rounded := int(roundf(value))
	if rounded >= 0:
		return "+%d" % rounded
	return "%d" % rounded

static func format_affected_lines(preview: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for raw_entry in preview.get("affected_links", []):
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		var link_id := str(entry.get("id", ""))
		if bool(entry.get("failed", false)):
			lines.append("%s: failed — no route" % link_id)
		elif bool(entry.get("changed", false)):
			lines.append("%s: re-routed%s" % [link_id, " (module fallback)" if bool(entry.get("fallback", false)) else ""])
		elif bool(entry.get("rerouted", false)):
			lines.append("%s: unchanged route (%s)" % [link_id, str(entry.get("resource", "resource"))])
	return lines

static func format_modal_message(preview: Dictionary, max_lines: int = 10) -> String:
	var message := "%s\n\n%s" % [
		str(preview.get("summary", "")),
		"Affected links:"
	]
	var lines := format_affected_lines(preview)
	if lines.is_empty():
		message += "\nNo automatic links changed."
	else:
		var shown := 0
		for line in lines:
			if shown >= max_lines:
				message += "\n… %d more" % maxi(lines.size() - shown, 0)
				break
			message += "\n  %s" % line
			shown += 1
	message += "\n\nApply commits all rerouted links as one undoable step. Cancel leaves the blueprint untouched."
	return message
