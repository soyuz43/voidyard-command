class_name BlueprintPreview
extends Control

var hull: Dictionary = {}
var stats: Dictionary = {}
var design_name: String = ""
var _phase: float = 0.0
var _panel_style: StyleBoxFlat

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_panel_style = UiKit.make_box(UiKit.token("ui.blueprint.panel"), UiKit.COL_BORDER, 1, 10, 0, 0)
	resized.connect(queue_redraw)

func _process(delta: float) -> void:
	_phase += delta
	queue_redraw()

func set_preview(hull_data: Dictionary, computed_stats: Dictionary, p_design_name: String) -> void:
	hull = hull_data
	stats = computed_stats
	design_name = p_design_name
	queue_redraw()

func _draw() -> void:
	if _panel_style != null:
		draw_style_box(_panel_style, Rect2(Vector2.ZERO, size))
	_draw_grid()
	_draw_corners()
	var font: Font = ThemeDB.fallback_font
	if hull.is_empty():
		draw_string(font, Vector2(0, size.y * 0.5), "NO HULL SELECTED", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, UiKit.COL_MUTED)
		return

	var title := design_name.to_upper()
	if title.is_empty():
		title = "UNNAMED DESIGN"
	draw_string(font, Vector2(24, 32), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 48, 17, UiKit.COL_TEXT)
	var subtitle := "%s / %s" % [str(hull.get("name", "Unknown Hull")), str(hull.get("role", ""))]
	draw_string(font, Vector2(24, 53), subtitle, HORIZONTAL_ALIGNMENT_LEFT, size.x - 48, 13, UiKit.COL_MUTED)

	var dims: Dictionary = hull.get("dimensions", {})
	var length: float = float(dims.get("length", 8.0))
	var width: float = float(dims.get("width", 4.0))
	var inner := size - Vector2(72.0, 100.0)
	var scale_factor: float = minf(inner.x * 0.80 / maxf(length, 0.1), inner.y * 0.72 / maxf(width, 0.1))
	scale_factor = minf(scale_factor, 28.0)
	var center := Vector2(size.x * 0.5, size.y * 0.56)
	var half_l: float = length * 0.5
	var half_w: float = width * 0.5

	draw_arc(center, maxf(half_l * scale_factor * 0.72, 30.0), 0.0, TAU, 48, UiKit.with_alpha(UiKit.COL_ACCENT, 0.07 + 0.025 * sin(_phase * 1.6)), 1.0, true)

	var shape := PackedVector2Array([
		Vector2(half_l, 0.0),
		Vector2(half_l * 0.42, -half_w * 0.46),
		Vector2(-half_l * 0.08, -half_w * 0.95),
		Vector2(-half_l * 0.78, -half_w * 0.72),
		Vector2(-half_l, -half_w * 0.34),
		Vector2(-half_l, half_w * 0.34),
		Vector2(-half_l * 0.78, half_w * 0.72),
		Vector2(-half_l * 0.08, half_w * 0.95),
		Vector2(half_l * 0.42, half_w * 0.46)
	])
	var points := PackedVector2Array()
	for point in shape:
		points.append(center + point * scale_factor)
	draw_colored_polygon(points, UiKit.token("ui.blueprint.hull"))
	var outline := PackedVector2Array(points)
	outline.append(points[0])
	draw_polyline(outline, UiKit.COL_ACCENT, 2.2, true)

	var nose_line_start := _local_to_screen(Vector3(0.0, 0.0, -half_l * 0.70), center, scale_factor)
	var tail_line_end := _local_to_screen(Vector3(0.0, 0.0, half_l * 0.66), center, scale_factor)
	draw_line(nose_line_start, tail_line_end, UiKit.with_alpha(UiKit.COL_ACCENT, 0.28), 1.0, true)
	for side in [-1.0, 1.0]:
		var wing_front := _local_to_screen(Vector3(side * half_w * 0.78, 0.0, -half_l * 0.10), center, scale_factor)
		var wing_rear := _local_to_screen(Vector3(side * half_w * 0.78, 0.0, half_l * 0.68), center, scale_factor)
		draw_line(wing_front, wing_rear, UiKit.with_alpha(UiKit.COL_ACCENT, 0.22), 1.0, true)

	var category_counts: Dictionary = stats.get("category_counts", {})
	var engine_count: int = int(category_counts.get("engine", 0))
	for index in range(engine_count):
		var local := ShipCalculator.engine_hardpoint_local(hull, index, engine_count)
		var pos := _local_to_screen(local, center, scale_factor)
		draw_circle(pos, 5.2, UiKit.token("ship.module.engine"))
		draw_circle(pos, 2.6, UiKit.token("ui.blueprint.engine.core"))

	var weapons: Array = stats.get("weapons", [])
	for weapon in weapons:
		var weapon_local := ShipCalculator.weapon_hardpoint_local(hull, int(weapon.get("visual_index", 0)), weapons.size())
		var pos := _local_to_screen(weapon_local, center, scale_factor)
		var weapon_color := PaletteData.resolve(str(weapon.get("color", "")), UiKit.COL_ACCENT)
		draw_line(pos + Vector2(4.0, 0.0), pos + Vector2(14.0, 0.0), weapon_color, 2.0, true)
		draw_circle(pos, 6.0, UiKit.token("ui.blueprint.cockpit"))
		draw_arc(pos, 6.0, 0.0, TAU, 20, weapon_color, 2.0, true)
		draw_circle(pos, 2.2, weapon_color)

	var footer_left := "%d / %d SLOTS FILLED" % [int(stats.get("slots_filled", 0)), int(stats.get("slots_total", 0))]
	draw_string(font, Vector2(24, size.y - 20), footer_left, HORIZONTAL_ALIGNMENT_LEFT, 260, 13, UiKit.COL_MUTED)
	var footer_right := "%.0f t   |   %d cr   |   %.0f s" % [float(stats.get("mass", 0.0)), int(stats.get("cost", 0)), float(stats.get("build_time", 0.0))]
	draw_string(font, Vector2(size.x - 324, size.y - 20), footer_right, HORIZONTAL_ALIGNMENT_RIGHT, 300, 13, UiKit.COL_MUTED)

