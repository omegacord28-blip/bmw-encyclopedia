class_name Enemy
extends CharacterBody3D
## Mercenary soldier ("Чорний Мангуст"): patrols, sees and hears the player, raises the
## alarm, uses cover, flanks. Primitive body, animated procedurally.

enum S { PATROL, SUSPICIOUS, COMBAT, SEARCH, DEAD }
enum T { ADVANCE, HIDE, PEEK, FLANK }

var uid: String = ""
var weapon_id: String = "rifle"
var role: String = "soldier"          # soldier | sniper | guard (stands still)
var zone: String = ""
var patrol: Array[Vector3] = []
var accuracy: float = 0.5
var max_health: float = 60.0
var health: float = 60.0

var state: int = S.PATROL
var tactic: int = T.ADVANCE
var alert_state: int = 0              # 0 calm, 1 suspicious, 2 alerted (HUD / minimap)
var dead: bool = false
var awareness: float = 0.0
var last_known := Vector3.ZERO
var active: bool = true
var can_see: bool = false

var _w: IslandWorld
var _patrol_i: int = 0
var _wait: float = 0.0
var _perc_t: float = 0.0
var _see_t: float = 99.0
var _fire_cd: float = 0.5
var _burst_left: int = 0
var _tactic_t: float = 0.0
var _combat_t: float = 0.0
var _search_t: float = 0.0
var _susp_t: float = 0.0
var _cover := Vector3.ZERO
var _has_cover: bool = false
var _flank := Vector3.ZERO
var _strafe_dir: float = 1.0
var _strafe_t: float = 0.0
var _hide_t: float = 0.0
var _peek_t: float = 0.0
var _crouch: bool = false
var _aim_t: float = 0.0
var _avoid_dir := Vector3.ZERO
var _avoid_t: float = 0.0
var _stuck_t: float = 0.0
var _stuck_pos := Vector3.ZERO
var _frame: int = 0
var _anim: float = 0.0
var _aim_blend: float = 0.0
var _speed_now: float = 0.0
var _look_yaw: float = 0.0
var _look_t: float = 0.0
var _flanker: bool = false

var _body: Node3D
var _legs: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _gun: Node3D
var _muzzle: Node3D
var _icon: Label3D
var _laser: MeshInstance3D
var _ext_model: Node3D

static func spawn(parent: Node, p_uid: String, pos: Vector3, p_weapon: String, p_role: String = "soldier", p_patrol: Array[Vector3] = [], yaw: float = 0.0, p_zone: String = "") -> Enemy:
	if Game.killed.has(p_uid):
		return null
	var e := Enemy.new()
	e.uid = p_uid
	e.weapon_id = p_weapon
	e.role = p_role
	e.patrol = p_patrol
	e.zone = p_zone
	parent.add_child(e)
	e.global_position = pos
	e.rotation.y = yaw
	e._look_yaw = yaw
	return e

func _ready() -> void:
	_w = Game.world as IslandWorld
	collision_layer = 4
	collision_mask = 1 | 8
	floor_snap_length = 0.7
	floor_max_angle = deg_to_rad(55.0)
	add_to_group("enemies")
	add_to_group("damageable")
	match role:
		"sniper":
			max_health = 55.0
			accuracy = 0.75
		"guard":
			accuracy = 0.5
		"heavy":
			max_health = 190.0
			accuracy = 0.45
		"officer":
			max_health = 70.0
			accuracy = 0.65
			add_to_group("officers")
		"gunner":
			max_health = 90.0
			accuracy = 0.4
		_:
			accuracy = randf_range(0.35, 0.6)
	if weapon_id == "shotgun" and role != "heavy":
		max_health = 75.0
	max_health *= Game.enemy_health_mult()
	health = max_health
	_perc_t = randf() * 0.3
	_build_visual()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	Game.noise.connect(_on_noise)
	Game.alarm.connect(_on_alarm)
	_stuck_pos = global_position

