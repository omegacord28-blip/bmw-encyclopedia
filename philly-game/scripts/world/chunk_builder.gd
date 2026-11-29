class_name ChunkBuilder
extends RefCounted
## Turns one chunk's JSON (see tools/convert.py) into meshes, in two steps:
##   prepare()  - parses nothing, touches no scene objects: builds packed arrays only, so it can run
##                on a worker thread (ChunkLoader does that);
##   assemble() - main thread: creates the MeshInstances / MultiMeshes / collision from those arrays.
##
## Per chunk: 1 mesh "Ground" (5 surfaces: ground, asphalt, sidewalk, paint, water), buildings in
## hi-LOD (pitched roofs) and lo-LOD (flat) with 4 surfaces each (3 facade textures + roofs),
## props, 1-2 MultiMeshes of trees, and static collision. Fewer draw calls beat fewer polygons.

const LOD_SWITCH := 320.0   # m from chunk centre: hi-LOD below, lo-LOD above
const PROPS_RANGE := 260.0

# Heights of flat layers (m). The collision slab is at Y_ROAD; sidewalks stand 12 cm above it
# behind a sloped curb (38 deg, walkable). Roads of higher class sit a few mm higher so crossing
# ribbons never z-fight.
const Y_GROUND := 0.0
const Y_ROAD := 0.16
const CURB_W := 0.15
const CURB_H := 0.12
const Y_SIDEWALK := Y_ROAD + CURB_H
const Y_FOOT := 0.17
const Y_MARK := 0.22
const Y_TREE := 0.10
const SIDEWALK_W := 2.0
const UP := Vector3.UP

const GROUND_SURFACES := ["ground", "asphalt", "sidewalk", "paint", "water", "lamp_pool"]
const PROP_SURFACES := ["props", "lamp_head"]
const BUILDING_SURFACES := ["w0", "w1", "w2", "roof"]

const AREA_Y := {
	"residential": 0.03, "commercial": 0.03, "industrial": 0.03, "parking": 0.04, "grass": 0.04,
	"wood": 0.045, "scrub": 0.045, "sand": 0.05, "park": 0.05, "pitch": 0.06, "water": 0.07, "pool": 0.075,
}
const AREA_COLOR := {
	"residential": Color(0.56, 0.58, 0.50), "commercial": Color(0.58, 0.58, 0.58),
	"industrial": Color(0.52, 0.48, 0.44), "parking": Color(0.34, 0.34, 0.36),
	"grass": Color(0.40, 0.60, 0.30), "wood": Color(0.26, 0.44, 0.22), "scrub": Color(0.38, 0.50, 0.28),
	"sand": Color(0.82, 0.76, 0.58), "park": Color(0.34, 0.62, 0.30), "pitch": Color(0.40, 0.66, 0.36),
	"water": Color(0.18, 0.40, 0.62), "pool": Color(0.30, 0.74, 0.92),
}
const AREA_SURFACE := {"water": "water", "pool": "water"}      # parking lots use the plain ground texture
const ROAD_RANK := {
	"service": 0, "living_street": 1, "residential": 1, "unclassified": 1, "tertiary": 2,
	"tertiary_link": 2, "secondary": 3, "secondary_link": 3, "primary": 4, "primary_link": 4,
	"trunk": 5, "trunk_link": 5, "motorway": 6, "motorway_link": 6,
}
const GROUND_COLOR := Color(0.50, 0.53, 0.46)
const ROAD_COLOR := Color(0.27, 0.27, 0.29)
const ROAD_MAJOR_COLOR := Color(0.22, 0.22, 0.24)
const ROAD_CONCRETE_COLOR := Color(0.58, 0.58, 0.56)
const ROAD_DIRT_COLOR := Color(0.55, 0.45, 0.32)
const SIDEWALK_COLOR := Color(0.74, 0.74, 0.72)
const CURB_COLOR := Color(0.64, 0.64, 0.62)
const FOOTWAY_COLOR := Color(0.66, 0.62, 0.54)
const MARK_YELLOW := Color(0.92, 0.78, 0.15)
const MARK_WHITE := Color(0.92, 0.92, 0.90)
const WATER_STREAM_COLOR := Color(0.22, 0.42, 0.58)
const WALL_PALETTE := [
	Color(0.62, 0.34, 0.27), Color(0.70, 0.42, 0.31), Color(0.58, 0.30, 0.24),
	Color(0.80, 0.72, 0.58), Color(0.68, 0.68, 0.66), Color(0.52, 0.36, 0.30),
	Color(0.84, 0.78, 0.66), Color(0.66, 0.46, 0.35),
]
const GLASS_PALETTE := [
	Color(0.62, 0.72, 0.84), Color(0.55, 0.66, 0.74), Color(0.72, 0.78, 0.86), Color(0.50, 0.60, 0.70),
]
const METAL_PALETTE := [
	Color(0.72, 0.74, 0.76), Color(0.62, 0.68, 0.74), Color(0.78, 0.74, 0.66), Color(0.60, 0.62, 0.58),
]
const ROOF_FLAT_PALETTE := [
	Color(0.34, 0.34, 0.36), Color(0.42, 0.42, 0.43), Color(0.28, 0.29, 0.31), Color(0.50, 0.47, 0.44),
]
const ROOF_PITCHED_PALETTE := [
	Color(0.38, 0.26, 0.23), Color(0.30, 0.30, 0.32), Color(0.45, 0.33, 0.27), Color(0.25, 0.27, 0.30),
]
const POI_COLOR := {
	"fuel": Color(0.85, 0.15, 0.15), "pharmacy": Color(0.2, 0.8, 0.35), "hospital": Color(0.9, 0.2, 0.25),
	"clinic": Color(0.9, 0.2, 0.25), "police": Color(0.2, 0.3, 0.9), "car_repair": Color(0.2, 0.75, 0.95),
}

