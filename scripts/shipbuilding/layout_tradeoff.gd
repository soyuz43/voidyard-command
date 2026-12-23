class_name LayoutTradeoff
extends RefCounted

## Pure side-by-side comparison of structural rigidity (LoadSolver) and
## interior clearance (InteriorAudit). Used by the shipyard COMPONENTS view to
## show what a relocation or placement gains in clearance versus what it costs
## in hull rigidity. Never mutates either source blueprint.

const LoadSolverScript = preload("res://scripts/shipbuilding/load_solver.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")

const EPSILON := 0.000001

static func snapshot(source, components: Dictionary = {}, config: Dictionary = {}, combat_config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibraryScript.load_config(config)
	var load_result: Dictionary = LoadSolverScript.solve(source, components, data, combat_config)
	var audit: Dictionary = InteriorAuditScript.analyze(source, components, data)
	var overstressed: Array = load_result.get("overstressed_edges", []) if load_result.get("overstressed_edges", []) is Array else []
	var marginal: Array = load_result.get("marginal_edges", []) if load_result.get("marginal_edges", []) is Array else []
	var warnings: Array = load_result.get("warnings", []) if load_result.get("warnings", []) is Array else []
	return {
		"rigidity": {
			"max_stress_ratio": float(load_result.get("max_stress_ratio", 0.0)),
			"overstressed_edges": overstressed.size(),
			"marginal_edges": marginal.size(),
			"balance_offset": float(load_result.get("balance_offset", 0.0)),
			"torque_magnitude": float(load_result.get("torque_magnitude", 0.0)),
			"total_mass": float(load_result.get("total_mass", 0.0)),
			"warning_count": warnings.size()
		},
		"clearance": {
			"error_count": int(audit.get("error_count", 0)),
			"warning_count": int(audit.get("warning_count", 0)),
			"finding_count": int(audit.get("metrics", {}).get("finding_count", 0))
		}
	}

static func evaluate(
		before_source,
		after_source,
		components: Dictionary = {},
		config: Dictionary = {},
		combat_config: Dictionary = {}
	) -> Dictionary:
	var before := snapshot(before_source, components, config, combat_config)
	var after := snapshot(after_source, components, config, combat_config)
	var before_rigidity: Dictionary = before.get("rigidity", {})
	var after_rigidity: Dictionary = after.get("rigidity", {})
	var before_clearance: Dictionary = before.get("clearance", {})
	var after_clearance: Dictionary = after.get("clearance", {})
	var delta := {
		"max_stress_ratio": float(after_rigidity.get("max_stress_ratio", 0.0)) - float(before_rigidity.get("max_stress_ratio", 0.0)),
		"overstressed_edges": int(after_rigidity.get("overstressed_edges", 0)) - int(before_rigidity.get("overstressed_edges", 0)),
		"marginal_edges": int(after_rigidity.get("marginal_edges", 0)) - int(before_rigidity.get("marginal_edges", 0)),
		"balance_offset": float(after_rigidity.get("balance_offset", 0.0)) - float(before_rigidity.get("balance_offset", 0.0)),
		"torque_magnitude": float(after_rigidity.get("torque_magnitude", 0.0)) - float(before_rigidity.get("torque_magnitude", 0.0)),
		"total_mass": float(after_rigidity.get("total_mass", 0.0)) - float(before_rigidity.get("total_mass", 0.0)),
		"error_count": int(after_clearance.get("error_count", 0)) - int(before_clearance.get("error_count", 0)),
		"warning_count": int(after_clearance.get("warning_count", 0)) - int(before_clearance.get("warning_count", 0))
	}
	var classification := classify_delta(delta)
	return {
		"ok": true,
		"before": before,
		"after": after,
		"delta": delta,
		"rigidity_change": classification.get("rigidity_change", "unchanged"),
		"clearance_change": classification.get("clearance_change", "unchanged"),
		"verdict": classification.get("verdict", "neutral"),
		"verdict_text": classification.get("verdict_text", "")
	}

static func classify_delta(delta: Dictionary) -> Dictionary:
	var rigidity_change := _rigidity_change(delta)
	var clearance_change := _clearance_change(delta)
	return {
		"rigidity_change": rigidity_change,
		"clearance_change": clearance_change,
		"verdict": _verdict(rigidity_change, clearance_change),
		"verdict_text": _verdict_text(rigidity_change, clearance_change)
	}

static func _rigidity_change(delta: Dictionary) -> String:
	var stress_delta := float(delta.get("max_stress_ratio", 0.0))
	var overstressed_delta := int(delta.get("overstressed_edges", 0))
	if overstressed_delta > 0 or stress_delta > 0.02:
		return "less_rigid"
	if overstressed_delta < 0 or stress_delta < -0.02:
		return "more_rigid"
	return "unchanged"

static func _clearance_change(delta: Dictionary) -> String:
	var errors_delta := int(delta.get("error_count", 0))
	var warnings_delta := int(delta.get("warning_count", 0))
	if errors_delta < 0 or (errors_delta == 0 and warnings_delta < 0):
		return "cleaner"
	if errors_delta > 0 or (errors_delta == 0 and warnings_delta > 0):
		return "dirtier"
	return "unchanged"

static func _verdict(rigidity_change: String, clearance_change: String) -> String:
	if rigidity_change == "less_rigid" and clearance_change == "cleaner":
		return "tradeoff_clearance_for_rigidity"
	if rigidity_change == "more_rigid" and clearance_change == "dirtier":
		return "tradeoff_rigidity_for_clearance"
	if rigidity_change == "unchanged" and clearance_change == "unchanged":
		return "neutral"
	if (rigidity_change == "more_rigid" or rigidity_change == "unchanged") and clearance_change == "cleaner":
		return "improves_both"
	if rigidity_change == "less_rigid" and clearance_change == "dirtier":
		return "worse_both"
	if rigidity_change == "less_rigid":
		return "less_rigid"
	if clearance_change == "cleaner":
		return "cleaner"
	if rigidity_change == "more_rigid":
		return "more_rigid"
	if clearance_change == "dirtier":
		return "dirtier"
	return "mixed"

static func _verdict_text(rigidity_change: String, clearance_change: String) -> String:
	match _verdict(rigidity_change, clearance_change):
		"tradeoff_clearance_for_rigidity":
			return "TRADEOFF: cleaner interior clearance, less structural rigidity."
		"tradeoff_rigidity_for_clearance":
			return "TRADEOFF: stiffer hull, more interior clearance conflicts."
		"improves_both":
			return "Improves both interior clearance and structural rigidity."
		"worse_both":
			return "Worse interior clearance and structural rigidity."
		"less_rigid":
			return "Less structural rigidity; interior clearance unchanged."
		"cleaner":
			return "Cleaner interior clearance; rigidity unchanged."
		"more_rigid":
			return "More structural rigidity; interior clearance unchanged."
		"dirtier":
			return "More interior clearance conflicts; rigidity unchanged."
		"neutral":
			return "No measurable change to clearance or rigidity."
	return "Mixed clearance and rigidity change."
