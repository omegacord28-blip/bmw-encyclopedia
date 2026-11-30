class_name CarShape
extends RefCounted
## Procedural car bodies: a faceted, lofted body (hood, fenders, trunk, tapered nose and tail), a tapered greenhouse
## with glass inside paint pillars, wheel arches, bumpers, grille, head and tail lights, door seams, mirrors, plates;
## pickup bed, van box, police / taxi liveries. Nose is -Z, y up, ground at y = 0 (wheels: radius 0.35).
##
## Everything is emitted into categories (paint, glass, dark trim, head lights, tail lights, chrome, white) so the
## same geometry can become either a mesh with proper materials (`make_mesh`, one per driven / traffic car) or the
## shared two-surface mesh of the parked cars (`make_parked`, paint tinted per instance, trim colour from a palette
## texture). `detail` 0 leaves out the small stuff (mirrors, seams, handles).

enum Cat { PAINT, GLASS, DARK, HEAD, TAIL, CHROME, WHITE }
const CATS := 7
const TRIM_INDEX := [-1, 0, 4, 2, 3, 5, 6]          # palette texture index of each category (paint: none)
const TRIM_COLORS := [Color(0.20, 0.27, 0.34), Color(0.05, 0.05, 0.05), Color(1.0, 0.97, 0.8), Color(0.8, 0.06, 0.05),
		Color(0.07, 0.07, 0.08), Color(0.78, 0.8, 0.84), Color(0.95, 0.95, 0.95)]
const WHEEL_R := 0.35
const WHEEL_W := 0.25
const WHEEL_Y := 0.2                                  # wheel centre height in the car's frame (origin 0.15 above the road)
const CLEAR := 0.30                                   # underside height

## Per type (CarModel: 0 sedan, 1 hatch, 2 suv, 3 pickup, 4 van, 5 taxi, 6 police). `cab` = z of windshield base,
## roof front, roof rear, rear base; `wt` / `wb` = greenhouse half width (top / base) as a fraction of the body's;
## `wins` = side windows as fractions along the side face; `bed` = z where an open cargo bed starts (or 99).
const SPEC := {
	0: {"belt": 0.92, "nose": 0.70, "tail": 0.90, "roof": 1.45, "cab": [-0.62, -0.10, 0.80, 1.32],
		"wt": 0.74, "wb": 0.92, "wins": [[0.05, 0.47], [0.53, 0.95]], "bed": 99.0},
	1: {"belt": 0.92, "nose": 0.70, "tail": 0.93, "roof": 1.47, "cab": [-0.50, 0.00, 1.25, 1.84],
		"wt": 0.76, "wb": 0.92, "wins": [[0.05, 0.42], [0.48, 0.95]], "bed": 99.0},
	2: {"belt": 1.15, "nose": 0.88, "tail": 1.12, "roof": 1.83, "cab": [-0.82, -0.48, 1.98, 2.34],
		"wt": 0.80, "wb": 0.95, "wins": [[0.04, 0.34], [0.38, 0.66], [0.70, 0.96]], "bed": 99.0},
	3: {"belt": 1.10, "nose": 0.86, "tail": 1.10, "roof": 1.80, "cab": [-1.28, -0.88, 0.25, 0.42],
		"wt": 0.80, "wb": 0.94, "wins": [[0.06, 0.94]], "bed": 0.55},
	4: {"belt": 1.12, "nose": 0.82, "tail": 2.05, "roof": 2.15, "cab": [-1.86, -1.30, 2.42, 2.55],
		"wt": 0.94, "wb": 0.97, "wins": [[0.03, 0.16]], "bed": 99.0},
	5: {"belt": 0.92, "nose": 0.70, "tail": 0.90, "roof": 1.45, "cab": [-0.62, -0.10, 0.80, 1.32],
		"wt": 0.74, "wb": 0.92, "wins": [[0.05, 0.47], [0.53, 0.95]], "bed": 99.0},
	6: {"belt": 0.94, "nose": 0.72, "tail": 0.92, "roof": 1.48, "cab": [-0.72, -0.18, 0.88, 1.46],
		"wt": 0.74, "wb": 0.92, "wins": [[0.05, 0.47], [0.53, 0.95]], "bed": 99.0},
}

static var _wheel: ArrayMesh
static var _mats := {}


