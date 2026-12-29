class_name InteriorWorkOrders
extends RefCounted

## Pure work-order builder and deterministic action planner for interior audit
## findings. Rule presentation and primary/alternate actions are data-driven
## through data/shipbuilding.json -> interior_audit.work_order_rules.
## Plans are computed on trial copies and never mutate the source blueprint.

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")

const EPSILON := 0.000001

const ACTION_REROUTE_LINK := "reroute_link"
const ACTION_SEPARATE_RACEWAY := "separate_raceway"
const ACTION_RELOCATE_MODULE := "relocate_module"
const ACTION_LOCATE := "locate"
const KNOWN_ACTIONS := [ACTION_REROUTE_LINK, ACTION_SEPARATE_RACEWAY, ACTION_RELOCATE_MODULE, ACTION_LOCATE]

static func rule_table(config: Dictionary = {}) -> Dictionary:
	var block = config.get("interior_audit", {})
	if not (block is Dictionary):
		return {}
	var rules = (block as Dictionary).get("work_order_rules", {})
	return rules if rules is Dictionary else {}

static func normalize_acknowledged_keys(raw) -> Array[String]:
	var result: Array[String] = []
	if not (raw is Array):
		return result
	for item in raw:
		var key := str(item).strip_edges()
		if not key.is_empty() and not result.has(key):
			result.append(key)
	result.sort()
	return result

static func key_for_finding(finding: Dictionary) -> String:
	return "%s:%s" % [str(finding.get("rule", "")), primary_part_token(finding)]

## Deterministic primary part token. Shared-channel findings belong to a pair of
## links, so the token includes both to keep keys unique per finding.
static func primary_part_token(finding: Dictionary) -> String:
	var object_id := str(finding.get("object_id", ""))
	var rule_id := str(finding.get("rule", ""))
	if rule_id == InteriorAuditScript.RULE_POWER_FUEL_CROSSING:
		var related_id := str(finding.get("related_id", ""))
		if not related_id.is_empty():
			return "%s|%s" % [object_id, related_id]
	return object_id

static func active_keys(report_or_findings, config: Dictionary = {}) -> Array[String]:
	var findings: Array = []
	if report_or_findings is Dictionary:
		var raw = (report_or_findings as Dictionary).get("findings", [])
		if raw is Array:
			findings = raw
	elif report_or_findings is Array:
		findings = report_or_findings
	var keys: Array[String] = []
	for raw_finding in findings:
		if not (raw_finding is Dictionary):
			continue
		var key := key_for_finding(raw_finding)
		if not keys.has(key):
			keys.append(key)
	keys.sort()
	return keys

static func build(
		report: Dictionary,
		acknowledged_keys: Array = [],
		config: Dictionary = {},
		components: Dictionary = {}
	) -> Dictionary:
	var rules := rule_table(config)
	var ack_set: Dictionary = {}
	for key in normalize_acknowledged_keys(acknowledged_keys):
		ack_set[key] = true
	var findings: Array = report.get("findings", []) if report.get("findings", []) is Array else []
	var orders: Array[Dictionary] = []
	var open_orders: Array[Dictionary] = []
	var acknowledged_orders: Array[Dictionary] = []
	var unmapped: Array[String] = []
	for raw_finding in findings:
		if not (raw_finding is Dictionary):
			continue
		var finding: Dictionary = raw_finding
		var rule_id := str(finding.get("rule", ""))
		var spec_value = rules.get(rule_id, {})
		var spec: Dictionary = spec_value if spec_value is Dictionary else {}
		if spec.is_empty():
			unmapped.append(rule_id)
		var order := _build_order(finding, spec, rule_id, config)
		order["acknowledged"] = ack_set.has(str(order.get("key", "")))
		orders.append(order)
		if bool(order.get("acknowledged", false)):
			acknowledged_orders.append(order)
		else:
			open_orders.append(order)
	unmapped.sort()
	return {
		"orders": orders,
		"open": open_orders,
		"acknowledged": acknowledged_orders,
		"open_count": open_orders.size(),
		"acknowledged_count": acknowledged_orders.size(),
		"unmapped_rules": unmapped,
		"rule_table_present": not rules.is_empty()
	}

static func build_for_source(
		source,
		acknowledged_keys: Array = [],
		components: Dictionary = {},
		config: Dictionary = {}
	) -> Dictionary:
	var report: Dictionary = InteriorAuditScript.analyze(source, components, config)
	return build(report, acknowledged_keys, config, components)