# set by the quality settings
static var tree_range := 260.0
static var shadows := false


## Triangle soup with normals, colours and UVs.
class Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()

	func tri(a: Vector3, b: Vector3, d: Vector3, nrm: Vector3, col: Color, ua: Vector2, ub: Vector2, ud: Vector2) -> void:
		v.append(a); v.append(b); v.append(d)
		n.append(nrm); n.append(nrm); n.append(nrm)
		c.append(col); c.append(col); c.append(col)
		uv.append(ua); uv.append(ub); uv.append(ud)

	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, nrm: Vector3, col: Color,
			ua: Vector2, ub: Vector2, ud: Vector2, ue: Vector2) -> void:
		tri(a, b, d, nrm, col, ua, ub, ud)
		tri(a, d, e, nrm, col, ua, ud, ue)

	func is_empty() -> bool:
		return v.is_empty()

	## Single-surface mesh with the plain vertex-colour material (poles, signs).
	func to_instance(node_name: String) -> MeshInstance3D:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
		mesh.surface_set_material(0, WorldMaterials.get_mat("props"))
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi

	func arrays() -> Array:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		return arr


var ox := 0.0
var oz := 0.0
var chunk_half := 125.0
var ground := {}
var hi := {}
var lo := {}
var props := {}
var col_faces := PackedVector3Array()
var water_polys: Array[PackedVector2Array] = []
var parked_data := PackedFloat32Array()
var parked_count := 0
var tree_data: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var tree_count: Array[int] = [0, 0]


# ------------------------------------------------------------------ entry points
## Pure data in, packed arrays out. Safe to call from a worker thread.
static func prepare(data: Dictionary, center: Vector3, chunk_size: float) -> Dictionary:
	var b := ChunkBuilder.new()
	b.ox = center.x
	b.oz = center.z
	b.chunk_half = chunk_size * 0.5
	for s: String in GROUND_SURFACES:
		b.ground[s] = Surf.new()
	for s: String in BUILDING_SURFACES:
		b.hi[s] = Surf.new()
		b.lo[s] = Surf.new()
	for s: String in PROP_SURFACES:
		b.props[s] = Surf.new()

	var h := chunk_size * 0.5
	var gs: Surf = b.ground["ground"]
	b._planar_quad(gs, Vector3(-h, Y_GROUND, -h), Vector3(h, Y_GROUND, -h), Vector3(h, Y_GROUND, h),
		Vector3(-h, Y_GROUND, h), GROUND_COLOR, 8.0, 8.0)

	for a: Dictionary in data.get("a", []):
		b._add_area(a)
	for wl: Dictionary in data.get("wl", []):
		b._add_water_line(wl)
	for rl: Array in data.get("rl", []):
		b._add_rail(rl)
	for r: Dictionary in data.get("r", []):
		b._add_road(r)
	for cr: Dictionary in data.get("cr", []):
		b._add_crossing(cr)
	for bd: Dictionary in data.get("b", []):
		b._add_building(bd, b.hi, true, false)
		b._add_building(bd, b.lo, false, true)
	for s: Dictionary in data.get("st", []):
		b._add_stop_sign(s)
	for p: Dictionary in data.get("poi", []):
		b._add_poi(p)
	for t: Array in data.get("tr", []):
		b._add_tree(t)

	return {
		"key": Vector2i(int(data.get("cx", 0)), int(data.get("cz", 0))),
		"ground": _finish(b.ground, GROUND_SURFACES),
		"hi": _finish(b.hi, BUILDING_SURFACES),
		"lo": _finish(b.lo, BUILDING_SURFACES),
		"props": _finish(b.props, PROP_SURFACES),
		"col": b.col_faces,
		"trees": [[b.tree_count[0], b.tree_data[0]], [b.tree_count[1], b.tree_data[1]]],
		"parked": [b.parked_count, b.parked_data],
		"water": b.water_polys,
		"roads": data.get("r", []),
		"size": chunk_size,
	}


static func _finish(dict: Dictionary, order: Array) -> Array:
	var out := []
	for s: String in order:
		var surf: Surf = dict[s]
		if not surf.is_empty():
			out.append([s, surf.arrays()])
	return out


## Main thread only.
static func assemble(prep: Dictionary, center: Vector3) -> Node3D:
	var key: Vector2i = prep["key"]
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [key.x, key.y]
	root.position = center
	var size: float = prep["size"]

	root.add_child(_mesh("Ground", prep["ground"], false))
	root.add_child(_make_collision(prep["col"], size))
	if not (prep["lo"] as Array).is_empty():
		var mh := _mesh("BuildingsHi", prep["hi"], shadows)
		mh.visibility_range_end = LOD_SWITCH
		root.add_child(mh)
		var ml := _mesh("BuildingsLo", prep["lo"], false)
		ml.visibility_range_begin = LOD_SWITCH
		root.add_child(ml)
	if not (prep["props"] as Array).is_empty():
		var mp := _mesh("Props", prep["props"], false)
		mp.visibility_range_end = PROPS_RANGE
		root.add_child(mp)
	if int(prep["parked"][0]) > 0:
		root.add_child(_parked_instances(int(prep["parked"][0]), prep["parked"][1]))
	var kind := 0
	for entry: Array in prep["trees"]:
		if int(entry[0]) > 0:
			root.add_child(_tree_instances(kind, int(entry[0]), entry[1]))
		kind += 1
	return root