## Geometry buffers per category.
class Part:
	var v := PackedVector3Array()
	var n := PackedVector3Array()


class Body:
	var parts: Array[Part] = []

	func _init() -> void:
		for i in CarShape.CATS:
			parts.append(Part.new())


# ------------------------------------------------------------------ public
static func roof_y(type: int) -> float:
	return float((SPEC[type] as Dictionary)["roof"])


## z of the middle of the greenhouse (for roof signs and light bars).
static func cabin_z(type: int) -> float:
	var cab: Array = (SPEC[type] as Dictionary)["cab"]
	return (float(cab[1]) + float(cab[2])) * 0.5


static func wheel_x(type: int) -> float:
	return float(CarModel.DIMS[type][0]) * 0.5 - 0.13


## The body of a driven or traffic car: one mesh, one surface per category with a material. The paint material is
## returned in `paint_out[0]` (respray) and the tail-light material in `paint_out[1]` (a copy of its own, so the
## brake lights of one car do not light up all the others).
const TAIL_DIM := 0.5
const TAIL_BRAKE := 3.2
static func make_mesh(type: int, col: Color, paint_out: Array) -> ArrayMesh:
	var body := build(type, 1)
	var mesh := ArrayMesh.new()
	var paint := StandardMaterial3D.new()
	paint.albedo_color = col
	paint.roughness = 0.32
	paint.metallic = 0.35
	paint.metallic_specular = 0.7
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint_out.append(paint)
	var tail := _material(Cat.TAIL).duplicate() as StandardMaterial3D
	tail.emission_energy_multiplier = TAIL_DIM
	paint_out.append(tail)
	for c in CATS:
		var p: Part = body.parts[c]
		if p.v.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = p.v
		arr[Mesh.ARRAY_NORMAL] = p.n
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat: StandardMaterial3D = paint if c == Cat.PAINT else (tail if c == Cat.TAIL else _material(c))
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


