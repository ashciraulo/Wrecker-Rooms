class_name ProgressRing
extends Control
## Crosshair dot plus a ring that fills while a bolt is being worked.

var value := 0.0
var active := false
var visible_ring := false


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, 1.5, Color(1, 1, 1, 0.8))
	if visible_ring and value > 0.0:
		draw_arc(c, 11.0, 0.0, TAU, 32, Color(0, 0, 0, 0.45), 3.0)
		var col := Color(1.0, 0.82, 0.3) if active else Color(0.8, 0.8, 0.8, 0.6)
		draw_arc(c, 11.0, -PI / 2, -PI / 2 + TAU * value, 32, col, 3.0)


func set_progress(v: float, is_active: bool) -> void:
	if is_equal_approx(v, value) and is_active == active:
		return
	value = v
	active = is_active
	visible_ring = v > 0.0 and v < 1.0
	queue_redraw()
