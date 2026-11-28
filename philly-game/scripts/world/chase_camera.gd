class_name ChaseCamera
extends Camera3D
## Third-person camera for both contexts (on foot / in car).
## Modes (cycled with the camera button): 0 near, 1 far, 2 first-person / hood.
## `yaw`/`pitch` follow Node3D.rotation conventions, so on-foot movement can use `yaw`.

const FOOT := [{"d": 3.5, "h": 1.5}, {"d": 7.0, "h": 1.8}, {"d": 0.0, "h": 1.65}]
const CAR := [{"d": 6.5, "h": 1.6}, {"d": 11.0, "h": 2.4}, {"d": 0.0, "h": 1.25}]

var mode := 0
var on_foot := true
var yaw := 0.0
var pitch := -0.2
var look_input := Vector2.ZERO   # right stick, -1..1
var exclude: Array[RID] = []     # bodies the camera collision ray ignores

var _pivot := Vector3.ZERO
var _snap := true
var _manual_time := 0.0


func _ready() -> void:
	near = 0.2
	far = 1500.0
	fov = 70.0


func cycle_mode() -> void:
	mode = (mode + 1) % 3


func set_context(foot: bool) -> void:
	on_foot = foot
	mode = 0
	_manual_time = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		yaw -= event.relative.x * 0.003
		pitch = clampf(pitch - event.relative.y * 0.003, -1.2, 0.6)
		_manual_time = 1.5


## Call from _physics_process. `target_pos` is the feet / car origin, `heading`
## the yaw the target faces.
func follow(delta: float, target_pos: Vector3, heading: float) -> void:
	var cfg: Dictionary = (FOOT if on_foot else CAR)[mode]
	var pivot := target_pos + Vector3(0.0, cfg["h"], 0.0)
	if _snap:
		_pivot = pivot
		yaw = heading
		_snap = false
	else:
		_pivot = _pivot.lerp(pivot, 1.0 - exp(-14.0 * delta))

	if look_input.length() > 0.1:
		yaw -= look_input.x * 2.2 * delta
		pitch = clampf(pitch - look_input.y * 1.4 * delta, -1.2, 0.6)
		_manual_time = 1.5
	else:
		_manual_time -= delta

	if not on_foot:
		if mode == 2:
			yaw = lerp_angle(yaw, heading, 1.0 - exp(-10.0 * delta))
			pitch = lerpf(pitch, -0.05, 1.0 - exp(-6.0 * delta))
		elif _manual_time <= 0.0:
			yaw = lerp_angle(yaw, heading, 1.0 - exp(-2.5 * delta))
			pitch = lerpf(pitch, -0.2, 1.0 - exp(-2.0 * delta))

	var fwd := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var dist: float = cfg["d"]
	var pos := _pivot - fwd * dist
	if dist < 0.1:
		pos = _pivot + Vector3(-sin(yaw), 0.0, -cos(yaw)) * 0.35
	elif is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(_pivot, pos, 1, exclude)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			pos = hit["position"] + hit["normal"] * 0.25
	global_position = pos
	rotation = Vector3(pitch, yaw, 0.0)
