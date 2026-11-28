class_name Car
extends VehicleBody3D
## Drivable car. Forward is -Z. Main sets throttle / brake_in (0..1) and
## steer_in (-1 left .. +1 right) while `driven` is true.

const ENGINE_POWER := 1400.0     # N per wheel, 4 driven wheels
const REVERSE_POWER := 800.0
const MAX_SPEED := 30.0          # m/s (~108 km/h)
const MAX_REVERSE := 8.0
const MAX_STEER := 0.5           # rad

var throttle := 0.0
var brake_in := 0.0
var steer_in := 0.0
var driven := false

var _flip_time := 0.0
var _lights: Array[SpotLight3D] = []


func _init() -> void:
	name = "Car"
	mass = 1000.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.35, 0.0)
	linear_damp = 0.03
	angular_damp = 0.6

	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 0.8, 4.2)
	cs.shape = box
	cs.position = Vector3(0.0, 0.55, 0.0)
	add_child(cs)

	CarModel.add_body(self, CarModel.PALETTE[0])
	for x in [-0.65, 0.65]:
		var l := SpotLight3D.new()
		l.position = Vector3(x, 0.7, -2.2)
		l.rotation_degrees.x = -4.0
		l.spot_range = 40.0
		l.spot_angle = 30.0
		l.light_energy = 3.0
		l.visible = false
		add_child(l)
		_lights.append(l)

	for x in [-0.95, 0.95]:
		for z in [-1.3, 1.3]:
			_add_wheel(Vector3(x, 0.35, z), z < 0.0)


func _add_wheel(pos: Vector3, front: bool) -> void:
	var w := VehicleWheel3D.new()
	w.position = pos
	w.wheel_radius = 0.35
	w.wheel_rest_length = 0.15
	w.suspension_travel = 0.25
	w.suspension_stiffness = 45.0
	w.suspension_max_force = 9000.0
	w.damping_compression = 2.0
	w.damping_relaxation = 2.4
	w.wheel_friction_slip = 4.0
	w.wheel_roll_influence = 0.3
	w.use_as_traction = true
	w.use_as_steering = front
	var mi := CarModel.wheel_mesh()
	w.add_child(mi)
	add_child(w)


func set_headlights(on: bool) -> void:
	for l in _lights:
		l.visible = on


func forward_speed() -> float:
	return linear_velocity.dot(-global_transform.basis.z)


func speed_kmh() -> float:
	return linear_velocity.length() * 3.6


## Yaw angle of the car's forward axis (same convention as Node3D.rotation.y).
func heading() -> float:
	var f := -global_transform.basis.z
	return atan2(-f.x, -f.z)


func _physics_process(delta: float) -> void:
	var fwd := forward_speed()
	var eng := 0.0
	var brk := 0.0
	var steer_target := 0.0
	if driven:
		var grip := lerpf(1.0, 0.35, clampf(absf(fwd) / 25.0, 0.0, 1.0))
		steer_target = -steer_in * MAX_STEER * grip   # +steering turns left in Godot
		if brake_in > 0.05:
			if fwd > 1.5:
				brk = 25.0 * brake_in
			elif fwd > -MAX_REVERSE:
				eng = -REVERSE_POWER * brake_in
		elif throttle > 0.05:
			if fwd < MAX_SPEED:
				eng = ENGINE_POWER * throttle
		else:
			brk = 1.5   # engine braking
	else:
		brk = 20.0 if linear_velocity.length() < 3.0 else 2.0   # parked: handbrake
	engine_force = -eng   # VehicleBody3D drives toward +Z for positive force; our nose is -Z
	brake = brk
	steering = move_toward(steering, steer_target, 3.0 * delta)

	# Flip recovery: turned over for 2.5 s -> set upright.
	if global_transform.basis.y.y < 0.3:
		_flip_time += delta
		if _flip_time > 2.5:
			_flip_time = 0.0
			var yaw := heading()
			global_transform = Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3.UP * 1.5)
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
	else:
		_flip_time = 0.0
