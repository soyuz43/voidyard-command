class_name TacticalDebugOverlay
extends Node3D

const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")

var debug_enabled: bool = false
var _battle = null
var _debug_config: Dictionary = {}
var _structural_debug_config: Dictionary = {}
var _debug_mesh: ImmediateMesh
var _order_mesh: ImmediateMesh
var _debug_instance: MeshInstance3D
var _order_instance: MeshInstance3D
var _debug_material: StandardMaterial3D
var _order_material: StandardMaterial3D
var _compartment_config: Dictionary = {}
var _compartment_mesh: ImmediateMesh
var _compartment_instance: MeshInstance3D
var _compartment_material: StandardMaterial3D
var _compartment_labels_root: Node3D
var _compartment_label_signature: String = ""
var _compartment_debug_state: Dictionary = {
	"compartments": 0,
	"openings": 0,
	"arrows": 0,
	"labels": [],
	"pressure_range": [0.0, 0.0],
	"oxygen": {},
	"released_fuel": {},
	"active_fires": {},
	"valves": {},
	"response_jobs": {}
}
var _module_labels_root: Node3D
var _module_label_signature: String = ""
var _y_labels_root: Node3D = null
var _y_label_pool: Array[Label3D] = []
var _debug_3d_state: Dictionary = {
	"altitude_discs": 0,
	"drop_lines": 0,
	"y_readouts": [],
	"y_labels_visible": 0,
	"formation_markers": 0,
	"steering_vertical_vectors": 0
}
var _module_debug_state: Dictionary = {
	"modules": 0,
	"bars": 0,
	"tank_readouts": []
}

func setup(p_battle) -> void:
	_battle = p_battle
	if _battle != null and _battle.has_method("get_combat_config"):
		var combat: Dictionary = _battle.get_combat_config()
		_debug_config = combat.get("debug", {})
		_structural_debug_config = combat.get("structural", {}).get("debug", {})
		var pressure_cfg: Dictionary = combat.get("pressure", {}) if combat.get("pressure", {}) is Dictionary else {}
		_compartment_config = pressure_cfg.get("debug", {}) if pressure_cfg.get("debug", {}) is Dictionary else {}
	_debug_material = _make_line_material()
	_compartment_material = _make_compartment_material()
	_order_material = _make_line_material()
	_debug_mesh = ImmediateMesh.new()
	_order_mesh = ImmediateMesh.new()
	_debug_instance = MeshInstance3D.new()
	_debug_instance.mesh = _debug_mesh
	_debug_instance.material_override = _debug_material
	_debug_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_debug_instance)
	_order_instance = MeshInstance3D.new()
	_order_instance.mesh = _order_mesh
	_order_instance.material_override = _order_material
	_order_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_order_instance)
	_compartment_mesh = ImmediateMesh.new()
	_compartment_instance = MeshInstance3D.new()
	_compartment_instance.mesh = _compartment_mesh
	_compartment_instance.material_override = _compartment_material
	_compartment_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_compartment_instance.visible = false
	add_child(_compartment_instance)
	_compartment_labels_root = Node3D.new()
	add_child(_compartment_labels_root)
	_module_labels_root = Node3D.new()
	add_child(_module_labels_root)

func _process(_delta: float) -> void:
	refresh()

func set_debug_enabled(value: bool) -> void:
	debug_enabled = value
	for node in get_tree().get_nodes_in_group("combat_ships"):
		if node != null and is_instance_valid(node) and node.has_method("set_debug_visual_mode"):
			node.set_debug_visual_mode(value)
	refresh()

func refresh() -> void:
	if _debug_instance == null:
		return
	var debug_lines: Array = []
	var order_lines: Array = []
	var selected: Array = []
	_debug_3d_state["steering_vertical_vectors"] = 0
	_debug_3d_state["drop_lines"] = 0
	_debug_3d_state["formation_markers"] = 0
	if _battle != null and _battle.has_method("get_selected_ships"):
		selected = _battle.get_selected_ships()
	for ship in selected:
		if ship != null and is_instance_valid(ship) and ship.alive:
			_append_order_queue(order_lines, ship)

	if debug_enabled:
		_append_obstacles(debug_lines)
		_append_formations(debug_lines)
		for node in get_tree().get_nodes_in_group("combat_ships"):
			var ship := node as ShipController
			if ship == null or not ship.alive:
				continue
			_append_ship_debug(debug_lines, ship)
			if not selected.has(ship):
				_append_order_queue(order_lines, ship)
		_append_altitude_debug(debug_lines)
		_append_structural_debug(debug_lines)
		_append_module_debug(debug_lines)
		_append_compartment_debug(debug_lines)
		_append_detached_sections(debug_lines)
	else:
		_hide_altitude_labels()
		# Keep drop_lines from selected ships' waypoints (computed above even with F3 off).
		_debug_3d_state["altitude_discs"] = 0
		_debug_3d_state["y_readouts"] = []
		_debug_3d_state["y_labels_visible"] = 0
		_debug_3d_state["formation_markers"] = 0
		_debug_3d_state["steering_vertical_vectors"] = 0
		_hide_compartment_visuals()
		_hide_module_visuals()
	_commit(_debug_instance, _debug_mesh, debug_lines)
	_commit(_order_instance, _order_mesh, order_lines)

