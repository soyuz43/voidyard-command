class_name SectionDetacher
extends Node3D

signal section_detached(parent_ship, section, event, pivot_world)

const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const DetachedSectionScript = preload("res://scripts/combat/detached_section.gd")
const WreckageScript = preload("res://scripts/combat/wreckage.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")

var _world: Node3D
var _combat_config: Dictionary = {}
var _structural_config: Dictionary = {}
var _detachment_config: Dictionary = {}
var _shipbuilding_config: Dictionary = {}
var _components: Dictionary = {}
var _sections: Array = []
var _wrecks: Array = []
var _wreck_counter: int = 0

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
	# Wreck handoff boundary: snapshot tank amounts + compartment pressures once;
	# detached sections/wrecks never simulate pressure or fuel after detach.
	var runtime_snapshot := _runtime_snapshot(parent_ship)
	body.set_wreck_snapshot(runtime_snapshot)
	(event as Dictionary)["wreck_snapshot"] = runtime_snapshot
	var compiled: Dictionary = event.get("compiled", {}) if event.get("compiled", {}) is Dictionary else {}
	var geometry: Dictionary = event.get("geometry", {}) if event.get("geometry", {}) is Dictionary else {}
	if geometry.is_empty() and not compiled.is_empty():
		geometry = compiled.get("geometry", {}) if compiled.get("geometry", {}) is Dictionary else {}
	_build_shapes(body, design, pivot_local, geometry)
	_build_visuals(body, design, pivot_local, int(parent_ship.team), geometry)
	body.linear_velocity = motion.get("linear_velocity", Vector3.ZERO)
	body.angular_velocity = motion.get("angular_velocity", Vector3.ZERO)
	body.add_to_group("detached_sections")
	body.destroyed.connect(_on_section_destroyed)
	_sections.append(body)
	section_detached.emit(parent_ship, body, event, pivot_world)
	return body

func _build_shapes(body: RigidBody3D, design, pivot_local: Vector3, compiled_geometry: Dictionary = {}) -> void:
	if design == null:
		return
	var metrics: Dictionary = compiled_geometry
	if metrics.is_empty():
		metrics = StructuralGeometryScript.build_metrics(design, MaterialLibraryScript.load_config(_shipbuilding_config), _combat_config)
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

func _build_visuals(body: RigidBody3D, design, pivot_local: Vector3, team: int, compiled_geometry: Dictionary = {}) -> void:
	if design == null:
		return
	var team_color := ShipVisualBuilderScript.team_color(_shipbuilding_config, team)
	# Same graph-to-visual builder as the live ship and the shipyard, so a
	# detached section looks exactly like the piece that just broke off.
	ShipVisualBuilderScript.build(body, {
		"design": design,
		"config": _shipbuilding_config,
		"combat_config": _combat_config,
		"components": _components,
		"detail": ShipVisualBuilderScript.DETAIL_FULL,
		"team_color": team_color,
		"offset": pivot_local,
		"name": "SectionVisuals",
		"metrics": compiled_geometry
	})

func _runtime_snapshot(parent_ship) -> Dictionary:
	if parent_ship == null or not is_instance_valid(parent_ship):
		return {}
	var state = parent_ship.get("structural_state")
	if not (state is Dictionary) or (state as Dictionary).is_empty():
		return {}
	return {
		"tank_amounts": FuelSystemScript.tank_amount_snapshot(state),
		"compartment_pressures": CompartmentSystemScript.pressure_snapshot(state)
	}

func _on_section_destroyed(section) -> void:
	_sections.erase(section)

func spawn_wreckage(parent_ship) -> Node3D:
	if _world == null or parent_ship == null or not is_instance_valid(parent_ship):
		return null
	var parent_basis: Basis = parent_ship.global_transform.basis.orthonormalized()
	var source_key := str(parent_ship._telemetry_id()) if parent_ship.has_method("_telemetry_id") else str(parent_ship.get_instance_id())
	var visual_root = null
	if parent_ship.has_method("take_visual_root_for_wreckage"):
		visual_root = parent_ship.take_visual_root_for_wreckage()
	var simulation: Dictionary = _combat_config.get("simulation", {}) if _combat_config.get("simulation", {}) is Dictionary else {}
	_wreck_counter += 1
	var wreck := WreckageScript.new()
	wreck.name = "Wreckage_%d" % _wreck_counter
	_world.add_child(wreck)
	wreck.global_transform = Transform3D(parent_basis, parent_ship.global_position)
	wreck.configure(
		parent_ship.velocity,
		parent_ship.angular_velocity,
		{
			"half_x": float(simulation.get("arena_half_x", 0.0)),
			"half_z": float(simulation.get("arena_half_z", 0.0)),
			"half_y": float(simulation.get("arena_half_y", 0.0))
		},
		_detachment_config,
		{
			"ship_key": source_key,
			"display_name": str(parent_ship.display_name),
			"team": int(parent_ship.team),
			"wreck_snapshot": _runtime_snapshot(parent_ship)
		}
	)
	if visual_root != null and is_instance_valid(visual_root):
		wreck.set_visual_root(visual_root)
	else:
		_build_wreckage_visuals(wreck, parent_ship)
	wreck.add_to_group("wrecks")
	_wrecks.append(wreck)
	return wreck

func _build_wreckage_visuals(wreck, parent_ship) -> void:
	var design = parent_ship.design
	if design == null:
		return
	var team_color := ShipVisualBuilderScript.team_color(_shipbuilding_config, int(parent_ship.team))
	var panel_states: Dictionary = {}
	if parent_ship.structural_state is Dictionary:
		var raw_panels = parent_ship.structural_state.get("panel_state", {})
		if raw_panels is Dictionary:
			panel_states = (raw_panels as Dictionary).duplicate(true)
	var root := Node3D.new()
	root.name = "WreckVisuals"
	var result: Dictionary = ShipVisualBuilderScript.build(root, {
		"design": design,
		"config": _shipbuilding_config,
		"combat_config": _combat_config,
		"components": _components,
		"detail": ShipVisualBuilderScript.DETAIL_FULL,
		"team_color": team_color,
		"panel_states": panel_states,
		"name": "ShipVisuals",
		"metrics": parent_ship.compiled.get("geometry", {}) if parent_ship.compiled is Dictionary else {}
	})
	if result.is_empty():
		root.queue_free()
		return
	wreck.set_visual_root(root)

func get_wrecks() -> Array:
	var result: Array = []
	for raw_wreck in _wrecks:
		if raw_wreck != null and is_instance_valid(raw_wreck) and raw_wreck.alive:
			result.append(raw_wreck)
	return result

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
