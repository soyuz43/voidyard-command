class_name FloatingPanel
extends Control

signal state_changed(state: Dictionary)
signal reset_requested

const HANDLE_THICKNESS := 8.0

var _frame: PanelContainer
var _layout: VBoxContainer
var _header: PanelContainer
var _title_label: Label
var _reset_button: Button
var _collapse_button: Button
var _body_scroll: ScrollContainer
var _body_margin: MarginContainer
var _content: VBoxContainer
var _handles: Dictionary = {}

var _title: String = "PANEL"
var _default_size: Vector2 = Vector2(360.0, 240.0)
var _minimum_panel_size: Vector2 = Vector2(280.0, 160.0)
var _viewport_margin: float = 16.0
var _bottom_reserved: float = 84.0

var _expanded_size: Vector2 = Vector2(360.0, 240.0)
var _collapsed: bool = false
var _panel_visible: bool = true
var _anchored_default: bool = true
var _built: bool = false
var _viewport_connected: bool = false
var _suppress_state_signal: bool = false

var _drag_active: bool = false
var _resize_direction: String = ""
var _press_position: Vector2 = Vector2.ZERO
var _press_rect: Rect2
var _gesture_changed: bool = false

func _ready() -> void:
	_ensure_built()
	_connect_viewport()
	_apply_rect(_default_rect_for_size(_expanded_size))

func configure(title: String, default_size: Vector2, minimum_size: Vector2, bottom_reserved: float = 84.0, margin: float = 16.0) -> void:
	_ensure_built()
	_title = title
	_default_size = Vector2(maxf(default_size.x, 1.0), maxf(default_size.y, 1.0))
	_minimum_panel_size = Vector2(
		minf(maxf(minimum_size.x, 1.0), _default_size.x),
		minf(maxf(minimum_size.y, 1.0), _default_size.y)
	)
	_bottom_reserved = maxf(bottom_reserved, 0.0)
	_viewport_margin = maxf(margin, 0.0)
	_expanded_size = _clamp_size(_default_size)
	_title_label.text = _title
	_apply_rect(_default_rect_for_size(_expanded_size))

func content_container() -> VBoxContainer:
	_ensure_built()
	return _content

func get_default_rect() -> Rect2:
	return _default_rect_for_size(_default_size)

func get_minimum_panel_size() -> Vector2:
	return _minimum_panel_size

func is_collapsed() -> bool:
	return _collapsed

func is_panel_visible() -> bool:
	return _panel_visible and visible

func is_fully_visible() -> bool:
	var available := _available_size()
	var rect := Rect2(position, size)
	return rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= available.x + 0.5 and rect.end.y <= available.y + 0.5

func get_state() -> Dictionary:
	return {
		"position": [position.x, position.y],
		"size": [_expanded_size.x, _expanded_size.y],
		"collapsed": _collapsed,
		"visible": _panel_visible,
		"anchored": _anchored_default
	}

func apply_state(state: Dictionary) -> void:
	_ensure_built()
	_suppress_state_signal = true
	if state.is_empty():
		_reset_internal(false)
	else:
		var next_size: Vector2 = _default_size
		var raw_size = state.get("size", null)
		if raw_size is Array and (raw_size as Array).size() == 2:
			next_size = Vector2(float(raw_size[0]), float(raw_size[1]))
		var clamped_size := _clamp_size(next_size)
		if clamped_size.x < _minimum_panel_size.x or clamped_size.y < _minimum_panel_size.y:
			var available := _available_size()
			clamped_size = Vector2(
				maxf(clamped_size.x, minf(_minimum_panel_size.x, available.x)),
				maxf(clamped_size.y, minf(_minimum_panel_size.y, available.y))
			)
		_expanded_size = clamped_size
		_collapsed = bool(state.get("collapsed", false))
		_panel_visible = bool(state.get("visible", true))
		_anchored_default = bool(state.get("anchored", false))
		var rect := Rect2()
		var raw_position = state.get("position", null)
		if raw_position is Array and (raw_position as Array).size() == 2:
			rect = Rect2(Vector2(float(raw_position[0]), float(raw_position[1])), _current_drag_size())
		if _anchored_default:
			rect = _default_rect_for_size(_expanded_size)
		elif rect.size == Vector2.ZERO:
			rect = _default_rect_for_size(_expanded_size)
		_apply_collapsed_visuals()
		_apply_rect(_clamp_rect(rect, _current_drag_size()), true)
	_suppress_state_signal = false
	_emit_state_changed()

func move_panel_to(new_position: Vector2) -> void:
	_ensure_built()
	_anchored_default = false
	var target_size := _current_drag_size()
	_apply_rect(_clamp_rect(Rect2(new_position, target_size), target_size), true)
	_emit_state_changed()

