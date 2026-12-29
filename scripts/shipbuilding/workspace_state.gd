class_name WorkspaceState
extends RefCounted

## Pure, additive workspace/layer state normalization, serialization round-trip,
## and shared audit-rule filtering used by both 3D markers and work-order lists.
## Missing keys always fall back to defaults; no schema version bump.

const SHELL_MODES := ["solid", "ghost", "cutaway", "hidden"]
const DEFAULT_RULES := [
	"conduit_through_module",
	"power_fuel_crossing",
	"blocked_link",
	"module_no_service_access",
	"shared_fuel_trunk"
]
const TABS := ["build", "components"]
const CUTAWAY_AXES := ["x", "y", "z"]
const CUTAWAY_MODES := ["hide", "ghost"]

static func _known_rules(config: Dictionary = {}) -> Array[String]:
	var result: Array[String] = []
	var block = config.get("interior_audit", {})
	var shapes = (block as Dictionary).get("marker_shapes", {}) if block is Dictionary else {}
	if shapes is Dictionary:
		for raw_key in (shapes as Dictionary).keys():
			result.append(str(raw_key))
	if result.is_empty():
		for rule_id in DEFAULT_RULES:
			result.append(str(rule_id))
	result.sort()
	return result

static func default_marker_rule_filters(config: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	for rule_id in _known_rules(config):
		result[rule_id] = true
	return result

static func normalize_shell_mode(raw) -> String:
	var value := str(raw).to_lower()
	return value if SHELL_MODES.has(value) else "solid"

static func normalize_tab(raw) -> String:
	var value := str(raw).to_lower()
	if value == "exterior":
		value = "build"
	return value if TABS.has(value) else "build"

static func normalize_cutaway_axis(raw) -> String:
	var value := str(raw).to_lower()
	return value if CUTAWAY_AXES.has(value) else "x"

static func normalize_cutaway_depth(raw) -> float:
	return clampf(float(raw), 0.0, 1.0)

static func normalize_cutaway_mode(raw) -> String:
	var value := str(raw).to_lower()
	return value if CUTAWAY_MODES.has(value) else "ghost"

static func normalize_marker_rule_filters(raw, config: Dictionary = {}) -> Dictionary:
	var result := default_marker_rule_filters(config)
	if raw is Dictionary:
		for raw_key in (raw as Dictionary).keys():
			var rule_id := str(raw_key)
			if result.has(rule_id):
				result[rule_id] = bool((raw as Dictionary)[raw_key])
	# Accept an explicit enabled-rules array from a work-order filter payload.
	if raw is Array:
		var enabled: Dictionary = {}
		for raw_rule in (raw as Array):
			enabled[str(raw_rule)] = true
		for rule_id in result.keys():
			result[rule_id] = enabled.has(str(rule_id))
	return result

static func normalize_layers(raw: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var cutaway_cfg: Dictionary = {}
	var raw_cutaway = config.get("cutaway", {})
	if raw_cutaway is Dictionary:
		cutaway_cfg = raw_cutaway
	var default_mode := normalize_cutaway_mode(cutaway_cfg.get("beyond_mode", "ghost"))
	var default_axis := normalize_cutaway_axis(cutaway_cfg.get("default_axis", "x"))
	var raw_filters = raw.get("marker_rule_filters", raw.get("work_order_filter", null))
	return {
		"shell_mode": normalize_shell_mode(raw.get("shell_mode", "solid")),
		"silhouette": bool(raw.get("silhouette", false)),
		"modules": bool(raw.get("modules", true)),
		"conduits": bool(raw.get("conduits", true)),
		"ports": bool(raw.get("ports", true)),
		"markers": bool(raw.get("markers", true)),
		"marker_rule_filters": normalize_marker_rule_filters(raw_filters, config),
		"stress": bool(raw.get("stress", false)),
		"grid": bool(raw.get("grid", true)),
		"dock": bool(raw.get("dock", true)),
		"cutaway_axis": normalize_cutaway_axis(raw.get("cutaway_axis", default_axis)),
		"cutaway_depth": normalize_cutaway_depth(raw.get("cutaway_depth", 0.0)),
		"cutaway_beyond_mode": normalize_cutaway_mode(raw.get("cutaway_beyond_mode", default_mode))
	}

static func enabled_filter_rules(filters: Dictionary, config: Dictionary = {}) -> Array[String]:
	var result: Array[String] = []
	for rule_id in _known_rules(config):
		if bool(filters.get(rule_id, true)):
			result.append(str(rule_id))
	return result

static func normalize_workspace(raw: Dictionary = {}, config: Dictionary = {}) -> Dictionary:
	var raw_layers: Dictionary = {}
	if raw.get("layers", {}) is Dictionary:
		raw_layers = (raw.get("layers", {}) as Dictionary).duplicate(true)
	else:
		# Accept flat layer keys for forward-compatible session.json payloads.
		for key in [
			"shell_mode", "silhouette", "modules", "conduits", "ports", "markers",
			"stress", "grid", "dock", "cutaway_axis", "cutaway_depth", "cutaway_beyond_mode",
			"marker_rule_filters", "work_order_filter"
		]:
			if raw.has(key):
				raw_layers[key] = raw.get(key)
	var layers := normalize_layers(raw_layers, config)
	var raw_panels: Dictionary = {}
	if raw.get("panel_collapsed", {}) is Dictionary:
		raw_panels = raw.get("panel_collapsed", {})
	var camera_view: Dictionary = {}
	if raw.get("camera_view", {}) is Dictionary:
		camera_view = (raw.get("camera_view", {}) as Dictionary).duplicate(true)
	var camera_preset := str(raw.get("camera_preset", "hero")).to_lower()
	if not ["hero", "top", "side", "front", "custom"].has(camera_preset):
		camera_preset = "hero"
	return {
		"explode_enabled": bool(raw.get("explode_enabled", raw.get("xray", false))),
		"explode": clampf(float(raw.get("explode", 0.0)), 0.0, 2.0),
		"explode_enabled_user_set": bool(raw.get("explode_enabled_user_set", raw.get("xray_user_set", false))),
		"explode_user_set": bool(raw.get("explode_user_set", false)),
		"active_tab": normalize_tab(raw.get("active_tab", "build")),
		"layers": layers,
		"camera_preset": camera_preset,
		"camera_roll": clampf(float(raw.get("camera_roll", 0.0)), -PI, PI),
		"camera_view": camera_view,
		"work_order_filter": enabled_filter_rules(layers.get("marker_rule_filters", {}), config),
		"panel_collapsed": {
			"left": bool(raw_panels.get("left", false)),
			"right": bool(raw_panels.get("right", false))
		}
	}

static func serialize_workspace(state: Dictionary, config: Dictionary = {}) -> Dictionary:
	return normalize_workspace(state, config)

static func filter_audit_report(report: Dictionary, filters: Dictionary) -> Dictionary:
	var result := report.duplicate(true)
	var findings: Array = []
	for raw_finding in report.get("findings", []):
		if not (raw_finding is Dictionary):
			continue
		var finding: Dictionary = raw_finding
		var rule_id := str(finding.get("rule", ""))
		if bool(filters.get(rule_id, true)):
			findings.append(finding)
	result["findings"] = findings
	var error_count := 0
	var warning_count := 0
	for raw_finding in findings:
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("severity", "")) == "error":
			error_count += 1
		else:
			warning_count += 1
	result["error_count"] = error_count
	result["warning_count"] = warning_count
	var metrics: Dictionary = result.get("metrics", {}) if result.get("metrics", {}) is Dictionary else {}
	metrics["finding_count"] = findings.size()
	result["metrics"] = metrics
	return result
