class_name ShipVisualBuilder
extends RefCounted

const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")

const DETAIL_FULL := "full"
const DETAIL_REDUCED := "reduced"

const EPSILON := 0.000001

## Single graph-to-visual renderer shared by the shipyard editor, live battle
## ships, and detached sections. Everything is authored in ship-local combat
## space (the same space StructuralGeometry ray-casts against), so what the
## player sees is exactly what combat can hit.
static func build(parent: Node3D, options: Dictionary) -> Dictionary:
	var result := {
		"root": null,
		"edge_nodes": {},
		"panel_nodes": {},
		"module_nodes": {},
		"node_nodes": {},
		"weapon_pivots": {},
		"bounds_min": Vector3(INF, INF, INF),
		"bounds_max": Vector3(-INF, -INF, -INF),
		"counts": {"girders": 0, "panels": 0, "modules": 0, "joints": 0, "silhouette": 0}
	}
	if parent == null:
		return result
	var design = options.get("design", null)
	if design == null:
		return result
	var config: Dictionary = options.get("config", {})
	var combat_config: Dictionary = options.get("combat_config", {})
	var components: Dictionary = options.get("components", {})
	var detail := str(options.get("detail", DETAIL_FULL))
	var offset: Vector3 = options.get("offset", Vector3.ZERO)
	var team_color = options.get("team_color", null)
	var selection_type := str(options.get("selection_type", ""))
	var selection_id := str(options.get("selection_id", ""))
	var show_nodes := bool(options.get("show_nodes", true))
	var show_panels := bool(options.get("show_panels", true))
	var show_modules := bool(options.get("show_modules", true))
	var show_silhouette := bool(options.get("silhouette", false))
	var visuals: Dictionary = MaterialLibraryScript.load_config(config).get("visuals", {})

	var root := Node3D.new()
	root.name = str(options.get("name", "ShipVisuals"))
	parent.add_child(root)
	result["root"] = root

	var metrics: Dictionary = options.get("metrics", {})
	if metrics.is_empty():
		metrics = StructuralGeometryScript.build_metrics(design, config, combat_config)
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})

	for node_id in _sorted_keys(_node_positions(design)):
		var position: Vector3 = _node_positions(design)[node_id]
		_expand_bounds(result, position)

	var centroid := Vector3.ZERO
	var node_positions := _node_positions(design)
	if not node_positions.is_empty():
		for node_id in node_positions.keys():
			centroid += node_positions[node_id]
		centroid /= float(node_positions.size())

	var material_cache: Dictionary = {}
	for edge_id in _sorted_keys(edge_metrics):
		var metric: Dictionary = edge_metrics[edge_id]
		var holder := _build_girder(metric, visuals, detail, team_color, offset, material_cache)
		if holder == null:
			continue
		if selection_type == "edge" and selection_id == edge_id:
			tint_holder(holder, _selection_color(visuals), float(visuals.get("selection", {}).get("emission", 1.0)))
		root.add_child(holder)
		result["edge_nodes"][edge_id] = holder
		result["counts"]["girders"] = int(result["counts"]["girders"]) + 1

	if show_panels:
		for panel_id in _sorted_keys(panel_metrics):
			var metric: Dictionary = panel_metrics[panel_id]
			var holder := _build_panel(metric, visuals, detail, team_color, offset, centroid, material_cache)
			if holder == null:
				continue
			if selection_type == "panel" and selection_id == panel_id:
				tint_holder(holder, _selection_color(visuals), float(visuals.get("selection", {}).get("emission", 1.0)))
			root.add_child(holder)
			result["panel_nodes"][panel_id] = holder
			result["counts"]["panels"] = int(result["counts"]["panels"]) + 1

	var resolved_modules: Array = []
	if show_modules and not components.is_empty():
		resolved_modules = ModuleMountSystemScript.resolve_modules(design, components, config)
		var ordinals: Dictionary = {}
		for raw_module in resolved_modules:
			var module: Dictionary = raw_module
			if not bool(module.get("node_valid", false)) or not bool(module.get("component_valid", false)):
				continue
			var module_id := str(module.get("id", ""))
			var node_id := str(module.get("node", ""))
			var ordinal := int(ordinals.get(node_id, 0))
			ordinals[node_id] = ordinal + 1
			var holder := _build_module(module, ordinal, visuals, detail, team_color, offset, material_cache)
			if holder == null:
				continue
			if selection_type == "module" and selection_id == module_id:
				tint_holder(holder, _selection_color(visuals), float(visuals.get("selection", {}).get("emission", 1.0)))
			root.add_child(holder)
			result["module_nodes"][module_id] = holder
			result["counts"]["modules"] = int(result["counts"]["modules"]) + 1
			if str(module.get("category", "")) == "weapon":
				result["weapon_pivots"][module_id] = holder.get_meta("pivot_info", {})

	if show_nodes:
		var joint_config: Dictionary = visuals.get("node_joint", {})
		var core_id := MaterialLibraryScript.get_core_node_id(config)
		for node_id in _sorted_keys(node_positions):
			var position: Vector3 = node_positions[node_id] - offset
			var color := PaletteData.resolve(str(joint_config.get("core_color", "palette:ship.joint.core")), PaletteData.color("ship.joint.core")) if node_id == core_id else PaletteData.resolve(str(joint_config.get("color", "palette:ship.joint")), PaletteData.color("ship.joint"))
			if selection_type == "node" and selection_id == node_id:
				color = _selection_color(visuals)
			var joint := _make_joint(joint_config, color, detail)
			joint.position = position
			root.add_child(joint)
			result["node_nodes"][node_id] = joint
			result["counts"]["joints"] = int(result["counts"]["joints"]) + 1

	if show_silhouette:
		var silhouette := _build_silhouette(node_positions, visuals, offset)
		if silhouette != null:
			root.add_child(silhouette)
			result["counts"]["silhouette"] = 1

	return result

