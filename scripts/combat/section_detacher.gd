class_name SectionDetacher
extends Node3D

const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const DetachedSectionScript = preload("res://scripts/combat/detached_section.gd")

var _world: Node3D
var _combat_config: Dictionary = {}
var _structural_config: Dictionary = {}
var _detachment_config: Dictionary = {}
var _shipbuilding_config: Dictionary = {}
var _components: Dictionary = {}
var _sections: Array = []

func setup(world: Node3D, combat_config: Dictionary, shipbuilding_config: Dictionary, components: Dictionary) -> void:
	_world = world
	_combat_config = combat_config
	_structural_config = combat_config.get("structural", {})
	_detachment_config = _structural_config.get("detachment", {})
	_shipbuilding_config = shipbuilding_config
	_components = components

func spawn_sections(parent_ship, events: Array) -> Array:
	var spawned: Array = []
	if parent_ship == null or not is_instance_valid(parent_ship):
		return spawned
	var parent_basis: Basis = parent_ship.global_transform.basis.orthonormalized()
	var parent_transform := Transform3D(parent_basis, parent_ship.global_position)
	for index in range(events.size()):
		var raw_event = events[index]
		if not (raw_event is Dictionary):
			continue
		var section = _spawn_section(parent_ship, raw_event, index)
		if section != null:
			spawned.append(section)
	return spawned

func _spawn_section(parent_ship, event: Dictionary, island_index: int):
	if _world == null:
		return null
	var parent_basis: Basis = parent_ship.global_transform.basis.orthonormalized()
	var design = event.get("design")
	var stats: Dictionary = event.get("stats", {})
	var pivot_local: Vector3 = event.get("pivot_local", Vector3.ZERO)
	var separation_direction: Vector3 = event.get("separation_direction_local", Vector3(0.0, 0.0, 1.0))
	var minimum_mass := maxf(float(_detachment_config.get("minimum_section_mass", 0.0)), 0.001)
	var section_mass := maxf(float(stats.get("mass", 0.0)), minimum_mass)
	var pivot_world: Vector3 = parent_ship.global_position + parent_basis * pivot_local
	var motion := StructuralCombatScript.compute_detached_motion(
		parent_ship.velocity,
		parent_ship.angular_velocity,
		parent_ship.global_position,
		pivot_world,
		parent_basis,
		separation_direction,
		_combat_config,
		island_index
	)
	var body := DetachedSectionScript.new()
	body.name = str(event.get("section_id", "DetachedSection_%d" % island_index))
	body.mass = section_mass
	body.gravity_scale = 0.0
	body.linear_damp = maxf(float(_detachment_config.get("linear_damp", 0.0)), 0.0)
	body.angular_damp = maxf(float(_detachment_config.get("angular_damp", 0.0)), 0.0)
	body.collision_layer = int(_detachment_config.get("collision_layer", 2))
	body.collision_mask = int(_detachment_config.get("collision_mask", 0))
	body.can_sleep = false
	_world.add_child(body)
	body.global_transform = Transform3D(parent_basis, pivot_world)
	body.configure(
		str(event.get("section_id", "")),
		int(parent_ship.team),
		design,
		stats,
		event,
		motion
	)
	_build_shapes(body, design, pivot_local)
	_build_visuals(body, design, pivot_local, int(parent_ship.team))
	body.linear_velocity = motion.get("linear_velocity", Vector3.ZERO)
	body.angular_velocity = motion.get("angular_velocity", Vector3.ZERO)
	body.add_to_group("detached_sections")
	body.destroyed.connect(_on_section_destroyed)
	_sections.append(body)
	return body

