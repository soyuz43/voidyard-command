extends RefCounted

## Pure smoke checks for the 3D battlespace motion, order-y serialization,
## altitude gesture math, camera pitch limits, and AI altitude doctrine.
## Autoload-free: safe to run from smoke_test.gd (SceneTree --script).

const SteeringComponentScript = preload("res://scripts/combat/components/steering_component.gd")
const FormationGroupScript = preload("res://scripts/combat/components/formation_group.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const RtsCameraScript = preload("res://scripts/combat/rts_camera.gd")
const AltitudeOrderScript = preload("res://scripts/combat/altitude_order.gd")
const AICommanderScript = preload("res://scripts/combat/ai_commander.gd")

static func run(combat: Dictionary, check_fn: Callable) -> void:
	_check_half_y_and_order_serialization(combat, check_fn)
	_check_planar_exact_degeneration(combat, check_fn)
	_check_3d_steering_and_spheres(combat, check_fn)
	_check_formation_altitude(combat, check_fn)
	_check_altitude_gesture_math(combat, check_fn)
	_check_camera_pitch_and_orbit(combat, check_fn)
	_check_ai_altitude_doctrine(combat, check_fn)

static func _check_half_y_and_order_serialization(combat: Dictionary, check_fn: Callable) -> void:
	var arenas_doc: Dictionary = _load_json("res://data/arenas.json")
	var arena: Dictionary = arenas_doc.get("arenas", {}).get("default_arena", {})
	var rules: Dictionary = arena.get("capital_spawn_rules", {})
	check_fn.call(float(arena.get("half_y", -1.0)) == 0.0 and float(rules.get("half_y", 0.0)) == 100.0, "half_y defaults to 0 on small arena and is 100 base on capital rules.")

	var queue = OrderQueueComponentScript.new()
	queue.issue(OrderQueueComponentScript.TYPE_MOVE, {"position": Vector3(12.0, 34.5, -8.0)}, false, 10)
	queue.issue(OrderQueueComponentScript.TYPE_ATTACK_MOVE, {"position": Vector3(-4.0, -22.25, 18.0)}, true, 11)
	queue.issue(OrderQueueComponentScript.TYPE_GUARD, {"position": Vector3(1.0, 17.0, 3.0)}, true, 12)
	queue.issue(OrderQueueComponentScript.TYPE_HOLD_POSITION, {"position": Vector3(2.0, -9.5, 4.0)}, true, 13)
	check_fn.call(
		is_equal_approx(float((queue.orders[0].get("position", Vector3.ZERO) as Vector3).y), 34.5)
		and is_equal_approx(float((queue.orders[1].get("position", Vector3.ZERO) as Vector3).y), -22.25)
		and is_equal_approx(float((queue.orders[3].get("position", Vector3.ZERO) as Vector3).y), -9.5),
		"Queued move/attack-move/guard/hold orders store destination y."
	)
	check_fn.call(
		is_equal_approx(float((queue.preview()[1].get("position", Vector3.ZERO) as Vector3).y), -22.25)
		and is_equal_approx(float((queue.waypoints()[2].get("position", Vector3.ZERO) as Vector3).y), 17.0),
		"Order preview and waypoint entries expose 3D positions with y."
	)
	var serialized: Array = JSON.parse_string(JSON.stringify(queue.serialize_orders()))
	var restored = OrderQueueComponentScript.new()
	restored.restore_orders(serialized)
	check_fn.call(
		restored.orders.size() == 4
		and var_to_bytes(restored.orders[0]["position"]) == var_to_bytes(Vector3(12.0, 34.5, -8.0))
		and var_to_bytes(restored.orders[1]["position"]) == var_to_bytes(Vector3(-4.0, -22.25, 18.0))
		and var_to_bytes(restored.orders[3]["position"]) == var_to_bytes(Vector3(2.0, -9.5, 4.0))
		and int(restored.orders[3].get("id", 0)) == int(queue.orders[3].get("id", -1)),
		"Order-y JSON serialization round-trips position Vector3 bytes including y and preserves order ids."
	)
	restored.cancel_last()
	check_fn.call(
		restored.orders.size() == 3 and is_equal_approx(float((restored.orders[2]["position"] as Vector3).y), 17.0),
		"Cancel last removes the altitude order and preserves earlier queued y values."
	)
	var point_dict: Dictionary = OrderQueueComponentScript.serialize_order_point(Vector3(-7.25, 41.75, 19.5))
	check_fn.call(
		var_to_bytes(OrderQueueComponentScript.deserialize_order_point(point_dict)) == var_to_bytes(Vector3(-7.25, 41.75, 19.5))
		and is_equal_approx(float(point_dict.get("y", 0.0)), 41.75),
		"Standalone order point serializer stores explicit x/y/z and round-trips y."
	)

static func _check_planar_exact_degeneration(combat: Dictionary, check_fn: Callable) -> void:
	var cfg: Dictionary = combat.get("steering", {})
	var steering = SteeringComponentScript.new()
	steering.setup(cfg)
	var all_byte_exact := true
	var all_positive_zero := true
	var neighbors_sets: Array = [
		[
			{"position": Vector3(3.0, 0.0, -2.0), "radius": 3.0, "velocity": Vector3(4.0, 0.0, -1.0), "ally": true, "tie_angle": 0.4},
			{"position": Vector3(-5.0, 0.0, 1.0), "radius": 2.5, "velocity": Vector3(-2.0, 0.0, 5.0), "ally": false, "tie_angle": 1.9}
		],
		[
			# Exact coincidence exercises the deterministic tie_angle branch.
			{"position": Vector3.ZERO, "radius": 4.0, "velocity": Vector3.ZERO, "ally": true, "tie_angle": 0.73}
		]
	]
	var obstacle_sets: Array = [
		[{"position": Vector3(0.0, 0.0, -12.0), "radius": 4.5}, {"position": Vector3(3.0, 0.0, -5.0), "radius": 2.0}],
		[{"position": Vector3(0.0, 0.0, -12.0), "radius": 5.0}]
	]
	var idx := 0
	for neighbors in neighbors_sets:
		for obstacles in obstacle_sets:
			var typed_neighbors: Array[Dictionary] = []
			typed_neighbors.assign(neighbors)
			var typed_obstacles: Array[Dictionary] = []
			typed_obstacles.assign(obstacles)
			for offset in [Vector3.ZERO, Vector3(2.0, 0.0, -1.0), Vector3(-7.0, 0.0, 4.0)]:
				var pos: Vector3 = Vector3(1.5, 0.0, -3.5) + offset
				var vel := Vector3(2.5, 0.0, -4.25)
				var targets := [Vector3(18.0, 0.0, -25.0), Vector3(1.5, 0.0, -3.5), Vector3(-20.0, 0.0, 10.0)]
				for target in targets:
					idx += 1
					var seek_expected := _legacy_seek(pos, target, 14.0)
					var arrive_expected := _legacy_arrive(cfg, pos, target, 14.0)
					var sep_expected := _legacy_separation(cfg, pos, 3.0, typed_neighbors, false)
					var push_expected := _legacy_separation(cfg, pos, 3.0, typed_neighbors, true)
					var avoid_expected := _legacy_avoidance(cfg, pos, seek_expected, typed_obstacles)
					var res: Dictionary = steering.compute_velocity(1.0 / 60.0, pos, vel, arrive_expected, 14.0, 3.0, typed_neighbors, typed_obstacles, Vector3(5.0, 0.0, -9.0), idx % 2 == 0, Vector3(2.0, 0.0, -3.0), 0.8)
					var expected_res := _legacy_compute_velocity(cfg, 1.0 / 60.0, pos, vel, arrive_expected, 14.0, 3.0, typed_neighbors, typed_obstacles, Vector3(5.0, 0.0, -9.0), idx % 2 == 0, Vector3(2.0, 0.0, -3.0), 0.8)
					for pair in [
						[steering.seek(pos, target, 14.0), seek_expected],
						[steering.arrive(pos, target, 14.0), arrive_expected],
						[steering.separation(pos, 3.0, typed_neighbors), sep_expected],
						[steering.separation_displacement(pos, 3.0, typed_neighbors), push_expected],
						[steering.obstacle_avoidance(pos, seek_expected, typed_obstacles), avoid_expected],
						[steering.resolve_obstacle_overlap(pos + offset * 2.0, 3.0, typed_obstacles), _legacy_resolve_obstacle(cfg, pos + offset * 2.0, 3.0, typed_obstacles, false)],
						[steering.resolve_destination_overlap(pos + offset * 2.0, 3.0, typed_obstacles), _legacy_resolve_obstacle(cfg, pos + offset * 2.0, 3.0, typed_obstacles, true)]
					]:
						var a: Vector3 = pair[0]
						var b: Vector3 = pair[1]
						if var_to_bytes(a) != var_to_bytes(b):
							all_byte_exact = false
						if var_to_bytes(a.y) != var_to_bytes(0.0):
							all_positive_zero = false
					for key in ["velocity", "target_velocity", "desired_velocity", "separation", "cohesion", "alignment", "avoidance", "overlap_push"]:
						var va: Vector3 = res.get(key, Vector3.ZERO)
						var vb: Vector3 = expected_res.get(key, Vector3.ZERO)
						if var_to_bytes(va) != var_to_bytes(vb):
							all_byte_exact = false
						if var_to_bytes(va.y) != var_to_bytes(0.0):
							all_positive_zero = false
	check_fn.call(all_byte_exact, "Exact planar degeneration: every steering method and compute_velocity output matches legacy planar Vector3 bytes bit-for-bit.")
	check_fn.call(all_positive_zero, "Planar zero y components stay canonical +0.0 through add/mul/normalize (no -0.0, no cross-product leakage).")

static func _check_3d_steering_and_spheres(combat: Dictionary, check_fn: Callable) -> void:
	var steering = SteeringComponentScript.new()
	steering.setup(combat.get("steering", {}))
	var up_seek: Vector3 = steering.seek(Vector3.ZERO, Vector3(0.0, 50.0, 0.0), 10.0)
	check_fn.call(up_seek.is_equal_approx(Vector3(0.0, 10.0, 0.0)), "Seek generalizes straight up along +y at max speed.")
	var above_arrive: Vector3 = steering.arrive(Vector3(5.0, 0.0, 5.0), Vector3(5.0, 40.0, 5.0), 10.0)
	var planar_above_arrive: Vector3 = steering.arrive(Vector3(5.0, 0.0, 5.0), Vector3(5.0, 0.0, 5.0), 10.0)
	check_fn.call(above_arrive.y > 0.0 and planar_above_arrive.length() == 0.0, "Arrive is 3D: target directly overhead produces climb velocity where planar arrival returned zero.")
	var slow_above: Vector3 = steering.arrive(Vector3.ZERO, Vector3(0.0, 4.0, 0.0), 20.0)
	check_fn.call(slow_above.y > 0.0 and slow_above.y < 20.0, "Arrive slowdown radius applies along vertical distance.")

	var sep_up: Vector3 = steering.separation(Vector3.ZERO, 3.0, [{"position": Vector3(0.0, 2.0, 0.0), "radius": 3.0}])
	check_fn.call(sep_up.y < 0.0 and absf(sep_up.x) < 0.0001 and absf(sep_up.z) < 0.0001, "Separation pushes purely down when a neighbor is directly overhead.")
	var coh_up: Vector3 = steering.cohesion(Vector3.ZERO, [{"position": Vector3(0.0, 20.0, 0.0), "ally": true}])
	check_fn.call(coh_up.y > 0.0 and absf(coh_up.x) < 0.0001, "Cohesion pulls vertically toward elevated ally centroid.")
	var align_3d: Vector3 = steering.alignment(Vector3.ZERO, [{"velocity": Vector3(0.0, 6.0, 0.0), "ally": true}])
	check_fn.call(align_3d.is_equal_approx(Vector3.UP), "Alignment returns 3D unit velocity direction (+y).")

	# Sphere avoidance: obstacle sphere sits below the straight -z ray; path should push away (+y).
	var avoid_up: Vector3 = steering.obstacle_avoidance(Vector3(0.0, 10.0, 0.0), Vector3(0.0, 0.0, -20.0), [{"position": Vector3(0.0, 5.0, -10.0), "radius": 4.0}])
	check_fn.call(avoid_up.y > 0.0, "Obstacle avoidance resolves vertically in 3D away from a sphere below the path.")

	# Hard sphere resolution: a point above a sphere pushes straight up out of the sphere (never flattened to y=0).
	var sphere_center := Vector3(20.0, 50.0, -30.0)
	var above_inside := Vector3(20.0, 53.0, -30.0)
	var hard_corrected: Vector3 = steering.resolve_obstacle_overlap(above_inside, 3.0, [{"position": sphere_center, "radius": 5.0}])
	var hard_safe := 5.0 + float(combat.get("steering", {}).get("obstacle_margin", 2.2)) + 3.0 * float(combat.get("steering", {}).get("ship_collision_radius_factor", 0.35))
	check_fn.call(
		hard_corrected.y > above_inside.y and hard_corrected.distance_to(sphere_center) >= hard_safe - 0.001 and absf(hard_corrected.x - sphere_center.x) < 0.0001,
		"Hard obstacle resolution projects out of a 3D sphere along the 3D radial normal."
	)
	var dest_corrected: Vector3 = steering.resolve_destination_overlap(Vector3(20.0, 52.0, -30.0), 3.0, [{"position": sphere_center, "radius": 5.0}])
	var lookahead := float(combat.get("steering", {}).get("obstacle_lookahead", 12.0))
	var dest_safe := maxf(hard_safe, 5.0 + float(combat.get("steering", {}).get("obstacle_margin", 2.2)) + lookahead)
	check_fn.call(
		dest_corrected.y > 52.0 and dest_corrected.distance_to(sphere_center) >= dest_safe - 0.001,
		"Destination projection pushes 3D destinations outside the obstacle avoidance sphere."
	)

	# Acceleration and max speed bounds hold in 3D.
	var cv: Dictionary = steering.compute_velocity(0.1, Vector3.ZERO, Vector3(2.0, 0.0, 0.0), Vector3(0.0, 30.0, 0.0), 30.0, 3.0, [], [])
	var vel_out: Vector3 = cv.get("velocity", Vector3.ZERO)
	check_fn.call(vel_out.y > 0.0 and vel_out.length() <= 30.0 + 0.001, "compute_velocity integrates a 3D velocity vector within max_speed.")

class DummyMember:
	extends RefCounted
	var max_speed: float = 10.0
	var alive: bool = true
	var engaged: bool = false
	var hull: Dictionary = {}

static func _check_formation_altitude(combat: Dictionary, check_fn: Callable) -> void:
	var template: Dictionary = combat.get("formations", {}).get("templates", {}).get("line", {})
	var group = FormationGroupScript.new()
	group.setup(7, [DummyMember.new(), DummyMember.new()], Vector3(-10.0, 30.0, 20.0), Vector3(20.0, 90.0, -40.0), Vector3(0.5, 0.0, -1.0), "line", template, FormationGroupScript.MODE_MOVE, combat.get("simulation", {}), combat.get("steering", {}), combat.get("formations", {}))
	var slots_horizontal := true
	for offset in group.get_slot_offsets():
		if absf((offset as Vector3).y) > 0.000001:
			slots_horizontal = false
	check_fn.call(
		slots_horizontal and is_equal_approx(group.anchor.y, 30.0) and is_equal_approx(group.destination.y, 90.0)
		and is_equal_approx(group.slot_target(0).y, group.anchor.y),
		"Formation translates horizontal template slots to anchor altitude and starts at start_anchor.y."
	)
	var saw_positive_anchor_vy := false
	for i in range(600):
		group.tick(1.0 / 60.0)
		if group.anchor_velocity.y > 0.0:
			saw_positive_anchor_vy = true
	check_fn.call(group.arrived and group.anchor.distance_to(Vector3(20.0, 90.0, -40.0)) < 0.001 and saw_positive_anchor_vy, "Formation anchor travels in 3D (including vertical anchor velocity) and arrives at altitude.")

	var planar_group = FormationGroupScript.new()
	var start_anchor := Vector3(-14.0, 0.0, 28.0)
	var destination := Vector3(22.0, 0.0, -18.0)
	planar_group.setup(8, [DummyMember.new(), DummyMember.new()], start_anchor, destination, Vector3(0.4, 0.0, -1.0), "line", template, FormationGroupScript.MODE_MOVE, combat.get("simulation", {}), combat.get("steering", {}), combat.get("formations", {}))
	var sim_cfg: Dictionary = combat.get("simulation", {})
	var steer_cfg: Dictionary = combat.get("steering", {})
	var arrival_radius := maxf(float(sim_cfg.get("arrival_radius", 0.0)), float(steer_cfg.get("arrival_radius", 0.0)))
	var legacy_anchor := Vector3(start_anchor.x, 0.0, start_anchor.z)
	var legacy_dest := Vector3(destination.x, 0.0, destination.z)
	var legacy_arrived := legacy_anchor.distance_to(legacy_dest) <= arrival_radius
	var legacy_anchor_v := Vector3.ZERO
	var group_exact := true
	for i in range(600):
		var hold: bool = i % 97 == 0
		planar_group.tick(1.0 / 60.0, hold)
		if legacy_arrived or hold or planar_group.speed <= 0.0:
			legacy_anchor_v = Vector3.ZERO
		else:
			var offset := Vector3(legacy_dest.x - legacy_anchor.x, 0.0, legacy_dest.z - legacy_anchor.z)
			var distance := offset.length()
			if distance <= arrival_radius:
				legacy_anchor = legacy_dest
				legacy_arrived = true
				legacy_anchor_v = Vector3.ZERO
			else:
				var direction := offset / distance
				var step := minf(float(planar_group.speed) * (1.0 / 60.0), distance)
				legacy_anchor += direction * step
				legacy_anchor_v = direction * float(planar_group.speed)
				if Vector3(legacy_dest.x - legacy_anchor.x, 0.0, legacy_dest.z - legacy_anchor.z).length() <= arrival_radius:
					legacy_anchor = legacy_dest
					legacy_arrived = true
					legacy_anchor_v = Vector3.ZERO
		if var_to_bytes(planar_group.anchor) != var_to_bytes(legacy_anchor) or var_to_bytes(planar_group.anchor_velocity) != var_to_bytes(legacy_anchor_v) or planar_group.arrived != legacy_arrived or planar_group.slot_target(0).y != 0.0:
			group_exact = false
	check_fn.call(group_exact and legacy_anchor.distance_to(start_anchor) > 10.0, "Planar formation anchor motion is bit-identical to legacy XZ tick (non-vacuous moving anchor) and slot y stays +0.0.")

static func _check_altitude_gesture_math(_combat: Dictionary, check_fn: Callable) -> void:
	var threshold := 24.0
	check_fn.call(
		not AltitudeOrderScript.is_altitude_drag(Vector2(500.0, 400.0), Vector2(520.0, 377.0), threshold, 100.0)
		and AltitudeOrderScript.is_altitude_drag(Vector2(500.0, 400.0), Vector2(505.0, 376.0), threshold, 100.0)
		and AltitudeOrderScript.is_altitude_drag(Vector2(500.0, 400.0), Vector2(495.0, 424.0), threshold, 100.0)
		and not AltitudeOrderScript.is_altitude_drag(Vector2(500.0, 400.0), Vector2(500.0, 200.0), threshold, 0.0),
		"Altitude gesture threshold triggers at ±threshold_px only when arena half_y > 0."
	)
	check_fn.call(
		is_equal_approx(AltitudeOrderScript.altitude_from_drag(400.0, 300.0, 2.0, 100.0), 100.0)
		and is_equal_approx(AltitudeOrderScript.altitude_from_drag(400.0, 320.0, 2.0, 500.0), 160.0)
		and is_equal_approx(AltitudeOrderScript.altitude_from_drag(400.0, 600.0, 2.0, 100.0), -100.0)
		and AltitudeOrderScript.altitude_from_drag(400.0, 100.0, 2.0, 0.0) == 0.0,
		"Altitude drag maps upward screen drag to +y, downward to -y, clamps to ±half_y, and yields 0 for half_y=0."
	)
	check_fn.call(
		AltitudeOrderScript.clamp_altitude(999.0, 50.0) == 50.0
		and AltitudeOrderScript.clamp_altitude(-999.0, 50.0) == -50.0
		and AltitudeOrderScript.clamp_altitude(50.0, 0.0) == 0.0
		and AltitudeOrderScript.destination_with_altitude(Vector3(12.0, 0.0, -8.0), 200.0, 60.0).is_equal_approx(Vector3(12.0, 60.0, -8.0)),
		"Altitude clamp and 3D destination construction preserve ground x/z and clamp y to ±half_y."
	)

static func _check_camera_pitch_and_orbit(combat: Dictionary, check_fn: Callable) -> void:
	var cam = RtsCameraScript.new()
	cam.configure(combat.get("camera", {}), 70.0, 55.0)
	var min_p := deg_to_rad(float(combat.get("camera", {}).get("pitch_min_deg", 5.0)))
	var max_p := deg_to_rad(float(combat.get("camera", {}).get("pitch_max_deg", 85.0)))
	check_fn.call(
		is_equal_approx(cam.pitch, deg_to_rad(60.0)) and is_equal_approx(cam.pitch_min_deg, 5.0) and is_equal_approx(cam.pitch_max_deg, 85.0)
		and is_equal_approx(cam.distance, float(combat.get("camera", {}).get("distance", 116.0))),
		"Camera configure loads pitch clamp 5-85 deg and keeps default 60 deg pitch preset and distance unchanged."
	)
	cam.orbit(Vector2(0.0, -100000.0))
	var clamped_high: bool = is_equal_approx(cam.pitch, max_p)
	cam.orbit(Vector2(0.0, 200000.0))
	var clamped_low: bool = is_equal_approx(cam.pitch, min_p)
	check_fn.call(clamped_high and clamped_low, "Camera orbit() clamps pitch to configured min/max degrees.")
	var yaw_before: float = cam.yaw
	cam.orbit(Vector2(100.0, 0.0))
	check_fn.call(not is_equal_approx(cam.yaw, yaw_before) and is_equal_approx(cam.pitch, min_p), "Camera Alt+MMB horizontal orbit changes yaw without altering clamped pitch.")
	cam.pitch_by_degrees(500.0)
	var pb_high: bool = is_equal_approx(cam.pitch, max_p)
	cam.pitch_by_degrees(-500.0)
	var pb_low: bool = is_equal_approx(cam.pitch, min_p)
	check_fn.call(pb_high and pb_low, "Camera pitch_by_degrees clamps R/F pitch steps to pitch_min/max.")
	cam.configure({"pitch_min_deg": 10.0, "pitch_max_deg": 70.0, "distance": 50.0}, 70.0, 55.0)
	cam.set_pitch(deg_to_rad(75.0))
	check_fn.call(is_equal_approx(cam.pitch, deg_to_rad(70.0)), "Custom data-driven camera pitch bounds are respected by set_pitch.")
	cam.free()

static func _check_ai_altitude_doctrine(combat: Dictionary, check_fn: Callable) -> void:
	var cfg: Dictionary = combat.get("ai_commander", {})
	var off_in_planar: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3.ZERO, Vector3(0.0, 80.0, 0.0), 0.0, 300.0, cfg)
	check_fn.call(not bool(off_in_planar.get("issue", true)), "AI altitude doctrine is gated off for half_y=0 arenas.")
	var enabled_cfg := cfg.duplicate(true)
	enabled_cfg["altitude_enabled"] = true
	var explicit_disabled_cfg := enabled_cfg.duplicate(true)
	explicit_disabled_cfg["altitude_enabled"] = false
	var explicit_disabled: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3.ZERO, Vector3(0.0, 80.0, 0.0), 200.0, 300.0, explicit_disabled_cfg)
	check_fn.call(not bool(explicit_disabled.get("issue", true)), "AI altitude doctrine respects altitude_enabled=false.")

	# Same XZ as ship, far above: horizontal distance = 0 but 3D distance ~900 > sensor_range 300.
	var far_vertical: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 900.0, 0.0), 1200.0, 300.0, enabled_cfg)
	check_fn.call(
		not bool(far_vertical.get("issue", true)) and str(far_vertical.get("reason", "")) == "target_outside_3d_sensor_envelope"
		and float(far_vertical.get("distance_3d", 0.0)) > 850.0,
		"AI commander evaluates 3D distances (target directly overhead 900 m away is outside 300 m sensor envelope)."
	)
	var climb: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3(10.0, 0.0, 20.0), Vector3(12.0, 80.0, 18.0), 200.0, 300.0, enabled_cfg)
	var dive: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3(10.0, 50.0, 20.0), Vector3(12.0, -60.0, 18.0), 200.0, 300.0, enabled_cfg)
	check_fn.call(
		bool(climb.get("issue", false)) and float((climb["destination"] as Vector3).y) > 0.0 and (climb["destination"] as Vector3).y <= 200.0
		and bool(dive.get("issue", false)) and float((dive["destination"] as Vector3).y) < 50.0 and (dive["destination"] as Vector3).y >= -200.0,
		"AI altitude doctrine issues destinations toward target altitude band within ±half_y for climb and dive."
	)
	var repeat_check: Dictionary = AICommanderScript.evaluate_altitude_destination(Vector3(10.0, 0.0, 20.0), Vector3(12.0, 80.0, 18.0), 200.0, 300.0, enabled_cfg)
	check_fn.call(str(climb) == str(repeat_check), "AI altitude doctrine evaluation is deterministic (identical inputs -> identical dictionary).")

