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
const TERRAIN_LOD := 320.0  # same for the ground mesh (fine 3.9 m grid / coarse 15.6 m grid)
const PROPS_RANGE := 260.0

# Heights of layers above the ground surface (Terrain.height) in metres. The collision surface (a
# HeightMapShape3D over the same lattice) is at Y_ROAD; sidewalks stand 12 cm above it behind a sloped
# curb (38 deg, walkable). Roads of higher class sit a few mm higher so crossing ribbons never z-fight.
const Y_GROUND := 0.0
const Y_ROAD := 0.16
const CURB_W := 0.15
const CURB_H := 0.12
const Y_SIDEWALK := Y_ROAD + CURB_H
const Y_FOOT := 0.12          # footpaths and tracks lie below the road surface (Y_ROAD), so a path crossing a road never shows on the asphalt
const Y_MARK := 0.22
const Y_TREE := 0.10
const SIDEWALK_W := 2.0
const UP := Vector3.UP

# Draping: land-use patches float AREA_BASE above the fine ground mesh and are cut into triangles until
# they follow it within AREA_TOL; roads and paths are resampled every ROAD_STEP metres.
const AREA_BASE := 0.05
const AREA_TOL := 0.04
const AREA_MAX_EDGE := 40.0
const AREA_MIN_EDGE := 3.5
const ROAD_STEP := 5.0            # roads / paths are resampled at least this densely along their length ...
const ROAD_MIN_STEP := 1.5        # ... and down to this where the ground curves (deviation above ROAD_TOL)
const ROAD_TOL := 0.04
const CROSS_MAX := 0.35           # a ribbon edge never differs more than this from its centre line in height
const TINT_KINDS := ["residential", "commercial", "industrial"]    # painted into the ground colours instead
const SOFT_KINDS := ["wood", "grass", "park", "scrub"]    # ... and so are these when the patch is big
const SOFT_MIN_AREA := 2500.0                             # m2; smaller ones keep a crisp draped overlay
const DECK_THICK := 0.9           # bridge deck slab
const PARAPET_H := 0.95
const PARAPET_W := 0.35
const TUNNEL_ROOF := 1.1          # thickness of the slab over a tunnel
const TUNNEL_SIDE := 3.0          # clear width beside the road inside a tunnel (the ground is cut flat that wide)
const DECK_COLOR := Color(0.55, 0.55, 0.53)
const DECK_UNDER_COLOR := Color(0.38, 0.38, 0.37)

const GROUND_SURFACES := ["ground", "lawn", "asphalt", "sidewalk", "paint", "water", "lamp_pool"]
const PROP_SURFACES := ["props", "lamp_head"]
const BUILDING_SURFACES := ["w0", "w1", "w2", "w3", "roof", "trim"]      # w3 = house siding, trim = plain colour (doors, gables ...)

# houses (see tools/houses.py): mown front lawn, siding / brick, shingle roof
const LAWN_Y := 0.10
const LAWN_COLOR := Color(0.30, 0.56, 0.20)
const DRIVE_Y := 0.115
const CONCRETE := Color(0.66, 0.66, 0.64)
const HOUSE_SIDING_PALETTE := [
	Color(0.95, 0.90, 0.76), Color(0.66, 0.78, 0.90), Color(0.72, 0.82, 0.68), Color(0.97, 0.88, 0.60),
	Color(0.97, 0.97, 0.95), Color(0.78, 0.80, 0.84), Color(0.86, 0.76, 0.60), Color(0.82, 0.66, 0.66),
	Color(0.62, 0.70, 0.60), Color(0.90, 0.82, 0.70),
]
const HOUSE_BRICK_PALETTE := [
	Color(0.70, 0.38, 0.30), Color(0.62, 0.32, 0.25), Color(0.76, 0.48, 0.36), Color(0.58, 0.30, 0.24),
	Color(0.80, 0.62, 0.48), Color(0.66, 0.44, 0.36),
]
const SHINGLE_PALETTE := [
	Color(0.30, 0.29, 0.30), Color(0.42, 0.34, 0.30), Color(0.24, 0.25, 0.28), Color(0.36, 0.28, 0.24),
	Color(0.34, 0.38, 0.34), Color(0.48, 0.42, 0.38),
]
const DOOR_PALETTE := [
	Color(0.16, 0.22, 0.42), Color(0.50, 0.12, 0.12), Color(0.16, 0.34, 0.22), Color(0.95, 0.95, 0.93),
	Color(0.12, 0.12, 0.13), Color(0.55, 0.36, 0.20),
]

