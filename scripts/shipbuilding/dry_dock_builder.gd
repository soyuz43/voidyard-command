class_name DryDockBuilder
extends RefCounted

const DATA_PATH := "res://data/dry_dock.json"
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const MATERIAL_ORDER := ["frame", "frame_light", "cradle", "accent", "light"]

static var _cache: Dictionary = {}

static func load_config() -> Dictionary:
	if _cache.is_empty() and FileAccess.file_exists(DATA_PATH):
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

static func generate(ship_bounds: AABB, config_override: Dictionary = {}) -> Dictionary:
	var config: Dictionary = config_override if not config_override.is_empty() else load_config()
	var dims: Dictionary = config_dictionary(config, "dimensions", "dry_dock")
	var lighting: Dictionary = config_dictionary(config, "lighting", "dry_dock")
	var limits: Dictionary = config_dictionary(config, "limits", "dry_dock")
	var min_ship := bounds_min_from(ship_bounds)
	var max_ship := bounds_max_from(ship_bounds)
	var extent := max_ship - min_ship
	var extent_path := "dry_dock.dimensions"
	var min_extent: float = config_float(dims, "min_ship_extent", extent_path)
	var length: float = maxf(extent.x, min_extent)
	var height: float = maxf(extent.y, min_extent)
	var depth: float = maxf(extent.z, min_extent * config_float(dims, "min_depth_ratio", extent_path))
	var center: Vector3 = (min_ship + max_ship) * 0.5

	var keel_clearance: float = clampf(
		height * config_float(dims, "keel_clearance_height_ratio", extent_path),
		config_float(dims, "min_keel_clearance", extent_path),
		config_float(dims, "max_keel_clearance", extent_path)
	)
	var end_clearance: float = clampf(
		length * config_float(dims, "end_clearance_ratio", extent_path),
		config_float(dims, "min_end_clearance", extent_path),
		config_float(dims, "max_end_clearance", extent_path)
	)
	var overhead_clearance: float = clampf(
		height * config_float(dims, "overhead_clearance_ratio", extent_path),
		config_float(dims, "min_overhead_clearance", extent_path),
		config_float(dims, "max_overhead_clearance", extent_path)
	)
	var beam: float = clampf(
		maxf(length, height) * config_float(dims, "beam_thickness_length_ratio", extent_path),
		config_float(dims, "min_beam_thickness", extent_path),
		config_float(dims, "max_beam_thickness", extent_path)
	)
	var pillar: float = beam * config_float(dims, "pillar_to_beam_ratio", extent_path)
	var base_height: float = beam * config_float(dims, "base_to_beam_ratio", extent_path)
	var dock_half_width: float = maxf(
		depth * 0.5 + config_float(dims, "side_clearance_min", extent_path),
		maxf(
			length * config_float(dims, "dock_width_length_ratio", extent_path),
			height * config_float(dims, "dock_width_height_ratio", extent_path)
		)
	)
	var fore_x: float = min_ship.x - end_clearance
	var aft_x: float = max_ship.x + end_clearance
	var dock_center_x: float = (fore_x + aft_x) * 0.5
	var dock_length: float = aft_x - fore_x
	var floor_y: float = min_ship.y - keel_clearance
	var base_center_y: float = floor_y - base_height * 0.5
	var top_y: float = max_ship.y + overhead_clearance

	var placements: Array[Dictionary] = []
	var counts := {
		"cradle": 0,
		"gantry": 0,
		"lights": 0,
		"accents": 0,
		"measurement": 0
	}
	var light_specs: Array[Dictionary] = []

	# Keel cradle: a longitudinal saddle plus scale-aware V-arm stations under the hull.
	var station_spacing: float = maxf(
		config_float(dims, "cradle_station_spacing", extent_path),
		config_float(dims, "cradle_station_spacing_min", extent_path)
	)
	var station_count: int = clampi(
		roundi(length / station_spacing),
		config_int(dims, "cradle_min_stations", extent_path),
		config_int(dims, "cradle_max_stations", extent_path)
	)
	var cradle_span: float = dock_half_width * config_float(dims, "cradle_half_span_ratio", extent_path)
	var cradle_end_margin: float = length * config_float(dims, "cradle_end_margin_ratio", extent_path)
	var saddle_y: float = min_ship.y - keel_clearance * config_float(dims, "cradle_saddle_y_ratio", extent_path)
	var saddle_height: float = beam * config_float(dims, "cradle_saddle_height_ratio", extent_path)
	var keel_beam_width: float = maxf(
		depth * config_float(dims, "cradle_keel_beam_width_ratio", extent_path),
		beam * config_float(dims, "cradle_keel_beam_to_beam_ratio", extent_path) * 2.0
	)
	_add_box_placement(
		placements,
		"cradle",
		Vector3(dock_center_x, saddle_y, center.z),
		Vector3(
			length * config_float(dims, "cradle_keel_beam_length_ratio", extent_path),
			beam * config_float(dims, "cradle_keel_beam_height_ratio", extent_path),
			keel_beam_width
		)
	)
	counts["cradle"] = int(counts["cradle"]) + 1
	for index in range(station_count):
		var t: float = 0.0 if station_count <= 1 else float(index) / float(station_count - 1)
		var station_x: float = lerpf(min_ship.x + cradle_end_margin, max_ship.x - cradle_end_margin, t)
		_add_box_placement(
			placements,
			"cradle",
			Vector3(station_x, base_center_y, center.z),
			Vector3(beam * config_float(dims, "cradle_base_width_beam_ratio", extent_path), base_height, cradle_span * 2.0 + base_height)
		)
		_add_box_placement(
			placements,
			"cradle",
			Vector3(station_x, saddle_y, center.z),
			Vector3(
				maxf(
					station_spacing * config_float(dims, "cradle_saddle_width_ratio", extent_path),
					beam * config_float(dims, "cradle_saddle_width_beam_ratio", extent_path)
				),
				saddle_height,
				maxf(
					depth * config_float(dims, "cradle_saddle_min_depth_ratio", extent_path),
					beam * config_float(dims, "cradle_saddle_depth_beam_ratio", extent_path)
				)
			)
		)
		var arm_top_y: float = min_ship.y - keel_clearance * config_float(dims, "cradle_arm_keel_ratio", extent_path)
		for side in [-1.0, 1.0]:
			_add_beam_placement(
				placements,
				"cradle",
				Vector3(station_x, floor_y, center.z + side * cradle_span),
				Vector3(station_x, arm_top_y, center.z + side * cradle_span * config_float(dims, "cradle_arm_center_return", extent_path)),
				beam * config_float(dims, "cradle_arm_thickness_ratio", extent_path)
			)
			counts["cradle"] = int(counts["cradle"]) + 1
		counts["cradle"] = int(counts["cradle"]) + 2

	# Support gantry: four pillars, base/top rails, overhead crossbeams, and end X-braces.
	for side in [-1.0, 1.0]:
		var z: float = center.z + side * dock_half_width
		_add_box_placement(
			placements,
			"frame",
			Vector3(dock_center_x, base_center_y, z),
			Vector3(dock_length, base_height, pillar * config_float(dims, "gantry_base_rail_thickness_ratio", extent_path))
		)
		_add_box_placement(
			placements,
			"frame_light",
			Vector3(dock_center_x, top_y, z),
			Vector3(dock_length, beam, beam * config_float(dims, "gantry_top_rail_thickness_ratio", extent_path))
		)
		counts["gantry"] = int(counts["gantry"]) + 2
	for end_x in [fore_x, aft_x]:
		for side in [-1.0, 1.0]:
			var z: float = center.z + side * dock_half_width
			var pillar_height: float = top_y - base_center_y
			_add_box_placement(
				placements,
				"frame",
				Vector3(end_x, (base_center_y + top_y) * 0.5, z),
				Vector3(pillar, pillar_height, pillar)
			)
			var accent_height: float = pillar_height * config_float(dims, "gantry_accent_height_ratio", extent_path)
			var accent_thickness: float = beam * config_float(dims, "gantry_accent_thickness_ratio", extent_path)
			_add_box_placement(
				placements,
				"accent",
				Vector3(
					end_x - signf(end_x - center.x) * pillar * config_float(dims, "gantry_accent_x_offset_ratio", extent_path),
					base_center_y + pillar_height * config_float(dims, "gantry_accent_y_ratio", extent_path),
					z
				),
				Vector3(accent_thickness, accent_height, pillar * config_float(dims, "gantry_accent_depth_ratio", extent_path))
			)
			counts["gantry"] = int(counts["gantry"]) + 1
			counts["accents"] = int(counts["accents"]) + 1
		for side_sign in [-1.0, 1.0]:
			_add_beam_placement(
				placements,
				"frame",
				Vector3(
					end_x,
					base_center_y + base_height * config_float(dims, "gantry_diagonal_bottom_offset_ratio", extent_path),
					center.z + side_sign * dock_half_width
				),
				Vector3(
					end_x,
					top_y - beam * config_float(dims, "gantry_diagonal_top_offset_ratio", extent_path),
					center.z - side_sign * dock_half_width
				),
				beam * config_float(dims, "gantry_diagonal_thickness_ratio", extent_path)
			)
			counts["gantry"] = int(counts["gantry"]) + 1
	for raw_position in config_array(dims, "gantry_crossbeam_positions", extent_path):
		var t: float = clampf(float(raw_position), 0.0, 1.0)
		var cross_x: float = lerpf(fore_x, aft_x, t)
		_add_box_placement(
			placements,
			"frame_light",
			Vector3(cross_x, top_y, center.z),
			Vector3(beam, beam, dock_half_width * 2.0 + pillar)
		)
		counts["gantry"] = int(counts["gantry"]) + 1

	# Overhead work-light rigs: emissive housings plus cheap OmniLight3D nodes.
	var light_count: int = clampi(
		config_int(dims, "work_light_count", extent_path),
		config_int(lighting, "work_light_min_count", "dry_dock.lighting"),
		config_int(lighting, "work_light_max_count", "dry_dock.lighting")
	)
	var light_inset: float = length * config_float(dims, "work_light_x_inset_ratio", extent_path)
	var housing_length: float = beam * config_float(dims, "work_light_housing_to_beam_ratio", extent_path)
	var emitter_length: float = beam * config_float(dims, "work_light_emitter_to_beam_ratio", extent_path)
	var fixture_y: float = top_y - beam * config_float(dims, "work_light_fixture_drop_ratio", extent_path)
	for index in range(light_count):
		var t: float = float(index + 1) / float(light_count + 1)
		var light_x: float = lerpf(min_ship.x + light_inset, max_ship.x - light_inset, t)
		_add_box_placement(
			placements,
			"frame_light",
			Vector3(light_x, fixture_y, center.z),
			Vector3(housing_length, beam, housing_length * config_float(dims, "work_light_housing_depth_ratio", extent_path))
		)
		_add_box_placement(
			placements,
			"light",
			Vector3(light_x, fixture_y - beam * config_float(dims, "work_light_emitter_drop_ratio", extent_path), center.z),
			Vector3(
				emitter_length,
				beam * config_float(dims, "work_light_emitter_thickness_ratio", extent_path),
				emitter_length * config_float(dims, "work_light_emitter_depth_ratio", extent_path)
			)
		)
		counts["lights"] = int(counts["lights"]) + 1
		light_specs.append({
			"position": Vector3(
				light_x,
				fixture_y - beam * config_float(dims, "work_light_position_drop_ratio", extent_path),
				center.z
			),
			"color": config_string(lighting, "work_light_color", "dry_dock.lighting"),
			"energy": config_float(lighting, "work_light_energy", "dry_dock.lighting")
		})

	var max_primitives: int = maxi(
		config_int(limits, "max_primitives", "dry_dock.limits"),
		config_int(limits, "min_primitives", "dry_dock.limits")
	)
	var line_mesh_budget: int = 1
	if placements.size() + line_mesh_budget > max_primitives:
		placements.resize(max_primitives - line_mesh_budget)

	var lines: Array[PackedVector3Array] = _build_measurement_lines(
		ship_bounds,
		fore_x,
		aft_x,
		center.z,
		dock_half_width,
		base_center_y - base_height * config_float(dims, "measurement_line_drop_ratio", extent_path),
		station_count,
		min_ship,
		max_ship,
		config
	)
	counts["measurement"] = 1 if not lines.is_empty() else 0

	var transforms: Array[Transform3D] = []
	var bounds_state := {"min": Vector3(INF, INF, INF), "max": Vector3(-INF, -INF, -INF)}
	for placement in placements:
		var placement_transform: Transform3D = placement.get("transform", Transform3D.IDENTITY)
		transforms.append(placement_transform)
		_expand_transform_bounds(placement_transform, bounds_state)
	for line in lines:
		for point in line:
			bounds_state["min"] = (bounds_state["min"] as Vector3).min(point)
			bounds_state["max"] = (bounds_state["max"] as Vector3).max(point)
	var dock_min: Vector3 = bounds_state["min"]
	var dock_max: Vector3 = bounds_state["max"]
	if dock_min.x == INF:
		dock_min = max_ship
		dock_max = max_ship
	var dock_bounds := AABB(dock_min, dock_max - dock_min)
	var signature: String = _signature(placements, lines)
	return {
		"config": config,
		"ship_bounds": AABB(min_ship, max_ship - min_ship),
		"dock_bounds": dock_bounds,
		"placements": placements,
		"transforms": transforms,
		"lines": lines,
		"lights": light_specs,
		"counts": counts,
		"primitive_count": placements.size() + line_mesh_budget,
		"signature": signature
	}

