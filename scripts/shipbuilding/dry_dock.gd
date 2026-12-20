class_name OrbitalDryDock
extends Node3D

const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")

var config: Dictionary = {}
var _materials: Dictionary = {}
var _unit_box: BoxMesh
var _fixed_rig: Node3D
var _fixture_root: Node3D
var _work_light_root: Node3D
var _fixtures: Dictionary = {}
var _states: Dictionary = {}
var _plan: Dictionary = {}
var _built: bool = false
var _animating: bool = false

func _ready() -> void:
	_ensure_built()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	config = DryDockBuilderScript.load_config()
	_unit_box = BoxMesh.new()
	_unit_box.size = Vector3.ONE
	for group in DryDockBuilderScript.config_dictionary(config, "materials", "dry_dock").keys():
		_materials[group] = DryDockBuilderScript.make_material(group, config)
	_fixed_rig = Node3D.new()
	_fixed_rig.name = "FixedRig"
	add_child(_fixed_rig)
	_fixture_root = Node3D.new()
	_fixture_root.name = "AdaptiveFixtures"
	add_child(_fixture_root)
	_work_light_root = Node3D.new()
	_work_light_root.name = "WorkLights"
	add_child(_work_light_root)
	_build_fixed_rig()
	_build_fixture_nodes()

func get_model_id() -> String:
	_ensure_built()
	return DryDockBuilderScript.config_string(config, "model_id", "dry_dock")

func get_fixed_rig_node() -> Node3D:
	_ensure_built()
	return _fixed_rig

func get_fixed_rig_primitive_count() -> int:
	_ensure_built()
	var count := 0
	for child in _fixed_rig.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			count += 1
	return count

func get_fixture_node(fixture_id: String) -> Node3D:
	_ensure_built()
	if not _fixtures.has(fixture_id):
		return null
	return (_fixtures[fixture_id] as Dictionary).get("node", null)

func get_fixture_ids() -> Array[String]:
	_ensure_built()
	var ids: Array[String] = []
	for key in _fixtures.keys():
		ids.append(str(key))
	ids.sort()
	return ids

func get_plan() -> Dictionary:
	return _plan

func is_animating() -> bool:
	return _animating

func get_fixture_pose(fixture_id: String, settled: bool = false) -> Dictionary:
	_ensure_built()
	if not _states.has(fixture_id):
		return {}
	var state: Dictionary = _states[fixture_id]
	return _copy_pose(state.get("target", {}) if settled else state.get("current", {}))

func apply_plan(plan: Dictionary, immediate: bool = false) -> void:
	_ensure_built()
	if plan.is_empty():
		return
	var had_plan := not _plan.is_empty()
	_plan = plan
	var duration := DryDockBuilderScript.get_work_animation_duration(config)
	var active_ids: Dictionary = {}
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		var fixture_id := str(fixture.get("id", ""))
		if fixture_id.is_empty() or not _fixtures.has(fixture_id):
			continue
		active_ids[fixture_id] = true
		var entry: Dictionary = _fixtures[fixture_id]
		var node: Node3D = entry.get("node", null)
		if node != null:
			node.visible = true
		var target := _copy_pose(fixture.get("pose", {}))
		if immediate or not _states.has(fixture_id):
			var start_pose := _copy_pose(target)
			if had_plan and not immediate and fixture.has("retracted_pose"):
				start_pose = _copy_pose(fixture.get("retracted_pose", target))
			var settled := immediate or not had_plan
			_states[fixture_id] = {
				"from": start_pose,
				"target": _copy_pose(target),
				"current": start_pose,
				"elapsed": duration if settled else 0.0,
				"duration": duration
			}
			_apply_pose(entry, start_pose)
		else:
			var state: Dictionary = _states[fixture_id]
			state["from"] = _copy_pose(state.get("current", target))
			state["target"] = _copy_pose(target)
			state["elapsed"] = 0.0
			state["duration"] = duration
			_states[fixture_id] = state
	_animating = not immediate
	for fixture_id in _fixtures.keys():
		if active_ids.has(fixture_id):
			continue
		var entry: Dictionary = _fixtures[fixture_id]
		var node: Node3D = entry.get("node", null)
		if node != null:
			node.visible = false
		_states.erase(fixture_id)
	set_process(_animating)

