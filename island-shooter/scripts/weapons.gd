class_name WeaponSystem
extends Node
## Inventory (4 weapon slots + grenades), firing, recoil, reloading, viewmodel.

const HIT_MASK := 1 | 4 | 8      # world, enemies, vehicles

var player: Player
var cam: Camera3D
var slots: Array[String] = ["knife", "pistol", "", ""]
var ammo: Dictionary = {"pistol": {"mag": 12, "reserve": 36}}
var grenades: int = 3
var mods: Dictionary = {}
var _suppressor_nodes: Dictionary = {}
var cur: int = 1

var cooldown: float = 0.0
var reload_left: float = 0.0
var reload_total: float = 1.0
var aiming: bool = false
var bloom: float = 0.0
var recoil_acc: float = 0.0

var _view: Node3D
var _models: Dictionary = {}
var _muzzle: Node3D
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _flash_t: float = 0.0
var _kick: float = 0.0
var _swap_anim: float = 0.0
var _ads_t: float = 0.0
var _bob_t: float = 0.0
var _fire_was_down: bool = false
var _grenade_cd: float = 0.0

func setup(p: Player) -> void:
	player = p
	cam = p.cam
	_view = Node3D.new()
	_view.name = "ViewModel"
	cam.add_child(_view)
	_flash = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.22, 0.22)
	_flash.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(1.0, 0.85, 0.4, 0.95)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.7, 0.2)
	fm.emission_energy_multiplier = 3.0
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_flash.material_override = fm
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.omni_range = 9.0
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	_show_model()

func current_id() -> String:
	return slots[cur]

func current_def() -> Dictionary:
	var id := current_id()
	return WeaponDefs.with_mods(id, mods) if id != "" else {}

func info() -> Dictionary:
	var id := current_id()
	var d := current_def()
	var a: Dictionary = ammo.get(id, {"mag": 0, "reserve": 0})
	return {"id": id, "name": d.get("name", ""), "mag": a["mag"], "reserve": a["reserve"],
		"melee": d.get("kind", "") == "melee", "reloading": reload_left > 0.0, "grenades": grenades,
		"slots": slots, "cur": cur}

func is_scoped() -> bool:
	var d := current_def()
	return aiming and d.get("scope", false) and _ads_t > 0.85

func spread_degrees() -> float:
	var d := current_def()
	if d.is_empty() or d["kind"] == "melee":
		return 0.0
	var s: float = d["spread_ads"] if aiming else d["spread"]
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	s *= 1.0 + speed * 0.12 + (0.0 if player.is_on_floor() else 1.5) + bloom
	if player.crouching:
		s *= 0.65
	return s

# ------------------------------------------------------------------ inventory
func give_weapon(id: String, amount: int) -> String:
	var d: Dictionary = WeaponDefs.DEFS[id]
	if id in slots:
		var a: Dictionary = ammo[id]
		var before: int = a["reserve"]
		a["reserve"] = mini(a["reserve"] + amount, d.get("max_reserve", 99))
		return "+%d патронів (%s)" % [a["reserve"] - before, d["name"]]
	var idx := -1
	for i in range(2, 4):
		if slots[i] == "":
			idx = i
			break
	if idx == -1:
		idx = cur if cur >= 2 else 3
		ammo.erase(slots[idx])
	slots[idx] = id
	ammo[id] = {"mag": d["mag"], "reserve": amount}
	_select(idx)
	return "Підібрано: %s" % d["name"]

func add_ammo_for_current(amount: int) -> String:
	var best := ""
	for id in slots:
		if id != "" and id != "knife" and ammo.has(id):
			if id == current_id() or best == "":
				best = id
	if best == "":
		return ""
	var d: Dictionary = WeaponDefs.DEFS[best]
	var a: Dictionary = ammo[best]
	if a["reserve"] >= d["max_reserve"]:
		return ""
	a["reserve"] = mini(a["reserve"] + int(amount * float(d["pickup_ammo"]) / 30.0), d["max_reserve"])
	return "+ патрони (%s)" % d["name"]

func add_grenades(n: int) -> bool:
	if grenades >= 6:
		return false
	grenades = mini(grenades + n, 6)
	return true