static func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	return JSON.parse_string(text)

# --- Literal legacy planar reference math (verbatim formulas from pre-3D steering) ---

static func _lp_flat(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)

static func _legacy_seek(position: Vector3, target: Vector3, max_speed: float) -> Vector3:
	var offset := _lp_flat(target - position)
	var distance := offset.length()
	if distance <= 0.0001 or max_speed <= 0.0:
		return Vector3.ZERO
	return (offset / distance) * max_speed

static func _legacy_arrive(config: Dictionary, position: Vector3, target: Vector3, max_speed: float) -> Vector3:
	if max_speed <= 0.0:
		return Vector3.ZERO
	var offset := _lp_flat(target - position)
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

static func _legacy_separation(config: Dictionary, position: Vector3, self_radius: float, neighbors: Array[Dictionary], displacement: bool) -> Vector3:
	var result := Vector3.ZERO
	var padding := float(config.get("separation_padding", 0.0))
	var radius_weight := float(config.get("radius_weight", 0.0))
	for neighbor in neighbors:
		var other_position: Vector3 = neighbor.get("position", Vector3.ZERO)
		var other_radius := float(neighbor.get("radius", 0.0))
		var desired := padding + (self_radius + other_radius) * radius_weight
		if desired <= 0.0:
			continue
		var offset := _lp_flat(position - other_position)
		var distance := offset.length()
		if distance >= desired:
			continue
		if distance <= 0.0001:
			var angle := float(neighbor.get("tie_angle", 0.0))
			offset = Vector3(cos(angle), 0.0, sin(angle))
			distance = 1.0
		if displacement:
			result += (offset / maxf(distance, 0.0001)) * (desired - distance)
		else:
			var strength := (desired - distance) / desired
			result += (offset / maxf(distance, 0.0001)) * strength
	return result

