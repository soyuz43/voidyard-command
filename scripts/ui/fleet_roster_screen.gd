extends Control

signal deploy_requested(fleet_id: String)
signal back_requested

var _fleet_picker: OptionButton
var _fleet_ids: Array[String] = []
var _name_edit: LineEdit
var _favorite_button: Button
var _status_label: Label
var _readonly_banner: PanelContainer
var _duplicate_to_edit_button: Button
var _design_list: DesignLibraryList
var _slot_container: VBoxContainer
var _empty_state: Label
var _mode_label: Label
var _summary_labels: Dictionary = {}
var _validation_box: VBoxContainer
var _notes_edit: TextEdit
var _deploy_button: Button
var _save_button: Button
var _rename_button: Button
var _delete_button: Button
var _modal: ModalDialog
var _fleet: Dictionary = {}
var _current_fleet_id: String = ""
var _requested_fleet_id: String = ""
var _selected_slot_index: int = -1
var _dirty: bool = false
var _syncing: bool = false
var _pending_action: Callable = Callable()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	var initial_id := _requested_fleet_id
	if initial_id.is_empty() or not RosterStore.has_fleet(initial_id):
		initial_id = RosterStore.get_last_fleet_id()
	if initial_id.is_empty() or not RosterStore.has_fleet(initial_id):
		var all := RosterStore.all_fleets()
		initial_id = str(all[0].get("id", "")) if not all.is_empty() else ""
	if not initial_id.is_empty():
		_load_fleet(initial_id)
	else:
		_refresh_all()

func open_fleet(fleet_id: String) -> void:
	_requested_fleet_id = fleet_id
	if _fleet_picker != null and RosterStore.has_fleet(fleet_id):
		_load_fleet(fleet_id)

func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = UiKit.COL_BG_DEEP
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", UiKit.theme_constant("space_3xl", 16))
	outer.add_theme_constant_override("margin_right", UiKit.theme_constant("space_3xl", 16))
	outer.add_theme_constant_override("margin_top", UiKit.theme_constant("space_xl", 12))
	outer.add_theme_constant_override("margin_bottom", UiKit.theme_constant("space_xl", 12))
	add_child(outer)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", UiKit.theme_constant("space_md", 8))
	outer.add_child(page)
	_build_top_bar(page)
	_build_readonly_banner(page)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UiKit.theme_constant("grid_gutter", 10))
	page.add_child(body)
	_build_design_panel(body)
	_build_center_panel(body)
	_build_right_panel(body)
	_modal = ModalDialog.new()
	add_child(_modal)

func _build_top_bar(page: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 46
	header.add_theme_constant_override("separation", 8)
	page.add_child(header)
	var back_button := Button.new()
	back_button.text = "< MENU"
	back_button.custom_minimum_size.x = 92
	back_button.pressed.connect(_on_back_pressed)
	header.add_child(back_button)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_label("FLEET ROSTER", 22, UiKit.COL_TEXT))
	var mode_size_list := RosterStore.supported_mode_list_label()
	var mode_suffix := ""
	if not mode_size_list.is_empty():
		mode_suffix = "  /  MODES: %s SHIPS" % mode_size_list.to_upper()
	title_box.add_child(_label("COMPOSE FLEETS%s  /  COST DISPLAYED, NOT ENFORCED" % mode_suffix, 10, UiKit.COL_MUTED))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_status_label = _label("Ready.", 12, UiKit.COL_MUTED)
	_status_label.custom_minimum_size.x = 130
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_status_label)
	_fleet_picker = OptionButton.new()
	_fleet_picker.custom_minimum_size.x = 210
	_fleet_picker.fit_to_longest_item = false
	_fleet_picker.clip_text = true
	_fleet_picker.item_selected.connect(_on_fleet_picker_selected)
	header.add_child(_fleet_picker)
	var new_button := Button.new()
	new_button.text = "NEW"
	new_button.pressed.connect(_on_new_fleet_pressed)
	header.add_child(new_button)
	_save_button = Button.new()
	_save_button.text = "SAVE"
	_save_button.pressed.connect(_on_save_pressed)
	header.add_child(_save_button)
	var duplicate_button := Button.new()
	duplicate_button.text = "DUPLICATE"
	duplicate_button.pressed.connect(_on_duplicate_fleet_pressed)
	header.add_child(duplicate_button)
	_rename_button = Button.new()
	_rename_button.text = "RENAME"
	_rename_button.pressed.connect(_on_rename_fleet_pressed)
	header.add_child(_rename_button)
	_delete_button = Button.new()
	_delete_button.text = "DELETE"
	_delete_button.pressed.connect(_on_delete_fleet_pressed)
	header.add_child(_delete_button)
	_favorite_button = Button.new()
	_favorite_button.text = "FAVORITE"
	_favorite_button.custom_minimum_size.x = 92
	_favorite_button.pressed.connect(_on_favorite_fleet_pressed)
	header.add_child(_favorite_button)