func to_dict() -> Dictionary:
	return {"slots": slots, "ammo": ammo, "grenades": grenades, "cur": cur, "mods": mods.keys()}

func from_dict(d: Dictionary) -> void:
	slots.clear()
	for s in d["slots"]:
		slots.append(str(s))
	ammo = {}
	for k in d["ammo"]:
		ammo[k] = {"mag": int(d["ammo"][k]["mag"]), "reserve": int(d["ammo"][k]["reserve"])}
	grenades = int(d["grenades"])
	mods = {}
	for k in d.get("mods", []):
		mods[str(k)] = true
	_select(int(d["cur"]))

func add_mod(mod: String) -> String:
	if mods.has(mod):
		return ""
	mods[mod] = true
	_show_model()
	var m: Dictionary = WeaponDefs.MODS[mod]
	return "Модуль: %s (%s)" % [m["name"], ", ".join(PackedStringArray(m["for"]).duplicate()).replace("pistol", "пістолет").replace("rifle", "автомат")]

func _select(idx: int) -> void:
	if idx < 0 or idx > 3 or slots[idx] == "":
		return
	cur = idx
	reload_left = 0.0
	aiming = false
	_swap_anim = 1.0
	_show_model()
	Sfx.play("swap")

func _show_model() -> void:
	for m in _models.values():
		m.visible = false
	var id := current_id()
	if id == "":
		return
	if not _models.has(id):
		var m := WeaponDefs.build_model(id)
		_view.add_child(m)
		_models[id] = m
	var model: Node3D = _models[id]
	model.visible = true
	_muzzle = model.get_node_or_null("Muzzle")
	if _muzzle and mods.has("suppressor") and id in ["pistol", "rifle"] and not _suppressor_nodes.has(id):
		var sup := WeaponDefs._vc(model, _muzzle.position + Vector3(0, 0, -0.09), 0.028, 0.18, Color(0.08, 0.08, 0.09))
		_suppressor_nodes[id] = sup
		_muzzle.position.z -= 0.18
	if _muzzle:
		for n in [_flash, _flash_light]:
			if n.get_parent():
				n.get_parent().remove_child(n)
			_muzzle.add_child(n)

func _cycle(dir: int) -> void:
	for step in range(1, 5):
		var i := posmod(cur + dir * step, 4)
		if slots[i] != "":
			_select(i)
			return

# ------------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if player == null:
		return
	var active := not player.dead and player.in_vehicle == null
	_view.visible = active and not is_scoped()
	if not active:
		cam.fov = lerpf(cam.fov, 75.0, 1.0 - exp(-10.0 * delta))
		return
	cooldown = maxf(0.0, cooldown - delta)
	_grenade_cd = maxf(0.0, _grenade_cd - delta)
	bloom = maxf(0.0, bloom - delta * 2.5)
	_swap_anim = maxf(0.0, _swap_anim - delta * 3.5)
	_flash_t -= delta
	_flash.visible = _flash_t > 0.0
	_flash_light.light_energy = 3.0 if _flash_t > 0.0 else 0.0
	_handle_input()
	_reload_tick(delta)
	_animate(delta)
	# recoil recovery: camera drifts back down after the kick
	var rec := recoil_acc * minf(1.0, 7.0 * delta)
	recoil_acc -= rec
	player.pitch = clampf(player.pitch - rec * 0.7, deg_to_rad(-85.0), deg_to_rad(85.0))
	player.head.rotation.x = player.pitch
	# field of view
	var d := current_def()
	var target_fov := 75.0
	if aiming and not d.is_empty() and d["kind"] != "melee":
		target_fov = d["ads_fov"]
	elif Ctl.held["sprint"] and Ctl.move.y > 0.3 and player.is_on_floor():
		target_fov = 82.0
	cam.fov = lerpf(cam.fov, target_fov, 1.0 - exp(-12.0 * delta))
	if Game.hud:
		Game.hud.touch.aim_on = aiming

