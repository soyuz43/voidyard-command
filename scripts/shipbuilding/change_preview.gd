class_name ChangePreview
extends RefCounted

## Pure unified Change Preview model. Consumes a before and after state
## ({stats, audit}) for a given action and returns the sections/rows/gauges
## shown by the single contextual Change Preview card. Section visibility is a
## pure function of the action type.

const LayoutTradeoffScript = preload("res://scripts/shipbuilding/layout_tradeoff.gd")
const EPSILON := 0.000001

const SECTION_PERFORMANCE := "performance"
const SECTION_STRUCTURE := "structure"
const SECTION_INTERIOR := "interior"

const ACTION_DEFAULT := "default"
const SECTION_MAP := {
	"add_node": ["performance", "structure"],
	"add_edge": ["performance", "structure", "interior"],
	"add_panel": ["performance", "structure", "interior"],
	"add_module": ["performance", "structure", "interior"],
	"relocate_module": ["performance", "structure", "interior"],
	"reroute_link": ["performance", "structure", "interior"],
	"separate_raceway": ["performance", "structure", "interior"],
	"locate": []
}

const PERFORMANCE_ROWS := [
	{"key": "mass", "label": "Mass"},
	{"key": "cost", "label": "Cost"},
	{"key": "power_balance", "label": "Power Margin"},
	{"key": "delta_v", "label": "Delta-v"},
	{"key": "weapon_dps", "label": "DPS", "weapon_only": true},
	{"key": "crew_used", "label": "Crew"}
]

const STRUCTURE_ROWS := [
	{"key": "max_stress_ratio", "label": "Max Stress Ratio", "format": "%.2f", "delta_format": "%+.2f"},
	{"key": "overstressed_edges", "label": "Overstressed Edges", "format": "%d", "delta_format": "%+d"},
	{"key": "balance_offset", "label": "Balance Offset", "format": "%.2f m", "delta_format": "%+.2f m"},
	{"key": "torque_magnitude", "label": "Torque", "format": "%.1f", "delta_format": "%+.1f"}
]

static func sections_for_action(action: String) -> Array[String]:
	var result: Array[String] = []
	var normalized := str(action).to_lower()
	var raw = SECTION_MAP.get(normalized, [SECTION_PERFORMANCE])
	if raw is Array:
		for entry in raw:
			result.append(str(entry))
	return result

static func build(before_state: Dictionary, after_state: Dictionary, action: String, options: Dictionary = {}) -> Dictionary:
	var before_stats: Dictionary = before_state.get("stats", {}) if before_state.get("stats", {}) is Dictionary else {}
	var after_stats: Dictionary = after_state.get("stats", {}) if after_state.get("stats", {}) is Dictionary else {}
	var before_audit: Dictionary = before_state.get("audit", {}) if before_state.get("audit", {}) is Dictionary else {}
	var after_audit: Dictionary = after_state.get("audit", {}) if after_state.get("audit", {}) is Dictionary else {}
	var link_changes: Dictionary = options.get("link_changes", {}) if options.get("link_changes", {}) is Dictionary else {}
	var section_ids := sections_for_action(action)
	var sections: Array[Dictionary] = []
	var rows_by_key: Dictionary = {}
	var verdict := "neutral"
	var verdict_text := "No measurable change to clearance or rigidity."
	for section_id in section_ids:
		var section: Dictionary = {}
		match section_id:
			SECTION_PERFORMANCE:
				section = _performance_section(before_stats, after_stats, options)
			SECTION_STRUCTURE:
				section = _structure_section(before_stats, after_stats)
			SECTION_INTERIOR:
				section = _interior_section(before_audit, after_audit, link_changes)
			_:
				continue
		section["id"] = section_id
		for raw_row in section.get("rows", []):
			if raw_row is Dictionary:
				rows_by_key[str((raw_row as Dictionary).get("key", ""))] = raw_row
		if section_id == SECTION_INTERIOR:
			verdict = str(section.get("verdict", "neutral"))
			verdict_text = str(section.get("verdict_text", verdict_text))
		sections.append(section)
	var preview := {
		"ok": true,
		"action": str(action).to_lower(),
		"sections": sections,
		"rows_by_key": rows_by_key,
		"verdict": verdict,
		"verdict_text": verdict_text
	}
	if not link_changes.is_empty():
		var exposed := {
			"links": link_changes.get("links", []),
			"rerouted": link_changes.get("rerouted", []),
			"removed": link_changes.get("removed", []),
			"dropped": link_changes.get("dropped", []),
			"kept": link_changes.get("kept", []),
			"counts": link_changes.get("counts", {}),
			"link_mass_delta": float(link_changes.get("link_mass_delta", 0.0)),
			"link_cost_delta": float(link_changes.get("link_cost_delta", 0.0)),
			"summary": str(link_changes.get("summary", ""))
		}
		preview["link_changes"] = exposed
		preview["links"] = exposed.get("links", [])
		preview["link_summary"] = exposed.get("summary", "")
		preview["compact_summary"] = compact_summary(preview, exposed.get("summary", ""))
	else:
		preview["compact_summary"] = compact_summary(preview)
	return preview

