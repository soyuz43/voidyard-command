class_name CutawayState
extends RefCounted

## Pure, view-only cutaway plane math and part partition. Cutaway is part-granularity:
## a part's centroid either lies in front of the plane (visible) or beyond it
## (hidden or ghosted depending on the data-driven beyond_mode). It never mutates
## blueprints, stats, audit, or combat geometry.

const AXES := ["x", "y", "z"]
const MODE_HIDE := "hide"
const MODE_GHOST := "ghost"

const STATE_VISIBLE := "visible"
const STATE_HIDDEN := "hidden"
const STATE_GHOST := "ghost"

const EPSILON := 0.00001

static func normalize_axis(raw) -> String:
	var value := str(raw).to_lower()
	return value if AXES.has(value) else "x"

static func normalize_depth(raw) -> float:
	return clampf(float(raw), 0.0, 1.0)

static func normalize_mode(raw) -> String:
	var value := str(raw).to_lower()
	return MODE_HIDE if value == MODE_HIDE else MODE_GHOST

static func _component(value: Vector3, axis: String) -> float:
	match axis:
		"y":
			return value.y
		"z":
			return value.z
		_:
			return value.x

static func axis_bounds(bounds_min: Vector3, bounds_max: Vector3, axis: String) -> Vector2:
	var normalized := normalize_axis(axis)
	return Vector2(_component(bounds_min, normalized), _component(bounds_max, normalized))

## Plane slides from the max side of the hull bounds toward the min side as depth
## goes 0 -> 1. depth 0 leaves every part visible; deeper values peel progressively.
static func plane_threshold(bounds_min: Vector3, bounds_max: Vector3, axis: String, depth: float) -> float:
	var normalized := normalize_axis(axis)
	var bounds := axis_bounds(bounds_min, bounds_max, normalized)
	return bounds.y - (bounds.y - bounds.x) * normalize_depth(depth)

static func is_beyond(centroid: Vector3, threshold: float, axis: String) -> bool:
	return _component(centroid, normalize_axis(axis)) > threshold + EPSILON

static func state_for_centroid(centroid: Vector3, threshold: float, axis: String, beyond_mode: String) -> String:
	if not is_beyond(centroid, threshold, axis):
		return STATE_VISIBLE
	return STATE_HIDDEN if normalize_mode(beyond_mode) == MODE_HIDE else STATE_GHOST

## Deterministic O(parts) partition of centroid records keyed by part id.
## mode "hide" makes beyond parts hidden; mode "ghost" makes them ghosted.
static func partition(
		centroids: Dictionary,
		bounds_min: Vector3,
		bounds_max: Vector3,
		axis: String,
		depth: float,
		beyond_mode: String = MODE_GHOST
	) -> Dictionary:
	var normalized_axis := normalize_axis(axis)
	var normalized_depth := normalize_depth(depth)
	var normalized_mode := normalize_mode(beyond_mode)
	var threshold := plane_threshold(bounds_min, bounds_max, normalized_axis, normalized_depth)
	var keys: Array[String] = []
	for raw_key in centroids.keys():
		keys.append(str(raw_key))
	keys.sort()
	var visible: Array[String] = []
	var hidden: Array[String] = []
	var ghosted: Array[String] = []
	for key in keys:
		var raw_centroid = centroids.get(key, Vector3.ZERO)
		var centroid: Vector3 = raw_centroid if raw_centroid is Vector3 else Vector3.ZERO
		var state := state_for_centroid(centroid, threshold, normalized_axis, normalized_mode)
		match state:
			STATE_HIDDEN:
				hidden.append(key)
			STATE_GHOST:
				ghosted.append(key)
			_:
				visible.append(key)
	return {
		"axis": normalized_axis,
		"depth": normalized_depth,
		"beyond_mode": normalized_mode,
		"threshold": threshold,
		"plane_bounds": axis_bounds(bounds_min, bounds_max, normalized_axis),
		"visible": visible,
		"hidden": hidden,
		"ghosted": ghosted,
		"counts": {"visible": visible.size(), "hidden": hidden.size(), "ghosted": ghosted.size(), "total": keys.size()}
	}

static func signature(revision: int, axis: String, depth: float, beyond_mode: String, active: bool = true) -> String:
	return "%d|%s|%.5f|%s|%s" % [
		revision, normalize_axis(axis), normalize_depth(depth), normalize_mode(beyond_mode),
		"cutaway" if active else "inactive"
	]