func _handle_input() -> void:
	if Ctl.take("aim"):
		var d := current_def()
		if not d.is_empty() and d["kind"] != "melee":
			aiming = not aiming
	if player.swimming or (Ctl.held["sprint"] and Ctl.move.y > 0.3 and not player.crouching):
		aiming = false
	if Ctl.take("swap"):
		_cycle(1)
	if Ctl.slot_request >= 0:
		_select(Ctl.slot_request)
		Ctl.slot_request = -1
	if Ctl.take("reload"):
		start_reload()
	if Ctl.take("grenade"):
		throw_grenade()
	var down: bool = Ctl.held["fire"]
	var d := current_def()
	if down and not d.is_empty() and reload_left <= 0.0 and _swap_anim < 0.5:
		if d["kind"] == "melee":
			if cooldown <= 0.0 and not _fire_was_down:
				_knife()
		elif cooldown <= 0.0 and (d.get("auto", false) or not _fire_was_down):
			_shoot()
	_fire_was_down = down

func start_reload() -> void:
	var id := current_id()
	var d := current_def()
	if d.is_empty() or d["kind"] == "melee" or reload_left > 0.0:
		return
	var a: Dictionary = ammo[id]
	if a["mag"] >= d["mag"] or a["reserve"] <= 0:
		return
	reload_left = d["reload"] * Shop.reload_mult()
	reload_total = reload_left
	aiming = false
	Sfx.play("reload")

func _reload_tick(delta: float) -> void:
	if reload_left <= 0.0:
		return
	reload_left -= delta
	if reload_left <= 0.0:
		reload_left = 0.0
		var id := current_id()
		var d := current_def()
		var a: Dictionary = ammo[id]
		var take: int = mini(d["mag"] - a["mag"], a["reserve"])
		a["mag"] += take
		a["reserve"] -= take

func _shoot() -> void:
	var id := current_id()
	var d := current_def()
	var a: Dictionary = ammo[id]
	if a["mag"] <= 0:
		if a["reserve"] > 0:
			start_reload()
		else:
			Sfx.play("empty")
			cooldown = 0.3
		return
	a["mag"] -= 1
	cooldown = d["rate"]
	if d["kind"] == "launcher":
		_launch(d)
		return
	var from := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var deg := spread_degrees()
	var muzzle_pos := _muzzle.global_position if _muzzle else from
	var any_hit := false
	var kill := false
	Game.shots += 1
	for i in int(d["pellets"]):
		var dir := _spread_dir(fwd, deg)
		var r := _trace(from, dir, d["range"], muzzle_pos, d["dmg"], id)
		if r >= 1:
			any_hit = true
		if r == 2:
			kill = true
	if any_hit:
		Game.hits += 1
	if any_hit and Game.hud:
		Game.hud.hit_marker(kill)
	# feedback
	_flash_t = 0.0 if d.get("suppressed", false) else 0.045
	_eject_casing()
	_kick = 1.0 + d["kick"] * 0.25
	var k := deg_to_rad(d["kick"]) * (0.5 if aiming else 1.0)
	player.pitch += k
	recoil_acc += k
	player.rotate_y(randf_range(-0.3, 0.3) * k)
	player.shake(0.012 * d["kick"])
	bloom = minf(bloom + 0.12 * d["kick"] * 0.35, 1.8)
	Game.noise.emit(player.global_position, d["noise"], "shot")
	Sfx.play("shot_suppressed" if d.get("suppressed", false) else "shot_" + id)
	if a["mag"] == 0 and a["reserve"] > 0:
		start_reload()

func _spread_dir(fwd: Vector3, deg: float) -> Vector3:
	if deg <= 0.001:
		return fwd
	var ang := randf() * TAU
	var rad := tan(deg_to_rad(deg)) * sqrt(randf())
	var b := cam.global_transform.basis
	return (fwd + b.x * cos(ang) * rad + b.y * sin(ang) * rad).normalized()