func settle_immediately() -> void:
	for fixture_id in _states.keys():
		var state: Dictionary = _states[fixture_id]
		state["current"] = _copy_pose(state.get("target", {}))
		state["elapsed"] = float(state.get("duration", 0.0))
		_states[fixture_id] = state
		if _fixtures.has(fixture_id):
			_apply_pose(_fixtures[fixture_id], state["current"])
	_animating = false
	set_process(false)

func _process(delta: float) -> void:
	if not _built:
		return
	var still_animating := false
	for fixture_id in _states.keys():
		var state: Dictionary = _states[fixture_id]
		var duration: float = maxf(float(state.get("duration", 0.0)), 0.001)
		var elapsed: float = minf(float(state.get("elapsed", 0.0)) + delta, duration)
		state["elapsed"] = elapsed
		var raw := elapsed / duration
		var eased := raw * raw * (3.0 - 2.0 * raw)
		var current := _interpolate_pose(state.get("from", {}), state.get("target", {}), eased)
		state["current"] = current
		_states[fixture_id] = state
		if _fixtures.has(fixture_id):
			_apply_pose(_fixtures[fixture_id], current)
		if elapsed < duration:
			still_animating = true
	_animating = still_animating
	if not still_animating:
		set_process(false)

func _interpolate_pose(from: Dictionary, target: Dictionary, alpha: float) -> Dictionary:
	var result: Dictionary = {}
	for key in target.keys():
		var target_value = target[key]
		var from_value = from.get(key, target_value)
		if target_value is Vector3 and from_value is Vector3:
			result[key] = (from_value as Vector3).lerp(target_value as Vector3, alpha)
		elif target_value is float or target_value is int:
			result[key] = lerpf(float(from_value), float(target_value), alpha)
		elif target_value is bool:
			result[key] = bool(target_value) if alpha >= 0.5 else bool(from_value)
		else:
			result[key] = target_value
	return result