static func combat_to_graph_basis() -> Basis:
	return Basis(Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0))

static func _node_positions(design) -> Dictionary:
	var positions: Dictionary = {}
	if design == null:
		return positions
	for raw_node in design.nodes:
		if raw_node is Dictionary:
			var node: Dictionary = raw_node
			var node_id := str(node.get("id", ""))
			if node_id.is_empty():
				continue
			positions[node_id] = PanelSystemScript.graph_to_combat_vector(SkeletonGraphScript.array_to_vector(node.get("pos", [])))
	return positions

static func _expand_bounds(result: Dictionary, point: Vector3) -> void:
	result["bounds_min"] = (result["bounds_min"] as Vector3).min(point)
	result["bounds_max"] = (result["bounds_max"] as Vector3).max(point)

static func _sorted_keys(entries: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for key in entries.keys():
		keys.append(str(key))
	keys.sort()
	return keys

static func _selection_color(visuals: Dictionary) -> Color:
	return PaletteData.resolve(str(visuals.get("selection", {}).get("color", "palette:ship.selection")), PaletteData.color("ship.selection"))

static func _girder_profile(visuals: Dictionary, girder_type: String) -> Dictionary:
	var profiles: Dictionary = visuals.get("girder_profiles", {})
	if profiles.has(girder_type):
		return profiles[girder_type]
	return profiles.get("i_beam", {"shape": "box", "width": 0.2, "depth": 0.2, "color": "palette:ship.girder.i_beam"})

static func _material_treatment(visuals: Dictionary, material_id: String) -> Dictionary:
	var treatments: Dictionary = visuals.get("material_treatments", {})
	if treatments.has(material_id):
		return treatments[material_id]
	return treatments.get("steel", {"tint": "palette:ship.material.steel", "tint_strength": 0.3, "brightness": 0.85, "metallic": 0.7, "roughness": 0.45})

static func girder_color(visuals: Dictionary, girder_type: String, material_id: String, team_color = null) -> Color:
	var profile := _girder_profile(visuals, girder_type)
	var treatment := _material_treatment(visuals, material_id)
	var base := PaletteData.resolve(str(profile.get("color", "palette:ship.girder.i_beam")), PaletteData.color("ship.girder.i_beam"))
	var tint := PaletteData.resolve(str(treatment.get("tint", "palette:ship.material.steel")), PaletteData.color("ship.material.steel"))
	var color := base.lerp(tint, clampf(float(treatment.get("tint_strength", 0.3)), 0.0, 1.0))
	# Adjust value and saturation in HSV so the girder type keeps its hue: a
	# bright aluminum girder must still read as the same girder type as its
	# steel twin, only lighter and shinier.
	var brightness := maxf(float(treatment.get("brightness", 1.0)), 0.0)
	var saturation := maxf(float(treatment.get("saturation", 1.0)), 0.0)
	color = Color.from_hsv(color.h, clampf(color.s * saturation, 0.0, 1.0), clampf(color.v * brightness, 0.0, 1.0), color.a)
	if team_color is Color:
		var strength := clampf(float(visuals.get("team", {}).get("tint_strength", 0.4)), 0.0, 1.0)
		color = color.lerp(team_color, strength)
	return color

static func team_color(config: Dictionary, team: int) -> Color:
	var visuals: Dictionary = MaterialLibraryScript.load_config(config).get("visuals", {})
	var team_config: Dictionary = visuals.get("team", {})
	var fallback := PaletteData.color("ship.team.player") if team == 0 else PaletteData.color("ship.team.enemy")
	var key := "player_color" if team == 0 else "enemy_color"
	var raw := str(team_config.get(key, ""))
	if raw.is_empty():
		return fallback
	return PaletteData.resolve(raw, fallback)

static func team_label_color(visuals: Dictionary, team: int) -> Color:
	var team_config: Dictionary = visuals.get("team", {})
	var fallback := PaletteData.color("ship.team.player.label") if team == 0 else PaletteData.color("ship.team.enemy.label")
	var key := "player_label_color" if team == 0 else "enemy_label_color"
	var raw := str(team_config.get(key, ""))
	if raw.is_empty():
		return fallback
	return PaletteData.resolve(raw, fallback)

static func _material_for(visuals: Dictionary, girder_type: String, material_id: String, team_color, cache: Dictionary) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [girder_type, material_id, str(team_color)]
	if cache.has(key):
		return cache[key]
	var profile := _girder_profile(visuals, girder_type)
	var treatment := _material_treatment(visuals, material_id)
	var material := StandardMaterial3D.new()
	material.albedo_color = girder_color(visuals, girder_type, material_id, team_color)
	material.metallic = clampf(float(treatment.get("metallic", 0.7)), 0.0, 1.0)
	material.roughness = clampf(float(treatment.get("roughness", 0.45)), 0.0, 1.0)
	var emission := float(profile.get("emission", 0.0))
	if team_color is Color:
		emission += float(visuals.get("team", {}).get("emission_strength", 0.0))
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = emission
	cache[key] = material
	return material

static func _build_girder(metric: Dictionary, visuals: Dictionary, detail: String, team_color, offset: Vector3, cache: Dictionary) -> Node3D:
	var a: Vector3 = metric.get("a", Vector3.ZERO)
	var b: Vector3 = metric.get("b", Vector3.ZERO)
	var delta := b - a
	var length := delta.length()
	if length <= EPSILON:
		return null
	var girder_type := str(metric.get("girder_type", "i_beam"))
	var material_id := str(metric.get("material", "steel"))
	var profile := _girder_profile(visuals, girder_type)
	var basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var center: Vector3 = metric.get("center", (a + b) * 0.5)
	var holder := Node3D.new()
	holder.name = "Girder_%s" % str(metric.get("id", ""))
	holder.transform = Transform3D(basis, center - offset)
	var material := _material_for(visuals, girder_type, material_id, team_color, cache)
	var width := maxf(float(profile.get("width", 0.2)), 0.02)
	var depth := maxf(float(profile.get("depth", 0.2)), 0.02)
	var shape := str(profile.get("shape", "box"))
	if detail == DETAIL_REDUCED or shape == "box":
		_add_box(holder, Vector3(length, width, depth), Transform3D.IDENTITY, material)
		return holder
	match shape:
		"i_profile":
			var flange := clampf(float(profile.get("flange", 0.07)), 0.01, depth * 0.45)
			var web := clampf(float(profile.get("web", 0.06)), 0.01, width * 0.9)
			_add_box(holder, Vector3(length, width, flange), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, depth * 0.5 - flange * 0.5)), material)
			_add_box(holder, Vector3(length, width, flange), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5 + flange * 0.5)), material)
			_add_box(holder, Vector3(length, web, maxf(depth - flange * 2.0, 0.01)), Transform3D.IDENTITY, material)
		"lattice":
			var member := clampf(float(profile.get("member", 0.04)), 0.01, width * 0.5)
			var bays := maxi(int(profile.get("bays", 4)), 1)
			_add_box(holder, Vector3(length, member, member), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, depth * 0.5 - member * 0.5)), material)
			_add_box(holder, Vector3(length, member, member), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -depth * 0.5 + member * 0.5)), material)
			var bay_length := length / float(bays)
			for index in range(bays):
				var x_start := -length * 0.5 + bay_length * float(index)
				var z_start := depth * 0.5 - member * 0.5
				var z_end := -depth * 0.5 + member * 0.5
				if index % 2 == 1:
					var swap := z_start
					z_start = z_end
					z_end = swap
				var from := Vector3(x_start, 0.0, z_start)
				var to := Vector3(x_start + bay_length, 0.0, z_end)
				_add_box(holder, Vector3(member, member, from.distance_to(to)), _segment_transform(from, to), material)
		"crossed":
			var rod := clampf(float(profile.get("member", 0.038)), 0.01, width * 0.5)
			var half := maxf(width * 0.5 - rod * 0.5, 0.01)
			_add_box(holder, Vector3(length, rod, rod), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(45.0)), Vector3(0.0, half * 0.7071, half * 0.7071)), material)
			_add_box(holder, Vector3(length, rod, rod), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-45.0)), Vector3(0.0, -half * 0.7071, half * 0.7071)), material)
		_:
			_add_box(holder, Vector3(length, width, depth), Transform3D.IDENTITY, material)
	return holder

