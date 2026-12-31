class_name ShipyardCamera
extends Camera3D

const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")

signal view_changed(preset: String)

var target: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var pitch: float = 0.0
var roll: float = 0.0
var distance: float = 12.0
var ortho_size: float = 8.0
var preset: String = "hero"

var _settings: Dictionary = {}
## The shared dock camera settings, exactly as configured. Per-hull overrides
## (apply_overrides) are layered on top of these for the current hull only and
## never write back here, so leaving a hull with wide limits cannot leak them
## into the next one.
var _base_settings: Dictionary = {}
var _ship_min: Vector3 = Vector3.ZERO
var _ship_max: Vector3 = Vector3.ZERO
var _dock_min: Vector3 = Vector3.ZERO
var _dock_max: Vector3 = Vector3.ZERO
var _has_bounds: bool = false
var _has_dock_bounds: bool = false
var _fit_active: bool = false
var _fit_include_dock: bool = true
var _viewport_connected: bool = false

func _ready() -> void:
	_connect_viewport()
	if _settings.is_empty():
		configure(DryDockBuilderScript.config_dictionary(DryDockBuilderScript.load_config(), "camera", "dry_dock"))

## Configures the shared dock camera. This also resets the hull overrides: the
## given settings become the new base every override is layered on.
func configure(settings: Dictionary) -> void:
	if settings.is_empty():
		settings = DryDockBuilderScript.config_dictionary(DryDockBuilderScript.load_config(), "camera", "dry_dock")
	_base_settings = settings.duplicate(true)
	_settings = _base_settings.duplicate(true)
	_apply_settings()
	set_preset("hero")
	_connect_viewport()

## Merges per-hull camera limits (max distance, ortho size, far plane) over the
## shared dock camera settings, so a hull that is too large for the dock camera
## can still be framed without touching the other hulls.
##
## Every call starts again from the shared settings, so an empty dictionary
## restores them, and the view is left alone: preset, yaw/pitch/roll, and any
## active fit survive because only the limits are re-applied.
func apply_overrides(overrides: Dictionary) -> void:
	if _base_settings.is_empty():
		_base_settings = _settings.duplicate(true)
	var settings := _base_settings.duplicate(true)
	for raw_key in overrides.keys():
		settings[str(raw_key)] = overrides[raw_key]
	_settings = settings
	_apply_settings()

## Applies `_settings` to the camera without disturbing the view: field of view
## and clip planes are re-read and the distance / ortho size are only pulled
## back inside the (possibly changed) limits.
func _apply_settings() -> void:
	var path := "dry_dock.camera"
	fov = DryDockBuilderScript.config_float(_settings, "fov", path)
	near = DryDockBuilderScript.config_float(_settings, "near", path)
	far = DryDockBuilderScript.config_float(_settings, "far", path)
	distance = clampf(distance, _min_distance(), _max_distance())
	ortho_size = clampf(ortho_size, _min_ortho_size(), _max_ortho_size())
	size = ortho_size
	update_camera_transform()

func _connect_viewport() -> void:
	if _viewport_connected or not is_inside_tree() or get_viewport() == null:
		return
	_viewport_connected = true
	get_viewport().size_changed.connect(_on_viewport_size_changed)

func set_bounds(ship_min: Vector3, ship_max: Vector3, dock_min: Vector3 = Vector3.ZERO, dock_max: Vector3 = Vector3.ZERO, has_dock: bool = false) -> void:
	_ship_min = ship_min
	_ship_max = ship_max
	_dock_min = dock_min
	_dock_max = dock_max
	_has_bounds = ship_max.x >= ship_min.x and ship_max.y >= ship_min.y and ship_max.z >= ship_min.z
	_has_dock_bounds = has_dock and dock_max.x >= dock_min.x and dock_max.y >= dock_min.y and dock_max.z >= dock_min.z

