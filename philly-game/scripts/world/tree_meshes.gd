class_name TreeMeshes
extends RefCounted
## Low-poly tree meshes with vertex colours (trunk + canopy), made once and shared by the chunk
## MultiMeshes. Kind 0 = broadleaf (~56 triangles), 1 = conifer (~50). Origin at the foot, ~8 m tall.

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


static func _build(kind: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk := Color(0.32, 0.22, 0.14)
	var segs := 6
	# trunk: tapered prism
	var top := 2.6 if kind == 0 else 1.4
	var low := _ring(0.26, 0.0, 5, 0)
	var high := _ring(0.16, top, 5, 0)
	for i in 5:
		var j := (i + 1) % 5
		_quad(st, low[i], low[j], high[j], high[i], trunk, trunk)
	if kind == 0:
		# canopy: lathe through 5 rings, dark underside -> light top
		var rings := [[2.5, 3.0], [2.9, 4.6], [2.1, 6.2], [0.8, 7.4]]
		var cols := [Color(0.13, 0.32, 0.10), Color(0.20, 0.45, 0.14), Color(0.26, 0.52, 0.17), Color(0.30, 0.58, 0.19)]
		var prev := _ring(0.9, 2.1, segs, 9)
		var prev_col: Color = cols[0].darkened(0.3)
		for k in rings.size():
			var cur := _ring(rings[k][0], rings[k][1], segs, k + 1)
			for i in segs:
				var j := (i + 1) % segs
				_quad(st, prev[i], prev[j], cur[j], cur[i], prev_col, cols[k])
			prev = cur
			prev_col = cols[k]
		var apex := Vector3(0, 8.0, 0)
		for i in segs:
			_tri(st, prev[i], prev[(i + 1) % segs], apex, prev_col, prev_col.lightened(0.1))
	else:
		var cones := [[2.5, 1.2, 4.6], [2.0, 3.1, 6.5], [1.4, 4.9, 8.4]]
		var dark := Color(0.08, 0.22, 0.12)
		var light := Color(0.15, 0.34, 0.18)
		for k in cones.size():
			var base := _ring(cones[k][0], cones[k][1], segs, k + 3)
			var tip := Vector3(0, cones[k][2], 0)
			for i in segs:
				_tri(st, base[i], base[(i + 1) % segs], tip, dark, light)
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cc: Color) -> void:
	for v: Array in [[a, ca], [b, ca], [c, cc]]:
		st.set_color(v[1])
		st.add_vertex(v[0])


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, c0: Color, c1: Color) -> void:
	_tri(st, a, b, c, c0, c1)
	_tri(st, a, c, d, c0, c1)
