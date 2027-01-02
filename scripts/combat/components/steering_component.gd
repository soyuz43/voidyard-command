class_name SteeringComponent
extends RefCounted

## 3D steering component. With half_y = 0 and all y inputs 0, every vector keeps
## y = +0.0 and performs the exact legacy planar arithmetic (no cross-products
## on planar paths), so planar results are bit-for-bit identical to pre-3D.

var config: Dictionary = {}
var last_desired_velocity: Vector3 = Vector3.ZERO
var last_velocity: Vector3 = Vector3.ZERO
var last_separation: Vector3 = Vector3.ZERO
var last_cohesion: Vector3 = Vector3.ZERO
var last_alignment: Vector3 = Vector3.ZERO
var last_avoidance: Vector3 = Vector3.ZERO
var last_overlap_push: Vector3 = Vector3.ZERO

func setup(steering_config: Dictionary) -> void:
	config = steering_config

func seek(position: Vector3, target: Vector3, max_speed: float) -> Vector3:
	var offset := _spatial(target - position)
	var distance := offset.length()
	if distance <= 0.0001 or max_speed <= 0.0:
		return Vector3.ZERO
	return (offset / distance) * max_speed

func arrive(position: Vector3, target: Vector3, max_speed: float) -> Vector3:
	if max_speed <= 0.0:
		return Vector3.ZERO
	var offset := _spatial(target - position)
	var distance := offset.length()
	var arrival_radius := float(config.get("arrival_radius", 0.0))
	var slowdown_radius := maxf(float(config.get("slowdown_radius", 0.0)), arrival_radius)
	if distance <= arrival_radius:
		return Vector3.ZERO
	var speed := max_speed
	if distance < slowdown_radius and slowdown_radius > arrival_radius:
		var span := slowdown_radius - arrival_radius
		var normalized := clampf((distance - arrival_radius) / span, 0.0, 1.0)
		speed = max_speed * maxf(float(config.get("arrival_speed_floor", 0.0)), normalized)
	return (offset / distance) * speed

func separation(position: Vector3, self_radius: float, neighbors: Array[Dictionary]) -> Vector3:
	var result := Vector3.ZERO
	var padding := float(config.get("separation_padding", 0.0))
	var radius_weight := float(config.get("radius_weight", 0.0))
	for neighbor in neighbors:
		var other_position: Vector3 = neighbor.get("position", Vector3.ZERO)
		var other_radius := float(neighbor.get("radius", 0.0))
		var desired := padding + (self_radius + other_radius) * radius_weight
		if desired <= 0.0:
			continue
		var offset := _spatial(position - other_position)
		var distance := offset.length()
		if distance >= desired:
			continue
		if distance <= 0.0001:
			var angle := float(neighbor.get("tie_angle", 0.0))
			offset = Vector3(cos(angle), 0.0, sin(angle))
			distance = 1.0
		var strength := (desired - distance) / desired
		result += (offset / maxf(distance, 0.0001)) * strength
	return _spatial(result)

func separation_displacement(position: Vector3, self_radius: float, neighbors: Array[Dictionary]) -> Vector3:
	var push := Vector3.ZERO
	var padding := float(config.get("separation_padding", 0.0))
	var radius_weight := float(config.get("radius_weight", 0.0))
	for neighbor in neighbors:
		var other_position: Vector3 = neighbor.get("position", Vector3.ZERO)
		var other_radius := float(neighbor.get("radius", 0.0))
		var desired := padding + (self_radius + other_radius) * radius_weight
		if desired <= 0.0:
			continue
		var offset := _spatial(position - other_position)
		var distance := offset.length()
		if distance >= desired:
			continue
		if distance <= 0.0001:
			var angle := float(neighbor.get("tie_angle", 0.0))
			offset = Vector3(cos(angle), 0.0, sin(angle))
			distance = 1.0
		push += (offset / maxf(distance, 0.0001)) * (desired - distance)
	return _spatial(push)

func cohesion(position: Vector3, neighbors: Array[Dictionary]) -> Vector3:
	var center := Vector3.ZERO
	var count := 0
	for neighbor in neighbors:
		if not bool(neighbor.get("ally", true)):
			continue
		center += neighbor.get("position", Vector3.ZERO)
		count += 1
	if count == 0:
		return Vector3.ZERO
	center /= float(count)
	return cohesion_toward(position, center)

func cohesion_toward(position: Vector3, target: Vector3) -> Vector3:
	var offset := _spatial(target - position)
	var distance := offset.length()
	var neighbor_radius := maxf(float(config.get("neighbor_radius", 0.0)), 0.0001)
	if distance <= 0.0001:
		return Vector3.ZERO
	return (offset / distance) * clampf(distance / neighbor_radius, 0.0, 1.0)

