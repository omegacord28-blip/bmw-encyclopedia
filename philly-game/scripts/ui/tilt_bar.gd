class_name TiltBar
extends Control
## Shows the tilt-steering value: a bar with a marker that slides left / right.

var value := 0.0:
	set(v):
		if absf(v - value) > 0.002:
			value = v
			queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(300, 78)
	size = custom_minimum_size


func set_scale_factor(f: float) -> void:
	custom_minimum_size = Vector2(300, 78) * f
	size = custom_minimum_size
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.03, 0.05, 0.09, 0.66), true)
	draw_rect(r.grow(-2.0), Color(0.45, 0.8, 1.0), false, 4.0)
	var mid := size.x * 0.5
	draw_line(Vector2(mid, 8.0), Vector2(mid, size.y - 8.0), Color(1, 1, 1, 0.5), 3.0)
	var x := mid + value * (size.x * 0.5 - 22.0)
	draw_circle(Vector2(x, size.y * 0.5 + 8.0), size.y * 0.2, Color(0, 0, 0, 0.6))
	draw_circle(Vector2(x, size.y * 0.5 + 8.0), size.y * 0.16, Color(1.0, 0.85, 0.2))
	var font := ThemeDB.fallback_font
	draw_string_outline(font, Vector2(0, 24), "Нахил телефону", HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, 6, Color.BLACK)
	draw_string(font, Vector2(0, 24), "Нахил телефону", HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, Color.WHITE)
