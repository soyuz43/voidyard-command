class_name MountComponent
extends RefCounted

const STATE_IDLE := "idle"
const STATE_ACQUIRING := "acquiring"
const STATE_TRACKING := "tracking"
const STATE_FIRING := "firing"
const STATE_COOLDOWN := "cooldown"
const STATE_OFFLINE := "offline"

var spec: Dictionary = {}
var state: String = STATE_IDLE
var state_time: float = 0.0
var cooldown: float = 0.0
var acquire_elapsed: float = 0.0
var current_yaw: float = 0.0
var current_pitch: float = 0.0
var yaw_limit_rad: float = 0.0
var pitch_limit_rad: float = 0.0
var traversal_rate_rad: float = 0.0
var tracking_tolerance_rad: float = 0.0
var acquire_time: float = 0.0
var acquiring_timeout: float = 0.0
var cooldown_state_time: float = 0.0
var fire_interval: float = 0.0
var range: float = 0.0
var rest_yaw: float = 0.0
var target_ref = null
var target_instance_id: int = 0
var last_gate: String = "idle"
var target_in_arc: bool = false
var target_in_range: bool = false
var line_of_sight: bool = false
var total_shots: int = 0
var mount_forward: Vector3 = Vector3(0.0, 0.0, -1.0)
var mount_basis: Basis = Basis.IDENTITY
var online: bool = true
var destroyed: bool = false
var offline_rest_delay: float = 0.0
var offline_elapsed: float = 0.0
var _offline_start_yaw: float = 0.0
var _offline_start_pitch: float = 0.0

func setup(p_spec: Dictionary, fire_control: Dictionary) -> void:
	spec = p_spec
	range = float(spec.get("range", 0.0))
	yaw_limit_rad = deg_to_rad(maxf(float(spec.get("yaw_limit_deg", 0.0)), 0.0))
	pitch_limit_rad = deg_to_rad(maxf(float(spec.get("pitch_limit_deg", 0.0)), 0.0))
	traversal_rate_rad = deg_to_rad(maxf(float(spec.get("traversal_deg_per_sec", 0.0)), 0.0))
	tracking_tolerance_rad = deg_to_rad(maxf(float(spec.get("tracking_tolerance_deg", 0.0)), 0.0))
	acquire_time = maxf(float(spec.get("acquire_time", 0.0)), 0.0)
	acquiring_timeout = maxf(float(spec.get("acquiring_timeout", 0.0)), acquire_time)
	var raw_mount_normal = spec.get("mount_normal", Vector3(0.0, 0.0, -1.0))
	if raw_mount_normal is Array and raw_mount_normal.size() >= 3:
		mount_forward = Vector3(float(raw_mount_normal[0]), float(raw_mount_normal[1]), float(raw_mount_normal[2]))
	elif raw_mount_normal is Vector3:
		mount_forward = raw_mount_normal
	mount_forward = mount_forward.normalized() if mount_forward.length_squared() > 0.000001 else Vector3(0.0, 0.0, -1.0)
	mount_forward = ModuleMountSystem.aim_forward_for_normal(mount_forward)
	mount_basis = ModuleMountSystem.basis_for_forward(mount_forward)
	cooldown_state_time = maxf(float(fire_control.get("cooldown_state_time", 0.0)), 0.0)
	fire_interval = 1.0 / maxf(float(spec.get("fire_rate", 0.0)), 0.001)
	rest_yaw = clampf(deg_to_rad(float(spec.get("rest_yaw_deg", 0.0))), -yaw_limit_rad, yaw_limit_rad)
	current_yaw = rest_yaw
	current_pitch = 0.0
	state = STATE_IDLE

func set_destroyed() -> void:
	destroyed = true
	online = false
	target_ref = null
	target_instance_id = 0
	target_in_arc = false
	target_in_range = false
	line_of_sight = false
	acquire_elapsed = 0.0
	_offline_start_yaw = current_yaw
	_offline_start_pitch = current_pitch
	offline_elapsed = 0.0
	state = STATE_OFFLINE
	state_time = 0.0
	last_gate = "destroyed"

