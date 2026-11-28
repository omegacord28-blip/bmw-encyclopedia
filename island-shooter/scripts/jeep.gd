class_name Jeep
extends VehicleBody3D
## Off-road jeep with a roof-mounted machine gun (fires where the camera points).

const MAX_SPEED := 21.0
const GUN_RATE := 0.075
const GUN_DAMAGE := 14.0

var seat: VehicleSeat
var hold_time: float = 0.0
var progress: float = 0.0
var _gun_pivot: Node3D
var _gun_barrel: Node3D
var _muzzle: Marker3D
var _cd: float = 0.0
var _flip_t: float = 0.0
var _body_meshes: Array[MeshInstance3D] = []
var _w: IslandWorld
var _lights: Array[SpotLight3D] = []

func _ready() -> void:
	_w = Game.world as IslandWorld
	mass = 1000.0
	collision_layer = 8
	collision_mask = 1
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.1, 0.1)
	can_sleep = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.8, 0.7, 3.6)
	cs.shape = bs
	cs.position.y = 0.85
	add_child(cs)
	for z in [-1.25, 1.25]:
		for x in [-0.95, 0.95]:
			_add_wheel(Vector3(x, 0.5, z), z < 0.0)
	_build_visual()
	for sx in [-0.6, 0.6]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(sx, 1.0, -1.9)
		sl.spot_range = 38.0
		sl.spot_angle = 32.0
		sl.light_energy = 3.5
		sl.light_color = Color(1.0, 0.95, 0.8)
		sl.visible = false
		add_child(sl)
		_lights.append(sl)
	seat = VehicleSeat.new()
	add_child(seat)
	seat.setup(self, "джип", 320.0, 8.0, true)
	seat.cam_height = 2.6
	seat.exit_local = Vector3(-2.2, 0.3, 0.2)

func _add_wheel(pos: Vector3, front: bool) -> void:
	var w := VehicleWheel3D.new()
	w.position = pos
	w.use_as_steering = front
	w.use_as_traction = true
	w.wheel_radius = 0.42
	w.wheel_rest_length = 0.2
	w.suspension_travel = 0.3
	w.suspension_stiffness = 48.0
	w.suspension_max_force = 9000.0
	w.damping_compression = 1.0
	w.damping_relaxation = 1.4
	w.wheel_friction_slip = 9.0 if front else 10.5
	w.wheel_roll_influence = 0.15
	add_child(w)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.42
	cm.bottom_radius = 0.42
	cm.height = 0.34
	cm.radial_segments = 12
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = MeshLib.mat(Color(0.08, 0.08, 0.09), 1.0)
	mi.rotation.z = PI * 0.5
	w.add_child(mi)
	var hub := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.2
	hm.bottom_radius = 0.2
	hm.height = 0.36
	hm.radial_segments = 8
	hm.rings = 1
	hub.mesh = hm
	hub.material_override = MeshLib.mat(Color(0.6, 0.6, 0.62), 0.5)
	hub.rotation.z = PI * 0.5
	w.add_child(hub)

func _box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshLib.box_node(self, pos, size, color, false) as MeshInstance3D
	_body_meshes.append(m)
	return m

func _build_visual() -> void:
	var olive := Color(0.30, 0.36, 0.20)
	var dark := Color(0.12, 0.13, 0.12)
	_box(Vector3(0, 0.75, 0.0), Vector3(1.8, 0.45, 3.5), olive)
	_box(Vector3(0, 0.98, -1.35), Vector3(1.7, 0.2, 0.9), olive)
	_box(Vector3(0, 0.55, -1.9), Vector3(1.9, 0.3, 0.25), dark)
	_box(Vector3(0, 0.55, 1.85), Vector3(1.9, 0.3, 0.25), dark)
	for sx in [-0.85, 0.85]:
		_box(Vector3(sx, 1.2, -0.55), Vector3(0.08, 0.6, 0.08), dark)
		_box(Vector3(sx, 1.85, 0.9), Vector3(0.08, 1.0, 0.08), dark)
	_box(Vector3(0, 1.78, -0.55), Vector3(1.7, 0.08, 0.08), dark)
	_box(Vector3(0, 2.3, 0.9), Vector3(1.7, 0.08, 0.08), dark)
	_box(Vector3(-0.45, 1.1, -0.1), Vector3(0.6, 0.15, 0.6), Color(0.2, 0.2, 0.2))
	_box(Vector3(0.45, 1.1, -0.1), Vector3(0.6, 0.15, 0.6), Color(0.2, 0.2, 0.2))
	_box(Vector3(0, 1.4, -0.95), Vector3(1.5, 0.45, 0.07), Color(0.55, 0.75, 0.9)).rotation.x = -0.35
	# machine gun mount
	_box(Vector3(0, 1.5, 0.85), Vector3(0.18, 1.0, 0.18), dark)
	_gun_pivot = Node3D.new()
	_gun_pivot.position = Vector3(0, 1.95, 0.85)
	add_child(_gun_pivot)
	_gun_barrel = Node3D.new()
	_gun_pivot.add_child(_gun_barrel)
	WeaponDefs._vb(_gun_barrel, Vector3(0, 0, -0.35), Vector3(0.18, 0.2, 0.8), Color(0.15, 0.16, 0.17))
	WeaponDefs._vb(_gun_barrel, Vector3(0, 0, -1.0), Vector3(0.06, 0.06, 0.6), Color(0.45, 0.47, 0.5))
	WeaponDefs._vb(_gun_barrel, Vector3(0, -0.15, -0.1), Vector3(0.12, 0.18, 0.3), Color(0.25, 0.3, 0.2))
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0, -1.35)
	_gun_barrel.add_child(_muzzle)

