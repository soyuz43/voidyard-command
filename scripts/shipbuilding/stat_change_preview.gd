class_name StatChangePreview
extends RefCounted

const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const RosterStoreScript = preload("res://scripts/core/roster_store.gd")

const ROW_DEFINITIONS := [
	{"key": "mass", "label": "Mass", "weapon_only": false},
	{"key": "cost", "label": "Cost", "weapon_only": false},
	{"key": "power_balance", "label": "Power Margin", "weapon_only": false},
	{"key": "delta_v", "label": "Delta-v", "weapon_only": false},
	{"key": "weapon_dps", "label": "DPS", "weapon_only": true},
	{"key": "crew_used", "label": "Crew", "weapon_only": false}
]

static func compute(design, candidate, options: Dictionary = {}) -> Dictionary:
	if design == null:
		return {"ok": false, "reason": "No design is loaded.", "rows": []}
	if candidate == null:
		return {"ok": false, "reason": "No placement candidate is available.", "rows": []}
	if not bool(candidate.valid):
		return {"ok": false, "reason": candidate.message(), "rows": []}
	var before_compiled := BlueprintCompilerScript.compile(design, options)
	var before_stats: Dictionary = before_compiled.get("stats", {}) if before_compiled.get("stats", {}) is Dictionary else {}
	if before_stats.is_empty():
		return {"ok": false, "reason": "Current design stats could not be calculated.", "rows": []}
	var after_compiled := BlueprintCompilerScript.compile_candidate(design, candidate, options)
	var after_stats: Dictionary = after_compiled.get("stats", {}) if after_compiled.get("stats", {}) is Dictionary else {}
	if after_stats.is_empty():
		return {"ok": false, "reason": "Placement stats could not be calculated.", "rows": []}
	return build_from_stats(before_stats, after_stats, _candidate_is_weapon(candidate))

static func build_from_stats(before_stats: Dictionary, after_stats: Dictionary, is_weapon: bool) -> Dictionary:
	var rows: Array[Dictionary] = []
	for definition in ROW_DEFINITIONS:
		if bool(definition.get("weapon_only", false)) and not is_weapon:
			continue
		var key := str(definition.get("key", ""))
		var before_value := _stat_value(before_stats, key)
		var after_value := _stat_value(after_stats, key)
		var compared := RosterStoreScript.compare_delta(key, before_value, after_value)
		var verdict := str(compared.get("verdict", "even"))
		var delta := float(compared.get("delta", 0.0))
		rows.append({
			"key": key,
			"label": str(definition.get("label", key)),
			"before_value": before_value,
			"after_value": after_value,
			"delta": delta,
			"verdict": verdict,
			"higher_is_better": bool(compared.get("higher_is_better", true)),
			"before_text": _format_value(before_stats, key, before_value),
			"after_text": _format_value(after_stats, key, after_value),
			"delta_text": _format_delta(key, delta),
			"display_text": "%s \u2192 %s (%s)" % [
				_format_value(before_stats, key, before_value),
				_format_value(after_stats, key, after_value),
				_format_delta(key, delta)
			]
		})
	var power_before := power_threshold_state(before_stats)
	var power_after := power_threshold_state(after_stats)
	return {
		"ok": true,
		"rows": rows,
		"is_weapon": is_weapon,
		"power_state_before": power_before,
		"power_state_after": power_after,
		"power_warning_crossed": power_before == "ok" and power_after != "ok",
		"before_stats": before_stats.duplicate(true),
		"after_stats": after_stats.duplicate(true)
	}

static func power_threshold_state(stats: Dictionary) -> String:
	var generated := float(stats.get("power_generated", 0.0))
	var used := float(stats.get("power_used", 0.0))
	var balance := float(stats.get("power_balance", generated - used))
	if balance < -0.001:
		return "overload"
	if generated > 0.0 and used / generated > 0.95:
		return "warning"
	return "ok"

static func _candidate_is_weapon(candidate) -> bool:
	if candidate == null or candidate.part == null:
		return false
	return str(candidate.part.category).to_lower() == "weapon"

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

static func _format_value(stats: Dictionary, key: String, value: float) -> String:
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

static func _format_delta(key: String, delta: float) -> String:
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