static func _build_order(finding: Dictionary, spec: Dictionary, rule_id: String, config: Dictionary) -> Dictionary:
	var key := key_for_finding(finding)
	var title := str(spec.get("title", finding.get("title", rule_id.to_upper())))
	var why_template := str(spec.get("why", finding.get("message", "")))
	var why := _render_why(why_template, finding)
	var primary_action := str(spec.get("primary_action", ACTION_LOCATE))
	var actions: Array[String] = []
	if not primary_action.is_empty():
		actions.append(primary_action)
	var alternate = spec.get("alternate_actions", [])
	if alternate is Array:
		for raw_action in alternate:
			var alternate_action := str(raw_action)
			if not alternate_action.is_empty() and not actions.has(alternate_action):
				actions.append(alternate_action)
	var raw_labels = spec.get("action_labels", {})
	var labels: Dictionary = raw_labels if raw_labels is Dictionary else {}
	var action_entries: Array[Dictionary] = []
	for action_id in actions:
		var label := str(labels.get(action_id, action_id.replace("_", " ").to_upper()))
		action_entries.append({
			"id": action_id,
			"label": label,
			"primary": action_id == primary_action
		})
	var raw_position = finding.get("position", Vector3.ZERO)
	return {
		"key": key,
		"rule": rule_id,
		"finding_id": str(finding.get("id", "")),
		"severity": str(finding.get("severity", "warning")),
		"title": title,
		"why": why,
		"object_type": str(finding.get("object_type", "")),
		"object_id": str(finding.get("object_id", "")),
		"related_type": str(finding.get("related_type", "")),
		"related_id": str(finding.get("related_id", "")),
		"position": raw_position if raw_position is Vector3 else Vector3.ZERO,
		"primary_action": primary_action,
		"actions": action_entries,
		"action_labels": labels,
		"acknowledged": false,
		"finding": finding
	}

static func _render_why(template: String, finding: Dictionary) -> String:
	var tokens := {
		"object_id": str(finding.get("object_id", "")),
		"related_id": str(finding.get("related_id", "")),
		"related_name": str(finding.get("related_name", finding.get("related_id", ""))),
		"resource": str(finding.get("resource", "")),
		"shared_cells": str(int(finding.get("shared_cells", 0))),
		"shared_meters": "%.1f" % float(finding.get("shared_meters", 0.0)),
		"block_reason": str(finding.get("block_reason", "")),
		"first_consumer": str(finding.get("first_consumer", "")),
		"second_consumer": str(finding.get("second_consumer", "")),
		"first_link": str(finding.get("first_link", "")),
		"related_link": str(finding.get("related_link", "")),
		"message": str(finding.get("message", ""))
	}
	var text := template
	for raw_token in tokens.keys():
		text = text.replace("{%s}" % str(raw_token), str(tokens[raw_token]))
	return text

## Returns a deterministic read-only plan for the order's primary action:
## {ok, action, guided, reason, link_id, path, fallback_through_module,
##  fallback_shared_channel, after_source}
static func resolve_action_plan(
		order: Dictionary,
		source,
		components: Dictionary = {},
		config: Dictionary = {},
		action_id: String = ""
	) -> Dictionary:
	var action := action_id if not action_id.is_empty() else str(order.get("primary_action", ACTION_LOCATE))
	if action == ACTION_LOCATE:
		return {"ok": true, "action": action, "guided": false, "no_change": true, "reason": ""}
	if action == ACTION_RELOCATE_MODULE:
		var module_id := str(order.get("related_id", "")) if str(order.get("related_type", "")) == "module" else str(order.get("object_id", ""))
		return {"ok": true, "action": action, "guided": true, "no_change": true, "module_id": module_id, "reason": ""}
	var source_dict := source_to_dict(source)
	if source_dict.is_empty():
		return {"ok": false, "action": action, "reason": "Blueprint data is unavailable."}
	match action:
		ACTION_REROUTE_LINK:
			return _plan_reroute_link(order, source_dict, components, config)
		ACTION_SEPARATE_RACEWAY:
			return _plan_separate_raceway(order, source_dict, components, config)
	return {"ok": false, "action": action, "reason": "Unknown work-order action '%s'." % action}

