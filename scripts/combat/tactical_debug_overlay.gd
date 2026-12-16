class_name TacticalDebugOverlay
extends Node3D

const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")

var debug_enabled: bool = false
var _battle = null
var _debug_config: Dictionary = {}
var _debug_mesh: ImmediateMesh
var _order_mesh: ImmediateMesh
var _debug_instance: MeshInstance3D
var _order_instance: MeshInstance3D
var _debug_material: StandardMaterial3D
var _order_material: StandardMaterial3D

func setup(p_battle) -> void:
	_battle = p_battle
	if _battle != null and _battle.has_method("get_combat_config"):
		var combat: Dictionary = _battle.get_combat_config()
		_debug_config = combat.get("debug", {})
	_debug_material = _make_line_material()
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

func _process(_delta: float) -> void:
	refresh()

func set_debug_enabled(value: bool) -> void:
	debug_enabled = value
	refresh()

func refresh() -> void:
	if _debug_instance == null:
		return
	var debug_lines: Array = []
	var order_lines: Array = []
	var selected: Array = []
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
				var arc_color := Color("#ff6f73").lerp(Color("#54d7ff"), shield_ratio)
				var start_direction := forward * cos(start_angle) + right * sin(start_angle)
				var end_direction := forward * cos(end_angle) + right * sin(end_angle)
				_line(lines, origin, origin + start_direction * facing_radius, Color(arc_color.r, arc_color.g, arc_color.b, 0.28))
				var previous := origin + start_direction * facing_radius
				for segment in range(1, 5):
					var angle := lerpf(start_angle, end_angle, float(segment) / 4.0)
					var direction := forward * cos(angle) + right * sin(angle)
					var point := origin + direction * facing_radius
					_line(lines, previous, point, arc_color)
					previous = point
				_line(lines, origin, origin + end_direction * facing_radius, Color(arc_color.r, arc_color.g, arc_color.b, 0.28))
				var armor_ratio := 0.0
				var cap := maxf(ship.defense.armor_mitigation_cap, 0.0001)
				armor_ratio = clampf(float(arc.get("armor_mitigation", 0.0)) / cap, 0.0, 1.0)
				var center_rad := deg_to_rad(center_deg)
				var center_direction := forward * cos(center_rad) + right * sin(center_rad)
				_line(lines, origin + center_direction * facing_radius, origin + center_direction * (facing_radius + armor_tick_scale * armor_ratio), Color("#ffc857"))

	var steering_scale := float(_debug_config.get("steering_vector_scale", 0.0))
	if ship.steering != null and steering_scale > 0.0:
		_arrow(lines, origin, origin + _flat(ship.steering.last_desired_velocity) * steering_scale, Color("#6eff9b"))
		_arrow(lines, origin, origin + _flat(ship.steering.last_velocity) * steering_scale, Color("#ffffff"))
		_arrow(lines, origin, origin + _flat(ship.steering.last_separation) * steering_scale, Color("#ff6f73"))
		_arrow(lines, origin, origin + _flat(ship.steering.last_cohesion) * steering_scale, Color("#5fa8ff"))
		_arrow(lines, origin, origin + _flat(ship.steering.last_alignment) * steering_scale, Color("#ffe066"))
		_arrow(lines, origin, origin + _flat(ship.steering.last_avoidance) * steering_scale, Color("#ff5bc8"))

func _append_order_queue(lines: Array, ship: ShipController) -> void:
	var previous := ship.global_position + Vector3.UP * 0.5
	var waypoints := ship.get_waypoints()
	var marker_radius := float(_debug_config.get("order_marker_radius", 0.0))
	for waypoint in waypoints:
		var point: Vector3 = waypoint.get("position", ship.global_position) + Vector3.UP * 0.5
		var order_type := str(waypoint.get("type", ""))
		var color := Color("#55e1ff")
		match order_type:
			OrderQueueComponentScript.TYPE_ATTACK:
				color = Color("#ff6f73")
			OrderQueueComponentScript.TYPE_ATTACK_MOVE:
				color = Color("#ffc857")
			OrderQueueComponentScript.TYPE_GUARD, OrderQueueComponentScript.TYPE_HOLD_POSITION:
				color = Color("#76e89a")
		_line(lines, previous, point, Color(color.r, color.g, color.b, 0.85))
		_diamond(lines, point, marker_radius, color)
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
			var target: Vector3 = group.slot_target(index) + Vector3.UP * 0.45
			_diamond(lines, target, radius, Color("#ffc857"))
		var anchor: Vector3 = group.anchor + Vector3.UP * 0.35
		var destination: Vector3 = group.destination + Vector3.UP * 0.35
		_line(lines, anchor, destination, Color(1.0, 0.78, 0.34, 0.45))

func _append_obstacles(lines: Array) -> void:
	if _battle == null or not _battle.has_method("get_obstacles"):
		return
	var obstacles: Array = _battle.get_obstacles()
	for obstacle in obstacles:
		var center: Vector3 = obstacle.get("position", Vector3.ZERO) + Vector3.UP * 0.4
		var radius := float(obstacle.get("radius", 0.0))
		var previous := center + Vector3(radius, 0.0, 0.0)
		for segment in range(1, 17):
			var angle := TAU * float(segment) / 16.0
			var point := center + Vector3(cos(angle), 0.0, sin(angle)) * radius
			_line(lines, previous, point, Color("#ff8747"))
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
			return Color("#ffc857")
		MountComponentScript.STATE_TRACKING:
			return Color("#55e1ff")
		MountComponentScript.STATE_FIRING:
			return Color("#ffb45c")
		MountComponentScript.STATE_COOLDOWN:
			return Color("#5f8dff")
		_:
			return Color("#7994aa")

func _flat(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)

func _make_line_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
