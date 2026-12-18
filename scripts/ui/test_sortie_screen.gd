class_name TestSortieScreen
extends Control

signal launch_requested(config: Dictionary)
signal back_requested

const DUMMY_ENEMY_ID := "dummy"

var _requested_player_id: String = ""
var _selected_player_id: String = ""
var _selected_enemy_id: String = ""
var _player_records: Dictionary = {}
var _enemy_options_by_id: Dictionary = {}
var _player_buttons: Dictionary = {}
var _enemy_buttons: Dictionary = {}
var _player_list: VBoxContainer
var _enemy_list: VBoxContainer
var _player_hint_label: Label
var _enemy_hint_label: Label
var _matchup_label: Label
var _status_label: Label
var _launch_button: Button

func configure(player_design_id: String) -> void:
	_requested_player_id = player_design_id
	if is_inside_tree():
		refresh()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	refresh()

func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = UiKit.COL_BG_DEEP
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", UiKit.theme_constant("space_4xl", 18))
	outer.add_theme_constant_override("margin_right", UiKit.theme_constant("space_4xl", 18))
	outer.add_theme_constant_override("margin_top", UiKit.theme_constant("space_2xl", 14))
	outer.add_theme_constant_override("margin_bottom", UiKit.theme_constant("space_2xl", 14))
	add_child(outer)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", UiKit.theme_constant("space_md", 8))
	outer.add_child(page)
	_build_header(page)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UiKit.theme_constant("grid_gutter", 10))
	page.add_child(body)
	_build_player_panel(body)
	_build_enemy_panel(body)
	_build_footer(page)

func _build_header(page: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 48
	header.add_theme_constant_override("separation", 10)
	page.add_child(header)
	var back_button := Button.new()
	back_button.text = "< BACK"
	back_button.custom_minimum_size.x = 100
	back_button.pressed.connect(_on_back_pressed)
	header.add_child(back_button)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_label("TEST SORTIE", 24, UiKit.COL_TEXT))
	title_box.add_child(_label("1v1 SKIRMISH  /  YOUR DESIGN FLIES ALONE AGAINST ONE STOCK OPPONENT", 11, UiKit.COL_MUTED))
	_status_label = _label("Select a design and an enemy.", 12, UiKit.COL_MUTED)
	_status_label.custom_minimum_size.x = 320
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_status_label)

func _build_player_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	vbox.add_child(_section_label("1. SELECT YOUR DESIGN"))
	_player_hint_label = _label("Your saved designs are listed first; stock designs remain available for testing.", 11, UiKit.COL_MUTED)
	_player_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_player_hint_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_player_list = VBoxContainer.new()
	_player_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_player_list)

func _build_enemy_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 420
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	vbox.add_child(_section_label("2. SELECT STOCK ENEMY"))
	_enemy_hint_label = _label("Any hull class is allowed. The Dummy Target holds fire for pure DPS testing.", 11, UiKit.COL_MUTED)
	_enemy_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_enemy_hint_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_enemy_list = VBoxContainer.new()
	_enemy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_enemy_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_enemy_list)

func _build_footer(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	page.add_child(row)
	_matchup_label = _label("", 14, UiKit.COL_ACCENT)
	_matchup_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_matchup_label.clip_text = true
	_matchup_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_matchup_label)
	_launch_button = Button.new()
	_launch_button.text = "LAUNCH TEST SORTIE"
	_launch_button.custom_minimum_size = Vector2(260, 50)
	_launch_button.add_theme_font_size_override("font_size", 16)
	UiKit.apply_variation(_launch_button, "PrimaryButton")
	_launch_button.pressed.connect(_on_launch_pressed)
	row.add_child(_launch_button)

func refresh() -> void:
	if _player_list == null or _enemy_list == null:
		return
	_player_records.clear()
	_enemy_options_by_id.clear()
	for record in RosterStore.get_test_sortie_player_options():
		var design_id := str(record.get("id", ""))
		if not design_id.is_empty():
			_player_records[design_id] = record
	for option in RosterStore.get_test_sortie_enemy_options():
		var enemy_id := str(option.get("id", ""))
		if not enemy_id.is_empty():
			_enemy_options_by_id[enemy_id] = option
	_resolve_selection()
	_rebuild_player_list()
	_rebuild_enemy_list()
	_update_selection_state()

