class_name ViewTriad
extends Control

## Corner view triad drawn with primitive 2D projections from the live camera
## basis. Clicking a face chip selects TOP/SIDE/FRONT, dragging the ring rolls
## the camera, and double-clicking resets to HERO with zero roll. No second 3D
## viewport; colors resolve through palette tokens and geometry from dry_dock.json.

signal face_requested(face: String)
signal roll_drag_requested(delta_radians: float)
signal hero_requested

const DEFAULT_CONFIG := {
	"size": 138.0,
	"margin": 12.0,
	"ring_outer_ratio": 0.43,
	"ring_inner_ratio": 0.33,
	"face_distance_ratio": 0.27,
	"face_width": 38.0,
	"face_height": 20.0,
	"roll_sensitivity": 1.0,
	"double_click_seconds": 0.34,
	"axis_length_ratio": 0.24,
	"axis_width": 2.0,
	"face_centers": {"top": [0.0, -1.0], "side": [0.0, 1.0], "front": [1.0, 0.0]},
	"colors": {
		"panel": "palette:ui.panel",
		"border": "palette:ui.border",
		"ring": "palette:ui.border.bright",
		"ring_active": "palette:ui.accent",
		"face_bg": "palette:ui.panel.alt",
		"face_bg_hover": "palette:ui.panel.hover",
		"face_border": "palette:ui.border",
		"face_active": "palette:ui.accent",
		"label": "palette:ui.text",
		"axis_x": "palette:ui.accent",
		"axis_y": "palette:ui.good",
		"axis_z": "palette:ui.text"
	}
}

var _camera: Camera3D = null
var _config: Dictionary = {}
var _face_rects: Dictionary = {}
var _face_centers_2d: Dictionary = {}
var _axis_vectors: Dictionary = {}
var _ring_center: Vector2 = Vector2.ZERO
var _ring_outer: float = 0.0
var _ring_inner: float = 0.0
var _drag_ring: bool = false
var _last_drag_angle: float = 0.0
var _last_click_msec: int = 0
var _last_click_position: Vector2 = Vector2.ZERO
var _hover_face: String = ""
var _active_face: String = ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_apply_layout()
	resized.connect(queue_redraw)

func configure(config: Dictionary) -> void:
	_config = DEFAULT_CONFIG.duplicate(true)
	for raw_key in config.keys():
		if raw_key == "colors" and config.get("colors", {}) is Dictionary:
			var merged: Dictionary = (_config.get("colors", {}) as Dictionary).duplicate(true)
			for raw_color_key in (config.get("colors", {}) as Dictionary).keys():
				merged[str(raw_color_key)] = (config.get("colors", {}) as Dictionary)[raw_color_key]
			_config["colors"] = merged
		else:
			_config[raw_key] = config[raw_key]
	_apply_layout()
	queue_redraw()

func set_camera(camera: Camera3D) -> void:
	if _camera != null and is_instance_valid(_camera) and _camera.view_changed.is_connected(_on_camera_view_changed):
		_camera.view_changed.disconnect(_on_camera_view_changed)
	_camera = camera
	if _camera != null and not _camera.view_changed.is_connected(_on_camera_view_changed):
		_camera.view_changed.connect(_on_camera_view_changed)
	queue_redraw()

func set_active_face(face: String) -> void:
	_active_face = str(face).to_lower()
	queue_redraw()

func _on_camera_view_changed(_preset: String) -> void:
	queue_redraw()

func _cfg_float(key: String, fallback: float) -> float:
	return float(_config.get(key, fallback))

func _cfg_color(key: String, fallback_token: String) -> Color:
	var colors: Dictionary = _config.get("colors", {}) if _config.get("colors", {}) is Dictionary else {}
	var token := str(colors.get(key, fallback_token))
	if token.begins_with("palette:"):
		return PaletteData.color(token.trim_prefix("palette:"))
	return PaletteData.color(fallback_token.trim_prefix("palette:"), PaletteData.color(fallback_token).a)

func _apply_layout() -> void:
	var size_value := _cfg_float("size", 138.0)
	var margin := _cfg_float("margin", 12.0)
	custom_minimum_size = Vector2(size_value, size_value)
	size = custom_minimum_size
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -size_value - margin
	offset_right = -margin
	offset_top = margin
	offset_bottom = margin + size_value

