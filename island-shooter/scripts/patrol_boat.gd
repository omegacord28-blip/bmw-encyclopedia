class_name PatrolBoat
extends Boat
## Mercenary patrol boat: circles the island, chases the player at sea and shoots with a bow MG.

var waypoints: Array[Vector3] = []
var alerted: bool = false
var _wp: int = 0
var _fire_cd: float = 1.5
var _burst: int = 0
var _orbit: float = 0.0

func _init() -> void:
	hull_color = Color(0.24, 0.26, 0.24)
	trim_color = Color(0.6, 0.1, 0.08)
	ai = true

func _ready() -> void:
	super._ready()
	seat.label = "катер"
	seat.hp = 320.0
	seat.max_hp = 320.0
	remove_from_group("interactable")
	remove_from_group("vehicles")
	add_to_group("enemy_boats")
	_orbit = randf() * TAU
	# gunner behind the bow gun
	var g := Node3D.new()
	g.position = Vector3(0, 0.3, -0.75)
	_hull.add_child(g)
	WeaponDefs._vb(g, Vector3(0, 0.55, 0), Vector3(0.45, 0.6, 0.28), Color(0.2, 0.22, 0.2))
	WeaponDefs._vb(g, Vector3(0, 0.95, 0), Vector3(0.2, 0.2, 0.2), Color(0.78, 0.58, 0.44))
	WeaponDefs._vb(g, Vector3(0, 1.08, 0), Vector3(0.28, 0.1, 0.28), Color(0.1, 0.1, 0.1))
	for i in 10:
		var a := TAU * i / 10.0
		var r := _w.coast_radius(a) + 80.0
		waypoints.append(Vector3(cos(a) * r, 0.0, sin(a) * r))
	var best := 1e9
	for i in waypoints.size():
		var d := waypoints[i].distance_to(global_position)
		if d < best:
			best = d
			_wp = i

func get_prompt(_p: Player) -> String:
	return ""

func on_destroyed() -> void:
	super.on_destroyed()
	remove_from_group("enemy_boats")
	Game.kills += 1
	Game.unlock("boat")
	Game.earn(150, "катер")
	if Game.hud:
		Game.hud.message("Патрульний катер знищено!", 3.0)

func _physics_process(delta: float) -> void:
	if not seat.dead:
		_ai(delta)
	super._physics_process(delta)

func _ai(delta: float) -> void:
	var pos := global_position
	var target := waypoints[_wp]
	var chase := false
	var p := Game.player as Player
	if p != null and not p.dead:
		var pp := p.global_position
		var d := Vector2(pp.x - pos.x, pp.z - pos.z).length()
		var at_sea := p.in_vehicle is Boat or p.swimming or pp.y < 2.0
		if d < 180.0 and at_sea:
			alerted = true
		if d > 320.0:
			alerted = false
		if alerted:
			chase = true
			_orbit += delta * 0.35
			target = Vector3(pp.x, 0.0, pp.z) + Vector3(cos(_orbit), 0.0, sin(_orbit)) * 30.0
			_gunner(delta, p, d)
	if not chase and Vector2(target.x - pos.x, target.z - pos.z).length() < 30.0:
		_wp = (_wp + 1) % waypoints.size()
	var to := target - pos
	to.y = 0.0
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	# keep off the beach: steer outwards if shallow water is ahead
	var ahead := pos + fwd * 24.0
	if _w.get_height(ahead.x, ahead.z) > -1.8 or _w.get_height(pos.x, pos.z) > -1.2:
		to = Vector3(pos.x, 0.0, pos.z).normalized() * 30.0 + fwd * 4.0
	if to.length() < 0.5:
		ai_input = Vector2.ZERO
		return
	var ang := fwd.signed_angle_to(to.normalized(), Vector3.UP)
	var thr := 1.0 if absf(ang) < 1.4 else 0.45
	if chase and to.length() < 15.0:
		thr = 0.5
	ai_input = Vector2(clampf(-ang * 1.6, -1.0, 1.0), thr)

func _gunner(delta: float, p: Player, dist: float) -> void:
	var tgt: Vector3
	if p.in_vehicle:
		tgt = (p.in_vehicle as Node3D).global_position + Vector3(0, 0.8, 0)
	else:
		tgt = p.global_position + Vector3(0, 1.1, 0)
	aim_gun_at(tgt, delta)
	_fire_cd -= delta
	if dist > 120.0 or _fire_cd > 0.0:
		return
	var from := _muzzle.global_position
	var space := get_world_3d().direct_space_state
	var los := PhysicsRayQueryParameters3D.create(from, tgt, 1, [get_rid()])
	if not space.intersect_ray(los).is_empty():
		_fire_cd = 0.4
		return
	if _burst <= 0:
		_burst = 6
	_burst -= 1
	_fire_cd = 0.11 if _burst > 0 else randf_range(1.3, 2.2)
	var dir := (tgt - from).normalized()
	var s := tan(deg_to_rad(1.6 * (1.0 + dist / 70.0))) * sqrt(randf())
	var a := randf() * TAU
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	dir = (dir + (side * cos(a) + up * sin(a)) * s).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 200.0, 1 | 2 | 8, [get_rid()])
	var res := space.intersect_ray(q)
	var end := from + dir * 200.0
	var dmg := 4.0 * Game.enemy_damage_mult()
	if not res.is_empty():
		end = res["position"]
		var col: Object = res["collider"]
		if col is Player:
			(col as Player).take_damage(dmg, global_position)
		elif col != null and col.has_method("take_hit"):
			col.take_hit(dmg * 2.0, end, dir, false, "enemy")
			Fx.impact(end, res["normal"], "metal")
	if from.y > 0.0 and end.y < 0.0:
		end = from.lerp(end, from.y / (from.y - end.y))
		Fx.splash(end)
	Fx.tracer(from, end)
	Sfx.play("shot_rifle", global_position, -3.0)
