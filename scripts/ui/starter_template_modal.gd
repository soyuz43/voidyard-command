class_name StarterTemplateModal
extends Control

signal template_created(option: Dictionary)
signal cancelled

const TEMPLATE_PATH := "res://data/starter_templates.json"
const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")

var _tabs: Array[Dictionary] = []
var _default_tab: String = "skeleton"
var _active_tab: String = "skeleton"
var _selected_item_id: String = ""
var _preferred_hull_id: String = ""
var _preferred_design_id: String = ""
var _built: bool = false
var _tab_buttons: Dictionary = {}
var _item_buttons: Dictionary = {}
var _item_list: VBoxContainer
var _description_label: Label
var _status_label: Label
var _create_button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_ensure_loaded()
	_ensure_ui()

func _ensure_loaded() -> void:
	if not _tabs.is_empty():
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE_PATH)) if FileAccess.file_exists(TEMPLATE_PATH) else null
	if parsed is Dictionary:
		var doc: Dictionary = parsed
		_default_tab = str(doc.get("default_tab", "skeleton"))
		for raw_tab in doc.get("tabs", []):
			if raw_tab is Dictionary:
				_tabs.append((raw_tab as Dictionary).duplicate(true))
	if _tabs.is_empty():
		_tabs = [
			{"id": "skeleton", "label": "Class Skeleton", "kind": "skeleton", "description": "Volumetric class hull with no stock modules."},
			{"id": "stock", "label": "Stock Ship", "kind": "stock", "description": "Clone a read-only stock design."},
			{"id": "user", "label": "Your Design", "kind": "user", "description": "Clone one of your saved designs."},
			{"id": "empty", "label": "Empty", "kind": "empty", "description": "Minimal core-only blueprint."}
		]
	for tab in _tabs:
		if str(tab.get("id", "")) == _default_tab:
			_active_tab = _default_tab
			return
	_default_tab = str(_tabs[0].get("id", "skeleton"))
	_active_tab = _default_tab

func _ensure_ui() -> void:
	if _built:
		return
	_built = true
	var overlay := ColorRect.new()
	overlay.color = UiKit.token("ui.overlay")
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 560)
	UiKit.apply_variation(panel, "ModalPanel")
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	var title := _label("START FROM", 24, UiKit.COL_ACCENT)
	vbox.add_child(title)
	vbox.add_child(_label("Choose how the new design begins. The default is a class skeleton with a plausible volumetric hull.", 12, UiKit.COL_MUTED))
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tab_row)
	for raw_tab in _tabs:
		var tab: Dictionary = raw_tab
		var tab_id := str(tab.get("id", ""))
		var tab_button := Button.new()
		tab_button.text = str(tab.get("label", tab_id)).to_upper()
		tab_button.toggle_mode = true
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.custom_minimum_size.y = 38
		tab_button.pressed.connect(_on_tab_pressed.bind(tab_id))
		tab_row.add_child(tab_button)
		_tab_buttons[tab_id] = tab_button
	_description_label = _label("", 12, UiKit.COL_TEXT)
	_description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description_label.custom_minimum_size.y = 42
	vbox.add_child(_description_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_item_list = VBoxContainer.new()
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_item_list)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	vbox.add_child(footer)
	_status_label = _label("", 11, UiKit.COL_MUTED)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_status_label)
	var cancel_button := Button.new()
	cancel_button.text = "CANCEL"
	cancel_button.custom_minimum_size = Vector2(110, 40)
	cancel_button.pressed.connect(_on_cancel_pressed)
	footer.add_child(cancel_button)
	_create_button = Button.new()
	_create_button.text = "CREATE DESIGN"
	_create_button.custom_minimum_size = Vector2(170, 40)
	UiKit.apply_variation(_create_button, "PrimaryButton")
	_create_button.pressed.connect(_on_create_pressed)
	footer.add_child(_create_button)

func open(preferred_hull_id: String = "", preferred_design_id: String = "") -> void:
	_ensure_loaded()
	_ensure_ui()
	_preferred_hull_id = preferred_hull_id
	_preferred_design_id = preferred_design_id
	_active_tab = _default_tab
	_selected_item_id = ""
	_refresh_ui()
	visible = true
	grab_focus.call_deferred()

func close() -> void:
	visible = false

