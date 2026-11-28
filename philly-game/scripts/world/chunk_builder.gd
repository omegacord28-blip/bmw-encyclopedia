class_name ChunkBuilder
extends RefCounted
## Turns one chunk's JSON (see tools/convert.py) into meshes.
##
## Per chunk: 1 mesh for ground/areas/roads/markings, 2 meshes for buildings
## (hi-LOD with pitched roofs, lo-LOD flat boxes) and 1 for props. Few draw
## calls matter more than polygon count on mobile.

const LOD_SWITCH := 320.0   # m from chunk centre: hi-LOD below, lo-LOD above
const PROPS_RANGE := 260.0

# Heights of flat layers (m). Larger gaps than strictly needed to avoid
# z-fighting at distance.
const Y_GROUND := 0.0
const Y_SIDEWALK := 0.10
const Y_ROAD := 0.16
const Y_MARK := 0.22
const SIDEWALK_W := 2.0
const UP := Vector3.UP

const AREA_Y := {
	"residential": 0.03, "commercial": 0.03, "industrial": 0.03, "parking": 0.04,
	"grass": 0.04, "park": 0.05, "pitch": 0.06, "water": 0.07,
}
const AREA_COLOR := {
	"residential": Color(0.52, 0.55, 0.47), "commercial": Color(0.55, 0.55, 0.55),
	"industrial": Color(0.50, 0.46, 0.42), "parking": Color(0.35, 0.35, 0.37),
	"grass": Color(0.36, 0.56, 0.30), "park": Color(0.30, 0.58, 0.28),
	"pitch": Color(0.40, 0.65, 0.35), "water": Color(0.20, 0.42, 0.65),
}
const GROUND_COLOR := Color(0.50, 0.53, 0.46)
const ROAD_COLOR := Color(0.17, 0.17, 0.19)
const ROAD_MAJOR_COLOR := Color(0.14, 0.14, 0.16)
const SIDEWALK_COLOR := Color(0.62, 0.62, 0.60)
const FOOTWAY_COLOR := Color(0.60, 0.57, 0.50)
const MARK_YELLOW := Color(0.92, 0.78, 0.15)
const MARK_WHITE := Color(0.92, 0.92, 0.90)
const WALL_PALETTE := [
	Color(0.55, 0.28, 0.22), Color(0.62, 0.35, 0.26), Color(0.50, 0.25, 0.20),
	Color(0.70, 0.62, 0.50), Color(0.60, 0.60, 0.58), Color(0.45, 0.30, 0.25),
	Color(0.75, 0.70, 0.60), Color(0.58, 0.40, 0.30),
]
const ROOF_FLAT_COLOR := Color(0.27, 0.27, 0.29)
const ROOF_PITCHED_COLOR := Color(0.33, 0.22, 0.20)
const POI_COLOR := {"fuel": Color(0.85, 0.15, 0.15), "shop": Color(0.15, 0.45, 0.85)}

static var _mat: StandardMaterial3D


## Triangle soup with per-vertex normals and colours.
class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()

	func tri(a: Vector3, b: Vector3, d: Vector3, nrm: Vector3, col: Color) -> void:
		v.append(a); v.append(b); v.append(d)
		n.append(nrm); n.append(nrm); n.append(nrm)
		c.append(col); c.append(col); c.append(col)

	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, nrm: Vector3, col: Color) -> void:
		tri(a, b, d, nrm, col)
		tri(a, d, e, nrm, col)

	func is_empty() -> bool:
		return v.is_empty()

	func to_instance(inst_name: String) -> MeshInstance3D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, ChunkBuilder.material())
		var mi := MeshInstance3D.new()
		mi.name = inst_name
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 1.0
		# Culling is off because winding is not guaranteed for arbitrary OSM
		# footprints; normals are explicit. TODO: enable back-face culling for
		# buildings once verified on device (saves fragment work).
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return _mat


