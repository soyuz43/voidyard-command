extends RefCounted

## Deterministic, pure AI altitude doctrine helper (Phase C7).
## No RNG and no scene-tree access: callers pass positions, half_y, sensor range,
## and the resolved (already engagement-scaled) ai_commander config.

## Returns a Dictionary with {"issue": bool, "destination": Vector3, "reason": String,
## "distance_3d": float, "vertical_offset": float}. Pure and deterministic.
static func evaluate_altitude_destination(
		ship_pos: Vector3,
		target_pos: Vector3,
		half_y: float,
		sensor_range: float,
		config: Dictionary
	) -> Dictionary:
	var result := {
		"issue": false,
		"destination": ship_pos,
		"reason": "gated",
		"distance_3d": ship_pos.distance_to(target_pos),
		"vertical_offset": target_pos.y - ship_pos.y
	}
	if half_y <= 0.0 or not bool(config.get("altitude_enabled", false)):
		return result
	var min_vertical := maxf(float(config.get("min_vertical_offset", 0.0)), 0.0)
	# Doctrine also respects a fraction of the vertical volume so tiny slabs do not trigger.
	var effective_min_vertical := maxf(min_vertical, half_y * maxf(float(config.get("min_half_y_fraction", 0.0)), 0.0))
	var dy: float = target_pos.y - ship_pos.y
	if absf(dy) < effective_min_vertical:
		result["reason"] = "vertical_offset_below_threshold"
		return result
	var max_range := maxf(sensor_range * float(config.get("sensor_range_fraction", 1.0)), 0.0)
	var distance_3d: float = result["distance_3d"]
	if max_range <= 0.0 or distance_3d > max_range:
		result["reason"] = "target_outside_3d_sensor_envelope"
		return result
	# Match altitude band (fraction of the target's altitude, clamped inside ±half_y).
	var band := clampf(float(config.get("climb_band_fraction", 1.0)), 0.0, 1.0)
	var goal_y := clampf(target_pos.y * band, -half_y, half_y)
	if absf(goal_y - ship_pos.y) < effective_min_vertical * 0.5:
		result["reason"] = "inside_altitude_band"
		return result
	result["issue"] = true
	result["destination"] = Vector3(ship_pos.x, goal_y, ship_pos.z)
	result["reason"] = "vertical_reposition_to_target_band"
	return result
