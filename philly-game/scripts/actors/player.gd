class_name Player
extends CharacterBody3D
## On-foot character. Main sets `move_input` (screen-relative, x right / y back,
## like Input.get_vector) and `cam_yaw` every physics frame.

const WALK_SPEED := 3.5
const RUN_SPEED := 7.0
const GRAVITY := 24.0

var move_input := Vector2.ZERO
var cam_yaw := 0.0

var _shape: CollisionShape3D
var _visual: Node3D


func _init() -> void:
	name = "Player"
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	_shape.shape = cap
	_shape.position.y = 0.9
	add_child(_shape)

	_visual = Node3D.new()
	add_child(_visual)
	_add_part(CapsuleMesh.new(), Vector3(0, 0.85, 0), Color(0.15, 0.35, 0.75), 0.3, 1.3) # body
	_add_part(SphereMesh.new(), Vector3(0, 1.62, 0), Color(0.9, 0.72, 0.58), 0.2, 0.4) # head
	_add_part(CapsuleMesh.new(), Vector3(-0.35, 1.1, 0), Color(0.9, 0.72, 0.58), 0.1, 0.5) # left arm
	_add_part(CapsuleMesh.new(), Vector3(0.35, 1.1, 0), Color(0.9, 0.72, 0.58), 0.1, 0.5) # right arm
	_add_part(CapsuleMesh.new(), Vector3(-0.15, 0.3, 0), Color(0.2, 0.2, 0.2), 0.1, 0.5) # left leg
	_add_part(CapsuleMesh.new(), Vector3(0.15, 0.3, 0), Color(0.2, 0.2, 0.2), 0.1, 0.5) # right leg


func _add_part(mesh: Mesh, pos: Vector3, col: Color, radius := 0.0, height := 0.0, box := Vector3.ZERO) -> void:
	if mesh is CapsuleMesh:
		mesh.radius = radius
		mesh.height = height
	elif mesh is SphereMesh:
		mesh.radius = radius
		mesh.height = height
	elif mesh is BoxMesh:
		mesh.size = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 1.0
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	_visual.add_child(mi)


## On foot = true; false while driving (hidden, no collision, no processing).
func set_active(on: bool) -> void:
	_shape.set_deferred("disabled", not on)
	set_physics_process(on)
	visible = on


func _physics_process(delta: float) -> void:
	var mag := minf(move_input.length(), 1.0)
	var target := Vector3.ZERO
	if mag > 0.05:
		var dir := Vector3(move_input.x, 0.0, move_input.y).normalized().rotated(Vector3.UP, cam_yaw)
		target = dir * lerpf(WALK_SPEED, RUN_SPEED, clampf((mag - 0.5) * 2.0, 0.0, 1.0))
	velocity.x = move_toward(velocity.x, target.x, 45.0 * delta)
	velocity.z = move_toward(velocity.z, target.z, 45.0 * delta)
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	if Vector2(velocity.x, velocity.z).length() > 0.5:
		_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-velocity.x, -velocity.z), 12.0 * delta)


## Yaw the character faces (same convention as the car's heading).
func facing() -> float:
	return _visual.rotation.y
