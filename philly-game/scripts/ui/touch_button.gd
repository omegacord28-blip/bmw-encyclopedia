class_name TouchButton
extends Control
## Multi-touch-safe round button (a Button only sees one finger via mouse
## emulation, so gas + steering at the same time would not work).
## `held` is true while a finger is down; `tapped` fires on press.
## Drawn to be seen on any background: dark disc, bright ring in the `accent` colour, outlined label
## (or an `icon`: "left", "right", "menu"). Pressed = filled with the accent colour.

signal tapped

var label := ""
var icon := ""
var accent := Color.WHITE
var base_radius := 55.0
var radius := 55.0
var held := false
var _touch := -1


func _init(text := "", r := 55.0, col := Color.WHITE, ic := "") -> void:
	label = text
	icon = ic
	accent = col
	base_radius = r
	mouse_filter = Control.MOUSE_FILTER_STOP
	_resize(1.0)


## Everything scales with the settings' "button size".
func set_scale_factor(f: float) -> void:
	_resize(f)
	queue_redraw()


func _resize(f: float) -> void:
	radius = base_radius * f
	custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	size = custom_minimum_size


func set_label(text: String) -> void:
	label = text
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			held = true
			tapped.emit()
			queue_redraw()
		elif not event.pressed and event.index == _touch:
			_release()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_release()


func _release() -> void:
	_touch = -1
	held = false
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var fill := Color(0.03, 0.05, 0.09, 0.66)
	if held:
		fill = Color(accent.r * 0.75, accent.g * 0.75, accent.b * 0.75, 0.92)
	draw_circle(c, radius, fill)
	draw_arc(c, radius - 3.0, 0.0, TAU, 56, accent, 6.0, true)
	draw_arc(c, radius - 11.0, 0.0, TAU, 56, Color(1, 1, 1, 0.14), 2.0, true)
	if icon != "":
		_draw_icon(c)
		return
	var font := ThemeDB.fallback_font
	var n := label.length()
	var fs := int(radius * (0.44 if n <= 4 else (0.36 if n <= 6 else 0.29)))
	var pos := Vector2(0.0, c.y + fs * 0.35)
	draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 8, Color.BLACK)
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color.WHITE)


func _draw_icon(c: Vector2) -> void:
	var r := radius * 0.5
	var col := Color.WHITE
	match icon:
		"left", "right":
			var s := -1.0 if icon == "left" else 1.0
			var tri := PackedVector2Array([c + Vector2(s * r, 0.0), c + Vector2(-s * r * 0.7, -r * 0.95), c + Vector2(-s * r * 0.7, r * 0.95)])
			draw_colored_polygon(tri, Color.BLACK)
			var inner := PackedVector2Array([c + Vector2(s * r * 0.78, 0.0), c + Vector2(-s * r * 0.55, -r * 0.7), c + Vector2(-s * r * 0.55, r * 0.7)])
			draw_colored_polygon(inner, col)
		"menu":
			for k in 3:
				var y := c.y + (k - 1) * r * 0.62
				draw_line(Vector2(c.x - r * 0.9, y), Vector2(c.x + r * 0.9, y), Color.BLACK, r * 0.38)
				draw_line(Vector2(c.x - r * 0.9, y), Vector2(c.x + r * 0.9, y), col, r * 0.22)
