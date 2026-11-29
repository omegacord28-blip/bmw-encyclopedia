class_name Terrain
extends RefCounted
## Real ground elevation of the map: USGS 3DEP 1 m DEM resampled by tools/dem_build.py to one 65 x 65
## lattice per 250 m chunk (cell 3.90625 m, neighbouring chunks share their edge samples).
## World y is the real elevation in metres (NAVD88): the map spans about -1.5 .. 115 m.
##
## height() is thread safe (chunk workers, traffic and the main thread all use it). Tiles are read from
## data/world/terrain/t_<cx>_<cz>.ter on first use and kept in a small cache. When the data is missing
## the ground is simply flat at y = 0 (the game still works).
##
## Interpolation follows the triangles of the terrain mesh and of the HeightMapShape3D collision exactly
## (Godot splits every cell along the diagonal from corner (i+1, j) to corner (i, j+1); checked by
## tests/smoke_terrain.gd), so anything draped with height() sits on the surface that is drawn and collides.

const DIR := "res://data/world/terrain/"
const N := 65                       # samples per chunk side
const CELLS := 64
const MAX_TILES := 700

static var enabled := false
static var chunk_size := 250.0
static var cell := 250.0 / 64.0
static var min_height := 0.0
static var max_height := 0.0
static var credit := ""

static var _bounds := Rect2i()
static var _x0 := 0.0
static var _x1 := 0.0
static var _z0 := 0.0
static var _z1 := 0.0
static var _tiles := {}             # Vector2i -> PackedFloat32Array (N * N, metres)
static var _mutex := Mutex.new()
static var _flat: PackedFloat32Array = _zeros()      # the ground when there is no terrain data (all 0)


## Reads the index; returns false (and the ground stays flat) if the terrain data is not there.
static func setup() -> bool:
	enabled = false
	_tiles.clear()
	var f := FileAccess.open(DIR + "index.osmc", FileAccess.READ)
	if f == null:
		return false
	var info: Variant = JSON.parse_string(f.get_as_text())
	if not info is Dictionary:
		return false
	chunk_size = float(info.get("chunk_size", 250.0))
	cell = float(info.get("cell", chunk_size / CELLS))
	var b: Array = info["bounds"]
	_bounds = Rect2i(int(b[0]), int(b[1]), int(b[2]) - int(b[0]) + 1, int(b[3]) - int(b[1]) + 1)
	_x0 = _bounds.position.x * chunk_size
	_z0 = _bounds.position.y * chunk_size
	_x1 = _bounds.end.x * chunk_size
	_z1 = _bounds.end.y * chunk_size
	min_height = float(info.get("min", 0.0))
	max_height = float(info.get("max", 0.0))
	credit = String(info.get("credit", ""))
	enabled = true
	return true


static func _zeros() -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(N * N)
	return a


## Heights (metres) of one chunk's lattice, row-major (row = z index, column = x index).
static func tile(key: Vector2i) -> PackedFloat32Array:
	if not enabled or not _bounds.has_point(key):
		return _flat
	_mutex.lock()
	var t: Variant = _tiles.get(key)
	_mutex.unlock()
	if t != null:
		return t
	var loaded := _load(key)
	_mutex.lock()
	if _tiles.size() >= MAX_TILES:
		var drop := _tiles.keys().slice(0, MAX_TILES / 3)
		for k in drop:
			_tiles.erase(k)
	_tiles[key] = loaded
	_mutex.unlock()
	return loaded


static func _load(key: Vector2i) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(DIR + "t_%d_%d.ter" % [key.x, key.y])
	var out := PackedFloat32Array()
	out.resize(N * N)
	if bytes.size() < 8 + N * N * 2 or bytes[0] != 0x54 or bytes[1] != 0x52 or bytes[2] != 0x4E:
		return out
	for k in N * N:
		out[k] = bytes.decode_s16(8 + k * 2) * 0.01
	return out


## Ground height at world (x, z).
static func height(x: float, z: float) -> float:
	if not enabled:
		return 0.0
	x = clampf(x, _x0, _x1 - 0.001)
	z = clampf(z, _z0, _z1 - 0.001)
	var cx := floori(x / chunk_size)
	var cz := floori(z / chunk_size)
	return sample(tile(Vector2i(cx, cz)), (x - cx * chunk_size) / cell, (z - cz * chunk_size) / cell)


## Height inside one tile; (u, v) in cell units, 0 .. 64.
## Each cell is split into two triangles along the diagonal NE-SW (corner (i+1, j) to corner (i, j+1)),
## the same split the mesh and the collision shape use.
static func sample(t: PackedFloat32Array, u: float, v: float) -> float:
	var i := mini(int(u), CELLS - 1)
	var j := mini(int(v), CELLS - 1)
	var fu := u - i
	var fv := v - j
	var k := j * N + i
	var h00 := t[k]
	var h10 := t[k + 1]
	var h01 := t[k + N]
	var h11 := t[k + N + 1]
	if fu + fv <= 1.0:
		return h00 + (h10 - h00) * fu + (h01 - h00) * fv
	return h11 + (h01 - h11) * (1.0 - fu) + (h10 - h11) * (1.0 - fv)


## Unit surface normal at world (x, z) (central differences over about 2 m).
static func normal(x: float, z: float) -> Vector3:
	var d := 1.0
	var dx := height(x + d, z) - height(x - d, z)
	var dz := height(x, z + d) - height(x, z - d)
	return Vector3(-dx, 2.0 * d, -dz).normalized()


## Steepness at (x, z) as rise over run (0.1 = 10 % grade).
static func grade(x: float, z: float) -> float:
	var n := normal(x, z)
	return Vector2(n.x, n.z).length() / maxf(n.y, 0.001)


## True when this chunk has a height tile (it lies inside the mapped area).
static func has_tile(key: Vector2i) -> bool:
	return enabled and _bounds.has_point(key)


static func in_world(x: float, z: float) -> bool:
	return enabled and x >= _x0 and x < _x1 and z >= _z0 and z < _z1
