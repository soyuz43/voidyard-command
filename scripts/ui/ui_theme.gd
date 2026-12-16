class_name UiKit
extends RefCounted

const COL_BG := Color("#06101d")
const COL_BG_DEEP := Color("#02060d")
const COL_PANEL := Color("#0c1c2e")
const COL_PANEL_ALT := Color("#10263c")
const COL_PANEL_HOVER := Color("#173651")
const COL_BORDER := Color("#244b68")
const COL_BORDER_BRIGHT := Color("#3d83ad")
const COL_ACCENT := Color("#4fd3ff")
const COL_ACCENT_DARK := Color("#155f82")
const COL_ACCENT_HOVER := Color("#1f7fa8")
const COL_TEXT := Color("#e4f0fb")
const COL_MUTED := Color("#8ca9c1")
const COL_GOOD := Color("#69e28d")
const COL_WARN := Color("#ffc45c")
const COL_DANGER := Color("#ff6f73")

static func make_box(bg: Color, border: Color, border_width: int = 1, radius: int = 8, padding_x: int = 12, padding_y: int = 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.border_width_left = border_width
	box.border_width_top = border_width
	box.border_width_right = border_width
	box.border_width_bottom = border_width
	box.corner_radius_top_left = radius
	box.corner_radius_top_right = radius
	box.corner_radius_bottom_left = radius
	box.corner_radius_bottom_right = radius
	box.content_margin_left = padding_x
	box.content_margin_right = padding_x
	box.content_margin_top = padding_y
	box.content_margin_bottom = padding_y
	return box

static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15
	theme.set_color("font_color", "Label", COL_TEXT)
	theme.set_font_size("font_size", "Button", 15)
	theme.set_font_size("font_size", "OptionButton", 15)
	theme.set_font_size("font_size", "LineEdit", 15)

	var btn_normal := make_box(COL_PANEL_ALT, COL_BORDER, 1, 8, 12, 7)
	var btn_hover := make_box(COL_PANEL_HOVER, COL_BORDER_BRIGHT, 1, 8, 12, 7)
	var btn_pressed := make_box(COL_ACCENT_DARK, COL_ACCENT, 1, 8, 12, 7)
	var btn_hover_pressed := make_box(COL_ACCENT_HOVER, Color("#7fe6ff"), 2, 8, 12, 7)
	var btn_disabled := make_box(Color(0.05, 0.09, 0.14, 0.7), Color(0.15, 0.22, 0.29, 0.7), 1, 8, 12, 7)
	var btn_focus := make_box(Color(0, 0, 0, 0), COL_ACCENT, 2, 8, 12, 7)
	var panel_box := make_box(COL_PANEL, COL_BORDER, 1, 10, 14, 12)
	var options := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
	var boxes := [btn_normal, btn_hover, btn_pressed, btn_hover_pressed, btn_disabled, btn_focus]

	for control_type in ["Button", "OptionButton"]:
		for index in range(options.size()):
			theme.set_stylebox(options[index], control_type, boxes[index])
		theme.set_color("font_color", control_type, COL_TEXT)
		theme.set_color("font_hover_color", control_type, Color.WHITE)
		theme.set_color("font_pressed_color", control_type, Color.WHITE)
		theme.set_color("font_hover_pressed_color", control_type, Color.WHITE)
		theme.set_color("font_focus_color", control_type, Color.WHITE)
		theme.set_color("font_disabled_color", control_type, Color(COL_MUTED, 0.55))

	theme.set_stylebox("panel", "PanelContainer", panel_box)
	theme.set_stylebox("panel", "Panel", panel_box)

	var input_normal := make_box(COL_BG_DEEP, COL_BORDER, 1, 7, 10, 7)
	var input_focus := make_box(COL_BG_DEEP, COL_ACCENT, 2, 7, 10, 7)
	theme.set_stylebox("normal", "LineEdit", input_normal)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_stylebox("read_only", "LineEdit", input_normal)
	theme.set_color("font_color", "LineEdit", COL_TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", Color(COL_MUTED, 0.65))
	theme.set_color("caret_color", "LineEdit", COL_ACCENT)
	theme.set_color("selection_color", "LineEdit", Color(COL_ACCENT, 0.35))

	var popup_panel := make_box(COL_PANEL, COL_BORDER_BRIGHT, 1, 8, 8, 8)
	var popup_hover := make_box(COL_PANEL_HOVER, COL_ACCENT, 0, 5, 8, 5)
	theme.set_stylebox("panel", "PopupMenu", popup_panel)
	theme.set_stylebox("hover", "PopupMenu", popup_hover)
	theme.set_color("font_color", "PopupMenu", COL_TEXT)
	theme.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	theme.set_color("font_disabled_color", "PopupMenu", Color(COL_MUTED, 0.6))

	var scroll_track := make_box(Color(0.04, 0.08, 0.13, 0.65), Color(0, 0, 0, 0), 0, 4, 2, 2)
	var scroll_grabber := make_box(COL_BORDER_BRIGHT, COL_BORDER_BRIGHT, 0, 4, 2, 2)
	var scroll_hover := make_box(COL_ACCENT, COL_ACCENT, 0, 4, 2, 2)
	theme.set_stylebox("scroll", "VScrollBar", scroll_track)
	theme.set_stylebox("grabber", "VScrollBar", scroll_grabber)
	theme.set_stylebox("grabber_highlight", "VScrollBar", scroll_hover)
	theme.set_stylebox("grabber_pressed", "VScrollBar", scroll_hover)

	var separator := StyleBoxLine.new()
	separator.color = COL_BORDER
	separator.thickness = 1
	theme.set_stylebox("separator", "HSeparator", separator)
	return theme