static func _plan_reroute_link(order: Dictionary, source_dict: Dictionary, components: Dictionary, config: Dictionary) -> Dictionary:
	var link_id := str(order.get("object_id", ""))
	var link := _find_link(source_dict, link_id)
	if link.is_empty():
		return {"ok": false, "action": ACTION_REROUTE_LINK, "reason": "Link %s no longer exists." % link_id}
	var route := ResourceNetworkScript.route_between_ports(
		source_dict,
		str(link.get("from_part", "")),
		str(link.get("from_port", "")),
		str(link.get("to_part", "")),
		str(link.get("to_port", "")),
		components,
		config
	)
	if not bool(route.get("ok", false)):
		return {"ok": false, "action": ACTION_REROUTE_LINK, "reason": str(route.get("error", "No structural route connects the endpoint ports."))}
	var rule_id := str(order.get("rule", ""))
	if rule_id == InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE and bool(route.get("fallback_through_module", false)):
		return {"ok": false, "action": ACTION_REROUTE_LINK, "reason": "No module-clear route is available; relocate the module instead."}
	var after_source := source_dict.duplicate(true)
	var after_link := _find_link(after_source, link_id)
	if after_link.is_empty():
		return {"ok": false, "action": ACTION_REROUTE_LINK, "reason": "Link %s could not be copied for preview." % link_id}
	var normalized_path := normalize_path(route.get("path", []))
	after_link["path"] = normalized_path.duplicate(true)
	var after_report: Dictionary = InteriorAuditScript.analyze(after_source, components, config)
	if _finding_still_present(after_report, str(order.get("finding_id", ""))):
		return {"ok": false, "action": ACTION_REROUTE_LINK, "reason": "No module-clear alternate route resolves this finding; relocate the module instead."}
	return {
		"ok": true,
		"action": ACTION_REROUTE_LINK,
		"guided": false,
		"no_change": false,
		"reason": "",
		"link_id": link_id,
		"path": normalized_path,
		"fallback_through_module": bool(route.get("fallback_through_module", false)),
		"fallback_shared_channel": bool(route.get("fallback_shared_channel", false)),
		"after_source": after_source
	}

static func _plan_separate_raceway(order: Dictionary, source_dict: Dictionary, components: Dictionary, config: Dictionary) -> Dictionary:
	var candidate_ids: Array[String] = []
	for raw_id in [str(order.get("object_id", "")), str(order.get("related_id", ""))]:
		if not raw_id.is_empty() and not candidate_ids.has(raw_id):
			candidate_ids.append(raw_id)
	var last_reason := "No alternate raceway is available."
	for link_id in candidate_ids:
		var link := _find_link(source_dict, link_id)
		if link.is_empty():
			last_reason = "Link %s no longer exists." % link_id
			continue
		var route := ResourceNetworkScript.route_between_ports(
			source_dict,
			str(link.get("from_part", "")),
			str(link.get("from_port", "")),
			str(link.get("to_part", "")),
			str(link.get("to_port", "")),
			components,
			config
		)
		if not bool(route.get("ok", false)):
			last_reason = str(route.get("error", "No structural route connects the endpoint ports."))
			continue
		if bool(route.get("fallback_shared_channel", false)):
			last_reason = "No separate raceway is available for %s." % link_id
			continue
		var after_source := source_dict.duplicate(true)
		var after_link := _find_link(after_source, link_id)
		if after_link.is_empty():
			continue
		var normalized_path := normalize_path(route.get("path", []))
		after_link["path"] = normalized_path.duplicate(true)
		var after_report: Dictionary = InteriorAuditScript.analyze(after_source, components, config)
		var finding_id := str(order.get("finding_id", ""))
		if _finding_still_present(after_report, finding_id):
			last_reason = "Re-routing %s still shares a raceway cell." % link_id
			continue
		return {
			"ok": true,
			"action": ACTION_SEPARATE_RACEWAY,
			"guided": false,
			"no_change": false,
			"reason": "",
			"link_id": link_id,
			"path": normalized_path,
			"fallback_through_module": bool(route.get("fallback_through_module", false)),
			"fallback_shared_channel": bool(route.get("fallback_shared_channel", false)),
			"after_source": after_source
		}
	return {"ok": false, "action": ACTION_SEPARATE_RACEWAY, "reason": last_reason}


static func normalize_path(raw_path) -> Array:
	var result: Array = []
	if raw_path is Array:
		for raw_point in raw_path:
			result.append(SkeletonGraphScript.vector_to_array(SkeletonGraphScript.array_to_vector(raw_point)))
	return result

static func _finding_still_present(report: Dictionary, finding_id: String) -> bool:
	if finding_id.is_empty():
		return false
	for raw_finding in report.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("id", "")) == finding_id:
			return true
	return false

static func _find_link(source_dict: Dictionary, link_id: String) -> Dictionary:
	if link_id.is_empty():
		return {}
	for raw_link in source_dict.get("links", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == link_id:
			return raw_link
	return {}

static func source_to_dict(source) -> Dictionary:
	if source == null:
		return {}
	if source is Dictionary:
		return (source as Dictionary).duplicate(true)
	var result: Dictionary = {}
	var keys := ["version", "hull_class", "grid_unit", "volumetric", "hull_template"]
	for key in keys:
		if key in source:
			result[key] = source.get(key)
	for key in ["nodes", "edges", "panels", "modules", "links"]:
		var raw = source.get(key)
		var copied: Array = []
		if raw is Array:
			for item in raw:
				if item is Dictionary:
					copied.append((item as Dictionary).duplicate(true))
		result[key] = copied
	var raw_fatigue = source.get("fatigue")
	result["fatigue"] = (raw_fatigue as Dictionary).duplicate(true) if raw_fatigue is Dictionary else {}
	return result