## The shared mesh of parked cars: surface 0 = paint (white, tinted per instance), surface 1 = trim (u = palette
## index). Sedan proportions with a low triangle count.
static func make_parked(type: int) -> ArrayMesh:
	var body := build(type, 0)
	var mesh := ArrayMesh.new()
	var paint: Part = body.parts[Cat.PAINT]
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = paint.v
	arr[Mesh.ARRAY_NORMAL] = paint.n
	var colors := PackedColorArray()
	colors.resize(paint.v.size())
	colors.fill(Color.WHITE)
	arr[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var tv := PackedVector3Array()
	var tn := PackedVector3Array()
	var tuv := PackedVector2Array()
	for c in range(1, CATS):
		var p: Part = body.parts[c]
		tv.append_array(p.v)
		tn.append_array(p.n)
		var u := (float(TRIM_INDEX[c]) + 0.5) / 8.0
		for i in p.v.size():
			tuv.append(Vector2(u, 0.5))
	var arr2 := []
	arr2.resize(Mesh.ARRAY_MAX)
	arr2[Mesh.ARRAY_VERTEX] = tv
	arr2[Mesh.ARRAY_NORMAL] = tn
	arr2[Mesh.ARRAY_TEX_UV] = tuv
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
	return mesh


static func _material(c: int) -> StandardMaterial3D:
	if _mats.has(c):
		return _mats[c]
	var m := StandardMaterial3D.new()
	m.albedo_color = TRIM_COLORS[TRIM_INDEX[c]]
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.6
	match c:
		Cat.GLASS:
			m.roughness = 0.08
			m.metallic = 0.4
			m.metallic_specular = 0.9
		Cat.HEAD, Cat.TAIL:
			m.emission_enabled = true
			m.emission = TRIM_COLORS[TRIM_INDEX[c]]
			m.emission_energy_multiplier = 1.4
		Cat.CHROME:
			m.metallic = 0.9
			m.roughness = 0.25
	_mats[c] = m
	return m


## One wheel (tyre with a rim), axis along local Y: rotate it 90 degrees about Z to roll along the car.
static func wheel_mesh() -> ArrayMesh:
	if _wheel != null:
		return _wheel
	var tire := Part.new()
	var rim := Part.new()
	var dish := Part.new()
	var segs := 14
	var hw := WHEEL_W * 0.5
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var nm := Vector3((c0.x + c1.x) * 0.5, 0.0, (c0.y + c1.y) * 0.5).normalized()
		_tri(tire, Vector3(c0.x * WHEEL_R, -hw, c0.y * WHEEL_R), Vector3(c1.x * WHEEL_R, -hw, c1.y * WHEEL_R), Vector3(c1.x * WHEEL_R, hw, c1.y * WHEEL_R), nm)
		_tri(tire, Vector3(c0.x * WHEEL_R, -hw, c0.y * WHEEL_R), Vector3(c1.x * WHEEL_R, hw, c1.y * WHEEL_R), Vector3(c0.x * WHEEL_R, hw, c0.y * WHEEL_R), nm)
		for side in [-1.0, 1.0]:
			var y: float = hw * side
			var nn := Vector3(0.0, side, 0.0)
			_tri(tire, Vector3(c0.x * WHEEL_R, y, c0.y * WHEEL_R), Vector3(c1.x * WHEEL_R, y, c1.y * WHEEL_R), Vector3(c1.x * 0.235, y, c1.y * 0.235), nn)
			_tri(tire, Vector3(c0.x * WHEEL_R, y, c0.y * WHEEL_R), Vector3(c1.x * 0.235, y, c1.y * 0.235), Vector3(c0.x * 0.235, y, c0.y * 0.235), nn)
			var yr: float = (hw + 0.004) * side
			_tri(rim, Vector3(c0.x * 0.235, yr, c0.y * 0.235), Vector3(c1.x * 0.235, yr, c1.y * 0.235), Vector3(c1.x * 0.14, yr, c1.y * 0.14), nn)
			_tri(rim, Vector3(c0.x * 0.235, yr, c0.y * 0.235), Vector3(c1.x * 0.14, yr, c1.y * 0.14), Vector3(c0.x * 0.14, yr, c0.y * 0.14), nn)
			var yd: float = (hw + 0.008) * side
			_tri(dish, Vector3(c0.x * 0.14, yd, c0.y * 0.14), Vector3(c1.x * 0.14, yd, c1.y * 0.14), Vector3(0.0, yd, 0.0), nn)
	_wheel = ArrayMesh.new()
	var mats := [_wheel_mat(Color(0.05, 0.05, 0.05), 0.9, 0.0), _wheel_mat(Color(0.74, 0.76, 0.8), 0.3, 0.8), _wheel_mat(Color(0.22, 0.23, 0.26), 0.5, 0.6)]
	var k := 0
	for p: Part in [tire, rim, dish]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = p.v
		arr[Mesh.ARRAY_NORMAL] = p.n
		_wheel.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		_wheel.surface_set_material(k, mats[k])
		k += 1
	return _wheel


static func _wheel_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ------------------------------------------------------------------ building blocks
static func _tri(p: Part, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3) -> void:
	p.v.append(a)
	p.v.append(b)
	p.v.append(c)
	p.n.append(nrm)
	p.n.append(nrm)
	p.n.append(nrm)


## Quad a-b-c-d; its normal faces away from `ref` (a point inside the car).
static func _q(body: Body, cat: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref: Vector3) -> void:
	var nrm := (b - a).cross(c - a)
	if nrm.length_squared() < 1e-10:
		nrm = (c - a).cross(d - a)
		if nrm.length_squared() < 1e-10:
			return
	nrm = nrm.normalized()
	if nrm.dot((a + b + c + d) * 0.25 - ref) < 0.0:
		nrm = -nrm
	var p: Part = body.parts[cat]
	_tri(p, a, b, c, nrm)
	_tri(p, a, c, d, nrm)


## Point inside the quad a (bottom left), b (bottom right), c (top right), d (top left) at fractions (u, v).
static func _bil(a: Vector3, b: Vector3, c: Vector3, d: Vector3, u: float, v: float) -> Vector3:
	return a.lerp(b, u).lerp(d.lerp(c, u), v)


## A smaller quad inside a face (u0..u1 across, v0..v1 up), pushed `off` out of it.
static func _inset(body: Body, cat: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: float, u1: float,
		v0: float, v1: float, off: float, ref: Vector3) -> void:
	var nrm := (b - a).cross(c - a)
	if nrm.length_squared() < 1e-10:
		return
	nrm = nrm.normalized()
	if nrm.dot((a + b + c + d) * 0.25 - ref) < 0.0:
		nrm = -nrm
	var o := nrm * off
	_q(body, cat, _bil(a, b, c, d, u0, v0) + o, _bil(a, b, c, d, u1, v0) + o, _bil(a, b, c, d, u1, v1) + o,
		_bil(a, b, c, d, u0, v1) + o, ref)


## Thin disc standing on a vertical plane x = const (wheel arches).
static func _disc_x(body: Body, cat: int, x: float, y: float, z: float, r: float, outward: float, segs: int) -> void:
	var centre := Vector3(x, y, z)
	var nrm := Vector3(outward, 0.0, 0.0)
	var p: Part = body.parts[cat]
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var q0 := centre + Vector3(0.0, maxf(sin(a0) * r, CLEAR + 0.01 - y), cos(a0) * r)      # never below the body
		var q1 := centre + Vector3(0.0, maxf(sin(a1) * r, CLEAR + 0.01 - y), cos(a1) * r)
		_tri(p, centre, q0, q1, nrm)
		_tri(p, centre, q1, q0, nrm)


## A cheap wheel for the parked cars: a 7-sided prism with a light rim on the outer face.
static func _wheel_prism(body: Body, x: float, z: float, side: float) -> void:
	var segs := 7
	var hw := WHEEL_W * 0.5
	var p: Part = body.parts[Cat.DARK]
	var ch: Part = body.parts[Cat.CHROME]
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var q0 := Vector3(0.0, sin(a0) * WHEEL_R, cos(a0) * WHEEL_R)
		var q1 := Vector3(0.0, sin(a1) * WHEEL_R, cos(a1) * WHEEL_R)
		var o := Vector3(x, WHEEL_Y, z)
		var xo := Vector3(hw, 0.0, 0.0)
		var nm := Vector3(0.0, sin((a0 + a1) * 0.5), cos((a0 + a1) * 0.5))
		_tri(p, o + q0 - xo, o + q1 - xo, o + q1 + xo, nm)
		_tri(p, o + q0 - xo, o + q1 + xo, o + q0 + xo, nm)
		var out := Vector3(side, 0.0, 0.0)
		_tri(p, o + q0 + xo * side, o + q1 + xo * side, o + xo * side, out)
		_tri(ch, o + q0 * 0.62 + xo * side * 1.02, o + q1 * 0.62 + xo * side * 1.02, o + xo * side * 1.02, out)


static func _lerp_profile(pts: Array, z: float) -> float:
	if z <= float((pts[0] as Array)[0]):
		return float((pts[0] as Array)[1])
	for i in range(1, pts.size()):
		var a: Array = pts[i - 1]
		var b: Array = pts[i]
		if z <= float(b[0]):
			var t := (z - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
			return lerpf(float(a[1]), float(b[1]), t)
	return float((pts[pts.size() - 1] as Array)[1])


# ------------------------------------------------------------------ the car
static func build(type: int, detail: int) -> Body:
	var body := Body.new()
	var d: Array = CarModel.DIMS[type]
	var s: Dictionary = SPEC[type]
	var wmax: float = float(d[0]) * 0.5
	var L: float = d[2]
	var belt: float = s["belt"]
	var cab: Array = s["cab"]
	var z_ws: float = cab[0]
	var z_rf: float = cab[1]
	var z_rr: float = cab[2]
	var z_rb: float = cab[3]
	var bed: float = s["bed"]
	var zf := -L * 0.5
	var zr := L * 0.5
	var nose: float = s["nose"]
	var tail: float = s["tail"]
	var wz := float(d[3])
	var ref_y := 0.8

	# --- lower body: a loft of 6-point sections along z
	var top_profile := [[zf, nose], [zf + 0.14, nose + 0.07], [zf + 0.6, belt - 0.08], [z_ws, belt - 0.01], [z_rb, belt],
		[zr - 0.14, tail], [zr, tail - 0.08]]
	var zs: Array[float] = [zf, zf + 0.14, zf + 0.6, z_ws, z_rb, zr - 0.14, zr]
	if bed < 90.0:
		zs = [zf, zf + 0.14, zf + 0.6, z_ws, bed, zr - 0.14, zr]
		top_profile = [[zf, nose], [zf + 0.14, nose + 0.07], [zf + 0.6, belt - 0.08], [z_ws, belt - 0.01], [bed, belt], [zr, belt]]
	if type == 4:
		zs = [zf, zf + 0.14, zf + 0.6, z_ws, z_rb, zr - 0.14, zr]
		top_profile = [[zf, nose], [zf + 0.14, nose + 0.07], [zf + 0.6, belt - 0.12], [z_ws, belt], [z_rb, belt],
			[zr - 0.14, belt], [zr, belt - 0.05]]
	zs.sort()
	var rings: Array = []
	for z in zs:
		var dz := minf(z - zf, zr - z)
		var taper := 1.0 - 0.2 * pow(maxf(0.0, 1.0 - dz / 0.55), 1.5)
		var w := wmax * taper
		var y0 := CLEAR + 0.16 * maxf(0.0, 1.0 - dz / 0.4)
		var y1 := _lerp_profile(top_profile, z)
		var ym := y0 + (y1 - y0) * 0.42
		rings.append([
			Vector3(-w * 0.94, y0, z), Vector3(w * 0.94, y0, z), Vector3(w, ym, z),
			Vector3(w * 0.9, y1, z), Vector3(-w * 0.9, y1, z), Vector3(-w, ym, z)])
	for k in range(rings.size() - 1):
		var r0: Array = rings[k]
		var r1: Array = rings[k + 1]
		var zmid := (float((r0[0] as Vector3).z) + float((r1[0] as Vector3).z)) * 0.5
		for e in 6:
			var e2 := (e + 1) % 6
			var ref := Vector3(0.0, ref_y, zmid)
			var cat := Cat.PAINT if e != 0 else Cat.DARK                 # the underside is dark
			if e == 3 and zmid > bed and bed < 90.0:
				continue                                                    # open cargo bed: no lid
			_q(body, cat, r0[e], r0[e2], r1[e2], r1[e], ref)
	var first: Array = rings[0]
	var last: Array = rings[rings.size() - 1]
	for i in range(1, 5):
		_q(body, Cat.PAINT, first[0], first[i], first[i + 1], first[i + 1], Vector3(0.0, ref_y, 0.0))
		_q(body, Cat.PAINT, last[0], last[i], last[i + 1], last[i + 1], Vector3(0.0, ref_y, 0.0))

	# --- pickup bed: floor, inner walls, rims
	if bed < 90.0:
		var z0 := bed + 0.06
		var z1 := zr - 0.06
		var wb := wmax * 0.82
		var yf := belt - 0.30
		_q(body, Cat.DARK, Vector3(-wb, yf, z0), Vector3(wb, yf, z0), Vector3(wb, yf, z1), Vector3(-wb, yf, z1), Vector3(0, yf - 1.0, (z0 + z1) * 0.5))
		for sx in [-1.0, 1.0]:
			var x: float = wb * sx
			_q(body, Cat.DARK, Vector3(x, yf, z0), Vector3(x, yf, z1), Vector3(x, belt, z1), Vector3(x, belt, z0), Vector3(0, belt, (z0 + z1) * 0.5))
			_q(body, Cat.PAINT, Vector3(x, belt + 0.002, z0), Vector3(x, belt + 0.002, z1), Vector3(x * 1.1, belt + 0.002, z1), Vector3(x * 1.1, belt + 0.002, z0), Vector3(0, 0, (z0 + z1) * 0.5))
		_q(body, Cat.DARK, Vector3(-wb, yf, z0), Vector3(wb, yf, z0), Vector3(wb, belt, z0), Vector3(-wb, belt, z0), Vector3(0, belt, z0 + 1.0))
		_q(body, Cat.PAINT, Vector3(-wmax * 0.9, belt + 0.002, z1), Vector3(wmax * 0.9, belt + 0.002, z1), Vector3(wmax * 0.9, belt + 0.002, z1 + 0.06), Vector3(-wmax * 0.9, belt + 0.002, z1 + 0.06), Vector3(0, 0, z1))

	# --- greenhouse: paint shell with glass set in it
	var wb_c := wmax * float(s["wb"])
	var wt_c := wmax * float(s["wt"])
	var roof: float = s["roof"]
	var ref_c := Vector3(0.0, (belt + roof) * 0.5, (z_ws + z_rb) * 0.5)
	for sx in [-1.0, 1.0]:
		var bf := Vector3(wb_c * sx, belt, z_ws)
		var br := Vector3(wb_c * sx, belt, z_rb)
		var tr := Vector3(wt_c * sx, roof, z_rr)
		var tf := Vector3(wt_c * sx, roof, z_rf)
		_q(body, Cat.PAINT, bf, br, tr, tf, ref_c)
		for w: Array in s["wins"]:
			_inset(body, Cat.GLASS, bf, br, tr, tf, float(w[0]), float(w[1]), 0.12, 0.9, 0.012, ref_c)
	var wl := Vector3(-wb_c, belt, z_ws)
	var wr := Vector3(wb_c, belt, z_ws)
	var tl := Vector3(-wt_c, roof, z_rf)
	var tr2 := Vector3(wt_c, roof, z_rf)
	_q(body, Cat.PAINT, wl, wr, tr2, tl, ref_c)                                   # windshield frame
	_inset(body, Cat.GLASS, wl, wr, tr2, tl, 0.06, 0.94, 0.1, 0.9, 0.012, ref_c)
	_q(body, Cat.PAINT, Vector3(-wt_c, roof, z_rf), Vector3(wt_c, roof, z_rf), Vector3(wt_c, roof, z_rr), Vector3(-wt_c, roof, z_rr), ref_c)
	var rl := Vector3(-wb_c, belt, z_rb)
	var rr := Vector3(wb_c, belt, z_rb)
	var rtr := Vector3(wt_c, roof, z_rr)
	var rtl := Vector3(-wt_c, roof, z_rr)
	_q(body, Cat.PAINT, rl, rr, rtr, rtl, ref_c)                                  # rear window frame
	if type != 4:
		_inset(body, Cat.GLASS, rl, rr, rtr, rtl, 0.08, 0.92, 0.14, 0.88, 0.012, ref_c)
	else:
		_inset(body, Cat.GLASS, rl, rr, rtr, rtl, 0.1, 0.9, 0.55, 0.9, 0.012, ref_c)

	# --- front: grille, bumper, head lights, plate
	var wf := wmax * (1.0 - 0.2)                                                  # half width at the very nose
	var yb := CLEAR + 0.16
	var front_ref := Vector3(0.0, ref_y, zf + 1.0)
	_q(body, Cat.DARK, Vector3(-wf * 0.92, yb, zf - 0.012), Vector3(wf * 0.92, yb, zf - 0.012), Vector3(wf * 0.92, yb + 0.2, zf - 0.012), Vector3(-wf * 0.92, yb + 0.2, zf - 0.012), front_ref)
	_q(body, Cat.DARK, Vector3(-wf * 0.5, yb + 0.2, zf - 0.012), Vector3(wf * 0.5, yb + 0.2, zf - 0.012), Vector3(wf * 0.5, nose - 0.04, zf - 0.012), Vector3(-wf * 0.5, nose - 0.04, zf - 0.012), front_ref)
	_q(body, Cat.CHROME, Vector3(-wf * 0.5, nose - 0.075, zf - 0.016), Vector3(wf * 0.5, nose - 0.075, zf - 0.016), Vector3(wf * 0.5, nose - 0.04, zf - 0.016), Vector3(-wf * 0.5, nose - 0.04, zf - 0.016), front_ref)
	for sx in [-1.0, 1.0]:
		var xa: float = wf * 0.55 * sx
		var xb: float = wf * 0.93 * sx
		_q(body, Cat.HEAD, Vector3(xa, nose - 0.24, zf - 0.014), Vector3(xb, nose - 0.2, zf - 0.014), Vector3(xb, nose - 0.04, zf - 0.014), Vector3(xa, nose - 0.04, zf - 0.014), front_ref)
	_q(body, Cat.WHITE, Vector3(-0.26, yb + 0.02, zf - 0.02), Vector3(0.26, yb + 0.02, zf - 0.02), Vector3(0.26, yb + 0.16, zf - 0.02), Vector3(-0.26, yb + 0.16, zf - 0.02), front_ref)
	# --- rear: bumper, tail lights, plate
	var rear_ref := Vector3(0.0, ref_y, zr - 1.0)
	var ytop := tail - 0.08
	_q(body, Cat.DARK, Vector3(-wf * 0.92, yb, zr + 0.012), Vector3(wf * 0.92, yb, zr + 0.012), Vector3(wf * 0.92, yb + 0.2, zr + 0.012), Vector3(-wf * 0.92, yb + 0.2, zr + 0.012), rear_ref)
	for sx in [-1.0, 1.0]:
		var xa: float = wf * 0.5 * sx
		var xb: float = wf * 0.93 * sx
		_q(body, Cat.TAIL, Vector3(xa, ytop - 0.22, zr + 0.014), Vector3(xb, ytop - 0.22, zr + 0.014), Vector3(xb, ytop - 0.03, zr + 0.014), Vector3(xa, ytop - 0.03, zr + 0.014), rear_ref)
	_q(body, Cat.WHITE, Vector3(-0.26, yb + 0.24, zr + 0.02), Vector3(0.26, yb + 0.24, zr + 0.02), Vector3(0.26, yb + 0.38, zr + 0.02), Vector3(-0.26, yb + 0.38, zr + 0.02), rear_ref)

	# --- wheel arches: dark discs on the body sides behind the wheels
	var side_x := wmax * 0.965
	for sx in [-1.0, 1.0]:
		for zz in [-wz, wz]:
			_disc_x(body, Cat.DARK, side_x * sx, WHEEL_Y, zz, 0.44, sx, 12 if detail > 0 else 8)

	if type == 6:                                   # police: white doors on a black car
		for sx in [-1.0, 1.0]:
			var za := z_ws + 0.06
			var zb := z_rb - 0.1
			var wlow := wmax * 0.94
			var yl := CLEAR + 0.1
			var ymid := CLEAR + (belt - 0.01 - CLEAR) * 0.42 - 0.0
			var yt := belt - 0.04
			_q(body, Cat.WHITE, Vector3((wlow + 0.006) * sx, yl, za), Vector3((wlow + 0.006) * sx, yl, zb), Vector3((wmax + 0.006) * sx, ymid, zb), Vector3((wmax + 0.006) * sx, ymid, za), Vector3(0, ref_y, (za + zb) * 0.5))
			_q(body, Cat.WHITE, Vector3((wmax + 0.006) * sx, ymid, za), Vector3((wmax + 0.006) * sx, ymid, zb), Vector3((wmax * 0.9 + 0.006) * sx, yt, zb), Vector3((wmax * 0.9 + 0.006) * sx, yt, za), Vector3(0, ref_y, (za + zb) * 0.5))
	if detail == 0:
		for sx in [-1.0, 1.0]:
			for zz in [-wz, wz]:
				_wheel_prism(body, wheel_x(type) * sx, zz, sx)
	if detail > 0:
		# door seams, handles, mirrors
		var seam_y0 := CLEAR + 0.22
		for sx in [-1.0, 1.0]:
			var x: float = (wmax + 0.004) * sx
			var zseam: Array = [z_ws + 0.05, (z_ws + z_rb) * 0.5, z_rb - 0.1]
			if type == 3:
				zseam = [z_ws + 0.05, z_rb - 0.1]
			if type == 4:
				zseam = [z_ws + 0.05, z_rb - 0.1]
			for z in zseam:
				_q(body, Cat.DARK, Vector3(x, seam_y0, z), Vector3(x, seam_y0, z + 0.02), Vector3(x, belt - 0.02, z + 0.02), Vector3(x, belt - 0.02, z), Vector3(0, ref_y, z))
			for z in [z_ws + 0.55, (z_ws + z_rb) * 0.5 + 0.55]:
				_q(body, Cat.CHROME, Vector3(x, belt - 0.14, z), Vector3(x, belt - 0.14, z + 0.18), Vector3(x, belt - 0.1, z + 0.18), Vector3(x, belt - 0.1, z), Vector3(0, ref_y, z))
			var mx: float = (wb_c + 0.1) * sx
			var mz := z_ws + 0.22
			_q(body, Cat.DARK, Vector3(mx, belt + 0.1, mz), Vector3(mx, belt + 0.1, mz + 0.16), Vector3(mx, belt + 0.26, mz + 0.16), Vector3(mx, belt + 0.26, mz), Vector3(0, belt + 0.18, mz))
			_q(body, Cat.DARK, Vector3(mx, belt + 0.18, mz + 0.08), Vector3(wb_c * sx, belt + 0.14, mz + 0.08), Vector3(wb_c * sx, belt + 0.12, mz + 0.1), Vector3(mx, belt + 0.16, mz + 0.1), Vector3(0, belt + 0.18, mz))
	return body