func resize_panel_to(new_size: Vector2) -> void:
	_ensure_built()
	_anchored_default = false
	var clamped := _clamp_size(new_size)
	var available := _available_size()
	var min_size := Vector2(
		minf(_minimum_panel_size.x, available.x),
		minf(_minimum_panel_size.y, available.y)
	)
	_expanded_size = Vector2(maxf(clamped.x, min_size.x), maxf(clamped.y, min_size.y))
	if _collapsed:
		_apply_collapsed_visuals()
	else:
		var current := Rect2(position, _expanded_size)
		_apply_rect(_clamp_rect(current, _expanded_size), true)
	_emit_state_changed()

func set_collapsed(value: bool) -> void:
	_ensure_built()
	if _collapsed == value:
		return
	_collapsed = value
	_apply_collapsed_visuals()
	var target_size := _current_drag_size()
	_apply_rect(_clamp_rect(Rect2(position, target_size), target_size), false)
	_emit_state_changed()

func toggle_collapsed() -> void:
	set_collapsed(not _collapsed)

func set_panel_visible(value: bool) -> void:
	_ensure_built()
	if _panel_visible == value and visible == value:
		return
	_panel_visible = value
	visible = value
	_emit_state_changed()

func toggle_visibility() -> void:
	set_panel_visible(not _panel_visible)

func reset_to_default() -> void:
	_ensure_built()
	_suppress_state_signal = true
	_reset_internal(false)
	_suppress_state_signal = false
	_emit_state_changed()
	reset_requested.emit()

func _reset_internal(emit: bool) -> void:
	_collapsed = false
	_anchored_default = true
	_panel_visible = true
	visible = true
	_expanded_size = _clamp_size(_default_size)
	_apply_collapsed_visuals()
	_apply_rect(_default_rect_for_size(_expanded_size), true)
	if emit:
		_emit_state_changed()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	_frame = PanelContainer.new()
	_frame.name = "Frame"
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)
	_layout = VBoxContainer.new()
	_layout.add_theme_constant_override("separation", 0)
	_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.add_child(_layout)

	_header = PanelContainer.new()
	_header.name = "Header"
	_header.mouse_filter = Control.MOUSE_FILTER_STOP
	_header.add_theme_stylebox_override("panel", UiKit.make_box(UiKit.COL_PANEL_ALT, UiKit.COL_BORDER, 1, 6, 8, 5))
	_header.gui_input.connect(_on_header_gui_input)
	_layout.add_child(_header)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	_header.add_child(header_row)
	_title_label = Label.new()
	_title_label.text = _title
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.add_theme_font_size_override("font_size", 12)
	_title_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	header_row.add_child(_title_label)
	_reset_button = Button.new()
	_reset_button.text = "RESET"
	_reset_button.tooltip_text = "Reset command card position, size, and collapsed state."
	_reset_button.add_theme_font_size_override("font_size", 10)
	_reset_button.custom_minimum_size = Vector2(54.0, 24.0)
	_reset_button.pressed.connect(reset_to_default)
	header_row.add_child(_reset_button)
	_collapse_button = Button.new()
	_collapse_button.text = "-"
	_collapse_button.tooltip_text = "Collapse or expand this panel."
	_collapse_button.add_theme_font_size_override("font_size", 12)
	_collapse_button.custom_minimum_size = Vector2(28.0, 24.0)
	_collapse_button.pressed.connect(toggle_collapsed)
	header_row.add_child(_collapse_button)

	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "BodyScroll"
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_body_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_layout.add_child(_body_scroll)
	_body_margin = MarginContainer.new()
	_body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_margin.add_theme_constant_override("margin_left", 2)
	_body_margin.add_theme_constant_override("margin_right", 2)
	_body_margin.add_theme_constant_override("margin_top", 8)
	_body_margin.add_theme_constant_override("margin_bottom", 2)
	_body_scroll.add_child(_body_margin)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 7)
	_body_margin.add_child(_content)
	_build_resize_handles()

