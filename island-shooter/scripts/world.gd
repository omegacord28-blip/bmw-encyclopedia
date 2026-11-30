class_name IslandWorld
extends Node3D
## Procedural 1x1 km tropical island: terrain, water, sky, day/night, vegetation.
## The world is deterministic (fixed seed) so save games can refer to objects by id.

const HALF := 500.0
const STEP := 5.0
const N := 201
const CHUNK_CELLS := 40
const SEED := 1337
const VEG_CHUNK := 80.0

# Sites that are flattened into the terrain. Filled in _init, read by structures.gd.
var sites: Dictionary = {}

var heights := PackedFloat32Array()
var noise_h := FastNoiseLite.new()
var noise_v := FastNoiseLite.new()
var noise_r := FastNoiseLite.new()

var sun: DirectionalLight3D
var env: Environment
var water_mat: ShaderMaterial
var sky_mat: ShaderMaterial
var veg_mat: ShaderMaterial
var minimap_tex: ImageTexture

var tod: float = 9.0               # time of day, hours
var rain: float = 0.0
var day_factor: float = 1.0        # 0 night .. 1 full day
var wave_time: float = 0.0
var _env_timer: float = 0.0
var _underwater: bool = false
var _shapes: Array = []            # keeps collision shapes alive
var _veg_root := Node3D.new()
var _veg_bodies: Array[RID] = []
var road_d := PackedFloat32Array()      # distance to the nearest road centre per height-grid vertex
var roads: Array = []                   # Array of PackedVector2Array (smoothed centre lines)
var patrol_route: Array[Vector3] = []   # loop used by the enemy patrol jeep

func _init() -> void:
	sites = {
		"base": {"x": 120.0, "z": -230.0, "r": 62.0, "h": 18.0},
		"village": {"x": -170.0, "z": 160.0, "r": 46.0, "h": 9.0},
		"camp_a": {"x": -20.0, "z": 250.0, "r": 18.0, "h": 6.0},
		"camp_b": {"x": 70.0, "z": 60.0, "r": 18.0, "h": 14.0},
		"camp_c": {"x": -60.0, "z": -90.0, "r": 18.0, "h": 20.0},
	}

func _ready() -> void:
	Game.world = self
	noise_h.seed = SEED
	noise_h.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_h.frequency = 0.0045
	noise_h.fractal_octaves = 4
	noise_v.seed = SEED + 1
	noise_v.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_v.frequency = 0.02
	noise_v.fractal_octaves = 2
	noise_r.seed = SEED + 2
	noise_r.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_r.frequency = 0.008
	var t0 := Time.get_ticks_msec()
	_compute_heights()
	_build_roads()
	var t1 := Time.get_ticks_msec()
	_build_environment()
	_build_terrain()
	var t2 := Time.get_ticks_msec()
	_build_water()
	_build_minimap()
	var t3 := Time.get_ticks_msec()
	_veg_root.name = "Vegetation"
	add_child(_veg_root)
	_build_vegetation()
	_apply_time_of_day(true)
	print("[load] heights %d ms, terrain %d ms, water+minimap %d ms, vegetation %d ms" % [t1 - t0, t2 - t1, t3 - t2, Time.get_ticks_msec() - t3])

# ------------------------------------------------------------------ height
func coast_radius(ang: float) -> float:
	return 420.0 + 55.0 * noise_r.get_noise_2d(cos(ang) * 100.0, sin(ang) * 100.0)

func _height_fn(x: float, z: float) -> float:
	var d := Vector2(x, z).length()
	var r := coast_radius(atan2(z, x))
	var t := r - d
	var h: float
	if t < 0.0:
		h = maxf(t * 0.10, -26.0)
	else:
		h = smoothstep(0.0, 38.0, t) * 2.6
		var inland := smoothstep(35.0, 170.0, t)
		var n := noise_h.get_noise_2d(x, z) * 0.5 + 0.5
		var hills := pow(n, 1.5) * 42.0 + noise_v.get_noise_2d(x, z) * 6.0
		h += hills * inland
		h += 18.0 * exp(-d * d / (2.0 * 130.0 * 130.0)) * inland
	for key in sites:
		var s: Dictionary = sites[key]
		var dd := Vector2(x - s["x"], z - s["z"]).length()
		var k := 1.0 - smoothstep(s["r"], s["r"] * 1.7, dd)
		h = lerpf(h, s["h"], k)
	return h

