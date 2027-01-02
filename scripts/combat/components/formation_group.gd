class_name FormationGroup
extends RefCounted

const MODE_MOVE := "move"
const MODE_ATTACK_MOVE := "attack_move"

var group_id: int = 0
var template_id: String = ""
var template: Dictionary = {}
var mode: String = MODE_MOVE
var anchor: Vector3 = Vector3.ZERO
var destination: Vector3 = Vector3.ZERO
var heading: Vector3 = Vector3.FORWARD
var speed: float = 0.0
var anchor_velocity: Vector3 = Vector3.ZERO
var arrival_radius: float = 0.0
var arrived: bool = false
var member_count: int = 0
var _slot_offsets: Array[Vector3] = []
var _members: Array = []

func setup(
		p_group_id: int,
		members: Array,
		start_anchor: Vector3,
		p_destination: Vector3,
		p_heading: Vector3,
		p_template_id: String,
		p_template: Dictionary,
		p_mode: String,
		simulation_config: Dictionary,
		steering_config: Dictionary,
		formations_config: Dictionary = {}
	) -> void:
	group_id = p_group_id
	template_id = p_template_id
	template = p_template
	mode = p_mode
	# Interim: horizontal templates translated to the 3D anchor altitude (y).
	anchor = Vector3(start_anchor.x, start_anchor.y, start_anchor.z)
	destination = Vector3(p_destination.x, p_destination.y, p_destination.z)
	var flat_heading := Vector3(p_heading.x, 0.0, p_heading.z)
	heading = flat_heading.normalized() if flat_heading.length_squared() > 0.0001 else Vector3.FORWARD
	member_count = members.size()
	_members = members.duplicate()
	template = _fit_template_to_members(template, members, formations_config)
	_slot_offsets = compute_slot_offsets(member_count, template, heading)
	arrival_radius = maxf(
		float(simulation_config.get("arrival_radius", 0.0)),
		float(steering_config.get("arrival_radius", 0.0))
	)
	var slowest_speed := INF
	for member in members:
		if member != null and is_instance_valid(member):
			slowest_speed = minf(slowest_speed, float(member.max_speed))
	if slowest_speed == INF:
		slowest_speed = 0.0
	speed = slowest_speed * float(template.get("speed_factor", 0.0))
	arrived = anchor.distance_to(destination) <= arrival_radius
	anchor_velocity = Vector3.ZERO

func tick(delta: float, hold: bool = false) -> void:
	if arrived or hold or speed <= 0.0:
		anchor_velocity = Vector3.ZERO
		return
	var offset := destination - anchor
	var distance := offset.length()
	if distance <= arrival_radius:
		anchor = destination
		arrived = true
		anchor_velocity = Vector3.ZERO
		return
	var direction := offset / distance
	var step := minf(speed * delta, distance)
	anchor += direction * step
	anchor_velocity = direction * speed
	if (destination - anchor).length() <= arrival_radius:
		anchor = destination
		arrived = true
		anchor_velocity = Vector3.ZERO

func slot_target(slot_index: int) -> Vector3:
	if slot_index < 0 or slot_index >= _slot_offsets.size():
		return anchor
	return anchor + _slot_offsets[slot_index]

func get_slot_offsets() -> Array[Vector3]:
	return _slot_offsets

func get_members() -> Array:
	return _members

func remove_member(member) -> void:
	_members.erase(member)

func has_live_members() -> bool:
	for member in _members:
		if member != null and is_instance_valid(member) and member.alive:
			return true
	return false

func should_hold_for_engagement() -> bool:
	if mode != MODE_ATTACK_MOVE:
		return false
	for member in _members:
		if member != null and is_instance_valid(member) and member.alive and member.is_engaged_this_tick():
			return true
	return false

static func _fit_template_to_members(p_template: Dictionary, members: Array, formations_config: Dictionary) -> Dictionary:
	var fitted: Dictionary = p_template.duplicate(true)
	var clearance := maxf(float(formations_config.get("footprint_clearance", 0.0)), 0.0)
	if clearance <= 0.0:
		return fitted
	var max_width := 0.0
	var max_length := 0.0
	for member in members:
		if member == null or not is_instance_valid(member):
			continue
		var member_hull = member.get("hull")
		if not (member_hull is Dictionary):
			continue
		var dimensions: Dictionary = member_hull.get("dimensions", {})
		max_width = maxf(max_width, float(dimensions.get("width", 0.0)))
		max_length = maxf(max_length, float(dimensions.get("length", 0.0)))
	if max_width > 0.0:
		fitted["spacing"] = maxf(float(fitted.get("spacing", 0.0)), max_width + clearance)
	if max_length > 0.0:
		fitted["row_spacing"] = maxf(float(fitted.get("row_spacing", 0.0)), max_length + clearance)
	return fitted

static func compute_slot_offsets(count: int, template: Dictionary, p_heading: Vector3) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if count <= 0:
		return result
	var columns := maxi(int(template.get("columns", 1)), 1)
	columns = mini(columns, count)
	var spacing := float(template.get("spacing", 0.0))
	var row_spacing := float(template.get("row_spacing", 0.0))
	var rows := ceili(float(count) / float(columns))
	var flat_heading := Vector3(p_heading.x, 0.0, p_heading.z)
	var forward := flat_heading.normalized() if flat_heading.length_squared() > 0.0001 else Vector3.FORWARD
	var right := forward.cross(Vector3.UP).normalized()
	for index in range(count):
		var row := int(floori(float(index) / float(columns)))
		var column := index % columns
		var row_columns := mini(columns, count - row * columns)
		var local_x := (float(column) - float(row_columns - 1) * 0.5) * spacing
		var local_z := (float(row) - float(rows - 1) * 0.5) * row_spacing
		result.append(right * local_x - forward * local_z)
	return result

static func minimum_spacing(offsets: Array[Vector3]) -> float:
	if offsets.size() < 2:
		return INF
	var minimum := INF
	for first in range(offsets.size()):
		for second in range(first + 1, offsets.size()):
			minimum = minf(minimum, offsets[first].distance_to(offsets[second]))
	return minimum