func has_gun() -> bool:
	return true

func get_prompt(p: Player) -> String:
	return seat.get_prompt(p)

func interact(p: Player) -> void:
	seat.enter(p)

func take_hit(dmg: float, pos: Vector3, dir: Vector3, head: bool, src: String) -> int:
	return seat.take_hit(dmg, pos, dir, head, src)

func on_destroyed() -> void:
	for m in _body_meshes:
		m.material_override = MeshLib.mat(Color(0.08, 0.07, 0.06), 1.0)
	engine_force = 0.0

func _physics_process(delta: float) -> void:
	if seat.dead:
		return
	var night := _w.day_factor < 0.5
	for l in _lights:
		l.visible = night and (seat.driver != null)
	var speed := linear_velocity.length()
	var in_water := global_position.y < _w.water_level_at(global_position.x, global_position.z) - 0.55
	if seat.driver and not in_water:
		var thr := Ctl.move.y
		var fwd_speed := linear_velocity.dot(-global_transform.basis.z)  # model faces -Z
		if thr > 0.05 and speed < MAX_SPEED:
			engine_force = -thr * 5200.0
			brake = 0.0
		elif thr < -0.05:
			if fwd_speed > 1.5:
				engine_force = 0.0
				brake = 38.0
			elif speed < 8.0:
				engine_force = -thr * 3600.0
				brake = 0.0
			else:
				engine_force = 0.0
		else:
			engine_force = 0.0
			brake = 5.0
		var max_steer := lerpf(0.6, 0.2, clampf(speed / 20.0, 0.0, 1.0))
		steering = lerpf(steering, -Ctl.move.x * max_steer, 1.0 - exp(-7.0 * delta))
	else:
		engine_force = 0.0
		brake = 14.0 if seat.driver == null else 4.0
		steering = lerpf(steering, 0.0, 0.2)
	if in_water:
		seat.hp -= 18.0 * delta
		if seat.hp <= 0.0:
			seat.blow_up()
	# flipped over: roll back upright after a few seconds
	if global_transform.basis.y.y < 0.25:
		_flip_t += delta
		if _flip_t > 3.0:
			_flip_t = 0.0
			var pos := global_position + Vector3(0, 1.5, 0)
			var yaw := rotation.y
			global_transform = Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), pos)
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
	else:
		_flip_t = 0.0
	# machine gun
	_cd = maxf(0.0, _cd - delta)
	if seat.driver:
		var aim := seat.aim_point()
		var local := global_transform.affine_inverse() * aim - _gun_pivot.position
		_gun_pivot.rotation.y = lerp_angle(_gun_pivot.rotation.y, atan2(-local.x, -local.z), 1.0 - exp(-14.0 * delta))
		_gun_barrel.rotation.x = lerp_angle(_gun_barrel.rotation.x, atan2(local.y, Vector2(local.x, local.z).length()), 1.0 - exp(-14.0 * delta))
		if Ctl.held["fire"] and _cd <= 0.0:
			_cd = GUN_RATE
			_fire(aim)
		Sfx.engine("jeep", speed / MAX_SPEED, Ctl.move.y)
	else:
		Sfx.engine("jeep", -1.0, 0.0)

func _fire(aim: Vector3) -> void:
	var from := _muzzle.global_position
	var dir := (aim - from).normalized()
	var ang := randf() * TAU
	var s := tan(deg_to_rad(1.4)) * sqrt(randf())
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	dir = (dir + (side * cos(ang) + up * sin(ang)) * s).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 260.0, 1 | 4 | 8, [get_rid()])
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * 260.0
	if not res.is_empty():
		end = res["position"]
		var col: Object = res["collider"]
		if col != null and col.has_method("take_hit"):
			var hd: bool = col.has_method("is_head_hit") and col.is_head_hit(end)
			var r: Variant = col.take_hit(GUN_DAMAGE * (2.0 if hd else 1.0), end, dir, hd, "jeep_mg")
			Fx.impact(end, res["normal"], "blood" if col.is_in_group("enemies") else "metal")
			if Game.hud:
				Game.hud.hit_marker(r is int and int(r) == 2)
		else:
			Fx.impact(end, res["normal"], "dirt")
	if from.y > 0.0 and end.y < 0.0:
		end = from.lerp(end, from.y / (from.y - end.y))
		Fx.splash(end)
	Fx.tracer(from, end)
	Game.noise.emit(global_position, 90.0, "shot")
	Sfx.play("shot_rifle", global_position)