static func _segment_transform(from: Vector3, to: Vector3) -> Transform3D:
	var delta := to - from
	var length := delta.length()
	if length <= EPSILON:
		return Transform3D(Basis.IDENTITY, from)
	var direction := delta / length
	var up := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := up.cross(direction).normalized()
	var y_axis := direction.cross(x_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis, direction), (from + to) * 0.5)

static func segment_transform(from: Vector3, to: Vector3) -> Transform3D:
	return _segment_transform(from, to)

static func _build_panel(metric: Dictionary, visuals: Dictionary, detail: String, team_color, offset: Vector3, centroid: Vector3, cache: Dictionary) -> Node3D:
	var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
	if half.x <= EPSILON or half.y <= EPSILON:
		return null
	var panel_config: Dictionary = visuals.get("panel", {})
	var thickness := maxf(float(panel_config.get("visual_thickness", 0.09)), float(panel_config.get("min_visual_thickness", 0.045)))
	var span_scale := clampf(float(panel_config.get("visual_span_scale", 1.0)), 0.1, 1.0)
	var half_width := maxf(half.y * span_scale, 0.04)
	var basis: Basis = (metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized()
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var normal: Vector3 = metric.get("normal", basis.z)
	var outward := (center - centroid).dot(normal) >= 0.0
	var material_id := str(metric.get("material", "steel"))
	var treatment := _material_treatment(visuals, material_id)
	var holder := Node3D.new()
	holder.name = "Panel_%s" % str(metric.get("id", ""))
	holder.transform = Transform3D(basis, center - offset)
	var key := "panel|%s|%s|%s" % [material_id, str(outward), str(team_color)]
	var material: StandardMaterial3D = cache.get(key, null)
	if material == null:
		material = StandardMaterial3D.new()
		var base := PaletteData.resolve(str(panel_config.get("outer_color" if outward else "inner_color", "palette:ship.panel.outer")), PaletteData.color("ship.panel.outer"))
		var tint := PaletteData.resolve(str(treatment.get("tint", "palette:ship.material.steel")), PaletteData.color("ship.material.steel"))
		var color := base.lerp(tint, clampf(float(treatment.get("tint_strength", 0.3)) * 0.6, 0.0, 1.0))
		if team_color is Color:
			color = color.lerp(team_color, clampf(float(visuals.get("team", {}).get("tint_strength", 0.4)) * 0.8, 0.0, 1.0))
		material.albedo_color = PaletteData.with_alpha(color, float(panel_config.get("alpha", 1.0)))
		material.metallic = clampf(float(panel_config.get("metallic", 0.58)), 0.0, 1.0)
		material.roughness = clampf(float(panel_config.get("roughness", 0.44)), 0.0, 1.0)
		if material.albedo_color.a < 0.999:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache[key] = material
	_add_box(holder, Vector3(half.x * 2.0, half_width * 2.0, thickness), Transform3D.IDENTITY, material)
	if outward and detail == DETAIL_FULL:
		var skin_thickness := maxf(float(panel_config.get("outer_skin_thickness", 0.014)), 0.004)
		var skin_key := "skin|%s" % str(team_color)
		var skin_material: StandardMaterial3D = cache.get(skin_key, null)
		if skin_material == null:
			skin_material = StandardMaterial3D.new()
			var skin_color := PaletteData.resolve(str(panel_config.get("outer_skin_color", "palette:ship.panel.skin")), PaletteData.color("ship.panel.skin"))
			if team_color is Color:
				skin_color = skin_color.lerp(team_color, 0.35)
			skin_material.albedo_color = skin_color
			skin_material.metallic = 0.75
			skin_material.roughness = 0.22
			skin_material.emission_enabled = true
			skin_material.emission = skin_color
			skin_material.emission_energy_multiplier = 0.35
			cache[skin_key] = skin_material
		var inset := 0.86
		_add_box(holder, Vector3(half.x * 2.0 * inset, half_width * 2.0 * inset, skin_thickness), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, (thickness + skin_thickness) * 0.5)), skin_material)
	return holder