func _append_ship_debug(lines: Array, ship: ShipController) -> void:
	var origin := ship.global_position + Vector3.UP * 0.45
	var forward := -ship.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD
	var right := forward.cross(Vector3.UP).normalized()
	var weapons: Array = ship.stats.get("weapons", [])
	var arc_radius := float(_debug_config.get("arc_preview_radius", 0.0))
	var arc_segments := maxi(int(_debug_config.get("arc_segments", 1)), 1)
	for index in range(ship.mount_components.size()):
		var mount := ship.mount_components[index]
		var spec: Dictionary = weapons[index] if index < weapons.size() else {}
		var state_color := _mount_color(mount.state)
		var yaw_limit := mount.yaw_limit_rad
		if yaw_limit > 0.001 and arc_radius > 0.0:
			var start_direction := forward * cos(-yaw_limit) + right * sin(-yaw_limit)
			var end_direction := forward * cos(yaw_limit) + right * sin(yaw_limit)
			_line(lines, origin, origin + start_direction * arc_radius, state_color.darkened(0.35))
			_line(lines, origin, origin + end_direction * arc_radius, state_color.darkened(0.35))
			var previous := origin + start_direction * arc_radius
			for segment in range(1, arc_segments + 1):
				var t := float(segment) / float(arc_segments)
				var angle := lerpf(-yaw_limit, yaw_limit, t)
				var direction := forward * cos(angle) + right * sin(angle)
				var point := origin + direction * arc_radius
				_line(lines, previous, point, state_color)
				previous = point
		var flat_aim := forward * cos(mount.current_yaw) + right * sin(mount.current_yaw)
		var aim_direction := flat_aim * cos(mount.current_pitch) + Vector3.UP * sin(mount.current_pitch)
		_line(lines, origin, origin + aim_direction * arc_radius * 1.1, state_color.lightened(0.2))
		if mount.pitch_limit_rad > 0.001 and arc_radius > 0.0:
			var pitch_span := arc_radius * 0.55
			var pitch_top := flat_aim * cos(mount.pitch_limit_rad) + Vector3.UP * sin(mount.pitch_limit_rad)
			var pitch_bottom := flat_aim * cos(-mount.pitch_limit_rad) + Vector3.UP * sin(-mount.pitch_limit_rad)
			_line(lines, origin, origin + pitch_top * pitch_span, state_color.darkened(0.35))
			_line(lines, origin, origin + pitch_bottom * pitch_span, state_color.darkened(0.35))
		var target = mount.target_ref
		if target != null and is_instance_valid(target) and target.alive:
			_line(lines, origin, target.global_position + Vector3.UP * 0.8, state_color.lightened(0.35))

	if ship.defense != null and not ship.defense.arcs.is_empty():
		var facing_radius := ship.visual_radius * float(_debug_config.get("shield_radius_factor", 0.0))
		var armor_tick_scale := float(_debug_config.get("armor_tick_scale", 0.0))
		if facing_radius > 0.0:
			for raw_arc in ship.defense.arcs:
				var arc: Dictionary = raw_arc
				var center_deg := float(arc.get("center_deg", 0.0))
				var half_width := float(arc.get("width_deg", 0.0)) * 0.5
				var start_angle := deg_to_rad(center_deg - half_width)
				var end_angle := deg_to_rad(center_deg + half_width)
				var shield_ratio := 0.0
				var max_hp := float(arc.get("shield_max", 0.0))
				if max_hp > 0.0:
					shield_ratio = clampf(float(arc.get("shield_hp", 0.0)) / max_hp, 0.0, 1.0)
				var arc_color := PaletteData.color("fx.hull.crit").lerp(PaletteData.color("fx.shield"), shield_ratio)
				var start_direction := forward * cos(start_angle) + right * sin(start_angle)
				var end_direction := forward * cos(end_angle) + right * sin(end_angle)
				_line(lines, origin, origin + start_direction * facing_radius, PaletteData.with_alpha(arc_color, 0.28))
				var previous := origin + start_direction * facing_radius
				for segment in range(1, 5):
					var angle := lerpf(start_angle, end_angle, float(segment) / 4.0)
					var direction := forward * cos(angle) + right * sin(angle)
					var point := origin + direction * facing_radius
					_line(lines, previous, point, arc_color)
					previous = point
				_line(lines, origin, origin + end_direction * facing_radius, PaletteData.with_alpha(arc_color, 0.28))
				var armor_ratio := 0.0
				var cap := maxf(ship.defense.armor_mitigation_cap, 0.0001)
				armor_ratio = clampf(float(arc.get("armor_mitigation", 0.0)) / cap, 0.0, 1.0)
				var center_rad := deg_to_rad(center_deg)
				var center_direction := forward * cos(center_rad) + right * sin(center_rad)
				_line(lines, origin + center_direction * facing_radius, origin + center_direction * (facing_radius + armor_tick_scale * armor_ratio), PaletteData.color("fx.debug.armor"))

	var steering_scale := float(_debug_config.get("steering_vector_scale", 0.0))
	var direction_scale := float(_debug_config.get("steering_direction_scale", steering_scale))
	if ship.steering != null:
		# Full 3D steering vectors (y = 0 at planar inputs, so planar arrows are unchanged).
		if steering_scale > 0.0:
			_arrow(lines, origin, origin + ship.steering.last_desired_velocity * steering_scale, PaletteData.color("fx.steering.desired"))
			_arrow(lines, origin, origin + ship.steering.last_velocity * steering_scale, PaletteData.color("fx.steering.velocity"))
			if absf(ship.steering.last_desired_velocity.y) > 0.01 or absf(ship.steering.last_velocity.y) > 0.01:
				_debug_3d_state["steering_vertical_vectors"] = int(_debug_3d_state.get("steering_vertical_vectors", 0)) + 1
		if direction_scale > 0.0:
			_arrow(lines, origin, origin + ship.steering.last_separation * direction_scale, PaletteData.color("fx.steering.separation"))
			_arrow(lines, origin, origin + ship.steering.last_cohesion * direction_scale, PaletteData.color("fx.steering.cohesion"))
			_arrow(lines, origin, origin + ship.steering.last_alignment * direction_scale, PaletteData.color("fx.steering.alignment"))
			_arrow(lines, origin, origin + ship.steering.last_avoidance * direction_scale, PaletteData.color("fx.steering.avoidance"))

