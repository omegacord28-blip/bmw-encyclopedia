extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage19.gd
## Stage 19: level ground under the roads, American houses with lawns, slab sidewalks, real car shapes.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _surface(list: Array, name: String) -> Variant:
	for entry: Array in list:
		if entry[0] == name:
			return entry[1]
	return null


func _tri_count(arrays: Variant) -> int:
	return 0 if arrays == null else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3


func _init() -> void:
	Terrain.setup()
	check(ChunkBuilder.Y_FOOT < ChunkBuilder.Y_ROAD, "footpaths and tracks lie below the road surface (%.2f < %.2f)" % [ChunkBuilder.Y_FOOT, ChunkBuilder.Y_ROAD])

	# ---------------------------------------------------------------- level ground under roads
	var n := 0
	var within_035 := 0
	var within_012 := 0
	var worst := 0.0
	for key: Vector2i in [Vector2i(-1, 31), Vector2i(-2, 13), Vector2i(5, 13), Vector2i(-14, 23), Vector2i(0, 0), Vector2i(10, -12), Vector2i(-16, 4)]:
		var data := WorldData.load_chunk(key.x, key.y)
		for r: Dictionary in data.get("r", []):
			if int(r.get("l", 2)) <= 0 or int(r.get("st", 0)) != 0 or int(r.get("br", 0)) == 1:
				continue
			var pts: Array = r["p"]
			var half := float(r.get("w", 7.0)) * 0.5
			for i in pts.size() - 1:
				var a := Vector2(pts[i][0], pts[i][1])
				var b := Vector2(pts[i + 1][0], pts[i + 1][1])
				var len := a.distance_to(b)
				if len < 1.0:
					continue
				var nrm := Vector2(-(b.y - a.y), b.x - a.x) / len
				for s in range(0, int(len / 6.0) + 1):
					var c := a.lerp(b, minf(s * 6.0 / len, 1.0))
					var h0 := Terrain.height(c.x, c.y)
					var m := maxf(absf(Terrain.height(c.x + nrm.x * half, c.y + nrm.y * half) - h0),
						absf(Terrain.height(c.x - nrm.x * half, c.y - nrm.y * half) - h0))
					n += 1
					worst = maxf(worst, m)
					if m <= 0.35:
						within_035 += 1
					if m <= 0.12:
						within_012 += 1
	check(n > 400, "%d road stations sampled" % n)
	check(float(within_035) / n >= 0.985, "the ground across a road stays within 0.35 m of its centre at %.1f %% of the stations (worst %.2f m)" % [100.0 * within_035 / n, worst])
	check(float(within_012) / n >= 0.93, "...and within 0.12 m at %.1f %%" % (100.0 * within_012 / n))

	# ---------------------------------------------------------------- house geometry
	var rect := ChunkBuilder._min_rect(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 6), Vector2(0, 6)]).duplicate())
	check(absf(float(rect["la"]) - 5.0) < 0.01 and absf(float(rect["lb"]) - 3.0) < 0.01 and absf(float(rect["area"]) - 60.0) < 0.1, "smallest rectangle of a 10 x 6 footprint")
	var rot := PackedVector2Array()
	for p in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 6), Vector2(0, 6)]:
		rot.append((p as Vector2).rotated(0.52) + Vector2(100, 40))
	var rr := ChunkBuilder._min_rect(rot)
	check(absf(float(rr["la"]) - 5.0) < 0.02 and absf(float(rr["lb"]) - 3.0) < 0.02 and (rr["c"] as Vector2).distance_to(Vector2(5, 3).rotated(0.52) + Vector2(100, 40)) < 0.05,
		"…also when it is turned (centre and half sizes are right)")

	var key := Vector2i(-1, 31)
	var data := WorldData.load_chunk(key.x, key.y)
	var det := 0
	var att := 0
	var lawns := 0
	var fronts := 0
	for b: Dictionary in data["b"]:
		match int(b.get("t", 0)):
			1:
				det += 1
			2:
				att += 1
		if b.has("lw"):
			lawns += 1
		if b.has("f"):
			fronts += 1
	check(det > 30 and att >= 0 and lawns > 40 and fronts >= lawns, "the converter marked houses in a chunk: %d detached, %d attached, %d with a lawn, %d with a front" % [det, att, lawns, fronts])
	var size := 250.0
	var centre := Vector3((key.x + 0.5) * size, 0.0, (key.y + 0.5) * size)
	var prep := ChunkBuilder.prepare(data, centre, size)
	var siding := _tri_count(_surface(prep["hi"], "w3"))
	var brick := _tri_count(_surface(prep["hi"], "w0"))
	var roof := _tri_count(_surface(prep["hi"], "roof"))
	var trim := _tri_count(_surface(prep["hi"], "trim"))
	var lawn_tris := _tri_count(_surface(prep["ground"], "lawn"))
	check(siding > 200 and brick > 100, "siding (%d triangles) and brick (%d) walls" % [siding, brick])
	check(roof > 400 and trim > 300, "roofs (%d) and doors / garage doors / gable ends (%d)" % [roof, trim])
	check(lawn_tris > 200, "front lawns on the ground (%d triangles)" % lawn_tris)
	check(_tri_count(_surface(prep["lo"], "roof")) > 100 and _surface(prep["lo"], "trim") != null, "the far-away (low detail) buildings have roofs too")
	# a gabled house stands above its walls: the highest roof vertex is above the highest wall of its own kind
	var rv: PackedVector3Array = (_surface(prep["hi"], "roof") as Array)[Mesh.ARRAY_VERTEX]
	var hi_y := -1000.0
	for v in rv:
		hi_y = maxf(hi_y, v.y)
	check(hi_y > 25.0, "roof geometry stands at its real elevation (%.1f m)" % hi_y)
	# no lawn lies on top of a building
	var polys: Array[PackedVector2Array] = []
	for b: Dictionary in data["b"]:
		var pp := PackedVector2Array()
		for p: Array in b["p"]:
			pp.append(Vector2(float(p[0]), float(p[1])))
		polys.append(pp)
	var lv: PackedVector3Array = (_surface(prep["ground"], "lawn") as Array)[Mesh.ARRAY_VERTEX]
	var inside := 0
	var tested := 0
	for t in range(0, lv.size(), 3):
		var c := (lv[t] + lv[t + 1] + lv[t + 2]) / 3.0
		var w := Vector2(c.x + centre.x, c.z + centre.z)
		tested += 1
		for pp in polys:
			if Geometry2D.is_point_in_polygon(w, pp):
				inside += 1
				break
	check(tested > 0 and float(inside) / tested < 0.03, "lawns stay off the buildings (%d of %d triangles inside a footprint)" % [inside, tested])
	var res: Color = ChunkBuilder.AREA_COLOR["residential"]
	check(res.g > res.r and res.g > res.b and ChunkBuilder.GROUND_COLOR.g > ChunkBuilder.GROUND_COLOR.r, "residential and untagged ground are green")

	# ---------------------------------------------------------------- textures
	var swi := Image.load_from_file("res://assets/textures/sidewalk.png")      # the source image (imports are compressed)
	var joint := swi.get_pixel(256, 128).r
	var slab := swi.get_pixel(128, 128).r
	check(slab > 0.0 and joint < slab * 0.85, "sidewalk texture: dark joints between slabs (joint %.2f, slab %.2f)" % [joint, slab])
	var joint2 := swi.get_pixel(128, 256).r
	check(joint2 < slab * 0.85, "…in both directions, 2 m squares on a 4 m tile")
	var lw := Image.load_from_file("res://assets/textures/lawn.png")
	var bright := 0.0
	var dark := 0.0
	for x in range(0, 512, 4):
		bright += lw.get_pixel(x, 32).g
		dark += lw.get_pixel(x, 96).g
	check(bright > dark * 1.05, "lawn texture: light and dark mowing stripes")
	check(WorldMaterials.get_mat("lawn").albedo_texture != null and WorldMaterials.get_mat("w3").albedo_texture != null
		and WorldMaterials.get_mat("w3").emission_texture != null, "lawn and house-siding materials have their textures")

	# ---------------------------------------------------------------- cars
	var ok_shape := true
	var detail := ""
	for type in CarModel.TYPE_NAMES.size():
		var body := CarShape.build(type, 1)
		var mn := Vector3(INF, INF, INF)
		var mx := Vector3(-INF, -INF, -INF)
		var tris := 0
		for c in CarShape.CATS:
			var p: CarShape.Part = body.parts[c]
			tris += p.v.size() / 3
			for v in p.v:
				mn = mn.min(v)
				mx = mx.max(v)
		var d: Array = CarModel.DIMS[type]
		var w: float = d[0]
		var l: float = d[2]
		var good := tris >= 150 and tris <= 700 and mx.x <= w * 0.5 + 0.25 and mn.x >= -w * 0.5 - 0.25 \
			and mn.z >= -l * 0.5 - 0.1 and mx.z <= l * 0.5 + 0.1 and mn.y >= 0.2 and absf(mx.y - CarShape.roof_y(type)) < 0.35 \
			and CarShape.wheel_x(type) + CarShape.WHEEL_W * 0.5 <= w * 0.5
		if type == CarModel.TAXI or type == CarModel.POLICE:
			good = good and tris >= 150
		detail += " %s=%d" % [CarModel.TYPE_NAMES[type], tris]
		if not good:
			ok_shape = false
			print("      bad shape %s: tris %d min %s max %s" % [CarModel.TYPE_NAMES[type], tris, mn, mx])
	check(ok_shape, "all 7 car bodies: sensible size, height and triangle count (%s )" % detail)
	var parked := CarModel.parked_mesh()
	var ptris := 0
	for s in parked.get_surface_count():
		ptris += _tri_count(parked.surface_get_arrays(s))
	check(parked.get_surface_count() == 2 and ptris >= 200 and ptris <= 420, "the parked-car mesh has 2 surfaces and %d triangles" % ptris)
	var uvs: PackedVector2Array = parked.surface_get_arrays(1)[Mesh.ARRAY_TEX_UV]
	var uok := not uvs.is_empty()
	for uv in uvs:
		var idx := int(floor(uv.x * 8.0))
		if idx < 0 or idx > 6:
			uok = false
	check(uok, "its trim triangles point at palette colours 0..6")
	var tex := CarModel.trim_texture().get_image()
	check(tex.get_width() == 8 and tex.get_pixel(2, 0).r > 0.9 and tex.get_pixel(3, 0).r > 0.6 and tex.get_pixel(3, 0).g < 0.2, "the trim palette has head light, tail light, ... colours")

	var car := Car.new(CarModel.SUV, Color(0.2, 0.4, 0.6))
	root.add_child(car)
	var body_mi := car.get_node("Body") as MeshInstance3D
	check(body_mi != null and body_mi.mesh.get_surface_count() >= 5, "a Car has one body mesh with %d surfaces (paint, glass, trim, lights ...)" % (body_mi.mesh.get_surface_count() if body_mi != null else 0))
	var paint := car.get_meta("paint_mat") as StandardMaterial3D
	check(paint != null and paint.albedo_color.is_equal_approx(Color(0.2, 0.4, 0.6)), "the paint material carries the car's colour")
	car.repaint(Color(0.9, 0.1, 0.1))
	check(paint.albedo_color.is_equal_approx(Color(0.9, 0.1, 0.1)) and car.color.is_equal_approx(Color(0.9, 0.1, 0.1)), "respray changes only the paint")
	var wheel_found := false
	for c in car.get_children():
		if c is VehicleWheel3D:
			wheel_found = true
			check(absf(absf((c as VehicleWheel3D).position.x) - CarShape.wheel_x(CarModel.SUV)) < 0.001, "wheels sit inside the body width (x = %.2f)" % absf((c as VehicleWheel3D).position.x))
			break
	check(wheel_found, "the Car has its four physical wheels")
	var cop := Car.new(CarModel.POLICE, Color(0.06, 0.07, 0.1))
	root.add_child(cop)
	check(cop.light_bar != null and cop.light_bar.position.y > CarShape.roof_y(CarModel.POLICE), "the police light bar sits on the roof (%.2f m)" % cop.light_bar.position.y)
	var wm := CarModel.wheel_mesh()
	check(wm.mesh.get_surface_count() == 3 and absf(wm.rotation_degrees.z - 90.0) < 0.01, "a wheel is a tyre + rim + hub, lying on its side")
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