func _build_readonly_banner(page: VBoxContainer) -> void:
	_readonly_banner = PanelContainer.new()
	UiKit.apply_variation(_readonly_banner, "BannerWarnPanel")
	_readonly_banner.visible = false
	page.add_child(_readonly_banner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_readonly_banner.add_child(row)
	var label := _label("STOCK FLEET  -  READ-ONLY PREVIEW. Duplicate this fleet to edit slots, notes, or name.", 12, UiKit.COL_WARN)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_duplicate_to_edit_button = Button.new()
	_duplicate_to_edit_button.text = "DUPLICATE TO EDIT"
	_duplicate_to_edit_button.pressed.connect(_on_duplicate_fleet_pressed)
	row.add_child(_duplicate_to_edit_button)

func _build_design_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 300
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	vbox.add_child(_label("DESIGN LIBRARY", 12, UiKit.COL_ACCENT))
	var hint := _label("Select a slot on the right, then click a design to place or replace it. With no slot selected, the next empty slot is filled.", 10, UiKit.COL_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)
	_design_list = DesignLibraryList.new()
	_design_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_design_list.design_chosen.connect(_on_design_chosen)
	_design_list.new_design_requested.connect(_on_new_design_from_library_pressed)
	vbox.add_child(_design_list)

func _build_center_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var fleet_header := HBoxContainer.new()
	fleet_header.add_theme_constant_override("separation", 8)
	vbox.add_child(fleet_header)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Fleet name"
	_name_edit.max_length = 48
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(_on_name_changed)
	fleet_header.add_child(_name_edit)
	_mode_label = _label("", 12, UiKit.COL_ACCENT)
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fleet_header.add_child(_mode_label)
	_empty_state = _label("No custom fleets yet. Create a NEW fleet or DUPLICATE a stock fleet to start composing your own roster.", 14, UiKit.COL_MUTED)
	_empty_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_state.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_empty_state.visible = false
	vbox.add_child(_empty_state)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_slot_container = VBoxContainer.new()
	_slot_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_container.add_theme_constant_override("separation", 8)
	scroll.add_child(_slot_container)

func _build_right_panel(body: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 330
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	vbox.add_child(_label("FLEET SUMMARY", 12, UiKit.COL_ACCENT))
	for definition in [
		["mass", "Total Mass"], ["cost", "Total Cost"], ["dps", "Total DPS"], ["crew", "Total Crew"],
		["delta_v", "Avg / Min Delta-v"], ["fuel", "Fuel / Capacity"], ["connectivity", "Connected Ships"]
	]:
		var row := HBoxContainer.new()
		vbox.add_child(row)
		var name_label := _label(str(definition[1]), 12, UiKit.COL_MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var value_label := _label("--", 13, UiKit.COL_TEXT)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value_label)
		_summary_labels[str(definition[0])] = value_label
	var cost_note := _label("Cost is displayed but not enforced as a budget - the strategic economy layer does not exist yet.", 10, UiKit.COL_WARN)
	cost_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(cost_note)
	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("VALIDATION", 12, UiKit.COL_ACCENT))
	var validation_scroll := ScrollContainer.new()
	validation_scroll.custom_minimum_size.y = 128
	validation_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(validation_scroll)
	_validation_box = VBoxContainer.new()
	_validation_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_validation_box.add_theme_constant_override("separation", 4)
	validation_scroll.add_child(_validation_box)
	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("NOTES", 12, UiKit.COL_ACCENT))
	_notes_edit = TextEdit.new()
	_notes_edit.custom_minimum_size.y = 104
	_notes_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_notes_edit.placeholder_text = "Fleet notes..."
	_notes_edit.text_changed.connect(_on_notes_changed)
	vbox.add_child(_notes_edit)
	_deploy_button = Button.new()
	_deploy_button.text = "DEPLOY TO BATTLE"
	_deploy_button.custom_minimum_size.y = 46
	_deploy_button.add_theme_font_size_override("font_size", 16)
	_style_primary(_deploy_button)
	_deploy_button.pressed.connect(_on_deploy_pressed)
	vbox.add_child(_deploy_button)