func set_preset(preset_name: String) -> void:
	var normalized := preset_name.to_lower()
	preset = normalized
	match normalized:
		"top":
			projection = Camera3D.PROJECTION_ORTHOGONAL
			yaw = deg_to_rad(DryDockBuilderScript.config_float(_settings, "top_yaw_deg", "dry_dock.camera"))
			pitch = deg_to_rad(DryDockBuilderScript.config_float(_settings, "top_pitch_deg", "dry_dock.camera"))
			roll = 0.0
		"side":
			projection = Camera3D.PROJECTION_ORTHOGONAL
			yaw = deg_to_rad(DryDockBuilderScript.config_float(_settings, "side_yaw_deg", "dry_dock.camera"))
			pitch = deg_to_rad(DryDockBuilderScript.config_float(_settings, "side_pitch_deg", "dry_dock.camera"))
			roll = 0.0
		"front":
			projection = Camera3D.PROJECTION_ORTHOGONAL
			yaw = deg_to_rad(DryDockBuilderScript.config_float(_settings, "front_yaw_deg", "dry_dock.camera"))
			pitch = deg_to_rad(DryDockBuilderScript.config_float(_settings, "front_pitch_deg", "dry_dock.camera"))
			roll = 0.0
		"hero", "iso":
			preset = "hero"
			projection = Camera3D.PROJECTION_PERSPECTIVE
			yaw = deg_to_rad(DryDockBuilderScript.config_float(_settings, "hero_yaw_deg", "dry_dock.camera"))
			pitch = deg_to_rad(DryDockBuilderScript.config_float(_settings, "hero_pitch_deg", "dry_dock.camera"))
			roll = 0.0
		_:
			preset = "custom"
	size = ortho_size
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func fit_to_bounds(include_dock: bool = true) -> Dictionary:
	if not _has_bounds:
		target = Vector3.ZERO
		distance = clampf(
			_min_distance() * DryDockBuilderScript.config_float(_settings, "fallback_distance_multiplier", "dry_dock.camera"),
			_min_distance(),
			_max_distance()
		)
		ortho_size = clampf(
			_min_ortho_size() * DryDockBuilderScript.config_float(_settings, "fallback_ortho_multiplier", "dry_dock.camera"),
			_min_ortho_size(),
			_max_ortho_size()
		)
		size = ortho_size
		_fit_active = true
		_fit_include_dock = include_dock
		update_camera_transform()
		return compute_fit(_ship_min, _ship_max, _viewport_aspect(), projection, _settings, _padding_for(include_dock))
	var bounds_min := _ship_min
	var bounds_max := _ship_max
	var use_dock := include_dock and _has_dock_bounds
	if use_dock:
		bounds_min = _ship_min.min(_dock_min)
		bounds_max = _ship_max.max(_dock_max)
	var metrics: Dictionary = compute_fit(bounds_min, bounds_max, _viewport_aspect(), projection, _settings, _padding_for(use_dock))
	target = metrics.get("center", Vector3.ZERO)
	distance = float(metrics.get("distance", distance))
	ortho_size = float(metrics.get("ortho_size", ortho_size))
	size = ortho_size
	_fit_active = true
	_fit_include_dock = include_dock
	update_camera_transform()
	return metrics

func orbit(delta_x: float, delta_y: float) -> void:
	var sensitivity: float = DryDockBuilderScript.config_float(_settings, "orbit_sensitivity", "dry_dock.camera")
	var max_pitch: float = deg_to_rad(DryDockBuilderScript.config_float(_settings, "max_pitch_deg", "dry_dock.camera"))
	yaw -= delta_x * sensitivity
	pitch = clampf(pitch - delta_y * sensitivity, -max_pitch, max_pitch)
	preset = "custom"
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func pan(delta_x: float, delta_y: float) -> void:
	var pan_sensitivity := DryDockBuilderScript.config_float(_settings, "pan_sensitivity", "dry_dock.camera")
	if projection == Camera3D.PROJECTION_ORTHOGONAL:
		target += (-global_transform.basis.x * delta_x + global_transform.basis.y * delta_y) * ortho_size * pan_sensitivity
	else:
		target += (-global_transform.basis.x * delta_x + global_transform.basis.y * delta_y) * distance * pan_sensitivity
	preset = "custom"
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func roll_by(angle: float) -> void:
	if absf(angle) <= 0.000001:
		return
	roll = wrapf(roll + angle, -PI, PI)
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func get_roll_sensitivity() -> float:
	return maxf(DryDockBuilderScript.config_float(_settings, "roll_sensitivity", "dry_dock.camera"), 0.0001)

func roll_from_drag(delta_pixels: float) -> void:
	roll_by(delta_pixels * get_roll_sensitivity())

func set_roll(angle: float) -> void:
	roll = wrapf(angle, -PI, PI)
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func apply_view_state(state: Dictionary) -> void:
	projection = Camera3D.PROJECTION_ORTHOGONAL if str(state.get("projection", "perspective")) == "orthographic" else Camera3D.PROJECTION_PERSPECTIVE
	var raw_target = state.get("target", Vector3.ZERO)
	target = raw_target if raw_target is Vector3 else Vector3.ZERO
	yaw = float(state.get("yaw", yaw))
	pitch = float(state.get("pitch", pitch))
	roll = float(state.get("roll", 0.0))
	distance = clampf(float(state.get("distance", distance)), _min_distance(), _max_distance())
	ortho_size = clampf(float(state.get("ortho_size", ortho_size)), _min_ortho_size(), _max_ortho_size())
	size = ortho_size
	preset = str(state.get("preset", "custom"))
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func zoom(wheel_amount: float) -> void:
	var zoom_step: float = maxf(DryDockBuilderScript.config_float(_settings, "zoom_step", "dry_dock.camera"), 0.1)
	var factor: float = zoom_step if wheel_amount > 0.0 else 1.0 / zoom_step
	if projection == Camera3D.PROJECTION_ORTHOGONAL:
		ortho_size = clampf(ortho_size * factor, _min_ortho_size(), _max_ortho_size())
		size = ortho_size
	else:
		distance = clampf(distance * factor, _min_distance(), _max_distance())
	preset = "custom"
	_fit_active = false
	update_camera_transform()
	view_changed.emit(preset)