static func _mesh(node_name: String, surfaces: Array, cast_shadows: bool) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for entry: Array in surfaces:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, entry[1])
		mesh.surface_set_material(mesh.get_surface_count() - 1, WorldMaterials.get_mat(entry[0]))
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _parked_instances(count: int, buf: PackedFloat32Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var pm := CarModel.parked_mesh()
	if pm.surface_get_material(0) == null:
		pm.surface_set_material(0, WorldMaterials.get_mat("parked_body"))
		pm.surface_set_material(1, WorldMaterials.get_mat("parked_trim"))
	mm.mesh = pm
	mm.instance_count = count
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ParkedCars"
	mmi.multimesh = mm
	mmi.visibility_range_end = 180.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static func _tree_instances(kind: int, count: int, buf: PackedFloat32Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var tm := TreeMeshes.get_mesh(kind)
	if tm.surface_get_material(0) == null:
		tm.surface_set_material(0, TreeMeshes.material())
	mm.mesh = tm
	mm.instance_count = count
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Trees%d" % kind
	mmi.multimesh = mm
	mmi.visibility_range_end = tree_range
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


## Static collision: one flat slab at road height + one two-sided trimesh (building walls, sidewalks
## and curbs, trunks of trees next to roads). Everything lives on physics layer 1.
static func _make_collision(faces: PackedVector3Array, chunk_size: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var slab := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(chunk_size, 1.0, chunk_size)
	slab.shape = box
	slab.position = Vector3(0.0, Y_ROAD - 0.5, 0.0)
	body.add_child(slab)
	if not faces.is_empty():
		var trimesh := ConcavePolygonShape3D.new()
		trimesh.backface_collision = true
		trimesh.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = trimesh
		body.add_child(cs)
	return body


# ------------------------------------------------------------------ helpers
func _v2(arr: Array) -> Vector2:
	return Vector2(float(arr[0]) - ox, float(arr[1]) - oz)


func _poly(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Array in arr:
		out.append(_v2(p))
	return out


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## World-space planar UV, `sx` / `sz` metres per texture repeat (tiles line up across chunks).
func _uv(p: Vector3, sx: float, sz: float) -> Vector2:
	return Vector2((p.x + ox) / sx, (p.z + oz) / sz)


func _planar_quad(s: Surf, a: Vector3, b: Vector3, d: Vector3, e: Vector3, col: Color, sx: float, sz: float) -> void:
	s.quad(a, b, d, e, UP, col, _uv(a, sx, sz), _uv(b, sx, sz), _uv(d, sx, sz), _uv(e, sx, sz))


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


static func _arcs(pts: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		out.append(out[i - 1] + pts[i].distance_to(pts[i - 1]))
	return out


func _fill_polygon(s: Surf, poly: PackedVector2Array, y: float, col: Color, sx: float, sz: float,
		collide := false) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	for i in range(0, idx.size(), 3):
		var a := _v3(poly[idx[i]], y)
		var b := _v3(poly[idx[i + 1]], y)
		var d := _v3(poly[idx[i + 2]], y)
		s.tri(a, b, d, UP, col, _uv(a, sx, sz), _uv(b, sx, sz), _uv(d, sx, sz))
		if collide:
			col_faces.append_array(PackedVector3Array([a, b, d]))


func _tri_out(s: Surf, a: Vector3, b: Vector3, d: Vector3, interior: Vector3, col: Color) -> void:
	## Triangle whose normal points away from `interior` (orientation-agnostic).
	var nrm := (b - a).cross(d - a)
	if nrm.length_squared() < 1e-8:
		return
	nrm = nrm.normalized()
	if nrm.dot((a + b + d) / 3.0 - interior) < 0.0:
		nrm = -nrm
	s.tri(a, b, d, nrm, col, _uv(a, 4.0, 4.0), _uv(b, 4.0, 4.0), _uv(d, 4.0, 4.0))


static func box_surf(s: Surf, base: Vector3, size: Vector3, col: Color) -> void:
	## Axis-aligned box standing on `base` (bottom centre); plain colour, no texture.
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	var y0 := base.y
	var y1 := base.y + size.y
	var z := Vector2.ZERO
	s.quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), UP, col, z, z, z, z)
	s.quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 0, -1), col, z, z, z, z)
	s.quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 0, 1), col, z, z, z, z)
	s.quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(-1, 0, 0), col, z, z, z, z)
	s.quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(1, 0, 0), col, z, z, z, z)


func _box_collision(base: Vector3, size: Vector3) -> void:
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	var y1 := base.y + size.y
	var c := [Vector3(x0, base.y, z0), Vector3(x1, base.y, z0), Vector3(x1, base.y, z1), Vector3(x0, base.y, z1),
		Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1)]
	for f: Array in [[4, 5, 6, 7], [0, 1, 5, 4], [3, 2, 6, 7], [0, 3, 7, 4], [1, 2, 6, 5]]:
		col_faces.append_array(PackedVector3Array([c[f[0]], c[f[1]], c[f[2]], c[f[0]], c[f[2]], c[f[3]]]))


static func _hash(a: int, b: int) -> int:
	return absi((a * 73856093) ^ (b * 19349663)) & 0x7FFFFFFF


