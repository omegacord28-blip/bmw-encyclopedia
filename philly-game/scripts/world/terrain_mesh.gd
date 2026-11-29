class_name TerrainMesh
extends RefCounted
## Builds the ground mesh of one chunk from its 65 x 65 height lattice (see Terrain).
##   fine   - every lattice point (3.9 m), used within LOD_SWITCH of the camera;
##   coarse - every 4th point (15.6 m) lowered by COARSE_DROP, plus skirts, used beyond it.
## Pure data in / arrays out, so it can run on a worker thread.

const N := Terrain.N
const CELLS := Terrain.CELLS
const COARSE_STEP := 4
const COARSE_DROP := 0.35        # coarse ground sits below the draped roads / areas, which follow the fine surface
const SKIRT := 2.5               # coarse chunks hang a skirt so LOD borders never show a crack

const ROCK_COLOR := Color(0.47, 0.42, 0.36)
const SLOPE_FROM := 0.30         # grade (rise / run) where the grass starts to turn into bare earth
const SLOPE_TO := 0.75

static var _fine_index := PackedInt32Array()
static var _coarse_index := PackedInt32Array()
static var _mutex := Mutex.new()


## Indices of a (cells x cells) grid of (cells + 1)^2 vertices; each cell is split from its (i+1, j) to its
## (i, j+1) corner, like the collision shape. Front faces are clockwise seen from above.
static func _grid_index(cells: int) -> PackedInt32Array:
	var idx := PackedInt32Array()
	idx.resize(cells * cells * 6)
	var w := cells + 1
	var o := 0
	for j in cells:
		for i in cells:
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			idx[o] = a; idx[o + 1] = b; idx[o + 2] = c
			idx[o + 3] = b; idx[o + 4] = d; idx[o + 5] = c
			o += 6
	return idx


static func _index(cells: int) -> PackedInt32Array:
	_mutex.lock()
	if _fine_index.is_empty():
		_fine_index = _grid_index(CELLS)
		_coarse_index = _grid_index(CELLS / COARSE_STEP)
	_mutex.unlock()
	return _fine_index if cells == CELLS else _coarse_index


## Surface arrays for Mesh.add_surface_from_arrays.
##   grid   : N * N heights (already carved where water / tunnels need it)
##   base   : per-lattice-point colour (landuse tint), N * N
##   centre : world xz of the chunk centre (for texture coordinates and the normals at the border)
##   size   : chunk size in metres
static func fine(grid: PackedFloat32Array, base: PackedColorArray, centre: Vector2, size: float) -> Array:
	return _surface(grid, base, centre, size, 1, 0.0, false)


static func coarse(grid: PackedFloat32Array, base: PackedColorArray, centre: Vector2, size: float) -> Array:
	return _surface(grid, base, centre, size, COARSE_STEP, COARSE_DROP, true)


static func _surface(grid: PackedFloat32Array, base: PackedColorArray, centre: Vector2, size: float, step: int,
		drop: float, skirts: bool) -> Array:
	var cells := CELLS / step
	var w := cells + 1
	var cell := size / float(CELLS)
	var half := size * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var total := w * w + (4 * w * 2 if skirts else 0)
	verts.resize(total)
	norms.resize(total)
	cols.resize(total)
	uvs.resize(total)
	var inv_uv := 1.0 / 8.0
	for j in w:
		var gj := j * step
		for i in w:
			var gi := i * step
			var k := gj * N + gi
			var x := -half + gi * cell
			var z := -half + gj * cell
			var hl := grid[k - step] if gi >= step else Terrain.height(centre.x + x - cell * step, centre.y + z)
			var hr := grid[k + step] if gi + step < N else Terrain.height(centre.x + x + cell * step, centre.y + z)
			var hu := grid[k - step * N] if gj >= step else Terrain.height(centre.x + x, centre.y + z - cell * step)
			var hd := grid[k + step * N] if gj + step < N else Terrain.height(centre.x + x, centre.y + z + cell * step)
			var nx := hl - hr
			var nz := hu - hd
			var nrm := Vector3(nx, 2.0 * cell * step, nz).normalized()
			var o := j * w + i
			verts[o] = Vector3(x, grid[k] - drop, z)
			norms[o] = nrm
			# bare earth on steep ground
			var grade := Vector2(nrm.x, nrm.z).length() / maxf(nrm.y, 0.001)
			var rock := smoothstep(SLOPE_FROM, SLOPE_TO, grade)
			var c := base[k]
			cols[o] = c.lerp(ROCK_COLOR, rock * 0.8) if rock > 0.0 else c
			uvs[o] = Vector2((centre.x + x) * inv_uv, (centre.y + z) * inv_uv)
	var idx := _index(cells)
	if skirts:
		var o := w * w
		var extra := PackedInt32Array()
		# four borders: top vertex (copy of the rim) + bottom vertex SKIRT lower
		for side in 4:
			var first := o
			for t in w:
				var src: int
				match side:
					0: src = t                      # north
					1: src = cells * w + t          # south
					2: src = t * w                  # west
					_: src = t * w + cells          # east
				var v: Vector3 = verts[src]
				verts[o] = v
				verts[o + 1] = v + Vector3(0.0, -SKIRT, 0.0)
				norms[o] = norms[src]
				norms[o + 1] = norms[src]
				cols[o] = cols[src]
				cols[o + 1] = cols[src]
				uvs[o] = uvs[src]
				uvs[o + 1] = uvs[src]
				o += 2
			for t in w - 1:
				var a := first + t * 2
				extra.append_array(PackedInt32Array([a, a + 1, a + 2, a + 2, a + 1, a + 3]))
		idx = idx + extra
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	return arr