# ------------------------------------------------------------------ visuals
func _build_visual() -> void:
	_body = Node3D.new()
	add_child(_body)
	_ext_model = Assets.try_scene("merc")
	var cloth := Color(0.17, 0.19, 0.19)
	var vest := Color(0.26, 0.30, 0.20)
	var skin := Color(0.78, 0.58, 0.44)
	if role == "sniper":
		cloth = Color(0.22, 0.30, 0.18)
		vest = Color(0.18, 0.24, 0.14)
	if weapon_id == "shotgun":
		vest = Color(0.35, 0.18, 0.12)
	if role == "heavy":
		cloth = Color(0.12, 0.12, 0.13)
		vest = Color(0.22, 0.22, 0.24)
	if role == "officer":
		cloth = Color(0.30, 0.32, 0.26)
		vest = Color(0.36, 0.38, 0.30)
	if _ext_model != null:
		_body.add_child(_ext_model)
	else:
		var heavy := role == "heavy"
		var boot := Color(0.12, 0.1, 0.08)
		for sx in [-1.0, 1.0]:
			var leg := Node3D.new()
			leg.position = Vector3(sx * 0.12, 0.88, 0)
			_part(leg, _caps(0.085, 0.5), Vector3(0, -0.22, 0), cloth)
			MeshLib.bake(leg)
			var knee := Node3D.new()
			knee.position = Vector3(0, -0.44, 0)
			_part(knee, _caps(0.075, 0.46), Vector3(0, -0.2, 0), cloth)
			_part(knee, _box(Vector3(0.14, 0.1, 0.26)), Vector3(0, -0.41, -0.04), boot)
			MeshLib.bake(knee)
			leg.add_child(knee)
			_body.add_child(leg)
			_legs.append(leg)
			_knees.append(knee)
		var torso := Node3D.new()
		_body.add_child(torso)
		var tw := 1.25 if heavy else 1.0
		_part(torso, _caps(0.22 * tw, 0.72), Vector3(0, 1.17, 0), cloth, Vector3.ZERO, Vector3(1.0, 1.0, 0.72))
		_part(torso, _box(Vector3(0.46, 0.42, 0.32) * Vector3(tw, 1.0, tw)), Vector3(0, 1.2, 0), vest)
		for px in [-0.12, 0.0, 0.12]:
			_part(torso, _box(Vector3(0.09, 0.11, 0.06)), Vector3(px * tw, 1.08, -0.17 * tw), vest.darkened(0.25))
		_part(torso, _box(Vector3(0.34, 0.4, 0.16)), Vector3(0, 1.22, 0.22 * tw), vest.darkened(0.15))
		_part(torso, _box(Vector3(0.44, 0.07, 0.3) * Vector3(tw, 1.0, tw)), Vector3(0, 0.9, 0), Color(0.12, 0.1, 0.08))
		_part(torso, _cyl(0.06, 0.1), Vector3(0, 1.5, 0), skin)
		_part(torso, _sph(0.125), Vector3(0, 1.64, 0), skin)
		if heavy:
			_part(torso, _sph(0.17), Vector3(0, 1.7, 0), Color(0.15, 0.15, 0.16), Vector3.ZERO, Vector3(1.0, 0.8, 1.0))
			_part(torso, _box(Vector3(0.24, 0.07, 0.05)), Vector3(0, 1.64, -0.13), Color(0.2, 0.5, 0.6))
		elif role == "officer":
			_part(torso, _cyl(0.14, 0.06), Vector3(0.02, 1.75, 0), Color(0.65, 0.08, 0.08), Vector3(0, 0, 0.2))
		elif role == "sniper":
			_part(torso, _sph(0.15), Vector3(0, 1.69, 0), Color(0.22, 0.3, 0.16), Vector3.ZERO, Vector3(1.1, 0.6, 1.1))
		else:
			_part(torso, _sph(0.145), Vector3(0, 1.69, 0), Color(0.18, 0.2, 0.15), Vector3.ZERO, Vector3(1.0, 0.72, 1.05))
		MeshLib.bake(torso)
		for sx in [-1.0, 1.0]:
			var arm := Node3D.new()
			arm.position = Vector3(sx * 0.3 * tw, 1.42, 0)
			_part(arm, _caps(0.07, 0.36), Vector3(0, -0.15, 0), cloth)
			_part(arm, _caps(0.06, 0.34), Vector3(0, -0.43, 0), cloth.darkened(0.1))
			_part(arm, _sph(0.06), Vector3(0, -0.62, 0), Color(0.2, 0.17, 0.14))
			if sx < 0:
				_part(arm, _cyl(0.075, 0.08), Vector3(0, -0.12, 0), Color(0.75, 0.1, 0.1))
			MeshLib.bake(arm)
			_body.add_child(arm)
			_arms.append(arm)
		_gun = WeaponDefs.build_model(weapon_id)
		MeshLib.bake(_gun)
		_gun.position = Vector3(0.2, 1.15, -0.2)
		_gun.scale = Vector3.ONE * 0.95
		_body.add_child(_gun)
		_muzzle = _gun.get_node_or_null("Muzzle")
	_icon = Label3D.new()
	_icon.position = Vector3(0, 2.15, 0)
	_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_icon.font_size = 64
	_icon.pixel_size = 0.008
	_icon.outline_size = 12
	_icon.no_depth_test = true
	_icon.visible = false
	add_child(_icon)

# ------------------------------------------------------------------ mesh helpers
func _part(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = MeshLib.mat(color, 0.85)
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)