static func _performance_section(before_stats: Dictionary, after_stats: Dictionary, options: Dictionary) -> Dictionary:
	var is_weapon := bool(options.get("is_weapon", false))
	var rows: Array[Dictionary] = []
	for definition in PERFORMANCE_ROWS:
		var key := str(definition.get("key", ""))
		var before_value := _stat_value(before_stats, key)
		var after_value := _stat_value(after_stats, key)
		if bool(definition.get("weapon_only", false)) and not is_weapon and absf(before_value) <= EPSILON and absf(after_value) <= EPSILON:
			continue
		var compared := _compare_delta(key, before_value, after_value)
		var delta := float(compared.get("delta", 0.0))
		rows.append({
			"key": key,
			"label": str(definition.get("label", key)),
			"kind": "row",
			"before": before_value,
			"after": after_value,
			"delta": delta,
			"verdict": str(compared.get("verdict", "even")),
			"higher_is_better": bool(compared.get("higher_is_better", true)),
			"before_text": _format_stat_value(before_stats, key, before_value),
			"after_text": _format_stat_value(after_stats, key, after_value),
			"delta_text": _format_stat_delta(key, delta),
			"display_text": "%s → %s (%s)" % [
				_format_stat_value(before_stats, key, before_value),
				_format_stat_value(after_stats, key, after_value),
				_format_stat_delta(key, delta)
			]
		})
	return {"label": "PERFORMANCE", "rows": rows}

static func _structure_section(before_stats: Dictionary, after_stats: Dictionary) -> Dictionary:
	var before_values := _structure_values(before_stats)
	var after_values := _structure_values(after_stats)
	var rows: Array[Dictionary] = []
	for definition in STRUCTURE_ROWS:
		var key := str(definition.get("key", ""))
		var before_value := float(before_values.get(key, 0.0))
		var after_value := float(after_values.get(key, 0.0))
		var compared := _compare_delta(key, before_value, after_value)
		var delta := float(compared.get("delta", 0.0))
		var gauge_max := maxf(maxf(1.0, maxf(absf(before_value), absf(after_value))), EPSILON)
		var integer_format := str(definition.get("format", "")).contains("d")
		rows.append({
			"key": key,
			"label": str(definition.get("label", key)),
			"kind": "gauge",
			"before": before_value,
			"after": after_value,
			"delta": delta,
			"verdict": str(compared.get("verdict", "even")),
			"higher_is_better": bool(compared.get("higher_is_better", false)),
			"gauge_value": clampf(after_value / gauge_max, 0.0, 1.0),
			"gauge_before": clampf(before_value / gauge_max, 0.0, 1.0),
			"gauge_max": gauge_max,
			"before_text": _format_numeric(before_value, str(definition.get("format", "%.2f"))),
			"after_text": _format_numeric(after_value, str(definition.get("format", "%.2f"))),
			"delta_text": _format_numeric(delta, str(definition.get("delta_format", "%+.2f")), integer_format),
			"display_text": "%s → %s (%s)" % [
				_format_numeric(before_value, str(definition.get("format", "%.2f"))),
				_format_numeric(after_value, str(definition.get("format", "%.2f"))),
				_format_numeric(delta, str(definition.get("delta_format", "%+.2f")), integer_format)
			]
		})
	return {"label": "STRUCTURE", "rows": rows}

