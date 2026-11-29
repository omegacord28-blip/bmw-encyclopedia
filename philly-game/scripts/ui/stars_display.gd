class_name StarsDisplay
extends Control
## Wanted level: 5 stars, filled = active. Active stars blink while the police
## have lost sight of you (you are getting away).

const R := 17.0

var stars := 0
var evading := false


func _init() -> void:
	custom_minimum_size = Vector2(5 * R * 2.3, R * 2.4)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_state(n: int, is_evading: bool) -> void:
	if n != stars or is_evading != evading:
		stars = n
		evading = is_evading
		queue_redraw()


func _process(_delta: float) -> void:
	if evading:
		queue_redraw()


func _draw() -> void:
	var blink_off := evading and int(Time.get_ticks_msec() / 300) % 2 == 0
	for i in 5:
		var c := Vector2(size.x - R * 1.15 - i * R * 2.3, size.y * 0.5)
		var pts := PackedVector2Array()
		for k in 10:
			var r := R if k % 2 == 0 else R * 0.45
			var a := -PI * 0.5 + k * PI / 5.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		var active := (4 - i) < stars
		if active and not blink_off:
			draw_colored_polygon(pts, Color(1.0, 0.82, 0.15))
		else:
			draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
		pts.append(pts[0])
		draw_polyline(pts, Color(0, 0, 0, 0.9) if active else Color(1, 1, 1, 0.35), 2.0)
