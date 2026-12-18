extends Control

signal edit_design_requested(design_id: String)
signal test_sortie_requested(design_id: String)
signal close_requested

const SORT_OPTIONS := [
	["name", "Sort: Name"],
	["hull", "Sort: Hull Class"],
	["modified", "Sort: Modified"],
	["cost", "Sort: Cost"],
	["favorite", "Sort: Favorite"]
]

var _search_edit: LineEdit
var _hull_filter: OptionButton
var _favorite_only: CheckBox
var _sort_option: OptionButton
var _grid: GridContainer
var _grid_scroll: ScrollContainer
var _empty_box: VBoxContainer
var _status_label: Label
var _active_label: Label
var _compare_button: Button
var _compare_status_label: Label
var _notes_button: Button
var _tags_button: Button
var _rename_button: Button
var _duplicate_button: Button
var _delete_button: Button
var _favorite_button: Button
var _compare_overlay: ColorRect
var _compare_content: VBoxContainer
var _compare_title: Label
var _compare_open: bool = false
var _modal: ModalDialog
var _starter_modal: StarterTemplateModal
var _compare_ids: Array[String] = []
var _active_design_id: String = ""
var _cards: Dictionary = {}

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
	_build_filter_bar(page)
	_build_active_bar(page)
	_build_grid_area(page)
	_modal = ModalDialog.new()
	add_child(_modal)
	_starter_modal = StarterTemplateModal.new()
	add_child(_starter_modal)
	_starter_modal.template_created.connect(_on_starter_template_created)
	_build_compare_overlay()

func _build_header(page: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 48
	header.add_theme_constant_override("separation", 10)
	page.add_child(header)
	var back_button := Button.new()
	back_button.text = "< BACK"
	back_button.custom_minimum_size.x = 100
	back_button.pressed.connect(_on_close_pressed)
	header.add_child(back_button)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)
	title_box.add_child(_label("DESIGN LIBRARY", 24, UiKit.COL_TEXT))
	title_box.add_child(_label("BROWSE, COMPARE, AND MANAGE SAVED CAPITAL SHIP DESIGNS", 11, UiKit.COL_MUTED))
	_status_label = _label("Ready.", 12, UiKit.COL_MUTED)
	_status_label.custom_minimum_size.x = 220
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_status_label)
	var new_button := Button.new()
	new_button.text = "NEW DESIGN"
	new_button.pressed.connect(_on_new_design_pressed)
	header.add_child(new_button)
	_compare_button = Button.new()
	_compare_button.text = "COMPARE (0/3)"
	_compare_button.pressed.connect(_on_compare_pressed)
	header.add_child(_compare_button)

