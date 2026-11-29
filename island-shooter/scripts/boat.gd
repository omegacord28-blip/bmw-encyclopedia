class_name Boat
extends RigidBody3D
## Speed boat with simple per-point buoyancy on the animated wave surface.

const FLOAT_POINTS := [Vector3(0, -0.3, -1.7), Vector3(0, -0.3, 1.6), Vector3(0.7, -0.3, -0.6), Vector3(-0.7, -0.3, -0.6),
	Vector3(0.7, -0.3, 1.0), Vector3(-0.7, -0.3, 1.0)]
const THRUST := 5200.0
const DRAG_C := 20.0

var seat: VehicleSeat
var _wake: CPUParticles3D
var _spray: CPUParticles3D
var _w: IslandWorld
var _hull: Node3D
var hull_color := Color(0.92, 0.93, 0.95)
var trim_color := Color(0.1, 0.35, 0.65)
var ai: bool = false
var ai_input := Vector2.ZERO
var _gun_pivot: Node3D
var _gun_barrel: Node3D
var _muzzle: Marker3D
var _cd: float = 0.0

func _ready() -> void:
	_w = Game.world as IslandWorld
	mass = 450.0
	collision_layer = 8
	collision_mask = 1
	linear_damp = 0.35
	angular_damp = 2.2
	can_sleep = false
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.25, 0.2)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.6, 0.8, 4.2)
	cs.shape = bs
	cs.position.y = 0.0
	add_child(cs)
	_build_visual()
	_build_gun()
	seat = VehicleSeat.new()
	add_child(seat)
	seat.setup(self, "човен", 260.0, 9.0)
	seat.cam_height = 2.4
	seat.exit_local = Vector3(-1.6, 0.8, 0.8)
	_wake = _make_particles(Color(0.92, 0.97, 1.0, 1.0), 60, 2.2, 0.16)
	_wake.position = Vector3(0, 0, 2.0)
	_wake.top_level = false
	_spray = _make_particles(Color(1, 1, 1, 1), 24, 0.7, 0.07)
	_spray.position = Vector3(0, 0.1, -1.9)
	_spray.direction = Vector3(0, 1, 0.3)
	_spray.initial_velocity_min = 1.5
	_spray.initial_velocity_max = 3.5
	_spray.gravity = Vector3(0, -7, 0)

func _make_particles(color: Color, amount: int, life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.direction = Vector3(0, 0.15, 0)
	p.spread = 90.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.2
	p.gravity = Vector3.ZERO
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 5
	m.rings = 2
	p.mesh = m
	p.material_override = MeshLib.mat(color, 1.0, true)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _build_visual() -> void:
	_hull = Node3D.new()
	add_child(_hull)
	var white := hull_color
	var blue := trim_color
	MeshLib.box_node(_hull, Vector3(0, -0.2, 0.1), Vector3(1.5, 0.3, 3.6), white, false)
	for sx in [-1.0, 1.0]:
		MeshLib.box_node(_hull, Vector3(sx * 0.76, 0.2, 0.1), Vector3(0.14, 0.55, 3.6), blue, false)
	MeshLib.box_node(_hull, Vector3(0, 0.0, 2.0), Vector3(1.5, 0.8, 0.14), white, false)
	var bow := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(1.5, 1.5, 0.5)
	bow.mesh = pm
	bow.material_override = MeshLib.mat(white)
	bow.rotation.x = -PI * 0.5
	bow.position = Vector3(0, 0.05, -2.5)
	_hull.add_child(bow)
	MeshLib.box_node(_hull, Vector3(0, 0.4, -0.5), Vector3(1.2, 0.55, 0.6), Color(0.25, 0.28, 0.3), false)
	MeshLib.box_node(_hull, Vector3(0, 0.78, -0.75), Vector3(1.2, 0.5, 0.06), Color(0.55, 0.75, 0.9, 1.0), false).rotation.x = -0.4
	MeshLib.box_node(_hull, Vector3(0, 0.15, 0.8), Vector3(1.3, 0.2, 0.5), Color(0.2, 0.2, 0.22), false)
	MeshLib.box_node(_hull, Vector3(0, 0.1, 2.15), Vector3(0.35, 0.8, 0.3), Color(0.15, 0.15, 0.17), false)
	MeshLib.box_node(_hull, Vector3(0, -0.5, 2.3), Vector3(0.14, 0.5, 0.4), Color(0.2, 0.2, 0.22), false)

func _build_gun() -> void:
	MeshLib.box_node(_hull, Vector3(0, 0.55, -1.35), Vector3(0.14, 0.5, 0.14), Color(0.15, 0.15, 0.16), false)
	_gun_pivot = Node3D.new()
	_gun_pivot.position = Vector3(0, 0.9, -1.35)
	_hull.add_child(_gun_pivot)
	_gun_barrel = Node3D.new()
	_gun_pivot.add_child(_gun_barrel)
	WeaponDefs._vb(_gun_barrel, Vector3(0, 0, -0.3), Vector3(0.16, 0.18, 0.7), Color(0.15, 0.16, 0.17))
	WeaponDefs._vb(_gun_barrel, Vector3(0, 0, -0.85), Vector3(0.05, 0.05, 0.5), Color(0.45, 0.47, 0.5))
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0, -1.15)
	_gun_barrel.add_child(_muzzle)

