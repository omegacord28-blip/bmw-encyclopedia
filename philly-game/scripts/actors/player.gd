class_name Player
extends CharacterBody3D
## On-foot character. Main sets `move_input` (screen-relative, x right / y back,
## like Input.get_vector) and `cam_yaw` every physics frame.

const WALK_SPEED := 3.5
const RUN_SPEED := 7.0
const GRAVITY := 24.0

signal hurt_taken(amount: float)
signal died
signal footstep(strength: float)          # a foot comes down (0..1, louder when running)

const MAX_HEALTH := 100.0

var move_input := Vector2.ZERO
var cam_yaw := 0.0
var health := MAX_HEALTH
var speed_scale := 1.0      # < 1 while wading through water

var _shape: CollisionShape3D
var _visual: Node3D
var _limbs: Array[Node3D] = []   # left arm, right arm, left leg, right leg (pivots)
var _stride := 0.0


func _init() -> void:
	name = "Player"
	collision_layer = CarModel.LAYER_PLAYER
	collision_mask = CarModel.LAYER_WORLD | CarModel.LAYER_VEHICLES
	floor_snap_length = 0.6                 # stay glued to the ground going downhill
	floor_max_angle = deg_to_rad(52.0)      # hillsides up to ~125 % can be walked
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	_shape.shape = cap
	_shape.position.y = 0.9
	add_child(_shape)

	_visual = Node3D.new()
	add_child(_visual)
	var skin := Color(0.9, 0.72, 0.58)
	var shirt := Color(0.15, 0.35, 0.75)
	var jeans := Color(0.18, 0.22, 0.32)
	var hair := Color(0.2, 0.12, 0.07)
	_add_shape(PersonShape.torso(), Vector3(0, 1.16, 0), shirt, _visual)
	_add_shape(PersonShape.head(), Vector3(0, 1.6, 0), skin, _visual)
	_add_shape(PersonShape.hair(), Vector3(0, 1.6, 0), hair, _visual)
	for side in [-1.0, 1.0]:                                   # arms: sleeve + hand, swinging from the shoulder
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.28, 1.42, 0)
		_visual.add_child(pivot)
		_add_shape(PersonShape.arm(), Vector3.ZERO, shirt, pivot)
		_add_shape(PersonShape.hand(), Vector3.ZERO, skin, pivot)
		_limbs.append(pivot)
	for side in [-1.0, 1.0]:                                   # legs: trousers + shoe, swinging from the hip
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.11, 0.87, 0)
		_visual.add_child(pivot)
		_add_shape(PersonShape.leg(), Vector3.ZERO, jeans, pivot)
		_limbs.append(pivot)


## A PersonShape mesh tinted with `col` (its white vertices; eyes and shoes stay dark).
func _add_shape(mesh: ArrayMesh, pos: Vector3, col: Color, parent: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh.duplicate() as ArrayMesh
	mi.mesh.surface_set_material(0, mat)
	mi.position = pos
	parent.add_child(mi)


func _add_part(mesh: Mesh, pos: Vector3, col: Color, radius := 0.0, height := 0.0, box := Vector3.ZERO) -> void:
	if mesh is CapsuleMesh:
		mesh.radius = radius
		mesh.height = height
	elif mesh is SphereMesh:
		mesh.radius = radius
		mesh.height = height
	elif mesh is CylinderMesh:
		mesh.top_radius = radius
		mesh.bottom_radius = radius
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


## A limb hangs from a pivot (shoulder / hip) so it can swing; `tip` colours the hand or shoe.
func _add_limb(pivot_pos: Vector3, col: Color, tip: Color, radius: float, length: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	_visual.add_child(pivot)
	for part in [[Vector3(0, -length * 0.45, 0), col, length * 0.9], [Vector3(0, -length + 0.06, -0.03), tip, 0.14]]:
		var m := CapsuleMesh.new()
		m.radius = radius
		m.height = maxf(part[2], radius * 2.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[1]
		mat.roughness = 1.0
		m.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.position = part[0]
		pivot.add_child(mi)
	return pivot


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
		target = dir * lerpf(WALK_SPEED, RUN_SPEED, clampf((mag - 0.5) * 2.0, 0.0, 1.0)) * speed_scale
	velocity.x = move_toward(velocity.x, target.x, 45.0 * delta)
	velocity.z = move_toward(velocity.z, target.z, 45.0 * delta)
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed > 0.5:
		_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-velocity.x, -velocity.z), 12.0 * delta)
	_animate(delta, speed)


func _animate(delta: float, speed: float) -> void:
	var amp := clampf(speed / RUN_SPEED, 0.0, 1.0) * 0.9
	if speed > 0.3:
		_stride += delta * (4.0 + speed * 1.3)
	else:
		_stride = lerpf(_stride, roundf(_stride / PI) * PI, 10.0 * delta)
	var sw := sin(_stride) * amp
	if speed > 0.8 and is_on_floor() and sign(sin(_stride)) != sign(sin(_stride - delta * (4.0 + speed * 1.3))) and amp > 0.05:
		footstep.emit(clampf(speed / RUN_SPEED, 0.25, 1.0))
	_limbs[0].rotation.x = sw
	_limbs[1].rotation.x = -sw
	_limbs[2].rotation.x = -sw
	_limbs[3].rotation.x = sw
	_visual.position.y = absf(cos(_stride)) * 0.05 * amp


## Lose health; `push` is added to the velocity (knock-back).
func hurt(amount: float, push := Vector3.ZERO) -> void:
	if health <= 0.0 or amount <= 0.0:
		return
	health = maxf(health - amount, 0.0)
	velocity += push
	hurt_taken.emit(amount)
	if health <= 0.0:
		died.emit()


func heal(amount: float) -> void:
	health = minf(health + amount, MAX_HEALTH)


## Yaw the character faces (same convention as the car's heading).
func facing() -> float:
	return _visual.rotation.y