static func _legacy_cohesion_toward(config: Dictionary, position: Vector3, target: Vector3) -> Vector3:
	var offset := _lp_flat(target - position)
	var distance := offset.length()
	var neighbor_radius := maxf(float(config.get("neighbor_radius", 0.0)), 0.0001)
	if distance <= 0.0001:
		return Vector3.ZERO
	return (offset / distance) * clampf(distance / neighbor_radius, 0.0, 1.0)

static func _legacy_cohesion(position: Vector3, neighbors: Array[Dictionary], config: Dictionary) -> Vector3:
	var center := Vector3.ZERO
	var count := 0
	for neighbor in neighbors:
		if not bool(neighbor.get("ally", true)):
			continue
		center += _lp_flat(neighbor.get("position", Vector3.ZERO))
		count += 1
	if count == 0:
		return Vector3.ZERO
	center /= float(count)
	return _legacy_cohesion_toward(config, position, center)

static func _legacy_alignment(current_velocity: Vector3, neighbors: Array[Dictionary]) -> Vector3:
	var average := Vector3.ZERO
	var count := 0
	for neighbor in neighbors:
		if not bool(neighbor.get("ally", true)):
			continue
		average += _lp_flat(neighbor.get("velocity", Vector3.ZERO))
		count += 1
	if count == 0:
		return Vector3.ZERO
	average /= float(count)
	if average.length_squared() <= 0.0001:
		return Vector3.ZERO
	return average.normalized()