func _build_shapes(body: RigidBody3D, design, pivot_local: Vector3) -> void:
	if design == null:
		return
	var metrics := StructuralGeometryScript.build_metrics(design, MaterialLibraryScript.load_config(_shipbuilding_config), _combat_config)
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	var shape_count := 0
	for edge_id in _sorted_keys(edge_metrics):
		var metric: Dictionary = edge_metrics[edge_id]
		var size: Vector3 = metric.get("size", Vector3(0.2, 0.2, 0.2))
		var shape := BoxShape3D.new()
		shape.size = Vector3(maxf(size.x, 0.05), maxf(size.y, 0.05), maxf(size.z, 0.05))
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = Transform3D(
			(metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized(),
			(metric.get("center", Vector3.ZERO) as Vector3) - pivot_local
		)
		body.add_child(collision)
		shape_count += 1
	for panel_id in _sorted_keys(panel_metrics):
		var metric: Dictionary = panel_metrics[panel_id]
		var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
		var shape := BoxShape3D.new()
		shape.size = Vector3(maxf(half.x * 2.0, 0.03), maxf(half.y * 2.0, 0.03), maxf(half.z * 2.0, 0.03))
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = Transform3D(
			(metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized(),
			(metric.get("center", Vector3.ZERO) as Vector3) - pivot_local
		)
		body.add_child(collision)
		shape_count += 1
	if shape_count == 0:
		var fallback_shape := BoxShape3D.new()
		fallback_shape.size = Vector3(0.4, 0.4, 0.4)
		var collision := CollisionShape3D.new()
		collision.shape = fallback_shape
		body.add_child(collision)

func _build_visuals(body: RigidBody3D, design, pivot_local: Vector3, team: int) -> void:
	if design == null:
		return
	var data := MaterialLibraryScript.load_config(_shipbuilding_config)
	var metrics := StructuralGeometryScript.build_metrics(design, data, _combat_config)
	var edge_metrics: Dictionary = metrics.get("edge_metrics", {})
	var panel_metrics: Dictionary = metrics.get("panel_metrics", {})
	var team_color := Color("#38c7ff") if team == 0 else Color("#ff6157")
	for edge_id in _sorted_keys(edge_metrics):
		var metric: Dictionary = edge_metrics[edge_id]
		var material_id := str(metric.get("material", ""))
		var girder_type := str(metric.get("girder_type", ""))
		var effective := MaterialLibraryScript.effective_girder(girder_type, material_id, data)
		var thickness := maxf(float(effective.get("visual_thickness", 0.12)), 0.06)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(maxf(float(metric.get("length", 0.2)), 0.1), thickness, thickness)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color.from_string(str(effective.get("color", "#9fc4dc")), Color("#9fc4dc")).lerp(team_color, 0.25)
		material.metallic = 0.5
		material.roughness = 0.45
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.transform = Transform3D(
			(metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized(),
			(metric.get("center", Vector3.ZERO) as Vector3) - pivot_local
		)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(instance)
	for panel_id in _sorted_keys(panel_metrics):
		var metric: Dictionary = panel_metrics[panel_id]
		var half: Vector3 = metric.get("half_extents", Vector3.ZERO)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(maxf(half.x * 2.0, 0.03), maxf(half.y * 2.0, 0.03), maxf(half.z * 2.0, 0.03))
		var color := _panel_color(str(metric.get("material", "")), data)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(color.r, color.g, color.b, 0.62)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.metallic = 0.35
		material.roughness = 0.5
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.transform = Transform3D(
			(metric.get("basis", Basis.IDENTITY) as Basis).orthonormalized(),
			(metric.get("center", Vector3.ZERO) as Vector3) - pivot_local
		)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(instance)
	var resolved_modules := ModuleMountSystemScript.resolve_modules(design, _components, data)
	for raw_module in resolved_modules:
		var module: Dictionary = raw_module
		if not bool(module.get("node_valid", false)) or not bool(module.get("component_valid", false)):
			continue
		var origin: Vector3 = module.get("combat_origin", Vector3.ZERO) - pivot_local
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.22, 0.22, 0.22)
		var material := StandardMaterial3D.new()
		material.albedo_color = _module_color(str(module.get("category", "")), team_color)
		material.metallic = 0.5
		material.roughness = 0.35
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.position = origin
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(instance)

func _panel_color(material_id: String, data: Dictionary) -> Color:
	var material := MaterialLibraryScript.get_material(material_id, data)
	return Color.from_string(str(material.get("color", "#a8bfd1")), Color("#a8bfd1"))

func _module_color(category: String, team_color: Color) -> Color:
	match category:
		"engine":
			return Color("#ff9d4d")
		"weapon":
			return Color("#ff6f73")
		"shield":
			return Color("#55d7ff")
		"reactor":
			return Color("#f3e04f")
		_:
			return team_color.lightened(0.2)

func _on_section_destroyed(section) -> void:
	_sections.erase(section)

func get_sections() -> Array:
	var result: Array = []
	for raw_section in _sections:
		if raw_section != null and is_instance_valid(raw_section) and raw_section.alive:
			result.append(raw_section)
	return result

func _sorted_keys(entries: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in entries.keys():
		result.append(str(key))
	result.sort()
	return result