func _update_projection() -> void:
	var widget_size := size if size.x > 0.0 and size.y > 0.0 else custom_minimum_size
	_ring_center = Vector2(widget_size.x * 0.5, widget_size.y * 0.43)
	_ring_outer = maxf(widget_size.x * _cfg_float("ring_outer_ratio", 0.43), 12.0)
	_ring_inner = clampf(widget_size.x * _cfg_float("ring_inner_ratio", 0.33), 6.0, _ring_outer - 4.0)
	_axis_vectors.clear()
	_face_centers_2d.clear()
	_face_rects.clear()
	var inverse_basis := Basis.IDENTITY
	if _camera != null and is_instance_valid(_camera):
		inverse_basis = _camera.global_transform.basis.orthonormalized().inverse()
	var axes := {
		"x": Vector3(1.0, 0.0, 0.0),
		"y": Vector3(0.0, 1.0, 0.0),
		"z": Vector3(0.0, 0.0, 1.0)
	}
	for axis_name in axes.keys():
		var view_vector: Vector3 = inverse_basis * (axes[axis_name] as Vector3)
		var screen_vector := Vector2(view_vector.x, -view_vector.y)
		if screen_vector.length() > 0.0001:
			screen_vector = screen_vector.normalized()
		_axis_vectors[axis_name] = {
			"screen": screen_vector,
			"screen_raw": Vector2(view_vector.x, -view_vector.y),
			"depth": view_vector.z
		}
	var face_axis := {"top": "y", "side": "z", "front": "x"}
	var config_centers: Dictionary = _config.get("face_centers", {}) if _config.get("face_centers", {}) is Dictionary else {}
	var distance := widget_size.x * _cfg_float("face_distance_ratio", 0.27)
	var face_w := _cfg_float("face_width", 38.0)
	var face_h := _cfg_float("face_height", 20.0)
	for raw_face in ["top", "side", "front"]:
		var face: String = str(raw_face)
		var axis_name: String = str(face_axis.get(face, "x"))
		var axis_info: Dictionary = _axis_vectors.get(axis_name, {"screen": Vector2.ZERO, "screen_raw": Vector2.ZERO, "depth": 0.0})
		var dir: Vector2 = axis_info.get("screen", Vector2.ZERO)
		if (axis_info.get("screen_raw", Vector2.ZERO) as Vector2).length() < 0.25:
			# Face normal points nearly along the view axis: place the chip with the
			# data-driven fallback direction so it stays clickable.
			var raw_fallback: Variant = config_centers.get(face, null)
			if raw_fallback is Array and (raw_fallback as Array).size() >= 2:
				dir = Vector2(float(raw_fallback[0]), float(raw_fallback[1]))
			else:
				dir = Vector2(0.0, -1.0)
		if dir.length() > 0.0001:
			dir = dir.normalized()
		var center: Vector2 = _ring_center + dir * distance
		var rect: Rect2 = Rect2(center - Vector2(face_w, face_h) * 0.5, Vector2(face_w, face_h))
		_face_centers_2d[face] = center
		_face_rects[face] = rect

func _draw() -> void:
	_update_projection()
	var widget_size := size if size.x > 0.0 and size.y > 0.0 else custom_minimum_size
	var font: Font = UiKit.make_theme().get_font("font", "Label")
	var panel_color: Color = PaletteData.with_alpha(_cfg_color("panel", "palette:ui.panel"), 0.82)
	var border_color: Color = _cfg_color("border", "palette:ui.border")
	draw_rect(Rect2(Vector2.ZERO, widget_size), panel_color, true)
	draw_rect(Rect2(Vector2.ZERO, widget_size), border_color, false, 1.0)
	# Ring (roll handle).
	var ring_color: Color = _cfg_color("ring_active" if _drag_ring else "ring", "palette:ui.border.bright")
	draw_arc(_ring_center, _ring_outer, 0.0, TAU, 48, ring_color, 2.0, true)
	draw_arc(_ring_center, _ring_inner, 0.0, TAU, 48, PaletteData.with_alpha(border_color, 0.7), 1.0, true)
	# Live camera-projected world axes.
	var axis_len: float = widget_size.x * _cfg_float("axis_length_ratio", 0.24)
	var axis_width: float = _cfg_float("axis_width", 2.0)
	var axis_colors: Dictionary = {
		"x": _cfg_color("axis_x", "palette:ui.accent"),
		"y": _cfg_color("axis_y", "palette:ui.good"),
		"z": _cfg_color("axis_z", "palette:ui.text")
	}
	var axis_draw_order: Array = ["x", "y", "z"]
	axis_draw_order.sort_custom(func(a, b):
		return float((_axis_vectors.get(a, {}) as Dictionary).get("depth", 0.0)) < float((_axis_vectors.get(b, {}) as Dictionary).get("depth", 0.0))
	)
	for raw_axis_name in axis_draw_order:
		var axis_name: String = str(raw_axis_name)
		var info: Dictionary = _axis_vectors.get(axis_name, {})
		var dir: Vector2 = info.get("screen", Vector2.ZERO)
		if dir.length() <= 0.0001:
			continue
		var end: Vector2 = _ring_center + dir * axis_len
		draw_line(_ring_center, end, axis_colors[axis_name], axis_width, true)
		draw_circle(end, maxf(axis_width * 0.9, 1.5), axis_colors[axis_name])
	# Face chips.
	for raw_face in ["top", "side", "front"]:
		var face: String = str(raw_face)
		if not _face_rects.has(face):
			continue
		var rect: Rect2 = _face_rects[face]
		var active: bool = _active_face == face
		var hovered: bool = _hover_face == face
		var bg: Color = _cfg_color("face_bg_hover" if hovered or active else "face_bg", "palette:ui.panel.alt")
		var chip_border: Color = _cfg_color("face_active" if active else "face_border", "palette:ui.accent")
		draw_rect(rect, bg, true)
		draw_rect(rect, chip_border, false, 1.0)
		var label: String = face.to_upper()
		var font_size: int = 10
		var text_size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var text_pos: Vector2 = Vector2(
			rect.position.x + (rect.size.x - text_size.x) * 0.5,
			rect.position.y + (rect.size.y + text_size.y * 0.65) * 0.5
		)
		draw_string(font, text_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, _cfg_color("label", "palette:ui.text"))