func _append_structural_debug(lines: Array) -> void:
	for node in get_tree().get_nodes_in_group("combat_ships"):
		var ship := node as ShipController
		if ship == null or not ship.alive or ship.structural_state.is_empty():
			continue
		var state: Dictionary = ship.structural_state
		var ship_transform := ship.global_transform
		var edges: Array[Dictionary] = StructuralCombatScript.get_edge_debug_data(state)
		for raw_edge in edges:
			var edge: Dictionary = raw_edge
			var a: Vector3 = ship_transform * (edge.get("a", Vector3.ZERO) as Vector3)
			var b: Vector3 = ship_transform * (edge.get("b", Vector3.ZERO) as Vector3)
			if bool(edge.get("severed", false)):
				_line(lines, a, b, PaletteData.with_alpha(PaletteData.color("fx.hull.crit"), 0.22))
				continue
			var ratio := clampf(float(edge.get("ratio", 0.0)), 0.0, 1.0)
			var color := _integrity_color(ratio)
			_line(lines, a, b, color)
			var bar_offset := Vector3.UP * 0.16
			_line(lines, a + bar_offset, a.lerp(b, ratio) + bar_offset, color.lightened(0.25))
		var panels: Array[Dictionary] = StructuralCombatScript.get_panel_debug_data(state)
		for raw_panel in panels:
			var panel: Dictionary = raw_panel
			var panel_state := str(panel.get("state", "intact"))
			var panel_color := _panel_state_color(panel_state)
			var corners: Array = panel.get("corners", [])
			if corners.size() < 4:
				continue
			var world_corners: Array[Vector3] = []
			for raw_corner in corners:
				world_corners.append(ship_transform * (raw_corner as Vector3))
			for index in range(4):
				_line(lines, world_corners[index], world_corners[(index + 1) % 4], panel_color)
			if panel_state == StructuralCombatScript.PANEL_DESTROYED:
				_line(lines, world_corners[0], world_corners[2], panel_color.darkened(0.2))
				_line(lines, world_corners[1], world_corners[3], panel_color.darkened(0.2))
		var islands: Array[Dictionary] = StructuralCombatScript.get_island_debug_data(state)
		if not islands.is_empty():
			var marker_radius := float(_structural_debug_config.get("island_marker_radius", 0.35))
			for raw_island in islands:
				var island: Dictionary = raw_island
				var island_color := _island_color(int(island.get("index", 0)))
				for raw_edge in island.get("edges", []):
					var island_edge: Dictionary = raw_edge
					var edge_a: Vector3 = ship_transform * (island_edge.get("a", Vector3.ZERO) as Vector3)
					var edge_b: Vector3 = ship_transform * (island_edge.get("b", Vector3.ZERO) as Vector3)
					_line(lines, edge_a, edge_b, PaletteData.with_alpha(island_color, 0.55))
				for raw_island_node in island.get("nodes", []):
					var island_node: Dictionary = raw_island_node
					var node_position: Vector3 = ship_transform * (island_node.get("position", Vector3.ZERO) as Vector3)
					_diamond(lines, node_position, marker_radius, island_color)

func _append_module_debug(lines: Array) -> void:
	var state_out := _module_debug_state
	state_out["modules"] = 0
	state_out["bars"] = 0
	state_out["tank_readouts"] = []
	if _module_labels_root == null:
		return
	var label_signature_parts := PackedStringArray()
	var label_nodes: Array[Label3D] = []
	var total_modules := 0
	var total_bars := 0
	var module_bar_color := PaletteData.resolve(
		str(_structural_debug_config.get("module_bar_color", "palette:debug.module.bar")),
		PaletteData.color("debug.module.bar"))
	for node in get_tree().get_nodes_in_group("combat_ships"):
		var ship := node as ShipController
		if ship == null or not ship.alive or ship.structural_state.is_empty():
			continue
		var state: Dictionary = ship.structural_state
		var ship_transform := ship.global_transform
		var entries: Array[Dictionary] = StructuralCombatScript.get_module_debug_data(state)
		for raw_entry in entries:
			var entry: Dictionary = raw_entry
			total_modules += 1
			var center_local: Vector3 = entry.get("center", Vector3.ZERO)
			var basis_local: Basis = entry.get("basis", Basis.IDENTITY)
			var half: Vector3 = entry.get("half_extents", Vector3(0.3, 0.3, 0.3))
			var module_state_name := str(entry.get("state", "intact"))
			var color := _module_state_color(module_state_name)
			var center_world: Vector3 = ship_transform * center_local
			var world_basis: Basis = ship_transform.basis * basis_local
			var bar_axis := world_basis.x
			if bar_axis.length_squared() <= 0.000001:
				bar_axis = ship_transform.basis.x
			bar_axis = bar_axis.normalized()
			var bar_width := maxf(maxf(half.x, half.z) * 2.0, 0.35)
			var bar_origin := center_world + Vector3.UP * (half.y + 0.35)
			var ratio := 0.0 if module_state_name == "destroyed" else clampf(float(entry.get("ratio", 0.0)), 0.0, 1.0)
			_line(lines, bar_origin - bar_axis * (bar_width * 0.5), bar_origin + bar_axis * (bar_width * 0.5), PaletteData.with_alpha(module_bar_color, 0.55))
			_line(lines, bar_origin - bar_axis * (bar_width * 0.5), bar_origin - bar_axis * (bar_width * 0.5) + bar_axis * bar_width * ratio, color)
			total_bars += 1
			if entry.has("tank"):
				var tank: Dictionary = entry.get("tank", {})
				var module_id := str(entry.get("module_id", ""))
				var text := "FUEL %s %.1f/%.1f t" % [module_id, float(tank.get("amount", 0.0)), float(tank.get("capacity", 0.0))]
				(state_out["tank_readouts"] as Array).append(text)
				label_signature_parts.append("%s|%s|%.2f|%.2f|%.2f|%.2f" % [
					module_id, text, center_world.x, center_world.y, center_world.z,
					float(tank.get("amount", 0.0))])
				if label_nodes.size() < 64:
					var label := Label3D.new()
					label.text = text
					label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					label.no_depth_test = true
					label.font_size = 30
					label.pixel_size = 0.0024
					label.modulate = PaletteData.resolve(
						str(_structural_debug_config.get("tank_color", "palette:debug.module.tank")),
						PaletteData.color("debug.module.tank"))
					label.outline_size = 6
					label.position = center_world + Vector3.UP * (half.y + 0.62)
					label_nodes.append(label)
	state_out["modules"] = total_modules
	state_out["bars"] = total_bars
	var signature := "|".join(label_signature_parts)
	if signature != _module_label_signature:
		_module_label_signature = signature
		for child in _module_labels_root.get_children():
			child.queue_free()
		for label in label_nodes:
			_module_labels_root.add_child(label)
	else:
		for label in label_nodes:
			if label != null and is_instance_valid(label):
				label.free()

func _module_state_color(module_state_name: String) -> Color:
	match module_state_name:
		"breached":
			return PaletteData.resolve(
				str(_structural_debug_config.get("module_breached_color", "palette:debug.module.breached")),
				PaletteData.color("debug.module.breached"))
		"destroyed":
			return PaletteData.resolve(
				str(_structural_debug_config.get("module_destroyed_color", "palette:debug.module.destroyed")),
				PaletteData.color("debug.module.destroyed"))
		_:
			return PaletteData.resolve(
				str(_structural_debug_config.get("module_intact_color", "palette:debug.module.intact")),
				PaletteData.color("debug.module.intact"))

func _hide_module_visuals() -> void:
	if _module_labels_root != null:
		for child in _module_labels_root.get_children():
			child.visible = false
	_module_label_signature = ""

