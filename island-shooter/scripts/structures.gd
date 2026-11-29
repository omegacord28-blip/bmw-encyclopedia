class_name Structures
extends Node3D
## Places the village, mercenary camps, the base, the jetty, checkpoints and all enemies.
## Everything is made of primitives; swap in CC0 models later via the Assets registry.

const WOOD := Color(0.52, 0.38, 0.23)
const WOOD_DARK := Color(0.36, 0.25, 0.15)
const THATCH := Color(0.74, 0.62, 0.32)
const CONCRETE := Color(0.62, 0.62, 0.58)
const METAL := Color(0.30, 0.33, 0.35)
const CANVAS := Color(0.42, 0.48, 0.30)

var world: IslandWorld
var enemies: Node3D
var flag_mesh: MeshInstance3D
var director: AIDirector
var _uid_n: int = 0
var geo: Node3D

func _section(section_name: String) -> void:
	geo = Node3D.new()
	geo.name = section_name
	add_child(geo)

func _bake_section() -> void:
	MeshLib.bake(geo)

func build(p_world: IslandWorld) -> void:
	world = p_world
	enemies = Node3D.new()
	enemies.name = "Enemies"
	add_child(enemies)
	_section("Village")
	_village()
	_bake_section()
	_section("Camps")
	_camp("camp_a", 3, 0)
	_camp("camp_b", 4, 1)
	_camp("camp_c", 4, 2)
	_bake_section()
	_section("Base")
	_base()
	_bake_section()
	_section("Jetty")
	_jetty()
	_bake_section()
	_checkpoints()
	Game.poi["landing"] = world.landing_spawn()

# ------------------------------------------------------------------ helpers
func _gy(x: float, z: float) -> float:
	return world.get_height(x, z)

func _site(name: String) -> Vector3:
	var s: Dictionary = world.sites[name]
	return Vector3(s["x"], s["h"], s["z"])

func _cover(center: Vector3, size: Vector3) -> void:
	for off in [Vector2(size.x * 0.5 + 0.9, 0), Vector2(-size.x * 0.5 - 0.9, 0), Vector2(0, size.z * 0.5 + 0.9), Vector2(0, -size.z * 0.5 - 0.9)]:
		var p := Vector3(center.x + off.x, _gy(center.x + off.x, center.z + off.y), center.z + off.y)
		Game.cover_points.append(p)

func _crate(pos: Vector3, yaw: float = 0.0, s: float = 1.0) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	geo.add_child(n)
	MeshLib.box_node(n, Vector3(0, 0.5 * s, 0), Vector3(1.1, 1.0, 1.1) * s, Color(0.50, 0.36, 0.2))
	MeshLib.box_node(n, Vector3(0, 0.5 * s, 0), Vector3(1.14, 0.12, 1.14) * s, Color(0.35, 0.25, 0.14), false)
	_cover(pos + Vector3(0, 0.5, 0), Vector3(1.1, 1.0, 1.1) * s)

func _barrel(pos: Vector3, depot: bool = false) -> void:
	var b := ExplosiveBarrel.new()
	add_child(b)
	b.global_position = pos
	if depot:
		b.add_to_group("fuel_depot")

func _lamp(pos: Vector3, energy: float = 1.2) -> void:
	MeshLib.cyl_node(geo, pos + Vector3(0, 2.2, 0), 0.07, 4.4, METAL, false)
	var lamp := MeshLib.box_node(geo, pos + Vector3(0, 4.45, 0), Vector3(0.4, 0.15, 0.4), Color(1.0, 0.9, 0.6), false) as MeshInstance3D
	lamp.material_override = MeshLib.mat(Color(1.0, 0.9, 0.6), 0.5, true)
	var l := OmniLight3D.new()
	l.position = pos + Vector3(0, 4.2, 0)
	l.omni_range = 16.0
	l.light_energy = energy
	l.light_color = Color(1.0, 0.85, 0.6)
	add_child(l)

