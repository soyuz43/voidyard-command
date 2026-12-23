class_name DetachedSection
extends RigidBody3D

signal destroyed(section)

var section_id: String = ""
var team: int = 0
var design: ShipDesign
var stats: Dictionary = {}
var disabled_modules: Array = []
var event: Dictionary = {}
var motion: Dictionary = {}
var offline: bool = true
var alive: bool = true
var hull_hp: float = 0.0
var hull_max: float = 0.0
var tank_snapshot: Dictionary = {}
var compartment_pressure_snapshot: Dictionary = {}

func set_wreck_snapshot(snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		return
	tank_snapshot = (snapshot.get("tank_amounts", {}) as Dictionary).duplicate(true) if snapshot.get("tank_amounts", {}) is Dictionary else {}
	compartment_pressure_snapshot = (snapshot.get("compartment_pressures", {}) as Dictionary).duplicate(true) if snapshot.get("compartment_pressures", {}) is Dictionary else {}

func get_wreck_snapshot() -> Dictionary:
	return {
		"tank_amounts": tank_snapshot.duplicate(true),
		"compartment_pressures": compartment_pressure_snapshot.duplicate(true)
	}

func configure(p_section_id: String, p_team: int, p_design, p_stats: Dictionary, p_event: Dictionary, p_motion: Dictionary) -> void:
	section_id = p_section_id
	team = p_team
	design = p_design
	stats = p_stats
	event = p_event
	motion = p_motion
	disabled_modules = p_event.get("disabled_modules", []).duplicate(true)
	hull_max = maxf(float(stats.get("hull_hp", 1.0)), 1.0)
	hull_hp = hull_max

func get_node_ids() -> Array:
	return (event.get("node_ids", []) as Array).duplicate()

func get_module_ids() -> Array:
	return (event.get("module_ids", []) as Array).duplicate()

func get_debug_state() -> Dictionary:
	return {
		"section_id": section_id,
		"team": team,
		"alive": alive,
		"offline": offline,
		"commandable": false,
		"mass": mass,
		"position": global_position,
		"linear_velocity": linear_velocity,
		"angular_velocity": angular_velocity,
		"node_ids": get_node_ids(),
		"module_ids": get_module_ids(),
		"disabled_modules": disabled_modules.duplicate(true),
		"hull_hp": hull_hp,
		"hull_max": hull_max,
		"tank_snapshot": tank_snapshot.duplicate(true),
		"compartment_pressure_snapshot": compartment_pressure_snapshot.duplicate(true)
	}

func apply_damage(amount: float, _hit_position: Vector3 = Vector3.ZERO, _impact_direction: Vector3 = Vector3.ZERO) -> Dictionary:
	if not alive or amount <= 0.0:
		return {}
	var before := hull_hp
	hull_hp = maxf(0.0, hull_hp - amount)
	var result := {
		"section_id": section_id,
		"hull_damage": before - hull_hp,
		"destroyed": hull_hp <= 0.0
	}
	if hull_hp <= 0.0:
		alive = false
		visible = false
		set_physics_process(false)
		destroyed.emit(self)
		call_deferred("queue_free")
	return result