func _resolve_selection() -> void:
	var last_matchup := RosterStore.get_last_test_matchup()
	var preferred_player := _requested_player_id
	if preferred_player.is_empty():
		preferred_player = str(last_matchup.get("player_design_id", ""))
	if preferred_player.is_empty() or not _player_records.has(preferred_player):
		preferred_player = RosterStore.get_last_design_id()
	if preferred_player.is_empty() or not _player_records.has(preferred_player):
		for design_id in _player_records.keys():
			if _is_player_design_valid(str(design_id)):
				preferred_player = str(design_id)
				break
	if _selected_player_id.is_empty() or not _player_records.has(_selected_player_id):
		_selected_player_id = preferred_player if _player_records.has(preferred_player) else ""
	var preferred_enemy := str(last_matchup.get("enemy_design_id", ""))
	if _selected_enemy_id.is_empty() or not _enemy_options_by_id.has(_selected_enemy_id):
		if _enemy_options_by_id.has(preferred_enemy):
			_selected_enemy_id = preferred_enemy
		elif not _enemy_options_by_id.is_empty():
			var first_key := str(_enemy_options_by_id.keys()[0])
			_selected_enemy_id = first_key
		else:
			_selected_enemy_id = ""

func _rebuild_player_list() -> void:
	_clear_children(_player_list)
	_player_buttons.clear()
	for raw_id in _player_records.keys():
		var design_id := str(raw_id)
		var record: Dictionary = _player_records[design_id]
		var evaluation := RosterStore.get_design_evaluation(design_id)
		var stats: Dictionary = evaluation.get("stats", {})
		var validation: Dictionary = evaluation.get("validation", {})
		var valid := bool(validation.get("valid", false))
		var hull: Dictionary = Catalog.get_hull(str(record.get("hull_class", "")))
		var stock_suffix := "  [STOCK]" if bool(record.get("is_stock", false)) else ""
		var button := Button.new()
		button.toggle_mode = true
		button.button_pressed = design_id == _selected_player_id
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(0, 62)
		button.text = "%s%s\n%s  |  Mass %.1f t  |  Cost %d cr  |  DPS %.1f  |  Delta-v %.0f m/s  |  %s" % [
			str(record.get("name", design_id)),
			stock_suffix,
			str(hull.get("name", record.get("hull_class", "Unknown Hull"))),
			float(stats.get("mass", 0.0)),
			roundi(float(stats.get("cost", 0.0))),
			float(stats.get("weapon_dps", 0.0)),
			float(stats.get("delta_v", 0.0)),
			"READY" if valid else "BLOCKED"
		]
		button.disabled = not valid
		if not valid:
			var errors: Array = validation.get("errors", [])
			button.tooltip_text = str(errors[0]) if not errors.is_empty() else "This design has blocking validation errors."
		button.pressed.connect(_on_player_selected.bind(design_id))
		_player_list.add_child(button)
		_player_buttons[design_id] = button

func _rebuild_enemy_list() -> void:
	_clear_children(_enemy_list)
	_enemy_buttons.clear()
	for raw_option in RosterStore.get_test_sortie_enemy_options():
		var option: Dictionary = raw_option
		var enemy_id := str(option.get("id", ""))
		if enemy_id.is_empty():
			continue
		var is_dummy := bool(option.get("is_dummy", false))
		var evaluation_id := "stock_bastion_frigate" if is_dummy else enemy_id
		var evaluation := RosterStore.get_design_evaluation(evaluation_id)
		var stats: Dictionary = evaluation.get("stats", {})
		var hull: Dictionary = Catalog.get_hull(str(option.get("hull_class", "")))
		var button := Button.new()
		button.toggle_mode = true
		button.button_pressed = enemy_id == _selected_enemy_id
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(0, 62)
		if is_dummy:
			button.text = "Dummy Target  [PASSIVE]\n%s hull  |  Does not shoot back  |  Pure DPS testing" % str(hull.get("name", option.get("hull_class", "")))
		else:
			button.text = "%s\n%s  |  Mass %.1f t  |  Cost %d cr  |  DPS %.1f  |  Delta-v %.0f m/s" % [
				str(option.get("name", enemy_id)),
				str(hull.get("name", option.get("hull_class", ""))),
				float(stats.get("mass", 0.0)),
				roundi(float(stats.get("cost", 0.0))),
				float(stats.get("weapon_dps", 0.0)),
				float(stats.get("delta_v", 0.0))
			]
		button.pressed.connect(_on_enemy_selected.bind(enemy_id))
		_enemy_list.add_child(button)
		_enemy_buttons[enemy_id] = button

