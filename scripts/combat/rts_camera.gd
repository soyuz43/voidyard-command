class_name RtsCamera
extends Camera3D

var target := Vector3.ZERO
var yaw: float = 0.0
var pitch: float = deg_to_rad(60.0)
var distance: float = 116.0
var min_distance: float = 36.0
var max_distance: float = 148.0
var bounds_x: float = 68.0
var bounds_z: float = 53.0
var _pan_dragging: bool = false

func _ready() -> void:
	fov = 46.0
	near = 0.5
	far = 700.0
	current = true
	_update_camera()

func _process(delta: float) -> void:
	var move := Vector2.ZERO
	if not Input.is_key_pressed(KEY_CTRL):
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			move.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			move.y -= 1.0
	if move.length_squared() > 0.0:
		move = move.normalized()
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		target += (right * move.x + forward * move.y) * (distance * 0.48 * delta)
		_clamp_target()
	if Input.is_key_pressed(KEY_Q):
		yaw -= 1.15 * delta
	if Input.is_key_pressed(KEY_E):
		yaw += 1.15 * delta
	_update_camera()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP and button.pressed:
			distance = maxf(min_distance, distance - maxf(5.0, distance * 0.10))
			_update_camera()
			get_viewport().set_input_as_handled()
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN and button.pressed:
			distance = minf(max_distance, distance + maxf(5.0, distance * 0.10))
			_update_camera()
			get_viewport().set_input_as_handled()
		elif button.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_dragging = button.pressed
			if button.pressed:
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _pan_dragging:
		var motion := event as InputEventMouseMotion
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		var pace := distance * 0.00135
		target -= right * motion.relative.x * pace
		target -= forward * motion.relative.y * pace
		_clamp_target()
		_update_camera()
		get_viewport().set_input_as_handled()

func _clamp_target() -> void:
	target.x = clampf(target.x, -bounds_x, bounds_x)
	target.z = clampf(target.z, -bounds_z, bounds_z)
	target.y = 0.0

func _update_camera() -> void:
	var cos_pitch := cos(pitch)
	var offset := Vector3(sin(yaw) * cos_pitch, sin(pitch), cos(yaw) * cos_pitch) * distance
	global_position = target + offset
	look_at(target, Vector3.UP)
