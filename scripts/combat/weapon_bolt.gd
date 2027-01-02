class_name WeaponBolt
extends Node3D

var target = null
var target_position := Vector3.ZERO
var speed: float = 140.0
var damage: float = 10.0
var hit: bool = true
var color: Color = PaletteData.color("fx.muzzle")
var lifetime: float = 4.0
var spatial_scale: float = 1.0
var damage_type: String = "energy"
var damage_profile: Dictionary = {}
var source_ship = null
var travel_direction: Vector3 = Vector3.FORWARD
var aim_slot: int = 0

func setup(
		p_start: Vector3,
		p_target,
		p_damage: float,
		p_speed: float,
		p_color: Color,
		p_hit: bool,
		p_damage_type: String = "energy",
		p_damage_profile: Dictionary = {},
		p_source = null,
		p_aim_slot: int = 0,
		p_spatial_scale: float = 1.0
	) -> void:
	aim_slot = maxi(p_aim_slot, 0)
	global_position = p_start
	target = p_target
	damage = p_damage
	speed = p_speed
	color = p_color
	hit = p_hit
	damage_type = p_damage_type
	damage_profile = p_damage_profile.duplicate()
	source_ship = p_source
	spatial_scale = p_spatial_scale if is_finite(p_spatial_scale) and p_spatial_scale > 0.0 else 1.0
	# Reference travel distance and the minimum-speed floor scale with engagement
	# distance (speed is already engagement-scaled). Flight time — and therefore
	# reach relative to scaled weapon range — is invariant under the similarity
	# transform, so scaled missiles do not expire before reaching scaled targets.
	var travel_reference := 260.0 * spatial_scale
	var min_speed_reference := 20.0 * spatial_scale
	lifetime = clampf(travel_reference / maxf(speed, min_speed_reference), 1.5, 5.5) + 1.0
	if is_instance_valid(target):
		target_position = _aim_point_for_target()
		if not hit:
			target_position += _miss_offset()
	else:
		target_position = p_start + Vector3(0.0, 0.0, -100.0)
	_build_visual(p_damage)
	_face_target()

func simulation_tick(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return
	if hit and is_instance_valid(target) and target.alive:
		target_position = _aim_point_for_target()
	var difference := target_position - global_position
	var distance := difference.length()
	var step := speed * delta
	if distance <= maxf(step, 0.8):
		if hit and is_instance_valid(target) and target.alive:
			var previous_position := global_position
			var impact_direction := travel_direction
			if difference.length_squared() > 0.0001:
				impact_direction = difference.normalized()
			var ray_start := previous_position
			var visual_radius = target.get("visual_radius")
			if visual_radius is float or visual_radius is int:
				ray_start = previous_position - impact_direction * (float(visual_radius) + step)
			target.apply_damage(
				damage,
				target_position,
				impact_direction,
				damage_type,
				damage_profile,
				source_ship,
				ray_start
			)
		queue_free()
		return
	var direction := difference / distance
	travel_direction = direction
	global_position += direction * step
	_face_direction(direction)

func _miss_offset() -> Vector3:
	var random_direction := Vector3(randf_range(-1.0, 1.0), randf_range(0.15, 0.8), randf_range(-1.0, 1.0)).normalized()
	return random_direction * randf_range(4.0, 7.0)

func _aim_point_for_target() -> Vector3:
	if not is_instance_valid(target):
		return target_position
	var y_offset := 0.7
	var hull_data = target.get("hull")
	if hull_data is Dictionary:
		var dimensions = (hull_data as Dictionary).get("dimensions", {})
		var height := 0.0
		if dimensions is Dictionary:
			height = float((dimensions as Dictionary).get("height", 0.0))
		if height > 0.0:
			var fraction := 0.45
			var target_combat = target.get("combat_config")
			if target_combat is Dictionary:
				var geometry = (target_combat as Dictionary).get("structural", {}).get("geometry", {})
				if geometry is Dictionary:
					fraction = float((geometry as Dictionary).get("aim_height_fraction", fraction))
					# Mounts cycle through the configured aim heights so a battery
					# covers the whole frame instead of only the band above the
					# centreline. Without this the lower half of every ship is
					# unreachable and a transverse cut can never happen.
					var fractions = geometry.get("aim_height_fractions", [])
					if fractions is Array and not (fractions as Array).is_empty():
						fraction = float((fractions as Array)[aim_slot % (fractions as Array).size()])
			y_offset = height * fraction
	return target.global_position + Vector3(0.0, y_offset, 0.0)

func _build_visual(bolt_damage: float) -> void:
	var bolt_length: float = 0.85
	var thickness: float = 0.11
	if bolt_damage >= 80.0:
		bolt_length = 2.4
		thickness = 0.16
	elif bolt_damage >= 45.0:
		bolt_length = 1.4
		thickness = 0.14
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thickness, thickness, bolt_length)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.2
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)

func _face_target() -> void:
	var direction := target_position - global_position
	if direction.length_squared() > 0.0001:
		_face_direction(direction.normalized())

func _face_direction(direction: Vector3) -> void:
	var up := Vector3.UP if absf(direction.y) < 0.999 else Vector3.FORWARD
	look_at(global_position + direction, up)