func _update_selection_state() -> void:
	for raw_id in _player_buttons.keys():
		var player_button: Button = _player_buttons[raw_id]
		player_button.set_pressed_no_signal(str(raw_id) == _selected_player_id)
	for raw_id in _enemy_buttons.keys():
		var enemy_button: Button = _enemy_buttons[raw_id]
		enemy_button.set_pressed_no_signal(str(raw_id) == _selected_enemy_id)
	var player_name := _selected_player_name()
	var enemy_name := _selected_enemy_name()
	var player_valid := _is_player_design_valid(_selected_player_id)
	if player_name.is_empty() or enemy_name.is_empty():
		_matchup_label.text = "SELECT A DESIGN AND AN ENEMY"
	else:
		_matchup_label.text = "MATCHUP: %s  vs  %s" % [player_name, enemy_name]
	var ready := not player_name.is_empty() and not enemy_name.is_empty() and player_valid
	_launch_button.disabled = not ready
	if _selected_player_id.is_empty():
		_launch_button.tooltip_text = "Select a valid player design."
	elif not player_valid:
		_launch_button.tooltip_text = "The selected design has blocking blueprint errors."
	elif _selected_enemy_id.is_empty():
		_launch_button.tooltip_text = "Select a stock enemy design."
	else:
		_launch_button.tooltip_text = "Launch a 1v1 Test Sortie with this exact matchup."
	if ready and _status_label != null and _status_label.text.begins_with("Select"):
		_status_label.text = "Ready to launch."
		_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)

func _selected_player_name() -> String:
	if _selected_player_id.is_empty() or not _player_records.has(_selected_player_id):
		return ""
	return str((_player_records[_selected_player_id] as Dictionary).get("name", _selected_player_id))

func _selected_enemy_name() -> String:
	if _selected_enemy_id.is_empty() or not _enemy_options_by_id.has(_selected_enemy_id):
		return ""
	return str((_enemy_options_by_id[_selected_enemy_id] as Dictionary).get("name", _selected_enemy_id))

func _is_player_design_valid(design_id: String) -> bool:
	if design_id.is_empty() or not _player_records.has(design_id):
		return false
	var validation: Dictionary = RosterStore.get_design_evaluation(design_id).get("validation", {})
	return bool(validation.get("valid", false))

func select_player_design(design_id: String) -> bool:
	if not _player_records.has(design_id) or not _is_player_design_valid(design_id):
		return false
	_requested_player_id = design_id
	_selected_player_id = design_id
	_update_selection_state()
	return true

func select_enemy(enemy_id: String) -> bool:
	if not _enemy_options_by_id.has(enemy_id):
		return false
	_selected_enemy_id = enemy_id
	_update_selection_state()
	return true

func get_selected_matchup() -> Dictionary:
	return {
		"player_design_id": _selected_player_id,
		"enemy_design_id": _selected_enemy_id
	}

func _on_player_selected(design_id: String) -> void:
	if select_player_design(design_id):
		_status_label.text = "Design selected: %s" % _selected_player_name()
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _on_enemy_selected(enemy_id: String) -> void:
	if select_enemy(enemy_id):
		_status_label.text = "Enemy selected: %s" % _selected_enemy_name()
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _on_launch_pressed() -> void:
	if _launch_button == null or _launch_button.disabled:
		return
	var config := RosterStore.build_test_sortie_config(_selected_player_id, _selected_enemy_id)
	if not bool(config.get("ok", false)):
		_status_label.text = str(config.get("error", "Test Sortie could not be configured."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		UiSfx.play_deny()
		return
	launch_requested.emit(config)

func _on_back_pressed() -> void:
	back_requested.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (event as InputEventKey).keycode == KEY_ESCAPE:
		_on_back_pressed()
		get_viewport().set_input_as_handled()

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _section_label(text: String) -> Label:
	var label := _label(text, 12, UiKit.COL_ACCENT)
	label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	return label

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
