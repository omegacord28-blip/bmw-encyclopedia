class_name SteeringWheel
extends Control
## An on-screen steering wheel: put a finger on it and turn it round the centre (like a real wheel).
## `output` is -1 (full left) .. +1 (full right); it springs back to the middle when released.

const BASE_RADIUS := 120.0
const FULL_LOCK := deg_to_rad(100.0)      # turn for output = +-1
const MAX_TURN := deg_to_rad(130.0)

var output := 0.0
var radius := BASE_RADIUS

var _angle := 0.0                          # wheel angle, clockwise positive
var _touch := -1
var _grab := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_scale_factor(1.0)


func set_scale_factor(f: float) -> void:
	radius = BASE_RADIUS * f
	custom_minimum_size = Vector2(radius * 2.2, radius * 2.2)
	size = custom_minimum_size
	queue_redraw()


func _touch_angle(p: Vector2) -> float:
	var d := p - size * 0.5
	return atan2(d.x, -d.y)                # 0 = straight up, clockwise positive


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			_grab = _touch_angle(event.position) - _angle
		elif not event.pressed and event.index == _touch:
			_touch = -1
	elif event is InputEventScreenDrag and event.index == _touch:
		var a := wrapf(_touch_angle(event.position) - _grab, -PI, PI)
		_angle = clampf(a, -MAX_TURN, MAX_TURN)
		output = clampf(_angle / FULL_LOCK, -1.0, 1.0)
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_touch = -1
		_angle = 0.0
		output = 0.0


func _process(delta: float) -> void:
	if _touch == -1 and absf(_angle) > 0.002:
		_angle = lerpf(_angle, 0.0, 1.0 - exp(-9.0 * delta))
		if absf(_angle) < 0.004:
			_angle = 0.0
		output = clampf(_angle / FULL_LOCK, -1.0, 1.0)
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := radius
	draw_circle(c, r * 1.02, Color(0.03, 0.05, 0.09, 0.36))      # plate, stays still
	draw_set_transform(c, _angle, Vector2.ONE)
	draw_arc(Vector2.ZERO, r * 0.9, 0.0, TAU, 64, Color(0.05, 0.06, 0.09, 0.88), r * 0.2, true)       # rim
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 64, Color(1, 1, 1, 0.92), 4.0, true)
	draw_arc(Vector2.ZERO, r * 0.8, 0.0, TAU, 64, Color(1, 1, 1, 0.5), 2.0, true)
	for a in [PI * 0.5, PI * 1.5, PI]:                                   # spokes: left, right, down
		draw_line(Vector2.ZERO, Vector2(sin(a), -cos(a)) * r * 0.82, Color(0.05, 0.06, 0.09, 0.9), r * 0.13)
		draw_line(Vector2.ZERO, Vector2(sin(a), -cos(a)) * r * 0.82, Color(1, 1, 1, 0.35), 3.0)
	draw_circle(Vector2.ZERO, r * 0.2, Color(0.05, 0.06, 0.09, 0.95))
	draw_arc(Vector2.ZERO, r * 0.2, 0.0, TAU, 24, Color(1, 1, 1, 0.8), 3.0, true)
	draw_rect(Rect2(-r * 0.07, -r * 1.0, r * 0.14, r * 0.2), Color(1.0, 0.55, 0.1), true)      # top marker
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
