class_name PersonShape
extends RefCounted
## Procedural people (pedestrians and the player): shaped torso with shoulders, head with face, neck, hair, arms with
## hands, legs with shoes. Smooth lofted meshes with vertex colours (white = takes the instance / material colour:
## shirt, skin, hair, trousers; dark = eyes and shoes). A person is ~1.75 m tall, faces -Z, feet at y = 0.
##
## Pivots (the same for pedestrians and the player): torso centre (0, 1.16, 0), head centre (0, 1.6, 0),
## shoulders (+-0.28, 1.42, 0), hips (+-0.11, 0.87, 0); arm / hand / leg meshes hang down from their pivot.

const SEGS := 8
static var _cache := {}


static func torso() -> ArrayMesh:
	return _cached("torso", func() -> ArrayMesh:
		return _loft([
			_ring(0.31, 0.0, 0.0, 0.13, 0.09), _ring(0.27, 0.0, 0.0, 0.225, 0.115), _ring(0.15, 0.0, 0.0, 0.215, 0.13),
			_ring(-0.10, 0.0, 0.0, 0.175, 0.108), _ring(-0.31, 0.0, 0.0, 0.2, 0.118)], true))


static func head() -> ArrayMesh:
	return _cached("head", func() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_loft_into(st, [
			_ring(-0.20, 0.0, 0.0, 0.052, 0.052), _ring(-0.12, 0.0, 0.0, 0.056, 0.056),           # neck
			_ring(-0.135, 0.0, -0.01, 0.045, 0.06), _ring(-0.095, 0.0, -0.005, 0.085, 0.10), _ring(-0.03, 0.0, 0.0, 0.112, 0.125),
			_ring(0.05, 0.0, 0.0, 0.118, 0.13), _ring(0.105, 0.0, 0.005, 0.1, 0.112), _ring(0.138, 0.0, 0.005, 0.045, 0.05)], true)
		# eyes (dark) and a nose (a small wedge)
		var dark := Color(0.08, 0.06, 0.06)
		for sx in [-1.0, 1.0]:
			_quad(st, Vector3(sx * 0.03, 0.005, -0.1268), Vector3(sx * 0.065, 0.005, -0.1228), Vector3(sx * 0.065, 0.032, -0.1228), Vector3(sx * 0.03, 0.032, -0.1268), dark)
		var skin := Color(0.97, 0.93, 0.9)
		_quad(st, Vector3(-0.012, -0.045, -0.128), Vector3(0.012, -0.045, -0.128), Vector3(0.0, 0.0, -0.146), Vector3(0.0, 0.0, -0.146), skin)
		_quad(st, Vector3(-0.026, -0.052, -0.118), Vector3(0.026, -0.052, -0.118), Vector3(0.0, -0.045, -0.15), Vector3(0.0, -0.045, -0.15), skin.darkened(0.08))
		st.generate_normals()
		return st.commit())


## A cap of hair over the top and back of the head (the face stays free).
static func hair() -> ArrayMesh:
	return _cached("hair", func() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rings := [_ring(0.145, 0.0, 0.006, 0.06, 0.066), _ring(0.115, 0.0, 0.008, 0.115, 0.128), _ring(0.06, 0.0, 0.004, 0.128, 0.142),
			_ring(-0.0, 0.0, 0.01, 0.13, 0.15), _ring(-0.06, 0.0, 0.03, 0.122, 0.14)]
		for k in rings.size() - 1:
			var a: Array = rings[k]
			var b: Array = rings[k + 1]
			for i in SEGS:
				var j := (i + 1) % SEGS
				var front := (a[i] as Vector3).z < -0.04 and (a[j] as Vector3).z < -0.04
				if front and k >= 1:
					continue                                        # no hair over the face below the fringe
				_quad(st, a[i], a[j], b[j], b[i], Color.WHITE)
		_cap(st, rings[0], true, Color.WHITE)
		st.generate_normals()
		return st.commit())