func _build_resize_handles() -> void:
	var specs := {
		"n": [0.0, 0.0, 1.0, 0.0, Vector2(HANDLE_THICKNESS, 0.0), Vector2(-HANDLE_THICKNESS, HANDLE_THICKNESS), Control.CURSOR_VSIZE],
		"s": [0.0, 1.0, 1.0, 1.0, Vector2(HANDLE_THICKNESS, -HANDLE_THICKNESS), Vector2(-HANDLE_THICKNESS, 0.0), Control.CURSOR_VSIZE],
		"w": [0.0, 0.0, 0.0, 1.0, Vector2(0.0, HANDLE_THICKNESS), Vector2(HANDLE_THICKNESS, -HANDLE_THICKNESS), Control.CURSOR_HSIZE],
		"e": [1.0, 0.0, 1.0, 1.0, Vector2(-HANDLE_THICKNESS, HANDLE_THICKNESS), Vector2(0.0, -HANDLE_THICKNESS), Control.CURSOR_HSIZE],
		"nw": [0.0, 0.0, 0.0, 0.0, Vector2.ZERO, Vector2(12.0, 12.0), Control.CURSOR_FDIAGSIZE],
		"ne": [1.0, 0.0, 1.0, 0.0, Vector2(-12.0, 0.0), Vector2(0.0, 12.0), Control.CURSOR_FDIAGSIZE],
		"sw": [0.0, 1.0, 0.0, 1.0, Vector2(0.0, -12.0), Vector2(12.0, 0.0), Control.CURSOR_FDIAGSIZE],
		"se": [1.0, 1.0, 1.0, 1.0, Vector2(-12.0, -12.0), Vector2.ZERO, Control.CURSOR_BDIAGSIZE]
	}
	for raw_key in ["n", "s", "w", "e", "nw", "ne", "sw", "se"]:
		var key := str(raw_key)
		var spec: Array = specs[key]
		var handle := ColorRect.new()
		handle.name = "Handle_%s" % key
		var handle_color := UiKit.with_alpha(UiKit.COL_ACCENT, 0.36) if key == "se" else UiKit.with_alpha(UiKit.COL_BORDER_BRIGHT, 0.0)
		handle.color = handle_color
		handle.mouse_filter = Control.MOUSE_FILTER_STOP
		handle.mouse_default_cursor_shape = int(spec[6])
		handle.tooltip_text = "Drag to resize"
		handle.anchor_left = float(spec[0])
		handle.anchor_top = float(spec[1])
		handle.anchor_right = float(spec[2])
		handle.anchor_bottom = float(spec[3])
		handle.offset_left = (spec[4] as Vector2).x
		handle.offset_top = (spec[4] as Vector2).y
		handle.offset_right = (spec[5] as Vector2).x
		handle.offset_bottom = (spec[5] as Vector2).y
		handle.gui_input.connect(_on_handle_gui_input.bind(key))
		add_child(handle)
		_handles[key] = handle

func _connect_viewport() -> void:
	if _viewport_connected or not is_inside_tree() or get_viewport() == null:
		return
	_viewport_connected = true
	get_viewport().size_changed.connect(_on_viewport_size_changed)

func _on_viewport_size_changed() -> void:
	_ensure_built()
	if _anchored_default:
		_apply_rect(_default_rect_for_size(_expanded_size), true)
	else:
		var target_size := _current_drag_size()
		_apply_rect(_clamp_rect(Rect2(position, target_size), target_size), true)

func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT:
			if mouse_button.pressed and not mouse_button.double_click:
				_begin_drag(mouse_button.global_position)
				_header.accept_event()
			elif not mouse_button.pressed and _drag_active:
				_drag_active = false
				_finish_gesture()
				_header.accept_event()

func _on_handle_gui_input(event: InputEvent, direction: String) -> void:
	if _collapsed or not (event is InputEventMouseButton):
		return
	var mouse_button := event as InputEventMouseButton
	if mouse_button.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse_button.pressed:
		_resize_direction = direction
		_press_position = mouse_button.global_position
		_press_rect = Rect2(position, size)
		_gesture_changed = false
		var handle: Control = _handles.get(direction, null)
		if handle != null:
			handle.accept_event()
		get_viewport().set_input_as_handled()
	elif not mouse_button.pressed and not _resize_direction.is_empty():
		_finish_gesture()
		get_viewport().set_input_as_handled()

func _begin_drag(start_position: Vector2) -> void:
	_drag_active = true
	_press_position = start_position
	_press_rect = Rect2(position, _current_drag_size())
	_gesture_changed = false

func _input(event: InputEvent) -> void:
	if not _built or not (_drag_active or not _resize_direction.is_empty()):
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var delta := motion.global_position - _press_position
		if _drag_active:
			_anchored_default = false
			var next_rect := Rect2(_press_rect.position + delta, _press_rect.size)
			_apply_rect(_clamp_rect(next_rect, _press_rect.size), true)
			_gesture_changed = true
			get_viewport().set_input_as_handled()
		elif not _resize_direction.is_empty():
			_anchored_default = false
			var next_rect := _resize_rect_from_delta(_press_rect, delta, _resize_direction)
			_apply_rect(next_rect, true)
			_gesture_changed = true
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and not mouse_button.pressed:
			_finish_gesture()
			get_viewport().set_input_as_handled()

