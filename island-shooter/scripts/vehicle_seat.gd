class_name VehicleSeat
extends Node
## Shared driver logic for boats and jeeps: enter/exit, chase camera, health.

var veh: RigidBody3D
var driver: Player = null
var cam: Camera3D
var label: String = "транспорт"
var hp: float = 250.0
var max_hp: float = 250.0
var cam_dist: float = 8.0
var cam_height: float = 2.2
var exit_local := Vector3(-2.3, 0.4, 0.0)
var dead: bool = false
var gun: bool = false

var _yaw: float = 0.0
var _pitch: float = 0.3
var _idle: float = 0.0

func setup(v: RigidBody3D, p_label: String, p_hp: float, p_dist: float, p_gun: bool = false) -> void:
	veh = v
	label = p_label
	hp = p_hp
	max_hp = p_hp
	cam_dist = p_dist
	gun = p_gun
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.far = Game.view_far()
	cam.top_level = true
	veh.add_child(cam)
	veh.add_to_group("interactable")
	veh.add_to_group("vehicles")
	veh.add_to_group("damageable")

func speed_kmh() -> float:
	return veh.linear_velocity.length() * 3.6

func get_prompt(_p: Player) -> String:
	if dead or driver != null:
		return ""
	return "Сісти: " + label

func enter(p: Player) -> void:
	driver = p
	p.in_vehicle = veh
	p.col_shape.disabled = true
	p.crouching = false
	p.cam.current = false
	cam.current = true
	_yaw = _heading()
	_pitch = 0.28
	_idle = 0.0
	Ctl.reset()
	if Game.hud:
		Game.hud.message("Керування: стік — рух, свайп — камера" + (", ВОГОНЬ — кулемет" if gun else ""), 4.0)
	Sfx.play("door")

func exit() -> void:
	if driver == null:
		return
	var p := driver
	driver = null
	var w := Game.world as IslandWorld
	var pos: Vector3 = veh.global_transform * exit_local
	var gh := w.get_height(pos.x, pos.z)
	pos.y = maxf(gh, w.water_level_at(pos.x, pos.z) - 0.8) + 0.8
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.rotation.y = _heading()
	p.col_shape.disabled = false
	p.in_vehicle = null
	p.cam.current = true
	cam.current = false
	p.noise_level = 0.0
	Ctl.reset()
	if Game.hud:
		Game.hud.prompt = ""
		Game.hud.touch.interact_visible = false
	Sfx.play("door")

func _heading() -> float:
	var f := -veh.global_transform.basis.z
	return atan2(-f.x, -f.z)

func take_hit(dmg: float, _pos: Vector3, _dir: Vector3, _head: bool, src: String) -> int:
	if dead:
		return 0
	hp -= dmg
	if driver and src != "explosion":
		driver.take_damage(dmg * 0.2, veh.global_position)
	if hp <= 0.0:
		blow_up()
		return 2
	return 1

func blow_up() -> void:
	if dead:
		return
	dead = true
	var d := driver
	var pos := veh.global_position
	exit()
	veh.remove_from_group("interactable")
	veh.remove_from_group("damageable")
	veh.remove_from_group("vehicles")
	Game.explosion_damage(pos + Vector3(0, 0.8, 0), 9.0, 150.0, "vehicle")
	veh.apply_central_impulse(Vector3(0, 4.0, 0) * veh.mass)
	if veh.has_method("on_destroyed"):
		veh.on_destroyed()
	if d and Game.hud:
		Game.hud.message("Транспорт знищено!", 3.0)
	veh.get_tree().create_timer(25.0).timeout.connect(func(): if is_instance_valid(veh): veh.queue_free())

func aim_point() -> Vector3:
	var from := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from + fwd * 4.0, from + fwd * 300.0, 1 | 4 | 8, [veh.get_rid()])
	var res := veh.get_world_3d().direct_space_state.intersect_ray(q)
	return res["position"] if not res.is_empty() else from + fwd * 300.0

func _process(delta: float) -> void:
	if driver == null:
		return
	if Ctl.take("interact"):
		exit()
		return
	if Game.hud:
		Game.hud.prompt = "Вийти"
		Game.hud.touch.interact_visible = true
		Game.hud.touch.interact_label = "ВИЙТИ"
	driver.global_position = veh.global_position + Vector3(0, 0.5, 0)
	driver.noise_level = 30.0 if veh.linear_velocity.length() > 2.0 else 6.0
	var l := Ctl.consume_look()
	if l.length() > 0.5:
		_idle = 0.0
	else:
		_idle += delta
	_yaw -= l.x * 0.004 * Game.sensitivity
	_pitch = clampf(_pitch + l.y * 0.003 * Game.sensitivity, -0.1, 1.1)
	if _idle > 1.4 and veh.linear_velocity.length() > 2.5:
		_yaw = lerp_angle(_yaw, _heading(), 1.0 - exp(-1.6 * delta))
	var target := veh.global_position + Vector3(0, cam_height * 0.6, 0)
	var off := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * cam_dist
	var want := target + off + Vector3(0, cam_height * 0.4, 0)
	var q := PhysicsRayQueryParameters3D.create(target, want, 1, [veh.get_rid()])
	var res := veh.get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		want = res["position"] + (target - want).normalized() * 0.4
	var w := Game.world as IslandWorld
	want.y = maxf(want.y, w.water_level_at(want.x, want.z) + 0.5)
	cam.global_position = cam.global_position.lerp(want, 1.0 - exp(-12.0 * delta))
	cam.look_at(target + Vector3(0, 0.4, 0), Vector3.UP)

## Hitscan shot from a mounted machine gun (jeep, boat), fired by the player.
static func mg_fire(veh: RigidBody3D, from: Vector3, aim: Vector3, dmg: float, src: String) -> void:
	var dir := (aim - from).normalized()
	var ang := randf() * TAU
	var s := tan(deg_to_rad(1.4)) * sqrt(randf())
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	dir = (dir + (side * cos(ang) + up * sin(ang)) * s).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 260.0, 1 | 4 | 8, [veh.get_rid()])
	var res := veh.get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * 260.0
	if not res.is_empty():
		end = res["position"]
		var col: Object = res["collider"]
		if col != null and col.has_method("take_hit"):
			var hd: bool = col.has_method("is_head_hit") and col.is_head_hit(end)
			var r: Variant = col.take_hit(dmg * (2.0 if hd else 1.0), end, dir, hd, src)
			Fx.impact(end, res["normal"], "blood" if col.is_in_group("enemies") else "metal")
			if Game.hud:
				Game.hud.hit_marker(r is int and int(r) == 2)
		else:
			Fx.impact(end, res["normal"], "dirt")
	if from.y > 0.0 and end.y < 0.0:
		end = from.lerp(end, from.y / (from.y - end.y))
		Fx.splash(end)
	Fx.tracer(from, end)
	Game.noise.emit(veh.global_position, 90.0, "shot")
	Sfx.play("shot_rifle", veh.global_position)