static func build(parent: Node3D, ship_bounds: AABB, config_override: Dictionary = {}) -> Dictionary:
	var result: Dictionary = generate(ship_bounds, config_override)
	if parent == null:
		return result
	var config: Dictionary = result.get("config", {})
	var root := Node3D.new()
	root.name = config_string(config, "name", "dry_dock")
	parent.add_child(root)
	result = result.duplicate(true)
	result["root"] = root
	var grouped: Dictionary = {}
	for raw_group in MATERIAL_ORDER:
		grouped[str(raw_group)] = [] as Array[Dictionary]
	for raw_placement in result.get("placements", []):
		var placement: Dictionary = raw_placement
		var group := str(placement.get("group", "frame"))
		if not grouped.has(group):
			grouped[group] = [] as Array[Dictionary]
		(grouped[group] as Array).append(placement)
	var shared_unit_box := BoxMesh.new()
	shared_unit_box.size = Vector3.ONE
	var materials_config: Dictionary = config_dictionary(config, "materials", "dry_dock")
	for raw_group in MATERIAL_ORDER:
		var group := str(raw_group)
		var group_entries: Array = grouped.get(group, [])
		if group_entries.is_empty():
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = shared_unit_box
		multimesh.instance_count = group_entries.size()
		for index in range(group_entries.size()):
			var placement: Dictionary = group_entries[index]
			multimesh.set_instance_transform(index, placement.get("transform", Transform3D.IDENTITY))
		var instance := MultiMeshInstance3D.new()
		instance.name = "DryDock_%s" % group.capitalize()
		instance.multimesh = multimesh
		instance.material_override = _make_material(
			group,
			config_dictionary(materials_config, group, "dry_dock.materials")
		)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(instance)
	var lines: Array = result.get("lines", [])
	if not lines.is_empty():
		var line_mesh := ImmediateMesh.new()
		var line_material := _make_measurement_material(config)
		line_mesh.surface_begin(Mesh.PRIMITIVE_LINES, line_material)
		for raw_segment in lines:
			var segment: PackedVector3Array = raw_segment
			if segment.size() < 2:
				continue
			line_mesh.surface_add_vertex(segment[0])
			line_mesh.surface_add_vertex(segment[1])
		line_mesh.surface_end()
		var line_instance := MeshInstance3D.new()
		line_instance.name = "DryDock_Measurement"
		line_instance.mesh = line_mesh
		line_instance.material_override = line_material
		line_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(line_instance)
	var lighting: Dictionary = config_dictionary(config, "lighting", "dry_dock")
	for light in result.get("lights", []):
		var light_spec: Dictionary = light
		var light_node := OmniLight3D.new()
		light_node.position = light_spec["position"]
		light_node.light_color = PaletteData.resolve_required(
			str(light_spec["color"]),
			"dry_dock.lighting.work_light_color"
		)
		light_node.light_energy = float(light_spec["energy"])
		var bounds_size: Vector3 = (result.get("dock_bounds", AABB()).size as Vector3)
		var range_ratio: float = config_float(lighting, "work_light_range_ratio", "dry_dock.lighting")
		var ranges: Vector2 = Vector2(
			config_float(lighting, "work_light_min_range", "dry_dock.lighting"),
			config_float(lighting, "work_light_max_range", "dry_dock.lighting")
		)
		light_node.omni_range = clampf(maxf(bounds_size.x, bounds_size.y) * range_ratio, ranges.x, ranges.y)
		light_node.shadow_enabled = false
		light_node.name = "DryDock_WorkLight"
		root.add_child(light_node)
	return result