func get_module_debug_state() -> Dictionary:
	return _module_debug_state.duplicate(true)

func _append_compartment_debug(lines: Array) -> void:
	var third := _compartment_debug_state
	third["compartments"] = 0
	third["openings"] = 0
	third["arrows"] = 0
	third["labels"] = []
	third["oxygen"] = {}
	third["released_fuel"] = {}
	third["active_fires"] = {}
	third["valves"] = {}
	third["response_jobs"] = {}
	_compartment_mesh.clear_surfaces()
	_compartment_instance.visible = false
	if _compartment_labels_root == null:
		return
	var label_signature_parts := PackedStringArray()
	var total_compartments := 0
	var total_openings := 0
	var arrow_count := 0
	var min_pressure := INF
	var max_pressure := -INF
	var has_geometry := false
	var fill_alpha := clampf(float(_compartment_config.get("fill_alpha", 0.16)), 0.0, 1.0)
	var arrow_length := maxf(float(_compartment_config.get("arrow_length", 1.6)), 0.0)
	var arrow_threshold := maxf(float(_compartment_config.get("arrow_threshold_flow", 0.01)), 0.0)
	var low_color := _compartment_color("pressure_low_color", "debug.compartment.low")
	var mid_color := _compartment_color("pressure_mid_color", "debug.compartment.mid")
	var high_color := _compartment_color("pressure_high_color", "debug.compartment.high")
	var leak_color := _compartment_color("leak_color", "debug.compartment.leak")
	var label_color := _compartment_color("opening_label_color", "debug.compartment.label")
	var label_nodes: Array[Label3D] = []
	if _compartment_mesh.get_surface_count() == 0:
		_compartment_mesh.clear_surfaces()
	var started_surface := false
	for node in get_tree().get_nodes_in_group("combat_ships"):
		var ship := node as ShipController
		if ship == null or not ship.alive or ship.structural_state.is_empty():
			continue
		var topology = ship.structural_state.get("compartments", {})
		if not (topology is Dictionary) or not bool((topology as Dictionary).get("enabled", false)):
			continue
		var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
		if compartments.is_empty():
			continue
		var grid: Dictionary = (topology as Dictionary).get("grid", {}) if (topology as Dictionary).get("grid", {}) is Dictionary else {}
		if grid.is_empty():
			continue
		var ship_transform := ship.global_transform
		var ship_debug_id := ship._telemetry_id()
		if not (third["oxygen"] as Dictionary).has(ship_debug_id):
			(third["oxygen"] as Dictionary)[ship_debug_id] = {}
		if not (third["released_fuel"] as Dictionary).has(ship_debug_id):
			(third["released_fuel"] as Dictionary)[ship_debug_id] = {}
		if not (third["valves"] as Dictionary).has(ship_debug_id):
			(third["valves"] as Dictionary)[ship_debug_id] = {}
		if not (third["active_fires"] as Dictionary).has(ship_debug_id):
			(third["active_fires"] as Dictionary)[ship_debug_id] = []
		var nx := int(grid.get("nx", 0))
		var ny := int(grid.get("ny", 0))
		var cell_size := float(grid.get("cell_size", 1.0))
		var origin: Vector3 = grid.get("origin", Vector3.ZERO)
		var order: Array = (topology as Dictionary).get("order", [])
		if not started_surface:
			_compartment_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			started_surface = true
		for raw_id in order:
			var compartment_id := str(raw_id)
			var comp = compartments.get(compartment_id, null)
			if not (comp is Dictionary):
				continue
			total_compartments += 1
			var pressure := float((comp as Dictionary).get("pressure", 0.0))
			min_pressure = minf(min_pressure, pressure)
			max_pressure = maxf(max_pressure, pressure)
			var tint := _pressure_tint(pressure, low_color, mid_color, high_color)
			tint.a = fill_alpha
			for raw_cell in (comp as Dictionary).get("cells", []):
				var index := int(raw_cell)
				var ix := index % nx
				var iy := (index / nx) % ny
				var iz := index / (nx * ny)
				var cell_min := Vector3(origin.x + float(ix) * cell_size, origin.y + float(iy) * cell_size, origin.z + float(iz) * cell_size)
				_append_cell_fill(ship_transform, cell_min, cell_size, tint)
				has_geometry = true
			if DamageControlSystemScript.is_enabled(ship.structural_state):
				var oxygen := float((comp as Dictionary).get("oxygen_fraction", 0.0))
				var released_fuel := float((comp as Dictionary).get("released_fuel", 0.0))
				var heat := float((comp as Dictionary).get("heat", 0.0))
				var fire_active := bool((comp as Dictionary).get("fire_active", false))
				((third["oxygen"] as Dictionary)[ship_debug_id] as Dictionary)[compartment_id] = oxygen
				((third["released_fuel"] as Dictionary)[ship_debug_id] as Dictionary)[compartment_id] = released_fuel
				if fire_active:
					((third["active_fires"] as Dictionary)[ship_debug_id] as Array).append(compartment_id)
				var info_text := "%s O2 %.0f%% fuel %.2ft%s" % [DamageControlSystemScript.zone_display_label(ship.structural_state, compartment_id), oxygen * 100.0, released_fuel, " FIRE" if fire_active else ""]
				label_signature_parts.append("dc|%s|%.3f|%.3f|%.1f|%s" % [compartment_id, oxygen, released_fuel, heat, str(fire_active)])
				if label_signature_parts.size() <= 64:
					var info_label := Label3D.new()
					info_label.text = info_text
					info_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					info_label.no_depth_test = true
					info_label.font_size = 30
					info_label.pixel_size = 0.0024
					info_label.modulate = PaletteData.color("ui.danger") if fire_active else PaletteData.color("ui.text")
					info_label.outline_size = 6
					info_label.position = ship_transform * ((comp as Dictionary).get("centroid", Vector3.ZERO) as Vector3)
					label_nodes.append(info_label)
			if DamageControlSystemScript.is_enabled(ship.structural_state):
				var valve_states: Dictionary = DamageControlSystemScript.valve_snapshot(ship.structural_state)
				(third["valves"] as Dictionary)[ship_debug_id] = valve_states.duplicate(true)
				var valve_cells: Dictionary = valve_states.get("cells", {}) if valve_states.get("cells", {}) is Dictionary else {}
				var valve_ids: Array[String] = []
				for raw_cell_key in valve_cells.keys():
					valve_ids.append(str(raw_cell_key))
				valve_ids.sort()
				for cell_key in valve_ids:
					var valve_info: Dictionary = valve_cells[cell_key]
					var valve_position: Vector3 = valve_info.get("position", Vector3.ZERO)
					var valve_state := str(valve_info.get("state", "open"))
					var valve_text := "VALVE %s %s" % [str(valve_info.get("label", cell_key)), valve_state.to_upper()]
					if bool(valve_info.get("shared", false)):
						valve_text += " (TRUNK)"
					label_signature_parts.append("valve|%s|%s" % [cell_key, valve_state])
					if label_signature_parts.size() <= 64:
						var valve_label := Label3D.new()
						valve_label.text = valve_text
						valve_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
						valve_label.no_depth_test = true
						valve_label.font_size = 28
						valve_label.pixel_size = 0.0022
						valve_label.modulate = PaletteData.color("ui.warn") if valve_state != "open" else PaletteData.color("ui.text")
						valve_label.outline_size = 6
						valve_label.position = ship_transform * valve_position
						label_nodes.append(valve_label)
				var redundancy: Dictionary = valve_states.get("redundancy", {}) if valve_states.get("redundancy", {}) is Dictionary else {}
				if not redundancy.is_empty():
					label_signature_parts.append("redundancy|%s|%d" % [str(redundancy.get("mode", "shared")), int(redundancy.get("shared_cell_count", 0))])
					var redundancy_text := "FEEDS %s (%d trunk%s)" % [
						str(redundancy.get("mode", "unknown")).to_upper(),
						int(redundancy.get("shared_trunk_count", 0)),
						"" if int(redundancy.get("shared_trunk_count", 0)) == 1 else "s"]
					if label_signature_parts.size() <= 64:
						var redundancy_label := Label3D.new()
						redundancy_label.text = redundancy_text
						redundancy_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
						redundancy_label.no_depth_test = true
						redundancy_label.font_size = 26
						redundancy_label.pixel_size = 0.0022
						redundancy_label.modulate = PaletteData.color("ui.warn") if str(redundancy.get("mode", "")) == "shared" else PaletteData.color("ui.good")
						redundancy_label.outline_size = 6
						redundancy_label.position = ship_transform * (Vector3.UP * 2.0)
						label_nodes.append(redundancy_label)
				var job_snapshot: Dictionary = DamageControlSystemScript.response_job_snapshot(ship.structural_state)
				(third["response_jobs"])[ship._telemetry_id()] = job_snapshot
				var active_jobs: Array = job_snapshot.get("active_jobs", [])
				var pending: Array = job_snapshot.get("pending_incidents", [])
				for raw_job in active_jobs:
					if not (raw_job is Dictionary):
						continue
					var job: Dictionary = raw_job
					var job_text := "JOB %s %s %s" % [
						str(job.get("incident_kind", "")).to_upper(),
						str(job.get("phase", "work")).to_upper(),
						str(job.get("action", ""))]
					var job_comp := str(job.get("compartment_id", ""))
					var anchor := ship_transform * (Vector3.UP * 1.2)
					if not job_comp.is_empty() and compartments.has(job_comp):
						anchor = ship_transform * ((((compartments[job_comp] as Dictionary).get("centroid", Vector3.ZERO)) as Vector3) + Vector3.UP * 0.6)
					label_signature_parts.append("job|%s|%s|%s|%.2f|%.2f" % [str(job.get("job_id", "")), str(job.get("team_id", "")), str(job.get("started_tick", -1)), float(job.get("setup_remaining", 0.0)), float(job.get("work_remaining", 0.0))])
					if label_signature_parts.size() <= 64:
						var job_label := Label3D.new()
						job_label.text = job_text
						job_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
						job_label.no_depth_test = true
						job_label.font_size = 26
						job_label.pixel_size = 0.0022
						job_label.modulate = PaletteData.color("ui.accent")
						job_label.outline_size = 6
						job_label.position = anchor
						label_nodes.append(job_label)
				for raw_pending in pending:
					if not (raw_pending is Dictionary):
						continue
					label_signature_parts.append("pending|%s|%s" % [str((raw_pending as Dictionary).get("id", "")), str((raw_pending as Dictionary).get("kind", ""))])
		for raw_opening in PressureSystemScript.get_openings(ship.structural_state):
			if not (raw_opening is Dictionary):
				continue
			var opening: Dictionary = raw_opening
			if not str(opening.get("neighbor", "")).is_empty():
				continue
			var area := float(opening.get("area", 0.0))
			if area <= 0.0001:
				continue
			total_openings += 1
			var center_local: Vector3 = opening.get("center", Vector3.ZERO)
			var normal_local: Vector3 = opening.get("outward_normal", Vector3.UP)
			if normal_local.length_squared() <= 0.000001:
				normal_local = Vector3.UP
			normal_local = normal_local.normalized()
			var center_world: Vector3 = ship_transform * center_local
			var normal_world := (ship_transform.basis * normal_local).normalized()
			var pressure := float(opening.get("pressure_kpa", 0.0))
			var flow_rate := float(opening.get("flow_rate", 0.0))
			if pressure > 0.01 and (flow_rate >= arrow_threshold or pressure > 0.5):
				var scale := arrow_length * clampf(0.35 + flow_rate * 0.25, 0.45, 1.6)
				_arrow(lines, center_world, center_world + normal_world * scale, leak_color)
				arrow_count += 1
			label_signature_parts.append("%s|%s|%.2f|%.2f|%.2f|%.2f|%.2f" % [
				str(opening.get("compartment_id", "")), str(opening.get("panel_id", "")), area, center_world.x, center_world.y, center_world.z, pressure])
			if label_signature_parts.size() <= 64:
				var label := Label3D.new()
				label.text = "%.2f m2" % area
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				label.no_depth_test = true
				label.font_size = 32
				label.pixel_size = 0.0026
				label.modulate = label_color
				label.outline_size = 6
				label.position = center_world + normal_world * 0.42
				label_nodes.append(label)
	if started_surface:
		_compartment_mesh.surface_end()
	if has_geometry and fill_alpha > 0.0:
		_compartment_instance.visible = true
	var signature := "|".join(label_signature_parts)
	if signature != _compartment_label_signature:
		_compartment_label_signature = signature
		for child in _compartment_labels_root.get_children():
			child.queue_free()
		for label in label_nodes:
			_compartment_labels_root.add_child(label)
	else:
		for label in label_nodes:
			if label != null and is_instance_valid(label):
				label.free()
	third["compartments"] = total_compartments
	third["openings"] = total_openings
	third["arrows"] = arrow_count
	third["labels"] = []
	for child in _compartment_labels_root.get_children():
		if child is Label3D:
			(third["labels"] as Array).append((child as Label3D).text)
	if total_compartments > 0:
		third["pressure_range"] = [min_pressure, max_pressure]
	else:
		third["pressure_range"] = [0.0, 0.0]