static func _legacy_avoidance(config: Dictionary, position: Vector3, desired_velocity: Vector3, obstacles: Array[Dictionary]) -> Vector3:
	var desired_speed := desired_velocity.length()
	var lookahead := maxf(float(config.get("obstacle_lookahead", 0.0)), 0.0)
	var margin := maxf(float(config.get("obstacle_margin", 0.0)), 0.0)
	var result := Vector3.ZERO
	for obstacle in obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var safe_radius := float(obstacle.get("radius", 0.0)) + margin
		var away := _lp_flat(position - obstacle_position)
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
		var to_obstacle := _lp_flat(obstacle_position - position)
		var forward_distance := to_obstacle.dot(direction)
		if forward_distance <= 0.0 or forward_distance > lookahead:
			continue
		var closest := position + direction * forward_distance
		var lateral := _lp_flat(closest - obstacle_position)
		var lateral_distance := lateral.length()
		if lateral_distance >= safe_radius:
			continue
		var side := Vector3(-direction.z, 0.0, direction.x).normalized()
		if lateral.dot(side) < 0.0:
			side = -side
		var strength := (safe_radius - lateral_distance) / maxf(safe_radius, 0.0001)
		result += side * strength
	return result

static func _legacy_resolve_obstacle(config: Dictionary, position: Vector3, ship_radius: float, obstacles: Array[Dictionary], destination: bool) -> Vector3:
	var corrected := _lp_flat(position)
	var margin := float(config.get("obstacle_margin", 0.0))
	var ship_factor := float(config.get("ship_collision_radius_factor", 0.0))
	var lookahead := maxf(float(config.get("obstacle_lookahead", 0.0)), 0.0)
	for obstacle in obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var obstacle_radius := float(obstacle.get("radius", 0.0))
		var safe_radius := 0.0
		if destination:
			var hard_radius := obstacle_radius + margin + ship_radius * ship_factor
			var avoidance_radius := obstacle_radius + margin + lookahead
			safe_radius = maxf(hard_radius, avoidance_radius)
		else:
			safe_radius = obstacle_radius + margin + ship_radius * ship_factor
		var offset := _lp_flat(corrected - obstacle_position)
		var distance := offset.length()
		if distance < safe_radius:
			if distance <= 0.0001:
				offset = Vector3.RIGHT
				distance = 1.0
			corrected = _lp_flat(obstacle_position + (offset / distance) * safe_radius)
	return corrected

