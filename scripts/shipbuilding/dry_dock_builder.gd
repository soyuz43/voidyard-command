class_name DryDockBuilder
extends RefCounted

const DATA_PATH := "res://data/dry_dock.json"
const PREFAB_PATH := "res://scenes/drydock/dry_dock.tscn"

static var _cache: Dictionary = {}

static func load_config(force_reload: bool = false) -> Dictionary:
	if (force_reload or _cache.is_empty()) and FileAccess.file_exists(DATA_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if parsed is Dictionary:
			_cache = parsed
	return _cache

static func config_float(source: Dictionary, key: String, path: String) -> float:
	if not source.has(key):
		push_error("Missing %s.%s in data/dry_dock.json." % [path, key])
		return 0.0
	return float(source[key])

static func config_int(source: Dictionary, key: String, path: String) -> int:
	if not source.has(key):
		push_error("Missing %s.%s in data/dry_dock.json." % [path, key])
		return 0
	return int(source[key])

static func config_string(source: Dictionary, key: String, path: String) -> String:
	if not source.has(key):
		push_error("Missing %s.%s in data/dry_dock.json." % [path, key])
		return ""
	return str(source[key])

static func config_bool(source: Dictionary, key: String, path: String) -> bool:
	if not source.has(key):
		push_error("Missing %s.%s in data/dry_dock.json." % [path, key])
		return false
	return bool(source[key])

static func config_array(source: Dictionary, key: String, path: String) -> Array:
	if not source.has(key) or not (source[key] is Array):
		push_error("Missing or invalid %s.%s array in data/dry_dock.json." % [path, key])
		return []
	return source[key]

static func config_dictionary(source: Dictionary, key: String, path: String) -> Dictionary:
	if not source.has(key) or not (source[key] is Dictionary):
		push_error("Missing or invalid %s.%s object in data/dry_dock.json." % [path, key])
		return {}
	return source[key]

static func config_vector3(source: Dictionary, key: String, path: String) -> Vector3:
	var values := config_array(source, key, path)
	if values.size() < 3:
		push_error("Missing or invalid %s.%s vector in data/dry_dock.json." % [path, key])
		return Vector3.ZERO
	return Vector3(float(values[0]), float(values[1]), float(values[2]))

static func bounds_min_from(bounds: Variant) -> Vector3:
	if bounds is AABB:
		return (bounds as AABB).position
	if bounds is Dictionary and (bounds as Dictionary).has("bounds"):
		var inner = (bounds as Dictionary)["bounds"]
		if inner is AABB:
			return (inner as AABB).position
		if inner is Dictionary:
			return bounds_min_from(inner)
	return Vector3.ZERO

static func bounds_max_from(bounds: Variant) -> Vector3:
	if bounds is AABB:
		return (bounds as AABB).end
	if bounds is Dictionary and (bounds as Dictionary).has("bounds"):
		var inner = (bounds as Dictionary)["bounds"]
		if inner is AABB:
			return (inner as AABB).end
		if inner is Dictionary:
			return bounds_max_from(inner)
	return Vector3.ZERO

static func get_rig_bounds(config_override: Dictionary = {}) -> AABB:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var rig: Dictionary = config_dictionary(config, "rig", "dry_dock")
	var minimum := config_vector3(rig, "bounds_min", "dry_dock.rig")
	var maximum := config_vector3(rig, "bounds_max", "dry_dock.rig")
	return AABB(minimum, maximum - minimum)

static func get_work_animation_duration(config_override: Dictionary = {}) -> float:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var fixtures: Dictionary = config_dictionary(config, "fixtures", "dry_dock")
	var work_area: Dictionary = config_dictionary(fixtures, "work_area", "dry_dock.fixtures")
	return maxf(config_float(work_area, "animation_duration", "dry_dock.fixtures.work_area"), 0.01)

static func get_material_spec(group: String, config_override: Dictionary = {}) -> Dictionary:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var materials: Dictionary = config_dictionary(config, "materials", "dry_dock")
	if not materials.has(group) or not (materials[group] is Dictionary):
		push_error("Missing dry-dock material group %s." % group)
		return {}
	return materials[group]

static func make_material(group: String, config_override: Dictionary = {}) -> StandardMaterial3D:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var spec := get_material_spec(group, config)
	if spec.is_empty():
		return null
	var path := "dry_dock.materials.%s" % group
	var material := StandardMaterial3D.new()
	material.resource_name = "DryDock_%s" % group
	material.albedo_color = PaletteData.resolve_required(
		config_string(spec, "color", path), path + ".color"
	)
	material.metallic = clampf(config_float(spec, "metallic", path), 0.0, 1.0)
	material.roughness = clampf(config_float(spec, "roughness", path), 0.05, 1.0)
	var emission := config_float(spec, "emission", path)
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = emission
	return material

static func extract_ship_bounds(design: ShipDesign, shipbuilding_config: Dictionary = {}, dockside_config: Dictionary = {}) -> Dictionary:
	var dock_config: Dictionary = dockside_config if not dockside_config.is_empty() else load_config()
	var bounds_cfg: Dictionary = config_dictionary(dock_config, "ship_bounds", "dry_dock")
	var node_radius := config_float(bounds_cfg, "node_radius", "dry_dock.ship_bounds")
	var edge_radius := config_float(bounds_cfg, "edge_radius", "dry_dock.ship_bounds")
	var padding := maxf(node_radius, edge_radius)
	var min_half := config_vector3(bounds_cfg, "min_half_extents", "dry_dock.ship_bounds")
	var raw_min := Vector3(INF, INF, INF)
	var raw_max := Vector3(-INF, -INF, -INF)
	var positions: Dictionary = {}
	var found := false
	if design != null:
		for raw_node in design.nodes:
			if not (raw_node is Dictionary):
				continue
			var node: Dictionary = raw_node
			var position := SkeletonGraph.array_to_vector(node.get("pos", []))
			positions[str(node.get("id", ""))] = position
			raw_min = raw_min.min(position)
			raw_max = raw_max.max(position)
			found = true
	if not found:
		raw_min = Vector3.ZERO
		raw_max = Vector3.ZERO
	var padded_min := raw_min - Vector3.ONE * padding
	var padded_max := raw_max + Vector3.ONE * padding
	var center := (padded_min + padded_max) * 0.5
	var half := (padded_max - padded_min) * 0.5
	half = Vector3(maxf(half.x, min_half.x), maxf(half.y, min_half.y), maxf(half.z, min_half.z))
	var ship_min := center - half
	var ship_max := center + half
	var spine := _extract_spine(design, positions, raw_min, raw_max, bounds_cfg, ship_min, ship_max)
	var result := {
		"bounds": AABB(ship_min, ship_max - ship_min),
		"min": ship_min,
		"max": ship_max,
		"center": (ship_min + ship_max) * 0.5,
		"extents": ship_max - ship_min,
		"long_axis": Vector3.RIGHT,
		"spine": spine,
		"node_count": positions.size()
	}
	result["signature"] = _bounds_signature(ship_min, ship_max, spine)
	return result

static func _extract_spine(design: ShipDesign, positions: Dictionary, raw_min: Vector3, raw_max: Vector3, bounds_cfg: Dictionary, ship_min: Vector3, ship_max: Vector3) -> Dictionary:
	var band := maxf(
		(raw_max.y - raw_min.y) * config_float(bounds_cfg, "keel_band_ratio", "dry_dock.ship_bounds"),
		config_float(bounds_cfg, "keel_band_min", "dry_dock.ship_bounds")
	)
	var selected_ids: Array[String] = []
	var endpoint_min := Vector3(INF, INF, INF)
	var endpoint_max := Vector3(-INF, -INF, -INF)
	var y_sum := 0.0
	var y_count := 0
	var candidate_edges: Array[Dictionary] = []
	if design != null:
		for raw_edge in design.edges:
			if raw_edge is Dictionary:
				var edge: Dictionary = raw_edge
				var a := str(edge.get("a", ""))
				var b := str(edge.get("b", ""))
				if positions.has(a) and positions.has(b):
					candidate_edges.append(edge)
	var preferred: Array[Dictionary] = []
	for edge in candidate_edges:
		if str(edge.get("girder_type", "")) == "keel_beam":
			preferred.append(edge)
	var source_edges: Array[Dictionary] = preferred if not preferred.is_empty() else candidate_edges
	for edge in source_edges:
		var first: Vector3 = positions[str(edge.get("a", ""))]
		var second: Vector3 = positions[str(edge.get("b", ""))]
		var midpoint_y := (first.y + second.y) * 0.5
		if not preferred.is_empty() or midpoint_y <= raw_min.y + band:
			selected_ids.append(str(edge.get("id", "")))
			endpoint_min = endpoint_min.min(first).min(second)
			endpoint_max = endpoint_max.max(first).max(second)
			y_sum += midpoint_y
			y_count += 1
	if selected_ids.is_empty():
		return {
			"start": Vector3(ship_min.x, ship_min.y, ship_max.z * 0.0),
			"end": Vector3(ship_max.x, ship_min.y, ship_max.z * 0.0),
			"keel_y": ship_min.y,
			"edge_ids": selected_ids,
			"edge_count": 0,
			"source": "bounds"
		}
	selected_ids.sort()
	var keel_y := y_sum / maxf(float(y_count), 1.0)
	return {
		"start": Vector3(endpoint_min.x, keel_y, endpoint_min.z),
		"end": Vector3(endpoint_max.x, keel_y, endpoint_max.z),
		"keel_y": keel_y,
		"edge_ids": selected_ids,
		"edge_count": selected_ids.size(),
		"source": "keel_beam" if not preferred.is_empty() else "keel_band"
	}

static func solve_fixtures(ship_bounds: Variant, config_override: Dictionary = {}, work_context: Dictionary = {}) -> Dictionary:
	return _solve_core(ship_bounds, config_override, work_context)

static func generate(ship_bounds: Variant, config_override: Dictionary = {}, work_context: Dictionary = {}) -> Dictionary:
	var result := _solve_core(ship_bounds, config_override, work_context)
	var ship_aabb := _coerce_bounds(ship_bounds)
	var legacy_margin := ship_aabb.size * 0.2 + Vector3.ONE * 0.6
	result["dock_bounds"] = AABB(
		ship_aabb.position - legacy_margin,
		ship_aabb.size + legacy_margin * 2.0
	)
	result["transforms"] = []
	return result

static func _solve_core(ship_bounds: Variant, config_override: Dictionary = {}, work_context: Dictionary = {}) -> Dictionary:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var ship_aabb := _coerce_bounds(ship_bounds)
	var spine: Dictionary = {}
	if ship_bounds is Dictionary and (ship_bounds as Dictionary).has("spine") and (ship_bounds as Dictionary)["spine"] is Dictionary:
		spine = ((ship_bounds as Dictionary)["spine"] as Dictionary).duplicate(true)
	var ship_min := ship_aabb.position
	var ship_max := ship_aabb.end
	var ship_center := (ship_min + ship_max) * 0.5
	var extents := ship_max - ship_min
	var rig: Dictionary = config_dictionary(config, "rig", "dry_dock")
	var fixtures_cfg: Dictionary = config_dictionary(config, "fixtures", "dry_dock")
	var work_cfg: Dictionary = config_dictionary(fixtures_cfg, "work_area", "dry_dock.fixtures")
	var geometry_slice_margin := config_float(fixtures_cfg, "geometry_slice_margin", "dry_dock.fixtures")
	var geometry := _normalize_geometry_boxes(ship_bounds, ship_aabb)
	var rig_bounds := get_rig_bounds(config)
	var keel: Dictionary = config_dictionary(rig, "keel_rail", "dry_dock.rig")
	var side_rails: Dictionary = config_dictionary(rig, "side_rails", "dry_dock.rig")
	var rail_center := config_vector3(keel, "center", "dry_dock.rig.keel_rail")
	var rail_size := config_vector3(keel, "size", "dry_dock.rig.keel_rail")
	var rail_min_x := rail_center.x - rail_size.x * 0.5
	var rail_max_x := rail_center.x + rail_size.x * 0.5
	var rail_top_y := rail_center.y + rail_size.y * 0.5
	var work_active := bool(work_context.get("active", false))
	var work_point: Vector3 = work_context.get("point", Vector3.ZERO)
	var radius := float(work_context.get("radius", config_float(work_cfg, "retract_radius", "dry_dock.fixtures.work_area")))
	var slide_clearance := config_float(work_cfg, "slide_clearance", "dry_dock.fixtures.work_area")
	var fixtures: Array[Dictionary] = []

	var cradle_max := config_int(fixtures_cfg, "cradle_count", "dry_dock.fixtures")
	var cradle_min := config_int(fixtures_cfg, "cradle_min_count", "dry_dock.fixtures")
	var margin := clampf(
		extents.x * config_float(fixtures_cfg, "cradle_end_margin_ratio", "dry_dock.fixtures"),
		config_float(fixtures_cfg, "cradle_end_margin_min", "dry_dock.fixtures"),
		config_float(fixtures_cfg, "cradle_end_margin_max", "dry_dock.fixtures")
	)
	var cradle_span := maxf(extents.x - margin * 2.0, 0.0)
	var cradle_spacing := config_float(fixtures_cfg, "cradle_min_spacing", "dry_dock.fixtures")
	var cradle_count := clampi(int(floor(cradle_span / maxf(cradle_spacing, 0.001))) + 1, cradle_min, cradle_max)
	var cradle_cfg: Dictionary = config_dictionary(fixtures_cfg, "cradle", "dry_dock.fixtures")
	var saddle_size := config_vector3(cradle_cfg, "saddle_size", "dry_dock.fixtures.cradle")
	var cradle_clearance := config_float(cradle_cfg, "clearance", "dry_dock.fixtures.cradle")
	var min_post_height := config_float(cradle_cfg, "min_post_height", "dry_dock.fixtures.cradle")
	var max_cradle_lateral := config_float(cradle_cfg, "max_lateral_offset", "dry_dock.fixtures.cradle")
	var post_width := config_float(cradle_cfg, "post_width", "dry_dock.fixtures.cradle")
	var post_depth := config_float(cradle_cfg, "post_depth", "dry_dock.fixtures.cradle")
	for index in range(cradle_count):
		var t := 0.0 if cradle_count <= 1 else float(index) / float(cradle_count - 1)
		var station_x := clampf(lerpf(ship_min.x + margin, ship_max.x - margin, t), rail_min_x, rail_max_x)
		var retract_x := station_x
		var keel_support_y := ship_min.y
		if not spine.is_empty() and spine.has("keel_y"):
			keel_support_y = minf(ship_min.y, float(spine["keel_y"]))
		var cradle_support_z := rail_center.z
		var local_profile := _local_cradle_profile(geometry, station_x, geometry_slice_margin)
		if bool(local_profile.get("found", false)):
			keel_support_y = minf(keel_support_y, float(local_profile.get("keel_y", ship_min.y)))
			cradle_support_z = clampf(
				float(local_profile.get("support_z", rail_center.z)),
				rail_center.z - max_cradle_lateral,
				rail_center.z + max_cradle_lateral
			)
		var clamped_pad_top := keel_support_y - cradle_clearance
		var clamped_pad_center_y := clamped_pad_top - saddle_size.y * 0.5
		var cradle_anchor := Vector3(station_x, clamped_pad_center_y, cradle_support_z)
		var is_retracted := work_active and _within_work_area(work_point, cradle_anchor, radius)
		if is_retracted:
			retract_x = _retracted_x(station_x, work_point.x, index, slide_clearance, rail_min_x, rail_max_x)
		var clamped_post_height := maxf(
			clamped_pad_top - saddle_size.y - rail_top_y,
			min_post_height
		)
		var retracted_pad_center_y := rail_top_y + min_post_height + saddle_size.y * 0.5
		var clamped_pose := {
			"rail_point": Vector3(station_x, rail_top_y, rail_center.z),
			"pad_center": Vector3(station_x, clamped_pad_center_y, cradle_support_z),
			"post_height": clamped_post_height,
			"retracted": false
		}
		var retracted_pose := {
			"rail_point": Vector3(retract_x, rail_top_y, rail_center.z),
			"pad_center": Vector3(retract_x, retracted_pad_center_y, rail_center.z),
			"post_height": min_post_height,
			"retracted": true
		}
		fixtures.append({
			"id": "cradle_%02d" % index,
			"kind": "cradle",
			"index": index,
			"rail_x": station_x,
			"clamped": clamped_pose,
			"retracted_pose": retracted_pose,
			"pose": retracted_pose if is_retracted else clamped_pose,
			"is_retracted": is_retracted,
			"post_width": post_width,
			"post_depth": post_depth,
			"saddle_size": saddle_size,
			"grip_point": (retracted_pose if is_retracted else clamped_pose).get("pad_center", Vector3.ZERO)
		})

	var clamps_cfg: Dictionary = config_dictionary(fixtures_cfg, "clamps", "dry_dock.fixtures")
	var clamp_stations := config_array(clamps_cfg, "stations", "dry_dock.fixtures.clamps")
	var segment_lengths := config_array(clamps_cfg, "segment_lengths", "dry_dock.fixtures.clamps")
	var first_length := float(segment_lengths[0]) if segment_lengths.size() > 0 else 0.0
	var second_length := float(segment_lengths[1]) if segment_lengths.size() > 1 else first_length
	var station_search_radius := config_float(clamps_cfg, "station_search_radius", "dry_dock.fixtures.clamps")
	var arm_path_clearance := config_float(clamps_cfg, "arm_path_clearance", "dry_dock.fixtures.clamps")
	var arm_bend_min := config_float(clamps_cfg, "arm_bend_min", "dry_dock.fixtures.clamps")
	var arm_bend_ratio := config_float(clamps_cfg, "arm_bend_ratio", "dry_dock.fixtures.clamps")
	var arm_bend_max := config_float(clamps_cfg, "arm_bend_max", "dry_dock.fixtures.clamps")
	var arm_thickness := config_float(clamps_cfg, "arm_thickness", "dry_dock.fixtures.clamps")
	var clamp_clearance := config_float(clamps_cfg, "clearance", "dry_dock.fixtures.clamps")
	var jaw_size := config_vector3(clamps_cfg, "jaw_size", "dry_dock.fixtures.clamps")
	var carriage_size := config_vector3(clamps_cfg, "carriage_size", "dry_dock.fixtures.clamps")
	var carriage_offset := config_float(clamps_cfg, "carriage_rail_offset", "dry_dock.fixtures.clamps")
	var rail_offset := config_float(clamps_cfg, "retract_grip_inset", "dry_dock.fixtures.clamps")
	var clamp_retract_slide := config_float(clamps_cfg, "retract_slide", "dry_dock.fixtures.clamps")
	var side_z_values := config_array(side_rails, "z_positions", "dry_dock.rig.side_rails")
	var side_y := config_float(side_rails, "y", "dry_dock.rig.side_rails")
	var side_size := config_vector3(side_rails, "size", "dry_dock.rig.side_rails")
	var clamp_index := 0
	for station_index in range(clamp_stations.size()):
		var ratio := float(clamp_stations[station_index])
		var nominal_x := clampf(lerpf(ship_min.x + margin, ship_max.x - margin, ratio), rail_min_x, rail_max_x)
		var station_x := _resolve_station_x(
			geometry,
			nominal_x,
			station_search_radius,
			geometry_slice_margin,
			side_z_values,
			ship_center.y,
			jaw_size,
			clamp_clearance,
			maxf(absf(float(side_z_values[0])) - (absf(first_length - second_length) + 0.01), 0.05) if not side_z_values.is_empty() else 4.0,
			rail_min_x,
			rail_max_x
		)
		for raw_side_z in side_z_values:
			var rail_z := float(raw_side_z)
			var side := -1.0 if rail_z < 0.0 else 1.0
			var side_name := "port" if side < 0.0 else "starboard"
			var clamp_base_y := side_y + side_size.y * 0.5 + carriage_offset
			var clamped_base := Vector3(station_x, clamp_base_y, rail_z)
			var hull_z := ship_min.z if side < 0.0 else ship_max.z
			var clamped_grip_z := hull_z + side * (clamp_clearance + jaw_size.z * 0.5)
			var reachable_limit := maxf(absf(rail_z) - (absf(first_length - second_length) + 0.01), 0.05)
			var contact_y := ship_center.y
			var contact_z := hull_z
			var jaw_obstruction := 0.0
			var contact := _local_clamp_contact(
				geometry,
				station_x,
				side,
				ship_center.y,
				jaw_size,
				clamp_clearance,
				geometry_slice_margin,
				reachable_limit
			)
			if bool(contact.get("found", false)):
				contact_y = float(contact.get("y", ship_center.y))
				contact_z = float(contact.get("outer_z", hull_z))
				clamped_grip_z = float(contact.get("grip_z", clamped_grip_z))
				jaw_obstruction = float(contact.get("obstruction", 0.0))
			clamped_grip_z = clampf(clamped_grip_z, -reachable_limit, reachable_limit)
			var clamped_grip := Vector3(station_x, contact_y, clamped_grip_z)
			var clamped_arm := _solve_clamp_arm(
				clamped_base,
				clamped_grip,
				side,
				first_length,
				second_length,
				geometry,
				arm_thickness,
				arm_path_clearance,
				rig_bounds,
				arm_bend_min,
				arm_bend_ratio,
				arm_bend_max
			)
			var clamped_elbow: Vector3 = clamped_arm.get("elbow", _two_link_elbow(clamped_base, clamped_grip, first_length, second_length))
			var is_retracted := work_active and _within_work_area(work_point, clamped_grip, radius)
			var retract_x := station_x
			if is_retracted:
				retract_x = _retracted_x(station_x, work_point.x, clamp_index, clamp_retract_slide, rail_min_x, rail_max_x)
			var retracted_base := Vector3(retract_x, clamp_base_y, rail_z)
			var retracted_grip_z := rail_z - side * rail_offset
			var retracted_grip := Vector3(retract_x, clamp_base_y, retracted_grip_z)
			var retracted_arm := _solve_clamp_arm(
				retracted_base,
				retracted_grip,
				side,
				first_length,
				second_length,
				geometry,
				arm_thickness,
				arm_path_clearance,
				rig_bounds,
				arm_bend_min,
				arm_bend_ratio,
				arm_bend_max
			)
			var retracted_elbow: Vector3 = retracted_arm.get("elbow", _two_link_elbow(retracted_base, retracted_grip, first_length, second_length))
			var clamped_path_clear := bool(clamped_arm.get("clear", false)) and jaw_obstruction <= 0.0001
			var retracted_jaw := AABB(retracted_grip - jaw_size * 0.5, jaw_size)
			var retracted_path_clear := bool(retracted_arm.get("clear", false)) and _jaw_obstruction(retracted_jaw, geometry) <= 0.0001
			var clamped_pose := {
				"base": clamped_base,
				"elbow": clamped_elbow,
				"grip": clamped_grip,
				"extended_length": clamped_base.distance_to(clamped_grip),
				"retracted": false
			}
			var retracted_pose := {
				"base": retracted_base,
				"elbow": retracted_elbow,
				"grip": retracted_grip,
				"extended_length": retracted_base.distance_to(retracted_grip),
				"retracted": true
			}
			var pose: Dictionary = retracted_pose if is_retracted else clamped_pose
			fixtures.append({
				"id": "clamp_%s_%d" % [side_name, station_index],
				"kind": "clamp",
				"index": clamp_index,
				"side": side,
				"station_index": station_index,
				"rail_x": station_x,
				"clamped": clamped_pose,
				"retracted_pose": retracted_pose,
				"pose": pose,
				"is_retracted": is_retracted,
				"grip_point": pose.get("grip", Vector3.ZERO),
				"contact_y": contact_y,
				"contact_z": contact_z,
				"clamped_path_clear": clamped_path_clear,
				"retracted_path_clear": retracted_path_clear,
				"path_clear": retracted_path_clear if is_retracted else clamped_path_clear,
				"arm_thickness": arm_thickness,
				"jaw_size": jaw_size,
				"carriage_size": carriage_size
			})
			clamp_index += 1

	var end_cfg: Dictionary = config_dictionary(fixtures_cfg, "end_braces", "dry_dock.fixtures")
	var end_clearance := config_float(end_cfg, "clearance", "dry_dock.fixtures.end_braces")
	var plate_thickness := config_float(end_cfg, "plate_thickness", "dry_dock.fixtures.end_braces")
	var plate_height := maxf(
		extents.y + config_float(end_cfg, "plate_overhang", "dry_dock.fixtures.end_braces") * 2.0,
		config_float(end_cfg, "plate_height_min", "dry_dock.fixtures.end_braces")
	)
	var plate_depth := maxf(
		extents.z * config_float(end_cfg, "plate_depth_ratio", "dry_dock.fixtures.end_braces"),
		config_float(end_cfg, "plate_depth_min", "dry_dock.fixtures.end_braces")
	)
	var plate_post_width := config_float(end_cfg, "post_width", "dry_dock.fixtures.end_braces")
	var plate_post_depth := config_float(end_cfg, "post_depth", "dry_dock.fixtures.end_braces")
	var end_retract := config_float(end_cfg, "retract_outward", "dry_dock.fixtures.end_braces")
	var end_signs := [-1.0, 1.0]
	for end_index in range(end_signs.size()):
		var end_sign: float = float(end_signs[end_index])
		var ship_edge_x := ship_min.x if end_sign < 0.0 else ship_max.x
		var plate_x := clampf(
			ship_edge_x + end_sign * (end_clearance + plate_thickness * 0.5),
			rail_min_x + plate_thickness * 0.5,
			rail_max_x - plate_thickness * 0.5
		)
		var plate_center := Vector3(plate_x, ship_center.y, ship_center.z)
		var post_height := maxf(plate_center.y - rail_top_y, rail_size.y)
		var is_retracted := work_active and absf(work_point.x - plate_x) <= radius
		var retracted_plate_x := clampf(
			plate_x + end_sign * end_retract,
			rail_min_x + plate_thickness * 0.5,
			rail_max_x - plate_thickness * 0.5
		)
		var clamped_pose := {
			"rail_point": Vector3(plate_x, rail_top_y, ship_center.z),
			"plate_center": plate_center,
			"plate_size": Vector3(plate_thickness, plate_height, plate_depth),
			"post_height": post_height,
			"retracted": false
		}
		var retracted_pose := {
			"rail_point": Vector3(retracted_plate_x, rail_top_y, ship_center.z),
			"plate_center": Vector3(retracted_plate_x, ship_center.y, ship_center.z),
			"plate_size": Vector3(plate_thickness, plate_height, plate_depth),
			"post_height": post_height,
			"retracted": true
		}
		var pose: Dictionary = retracted_pose if is_retracted else clamped_pose
		fixtures.append({
			"id": "end_stop_%d" % end_index,
			"kind": "end_brace",
			"index": end_index,
			"side": end_sign,
			"rail_x": plate_x,
			"clamped": clamped_pose,
			"retracted_pose": retracted_pose,
			"pose": pose,
			"is_retracted": is_retracted,
			"grip_point": pose.get("plate_center", Vector3.ZERO),
			"plate_size": Vector3(plate_thickness, plate_height, plate_depth),
			"post_width": plate_post_width,
			"post_depth": plate_post_depth
		})

	var clamp_count := clamp_stations.size() * side_z_values.size()
	var arch_config: Dictionary = config_dictionary(rig, "arches", "dry_dock.rig")
	var light_positions := config_array(arch_config, "light_positions", "dry_dock.rig.arches")
	var counts := {
		"cradle": cradle_count,
		"clamp": clamp_count,
		"end_brace": end_signs.size(),
		"gantry": clamp_count + end_signs.size(),
		"lights": maxi(light_positions.size(), 1),
		"measurement": 1
	}
	var limits: Dictionary = config_dictionary(config, "limits", "dry_dock")
	var static_budget := config_int(rig, "static_primitive_budget", "dry_dock.rig")
	var primitive_count := fixtures.size() + static_budget
	var max_primitives := config_int(limits, "max_primitives", "dry_dock.limits")
	var min_primitives := config_int(limits, "min_primitives", "dry_dock.limits")
	if max_primitives > 0:
		primitive_count = mini(primitive_count, max_primitives)
	if min_primitives > 0:
		primitive_count = maxi(primitive_count, min_primitives)
	var result := {
		"model_id": config_string(config, "model_id", "dry_dock"),
		"rig_bounds": rig_bounds,
		"dock_bounds": rig_bounds,
		"ship_bounds": ship_aabb,
		"ship_min": ship_min,
		"ship_max": ship_max,
		"ship_center": ship_center,
		"ship_extents": extents,
		"geometry_box_count": geometry.size(),
		"spine": spine,
		"long_axis": Vector3.RIGHT,
		"fixtures": fixtures,
		"counts": counts,
		"work_active": work_active,
		"work_point": work_point,
		"primitive_count": primitive_count
	}
	result["signature"] = _plan_signature(result)
	return result

static func _retracted_x(station_x: float, work_x: float, index: int, slide: float, rail_min: float, rail_max: float) -> float:
	var direction := signf(station_x - work_x)
	if absf(station_x - work_x) < 0.0001:
		direction = 1.0 if index % 2 == 0 else -1.0
	return clampf(station_x + direction * slide, rail_min, rail_max)

static func _within_work_area(work_point: Vector3, anchor: Vector3, radius: float) -> bool:
	if radius <= 0.0:
		return false
	var planar_work := Vector2(work_point.x, work_point.y)
	var planar_anchor := Vector2(anchor.x, anchor.y)
	return planar_work.distance_to(planar_anchor) <= radius

static func _normalize_geometry_boxes(ship_bounds: Variant, ship_aabb: AABB) -> Array[Dictionary]:
	var boxes: Array[Dictionary] = []
	var raw_boxes: Array = []
	if ship_bounds is Dictionary:
		var bounds_dict: Dictionary = ship_bounds
		var nested = bounds_dict.get("geometry", bounds_dict.get("geometry_boxes", []))
		if nested is Array:
			raw_boxes = nested
	for raw_box in raw_boxes:
		var box := _geometry_box_from(raw_box)
		if box.size.length_squared() <= 0.000001:
			continue
		var structural := true
		if raw_box is Dictionary and (raw_box as Dictionary).has("structural"):
			structural = bool((raw_box as Dictionary)["structural"])
		boxes.append({"aabb": box, "structural": structural})
	if boxes.is_empty():
		boxes.append({"aabb": ship_aabb, "structural": true})
	return boxes

static func _geometry_box_from(value: Variant) -> AABB:
	if value is AABB:
		return value as AABB
	if value is Dictionary:
		var entry: Dictionary = value
		var nested = entry.get("aabb", entry.get("box", null))
		if nested is AABB:
			return nested as AABB
		if entry.has("min") and entry.has("max"):
			var minimum = entry["min"]
			var maximum = entry["max"]
			if minimum is Vector3 and maximum is Vector3:
				return AABB(minimum as Vector3, (maximum as Vector3) - (minimum as Vector3))
	return AABB()

static func _x_slice_overlaps(box: AABB, x: float, margin: float) -> bool:
	return x >= box.position.x - margin and x <= box.end.x + margin

static func _local_cradle_profile(geometry: Array[Dictionary], x: float, slice_margin: float) -> Dictionary:
	var found := false
	var lowest_y := INF
	var z_min := INF
	var z_max := -INF
	for entry in geometry:
		if not bool(entry.get("structural", true)):
			continue
		var box: AABB = entry["aabb"]
		if not _x_slice_overlaps(box, x, slice_margin):
			continue
		found = true
		lowest_y = minf(lowest_y, box.position.y)
		z_min = minf(z_min, box.position.z)
		z_max = maxf(z_max, box.end.z)
	if not found:
		return {"found": false, "keel_y": 0.0, "support_z": 0.0}
	return {
		"found": true,
		"keel_y": lowest_y,
		"support_z": (z_min + z_max) * 0.5
	}

static func _resolve_station_x(
	geometry: Array[Dictionary],
	nominal_x: float,
	search_radius: float,
	slice_margin: float,
	side_z_values: Array,
	desired_y: float,
	jaw_size: Vector3,
	clamp_clearance: float,
	lateral_limit: float,
	rail_min_x: float,
	rail_max_x: float
) -> float:
	if search_radius <= 0.001 or side_z_values.is_empty():
		return nominal_x
	var fractions := [0.0, -0.45, 0.45, -0.85, 0.85]
	var best_x := nominal_x
	var best_score := INF
	var found_any := false
	for fraction in fractions:
		var candidate_x := clampf(nominal_x + float(fraction) * search_radius, rail_min_x, rail_max_x)
		var score := absf(candidate_x - nominal_x) * 3.0
		var evaluated := 0
		for raw_side_z in side_z_values:
			var side := -1.0 if float(raw_side_z) < 0.0 else 1.0
			var contact := _local_clamp_contact(
				geometry,
				candidate_x,
				side,
				desired_y,
				jaw_size,
				clamp_clearance,
				slice_margin,
				lateral_limit
			)
			if not bool(contact.get("found", false)):
				score += 5000.0
				continue
			evaluated += 1
			score += float(contact.get("obstruction", 0.0)) * 10000.0
			score += absf(float(contact.get("y", desired_y)) - desired_y) * 2.0
		if evaluated > 0 and (not found_any or score < best_score):
			found_any = true
			best_score = score
			best_x = candidate_x
	return best_x if found_any else nominal_x

static func _local_clamp_contact(
	geometry: Array[Dictionary],
	x: float,
	side: float,
	desired_y: float,
	jaw_size: Vector3,
	clamp_clearance: float,
	slice_margin: float,
	lateral_limit: float
) -> Dictionary:
	var structural: Array[AABB] = []
	var local_min_y := INF
	var local_max_y := -INF
	for entry in geometry:
		if not bool(entry.get("structural", true)):
			continue
		var box: AABB = entry["aabb"]
		if not _x_slice_overlaps(box, x, slice_margin):
			continue
		structural.append(box)
		local_min_y = minf(local_min_y, box.position.y)
		local_max_y = maxf(local_max_y, box.end.y)
	if structural.is_empty():
		return {"found": false}
	var candidate_ys: Array[float] = []
	_append_unique_candidate_y(candidate_ys, desired_y)
	_append_unique_candidate_y(candidate_ys, lerpf(local_min_y, local_max_y, 0.28))
	_append_unique_candidate_y(candidate_ys, lerpf(local_min_y, local_max_y, 0.72))
	for box in structural:
		var inset := minf(jaw_size.y * 0.25, maxf(box.size.y * 0.35, 0.0))
		var low := box.position.y + inset
		var high := box.end.y - inset
		var candidate_y := (low + high) * 0.5 if low > high else clampf(desired_y, low, high)
		_append_unique_candidate_y(candidate_ys, candidate_y)
	var best := {}
	var best_score := INF
	var vertical_margin := jaw_size.y * 0.2
	for candidate_y in candidate_ys:
		var found_outer := false
		var outer_z := 0.0
		for box in structural:
			if candidate_y < box.position.y - vertical_margin or candidate_y > box.end.y + vertical_margin:
				continue
			var box_outer_z := box.end.z if side > 0.0 else box.position.z
			if not found_outer or side * box_outer_z > side * outer_z:
				outer_z = box_outer_z
				found_outer = true
		if not found_outer:
			continue
		var grip_reach := side * outer_z + clamp_clearance + jaw_size.z * 0.5
		var reachable := grip_reach <= lateral_limit + 0.0001
		var grip_z := side * clampf(grip_reach, 0.0, lateral_limit)
		var grip := Vector3(x, candidate_y, grip_z)
		var jaw_box := AABB(grip - jaw_size * 0.5, jaw_size)
		var obstruction := _jaw_obstruction(jaw_box, geometry)
		var score := obstruction * 10000.0
		if not reachable:
			score += 50000.0
		score += absf(candidate_y - desired_y) * 2.0
		if score < best_score:
			best_score = score
			best = {
				"found": true,
				"x": x,
				"y": candidate_y,
				"outer_z": outer_z,
				"grip_z": grip_z,
				"obstruction": obstruction,
				"reachable": reachable
			}
	return best if not best.is_empty() else {"found": false}

static func _append_unique_candidate_y(values: Array[float], value: float) -> void:
	for existing in values:
		if absf(existing - value) < 0.035:
			return
	values.append(value)

static func _jaw_obstruction(jaw_box: AABB, geometry: Array[Dictionary]) -> float:
	var worst := 0.0
	for entry in geometry:
		var box: AABB = entry["aabb"]
		worst = maxf(worst, _aabb_overlap_depth(jaw_box, box))
	return worst

static func _aabb_overlap_depth(first: AABB, second: AABB) -> float:
	var overlap_x := minf(first.end.x, second.end.x) - maxf(first.position.x, second.position.x)
	if overlap_x <= 0.0:
		return 0.0
	var overlap_y := minf(first.end.y, second.end.y) - maxf(first.position.y, second.position.y)
	if overlap_y <= 0.0:
		return 0.0
	var overlap_z := minf(first.end.z, second.end.z) - maxf(first.position.z, second.position.z)
	if overlap_z <= 0.0:
		return 0.0
	return minf(overlap_x, minf(overlap_y, overlap_z))

static func _solve_clamp_arm(
	base: Vector3,
	grip: Vector3,
	side: float,
	max_shoulder: float,
	max_forearm: float,
	geometry: Array[Dictionary],
	arm_thickness: float,
	path_clearance: float,
	rig_bounds: AABB,
	bend_min: float,
	bend_ratio: float,
	bend_max: float
) -> Dictionary:
	var midpoint := (base + grip) * 0.5
	var outward := Vector3(0.0, 0.0, side)
	var directions: Array[Vector3] = [
		(Vector3.UP * 0.72 + outward * 0.69).normalized(),
		(Vector3.UP * 0.42 + outward).normalized(),
		outward,
		Vector3.UP,
		(Vector3(0.7, 0.45, 0.0) + outward * 0.55).normalized(),
		(Vector3(-0.7, 0.45, 0.0) + outward * 0.55).normalized(),
		(outward - Vector3.UP * 0.35).normalized()
	]
	var bend := clampf(base.distance_to(grip) * bend_ratio, bend_min, bend_max)
	var magnitudes: Array[float] = [bend, bend * 1.35, maxf(bend * 0.6, bend_min * 0.6), 0.03]
	var safe_rig := rig_bounds.grow(-arm_thickness * 1.1)
	var best := {}
	var best_collisions := 2147483647
	for direction in directions:
		for magnitude in magnitudes:
			var elbow := midpoint + direction * magnitude
			if not safe_rig.has_point(elbow):
				continue
			if max_shoulder > 0.001 and base.distance_to(elbow) > max_shoulder - 0.001:
				continue
			if max_forearm > 0.001 and elbow.distance_to(grip) > max_forearm - 0.001:
				continue
			var collisions := _clamp_arm_collision_count(base, elbow, grip, geometry, arm_thickness, path_clearance)
			if collisions <= 0:
				return {"elbow": elbow, "clear": true, "collision_count": 0}
			if collisions < best_collisions:
				best_collisions = collisions
				best = {"elbow": elbow, "clear": false, "collision_count": collisions}
	if not best.is_empty():
		return best
	var fallback := _two_link_elbow(base, grip, max_shoulder, max_forearm)
	var fallback_collisions := _clamp_arm_collision_count(base, fallback, grip, geometry, arm_thickness, path_clearance)
	return {
		"elbow": fallback,
		"clear": fallback_collisions == 0,
		"collision_count": fallback_collisions
	}

static func _clamp_arm_collision_count(
	base: Vector3,
	elbow: Vector3,
	grip: Vector3,
	geometry: Array[Dictionary],
	arm_thickness: float,
	path_clearance: float
) -> int:
	var radius := arm_thickness * 0.8 + path_clearance
	var collisions := 0
	for entry in geometry:
		var box: AABB = entry["aabb"]
		var expanded := box.grow(radius)
		if _segment_intersects_aabb(base, elbow, expanded) or _segment_intersects_aabb(elbow, grip, expanded):
			collisions += 1
	return collisions

static func _segment_intersects_aabb(start: Vector3, end: Vector3, box: AABB) -> bool:
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(3):
		var origin := start[axis]
		var direction := end[axis] - origin
		var minimum := box.position[axis]
		var maximum := box.end[axis]
		if absf(direction) <= 0.000001:
			if origin < minimum or origin > maximum:
				return false
			continue
		var first_t := (minimum - origin) / direction
		var second_t := (maximum - origin) / direction
		if first_t > second_t:
			var swap_t := first_t
			first_t = second_t
			second_t = swap_t
		t_min = maxf(t_min, first_t)
		t_max = minf(t_max, second_t)
		if t_min > t_max:
			return false
	return true

static func _two_link_elbow(base: Vector3, target: Vector3, first_length: float, second_length: float) -> Vector3:
	var min_reach := absf(first_length - second_length) + 0.001
	var max_reach := maxf(first_length + second_length - 0.001, min_reach)
	var delta := target - base
	var planar := Vector2(delta.y, delta.z)
	var distance := clampf(planar.length(), min_reach, max_reach)
	if planar.length_squared() <= 0.000001:
		planar = Vector2(1.0, 0.0)
	var direction := planar.normalized()
	var along := (first_length * first_length - second_length * second_length + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(first_length * first_length - along * along, 0.0))
	var perpendicular := Vector2(-direction.y, direction.x)
	if perpendicular.x < 0.0:
		perpendicular = -perpendicular
	var elbow_planar := Vector2(base.y, base.z) + direction * along + perpendicular * height
	return Vector3(base.x, elbow_planar.x, elbow_planar.y)

static func _coerce_bounds(value: Variant) -> AABB:
	if value is AABB:
		return value as AABB
	if value is Dictionary:
		var dict: Dictionary = value
		if dict.has("bounds") and dict["bounds"] is AABB:
			return dict["bounds"] as AABB
		if dict.has("min") and dict.has("max"):
			var minimum: Vector3 = dict["min"]
			var maximum: Vector3 = dict["max"]
			return AABB(minimum, maximum - minimum)
		if dict.has("position") and dict.has("size"):
			return AABB(dict["position"], dict["size"])
	return AABB(Vector3(-0.9, -0.35, -0.22), Vector3(1.8, 0.7, 0.44))

static func _bounds_signature(minimum: Vector3, maximum: Vector3, spine: Dictionary) -> String:
	var start: Vector3 = spine.get("start", minimum)
	var end: Vector3 = spine.get("end", maximum)
	return "%.4f,%.4f,%.4f|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f|%d" % [
		minimum.x, minimum.y, minimum.z,
		maximum.x, maximum.y, maximum.z,
		start.x, start.y, start.z,
		end.x, end.y, end.z,
		int(spine.get("edge_count", 0))
	]

static func _plan_signature(plan: Dictionary) -> String:
	var parts := PackedStringArray()
	parts.append("model:%s" % str(plan.get("model_id", "")))
	var fixtures: Array = plan.get("fixtures", [])
	for raw_fixture in fixtures:
		var fixture: Dictionary = raw_fixture
		var pose: Dictionary = fixture.get("pose", {})
		parts.append("%s|%s|%s" % [
			str(fixture.get("id", "")),
			"1" if bool(fixture.get("is_retracted", false)) else "0",
			_pose_signature(pose)
		])
	return ";".join(parts)

static func _pose_signature(pose: Dictionary) -> String:
	var count := 0
	var values := PackedStringArray()
	for key in ["rail_point", "pad_center", "post_height", "base", "elbow", "grip", "extended_length", "plate_center", "plate_size"]:
		if not pose.has(key):
			continue
		var value = pose[key]
		if value is Vector3:
			var vector: Vector3 = value
			values.append("%.4f,%.4f,%.4f" % [vector.x, vector.y, vector.z])
		else:
			values.append("%.4f" % float(value))
		count += 1
	return "%d:%s" % [count, "|".join(values)]

static func build(parent: Node3D, ship_bounds: Variant, work_context: Dictionary = {}) -> Dictionary:
	if parent == null:
		return {}
	var plan := solve_fixtures(ship_bounds, {}, work_context)
	var prefab = load(PREFAB_PATH)
	if prefab is PackedScene:
		var instance = (prefab as PackedScene).instantiate()
		instance.name = "OrbitalDryDock"
		parent.add_child(instance)
		if instance.has_method("apply_plan"):
			instance.apply_plan(plan, true)
		plan["node"] = instance.get_path()
	return plan