# ------------------------------------------------------------------ areas, water, rails
func _add_area(a: Dictionary) -> void:
	var kind: String = a.get("k", "")
	if not AREA_COLOR.has(kind):
		return
	var poly := _poly(a["p"])
	if poly.size() < 3:
		return
	var surf_name: String = AREA_SURFACE.get(kind, "ground")
	var s: Surf = ground[surf_name]
	var scale := 12.0 if surf_name == "water" else 8.0
	# the converter stores a polygon in every chunk it touches; draw only the part inside this one
	var half := chunk_half + 0.5
	var inside := true
	for p in poly:
		if absf(p.x) > half or absf(p.y) > half:
			inside = false
			break
	if inside:
		_fill_polygon(s, poly, AREA_Y[kind], AREA_COLOR[kind], scale, scale)
	else:
		var rect := PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
		for piece in Geometry2D.intersect_polygons(poly, rect):
			if piece.size() >= 3 and not Geometry2D.is_polygon_clockwise(piece):
				_fill_polygon(s, piece, AREA_Y[kind], AREA_COLOR[kind], scale, scale)
			elif piece.size() >= 3:
				_fill_polygon(s, piece, AREA_Y[kind], AREA_COLOR[kind], scale, scale)
	if kind == "water":
		var world := PackedVector2Array()
		for p: Array in a["p"]:
			world.append(Vector2(float(p[0]), float(p[1])))
		water_polys.append(world)
	elif kind == "parking":
		_parking_bays(poly)


## Bay lines and parked cars in a parking lot. Stalls are 2.6 m x 5 m in back-to-back double rows with a
## 7 m aisle; the grid is anchored to the lot in WORLD coordinates, so neighbouring chunks agree. A stall
## is used only where all four corners are inside the polygon, and only by the chunk that holds its centre.
const MAX_PARKED := 160
const FILL := 55          # percent of stalls with a car


func _parking_bays(poly: PackedVector2Array) -> void:
	var o := Vector2(ox, oz)
	var wpoly := PackedVector2Array()
	for p in poly:
		wpoly.append(p + o)
	var area := absf(_signed_area(wpoly))
	if area < 180.0 or area > 25000.0:
		return
	var dir := Vector2.RIGHT
	var best := 0.0
	for i in wpoly.size():
		var d := wpoly[(i + 1) % wpoly.size()] - wpoly[i]
		if d.length() > best:
			best = d.length()
			dir = d / d.length()
	var nrm := Vector2(-dir.y, dir.x)
	var lo_u := INF
	var lo_v := INF
	for p in wpoly:
		lo_u = minf(lo_u, p.dot(dir))
		lo_v = minf(lo_v, p.dot(nrm))
	# the chunk's window in (u, v) so only stalls near it are examined
	var win_u0 := INF
	var win_u1 := -INF
	var win_v0 := INF
	var win_v1 := -INF
	for k in 4:
		var c := o + Vector2(chunk_half if k % 2 == 0 else -chunk_half, chunk_half if k < 2 else -chunk_half)
		win_u0 = minf(win_u0, c.dot(dir)); win_u1 = maxf(win_u1, c.dot(dir))
		win_v0 = minf(win_v0, c.dot(nrm)); win_v1 = maxf(win_v1, c.dot(nrm))
	var paint: Surf = ground["paint"]
	var y := AREA_Y["parking"] + 0.02
	var period := 17.0
	var v_base := lo_v + 0.5
	var u_base := lo_u + 0.8
	var k0 := maxi(int(floor((win_v0 - 10.0 - v_base) / period)), 0)
	var k1 := int(ceil((win_v1 - v_base) / period))
	var j0 := maxi(int(floor((win_u0 - u_base) / 2.6)) - 1, 0)
	var j1 := int(ceil((win_u1 - u_base) / 2.6)) + 1
	for kr in range(k0, k1 + 1):
		var row := v_base + float(kr) * period
		for half_row in 2:
			var r := row + 5.0 * float(half_row)
			for j in range(j0, j1 + 1):
				var u := u_base + 2.6 * float(j)
				var c0: Vector2 = dir * u + nrm * r
				var c1: Vector2 = dir * (u + 2.6) + nrm * r
				var c2: Vector2 = dir * (u + 2.6) + nrm * (r + 5.0)
				var c3: Vector2 = dir * u + nrm * (r + 5.0)
				var mid := (c0 + c2) * 0.5
				if absf(mid.x - ox) >= chunk_half or absf(mid.y - oz) >= chunk_half:
					continue
				if not (Geometry2D.is_point_in_polygon(c0, wpoly) and Geometry2D.is_point_in_polygon(c1, wpoly)
						and Geometry2D.is_point_in_polygon(c2, wpoly) and Geometry2D.is_point_in_polygon(c3, wpoly)):
					continue
				_flat_strip(paint, c0 - o, c3 - o, 0.1, y, MARK_WHITE)
				if not Geometry2D.is_point_in_polygon(dir * (u + 5.2) + nrm * r, wpoly):
					_flat_strip(paint, c1 - o, c2 - o, 0.1, y, MARK_WHITE)
				var h := _hash(int(mid.x * 10.0), int(mid.y * 10.0))
				if h % 100 < FILL and parked_count < MAX_PARKED:
					_add_parked_car(mid - o, nrm * (1.0 if (h >> 8) & 1 == 0 else -1.0), h)


func _add_parked_car(pos: Vector2, facing: Vector2, h: int) -> void:
	var yaw := atan2(-facing.x, -facing.y)
	var r1 := float(h & 255) / 255.0
	var r2 := float((h >> 8) & 255) / 255.0
	var r3 := float((h >> 16) & 255) / 255.0
	var sx := 0.96 + 0.08 * r1
	var sy := 0.92 + 0.3 * r2
	var sz := 0.93 + 0.14 * r3
	var cs := cos(yaw)
	var sn := sin(yaw)
	var col: Color = CarModel.PALETTE[(h >> 4) % CarModel.PALETTE.size()]
	var shade := 0.85 + 0.25 * r3
	parked_data.append_array(PackedFloat32Array([
		cs * sx, 0.0, sn * sz, pos.x,
		0.0, sy, 0.0, 0.22,
		-sn * sx, 0.0, cs * sz, pos.y,
		col.r * shade, col.g * shade, col.b * shade, 1.0]))
	parked_count += 1
	var d: Array = CarModel.DIMS[CarModel.SEDAN]
	var half := Vector3(float(d[0]) * 0.5 * sx, 0.78 * sy, float(d[2]) * 0.5 * sz)
	_obox_collision(Vector3(pos.x, 0.22 + 0.78 * sy + 0.1, pos.y), yaw, half)


