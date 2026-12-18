class_name DesignCard
extends PanelContainer

signal card_pressed(design_id: String)
signal edit_requested(design_id: String)
signal duplicate_requested(design_id: String)
signal rename_requested(design_id: String)
signal delete_requested(design_id: String)
signal favorite_requested(design_id: String)
signal compare_toggled(design_id: String, selected: bool)
signal test_sortie_requested(design_id: String)

var design_id: String = ""
var record: Dictionary = {}
var compact: bool = false
var compare_selected: bool = false
var active: bool = false
var _compare_button: Button
var _test_sortie_button: Button

func configure(p_record: Dictionary, p_compact: bool = false, p_compare_selected: bool = false, p_active: bool = false) -> void:
	record = p_record
	design_id = str(record.get("id", ""))
	compact = p_compact
	compare_selected = p_compare_selected
	active = p_active
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(270, 114) if compact else Vector2(285, 340)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.apply_variation(self, _current_variation())
	if not gui_input.is_connected(_on_gui_input):
		gui_input.connect(_on_gui_input)
	_build()

func _current_variation() -> String:
	return "CardComparePanel" if compare_selected else ("CardActivePanel" if active else "CardPanel")

func _refresh_style() -> void:
	UiKit.apply_variation(self, _current_variation())
	if _compare_button != null:
		_compare_button.set_pressed_no_signal(compare_selected)
		_compare_button.text = "COMPARING" if compare_selected else "COMPARE"

func set_active(value: bool) -> void:
	active = value
	_refresh_style()

func set_compare_selected(value: bool) -> void:
	compare_selected = value
	_refresh_style()

