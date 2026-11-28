class_name VirtualJoystick
extends Control
## On-screen stick. `output` is in [-1, 1]; up on screen = negative y
## (same convention as Input.get_vector).

@export var radius := 100.0

var output := Vector2.ZERO
var _touch := -1
var _knob := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(240, 240)
	size = custom_minimum_size


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			_update(event.position)
		elif not event.pressed and event.index == _touch:
			_touch = -1
			_knob = Vector2.ZERO
			output = Vector2.ZERO
			queue_redraw()
	elif event is InputEventScreenDrag and event.index == _touch:
		_update(event.position)


func _update(local_pos: Vector2) -> void:
	_knob = (local_pos - size * 0.5).limit_length(radius)
	output = _knob / radius
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, radius, Color(1, 1, 1, 0.10))
	draw_arc(c, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
	draw_circle(c + _knob, radius * 0.38, Color(1, 1, 1, 0.35))