func set_online(value: bool) -> void:
	if destroyed and value:
		return
	if value == online:
		return
	online = value
	target_ref = null
	target_instance_id = 0
	target_in_arc = false
	target_in_range = false
	line_of_sight = false
	acquire_elapsed = 0.0
	if not online:
		_offline_start_yaw = current_yaw
		_offline_start_pitch = current_pitch
		offline_elapsed = 0.0
		state = STATE_OFFLINE
		state_time = 0.0
		last_gate = "offline"
	else:
		state = STATE_IDLE
		state_time = 0.0
		last_gate = "idle"

func reset_tracking(gate: String = "order_changed") -> void:
	target_ref = null
	target_instance_id = 0
	target_in_arc = false
	target_in_range = false
	line_of_sight = false
	acquire_elapsed = 0.0
	if not online:
		state = STATE_OFFLINE
		state_time = 0.0
		last_gate = gate
		return
	state = STATE_IDLE
	state_time = 0.0
	last_gate = gate

func tick(delta: float, p_target, local_direction: Vector3, distance: float, los_clear: bool, engagement_allowed: bool) -> Dictionary:
	state_time += delta
	cooldown = maxf(0.0, cooldown - delta)
	target_in_range = distance <= range
	line_of_sight = los_clear
	if not online:
		_set_offline_gate()
		_slump_offline(delta)
		return _result(false, false, distance)

	var target_present := p_target != null and is_instance_valid(p_target)
	if not target_present:
		_set_idle_gate("no_target")
		_recenter(delta)
		return _result(false, false, distance)
	if not engagement_allowed:
		_set_idle_gate("roe")
		_recenter(delta)
		return _result(false, false, distance)
	if not target_in_range:
		_set_idle_gate("range")
		_recenter(delta)
		return _result(false, false, distance)
	if not line_of_sight:
		_set_idle_gate("los")
		_recenter(delta)
		return _result(false, false, distance)

	var desired := desired_angles(_to_mount_local(local_direction))
	target_in_arc = is_angles_in_gimbal(desired.x, desired.y)
	if not target_in_arc:
		_set_idle_gate("arc")
		_advance_traversal(delta, desired.x, desired.y)
		return _result(false, false, distance)

	_advance_traversal(delta, desired.x, desired.y)
	var aligned := _is_aligned(desired.x, desired.y)
	var current_target_id: int = p_target.get_instance_id()
	var changed_target := current_target_id != target_instance_id
	if changed_target:
		target_ref = p_target
		target_instance_id = current_target_id
		acquire_elapsed = 0.0
		_enter_state(STATE_ACQUIRING)

	if state == STATE_FIRING:
		_enter_state(STATE_COOLDOWN)

	var fired := false
	match state:
		STATE_IDLE, STATE_ACQUIRING:
			if state == STATE_IDLE:
				_enter_state(STATE_ACQUIRING)
			acquire_elapsed += delta
			last_gate = "acquiring"
			if acquire_elapsed >= acquire_time:
				_enter_state(STATE_TRACKING)
		STATE_TRACKING:
			last_gate = "tracking"
			if aligned and cooldown <= 0.0:
				_enter_state(STATE_FIRING)
				cooldown = fire_interval
				total_shots += 1
				fired = true
				last_gate = "firing"
		STATE_COOLDOWN:
			last_gate = "cooldown"
			if state_time >= cooldown_state_time and cooldown <= 0.0:
				_enter_state(STATE_TRACKING)
		_:
			last_gate = state

	return _result(fired, aligned, distance)

func desired_angles(local_direction: Vector3) -> Vector2:
	if local_direction.length_squared() < 0.000001:
		return Vector2(rest_yaw, 0.0)
	var yaw := atan2(local_direction.x, -local_direction.z)
	var horizontal := sqrt(local_direction.x * local_direction.x + local_direction.z * local_direction.z)
	var pitch := atan2(local_direction.y, horizontal)
	return Vector2(yaw, pitch)