func _link_center_local(state: Dictionary, link_id: String) -> Vector3:
	var raw_links = state.get("link_records", [])
	var link: Dictionary = {}
	if raw_links is Array:
		for raw_link in raw_links:
			if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == link_id:
				link = raw_link
				break
	if link.is_empty():
		return Vector3.ZERO
	var data := MaterialLibraryScript.load_config(state.get("shipbuilding_config", {}) if state.get("shipbuilding_config", {}) is Dictionary else {})
	var grid_unit := maxf(float(data.get("grid_unit", 0.5)), 0.0001)
	var cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(link, data)
	if cells.is_empty():
		return Vector3.ZERO
	var cell: Vector3i = cells[cells.size() / 2]
	return Vector3(float(cell.z) * grid_unit, float(cell.y) * grid_unit, -float(cell.x) * grid_unit)

func _append_cell_fill(transform: Transform3D, cell_min: Vector3, size: float, color: Color) -> void:
	var x0 := cell_min.x
	var y0 := cell_min.y
	var z0 := cell_min.z
	var x1 := x0 + size
	var y1 := y0 + size
	var z1 := z0 + size
	var p000 := transform * Vector3(x0, y0, z0)
	var p100 := transform * Vector3(x1, y0, z0)
	var p110 := transform * Vector3(x1, y1, z0)
	var p010 := transform * Vector3(x0, y1, z0)
	var p001 := transform * Vector3(x0, y0, z1)
	var p101 := transform * Vector3(x1, y0, z1)
	var p111 := transform * Vector3(x1, y1, z1)
	var p011 := transform * Vector3(x0, y1, z1)
	_append_quad(p000, p100, p110, p010, color)
	_append_quad(p001, p011, p111, p101, color)
	_append_quad(p000, p001, p101, p100, color)
	_append_quad(p010, p110, p111, p011, color)
	_append_quad(p000, p010, p011, p001, color)
	_append_quad(p100, p101, p111, p110, color)