func _finish_gesture() -> void:
	var changed := _gesture_changed
	_drag_active = false
	_resize_direction = ""
	_gesture_changed = false
	if changed:
		if not _collapsed:
			_expanded_size = _clamp_size(size)
		_emit_state_changed()

func _resize_rect_from_delta(start_rect: Rect2, delta: Vector2, direction: String) -> Rect2:
	var available := _available_size()
	var min_size := Vector2(
		minf(_minimum_panel_size.x, available.x),
		minf(_minimum_panel_size.y, available.y)
	)
	var new_x := start_rect.position.x
	var new_y := start_rect.position.y
	var new_w := start_rect.size.x
	var new_h := start_rect.size.y
	if direction.contains("e"):
		new_w = maxf(min_size.x, start_rect.size.x + delta.x)
	if direction.contains("s"):
		new_h = maxf(min_size.y, start_rect.size.y + delta.y)
	if direction.contains("w"):
		var max_left_width := start_rect.position.x + start_rect.size.x
		new_w = clampf(start_rect.size.x - delta.x, minf(min_size.x, max_left_width), maxf(max_left_width, min_size.x))
		new_x = start_rect.position.x + start_rect.size.x - new_w
	if direction.contains("n"):
		var max_top_height := start_rect.position.y + start_rect.size.y
		new_h = clampf(start_rect.size.y - delta.y, minf(min_size.y, max_top_height), maxf(max_top_height, min_size.y))
		new_y = start_rect.position.y + start_rect.size.y - new_h
	var rect := Rect2(new_x, new_y, new_w, new_h)
	return _clamp_rect(rect, rect.size)

func _apply_collapsed_visuals() -> void:
	_body_scroll.visible = not _collapsed
	_collapse_button.text = "+" if _collapsed else "-"
	_collapse_button.tooltip_text = "Expand this panel." if _collapsed else "Collapse this panel."
	for handle in _handles.values():
		(handle as Control).visible = not _collapsed

func _default_rect_for_size(target_size: Vector2) -> Rect2:
	var available := _available_size()
	var clamped := _clamp_size(target_size)
	var even_size := Vector2(clamped.x, clamped.y)
	if _collapsed:
		even_size.y = _collapsed_height()
	var x: float = maxf(available.x - _viewport_margin - even_size.x, 0.0)
	var y: float = maxf(available.y - _bottom_reserved - even_size.y, 0.0)
	return _clamp_rect(Rect2(x, y, even_size.x, even_size.y), even_size)

func _clamp_size(target_size: Vector2) -> Vector2:
	var available := _available_size()
	var width := minf(maxf(target_size.x, 1.0), maxf(available.x, 1.0))
	var height := minf(maxf(target_size.y, 1.0), maxf(available.y, 1.0))
	return Vector2(width, height)

func _clamp_rect(rect: Rect2, target_size: Vector2) -> Rect2:
	var available := _available_size()
	var width := minf(maxf(target_size.x, 1.0), maxf(available.x, 1.0))
	var height := minf(maxf(target_size.y, 1.0), maxf(available.y, 1.0))
	var x: float = clampf(rect.position.x, 0.0, maxf(available.x - width, 0.0))
	var y: float = clampf(rect.position.y, 0.0, maxf(available.y - height, 0.0))
	return Rect2(x, y, width, height)

func _apply_rect(rect: Rect2, update_expanded_size: bool = false) -> void:
	if not _built:
		return
	position = rect.position
	size = rect.size
	visible = _panel_visible
	if update_expanded_size and not _collapsed:
		_expanded_size = Vector2(rect.size.x, rect.size.y)

func _current_drag_size() -> Vector2:
	if _collapsed:
		return Vector2(_expanded_size.x, _collapsed_height())
	return _expanded_size

func _collapsed_height() -> float:
	_ensure_built()
	var style: StyleBox = _frame.get_theme_stylebox("panel")
	var style_height: float = style.get_minimum_size().y if style != null else 0.0
	var header_height: float = maxf(_header.get_combined_minimum_size().y, 24.0)
	return maxf(header_height + style_height, 1.0)

func _available_size() -> Vector2:
	var parent_control := get_parent() as Control
	if parent_control != null and parent_control.size.x > 0.0 and parent_control.size.y > 0.0:
		return parent_control.size
	if is_inside_tree() and get_viewport() != null:
		var viewport_rect := get_viewport().get_visible_rect().size
		if viewport_rect.x > 0.0 and viewport_rect.y > 0.0:
			return viewport_rect
	return Vector2(1280.0, 720.0)

func _emit_state_changed() -> void:
	if _suppress_state_signal:
		return
	state_changed.emit(get_state())