static func compute_dry_dock_bounds(ship_bounds: AABB, config_override: Dictionary = {}) -> AABB:
	var result: Dictionary = generate(ship_bounds, config_override)
	return result.get("dock_bounds", ship_bounds)

static func bounds_min_from(bounds: AABB) -> Vector3:
	return bounds.position

static func bounds_max_from(bounds: AABB) -> Vector3:
	return bounds.position + bounds.size

static func _add_box_placement(placements: Array[Dictionary], group: String, center: Vector3, size: Vector3) -> void:
	placements.append({
		"group": group,
		"transform": Transform3D(Basis.from_scale(size), center),
		"size": size
	})

static func _add_beam_placement(placements: Array[Dictionary], group: String, from: Vector3, to: Vector3, thickness: float) -> void:
	var delta := to - from
	var length := delta.length()
	if length <= 0.000001:
		return
	var segment := ShipVisualBuilderScript.segment_transform(from, to)
	var scaled := segment.basis * Basis.from_scale(Vector3(thickness, thickness, length))
	placements.append({
		"group": group,
		"transform": Transform3D(scaled, (from + to) * 0.5),
		"size": Vector3(thickness, thickness, length)
	})

static func _build_measurement_lines(
		ship_bounds: AABB,
		fore_x: float,
		aft_x: float,
		center_z: float,
		dock_half_width: float,
		line_y: float,
		station_count: int,
		ship_min: Vector3,
		ship_max: Vector3,
		config: Dictionary
) -> Array[PackedVector3Array]:
	var measurement: Dictionary = config_dictionary(config, "measurement", "dry_dock")
	var dims: Dictionary = config_dictionary(config, "dimensions", "dry_dock")
	var measurement_path := "dry_dock.measurement"
	var dims_path := "dry_dock.dimensions"
	var divisions: int = maxi(config_int(measurement, "floor_grid_divisions", measurement_path), 1)
	var border_margin: float = maxf(
		(aft_x - fore_x) * config_float(measurement, "border_margin_ratio", measurement_path),
		config_float(measurement, "border_margin_min", measurement_path)
	)
	var x0: float = fore_x + border_margin
	var x1: float = aft_x - border_margin
	var grid_width_ratio: float = config_float(measurement, "grid_width_ratio", measurement_path)
	var marker_lateral_ratio: float = config_float(measurement, "marker_lateral_ratio", measurement_path)
	var z0: float = center_z - dock_half_width * grid_width_ratio
	var z1: float = center_z + dock_half_width * grid_width_ratio
	var lines: Array[PackedVector3Array] = []
	lines.append(PackedVector3Array([Vector3(x0, line_y, z0), Vector3(x1, line_y, z0)]))
	lines.append(PackedVector3Array([Vector3(x1, line_y, z0), Vector3(x1, line_y, z1)]))
	lines.append(PackedVector3Array([Vector3(x1, line_y, z1), Vector3(x0, line_y, z1)]))
	lines.append(PackedVector3Array([Vector3(x0, line_y, z1), Vector3(x0, line_y, z0)]))
	for index in range(1, divisions):
		var t: float = float(index) / float(divisions)
		var x: float = lerpf(x0, x1, t)
		lines.append(PackedVector3Array([Vector3(x, line_y, z0), Vector3(x, line_y, z1)]))
	for index in range(1, divisions):
		var t: float = float(index) / float(divisions)
		var z: float = lerpf(z0, z1, t)
		lines.append(PackedVector3Array([Vector3(x0, line_y, z), Vector3(x1, line_y, z)]))
	var marker_height: float = maxf(
		maxf(ship_max.y - ship_min.y, ship_max.x - ship_min.x) * config_float(measurement, "marker_height_ratio", measurement_path),
		config_float(measurement, "marker_min_height", measurement_path)
	)
	var station_margin: float = (ship_max.x - ship_min.x) * config_float(dims, "cradle_end_margin_ratio", dims_path)
	for index in range(station_count):
		var t: float = 0.0 if station_count <= 1 else float(index) / float(station_count - 1)
		var marker_x: float = lerpf(ship_min.x + station_margin, ship_max.x - station_margin, t)
		for side in [-1.0, 1.0]:
			var marker_z: float = center_z + side * dock_half_width * marker_lateral_ratio
			lines.append(PackedVector3Array([
				Vector3(marker_x, line_y, marker_z),
				Vector3(marker_x, line_y + marker_height, marker_z)
			]))
	return lines