func _append_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(a)
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(b)
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(c)
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(a)
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(c)
	_compartment_mesh.surface_set_color(color)
	_compartment_mesh.surface_add_vertex(d)

func _pressure_tint(pressure: float, low: Color, mid: Color, high: Color) -> Color:
	var initial := 101.3
	var config = _battle.get_combat_config() if _battle != null and _battle.has_method("get_combat_config") else {}
	var pressure_cfg: Dictionary = (config as Dictionary).get("pressure", {}) if (config as Dictionary).get("pressure", {}) is Dictionary else {}
	initial = maxf(float(pressure_cfg.get("initial_kpa", 101.3)), 0.001)
	var ratio := clampf(pressure / initial, 0.0, 1.0)
	if ratio <= 0.5:
		return low.lerp(mid, ratio * 2.0)
	return mid.lerp(high, (ratio - 0.5) * 2.0)

func _compartment_color(config_key: String, fallback_token: String) -> Color:
	var token := str(_compartment_config.get(config_key, "palette:" + fallback_token))
	return PaletteData.resolve(token, PaletteData.color(fallback_token))

func _hide_compartment_visuals() -> void:
	if _compartment_mesh != null:
		_compartment_mesh.clear_surfaces()
	if _compartment_instance != null:
		_compartment_instance.visible = false
	if _compartment_labels_root != null:
		for child in _compartment_labels_root.get_children():
			child.visible = false
	_compartment_label_signature = ""

func get_compartment_debug_state() -> Dictionary:
	return _compartment_debug_state.duplicate(true)

func _append_detached_sections(lines: Array) -> void:
	var scale := float(_structural_debug_config.get("detached_velocity_scale", 2.0))
	for raw_node in get_tree().get_nodes_in_group("detached_sections"):
		if raw_node == null or not is_instance_valid(raw_node):
			continue
		var alive = raw_node.get("alive")
		if alive is bool and not bool(alive):
			continue
		var body := raw_node as Node3D
		if body == null:
			continue
		var team_value = raw_node.get("team")
		var team_color := PaletteData.color("ship.team.player.label") if int(team_value) == 0 else PaletteData.color("ship.team.enemy.label")
		var origin := body.global_position
		_diamond(lines, origin, 0.45, team_color)
		var linear := Vector3.ZERO
		var linear_value = raw_node.get("linear_velocity")
		if linear_value is Vector3:
			linear = linear_value
		var angular := Vector3.ZERO
		var angular_value = raw_node.get("angular_velocity")
		if angular_value is Vector3:
			angular = angular_value
		_arrow(lines, origin, origin + linear * scale, PaletteData.color("fx.telemetry.linear"))
		if angular.length_squared() > 0.0001:
			_arrow(lines, origin, origin + angular.normalized() * (0.6 + angular.length() * 0.6), PaletteData.color("fx.telemetry.angular"))

func _integrity_color(ratio: float) -> Color:
	var low := PaletteData.resolve(str(_structural_debug_config.get("integrity_low_color", "palette:ui.danger")), PaletteData.color("ui.danger"))
	var mid := PaletteData.resolve(str(_structural_debug_config.get("integrity_mid_color", "palette:ui.warn")), PaletteData.color("ui.warn"))
	var high := PaletteData.resolve(str(_structural_debug_config.get("integrity_high_color", "palette:ui.good")), PaletteData.color("ui.good"))
	var mid_ratio := float(_structural_debug_config.get("integrity_mid_ratio", 0.5))
	var high_ratio := float(_structural_debug_config.get("integrity_high_ratio", 0.75))
	if ratio >= high_ratio:
		return high
	if ratio >= mid_ratio:
		return mid
	return low

