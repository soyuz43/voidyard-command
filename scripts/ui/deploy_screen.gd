extends Control

signal launch_requested(battle_config: Dictionary)
signal back_requested

var _player_fleet_id: String = ""
var _enemy_fleet_id: String = ""
var _lock_player: bool = false
var _show_quick_battle: bool = false
var _requested_player_id: String = ""
var _requested_enemy_id: String = ""
var _player_picker: OptionButton
var _player_locked_label: Label
var _enemy_picker: OptionButton
var _player_summary_box: VBoxContainer
var _enemy_summary_box: VBoxContainer
var _mode_label: Label
var _arena_preview: ArenaPreview
var _arena_note_label: Label
var _launch_button: Button
var _quick_button: Button
var _status_label: Label
var _policy_label: Label
var _sync: bool = false

func configure(initial_player_fleet_id: String = "", lock_player: bool = false, show_quick_battle: bool = false, initial_enemy_fleet_id: String = "") -> void:
	_requested_player_id = initial_player_fleet_id if not initial_player_fleet_id.is_empty() else _requested_player_id
	_requested_enemy_id = initial_enemy_fleet_id if not initial_enemy_fleet_id.is_empty() else _requested_enemy_id
	_lock_player = lock_player
	_show_quick_battle = show_quick_battle
	if _launch_button != null:
		_initialize_selection()
		_refresh_all()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_initialize_selection()
	_refresh_all()

func _initialize_selection() -> void:
	if _player_fleet_id.is_empty() or not RosterStore.has_fleet(_player_fleet_id):
		if not _requested_player_id.is_empty() and RosterStore.has_fleet(_requested_player_id):
			_player_fleet_id = _requested_player_id
		else:
			var last_player := RosterStore.get_last_fleet_id()
			if not last_player.is_empty():
				_player_fleet_id = last_player
			else:
				var quick := RosterStore.get_quick_battle_config()
				_player_fleet_id = str(quick.get("player_fleet_id", ""))
			if _player_fleet_id.is_empty():
				var all := RosterStore.all_fleets()
				_player_fleet_id = str(all[0].get("id", "")) if not all.is_empty() else ""
	var player := RosterStore.get_fleet_record(_player_fleet_id)
	if not player.is_empty():
		var mode_size := int(player.get("slot_count", 0))
		if _enemy_fleet_id.is_empty() or not RosterStore.has_fleet(_enemy_fleet_id) or int(RosterStore.get_fleet_record(_enemy_fleet_id).get("slot_count", 0)) != mode_size:
			if not _requested_enemy_id.is_empty() and RosterStore.has_fleet(_requested_enemy_id) and int(RosterStore.get_fleet_record(_requested_enemy_id).get("slot_count", 0)) == mode_size:
				_enemy_fleet_id = _requested_enemy_id
			else:
				var last_enemy := RosterStore.get_last_enemy_fleet_id()
				if not last_enemy.is_empty() and RosterStore.has_fleet(last_enemy) and int(RosterStore.get_fleet_record(last_enemy).get("slot_count", 0)) == mode_size:
					_enemy_fleet_id = last_enemy
				else:
					var quick := RosterStore.get_quick_battle_config()
					var quick_enemy := str(quick.get("enemy_fleet_id", ""))
					if not quick_enemy.is_empty() and RosterStore.has_fleet(quick_enemy) and int(RosterStore.get_fleet_record(quick_enemy).get("slot_count", 0)) == mode_size:
						_enemy_fleet_id = quick_enemy
					else:
						var enemy := RosterStore.get_stock_fleet_for_mode(mode_size)
						_enemy_fleet_id = str(enemy.get("id", ""))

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
	page.add_theme_constant_override("separation", UiKit.theme_constant("grid_gutter", 10))
	outer.add_child(page)
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 48
	header.add_theme_constant_override("separation", 10)
	page.add_child(header)
	var back_button := Button.new()
	back_button.text = "< BACK"
	back_button.custom_minimum_size.x = 100
	back_button.pressed.connect(func(): back_requested.emit())
	header.add_child(back_button)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_label("DEPLOYMENT", 24, UiKit.COL_TEXT))
	title_box.add_child(_label("CHOOSE YOUR FLEET AND AN OPPONENT  /  LAUNCH A BATTLE AT THE FLEET'S MODE SIZE", 11, UiKit.COL_MUTED))
	_mode_label = _label("", 22, UiKit.COL_ACCENT)
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_mode_label)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UiKit.theme_constant("space_xl", 12))
	page.add_child(body)
	_build_player_panel(body)
	_build_enemy_panel(body)
	_build_arena_panel(body)
	var footer := PanelContainer.new()
	page.add_child(footer)
	_status_label = _label("Select a fleet and an opponent.", 13, UiKit.COL_TEXT)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_status_label)