static func _make_material(group: String, spec: Dictionary) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	var path := "dry_dock.materials.%s" % group
	material.albedo_color = PaletteData.resolve_required(config_string(spec, "color", path), path + ".color")
	material.metallic = clampf(config_float(spec, "metallic", path), 0.0, 1.0)
	material.roughness = clampf(config_float(spec, "roughness", path), 0.05, 1.0)
	var emission := config_float(spec, "emission", path)
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = emission
	return material

static func _make_measurement_material(config: Dictionary) -> StandardMaterial3D:
	var measurement: Dictionary = config_dictionary(config, "measurement", "dry_dock")
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var color := PaletteData.resolve_required(
		config_string(measurement, "color", "dry_dock.measurement"),
		"dry_dock.measurement.color"
	)
	material.albedo_color = PaletteData.with_alpha(
		color,
		config_float(measurement, "line_alpha", "dry_dock.measurement")
	)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

static func _expand_transform_bounds(transform: Transform3D, bounds_state: Dictionary) -> void:
	for x in [-0.5, 0.5]:
		for y in [-0.5, 0.5]:
			for z in [-0.5, 0.5]:
				var point: Vector3 = transform * Vector3(x, y, z)
				bounds_state["min"] = (bounds_state["min"] as Vector3).min(point)
				bounds_state["max"] = (bounds_state["max"] as Vector3).max(point)

static func _signature(placements: Array[Dictionary], lines: Array[PackedVector3Array]) -> String:
	var parts := PackedStringArray()
	for placement in placements:
		var transform: Transform3D = placement.get("transform", Transform3D.IDENTITY)
		var size: Vector3 = placement.get("size", Vector3.ZERO)
		parts.append("%s|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f|%.3f,%.3f,%.3f" % [
			str(placement.get("group", "")),
			transform.origin.x, transform.origin.y, transform.origin.z,
			transform.basis.x.x, transform.basis.y.y, transform.basis.z.z,
			size.x, size.y, size.z
		])
	parts.append("lines:%d" % lines.size())
	return ";".join(parts)