static func _caps(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 2
	return m

static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m

static func _cyl(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	return m

static func _sph(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 5
	return m

# ------------------------------------------------------------------ helpers
func _eye() -> Vector3:
	return global_position + Vector3(0, 1.0 if _crouch else 1.6, 0)

func head_y() -> float:
	return 1.05 if _crouch else 1.5

func head_multiplier() -> float:
	return 1.3 if role == "heavy" else 2.6

func is_head_hit(p: Vector3) -> bool:
	return p.y - global_position.y > head_y()

func _player() -> Player:
	var p := Game.player as Player
	return p if p != null and is_instance_valid(p) and not p.dead else null

func _view_range() -> float:
	var r := 75.0 if role != "sniper" else 130.0
	return r * lerpf(0.5, 1.0, _w.day_factor) * lerpf(1.0, 0.75, _w.rain)

func _los(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

# ------------------------------------------------------------------ events
func _on_noise(pos: Vector3, radius: float, source: String) -> void:
	if dead or not active:
		return
	var d := pos.distance_to(global_position)
	if d > radius:
		return
	var p := _player()
	if state == S.COMBAT:
		if source == "shot" and p:
			last_known = p.global_position
		return
	var strength := 0.45 + 0.8 * (1.0 - d / radius)
	if source == "explosion":
		strength = 1.2
	awareness = minf(awareness + strength, 1.3)
	last_known = p.global_position if (p and source == "shot") else pos
	if state == S.PATROL and awareness >= 0.3:
		_enter_suspicious()

func _on_alarm(pos: Vector3) -> void:
	if dead or state == S.COMBAT:
		return
	if global_position.distance_to(pos) < 85.0:
		force_alert(pos)

func force_alert(pos: Vector3) -> void:
	if dead:
		return
	awareness = 1.5
	last_known = pos
	state = S.COMBAT
	tactic = T.ADVANCE
	_combat_t = 0.0
	_tactic_t = 0.4
	_crouch = false
	_flanker = randf() < 0.4 and role == "soldier"
	if role == "officer" and _gesture_t <= 0.0:
		_gesture_t = 1.4
		Sfx.play("shout", global_position, 2.0)
		say("Вперед! Оточуйте!")

func _enter_suspicious() -> void:
	state = S.SUSPICIOUS
	_susp_t = 0.0

static var _last_bark_ms: int = -100000
var _bubble: Label3D

func say(text: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_bark_ms < 1400 or dead:
		return
	var p := _player()
	if p == null or p.global_position.distance_to(global_position) > 60.0:
		return
	_last_bark_ms = now
	if _bubble == null:
		_bubble = Label3D.new()
		_bubble.position = Vector3(0, 2.5, 0)
		_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_bubble.font_size = 44
		_bubble.pixel_size = 0.006
		_bubble.outline_size = 10
		_bubble.no_depth_test = true
		_bubble.modulate = Color(1.0, 0.95, 0.8)
		add_child(_bubble)
	_bubble.text = text
	if OS.get_environment("ISLAND_AITEST") != "":
		print("BARK ", role, ": ", text)
	_bubble.visible = true
	get_tree().create_timer(1.6).timeout.connect(_bubble.hide)
	Sfx.play("bark%d" % (randi() % 3), global_position, 3.0)

func _become_alert() -> void:
	if state == S.COMBAT:
		return
	var p := _player()
	force_alert(p.global_position if p else last_known)
	say(["Он він!", "Тривога!", "Ворог тут!"][randi() % 3])
	Game.alarm.emit(last_known)

# ------------------------------------------------------------------ perception
func _perceive(dt: float) -> void:
	var p := _player()
	if p == null:
		can_see = false
		return
	var eye := _eye()
	var target: Vector3 = p.global_position + Vector3(0, 0.45 if p.crouching else 1.15, 0)
	if p.swimming:
		target.y = p.cam.global_position.y
	var to := target - eye
	var dist := to.length()
	var view := _view_range()
	can_see = false
	if dist < view and not p.underwater:
		var fwd := -global_transform.basis.z
		var ang := rad_to_deg(fwd.angle_to(_flat(to).normalized())) if _flat(to).length() > 0.1 else 0.0
		var fov := 62.0 if state == S.PATROL else 115.0
		if dist < 4.0 or ang < fov:
			can_see = _los(eye, target)
	if can_see:
		var vis := 1.0
		if p.crouching:
			vis *= 0.55
		if p.swimming:
			vis *= 0.4
		if p.noise_level > 15.0:
			vis *= 1.25
		vis *= lerpf(0.55, 1.0, _w.day_factor)
		if p.light and p.light.visible and _w.day_factor < 0.5:
			vis *= 1.8
		var gain := pow(1.0 - dist / view, 1.5) * vis * 1.1 * Game.enemy_sight_mult()
		if dist < 12.0:
			gain *= 2.0
		awareness = minf(awareness + gain * dt, 1.5)
		last_known = p.global_position
		_see_t = 0.0
	else:
		_see_t += dt
		if state != S.COMBAT:
			awareness = maxf(0.0, awareness - 0.12 * dt)
	# footsteps / swimming noise
	if p.noise_level > 0.0 and state != S.COMBAT:
		var hd := _flat(p.global_position - global_position).length()
		if hd < p.noise_level:
			awareness = minf(awareness + 0.5 * dt * (1.0 - hd / p.noise_level + 0.3), 1.3)
			last_known = p.global_position
	# corpses of comrades
	if state == S.PATROL or state == S.SUSPICIOUS:
		for b in get_tree().get_nodes_in_group("bodies"):
			if is_instance_valid(b) and not b.get("reported"):
				var bp: Vector3 = (b as Node3D).global_position
				if bp.distance_to(global_position) < 14.0 and _los(eye, bp + Vector3(0, 0.4, 0)):
					b.set("reported", true)
					awareness = maxf(awareness, 0.7)
					last_known = bp
					_enter_suspicious()
	match state:
		S.PATROL:
			if awareness >= 1.0:
				_become_alert()
			elif awareness >= 0.3:
				_enter_suspicious()
		S.SUSPICIOUS:
			if awareness >= 1.0:
				_become_alert()
		S.COMBAT:
			if _see_t > 6.0:
				state = S.SEARCH
				say(["Де він?", "Шукайте його!", "Він десь тут…"][randi() % 3])
				_search_t = 0.0
		S.SEARCH:
			if can_see:
				force_alert(p.global_position)
	alert_state = 2 if state == S.COMBAT else (1 if (state == S.SUSPICIOUS or state == S.SEARCH or awareness > 0.35) else 0)
	_update_icon()

func _update_icon() -> void:
	if dead:
		_icon.visible = false
		return
	if state == S.COMBAT:
		_icon.visible = true
		_icon.text = "!"
		_icon.modulate = Color(1, 0.15, 0.1)
	elif awareness > 0.12 or state == S.SUSPICIOUS or state == S.SEARCH:
		_icon.visible = true
		_icon.text = "?"
		var f := clampf(awareness, 0.0, 1.0)
		_icon.modulate = Color(1, 1, 1, 0.4 + 0.6 * f).lerp(Color(1, 0.8, 0.1, 1.0), f)
	else:
		_icon.visible = false

# ------------------------------------------------------------------ main loop
func _physics_process(delta: float) -> void:
	if dead or not active:
		return
	if _kneel_t > 0.0:
		_halt(delta)
		velocity.y -= 22.0 * delta
		move_and_slide()
		_kneel_t -= 0.0
		return
	_frame += 1
	_perc_t -= delta
	if _perc_t <= 0.0:
		_perc_t = 0.2
		_perceive(0.2)
	match state:
		S.PATROL: _do_patrol(delta)
		S.SUSPICIOUS: _do_suspicious(delta)
		S.COMBAT: _do_combat(delta)
		S.SEARCH: _do_search(delta)
	if not is_on_floor():
		velocity.y -= 22.0 * delta
	else:
		velocity.y = -1.0
	move_and_slide()
	_check_stuck(delta)

var _flinch: float = 0.0
var _flinch_dir: float = 1.0
var _kneel_t: float = 0.0
var _kneel_k: float = 0.0
var _gesture_t: float = 0.0

func _process(delta: float) -> void:
	if dead or not active or _body == null:
		return
	_speed_now = Vector2(velocity.x, velocity.z).length()
	_flinch = maxf(0.0, _flinch - delta * 5.0)
	_kneel_t = maxf(0.0, _kneel_t - delta)
	_gesture_t = maxf(0.0, _gesture_t - delta)
	_kneel_k = move_toward(_kneel_k, 1.0 if _kneel_t > 0.0 else 0.0, delta * 6.0)
	_anim += delta * (3.0 + _speed_now * 1.6)
	var sw := sin(_anim) * clampf(_speed_now / 3.0, 0.0, 1.0) * 0.7
	if _legs.size() == 2:
		_legs[0].rotation.x = sw
		_legs[1].rotation.x = -sw
		var amt := clampf(_speed_now / 3.0, 0.0, 1.0)
		if _knees.size() == 2:
			_knees[0].rotation.x = maxf(0.0, -cos(_anim)) * 0.9 * amt + (0.35 if _crouch else 0.0)
			_knees[1].rotation.x = maxf(0.0, cos(_anim)) * 0.9 * amt + (0.35 if _crouch else 0.0)
	var want := 1.0 if (state == S.COMBAT) else (0.4 if state == S.SUSPICIOUS or state == S.SEARCH else 0.0)
	_aim_blend = lerpf(_aim_blend, want, 1.0 - exp(-8.0 * delta))
	if _arms.size() == 2:
		_arms[0].rotation.x = lerpf(-sw * 0.8, -1.35, _aim_blend)
		_arms[1].rotation.x = lerpf(sw * 0.8, -1.25, _aim_blend)
		_arms[1].rotation.y = -0.25 * _aim_blend
	if _gun:
		_gun.rotation.x = lerpf(0.9, 0.0, _aim_blend)
	var s := 0.72 if _crouch else 1.0
	_body.scale.y = lerpf(_body.scale.y, s, 1.0 - exp(-10.0 * delta))
	# whole-body pose: running lean, step bob, hit flinch, stagger to one knee
	var run := clampf((_speed_now - 2.5) / 3.0, 0.0, 1.0)
	var amt2 := clampf(_speed_now / 3.0, 0.0, 1.0)
	_body.position.y = absf(sin(_anim)) * 0.04 * amt2 - _kneel_k * 0.38
	_body.rotation.x = -0.14 * run + _flinch * 0.3 + _kneel_k * 0.08
	_body.rotation.z = _flinch * 0.18 * _flinch_dir
	if _kneel_k > 0.0 and _legs.size() == 2 and _knees.size() == 2:
		_legs[0].rotation.x = lerpf(_legs[0].rotation.x, -1.0, _kneel_k)
		_knees[0].rotation.x = lerpf(_knees[0].rotation.x, 1.4, _kneel_k)
		_legs[1].rotation.x = lerpf(_legs[1].rotation.x, 0.25, _kneel_k)
		_knees[1].rotation.x = lerpf(_knees[1].rotation.x, 1.7, _kneel_k)
	if _gesture_t > 0.0 and _arms.size() == 2:
		var g := clampf(minf(_gesture_t, 1.4 - _gesture_t) * 5.0, 0.0, 1.0)
		_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -2.6, g)
		_arms[0].rotation.z = lerpf(0.0, -0.3, g)
	# sniper laser
	if _laser:
		_laser.visible = role == "sniper" and state == S.COMBAT and can_see and _aim_t > 0.0
		var p := _player()
		if _laser.visible and p:
			var a := _muzzle.global_position if _muzzle else _eye()
			var b := p.global_position + Vector3(0, 1.1, 0)
			_laser.global_position = a.lerp(b, 0.5)
			_laser.look_at(b, Vector3.UP)
			_laser.scale = Vector3(1, 1, a.distance_to(b))

# ------------------------------------------------------------------ movement
func _face(pos: Vector3, delta: float, rate: float = 6.0) -> void:
	var d := _flat(pos - global_position)
	if d.length() < 0.05:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-rate * delta))

func _avoid(dir: Vector3) -> Vector3:
	if _avoid_t > 0.0:
		return _avoid_dir
	if _frame % 3 != 0:
		return dir
	var space := get_world_3d().direct_space_state
	for ang in [0.0, 0.8, -0.8, 1.5, -1.5]:
		var d := dir.rotated(Vector3.UP, ang)
		var from := global_position + Vector3(0, 0.6, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + d * 1.7, 1, [get_rid()])
		var hit := space.intersect_ray(q)
		var ahead := global_position + d * 2.2
		var wet: bool = _w.get_height(ahead.x, ahead.z) < -0.6 and global_position.y > -0.2
		if hit.is_empty() and not wet:
			if ang != 0.0:
				_avoid_dir = d
				_avoid_t = 0.5
			return d
	_avoid_dir = dir.rotated(Vector3.UP, PI * 0.5 * (1.0 if randf() < 0.5 else -1.0))
	_avoid_t = 0.6
	return _avoid_dir

func _move_to(target: Vector3, speed: float, delta: float, face_move: bool = true) -> bool:
	_avoid_t = maxf(0.0, _avoid_t - delta)
	var to := _flat(target - global_position)
	var d := to.length()
	if d < 0.7:
		_halt(delta)
		return true
	var dir := _avoid(to / d)
	velocity.x = move_toward(velocity.x, dir.x * speed, 30.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, 30.0 * delta)
	if face_move:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-8.0 * delta))
	return false