## Returns 0 = miss, 1 = hit, 2 = kill.
func _trace(from: Vector3, dir: Vector3, rng: float, muzzle_pos: Vector3, dmg: float, wid: String) -> int:
	var to := from + dir * rng
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, HIT_MASK, [player.get_rid()])
	var res := space.intersect_ray(q)
	var end := to
	var result := 0
	if not res.is_empty():
		end = res["position"]
	# bullets splash into the sea
	if from.y > 0.0 and end.y < 0.0:
		var t := from.y / (from.y - end.y)
		end = from.lerp(end, t)
		Fx.splash(end)
		res = {}
	if not res.is_empty():
		var col: Object = res["collider"]
		var n: Vector3 = res["normal"]
		if col != null and col.has_method("take_hit"):
			var head_hit: bool = false
			if col.has_method("is_head_hit"):
				head_hit = col.is_head_hit(end)
			var mult := 2.6 if head_hit else 1.0
			if head_hit and col.has_method("head_multiplier"):
				mult = col.head_multiplier()
			if head_hit:
				Game.heads += 1
			var r: Variant = col.take_hit(dmg * mult, end, dir, head_hit, wid)
			result = int(r) if r is int else 1
			Fx.impact(end, n, "blood" if col.is_in_group("enemies") else "metal")
		else:
			Fx.impact(end, n, "dirt")
			Fx.bullet_hole(end, n)
	Fx.tracer(muzzle_pos, end)
	return result

func _knife() -> void:
	var d := current_def()
	cooldown = d["rate"]
	_kick = 2.0
	var from := cam.global_position
	var dir := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * d["range"], HIT_MASK, [player.get_rid()])
	var res := player.get_world_3d().direct_space_state.intersect_ray(q)
	Sfx.play("knife")
	if not res.is_empty() and res["collider"] != null and res["collider"].has_method("take_hit"):
		var r: Variant = res["collider"].take_hit(d["dmg"], res["position"], dir, false, "knife")
		Fx.impact(res["position"], res["normal"], "blood")
		if Game.hud:
			Game.hud.hit_marker(r is int and int(r) == 2)
	Game.noise.emit(player.global_position, 3.0, "knife")

func throw_grenade() -> void:
	if grenades <= 0 or _grenade_cd > 0.0 or player.swimming:
		return
	grenades -= 1
	_grenade_cd = 1.0
	var g := Grenade.new()
	Game.main.add_child(g)
	var fwd := -cam.global_transform.basis.z
	g.global_position = cam.global_position + fwd * 0.6 + Vector3(0, -0.1, 0)
	g.linear_velocity = fwd * 15.0 + Vector3(0, 3.5, 0) + player.velocity * 0.5
	g.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), 0)
	_kick = 1.6
	Sfx.play("throw")

# ------------------------------------------------------------------ viewmodel
var _sway := Vector2.ZERO
var _last_yaw: float = 0.0
var _last_pitch: float = 0.0
var _land: float = 0.0
var _was_floor: bool = true
var _fall_speed: float = 0.0

func _animate_parts(delta: float) -> void:
	var id := current_id()
	if not _models.has(id):
		return
	var model: Node3D = _models[id]
	var mag := model.get_node_or_null("Mag") as Node3D
	if mag:
		if not mag.has_meta("base"):
			mag.set_meta("base", mag.position)
		var base: Vector3 = mag.get_meta("base")
		var off := 0.0
		if reload_left > 0.0:
			var d := current_def()
			var prog := 1.0 - reload_left / maxf(reload_total, 0.01)
			if prog < 0.5:
				off = smoothstep(0.08, 0.38, prog)
			else:
				off = 1.0 - smoothstep(0.55, 0.85, prog)
		mag.position = base + Vector3(0, -0.28, 0.04) * off
		mag.visible = off < 0.95
	var pump := model.get_node_or_null("Pump") as Node3D
	if pump:
		if not pump.has_meta("base"):
			pump.set_meta("base", pump.position)
		var pb: Vector3 = pump.get_meta("base")
		var t := clampf((0.85 - cooldown) / 0.5, 0.0, 1.0) if cooldown > 0.0 else 1.0
		pump.position = pb + Vector3(0, 0, 0.11) * sin(t * PI) * (1.0 if cooldown > 0.0 else 0.0)

