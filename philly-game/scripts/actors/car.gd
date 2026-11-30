class_name Car
extends VehicleBody3D
## Drivable car. Forward is -Z. Main sets throttle / brake_in (0..1) and
## steer_in (-1 left .. +1 right) while `driven` is true.
## Damage: every hard knock (sudden velocity change) costs health; below 45 % the
## engine weakens and it smokes; at 0 it burns for BURN_TIME s, then explodes.

const ENGINE_POWER := 1400.0     # N per wheel, 4 driven wheels
const REVERSE_POWER := 800.0
const MAX_SPEED := 30.0          # m/s (~108 km/h)
const MAX_REVERSE := 8.0
const MAX_STEER := 0.5           # rad
const MAX_HEALTH := 1000.0
const BURN_TIME := 4.0

## Tuning (bought at a repair shop): 0 engine, 1 tyres, 2 brakes, 3 body. Each has TUNE_MAX levels.
const TUNE_NAMES := ["Двигун", "Шини", "Гальма", "Корпус"]
const TUNE_EFFECTS := ["потужність +15 %, швидкість +6 %", "зчеплення з дорогою +12 %", "гальмування +20 %", "пошкодження −15 %"]
const TUNE_MAX := 3
const TUNE_COST := [250, 500, 900]        # price of level 1, 2, 3 of any upgrade

## Emitted when the car hits another body hard (relative speed in m/s).
signal crashed(other: Node, speed: float)
## Any hard knock: `dv` = velocity change in one physics step (m/s). Used for driver injuries.
signal impact(dv: float)
signal caught_fire
signal exploded(pos: Vector3)

## Tyre grip factor for every car (Weather lowers it on wet roads).
static var grip_scale := 1.0

var throttle := 0.0
var brake_in := 0.0
var steer_in := 0.0
var driven := false
var car_type := CarModel.SEDAN
var color := Color.WHITE
var tune: Array[int] = [0, 0, 0, 0]

var _flip_time := 0.0
var _wheels: Array[VehicleWheel3D] = []
var _wheel_grip := 1.0
var _lights: Array[SpotLight3D] = []
var _power_scale := 1.0
var _prev_vel := Vector3.ZERO
var light_bar: Node3D
var health := MAX_HEALTH
var burning := false
var wrecked := false
var flooded := false        # engine drowned in water

var _burn_t := 0.0
var _skip_dv := 2
var _parts: Array[MeshInstance3D] = []   # the body mesh (char)
var _paint_mat: StandardMaterial3D        # the paint surface (respray)
var _tail_mat: StandardMaterial3D         # the tail lights (they glow when the brakes are on)
var _brake_lit := false
var _smoke: CPUParticles3D
var _fire: CPUParticles3D
var _flash := OmniLight3D.new()
var _boom := AudioStreamPlayer3D.new()


func _init(type := CarModel.SEDAN, col: Color = CarModel.PALETTE[0]) -> void:
	name = "Car"
	car_type = type
	color = col
	mass = CarModel.mass(type)
	_power_scale = mass / 1000.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.35, 0.0)
	linear_damp = 0.03
	angular_damp = 0.6
	contact_monitor = true
	max_contacts_reported = 4
	collision_layer = CarModel.LAYER_VEHICLES
	collision_mask = CarModel.LAYER_WORLD | CarModel.LAYER_VEHICLES | CarModel.LAYER_PLAYER
	body_entered.connect(_on_body_entered)

	CarModel.add_collision(self, type)
	light_bar = CarModel.add_body(self, col, type)
	for c in get_children():
		if c is MeshInstance3D:
			_parts.append(c)
	_paint_mat = get_meta("paint_mat") as StandardMaterial3D
	_tail_mat = get_meta("tail_mat") as StandardMaterial3D
	var front := -CarModel.length(type) * 0.5
	_smoke = _make_particles(false, Vector3(0, 1.0, front + 0.8))
	_fire = _make_particles(true, Vector3(0, 0.95, front + 0.9))
	_flash.light_color = Color(1.0, 0.6, 0.25)
	_flash.omni_range = 20.0
	_flash.light_energy = 0.0
	_flash.position.y = 1.5
	add_child(_flash)
	_boom.unit_size = 25.0
	_boom.max_distance = 400.0
	add_child(_boom)
	for x in [-0.65, 0.65]:
		var l := SpotLight3D.new()
		l.position = Vector3(x, 0.7, front)
		l.rotation_degrees.x = -4.0
		l.spot_range = 40.0
		l.spot_angle = 30.0
		l.light_energy = 3.0
		l.visible = false
		add_child(l)
		_lights.append(l)

	var wx := CarModel.wheel_x(type)
	var wz := CarModel.wheel_z(type)
	for x in [-wx, wx]:
		for z in [-wz, wz]:
			_add_wheel(Vector3(x, 0.35, z), z < 0.0)