func _halt(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)

func _check_stuck(delta: float) -> void:
	if _speed_now > 0.3 or state == S.DEAD:
		_stuck_t = 0.0
		return
	if velocity.length() < 0.2 and (state == S.COMBAT and tactic != T.PEEK):
		_stuck_t += delta
		if _stuck_t > 2.0:
			_stuck_t = 0.0
			_avoid_dir = (-global_transform.basis.z).rotated(Vector3.UP, randf_range(1.0, 2.2))
			_avoid_t = 1.0

# ------------------------------------------------------------------ patrol / suspicious / search
func _do_patrol(delta: float) -> void:
	_crouch = false
	if role == "guard" or patrol.is_empty():
		_halt(delta)
		_look_t -= delta
		if _look_t <= 0.0:
			_look_t = randf_range(2.5, 5.0)
			_look_yaw = rotation.y + randf_range(-1.2, 1.2)
		rotation.y = lerp_angle(rotation.y, _look_yaw, 1.0 - exp(-1.5 * delta))
		return
	if _wait > 0.0:
		_wait -= delta
		_halt(delta)
		return
	if _move_to(patrol[_patrol_i], 1.7, delta):
		_patrol_i = (_patrol_i + 1) % patrol.size()
		_wait = randf_range(1.5, 4.0)