func is_open() -> bool:
	return visible

func get_active_tab() -> String:
	return _active_tab

func get_selected_item_id() -> String:
	return _selected_item_id

func select_tab(tab_id: String) -> bool:
	_ensure_loaded()
	_ensure_ui()
	for tab in _tabs:
		if str(tab.get("id", "")) == tab_id:
			_active_tab = tab_id
			_selected_item_id = ""
			_refresh_ui()
			return true
	return false

func select_item(item_id: String) -> bool:
	_ensure_loaded()
	_ensure_ui()
	var items := _items_for_active_tab()
	var valid := false
	for item in items:
		if str(item.get("id", "")) == item_id:
			valid = true
			break
	if not valid:
		return false
	_selected_item_id = item_id
	_refresh_ui()
	return true

func _refresh_ui() -> void:
	if not _built:
		return
	var definition := _tab_definition(_active_tab)
	_description_label.text = str(definition.get("description", ""))
	for raw_id in _tab_buttons.keys():
		var button: Button = _tab_buttons[raw_id]
		button.set_pressed_no_signal(str(raw_id) == _active_tab)
	var items := _items_for_active_tab()
	if _selected_item_id.is_empty() or not _has_item(items, _selected_item_id):
		_selected_item_id = _default_item_for_tab(items)
	_rebuild_items(items)
	var has_item := not _selected_item_id.is_empty() and _has_item(items, _selected_item_id)
	_create_button.disabled = not has_item
	if items.is_empty():
		_status_label.text = "No saved designs are available for this option yet."
		_status_label.add_theme_color_override("font_color", UiKit.COL_WARN)
	elif has_item:
		_status_label.text = "Creates a new editable design record and opens it in the shipyard."
		_status_label.add_theme_color_override("font_color", UiKit.COL_MUTED)

func _items_for_active_tab() -> Array[Dictionary]:
	var kind := str(_tab_definition(_active_tab).get("kind", _active_tab))
	var items: Array[Dictionary] = []
	match kind:
		"skeleton", "empty":
			for raw_hull_id in Catalog.hull_order:
				var hull_id := str(raw_hull_id)
				var hull: Dictionary = Catalog.get_hull(hull_id)
				var detail := "Volumetric class hull with no stock modules." if kind == "skeleton" else "Minimal core-only hull; build everything by hand."
				items.append({
					"id": hull_id,
					"name": str(hull.get("name", hull_id)),
					"detail": "%s | %s" % [str(hull.get("role", "Hull class")), detail],
					"kind": kind
				})
		"stock":
			for raw_record in RosterStore.get_stock_designs():
				var record: Dictionary = raw_record
				items.append(_design_item(record, kind))
		"user":
			for raw_record in RosterStore.get_user_designs():
				var record: Dictionary = raw_record
				items.append(_design_item(record, kind))
	return items

func _design_item(record: Dictionary, kind: String) -> Dictionary:
	var design_id := str(record.get("id", ""))
	var hull: Dictionary = Catalog.get_hull(str(record.get("hull_class", "")))
	var evaluation := RosterStore.get_design_evaluation(design_id)
	var stats: Dictionary = evaluation.get("stats", {})
	return {
		"id": design_id,
		"name": str(record.get("name", design_id)),
		"detail": "%s | Mass %.1f t | Cost %d cr | DPS %.1f | Delta-v %.0f m/s" % [
			str(hull.get("name", record.get("hull_class", "Unknown Hull"))),
			float(stats.get("mass", 0.0)),
			roundi(float(stats.get("cost", 0.0))),
			float(stats.get("weapon_dps", 0.0)),
			float(stats.get("delta_v", 0.0))
		],
		"kind": kind
	}

func _default_item_for_tab(items: Array[Dictionary]) -> String:
	if items.is_empty():
		return ""
	var kind := str(_tab_definition(_active_tab).get("kind", _active_tab))
	if kind == "skeleton" or kind == "empty":
		if not _preferred_hull_id.is_empty() and _has_item(items, _preferred_hull_id):
			return _preferred_hull_id
		return str(items[0].get("id", ""))
	if kind == "stock" and not _preferred_hull_id.is_empty():
		var stock := RosterStore.get_stock_design_for_hull(_preferred_hull_id)
		var stock_id := str(stock.get("id", ""))
		if not stock_id.is_empty() and _has_item(items, stock_id):
			return stock_id
	if not _preferred_design_id.is_empty() and _has_item(items, _preferred_design_id):
		return _preferred_design_id
	return str(items[0].get("id", ""))