## `center` is the chunk centre in world space (y = 0). All mesh vertices are
## local to it, so float precision stays good far from the origin.
static func build(data: Dictionary, center: Vector3, chunk_size: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [int(data.get("cx", 0)), int(data.get("cz", 0))]
	root.position = center
	var ox := center.x
	var oz := center.z

	var flat := Buf.new()
	var hi := Buf.new()
	var lo := Buf.new()
	var props := Buf.new()

	# ground tile
	var h := chunk_size * 0.5
	flat.quad(Vector3(-h, Y_GROUND, -h), Vector3(h, Y_GROUND, -h), Vector3(h, Y_GROUND, h),
		Vector3(-h, Y_GROUND, h), UP, GROUND_COLOR)

	for a: Dictionary in data.get("a", []):
		_add_area(flat, a, ox, oz)
	for r: Dictionary in data.get("r", []):
		_add_road(flat, r, ox, oz)
	for rl: Array in data.get("rl", []):
		_add_rail(flat, rl, ox, oz)
	for cr: Dictionary in data.get("cr", []):
		_add_crossing(flat, cr, ox, oz)
	for b: Dictionary in data.get("b", []):
		_add_building(hi, b, ox, oz, true)
		_add_building(lo, b, ox, oz, false)
	for s: Dictionary in data.get("sg", []):
		_add_signal(props, s, ox, oz)
	for s: Dictionary in data.get("st", []):
		_add_stop_sign(props, s, ox, oz)
	for p: Dictionary in data.get("poi", []):
		_add_poi(props, p, ox, oz)

	root.add_child(flat.to_instance("Ground"))
	root.add_child(_make_collision(lo, chunk_size))
	if not hi.is_empty():
		var mh := hi.to_instance("BuildingsHi")
		mh.visibility_range_end = LOD_SWITCH
		root.add_child(mh)
		var ml := lo.to_instance("BuildingsLo")
		ml.visibility_range_begin = LOD_SWITCH
		root.add_child(ml)
	if not props.is_empty():
		var mp := props.to_instance("Props")
		mp.visibility_range_end = PROPS_RANGE
		root.add_child(mp)
	return root


## Static collision: one flat slab at road height + one trimesh of all building
## walls (taken from the lo-LOD mesh). Everything lives on physics layer 1.
static func _make_collision(walls_buf: Buf, chunk_size: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var slab := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(chunk_size, 1.0, chunk_size)
	slab.shape = box
	slab.position = Vector3(0.0, Y_ROAD - 0.5, 0.0)
	body.add_child(slab)
	if not walls_buf.is_empty():
		var trimesh := ConcavePolygonShape3D.new()
		trimesh.set_faces(walls_buf.v)
		var cs := CollisionShape3D.new()
		cs.shape = trimesh
		body.add_child(cs)
	return body


# ------------------------------------------------------------------ helpers
static func _v2(arr: Array, ox: float, oz: float) -> Vector2:
	return Vector2(float(arr[0]) - ox, float(arr[1]) - oz)


static func _poly(arr: Array, ox: float, oz: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Array in arr:
		out.append(_v2(p, ox, oz))
	return out


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


static func _centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / float(poly.size())


static func _tri_out(buf: Buf, a: Vector3, b: Vector3, d: Vector3, interior: Vector3, col: Color) -> void:
	## Triangle whose normal points away from `interior` (orientation-agnostic).
	var nrm := (b - a).cross(d - a)
	if nrm.length_squared() < 1e-8:
		return
	nrm = nrm.normalized()
	if nrm.dot((a + b + d) / 3.0 - interior) < 0.0:
		nrm = -nrm
	buf.tri(a, b, d, nrm, col)


static func _fill_polygon(buf: Buf, poly: PackedVector2Array, y: float, col: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	for i in range(0, idx.size(), 3):
		buf.tri(_v3(poly[idx[i]], y), _v3(poly[idx[i + 1]], y), _v3(poly[idx[i + 2]], y), UP, col)


static func _box(buf: Buf, base: Vector3, size: Vector3, col: Color) -> void:
	## Axis-aligned box standing on `base` (bottom centre).
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	var y0 := base.y
	var y1 := base.y + size.y
	buf.quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), UP, col)
	buf.quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 0, -1), col)
	buf.quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 0, 1), col)
	buf.quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(-1, 0, 0), col)
	buf.quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(1, 0, 0), col)