func _do_suspicious(delta: float) -> void:
	_susp_t += delta
	_crouch = false
	if _susp_t < 1.2:
		_halt(delta)
		_face(last_known, delta, 5.0)
	else:
		if _move_to(last_known, 2.4, delta) and _susp_t > 5.0:
			pass
	if _susp_t > 9.0 or (awareness < 0.1 and _susp_t > 3.0):
		state = S.PATROL
		awareness = 0.0

func _do_search(delta: float) -> void:
	_search_t += delta
	_crouch = false
	var arrived := _move_to(last_known, 3.6, delta)
	if arrived:
		_look_t -= delta
		if _look_t <= 0.0:
			_look_t = 1.5
			_look_yaw = rotation.y + randf_range(-2.0, 2.0)
		rotation.y = lerp_angle(rotation.y, _look_yaw, 1.0 - exp(-3.0 * delta))
	if _search_t > 14.0:
		state = S.PATROL
		awareness = 0.2

# ------------------------------------------------------------------ combat
func _engage_dist() -> float:
	match weapon_id:
		"shotgun": return 14.0
		"pistol": return 24.0
		"sniper": return 120.0
		_: return 38.0

func _do_combat(delta: float) -> void:
	var p := _player()
	if p == null:
		_halt(delta)
		return
	_combat_t += delta
	var to := _flat(p.global_position - global_position)
	var dist := to.length()
	if can_see:
		_face(p.global_position, delta, 9.0)
	_tactic_t -= delta
	if _tactic_t <= 0.0:
		_decide(p, dist)
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_t = randf_range(0.8, 1.8)
		_strafe_dir = -_strafe_dir
	var run := 3.0 if role == "heavy" else 5.4
	_nade_cd -= delta
	if not can_see and _see_t > 2.0 and _see_t < 12.0 and role != "sniper" and role != "gunner" and _nade_cd <= 0.0:
		_try_grenade(p)
	match tactic:
		T.ADVANCE:
			_crouch = false
			if role == "sniper" or role == "gunner":
				_halt(delta)
			elif can_see and dist < _engage_dist():
				# hold ground and strafe a little
				var side := Vector3(-to.z, 0, to.x).normalized() * _strafe_dir
				velocity.x = move_toward(velocity.x, side.x * 1.8, 20.0 * delta)
				velocity.z = move_toward(velocity.z, side.z * 1.8, 20.0 * delta)
			else:
				_move_to(last_known, run, delta, not can_see or dist > 12.0)
		T.HIDE:
			_hide_t -= delta
			if _has_cover and _flat(_cover - global_position).length() > 0.9:
				_crouch = false
				_move_to(_cover, run, delta)
			else:
				_halt(delta)
				_crouch = true
				if _hide_t <= 0.0:
					tactic = T.PEEK
					_peek_t = randf_range(1.6, 2.6)
		T.PEEK:
			_crouch = false
			_halt(delta)
			_peek_t -= delta
			if _peek_t <= 0.0:
				if health < max_health * 0.5 and _has_cover:
					tactic = T.HIDE
					_hide_t = randf_range(1.5, 3.0)
				else:
					tactic = T.ADVANCE
					_tactic_t = 0.3
		T.FLANK:
			_crouch = false
			if _move_to(_flank, run, delta) or _combat_t > 40.0 or (can_see and dist < 22.0):
				tactic = T.ADVANCE
				_flanker = false
	if can_see and tactic != T.HIDE:
		_shoot(delta, p, dist)
	elif role == "sniper":
		_aim_t = 0.0

