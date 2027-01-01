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
var zoom_step_min: float = 5.0
var zoom_step_fraction: float = 0.10
var pan_speed_fraction: float = 0.48
var drag_pan_fraction: float = 0.00135
var _pan_dragging: bool = false

func _ready() -> void:
	fov = 46.0
	near = 0.5
	far = 700.0
	current = true
	_update_camera()

## Data-driven battle camera configuration (combat.json -> camera). The
## engagement transform already scales the spatial fields before this call;
## pan bounds also expand to cover the resolved arena half extents.
func configure(config: Dictionary, arena_half_x: float = -1.0, arena_half_z: float = -1.0) -> void:
	fov = float(config.get("fov", fov))
	near = maxf(float(config.get("near", near)), 0.01)
	far = maxf(float(config.get("far", far)), near + 1.0)
	min_distance = maxf(float(config.get("min_distance", min_distance)), 0.01)
	max_distance = maxf(float(config.get("max_distance", max_distance)), min_distance)
	distance = clampf(float(config.get("distance", distance)), min_distance, max_distance)
	bounds_x = maxf(float(config.get("bounds_x", bounds_x)), 0.0)
	bounds_z = maxf(float(config.get("bounds_z", bounds_z)), 0.0)
	var margin := maxf(float(config.get("bounds_margin", 2.0)), 0.0)
	if arena_half_x > 0.0:
		bounds_x = maxf(bounds_x, maxf(arena_half_x - margin, 0.0))
	if arena_half_z > 0.0:
		bounds_z = maxf(bounds_z, maxf(arena_half_z - margin, 0.0))
	pan_speed_fraction = float(config.get("pan_speed_fraction", pan_speed_fraction))
	drag_pan_fraction = float(config.get("drag_pan_fraction", drag_pan_fraction))
	zoom_step_min = maxf(float(config.get("zoom_step_min", zoom_step_min)), 0.01)
	zoom_step_fraction = maxf(float(config.get("zoom_step_fraction", zoom_step_fraction)), 0.0)
	_update_camera()

## Vertical world span visible at the camera target distance.
func visible_span_at_target() -> float:
	return 2.0 * distance * tan(deg_to_rad(fov * 0.5))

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
		target += (right * move.x + forward * move.y) * (distance * pan_speed_fraction * delta)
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
			distance = maxf(min_distance, distance - maxf(zoom_step_min, distance * zoom_step_fraction))
			_update_camera()
			get_viewport().set_input_as_handled()
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN and button.pressed:
			distance = minf(max_distance, distance + maxf(zoom_step_min, distance * zoom_step_fraction))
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
		var pace := distance * drag_pan_fraction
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
