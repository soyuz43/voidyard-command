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

## Resolved preview bounds: arena half extents (including any engagement scale
## already applied by arena_for_records), spawn extents, and the 3D-ready slab
## half height (0 = planar slab).
func get_preview_bounds() -> Dictionary:
	var spawn_extent_x := 60.0
	var spawn_extent_z := 50.0
	var spawns: Array = []
	if _layout.get("blue", []) is Array:
		spawns.append_array(_layout.get("blue", []))
	if _layout.get("red", []) is Array:
		spawns.append_array(_layout.get("red", []))
	for raw in spawns:
		if raw is Vector3:
			spawn_extent_x = maxf(spawn_extent_x, absf((raw as Vector3).x) + 12.0)
			spawn_extent_z = maxf(spawn_extent_z, absf((raw as Vector3).z) + 12.0)
	var half_x := maxf(float(arena.get("half_x", 0.0)), spawn_extent_x)
	var half_z := maxf(float(arena.get("half_z", 0.0)), spawn_extent_z)
	var half_y := maxf(float(arena.get("half_y", 0.0)), 0.0)
	return {"half_x": half_x, "half_z": half_z, "half_y": half_y}

func get_slab_depth_pixels(field_height: float, half_y: float, half_z: float) -> float:
	if half_y <= 0.0:
		return 0.0
	var ratio := half_y / maxf(half_z + half_y, 1.0)
	return clampf(ratio * field_height, 1.0, field_height * 0.22)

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
	var preview_bounds := get_preview_bounds()
	var half_x := float(preview_bounds.get("half_x", 60.0))
	var half_z := float(preview_bounds.get("half_z", 50.0))
	var half_y := float(preview_bounds.get("half_y", 0.0))
	var slab_depth := get_slab_depth_pixels(field.size.y, half_y, half_z)
	var top_height := field.size.y - slab_depth
	var top_field := Rect2(field.position, Vector2(field.size.x, top_height))
	var front_field := Rect2(Vector2(field.position.x, field.position.y + top_height), Vector2(field.size.x, slab_depth))
	# Top face (the planar engagement plane, y=0).
	draw_rect(top_field, UiKit.token("ui.arena.field"), true)
	draw_rect(top_field, UiKit.token("ui.arena.field.border"), false, 1.0)
	if slab_depth > 0.0:
		# Render the arena as a slab: top face plus a front elevation strip for half_y.
		draw_rect(front_field, UiKit.token("ui.arena.field").darkened(0.10), true)
		draw_rect(front_field, UiKit.token("ui.arena.field.border"), false, 1.0)
		draw_line(front_field.position + Vector2(front_field.size.x * 0.5, 0.0), front_field.position + Vector2(front_field.size.x * 0.5, slab_depth), UiKit.token("ui.arena.grid"), 1.0)
	var draw_field := top_field
	draw_line(Vector2(draw_field.position.x, draw_field.position.y + draw_field.size.y * 0.5), Vector2(draw_field.end.x, draw_field.position.y + draw_field.size.y * 0.5), UiKit.token("ui.arena.grid"), 1.0)
	draw_line(Vector2(draw_field.position.x + draw_field.size.x * 0.5, draw_field.position.y), Vector2(draw_field.position.x + draw_field.size.x * 0.5, draw_field.end.y), UiKit.token("ui.arena.grid"), 1.0)
	var player_spawns: Array[Vector3] = _layout.get("blue", []) if _layout.get("blue", []) is Array else []
	var enemy_spawns: Array[Vector3] = _layout.get("red", []) if _layout.get("red", []) is Array else []
	var scale_x := (draw_field.size.x * 0.44) / maxf(half_x, 0.001)
	var scale_y := (draw_field.size.y * 0.44) / maxf(half_z, 0.001)
	var center := draw_field.position + draw_field.size * 0.5
	var player_color := PaletteData.color("ship.team.player")
	var enemy_color := PaletteData.color("ship.team.enemy")
	for index in range(player_spawns.size()):
		_draw_marker(font, center + Vector2(player_spawns[index].x * scale_x, player_spawns[index].z * scale_y), "P%d" % (index + 1), player_color)
	for index in range(enemy_spawns.size()):
		_draw_marker(font, center + Vector2(enemy_spawns[index].x * scale_x, enemy_spawns[index].z * scale_y), "E%d" % (index + 1), enemy_color)
	var footer := "PLAYER = TEAL  |  ENEMY = CRIMSON  |  SYMMETRIC SPAWN"
	if half_y > 0.0:
		footer += "  |  SLAB +/-%.0f m" % half_y
	draw_string(font, Vector2(18.0, size.y - 12.0), footer, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UiKit.COL_MUTED)

func _draw_marker(font: Font, point: Vector2, label: String, color: Color) -> void:
	draw_circle(point, 7.0, color)
	draw_arc(point, 10.0, 0.0, TAU, 20, UiKit.with_alpha(color, 0.55), 1.5)
	draw_string(font, point + Vector2(12.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
