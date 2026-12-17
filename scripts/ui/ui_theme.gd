class_name UiKit
extends RefCounted

static var COL_BG: Color = PaletteData.color("ui.bg")
static var COL_BG_DEEP: Color = PaletteData.color("ui.bg.deep")
static var COL_PANEL: Color = PaletteData.color("ui.panel")
static var COL_PANEL_ALT: Color = PaletteData.color("ui.panel.alt")
static var COL_PANEL_HOVER: Color = PaletteData.color("ui.panel.hover")
static var COL_BORDER: Color = PaletteData.color("ui.border")
static var COL_BORDER_BRIGHT: Color = PaletteData.color("ui.border.bright")
static var COL_ACCENT: Color = PaletteData.color("ui.accent")
static var COL_ACCENT_DARK: Color = PaletteData.color("ui.accent.dark")
static var COL_ACCENT_HOVER: Color = PaletteData.color("ui.accent.hover")
static var COL_ACCENT_BRIGHT: Color = PaletteData.color("ui.accent.bright")
static var COL_TEXT: Color = PaletteData.color("ui.text")
static var COL_MUTED: Color = PaletteData.color("ui.text.muted")
static var COL_TEXT_BRIGHT: Color = PaletteData.color("ui.text.bright")
static var COL_GOOD: Color = PaletteData.color("ui.good")
static var COL_WARN: Color = PaletteData.color("ui.warn")
static var COL_DANGER: Color = PaletteData.color("ui.danger")
static var COL_DISABLED_BG: Color = PaletteData.color("ui.disabled.bg")
static var COL_DISABLED_BORDER: Color = PaletteData.color("ui.disabled.border")
static var COL_SCROLL_TRACK: Color = PaletteData.color("ui.scroll.track")
static var COL_TRANSPARENT: Color = PaletteData.color("ui.bg.deep", 0.0)

static func token(name: String, alpha_override: float = -1.0) -> Color:
	return PaletteData.color(name, alpha_override)

static func with_alpha(source: Color, alpha: float) -> Color:
	return PaletteData.with_alpha(source, alpha)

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
	var btn_hover_pressed := make_box(COL_ACCENT_HOVER, COL_ACCENT_BRIGHT, 2, 8, 12, 7)
	var btn_disabled := make_box(COL_DISABLED_BG, COL_DISABLED_BORDER, 1, 8, 12, 7)
	var btn_focus := make_box(COL_TRANSPARENT, COL_ACCENT, 2, 8, 12, 7)
	var panel_box := make_box(COL_PANEL, COL_BORDER, 1, 10, 14, 12)
	var options := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
	var boxes := [btn_normal, btn_hover, btn_pressed, btn_hover_pressed, btn_disabled, btn_focus]

	for control_type in ["Button", "OptionButton"]:
		for index in range(options.size()):
			theme.set_stylebox(options[index], control_type, boxes[index])
		theme.set_color("font_color", control_type, COL_TEXT)
		theme.set_color("font_hover_color", control_type, COL_TEXT_BRIGHT)
		theme.set_color("font_pressed_color", control_type, COL_TEXT_BRIGHT)
		theme.set_color("font_hover_pressed_color", control_type, COL_TEXT_BRIGHT)
		theme.set_color("font_focus_color", control_type, COL_TEXT_BRIGHT)
		theme.set_color("font_disabled_color", control_type, with_alpha(COL_MUTED, 0.55))

	theme.set_stylebox("panel", "PanelContainer", panel_box)
	theme.set_stylebox("panel", "Panel", panel_box)

	var input_normal := make_box(COL_BG_DEEP, COL_BORDER, 1, 7, 10, 7)
	var input_focus := make_box(COL_BG_DEEP, COL_ACCENT, 2, 7, 10, 7)
	theme.set_stylebox("normal", "LineEdit", input_normal)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_stylebox("read_only", "LineEdit", input_normal)
	theme.set_color("font_color", "LineEdit", COL_TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", with_alpha(COL_MUTED, 0.65))
	theme.set_color("caret_color", "LineEdit", COL_ACCENT)
	theme.set_color("selection_color", "LineEdit", with_alpha(COL_ACCENT, 0.35))

	var popup_panel := make_box(COL_PANEL, COL_BORDER_BRIGHT, 1, 8, 8, 8)
	var popup_hover := make_box(COL_PANEL_HOVER, COL_ACCENT, 0, 5, 8, 5)
	theme.set_stylebox("panel", "PopupMenu", popup_panel)
	theme.set_stylebox("hover", "PopupMenu", popup_hover)
	theme.set_color("font_color", "PopupMenu", COL_TEXT)
	theme.set_color("font_hover_color", "PopupMenu", COL_TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "PopupMenu", with_alpha(COL_MUTED, 0.6))

	var scroll_track := make_box(COL_SCROLL_TRACK, COL_TRANSPARENT, 0, 4, 2, 2)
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
