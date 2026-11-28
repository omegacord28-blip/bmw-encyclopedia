class_name MeshLib
extends RefCounted
## Procedural low-poly meshes (placeholders for future CC0 models) + material cache.
## Vertex colour layout used by the vegetation shader:
##   rgb = albedo, a = how much the vertex flutters in the wind (0 for trunks/rocks).

static var _mats: Dictionary = {}
static var _ico_cache: Dictionary = {}

static func mat(color: Color, rough: float = 0.9, emissive: bool = false) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [color, rough, emissive]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.6
	_mats[key] = m
	return m

static func _h(v: Vector3) -> float:
	return fposmod(sin(v.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)

# Godot front faces are clockwise. out_dir flips winding so the face points outwards.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, out_dir: Vector3 = Vector3.ZERO, nrm: Vector3 = Vector3.ZERO) -> void:
	var n := (c - a).cross(b - a).normalized()
	if out_dir != Vector3.ZERO and n.dot(out_dir) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	if nrm != Vector3.ZERO:
		n = nrm
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(c)

static func _ico_tris(subdiv: int) -> PackedVector3Array:
	if _ico_cache.has(subdiv):
		return _ico_cache[subdiv]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in v.size():
		v[i] = v[i].normalized()
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var tris := PackedVector3Array()
	for tri in f:
		tris.append(v[tri[0]])
		tris.append(v[tri[1]])
		tris.append(v[tri[2]])
	for _s in subdiv:
		var n := PackedVector3Array()
		for i in range(0, tris.size(), 3):
			var a := tris[i]
			var b := tris[i + 1]
			var c := tris[i + 2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + c) * 0.5).normalized()
			var ca := ((c + a) * 0.5).normalized()
			n.append_array(PackedVector3Array([a, ab, ca, ab, b, bc, ca, bc, c, ab, bc, ca]))
		tris = n
	_ico_cache[subdiv] = tris
	return tris

static func _blob(st: SurfaceTool, center: Vector3, sc: Vector3, col: Color, subdiv: int, jit: float, seed_v: float) -> void:
	var tris := _ico_tris(subdiv)
	for i in range(0, tris.size(), 3):
		var p: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		for k in 3:
			var u := tris[i + k]
			var j := 1.0 + jit * (_h(u * 37.0 + Vector3(seed_v, seed_v * 0.7, 1.0)) - 0.5)
			p[k] = center + Vector3(u.x * sc.x, u.y * sc.y, u.z * sc.z) * j
		var shade := 0.88 + 0.24 * _h(p[0] * 3.1 + Vector3(seed_v, 0, 0))
		var c := Color(col.r * shade, col.g * shade, col.b * shade, col.a)
		_tri(st, p[0], p[1], p[2], c, (p[0] + p[1] + p[2]) / 3.0 - center)

static func _tube(st: SurfaceTool, base: Vector3, height: float, r0: float, r1: float, sides: int, rings: int, bend: Vector3, col: Color) -> Vector3:
	var prev: Array[Vector3] = []
	var top := base
	for i in rings + 1:
		var t := float(i) / rings
		var c := base + Vector3(bend.x * t * t, height * t, bend.z * t * t)
		var r := lerpf(r0, r1, t)
		var ring: Array[Vector3] = []
		for s in sides:
			var a := TAU * s / sides
			ring.append(c + Vector3(cos(a) * r, 0, sin(a) * r))
		if i > 0:
			var cc := col * (0.8 if i % 2 == 0 else 1.0)
			cc.a = col.a
			for s in sides:
				var s2 := (s + 1) % sides
				var am := TAU * (s + 0.5) / sides
				var out := Vector3(cos(am), 0, sin(am))
				_tri(st, prev[s], ring[s], ring[s2], cc, out)
				_tri(st, prev[s], ring[s2], prev[s2], cc, out)
		prev = ring
		top = c
	return top