func has_gun() -> bool:
	return true

func aim_gun_at(target: Vector3, delta: float) -> void:
	var local := global_transform.affine_inverse() * target - _gun_pivot.position
	_gun_pivot.rotation.y = lerp_angle(_gun_pivot.rotation.y, atan2(-local.x, -local.z), 1.0 - exp(-12.0 * delta))
	_gun_barrel.rotation.x = lerp_angle(_gun_barrel.rotation.x, atan2(local.y, Vector2(local.x, local.z).length()), 1.0 - exp(-12.0 * delta))

func _input_vec() -> Vector2:
	if ai:
		return ai_input
	if seat.driver:
		return Ctl.move
	return Vector2.ZERO

func get_prompt(p: Player) -> String:
	return seat.get_prompt(p)

var hold_time: float = 0.0
var progress: float = 0.0

func interact(p: Player) -> void:
	seat.enter(p)

func take_hit(dmg: float, pos: Vector3, dir: Vector3, head: bool, src: String) -> int:
	return seat.take_hit(dmg, pos, dir, head, src)

func on_destroyed() -> void:
	_hull.visible = false
	_wake.emitting = false
	_spray.emitting = false

func _physics_process(delta: float) -> void:
	if seat.dead:
		return
	var wet := 0
	var up_force := mass * 9.8 / (FLOAT_POINTS.size() * 0.3)   # equilibrium at 0.3 m submerged
	var stern_wet := false
	for i in FLOAT_POINTS.size():
		var lp: Vector3 = FLOAT_POINTS[i]
		var gp := global_transform * lp
		var surf := _w.water_level_at(gp.x, gp.z)
		var depth := surf - gp.y
		if depth > 0.0:
			wet += 1
			if i == 1:
				stern_wet = true
			var pv := linear_velocity + angular_velocity.cross(gp - global_position)
			var f := clampf(depth, 0.0, 0.9) * up_force - pv.y * mass * 0.9 / FLOAT_POINTS.size()
			apply_force(Vector3(0, maxf(f, 0.0), 0), gp - global_position)
	var fwd := -global_transform.basis.z
	var right := global_transform.basis.x
	var flat_fwd := Vector3(fwd.x, 0, fwd.z).normalized()
	var v := linear_velocity
	var vh := Vector3(v.x, 0, v.z)
	if wet > 0:
		# hydrodynamic drag and keel (resist sideways slip)
		apply_central_force(-vh * vh.length() * DRAG_C * 0.25)
		apply_central_force(-right * v.dot(right) * mass * 2.5)
	var iv := _input_vec()
	if (seat.driver or ai) and wet > 0 and stern_wet:
		var thr := iv.y
		apply_force(flat_fwd * thr * THRUST * (1.0 if thr > 0.0 else 0.5), global_transform.basis * Vector3(0, 0, 1.6))
		var steer := -iv.x
		var sp := clampf(vh.length() / 5.0, 0.0, 1.0)
		var dir_sign := 1.0 if vh.dot(flat_fwd) >= -0.5 else -1.0
		apply_torque(Vector3.UP * steer * 1500.0 * (0.25 + sp) * dir_sign)
	# wake / spray
	var speed := vh.length()
	var surf_s := _w.water_level_at(global_position.x, global_position.z)
	_wake.global_position = Vector3(global_position.x, surf_s + 0.1, global_position.z) + global_transform.basis * Vector3(0, 0, 1.9)
	_wake.emitting = speed > 1.5 and wet > 0
	_wake.initial_velocity_max = 0.6 + speed * 0.08
	_spray.emitting = speed > 7.0 and wet > 0
	# engine feedback
	if seat.driver:
		Sfx.engine("boat", speed / 16.0, Ctl.move.y)
		_cd = maxf(0.0, _cd - delta)
		var aim := seat.aim_point()
		aim_gun_at(aim, delta)
		if Ctl.held["fire"] and _cd <= 0.0:
			_cd = 0.085
			VehicleSeat.mg_fire(self, _muzzle.global_position, aim, 12.0, "boat_mg")
	elif not ai:
		Sfx.engine("boat", -1.0, 0.0)