# ------------------------------------------------------------------ areas
static func _add_area(buf: Buf, a: Dictionary, ox: float, oz: float) -> void:
	var kind: String = a.get("k", "")
	if not AREA_COLOR.has(kind):
		return
	var poly := _poly(a["p"], ox, oz)
	if poly.size() < 3:
		return
	_fill_polygon(buf, poly, AREA_Y[kind], AREA_COLOR[kind])


# ------------------------------------------------------------------ roads
static func _miter_normals(pts: PackedVector2Array) -> PackedVector2Array:
	## Unit-ish left-hand normal per vertex, scaled so offsets stay constant
	## through bends (miter capped at 2x).
	var n := pts.size()
	var out := PackedVector2Array()
	for i in n:
		var np := Vector2.ZERO
		var nn := Vector2.ZERO
		if i > 0:
			var dp := (pts[i] - pts[i - 1]).normalized()
			np = Vector2(-dp.y, dp.x)
		if i < n - 1:
			var dn := (pts[i + 1] - pts[i]).normalized()
			nn = Vector2(-dn.y, dn.x)
		var m: Vector2
		if i == 0:
			m = nn
		elif i == n - 1:
			m = np
		else:
			m = np + nn
			if m.length() < 0.001:
				m = nn
			else:
				m = m.normalized()
				m *= 1.0 / maxf(m.dot(nn), 0.5)
		out.append(m)
	return out


static func _ribbon(buf: Buf, pts: PackedVector2Array, norms: PackedVector2Array,
		off_a: float, off_b: float, y: float, col: Color) -> void:
	for i in pts.size() - 1:
		var a0 := pts[i] + norms[i] * off_a
		var b0 := pts[i] + norms[i] * off_b
		var a1 := pts[i + 1] + norms[i + 1] * off_a
		var b1 := pts[i + 1] + norms[i + 1] * off_b
		buf.quad(_v3(a0, y), _v3(b0, y), _v3(b1, y), _v3(a1, y), UP, col)


static func _dashes(buf: Buf, pts: PackedVector2Array, junctions: Array, offset: float,
		col: Color, dash := 3.0, period := 9.0, width := 0.15) -> void:
	## Dashed line at lateral `offset` (left positive). Dashes stop 6 m before
	## and after every junction vertex so they never paint over cross streets.
	var arc := 0.0
	var junc_arcs: Array[float] = []
	var arcs: Array[float] = [0.0]
	for i in pts.size() - 1:
		arc += pts[i].distance_to(pts[i + 1])
		arcs.append(arc)
	for jv in junctions:   # JSON numbers arrive as float
		var j := int(jv)
		if j >= 0 and j < arcs.size():
			junc_arcs.append(arcs[j])
	for i in pts.size() - 1:
		var seg := pts[i + 1] - pts[i]
		var seg_len := seg.length()
		if seg_len < 0.01:
			continue
		var dir := seg / seg_len
		var nrm := Vector2(-dir.y, dir.x)
		var k := int(ceil(arcs[i] / period))
		while k * period < arcs[i + 1]:
			var s0 := maxf(k * period, arcs[i])
			var s1 := minf(k * period + dash, arcs[i + 1])
			k += 1
			if s1 - s0 < 0.3:
				continue
			var skip := false
			for ja in junc_arcs:
				if s0 < ja + 6.0 and s1 > ja - 6.0:
					skip = true
					break
			if skip:
				continue
			var p0 := pts[i] + dir * (s0 - arcs[i]) + nrm * offset
			var p1 := pts[i] + dir * (s1 - arcs[i]) + nrm * offset
			var hw := width * 0.5
			buf.quad(_v3(p0 - nrm * hw, Y_MARK), _v3(p0 + nrm * hw, Y_MARK),
				_v3(p1 + nrm * hw, Y_MARK), _v3(p1 - nrm * hw, Y_MARK), UP, col)