func _is_current_stock() -> bool:
	return RosterStore.is_stock_fleet(_current_fleet_id)

func _load_fleet(fleet_id: String) -> void:
	var record := RosterStore.get_fleet_record(fleet_id)
	if record.is_empty():
		return
	_current_fleet_id = fleet_id
	_fleet = record.duplicate(true)
	_selected_slot_index = -1
	_dirty = false
	RosterStore.remember_fleet(fleet_id)
	_refresh_all()

func _refresh_all() -> void:
	_syncing = true
	_refresh_fleet_picker()
	var is_stock := _is_current_stock()
	var has_fleet := not _fleet.is_empty()
	_readonly_banner.visible = has_fleet and is_stock
	_name_edit.text = str(_fleet.get("name", ""))
	_name_edit.editable = has_fleet and not is_stock
	_notes_edit.text = str(_fleet.get("notes", ""))
	_notes_edit.editable = has_fleet and not is_stock
	_rename_button.disabled = not has_fleet or is_stock
	_delete_button.disabled = not has_fleet or is_stock
	_favorite_button.disabled = not has_fleet
	_favorite_button.text = "FAVORITE" if not has_fleet or not bool(_fleet.get("favorite", false)) else "UNFAVORITE"
	_save_button.disabled = is_stock or not _dirty
	_design_list.refresh("")
	_empty_state.visible = RosterStore.user_fleets.is_empty() and has_fleet
	_syncing = false
	_refresh_slots()
	_refresh_summary_and_validation()

func _refresh_fleet_picker() -> void:
	_fleet_picker.clear()
	_fleet_ids.clear()
	var selected_index := -1
	var index := 0
	for fleet in RosterStore.all_fleets():
		var fleet_id := str(fleet.get("id", ""))
		_fleet_ids.append(fleet_id)
		var prefix := "* " if bool(fleet.get("favorite", false)) else ""
		var suffix := " [STOCK]" if bool(fleet.get("is_stock", false)) else ""
		_fleet_picker.add_item("%s%s%s" % [prefix, str(fleet.get("name", "Unnamed Fleet")), suffix])
		_fleet_picker.set_item_metadata(index, fleet_id)
		if fleet_id == _current_fleet_id:
			selected_index = index
		index += 1
	if selected_index >= 0:
		_fleet_picker.select(selected_index)

func _refresh_slots() -> void:
	for child in _slot_container.get_children():
		_slot_container.remove_child(child)
		child.queue_free()
	if _fleet.is_empty():
		return
	var is_stock := _is_current_stock()
	var validation := RosterStore.validate_fleet(_fleet)
	var slot_states: Array = validation.get("slots", [])
	var slot_count := int(_fleet.get("slot_count", 0))
	var slots: Array = _fleet.get("slots", [])
	for index in range(slot_count):
		var design_id := ""
		if index < slots.size() and slots[index] != null:
			design_id = str(slots[index]).strip_edges()
		var state: Dictionary = slot_states[index] if index < slot_states.size() else {}
		_slot_container.add_child(_build_slot_card(index, design_id, state, is_stock))

