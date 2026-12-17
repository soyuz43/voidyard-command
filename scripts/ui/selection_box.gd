class_name SelectionBox
extends Control

var drag_rect := Rect2()
var active := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_drag_rect(rect: Rect2, enabled: bool) -> void:
	drag_rect = rect
	active = enabled
	queue_redraw()

func _draw() -> void:
	if not active:
		return
	draw_rect(drag_rect, UiKit.token("ui.selection.fill"), true)
	draw_rect(drag_rect, UiKit.token("ui.selection.border"), false, 1.5)