func alignment(current_velocity: Vector3, neighbors: Array[Dictionary]) -> Vector3:
	var average := Vector3.ZERO
	var count := 0
	for neighbor in neighbors:
		if not bool(neighbor.get("ally", true)):
			continue
		average += neighbor.get("velocity", Vector3.ZERO)
		count += 1
	if count == 0:
		return Vector3.ZERO
	average = _spatial(average / float(count))
	if average.length_squared() <= 0.0001:
		return Vector3.ZERO
	return average.normalized()

func obstacle_avoidance(position: Vector3, desired_velocity: Vector3, obstacles: Array[Dictionary]) -> Vector3:
	var desired_speed := desired_velocity.length()
	var lookahead := maxf(float(config.get("obstacle_lookahead", 0.0)), 0.0)
	var margin := maxf(float(config.get("obstacle_margin", 0.0)), 0.0)
	var result := Vector3.ZERO
	for obstacle in obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var safe_radius := float(obstacle.get("radius", 0.0)) + margin
		var away := _spatial(position - obstacle_position)
		var distance := away.length()
		if distance < safe_radius:
			if distance <= 0.0001:
				away = Vector3.RIGHT
				distance = 1.0
			result += (away / distance) * ((safe_radius - distance) / maxf(safe_radius, 0.0001))
			continue
		if desired_speed <= 0.0001 or lookahead <= 0.0:
			continue
		var direction := desired_velocity / desired_speed
		var to_obstacle := obstacle_position - position
		var forward_distance := to_obstacle.dot(direction)
		if forward_distance <= 0.0 or forward_distance > lookahead:
			continue
		var closest := position + direction * forward_distance
		var lateral_raw := closest - obstacle_position
		var strength := 0.0
		var side := Vector3.ZERO
		if direction.y == 0.0 and lateral_raw.y == 0.0:
			# Exact legacy planar side-step path (bit-identical when y inputs are 0).
			var lateral := _spatial(lateral_raw)
			var lateral_distance := lateral.length()
			if lateral_distance >= safe_radius:
				continue
			side = Vector3(-direction.z, 0.0, direction.x).normalized()
			if lateral.dot(side) < 0.0:
				side = -side
			strength = (safe_radius - lateral_distance) / maxf(safe_radius, 0.0001)
		else:
			# 3D sphere avoidance: push perpendicular to the 3D ray away from the sphere.
			var lateral3 := lateral_raw - direction * lateral_raw.dot(direction)
			var lateral_distance := lateral3.length()
			if lateral_distance >= safe_radius:
				continue
			if lateral_distance > 0.0001:
				side = lateral3 / lateral_distance
			else:
				var reference := Vector3.UP if absf(direction.y) < 0.9 else Vector3.RIGHT
				side = direction.cross(reference).normalized()
			strength = (safe_radius - lateral_distance) / maxf(safe_radius, 0.0001)
		result += side * strength
	return _spatial(result)

func compute_velocity(
		delta: float,
		position: Vector3,
		current_velocity: Vector3,
		desired_velocity: Vector3,
		max_speed: float,
		self_radius: float,
		neighbors: Array[Dictionary],
		obstacles: Array[Dictionary],
		formation_centroid: Vector3 = Vector3.ZERO,
		formation_active: bool = false,
		formation_velocity: Vector3 = Vector3.ZERO,
		formation_cohesion: float = 1.0
	) -> Dictionary:
	var sep := separation(position, self_radius, neighbors)
	var coh := Vector3.ZERO
	var cohesion_scale := 1.0
	if formation_active:
		coh = cohesion_toward(position, formation_centroid)
		cohesion_scale = maxf(formation_cohesion, 0.0)
	else:
		coh = cohesion(position, neighbors)
	var align := Vector3.ZERO
	if formation_active and formation_velocity.length_squared() > 0.0001:
		align = _spatial(formation_velocity).normalized()
	else:
		align = alignment(current_velocity, neighbors)
	var avoid := obstacle_avoidance(position, desired_velocity, obstacles)
	var overlap_push := separation_displacement(position, self_radius, neighbors)

	var neighbor_speed := max_speed
	var raw_target := _spatial(desired_velocity)
	raw_target += sep * neighbor_speed * float(config.get("separation_weight", 0.0))
	raw_target += coh * neighbor_speed * float(config.get("cohesion_weight", 0.0)) * cohesion_scale
	raw_target += align * neighbor_speed * float(config.get("alignment_weight", 0.0))
	raw_target += avoid * neighbor_speed * float(config.get("avoidance_weight", 0.0))
	if raw_target.length() > max_speed:
		raw_target = raw_target.normalized() * max_speed

	var next_velocity := current_velocity
	var desired_stop := desired_velocity.length_squared() <= 0.0001
	var separation_active := sep.length_squared() > 0.0001 or avoid.length_squared() > 0.0001
	if desired_stop and not separation_active:
		next_velocity = current_velocity.move_toward(Vector3.ZERO, float(config.get("stop_deceleration", 0.0)) * delta)
	else:
		var max_delta := float(config.get("max_acceleration", 0.0)) * delta
		var velocity_delta := raw_target - current_velocity
		if velocity_delta.length() > max_delta:
			velocity_delta = velocity_delta.normalized() * max_delta
		next_velocity = _spatial(current_velocity + velocity_delta)
		if next_velocity.length() > max_speed:
			next_velocity = next_velocity.normalized() * max_speed

	last_desired_velocity = _spatial(desired_velocity)
	last_velocity = next_velocity
	last_separation = sep
	last_cohesion = coh
	last_alignment = align
	last_avoidance = avoid
	last_overlap_push = overlap_push
	return {
		"velocity": next_velocity,
		"desired_velocity": last_desired_velocity,
		"separation": sep,
		"cohesion": coh,
		"alignment": align,
		"avoidance": avoid,
		"overlap_push": overlap_push,
		"target_velocity": raw_target
	}