static func _add_road(buf: Buf, r: Dictionary, ox: float, oz: float) -> void:
	var pts := _poly(r["p"], ox, oz)
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var w: float = r.get("w", 7.0)
	var hw: String = r.get("hw", "residential")
	var lanes: int = int(r.get("l", 2))

	# footpaths / cycleways / steps: just a narrow strip
	if lanes == 0:
		_ribbon(buf, pts, norms, -w * 0.5, w * 0.5, Y_SIDEWALK + 0.01, FOOTWAY_COLOR)
		return

	if int(r.get("sw", 0)) == 1:
		_ribbon(buf, pts, norms, w * 0.5, w * 0.5 + SIDEWALK_W, Y_SIDEWALK, SIDEWALK_COLOR)
		_ribbon(buf, pts, norms, -w * 0.5 - SIDEWALK_W, -w * 0.5, Y_SIDEWALK, SIDEWALK_COLOR)

	var major := hw in ["motorway", "trunk", "primary", "secondary"]
	_ribbon(buf, pts, norms, -w * 0.5, w * 0.5, Y_ROAD, ROAD_MAJOR_COLOR if major else ROAD_COLOR)

	# markings
	var junctions: Array = r.get("j", [])
	var oneway := int(r.get("o", 0)) != 0
	if oneway:
		for k in range(1, lanes):
			_dashes(buf, pts, junctions, (float(k) - float(lanes) * 0.5) * 3.5, MARK_WHITE)
	elif lanes >= 2 and hw in ["primary", "secondary", "tertiary", "trunk", "unclassified"]:
		_dashes(buf, pts, junctions, 0.0, MARK_YELLOW, 4.0, 8.0, 0.18)
		var per_dir := int(lanes * 0.5)
		for k in range(1, per_dir):
			_dashes(buf, pts, junctions, float(k) * 3.5, MARK_WHITE)
			_dashes(buf, pts, junctions, -float(k) * 3.5, MARK_WHITE)


static func _add_rail(buf: Buf, rl: Array, ox: float, oz: float) -> void:
	var pts := _poly(rl, ox, oz)
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	_ribbon(buf, pts, norms, -1.6, 1.6, Y_SIDEWALK, Color(0.30, 0.27, 0.24))
	_ribbon(buf, pts, norms, -0.78, -0.66, Y_MARK, Color(0.6, 0.6, 0.62))
	_ribbon(buf, pts, norms, 0.66, 0.78, Y_MARK, Color(0.6, 0.6, 0.62))


static func _add_crossing(buf: Buf, c: Dictionary, ox: float, oz: float) -> void:
	## Zebra: stripes parallel to the road, repeated across its width.
	var dir := Vector2(float(c["dx"]), float(c["dz"]))
	if dir.length() < 0.1:
		return
	dir = dir.normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var pos := _v2([c["x"], c["z"]], ox, oz)
	var half: float = float(c["w"]) * 0.5
	var off := -half + 0.6
	while off < half - 0.3:
		var p := pos + nrm * off
		buf.quad(_v3(p - dir * 1.5 - nrm * 0.25, Y_MARK), _v3(p - dir * 1.5 + nrm * 0.25, Y_MARK),
			_v3(p + dir * 1.5 + nrm * 0.25, Y_MARK), _v3(p + dir * 1.5 - nrm * 0.25, Y_MARK), UP, MARK_WHITE)
		off += 1.0


# ------------------------------------------------------------------ buildings
static func _wall_color(b: Dictionary) -> Color:
	if b.has("c"):
		return Color.html(String(b["c"]))
	var idx := absi(int(b.get("i", 0))) % WALL_PALETTE.size()
	return WALL_PALETTE[idx]


static func _add_building(buf: Buf, b: Dictionary, ox: float, oz: float, detailed: bool) -> void:
	var poly := _poly(b["p"], ox, oz)
	var n := poly.size()
	if n < 3:
		return
	var h: float = b.get("h", 7.0)
	var y0: float = b.get("m", 0.0)
	var wall_col := _wall_color(b)
	var ccw := _signed_area(poly) > 0.0

	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		var d := q - p
		if d.length_squared() < 0.0001:
			continue
		var nrm := Vector3(d.y, 0.0, -d.x).normalized()
		if not ccw:
			nrm = -nrm
		buf.quad(Vector3(p.x, y0, p.y), Vector3(q.x, y0, q.y), Vector3(q.x, h, q.y),
			Vector3(p.x, h, p.y), nrm, wall_col)

	var rh: float = b.get("rh", 0.0)
	if detailed and rh > 0.0 and _add_pitched_roof(buf, poly, h, rh, String(b.get("r", "h"))):
		return
	_fill_polygon(buf, poly, h, ROOF_FLAT_COLOR)