static func _interior_section(before_audit: Dictionary, after_audit: Dictionary, link_changes: Dictionary = {}) -> Dictionary:
	var before_errors := int(before_audit.get("error_count", 0))
	var after_errors := int(after_audit.get("error_count", 0))
	var before_warnings := int(before_audit.get("warning_count", 0))
	var after_warnings := int(after_audit.get("warning_count", 0))
	var rows: Array[Dictionary] = []
	for entry in [
		{"key": "clearance_errors", "label": "Clearance Errors", "before": before_errors, "after": after_errors},
		{"key": "clearance_warnings", "label": "Clearance Warnings", "before": before_warnings, "after": after_warnings}
	]:
		var before_value := float(int(entry["before"]))
		var after_value := float(int(entry["after"]))
		var compared := _compare_delta(str(entry["key"]), before_value, after_value)
		var delta := float(compared.get("delta", 0.0))
		var gauge_max := maxf(maxf(1.0, maxf(before_value, after_value)), EPSILON)
		rows.append({
			"key": str(entry["key"]),
			"label": str(entry["label"]),
			"kind": "gauge",
			"before": before_value,
			"after": after_value,
			"delta": delta,
			"verdict": str(compared.get("verdict", "even")),
			"higher_is_better": false,
			"gauge_value": clampf(after_value / gauge_max, 0.0, 1.0),
			"gauge_before": clampf(before_value / gauge_max, 0.0, 1.0),
			"gauge_max": gauge_max,
			"before_text": "%d" % int(before_value),
			"after_text": "%d" % int(after_value),
			"delta_text": "%+d" % int(delta),
			"display_text": "%d → %d (%+d)" % [int(before_value), int(after_value), int(delta)]
		})
	var classification := LayoutTradeoffScript.classify_delta({
		"max_stress_ratio": 0.0,
		"overstressed_edges": 0,
		"error_count": int(after_errors - before_errors),
		"warning_count": int(after_warnings - before_warnings)
	})
	var section := {
		"label": "INTERIOR",
		"rows": rows,
		"verdict": str(classification.get("verdict", "neutral")),
		"verdict_text": str(classification.get("verdict_text", "")),
		"error_delta": after_errors - before_errors,
		"warning_delta": after_warnings - before_warnings
	}
	if not link_changes.is_empty():
		section["links"] = link_changes.get("links", [])
		section["link_summary"] = str(link_changes.get("summary", ""))
		section["link_mass_delta"] = float(link_changes.get("link_mass_delta", 0.0))
		section["link_cost_delta"] = float(link_changes.get("link_cost_delta", 0.0))
		section["link_counts"] = link_changes.get("counts", {})
	return section

static func _structure_values(stats: Dictionary) -> Dictionary:
	var load_result: Dictionary = stats.get("load_result", {}) if stats.get("load_result", {}) is Dictionary else {}
	var overstressed = stats.get("overstressed_edges", load_result.get("overstressed_edges", []))
	var overstressed_count := (overstressed as Array).size() if overstressed is Array else 0
	return {
		"max_stress_ratio": float(stats.get("max_stress_ratio", load_result.get("max_stress_ratio", 0.0))),
		"overstressed_edges": float(overstressed_count),
		"balance_offset": float(load_result.get("balance_offset", 0.0)),
		"torque_magnitude": float(load_result.get("torque_magnitude", 0.0))
	}

static func _stat_value(stats: Dictionary, key: String) -> float:
	match key:
		"mass":
			return float(stats.get("mass", 0.0))
		"cost":
			return float(stats.get("cost", 0))
		"power_balance":
			return float(stats.get("power_balance", 0.0))
		"delta_v":
			return float(stats.get("delta_v", 0.0))
		"weapon_dps":
			return float(stats.get("weapon_dps", 0.0))
		"crew_used":
			return float(stats.get("crew_used", 0))
	return 0.0