func _compute_heights() -> void:
	heights.resize(N * N)
	for j in N:
		for i in N:
			heights[j * N + i] = _height_fn(-HALF + i * STEP, -HALF + j * STEP)

func get_height(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / STEP, 0.0, N - 1.001)
	var fz := clampf((z + HALF) / STEP, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := heights[j * N + i]
	var h10 := heights[j * N + i + 1]
	var h01 := heights[(j + 1) * N + i]
	var h11 := heights[(j + 1) * N + i + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func get_normal(x: float, z: float) -> Vector3:
	var e := STEP
	var hl := get_height(x - e, z)
	var hr := get_height(x + e, z)
	var hd := get_height(x, z - e)
	var hu := get_height(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()

func ground_pos(x: float, z: float, lift: float = 0.0) -> Vector3:
	return Vector3(x, get_height(x, z) + lift, z)

func wave_height(x: float, z: float) -> float:
	var p1 := (x * 0.9578 + z * 0.2873) * (TAU / 60.0) + wave_time * 1.0
	var p2 := (x * -0.3714 + z * 0.9285) * (TAU / 38.0) + wave_time * 1.25
	var p3 := (x * 0.7071 - z * 0.7071) * (TAU / 21.0) + wave_time * 1.6
	return 0.35 * sin(p1) + 0.22 * sin(p2) + 0.10 * sin(p3)

func water_level_at(x: float, z: float) -> float:
	return wave_height(x, z)

func landing_spawn() -> Vector3:
	var r := coast_radius(PI / 2.0)
	return ground_pos(0.0, r - 16.0, 1.0)

func boat_spawn() -> Vector3:
	var r := coast_radius(PI / 2.0)
	return Vector3(-9.0, 0.0, r + 10.0)

# ------------------------------------------------------------------ roads
func road_dist_at(x: float, z: float) -> float:
	if road_d.is_empty():
		return 999.0
	var i := clampi(int(round((x + HALF) / STEP)), 0, N - 1)
	var j := clampi(int(round((z + HALF) / STEP)), 0, N - 1)
	return road_d[j * N + i]

func _catmull(pts: Array, per_seg: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[mini(i + 2, pts.size() - 1)]
		for k in per_seg:
			var t := float(k) / per_seg
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[pts.size() - 1])
	return out

func _build_roads() -> void:
	var land := Vector2(0.0, coast_radius(PI / 2.0) - 30.0)
	var ca := Vector2(0.0, 252.0)
	var cb := Vector2(90.0, 60.0)
	var cc := Vector2(-38.0, -92.0)
	var gate := Vector2(120.0, -184.0)
	var vil_e := Vector2(-138.0, 176.0)
	var vil_s := Vector2(-150.0, 136.0)
	var r1 := [land, Vector2(-6.0, 330.0), ca, Vector2(-60.0, 222.0), Vector2(-105.0, 196.0), vil_e]
	var r2 := [ca, Vector2(22.0, 172.0), Vector2(58.0, 112.0), cb, Vector2(98.0, -20.0), Vector2(112.0, -110.0), gate]
	var r3 := [vil_s, Vector2(-122.0, 62.0), Vector2(-92.0, -18.0), cc, Vector2(8.0, -148.0), Vector2(78.0, -176.0), gate]
	roads = [_catmull(r1, 6), _catmull(r2, 6), _catmull(r3, 6)]
	road_d.resize(N * N)
	road_d.fill(999.0)
	var road_h := PackedFloat32Array()
	road_h.resize(N * N)
	for line in roads:
		var pl: PackedVector2Array = line
		# dense samples along the road with their terrain height
		var pts := PackedVector2Array()
		var hs := PackedFloat32Array()
		for si in pl.size() - 1:
			var a: Vector2 = pl[si]
			var b: Vector2 = pl[si + 1]
			var steps := maxi(1, int(a.distance_to(b) / 2.0))
			for k in steps:
				var p := a.lerp(b, float(k) / steps)
				pts.append(p)
				hs.append(maxf(get_height(p.x, p.y), 0.8))
		# smooth the profile along the road (about +-24 m) so there are no sudden drops
		for _pass in 4:
			var sm := hs.duplicate()
			for k in hs.size():
				var acc := 0.0
				var cnt := 0
				for o in range(-6, 7):
					var q := clampi(k + o, 0, hs.size() - 1)
					acc += hs[q]
					cnt += 1
				sm[k] = acc / cnt
			hs = sm
		for k in pts.size():
			var p: Vector2 = pts[k]
			var hc: float = hs[k]
			var ci := int(round((p.x + HALF) / STEP))
			var cj := int(round((p.y + HALF) / STEP))
			for dj in range(-3, 4):
				for di in range(-3, 4):
					var i := ci + di
					var j := cj + dj
					if i < 0 or j < 0 or i >= N or j >= N:
						continue
					var d := Vector2(-HALF + i * STEP, -HALF + j * STEP).distance_to(p)
					if d < road_d[j * N + i]:
						road_d[j * N + i] = d
						road_h[j * N + i] = hc
	# flatten the road bed across its width (keeps the natural slope along it)
	for idx in N * N:
		var d := road_d[idx]
		if d < 9.0:
			heights[idx] = lerpf(heights[idx], road_h[idx], 1.0 - smoothstep(3.5, 9.0, d))
	# patrol loop: village -> camp C -> base gate -> camp B -> camp A -> village
	var loop := PackedVector2Array()
	loop.append_array(roads[2])
	var rev2: PackedVector2Array = roads[1].duplicate()
	rev2.reverse()
	loop.append_array(rev2)
	var r1p: PackedVector2Array = roads[0]
	for i in range(12, r1p.size()):
		loop.append(r1p[i])
	patrol_route.clear()
	var last := Vector2(1e9, 1e9)
	for p in loop:
		if p.distance_to(last) > 12.0:
			patrol_route.append(Vector3(p.x, get_height(p.x, p.y), p.y))
			last = p

# ------------------------------------------------------------------ terrain
func _terrain_color(h: float, nrm: Vector3, x: float, z: float) -> Color:
	var n := noise_v.get_noise_2d(x * 3.0, z * 3.0) * 0.5 + 0.5
	if h < 0.0:
		return Color(0.80, 0.74, 0.55).lerp(Color(0.45, 0.58, 0.55), clampf(-h / 8.0, 0.0, 1.0))
	if nrm.y < 0.72:
		return Color(0.42, 0.38, 0.34).lerp(Color(0.52, 0.48, 0.42), n)
	if h < 2.2:
		return Color(0.95, 0.86, 0.64).lerp(Color(0.88, 0.78, 0.55), n * 0.6)
	var patch := noise_h.get_noise_2d(x * 6.0, z * 6.0) * 0.5 + 0.5
	var grass := Color(0.50, 0.58, 0.22).lerp(Color(0.26, 0.46, 0.16), patch).lerp(Color(0.38, 0.50, 0.18), n * 0.5)
	var dark := Color(0.12, 0.28, 0.10).lerp(Color(0.18, 0.34, 0.12), n)
	var c := Color(0.95, 0.86, 0.64).lerp(grass, smoothstep(2.0, 4.5, h))
	c = c.lerp(dark, smoothstep(10.0, 28.0, h) * 0.8)
	if h > 38.0:
		c = c.lerp(Color(0.5, 0.47, 0.42), smoothstep(38.0, 52.0, h))
	var rd := road_dist_at(x, z)
	if rd < 5.0:
		c = c.lerp(Color(0.56, 0.44, 0.29).lerp(Color(0.62, 0.5, 0.33), n), 1.0 - smoothstep(2.6, 5.0, rd))
	c.a = (1.0 - smoothstep(2.4, 4.8, rd)) if h > 0.5 else 0.0
	return c

func _build_terrain() -> void:
	terrain_mat = ShaderMaterial.new()
	var tsh: Shader = load("res://shaders/terrain.gdshader")
	if Game.quality == 0:
		var low := Shader.new()
		low.code = tsh.code.replace("// QUALITY_DEFINES", "#define LOW_Q")
		tsh = low
	terrain_mat.shader = tsh
	for k in ["sand", "grass", "forest", "rock", "road"]:
		terrain_mat.set_shader_parameter(k + "_alb", load("res://textures/terrain/%s_albedo.jpg" % k))
		terrain_mat.set_shader_parameter(k + "_nrm", load("res://textures/terrain/%s_normal.jpg" % k))
	var dt := _noise_tex(0.02, false, 5)
	dt.width = 512
	dt.height = 512
	dt.noise.seed = 31
	terrain_mat.set_shader_parameter("detail_tex", dt)
	var dn := _noise_tex(0.05, true, 3, 4.0)
	dn.noise.seed = 32
	terrain_mat.set_shader_parameter("detail_nrm", dn)
	var cn := FastNoiseLite.new()
	cn.noise_type = FastNoiseLite.TYPE_CELLULAR
	cn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	cn.frequency = 0.03
	cn.fractal_type = FastNoiseLite.FRACTAL_NONE
	var ct := NoiseTexture2D.new()
	ct.noise = cn
	ct.width = 256
	ct.height = 256
	ct.seamless = true
	terrain_mat.set_shader_parameter("caustic_tex", ct)
	var mat: Material = terrain_mat
	var root := Node3D.new()
	root.name = "Terrain"
	add_child(root)
	for cz in range(0, N - 1, CHUNK_CELLS):
		for cx in range(0, N - 1, CHUNK_CELLS):
			var x1: int = mini(cx + CHUNK_CELLS, N - 1)
			var z1: int = mini(cz + CHUNK_CELLS, N - 1)
			var w := x1 - cx + 1
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
			var tans := PackedFloat32Array()
			for j in range(cz, z1 + 1):
				for i in range(cx, x1 + 1):
					var h := heights[j * N + i]
					var hl := heights[j * N + maxi(i - 1, 0)]
					var hr := heights[j * N + mini(i + 1, N - 1)]
					var hd := heights[maxi(j - 1, 0) * N + i]
					var hu := heights[mini(j + 1, N - 1) * N + i]
					var nrm := Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()
					var x := -HALF + i * STEP
					var z := -HALF + j * STEP
					verts.append(Vector3(x, h, z))
					norms.append(nrm)
					var tc := _terrain_color(h, nrm, x, z)
					if tc.a > 0.999 and road_dist_at(x, z) > 4.8:
						tc.a = 0.0
					cols.append(tc)
					var tg := Vector3(1, 0, 0) - nrm * nrm.x
					tg = tg.normalized()
					tans.append_array(PackedFloat32Array([tg.x, tg.y, tg.z, 1.0]))
			var idx := PackedInt32Array()
			for j in range(z1 - cz):
				for i in range(x1 - cx):
					var a := j * w + i
					var b := a + 1
					var c := a + w
					var d := c + 1
					idx.append_array(PackedInt32Array([a, b, c, b, d, c]))
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = norms
			arrays[Mesh.ARRAY_COLOR] = cols
			arrays[Mesh.ARRAY_TANGENT] = tans
			arrays[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			root.add_child(mi)
	# Collision: one height map for the whole island.
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	var hm := HeightMapShape3D.new()
	hm.map_width = N
	hm.map_depth = N
	hm.map_data = heights
	cs.shape = hm
	cs.scale = Vector3(STEP, 1.0, STEP)
	body.add_child(cs)
	add_child(body)

# ------------------------------------------------------------------ water
func _noise_tex(freq: float, normal: bool, octaves: int = 3, bump: float = 7.0) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = octaves
	var t := NoiseTexture2D.new()
	t.noise = n
	t.width = 256
	t.height = 256
	t.seamless = true
	t.as_normal_map = normal
	t.bump_strength = bump
	return t

func _build_water() -> void:
	water_mat = ShaderMaterial.new()
	var wsh: Shader = load("res://shaders/water.gdshader")
	if Game.quality >= 2:
		var refr := Shader.new()
		refr.code = wsh.code.replace("// QUALITY_DEFINES", "#define REFRACT")
		wsh = refr
	water_mat.shader = wsh
	water_mat.set_shader_parameter("normal_a", _noise_tex(0.012, true, 3, 6.0))
	var nb := _noise_tex(0.03, true, 2, 5.0)
	nb.noise.seed = 77
	water_mat.set_shader_parameter("normal_b", nb)
	var ft := _noise_tex(0.02, false, 4)
	ft.noise.seed = 5
	water_mat.set_shader_parameter("foam_tex", ft)
	water_node = MeshInstance3D.new()
	water_node.name = "Water"
	water_node.mesh = _water_mesh()
	water_node.material_override = water_mat
	water_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_node.extra_cull_margin = 4.0
	add_child(water_node)

var water_node: MeshInstance3D
var terrain_mat: ShaderMaterial
var grass_mat: ShaderMaterial

## Non-uniform grid: ~4 m spacing near the camera, ~70 m at the horizon (25k triangles).
func _water_mesh() -> ArrayMesh:
	var k_max := 56
	var coords: Array[float] = []
	for i in range(-k_max, k_max + 1):
		var a := absf(float(i))
		coords.append(signf(float(i)) * (4.0 * a + 0.0075 * a * a * a))
	var n := coords.size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tans := PackedFloat32Array()
	for j in n:
		for i in n:
			verts.append(Vector3(coords[i], 0.0, coords[j]))
			norms.append(Vector3.UP)
			tans.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 1.0]))
	var idx := PackedInt32Array()
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			idx.append_array(PackedInt32Array([a, a + 1, a + n, a + 1, a + n + 1, a + n]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tans
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-1700, -6, -1700), Vector3(3400, 12, 3400))
	return mesh

# ------------------------------------------------------------------ sky / light
func _build_environment() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("cloud_tex", _noise_tex(0.012, false, 4))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 8.0
	env.glow_enabled = Game.quality > 0
	env.glow_intensity = 0.35
	env.glow_strength = 0.8
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.fog_sun_scatter = 0.06
	env.fog_enabled = true
	env.fog_density = 0.0006
	env.fog_sky_affect = 0.0
	env.fog_light_color = Color(0.62, 0.80, 0.94)
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 2.0
	add_child(sun)
	Game.apply_graphics(get_viewport(), sun)

func set_underwater(on: bool) -> void:
	if on == _underwater:
		return
	_underwater = on
	if on:
		env.fog_light_color = Color(0.05, 0.38, 0.55)
		env.fog_density = 0.045
		env.fog_sky_affect = 1.0
	else:
		env.fog_density = lerpf(0.0006, 0.0028, rain)
		env.fog_sky_affect = 0.0
		_apply_time_of_day(true)

func sun_direction() -> Vector3:
	var h := (tod - 6.0) / 12.0 * PI
	return Vector3(cos(h), sin(h), 0.35).normalized()

func _apply_time_of_day(_force: bool = false) -> void:
	var sd := sun_direction()
	var up := sd.y
	var day := smoothstep(-0.08, 0.25, up)
	day_factor = day
	var sunset := 1.0 - smoothstep(0.0, 0.35, absf(up)) if up > -0.25 else 0.0
	sunset *= smoothstep(-0.25, 0.0, up)
	var ldir := sd if up > 0.0 else -sd
	sun.basis = Basis.looking_at(-ldir, Vector3.UP if absf(ldir.y) < 0.99 else Vector3.RIGHT)
	var sun_e := 1.55 * smoothstep(0.0, 0.3, up)
	var moon_e := 0.38 * smoothstep(0.0, 0.3, -up)
	sun.light_energy = (sun_e + moon_e) * (1.0 - 0.45 * rain)
	sky_mat.set_shader_parameter("cloud_cover", lerpf(0.55, 0.92, rain))
	sky_mat.set_shader_parameter("gloom", rain)
	var warm := Color(1.0, 0.62, 0.35).lerp(Color(1.0, 0.97, 0.90), smoothstep(0.05, 0.5, up))
	sun.light_color = warm if up > 0.0 else Color(0.55, 0.65, 1.0)
	sky_mat.set_shader_parameter("sun_dir", sd)
	sky_mat.set_shader_parameter("day", day)
	sky_mat.set_shader_parameter("sunset", sunset)
	env.ambient_light_energy = lerpf(0.9, 1.0, day) * (1.0 - 0.25 * rain)
	water_mat.set_shader_parameter("day", lerpf(day, day * 0.75, rain))
	var tint := Color(0.62, 0.82, 0.97).lerp(Color(1.0, 0.62, 0.42), sunset * 0.7).lerp(Color(0.5, 0.55, 0.6), rain * 0.6)
	water_mat.set_shader_parameter("sky_tint", tint)
	if terrain_mat:
		terrain_mat.set_shader_parameter("sun_up", clampf(up * 3.0, 0.0, 1.0) * (1.0 - 0.6 * rain))
	if not _underwater:
		env.fog_density = lerpf(0.0006, 0.0028, rain)
		var hor_day := Color(0.62, 0.82, 0.96).lerp(Color(1.0, 0.55, 0.3), sunset * 0.6)
		env.fog_light_color = Color(0.05, 0.07, 0.15).lerp(hor_day, day)

func _process(delta: float) -> void:
	wave_time += delta
	var cam := get_viewport().get_camera_3d()
	if cam and water_node:
		water_node.global_position = Vector3(snappedf(cam.global_position.x, 8.0), 0.0, snappedf(cam.global_position.z, 8.0))
	water_mat.set_shader_parameter("wtime", wave_time)
	if terrain_mat:
		terrain_mat.set_shader_parameter("wtime", wave_time)
	_env_timer -= delta
	if _env_timer <= 0.0:
		_env_timer = 0.2
		if Game.day_night:
			tod = fposmod(tod + 0.2 * 24.0 / (30.0 * 60.0), 24.0)
		_apply_time_of_day()

# ------------------------------------------------------------------ minimap
func _build_minimap() -> void:
	var sz := 192
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var cell := HALF * 2.0 / sz
	for py in sz:
		for px in sz:
			var x := -HALF + (px + 0.5) * cell
			var z := -HALF + (py + 0.5) * cell
			var h := get_height(x, z)
			var c: Color
			if h < -4.0:
				c = Color(0.05, 0.30, 0.55)
			elif h < 0.0:
				c = Color(0.12, 0.62, 0.70)
			elif h < 2.4:
				c = Color(0.90, 0.82, 0.60)
			else:
				c = Color(0.20, 0.50, 0.18).lerp(Color(0.10, 0.28, 0.10), clampf(h / 30.0, 0.0, 1.0))
				if h > 40.0:
					c = Color(0.5, 0.47, 0.42)
			if h >= 0.5 and road_dist_at(x, z) < 3.5:
				c = Color(0.62, 0.48, 0.30)
			if h >= 0.0:
				var slope := (get_height(x + cell, z) - h) * 0.12
				c = c * clampf(0.85 - slope, 0.55, 1.25)
				c.a = 1.0
			img.set_pixel(px, py, c)
	minimap_tex = ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ vegetation
func _in_site(x: float, z: float, margin: float) -> bool:
	for key in sites:
		var s: Dictionary = sites[key]
		if Vector2(x - s["x"], z - s["z"]).length() < s["r"] * margin:
			return true
	return false

func _chunk_key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor((x + HALF) / VEG_CHUNK)), int(floor((z + HALF) / VEG_CHUNK)))

