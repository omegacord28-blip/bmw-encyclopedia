class_name TreeMeshes
extends RefCounted
## Low-poly tree meshes with vertex colours (trunk + canopy), made once and shared by the chunk
## MultiMeshes: 0 oak, 1 spruce, 2 maple, 3 birch (see _build). Origin at the foot.

static var _meshes := {}
static var _material: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 1.0
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if WorldMaterials.per_pixel \
			else BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return _material


static func get_mesh(kind: int) -> ArrayMesh:
	if not _meshes.has(kind):
		_meshes[kind] = _build(kind)
	return _meshes[kind]


static func _jitter(i: int, j: int) -> float:
	return 0.88 + 0.24 * (0.5 + 0.5 * sin(float(i) * 12.9898 + float(j) * 78.233))


static func _ring(r: float, y: float, segs: int, row: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in segs:
		var a := TAU * float(i) / float(segs)
		var rr := r * _jitter(i, row)
		out.append(Vector3(cos(a) * rr, y, sin(a) * rr))
	return out


## Species: 0 oak (round, clustered canopy), 1 spruce (four tiers of cones), 2 maple (tall oval), 3 birch (white
## trunk, light airy canopy). ~100 / 40 / 100 / 80 triangles. Origin at the foot, 7-9 m tall.
const KINDS := 4


static func _blob(st: SurfaceTool, c: Vector3, r: Vector3, low: Color, high: Color, seed: int) -> void:
	## A lumpy ellipsoid: pole, ring at -35 degrees, ring at +35 degrees, pole (24 triangles), dark underneath.
	var segs := 6
	var bottom := c + Vector3(0, -r.y, 0)
	var top := c + Vector3(0, r.y, 0)
	var r0 := PackedVector3Array()
	var r1 := PackedVector3Array()
	for i in segs:
		var a := TAU * float(i) / segs + float(seed % 7) * 0.4
		var j0 := _jitter(i, seed)
		var j1 := _jitter(i + 3, seed + 5)
		r0.append(c + Vector3(cos(a) * r.x * 0.82 * j0, -r.y * 0.57, sin(a) * r.z * 0.82 * j0))
		r1.append(c + Vector3(cos(a) * r.x * 0.82 * j1, r.y * 0.57, sin(a) * r.z * 0.82 * j1))
	var mid := low.lerp(high, 0.45)
	for i in segs:
		var j := (i + 1) % segs
		_tri(st, bottom, r0[j], r0[i], low.darkened(0.15), low)
		_quad(st, r0[i], r0[j], r1[j], r1[i], low, mid)
		_tri(st, r1[i], r1[j], top, mid, high)


static func _trunk(st: SurfaceTool, base: float, top: float, r0: float, r1: float, col0: Color, col1: Color, segs := 5) -> void:
	var low := _ring(r0, base, segs, 0)
	var high := _ring(r1, top, segs, 0)
	for i in segs:
		var j := (i + 1) % segs
		_quad(st, low[i], low[j], high[j], high[i], col0, col1)


static func _build(kind: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		0:      # oak
			_trunk(st, 0.0, 3.2, 0.32, 0.17, Color(0.30, 0.21, 0.14), Color(0.36, 0.26, 0.17))
			_trunk(st, 2.4, 4.6, 0.10, 0.05, Color(0.33, 0.23, 0.15), Color(0.36, 0.26, 0.17), 4)      # a side branch stub
			_blob(st, Vector3(0.0, 5.3, 0.0), Vector3(2.7, 2.1, 2.6), Color(0.12, 0.30, 0.09), Color(0.27, 0.54, 0.17), 1)
			_blob(st, Vector3(1.7, 4.5, 0.9), Vector3(1.9, 1.5, 1.8), Color(0.14, 0.33, 0.10), Color(0.24, 0.50, 0.15), 2)
			_blob(st, Vector3(-1.6, 4.7, -0.8), Vector3(1.9, 1.6, 1.8), Color(0.13, 0.31, 0.09), Color(0.28, 0.55, 0.17), 3)
			_blob(st, Vector3(0.3, 6.6, -0.6), Vector3(1.7, 1.3, 1.6), Color(0.17, 0.38, 0.11), Color(0.32, 0.60, 0.20), 4)
		1:      # spruce
			_trunk(st, 0.0, 1.8, 0.24, 0.12, Color(0.28, 0.19, 0.12), Color(0.32, 0.22, 0.14))
			var dark := Color(0.06, 0.20, 0.11)
			var light := Color(0.15, 0.36, 0.19)
			for tier in [[2.5, 1.2, 4.0], [2.0, 2.8, 5.6], [1.5, 4.3, 7.1], [0.9, 5.9, 8.7]]:
				var base := _ring(tier[0], tier[1], 6, int(tier[1] * 3.0))
				var tip := Vector3(0, tier[2], 0)
				for i in 6:
					_tri(st, base[i], base[(i + 1) % 6], tip, dark, light)
		2:      # maple
			_trunk(st, 0.0, 3.6, 0.26, 0.14, Color(0.34, 0.25, 0.18), Color(0.40, 0.30, 0.21))
			_blob(st, Vector3(0.0, 4.6, 0.0), Vector3(1.8, 2.1, 1.8), Color(0.16, 0.36, 0.10), Color(0.34, 0.60, 0.17), 5)
			_blob(st, Vector3(0.1, 6.5, 0.0), Vector3(1.5, 1.9, 1.5), Color(0.20, 0.42, 0.12), Color(0.38, 0.64, 0.20), 6)
			_blob(st, Vector3(0.9, 3.8, 0.6), Vector3(1.3, 1.3, 1.3), Color(0.15, 0.34, 0.10), Color(0.32, 0.58, 0.16), 7)
			_blob(st, Vector3(-0.9, 4.0, -0.6), Vector3(1.3, 1.4, 1.3), Color(0.15, 0.35, 0.10), Color(0.33, 0.59, 0.17), 8)
		3:      # birch
			var white := Color(0.88, 0.88, 0.84)
			var band := Color(0.22, 0.2, 0.18)
			_trunk(st, 0.0, 1.2, 0.16, 0.14, white, white)
			_trunk(st, 1.2, 1.35, 0.14, 0.14, band, band)
			_trunk(st, 1.35, 2.7, 0.14, 0.11, white, white)
			_trunk(st, 2.7, 2.85, 0.11, 0.11, band, band)
			_trunk(st, 2.85, 4.6, 0.11, 0.07, white, white)
			_blob(st, Vector3(0.0, 5.3, 0.0), Vector3(1.5, 1.8, 1.5), Color(0.28, 0.46, 0.14), Color(0.52, 0.72, 0.26), 9)
			_blob(st, Vector3(0.9, 4.4, 0.5), Vector3(1.1, 1.2, 1.1), Color(0.26, 0.44, 0.13), Color(0.48, 0.70, 0.24), 10)
			_blob(st, Vector3(-0.8, 4.6, -0.5), Vector3(1.1, 1.3, 1.1), Color(0.27, 0.45, 0.13), Color(0.50, 0.71, 0.25), 11)
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cc: Color) -> void:
	for v: Array in [[a, ca], [b, ca], [c, cc]]:
		st.set_color(v[1])
		st.add_vertex(v[0])


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, c0: Color, c1: Color) -> void:
	_tri(st, a, b, c, c0, c1)
	_tri(st, a, c, d, c0, c1)
