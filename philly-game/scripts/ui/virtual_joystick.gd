class_name VirtualJoystick
extends Control
## On-screen stick. `output` is in [-1, 1]; up on screen = negative y
## (same convention as Input.get_vector). Drawn with a dark base and a bright rim so it shows on any
## background; `set_scale_factor` follows the settings' "button size".

const BASE_RADIUS := 100.0

@export var radius := BASE_RADIUS

var output := Vector2.ZERO
var _touch := -1
var _knob := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_scale_factor(1.0)


func set_scale_factor(f: float) -> void:
	radius = BASE_RADIUS * f
	custom_minimum_size = Vector2(radius * 2.4, radius * 2.4)
	size = custom_minimum_size
	queue_redraw()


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


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_touch = -1
		_knob = Vector2.ZERO
		output = Vector2.ZERO


func _update(local_pos: Vector2) -> void:
	_knob = (local_pos - size * 0.5).limit_length(radius)
	output = _knob / radius
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, radius, Color(0.03, 0.05, 0.09, 0.42))
	draw_arc(c, radius - 3.0, 0.0, TAU, 56, Color(1, 1, 1, 0.9), 5.0, true)
	draw_arc(c, radius * 0.55, 0.0, TAU, 40, Color(1, 1, 1, 0.18), 2.0, true)
	draw_circle(c + _knob, radius * 0.4, Color(0, 0, 0, 0.55))
	draw_circle(c + _knob, radius * 0.36, Color(1, 1, 1, 0.8))