static func _build_module(module: Dictionary, ordinal: int, visuals: Dictionary, detail: String, team_color, offset: Vector3, cache: Dictionary) -> Node3D:
	var category := str(module.get("category", "utility"))
	var shapes: Dictionary = visuals.get("modules", {})
	var spec: Dictionary = shapes.get(category, shapes.get("utility", {"shape": "slab", "size": [0.24, 0.24, 0.24], "color": "palette:ship.module.utility"}))
	var size_array: Array = spec.get("size", [0.24, 0.24, 0.24])
	var size := Vector3(float(size_array[0]), float(size_array[1]), float(size_array[2]))
	if category == "weapon":
		size *= _weapon_scale(spec, module)
	var color := PaletteData.resolve(str(spec.get("color", "palette:ship.module.utility")), PaletteData.color("ship.module.utility"))
	if team_color is Color and category != "weapon":
		color = color.lerp(team_color, 0.25)
	var key := "module|%s|%s" % [category, str(team_color)]
	var material: StandardMaterial3D = cache.get(key, null)
	if material == null:
		material = StandardMaterial3D.new()
		material.albedo_color = color
		material.metallic = 0.55
		material.roughness = 0.32
		var emission := float(spec.get("emission", 0.0))
		if emission > 0.0:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = emission
		if bool(spec.get("transparent", false)):
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.albedo_color.a = 0.72
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache[key] = material
	var normal: Vector3 = module.get("combat_normal", Vector3(0.0, 0.0, -1.0))
	var origin: Vector3 = module.get("combat_origin", Vector3.ZERO)
	var basis := ModuleMountSystemScript.basis_for_forward(normal)
	var holder := Node3D.new()
	holder.name = "Module_%s" % str(module.get("id", ""))
	holder.transform = Transform3D(basis, origin - offset + normal * (size.y * 0.5 + float(ordinal) * (size.y + 0.06)))
	var shape := str(spec.get("shape", "slab"))
	var pivot_info := {}
	match shape:
		"octa":
			var mesh := SphereMesh.new()
			mesh.radius = size.x * 0.5
			mesh.height = size.y
			mesh.radial_segments = 4
			mesh.rings = 2
			_add_mesh(holder, mesh, Transform3D.IDENTITY, material)
		"cone":
			var mesh := CylinderMesh.new()
			mesh.top_radius = size.x * 0.5
			mesh.bottom_radius = size.x * 0.08
			mesh.height = size.y
			mesh.radial_segments = 10
			mesh.rings = 1
			_add_mesh(holder, mesh, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, -size.y * 0.5)), material)
		"dome":
			var mesh := SphereMesh.new()
			mesh.radius = size.x * 0.5
			mesh.height = size.y * 2.0
			mesh.is_hemisphere = true
			mesh.radial_segments = 12
			mesh.rings = 4
			_add_mesh(holder, mesh, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), material)
		"turret":
			var base := _add_box(holder, Vector3(size.x, size.y, size.x), Transform3D.IDENTITY, material)
			var pivot := Node3D.new()
			pivot.name = "MountPivot"
			pivot.position = Vector3(0.0, size.y * 0.3, 0.0)
			holder.add_child(pivot)
			var barrel_length := size.z
			var barrel := _add_box(pivot, Vector3(size.x * 0.3, size.y * 0.5, barrel_length), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -barrel_length * 0.42)), material)
			# The holder already carries the mount-normal orientation, so the pivot's
			# own rest basis is identity and callers can apply aim rotation directly.
			pivot_info = {
				"pivot": pivot,
				"base_basis": Basis.IDENTITY,
				"muzzle_offset": Vector3(0.0, 0.0, -barrel_length * 0.92),
				"base_node": base,
				"barrel_node": barrel,
				"holder": holder
			}
			holder.set_meta("pivot_info", pivot_info)
		"mast":
			var mesh := CylinderMesh.new()
			mesh.top_radius = size.x * 0.3
			mesh.bottom_radius = size.x * 0.5
			mesh.height = size.y
			mesh.radial_segments = 8
			_add_mesh(holder, mesh, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, -size.y * 0.5)), material)
			var tip := SphereMesh.new()
			tip.radius = size.x * 0.75
			tip.height = size.x * 1.5
			tip.radial_segments = 8
			tip.rings = 4
			_add_mesh(holder, tip, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -size.y)), material)
		_:
			_add_box(holder, size, Transform3D.IDENTITY, material)
	return holder