func _build() -> void:
	var evaluation := RosterStore.get_design_evaluation(design_id)
	var stats: Dictionary = evaluation.get("stats", {})
	var badge := RosterStore.get_design_validation_badge(design_id)
	var hull: Dictionary = Catalog.get_hull(str(record.get("hull_class", "")))
	var hull_label := str(hull.get("name", record.get("hull_class", "Unknown Hull")))
	var is_stock := bool(record.get("is_stock", false))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4 if compact else 6)
	add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)
	var title := _label(str(record.get("name", "Unnamed Design")), 15 if compact else 17, UiKit.COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(title)
	var favorite_button := Button.new()
	favorite_button.text = "★" if bool(record.get("favorite", false)) else "☆"
	favorite_button.tooltip_text = "Toggle favorite"
	favorite_button.custom_minimum_size = Vector2(32, 28)
	favorite_button.add_theme_font_size_override("font_size", 18)
	favorite_button.add_theme_color_override("font_color", UiKit.COL_WARN if bool(record.get("favorite", false)) else UiKit.COL_MUTED)
	favorite_button.pressed.connect(func(): favorite_requested.emit(design_id))
	header.add_child(favorite_button)

	var subline := HBoxContainer.new()
	subline.add_theme_constant_override("separation", 6)
	vbox.add_child(subline)
	var hull_label_control := _label(hull_label, 11, UiKit.COL_MUTED)
	hull_label_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hull_label_control.clip_text = true
	subline.add_child(hull_label_control)
	if is_stock:
		subline.add_child(_badge_label("STOCK", UiKit.COL_ACCENT, UiKit.COL_ACCENT_DARK))
	var badge_color := UiKit.COL_GOOD
	var badge_bg := UiKit.token("ui.badge.good.bg")
	if str(badge.get("status", "")) == "warning":
		badge_color = UiKit.COL_WARN
		badge_bg = UiKit.token("ui.badge.warn.bg")
	elif str(badge.get("status", "")) == "blocked":
		badge_color = UiKit.COL_DANGER
		badge_bg = UiKit.token("ui.badge.danger.bg")
	var validation_label := _badge_label(str(badge.get("label", "OK")), badge_color, badge_bg)
	var tooltip_parts := PackedStringArray()
	for error in badge.get("errors", []):
		tooltip_parts.append("ERROR: %s" % str(error))
	for warning in badge.get("warnings", []):
		tooltip_parts.append("WARN: %s" % str(warning))
	if not tooltip_parts.is_empty():
		validation_label.tooltip_text = "\n".join(tooltip_parts)
	subline.add_child(validation_label)

	var thumbnail := DesignThumbnail.new()
	thumbnail.custom_minimum_size = Vector2(120, 60) if compact else Vector2(250, 108)
	thumbnail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	thumbnail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(thumbnail)
	thumbnail.set_record(record)

	var stat_text := "Mass %.1f t  |  Cost %d cr  |  TWR %.2f  |  DPS %.1f" % [
		float(stats.get("mass", 0.0)), int(stats.get("cost", 0)), float(stats.get("twr", 0.0)), float(stats.get("weapon_dps", 0.0))
	]
	var stats_label := _label(stat_text, 11 if compact else 12, UiKit.COL_TEXT)
	stats_label.clip_text = true
	stats_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stats_label.tooltip_text = stat_text
	vbox.add_child(stats_label)

	var connectivity: Dictionary = stats.get("connectivity", {})
	var connectivity_warnings := int(connectivity.get("warning_count", 0))
	var detail_text := "Delta-v %.0f m/s  |  Fuel %.1f / %.1f t  |  %s" % [
		float(stats.get("delta_v", 0.0)),
		float(stats.get("usable_fuel", 0.0)),
		float(stats.get("fuel_capacity", 0.0)),
		"Links OK" if connectivity_warnings == 0 else "%d link warning(s)" % connectivity_warnings
	]
	var detail_label := _label(detail_text, 10 if compact else 11, UiKit.COL_GOOD if connectivity_warnings == 0 else UiKit.COL_WARN)
	detail_label.clip_text = true
	detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail_label.tooltip_text = detail_text
	vbox.add_child(detail_label)

	if compact:
		var hint := _label("Click to choose", 10, UiKit.COL_MUTED)
		vbox.add_child(hint)
		return

	var tags: Array = record.get("tags", [])
	if not tags.is_empty():
		var tag_parts := PackedStringArray()
		for raw_tag in tags:
			tag_parts.append("#%s" % str(raw_tag))
		var tags_label := _label("  ".join(tag_parts), 11, UiKit.COL_ACCENT)
		tags_label.clip_text = true
		vbox.add_child(tags_label)
	var notes_text := str(record.get("notes", "")).strip_edges()
	if notes_text.is_empty():
		notes_text = "No notes."
	elif notes_text.length() > 120:
		notes_text = notes_text.substr(0, 117) + "..."
	var notes_label := _label(notes_text, 11, UiKit.COL_MUTED)
	notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes_label.custom_minimum_size.y = 32
	vbox.add_child(notes_label)
	var modified_text := "STOCK" if is_stock else str(record.get("updated_at", "")).replace("T", " ").substr(0, 16)
	vbox.add_child(_label("Modified: %s" % modified_text, 10, UiKit.COL_MUTED))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)
	_test_sortie_button = _small_button("TEST SORTIE")
	_test_sortie_button.tooltip_text = "Launch a 1v1 Test Sortie with this design; choose a stock enemy on the next screen."
	_test_sortie_button.pressed.connect(func(): test_sortie_requested.emit(design_id))
	vbox.add_child(_test_sortie_button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	vbox.add_child(actions)
	var edit_button := _small_button("PREVIEW" if is_stock else "EDIT")
	edit_button.pressed.connect(func(): edit_requested.emit(design_id))
	actions.add_child(edit_button)
	var duplicate_button := _small_button("DUPLICATE")
	duplicate_button.pressed.connect(func(): duplicate_requested.emit(design_id))
	actions.add_child(duplicate_button)
	var rename_button := _small_button("RENAME")
	rename_button.disabled = is_stock
	rename_button.pressed.connect(func(): rename_requested.emit(design_id))
	actions.add_child(rename_button)
	var delete_button := _small_button("DELETE")
	delete_button.disabled = is_stock
	delete_button.pressed.connect(func(): delete_requested.emit(design_id))
	actions.add_child(delete_button)
	_compare_button = _small_button("COMPARE")
	_compare_button.toggle_mode = true
	_compare_button.button_pressed = compare_selected
	_compare_button.pressed.connect(func(): compare_toggled.emit(design_id, _compare_button.button_pressed))
	actions.add_child(_compare_button)
	_refresh_style()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			card_pressed.emit(design_id)
			accept_event()

func _small_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	UiKit.apply_variation(button, "SmallButton")
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 28
	return button

func _badge_label(text: String, color: Color, bg: Color) -> Label:
	var label := _label(text, 10, color)
	UiKit.apply_variation(label, UiKit.badge_variation(color))
	return label

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