func _build_slot_card(index: int, design_id: String, state: Dictionary, is_stock: bool) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 126
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var selected := index == _selected_slot_index
	var status := str(state.get("status", "ok"))
	if status == "missing" or status == "blocked":
		UiKit.apply_variation(card, "FleetSlotInvalidPanel")
	elif selected:
		UiKit.apply_variation(card, "FleetSlotSelectedPanel")
	else:
		UiKit.apply_variation(card, "FleetSlotPanel")
	card.gui_input.connect(_on_slot_card_input.bind(index))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var ordinal := _label("SLOT\n%d" % (index + 1), 12, UiKit.COL_ACCENT)
	ordinal.custom_minimum_size.x = 46
	ordinal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ordinal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(ordinal)
	if design_id.is_empty():
		var empty_box := VBoxContainer.new()
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(empty_box)
		empty_box.add_child(_label("EMPTY SLOT", 14, UiKit.COL_MUTED))
		empty_box.add_child(_label("Select this slot, then click a design in the library to add it.", 11, UiKit.COL_MUTED))
		var add_button := Button.new()
		add_button.text = "ADD DESIGN"
		add_button.disabled = is_stock
		add_button.pressed.connect(_on_slot_add_pressed.bind(index))
		row.add_child(add_button)
		_ignore_mouse_for_non_buttons(row)
		return card
	var record := RosterStore.get_design_record(design_id)
	if record.is_empty():
		var missing_box := VBoxContainer.new()
		missing_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(missing_box)
		missing_box.add_child(_label("INVALID DESIGN REFERENCE", 14, UiKit.COL_DANGER))
		var missing_detail := _label("Missing design ID '%s'. Replace or remove this slot before deploying." % design_id, 11, UiKit.COL_DANGER)
		missing_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		missing_box.add_child(missing_detail)
		var remove_missing := Button.new()
		remove_missing.text = "REMOVE"
		remove_missing.disabled = is_stock
		remove_missing.pressed.connect(_remove_slot.bind(index))
		row.add_child(remove_missing)
		_ignore_mouse_for_non_buttons(row)
		return card
	var thumbnail := DesignThumbnail.new()
	thumbnail.custom_minimum_size = Vector2(150, 86)
	thumbnail.set_record(record)
	row.add_child(thumbnail)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)
	var name_row := HBoxContainer.new()
	info.add_child(name_row)
	var name_label := _label(str(record.get("name", design_id)), 15, UiKit.COL_TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_row.add_child(name_label)
	if bool(record.get("is_stock", false)):
		name_row.add_child(_badge("STOCK", UiKit.COL_ACCENT, UiKit.COL_ACCENT_DARK))
	var badge_color := UiKit.COL_GOOD
	var badge_bg := UiKit.token("ui.badge.good.bg")
	var badge_text := "OK"
	if status == "warning":
		badge_color = UiKit.COL_WARN
		badge_bg = UiKit.token("ui.badge.warn.bg")
		badge_text = "WARN"
	elif status == "blocked":
		badge_color = UiKit.COL_DANGER
		badge_bg = UiKit.token("ui.badge.danger.bg")
		badge_text = "BLOCKED"
	name_row.add_child(_badge(badge_text, badge_color, badge_bg))
	var hull: Dictionary = Catalog.get_hull(str(record.get("hull_class", "")))
	info.add_child(_label(str(hull.get("name", record.get("hull_class", ""))), 11, UiKit.COL_MUTED))
	var stats: Dictionary = state.get("stats", {})
	if stats.is_empty():
		stats = RosterStore.get_design_evaluation(design_id).get("stats", {})
	info.add_child(_label("Mass %.1f t  |  Cost %d cr  |  TWR %.2f  |  DPS %.1f" % [float(stats.get("mass", 0.0)), int(stats.get("cost", 0)), float(stats.get("twr", 0.0)), float(stats.get("weapon_dps", 0.0))], 11, UiKit.COL_TEXT))
	var connectivity: Dictionary = stats.get("connectivity", {})
	var warning_count := int(connectivity.get("warning_count", 0))
	info.add_child(_label("Delta-v %.0f m/s  |  Fuel %.1f / %.1f t  |  %s" % [
		float(stats.get("delta_v", 0.0)),
		float(stats.get("usable_fuel", 0.0)),
		float(stats.get("fuel_capacity", 0.0)),
		"Links OK" if warning_count == 0 else "%d link warning(s)" % warning_count
	], 10, UiKit.COL_GOOD if warning_count == 0 else UiKit.COL_WARN))
	var issue_parts := PackedStringArray()
	for raw_error in state.get("blocking_errors", []):
		issue_parts.append("ERROR: %s" % str(raw_error))
	for raw_warning in state.get("warnings", []):
		issue_parts.append("WARN: %s" % str(raw_warning))
	if not issue_parts.is_empty():
		var issue_label := _label("\n".join(issue_parts), 10, UiKit.COL_DANGER if status == "blocked" else UiKit.COL_WARN)
		issue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(issue_label)
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 4)
	row.add_child(controls)
	var up_button := Button.new()
	up_button.text = "UP"
	up_button.disabled = is_stock or index == 0
	up_button.pressed.connect(_move_slot.bind(index, -1))
	controls.add_child(up_button)
	var down_button := Button.new()
	down_button.text = "DOWN"
	down_button.disabled = is_stock or index >= int(_fleet.get("slot_count", 0)) - 1
	down_button.pressed.connect(_move_slot.bind(index, 1))
	controls.add_child(down_button)
	var remove_button := Button.new()
	remove_button.text = "REMOVE"
	remove_button.disabled = is_stock
	remove_button.pressed.connect(_remove_slot.bind(index))
	controls.add_child(remove_button)
	_ignore_mouse_for_non_buttons(row)
	return card