func _has_item(items: Array[Dictionary], item_id: String) -> bool:
	for item in items:
		if str(item.get("id", "")) == item_id:
			return true
	return false

func _rebuild_items(items: Array[Dictionary]) -> void:
	_clear_children(_item_list)
	_item_buttons.clear()
	if items.is_empty():
		var empty_label := _label("NO OPTIONS AVAILABLE", 14, UiKit.COL_WARN)
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_item_list.add_child(empty_label)
		return
	for raw_item in items:
		var item: Dictionary = raw_item
		var item_id := str(item.get("id", ""))
		var button := Button.new()
		button.toggle_mode = true
		button.button_pressed = item_id == _selected_item_id
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(0, 56)
		button.text = "%s\n%s" % [str(item.get("name", item_id)), str(item.get("detail", ""))]
		button.pressed.connect(_on_item_pressed.bind(item_id))
		_item_list.add_child(button)
		_item_buttons[item_id] = button

func _on_tab_pressed(tab_id: String) -> void:
	select_tab(tab_id)

func _on_item_pressed(item_id: String) -> void:
	select_item(item_id)

func _on_create_pressed() -> void:
	var result := create_selected()
	if not bool(result.get("ok", false)):
		_status_label.text = str(result.get("error", "Could not create the design."))
		_status_label.add_theme_color_override("font_color", UiKit.COL_DANGER)
		UiSfx.play_deny()
		return
	close()
	template_created.emit(result)

func _on_cancel_pressed() -> void:
	close()
	cancelled.emit()

func create_selected() -> Dictionary:
	var definition := _tab_definition(_active_tab)
	return create_template(str(definition.get("kind", _active_tab)), _selected_item_id)

func create_template(kind: String, item_id: String) -> Dictionary:
	var resolved_id := item_id
	if resolved_id.is_empty():
		return {"ok": false, "error": "Select an option before creating a design."}
	var record: Dictionary = {}
	match kind:
		"skeleton":
			record = _create_skeleton_design(resolved_id)
		"empty":
			record = _create_empty_design(resolved_id)
		"stock", "user":
			record = RosterStore.duplicate_design(resolved_id)
		_:
			return {"ok": false, "error": "Unknown starter template option '%s'." % kind}
	if record.is_empty():
		return {"ok": false, "error": RosterStore.last_error if not RosterStore.last_error.is_empty() else "Could not create the design."}
	return {
		"ok": true,
		"kind": kind,
		"source_id": resolved_id,
		"hull_id": str(record.get("hull_class", "")),
		"record": record.duplicate(true)
	}

func _create_skeleton_design(hull_id: String) -> Dictionary:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	if hull.is_empty():
		RosterStore.last_error = "Unknown hull class '%s'." % hull_id
		return {}
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, Catalog.components, {"loadout": []})
	if blueprint.is_empty():
		RosterStore.last_error = HullTemplateGeneratorScript.last_error if not HullTemplateGeneratorScript.last_error.is_empty() else "Could not generate a hull skeleton for this class."
		return {}
	var display_name := "%s Custom" % str(hull.get("name", "Custom Hull"))
	return RosterStore.create_design(hull_id, display_name, blueprint)

func _create_empty_design(hull_id: String) -> Dictionary:
	var hull: Dictionary = Catalog.get_hull(hull_id)
	if hull.is_empty():
		RosterStore.last_error = "Unknown hull class '%s'." % hull_id
		return {}
	var blueprint: Dictionary = BlueprintSerializer.create_empty_blueprint(hull_id, Catalog.shipbuilding)
	var display_name := "%s Empty" % str(hull.get("name", "Custom Hull"))
	return RosterStore.create_design(hull_id, display_name, blueprint)

func _tab_definition(tab_id: String) -> Dictionary:
	for tab in _tabs:
		if str(tab.get("id", "")) == tab_id:
			return tab
	return _tabs[0] if not _tabs.is_empty() else {}

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_on_cancel_pressed()
			get_viewport().set_input_as_handled()

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