func _face_at(local_position: Vector2) -> String:
	for raw_face in ["top", "side", "front"]:
		var face: String = str(raw_face)
		var raw_rect: Variant = _face_rects.get(face, null)
		if raw_rect is Rect2 and (raw_rect as Rect2).grow(2.0).has_point(local_position):
			return face
	return ""

func _ring_hit(local_position: Vector2) -> bool:
	var distance := local_position.distance_to(_ring_center)
	return distance >= _ring_inner - 2.0 and distance <= _ring_outer + 2.0

func _angle_at(local_position: Vector2) -> float:
	return (local_position - _ring_center).angle()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		if _drag_ring:
			var current_angle := _angle_at(motion.position)
			var delta := wrapf(current_angle - _last_drag_angle, -PI, PI)
			_last_drag_angle = current_angle
			var sensitivity := _cfg_float("roll_sensitivity", 1.0)
			if absf(delta) > 0.00001:
				roll_drag_requested.emit(delta * sensitivity)
			accept_event()
			return
		var face := _face_at(motion.position)
		if face != _hover_face:
			_hover_face = face
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if not button.pressed:
			if _drag_ring:
				_drag_ring = false
				queue_redraw()
			accept_event()
			return
		_update_projection()
		var now := Time.get_ticks_msec()
		var double_click_seconds := _cfg_float("double_click_seconds", 0.34)
		var is_double := button.double_click or (
			now - _last_click_msec <= int(double_click_seconds * 1000.0)
			and button.position.distance_to(_last_click_position) <= 8.0
		)
		_last_click_msec = now
		_last_click_position = button.position
		if is_double:
			_drag_ring = false
			hero_requested.emit()
			accept_event()
			return
		var face := _face_at(button.position)
		if not face.is_empty():
			_drag_ring = false
			face_requested.emit(face)
			accept_event()
			return
		if _ring_hit(button.position):
			_drag_ring = true
			_last_drag_angle = _angle_at(button.position)
			queue_redraw()
			accept_event()
			return
		accept_event()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		accept_event()

func get_face_rects() -> Dictionary:
	_update_projection()
	return _face_rects.duplicate(true)

func get_face_center(face: String) -> Vector2:
	_update_projection()
	return _face_centers_2d.get(str(face).to_lower(), Vector2.ZERO)

func get_ring_geometry() -> Dictionary:
	_update_projection()
	return {"center": _ring_center, "outer_radius": _ring_outer, "inner_radius": _ring_inner}

func get_axis_vectors() -> Dictionary:
	_update_projection()
	return _axis_vectors.duplicate(true)

func simulate_face_click(face: String) -> bool:
	var normalized := str(face).to_lower()
	if not _face_rects.has(normalized):
		return false
	var rect: Rect2 = _face_rects[normalized]
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = rect.get_center()
	_gui_input(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = rect.get_center()
	_gui_input(release)
	return true

func simulate_roll_drag(angle_radians: float) -> void:
	if absf(angle_radians) <= 0.000001:
		return
	roll_drag_requested.emit(angle_radians * _cfg_float("roll_sensitivity", 1.0))

func simulate_hero_double_click() -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.double_click = true
	press.position = size * 0.5
	_gui_input(press)
