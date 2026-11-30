class_name PatrolJeep
extends Jeep
## Mercenary jeep: drives the dirt roads, stops to fire its roof MG when it spots the player.

var route: Array[Vector3] = []
var alerted: bool = false
var _i: int = 0
var _fire_cd: float = 1.0
var _burst: int = 0
var _stuck_t: float = 0.0
var _reverse_t: float = 0.0
var _seen_t: float = 0.0
var _look_t: float = 0.0
var _can_see: bool = false

func _init() -> void:
	ai = true
	body_color = Color(0.22, 0.24, 0.22)

func _ready() -> void:
	super._ready()
	seat.label = "патрульний джип"
	seat.hp = 300.0
	seat.max_hp = 300.0
	remove_from_group("interactable")
	remove_from_group("vehicles")
	add_to_group("enemy_boats")
	# red stripe + gunner behind the MG
	for sx in [-0.915, 0.915]:
		MeshLib.box_node(self, Vector3(sx, 0.82, 0.0), Vector3(0.03, 0.12, 3.2), Color(0.7, 0.1, 0.08), false)
	var g := Node3D.new()
	g.position = Vector3(0, 1.1, 1.35)
	add_child(g)
	WeaponDefs._vb(g, Vector3(0, 0.45, 0), Vector3(0.45, 0.6, 0.28), Color(0.2, 0.22, 0.2))
	WeaponDefs._vb(g, Vector3(0, 0.85, 0), Vector3(0.2, 0.2, 0.2), Color(0.78, 0.58, 0.44))
	WeaponDefs._vb(g, Vector3(0, 0.98, 0), Vector3(0.28, 0.1, 0.28), Color(0.1, 0.1, 0.1))
	route = (Game.world as IslandWorld).patrol_route
	var best := 1e9
	for k in route.size():
		var d := route[k].distance_to(global_position)
		if d < best:
			best = d
			_i = k
	Game.alarm.connect(_on_alarm)

func _on_alarm(pos: Vector3) -> void:
	if not seat.dead and pos.distance_to(global_position) < 140.0:
		alerted = true

func get_prompt(_p: Player) -> String:
	return ""

func on_destroyed() -> void:
	super.on_destroyed()
	remove_from_group("enemy_boats")
	Game.kills += 1
	Game.unlock("jeep_kill")
	Game.earn(150, "джип")
	if Game.hud:
		Game.hud.message("Патрульний джип знищено!", 3.0)

func _physics_process(delta: float) -> void:
	if not seat.dead and not route.is_empty():
		_ai(delta)
	super._physics_process(delta)

func _ai(delta: float) -> void:
	var p := Game.player as Player
	var engage := false
	if p != null and not p.dead:
		var tgt := _target_point(p)
		var d := global_position.distance_to(tgt)
		_look_t -= delta
		if _look_t <= 0.0:
			_look_t = 0.25
			_can_see = d < 95.0 and _los(tgt)
		if _can_see:
			_seen_t += delta
			if _seen_t > 0.8:
				alerted = true
		else:
			_seen_t = maxf(0.0, _seen_t - delta)
		if alerted and _can_see and d < 85.0:
			engage = true
			aim_gun_at(tgt, delta)
			_shoot(delta, p, tgt, d)
		if d > 250.0:
			alerted = false
	var pos := global_position
	var target := route[_i]
	if Vector2(target.x - pos.x, target.z - pos.z).length() < 9.0:
		_i = (_i + 1) % route.size()
		target = route[_i]
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
	var ang := fwd.signed_angle_to(to.normalized(), Vector3.UP)
	var speed := linear_velocity.length()
	var max_v := 11.0 if absf(ang) < 0.35 else 6.5
	var thr := 0.0 if engage else (0.6 if absf(ang) < 0.5 else 0.4)
	if speed > max_v:
		thr = -0.3 if speed > max_v + 3.0 else 0.0
	# unstick: reverse for a moment if we are not moving while trying to
	if _reverse_t > 0.0:
		_reverse_t -= delta
		ai_input = Vector2(clampf(ang * 1.5, -1.0, 1.0), -0.6)
		return
	if thr > 0.0 and speed < 0.8:
		_stuck_t += delta
		if _stuck_t > 2.5:
			_stuck_t = 0.0
			_reverse_t = 1.6
	else:
		_stuck_t = 0.0
	ai_input = Vector2(clampf(-ang * 1.8, -1.0, 1.0), thr)

func _target_point(p: Player) -> Vector3:
	if p.in_vehicle:
		return (p.in_vehicle as Node3D).global_position + Vector3(0, 0.8, 0)
	return p.global_position + Vector3(0, 0.5 if p.crouching else 1.1, 0)

func _los(tgt: Vector3) -> bool:
	var from := _muzzle.global_position
	var q := PhysicsRayQueryParameters3D.create(from, tgt, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _shoot(delta: float, p: Player, tgt: Vector3, dist: float) -> void:
	_fire_cd -= delta
	if _fire_cd > 0.0:
		return
	if _burst <= 0:
		_burst = 6
	_burst -= 1
	_fire_cd = 0.11 if _burst > 0 else randf_range(1.4, 2.4)
	var from := _muzzle.global_position
	var dir := (tgt - from).normalized()
	var s := tan(deg_to_rad(1.0 * (1.0 + dist / 60.0))) * sqrt(randf())
	var a := randf() * TAU
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	dir = (dir + (side * cos(a) + up * sin(a)) * s).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 200.0, 1 | 2 | 8, [get_rid()])
	var res := get_world_3d().direct_space_state.intersect_ray(q)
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
		else:
			Fx.impact(end, res["normal"], "dirt")
	Fx.tracer(from, end)
	Sfx.play("shot_rifle", global_position, -3.0)