func _hut(center: Vector3, yaw: float, w: float = 5.0, d: float = 4.0, h: float = 2.6, wall: Color = WOOD, roof: Color = THATCH, door_side: int = 1) -> Node3D:
	var n := Node3D.new()
	n.position = center
	n.rotation.y = yaw
	geo.add_child(n)
	MeshLib.box_node(n, Vector3(0, 0.1, 0), Vector3(w, 0.2, d), WOOD_DARK)
	var fz := d * 0.5 * door_side
	MeshLib.box_node(n, Vector3(0, h * 0.5 + 0.2, -fz), Vector3(w, h, 0.2), wall)
	MeshLib.box_node(n, Vector3(-w * 0.5, h * 0.5 + 0.2, 0), Vector3(0.2, h, d), wall)
	MeshLib.box_node(n, Vector3(w * 0.5, h * 0.5 + 0.2, 0), Vector3(0.2, h, d), wall)
	var seg := (w - 1.5) * 0.5
	MeshLib.box_node(n, Vector3(-(0.75 + seg * 0.5), h * 0.5 + 0.2, fz), Vector3(seg, h, 0.2), wall)
	MeshLib.box_node(n, Vector3((0.75 + seg * 0.5), h * 0.5 + 0.2, fz), Vector3(seg, h, 0.2), wall)
	MeshLib.box_node(n, Vector3(0, 2.2 + (h - 2.0) * 0.5 + 0.1, fz), Vector3(1.5, h - 2.0, 0.2), wall)
	var rm := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(w + 1.0, 1.6, d + 1.0)
	rm.mesh = pm
	rm.material_override = MeshLib.mat(roof, 1.0)
	rm.position = Vector3(0, h + 0.2 + 0.8, 0)
	rm.rotation.y = 0.0 if d >= w else PI * 0.5
	if d < w:
		pm.size = Vector3(d + 1.0, 1.6, w + 1.0)
	n.add_child(rm)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w + 0.8, 0.3, d + 0.8)
	cs.shape = bs
	sb.add_child(cs)
	sb.position = Vector3(0, h + 0.3, 0)
	n.add_child(sb)
	_cover(center + Vector3(0, 1.0, 0), Vector3(w + 0.2, 1, d + 0.2))
	return n

func _tent(pos: Vector3, yaw: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	geo.add_child(n)
	var pm := PrismMesh.new()
	pm.size = Vector3(3.2, 2.0, 4.0)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = MeshLib.mat(CANVAS, 1.0)
	mi.position.y = 1.0
	n.add_child(mi)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.0, 1.6, 3.8)
	cs.shape = bs
	sb.add_child(cs)
	sb.position.y = 0.8
	n.add_child(sb)
	_cover(pos + Vector3(0, 0.8, 0), Vector3(3.2, 1.6, 4.0))

func _campfire(pos: Vector3) -> void:
	MeshLib.cyl_node(geo, pos + Vector3(0, 0.1, 0), 0.5, 0.2, Color(0.3, 0.28, 0.26), false)
	var f := MeshLib.cyl_node(geo, pos + Vector3(0, 0.45, 0), 0.22, 0.5, Color(1.0, 0.5, 0.1), false) as MeshInstance3D
	f.material_override = MeshLib.mat(Color(1.0, 0.5, 0.1), 0.5, true)
	var l := OmniLight3D.new()
	l.position = pos + Vector3(0, 1.0, 0)
	l.omni_range = 11.0
	l.light_energy = 1.0
	l.light_color = Color(1.0, 0.6, 0.25)
	add_child(l)

func _en(pos: Vector3, weapon: String, role: String = "soldier", patrol: Array[Vector3] = [], yaw: float = 0.0, zone: String = "") -> Enemy:
	_uid_n += 1
	var p := Vector3(pos.x, _gy(pos.x, pos.z), pos.z)
	if pos.y > p.y + 0.5:
		p.y = pos.y
	return Enemy.spawn(enemies, "e%03d" % _uid_n, p, weapon, role, patrol, yaw, zone)