func _ignore_mouse_for_non_buttons(node: Node) -> void:
	for child in node.get_children():
		if child is BaseButton or child is LineEdit or child is TextEdit:
			continue
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_mouse_for_non_buttons(child)

func _on_slot_card_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			_selected_slot_index = index
			_refresh_slots()
			_set_status("Slot %d selected. Click a library design to place or replace it." % (index + 1), UiKit.COL_ACCENT)

func _on_slot_add_pressed(index: int) -> void:
	_selected_slot_index = index
	_refresh_slots()
	_design_list.focus_search()
	_set_status("Slot %d selected. Choose a design from the library." % (index + 1), UiKit.COL_ACCENT)

func _on_design_chosen(design_id: String) -> void:
	if _fleet.is_empty():
		return
	if _is_current_stock():
		_set_status("Stock fleets are read-only. Duplicate to edit.", UiKit.COL_WARN)
		return
	var slot_count := int(_fleet.get("slot_count", 0))
	var slots: Array = _fleet.get("slots", [])
	while slots.size() < slot_count:
		slots.append(null)
	var target := _selected_slot_index
	var auto_filled := false
	if target < 0 or target >= slot_count:
		target = -1
		for index in range(slot_count):
			if slots[index] == null or str(slots[index]).strip_edges().is_empty():
				target = index
				auto_filled = true
				break
	if target < 0:
		_set_status("All slots are filled. Select a slot to replace its design.", UiKit.COL_WARN)
		return
	slots[target] = design_id
	_fleet["slots"] = slots
	_selected_slot_index = -1 if auto_filled else target
	_set_dirty(true)
	_refresh_slots()
	_refresh_summary_and_validation()
	_set_status("Slot %d set to '%s'." % [target + 1, str(RosterStore.get_design_record(design_id).get("name", design_id))], UiKit.COL_ACCENT)

func _move_slot(index: int, delta: int) -> void:
	if _is_current_stock():
		return
	var slot_count := int(_fleet.get("slot_count", 0))
	var target := index + delta
	if index < 0 or index >= slot_count or target < 0 or target >= slot_count:
		return
	var slots: Array = _fleet.get("slots", [])
	while slots.size() < slot_count:
		slots.append(null)
	var moved = slots[index]
	slots[index] = slots[target]
	slots[target] = moved
	_fleet["slots"] = slots
	_selected_slot_index = target
	_set_dirty(true)
	_refresh_slots()
	_refresh_summary_and_validation()
	_set_status("Reordered slot %d to slot %d." % [index + 1, target + 1], UiKit.COL_ACCENT)

func _remove_slot(index: int) -> void:
	if _is_current_stock():
		return
	var slot_count := int(_fleet.get("slot_count", 0))
	if index < 0 or index >= slot_count:
		return
	var slots: Array = _fleet.get("slots", [])
	while slots.size() < slot_count:
		slots.append(null)
	slots[index] = null
	_fleet["slots"] = slots
	_selected_slot_index = index
	_set_dirty(true)
	_refresh_slots()
	_refresh_summary_and_validation()
	_set_status("Slot %d cleared." % (index + 1), UiKit.COL_ACCENT)

func _set_dirty(value: bool) -> void:
	_dirty = value
	if not _is_current_stock():
		_save_button.disabled = not _dirty
	if _dirty:
		_status_label.text = "Unsaved changes."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)

func _on_name_changed(new_text: String) -> void:
	if _syncing or _fleet.is_empty() or _is_current_stock():
		return
	_fleet["name"] = new_text
	_set_dirty(true)

func _on_notes_changed() -> void:
	if _syncing or _fleet.is_empty() or _is_current_stock():
		return
	_fleet["notes"] = _notes_edit.text
	_set_dirty(true)

