class_name FormationComponent
extends RefCounted

var group = null
var slot_index: int = -1
var active: bool = false

func attach(p_group, p_slot_index: int) -> void:
	group = p_group
	slot_index = p_slot_index
	active = group != null and slot_index >= 0

func clear() -> void:
	group = null
	slot_index = -1
	active = false

func is_active() -> bool:
	return active and group != null

func get_slot_target() -> Vector3:
	if not is_active():
		return Vector3.ZERO
	return group.slot_target(slot_index)

func get_formation_id() -> int:
	if not is_active():
		return -1
	return int(group.group_id)

func get_slot_offsets() -> Array[Vector3]:
	if not is_active():
		return []
	return group.get_slot_offsets()