func _add_wheel(pos: Vector3, front: bool) -> void:
	var w := VehicleWheel3D.new()
	w.position = pos
	w.wheel_radius = 0.35
	w.wheel_rest_length = 0.15
	w.suspension_travel = 0.25
	w.suspension_stiffness = 45.0 * clampf(_power_scale, 1.0, 1.6)
	w.suspension_max_force = 9000.0 * _power_scale
	w.damping_compression = 2.0
	w.damping_relaxation = 2.4
	w.wheel_friction_slip = 4.0 * grip_scale
	w.wheel_roll_influence = 0.3
	_wheels.append(w)
	w.use_as_traction = true
	w.use_as_steering = front
	var mi := CarModel.wheel_mesh()
	w.add_child(mi)
	add_child(w)


func _on_body_entered(other: Node) -> void:
	var rel := _prev_vel
	if other is RigidBody3D:
		rel -= (other as RigidBody3D).linear_velocity
	if rel.length() > 4.0:
		crashed.emit(other, rel.length())


func _make_particles(fire: bool, pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.emitting = false
	p.amount = 16 if fire else 22
	p.lifetime = 0.7 if fire else 1.8
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 18.0
	p.gravity = Vector3(0, 2.5 if fire else 1.2, 0)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.6
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.0 if fire else 2.6))
	p.scale_amount_curve = curve
	var m := SphereMesh.new()
	m.radius = 0.22 if fire else 0.32
	m.height = m.radius * 2.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	var g := Gradient.new()
	if fire:
		g.set_color(0, Color(1.0, 0.85, 0.3, 0.95))
		g.set_color(1, Color(0.9, 0.2, 0.05, 0.0))
	else:
		g.set_color(0, Color(0.55, 0.55, 0.55, 0.55))
		g.set_color(1, Color(0.35, 0.35, 0.35, 0.0))
	p.color_ramp = g
	add_child(p)
	return p


func set_tune(index: int, level: int) -> void:
	tune[index] = clampi(level, 0, TUNE_MAX)


func power_mult() -> float:
	return 1.0 + 0.15 * tune[0]


func top_speed() -> float:
	return MAX_SPEED * (1.0 + 0.06 * tune[0])


func grip_mult() -> float:
	return 1.0 + 0.12 * tune[1]


func brake_mult() -> float:
	return 1.0 + 0.2 * tune[2]


func damage_mult() -> float:
	return 1.0 - 0.15 * tune[3]


## What a save file keeps of this car (see `Car.from_record`).
func record() -> Dictionary:
	return {"t": car_type, "c": color.to_html(false), "h": health, "u": tune.duplicate()}


static func from_record(d: Dictionary) -> Car:
	var code := String(d.get("c", ""))
	var col := Color.html(code) if Color.html_is_valid(code) else CarModel.PALETTE[0]
	var car := Car.new(clampi(int(d.get("t", CarModel.SEDAN)), 0, CarModel.TYPE_NAMES.size() - 1), col)
	var u: Array = d.get("u", [])
	for i in mini(u.size(), car.tune.size()):
		car.set_tune(i, int(u[i]))
	car.health = clampf(float(d.get("h", MAX_HEALTH)), 1.0, MAX_HEALTH)
	car._update_fx()
	return car


## Body damage in health points. 0 -> on fire -> explodes after BURN_TIME.
func take_damage(amount: float) -> void:
	if wrecked or amount <= 0.0:
		return
	amount *= damage_mult()
	health = maxf(health - amount, 0.0)
	_update_fx()
	if health <= 0.0 and not burning:
		burning = true
		_burn_t = BURN_TIME
		caught_fire.emit()