func _decide(p: Player, dist: float) -> void:
	_tactic_t = randf_range(1.4, 2.8)
	if role == "sniper":
		tactic = T.ADVANCE
		return
	if health < max_health * 0.45 and _find_cover(p, 28.0):
		tactic = T.HIDE
		_hide_t = randf_range(2.0, 3.5)
		return
	if _flanker and not can_see and _combat_t > 4.0:
		_plan_flank(p)
		return
	if not can_see and _combat_t > 7.0 and role == "soldier" and randf() < 0.5:
		_plan_flank(p)
		return
	if dist < _engage_dist() and can_see and randf() < 0.4 and _find_cover(p, 12.0):
		tactic = T.PEEK if _flat(_cover - global_position).length() < 1.0 else T.HIDE
		_hide_t = 0.4
		_peek_t = randf_range(1.5, 2.5)
		return
	tactic = T.ADVANCE

func _plan_flank(p: Player) -> void:
	var to := _flat(p.global_position - global_position)
	var side := Vector3(-to.z, 0, to.x).normalized() * (1.0 if randf() < 0.5 else -1.0)
	var pos := p.global_position + side * 20.0 - to.normalized() * 6.0
	pos.y = _w.get_height(pos.x, pos.z)
	if pos.y < 0.2:
		return
	_flank = pos
	tactic = T.FLANK

func _find_cover(p: Player, radius: float) -> bool:
	var best := Vector3.ZERO
	var best_d := 1e9
	var found := false
	var space := get_world_3d().direct_space_state
	var cands: Array = []
	for c in Game.cover_points:
		var d := _flat(c - global_position).length()
		if d < radius:
			cands.append([d, c])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var tested := 0
	for e in cands:
		if tested >= 5:
			break
		tested += 1
		var c: Vector3 = e[1]
		var pd := _flat(c - p.global_position).length()
		if pd < 6.0:
			continue
		var q := PhysicsRayQueryParameters3D.create(p.cam.global_position, c + Vector3(0, 0.9, 0), 1)
		if not space.intersect_ray(q).is_empty():
			if e[0] < best_d:
				best_d = e[0]
				best = c
				found = true
	_cover = best
	_has_cover = found
	return found

func _shoot(delta: float, p: Player, dist: float) -> void:
	var d: Dictionary = WeaponDefs.DEFS[weapon_id]
	if role == "sniper":
		_aim_t += delta
		if _laser == null:
			_laser = MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.012, 0.012, 1.0)
			_laser.mesh = bm
			_laser.material_override = MeshLib.mat(Color(1, 0.1, 0.1), 1.0, true)
			_laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			Game.main.add_child(_laser)
		if _aim_t >= 1.5:
			_aim_t = 0.0
			_fire_bullet(p, dist, 38.0, 1, 0.7)
		return
	_fire_cd -= delta
	if _fire_cd > 0.0:
		return
	if _burst_left <= 0:
		_burst_left = 3 if weapon_id == "rifle" else (1 if weapon_id == "shotgun" else (7 if weapon_id == "mg" else 2))
	_burst_left -= 1
	_fire_cd = d["rate"] * 1.5
	if _burst_left <= 0:
		_fire_cd = randf_range(0.8, 1.7)
	var warm := 2.2 if _combat_t < 1.3 else 1.0
	match weapon_id:
		"shotgun": _fire_bullet(p, dist, 4.0, 6, 4.5 * warm)
		"pistol": _fire_bullet(p, dist, 6.0, 1, (5.0 - 3.0 * accuracy) * warm)
		"mg": _fire_bullet(p, dist, 4.0, 1, (5.5 - 3.0 * accuracy) * warm)
		_: _fire_bullet(p, dist, 5.5, 1, (5.0 - 3.2 * accuracy) * warm)

func _fire_bullet(p: Player, dist: float, dmg: float, pellets: int, spread_deg: float) -> void:
	dmg *= Game.enemy_damage_mult()
	spread_deg *= _officer_factor()
	_flash()
	var from := _muzzle.global_position if _muzzle else _eye()
	var target: Vector3 = p.global_position + Vector3(0, 0.5 if p.crouching else 1.2, 0)
	var space := get_world_3d().direct_space_state
	var hit_any := false
	for i in pellets:
		var dir := (target - from).normalized()
		var s := tan(deg_to_rad(spread_deg * (1.0 + dist / 55.0)))
		var ang := randf() * TAU
		var side := dir.cross(Vector3.UP).normalized()
		var up := side.cross(dir).normalized()
		dir = (dir + (side * cos(ang) + up * sin(ang)) * s * sqrt(randf())).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 200.0, 1 | 2 | 8, [get_rid()])
		var res := space.intersect_ray(q)
		var end: Vector3 = from + dir * 200.0
		if not res.is_empty():
			end = res["position"]
			var col: Object = res["collider"]
			if col is Player:
				hit_any = true
				(col as Player).take_damage(dmg, global_position)
			elif col != null and col.has_method("take_hit"):
				col.take_hit(dmg, end, dir, false, "enemy")
				Fx.impact(end, res["normal"], "metal")
			else:
				Fx.impact(end, res["normal"], "dirt")
		if from.y > 0.0 and end.y < 0.0:
			end = from.lerp(end, from.y / (from.y - end.y))
			Fx.splash(end)
		if i == 0 or weapon_id != "shotgun":
			Fx.tracer(from, end)
	Sfx.play("shot_" + weapon_id, global_position, -4.0)
	if hit_any:
		Sfx.play("hurt")

# ------------------------------------------------------------------ damage / death
func take_hit(dmg: float, hit_pos: Vector3, _dir: Vector3, headshot: bool, source: String) -> int:
	if dead:
		return 0
	var calm := state != S.COMBAT
	if source == "knife" and calm:
		dmg = 9999.0
	health -= dmg
	if health <= 0.0:
		_die(headshot, source)
		return 2
	Fx.damage_number(hit_pos + Vector3(0, 0.3, 0), str(int(dmg)), Color(1, 0.35, 0.25) if headshot else Color(1, 1, 1))
	_flinch = 1.0
	_flinch_dir = 1.0 if randf() < 0.5 else -1.0
	if role != "heavy" and (dmg >= 30.0 or (health < max_health * 0.35 and randf() < 0.4)) and _kneel_t <= 0.0:
		_kneel_t = 0.8
		say(["А-а!", "Я поранений!", "Прикрийте!"][randi() % 3])
	if state != S.COMBAT:
		var p := _player()
		force_alert(p.global_position if p else global_position + Vector3(1, 0, 1))
		Game.alarm.emit(last_known)
		Sfx.play("shout", global_position)
	else:
		var p2 := _player()
		if p2:
			last_known = p2.global_position
		if health < max_health * 0.5 and tactic != T.HIDE and _tactic_t > 0.3:
			_tactic_t = 0.1
	return 1

