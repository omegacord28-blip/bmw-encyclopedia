extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage20.gd
## Stage 20: people with real shapes, four tree species, yard and street details (mailboxes, hydrants, bins, fences,
## cars on driveways, utility poles with wires), brake lights.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _tris(m: ArrayMesh) -> int:
	var t := 0
	for s in m.get_surface_count():
		t += (m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t


func _surface(list: Array, name: String) -> Variant:
	for entry: Array in list:
		if entry[0] == name:
			return entry[1]
	return null


## Number of vertices of a surface whose colour is within 0.02 of `col`.
func _colored(arrays: Variant, col: Color) -> int:
	if arrays == null:
		return 0
	var n := 0
	for c in (arrays[Mesh.ARRAY_COLOR] as PackedColorArray):
		if absf(c.r - col.r) < 0.02 and absf(c.g - col.g) < 0.02 and absf(c.b - col.b) < 0.02:
			n += 1
	return n


func _init() -> void:
	Terrain.setup()

	# ---------------------------------------------------------------- people
	var total := 0
	var top := -INF
	var bottom := INF
	var parts := {"torso": [PersonShape.torso(), 1.16], "head": [PersonShape.head(), 1.6], "hair": [PersonShape.hair(), 1.6],
		"arm": [PersonShape.arm(), 1.42], "hand": [PersonShape.hand(), 1.42], "leg": [PersonShape.leg(), 0.87]}
	for name: String in parts:
		var m: ArrayMesh = parts[name][0]
		var y0: float = parts[name][1]
		total += _tris(m) * (2 if name in ["arm", "hand", "leg"] else 1)
		for v in (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			top = maxf(top, v.y + y0)
			bottom = minf(bottom, v.y + y0)
	check(top > 1.65 and top < 1.9 and absf(bottom) < 0.03, "a person stands on the ground and is %.2f m tall (feet at %.2f)" % [top, bottom])
	check(total >= 400 and total <= 1100, "a whole person is %d triangles" % total)
	var leg_cols := PersonShape.leg().surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray
	var dark := 0
	var white := 0
	for c in leg_cols:
		if c.r < 0.2:
			dark += 1
		if c.r > 0.9:
			white += 1
	check(dark > 20 and white > 20, "the leg mesh has dark shoes (%d vertices) on white trousers (%d)" % [dark, white])
	var head_cols := PersonShape.head().surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray
	var eyes := 0
	for c in head_cols:
		if c.r < 0.15:
			eyes += 1
	check(eyes >= 12, "the head has dark eyes (%d vertices)" % eyes)
	check(PersonShape.torso() == PersonShape.torso() and PersonShape.hair().get_surface_count() == 1, "the meshes are built once and shared")

	# ---------------------------------------------------------------- trees
	check(TreeMeshes.KINDS == 4, "four tree species")
	var heights := []
	var ok_trees := true
	for k in TreeMeshes.KINDS:
		var m := TreeMeshes.get_mesh(k)
		var tr := _tris(m)
		var mx := 0.0
		for v in (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			mx = maxf(mx, v.y)
		heights.append("%.1f m / %d" % [mx, tr])
		if tr < 25 or tr > 170 or mx < 6.5 or mx > 10.0:
			ok_trees = false
	check(ok_trees, "every species is 6.5-10 m tall and under 170 triangles (%s)" % ", ".join(heights))
	var birch_cols := TreeMeshes.get_mesh(3).surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray
	var white_trunk := 0
	for c in birch_cols:
		if c.r > 0.8 and c.g > 0.8:
			white_trunk += 1
	check(white_trunk > 20, "the birch has a white trunk")
	# a wooded chunk gets all the broadleaf species, spread by position
	var wooded := WorldData.load_chunk(-15, 24)
	var wp := ChunkBuilder.prepare(wooded, Vector3((-15 + 0.5) * 250.0, 0.0, (24 + 0.5) * 250.0), 250.0)
	var counts: Array[int] = []
	var sum := 0
	for entry: Array in wp["trees"]:
		counts.append(int(entry[0]))
		sum += int(entry[0])
	check(wp["trees"].size() == 4 and counts[0] > 20 and counts[2] > 10 and counts[3] > 3 and counts[1] >= 0 and sum >= 200,
		"a wooded chunk has oaks %d, spruces %d, maples %d, birches %d" % [counts[0], counts[1], counts[2], counts[3]])

	# ---------------------------------------------------------------- yards and streets
	var key := Vector2i(-1, 31)
	var data := WorldData.load_chunk(key.x, key.y)
	var prep := ChunkBuilder.prepare(data, Vector3((key.x + 0.5) * 250.0, 0.0, (key.y + 0.5) * 250.0), 250.0)
	var pr: Variant = _surface(prep["props"], "props")
	check(pr != null and (pr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3 > 3000, "the props mesh of a street chunk has %d triangles" % ((pr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3 if pr != null else 0))
	check(_colored(pr, Color(0.12, 0.25, 0.55)) > 100, "mailboxes (blue) stand at the pavements (%d vertices)" % _colored(pr, Color(0.12, 0.25, 0.55)))
	check(_colored(pr, Color(0.78, 0.10, 0.08)) > 0, "fire hydrants (red) stand at the pavements")
	check(_colored(pr, Color(0.94, 0.94, 0.92)) > 100, "white picket fences (%d vertices)" % _colored(pr, Color(0.94, 0.94, 0.92)))
	check(_colored(pr, Color(0.30, 0.22, 0.15)) > 100 and _colored(pr, Color(0.08, 0.08, 0.09)) > 20, "utility poles and wires")
	var cars := int(prep["parked"][0])
	check(cars >= 5 and cars <= ChunkBuilder.MAX_PARKED and (prep["parked"][2] as PackedFloat32Array).size() == cars * 7, "family cars stand on the driveways (%d, each with its own collision box)" % cars)
	var again := ChunkBuilder.prepare(data, Vector3((key.x + 0.5) * 250.0, 0.0, (key.y + 0.5) * 250.0), 250.0)
	check(int(again["parked"][0]) == cars and _colored(_surface(again["props"], "props"), Color(0.78, 0.10, 0.08)) == _colored(pr, Color(0.78, 0.10, 0.08)),
		"a rebuilt chunk has the same cars and hydrants (the choice comes from the house id)")

	# ---------------------------------------------------------------- brake lights
	var a := Car.new(CarModel.SEDAN, Color(0.7, 0.1, 0.1))
	var b := Car.new(CarModel.HATCH, Color(0.1, 0.1, 0.7))
	root.add_child(a)
	root.add_child(b)
	var ta := a.get_meta("tail_mat") as StandardMaterial3D
	var tb := b.get_meta("tail_mat") as StandardMaterial3D
	check(ta != null and tb != null and ta != tb, "every car has its own tail-light material")
	check(is_equal_approx(ta.emission_energy_multiplier, CarShape.TAIL_DIM), "tail lights are dim when not braking")
	a.driven = true
	a.brake_in = 1.0
	for i in 4:
		await physics_frame
	check(is_equal_approx(ta.emission_energy_multiplier, CarShape.TAIL_BRAKE) and is_equal_approx(tb.emission_energy_multiplier, CarShape.TAIL_DIM),
		"braking lights only this car's tail lights (%.1f vs %.1f)" % [ta.emission_energy_multiplier, tb.emission_energy_multiplier])
	a.brake_in = 0.0
	for i in 4:
		await physics_frame
	check(is_equal_approx(ta.emission_energy_multiplier, CarShape.TAIL_DIM), "…and they dim when the brake is released")

	# ---------------------------------------------------------------- the game: pedestrians and the player
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:
		await process_frame
	for i in 5:
		await physics_frame
	var peds: PedestrianManager = main._peds
	var mmis := 0
	for c in peds.get_children():
		if c is MultiMeshInstance3D:
			mmis += 1
	check(mmis == 6, "pedestrians are drawn as 6 shared parts (torso, head, hair, arms, hands, legs)")
	for i in 200:
		await physics_frame
	var hairs := {}
	var from_palette := true
	for p in peds.peds:
		hairs[p.hair.to_html()] = true
		from_palette = from_palette and PedestrianManager.HAIRS.has(p.hair)
	check(peds.ped_count() > 0 and hairs.size() >= 2 and from_palette, "%d pedestrians with %d hair colours, all from the palette" % [peds.ped_count(), hairs.size()])
	var nmesh := 0
	var bad := 0
	for n in main._player.find_children("*", "MeshInstance3D", true, false):
		nmesh += 1
		var m := (n as MeshInstance3D).mesh
		if m is BoxMesh or m is CapsuleMesh or m is SphereMesh or m is CylinderMesh:
			bad += 1
	check(nmesh == 9 and bad == 0, "the player is made of %d shaped parts (no boxes or capsules)" % nmesh)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