## Sleeve hanging from the shoulder pivot.
static func arm() -> ArrayMesh:
	return _cached("arm", func() -> ArrayMesh:
		return _loft([_ring(0.03, 0.0, 0.0, 0.07, 0.07), _ring(-0.15, 0.0, 0.0, 0.06, 0.06), _ring(-0.30, 0.0, 0.0, 0.052, 0.052),
			_ring(-0.48, 0.0, 0.0, 0.047, 0.047), _ring(-0.56, 0.0, 0.0, 0.042, 0.042)], true))


static func hand() -> ArrayMesh:
	return _cached("hand", func() -> ArrayMesh:
		return _loft([_ring(-0.555, 0.0, 0.0, 0.035, 0.035), _ring(-0.60, 0.0, 0.0, 0.045, 0.034), _ring(-0.65, 0.0, 0.0, 0.04, 0.03),
			_ring(-0.68, 0.0, 0.0, 0.02, 0.018)], true))


## Trousers and a shoe, hanging from the hip pivot (the shoe is dark).
static func leg() -> ArrayMesh:
	return _cached("leg", func() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_loft_into(st, [_ring(0.03, 0.0, 0.0, 0.1, 0.105), _ring(-0.25, 0.0, 0.0, 0.092, 0.096), _ring(-0.45, 0.0, 0.0, 0.072, 0.076),
			_ring(-0.62, 0.0, 0.0, 0.066, 0.07), _ring(-0.79, 0.0, 0.0, 0.054, 0.056)], true)
		var shoe := Color(0.1, 0.1, 0.11)
		_loft_into(st, [_ring(-0.78, 0.0, -0.005, 0.056, 0.062), _ring(-0.83, 0.0, -0.04, 0.06, 0.1), _ring(-0.865, 0.0, -0.055, 0.06, 0.125),
			_ring(-0.87, 0.0, -0.05, 0.055, 0.115)], true, shoe)
		st.generate_normals()
		return st.commit())


# ------------------------------------------------------------------ helpers
static func _cached(key: String, build: Callable) -> ArrayMesh:
	if not _cache.has(key):
		_cache[key] = build.call()
	return _cache[key]


## One ring of the loft: height y, centre offset (cx, cz), radii (rx, rz) -> SEGS points.
static func _ring(y: float, _cx: float, cz: float, rx: float, rz: float) -> Array:
	var out := []
	for i in SEGS:
		var a := TAU * float(i) / SEGS
		out.append(Vector3(sin(a) * rx, y, cos(a) * rz + cz))
	return out


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


static func _cap(st: SurfaceTool, ring: Array, up: bool, col: Color) -> void:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	c /= ring.size()
	for i in SEGS:
		var j := (i + 1) % SEGS
		var tri: Array = [c, ring[j], ring[i]] if up else [c, ring[i], ring[j]]
		for v: Vector3 in tri:
			st.set_color(col)
			st.add_vertex(v)


static func _loft_into(st: SurfaceTool, rings: Array, caps: bool, col := Color.WHITE) -> void:
	for k in rings.size() - 1:
		var a: Array = rings[k]
		var b: Array = rings[k + 1]
		for i in SEGS:
			var j := (i + 1) % SEGS
			if (a[0] as Vector3).y < (b[0] as Vector3).y:
				_quad(st, a[j], a[i], b[i], b[j], col)
			else:
				_quad(st, a[i], a[j], b[j], b[i], col)
	if caps:
		_cap(st, rings[0], (rings[0][0] as Vector3).y > (rings[1][0] as Vector3).y, col)
		_cap(st, rings[rings.size() - 1], (rings[rings.size() - 1][0] as Vector3).y > (rings[rings.size() - 2][0] as Vector3).y, col)


static func _loft(rings: Array, caps: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_loft_into(st, rings, caps)
	st.generate_normals()
	return st.commit()
