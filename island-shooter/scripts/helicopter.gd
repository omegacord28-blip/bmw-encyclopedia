class_name Helicopter
extends AnimatableBody3D
## Mercenary attack helicopter: flies in, circles the player and fires its door gun.

var hp: float = 380.0
var max_hp: float = 380.0
var dead: bool = false
var _orbit: float = 0.0
var _rotor: Node3D
var _tail: Node3D
var _gun: Node3D
var _fire_cd: float = 3.0
var _burst: int = 0
var _smoke: CPUParticles3D
var _snd: AudioStreamPlayer3D
var _fall_v := Vector3.ZERO
var _w: IslandWorld
var los_fail: int = 0
var shots: int = 0
var velocity := Vector3.ZERO

func _ready() -> void:
	_w = Game.world as IslandWorld
	sync_to_physics = false
	collision_layer = 8
	collision_mask = 0
	add_to_group("damageable")
	add_to_group("enemy_boats")
	_orbit = randf() * TAU
	var body := Color(0.22, 0.25, 0.2)
	var dark := Color(0.1, 0.1, 0.1)
	var glass := Color(0.35, 0.5, 0.6)
	MeshLib.box_node(self, Vector3(0, 0, 0), Vector3(1.9, 1.8, 3.6), body, false)
	MeshLib.box_node(self, Vector3(0, -0.15, -2.0), Vector3(1.6, 1.3, 0.8), body, false)
	MeshLib.box_node(self, Vector3(0, 0.2, -2.35), Vector3(1.4, 0.8, 0.2), glass, false).rotation.x = 0.4
	for sx in [-0.96, 0.96]:
		MeshLib.box_node(self, Vector3(sx, 0.25, -0.6), Vector3(0.05, 0.6, 1.2), glass, false)
		MeshLib.box_node(self, Vector3(sx * 0.9, -1.25, 0), Vector3(0.1, 0.1, 3.2), dark, false)
		MeshLib.box_node(self, Vector3(sx * 0.9, -1.0, 0.8), Vector3(0.08, 0.5, 0.08), dark, false)
		MeshLib.box_node(self, Vector3(sx * 0.9, -1.0, -0.8), Vector3(0.08, 0.5, 0.08), dark, false)
	MeshLib.box_node(self, Vector3(0, 0.3, 3.6), Vector3(0.4, 0.45, 4.2), body, false)
	MeshLib.box_node(self, Vector3(0, 0.95, 5.5), Vector3(0.12, 1.1, 0.7), body, false)
	MeshLib.box_node(self, Vector3(0, -0.2, 0.3), Vector3(1.95, 0.25, 1.0), Color(0.6, 0.1, 0.08), false)
	MeshLib.cyl_node(self, Vector3(0, 1.05, 0), 0.25, 0.4, dark, false)
	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 1.3, 0)
	add_child(_rotor)
	for a in [0.0, PI * 0.5]:
		var blade := MeshLib.box_node(_rotor, Vector3.ZERO, Vector3(0.3, 0.05, 11.0), dark, false)
		blade.rotation.y = a
	_tail = Node3D.new()
	_tail.position = Vector3(0.25, 0.95, 5.6)
	add_child(_tail)
	var tb := MeshLib.box_node(_tail, Vector3.ZERO, Vector3(0.04, 1.8, 0.2), dark, false)
	tb.rotation.x = 0.0
	_gun = Node3D.new()
	_gun.position = Vector3(1.05, -0.3, -0.5)
	add_child(_gun)
	WeaponDefs._vb(_gun, Vector3(0, 0, -0.4), Vector3(0.12, 0.14, 0.9), dark)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.2, 2.2, 5.0)
	cs.shape = bs
	cs.position = Vector3(0, 0, 0.6)
	add_child(cs)
	_smoke = CPUParticles3D.new()
	_smoke.amount = 30
	_smoke.lifetime = 2.0
	_smoke.local_coords = false
	_smoke.direction = Vector3(0, 1, 0)
	_smoke.spread = 30.0
	_smoke.initial_velocity_min = 1.0
	_smoke.initial_velocity_max = 2.5
	_smoke.gravity = Vector3(0, 1.0, 0)
	_smoke.scale_amount_min = 2.0
	_smoke.scale_amount_max = 4.0
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sm.radial_segments = 6
	sm.rings = 3
	_smoke.mesh = sm
	_smoke.material_override = MeshLib.mat(Color(0.15, 0.15, 0.15), 1.0)
	_smoke.emitting = false
	_smoke.position = Vector3(0, 1.0, 1.0)
	add_child(_smoke)
	_snd = AudioStreamPlayer3D.new()
	_snd.bus = "World"
	_snd.stream = Sfx.stream("heli")
	_snd.unit_size = 30.0
	_snd.max_distance = 450.0
	add_child(_snd)
	_snd.play()
	if Game.hud:
		Game.hud.message("Вертоліт найманців! Шукайте РПГ.", 4.0)

