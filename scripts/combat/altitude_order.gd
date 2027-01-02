extends RefCounted

## Pure altitude-order gesture math (no autoloads, no RNG, no scene access).
## Reference plane y = 0 is only an order default; altitude clamps to ±half_y.

static func is_altitude_drag(press_pos: Vector2, current_pos: Vector2, threshold_px: float, half_y: float) -> bool:
	if half_y <= 0.0:
		return false
	return absf(current_pos.y - press_pos.y) >= maxf(threshold_px, 0.0)

static func altitude_from_drag(press_screen_y: float, current_screen_y: float, sensitivity: float, half_y: float) -> float:
	if half_y <= 0.0:
		return 0.0
	# Dragging up on screen (smaller screen y) raises altitude (+y).
	return clampf((press_screen_y - current_screen_y) * sensitivity, -half_y, half_y)

static func clamp_altitude(y: float, half_y: float) -> float:
	return clampf(y, -half_y, half_y) if half_y > 0.0 else 0.0

static func destination_with_altitude(ground_point: Vector3, y: float, half_y: float) -> Vector3:
	return Vector3(ground_point.x, clamp_altitude(y, half_y), ground_point.z)