static func _frond(st: SurfaceTool, origin: Vector3, d: Vector3, length: float, width: float, segs: int, c0: Color, c1: Color, lift: float, droop: float) -> void:
	var perp := Vector3(-d.z, 0, d.x)
	var last_l := origin
	var last_r := origin
	var nrm := (Vector3.UP * 0.75 + d * 0.25).normalized()
	for s in range(1, segs + 1):
		var u := float(s) / segs
		var p := origin + d * (u * length) + Vector3(0, length * (lift * sin(u * PI * 0.8) - droop * u * u), 0)
		var w := width * sin(PI * pow(u, 0.65))
		var col := c0.lerp(c1, u)
		var l := p + perp * w
		var r := p - perp * w
		_tri(st, last_l, l, r, col, Vector3.ZERO, nrm)
		_tri(st, last_l, r, last_r, col, Vector3.ZERO, nrm)
		last_l = l
		last_r = r

# ---------------------------------------------------------------- vegetation
static func palm(lod: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := _tube(st, Vector3.ZERO, 9.0, 0.34, 0.17, 6 if lod == 0 else 4, 6 if lod == 0 else 3, Vector3(1.6, 0, 0.6), Color(0.45, 0.33, 0.21, 0.0))
	var n := 9 if lod == 0 else 6
	var segs := 4 if lod == 0 else 2
	for k in n:
		var ang := TAU * k / n + (_h(Vector3(k, 3, 1)) - 0.5) * 0.5
		var d := Vector3(cos(ang), 0, sin(ang))
		var len := 4.2 + _h(Vector3(k, 9, 2)) * 1.3
		_frond(st, top, d, len, 0.8, segs, Color(0.12, 0.40, 0.10, 0.15), Color(0.38, 0.75, 0.22, 1.0), 0.38, 0.5)
	return st.commit()

static func jungle_tree() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tube(st, Vector3.ZERO, 8.5, 0.6, 0.3, 5, 4, Vector3(0.3, 0, 0.2), Color(0.32, 0.23, 0.15, 0.0))
	var blobs := [
		[Vector3(0, 9.4, 0), 3.5], [Vector3(2.3, 8.6, 1.0), 2.7],
		[Vector3(-2.2, 8.5, -1.4), 2.9], [Vector3(0.5, 8.1, -2.4), 2.5], [Vector3(-0.8, 10.4, 1.2), 2.3]]
	var i := 0
	for b in blobs:
		var r: float = b[1]
		_blob(st, b[0], Vector3(r, r * 0.72, r), Color(0.14, 0.45, 0.14, 0.55), 1, 0.35, float(i))
		i += 1
	return st.commit()

static func bush() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_blob(st, Vector3(0, 0.55, 0), Vector3(1.1, 0.7, 1.1), Color(0.22, 0.52, 0.16, 0.5), 1, 0.3, 1.0)
	_blob(st, Vector3(0.7, 0.35, 0.3), Vector3(0.7, 0.5, 0.7), Color(0.28, 0.58, 0.18, 0.5), 0, 0.3, 2.0)
	return st.commit()

static func fern() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 7:
		var ang := TAU * k / 7.0 + _h(Vector3(k, 1, 5)) * 0.4
		_frond(st, Vector3(0, 0.05, 0), Vector3(cos(ang), 0, sin(ang)), 1.5, 0.22, 3,
			Color(0.10, 0.36, 0.10, 0.2), Color(0.30, 0.68, 0.20, 1.0), 0.5, 0.55)
	return st.commit()

static func rock() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_blob(st, Vector3(0, 0.5, 0), Vector3(1.2, 0.85, 1.0), Color(0.5, 0.47, 0.43, 0.0), 1, 0.45, 7.0)
	return st.commit()

# ---------------------------------------------------------------- simple solids
static func box_node(parent: Node, pos: Vector3, size: Vector3, color: Color, collide: bool = true, rough: float = 0.9) -> Node3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat(color, rough)
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi

static func cyl_node(parent: Node, pos: Vector3, radius: float, height: float, color: Color, collide: bool = true) -> Node3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 10
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat(color)
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = radius
		sh.height = height
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi
