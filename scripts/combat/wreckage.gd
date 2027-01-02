class_name Wreckage
extends Node3D

## Persistent, non-combat visual wreck left behind when a ship is destroyed.
## It inherits the dead hull's last motion, drifts inside the arena bounds,
## and stays in the world until the battle scene itself is torn down.

var velocity: Vector3 = Vector3.ZERO
var angular_velocity: Vector3 = Vector3.ZERO
var linear_damp: float = 0.02
var angular_damp: float = 0.12
var arena_half_x: float = 0.0
var arena_half_z: float = 0.0
var arena_half_y: float = 0.0
var source_ship_key: String = ""
var source_display_name: String = ""
var source_team: int = 0
var visual_root: Node3D = null
var elapsed: float = 0.0
var alive: bool = true
var wreck_snapshot: Dictionary = {}

func configure(
		p_velocity: Vector3,
		p_angular_velocity: Vector3,
		p_bounds: Dictionary,
		p_damping: Dictionary,
		p_source: Dictionary = {}
	) -> void:
	velocity = p_velocity
	angular_velocity = p_angular_velocity
	arena_half_x = maxf(float(p_bounds.get("half_x", 0.0)), 0.0)
	arena_half_z = maxf(float(p_bounds.get("half_z", 0.0)), 0.0)
	arena_half_y = maxf(float(p_bounds.get("half_y", 0.0)), 0.0)
	linear_damp = maxf(float(p_damping.get("linear_damp", 0.02)), 0.0)
	angular_damp = maxf(float(p_damping.get("angular_damp", 0.12)), 0.0)
	source_ship_key = str(p_source.get("ship_key", ""))
	source_display_name = str(p_source.get("display_name", ""))
	source_team = int(p_source.get("team", 0))
	var snapshot = p_source.get("wreck_snapshot", {})
	if snapshot is Dictionary:
		wreck_snapshot = (snapshot as Dictionary).duplicate(true)

func set_visual_root(root: Node3D) -> void:
	visual_root = root
	if visual_root != null and visual_root.get_parent() != self:
		if visual_root.get_parent() != null:
			visual_root.get_parent().remove_child(visual_root)
		add_child(visual_root)
	if visual_root != null:
		visual_root.transform = Transform3D.IDENTITY

func _process(delta: float) -> void:
	if not alive or delta <= 0.0:
		return
	elapsed += delta
	var next_position := global_position + velocity * delta
	if arena_half_x > 0.0:
		next_position.x = clampf(next_position.x, -arena_half_x, arena_half_x)
	if arena_half_z > 0.0:
		next_position.z = clampf(next_position.z, -arena_half_z, arena_half_z)
	if arena_half_y > 0.0:
		next_position.y = clampf(next_position.y, -arena_half_y, arena_half_y)
	else:
		next_position.y = 0.0
	var angular_speed := angular_velocity.length()
	if angular_speed > 0.0001:
		var axis := angular_velocity / angular_speed
		var basis := Basis(axis, angular_speed * delta) * global_transform.basis.orthonormalized()
		global_transform = Transform3D(basis, next_position)
	else:
		global_position = next_position
	velocity *= exp(-linear_damp * delta)
	angular_velocity *= exp(-angular_damp * delta)

func get_debug_state() -> Dictionary:
	return {
		"alive": alive,
		"source_ship_key": source_ship_key,
		"source_display_name": source_display_name,
		"source_team": source_team,
		"position": global_position,
		"velocity": velocity,
		"angular_velocity": angular_velocity,
		"elapsed": elapsed,
		"has_visual_root": visual_root != null and is_instance_valid(visual_root),
		"visual_visible": visual_root != null and is_instance_valid(visual_root) and visual_root.visible,
		"wreck_snapshot": wreck_snapshot.duplicate(true)
	}