func _build_player_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	vbox.add_child(_label("MY FLEET", 12, UiKit.COL_ACCENT))
	_player_picker = OptionButton.new()
	_player_picker.item_selected.connect(_on_player_picker_selected)
	vbox.add_child(_player_picker)
	_player_locked_label = _label("Locked to the fleet chosen in the Fleet Roster.", 11, UiKit.COL_WARN)
	_player_locked_label.visible = false
	vbox.add_child(_player_locked_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_player_summary_box = VBoxContainer.new()
	_player_summary_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_summary_box.add_theme_constant_override("separation", 5)
	scroll.add_child(_player_summary_box)

func _build_enemy_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	vbox.add_child(_label("ENEMY FLEET", 12, UiKit.COL_ACCENT))
	_policy_label = _label("Policy: stock fleets and your own fleets are allowed, filtered to the matching mode size. Stock fleets are listed first.", 10, UiKit.COL_MUTED)
	_policy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_policy_label)
	_enemy_picker = OptionButton.new()
	_enemy_picker.item_selected.connect(_on_enemy_picker_selected)
	vbox.add_child(_enemy_picker)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_enemy_summary_box = VBoxContainer.new()
	_enemy_summary_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_enemy_summary_box.add_theme_constant_override("separation", 5)
	scroll.add_child(_enemy_summary_box)