static func _add_pitched_roof(buf: Buf, poly: PackedVector2Array, h: float, rh: float, shape: String) -> bool:
	var c := _centroid(poly)
	var interior := Vector3(c.x, h, c.y)
	var n := poly.size()
	if shape == "g" and n == 4:
		# ridge joins the midpoints of the two short edges
		var s0 := 0 if poly[0].distance_to(poly[1]) < poly[1].distance_to(poly[2]) else 1
		var p: Array[Vector2] = []
		for k in 4:
			p.append(poly[(s0 + k) % 4])
		var r0 := (p[0] + p[1]) * 0.5
		var r1 := (p[2] + p[3]) * 0.5
		var a := _v3(p[0], h)
		var b := _v3(p[1], h)
		var d := _v3(p[2], h)
		var e := _v3(p[3], h)
		var t0 := _v3(r0, h + rh)
		var t1 := _v3(r1, h + rh)
		_tri_out(buf, b, d, t1, interior, ROOF_PITCHED_COLOR)   # slope A
		_tri_out(buf, b, t1, t0, interior, ROOF_PITCHED_COLOR)
		_tri_out(buf, e, a, t0, interior, ROOF_PITCHED_COLOR)   # slope B
		_tri_out(buf, e, t0, t1, interior, ROOF_PITCHED_COLOR)
		_tri_out(buf, a, b, t0, interior, ROOF_PITCHED_COLOR)   # gable ends
		_tri_out(buf, d, e, t1, interior, ROOF_PITCHED_COLOR)
		return true
	if shape == "h" and n >= 3 and n <= 10:
		var apex := Vector3(c.x, h + rh, c.y)
		for i in n:
			_tri_out(buf, _v3(poly[i], h), _v3(poly[(i + 1) % n], h), apex, interior, ROOF_PITCHED_COLOR)
		return true
	return false


# ------------------------------------------------------------------ props
static func _add_signal(buf: Buf, s: Dictionary, ox: float, oz: float) -> void:
	## Static for now (red); stage 3 replaces this with animated lights per group.
	var dir := Vector2(float(s.get("dx", 0.0)), float(s.get("dz", 0.0)))
	var pos := _v2([s["x"], s["z"]], ox, oz)
	if dir.length() > 0.1:
		var nrm := Vector2(-dir.normalized().y, dir.normalized().x)
		pos += nrm * (float(s.get("w", 7.0)) * 0.5 + 1.2)
	var base := _v3(pos, Y_SIDEWALK)
	_box(buf, base, Vector3(0.15, 4.5, 0.15), Color(0.2, 0.2, 0.22))
	_box(buf, base + Vector3(0, 4.5, 0), Vector3(0.45, 1.2, 0.35), Color(0.1, 0.1, 0.1))
	_box(buf, base + Vector3(0, 5.3, 0), Vector3(0.3, 0.3, 0.38), Color(0.9, 0.1, 0.1))


static func _add_stop_sign(buf: Buf, s: Dictionary, ox: float, oz: float) -> void:
	var dir := Vector2(float(s.get("dx", 0.0)), float(s.get("dz", 0.0)))
	var pos := _v2([s["x"], s["z"]], ox, oz)
	if dir.length() > 0.1:
		var nrm := Vector2(-dir.normalized().y, dir.normalized().x)
		pos += nrm * (float(s.get("w", 7.0)) * 0.5 + 1.0)
	var base := _v3(pos, Y_SIDEWALK)
	_box(buf, base, Vector3(0.1, 2.2, 0.1), Color(0.6, 0.6, 0.6))
	_box(buf, base + Vector3(0, 2.2, 0), Vector3(0.7, 0.7, 0.08), Color(0.8, 0.1, 0.1))


static func _add_poi(buf: Buf, p: Dictionary, ox: float, oz: float) -> void:
	var pos := _v2([p["x"], p["z"]], ox, oz)
	var col: Color = POI_COLOR.get(String(p.get("k", "")), Color(0.9, 0.7, 0.1))
	_box(buf, Vector3(pos.x, Y_SIDEWALK, pos.y), Vector3(0.6, 6.0, 0.6), col)
