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
	draw_rect(bounds, UiKit.token("ui.arena.bounds"), true)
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
	draw_rect(field, UiKit.token("ui.arena.field"), true)
	draw_rect(field, UiKit.token("ui.arena.field.border"), false, 1.0)
	draw_line(Vector2(field.position.x, field.position.y + field.size.y * 0.5), Vector2(field.end.x, field.position.y + field.size.y * 0.5), UiKit.token("ui.arena.grid"), 1.0)
	draw_line(Vector2(field.position.x + field.size.x * 0.5, field.position.y), Vector2(field.position.x + field.size.x * 0.5, field.end.y), UiKit.token("ui.arena.grid"), 1.0)
	var player_spawns: Array[Vector3] = _layout.get("blue", []) if _layout.get("blue", []) is Array else []
	var enemy_spawns: Array[Vector3] = _layout.get("red", []) if _layout.get("red", []) is Array else []
	var extent_x := 60.0
	var extent_z := 50.0
	for raw in player_spawns + enemy_spawns:
		extent_x = maxf(extent_x, absf(raw.x) + 12.0)
		extent_z = maxf(extent_z, absf(raw.z) + 12.0)
	var scale_x := (field.size.x * 0.44) / extent_x
	var scale_y := (field.size.y * 0.44) / extent_z
	var center := field.position + field.size * 0.5
	var player_color := PaletteData.color("ship.team.player")
	var enemy_color := PaletteData.color("ship.team.enemy")
	for index in range(player_spawns.size()):
		_draw_marker(font, center + Vector2(player_spawns[index].x * scale_x, player_spawns[index].z * scale_y), "P%d" % (index + 1), player_color)
	for index in range(enemy_spawns.size()):
		_draw_marker(font, center + Vector2(enemy_spawns[index].x * scale_x, enemy_spawns[index].z * scale_y), "E%d" % (index + 1), enemy_color)
	draw_string(font, Vector2(18.0, size.y - 12.0), "PLAYER = TEAL  |  ENEMY = CRIMSON  |  SYMMETRIC SPAWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UiKit.COL_MUTED)

func _draw_marker(font: Font, point: Vector2, label: String, color: Color) -> void:
	draw_circle(point, 7.0, color)
	draw_arc(point, 10.0, 0.0, TAU, 20, UiKit.with_alpha(color, 0.55), 1.5)
	draw_string(font, point + Vector2(12.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
