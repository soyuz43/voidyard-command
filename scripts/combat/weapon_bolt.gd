class_name WeaponBolt
extends Node3D

var target = null
var target_position := Vector3.ZERO
var speed: float = 140.0
var damage: float = 10.0
var hit: bool = true
var color: Color = Color.WHITE
var lifetime: float = 4.0
var damage_type: String = "energy"
var damage_profile: Dictionary = {}
var source_ship = null
var travel_direction: Vector3 = Vector3.FORWARD

func setup(
		p_start: Vector3,
		p_target,
		p_damage: float,
		p_speed: float,
		p_color: Color,
		p_hit: bool,
		p_damage_type: String = "energy",
		p_damage_profile: Dictionary = {},
		p_source = null
	) -> void:
	global_position = p_start
	target = p_target
	damage = p_damage
	speed = p_speed
	color = p_color
	hit = p_hit
	damage_type = p_damage_type
	damage_profile = p_damage_profile.duplicate()
	source_ship = p_source
	lifetime = clampf(260.0 / maxf(speed, 20.0), 1.5, 5.5) + 1.0
	if is_instance_valid(target):
		target_position = target.global_position + Vector3(0.0, 0.7, 0.0)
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
		target_position = target.global_position + Vector3(0.0, 0.7, 0.0)
	var difference := target_position - global_position
	var distance := difference.length()
	var step := speed * delta
	if distance <= maxf(step, 0.8):
		if hit and is_instance_valid(target) and target.alive:
			var impact_direction := travel_direction
			if difference.length_squared() > 0.0001:
				impact_direction = difference.normalized()
			target.apply_damage(
				damage,
				target.global_position + Vector3(0.0, 0.8, 0.0),
				impact_direction,
				damage_type,
				damage_profile,
				source_ship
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
	look_at(global_position + direction, Vector3.UP)
