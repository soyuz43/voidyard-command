class_name ArenaPreview
extends Control

var arena: Dictionary = {}
var arena_id: String = ""
var mode_size: int = 0
var _layout: Dictionary = {}

func _ready() -> void:
	custom_minimum_size = Vector2(380, 240)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func configure(p_arena: Dictionary, p_arena_id: String, p_mode_size: int) -> void:
	arena = p_arena.duplicate(true)
	arena_id = p_arena_id
	mode_size = p_mode_size
	_layout = RosterStore.extract_spawn_layout(arena, mode_size) if mode_size > 0 else {}
	queue_redraw()

func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color("#081a2c"), true)
	draw_rect(bounds.grow(-1.0), UiKit.COL_BORDER, false, 2.0)
	var font := get_theme_default_font()
	var title := str(arena.get("name", "Unknown Arena"))
	draw_string(font, Vector2(14.0, 26.0), "ARENA: %s" % title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiKit.COL_ACCENT)
	var mode_text := "%dv%d" % [mode_size, mode_size] if mode_size > 0 else "NO MODE"
	draw_string(font, Vector2(size.x - 96.0, 26.0), mode_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiKit.COL_WARN)
	var description := str(arena.get("description", ""))
	if not description.is_empty():
		draw_multiline_string(font, Vector2(14.0, 44.0), description, HORIZONTAL_ALIGNMENT_LEFT, size.x - 28.0, 11, 2, UiKit.COL_MUTED)
	var field := Rect2(18.0, 76.0, size.x - 36.0, size.y - 106.0)
	if field.size.x <= 10.0 or field.size.y <= 10.0:
		return
	draw_rect(field, Color("#0a2138"), true)
	draw_rect(field, Color(0.26, 0.56, 0.78, 0.4), false, 1.0)
	draw_line(Vector2(field.position.x, field.position.y + field.size.y * 0.5), Vector2(field.end.x, field.position.y + field.size.y * 0.5), Color(0.4, 0.65, 0.85, 0.25), 1.0)
	draw_line(Vector2(field.position.x + field.size.x * 0.5, field.position.y), Vector2(field.position.x + field.size.x * 0.5, field.end.y), Color(0.4, 0.65, 0.85, 0.25), 1.0)
	var blue: Array[Vector3] = _layout.get("blue", []) if _layout.get("blue", []) is Array else []
	var red: Array[Vector3] = _layout.get("red", []) if _layout.get("red", []) is Array else []
	var extent_x := 60.0
	var extent_z := 50.0
	for raw in blue + red:
		extent_x = maxf(extent_x, absf(raw.x) + 12.0)
		extent_z = maxf(extent_z, absf(raw.z) + 12.0)
	var scale_x := (field.size.x * 0.44) / extent_x
	var scale_y := (field.size.y * 0.44) / extent_z
	var center := field.position + field.size * 0.5
	var blue_color := Color("#4fd3ff")
	var red_color := Color("#ff6f73")
	for index in range(blue.size()):
		_draw_marker(font, center + Vector2(blue[index].x * scale_x, blue[index].z * scale_y), "B%d" % (index + 1), blue_color)
	for index in range(red.size()):
		_draw_marker(font, center + Vector2(red[index].x * scale_x, red[index].z * scale_y), "R%d" % (index + 1), red_color)
	draw_string(font, Vector2(18.0, size.y - 12.0), "BLUE = PLAYER  |  RED = ENEMY  |  SYMMETRIC SPAWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UiKit.COL_MUTED)

func _draw_marker(font: Font, point: Vector2, label: String, color: Color) -> void:
	draw_circle(point, 7.0, color)
	draw_arc(point, 10.0, 0.0, TAU, 20, Color(color, 0.55), 1.5)
	draw_string(font, point + Vector2(12.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
