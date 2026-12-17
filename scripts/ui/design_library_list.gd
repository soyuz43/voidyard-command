class_name DesignLibraryList
extends VBoxContainer

signal design_chosen(design_id: String)
signal new_design_requested

var _search_edit: LineEdit
var _hull_filter: OptionButton
var _favorite_only: CheckBox
var _scroll: ScrollContainer
var _list_box: VBoxContainer
var _empty_label: Label
var _empty_new_button: Button
var _active_design_id: String = ""
var _active_card: Control = null
var _built: bool = false

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_ensure_ui()
	refresh("")

func _ensure_ui() -> void:
	if _built:
		return
	_built = true
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search designs..."
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(_text): refresh(_active_design_id))
	add_child(_search_edit)
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 5)
	add_child(filter_row)
	_hull_filter = OptionButton.new()
	_hull_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hull_filter.fit_to_longest_item = false
	_hull_filter.clip_text = true
	_hull_filter.custom_minimum_size.x = 130.0
	_hull_filter.add_item("All hulls")
	_hull_filter.set_item_metadata(0, "")
	for hull_id in Catalog.hull_order:
		var hull: Dictionary = Catalog.get_hull(hull_id)
		var index := _hull_filter.item_count
		_hull_filter.add_item(str(hull.get("name", hull_id)))
		_hull_filter.set_item_metadata(index, str(hull_id))
	_hull_filter.item_selected.connect(func(_index): refresh(_active_design_id))
	filter_row.add_child(_hull_filter)
	_favorite_only = CheckBox.new()
	_favorite_only.text = "Favorites"
	_favorite_only.toggled.connect(func(_pressed): refresh(_active_design_id))
	filter_row.add_child(_favorite_only)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list_box)
	_empty_label = Label.new()
	_empty_label.text = "No designs match the current filters."
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	add_child(_empty_label)
	_empty_new_button = Button.new()
	_empty_new_button.text = "NEW DESIGN"
	_empty_new_button.pressed.connect(func(): new_design_requested.emit())
	add_child(_empty_new_button)

func focus_search() -> void:
	_ensure_ui()
	if _search_edit.is_inside_tree():
		_search_edit.grab_focus.call_deferred()

func refresh(active_design_id: String = "") -> void:
	_ensure_ui()
	_active_design_id = active_design_id
	for child in _list_box.get_children():
		_list_box.remove_child(child)
		child.queue_free()
	_active_card = null
	var records := get_filtered_records()
	for record in records:
		var card := DesignCard.new()
		_list_box.add_child(card)
		var is_active := str(record.get("id", "")) == active_design_id
		card.configure(record, true, false, is_active)
		if is_active:
			_active_card = card
		card.card_pressed.connect(func(design_id): design_chosen.emit(design_id))
	var empty := records.is_empty()
	_empty_label.visible = empty
	_empty_new_button.visible = empty
	if _active_card != null:
		call_deferred("_reveal_active")

func _reveal_active() -> void:
	if _scroll != null and _active_card != null and is_instance_valid(_active_card) and _active_card.is_inside_tree():
		_scroll.ensure_control_visible(_active_card)

func get_filtered_records() -> Array[Dictionary]:
	var query := _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var hull_id := ""
	if _hull_filter != null and _hull_filter.selected >= 0:
		hull_id = str(_hull_filter.get_item_metadata(_hull_filter.selected))
	var favorites_only := _favorite_only != null and _favorite_only.button_pressed
	var result: Array[Dictionary] = []
	for record in RosterStore.all_designs():
		var name := str(record.get("name", ""))
		var matches_query := query.is_empty() or name.to_lower().contains(query)
		if not matches_query:
			for raw_tag in record.get("tags", []):
				if str(raw_tag).to_lower().contains(query):
					matches_query = true
					break
		if not matches_query:
			continue
		if not hull_id.is_empty() and str(record.get("hull_class", "")) != hull_id:
			continue
		if favorites_only and not bool(record.get("favorite", false)):
			continue
		result.append(record)
	result.sort_custom(func(first, second):
		var first_fav := bool(first.get("favorite", false))
		var second_fav := bool(second.get("favorite", false))
		if first_fav != second_fav:
			return first_fav
		return str(first.get("name", "")).to_lower() < str(second.get("name", "")).to_lower()
	)
	return result

func set_active(design_id: String) -> void:
	refresh(design_id)