func _copy_pose(pose: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in pose.keys():
		result[key] = pose[key]
	return result

func _add_unit_box(parent: Node, node_name: String, size: Vector3, position: Vector3, material_group: String, rotation: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = _unit_box
	var base := Basis.from_euler(rotation)
	instance.transform = Transform3D(base * Basis.from_scale(size), position)
	instance.material_override = _materials.get(material_group, null)
	parent.add_child(instance)
	return instance

func _add_segment(parent: Node, node_name: String, material_group: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = _unit_box
	instance.material_override = _materials.get(material_group, null)
	parent.add_child(instance)
	return instance

func _set_segment(node: MeshInstance3D, start: Vector3, end: Vector3, thickness: float) -> void:
	var delta := end - start
	var length := delta.length()
	if length <= 0.0001:
		node.visible = false
		return
	var direction := delta / length
	var up := Vector3.UP
	if absf(direction.dot(Vector3.UP)) > 0.95:
		up = Vector3.BACK
	var basis := Basis.looking_at(direction, up) * Basis.from_scale(Vector3(thickness, thickness, length))
	node.transform = Transform3D(basis, (start + end) * 0.5)
	node.visible = true

func _build_fixed_rig() -> void:
	var rig: Dictionary = DryDockBuilderScript.config_dictionary(config, "rig", "dry_dock")
	_build_keel_rail(rig)
	_build_side_rails(rig)
	_build_arches(rig)
	_build_station(rig)

func _build_keel_rail(rig: Dictionary) -> void:
	var keel: Dictionary = DryDockBuilderScript.config_dictionary(rig, "keel_rail", "dry_dock.rig")
	var rail_path := "dry_dock.rig.keel_rail"
	var center := DryDockBuilderScript.config_vector3(keel, "center", rail_path)
	var size := DryDockBuilderScript.config_vector3(keel, "size", rail_path)
	_add_unit_box(_fixed_rig, "KeelSpineRail", size, center, "rail")
	var top_size := DryDockBuilderScript.config_vector3(keel, "top_rail_size", rail_path)
	var top_center := center + Vector3(0.0, size.y * 0.5 + top_size.y * 0.5, 0.0)
	_add_unit_box(_fixed_rig, "KeelTopRail", top_size, top_center, "frame_light")
	var min_x := center.x - size.x * 0.5
	var max_x := center.x + size.x * 0.5
	var strip_count := DryDockBuilderScript.config_int(keel, "hazard_strip_count", rail_path)
	var strip_size := DryDockBuilderScript.config_vector3(keel, "hazard_strip_size", rail_path)
	var strip_y := top_center.y + top_size.y * 0.5 + strip_size.y * 0.5
	for index in range(strip_count):
		var ratio := 0.5 if strip_count <= 1 else float(index) / float(strip_count - 1)
		var strip_x := lerpf(min_x + strip_size.x, max_x - strip_size.x, ratio)
		var group := "hazard" if index % 2 == 0 else "hazard_dark"
		_add_unit_box(_fixed_rig, "KeelHazard%02d" % index, strip_size, Vector3(strip_x, strip_y, center.z), group)
	var support_count := DryDockBuilderScript.config_int(keel, "support_count", rail_path)
	var support_size := DryDockBuilderScript.config_vector3(keel, "support_size", rail_path)
	var support_y := center.y - size.y * 0.5 - support_size.y * 0.5
	for index in range(support_count):
		var ratio := 0.5 if support_count <= 1 else float(index) / float(support_count - 1)
		var support_x := lerpf(min_x + support_size.x, max_x - support_size.x, ratio)
		_add_unit_box(_fixed_rig, "KeelMount%02d" % index, support_size, Vector3(support_x, support_y, center.z), "frame")
	var panel_size := DryDockBuilderScript.config_vector3(keel, "panel_line_size", rail_path)
	for index in range(support_count):
		var ratio := 0.5 if support_count <= 1 else (float(index) + 0.5) / float(support_count)
		var line_x := lerpf(min_x + panel_size.x, max_x - panel_size.x, ratio)
		_add_unit_box(
			_fixed_rig,
			"KeelPanelLine%02d" % index,
			panel_size,
			Vector3(line_x, center.y, center.z + size.z * 0.5),
			"panel_line"
		)

func _build_side_rails(rig: Dictionary) -> void:
	var side: Dictionary = DryDockBuilderScript.config_dictionary(rig, "side_rails", "dry_dock.rig")
	var path := "dry_dock.rig.side_rails"
	var z_values := DryDockBuilderScript.config_array(side, "z_positions", path)
	var y := DryDockBuilderScript.config_float(side, "y", path)
	var length := DryDockBuilderScript.config_float(side, "length", path)
	var size := DryDockBuilderScript.config_vector3(side, "size", path)
	var marker_count := DryDockBuilderScript.config_int(side, "marker_count", path)
	var marker_size := DryDockBuilderScript.config_vector3(side, "marker_size", path)
	for side_index in range(z_values.size()):
		var z := float(z_values[side_index])
		var side_name := "Port" if z < 0.0 else "Starboard"
		_add_unit_box(_fixed_rig, "%sGantryRail" % side_name, Vector3(length, size.y, size.z), Vector3(0.0, y, z), "rail")
		for index in range(marker_count):
			var ratio := 0.5 if marker_count <= 1 else float(index) / float(marker_count - 1)
			var marker_x := lerpf(-length * 0.5 + marker_size.x, length * 0.5 - marker_size.x, ratio)
			var marker_pos := Vector3(marker_x, y + size.y * 0.5 + marker_size.y * 0.5, z)
			_add_unit_box(
				_fixed_rig,
				"%sRailTie%02d" % [side_name, index],
				marker_size,
				marker_pos,
				"hazard" if index % 2 == 0 else "frame_light"
			)

func _build_arches(rig: Dictionary) -> void:
	var arches: Dictionary = DryDockBuilderScript.config_dictionary(rig, "arches", "dry_dock.rig")
	var path := "dry_dock.rig.arches"
	var x_positions := DryDockBuilderScript.config_array(arches, "x_positions", path)
	var base_y := DryDockBuilderScript.config_float(arches, "base_y", path)
	var top_y := DryDockBuilderScript.config_float(arches, "top_y", path)
	var half_width := DryDockBuilderScript.config_float(arches, "half_width", path)
	var post_width := DryDockBuilderScript.config_float(arches, "post_width", path)
	var post_depth := DryDockBuilderScript.config_float(arches, "post_depth", path)
	var top_beam_size := DryDockBuilderScript.config_vector3(arches, "top_beam_size", path)
	var base_beam_size := DryDockBuilderScript.config_vector3(arches, "base_beam_size", path)
	var brace_width := DryDockBuilderScript.config_float(arches, "brace_width", path)
	var brace_angle := deg_to_rad(DryDockBuilderScript.config_float(arches, "brace_angle_deg", path))
	var arch_height := maxf(top_y - base_y, 0.1)
	var arch_mid_y := (top_y + base_y) * 0.5
	var brace_length := sqrt(arch_height * arch_height + half_width * half_width)
	for arch_index in range(x_positions.size()):
		var arch_x := float(x_positions[arch_index])
		for side in [-1.0, 1.0]:
			_add_unit_box(
				_fixed_rig,
				"Arch%dPost%s" % [arch_index, "Port" if side < 0.0 else "Starboard"],
				Vector3(post_width, arch_height, post_depth),
				Vector3(arch_x, arch_mid_y, side * half_width),
				"frame"
			)
		_add_unit_box(_fixed_rig, "Arch%dTopBeam" % arch_index, top_beam_size, Vector3(arch_x, top_y, 0.0), "frame_light")
		_add_unit_box(_fixed_rig, "Arch%dBaseBeam" % arch_index, base_beam_size, Vector3(arch_x, base_y, 0.0), "frame")
		for brace_sign in [-1.0, 1.0]:
			_add_unit_box(
				_fixed_rig,
				"Arch%dBrace%s" % [arch_index, "A" if brace_sign < 0.0 else "B"],
				Vector3(brace_width, brace_length, brace_width),
				Vector3(arch_x, arch_mid_y, 0.0),
				"panel_line",
				Vector3(brace_sign * brace_angle, 0.0, 0.0)
			)

func _build_station(rig: Dictionary) -> void:
	var station: Dictionary = DryDockBuilderScript.config_dictionary(rig, "station", "dry_dock.rig")
	var path := "dry_dock.rig.station"
	var core_center := DryDockBuilderScript.config_vector3(station, "core_center", path)
	var core_size := DryDockBuilderScript.config_vector3(station, "core_size", path)
	var spine_center := DryDockBuilderScript.config_vector3(station, "spine_center", path)
	var spine_size := DryDockBuilderScript.config_vector3(station, "spine_size", path)
	_add_unit_box(_fixed_rig, "DockStationCore", core_size, core_center, "station")
	_add_unit_box(_fixed_rig, "DockStationSpine", spine_size, spine_center, "station")
	var pylon_x_values := DryDockBuilderScript.config_array(station, "pylon_x_positions", path)
	var pylon_y := DryDockBuilderScript.config_float(station, "pylon_center_y", path)
	var pylon_size := DryDockBuilderScript.config_vector3(station, "pylon_size", path)
	var side_z_values := DryDockBuilderScript.config_array(station, "side_pylon_z_positions", path)
	var side_y := DryDockBuilderScript.config_float(station, "side_pylon_center_y", path)
	var side_size := DryDockBuilderScript.config_vector3(station, "side_pylon_size", path)
	var keel: Dictionary = DryDockBuilderScript.config_dictionary(rig, "keel_rail", "dry_dock.rig")
	var keel_center := DryDockBuilderScript.config_vector3(keel, "center", "dry_dock.rig.keel_rail")
	var keel_size := DryDockBuilderScript.config_vector3(keel, "size", "dry_dock.rig.keel_rail")
	for index in range(pylon_x_values.size()):
		var pylon_x := float(pylon_x_values[index])
		_add_unit_box(_fixed_rig, "KeelPylon%02d" % index, pylon_size, Vector3(pylon_x, pylon_y, keel_center.z), "station")
		for side_index in range(side_z_values.size()):
			var z := float(side_z_values[side_index])
			_add_unit_box(
				_fixed_rig,
				"GantryPylon%02d_%d" % [index, side_index],
				side_size,
				Vector3(pylon_x, side_y, z),
				"station"
			)
	_add_unit_box(
		_fixed_rig,
		"KeelCoreLink",
		Vector3(pylon_size.x, pylon_size.y, maxf(spine_size.z, keel_size.z)),
		Vector3(core_center.x + core_size.x * 0.35, pylon_y, keel_center.z),
		"frame"
	)
	_add_work_lights()

func _add_work_lights() -> void:
	var rig: Dictionary = DryDockBuilderScript.config_dictionary(config, "rig", "dry_dock")
	var arches: Dictionary = DryDockBuilderScript.config_dictionary(rig, "arches", "dry_dock.rig")
	var path := "dry_dock.rig.arches"
	var light_positions := DryDockBuilderScript.config_array(arches, "light_positions", path)
	var light_size := DryDockBuilderScript.config_vector3(arches, "light_size", path)
	var lighting: Dictionary = DryDockBuilderScript.config_dictionary(config, "lighting", "dry_dock")
	var light_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(lighting, "work_light_color", "dry_dock.lighting"),
		"dry_dock.lighting.work_light_color"
	)
	var light_energy := DryDockBuilderScript.config_float(lighting, "work_light_energy", "dry_dock.lighting")
	var light_range := DryDockBuilderScript.config_float(lighting, "work_light_range", "dry_dock.lighting")
	for index in range(light_positions.size()):
		var raw: Array = light_positions[index]
		var position := Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
		_add_unit_box(_fixed_rig, "ArchWorkLight%02d" % index, light_size, position, "light")
		var omni := OmniLight3D.new()
		omni.name = "WorkLight%02d" % index
		omni.position = position
		omni.light_color = light_color
		omni.light_energy = light_energy
		omni.omni_range = light_range
		omni.shadow_enabled = false
		_work_light_root.add_child(omni)

func _build_fixture_nodes() -> void:
	var fixtures_cfg: Dictionary = DryDockBuilderScript.config_dictionary(config, "fixtures", "dry_dock")
	var cradle_count := DryDockBuilderScript.config_int(fixtures_cfg, "cradle_count", "dry_dock.fixtures")
	var cradle_cfg: Dictionary = DryDockBuilderScript.config_dictionary(fixtures_cfg, "cradle", "dry_dock.fixtures")
	var clamps_cfg: Dictionary = DryDockBuilderScript.config_dictionary(fixtures_cfg, "clamps", "dry_dock.fixtures")
	var stations := DryDockBuilderScript.config_array(clamps_cfg, "stations", "dry_dock.fixtures.clamps")
	var side_rails: Dictionary = DryDockBuilderScript.config_dictionary(config.get("rig", {}), "side_rails", "dry_dock.rig")
	var side_z := DryDockBuilderScript.config_array(side_rails, "z_positions", "dry_dock.rig.side_rails")
	for index in range(cradle_count):
		_build_cradle_node("cradle_%02d" % index, cradle_cfg)
	for station_index in range(stations.size()):
		for raw_z in side_z:
			var side_name := "port" if float(raw_z) < 0.0 else "starboard"
			_build_clamp_node("clamp_%s_%d" % [side_name, station_index], clamps_cfg)
	for end_index in range(2):
		_build_end_stop_node("end_stop_%d" % end_index, fixtures_cfg)

func _build_cradle_node(fixture_id: String, cradle_cfg: Dictionary) -> void:
	var root := Node3D.new()
	root.name = fixture_id
	_fixture_root.add_child(root)
	var post_width := DryDockBuilderScript.config_float(cradle_cfg, "post_width", "dry_dock.fixtures.cradle")
	var post_depth := DryDockBuilderScript.config_float(cradle_cfg, "post_depth", "dry_dock.fixtures.cradle")
	var saddle_size := DryDockBuilderScript.config_vector3(cradle_cfg, "saddle_size", "dry_dock.fixtures.cradle")
	var cheek_size := DryDockBuilderScript.config_vector3(cradle_cfg, "cheek_size", "dry_dock.fixtures.cradle")
	var hazard_size := DryDockBuilderScript.config_vector3(cradle_cfg, "hazard_size", "dry_dock.fixtures.cradle")
	var post := _add_segment(root, "TelescopingPost", "cradle")
	var pad := _add_segment(root, "CradleSaddle", "fixture")
	var cheek_a := _add_segment(root, "CradleCheekA", "fixture")
	var cheek_b := _add_segment(root, "CradleCheekB", "fixture")
	var hazard := _add_segment(root, "CradleHazardBand", "hazard")
	_fixtures[fixture_id] = {
		"node": root,
		"kind": "cradle",
		"post": post,
		"pad": pad,
		"cheek_a": cheek_a,
		"cheek_b": cheek_b,
		"hazard": hazard,
		"post_width": post_width,
		"post_depth": post_depth,
		"saddle_size": saddle_size,
		"cheek_size": cheek_size,
		"hazard_size": hazard_size
	}

func _build_clamp_node(fixture_id: String, clamps_cfg: Dictionary) -> void:
	var root := Node3D.new()
	root.name = fixture_id
	_fixture_root.add_child(root)
	var carriage_size := DryDockBuilderScript.config_vector3(clamps_cfg, "carriage_size", "dry_dock.fixtures.clamps")
	var hazard_size := DryDockBuilderScript.config_vector3(clamps_cfg, "hazard_size", "dry_dock.fixtures.clamps")
	var arm_thickness := DryDockBuilderScript.config_float(clamps_cfg, "arm_thickness", "dry_dock.fixtures.clamps")
	var jaw_size := DryDockBuilderScript.config_vector3(clamps_cfg, "jaw_size", "dry_dock.fixtures.clamps")
	var carriage := _add_segment(root, "RailCarriage", "fixture")
	var hazard := _add_segment(root, "CarriageHazardBand", "hazard")
	var shoulder := _add_segment(root, "ShoulderArm", "fixture")
	var forearm := _add_segment(root, "Forearm", "fixture")
	var elbow := _add_segment(root, "ElbowJoint", "frame_light")
	var jaw := _add_segment(root, "ClampJaw", "accent")
	_fixtures[fixture_id] = {
		"node": root,
		"kind": "clamp",
		"carriage": carriage,
		"hazard": hazard,
		"shoulder": shoulder,
		"forearm": forearm,
		"elbow": elbow,
		"jaw": jaw,
		"carriage_size": carriage_size,
		"hazard_size": hazard_size,
		"arm_thickness": arm_thickness,
		"jaw_size": jaw_size
	}

func _build_end_stop_node(fixture_id: String, fixtures_cfg: Dictionary) -> void:
	var root := Node3D.new()
	root.name = fixture_id
	_fixture_root.add_child(root)
	var end_cfg: Dictionary = DryDockBuilderScript.config_dictionary(fixtures_cfg, "end_braces", "dry_dock.fixtures")
	var carriage_size := DryDockBuilderScript.config_vector3(end_cfg, "carriage_size", "dry_dock.fixtures.end_braces")
	var hazard_size := DryDockBuilderScript.config_vector3(end_cfg, "hazard_size", "dry_dock.fixtures.end_braces")
	var post_width := DryDockBuilderScript.config_float(end_cfg, "post_width", "dry_dock.fixtures.end_braces")
	var post_depth := DryDockBuilderScript.config_float(end_cfg, "post_depth", "dry_dock.fixtures.end_braces")
	var plate_thickness := DryDockBuilderScript.config_float(end_cfg, "plate_thickness", "dry_dock.fixtures.end_braces")
	var plate := _add_segment(root, "EndPlate", "fixture")
	var push_pad := _add_segment(root, "EndPushPad", "accent")
	var post := _add_segment(root, "EndPost", "cradle")
	var carriage := _add_segment(root, "EndRailCarriage", "frame_light")
	var hazard := _add_segment(root, "EndHazardBand", "hazard")
	_fixtures[fixture_id] = {
		"node": root,
		"kind": "end_brace",
		"plate": plate,
		"push_pad": push_pad,
		"post": post,
		"carriage": carriage,
		"hazard": hazard,
		"carriage_size": carriage_size,
		"hazard_size": hazard_size,
		"post_width": post_width,
		"post_depth": post_depth,
		"plate_thickness": plate_thickness,
		"side": -1.0 if fixture_id.ends_with("_0") else 1.0
	}

func _apply_pose(entry: Dictionary, pose: Dictionary) -> void:
	var root: Node3D = entry.get("node", null)
	if root == null:
		return
	var kind := str(entry.get("kind", ""))
	match kind:
		"cradle":
			_apply_cradle_pose(entry, pose)
		"clamp":
			_apply_clamp_pose(entry, pose)
		"end_brace":
			_apply_end_stop_pose(entry, pose)

func _apply_cradle_pose(entry: Dictionary, pose: Dictionary) -> void:
	var root: Node3D = entry["node"]
	var rail_point: Vector3 = pose.get("rail_point", Vector3.ZERO)
	var pad_center: Vector3 = pose.get("pad_center", rail_point)
	var post_height: float = float(pose.get("post_height", 0.0))
	root.position = rail_point
	var post: MeshInstance3D = entry["post"]
	post.visible = post_height > 0.001
	post.transform = Transform3D(Basis.from_scale(Vector3(float(entry["post_width"]), post_height, float(entry["post_depth"]))), Vector3(0.0, post_height * 0.5, 0.0))
	var saddle: Vector3 = entry["saddle_size"]
	var cheek: Vector3 = entry["cheek_size"]
	var local_pad := pad_center - rail_point
	var pad: MeshInstance3D = entry["pad"]
	pad.transform = Transform3D(Basis.from_scale(saddle), local_pad)
	var cheek_y := local_pad.y + saddle.y * 0.5 - cheek.y * 0.5
	var cheek_offset := saddle.z * 0.5 + cheek.z * 0.5
	(entry["cheek_a"] as MeshInstance3D).transform = Transform3D(Basis.from_scale(cheek), Vector3(0.0, cheek_y, local_pad.z + cheek_offset))
	(entry["cheek_b"] as MeshInstance3D).transform = Transform3D(Basis.from_scale(cheek), Vector3(0.0, cheek_y, local_pad.z - cheek_offset))
	var hazard_size: Vector3 = entry["hazard_size"]
	(entry["hazard"] as MeshInstance3D).transform = Transform3D(
		Basis.from_scale(hazard_size),
		Vector3(0.0, minf(hazard_size.y * 0.5 + 0.02, post_height), 0.0)
	)

func _apply_clamp_pose(entry: Dictionary, pose: Dictionary) -> void:
	var root: Node3D = entry["node"]
	var base: Vector3 = pose.get("base", Vector3.ZERO)
	var elbow_world: Vector3 = pose.get("elbow", base)
	var grip_world: Vector3 = pose.get("grip", base)
	root.position = base
	var carriage_size: Vector3 = entry["carriage_size"]
	(entry["carriage"] as MeshInstance3D).transform = Transform3D(
		Basis.from_scale(carriage_size),
		Vector3(0.0, -carriage_size.y * 0.5, 0.0)
	)
	var hazard_size: Vector3 = entry["hazard_size"]
	(entry["hazard"] as MeshInstance3D).transform = Transform3D(
		Basis.from_scale(hazard_size),
		Vector3(0.0, -carriage_size.y * 0.5, carriage_size.z * 0.5 + hazard_size.z * 0.5)
	)
	var elbow := elbow_world - base
	var grip := grip_world - base
	_set_segment(entry["shoulder"], Vector3.ZERO, elbow, float(entry["arm_thickness"]))
	_set_segment(entry["forearm"], elbow, grip, float(entry["arm_thickness"]))
	var joint_size := float(entry["arm_thickness"]) * 1.6
	(entry["elbow"] as MeshInstance3D).transform = Transform3D(Basis.from_scale(Vector3.ONE * joint_size), elbow)
	var jaw_size: Vector3 = entry["jaw_size"]
	(entry["jaw"] as MeshInstance3D).transform = Transform3D(Basis.from_scale(jaw_size), grip)

func _apply_end_stop_pose(entry: Dictionary, pose: Dictionary) -> void:
	var root: Node3D = entry["node"]
	var plate_center: Vector3 = pose.get("plate_center", Vector3.ZERO)
	var rail_point: Vector3 = pose.get("rail_point", plate_center)
	var post_height: float = float(pose.get("post_height", 0.0))
	root.position = plate_center
	var plate_w := float(entry["plate_thickness"])
	var plate: MeshInstance3D = entry["plate"]
	var default_size := Vector3(
		plate_w,
		float(entry.get("post_width", plate_w)),
		float(entry.get("post_depth", plate_w))
	)
	var size: Vector3 = pose.get("plate_size", default_size)
	plate.transform = Transform3D(Basis.from_scale(size), Vector3.ZERO)
	var push_pad_size := Vector3(plate_w * 0.62, size.y * 0.72, size.z * 0.72)
	(entry["push_pad"] as MeshInstance3D).transform = Transform3D(
		Basis.from_scale(push_pad_size),
		Vector3(float(entry.get("side", -1.0)) * plate_w * 0.42, 0.0, 0.0)
	)
	var post: MeshInstance3D = entry["post"]
	post.visible = post_height > 0.001
	post.transform = Transform3D(
		Basis.from_scale(Vector3(float(entry["post_width"]), post_height, float(entry["post_depth"]))),
		Vector3(0.0, -post_height * 0.5, 0.0)
	)
	var local_rail := rail_point - plate_center
	var carriage_size: Vector3 = entry["carriage_size"]
	(entry["carriage"] as MeshInstance3D).transform = Transform3D(Basis.from_scale(carriage_size), local_rail)
	var hazard_size: Vector3 = entry["hazard_size"]
	(entry["hazard"] as MeshInstance3D).transform = Transform3D(
		Basis.from_scale(hazard_size),
		local_rail + Vector3(0.0, carriage_size.y * 0.5 + hazard_size.y * 0.5, 0.0)
	)