func _die(headshot: bool, _source: String) -> void:
	dead = true
	state = S.DEAD
	alert_state = 0
	Game.killed[uid] = true
	Game.kills += 1
	Game.ach_event("kill")
	var reward: int = {"heavy": 60, "officer": 50, "sniper": 40, "gunner": 45}.get(role, 25) + (15 if headshot else 0) + (20 if _source == "knife" else 0)
	Game.earn(reward, "постріл у голову" if headshot else ("ніж" if _source == "knife" else ""))
	if _source == "knife":
		Game.ach_event("knife_kill")
	remove_from_group("enemies")
	remove_from_group("damageable")
	add_to_group("bodies")
	collision_layer = 0
	collision_mask = 1
	if _icon:
		_icon.visible = false
	if _laser:
		_laser.queue_free()
		_laser = null
	Sfx.play("death", global_position)
	if Game.hud:
		Game.hud.message("Ліквідовано" + (" (постріл у голову)" if headshot else ""), 1.8)
	var tw := create_tween()
	var fall := randi() % 3
	if fall == 0:
		tw.tween_property(_body, "rotation:x", -PI * 0.5, 0.45).set_ease(Tween.EASE_IN)
	elif fall == 1:
		tw.tween_property(_body, "rotation:x", PI * 0.48, 0.5).set_ease(Tween.EASE_IN)
	else:
		tw.tween_property(_body, "rotation:z", PI * 0.5 * (1.0 if randf() < 0.5 else -1.0), 0.5).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_body, "position:y", 0.15, 0.45)
	for k in _knees:
		tw.parallel().tween_property(k, "rotation:x", randf_range(0.2, 1.0), 0.4)
	Fx.blood_pool(global_position + Vector3(0, 0.03, 0))
	# drops
	var pos := global_position + Vector3(0.5, 0.0, 0.3)
	pos.y = _w.get_height(pos.x, pos.z)
	var drop_id := "rifle" if weapon_id == "mg" else weapon_id
	if drop_id != "pistol" or randf() < 0.3:
		var d: Dictionary = WeaponDefs.DEFS[drop_id]
		Pickup.spawn(pos, "weapon", drop_id, int(d["pickup_ammo"] * (1.5 if weapon_id == "mg" else 0.7)), "drop_" + uid)
	if role == "officer" and Game.hud:
		Game.hud.message("Офіцера ліквідовано — найманці стріляють гірше", 3.0)
	var roll := randf()
	if roll < 0.18:
		Pickup.spawn(pos + Vector3(0.8, 0, 0), "health", "", 25, "dropx_" + uid)
	elif roll < 0.3:
		Pickup.spawn(pos + Vector3(0.8, 0, 0), "armor", "", 25, "dropx_" + uid)
	elif roll < 0.4:
		Pickup.spawn(pos + Vector3(0.8, 0, 0), "grenade", "", 1, "dropx_" + uid)
	get_tree().create_timer(60.0).timeout.connect(queue_free)
	set_collision_layer_value(3, false)

var reported: bool = false

var _flash_mesh: MeshInstance3D

func _flash() -> void:
	if _flash_mesh == null:
		_flash_mesh = MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.35, 0.35)
		_flash_mesh.mesh = qm
		var fm := StandardMaterial3D.new()
		fm.albedo_color = Color(1.0, 0.8, 0.35, 0.95)
		fm.emission_enabled = true
		fm.emission = Color(1.0, 0.7, 0.2)
		fm.emission_energy_multiplier = 4.0
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_flash_mesh.material_override = fm
		_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _muzzle:
			_muzzle.add_child(_flash_mesh)
		else:
			_flash_mesh.position = Vector3(0.2, 1.3, -0.9)
			add_child(_flash_mesh)
	_flash_mesh.visible = true
	get_tree().create_timer(0.05).timeout.connect(_flash_mesh.hide)

# ------------------------------------------------------------------ officers / grenades
var _nade_cd: float = 6.0
static var _last_nade_ms: int = -100000

func _officer_factor() -> float:
	if role == "officer":
		return 1.0
	for o in get_tree().get_nodes_in_group("officers"):
		if is_instance_valid(o) and not o.dead and (o as Node3D).global_position.distance_to(global_position) < 32.0:
			return 0.75
	return 1.0

func _try_grenade(p: Player) -> void:
	_nade_cd = randf_range(12.0, 20.0)
	var now := Time.get_ticks_msec()
	if now - _last_nade_ms < 7000:
		return
	var target := last_known
	var d := _flat(target - global_position).length()
	if d < 8.0 or d > 30.0 or randf() > 0.6:
		return
	_last_nade_ms = now
	var g := Grenade.new()
	g.enemy_thrown = true
	g.fuse = 3.0
	Game.main.add_child(g)
	var from := _eye() + (-global_transform.basis.z) * 0.6
	g.global_position = from
	var t := 1.4
	var aim := target + Vector3(randf_range(-2.0, 2.0), 0.3, randf_range(-2.0, 2.0))
	g.linear_velocity = (aim - from) / t + Vector3(0, 4.9 * t, 0)
	Sfx.play("throw", global_position)
	_face(target, 1.0, 50.0)
	_last_bark_ms = -100000
	say("Граната!")