func _panel_state_color(panel_state: String) -> Color:
	match panel_state:
		StructuralCombatScript.PANEL_BREACHED:
			return PaletteData.resolve(str(_structural_debug_config.get("panel_breached_color", "palette:fx.panel.breached")), PaletteData.color("fx.panel.breached"))
		StructuralCombatScript.PANEL_DESTROYED:
			return PaletteData.resolve(str(_structural_debug_config.get("panel_destroyed_color", "palette:ui.danger")), PaletteData.color("ui.danger"))
		_:
			return PaletteData.resolve(str(_structural_debug_config.get("panel_intact_color", "palette:fx.panel.intact")), PaletteData.color("fx.panel.intact"))

func _island_color(index: int) -> Color:
	var palette: Array = _structural_debug_config.get("island_colors", [])
	if palette.is_empty():
		return PaletteData.color("fx.panel.intact")
	var raw_color = palette[index % palette.size()]
	return PaletteData.resolve(str(raw_color), PaletteData.color("fx.panel.intact"))

func _append_order_queue(lines: Array, ship: ShipController) -> void:
	var previous := ship.global_position + Vector3.UP * 0.5
	var waypoints := ship.get_waypoints()
	var marker_radius := float(_debug_config.get("order_marker_radius", 0.0))
	for waypoint in waypoints:
		var point: Vector3 = waypoint.get("position", ship.global_position) + Vector3.UP * 0.5
		var order_type := str(waypoint.get("type", ""))
		var color := PaletteData.color("fx.move")
		match order_type:
			OrderQueueComponentScript.TYPE_ATTACK:
				color = PaletteData.color("fx.attack_move")
			OrderQueueComponentScript.TYPE_ATTACK_MOVE:
				color = PaletteData.color("fx.route")
			OrderQueueComponentScript.TYPE_GUARD, OrderQueueComponentScript.TYPE_HOLD_POSITION:
				color = PaletteData.color("fx.hull")
		_line(lines, previous, point, PaletteData.with_alpha(color, 0.85))
		_diamond(lines, point, marker_radius, color)
		var raw_waypoint_pos = waypoint.get("position", ship.global_position)
		if raw_waypoint_pos is Vector3 and absf((raw_waypoint_pos as Vector3).y) > 0.001:
			# Drop-line from 3D waypoint down to the reference plane (y = 0).
			var wp: Vector3 = raw_waypoint_pos
			var plane_point := Vector3(wp.x, 0.0, wp.z)
			_line(lines, point, plane_point, PaletteData.with_alpha(color, 0.4))
			_diamond(lines, plane_point, marker_radius * 0.6, PaletteData.with_alpha(color, 0.4))
			_debug_3d_state["drop_lines"] = int(_debug_3d_state.get("drop_lines", 0)) + 1
		previous = point

func _append_formations(lines: Array) -> void:
	if _battle == null or not _battle.has_method("get_formation_groups"):
		return
	var radius := float(_debug_config.get("formation_slot_radius", 0.0))
	var groups: Array = _battle.get_formation_groups()
	for group in groups:
		if group == null:
			continue
		var offsets: Array = group.get_slot_offsets()
		for index in range(offsets.size()):
			var slot_pos: Vector3 = group.slot_target(index)
			var target: Vector3 = slot_pos + Vector3.UP * 0.45
			_diamond(lines, target, radius, PaletteData.color("fx.route"))
			if absf(slot_pos.y) > 0.001:
				_line(lines, target, Vector3(slot_pos.x, 0.0, slot_pos.z), PaletteData.with_alpha(PaletteData.color("fx.route"), 0.3))
				_debug_3d_state["formation_markers"] = int(_debug_3d_state.get("formation_markers", 0)) + 1
		var anchor: Vector3 = group.anchor + Vector3.UP * 0.35
		var destination: Vector3 = group.destination + Vector3.UP * 0.35
		_line(lines, anchor, destination, PaletteData.with_alpha(PaletteData.color("fx.route"), 0.45))
		if absf(group.anchor.y) > 0.001 or absf(group.destination.y) > 0.001:
			_diamond(lines, destination, radius * 1.35, PaletteData.color("ui.accent"))
			_line(lines, destination, Vector3(group.destination.x, 0.0, group.destination.z), PaletteData.with_alpha(PaletteData.color("ui.accent"), 0.35))

func _append_obstacles(lines: Array) -> void:
	if _battle == null or not _battle.has_method("get_obstacles"):
		return
	var obstacles: Array = _battle.get_obstacles()
	for obstacle in obstacles:
		var obstacle_pos: Vector3 = obstacle.get("position", Vector3.ZERO)
		var center: Vector3 = obstacle_pos + Vector3.UP * 0.4
		var radius := float(obstacle.get("radius", 0.0))
		var previous := center + Vector3(radius, 0.0, 0.0)
		for segment in range(1, 17):
			var angle := TAU * float(segment) / 16.0
			var point := center + Vector3(cos(angle), 0.0, sin(angle)) * radius
			_line(lines, previous, point, PaletteData.color("fx.impact"))
			previous = point
		if absf(obstacle_pos.y) > 0.001:
			_circle(lines, obstacle_pos, radius, PaletteData.color("fx.impact"), 24, Vector3.FORWARD)
			_circle(lines, obstacle_pos, radius, PaletteData.color("fx.impact"), 24, Vector3.RIGHT)

