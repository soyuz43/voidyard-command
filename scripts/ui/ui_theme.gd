class_name UiKit
extends RefCounted

const THEME_PATH := "res://themes/industrial_theme.tres"

static var _shared_theme: Theme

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

static func make_theme() -> Theme:
	if _shared_theme == null:
		_shared_theme = load(THEME_PATH) as Theme
	if _shared_theme == null:
		push_error("Industrial theme failed to load from %s" % THEME_PATH)
		_shared_theme = Theme.new()
	return _shared_theme

static func apply_variation(control: Control, variation: String) -> void:
	if control == null:
		return
	control.theme_type_variation = StringName(variation)

static func theme_constant(name: String, fallback: int = 0) -> int:
	return make_theme().get_constant(name, "Industrial") if make_theme().has_constant(name, "Industrial") else fallback

static func badge_variation(color: Color) -> String:
	if color.is_equal_approx(COL_GOOD):
		return "BadgeGood"
	if color.is_equal_approx(COL_WARN):
		return "BadgeWarn"
	if color.is_equal_approx(COL_DANGER):
		return "BadgeDanger"
	if color.is_equal_approx(COL_ACCENT):
		return "BadgeAccent"
	return "BadgeNeutral"