func _build_filter_bar(page: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	page.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search designs by name or tag..."
	_search_edit.clear_button_enabled = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_changed.connect(func(_text): refresh())
	row.add_child(_search_edit)
	_hull_filter = OptionButton.new()
	_hull_filter.add_item("All hulls")
	_hull_filter.set_item_metadata(0, "")
	for hull_id in Catalog.hull_order:
		var hull: Dictionary = Catalog.get_hull(hull_id)
		var index := _hull_filter.item_count
		_hull_filter.add_item(str(hull.get("name", hull_id)))
		_hull_filter.set_item_metadata(index, str(hull_id))
	_hull_filter.item_selected.connect(func(_index): refresh())
	row.add_child(_hull_filter)
	_favorite_only = CheckBox.new()
	_favorite_only.text = "Favorites only"
	_favorite_only.toggled.connect(func(_pressed): refresh())
	row.add_child(_favorite_only)
	_sort_option = OptionButton.new()
	for entry in SORT_OPTIONS:
		var sort_index := _sort_option.item_count
		_sort_option.add_item(str(entry[1]))
		_sort_option.set_item_metadata(sort_index, str(entry[0]))
	_sort_option.item_selected.connect(func(_index): refresh())
	row.add_child(_sort_option)

func _build_active_bar(page: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	page.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	_active_label = _label("SELECT A DESIGN CARD FOR ACTIONS", 12, UiKit.COL_MUTED)
	_active_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_label.clip_text = true
	row.add_child(_active_label)
	_notes_button = _small_action("EDIT NOTES", _on_edit_notes_pressed)
	row.add_child(_notes_button)
	_tags_button = _small_action("EDIT TAGS", _on_edit_tags_pressed)
	row.add_child(_tags_button)
	_rename_button = _small_action("RENAME [F2]", _on_rename_active_pressed)
	row.add_child(_rename_button)
	_duplicate_button = _small_action("DUPLICATE [CTRL+D]", _on_duplicate_active_pressed)
	row.add_child(_duplicate_button)
	_delete_button = _small_action("DELETE [DEL]", _on_delete_active_pressed)
	row.add_child(_delete_button)
	_favorite_button = _small_action("FAVORITE", _on_favorite_active_pressed)
	row.add_child(_favorite_button)
	_compare_status_label = _label("Compare: select 2-3 designs with COMPARE.", 11, UiKit.COL_MUTED)
	page.add_child(_compare_status_label)

func _build_grid_area(page: VBoxContainer) -> void:
	_grid_scroll = ScrollContainer.new()
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_grid_scroll)
	var content_holder := VBoxContainer.new()
	content_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_scroll.add_child(content_holder)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	content_holder.add_child(_grid)
	_empty_box = VBoxContainer.new()
	_empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_box.add_theme_constant_override("separation", 12)
	content_holder.add_child(_empty_box)
	var empty_title := _label("NO DESIGNS MATCH THE CURRENT FILTERS", 20, UiKit.COL_TEXT)
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_box.add_child(empty_title)
	var empty_hint := _label("Start a new design or duplicate a stock design to begin building your library.", 13, UiKit.COL_MUTED)
	empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_box.add_child(empty_hint)
	var empty_button := Button.new()
	empty_button.text = "NEW DESIGN"
	empty_button.custom_minimum_size = Vector2(200, 44)
	empty_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	empty_button.pressed.connect(_on_new_design_pressed)
	_empty_box.add_child(empty_button)

func _build_compare_overlay() -> void:
	_compare_overlay = ColorRect.new()
	_compare_overlay.color = UiKit.token("ui.overlay.heavy")
	_compare_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_compare_overlay.visible = false
	_compare_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_compare_overlay.z_index = 50
	add_child(_compare_overlay)
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 44)
	outer.add_theme_constant_override("margin_right", 44)
	outer.add_theme_constant_override("margin_top", 34)
	outer.add_theme_constant_override("margin_bottom", 34)
	_compare_overlay.add_child(outer)
	var panel := PanelContainer.new()
	outer.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	_compare_title = _label("DESIGN COMPARISON", 24, UiKit.COL_ACCENT)
	_compare_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_compare_title)
	var close_button := Button.new()
	close_button.text = "CLOSE [ESC]"
	close_button.pressed.connect(_close_compare)
	header.add_child(close_button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_compare_content = VBoxContainer.new()
	_compare_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compare_content.add_theme_constant_override("separation", 10)
	scroll.add_child(_compare_content)

func refresh() -> void:
	if _grid == null:
		return
	var records := _filtered_sorted_records()
	var valid_ids: Dictionary = {}
	for record in records:
		valid_ids[str(record.get("id", ""))] = true
	var kept_compare: Array[String] = []
	for compare_id in _compare_ids:
		if RosterStore.has_design(compare_id):
			kept_compare.append(compare_id)
	_compare_ids = kept_compare
	if not _active_design_id.is_empty() and not RosterStore.has_design(_active_design_id):
		_active_design_id = ""
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_cards.clear()
	for record in records:
		var record_id := str(record.get("id", ""))
		var card := DesignCard.new()
		_grid.add_child(card)
		card.configure(record, false, _compare_ids.has(record_id), record_id == _active_design_id)
		card.card_pressed.connect(_on_card_pressed)
		card.edit_requested.connect(_on_edit_requested)
		card.duplicate_requested.connect(_on_duplicate_requested)
		card.rename_requested.connect(_on_rename_requested)
		card.delete_requested.connect(_on_delete_requested)
		card.favorite_requested.connect(_on_favorite_requested)
		card.compare_toggled.connect(_on_compare_toggled)
		card.test_sortie_requested.connect(_on_test_sortie_requested)
		_cards[record_id] = card
	_grid.visible = not records.is_empty()
	_empty_box.visible = records.is_empty()
	_update_action_bar()
	_update_compare_status()

func _filtered_sorted_records() -> Array[Dictionary]:
	var query := _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var hull_id := str(_hull_filter.get_item_metadata(_hull_filter.selected)) if _hull_filter != null and _hull_filter.selected >= 0 else ""
	var favorites_only := _favorite_only != null and _favorite_only.button_pressed
	var sort_key := str(_sort_option.get_item_metadata(_sort_option.selected)) if _sort_option != null and _sort_option.selected >= 0 else "name"
	var result: Array[Dictionary] = []
	for record in RosterStore.all_designs():
		var matches := query.is_empty() or str(record.get("name", "")).to_lower().contains(query)
		if not matches:
			for raw_tag in record.get("tags", []):
				if str(raw_tag).to_lower().contains(query):
					matches = true
					break
		if not matches:
			continue
		if not hull_id.is_empty() and str(record.get("hull_class", "")) != hull_id:
			continue
		if favorites_only and not bool(record.get("favorite", false)):
			continue
		result.append(record)
	result.sort_custom(func(first, second): return _compare_records(first, second, sort_key))
	return result

func _compare_records(first: Dictionary, second: Dictionary, sort_key: String) -> bool:
	var first_stock := bool(first.get("is_stock", false))
	var second_stock := bool(second.get("is_stock", false))
	if first_stock != second_stock:
		return first_stock
	match sort_key:
		"hull":
			var first_hull := str(first.get("hull_class", ""))
			var second_hull := str(second.get("hull_class", ""))
			if first_hull != second_hull:
				return first_hull < second_hull
		"modified":
			var first_time := str(first.get("updated_at", ""))
			var second_time := str(second.get("updated_at", ""))
			if first_time != second_time:
				return first_time > second_time
		"cost":
			var first_cost := float(RosterStore.get_design_evaluation(str(first.get("id", ""))).get("stats", {}).get("cost", 0.0))
			var second_cost := float(RosterStore.get_design_evaluation(str(second.get("id", ""))).get("stats", {}).get("cost", 0.0))
			if first_cost != second_cost:
				return first_cost > second_cost
		"favorite":
			var first_fav := bool(first.get("favorite", false))
			var second_fav := bool(second.get("favorite", false))
			if first_fav != second_fav:
				return first_fav
	return str(first.get("name", "")).to_lower() < str(second.get("name", "")).to_lower()

func _update_action_bar() -> void:
	var record := RosterStore.get_design_record(_active_design_id)
	var has_active := not record.is_empty()
	var is_stock := bool(record.get("is_stock", false))
	if has_active:
		_active_label.text = "ACTIVE: %s%s" % [str(record.get("name", "Unnamed")), " (STOCK READ-ONLY)" if is_stock else ""]
		_active_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	else:
		_active_label.text = "SELECT A DESIGN CARD FOR ACTIONS"
		_active_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	_notes_button.disabled = not has_active or is_stock
	_tags_button.disabled = not has_active or is_stock
	_rename_button.disabled = not has_active or is_stock
	_duplicate_button.disabled = not has_active
	_delete_button.disabled = not has_active or is_stock
	_favorite_button.disabled = not has_active
	_favorite_button.text = "UNFAVORITE" if has_active and bool(record.get("favorite", false)) else "FAVORITE"

func _update_compare_status() -> void:
	_compare_button.text = "COMPARE (%d/3)" % _compare_ids.size()
	_compare_button.disabled = _compare_ids.size() < 2
	if _compare_ids.size() < 2:
		_compare_status_label.text = "Compare: select 2-3 designs with COMPARE."
	else:
		var names := PackedStringArray()
		for compare_id in _compare_ids:
			names.append(str(RosterStore.get_design_record(compare_id).get("name", compare_id)))
		_compare_status_label.text = "Compare queue: %s  |  Press COMPARE to open the side-by-side table." % " vs ".join(names)

func _on_card_pressed(design_id: String) -> void:
	_active_design_id = design_id
	for id in _cards.keys():
		var card: DesignCard = _cards[id]
		card.set_active(str(id) == _active_design_id)
	_update_action_bar()

func _on_edit_requested(design_id: String) -> void:
	if RosterStore.has_design(design_id):
		_active_design_id = design_id
		edit_design_requested.emit(design_id)

func _on_test_sortie_requested(design_id: String) -> void:
	if RosterStore.has_design(design_id):
		_active_design_id = design_id
		test_sortie_requested.emit(design_id)

func _on_duplicate_requested(design_id: String) -> void:
	var record := RosterStore.duplicate_design(design_id)
	if record.is_empty():
		_set_status(RosterStore.last_error, UiKit.COL_DANGER)
		return
	_active_design_id = str(record.get("id", ""))
	refresh()
	_set_status("Duplicated as '%s' (new ID %s)." % [str(record.get("name", "")), _active_design_id], UiKit.COL_GOOD)

func _on_rename_requested(design_id: String) -> void:
	var record := RosterStore.get_design_record(design_id)
	if record.is_empty():
		return
	if bool(record.get("is_stock", false)):
		_set_status("Stock designs are read-only. Duplicate to edit.", UiKit.COL_WARN)
		return
	_modal.open_text("Rename Design", "Enter a new name. The design ID (%s) stays stable." % design_id, str(record.get("name", "")), false, "RENAME", func(text: String):
		if RosterStore.rename_design(design_id, text):
			_active_design_id = design_id
			refresh()
			_set_status("Renamed to '%s'." % text.strip_edges(), UiKit.COL_GOOD)
		else:
			_set_status("Rename failed: name cannot be empty.", UiKit.COL_DANGER)
	)

func _on_delete_requested(design_id: String) -> void:
	var record := RosterStore.get_design_record(design_id)
	if record.is_empty():
		return
	if bool(record.get("is_stock", false)):
		_modal.open_options("Stock Design Protected", "Stock designs cannot be deleted. Duplicate one to create an editable copy.", [{"id": "ok", "label": "OK", "primary": true}], Callable())
		return
	var design_name := str(record.get("name", design_id))
	var referencing := RosterStore.get_fleets_referencing_design(design_id)
	if not referencing.is_empty():
		var fleet_names := PackedStringArray()
		for raw_fleet in referencing:
			fleet_names.append(str((raw_fleet as Dictionary).get("name", "Unnamed Fleet")))
		var message := "'%s' is referenced by fleet(s): %s.\n\nRemove it from those fleets (leaving empty slots) and delete, or cancel." % [design_name, ", ".join(fleet_names)]
		_modal.open_options("Design In Use", message, [
			{"id": "cancel", "label": "Cancel"},
			{"id": "remove_and_delete", "label": "Remove from fleets and delete", "destructive": true}
		], func(option_id: String):
			if option_id == "remove_and_delete":
				var removed := RosterStore.delete_design_and_remove_from_fleets(design_id)
				if bool(removed.get("ok", false)):
					_after_design_deleted(design_id)
					_set_status("Removed '%s' from %s and deleted it." % [design_name, ", ".join(removed.get("changed_fleets", []))], UiKit.COL_GOOD)
				else:
					_set_status(str(removed.get("message", "Delete failed.")), UiKit.COL_DANGER)
		)
		return
	_modal.open_confirm("Delete Design", "Delete '%s'? This cannot be undone." % design_name, "DELETE", func(option_id: String):
		if option_id != "confirm":
			return
		var result := RosterStore.delete_design(design_id)
		if bool(result.get("ok", false)):
			_after_design_deleted(design_id)
			_set_status("Deleted '%s'." % design_name, UiKit.COL_GOOD)
		else:
			_set_status(str(result.get("message", "Delete failed.")), UiKit.COL_DANGER)
	, "CANCEL", true)


func _after_design_deleted(design_id: String) -> void:
	_compare_ids.erase(design_id)
	if _active_design_id == design_id:
		_active_design_id = ""
	refresh()

func _on_favorite_requested(design_id: String) -> void:
	if RosterStore.toggle_favorite_design(design_id):
		_active_design_id = design_id
		refresh()

func _on_compare_toggled(design_id: String, selected: bool) -> void:
	if selected:
		if not _compare_ids.has(design_id):
			if _compare_ids.size() >= 3:
				_set_status("Compare supports 2-3 designs. Remove one before adding another.", UiKit.COL_WARN)
				refresh()
				return
			_compare_ids.append(design_id)
	else:
		_compare_ids.erase(design_id)
	refresh()

func _on_compare_pressed() -> void:
	if _compare_ids.size() < 2 or _compare_ids.size() > 3:
		_set_status("Select 2-3 designs to compare.", UiKit.COL_WARN)
		return
	var comparison := RosterStore.compare_designs(_compare_ids)
	if not bool(comparison.get("ok", false)):
		_set_status(str(comparison.get("error", "Comparison failed.")), UiKit.COL_DANGER)
		return
	_render_comparison(comparison)
	_compare_open = true
	_compare_overlay.visible = true

func _render_comparison(comparison: Dictionary) -> void:
	for child in _compare_content.get_children():
		_compare_content.remove_child(child)
		child.queue_free()
	var designs: Array = comparison.get("designs", [])
	_compare_title.text = "DESIGN COMPARISON  -  %d DESIGNS" % designs.size()
	var note := _label(str(comparison.get("direction_note", "")), 12, UiKit.COL_WARN)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_compare_content.add_child(note)
	var table := GridContainer.new()
	table.columns = 1 + designs.size()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_theme_constant_override("h_separation", 18)
	table.add_theme_constant_override("v_separation", 6)
	_compare_content.add_child(table)
	table.add_child(_cell("STATISTIC", 12, UiKit.COL_ACCENT))
	for raw_design in designs:
		var design: Dictionary = raw_design
		var hull: Dictionary = Catalog.get_hull(str(design.get("hull_class", "")))
		var header_box := VBoxContainer.new()
		header_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_box.add_child(_cell(str(design.get("name", "Design")), 15, UiKit.COL_TEXT))
		header_box.add_child(_label(str(hull.get("name", design.get("hull_class", ""))), 11, UiKit.COL_MUTED))
		table.add_child(header_box)
	for raw_row in comparison.get("rows", []):
		var row: Dictionary = raw_row
		var key := str(row.get("key", ""))
		var direction := "higher better" if bool(row.get("higher_is_better", true)) else "lower better"
		var label_box := VBoxContainer.new()
		label_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label_box.add_child(_label(str(row.get("label", key)), 12, UiKit.COL_TEXT))
		label_box.add_child(_label("(%s)" % direction, 10, UiKit.COL_MUTED))
		table.add_child(label_box)
		var displays: Array = row.get("displays", [])
		var deltas: Array = row.get("deltas", [])
		var verdicts: Array = row.get("verdicts", [])
		for index in range(designs.size()):
			var value_text := str(displays[index]) if index < displays.size() else "--"
			var verdict := str(verdicts[index]) if index < verdicts.size() else "even"
			var cell := VBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var color := UiKit.COL_TEXT
			if index > 0 and verdict != "base":
				color = UiKit.COL_GOOD if verdict == "better" else (UiKit.COL_DANGER if verdict == "worse" else UiKit.COL_MUTED)
			cell.add_child(_label(value_text, 13, color))
			if index > 0 and verdict != "base":
				var delta := float(deltas[index]) if index < deltas.size() else 0.0
				cell.add_child(_label(_format_delta(key, delta), 11, color))
			table.add_child(cell)

func _format_delta(key: String, delta: float) -> String:
	if key == "cost":
		return "delta %+d cr" % roundi(delta)
	if key == "twr":
		return "delta %+.3f" % delta
	if key == "power_balance" or key == "crew_used":
		return "delta %+d" % roundi(delta)
	if key == "average_accuracy":
		return "delta %+.1f%%" % (delta * 100.0)
	if key == "max_weapon_range":
		return "delta %+.0f" % delta
	if key == "mass":
		return "delta %+.1f t" % delta
	return "delta %+.1f" % delta

func _close_compare() -> void:
	_compare_open = false
	_compare_overlay.visible = false

func _on_edit_notes_pressed() -> void:
	var record := RosterStore.get_design_record(_active_design_id)
	if record.is_empty():
		return
	if bool(record.get("is_stock", false)):
		_set_status("Stock designs are read-only. Duplicate to edit.", UiKit.COL_WARN)
		return
	_modal.open_text("Edit Notes", "Free-text player annotation shown on the design card.", str(record.get("notes", "")), true, "SAVE NOTES", func(text: String):
		if RosterStore.update_design_metadata(_active_design_id, text, record.get("tags", [])):
			refresh()
			_set_status("Notes updated.", UiKit.COL_GOOD)
	)

func _on_edit_tags_pressed() -> void:
	var record := RosterStore.get_design_record(_active_design_id)
	if record.is_empty():
		return
	if bool(record.get("is_stock", false)):
		_set_status("Stock designs are read-only. Duplicate to edit.", UiKit.COL_WARN)
		return
	var initial := ", ".join(record.get("tags", [])) if record.get("tags", []) is Array else ""
	_modal.open_text("Edit Tags", "Enter comma-separated tags (for example: escort, laser, fast).", initial, false, "SAVE TAGS", func(text: String):
		var tags: Array = []
		for raw_tag in text.split(","):
			var tag_text := raw_tag.strip_edges()
			if not tag_text.is_empty():
				tags.append(tag_text)
		if RosterStore.update_design_metadata(_active_design_id, str(record.get("notes", "")), tags):
			refresh()
			_set_status("Tags updated.", UiKit.COL_GOOD)
	)

func _on_new_design_pressed() -> void:
	var last_record := RosterStore.get_design_record(RosterStore.get_last_design_id())
	_starter_modal.open(str(last_record.get("hull_class", "")), _active_design_id)

func _on_starter_template_created(option: Dictionary) -> void:
	var record: Dictionary = option.get("record", {}) if option.get("record", {}) is Dictionary else {}
	var design_id := str(record.get("id", ""))
	if design_id.is_empty():
		_set_status("Could not create the new design.", UiKit.COL_DANGER)
		return
	_active_design_id = design_id
	refresh()
	_set_status("Created '%s' from starter template." % str(record.get("name", design_id)), UiKit.COL_GOOD)
	edit_design_requested.emit(design_id)

func _on_rename_active_pressed() -> void:
	_on_rename_requested(_active_design_id)

func _on_duplicate_active_pressed() -> void:
	if not _active_design_id.is_empty():
		_on_duplicate_requested(_active_design_id)

func _on_delete_active_pressed() -> void:
	if not _active_design_id.is_empty():
		_on_delete_requested(_active_design_id)

func _on_favorite_active_pressed() -> void:
	if not _active_design_id.is_empty():
		_on_favorite_requested(_active_design_id)

func _on_close_pressed() -> void:
	close_requested.emit()

func _set_status(text: String, color: Color) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (_modal != null and _modal.is_open()) or (_starter_modal != null and _starter_modal.is_open()):
		return
	var key_event: InputEventKey = event
	if key_event.keycode == KEY_ESCAPE:
		if _compare_open:
			_close_compare()
		else:
			_on_close_pressed()
		get_viewport().set_input_as_handled()
		return
	if key_event.ctrl_pressed and key_event.keycode == KEY_S:
		RosterStore.save_designs()
		_set_status("Library saved.", UiKit.COL_GOOD)
		get_viewport().set_input_as_handled()
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return
	if key_event.ctrl_pressed and key_event.keycode == KEY_D:
		_on_duplicate_active_pressed()
		get_viewport().set_input_as_handled()
	elif key_event.keycode == KEY_F2:
		_on_rename_active_pressed()
		get_viewport().set_input_as_handled()
	elif key_event.keycode == KEY_DELETE:
		_on_delete_active_pressed()
		get_viewport().set_input_as_handled()

func _small_action(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 11)
	button.custom_minimum_size.y = 30
	button.pressed.connect(callback)
	return button

func _cell(text: String, font_size: int, color: Color) -> Label:
	return _label(text, font_size, color)

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