func take_hit(dmg: float, _p: Vector3, _d: Vector3, _h: bool, src: String) -> int:
	if dead:
		return 0
	hp -= dmg * (2.6 if src == "rocket" else (1.0 if src in ["grenade", "barrel"] else 0.6))
	_smoke.emitting = hp < max_hp * 0.4
	if hp <= 0.0:
		_crash()
		return 2
	return 1

func _crash() -> void:
	dead = true
	_smoke.emitting = true
	remove_from_group("damageable")
	remove_from_group("enemy_boats")
	Game.kills += 1
	Game.unlock("heli")
	Game.earn(300, "вертоліт")
	if Game.hud:
		Game.hud.banner("ВЕРТОЛІТ ЗБИТО!", 3.0)
	_fall_v = Vector3(randf_range(-4, 4), -2.0, randf_range(-4, 4))

func _physics_process(delta: float) -> void:
	_rotor.rotate_y(delta * 26.0)
	_tail.rotate_x(delta * 30.0)
	var pos := global_position
	var ground := maxf(_w.get_height(pos.x, pos.z), _w.water_level_at(pos.x, pos.z))
	if dead:
		_fall_v.y -= 9.8 * delta
		global_position = pos + _fall_v * delta
		rotate_y(delta * 3.5)
		if global_position.y <= ground + 1.0:
			Game.explosion_damage(global_position + Vector3(0, 1, 0), 11.0, 140.0, "heli")
			Fx.explosion(global_position + Vector3(2, 1.5, 0), 10.0)
			queue_free()
		return
	var p := Game.player as Player
	if p == null or p.dead:
		return
	var pp := p.global_position
	_orbit += delta * 0.22
	var want := pp + Vector3(cos(_orbit) * 48.0, 0.0, sin(_orbit) * 48.0)
	want.y = maxf(_w.get_height(want.x, want.z) + 30.0, pp.y + 24.0)
	var to := want - pos
	var step := to.normalized() * minf(to.length(), 24.0 * delta) if to.length() > 0.01 else Vector3.ZERO
	global_position = pos + step
	velocity = step / maxf(delta, 0.0001)
	var look := Vector3(pp.x, global_position.y, pp.z)
	if look.distance_to(global_position) > 1.0:
		var target_basis := Basis.looking_at((look - global_position).normalized().rotated(Vector3.UP, 1.1), Vector3.UP)
		basis = basis.slerp(target_basis, 1.0 - exp(-2.0 * delta)).orthonormalized()
	_shoot(delta, p)

func _shoot(delta: float, p: Player) -> void:
	_fire_cd -= delta
	if _fire_cd > 0.0:
		return
	var from := _gun.global_position
	var tgt: Vector3 = (p.in_vehicle as Node3D).global_position if p.in_vehicle else p.global_position + Vector3(0, 1.0, 0)
	var dist := from.distance_to(tgt)
	if dist > 130.0:
		_fire_cd = 0.5
		return
	var space := get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, tgt, 1, [get_rid()])).is_empty():
		_fire_cd = 0.4
		los_fail += 1
		return
	shots += 1
	if _burst <= 0:
		_burst = 8
	_burst -= 1
	_fire_cd = 0.1 if _burst > 0 else randf_range(1.8, 2.8)
	var dir := (tgt - from).normalized()
	var s := tan(deg_to_rad(0.8 * (1.0 + dist / 80.0))) * sqrt(randf())
	var a := randf() * TAU
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	dir = (dir + (side * cos(a) + up * sin(a)) * s).normalized()
	var res := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 220.0, 1 | 2 | 8, [get_rid()]))
	var end := from + dir * 220.0
	var dmg := 6.0 * Game.enemy_damage_mult()
	if not res.is_empty():
		end = res["position"]
		var col: Object = res["collider"]
		if col is Player:
			(col as Player).take_damage(dmg, global_position)
		elif col != null and col.has_method("take_hit") and col != self:
			col.take_hit(dmg * 2.0, end, dir, false, "enemy")
		else:
			Fx.impact(end, res["normal"], "dirt")
	if from.y > 0.0 and end.y < 0.0:
		end = from.lerp(end, from.y / (from.y - end.y))
		Fx.splash(end)
	Fx.tracer(from, end)
	Sfx.play("shot_rifle", global_position, -2.0)