func _save_current_fleet() -> bool:
	if _fleet.is_empty():
		return false
	if _is_current_stock():
		_set_status("Stock fleets are read-only. Duplicate to edit.", UiKit.COL_WARN)
		return false
	var resolved_name := str(_fleet.get("name", "")).strip_edges()
	if resolved_name.is_empty():
		resolved_name = "Unnamed Fleet"
	_fleet["name"] = resolved_name
	if _current_fleet_id.is_empty():
		var created := RosterStore.create_fleet(resolved_name, int(_fleet.get("slot_count", 0)))
		if created.is_empty():
			_set_status(RosterStore.last_error, UiKit.COL_DANGER)
			return false
		_current_fleet_id = str(created.get("id", ""))
	if not RosterStore.update_fleet_record(_current_fleet_id, _fleet):
		_set_status(RosterStore.last_error, UiKit.COL_DANGER)
		return false
	var stored := RosterStore.get_fleet_record(_current_fleet_id)
	if not stored.is_empty():
		_fleet = stored.duplicate(true)
	_dirty = false
	RosterStore.remember_fleet(_current_fleet_id)
	var slot_count := int(_fleet.get("slot_count", 0))
	_set_status("Fleet saved (%dv%d)." % [slot_count, slot_count], UiKit.COL_GOOD)
	_refresh_all()
	return true

func _on_save_pressed() -> void:
	_save_current_fleet()