func _animate(delta: float) -> void:
	_kick = maxf(0.0, _kick - delta * 11.0)
	_animate_parts(delta)
	# weapon inertia: lags behind camera turns
	var dyaw := wrapf(player.rotation.y - _last_yaw, -PI, PI)
	var dpitch := player.pitch - _last_pitch
	_last_yaw = player.rotation.y
	_last_pitch = player.pitch
	var target_sway := Vector2(clampf(dyaw * 6.0, -0.6, 0.6), clampf(dpitch * 6.0, -0.6, 0.6)) * (0.3 if aiming else 1.0)
	_sway = _sway.lerp(target_sway, 1.0 - exp(-10.0 * delta))
	# landing dip
	var on_floor := player.is_on_floor()
	if not on_floor:
		_fall_speed = minf(_fall_speed, player.velocity.y)
	elif not _was_floor and _fall_speed < -4.0:
		_land = clampf(-_fall_speed / 12.0, 0.3, 1.0)
		_fall_speed = 0.0
	if on_floor:
		_fall_speed = 0.0
	_was_floor = on_floor
	_land = maxf(0.0, _land - delta * 4.0)
	_ads_t = move_toward(_ads_t, 1.0 if aiming else 0.0, delta * 8.0)
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	_bob_t += delta * (6.0 + speed)
	var bob := Vector3.ZERO
	if player.is_on_floor() and speed > 0.5:
		bob = Vector3(sin(_bob_t) * 0.008, absf(cos(_bob_t)) * 0.01, 0.0) * (1.0 - _ads_t * 0.8)
	var hip := Vector3(0.20, -0.22, -0.40)
	var ads := Vector3(0.0, -0.095, -0.30)
	var pos := hip.lerp(ads, _ads_t) + bob
	pos.z += _kick * 0.045
	pos.y -= _swap_anim * 0.35
	var rot := Vector3(_kick * 0.06, 0, 0)
	if reload_left > 0.0:
		var d := current_def()
		var prog := 1.0 - reload_left / maxf(reload_total, 0.01)
		var s := smoothstep(0.0, 0.15, prog) * (1.0 - smoothstep(0.85, 1.0, prog))
		pos.y -= 0.03 * s
		pos.x -= 0.07 * s
		pos.z += 0.04 * s
		rot.x += 0.18 * s
		rot.z += 0.55 * s
		rot.y += 0.25 * s
	if Ctl.held["sprint"] and Ctl.move.y > 0.3 and not aiming:
		rot.y += 0.35
		pos.y -= 0.05
	if current_id() == "knife" and cooldown > 0.0:
		var sw := sin(clampf(cooldown / 0.55, 0.0, 1.0) * PI)
		rot.z += sw * 0.9
		rot.y -= sw * 0.4
		pos.x -= sw * 0.1
	pos.x += _sway.x * 0.05
	pos.y += _sway.y * 0.04 - _land * 0.07
	rot.y += _sway.x * 0.25
	rot.x += _sway.y * 0.2 + _land * 0.12
	_view.position = pos
	_view.rotation = rot

func _eject_casing() -> void:
	if current_id() == "knife" or _muzzle == null:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.012, 0.012, 0.035)
	mi.mesh = bm
	mi.material_override = MeshLib.mat(Color(0.85, 0.65, 0.25), 0.3)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Game.main.add_child(mi)
	var b := cam.global_transform.basis
	var at := _view.global_transform * Vector3(0.05, 0.05, -0.15)
	var vel := b.x * randf_range(1.6, 2.4) + b.y * randf_range(1.2, 2.0) + player.velocity
	var spin := Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	mi.global_position = at
	var tw := mi.create_tween()
	tw.tween_method(func(t: float):
		mi.global_position = at + vel * t + Vector3(0, -6.0, 0) * t * t
		mi.rotation = spin * t, 0.0, 0.6, 0.6)
	tw.tween_callback(mi.queue_free)

func _launch(d: Dictionary) -> void:
	var r := Rocket.new()
	r.exclude = [player.get_rid()]
	Game.main.add_child(r)
	var fwd := _spread_dir(-cam.global_transform.basis.z, spread_degrees())
	r.global_position = (_muzzle.global_position if _muzzle else cam.global_position) + fwd * 0.3
	r.velocity = fwd * 70.0
	_flash_t = 0.08
	_kick = 2.5
	var k := deg_to_rad(d["kick"])
	player.pitch += k
	recoil_acc += k
	player.shake(0.12)
	Game.noise.emit(player.global_position, d["noise"], "shot")
	Sfx.play("rocket")
	var a: Dictionary = ammo[current_id()]
	if a["mag"] == 0 and a["reserve"] > 0:
		start_reload()