func _build_arena_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 430
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	vbox.add_child(_label("ARENA", 12, UiKit.COL_ACCENT))
	_arena_preview = ArenaPreview.new()
	_arena_preview.custom_minimum_size = Vector2(390, 270)
	vbox.add_child(_arena_preview)
	_arena_note_label = _label("", 11, UiKit.COL_MUTED)
	_arena_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_arena_note_label)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)
	_quick_button = Button.new()
	_quick_button.text = "QUICK BATTLE"
	_quick_button.custom_minimum_size.y = 38
	_quick_button.tooltip_text = "Launch the data-driven quick battle: stock fleet vs stock fleet."
	_quick_button.pressed.connect(_on_quick_battle_pressed)
	vbox.add_child(_quick_button)
	_launch_button = Button.new()
	_launch_button.text = "LAUNCH BATTLE"
	_launch_button.custom_minimum_size.y = 56
	_launch_button.add_theme_font_size_override("font_size", 18)
	_style_primary(_launch_button)
	_launch_button.pressed.connect(_on_launch_pressed)
	vbox.add_child(_launch_button)
	var hint := _label("Esc returns to the previous screen. Spawn positions come from data/arenas.json for the mode size.", 10, UiKit.COL_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

func _refresh_all() -> void:
	_sync = true
	var player_fleet := RosterStore.get_fleet_record(_player_fleet_id)
	var mode_size := int(player_fleet.get("slot_count", 0))
	_mode_label.text = "%dv%d" % [mode_size, mode_size] if mode_size > 0 else "NO FLEET"
	_build_player_picker(player_fleet)
	_build_enemy_picker(mode_size)
	_build_summary(_player_summary_box, player_fleet, "YOUR FLEET")
	_build_summary(_enemy_summary_box, RosterStore.get_fleet_record(_enemy_fleet_id), "ENEMY FLEET")
	var arena_id := RosterStore.get_default_arena_id()
	var arena := RosterStore.arena_for_records(RosterStore.get_arena(arena_id), _selected_fleet_design_records())
	_arena_preview.configure(arena, arena_id, mode_size)
	var layout := RosterStore.extract_spawn_layout(arena, mode_size)
	var scale_note := "  |  ENGAGEMENT k=%.1f" % float(arena.get("engagement_scale", 1.0)) if not is_equal_approx(float(arena.get("engagement_scale", 1.0)), 1.0) else ""
	_arena_note_label.text = ("Arena data: data/arenas.json  |  %s  |  %d player / %d enemy spawn points for %dv%d" % [arena_id, (layout.get("blue", []) as Array).size(), (layout.get("red", []) as Array).size(), mode_size, mode_size] + scale_note) if not layout.is_empty() else "No spawn layout for this mode size."
	_quick_button.visible = _show_quick_battle
	var quick := RosterStore.get_quick_battle_config() if _show_quick_battle else {}
	if _show_quick_battle and bool(quick.get("ok", false)):
		var quick_mode := int(quick.get("mode_size", 0))
		_quick_button.text = "QUICK BATTLE (%dv%d STOCK VS STOCK)" % [quick_mode, quick_mode]
		_quick_button.disabled = false
	elif _show_quick_battle:
		_quick_button.text = "QUICK BATTLE UNAVAILABLE"
		_quick_button.disabled = true
	_sync = false
	_update_launch_state()

func _build_player_picker(player_fleet: Dictionary) -> void:
	_player_picker.clear()
	if _lock_player and not player_fleet.is_empty():
		_player_picker.visible = false
		_player_locked_label.visible = true
		_player_locked_label.text = "Locked to fleet: %s" % str(player_fleet.get("name", _player_fleet_id))
		return
	_player_picker.visible = true
	_player_locked_label.visible = false
	var selected_index := -1
	var index := 0
	for fleet in RosterStore.all_fleets():
		var fleet_id := str(fleet.get("id", ""))
		var validation := RosterStore.validate_fleet(fleet)
		var suffix := " [BLOCKED]" if not bool(validation.get("valid", false)) else ""
		var stock_tag := " [STOCK]" if bool(fleet.get("is_stock", false)) else ""
		var prefix := "* " if bool(fleet.get("favorite", false)) else ""
		_player_picker.add_item("%s%s%s%s" % [prefix, str(fleet.get("name", "Unnamed")), stock_tag, suffix])
		_player_picker.set_item_metadata(index, fleet_id)
		if fleet_id == _player_fleet_id:
			selected_index = index
		index += 1
	if selected_index >= 0:
		_player_picker.select(selected_index)

func _build_enemy_picker(mode_size: int) -> void:
	_enemy_picker.clear()
	var candidates := RosterStore.get_fleets_for_mode(mode_size, true, false) if mode_size > 0 else []
	var selected_index := -1
	var index := 0
	for fleet in candidates:
		var fleet_id := str(fleet.get("id", ""))
		var validation := RosterStore.validate_fleet(fleet)
		var suffix := " [BLOCKED]" if not bool(validation.get("valid", false)) else ""
		var owner_tag := " [STOCK]" if bool(fleet.get("is_stock", false)) else " [YOUR FLEET]"
		var prefix := "* " if bool(fleet.get("favorite", false)) else ""
		_enemy_picker.add_item("%s%s%s%s" % [prefix, str(fleet.get("name", "Unnamed")), owner_tag, suffix])
		_enemy_picker.set_item_metadata(index, fleet_id)
		if fleet_id == _enemy_fleet_id:
			selected_index = index
		index += 1
	if selected_index < 0 and not candidates.is_empty():
		_enemy_fleet_id = str(candidates[0].get("id", ""))
		selected_index = 0
	if selected_index >= 0:
		_enemy_picker.select(selected_index)
	if candidates.is_empty():
		_enemy_fleet_id = ""

func _build_summary(box: VBoxContainer, fleet: Dictionary, header_text: String) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	box.add_child(_label(header_text, 11, UiKit.COL_ACCENT))
	if fleet.is_empty():
		box.add_child(_label("No fleet selected.", 14, UiKit.COL_MUTED))
		return
	box.add_child(_label(str(fleet.get("name", "Unnamed Fleet")), 19, UiKit.COL_TEXT))
	var slot_count := int(fleet.get("slot_count", 0))
	var meta := "%dv%d  |  %s%s" % [slot_count, slot_count, "STOCK FLEET" if bool(fleet.get("is_stock", false)) else "CUSTOM FLEET", "  |  FAVORITE" if bool(fleet.get("favorite", false)) else ""]
	box.add_child(_label(meta, 11, UiKit.COL_MUTED))
	var notes := str(fleet.get("notes", "")).strip_edges()
	if not notes.is_empty():
		var notes_label := _label(notes, 11, UiKit.COL_MUTED)
		notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(notes_label)
	var summary := RosterStore.get_fleet_summary(fleet)
	var summary_label := _label("Mass %.1f t  |  Cost %d cr  |  DPS %.1f  |  Crew %d\nAvg Delta-v %.0f m/s  |  Fuel %.1f / %.1f t  |  %d / %d connected" % [
		float(summary.get("total_mass", 0.0)), int(summary.get("total_cost", 0)),
		float(summary.get("total_dps", 0.0)), int(summary.get("total_crew", 0)),
		float(summary.get("average_delta_v", 0.0)), float(summary.get("total_usable_fuel", 0.0)),
		float(summary.get("total_fuel_capacity", 0.0)), int(summary.get("connected_ships", 0)),
		int(summary.get("ship_count", 0))
	], 12, UiKit.COL_TEXT)
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(summary_label)
	var validation := RosterStore.validate_fleet(fleet)
	var blocking: Array = validation.get("blocking_errors", [])
	var warnings: Array = validation.get("warnings", [])
	if blocking.is_empty() and warnings.is_empty():
		box.add_child(_label("Validation: OK - deployable.", 12, UiKit.COL_GOOD))
	for raw_error in blocking:
		var error_label := _label("BLOCKED: %s" % str(raw_error), 11, UiKit.COL_DANGER)
		error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(error_label)
	for raw_warning in warnings:
		var warning_label := _label("WARN: %s" % str(raw_warning), 11, UiKit.COL_WARN)
		warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(warning_label)
	var interior_open := int(summary.get("interior_open_count", 0))
	var interior_acknowledged := int(summary.get("interior_acknowledged_count", 0))
	if interior_open > 0 or interior_acknowledged > 0:
		box.add_child(_label("Interior work orders: %d open · %d acknowledged" % [interior_open, interior_acknowledged], 12, UiKit.COL_WARN if interior_open > 0 else UiKit.COL_GOOD))
	box.add_child(HSeparator.new())
	var slots: Array = fleet.get("slots", [])
	var slot_states: Array = validation.get("slots", [])
	for index in range(slot_count):
		var raw_id = slots[index] if index < slots.size() else null
		var design_id := str(raw_id).strip_edges() if raw_id != null else ""
		var state: Dictionary = slot_states[index] if index < slot_states.size() else {}
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		box.add_child(row)
		var slot_label := _label("%d." % (index + 1), 12, UiKit.COL_ACCENT)
		slot_label.custom_minimum_size.x = 22
		row.add_child(slot_label)
		var detail := ""
		var color := UiKit.COL_TEXT
		var status := str(state.get("status", "ok"))
		if design_id.is_empty():
			detail = "EMPTY SLOT"
			color = UiKit.COL_DANGER
		elif status == "missing":
			detail = "INVALID REFERENCE (%s)" % design_id
			color = UiKit.COL_DANGER
		else:
			var record := RosterStore.get_design_record(design_id)
			var hull: Dictionary = Catalog.get_hull(str(record.get("hull_class", "")))
			detail = "%s  -  %s" % [str(record.get("name", design_id)), str(hull.get("name", record.get("hull_class", "Unknown")))]
			if status == "blocked":
				detail += "  [BLOCKED]"
				color = UiKit.COL_DANGER
			elif status == "warning":
				detail += "  [WARN]"
				color = UiKit.COL_WARN
		var detail_label := _label(detail, 12, color)
		detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(detail_label)

func _update_launch_state() -> void:
	var error := _launch_blocking_error()
	if not error.is_empty():
		_launch_button.disabled = true
		_status_label.text = error
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	_launch_button.disabled = false
	_status_label.text = "Ready to launch %dv%d: %s vs %s. Cost is displayed on fleet summaries but is not enforced." % [
		int(RosterStore.get_fleet_record(_player_fleet_id).get("slot_count", 0)),
		int(RosterStore.get_fleet_record(_player_fleet_id).get("slot_count", 0)),
		str(RosterStore.get_fleet_record(_player_fleet_id).get("name", "")),
		str(RosterStore.get_fleet_record(_enemy_fleet_id).get("name", ""))
	]
	_status_label.add_theme_color_override("font_color", UiKit.COL_GOOD)

func _launch_blocking_error() -> String:
	var player := RosterStore.get_fleet_record(_player_fleet_id)
	var enemy := RosterStore.get_fleet_record(_enemy_fleet_id)
	if player.is_empty():
		return "Select your fleet."
	if enemy.is_empty():
		return "Select an enemy fleet."
	var player_validation := RosterStore.validate_fleet(player)
	if not bool(player_validation.get("valid", false)):
		return "Your fleet is blocked: %s" % "; ".join(player_validation.get("blocking_errors", []))
	var enemy_validation := RosterStore.validate_fleet(enemy)
	if not bool(enemy_validation.get("valid", false)):
		return "Enemy fleet is blocked: %s" % "; ".join(enemy_validation.get("blocking_errors", []))
	var player_size := int(player.get("slot_count", 0))
	var enemy_size := int(enemy.get("slot_count", 0))
	if player_size != enemy_size:
		return "Fleet sizes must match (%dv%d vs %dv%d)." % [player_size, player_size, enemy_size, enemy_size]
	var resolved_arena := RosterStore.arena_for_records(RosterStore.get_arena(RosterStore.get_default_arena_id()), _selected_fleet_design_records())
	var layout := RosterStore.extract_spawn_layout(resolved_arena, player_size)
	if layout.is_empty() or (layout.get("blue", []) as Array).size() != player_size or (layout.get("red", []) as Array).size() != player_size:
		return "Arena spawn layout is missing or invalid for %dv%d." % [player_size, player_size]
	return ""

func _on_player_picker_selected(index: int) -> void:
	if _sync or index < 0 or index >= _player_picker.item_count:
		return
	_player_fleet_id = str(_player_picker.get_item_metadata(index))
	var player := RosterStore.get_fleet_record(_player_fleet_id)
	var mode_size := int(player.get("slot_count", 0))
	var enemy := RosterStore.get_fleet_record(_enemy_fleet_id)
	if enemy.is_empty() or int(enemy.get("slot_count", 0)) != mode_size:
		var stock_enemy := RosterStore.get_stock_fleet_for_mode(mode_size)
		_enemy_fleet_id = str(stock_enemy.get("id", ""))
	_refresh_all()

func _on_enemy_picker_selected(index: int) -> void:
	if _sync or index < 0 or index >= _enemy_picker.item_count:
		return
	_enemy_fleet_id = str(_enemy_picker.get_item_metadata(index))
	_refresh_all()

func _on_launch_pressed() -> void:
	var config := build_current_config()
	if not bool(config.get("ok", false)):
		_status_label.text = str(config.get("error", "Cannot launch battle."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	launch_requested.emit(config)

func _on_quick_battle_pressed() -> void:
	var config := RosterStore.get_quick_battle_config()
	if not bool(config.get("ok", false)):
		_status_label.text = str(config.get("error", "Quick battle is unavailable."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		return
	launch_requested.emit(config)

func build_current_config() -> Dictionary:
	return RosterStore.build_battle_config(_player_fleet_id, _enemy_fleet_id, RosterStore.get_default_arena_id())

func _selected_fleet_design_records() -> Array:
	var records: Array = []
	for fleet_id in [_player_fleet_id, _enemy_fleet_id]:
		if str(fleet_id).is_empty():
			continue
		var fleet := RosterStore.get_fleet_record(str(fleet_id))
		if fleet.is_empty() or not (fleet.get("slots", []) is Array):
			continue
		for raw_design_id in (fleet.get("slots", []) as Array):
			var design_id := str(raw_design_id).strip_edges() if raw_design_id != null else ""
			if design_id.is_empty():
				continue
			var record := RosterStore.get_design_record(design_id)
			if not record.is_empty():
				records.append(record)
	return records

func set_player_fleet(fleet_id: String) -> void:
	if not RosterStore.has_fleet(fleet_id):
		return
	_player_fleet_id = fleet_id
	var mode_size := int(RosterStore.get_fleet_record(fleet_id).get("slot_count", 0))
	var enemy := RosterStore.get_fleet_record(_enemy_fleet_id)
	if enemy.is_empty() or int(enemy.get("slot_count", 0)) != mode_size:
		_enemy_fleet_id = str(RosterStore.get_stock_fleet_for_mode(mode_size).get("id", ""))
	_refresh_all()

func set_enemy_fleet(fleet_id: String) -> void:
	if not RosterStore.has_fleet(fleet_id):
		return
	_enemy_fleet_id = fleet_id
	_refresh_all()

func get_selected_player_fleet_id() -> String:
	return _player_fleet_id

func get_selected_enemy_fleet_id() -> String:
	return _enemy_fleet_id

func get_enemy_picker_candidates() -> Array[String]:
	var result: Array[String] = []
	for index in range(_enemy_picker.item_count):
		result.append(str(_enemy_picker.get_item_metadata(index)))
	return result

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key_event: InputEventKey = event
	if key_event.keycode == KEY_ESCAPE:
		back_requested.emit()
		get_viewport().set_input_as_handled()

func _style_primary(button: Button) -> void:
	UiKit.apply_variation(button, "PrimaryButton")

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