static func _compare_delta(key: String, before_value: float, after_value: float) -> Dictionary:
	var higher_is_better := not (key in ["mass", "cost", "crew_used", "max_stress_ratio", "overstressed_edges", "balance_offset", "torque_magnitude", "clearance_errors", "clearance_warnings"])
	var delta := after_value - before_value
	var improvement := delta if higher_is_better else -delta
	var verdict := "even"
	if improvement > EPSILON:
		verdict = "better"
	elif improvement < -EPSILON:
		verdict = "worse"
	return {
		"delta": delta,
		"improvement": improvement,
		"verdict": verdict,
		"higher_is_better": higher_is_better
	}

static func _format_stat_value(stats: Dictionary, key: String, value: float) -> String:
	match key:
		"mass":
			return "%.1f t" % value
		"cost":
			return "%d cr" % roundi(value)
		"power_balance":
			return "%+d" % roundi(value)
		"delta_v":
			return "%.0f m/s" % value
		"weapon_dps":
			return "%.1f" % value
		"crew_used":
			return "%d / %d" % [roundi(value), int(stats.get("crew_capacity", 0))]
	return "%.2f" % value

static func _format_stat_delta(key: String, delta: float) -> String:
	match key:
		"mass":
			return "%+.1f t" % delta
		"cost":
			return "%+d cr" % roundi(delta)
		"power_balance", "crew_used":
			return "%+d" % roundi(delta)
		"delta_v":
			return "%+.0f m/s" % delta
		"weapon_dps":
			return "%+.1f" % delta
	return "%+.2f" % delta

static func _format_numeric(value: float, format_string: String, integer_format: bool = false) -> String:
	if integer_format:
		if format_string.begins_with("%+"):
			return "%+d" % roundi(value)
		return "%d" % roundi(value)
	return format_string % value

## Compact one-line delta summary for work-order cards:
## "Clearance -1 err/+0 warn · Stress +0.02 · Mass +1.2 t · Cost +18 cr"
static func compact_summary(preview: Dictionary, link_summary: String = "") -> String:
	var rows: Dictionary = preview.get("rows_by_key", {}) if preview.get("rows_by_key", {}) is Dictionary else {}
	if rows.is_empty():
		return link_summary
	var parts: Array[String] = []
	var errors: Dictionary = rows.get("clearance_errors", {})
	var warnings: Dictionary = rows.get("clearance_warnings", {})
	if errors.is_empty() and warnings.is_empty():
		parts.append("Clearance no change")
	else:
		parts.append("Clearance %+d err/%+d warn" % [int(errors.get("delta", 0.0)), int(warnings.get("delta", 0.0))])
	var stress: Dictionary = rows.get("max_stress_ratio", {})
	if not stress.is_empty():
		parts.append("Stress %+.2f" % float(stress.get("delta", 0.0)))
	var mass: Dictionary = rows.get("mass", {})
	if not mass.is_empty():
		parts.append("Mass %+.1f t" % float(mass.get("delta", 0.0)))
	var cost: Dictionary = rows.get("cost", {})
	if not cost.is_empty():
		parts.append("Cost %+d cr" % roundi(float(cost.get("delta", 0.0))))
	if not link_summary.is_empty():
		parts.append("Links %s" % link_summary)
	return " · ".join(parts)

static func direction_variation(verdict: String) -> String:
	match str(verdict):
		"better":
			return "GaugeGood"
		"worse":
			return "GaugeDanger"
	return "GaugeNeutral"

static func value_label_variation(verdict: String) -> String:
	match str(verdict):
		"better":
			return "StatusGoodLabel"
		"worse":
			return "StatusDangerLabel"
	return "DataSmallLabel"

static func verdict_variation(verdict: String) -> String:
	match str(verdict):
		"improves_both", "cleaner", "more_rigid":
			return "StatusGoodLabel"
		"worse_both", "less_rigid", "dirtier":
			return "StatusDangerLabel"
		"neutral":
			return "MutedLabel"
	return "StatusWarnLabel"