static func _legacy_compute_velocity(
		config: Dictionary, delta: float, position: Vector3, current_velocity: Vector3,
		desired_velocity: Vector3, max_speed: float, self_radius: float,
		neighbors: Array[Dictionary], obstacles: Array[Dictionary],
		formation_centroid: Vector3, formation_active: bool,
		formation_velocity: Vector3, formation_cohesion: float
	) -> Dictionary:
	var sep := _legacy_separation(config, position, self_radius, neighbors, false)
	var coh := Vector3.ZERO
	var cohesion_scale := 1.0
	if formation_active:
		coh = _legacy_cohesion_toward(config, position, formation_centroid)
		cohesion_scale = maxf(formation_cohesion, 0.0)
	else:
		coh = _legacy_cohesion(position, neighbors, config)
	var align := Vector3.ZERO
	if formation_active and formation_velocity.length_squared() > 0.0001:
		align = _lp_flat(formation_velocity).normalized()
	else:
		align = _legacy_alignment(current_velocity, neighbors)
	var avoid := _legacy_avoidance(config, position, desired_velocity, obstacles)
	var overlap_push := _legacy_separation(config, position, self_radius, neighbors, true)
	var neighbor_speed := max_speed
	var raw_target := _lp_flat(desired_velocity)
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
		next_velocity = _lp_flat(current_velocity + velocity_delta)
		if next_velocity.length() > max_speed:
			next_velocity = next_velocity.normalized() * max_speed
	return {
		"velocity": next_velocity,
		"desired_velocity": _lp_flat(desired_velocity),
		"separation": sep,
		"cohesion": coh,
		"alignment": align,
		"avoidance": avoid,
		"overlap_push": overlap_push,
		"target_velocity": raw_target
	}
