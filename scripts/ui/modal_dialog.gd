class_name ModalDialog
extends Control

signal option_selected(option_id: String)
signal text_submitted(text: String)

var _overlay: ColorRect
var _panel: PanelContainer
var _title_label: Label
var _message_label: Label
var _line_edit: LineEdit
var _text_edit: TextEdit
var _button_row: HBoxContainer
var _callback: Callable = Callable()
var _cancel_callback: Callable = Callable()
var _options_mode: bool = false
var _text_mode: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	visible = false

func _ensure_ui() -> void:
	if _overlay != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_overlay = ColorRect.new()
	_overlay.color = UiKit.token("ui.overlay")
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(540, 0)
	center.add_child(_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	vbox.add_child(_title_label)
	_message_label = Label.new()
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message_label.add_theme_color_override("font_color", UiKit.COL_TEXT)
	vbox.add_child(_message_label)
	_line_edit = LineEdit.new()
	_line_edit.max_length = 80
	_line_edit.text_submitted.connect(_on_line_submitted)
	vbox.add_child(_line_edit)
	_text_edit = TextEdit.new()
	_text_edit.custom_minimum_size = Vector2(0, 150)
	_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	vbox.add_child(_text_edit)
	_button_row = HBoxContainer.new()
	_button_row.alignment = BoxContainer.ALIGNMENT_END
	_button_row.add_theme_constant_override("separation", 10)
	vbox.add_child(_button_row)

func is_open() -> bool:
	return visible

func open_options(title: String, message: String, options: Array[Dictionary], callback: Callable) -> void:
	_ensure_ui()
	_title_label.text = title
	_message_label.text = message
	_options_mode = true
	_text_mode = false
	_line_edit.visible = false
	_text_edit.visible = false
	_callback = callback
	_cancel_callback = Callable()
	_clear_buttons()
	var has_cancel := false
	for option in options:
		var option_id := str(option.get("id", ""))
		if option_id == "cancel":
			has_cancel = true
		var button := Button.new()
		button.text = str(option.get("label", option_id.to_upper()))
		button.custom_minimum_size = Vector2(110, 38)
		if bool(option.get("primary", false)):
			_style_primary(button)
		if bool(option.get("destructive", false)):
			_style_destructive(button)
		button.pressed.connect(_on_option_pressed.bind(option_id))
		_button_row.add_child(button)
	if not has_cancel:
		var cancel_button := Button.new()
		cancel_button.text = "CANCEL"
		cancel_button.custom_minimum_size = Vector2(110, 38)
		cancel_button.pressed.connect(_on_option_pressed.bind("cancel"))
		_button_row.add_child(cancel_button)
	visible = true
	grab_focus.call_deferred()

func open_confirm(title: String, message: String, confirm_text: String, callback: Callable, cancel_text: String = "CANCEL", destructive: bool = false) -> void:
	var options: Array[Dictionary] = [
		{"id": "cancel", "label": cancel_text},
		{"id": "confirm", "label": confirm_text, "primary": not destructive, "destructive": destructive}
	]
	open_options(title, message, options, callback)

func open_text(title: String, message: String, initial_text: String, multiline: bool, confirm_text: String, on_submit: Callable, on_cancel: Callable = Callable()) -> void:
	_ensure_ui()
	_title_label.text = title
	_message_label.text = message
	_options_mode = false
	_text_mode = true
	_callback = on_submit
	_cancel_callback = on_cancel
	_line_edit.visible = not multiline
	_text_edit.visible = multiline
	if multiline:
		_text_edit.text = initial_text
	else:
		_line_edit.text = initial_text
	_clear_buttons()
	var cancel_button := Button.new()
	cancel_button.text = "CANCEL"
	cancel_button.custom_minimum_size = Vector2(100, 38)
	cancel_button.pressed.connect(_on_cancel_pressed)
	_button_row.add_child(cancel_button)
	var confirm_button := Button.new()
	confirm_button.text = confirm_text
	confirm_button.custom_minimum_size = Vector2(120, 38)
	_style_primary(confirm_button)
	confirm_button.pressed.connect(_on_text_confirm_pressed)
	_button_row.add_child(confirm_button)
	visible = true
	if multiline:
		_text_edit.grab_focus.call_deferred()
	else:
		_line_edit.grab_focus.call_deferred()
		_line_edit.select_all.call_deferred()

func _clear_buttons() -> void:
	for child in _button_row.get_children():
		_button_row.remove_child(child)
		child.queue_free()

func _on_option_pressed(option_id: String) -> void:
	var callback := _callback
	_close_internal()
	option_selected.emit(option_id)
	if callback.is_valid():
		callback.call(option_id)

func _on_text_confirm_pressed() -> void:
	var text := _text_edit.text if _text_mode and _text_edit.visible else _line_edit.text
	var callback := _callback
	_close_internal()
	text_submitted.emit(text)
	if callback.is_valid():
		callback.call(text)

func _on_cancel_pressed() -> void:
	_invoke_cancel()

func _invoke_cancel() -> void:
	if _options_mode:
		_on_option_pressed("cancel")
		return
	var cancel_callback := _cancel_callback
	var callback := _callback
	_close_internal()
	if cancel_callback.is_valid():
		cancel_callback.call()
	elif callback.is_valid():
		callback.call("")

func _close_internal() -> void:
	visible = false
	_callback = Callable()
	_cancel_callback = Callable()
	_options_mode = false
	_text_mode = false

func _on_line_submitted(_text: String) -> void:
	_on_text_confirm_pressed()

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_ESCAPE:
			_invoke_cancel()
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			if key.ctrl_pressed or not _text_edit.visible:
				_on_text_confirm_pressed()
				get_viewport().set_input_as_handled()

func _style_primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", UiKit.make_box(UiKit.COL_ACCENT_DARK, UiKit.COL_ACCENT, 1, 8, 12, 8))
	button.add_theme_stylebox_override("hover", UiKit.make_box(UiKit.COL_ACCENT_HOVER, UiKit.COL_ACCENT, 2, 8, 12, 8))
	button.add_theme_color_override("font_color", UiKit.COL_TEXT_BRIGHT)

func _style_destructive(button: Button) -> void:
	button.add_theme_stylebox_override("normal", UiKit.make_box(UiKit.token("ui.danger.bg"), UiKit.COL_DANGER, 1, 8, 12, 8))
	button.add_theme_stylebox_override("hover", UiKit.make_box(UiKit.token("ui.danger.hover"), UiKit.COL_DANGER, 2, 8, 12, 8))
	button.add_theme_color_override("font_color", UiKit.COL_TEXT_BRIGHT)