const AREA_Y := {
	"residential": 0.03, "commercial": 0.03, "industrial": 0.03, "parking": 0.04, "grass": 0.04,
	"wood": 0.045, "scrub": 0.045, "sand": 0.05, "park": 0.05, "pitch": 0.06, "water": 0.07, "pool": 0.075,
}
const AREA_COLOR := {
	"residential": Color(0.36, 0.54, 0.29), "commercial": Color(0.58, 0.58, 0.58),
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
const GROUND_COLOR := Color(0.42, 0.57, 0.33)        # untagged ground is grass
const ROAD_COLOR := Color(0.27, 0.27, 0.29)
const ROAD_MAJOR_COLOR := Color(0.22, 0.22, 0.24)
const ROAD_CONCRETE_COLOR := Color(0.58, 0.58, 0.56)
const ROAD_DIRT_COLOR := Color(0.55, 0.45, 0.32)
const SIDEWALK_COLOR := Color(0.60, 0.60, 0.59)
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
static var occluders := true             # occlusion culling by big boxy buildings (Quality: medium and high)

# Occluders (stage 23): a big, nearly rectangular building hides what is behind it from the renderer. The box is the
# footprint's rectangle shrunk by OCC_INSET and cut short of the roof, so it is always inside the real walls.
const OCC_MIN_AREA := 140.0
const OCC_MIN_H := 5.0
const OCC_MAX := 160
const OCC_INSET := 0.6
const OCC_FILL := 0.9                    # the footprint must fill this much of its bounding rectangle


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
var parked_boxes := PackedFloat32Array()       # per parked car: centre xyz, yaw, half extents xyz (collision, one shape each)
var parked_count := 0
var occ_verts := PackedVector3Array()
var occ_idx := PackedInt32Array()
var tree_data: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
var tree_count: Array[int] = [0, 0, 0, 0]
var grid := PackedFloat32Array()         # this chunk's ground lattice (65 x 65), water / tunnels carved in
var base_col := PackedColorArray()       # ground colour per lattice point (land-use tint)
var _tc := {}                            # Vector2i -> terrain tile (this builder's own cache, lock free)
var _tsize := 250.0


# ------------------------------------------------------------------ entry points
## Pure data in, packed arrays out. Safe to call from a worker thread.
static func prepare(data: Dictionary, center: Vector3, chunk_size: float) -> Dictionary:
	var b := ChunkBuilder.new()
	b.ox = center.x
	b.oz = center.z
	b.chunk_half = chunk_size * 0.5
	b._tsize = chunk_size
	for s: String in GROUND_SURFACES:
		b.ground[s] = Surf.new()
	for s: String in BUILDING_SURFACES:
		b.hi[s] = Surf.new()
		b.lo[s] = Surf.new()
	for s: String in PROP_SURFACES:
		b.props[s] = Surf.new()

	var key := Vector2i(int(data.get("cx", 0)), int(data.get("cz", 0)))
	b._prepare_terrain(key, data)

	for a: Dictionary in data.get("a", []):
		b._add_area(a)
	for wl: Dictionary in data.get("wl", []):
		b._add_water_line(wl)
	for rl: Variant in data.get("rl", []):
		b._add_rail(rl)
	for r: Dictionary in data.get("r", []):
		b._add_road(r)
	for tn: Dictionary in data.get("tn", []):
		b._add_tunnel(tn)
	for cr: Dictionary in data.get("cr", []):
		b._add_crossing(cr)
	for bd: Dictionary in data.get("b", []):
		b._add_building(bd, b.hi, true, false)
		b._add_building(bd, b.lo, false, true)
	for s: Dictionary in data.get("st", []):
		b._add_stop_sign(s)
	StreetObjects.add_all(b, data)
	b._add_occluders(data)
	for p: Dictionary in data.get("poi", []):
		b._add_poi(p)
	for t: Array in data.get("tr", []):
		b._add_tree(t)

	var hmap := b.grid.duplicate()
	for k in hmap.size():
		hmap[k] += Y_ROAD
	var centre := Vector2(center.x, center.z)
	return {
		"key": key,
		"terrain": {
			"hi": TerrainMesh.fine(b.grid, b.base_col, centre, chunk_size),
			"lo": TerrainMesh.coarse(b.grid, b.base_col, centre, chunk_size),
			"hmap": hmap,
		},
		"ground": _finish(b.ground, GROUND_SURFACES),
		"hi": _finish(b.hi, BUILDING_SURFACES),
		"lo": _finish(b.lo, BUILDING_SURFACES),
		"props": _finish(b.props, PROP_SURFACES),
		"col": b.col_faces,
		"trees": [[b.tree_count[0], b.tree_data[0]], [b.tree_count[1], b.tree_data[1]], [b.tree_count[2], b.tree_data[2]], [b.tree_count[3], b.tree_data[3]]],
		"parked": [b.parked_count, b.parked_data, b.parked_boxes],
		"water": b.water_polys,
		"occluder": [b.occ_verts, b.occ_idx],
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

	var terr: Dictionary = prep["terrain"]
	var th := _terrain_node("TerrainHi", terr["hi"], shadows)
	th.visibility_range_end = TERRAIN_LOD
	root.add_child(th)
	var tl := _terrain_node("TerrainLo", terr["lo"], false)
	tl.visibility_range_begin = TERRAIN_LOD
	root.add_child(tl)
	root.add_child(_mesh("Ground", prep["ground"], false))
	root.add_child(_make_collision(prep["col"], terr["hmap"], size))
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
	var occ: Array = prep.get("occluder", [])
	if occ.size() == 2 and not (occ[1] as PackedInt32Array).is_empty():
		var ao := ArrayOccluder3D.new()
		ao.set_arrays(occ[0], occ[1])
		var oi := OccluderInstance3D.new()
		oi.name = "Occluder"
		oi.occluder = ao
		oi.visible = occluders
		root.add_child(oi)
	if int(prep["parked"][0]) > 0:
		root.add_child(_parked_instances(int(prep["parked"][0]), prep["parked"][1]))
		root.add_child(_parked_body(prep["parked"][2]))
	var kind := 0
	for entry: Array in prep["trees"]:
		if int(entry[0]) > 0:
			root.add_child(_tree_instances(kind, int(entry[0]), entry[1]))
		kind += 1
	return root


## Boxes for the occluder of this chunk (chunk-local coordinates, like every other vertex).
func _add_occluders(data: Dictionary) -> void:
	var count := 0
	for bd: Dictionary in data.get("b", []):
		if count >= OCC_MAX:
			break
		if bd.has("m"):                                  # parts that start above the ground
			continue
		var h := float(bd.get("h", 7.0))
		if h < OCC_MIN_H:
			continue
		var poly := _poly(bd["p"])
		if poly.size() < 3:
			continue
		var area := absf(_signed_area(poly))
		if area < OCC_MIN_AREA:
			continue
		var rect := _min_rect(poly)
		if area < OCC_FILL * float(rect["area"]):         # L / U shaped: the box would be bigger than the building
			continue
		var la := float(rect["la"]) - OCC_INSET
		var lb := float(rect["lb"]) - OCC_INSET
		if la < 2.0 or lb < 2.0:
			continue
		var c: Vector2 = rect["c"]
		var a: Vector2 = rect["a"]
		var e := Vector2(-a.y, a.x)
		var y0 := INF
		var gsum := 0.0
		for p in poly:
			var g := _ty(p)
			y0 = minf(y0, g)
			gsum += g
		var top := gsum / float(poly.size()) + h - 0.4
		y0 += 0.6
		if top - y0 < 2.0:
			continue
		var base := occ_verts.size()
		for sy in [0, 1]:
			for sa in [-1.0, 1.0]:
				for sb in [-1.0, 1.0]:
					var q: Vector2 = c + a * (la * sa) + e * (lb * sb)
					occ_verts.append(Vector3(q.x, y0 if sy == 0 else top, q.y))
		# vertex index = sy * 4 + sa_i * 2 + sb_i (each 0 / 1); both windings so the box occludes from outside either way
		for f: Array in [[4, 5, 7, 6], [0, 2, 3, 1], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]:
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				occ_idx.append(base + int(f[tri[0]]))
				occ_idx.append(base + int(f[tri[1]]))
				occ_idx.append(base + int(f[tri[2]]))
		count += 1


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


## Collision of the parked cars: a StaticBody3D with one BoxShape3D child per car, in instance order
## (ChunkLoader.take_parked disables the child of a car that has been driven away).
static func _parked_body(boxes: PackedFloat32Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "ParkedBoxes"
	for k in boxes.size() / 7:
		var o := k * 7
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(boxes[o + 4], boxes[o + 5], boxes[o + 6]) * 2.0
		cs.shape = box
		cs.transform = Transform3D(Basis(Vector3.UP, boxes[o + 3]), Vector3(boxes[o], boxes[o + 1], boxes[o + 2]))
		body.add_child(cs)
	return body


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


static func _terrain_node(node_name: String, arrays: Array, cast_shadows: bool) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, WorldMaterials.get_mat("ground"))
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Static collision: a HeightMapShape3D over the chunk's ground lattice (surface Y_ROAD above the drawn
## ground) + one two-sided trimesh (building walls, sidewalks and curbs, bridge decks, tunnel roofs,
## trunks of trees next to roads). Everything lives on physics layer 1.
static func _make_collision(faces: PackedVector3Array, hmap: PackedFloat32Array, chunk_size: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var surface := CollisionShape3D.new()
	var hs := HeightMapShape3D.new()
	hs.map_width = Terrain.N
	hs.map_depth = Terrain.N
	hs.map_data = hmap
	surface.shape = hs
	var cell := chunk_size / float(Terrain.CELLS)
	surface.scale = Vector3(cell, 1.0, cell)
	body.add_child(surface)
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


# ------------------------------------------------------------------ terrain
## Ground height at a chunk-local xz position (real elevation, world y).
func _ty(p: Vector2) -> float:
	if not Terrain.enabled:
		return 0.0
	var x := p.x + ox
	var z := p.y + oz
	var key := Vector2i(floori(x / _tsize), floori(z / _tsize))
	var t: Variant = _tc.get(key)
	if t == null:
		if not Terrain.has_tile(key):
			return Terrain.height(x, z)          # beyond the mapped area: the edge height
		t = Terrain.tile(key)
		_tc[key] = t
	return Terrain.sample(t, (x - key.x * _tsize) / Terrain.cell, (z - key.y * _tsize) / Terrain.cell)


func _vt(p: Vector2, off: float) -> Vector3:
	return Vector3(p.x, _ty(p) + off, p.y)


## This chunk's ground lattice: heights (lake / river beds and tunnel cuts are already baked into the
## tiles by tools/convert.py) and the land-use tint of every lattice point.
func _prepare_terrain(key: Vector2i, data: Dictionary) -> void:
	var n := Terrain.N
	grid = Terrain.tile(key).duplicate()
	base_col.resize(n * n)
	base_col.fill(GROUND_COLOR)
	var cell := _tsize / float(Terrain.CELLS)
	for a: Dictionary in data.get("a", []):
		var kind: String = a.get("k", "")
		if not (kind in TINT_KINDS or kind in SOFT_KINDS):
			continue
		var poly := _poly(a["p"])
		if poly.size() < 3 or not _is_tinted(kind, poly):
			continue
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		var i0 := maxi(int(floor((r.position.x + chunk_half) / cell)), 0)
		var i1 := mini(int(ceil((r.end.x + chunk_half) / cell)), n - 1)
		var j0 := maxi(int(floor((r.position.y + chunk_half) / cell)), 0)
		var j1 := mini(int(ceil((r.end.y + chunk_half) / cell)), n - 1)
		var col: Color = AREA_COLOR[kind]
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				if Geometry2D.is_point_in_polygon(Vector2(-chunk_half + i * cell, -chunk_half + j * cell), poly):
					base_col[j * n + i] = col


## Land use that is painted into the ground colours instead of being a separate overlay: the broad
## kinds always, big woods / lawns / parks too (their edges are hidden by trees anyway).
static func _is_tinted(kind: String, poly: PackedVector2Array) -> bool:
	return kind in TINT_KINDS or (kind in SOFT_KINDS and absf(_signed_area(poly)) >= SOFT_MIN_AREA)


## Up-facing unit normal of the quad a-b-c-d (cyclic order).
static func _qn(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> Vector3:
	var nrm := (c - a).cross(d - b)
	if nrm.length_squared() < 1e-9:
		return UP
	if nrm.y < 0.0:
		nrm = -nrm
	return nrm.normalized()


## Flat-coloured quad (cyclic corners, chunk-local xz) lying `off` above the ground.
func _quad_d(s: Surf, a: Vector2, b: Vector2, c: Vector2, d: Vector2, off: float, col: Color) -> void:
	var va := _vt(a, off)
	var vb := _vt(b, off)
	var vc := _vt(c, off)
	var vd := _vt(d, off)
	var z := Vector2.ZERO
	s.quad(va, vb, vc, vd, _qn(va, vb, vc, vd), col, z, z, z, z)


## Polygon lying `off` above the ground: triangles are cut until they follow the terrain.
func _fill_draped(s: Surf, poly: PackedVector2Array, off: float, col: Color, sx: float, sz: float) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	for i in range(0, idx.size(), 3):
		_tri_draped(s, poly[idx[i]], poly[idx[i + 1]], poly[idx[i + 2]], off, col, sx, sz, 0)


func _tri_draped(s: Surf, a: Vector2, b: Vector2, c: Vector2, off: float, col: Color, sx: float, sz: float,
		depth: int) -> void:
	var lab := a.distance_squared_to(b)
	var lbc := b.distance_squared_to(c)
	var lca := c.distance_squared_to(a)
	var longest := maxf(lab, maxf(lbc, lca))
	var ha := _ty(a)
	var hb := _ty(b)
	var hc := _ty(c)
	if depth < 9 and longest > AREA_MIN_EDGE * AREA_MIN_EDGE:
		var split := longest > AREA_MAX_EDGE * AREA_MAX_EDGE
		if not split and Terrain.enabled:
			var dev := absf(_ty((a + b + c) / 3.0) - (ha + hb + hc) / 3.0)
			dev = maxf(dev, absf(_ty((a + b) * 0.5) - (ha + hb) * 0.5))
			dev = maxf(dev, absf(_ty((b + c) * 0.5) - (hb + hc) * 0.5))
			dev = maxf(dev, absf(_ty((c + a) * 0.5) - (hc + ha) * 0.5))
			split = dev > AREA_TOL
		if split:
			if lab >= lbc and lab >= lca:
				var m := (a + b) * 0.5
				_tri_draped(s, a, m, c, off, col, sx, sz, depth + 1)
				_tri_draped(s, m, b, c, off, col, sx, sz, depth + 1)
			elif lbc >= lca:
				var m := (b + c) * 0.5
				_tri_draped(s, b, m, a, off, col, sx, sz, depth + 1)
				_tri_draped(s, m, c, a, off, col, sx, sz, depth + 1)
			else:
				var m := (c + a) * 0.5
				_tri_draped(s, c, m, b, off, col, sx, sz, depth + 1)
				_tri_draped(s, m, a, b, off, col, sx, sz, depth + 1)
			return
	var va := Vector3(a.x, ha + off, a.y)
	var vb := Vector3(b.x, hb + off, b.y)
	var vc := Vector3(c.x, hc + off, c.y)
	var nrm := (vb - va).cross(vc - va)
	if nrm.length_squared() < 1e-9:
		return
	nrm = nrm.normalized()
	if nrm.y < 0.0:
		nrm = -nrm
	s.tri(va, vb, vc, nrm, col, _uv(va, sx, sz), _uv(vb, sx, sz), _uv(vc, sx, sz))


## Like _densify for a line that follows the ground: gaps are halved while longer than ROAD_STEP, and
## while the ground between two points deviates more than ROAD_TOL from the straight line (down to
## ROAD_MIN_STEP). {"p", "z" (empty), "map"}.
func _densify_ground(pts: PackedVector2Array) -> Dictionary:
	var out := PackedVector2Array()
	var map := PackedInt32Array()
	for i in pts.size():
		if i > 0:
			_split_seg(out, pts[i - 1], _ty(pts[i - 1]), pts[i], _ty(pts[i]), 0)
		map.append(out.size())
		out.append(pts[i])
	return {"p": out, "z": PackedFloat32Array(), "map": map}


func _split_seg(out: PackedVector2Array, a: Vector2, ha: float, b: Vector2, hb: float, depth: int) -> void:
	var d := a.distance_to(b)
	if d <= ROAD_MIN_STEP or depth > 7:
		return
	var m := (a + b) * 0.5
	var hm := _ty(m)
	if d > ROAD_STEP or absf(hm - (ha + hb) * 0.5) > ROAD_TOL:
		_split_seg(out, a, ha, m, hm, depth + 1)
		out.append(m)
		_split_seg(out, m, hm, b, hb, depth + 1)


## Resamples a polyline so no gap exceeds `step`; the original vertices stay (map[i] = new index of
## original vertex i). `zs` (optional, one per vertex) is interpolated alongside.
static func _densify(pts: PackedVector2Array, zs: PackedFloat32Array, step: float) -> Dictionary:
	var has_z := zs.size() == pts.size()
	var out := PackedVector2Array()
	var oz := PackedFloat32Array()
	var map := PackedInt32Array()
	for i in pts.size():
		if i > 0:
			var a := pts[i - 1]
			var b := pts[i]
			var n := int(ceil(a.distance_to(b) / step))
			for k in range(1, n):
				var t := float(k) / float(n)
				out.append(a.lerp(b, t))
				if has_z:
					oz.append(lerpf(zs[i - 1], zs[i], t))
		map.append(out.size())
		out.append(pts[i])
		if has_z:
			oz.append(zs[i])
	return {"p": out, "z": oz, "map": map}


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
	if _is_tinted(kind, poly):
		return             # painted into the ground colours (see _prepare_terrain)
	var surf_name: String = AREA_SURFACE.get(kind, "ground")
	var s: Surf = ground[surf_name]
	var scale := 12.0 if surf_name == "water" else 8.0
	# lakes and rivers: a flat sheet at the surface level the converter measured (the ground below is carved)
	var flat_y := float(a["wy"]) if (kind == "water" and a.has("wy") and Terrain.enabled) else NAN
	# the converter stores a polygon in every chunk it touches; draw only the part inside this one
	var half := chunk_half + 0.5
	var inside := true
	for p in poly:
		if absf(p.x) > half or absf(p.y) > half:
			inside = false
			break
	if inside:
		_paint_area(s, poly, kind, scale, flat_y)
	else:
		var rect := PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
		for piece in Geometry2D.intersect_polygons(poly, rect):
			if piece.size() >= 3:
				_paint_area(s, piece, kind, scale, flat_y)
	if kind == "water":
		var world := PackedVector2Array()
		for p: Array in a["p"]:
			world.append(Vector2(float(p[0]), float(p[1])))
		water_polys.append(world)
	elif kind == "parking":
		_parking_bays(poly)


func _paint_area(s: Surf, piece: PackedVector2Array, kind: String, scale: float, flat_y: float) -> void:
	if is_nan(flat_y):
		_fill_draped(s, piece, AREA_BASE + float(AREA_Y[kind]), AREA_COLOR[kind], scale, scale)
	else:
		_fill_polygon(s, piece, flat_y, AREA_COLOR[kind], scale, scale)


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
	var y := AREA_BASE + float(AREA_Y["parking"]) + 0.035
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
	var y := _ty(pos) + 0.22
	parked_data.append_array(PackedFloat32Array([
		cs * sx, 0.0, sn * sz, pos.x,
		0.0, sy, 0.0, y,
		-sn * sx, 0.0, cs * sz, pos.y,
		col.r * shade, col.g * shade, col.b * shade, 1.0]))
	parked_count += 1
	var d: Array = CarModel.DIMS[CarModel.SEDAN]
	var half := Vector3(float(d[0]) * 0.5 * sx, 0.78 * sy, float(d[2]) * 0.5 * sz)
	# one box shape per car (not part of the chunk's trimesh) so a car you take can be switched off
	parked_boxes.append_array(PackedFloat32Array([pos.x, y + 0.78 * sy + 0.1, pos.y, yaw, half.x, half.y, half.z]))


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


## Quad strip between two points, `off` above the ground.
func _flat_strip(s: Surf, a: Vector2, b: Vector2, width: float, off: float, col: Color) -> void:
	var d := (b - a)
	if d.length() < 0.05:
		return
	var nrm := Vector2(-d.y, d.x).normalized() * width * 0.5
	_quad_d(s, a - nrm, a + nrm, b + nrm, b - nrm, off, col)


func _add_water_line(wl: Dictionary) -> void:
	var dense := _densify_ground(_poly(wl["p"]))
	var pts: PackedVector2Array = dense["p"]
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	var w: float = wl.get("w", 2.5)
	_ribbon_uv(ground["water"], pts, norms, arcs, -w * 0.5, w * 0.5, AREA_BASE + 0.075, WATER_STREAM_COLOR, 12.0, 12.0)


## Railway: `rl` is a polyline [[x, z], ...] or, on bridges, {"p": polyline, "z": height per vertex}.
func _add_rail(rl: Variant) -> void:
	var zs := PackedFloat32Array()
	var raw: Array = []
	if rl is Dictionary:
		raw = rl["p"]
		for z in rl.get("z", []):
			zs.append(float(z))
	else:
		raw = rl
	var dense := _densify(_poly(raw), zs, ROAD_STEP) if not zs.is_empty() else _densify_ground(_poly(raw))
	var pts: PackedVector2Array = dense["p"]
	var dz: PackedFloat32Array = dense["z"]
	if pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	_ribbon_uv(ground["ground"], pts, norms, arcs, -1.7, 1.7, 0.10, Color(0.34, 0.31, 0.28), 6.0, 6.0, 0.0, dz)
	var paint: Surf = ground["paint"]
	_ribbon_uv(paint, pts, norms, arcs, -0.78, -0.66, 0.13, Color(0.6, 0.6, 0.62), 1.0, 1.0, 0.0, dz)
	_ribbon_uv(paint, pts, norms, arcs, 0.66, 0.78, 0.13, Color(0.6, 0.6, 0.62), 1.0, 1.0, 0.0, dz)
	if not dz.is_empty():
		_add_deck(pts, dz, 3.6, 0.0, false)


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


## Ribbon between lateral offsets off_a..off_b lying `yo` above the ground, or above the deck line `zs`
## (one height per vertex) on bridges and in tunnels. UV: u = arc / us, v = offset / vs.
func _ribbon_uv(s: Surf, pts: PackedVector2Array, norms: PackedVector2Array, arcs: PackedFloat32Array,
		off_a: float, off_b: float, yo: float, col: Color, us: float, vs: float, u0 := 0.0,
		zs := PackedFloat32Array()) -> void:
	var has_z := zs.size() == pts.size()
	var pa := PackedVector3Array()
	var pb := PackedVector3Array()
	for i in pts.size():
		var a := pts[i] + norms[i] * off_a
		var b := pts[i] + norms[i] * off_b
		if has_z:
			pa.append(Vector3(a.x, zs[i] + yo, a.y))
			pb.append(Vector3(b.x, zs[i] + yo, b.y))
		else:
			# the edges follow the ground across the road, but a steep bank beside it must not drag them up
			var yc := _ty(pts[i])
			pa.append(Vector3(a.x, clampf(_ty(a), yc - CROSS_MAX, yc + CROSS_MAX) + yo, a.y))
			pb.append(Vector3(b.x, clampf(_ty(b), yc - CROSS_MAX, yc + CROSS_MAX) + yo, b.y))
	for i in pts.size() - 1:
		var ua := (arcs[i] + u0) / us
		var ub := (arcs[i + 1] + u0) / us
		s.quad(pa[i], pb[i], pb[i + 1], pa[i + 1], _qn(pa[i], pb[i], pb[i + 1], pa[i + 1]), col,
			Vector2(ua, off_a / vs), Vector2(ua, off_b / vs), Vector2(ub, off_b / vs), Vector2(ub, off_a / vs))


## Sloped ribbon (curb faces): rises from (off_a, ya[i]) to (off_b, yb[i]) at every vertex i.
## Also feeds the collision mesh.
func _slope_arr(s: Surf, pts: PackedVector2Array, norms: PackedVector2Array, arcs: PackedFloat32Array,
		off_a: float, ya: PackedFloat32Array, off_b: float, yb: PackedFloat32Array, col: Color, us: float,
		vs: float, u0: float, collide: bool) -> void:
	for i in pts.size() - 1:
		var a0 := _v3(pts[i] + norms[i] * off_a, ya[i])
		var b0 := _v3(pts[i] + norms[i] * off_b, yb[i])
		var a1 := _v3(pts[i + 1] + norms[i + 1] * off_a, ya[i + 1])
		var b1 := _v3(pts[i + 1] + norms[i + 1] * off_b, yb[i + 1])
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
		dash := 3.0, period := 9.0, width := 0.15, zs := PackedFloat32Array()) -> void:
	## Dashed line at lateral `offset` (left positive), `y` above the ground (or the deck line `zs`).
	## Dashes stop 6 m before and after every junction vertex so they never paint over cross streets.
	var has_z := zs.size() == pts.size()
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
			if has_z:
				var y0 := lerpf(zs[i], zs[i + 1], (s0 - arcs[i]) / seg_len) + y
				var y1 := lerpf(zs[i], zs[i + 1], (s1 - arcs[i]) / seg_len) + y
				var va := _v3(p0 - nrm * hw, y0)
				var vb := _v3(p0 + nrm * hw, y0)
				var vc := _v3(p1 + nrm * hw, y1)
				var vd := _v3(p1 - nrm * hw, y1)
				s.quad(va, vb, vc, vd, _qn(va, vb, vc, vd), col, z, z, z, z)
			else:
				_quad_d(s, p0 - nrm * hw, p0 + nrm * hw, p1 + nrm * hw, p1 - nrm * hw, y, col)


func _add_road(r: Dictionary) -> void:
	# structure: 1 = bridge (deck follows "z", the straight line between the abutments),
	# 2 = tunnel (road floor follows "z"); otherwise the road lies on the ground
	var st := int(r.get("st", 0))
	var zs_in := PackedFloat32Array()
	if st != 0:
		for z in r.get("z", []):
			zs_in.append(float(z))
	var dense := _densify(_poly(r["p"]), zs_in, ROAD_STEP) if st != 0 else _densify_ground(_poly(r["p"]))
	var pts: PackedVector2Array = dense["p"]
	if pts.size() < 2:
		return
	var dz: PackedFloat32Array = dense["z"]
	var jmap: PackedInt32Array = dense["map"]
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	var w: float = r.get("w", 7.0)
	var hw: String = r.get("hw", "residential")
	var lanes: int = int(r.get("l", 2))
	var srf := int(r.get("s", 0))
	var y: float = Y_ROAD + float(ROAD_RANK.get(hw, 0)) * 0.004 + (0.01 if int(r.get("br", 0)) == 1 else 0.0)

	# footpaths / cycleways / steps / tracks: just a narrow strip
	if lanes == 0:
		if hw == "steps":
			StreetObjects.build_steps(self, pts, arcs, maxf(w, 1.2))
			if st == 1:
				_add_deck(pts, dz, w, Y_FOOT, true)
			return
		if srf == 2 or hw == "track":
			_ribbon_uv(ground["ground"], pts, norms, arcs, -w * 0.5, w * 0.5, Y_FOOT, ROAD_DIRT_COLOR, 8.0, 8.0, 0.0, dz)
		else:
			_ribbon_uv(ground["sidewalk"], pts, norms, arcs, -w * 0.5, w * 0.5, Y_FOOT, FOOTWAY_COLOR, 3.0, 3.0, 0.0, dz)
		if st == 1:
			_add_deck(pts, dz, w, Y_FOOT, true)
		return

	# sidewalks with sloped curbs where they fit (the converter cut them at side streets / driveways)
	if st == 0:
		for side in [1, -1]:
			var spans: Array = r.get("sp" if side > 0 else "sn", [])
			for i in range(0, spans.size(), 2):
				_add_sidewalk(pts, arcs, float(spans[i]), float(spans[i + 1]), float(side), w, y)
			if hw != "service" and not spans.is_empty():
				_add_lamps(pts, arcs, spans, float(side), w, y, hw, int(r.get("i", 0)))
		if hw in POLE_ROADS:
			_add_poles(pts, arcs, r.get("sp", []), w, int(r.get("i", 0)))

	var major := hw in ["motorway", "trunk", "primary", "secondary"]
	if srf == 2:
		_ribbon_uv(ground["ground"], pts, norms, arcs, -w * 0.5, w * 0.5, y, ROAD_DIRT_COLOR, 8.0, 8.0, 0.0, dz)
	else:
		var col := ROAD_CONCRETE_COLOR if srf == 1 else (ROAD_MAJOR_COLOR if major else ROAD_COLOR)
		_ribbon_uv(ground["asphalt"], pts, norms, arcs, -w * 0.5, w * 0.5, y, col, 6.0, 3.5, 0.0, dz)
	if st == 1:
		_add_deck(pts, dz, w, y, true)
	if srf == 2:
		return

	# markings
	var paint: Surf = ground["paint"]
	var ym := y + 0.025
	var junctions: Array = []
	for j in r.get("j", []):          # junction vertex indices -> indices in the resampled line
		var ji := int(j)
		if ji >= 0 and ji < jmap.size():
			junctions.append(jmap[ji])
	var oneway := int(r.get("o", 0)) != 0
	var lane_w := clampf(w / float(maxi(lanes, 1)), 2.8, 4.2)
	if oneway:
		for k in range(1, lanes):
			_dashes(paint, pts, junctions, (float(k) - float(lanes) * 0.5) * lane_w, MARK_WHITE, ym, 3.0, 9.0, 0.15, dz)
	elif lanes >= 2 and hw in ["primary", "secondary", "tertiary", "trunk", "unclassified"]:
		if lanes >= 4:   # double solid centre line
			_dashes(paint, pts, junctions, 0.14, MARK_YELLOW, ym, 6.0, 6.0, 0.12, dz)
			_dashes(paint, pts, junctions, -0.14, MARK_YELLOW, ym, 6.0, 6.0, 0.12, dz)
		else:
			_dashes(paint, pts, junctions, 0.0, MARK_YELLOW, ym, 4.0, 8.0, 0.18, dz)
		var per_dir := int(lanes * 0.5)
		for k in range(1, per_dir):
			_dashes(paint, pts, junctions, float(k) * lane_w, MARK_WHITE, ym, 3.0, 9.0, 0.15, dz)
			_dashes(paint, pts, junctions, -float(k) * lane_w, MARK_WHITE, ym, 3.0, 9.0, 0.15, dz)
	if hw in ["primary", "secondary", "trunk", "motorway"]:   # solid white edge lines
		_dashes(paint, pts, junctions, w * 0.5 - 0.3, MARK_WHITE, ym, 6.0, 6.0, 0.12, dz)
		_dashes(paint, pts, junctions, -w * 0.5 + 0.3, MARK_WHITE, ym, 6.0, 6.0, 0.12, dz)


## Bridge deck under a road / path / railway: solid slab with sides and underside, parapets and piers.
## `zs` = deck line height per vertex (the road surface is `yo` above it). `solid` adds collision,
## parapets and piers (railways get the slab only).
func _add_deck(pts: PackedVector2Array, zs: PackedFloat32Array, width: float, yo: float, solid: bool) -> void:
	if zs.size() != pts.size() or pts.size() < 2:
		return
	var norms := _miter_normals(pts)
	var arcs := _arcs(pts)
	var sw: Surf = ground["sidewalk"]
	var half := width * 0.5 + 0.1
	var n := pts.size()
	var top_l := PackedVector3Array()
	var top_r := PackedVector3Array()
	for i in n:
		var yt := zs[i] + yo
		top_l.append(_v3(pts[i] + norms[i] * half, yt))
		top_r.append(_v3(pts[i] - norms[i] * half, yt))
	var drop := Vector3(0.0, -DECK_THICK, 0.0)
	for i in n - 1:
		var al := top_l[i]
		var bl := top_l[i + 1]
		var ar := top_r[i]
		var br := top_r[i + 1]
		# underside (visible from the valley), left and right faces
		var nu := Vector3.DOWN
		sw.quad(ar + drop, br + drop, bl + drop, al + drop, nu, DECK_UNDER_COLOR,
			_uv(ar, 3.0, 3.0), _uv(br, 3.0, 3.0), _uv(bl, 3.0, 3.0), _uv(al, 3.0, 3.0))
		var nl := Vector3(norms[i].x, 0.0, norms[i].y).normalized()
		sw.quad(al + drop, bl + drop, bl, al, nl, DECK_COLOR, _uv(al, 3.0, 3.0), _uv(bl, 3.0, 3.0), _uv(bl, 3.0, 3.0), _uv(al, 3.0, 3.0))
		sw.quad(br + drop, ar + drop, ar, br, -nl, DECK_COLOR, _uv(br, 3.0, 3.0), _uv(ar, 3.0, 3.0), _uv(ar, 3.0, 3.0), _uv(br, 3.0, 3.0))
		if solid:
			col_faces.append_array(PackedVector3Array([al, bl, br, al, br, ar]))
	if not solid:
		return
	# parapets: a low concrete wall along both edges (collision: inner face + top)
	var lift := Vector3(0.0, PARAPET_H, 0.0)
	for side: float in [1.0, -1.0]:
		for i in n - 1:
			var a0 := (top_l[i] if side > 0.0 else top_r[i])
			var a1 := (top_l[i + 1] if side > 0.0 else top_r[i + 1])
			var o0 := Vector3(norms[i].x, 0.0, norms[i].y) * PARAPET_W * side
			var o1 := Vector3(norms[i + 1].x, 0.0, norms[i + 1].y) * PARAPET_W * side
			var inner_n := -Vector3(norms[i].x, 0.0, norms[i].y).normalized() * side
			var outer_n := -inner_n
			sw.quad(a0, a1, a1 + lift, a0 + lift, inner_n, DECK_COLOR, _uv(a0, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a0, 3.0, 3.0))
			sw.quad(a0 + o0, a1 + o1, a1 + o1 + lift, a0 + o0 + lift, outer_n, DECK_COLOR, _uv(a0, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a0, 3.0, 3.0))
			sw.quad(a0 + lift, a1 + lift, a1 + o1 + lift, a0 + o0 + lift, UP, DECK_COLOR, _uv(a0, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a1, 3.0, 3.0), _uv(a0, 3.0, 3.0))
			col_faces.append_array(PackedVector3Array([a0, a1, a1 + lift, a0, a1 + lift, a0 + lift,
				a0 + lift, a1 + lift, a1 + o1 + lift, a0 + lift, a1 + o1 + lift, a0 + o0 + lift]))
	# piers every ~22 m wherever the deck is well above the ground
	var next_pier := 0.0
	for i in n:
		if arcs[i] < next_pier:
			continue
		next_pier = arcs[i] + 22.0
		var gap := zs[i] + yo - DECK_THICK - _ty(pts[i])
		if gap < 1.8:
			continue
		var along := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
		if along.length() < 0.01:
			continue
		_pier(pts[i], along.normalized(), _ty(pts[i]) - 0.6, zs[i] + yo - DECK_THICK, 1.5, width * 0.7)


## Column under a deck: an oriented box (visual + collision), `len` along `dir`, `wid` across.
func _pier(c: Vector2, dir: Vector2, y0: float, y1: float, len: float, wid: float) -> void:
	if y1 - y0 < 0.5:
		return
	var nrm := Vector2(-dir.y, dir.x)
	var corners := [c - dir * len * 0.5 - nrm * wid * 0.5, c + dir * len * 0.5 - nrm * wid * 0.5,
		c + dir * len * 0.5 + nrm * wid * 0.5, c - dir * len * 0.5 + nrm * wid * 0.5]
	var sw: Surf = ground["sidewalk"]
	var inside := Vector3(c.x, (y0 + y1) * 0.5, c.y)
	for k in 4:
		var p: Vector2 = corners[k]
		var q: Vector2 = corners[(k + 1) % 4]
		var a := _v3(p, y0)
		var b := _v3(q, y0)
		var d := _v3(q, y1)
		var e := _v3(p, y1)
		_tri_out(sw, a, b, d, inside, DECK_COLOR)
		_tri_out(sw, a, d, e, inside, DECK_COLOR)
	_obox_collision(inside, atan2(-dir.x, -dir.y), Vector3(wid * 0.5, (y1 - y0) * 0.5, len * 0.5))


## Concrete roof slab with side walls over a tunnel; the ground inside the corridor was cut down in
## tools/convert.py (bake_terrain). Only the chunk that holds the middle of the tunnel builds it.
func _add_tunnel(tn: Dictionary) -> void:
	var raw := _poly(tn["p"])
	var zs_in := PackedFloat32Array()
	for z in tn.get("z", []):
		zs_in.append(float(z))
	var tops := PackedFloat32Array()
	for t in tn.get("top", []):
		tops.append(float(t))
	if raw.size() < 2 or zs_in.size() != raw.size() or tops.size() != raw.size():
		return
	var mid := raw[raw.size() / 2]
	if absf(mid.x) > chunk_half or absf(mid.y) > chunk_half:
		return
	var w: float = tn.get("w", 7.0) + 2.0 * TUNNEL_SIDE
	var dense := _densify(raw, zs_in, 4.0)
	var floor_z: PackedFloat32Array = dense["z"]
	var top_z: PackedFloat32Array = _densify(raw, tops, 4.0)["z"]
	var pts: PackedVector2Array = dense["p"]
	var norms := _miter_normals(pts)
	var sw: Surf = ground["sidewalk"]
	var half := w * 0.5 + 0.6
	var n := pts.size()
	for i in n - 1:
		var nl0 := Vector3(norms[i].x, 0.0, norms[i].y)
		var nl1 := Vector3(norms[i + 1].x, 0.0, norms[i + 1].y)
		var l0 := _v3(pts[i] + norms[i] * half, top_z[i])
		var l1 := _v3(pts[i + 1] + norms[i + 1] * half, top_z[i + 1])
		var r0 := _v3(pts[i] - norms[i] * half, top_z[i])
		var r1 := _v3(pts[i + 1] - norms[i + 1] * half, top_z[i + 1])
		var thick := Vector3(0.0, -TUNNEL_ROOF, 0.0)
		# top, underside (the ceiling you drive under)
		sw.quad(l0, r0, r1, l1, UP, DECK_COLOR, _uv(l0, 3.0, 3.0), _uv(r0, 3.0, 3.0), _uv(r1, 3.0, 3.0), _uv(l1, 3.0, 3.0))
		sw.quad(l0 + thick, r0 + thick, r1 + thick, l1 + thick, Vector3.DOWN, DECK_UNDER_COLOR,
			_uv(l0, 3.0, 3.0), _uv(r0, 3.0, 3.0), _uv(r1, 3.0, 3.0), _uv(l1, 3.0, 3.0))
		# collision: the slab top (the embankment / road / rails over the tunnel are carried by it) and its underside
		col_faces.append_array(PackedVector3Array([l0, r0, r1, l0, r1, l1,
			l0 + thick, r0 + thick, r1 + thick, l0 + thick, r1 + thick, l1 + thick]))
		# side walls from the floor to the roof, facing the road
		var fl0 := _v3(pts[i] + norms[i] * half, floor_z[i] - 0.4)
		var fl1 := _v3(pts[i + 1] + norms[i + 1] * half, floor_z[i + 1] - 0.4)
		var fr0 := _v3(pts[i] - norms[i] * half, floor_z[i] - 0.4)
		var fr1 := _v3(pts[i + 1] - norms[i + 1] * half, floor_z[i + 1] - 0.4)
		sw.quad(fl0, fl1, l1 + thick, l0 + thick, -nl0, DECK_COLOR, _uv(fl0, 3.0, 3.0), _uv(fl1, 3.0, 3.0), _uv(l1, 3.0, 3.0), _uv(l0, 3.0, 3.0))
		sw.quad(fr1, fr0, r0 + thick, r1 + thick, nl1, DECK_COLOR, _uv(fr1, 3.0, 3.0), _uv(fr0, 3.0, 3.0), _uv(r0, 3.0, 3.0), _uv(r1, 3.0, 3.0))
		col_faces.append_array(PackedVector3Array([fl0, fl1, l1 + thick, fl0, l1 + thick, l0 + thick,
			fr1, fr0, r0 + thick, fr1, r0 + thick, r1 + thick]))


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
	# heights at every vertex: the kerb foot on the road, the pavement edges (they follow the ground but
	# never stray far from the kerb height), and the outer foot on the ground
	var y0 := PackedFloat32Array()
	var y1 := PackedFloat32Array()
	var y2 := PackedFloat32Array()
	var y3 := PackedFloat32Array()
	for i in p.size():
		var foot := _ty(p[i] + n[i] * e0) + y_road
		y0.append(foot)
		y1.append(clampf(_ty(p[i] + n[i] * e1) + Y_SIDEWALK, foot + CURB_H - 0.12, foot + CURB_H + 0.45))
		y2.append(clampf(_ty(p[i] + n[i] * e2) + Y_SIDEWALK, foot + CURB_H - 0.3, foot + CURB_H + 0.8))
		y3.append(_ty(p[i] + n[i] * e3) + Y_ROAD)
	_slope_arr(s, p, n, a, e0, y0, e1, y1, CURB_COLOR, 3.0, 3.0, 0.0, true)
	for i in p.size() - 1:
		var a0 := _v3(p[i] + n[i] * e1, y1[i])
		var b0 := _v3(p[i] + n[i] * e2, y2[i])
		var a1 := _v3(p[i + 1] + n[i + 1] * e1, y1[i + 1])
		var b1 := _v3(p[i + 1] + n[i + 1] * e2, y2[i + 1])
		var ua := a[i] / 4.0                      # 4 m texture tile = 2 x 2 slabs of 2 m; v counted from the kerb edge
		var ub := a[i + 1] / 4.0
		s.quad(a0, b0, b1, a1, _qn(a0, b0, b1, a1), SIDEWALK_COLOR, Vector2(ua, 0.0), Vector2(ua, (e2 - e1) / 4.0),
			Vector2(ub, (e2 - e1) / 4.0), Vector2(ub, 0.0))
		col_faces.append_array(PackedVector3Array([a0, b0, b1, a0, b1, a1]))
	_slope_arr(s, p, n, a, e2, y2, e3, y3, CURB_COLOR, 3.0, 3.0, 0.0, true)


const POLE_ROADS := ["residential", "tertiary", "secondary", "unclassified", "primary", "living_street"]
const POLE_SPACING := 46.0


## Wooden utility poles with a cross arm every ~46 m on the right-hand side, joined by two sagging wires.
func _add_poles(pts: PackedVector2Array, arcs: PackedFloat32Array, spans: Array, w: float, id: int) -> void:
	var total := arcs[arcs.size() - 1]
	var phase := 8.0 + float(_hash(id, 17) % 100) * 0.01 * POLE_SPACING
	var wood := Color(0.30, 0.22, 0.15)
	var iron := Color(0.30, 0.31, 0.33)
	var s := phase
	var prev: Dictionary = {}
	while s < total:
		var covered := false
		for i in range(0, spans.size(), 2):
			if s >= float(spans[i]) + 1.0 and s <= float(spans[i + 1]) - 1.0:
				covered = true
				break
		if not covered:
			prev = {}
			s += POLE_SPACING
			continue
		var sub := _sub(pts, arcs, maxf(s - 0.6, 0.0), minf(s + 0.6, total))
		var sp: PackedVector2Array = sub[0]
		if sp.size() < 2:
			s += POLE_SPACING
			continue
		var dir := (sp[sp.size() - 1] - sp[0]).normalized()
		var nrm := Vector2(-dir.y, dir.x)
		var c := sp[0].lerp(sp[sp.size() - 1], 0.5)
		var foot := c + nrm * (w * 0.5 + 2.0 * CURB_W + SIDEWALK_W + 0.7)
		var base := _vt(foot, Y_ROAD)
		var top := 8.4
		box_surf(props["props"], base - Vector3(0, 0.3, 0), Vector3(0.22, top + 0.3, 0.22), wood)
		_oriented_box(props["props"], foot, nrm, dir, base.y + top - 0.55, base.y + top - 0.4, 2.1, 0.13, wood)
		_oriented_box(props["props"], foot, nrm, dir, base.y + top - 1.5, base.y + top - 1.38, 0.9, 0.1, wood)     # lower brace
		var tips: Array = []
		for k: float in [-0.9, 0.9]:
			var tp := foot + nrm * k
			_oriented_box(props["props"], tp, nrm, dir, base.y + top - 0.4, base.y + top - 0.22, 0.09, 0.09, iron)    # insulator
			tips.append(Vector3(tp.x, base.y + top - 0.2, tp.y))
		if not prev.is_empty():
			var pa: Array = prev["tips"]
			var d := (tips[0] as Vector3).distance_to(pa[0])
			if d < POLE_SPACING * 1.6:
				for k in 2:
					_wire(props["props"], pa[k], tips[k], 0.025 * d)
		prev = {"tips": tips}
		s += POLE_SPACING


## A wire between two points with a sag (`sag` metres at the middle), drawn as a thin ribbon tilted 45 degrees so it
## shows from any side.
func _wire(s: Surf, a: Vector3, b: Vector3, sag: float) -> void:
	var segs := 4
	var col := Color(0.08, 0.08, 0.09)
	var hd := Vector3(b.x - a.x, 0.0, b.z - a.z)
	if hd.length() < 0.5:
		return
	var side := Vector3(-hd.z, 0.0, hd.x).normalized()
	var o := (Vector3.UP + side).normalized() * 0.03
	var z := Vector2.ZERO
	var prev := a
	for k in range(1, segs + 1):
		var t := float(k) / segs
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		s.quad(prev - o, prev + o, p + o, p - o, Vector3.UP, col, z, z, z, z)
		prev = p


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
				var base := _vt(foot, Y_SIDEWALK)
				box_surf(props["props"], base, Vector3(0.12, 6.4, 0.12), Color(0.34, 0.35, 0.37))
				var head := foot - nrm * 0.9
				box_surf(lamp, Vector3(head.x, base.y + 6.4, head.y), Vector3(0.55, 0.16, 0.55), Color(0.92, 0.9, 0.82))
				box_surf(props["props"], Vector3((foot.x + head.x) * 0.5, base.y + 6.35, (foot.y + head.y) * 0.5),
					Vector3(0.9 * absf(nrm.x) + 0.08, 0.08, 0.9 * absf(nrm.y) + 0.08), Color(0.34, 0.35, 0.37))
				_light_spot(pool, head - nrm * 0.5, y_road + 0.035, 4.2)
		s += spacing


## Soft round light spot: a fan whose alpha fades from the centre to the rim; it lies `off` above the ground.
func _light_spot(s: Surf, c: Vector2, off: float, radius: float) -> void:
	var n := 8
	var z := Vector2.ZERO
	var centre := Color(1, 1, 1, 0.9)
	var rim := Color(1, 1, 1, 0.0)
	var vc := _vt(c, off)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := c + Vector2(cos(a0), sin(a0)) * radius
		var p1 := c + Vector2(cos(a1), sin(a1)) * radius
		s.v.append(vc); s.v.append(_vt(p0, off)); s.v.append(_vt(p1, off))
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
		_quad_d(paint, p - dir * 1.5 - nrm * 0.25, p - dir * 1.5 + nrm * 0.25, p + dir * 1.5 + nrm * 0.25,
			p + dir * 1.5 - nrm * 0.25, Y_MARK, MARK_WHITE)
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
	var house := int(b.get("t", 0))              # 1 detached, 2 attached (tools/houses.py); 0 = anything else
	# the floor is the mean ground level under the footprint; every wall corner reaches down to the ground
	# at that corner (so walls never float on a slope), the roof is flat over the floor
	var gy := PackedFloat32Array()
	var gsum := 0.0
	for p in poly:
		var g := _ty(p)
		gy.append(g)
		gsum += g
	var base := gsum / float(n)
	var h: float = base + float(b.get("h", 7.0))
	var y0: float = float(b.get("m", 0.0))        # parts that start above the ground (min_height)
	var wall_col: Color
	var siding := false
	if b.has("c"):
		wall_col = Color.html(String(b["c"]))
	elif house > 0:
		siding = house == 1 and _hash(id, 21) % 100 < 72           # row houses are brick, most detached ones siding
		wall_col = _pick(HOUSE_SIDING_PALETTE if siding else HOUSE_BRICK_PALETTE, id, 3)
	elif kind == 1:
		wall_col = _pick(GLASS_PALETTE, id, 1)
	elif kind == 2:
		wall_col = _pick(METAL_PALETTE, id, 2)
	else:
		wall_col = _pick(WALL_PALETTE, id, 3)
	var ccw := _signed_area(poly) > 0.0
	var walls: Surf = surfs["w3" if siding else "w%d" % kind]
	var u_off := float(_hash(id, 7) % 800) * 0.01      # windows do not line up between neighbours
	var v1 := 1.0 - (h - base) / 6.4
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
		var yp := base + y0 if y0 > 0.0 else minf(gy[i], base) - 0.3
		var yq := base + y0 if y0 > 0.0 else minf(gy[(i + 1) % n], base) - 0.3
		var a := Vector3(p.x, yp, p.y)
		var bb := Vector3(q.x, yq, q.y)
		var c := Vector3(q.x, h, q.y)
		var e := Vector3(p.x, h, p.y)
		var u0 := acc / 8.0
		var u1 := (acc + seg_len) / 8.0
		walls.quad(a, bb, c, e, nrm, wall_col, Vector2(u0, 1.0 - (yp - base) / 6.4), Vector2(u1, 1.0 - (yq - base) / 6.4),
			Vector2(u1, v1), Vector2(u0, v1))
		if collide:
			col_faces.append_array(PackedVector3Array([a, bb, c, a, c, e]))
		acc += seg_len

	var roof: Surf = surfs["roof"]
	if house > 0:
		_dress_house(b, poly, surfs, detailed, base, h, wall_col, id, house, collide)
		return
	var rh: float = b.get("rh", 0.0)
	if detailed and rh > 0.0 and _add_pitched_roof(roof, poly, h, rh, String(b.get("r", "h")),
			_pick(ROOF_PITCHED_PALETTE, id, 4)):
		return
	_fill_polygon(roof, poly, h, _pick(ROOF_FLAT_PALETTE, id, 5), 4.0, 4.0, collide)


## Roof, door, garage, chimney, drive, front walk and lawn of a house. `base` = floor level, `h` = top of the walls.
func _dress_house(b: Dictionary, poly: PackedVector2Array, surfs: Dictionary, detailed: bool, base: float, h: float,
		wall_col: Color, id: int, house: int, collide: bool) -> void:
	var roof: Surf = surfs["roof"]
	var trim: Surf = surfs["trim"]
	var shingle := _pick(SHINGLE_PALETTE, id, 4)
	var rect := _min_rect(poly)
	var ratio: float = absf(_signed_area(poly)) / maxf(float(rect["area"]), 0.1)
	var ridge_y := h
	if house == 1 and ratio >= 0.78 and rect["lb"] >= 2.2:
		ridge_y = _gable_roof(roof, trim, rect, h, shingle, wall_col, id, detailed)
	elif house == 1 and poly.size() <= 10:
		var rise := clampf(float(rect["lb"]) * 0.5, 1.2, 3.0)
		_add_pitched_roof(roof, poly, h, rise, "h", shingle)
		ridge_y = h + rise
	else:
		_fill_polygon(roof, poly, h, _pick(ROOF_FLAT_PALETTE, id, 5), 4.0, 4.0, collide)
	if not detailed:
		return
	if house == 1 and ridge_y > h + 0.5 and _hash(id, 31) % 100 < 55:
		var a: Vector2 = rect["a"]
		var bb := Vector2(-a.y, a.x)
		var cpos: Vector2 = rect["c"] + a * float(rect["la"]) * (0.45 if _hash(id, 32) % 2 == 0 else -0.45) + bb * float(rect["lb"]) * 0.28
		var roof_at := h + (ridge_y - h) * (1.0 - 0.28)
		_oriented_box(trim, cpos, a, bb, roof_at - 0.3, ridge_y + 0.8, 0.45, 0.35, Color(0.55, 0.30, 0.24))
	var f := int(b.get("f", -1))
	if f < 0 or f >= poly.size():
		return
	var p := poly[f]
	var q := poly[(f + 1) % poly.size()]
	var d := q - p
	var len := d.length()
	var dir := d / len
	var out := Vector2(dir.y, -dir.x)
	if _signed_area(poly) <= 0.0:
		out = -out
	var flip := 1.0 if _hash(id, 41) % 2 == 0 else -1.0
	var gar := house == 1 and len >= 8.5
	var t_door := 0.5 - flip * 0.2 if gar else 0.5 + flip * 0.12
	var t_gar := 0.5 + flip * 0.2
	var floor_y := minf(_ty(p), _ty(q)) + 0.12
	var door_col := _pick(DOOR_PALETTE, id, 6)
	_wall_panel(trim, p, dir, out, len * t_door, 1.3, 2.35, floor_y, 0.03, Color(0.95, 0.95, 0.93))
	_wall_panel(trim, p, dir, out, len * t_door, 0.95, 2.1, floor_y, 0.06, door_col)
	_oriented_box(trim, p + dir * len * t_door + out * 0.9, dir, out, floor_y - 0.25, floor_y + 0.2, 1.1, 0.9, CONCRETE)
	if gar:
		_wall_panel(trim, p, dir, out, len * t_gar, 2.7, 2.25, floor_y, 0.04, Color(0.97, 0.97, 0.95))
		for k in 3:
			_wall_panel(trim, p, dir, out, len * t_gar, 2.5, 0.05, floor_y + 0.45 + k * 0.55, 0.06, Color(0.62, 0.62, 0.62))
	var lawn: Variant = b.get("lw")
	if lawn is Array and (lawn as Array).size() >= 8:
		var lw: Array = lawn
		var a0 := _v2([lw[0], lw[1]])
		var b0 := _v2([lw[2], lw[3]])
		var rb := _v2([lw[4], lw[5]])
		var ra := _v2([lw[6], lw[7]])
		var quad := PackedVector2Array([a0, b0, rb, ra])
		var tint := 0.92 + 0.16 * float(_hash(id, 51) % 100) * 0.01
		_fill_draped(ground["lawn"], quad, LAWN_Y, Color(LAWN_COLOR.r * tint, LAWN_COLOR.g * tint, LAWN_COLOR.b * tint), 8.0, 8.0)
		var sw: Surf = ground["sidewalk"]
		# front walk to the door and the drive to the garage: strips from the house to the pavement edge
		_strip(sw, a0, b0, ra, rb, t_door, 0.55 / len)
		if gar:
			_strip(sw, a0, b0, ra, rb, t_gar, 1.5 / len)
		_yard_props(id, a0, b0, ra, rb, gar, t_gar, t_door, flip)


## Mailbox, fire hydrant, bins, a picket fence and the family car on the lawn side of a house. All positions come
## from the lawn quad (near edge a0 - b0 at the house, far edge ra - rb at the pavement); the choice of what a house
## has comes from a hash of its id, so a rebuilt chunk looks the same.
func _yard_props(id: int, a0: Vector2, b0: Vector2, ra: Vector2, rb: Vector2, gar: bool, t_gar: float, t_door: float,
		flip: float) -> void:
	var pr: Surf = props["props"]
	var wood := Color(0.42, 0.30, 0.20)
	# mailbox on a post at the pavement edge
	var t_m := clampf(0.5 - flip * 0.36, 0.12, 0.88)
	var far_m := ra.lerp(rb, t_m)
	var near_m := a0.lerp(b0, t_m)
	var out_m := (far_m - near_m)
	if out_m.length() > 3.0:
		var dirm := out_m.normalized()
		var pm := far_m - dirm * 0.8
		var y := _ty(pm) + LAWN_Y
		var perp := Vector2(-dirm.y, dirm.x)
		_oriented_box(pr, pm, dirm, perp, y, y + 1.05, 0.09, 0.09, wood)
		var mail_col: Color = [Color(0.12, 0.25, 0.55), Color(0.12, 0.25, 0.55), Color(0.08, 0.08, 0.09), Color(0.85, 0.85, 0.85)][_hash(id, 71) % 4]
		_oriented_box(pr, pm, dirm, perp, y + 1.05, y + 1.34, 0.52, 0.25, mail_col)
		_oriented_box(pr, pm + perp * 0.16 - dirm * 0.12, dirm, perp, y + 1.2, y + 1.46, 0.03, 0.03, Color(0.8, 0.1, 0.08))
	# a fire hydrant at the pavement edge now and then
	if _hash(id, 72) % 100 < 7:
		var t_h := 0.5 + flip * 0.42
		var ph := ra.lerp(rb, t_h) - (ra.lerp(rb, t_h) - a0.lerp(b0, t_h)).normalized() * 0.7
		var yh := _ty(ph) + LAWN_Y
		var red := Color(0.78, 0.10, 0.08)
		var ax := Vector2.RIGHT
		var az := Vector2.DOWN
		_oriented_box(pr, ph, ax, az, yh, yh + 0.62, 0.26, 0.26, red)
		_oriented_box(pr, ph, ax, az, yh + 0.62, yh + 0.74, 0.34, 0.34, red.darkened(0.1))
		_oriented_box(pr, ph, ax, az, yh + 0.28, yh + 0.4, 0.5, 0.14, red)
		_oriented_box(pr, ph, ax, az, yh + 0.74, yh + 0.8, 0.12, 0.12, Color(0.85, 0.75, 0.2))
	# the garage drive: the family car and the bins
	if gar:
		var near_g := a0.lerp(b0, t_gar)
		var far_g := ra.lerp(rb, t_gar)
		var depth := near_g.distance_to(far_g)
		var dir := (far_g - near_g).normalized()
		var perp := Vector2(-dir.y, dir.x)
		if depth >= 8.0 and _hash(id, 101) % 100 < 42 and parked_count < MAX_PARKED:
			var facing := dir if _hash(id, 102) % 2 == 0 else -dir
			_add_parked_car(near_g + dir * 3.3, facing, _hash(id, 103))
		if _hash(id, 81) % 100 < 45 and depth > 4.0:
			var pb := a0.lerp(b0, clampf(t_gar + flip * 0.2, 0.04, 0.96)) + dir * 1.5
			var yb := _ty(pb) + LAWN_Y
			var bin_col: Color = [Color(0.16, 0.38, 0.2), Color(0.15, 0.25, 0.5), Color(0.25, 0.25, 0.27)][_hash(id, 82) % 3]
			_oriented_box(pr, pb, dir, perp, yb, yb + 0.95, 0.6, 0.55, bin_col)
			_oriented_box(pr, pb, dir, perp, yb + 0.95, yb + 1.02, 0.66, 0.6, bin_col.darkened(0.2))
	# a white picket fence along one side of the lawn
	if _hash(id, 91) % 100 < 16:
		var side_t := 0.0 if flip > 0.0 else 1.0
		var p_near := a0.lerp(b0, side_t)
		var p_far := ra.lerp(rb, side_t)
		var along := p_far - p_near
		if along.length() > 6.0:
			var d := along.normalized()
			var inward := Vector2(-d.y, d.x) * (1.0 if side_t < 0.5 else -1.0)
			if (a0.lerp(b0, 0.5) - p_near).dot(inward) < 0.0:
				inward = -inward
			_picket_fence(pr, p_near + d * 2.0 + inward * 0.12, minf(along.length() - 3.5, 7.0), d)


## White pickets (a rectangle with a pointed top every 20 cm) and two rails over `length` metres from `start`.
func _picket_fence(s: Surf, start: Vector2, length: float, dir: Vector2) -> void:
	var white := Color(0.94, 0.94, 0.92)
	var n := int(length / 0.2)
	var nrm := Vector3(-dir.y, 0.0, dir.x)
	var z := Vector2.ZERO
	for k in n:
		var c := start + dir * (0.2 * k + 0.1)
		var y := _ty(c) + LAWN_Y
		var l := c - dir * 0.05
		var r := c + dir * 0.05
		var h := 0.85
		s.quad(Vector3(l.x, y, l.y), Vector3(r.x, y, r.y), Vector3(r.x, y + h, r.y), Vector3(l.x, y + h, l.y), nrm, white, z, z, z, z)
		s.tri(Vector3(l.x, y + h, l.y), Vector3(r.x, y + h, r.y), Vector3(c.x, y + h + 0.08, c.y), nrm, white, z, z, z)
	var segs := int(ceil(length / 1.4))
	for k in segs:
		var p0 := start + dir * (length * float(k) / segs)
		var p1 := start + dir * (length * float(k + 1) / segs)
		var y0 := _ty(p0) + LAWN_Y
		var y1 := _ty(p1) + LAWN_Y
		for hh in [0.25, 0.62]:
			var o := nrm * 0.03
			s.quad(Vector3(p0.x, y0 + hh, p0.y) + o, Vector3(p1.x, y1 + hh, p1.y) + o, Vector3(p1.x, y1 + hh + 0.07, p1.y) + o,
				Vector3(p0.x, y0 + hh + 0.07, p0.y) + o, nrm, white.darkened(0.05), z, z, z, z)


## A strip of the lawn quad (near edge a0 - b0, far edge ra - rb) around fraction `t`, `half` wide as a fraction.
func _strip(s: Surf, a0: Vector2, b0: Vector2, ra: Vector2, rb: Vector2, t: float, half: float) -> void:
	var poly := PackedVector2Array([a0.lerp(b0, t - half), a0.lerp(b0, t + half), ra.lerp(rb, t + half), ra.lerp(rb, t - half)])
	_fill_draped(s, poly, DRIVE_Y, CONCRETE, 4.0, 4.0)


## A vertical panel on a wall: `along` metres from `p` in direction `dir`, `w` wide, `hgt` high, standing on `y`,
## pushed `push` metres out of the wall (`out` = outward normal).
func _wall_panel(s: Surf, p: Vector2, dir: Vector2, out: Vector2, along: float, w: float, hgt: float, y: float,
		push: float, col: Color) -> void:
	var c := p + dir * along + out * push
	var l := c - dir * (w * 0.5)
	var r := c + dir * (w * 0.5)
	var z := Vector2.ZERO
	var nrm := Vector3(out.x, 0.0, out.y)
	s.quad(Vector3(l.x, y, l.y), Vector3(r.x, y, r.y), Vector3(r.x, y + hgt, r.y), Vector3(l.x, y + hgt, l.y), nrm, col, z, z, z, z)


## Box between y0 and y1, `size_a` x `size_b` metres along axes `a` and `b`, centred at `c` (xz).
func _oriented_box(s: Surf, c: Vector2, a: Vector2, b: Vector2, y0: float, y1: float, size_a: float, size_b: float,
		col: Color) -> void:
	var ha := a * (size_a * 0.5)
	var hb := b * (size_b * 0.5)
	var p0 := c - ha - hb
	var p1 := c + ha - hb
	var p2 := c + ha + hb
	var p3 := c - ha + hb
	var z := Vector2.ZERO
	var pts := [p0, p1, p2, p3]
	for i in 4:
		var u: Vector2 = pts[i]
		var v: Vector2 = pts[(i + 1) % 4]
		var e := v - u
		var nrm := Vector3(e.y, 0.0, -e.x).normalized()
		var mid := (u + v) * 0.5 - c
		if nrm.dot(Vector3(mid.x, 0.0, mid.y)) < 0.0:
			nrm = -nrm
		s.quad(Vector3(u.x, y0, u.y), Vector3(v.x, y0, v.y), Vector3(v.x, y1, v.y), Vector3(u.x, y1, u.y), nrm, col, z, z, z, z)
	s.quad(Vector3(p0.x, y1, p0.y), Vector3(p1.x, y1, p1.y), Vector3(p2.x, y1, p2.y), Vector3(p3.x, y1, p3.y), UP, col, z, z, z, z)


## The smallest rectangle around a footprint (tried along every edge): centre c, unit axis a along the long side,
## half extents la (long) and lb (short), and its area.
static func _min_rect(poly: PackedVector2Array) -> Dictionary:
	var best := {"area": INF}
	for i in poly.size():
		var d := poly[(i + 1) % poly.size()] - poly[i]
		if d.length() < 0.2:
			continue
		d = d.normalized()
		var e := Vector2(-d.y, d.x)
		var d0 := INF
		var d1 := -INF
		var e0 := INF
		var e1 := -INF
		for p in poly:
			var pd := p.dot(d)
			var pe := p.dot(e)
			d0 = minf(d0, pd)
			d1 = maxf(d1, pd)
			e0 = minf(e0, pe)
			e1 = maxf(e1, pe)
		var area := (d1 - d0) * (e1 - e0)
		if area < float(best["area"]):
			var c := d * ((d0 + d1) * 0.5) + e * ((e0 + e1) * 0.5)
			if d1 - d0 >= e1 - e0:
				best = {"area": area, "c": c, "a": d, "la": (d1 - d0) * 0.5, "lb": (e1 - e0) * 0.5}
			else:
				best = {"area": area, "c": c, "a": e, "la": (e1 - e0) * 0.5, "lb": (d1 - d0) * 0.5}
	if not best.has("c"):
		best = {"area": 1.0, "c": poly[0], "a": Vector2.RIGHT, "la": 1.0, "lb": 1.0}
	return best


## Gable roof over the rectangle (ridge along its long side) with eaves and rakes, gable ends in the wall colour.
## Returns the ridge height.
func _gable_roof(s: Surf, trim: Surf, rect: Dictionary, h: float, col: Color, wall_col: Color, id: int,
		detailed: bool) -> float:
	var c: Vector2 = rect["c"]
	var a: Vector2 = rect["a"]
	var b := Vector2(-a.y, a.x)
	var la: float = rect["la"]
	var lb: float = rect["lb"]
	var pitch := 0.42 + 0.14 * float(_hash(id, 61) % 100) * 0.01
	var rise := clampf(lb * pitch, 1.1, 3.4)
	var slope := rise / lb
	var eave := 0.42 if detailed else 0.2
	var rake := 0.3 if detailed else 0.1
	var ye := h - eave * slope
	var yr := h + rise
	var slope_len := sqrt((lb + eave) * (lb + eave) + (rise + eave * slope) * (rise + eave * slope))
	for side: float in [1.0, -1.0]:
		var e0 := c - a * (la + rake) + b * ((lb + eave) * side)
		var e1 := c + a * (la + rake) + b * ((lb + eave) * side)
		var r1 := c + a * (la + rake)
		var r0 := c - a * (la + rake)
		var va := Vector3(e0.x, ye, e0.y)
		var vb := Vector3(e1.x, ye, e1.y)
		var vc := Vector3(r1.x, yr, r1.y)
		var vd := Vector3(r0.x, yr, r0.y)
		var u1 := (la + rake) * 2.0 / 3.0
		s.quad(va, vb, vc, vd, _qn(va, vb, vc, vd), col, Vector2(0.0, slope_len / 3.0), Vector2(u1, slope_len / 3.0),
			Vector2(u1, 0.0), Vector2(0.0, 0.0))
	var z := Vector2.ZERO
	for end: float in [1.0, -1.0]:
		var g0 := c + a * (la * end) + b * lb
		var g1 := c + a * (la * end) - b * lb
		var ap := c + a * (la * end)
		var n3 := Vector3(a.x * end, 0.0, a.y * end)
		trim.tri(Vector3(g0.x, h, g0.y), Vector3(g1.x, h, g1.y), Vector3(ap.x, yr, ap.y), n3, wall_col, z, z, z)
		trim.tri(Vector3(g1.x, h, g1.y), Vector3(g0.x, h, g0.y), Vector3(ap.x, yr, ap.y), n3, wall_col, z, z, z)
	return yr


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
	var base := _vt(pos, Y_SIDEWALK)
	box_surf(props["props"], base, Vector3(0.1, 2.2, 0.1), Color(0.6, 0.6, 0.6))
	box_surf(props["props"], base + Vector3(0, 2.2, 0), Vector3(0.7, 0.7, 0.08), Color(0.8, 0.1, 0.1))


## Signposts for places the player can use (fuel, pharmacy, hospital, repair shop, police).
func _add_poi(p: Dictionary) -> void:
	var kind := String(p.get("k", ""))
	if not POI_COLOR.has(kind):
		return
	var pos := _v2([p["x"], p["z"]])
	var base := _vt(pos, Y_ROAD)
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
	if kind == 0:                                  # broadleaf: oak, maple or birch (a spruce stays a spruce)
		var pick := (hh >> 4) % 100
		kind = 0 if pick < 50 else (2 if pick < 82 else 3)
	var r1 := float(hh & 1023) / 1023.0
	var r2 := float((hh >> 10) & 1023) / 1023.0
	var r3 := float((hh >> 20) & 1023) / 1023.0
	var yaw := r1 * TAU
	var sxz := sc * (0.85 + 0.3 * r2)
	var cs := cos(yaw) * sxz
	var sn := sin(yaw) * sxz
	var tint := 0.82 + 0.34 * r3
	var warm := r2 * 0.12
	var ty := _ty(Vector2(x, z)) + Y_TREE
	var buf := tree_data[kind]
	# row-major 3x4 transform: basis X, Y, Z as columns, then origin; then RGBA
	buf.append_array(PackedFloat32Array([
		cs, 0.0, sn, x,
		0.0, sc, 0.0, ty,
		-sn, 0.0, cs, z,
		tint * (1.0 + warm), tint, tint * (1.0 - warm), 1.0]))
	tree_data[kind] = buf
	tree_count[kind] += 1
	if int(t[4]) == 1:
		_box_collision(Vector3(x, ty, z), Vector3(0.5, 3.0, 0.5))