## Oriented box (centre, yaw about Y, half extents) as collision triangles.
func _obox_collision(center: Vector3, yaw: float, half: Vector3) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var c: Array[Vector3] = []
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for sxx in [-1.0, 1.0]:
				c.append(center + basis * Vector3(sxx * half.x, sy * half.y, sz * half.z))
	# index = sy*4 + sz*2 + sx (each 0/1): bottom 0..3, top 4..7
	for f: Array in [[4, 5, 7, 6], [0, 1, 3, 2], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		col_faces.append_array(PackedVector3Array([c[f[0]], c[f[1]], c[f[2]], c[f[0]], c[f[2]], c[f[3]]]))


## Flat quad strip between two points at height y.
func _flat_strip(s: Surf, a: Vector2, b: Vector2, width: float, y: float, col: Color) -> void:
	var d := (b - a)
	if d.length() < 0.05:
		return
	var nrm := Vector2(-d.y, d.x).normalized() * width * 0.5
	var z := Vector2.ZERO
	s.quad(_v3(a - nrm, y), _v3(a + nrm, y), _v3(b + nrm, y), _v3(b - nrm, y), UP, col, z, z, z, z)


func _add_water_line(wl: Dictionary) -> void:
	var pts := _poly(wl["p"])
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	var w: float = wl.get("w", 2.5)
	_ribbon_uv(ground["water"], pts, norms, arcs, -w * 0.5, w * 0.5, 0.075, WATER_STREAM_COLOR, 12.0, 12.0)


func _add_rail(rl: Array) -> void:
	var pts := _poly(rl)
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	_ribbon_uv(ground["ground"], pts, norms, arcs, -1.7, 1.7, 0.10, Color(0.34, 0.31, 0.28), 6.0, 6.0)
	var paint: Surf = ground["paint"]
	_ribbon_uv(paint, pts, norms, arcs, -0.78, -0.66, 0.13, Color(0.6, 0.6, 0.62), 1.0, 1.0)
	_ribbon_uv(paint, pts, norms, arcs, 0.66, 0.78, 0.13, Color(0.6, 0.6, 0.62), 1.0, 1.0)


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


## Flat ribbon between lateral offsets off_a..off_b. UV: u = arc / us, v = offset / vs.
func _ribbon_uv(s: Surf, pts: PackedVector2Array, norms: PackedVector2Array, arcs: PackedFloat32Array,
		off_a: float, off_b: float, y: float, col: Color, us: float, vs: float, u0 := 0.0) -> void:
	for i in pts.size() - 1:
		var a0 := pts[i] + norms[i] * off_a
		var b0 := pts[i] + norms[i] * off_b
		var a1 := pts[i + 1] + norms[i + 1] * off_a
		var b1 := pts[i + 1] + norms[i + 1] * off_b
		var ua := (arcs[i] + u0) / us
		var ub := (arcs[i + 1] + u0) / us
		s.quad(_v3(a0, y), _v3(b0, y), _v3(b1, y), _v3(a1, y), UP, col,
			Vector2(ua, off_a / vs), Vector2(ua, off_b / vs), Vector2(ub, off_b / vs), Vector2(ub, off_a / vs))


## Sloped ribbon (curb faces): rises from (off_a, y_a) to (off_b, y_b). Also feeds the collision mesh.
func _slope_uv(s: Surf, pts: PackedVector2Array, norms: PackedVector2Array, arcs: PackedFloat32Array,
		off_a: float, y_a: float, off_b: float, y_b: float, col: Color, us: float, vs: float,
		u0: float, collide: bool) -> void:
	for i in pts.size() - 1:
		var a0 := _v3(pts[i] + norms[i] * off_a, y_a)
		var b0 := _v3(pts[i] + norms[i] * off_b, y_b)
		var a1 := _v3(pts[i + 1] + norms[i + 1] * off_a, y_a)
		var b1 := _v3(pts[i + 1] + norms[i + 1] * off_b, y_b)
		var nrm := (b0 - a0).cross(a1 - a0)
		if nrm.length_squared() < 1e-9:
			continue
		nrm = nrm.normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		var ua := (arcs[i] + u0) / us
		var ub := (arcs[i + 1] + u0) / us
		s.quad(a0, b0, b1, a1, nrm, col, Vector2(ua, off_a / vs), Vector2(ua, off_b / vs),
			Vector2(ub, off_b / vs), Vector2(ub, off_a / vs))
		if collide:
			col_faces.append_array(PackedVector3Array([a0, b0, b1, a0, b1, a1]))


## Points of `pts` between arc lengths s0 and s1 (ends interpolated) with their arcs.
static func _sub(pts: PackedVector2Array, arcs: PackedFloat32Array, s0: float, s1: float) -> Array:
	var op := PackedVector2Array()
	var oa := PackedFloat32Array()
	for i in pts.size() - 1:
		var a0 := arcs[i]
		var a1 := arcs[i + 1]
		var seg := a1 - a0
		if a1 <= s0 or a0 >= s1 or seg < 0.001:
			continue
		var t0 := maxf((s0 - a0) / seg, 0.0)
		var t1 := minf((s1 - a0) / seg, 1.0)
		if op.is_empty():
			op.append(pts[i].lerp(pts[i + 1], t0))
			oa.append(a0 + t0 * seg)
		op.append(pts[i].lerp(pts[i + 1], t1))
		oa.append(a0 + t1 * seg)
	return [op, oa]


func _dashes(s: Surf, pts: PackedVector2Array, junctions: Array, offset: float, col: Color, y: float,
		dash := 3.0, period := 9.0, width := 0.15) -> void:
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
	var z := Vector2.ZERO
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
			s.quad(_v3(p0 - nrm * hw, y), _v3(p0 + nrm * hw, y), _v3(p1 + nrm * hw, y), _v3(p1 - nrm * hw, y),
				UP, col, z, z, z, z)


func _add_road(r: Dictionary) -> void:
	var pts := _poly(r["p"])
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	var w: float = r.get("w", 7.0)
	var hw: String = r.get("hw", "residential")
	var lanes: int = int(r.get("l", 2))
	var srf := int(r.get("s", 0))
	var y: float = Y_ROAD + float(ROAD_RANK.get(hw, 0)) * 0.004 + (0.01 if int(r.get("br", 0)) == 1 else 0.0)

	# footpaths / cycleways / steps / tracks: just a narrow strip
	if lanes == 0:
		if srf == 2 or hw == "track":
			_ribbon_uv(ground["ground"], pts, norms, arcs, -w * 0.5, w * 0.5, Y_FOOT, ROAD_DIRT_COLOR, 8.0, 8.0)
		else:
			_ribbon_uv(ground["sidewalk"], pts, norms, arcs, -w * 0.5, w * 0.5, Y_FOOT, FOOTWAY_COLOR, 3.0, 3.0)
		return

	# sidewalks with sloped curbs where they fit (the converter cut them at side streets / driveways)
	for side in [1, -1]:
		var spans: Array = r.get("sp" if side > 0 else "sn", [])
		for i in range(0, spans.size(), 2):
			_add_sidewalk(pts, arcs, float(spans[i]), float(spans[i + 1]), float(side), w, y)
		if hw != "service" and not spans.is_empty():
			_add_lamps(pts, arcs, spans, float(side), w, y, hw, int(r.get("i", 0)))

	var major := hw in ["motorway", "trunk", "primary", "secondary"]
	if srf == 2:
		_ribbon_uv(ground["ground"], pts, norms, arcs, -w * 0.5, w * 0.5, y, ROAD_DIRT_COLOR, 8.0, 8.0)
	else:
		var col := ROAD_CONCRETE_COLOR if srf == 1 else (ROAD_MAJOR_COLOR if major else ROAD_COLOR)
		_ribbon_uv(ground["asphalt"], pts, norms, arcs, -w * 0.5, w * 0.5, y, col, 6.0, 3.5)
	if srf == 2:
		return

	# markings
	var paint: Surf = ground["paint"]
	var ym := y + 0.025
	var junctions: Array = r.get("j", [])
	var oneway := int(r.get("o", 0)) != 0
	var lane_w := clampf(w / float(maxi(lanes, 1)), 2.8, 4.2)
	if oneway:
		for k in range(1, lanes):
			_dashes(paint, pts, junctions, (float(k) - float(lanes) * 0.5) * lane_w, MARK_WHITE, ym)
	elif lanes >= 2 and hw in ["primary", "secondary", "tertiary", "trunk", "unclassified"]:
		if lanes >= 4:   # double solid centre line
			_dashes(paint, pts, junctions, 0.14, MARK_YELLOW, ym, 6.0, 6.0, 0.12)
			_dashes(paint, pts, junctions, -0.14, MARK_YELLOW, ym, 6.0, 6.0, 0.12)
		else:
			_dashes(paint, pts, junctions, 0.0, MARK_YELLOW, ym, 4.0, 8.0, 0.18)
		var per_dir := int(lanes * 0.5)
		for k in range(1, per_dir):
			_dashes(paint, pts, junctions, float(k) * lane_w, MARK_WHITE, ym)
			_dashes(paint, pts, junctions, -float(k) * lane_w, MARK_WHITE, ym)
	if hw in ["primary", "secondary", "trunk", "motorway"]:   # solid white edge lines
		_dashes(paint, pts, junctions, w * 0.5 - 0.3, MARK_WHITE, ym, 6.0, 6.0, 0.12)
		_dashes(paint, pts, junctions, -w * 0.5 + 0.3, MARK_WHITE, ym, 6.0, 6.0, 0.12)


## One sidewalk (side = +1 / -1 of the road's normal) between arc lengths s0..s1: sloped inner curb,
## textured top, sloped outer edge. All three are collision geometry.
func _add_sidewalk(pts: PackedVector2Array, arcs: PackedFloat32Array, s0: float, s1: float,
		side: float, w: float, y_road: float) -> void:
	var sub := _sub(pts, arcs, s0, s1)
	var p: PackedVector2Array = sub[0]
	if p.size() < 2:
		return
	var a: PackedFloat32Array = sub[1]
	var n := _miter_normals(p)
	var s: Surf = ground["sidewalk"]
	var e0 := side * w * 0.5
	var e1 := side * (w * 0.5 + CURB_W)
	var e2 := side * (w * 0.5 + CURB_W + SIDEWALK_W)
	var e3 := side * (w * 0.5 + 2.0 * CURB_W + SIDEWALK_W)
	_slope_uv(s, p, n, a, e0, y_road, e1, Y_SIDEWALK, CURB_COLOR, 3.0, 3.0, 0.0, true)
	for i in p.size() - 1:
		var a0 := _v3(p[i] + n[i] * e1, Y_SIDEWALK)
		var b0 := _v3(p[i] + n[i] * e2, Y_SIDEWALK)
		var a1 := _v3(p[i + 1] + n[i + 1] * e1, Y_SIDEWALK)
		var b1 := _v3(p[i + 1] + n[i + 1] * e2, Y_SIDEWALK)
		var ua := a[i] / 3.0
		var ub := a[i + 1] / 3.0
		s.quad(a0, b0, b1, a1, UP, SIDEWALK_COLOR, Vector2(ua, e1 / 3.0), Vector2(ua, e2 / 3.0),
			Vector2(ub, e2 / 3.0), Vector2(ub, e1 / 3.0))
		col_faces.append_array(PackedVector3Array([a0, b0, b1, a0, b1, a1]))
	_slope_uv(s, p, n, a, e2, Y_SIDEWALK, e3, Y_ROAD, CURB_COLOR, 3.0, 3.0, 0.0, true)


## Street lamps on the sidewalk every ~40 m (every other one per side on busy roads): a pole, a glowing
## head (night) and a soft light spot on the road under it (night).
func _add_lamps(pts: PackedVector2Array, arcs: PackedFloat32Array, spans: Array, side: float, w: float,
		y_road: float, hw: String, id: int) -> void:
	var spacing := 44.0 if hw in ["primary", "secondary", "trunk", "motorway"] else 38.0
	var phase := float(_hash(id, 11) % 100) * 0.01 * spacing + (spacing * 0.5 if side < 0.0 else 0.0)
	var s := phase
	var total := arcs[arcs.size() - 1]
	var lamp: Surf = props["lamp_head"]
	var pool: Surf = ground["lamp_pool"]
	while s < total:
		var covered := false
		for i in range(0, spans.size(), 2):
			if s >= float(spans[i]) + 1.0 and s <= float(spans[i + 1]) - 1.0:
				covered = true
				break
		if covered:
			var sub := _sub(pts, arcs, maxf(s - 0.6, 0.0), minf(s + 0.6, total))
			var sp: PackedVector2Array = sub[0]
			if sp.size() >= 2:
				var dir := (sp[sp.size() - 1] - sp[0]).normalized()
				var nrm := Vector2(-dir.y, dir.x) * side
				var c := sp[0].lerp(sp[sp.size() - 1], 0.5)
				var foot := c + nrm * (w * 0.5 + CURB_W + 0.55)
				var base := _v3(foot, Y_SIDEWALK)
				box_surf(props["props"], base, Vector3(0.12, 6.4, 0.12), Color(0.34, 0.35, 0.37))
				var head := foot - nrm * 0.9
				box_surf(lamp, Vector3(head.x, Y_SIDEWALK + 6.4, head.y), Vector3(0.55, 0.16, 0.55), Color(0.92, 0.9, 0.82))
				box_surf(props["props"], Vector3((foot.x + head.x) * 0.5, Y_SIDEWALK + 6.35, (foot.y + head.y) * 0.5),
					Vector3(0.9 * absf(nrm.x) + 0.08, 0.08, 0.9 * absf(nrm.y) + 0.08), Color(0.34, 0.35, 0.37))
				_light_spot(pool, head - nrm * 0.5, y_road + 0.035, 4.2)
		s += spacing


## Soft round light spot: a fan whose alpha fades from the centre to the rim.
func _light_spot(s: Surf, c: Vector2, y: float, radius: float) -> void:
	var n := 8
	var z := Vector2.ZERO
	var centre := Color(1, 1, 1, 0.9)
	var rim := Color(1, 1, 1, 0.0)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := c + Vector2(cos(a0), sin(a0)) * radius
		var p1 := c + Vector2(cos(a1), sin(a1)) * radius
		s.v.append(_v3(c, y)); s.v.append(_v3(p0, y)); s.v.append(_v3(p1, y))
		s.n.append(UP); s.n.append(UP); s.n.append(UP)
		s.c.append(centre); s.c.append(rim); s.c.append(rim)
		s.uv.append(z); s.uv.append(z); s.uv.append(z)


func _add_crossing(c: Dictionary) -> void:
	## Zebra: stripes parallel to the road, repeated across its width.
	var dir := Vector2(float(c["dx"]), float(c["dz"]))
	if dir.length() < 0.1:
		return
	dir = dir.normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var pos := _v2([c["x"], c["z"]])
	var half: float = float(c["w"]) * 0.5
	var off := -half + 0.6
	var paint: Surf = ground["paint"]
	var z := Vector2.ZERO
	while off < half - 0.3:
		var p := pos + nrm * off
		paint.quad(_v3(p - dir * 1.5 - nrm * 0.25, Y_MARK), _v3(p - dir * 1.5 + nrm * 0.25, Y_MARK),
			_v3(p + dir * 1.5 + nrm * 0.25, Y_MARK), _v3(p + dir * 1.5 - nrm * 0.25, Y_MARK), UP, MARK_WHITE,
			z, z, z, z)
		off += 1.0


# ------------------------------------------------------------------ buildings
static func _pick(palette: Array, id: int, salt: int) -> Color:
	return palette[_hash(id, salt) % palette.size()]


func _add_building(b: Dictionary, surfs: Dictionary, detailed: bool, collide: bool) -> void:
	var poly := _poly(b["p"])
	var n := poly.size()
	if n < 3:
		return
	var id := int(b.get("i", 0))
	var kind := int(b.get("k", 0))
	var h: float = b.get("h", 7.0)
	var y0: float = b.get("m", 0.0)
	var wall_col: Color
	if b.has("c"):
		wall_col = Color.html(String(b["c"]))
	elif kind == 1:
		wall_col = _pick(GLASS_PALETTE, id, 1)
	elif kind == 2:
		wall_col = _pick(METAL_PALETTE, id, 2)
	else:
		wall_col = _pick(WALL_PALETTE, id, 3)
	var ccw := _signed_area(poly) > 0.0
	var walls: Surf = surfs["w%d" % kind]
	var u_off := float(_hash(id, 7) % 800) * 0.01      # windows do not line up between neighbours
	var v0 := 1.0 - y0 / 6.4
	var v1 := 1.0 - h / 6.4
	var acc := u_off
	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		var d := q - p
		var seg_len := d.length()
		if seg_len < 0.01:
			continue
		var nrm := Vector3(d.y, 0.0, -d.x).normalized()
		if not ccw:
			nrm = -nrm
		var a := Vector3(p.x, y0, p.y)
		var bb := Vector3(q.x, y0, q.y)
		var c := Vector3(q.x, h, q.y)
		var e := Vector3(p.x, h, p.y)
		var u0 := acc / 8.0
		var u1 := (acc + seg_len) / 8.0
		walls.quad(a, bb, c, e, nrm, wall_col, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
		if collide:
			col_faces.append_array(PackedVector3Array([a, bb, c, a, c, e]))
		acc += seg_len

	var roof: Surf = surfs["roof"]
	var rh: float = b.get("rh", 0.0)
	if detailed and rh > 0.0 and _add_pitched_roof(roof, poly, h, rh, String(b.get("r", "h")),
			_pick(ROOF_PITCHED_PALETTE, id, 4)):
		return
	_fill_polygon(roof, poly, h, _pick(ROOF_FLAT_PALETTE, id, 5), 4.0, 4.0, collide)


func _add_pitched_roof(s: Surf, poly: PackedVector2Array, h: float, rh: float, shape: String, col: Color) -> bool:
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
		_tri_out(s, b, d, t1, interior, col)   # slope A
		_tri_out(s, b, t1, t0, interior, col)
		_tri_out(s, e, a, t0, interior, col)   # slope B
		_tri_out(s, e, t0, t1, interior, col)
		_tri_out(s, a, b, t0, interior, col)   # gable ends
		_tri_out(s, d, e, t1, interior, col)
		return true
	if shape == "h" and n >= 3 and n <= 10:
		var apex := Vector3(c.x, h + rh, c.y)
		for i in n:
			_tri_out(s, _v3(poly[i], h), _v3(poly[(i + 1) % n], h), apex, interior, col)
		return true
	return false


# ------------------------------------------------------------------ props
func _add_stop_sign(sg: Dictionary) -> void:
	var dir := Vector2(float(sg.get("dx", 0.0)), float(sg.get("dz", 0.0)))
	var pos := _v2([sg["x"], sg["z"]])
	if dir.length() > 0.1:
		var nrm := Vector2(-dir.normalized().y, dir.normalized().x)
		pos += nrm * (float(sg.get("w", 7.0)) * 0.5 + 1.2)
	var base := _v3(pos, Y_SIDEWALK)
	box_surf(props["props"], base, Vector3(0.1, 2.2, 0.1), Color(0.6, 0.6, 0.6))
	box_surf(props["props"], base + Vector3(0, 2.2, 0), Vector3(0.7, 0.7, 0.08), Color(0.8, 0.1, 0.1))


## Signposts for places the player can use (fuel, pharmacy, hospital, repair shop, police).
func _add_poi(p: Dictionary) -> void:
	var kind := String(p.get("k", ""))
	if not POI_COLOR.has(kind):
		return
	var pos := _v2([p["x"], p["z"]])
	var base := Vector3(pos.x, Y_ROAD, pos.y)
	box_surf(props["props"], base, Vector3(0.14, 5.0, 0.14), Color(0.55, 0.55, 0.58))
	box_surf(props["props"], base + Vector3(0, 5.0, 0), Vector3(1.5, 1.0, 0.1), POI_COLOR[kind])


# ------------------------------------------------------------------ trees
## [x, z, scale, kind (0 broadleaf / 1 conifer), solid]. Per-tree variety comes from a hash of its
## position, so a rebuilt chunk looks the same.
func _add_tree(t: Array) -> void:
	var x := float(t[0]) - ox
	var z := float(t[1]) - oz
	var kind := clampi(int(t[3]), 0, 1)
	var sc := float(t[2])
	var hh := _hash(int(float(t[0]) * 10.0), int(float(t[1]) * 10.0))
	var r1 := float(hh & 1023) / 1023.0
	var r2 := float((hh >> 10) & 1023) / 1023.0
	var r3 := float((hh >> 20) & 1023) / 1023.0
	var yaw := r1 * TAU
	var sxz := sc * (0.85 + 0.3 * r2)
	var cs := cos(yaw) * sxz
	var sn := sin(yaw) * sxz
	var tint := 0.82 + 0.34 * r3
	var warm := r2 * 0.12
	var buf := tree_data[kind]
	# row-major 3x4 transform: basis X, Y, Z as columns, then origin; then RGBA
	buf.append_array(PackedFloat32Array([
		cs, 0.0, sn, x,
		0.0, sc, 0.0, Y_TREE,
		-sn, 0.0, cs, z,
		tint * (1.0 + warm), tint, tint * (1.0 - warm), 1.0]))
	tree_data[kind] = buf
	tree_count[kind] += 1
	if int(t[4]) == 1:
		_box_collision(Vector3(x, Y_TREE, z), Vector3(0.5, 3.0, 0.5))