func _run_or_prompt(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	_pending_action = action
	_modal.open_options("Unsaved Fleet Changes", "Fleet '%s' has unsaved changes. Save them before continuing?" % str(_fleet.get("name", "Fleet")), [
		{"id": "save", "label": "Save", "primary": true},
		{"id": "discard", "label": "Discard"},
		{"id": "cancel", "label": "Cancel"}
	], func(choice: String): resolve_dirty_prompt(choice))

func resolve_dirty_prompt(choice: String) -> bool:
	if choice == "cancel":
		_pending_action = Callable()
		_refresh_fleet_picker()
		_set_status("Cancelled. Unsaved changes were kept.", UiKit.COL_WARN)
		return false
	if choice == "save":
		if not _save_current_fleet():
			_pending_action = Callable()
			_refresh_fleet_picker()
			return false
	elif choice == "discard":
		var stored := RosterStore.get_fleet_record(_current_fleet_id)
		_fleet = stored.duplicate(true)
		_dirty = false
		_selected_slot_index = -1
		_refresh_all()
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()
		return true
	return false

func _on_fleet_picker_selected(index: int) -> void:
	if _syncing or index < 0 or index >= _fleet_picker.item_count:
		return
	var fleet_id := str(_fleet_picker.get_item_metadata(index))
	if fleet_id == _current_fleet_id:
		return
	_run_or_prompt(func(): _load_fleet(fleet_id))

func _on_new_fleet_pressed() -> void:
	_run_or_prompt(func(): _open_new_fleet_dialog())

func _open_new_fleet_dialog() -> void:
	var options: Array[Dictionary] = [{"id": "cancel", "label": "Cancel"}]
	for raw_size in RosterStore.supported_mode_sizes():
		var size := int(raw_size)
		options.append({"id": "size:%d" % size, "label": RosterStore.mode_description(size), "primary": true})
	_modal.open_options("New Fleet", "Choose a battle size. A fleet's slot count defines the mode size it can deploy in.", options, func(option_id: String):
		if not option_id.begins_with("size:"):
			return
		var size := int(option_id.substr(5))
		var record := RosterStore.create_fleet("", size)
		if record.is_empty():
			_set_status(RosterStore.last_error, UiKit.COL_DANGER)
			return
		_load_fleet(str(record.get("id", "")))
		_set_status("Created a new %dv%d fleet: %s" % [size, size, str(record.get("name", ""))], UiKit.COL_GOOD)
	)

func _on_duplicate_fleet_pressed() -> void:
	if _current_fleet_id.is_empty():
		return
	_run_or_prompt(func(): _duplicate_fleet_now())

func _duplicate_fleet_now() -> void:
	var record := RosterStore.duplicate_fleet(_current_fleet_id)
	if record.is_empty():
		_set_status(RosterStore.last_error, UiKit.COL_DANGER)
		return
	_load_fleet(str(record.get("id", "")))
	_set_status("Duplicated as '%s' (slot references copied, designs shared)." % str(record.get("name", "")), UiKit.COL_GOOD)

func _on_rename_fleet_pressed() -> void:
	if _fleet.is_empty():
		return
	if _is_current_stock():
		_modal.open_options("Stock Fleet Protected", "Stock fleets are read-only. Duplicate one to rename and edit it.", [{"id": "ok", "label": "OK", "primary": true}], Callable())
		return
	_modal.open_text("Rename Fleet", "Enter a new fleet name. The fleet ID (%s) stays stable." % _current_fleet_id, str(_fleet.get("name", "")), false, "RENAME", func(text: String):
		var resolved := text.strip_edges()
		if resolved.is_empty():
			_set_status("Fleet name cannot be empty.", UiKit.COL_DANGER)
			return
		_fleet["name"] = resolved
		_syncing = true
		_name_edit.text = resolved
		_syncing = false
		_set_dirty(true)
	)

func _on_delete_fleet_pressed() -> void:
	if _fleet.is_empty():
		return
	if _is_current_stock():
		_modal.open_options("Stock Fleet Protected", "Stock fleets cannot be deleted. Duplicate one to edit or remove it.", [{"id": "ok", "label": "OK", "primary": true}], Callable())
		return
	var fleet_name := str(_fleet.get("name", "Fleet"))
	var delete_callback := func(option_id: String):
		if option_id != "confirm":
			return
		var result := RosterStore.delete_fleet(_current_fleet_id)
		if not bool(result.get("ok", false)):
			_set_status(str(result.get("message", "Delete failed.")), UiKit.COL_DANGER)
			return
		var next_id := RosterStore.get_last_fleet_id()
		if next_id.is_empty() or next_id == _current_fleet_id:
			var all := RosterStore.all_fleets()
			next_id = str(all[0].get("id", "")) if not all.is_empty() else ""
		_current_fleet_id = ""
		if not next_id.is_empty():
			_load_fleet(next_id)
		else:
			_fleet = {}
			_refresh_all()
		_set_status("Deleted fleet '%s'." % fleet_name, UiKit.COL_GOOD)
	_modal.open_confirm("Delete Fleet", "Delete '%s'?\n\nDesigns referenced by this fleet are not deleted." % fleet_name, "DELETE", delete_callback, "CANCEL", true)

func _on_favorite_fleet_pressed() -> void:
	if _current_fleet_id.is_empty():
		return
	if RosterStore.toggle_favorite_fleet(_current_fleet_id):
		var record := RosterStore.get_fleet_record(_current_fleet_id)
		_fleet["favorite"] = bool(record.get("favorite", false))
		_refresh_fleet_picker()
		_favorite_button.text = "FAVORITE" if not bool(_fleet.get("favorite", false)) else "UNFAVORITE"

func _on_deploy_pressed() -> void:
	if _fleet.is_empty():
		return
	var validation := RosterStore.validate_fleet(_fleet)
	if not bool(validation.get("valid", false)):
		_refresh_summary_and_validation()
		_set_status("Fleet is blocked: resolve validation errors before deploying.", UiKit.COL_DANGER)
		return
	if _is_current_stock() or not _dirty:
		deploy_requested.emit(_current_fleet_id)
		return
	var deploy_action := func():
		var stored_validation := RosterStore.validate_fleet(_current_fleet_id)
		if bool(stored_validation.get("valid", false)):
			deploy_requested.emit(_current_fleet_id)
		else:
			_set_status("Saved fleet is blocked: resolve validation errors before deploying.", UiKit.COL_DANGER)
	_pending_action = deploy_action
	_modal.open_options("Deploy Unsaved Fleet", "Save changes to '%s' before deploying?" % str(_fleet.get("name", "Fleet")), [
		{"id": "save", "label": "Save", "primary": true},
		{"id": "discard", "label": "Discard"},
		{"id": "cancel", "label": "Cancel"}
	], func(choice: String): resolve_dirty_prompt(choice))

func _on_new_design_from_library_pressed() -> void:
	var options: Array[Dictionary] = [{"id": "cancel", "label": "Cancel"}]
	for hull_id in Catalog.hull_order:
		var hull: Dictionary = Catalog.get_hull(hull_id)
		options.append({"id": "hull:%s" % str(hull_id), "label": str(hull.get("name", hull_id)).to_upper(), "primary": true})
	_modal.open_options("New Design", "Create a new design from the default frame for a hull class and place it in the selected slot.", options, func(option_id: String):
		if not option_id.begins_with("hull:"):
			return
		var record := RosterStore.create_design(option_id.substr(5))
		if record.is_empty():
			_set_status(RosterStore.last_error, UiKit.COL_DANGER)
			return
		_design_list.refresh("")
		_on_design_chosen(str(record.get("id", "")))
	)

func _on_back_pressed() -> void:
	_run_or_prompt(func(): back_requested.emit())

func _refresh_summary_and_validation() -> void:
	var validation: Dictionary = RosterStore.validate_fleet(_fleet) if not _fleet.is_empty() else {"valid": false, "blocking_errors": [], "warnings": [], "slots": [], "mode_size": 0}
	var summary: Dictionary = RosterStore.get_fleet_summary(_fleet) if not _fleet.is_empty() else {}
	_set_summary("mass", "%.1f t" % float(summary.get("total_mass", 0.0)))
	_set_summary("cost", "%d cr" % int(summary.get("total_cost", 0)))
	_set_summary("dps", "%.1f" % float(summary.get("total_dps", 0.0)))
	_set_summary("crew", "%d" % int(summary.get("total_crew", 0)))
	_set_summary("delta_v", "%.0f / %.0f m/s" % [float(summary.get("average_delta_v", 0.0)), float(summary.get("min_delta_v", 0.0))])
	_set_summary("fuel", "%.1f / %.1f t" % [float(summary.get("total_usable_fuel", 0.0)), float(summary.get("total_fuel_capacity", 0.0))])
	var blocked_links := int(summary.get("total_blocked_links", 0))
	_set_summary("connectivity", "%d / %d%s" % [
		int(summary.get("connected_ships", 0)), int(summary.get("ship_count", 0)),
		" | %d blocked" % blocked_links if blocked_links > 0 else ""
	])
	for child in _validation_box.get_children():
		_validation_box.remove_child(child)
		child.queue_free()
	var blocking: Array = validation.get("blocking_errors", [])
	var warnings: Array = validation.get("warnings", [])
	if blocking.is_empty() and warnings.is_empty():
		_validation_box.add_child(_wrapped_label("Fleet is deployable: no blocking issues.", 12, UiKit.COL_GOOD))
	for raw_error in blocking:
		_validation_box.add_child(_wrapped_label("BLOCKED: %s" % str(raw_error), 12, UiKit.COL_DANGER))
	for raw_warning in warnings:
		_validation_box.add_child(_wrapped_label("WARN: %s" % str(raw_warning), 12, UiKit.COL_WARN))
	var interior_open := int(summary.get("interior_open_count", 0))
	var interior_acknowledged := int(summary.get("interior_acknowledged_count", 0))
	if interior_open > 0 or interior_acknowledged > 0:
		_validation_box.add_child(_wrapped_label("Interior work orders: %d open · %d acknowledged" % [interior_open, interior_acknowledged], 12, UiKit.COL_WARN if interior_open > 0 else UiKit.COL_GOOD))
	var slot_count := int(_fleet.get("slot_count", 0))
	if slot_count > 0:
		_mode_label.text = "%dv%d  |  %s" % [slot_count, slot_count, RosterStore.mode_description(slot_count)]
	else:
		_mode_label.text = ""
	_deploy_button.disabled = _fleet.is_empty() or not bool(validation.get("valid", false))

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _modal != null and _modal.is_open():
		return
	var key_event: InputEventKey = event
	if key_event.keycode == KEY_ESCAPE:
		_on_back_pressed()
		get_viewport().set_input_as_handled()
	elif key_event.ctrl_pressed and key_event.keycode == KEY_S:
		if not _is_current_stock():
			_save_current_fleet()
		get_viewport().set_input_as_handled()
	elif key_event.keycode == KEY_F2 and not _is_current_stock():
		_on_rename_fleet_pressed()
		get_viewport().set_input_as_handled()

func _set_summary(key: String, text: String) -> void:
	var label: Label = _summary_labels.get(key)
	if label != null:
		label.text = text

func _set_status(text: String, color: Color) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)

func _badge(text: String, color: Color, bg: Color) -> Label:
	var label := _label(text, 10, color)
	UiKit.apply_variation(label, UiKit.badge_variation(color))
	return label

func _style_primary(button: Button) -> void:
	UiKit.apply_variation(button, "PrimaryButton")

func _wrapped_label(text: String, font_size: int, color: Color) -> Label:
	var label := _label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