static func _make_joint(joint_config: Dictionary, color: Color, detail: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = maxf(float(joint_config.get("radius", 0.135)), 0.02)
	mesh.height = mesh.radius * 2.0
	mesh.radial_segments = maxi(int(joint_config.get("radial_segments", 12)), 4)
	mesh.rings = maxi(int(joint_config.get("rings", 6)), 2)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.5
	material.roughness = 0.35
	var emission := float(joint_config.get("emission", 0.45))
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

static func _build_silhouette(node_positions: Dictionary, visuals: Dictionary, offset: Vector3) -> Node3D:
	if node_positions.size() < 3:
		return null
	var config: Dictionary = visuals.get("hull_silhouette", {})
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	for node_id in node_positions.keys():
		var point: Vector3 = node_positions[node_id]
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	var extents := maximum - minimum
	# Project onto the ship's two dominant axes so the outline reads as a profile.
	var long_axis := Vector3.FORWARD if extents.z >= extents.x else Vector3.RIGHT
	var vertical_axis := Vector3.UP
	var points_2d: Array[Vector2] = []
	for node_id in node_positions.keys():
		var point: Vector3 = node_positions[node_id]
		points_2d.append(Vector2(point.dot(long_axis), point.dot(vertical_axis)))
	var hull := _convex_hull(points_2d)
	if hull.size() < 3:
		return null
	var holder := Node3D.new()
	holder.name = "HullSilhouette"
	var center := (minimum + maximum) * 0.5
	var width_axis := long_axis.cross(vertical_axis).normalized()
	var fill_mesh := ImmediateMesh.new()
	var fill_material := StandardMaterial3D.new()
	fill_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fill_color := PaletteData.resolve(str(config.get("fill_color", "palette:ship.hull.fill")), PaletteData.color("ship.hull.fill"))
	fill_material.albedo_color = PaletteData.with_alpha(fill_color, float(config.get("fill_alpha", 0.38)))
	fill_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fill_material)
	for index in range(1, hull.size() - 1):
		for corner in [hull[0], hull[index], hull[index + 1]]:
			fill_mesh.surface_add_vertex(_silhouette_point(corner, long_axis, vertical_axis, width_axis, center, offset, 0.0))
	fill_mesh.surface_end()
	var fill_instance := MeshInstance3D.new()
	fill_instance.mesh = fill_mesh
	fill_instance.material_override = fill_material
	fill_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(fill_instance)

	var outline_mesh := ImmediateMesh.new()
	var outline_material := StandardMaterial3D.new()
	outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var outline_color := PaletteData.resolve(str(config.get("outline_color", "palette:ship.hull.outline")), PaletteData.color("ship.hull.outline"))
	outline_material.albedo_color = PaletteData.with_alpha(outline_color, float(config.get("outline_alpha", 0.95)))
	outline_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var band := maxf(float(config.get("outline_width", 0.07)), 0.01)
	var outline_lift := maxf(float(config.get("outline_lift", 0.24)), 0.02)
	outline_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, outline_material)
	for index in range(hull.size()):
		var first: Vector2 = hull[index]
		var second: Vector2 = hull[(index + 1) % hull.size()]
		var edge := (second - first)
		if edge.length() <= EPSILON:
			continue
		var outward := Vector2(edge.y, -edge.x).normalized() * band
		var quad := [first - outward, first + outward, second + outward, second - outward]
		# Draw the outline on both faces so it is never hidden behind the hull
		# panels, whichever side the camera is on.
		for side in [1.0, -1.0]:
			for triangle in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]]:
				for corner in triangle:
					outline_mesh.surface_add_vertex(_silhouette_point(corner, long_axis, vertical_axis, width_axis, center, offset, side * outline_lift))
	outline_mesh.surface_end()
	var outline_instance := MeshInstance3D.new()
	outline_instance.mesh = outline_mesh
	outline_instance.material_override = outline_material
	outline_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(outline_instance)
	return holder