func _build_vegetation() -> void:
	veg_mat = ShaderMaterial.new()
	veg_mat.shader = load("res://shaders/vegetation.gdshader")
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	# chunk -> {"palm": [Transform3D], ...}; transforms are stored in world space first.
	var buckets: Dictionary = {}
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = veg_mat.shader
	grass_mat.set_shader_parameter("height_ref", 0.6)
	grass_mat.set_shader_parameter("sway", 0.5)
	grass_mat.set_shader_parameter("speed", 2.0)
	var kinds := ["palm", "tree", "bush", "fern", "rock", "grass"]
	var targets := {"palm": 1000, "tree": 1300, "bush": 1700, "fern": 1700, "rock": 140, "grass": [0, 1800, 4200, 7000][Game.quality]}
	var vs := Game.veg_scale()
	for kind in kinds:
		var want: int = int(targets[kind] * (0.75 + 0.25 * vs))
		var got := 0
		var attempts := 0
		while got < want and attempts < want * 40:
			attempts += 1
			var ang := rng.randf() * TAU
			var rad := sqrt(rng.randf()) * 470.0
			var x := cos(ang) * rad
			var z := sin(ang) * rad
			var h := get_height(x, z)
			var nrm := get_normal(x, z)
			var r := coast_radius(atan2(z, x))
			var t := r - Vector2(x, z).length()
			var ok := false
			match kind:
				"palm":
					ok = nrm.y > 0.82 and h > 0.7 and (h < 9.0 or rng.randf() < 0.25) and not _in_site(x, z, 0.8)
				"tree":
					ok = nrm.y > 0.8 and t > 45.0 and h > 3.0 and h < 34.0 and not _in_site(x, z, 1.05)
				"bush":
					ok = nrm.y > 0.7 and h > 1.0 and h < 40.0 and not _in_site(x, z, 0.9)
				"fern":
					ok = nrm.y > 0.75 and t > 30.0 and h < 36.0 and not _in_site(x, z, 0.9)
				"grass":
					ok = nrm.y > 0.82 and h > 2.8 and h < 30.0 and t > 10.0 and not _in_site(x, z, 0.55)
				"rock":
					ok = h > -0.5 and (nrm.y < 0.85 or h > 30.0 or rng.randf() < 0.15) and not _in_site(x, z, 0.9)
			if ok and road_dist_at(x, z) < (4.5 if kind == "bush" or kind == "fern" else 7.0):
				ok = false
			if not ok:
				continue
			got += 1
			var key := _chunk_key(x, z)
			if not buckets.has(key):
				buckets[key] = {"palm": [], "tree": [], "bush": [], "fern": [], "rock": [], "grass": []}
			if kind == "grass":
				for g in 7:
					var gx := x + rng.randf_range(-2.6, 2.6)
					var gz := z + rng.randf_range(-2.6, 2.6)
					if road_dist_at(gx, gz) < 3.2:
						continue
					var gkey := _chunk_key(gx, gz)
					if not buckets.has(gkey):
						buckets[gkey] = {"palm": [], "tree": [], "bush": [], "fern": [], "rock": [], "grass": []}
					var gs := rng.randf_range(0.8, 1.5)
					buckets[gkey]["grass"].append(Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)).scaled(Vector3(gs, gs, gs)), Vector3(gx, get_height(gx, gz) - 0.03, gz)))
				continue
			var yaw := rng.randf() * TAU
			var s := 1.0
			var basis := Basis()
			match kind:
				"palm":
					s = rng.randf_range(0.8, 1.35)
					basis = Basis.from_euler(Vector3(rng.randf_range(-0.07, 0.07), yaw, rng.randf_range(-0.07, 0.07)))
				"tree":
					s = rng.randf_range(0.85, 1.5)
					basis = Basis.from_euler(Vector3(0, yaw, 0))
				"bush":
					s = rng.randf_range(0.7, 1.6)
					basis = Basis.from_euler(Vector3(0, yaw, 0))
				"fern":
					s = rng.randf_range(0.8, 1.8)
					basis = Basis.from_euler(Vector3(0, yaw, 0))
				"rock":
					s = rng.randf_range(0.6, 3.2)
					basis = Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), yaw, rng.randf_range(-0.3, 0.3)))
			var xf := Transform3D(basis.scaled(Vector3(s, s * (1.0 if kind != "rock" else rng.randf_range(0.7, 1.2)), s)), Vector3(x, h - 0.12, z))
			buckets[key][kind].append(xf)
	# Meshes (external CC0 models are used automatically if present in res://models/).
	var m_palm_hi := Assets.try_mesh("palm") if Assets.has_model("palm") else MeshLib.palm(0)
	var m_palm_lo := MeshLib.palm(1) if not Assets.has_model("palm") else m_palm_hi
	var m_tree := Assets.try_mesh("jungle_tree") if Assets.has_model("jungle_tree") else MeshLib.jungle_tree(0)
	var m_tree_lo := MeshLib.jungle_tree(1) if not Assets.has_model("jungle_tree") else m_tree
	var m_bush := Assets.try_mesh("bush") if Assets.has_model("bush") else MeshLib.bush()
	var m_fern := Assets.try_mesh("fern") if Assets.has_model("fern") else MeshLib.fern()
	var m_rock := Assets.try_mesh("rock") if Assets.has_model("rock") else MeshLib.rock()
	var m_grass := MeshLib.grass_tuft()
	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.32
	trunk_shape.height = 4.0
	var tree_shape := CylinderShape3D.new()
	tree_shape.radius = 0.55
	tree_shape.height = 5.0
	_shapes.append(trunk_shape)
	_shapes.append(tree_shape)
	var space := get_world_3d().space
	for key in buckets:
		var b: Dictionary = buckets[key]
		var center := Vector3(-HALF + (key.x + 0.5) * VEG_CHUNK, 0.0, -HALF + (key.y + 0.5) * VEG_CHUNK)
		# rocks use the same material, but without sway (alpha 0 + tiny height ref)
		_add_mmi(b["palm"], m_palm_hi, center, 0.0, 105.0 * vs, true)
		_add_mmi(b["palm"], m_palm_lo, center, 75.0 * vs, 330.0 * vs, false)
		_add_mmi(b["tree"], m_tree, center, 0.0, 120.0 * vs, true)
		_add_mmi(b["tree"], m_tree_lo, center, 90.0 * vs, 270.0 * vs, false)
		_add_mmi(b["bush"], m_bush, center, 0.0, 100.0 * vs, false)
		_add_mmi(b["fern"], m_fern, center, 0.0, 80.0 * vs, false)
		_add_mmi(b["rock"], m_rock, center, 0.0, 260.0 * vs, false)
		if not b["grass"].is_empty():
			_add_mmi(b["grass"], m_grass, center, 0.0, 42.0 * vs, false, grass_mat)
		# trunk collision through the physics server (no nodes)
		var body := PhysicsServer3D.body_create()
		_veg_bodies.append(body)
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_space(body, space)
		PhysicsServer3D.body_set_collision_layer(body, 1)
		PhysicsServer3D.body_set_collision_mask(body, 0)
		for xf: Transform3D in b["palm"]:
			PhysicsServer3D.body_add_shape(body, trunk_shape.get_rid(), Transform3D(Basis(), xf.origin + Vector3(0, 2.0, 0)))
		for xf: Transform3D in b["tree"]:
			PhysicsServer3D.body_add_shape(body, tree_shape.get_rid(), Transform3D(Basis(), xf.origin + Vector3(0, 2.5, 0)))
		for xf: Transform3D in b["rock"]:
			var sc: float = xf.basis.get_scale().x
			if sc > 1.5:
				var rs := SphereShape3D.new()
				rs.radius = sc * 0.8
				_shapes.append(rs)
				PhysicsServer3D.body_add_shape(body, rs.get_rid(), Transform3D(Basis(), xf.origin + Vector3(0, sc * 0.4, 0)))

func _add_mmi(xforms: Array, mesh: Mesh, center: Vector3, vis_begin: float, vis_end: float, shadows: bool, mat_override: Material = null) -> void:
	if xforms.is_empty() or mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		var xf: Transform3D = xforms[i]
		xf.origin -= center
		mm.set_instance_transform(i, xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat_override if mat_override else veg_mat
	mmi.position = center
	mmi.visibility_range_begin = vis_begin
	mmi.visibility_range_end = vis_end
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and Game.quality > 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_veg_root.add_child(mmi)

func _exit_tree() -> void:
	for b in _veg_bodies:
		PhysicsServer3D.free_rid(b)
	_veg_bodies.clear()