func resolve_obstacle_overlap(position: Vector3, ship_radius: float, obstacles: Array[Dictionary]) -> Vector3:
	var corrected := _spatial(position)
	var margin := float(config.get("obstacle_margin", 0.0))
	var ship_factor := float(config.get("ship_collision_radius_factor", 0.0))
	for obstacle in obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var safe_radius := float(obstacle.get("radius", 0.0)) + margin + ship_radius * ship_factor
		var offset := _spatial(corrected - obstacle_position)
		var distance := offset.length()
		if distance < safe_radius:
			if distance <= 0.0001:
				offset = Vector3.RIGHT
				distance = 1.0
			corrected = _spatial(obstacle_position + (offset / distance) * safe_radius)
	return corrected

func resolve_destination_overlap(position: Vector3, ship_radius: float, obstacles: Array[Dictionary]) -> Vector3:
	var corrected := _spatial(position)
	var margin := float(config.get("obstacle_margin", 0.0))
	var ship_factor := float(config.get("ship_collision_radius_factor", 0.0))
	var lookahead := maxf(float(config.get("obstacle_lookahead", 0.0)), 0.0)
	for obstacle in obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var obstacle_radius := float(obstacle.get("radius", 0.0))
		var hard_radius := obstacle_radius + margin + ship_radius * ship_factor
		var avoidance_radius := obstacle_radius + margin + lookahead
		var safe_radius := maxf(hard_radius, avoidance_radius)
		var offset := _spatial(corrected - obstacle_position)
		var distance := offset.length()
		if distance < safe_radius:
			if distance <= 0.0001:
				offset = Vector3.RIGHT
				distance = 1.0
			corrected = _spatial(obstacle_position + (offset / distance) * safe_radius)
	return corrected