func _loop(center: Vector3, pts: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for o in pts:
		var x: float = center.x + o[0]
		var z: float = center.z + o[1]
		out.append(Vector3(x, _gy(x, z), z))
	return out

# ------------------------------------------------------------------ village
func _village() -> void:
	var v := _site("village")
	var spots := [
		[-24.0, -12.0, 0.4], [22.0, -18.0, -0.5], [-30.0, 8.0, 1.2], [28.0, 6.0, -1.3],
		[-8.0, -28.0, 0.0], [10.0, 26.0, 3.14], [-20.0, 24.0, 2.5]]
	for s in spots:
		_hut(Vector3(v.x + s[0], v.y, v.z + s[1]), s[2], 5.0 + (1.0 if s[0] > 0.0 else 0.0), 4.2)
	# well
	MeshLib.cyl_node(geo, v + Vector3(0, 0.45, 0), 1.0, 0.9, Color(0.5, 0.48, 0.45))
	MeshLib.cyl_node(geo, v + Vector3(0, 0.95, 0), 0.7, 0.1, Color(0.1, 0.3, 0.45), false)
	for sx in [-1.0, 1.0]:
		MeshLib.box_node(geo, v + Vector3(sx * 0.9, 1.6, 0), Vector3(0.12, 1.5, 0.12), WOOD_DARK, false)
	MeshLib.box_node(geo, v + Vector3(0, 2.4, 0), Vector3(2.2, 0.12, 0.12), WOOD_DARK, false)
	for p in [Vector3(5, 0, 5), Vector3(-6, 0, 4), Vector3(4, 0, -7), Vector3(-5, 0, -6)]:
		_crate(Vector3(v.x + p.x, v.y, v.z + p.z), randf() * 3.0)
	_campfire(v + Vector3(8, 0, -2))
	Game.poi["village"] = v
	Game.poi["jeep_village"] = v + Vector3(10, 0.6, 12)
	if Game.mission_id == 3:
		return
	var loop := _loop(v, [[-14, 0], [0, 14], [14, 0], [0, -14]])
	var loop2 := _loop(v, [[18, 16], [-18, 16], [-18, -16], [18, -16]])
	_en(Vector3(v.x - 14, 0, v.z), "rifle", "soldier", loop, 0.0, "village")
	_en(Vector3(v.x + 14, 0, v.z), "rifle", "soldier", loop2, 0.0, "village")
	_en(Vector3(v.x + 18, 0, v.z - 16), "pistol", "soldier", loop2, 0.0, "village")
	_en(v + Vector3(3, 0, -3), "pistol", "officer", [] as Array[Vector3], 1.0, "village")
	_en(v + Vector3(-12, 0, 14), "shotgun", "guard", [] as Array[Vector3], 2.5, "village")

# ------------------------------------------------------------------ camps
func _camp(site: String, count: int, variant: int) -> void:
	var c := _site(site)
	_tent(c + Vector3(-5, 0, -3), 0.4)
	_tent(c + Vector3(5, 0, -4), -0.3)
	_campfire(c + Vector3(0, 0, 2))
	_crate(c + Vector3(-3, 0, 6), 0.2)
	_crate(c + Vector3(-1.8, 0, 6.2), 0.6)
	_crate(c + Vector3(7, 0, 3), 1.0, 1.2)
	_barrel(c + Vector3(8.5, 0, 5))
	_barrel(c + Vector3(9.5, 0, 4.2))
	if not Game.collected.has("mast_" + site):
		var mast := RadioMast.new()
		mast.site = site
		add_child(mast)
		mast.global_position = c + Vector3(-9, 0, 4)
	var loop := _loop(c, [[-8, 8], [8, 8], [8, -8], [-8, -8]])
	for i in count:
		var weapon := "rifle"
		var role := "soldier"
		var pat: Array[Vector3] = []
		if i == 0 or i == 2:
			role = "guard"
		else:
			pat = loop
		if variant == 2 and i == 3:
			weapon = "sniper"
			role = "sniper"
		if variant == 1 and i == 1:
			weapon = "shotgun"
		_en(c + Vector3(-4 + i * 3.0, 0, 4 - i), weapon, role, pat, float(i), site)

# ------------------------------------------------------------------ base
func _wall(center: Vector3, size: Vector3) -> void:
	MeshLib.box_node(geo, center, size, CONCRETE)

func _tower(gx: float, gz: float, ground: float, ramp_dir: float) -> Vector3:
	var top := ground + 6.3
	for ox in [-1.8, 1.8]:
		for oz in [-1.8, 1.8]:
			MeshLib.box_node(geo, Vector3(gx + ox, ground + 3.1, gz + oz), Vector3(0.4, 6.2, 0.4), WOOD_DARK)
	MeshLib.box_node(geo, Vector3(gx, ground + 6.15, gz), Vector3(5.0, 0.3, 5.0), WOOD)
	# rails (open towards the ramp)
	MeshLib.box_node(geo, Vector3(gx, top + 0.45, gz - ramp_dir * 2.4), Vector3(5.0, 0.9, 0.15), WOOD)
	MeshLib.box_node(geo, Vector3(gx - 2.4, top + 0.45, gz), Vector3(0.15, 0.9, 5.0), WOOD)
	MeshLib.box_node(geo, Vector3(gx + 2.4, top + 0.45, gz), Vector3(0.15, 0.9, 5.0), WOOD)
	for ox in [-2.2, 2.2]:
		MeshLib.box_node(geo, Vector3(gx + ox, top + 1.6, gz - ramp_dir * 2.2), Vector3(0.15, 2.4, 0.15), WOOD_DARK, false)
	var roof := MeshLib.box_node(geo, Vector3(gx, top + 2.9, gz), Vector3(5.8, 0.2, 5.8), Color(0.4, 0.3, 0.2), false)
	# ramp: 30 degrees, from the platform edge down to the ground
	var run := 6.1 / tan(deg_to_rad(30.0))
	var zc := gz + ramp_dir * (2.5 + run * 0.5)
	var ramp := MeshLib.box_node(geo, Vector3(gx, ground + 3.05, zc), Vector3(1.8, 0.3, 6.1 / sin(deg_to_rad(30.0)) + 0.4), WOOD)
	ramp.rotation.x = deg_to_rad(30.0) * ramp_dir
	return Vector3(gx, top + 0.1, gz)

func _base() -> void:
	var c := _site("base")
	var hx := 40.0
	var hz := 34.0
	# perimeter wall (gate gap in the south wall)
	_wall(c + Vector3(0, 1.5, -hz), Vector3(hx * 2.0, 3.0, 0.7))
	_wall(c + Vector3(-hx, 1.5, 0), Vector3(0.7, 3.0, hz * 2.0))
	_wall(c + Vector3(hx, 1.5, 0), Vector3(0.7, 3.0, hz * 2.0))
	var gw := 4.5
	var segw := hx - gw
	_wall(c + Vector3(-(gw + segw * 0.5), 1.5, hz), Vector3(segw, 3.0, 0.7))
	_wall(c + Vector3((gw + segw * 0.5), 1.5, hz), Vector3(segw, 3.0, 0.7))
	for sx in [-1.0, 1.0]:
		MeshLib.box_node(geo, c + Vector3(sx * gw, 2.0, hz), Vector3(0.9, 4.0, 1.0), Color(0.45, 0.45, 0.42))
	# towers
	var t_ne := _tower(c.x + 37.0, c.z - 31.0, c.y, 1.0)
	var t_nw := _tower(c.x - 37.0, c.z - 31.0, c.y, 1.0)
	var t_se := _tower(c.x + 37.0, c.z + 31.0, c.y, -1.0)
	var t_sw := _tower(c.x - 37.0, c.z + 31.0, c.y, -1.0)
	# HQ with the radio terminal
	var hq := Vector3(c.x, c.y, c.z - 14.0)
	_hut(hq, 0.0, 12.0, 9.0, 3.2, Color(0.55, 0.57, 0.52), Color(0.35, 0.38, 0.35), 1)
	var term := RadioTerminal.new()
	add_child(term)
	term.global_position = hq + Vector3(0, 0.2, -3.6)
	Game.poi["terminal"] = term.global_position
	# barracks
	_hut(Vector3(c.x - 26.0, c.y, c.z - 14.0), 0.0, 12.0, 6.0, 2.8, Color(0.5, 0.45, 0.35), Color(0.3, 0.33, 0.28), 1)
	_hut(Vector3(c.x + 26.0, c.y, c.z - 14.0), 0.0, 12.0, 6.0, 2.8, Color(0.5, 0.45, 0.35), Color(0.3, 0.33, 0.28), 1)
	# yard props
	for p in [Vector2(-12, 6), Vector2(-10, 7), Vector2(14, 10), Vector2(16, 9), Vector2(0, 14), Vector2(-24, 16), Vector2(24, 18), Vector2(-4, -2), Vector2(6, -2)]:
		_crate(Vector3(c.x + p.x, c.y, c.z + p.y), randf() * 3.0, 1.0 + randf() * 0.3)
	Game.poi["depot"] = Vector3(c.x + 29.0, c.y, c.z + 22.5)
	for i in 6:
		_barrel(Vector3(c.x + 28.0 + (i % 3) * 1.0, c.y, c.z + 22.0 + (i / 3) * 1.0), true)
	for p in [Vector2(-30, 24), Vector2(30, 28)]:
		_barrel(Vector3(c.x + p.x, c.y, c.z + p.y))
	for p in [Vector2(-18, 0), Vector2(18, 0), Vector2(-18, 26), Vector2(18, 26)]:
		_lamp(Vector3(c.x + p.x, c.y, c.z + p.y))
	# flag
	var fp := Vector3(c.x, c.y, c.z + 12.0)
	MeshLib.cyl_node(geo, fp + Vector3(0, 4.5, 0), 0.08, 9.0, Color(0.8, 0.8, 0.8), false)
	flag_mesh = MeshLib.box_node(geo, fp + Vector3(1.2, 8.0, 0), Vector3(2.2, 1.3, 0.05), Color(0.1, 0.1, 0.1), false) as MeshInstance3D
	flag_mesh.material_override = MeshLib.mat(Color(0.55, 0.06, 0.06), 0.8, true)
	Game.poi["base"] = c
	Game.poi["base_flag"] = fp
	Game.poi["base_gate"] = c + Vector3(0, 0, hz + 12.0)
	# ---- defenders
	var zn := "base"
	# machine-gun nest behind sandbags at the gate
	for i in 5:
		var a := -0.9 + i * 0.45
		MeshLib.box_node(geo, Vector3(c.x - 9.0 + sin(a) * 2.4, c.y + 0.45, c.z + hz + 6.0 + cos(a) * 2.4), Vector3(1.4, 0.9, 0.6), Color(0.62, 0.55, 0.4)).rotation.y = a
	Game.cover_points.append(Vector3(c.x - 9.0, c.y, c.z + hz + 9.5))
	_en(Vector3(c.x - 9.0, 0, c.z + hz + 5.5), "mg", "gunner", [] as Array[Vector3], PI, zn)
	_en(Vector3(c.x - 5.0, 0, c.z + hz + 3.0), "rifle", "guard", [] as Array[Vector3], PI, zn)
	_en(Vector3(c.x + 5.0, 0, c.z + hz + 3.0), "rifle", "guard", [] as Array[Vector3], PI, zn)
	_en(t_ne, "sniper", "sniper", [] as Array[Vector3], PI, zn)
	_en(t_nw, "sniper", "sniper", [] as Array[Vector3], PI, zn)
	_en(t_se, "rifle", "guard", [] as Array[Vector3], 0.0, zn)
	_en(t_sw, "rifle", "guard", [] as Array[Vector3], 0.0, zn)
	_en(hq + Vector3(-3, 0, -1), "shotgun", "guard", [] as Array[Vector3], PI, zn)
	_en(hq + Vector3(3, 0, -1), "shotgun", "guard", [] as Array[Vector3], PI, zn)
	_en(Vector3(c.x - 26.0, 0, c.z - 8.0), "rifle", "heavy", [] as Array[Vector3], 0.0, zn)
	_en(hq + Vector3(0, 0, 6.5), "pistol", "officer", [] as Array[Vector3], PI, zn)
	_en(Vector3(c.x + 26.0, 0, c.z - 8.0), "rifle", "guard", [] as Array[Vector3], 0.0, zn)
	var yard_a := _loop(c, [[-20, 20], [20, 20], [20, 4], [-20, 4]])
	var yard_b := _loop(c, [[20, 4], [20, 20], [-20, 20], [-20, 4]])
	var yard_c := _loop(c, [[-4, 10], [4, 24], [-4, 24], [4, 10]])
	_en(Vector3(c.x - 20.0, 0, c.z + 20.0), "shotgun", "heavy", yard_a, 0.0, zn)
	_en(Vector3(c.x + 20.0, 0, c.z + 4.0), "rifle", "soldier", yard_b, 0.0, zn)
	_en(Vector3(c.x, 0, c.z + 10.0), "pistol", "soldier", yard_c, 0.0, zn)
	var road_a := _loop(c, [[-12, 62], [10, 90], [-6, 74]])
	_en(Vector3(c.x - 12.0, 0, c.z + 62.0), "rifle", "soldier", road_a, 0.0, "base_road")
	_en(Vector3(c.x + 10.0, 0, c.z + 90.0), "rifle", "soldier", road_a, 0.0, "base_road")
	# reinforcement points (outside the south gate)
	var sp: Array[Vector3] = []
	for dx in [-8.0, 8.0, 0.0]:
		sp.append(Vector3(c.x + dx, _gy(c.x + dx, c.z + hz + 30.0), c.z + hz + 30.0))
	director = AIDirector.new()
	director.name = "AIDirector"
	add_child(director)
	director.setup(enemies, c, sp)

# ------------------------------------------------------------------ jetty
func _jetty() -> void:
	var r := world.coast_radius(PI)
	var x0 := -(r - 6.0)
	var x1 := -(r + 18.0)
	var mid := (x0 + x1) * 0.5
	MeshLib.box_node(geo, Vector3(mid, 0.7, 0.0), Vector3(absf(x1 - x0), 0.25, 3.2), WOOD)
	var i := 0
	var x := x0
	while x > x1:
		for sz in [-1.4, 1.4]:
			MeshLib.box_node(geo, Vector3(x, -0.6, sz), Vector3(0.3, 2.6, 0.3), WOOD_DARK, false)
		x -= 4.0
		i += 1
	Game.poi["jetty"] = Vector3(x1 + 4.0, 0.0, 0.0)
	Game.poi["jetty_boat"] = Vector3(x1 + 1.0, 0.0, 4.5)

# ------------------------------------------------------------------ checkpoints
func _cp(id: String, pos: Vector3) -> void:
	var cp := Checkpoint.new()
	cp.cp_id = id
	add_child(cp)
	cp.global_position = Vector3(pos.x, _gy(pos.x, pos.z), pos.z)

func _checkpoints() -> void:
	var l: Vector3 = world.landing_spawn()
	_cp("beach", Vector3(l.x + 10.0, 0, l.z - 8.0))
	var v: Vector3 = Game.poi["village"]
	_cp("village", Vector3(v.x + 30.0, 0, v.z + 26.0))
	var cb := _site("camp_b")
	_cp("camp", Vector3(cb.x + 6.0, 0, cb.z + 22.0))
	var g: Vector3 = Game.poi["base_gate"]
	_cp("base", Vector3(g.x, 0, g.z + 28.0))