func is_angles_in_gimbal(yaw: float, pitch: float) -> bool:
	return absf(yaw) <= yaw_limit_rad + 0.0001 and absf(pitch) <= pitch_limit_rad + 0.0001

func is_direction_in_arc(local_direction: Vector3) -> bool:
	var angles := desired_angles(_to_mount_local(local_direction))
	return is_angles_in_gimbal(angles.x, angles.y)

func _to_mount_local(ship_local_direction: Vector3) -> Vector3:
	if mount_basis == Basis.IDENTITY:
		return ship_local_direction
	return mount_basis.inverse() * ship_local_direction

func _advance_traversal(delta: float, desired_yaw: float, desired_pitch: float) -> void:
	var clamped_yaw := clampf(desired_yaw, -yaw_limit_rad, yaw_limit_rad)
	var clamped_pitch := clampf(desired_pitch, -pitch_limit_rad, pitch_limit_rad)
	var max_step := traversal_rate_rad * delta
	current_yaw = move_toward(current_yaw, clamped_yaw, max_step)
	current_pitch = move_toward(current_pitch, clamped_pitch, max_step)

func _recenter(delta: float) -> void:
	var max_step := traversal_rate_rad * delta
	current_yaw = move_toward(current_yaw, rest_yaw, max_step)
	current_pitch = move_toward(current_pitch, 0.0, max_step)
	target_in_arc = false

func _set_offline_gate() -> void:
	if state != STATE_OFFLINE:
		_enter_state(STATE_OFFLINE)
	state = STATE_OFFLINE
	target_ref = null
	target_instance_id = 0
	target_in_arc = false
	acquire_elapsed = 0.0
	last_gate = "destroyed" if destroyed else "offline"

func _slump_offline(delta: float) -> void:
	offline_elapsed += delta
	var t := 1.0
	if offline_rest_delay > 0.000001:
		t = clampf(offline_elapsed / offline_rest_delay, 0.0, 1.0)
	current_yaw = lerpf(_offline_start_yaw, rest_yaw, t)
	current_pitch = lerpf(_offline_start_pitch, 0.0, t)

func _is_aligned(desired_yaw: float, desired_pitch: float) -> bool:
	var yaw_error := absf(_wrap_angle(desired_yaw - current_yaw))
	var pitch_error := absf(desired_pitch - current_pitch)
	return maxf(yaw_error, pitch_error) <= tracking_tolerance_rad

func _wrap_angle(angle: float) -> float:
	return wrapf(angle, -PI, PI)

func _set_idle_gate(gate: String) -> void:
	if state != STATE_IDLE:
		_enter_state(STATE_IDLE)
	state = STATE_IDLE
	target_ref = null
	target_in_arc = false
	acquire_elapsed = 0.0
	last_gate = gate

func _enter_state(next_state: String) -> void:
	state = next_state
	state_time = 0.0

func _result(fired: bool, aligned: bool, distance: float) -> Dictionary:
	return {
		"fire": fired,
		"state": state,
		"gate": last_gate,
		"in_arc": target_in_arc,
		"in_range": target_in_range,
		"los": line_of_sight,
		"aligned": aligned,
		"distance": distance,
		"cooldown": cooldown,
		"yaw": current_yaw,
		"pitch": current_pitch,
		"yaw_deg": rad_to_deg(current_yaw),
		"pitch_deg": rad_to_deg(current_pitch)
	}

func get_debug_state() -> Dictionary:
	return {
		"state": state,
		"online": online,
		"destroyed": destroyed,
		"gate": last_gate,
		"yaw_deg": rad_to_deg(current_yaw),
		"pitch_deg": rad_to_deg(current_pitch),
		"yaw_limit_deg": rad_to_deg(yaw_limit_rad),
		"pitch_limit_deg": rad_to_deg(pitch_limit_rad),
		"range": range,
		"in_arc": target_in_arc,
		"los": line_of_sight,
		"cooldown": cooldown,
		"target": target_ref,
		"total_shots": total_shots
	}