static func _silhouette_point(corner: Vector2, long_axis: Vector3, vertical_axis: Vector3, width_axis: Vector3, center: Vector3, offset: Vector3, lift: float) -> Vector3:
	var point := center + long_axis * corner.x + vertical_axis * corner.y
	return point - offset + width_axis * lift

static func _convex_hull(points: Array[Vector2]) -> Array[Vector2]:
	var sorted := points.duplicate()
	sorted.sort_custom(func(first, second):
		if absf(first.x - second.x) > EPSILON:
			return first.x < second.x
		return first.y < second.y)
	var unique: Array[Vector2] = []
	for point in sorted:
		if unique.is_empty() or unique[unique.size() - 1].distance_to(point) > EPSILON:
			unique.append(point)
	if unique.size() < 3:
		return unique
	var lower: Array[Vector2] = []
	for point in unique:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], point) <= 0.0:
			lower.pop_back()
		lower.append(point)
	var upper: Array[Vector2] = []
	for index in range(unique.size() - 1, -1, -1):
		var point: Vector2 = unique[index]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], point) <= 0.0:
			upper.pop_back()
		upper.append(point)
	lower.pop_back()
	upper.pop_back()
	var hull: Array[Vector2] = []
	hull.append_array(lower)
	hull.append_array(upper)
	return hull

