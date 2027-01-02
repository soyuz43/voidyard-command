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
var pitch_min_deg: float = 5.0
var pitch_max_deg: float = 85.0
var orbit_sensitivity: float = 0.006
var pitch_key_speed_deg: float = 60.0
var _pan_dragging: bool = false
var _orbit_dragging: bool = false

func _ready() -> void:
	fov = 46.0
	near = 0.5
	far = 700.0
	current = true
	_update_camera()

## Data-driven battle camera configuration (combat.json -> camera). The
## engagement transform already scales the spatial fields before this call;
## pan bounds also expand to cover the resolved arena half extents. Pitch limits,
## orbit sensitivity, and pitch key rates are angular/radial settings (never
## scaled by k) and never override the default opening pitch preset.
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
	pitch_min_deg = clampf(float(config.get("pitch_min_deg", pitch_min_deg)), 0.5, 89.0)
	pitch_max_deg = clampf(float(config.get("pitch_max_deg", pitch_max_deg)), pitch_min_deg, 89.5)
	orbit_sensitivity = maxf(float(config.get("orbit_sensitivity", orbit_sensitivity)), 0.00001)
	pitch_key_speed_deg = maxf(float(config.get("pitch_key_speed_deg", pitch_key_speed_deg)), 0.0)
	pitch = clamp_pitch(pitch)
	_update_camera()

func pitch_range_rad() -> Vector2:
	return Vector2(deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))

func clamp_pitch(value: float) -> float:
	var range_rad := pitch_range_rad()
	return clampf(value, range_rad.x, range_rad.y)

func set_pitch(value: float) -> void:
	pitch = clamp_pitch(value)
	_update_camera()

func pitch_by_degrees(delta_deg: float) -> void:
	pitch = clamp_pitch(pitch + deg_to_rad(delta_deg))
	_update_camera()

## Alt+MMB orbit drag in screen pixels (matches shipyard orbit sign convention).
func orbit(relative: Vector2) -> void:
	yaw -= relative.x * orbit_sensitivity
	pitch = clamp_pitch(pitch - relative.y * orbit_sensitivity)
	_update_camera()

## Vertical world span visible at the camera target distance.
func visible_span_at_target() -> float:
	return 2.0 * distance * tan(deg_to_rad(fov * 0.5))

## Aspect ratio (width / height) used for framing math; falls back to the
## project's 1440x900 ratio when no viewport rect is available (e.g. unit probes).
func viewport_aspect() -> float:
	var vp := get_viewport()
	if vp != null:
		var rect_size := vp.get_visible_rect().size
		if rect_size.x > 1.0 and rect_size.y > 1.0:
			return rect_size.x / rect_size.y
	return 1440.0 / 900.0

## Projects a world point into normalized device coordinates: x, y in [-1, 1]
## lie inside the viewport and z is view depth in metres (<= 0 means behind).
func project_ndc(point: Vector3) -> Vector3:
	var local: Vector3 = global_transform.affine_inverse() * point
	var depth := -local.z
	var tan_half := tan(deg_to_rad(fov * 0.5))
	var safe_depth := maxf(depth, 0.0001)
	var aspect := maxf(viewport_aspect(), 0.1)
	return Vector3(local.x / (safe_depth * tan_half * aspect), local.y / (safe_depth * tan_half), depth)

## True when the point is in front of the camera and inside the viewport with
## the given NDC margin (1.0 = viewport edge, 0.85 = 7.5% inset from each edge).
func is_point_in_view(point: Vector3, ndc_margin: float = 1.0) -> bool:
	var ndc := project_ndc(point)
	var margin := clampf(ndc_margin, 0.01, 1.0)
	return ndc.z > near and absf(ndc.x) <= margin and absf(ndc.y) <= margin

## Fits the opening view to a set of world spawn points: centers the pan target
## on their centroid (clamped to pan bounds) and zooms out from the configured
## distance only if needed for every point to project within ndc_margin.
func frame_points(points: Array, ndc_margin: float = 0.85) -> void:
	var valid_points: Array[Vector3] = []
	var centroid := Vector3.ZERO
	for raw_point in points:
		if raw_point is Vector3:
			var point := Vector3(raw_point.x, 0.0, raw_point.z)
			valid_points.append(point)
			centroid += point
	if valid_points.is_empty():
		return
	centroid /= float(valid_points.size())
	target = Vector3(centroid.x, 0.0, centroid.z)
	_clamp_target()

	var margin := clampf(ndc_margin, 0.05, 0.99)
	var tan_half := maxf(tan(deg_to_rad(fov * 0.5)), 0.001)
	var aspect := maxf(viewport_aspect(), 0.1)
	var dir_offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)).normalized()
	var forward := -dir_offset
	var right_vec := forward.cross(Vector3.UP).normalized()
	if right_vec.length_squared() <= 0.0001:
		right_vec = Vector3.RIGHT
	var up_vec := right_vec.cross(forward).normalized()
	var fitted_distance := maxf(distance, min_distance)
	for point in valid_points:
		var rel := point - target
		var toward_cam := rel.dot(dir_offset)
		var x_cam := absf(rel.dot(right_vec))
		var y_cam := absf(rel.dot(up_vec))
		var need_x := x_cam / (margin * tan_half * aspect) + toward_cam
		var need_y := y_cam / (margin * tan_half) + toward_cam
		fitted_distance = maxf(fitted_distance, maxf(need_x, need_y))
		fitted_distance = maxf(fitted_distance, toward_cam + maxf(near * 4.0, 1.0))
	distance = fitted_distance
	max_distance = maxf(max_distance, distance)
	_update_camera()
	var max_point_distance := 0.0
	for point in valid_points:
		max_point_distance = maxf(max_point_distance, global_position.distance_to(point))
	far = maxf(far, max_point_distance * 1.5)
	_update_camera()

func _process(delta: float) -> void:
	var line_edit_focused := false
	var vp := get_viewport()
	if vp != null and vp.gui_get_focus_owner() is LineEdit:
		line_edit_focused = true
	if not line_edit_focused:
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
		if not Input.is_key_pressed(KEY_CTRL):
			if Input.is_key_pressed(KEY_R):
				pitch_by_degrees(pitch_key_speed_deg * delta)
			if Input.is_key_pressed(KEY_F):
				pitch_by_degrees(-pitch_key_speed_deg * delta)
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
			if button.pressed:
				if button.alt_pressed:
					_orbit_dragging = true
					_pan_dragging = false
				else:
					_pan_dragging = true
					_orbit_dragging = false
				get_viewport().set_input_as_handled()
			else:
				_pan_dragging = false
				_orbit_dragging = false
	elif event is InputEventMouseMotion and _orbit_dragging:
		var orbit_motion := event as InputEventMouseMotion
		orbit(orbit_motion.relative)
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
	pitch = clamp_pitch(pitch)
	var cos_pitch := cos(pitch)
	var offset := Vector3(sin(yaw) * cos_pitch, sin(pitch), cos(yaw) * cos_pitch) * distance
	if is_inside_tree():
		global_position = target + offset
		look_at(target, Vector3.UP)
	else:
		var view_dir := target - (target + offset)
		var basis := Basis.looking_at(view_dir.normalized(), Vector3.UP) if view_dir.length_squared() > 0.000001 else Basis.IDENTITY
		transform = Transform3D(basis, target + offset)