## F3 3D volume overlay: per-ship altitude ring at its current y, drop-line to
## the y=0 reference plane when off-plane, and a numeric y readout Label3D.
func _append_altitude_debug(lines: Array) -> void:
	var arena_half_y := 0.0
	if _battle != null:
		var raw_half_y = _battle.get("_arena_half_y")
		if raw_half_y is float or raw_half_y is int:
			arena_half_y = float(raw_half_y)
	var readouts: Array = []
	var visible_labels := 0
	var disc_count := 0
	var drop_count := int(_debug_3d_state.get("drop_lines", 0))
	var label_color := PaletteData.color("ui.accent.bright")
	var ring_color := PaletteData.with_alpha(PaletteData.color("ui.accent"), 0.5)
	var drop_color := PaletteData.with_alpha(PaletteData.color("ui.accent"), 0.3)
	var order_cfg: Dictionary = {}
	if _battle != null and _battle.has_method("get_combat_config"):
		var combat: Dictionary = _battle.get_combat_config()
		if combat.get("orders", {}) is Dictionary:
			order_cfg = combat["orders"]
	var label_height_offset := maxf(float(order_cfg.get("altitude_label_height_offset", 3.0)), 0.5)
	var cam_dist := 100.0
	if _battle != null:
		var cam_node = _battle.get("_camera")
		if cam_node != null and is_instance_valid(cam_node):
			cam_dist = maxf(float(cam_node.get("distance")), 10.0)
	var desired_count := 0
	if arena_half_y > 0.0:
		var cam_pos := Vector3.ZERO
		var fov_deg := 46.0
		var viewport_h := 900.0
		var cam_node = _battle.get("_camera") if _battle != null else null
		if cam_node != null and is_instance_valid(cam_node):
			cam_pos = cam_node.global_position
			fov_deg = float(cam_node.get("fov"))
			var vp = cam_node.get_viewport()
			if vp != null:
				viewport_h = maxf(float(vp.get_visible_rect().size.y), 1.0)
		for node in get_tree().get_nodes_in_group("combat_ships"):
			var ship := node as ShipController
			if ship == null or not ship.alive:
				continue
			var pos := ship.global_position
			var ring_radius := maxf(ship.visual_radius * 1.55, 1.0)
			_circle(lines, pos, ring_radius, ring_color, 32, Vector3.UP)
			disc_count += 1
			if absf(pos.y) > 0.05:
				_line(lines, pos, Vector3(pos.x, 0.0, pos.z), drop_color)
				drop_count += 1
			var text := "y %+.0f m" % pos.y
			readouts.append(text)
			_ensure_y_label_pool(desired_count + 1)
			var label := _y_label_pool[desired_count]
			var bar_offset := maxf(float(ship.get("_bar_vertical_offset")), 3.0)
			var label_pos := Vector3(pos.x, pos.y + bar_offset + 1.8, pos.z)
			var dist_to_label := maxf(cam_pos.distance_to(label_pos), 5.0) if cam_pos != Vector3.ZERO else cam_dist
			var world_per_px := (2.0 * dist_to_label * tan(deg_to_rad(fov_deg * 0.5))) / viewport_h
			label.visible = true
			label.text = text
			label.font_size = 20
			label.pixel_size = maxf((16.0 * world_per_px) / 20.0, 0.0005)
			label.position = label_pos
			desired_count += 1
			visible_labels += 1
	for index in range(desired_count, _y_label_pool.size()):
		if is_instance_valid(_y_label_pool[index]):
			_y_label_pool[index].visible = false
	_debug_3d_state["altitude_discs"] = disc_count
	_debug_3d_state["drop_lines"] = drop_count
	_debug_3d_state["y_readouts"] = readouts
	_debug_3d_state["y_labels_visible"] = visible_labels
	_debug_3d_state["steering_vertical_vectors"] = 0 if arena_half_y <= 0.0 else int(_debug_3d_state.get("steering_vertical_vectors", 0))

func _ensure_y_label_pool(count: int) -> void:
	if _y_labels_root == null or not is_instance_valid(_y_labels_root):
		_y_labels_root = Node3D.new()
		_y_labels_root.name = "AltitudeReadouts"
		add_child(_y_labels_root)
	while _y_label_pool.size() < count:
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font_size = 28
		label.outline_size = 6
		label.render_priority = 4
		label.modulate = PaletteData.color("ui.accent.bright")
		label.outline_modulate = PaletteData.color("scene.background")
		label.pixel_size = 0.09
		_y_labels_root.add_child(label)
		_y_label_pool.append(label)

func _hide_altitude_labels() -> void:
	for label in _y_label_pool:
		if label != null and is_instance_valid(label):
			label.visible = false

func get_3d_debug_state() -> Dictionary:
	return _debug_3d_state.duplicate(true)

func _circle(lines: Array, center: Vector3, radius: float, color: Color, segments: int, normal: Vector3) -> void:
	var basis_normal := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var tangent_a := basis_normal.cross(Vector3.RIGHT)
	if tangent_a.length_squared() < 0.0001:
		tangent_a = basis_normal.cross(Vector3.FORWARD)
	tangent_a = tangent_a.normalized()
	var tangent_b := basis_normal.cross(tangent_a).normalized()
	var count := maxi(segments, 6)
	var previous := center + tangent_a * radius
	for i in range(1, count + 1):
		var angle := TAU * float(i) / float(count)
		var point := center + (tangent_a * cos(angle) + tangent_b * sin(angle)) * radius
		_line(lines, previous, point, color)
		previous = point

func _commit(instance: MeshInstance3D, mesh: ImmediateMesh, lines: Array) -> void:
	mesh.clear_surfaces()
	if lines.is_empty():
		instance.visible = false
		return
	instance.visible = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for entry in lines:
		var color: Color = entry[2]
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(entry[0])
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(entry[1])
	mesh.surface_end()

func _line(lines: Array, start: Vector3, finish: Vector3, color: Color) -> void:
	lines.append([start, finish, color])

func _arrow(lines: Array, start: Vector3, finish: Vector3, color: Color) -> void:
	_line(lines, start, finish, color)
	var direction := finish - start
	if direction.length_squared() <= 0.0001:
		return
	var vector_length := direction.length()
	direction = direction / vector_length
	var side := Vector3(-direction.z, 0.0, direction.x)
	if side.length_squared() < 0.000001:
		side = Vector3.RIGHT if absf(direction.y) > 0.5 else Vector3.UP
	var head_size := minf(vector_length * 0.25, 1.2)
	_line(lines, finish, finish - direction * head_size + side * head_size * 0.5, color)
	_line(lines, finish, finish - direction * head_size - side * head_size * 0.5, color)

func _diamond(lines: Array, center: Vector3, radius: float, color: Color) -> void:
	if radius <= 0.0:
		return
	var north := center + Vector3(0.0, 0.0, -radius)
	var east := center + Vector3(radius, 0.0, 0.0)
	var south := center + Vector3(0.0, 0.0, radius)
	var west := center + Vector3(-radius, 0.0, 0.0)
	_line(lines, north, east, color)
	_line(lines, east, south, color)
	_line(lines, south, west, color)
	_line(lines, west, north, color)

func _mount_color(state: String) -> Color:
	match state:
		MountComponentScript.STATE_ACQUIRING:
			return PaletteData.color("fx.hull.warn")
		MountComponentScript.STATE_TRACKING:
			return PaletteData.color("fx.shield")
		MountComponentScript.STATE_FIRING:
			return PaletteData.color("fx.muzzle")
		MountComponentScript.STATE_COOLDOWN:
			return PaletteData.color("fx.telemetry.idle")
		_:
			return PaletteData.color("ship.marker.muted")

func _flat(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)

func _make_compartment_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.render_priority = -1
	return material

func _make_line_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