static func _cross(origin: Vector2, first: Vector2, second: Vector2) -> float:
	return (first.x - origin.x) * (second.y - origin.y) - (first.y - origin.y) * (second.x - origin.x)

static func _weapon_scale(spec: Dictionary, module: Dictionary) -> float:
	var scaling: Dictionary = spec.get("damage_scale", {})
	if scaling.is_empty():
		return 1.0
	var component: Dictionary = module.get("component", {})
	var damage := float(component.get("damage", 0.0))
	var value := float(scaling.get("base", 1.0)) + damage * float(scaling.get("per_damage", 0.0))
	return clampf(value, float(scaling.get("min", 0.6)), float(scaling.get("max", 1.8)))

static func _add_box(parent: Node3D, size: Vector3, transform: Transform3D, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(maxf(size.x, 0.005), maxf(size.y, 0.005), maxf(size.z, 0.005))
	return _add_mesh(parent, mesh, transform, material)

static func _add_mesh(parent: Node3D, mesh: Mesh, transform: Transform3D, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.transform = transform
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

static func tint_holder(holder: Node3D, color: Color, emission: float) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	for child in holder.get_children():
		if child is MeshInstance3D:
			var material := StandardMaterial3D.new()
			material.albedo_color = color
			material.metallic = 0.4
			material.roughness = 0.3
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = emission
			(child as MeshInstance3D).material_override = material
		elif child is Node3D:
			tint_holder(child, color, emission)