## Driven into deep water: dead engine, written off without a fire.
func sink() -> void:
	flooded = true
	wrecked = true
	health = 0.0
	driven = false
	set_headlights(false)
	_update_fx()


func repair() -> void:
	health = MAX_HEALTH
	burning = false
	wrecked = false
	flooded = false
	_skip_dv = 2
	for part in _parts:
		part.material_override = null
	_update_fx()


func repaint(col: Color) -> void:
	if _paint_mat != null:
		_paint_mat.albedo_color = col
	color = col


## Call after teleporting the car or setting its velocity, so the jump is not taken as a crash.
func reset_motion() -> void:
	_skip_dv = 2


func _update_fx() -> void:
	_smoke.emitting = health < MAX_HEALTH * 0.45 or wrecked
	_fire.emitting = (health < MAX_HEALTH * 0.15 or burning) and not wrecked
	var g := _smoke.color_ramp
	var dark := wrecked or health < MAX_HEALTH * 0.2
	g.set_color(0, Color(0.12, 0.12, 0.12, 0.7) if dark else Color(0.55, 0.55, 0.55, 0.55))


func _explode() -> void:
	burning = false
	wrecked = true
	health = 0.0
	driven = false
	var char_mat := StandardMaterial3D.new()
	char_mat.albedo_color = Color(0.09, 0.08, 0.08)
	char_mat.roughness = 1.0
	for part in _parts:
		part.material_override = char_mat
	_update_fx()
	set_headlights(false)
	apply_central_impulse(Vector3.UP * mass * 5.0)
	apply_torque_impulse(Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * mass * 1.5)
	_flash.light_energy = 12.0
	create_tween().tween_property(_flash, "light_energy", 0.0, 0.9)
	_boom.stream = AudioGenerator.explosion()
	_boom.play()
	exploded.emit(global_position)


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
	var grip_now := grip_scale * grip_mult()
	if absf(_wheel_grip - grip_now) > 0.002:         # wet road: the tyres slip earlier; tyre tuning grips more
		_wheel_grip = grip_now
		for w in _wheels:
			w.wheel_friction_slip = 4.0 * grip_now
	var fwd := forward_speed()
	var eng := 0.0
	var brk := 0.0
	var steer_target := 0.0
	if _skip_dv > 0:
		_skip_dv -= 1
	else:
		var dv := (linear_velocity - _prev_vel).length()
		if dv > 2.5:
			impact.emit(dv)
			take_damage(pow(dv - 2.5, 1.4) * 14.0 * sqrt(1300.0 / mass))
	if burning:
		_burn_t -= delta
		if _burn_t <= 0.0:
			_explode()
	var hp := 0.45 + 0.55 * clampf(health / (MAX_HEALTH * 0.45), 0.0, 1.0)
	if driven and not burning and not wrecked and not flooded:
		var grip := lerpf(1.0, 0.35, clampf(absf(fwd) / 25.0, 0.0, 1.0))
		steer_target = -steer_in * MAX_STEER * grip   # +steering turns left in Godot
		if brake_in > 0.05:
			if fwd > 1.5:
				brk = 25.0 * brake_in
			elif fwd > -MAX_REVERSE:
				eng = -REVERSE_POWER * brake_in * _power_scale * hp
		elif throttle > 0.05:
			if fwd < top_speed():
				eng = ENGINE_POWER * throttle * _power_scale * hp * power_mult()
		else:
			brk = 1.5   # engine braking
	else:
		brk = 20.0 if linear_velocity.length() < 3.0 else 2.0   # parked: handbrake
	_prev_vel = linear_velocity
	engine_force = -eng   # VehicleBody3D drives toward +Z for positive force; our nose is -Z
	brake = brk * _power_scale * pow(grip_scale, 1.6) * brake_mult()       # wet road: the brakes bite less
	var lit := driven and brake_in > 0.05 and fwd > -0.5
	if lit != _brake_lit and _tail_mat != null:
		_brake_lit = lit
		_tail_mat.emission_energy_multiplier = CarShape.TAIL_BRAKE if lit else CarShape.TAIL_DIM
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
			_skip_dv = 2
	else:
		_flip_time = 0.0