func _local_to_screen(local: Vector3, center: Vector2, scale_factor: float) -> Vector2:
	return center + Vector2(local.z, local.x) * scale_factor

func _draw_grid() -> void:
	var pad := 16.0
	var step := 28.0
	var x := pad
	var index := 0
	while x < size.x - pad:
		var alpha := 0.12 if index % 4 != 0 else 0.20
		draw_line(Vector2(x, pad), Vector2(x, size.y - pad), UiKit.with_alpha(UiKit.token("ship.grid.major"), alpha), 1.0)
		x += step
		index += 1
	var y := pad
	index = 0
	while y < size.y - pad:
		var alpha := 0.12 if index % 4 != 0 else 0.20
		draw_line(Vector2(pad, y), Vector2(size.x - pad, y), UiKit.with_alpha(UiKit.token("ship.grid.major"), alpha), 1.0)
		y += step
		index += 1

func _draw_corners() -> void:
	var color := UiKit.with_alpha(UiKit.COL_ACCENT, 0.55)
	var inset := 12.0
	var length := 18.0
	draw_line(Vector2(inset, inset + length), Vector2(inset, inset), color, 2.0)
	draw_line(Vector2(inset, inset), Vector2(inset + length, inset), color, 2.0)
	draw_line(Vector2(size.x - inset, inset + length), Vector2(size.x - inset, inset), color, 2.0)
	draw_line(Vector2(size.x - inset, inset), Vector2(size.x - inset - length, inset), color, 2.0)
	draw_line(Vector2(inset, size.y - inset - length), Vector2(inset, size.y - inset), color, 2.0)
	draw_line(Vector2(inset, size.y - inset), Vector2(inset + length, size.y - inset), color, 2.0)
	draw_line(Vector2(size.x - inset, size.y - inset - length), Vector2(size.x - inset, size.y - inset), color, 2.0)
	draw_line(Vector2(size.x - inset, size.y - inset), Vector2(size.x - inset - length, size.y - inset), color, 2.0)
