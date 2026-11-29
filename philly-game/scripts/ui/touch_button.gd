class_name TouchButton
extends Control
## Multi-touch-safe round button (a Button only sees one finger via mouse
## emulation, so gas + steering at the same time would not work).
## `held` is true while a finger is down; `tapped` fires on press.

signal tapped

var label := ""
var radius := 55.0
var held := false
var _touch := -1


func _init(text := "", r := 55.0) -> void:
	label = text
	radius = r
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(r * 2.0, r * 2.0)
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
	draw_circle(c, radius, Color(1, 1, 1, 0.38 if held else 0.16))
	draw_arc(c, radius, 0.0, TAU, 40, Color(1, 1, 1, 0.5), 3.0)
	var font := ThemeDB.fallback_font
	var fs := 24 if label.length() <= 6 else 19
	draw_string(font, Vector2(0, c.y + fs * 0.35), label, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs)