## Bounded 3D destination projection. Uses the normal destination projection
## whenever its result fits inside the arena; otherwise finds the closest point
## on the avoidance shell (or sideways ring at the requested altitude) that is
## inside the arena and outside every destination sphere. Deterministic, no RNG.
func resolve_destination_overlap_bounded(
		position: Vector3,
		ship_radius: float,
		obstacles: Array[Dictionary],
		half_extents: Vector3
	) -> Vector3:
	var bounds := Vector3(maxf(half_extents.x, 0.0), maxf(half_extents.y, 0.0), maxf(half_extents.z, 0.0))
	var desired := _clamp_to_destination_bounds(position, bounds)
	var projected := _clamp_to_destination_bounds(
		resolve_destination_overlap(desired, ship_radius, obstacles),
		bounds
	)
	if _outside_destination_spheres(projected, ship_radius, obstacles):
		return projected

	var best := desired
	var best_score := INF
	if _outside_destination_spheres(desired, ship_radius, obstacles):
		best_score = 0.0

	for obstacle in obstacles:
		var center: Vector3 = obstacle.get("position", Vector3.ZERO)
		var safe_radius := _destination_safe_radius(obstacle, ship_radius)
		var shell_radius := safe_radius + 0.01
		# Direct radial exits (including pure vertical/sideways rays from the hull).
		var radial_offset := desired - center
		var radial_dirs: Array[Vector3] = [
			Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD
		]
		if radial_offset.length_squared() > 0.000001:
			radial_dirs.push_front(radial_offset.normalized())
		for direction in radial_dirs:
			var candidate := _spatial(center + direction * shell_radius)
			if not _fits_destination_bounds(candidate, bounds) or not _outside_destination_spheres(candidate, ship_radius, obstacles):
				continue
			var score := candidate.distance_squared_to(desired)
			if score < best_score:
				best = candidate
				best_score = score

		# Circle intersections of the destination shell with candidate altitude
		# slices and X/Z arena walls. Includes a ring at desired.y for sideways
		# escapes when vertical room is capped by half_y.
		var slices: Array[Dictionary] = [
			{"point": Vector3(0.0, desired.y, 0.0), "normal": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK},
			{"point": Vector3(0.0, clampf(center.y, -bounds.y, bounds.y), 0.0), "normal": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK},
			{"point": Vector3(0.0, bounds.y, 0.0), "normal": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK},
			{"point": Vector3(0.0, -bounds.y, 0.0), "normal": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK},
			{"point": Vector3(bounds.x, 0.0, 0.0), "normal": Vector3.RIGHT, "u": Vector3.UP, "v": Vector3.BACK},
			{"point": Vector3(-bounds.x, 0.0, 0.0), "normal": Vector3.RIGHT, "u": Vector3.UP, "v": Vector3.BACK},
			{"point": Vector3(0.0, 0.0, bounds.z), "normal": Vector3.BACK, "u": Vector3.RIGHT, "v": Vector3.UP},
			{"point": Vector3(0.0, 0.0, -bounds.z), "normal": Vector3.BACK, "u": Vector3.RIGHT, "v": Vector3.UP}
		]
		for slice in slices:
			var normal: Vector3 = slice["normal"]
			var u: Vector3 = slice["u"]
			var v: Vector3 = slice["v"]
			var slice_point: Vector3 = slice["point"]
			var delta := (slice_point - center).dot(normal)
			if absf(delta) >= shell_radius:
				continue
			var ring_radius := sqrt(maxf(shell_radius * shell_radius - delta * delta, 0.0))
			var ring_center := center + normal * delta
			var preferred := radial_offset - normal * radial_offset.dot(normal)
			if preferred.length_squared() > 0.000001:
				preferred = preferred.normalized()
			else:
				preferred = u
			for direction_index in range(33):
				var direction: Vector3
				if direction_index == 0:
					direction = preferred
				else:
					var angle := float(direction_index - 1) * TAU / 32.0
					direction = u * cos(angle) + v * sin(angle)
				var candidate := _spatial(ring_center + direction * ring_radius)
				if normal.y != 0.0:
					candidate.y = slice_point.y
				elif normal.x != 0.0:
					candidate.x = slice_point.x
				else:
					candidate.z = slice_point.z
				if not _fits_destination_bounds(candidate, bounds) or not _outside_destination_spheres(candidate, ship_radius, obstacles):
					continue
				var score := candidate.distance_squared_to(desired)
				if score < best_score:
					best = candidate
					best_score = score
	return best

func _destination_safe_radius(obstacle: Dictionary, ship_radius: float) -> float:
	var obstacle_radius := float(obstacle.get("radius", 0.0))
	var margin := float(config.get("obstacle_margin", 0.0))
	var ship_factor := float(config.get("ship_collision_radius_factor", 0.0))
	var lookahead := maxf(float(config.get("obstacle_lookahead", 0.0)), 0.0)
	return maxf(obstacle_radius + margin + ship_radius * ship_factor, obstacle_radius + margin + lookahead)

func _outside_destination_spheres(point: Vector3, ship_radius: float, obstacles: Array[Dictionary]) -> bool:
	for obstacle in obstacles:
		var center: Vector3 = obstacle.get("position", Vector3.ZERO)
		if point.distance_to(center) < _destination_safe_radius(obstacle, ship_radius) - 0.0001:
			return false
	return true

func _clamp_to_destination_bounds(value: Vector3, bounds: Vector3) -> Vector3:
	return _spatial(Vector3(
		clampf(value.x, -bounds.x, bounds.x),
		clampf(value.y, -bounds.y, bounds.y),
		clampf(value.z, -bounds.z, bounds.z)
	))

func _fits_destination_bounds(point: Vector3, bounds: Vector3) -> bool:
	return absf(point.x) <= bounds.x and absf(point.y) <= bounds.y and absf(point.z) <= bounds.z

## Identity on nonzero y; canonicalizes zero y to +0.0 just like the legacy
## _flat() constructor did so planar hashes (including -0.0) never drift.
func _spatial(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z) if value.y == 0.0 else value

func _flat(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)
