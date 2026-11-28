class_name FlyCamera
extends Camera3D
## Free-fly camera for inspecting the generated city (stage 1).
## Desktop: WASD + Q/E (down/up), Shift = fast, hold right mouse to look.
## Mobile: the HUD feeds `move_stick`, `look_stick` and `vertical`.

@export var speed := 40.0
@export var fast_mult := 4.0

var move_stick := Vector2.ZERO   # x: strafe, y: back(+)/forward(-), like Input.get_vector
var look_stick := Vector2.ZERO
var vertical := 0.0

var _yaw := 0.0
var _pitch := -0.5


func _ready() -> void:
	near = 0.3
	far = 1500.0
	fov = 70.0
	_apply_rotation()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.5, 1.5)
		_apply_rotation()


func _process(delta: float) -> void:
	_yaw -= look_stick.x * 1.8 * delta
	_pitch = clampf(_pitch - look_stick.y * 1.2 * delta, -1.5, 1.5)
	_apply_rotation()

	var mv := Input.get_vector("move_left", "move_right", "move_forward", "move_back") + move_stick
	mv = mv.limit_length(1.0)
	var up := Input.get_axis("move_down", "move_up") + vertical
	var s := speed * (fast_mult if Input.is_action_pressed("sprint") else 1.0)
	var dir := global_transform.basis * Vector3(mv.x, 0.0, mv.y) + Vector3.UP * clampf(up, -1.0, 1.0)
	global_position += dir * s * delta


func _apply_rotation() -> void:
	rotation = Vector3(_pitch, _yaw, 0.0)