func update_camera_transform() -> void:
	var horizontal: float = cos(pitch) * distance
	var offset := Vector3(sin(yaw) * horizontal, sin(pitch) * distance, cos(yaw) * horizontal)
	var camera_position := target + offset
	var look_direction := target - camera_position
	if look_direction.length_squared() <= 0.000001:
		return
	var direction := look_direction.normalized()
	var up := Vector3.UP
	if absf(direction.dot(Vector3.UP)) > 0.985:
		up = Vector3(0.0, 0.0, -1.0) if sin(pitch) >= 0.0 else Vector3(0.0, 0.0, 1.0)
	var look_basis := Basis.looking_at(direction, up)
	if absf(roll) > 0.000001:
		look_basis = Basis(direction, roll) * look_basis
	transform = Transform3D(look_basis, camera_position)
	size = ortho_size

func get_view_state() -> Dictionary:
	return {
		"preset": preset,
		"projection": "orthographic" if projection == Camera3D.PROJECTION_ORTHOGONAL else "perspective",
		"target": target,
		"yaw": yaw,
		"pitch": pitch,
		"roll": roll,
		"distance": distance,
		"ortho_size": ortho_size
	}

static func compute_fit(bounds_min: Vector3, bounds_max: Vector3, aspect: float, projection_mode: int, settings: Dictionary = {}, padding_override: float = -1.0) -> Dictionary:
	var extents := bounds_max - bounds_min
	var center := (bounds_min + bounds_max) * 0.5
	var radius: float = maxf(extents.length() * 0.5, 0.1)
	var aspect_safe: float = maxf(aspect, 0.1)
	var padding: float = padding_override if padding_override > 0.0 else DryDockBuilderScript.config_float(settings, "fit_padding", "dry_dock.camera")
	var fov_deg: float = maxf(DryDockBuilderScript.config_float(settings, "fov", "dry_dock.camera"), 5.0)
	var vertical_half_fov: float = deg_to_rad(fov_deg * 0.5)
	var horizontal_half_fov: float = atan(tan(vertical_half_fov) * aspect_safe)
	var limiting_half_fov: float = minf(vertical_half_fov, horizontal_half_fov)
	var min_distance: float = maxf(DryDockBuilderScript.config_float(settings, "min_distance", "dry_dock.camera"), 0.1)
	var max_distance: float = maxf(DryDockBuilderScript.config_float(settings, "max_distance", "dry_dock.camera"), min_distance)
	var min_ortho: float = maxf(DryDockBuilderScript.config_float(settings, "min_ortho_size", "dry_dock.camera"), 0.1)
	var max_ortho: float = maxf(DryDockBuilderScript.config_float(settings, "max_ortho_size", "dry_dock.camera"), min_ortho)
	var distance: float = clampf(radius / maxf(sin(limiting_half_fov), 0.01) * padding, min_distance, max_distance)
	var ortho_size: float = clampf(radius * 2.0 * padding * maxf(1.0, 1.0 / aspect_safe), min_ortho, max_ortho)
	return {
		"center": center,
		"radius": radius,
		"distance": distance,
		"ortho_size": ortho_size,
		"limiting_half_fov": limiting_half_fov,
		"padding": padding,
		"projection_mode": projection_mode
	}

func _on_viewport_size_changed() -> void:
	if _fit_active and _has_bounds:
		fit_to_bounds(_fit_include_dock)

func _viewport_aspect() -> float:
	if is_inside_tree() and get_viewport() != null:
		var viewport_size := get_viewport().get_visible_rect().size
		if viewport_size.x > 0.0 and viewport_size.y > 0.0:
			return viewport_size.x / viewport_size.y
	return maxf(DryDockBuilderScript.config_float(_settings, "fallback_aspect", "dry_dock.camera"), 0.1)

func _padding_for(include_dock: bool) -> float:
	if include_dock:
		return DryDockBuilderScript.config_float(_settings, "dock_fit_padding", "dry_dock.camera")
	return DryDockBuilderScript.config_float(_settings, "fit_padding", "dry_dock.camera")

func _min_distance() -> float:
	return maxf(DryDockBuilderScript.config_float(_settings, "min_distance", "dry_dock.camera"), 0.1)

func _max_distance() -> float:
	return maxf(DryDockBuilderScript.config_float(_settings, "max_distance", "dry_dock.camera"), _min_distance())

func _min_ortho_size() -> float:
	return maxf(DryDockBuilderScript.config_float(_settings, "min_ortho_size", "dry_dock.camera"), 0.1)

func _max_ortho_size() -> float:
	return maxf(DryDockBuilderScript.config_float(_settings, "max_ortho_size", "dry_dock.camera"), _min_ortho_size())
