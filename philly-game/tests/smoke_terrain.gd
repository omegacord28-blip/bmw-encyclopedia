extends SceneTree
## Headless test:  godot --headless -s tests/smoke_terrain.gd
## Real elevation (USGS 3DEP): tile data, interpolation, collision that matches it, chunk meshes.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _init() -> void:
	check(Terrain.setup(), "terrain index loads")
	check(Terrain.min_height < 0.0 and Terrain.max_height > 100.0,
		"elevation range %.1f .. %.1f m" % [Terrain.min_height, Terrain.max_height])

	# heights at points checked against the GeoTIFF-derived tiles with numpy (tools/dem_check.py)
	var refs := [[0.0, 0.0, 51.4], [-1500.0, 2000.0, 69.0], [2500.0, -5000.0, 50.88], [-3000.0, 6000.0, 16.62],
		[1200.0, -3000.0, 72.7], [3800.0, 8000.0, 2.79]]
	var worst := 0.0
	for r: Array in refs:
		worst = maxf(worst, absf(Terrain.height(r[0], r[1]) - float(r[2])))
	check(worst < 0.8, "heights follow the DEM, only road corridors are levelled (worst error %.3f m)" % worst)

	# continuity across chunk borders (x = -125 is the border between chunks -1 and 0)
	var jump := 0.0
	for k in 40:
		var z := -4000.0 + k * 197.3
		jump = maxf(jump, absf(Terrain.height(-125.0 + 0.001, z) - Terrain.height(-125.0 - 0.001, z)))
		jump = maxf(jump, absf(Terrain.height(z * 0.3, 125.0 + 0.001) - Terrain.height(z * 0.3, 125.0 - 0.001)))
	check(jump < 0.01, "no jump across chunk borders (%.4f m)" % jump)
	check(Terrain.height(-99999.0, 0.0) == Terrain.height(-4000.0, 0.0), "outside the map the edge height continues")

	# the collision shape agrees with Terrain.height (same triangles)
	var center := Vector3(125.0, 0.0, 125.0)            # chunk (0, 0)
	var prep := ChunkBuilder.prepare({"cx": 0, "cz": 0}, center, 250.0)
	var node := ChunkBuilder.assemble(prep, center)
	root.add_child(node)
	await frames(3)
	var space := root.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var err := 0.0
	var misses := 0
	for k in 300:
		var x := rng.randf_range(5.0, 245.0)
		var z := rng.randf_range(5.0, 245.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 400.0, z), Vector3(x, -50.0, z))
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			misses += 1
			continue
		err = maxf(err, absf(hit["position"].y - (Terrain.height(x, z) + ChunkBuilder.Y_ROAD)))
	check(misses == 0 and err < 0.02, "300 rays hit the terrain collision within %.4f m of Terrain.height()" % err)
	node.queue_free()

	# chunk meshes: fine 64 x 64 cells, coarse 16 x 16 + skirts, no NaN, heights sit on the lattice
	var t: Dictionary = prep["terrain"]
	var fine: Array = t["hi"]
	var coarse: Array = t["lo"]
	check((fine[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 65 * 65, "fine mesh has 65 x 65 vertices")
	check((fine[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 64 * 64 * 6, "fine mesh has 8192 triangles")
	check((coarse[Mesh.ARRAY_INDEX] as PackedInt32Array).size() < 64 * 64 * 6 / 8, "coarse mesh is far lighter (%d tris)" % ((coarse[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3))
	var bad := 0
	var below := 0
	var grid := Terrain.tile(Vector2i(0, 0))
	var fv: PackedVector3Array = fine[Mesh.ARRAY_VERTEX]
	for k in fv.size():
		var v := fv[k]
		if is_nan(v.x) or is_nan(v.y) or is_nan(v.z):
			bad += 1
		if absf(v.y - grid[k]) > 0.001:
			below += 1
	check(bad == 0 and below == 0, "fine mesh vertices are exactly the lattice heights")
	var cv: PackedVector3Array = coarse[Mesh.ARRAY_VERTEX]
	var lowest := INF
	for k in 17 * 17:
		var gi := (k % 17) * 4
		var gj := (k / 17) * 4
		lowest = minf(lowest, grid[gj * 65 + gi] - cv[k].y)
	check(absf(lowest - TerrainMesh.COARSE_DROP) < 0.001, "coarse ground sits %.2f m under the fine one" % lowest)

	# a real chunk with roads, buildings and water drapes on the ground
	var meta := WorldData.load_meta()
	var key := Vector2i(0, 0)
	var data := WorldData.load_chunk(key.x, key.y)
	var prep2 := ChunkBuilder.prepare(data, Vector3(125.0, 0.0, 125.0), 250.0)
	var tris := 0
	for entry: Array in prep2["ground"]:
		tris += (entry[1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	check(tris > 0 and tris < 60000, "ground overlays: %d triangles" % tris)
	var lowv := INF
	var highv := -INF
	for entry: Array in prep2["ground"]:
		for v: Vector3 in entry[1][Mesh.ARRAY_VERTEX]:
			lowv = minf(lowv, v.y)
			highv = maxf(highv, v.y)
	check(lowv > Terrain.min_height - 3.0 and highv < Terrain.max_height + 30.0, "overlay heights are real elevations (%.1f .. %.1f)" % [lowv, highv])
	await _structures()
	await _hill_drive()
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)


## Builds the chunks around a world position (radius r) and adds them to the tree.
func _load_block(x: float, z: float, r: int) -> Array:
	var nodes := []
	var cx := floori(x / 250.0)
	var cz := floori(z / 250.0)
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var center := Vector3((cx + dx + 0.5) * 250.0, 0.0, (cz + dz + 0.5) * 250.0)
			var prep := ChunkBuilder.prepare(WorldData.load_chunk(cx + dx, cz + dz), center, 250.0)
			var node := ChunkBuilder.assemble(prep, center)
			root.add_child(node)
			nodes.append(node)
	return nodes


func _ray_down(from: Vector3, depth: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -depth, 0.0))
	return root.get_world_3d().direct_space_state.intersect_ray(q)


func _structures() -> void:
	# --- the Bustleton Avenue bridge over the Pennypack valley: deck ~10 m above the creek valley
	var nodes := _load_block(-2778.0, 6101.0, 1)
	await frames(3)
	var gy := Terrain.height(-2778.0, 6101.0)
	var deck := _ray_down(Vector3(-2778.0, gy + 60.0, 6101.0), 120.0)
	check(not deck.is_empty() and deck["position"].y - gy > 8.0,
		"bridge: a ray from above lands on the deck %.1f m over the valley floor" % (deck["position"].y - gy if not deck.is_empty() else -1.0))
	var below := _ray_down(Vector3(-2778.0, deck["position"].y - 2.0, 6101.0), 80.0)
	check(not below.is_empty() and absf(below["position"].y - (gy + ChunkBuilder.Y_ROAD)) < 0.05,
		"bridge: under the deck the valley floor is solid (%.2f m below the deck)" % (deck["position"].y - below["position"].y if not below.is_empty() else -1.0))
	for n: Node in nodes:
		n.queue_free()

	# --- Bristol Road passes under a railway embankment: cut, floor at road level, slab on top
	var tdata := WorldData.load_chunk(5, -16)
	var tn: Dictionary = (tdata["tn"] as Array)[0]
	var tp: Array = tn["p"]
	var mx := (float(tp[0][0]) + float(tp[tp.size() - 1][0])) * 0.5
	var mz := (float(tp[0][1]) + float(tp[tp.size() - 1][1])) * 0.5
	var floor_y := (float(tn["z"][0]) + float(tn["z"][tn["z"].size() - 1])) * 0.5
	var top_y := (float(tn["top"][0]) + float(tn["top"][tn["top"].size() - 1])) * 0.5
	nodes = _load_block(mx, mz, 1)
	await frames(3)
	var roof := _ray_down(Vector3(mx, top_y + 20.0, mz), 100.0)
	check(not roof.is_empty() and absf(roof["position"].y - top_y) < 0.2, "tunnel: the roof slab carries the ground above (%.2f vs %.2f)" % [
		roof["position"].y if not roof.is_empty() else -1.0, top_y])
	var inside := _ray_down(Vector3(mx, floor_y + 2.5, mz), 20.0)
	check(not inside.is_empty() and absf(inside["position"].y - (floor_y + ChunkBuilder.Y_ROAD)) < 0.3,
		"tunnel: the way through is open down to the road floor (%.2f vs %.2f)" % [inside["position"].y if not inside.is_empty() else -1.0, floor_y + ChunkBuilder.Y_ROAD])
	check(Terrain.height(mx, mz) <= floor_y + 0.3, "tunnel: the ground in the corridor is cut to the floor (%.2f)" % Terrain.height(mx, mz))
	for n: Node in nodes:
		n.queue_free()

	# --- a lake: the bed is cut 1.4 m below the surface; the surface is a flat sheet at its level
	var lx := 1098.9
	var lz := -6127.0
	var ldata := WorldData.load_chunk(floori(lx / 250.0), floori(lz / 250.0))
	var wy := -1.0
	for a: Dictionary in ldata["a"]:
		if a["k"] == "water" and a.has("wy") and Geometry2D.is_point_in_polygon(Vector2(lx, lz), PackedVector2Array(a["p"].map(func(p: Array) -> Vector2: return Vector2(p[0], p[1])))):
			wy = float(a["wy"])
	check(wy > 0.0, "lake: the converter measured a surface level (%.2f m)" % wy)
	check(absf(Terrain.height(lx, lz) - (wy - 1.4)) < 0.1, "lake: the bed lies 1.4 m below the surface (%.2f vs %.2f)" % [Terrain.height(lx, lz), wy - 1.4])
	var lprep := ChunkBuilder.prepare(ldata, Vector3((floori(lx / 250.0) + 0.5) * 250.0, 0.0, (floori(lz / 250.0) + 0.5) * 250.0), 250.0)
	var sheet := false
	for entry: Array in lprep["ground"]:
		if entry[0] == "water":
			for v: Vector3 in entry[1][Mesh.ARRAY_VERTEX]:
				if absf(v.y - wy) < 0.01:
					sheet = true
	check(sheet, "lake: the water surface is drawn flat at its level")

	# --- road graph: structures carry their own height profile, everything else follows the ground
	var graph := RoadGraph.new()
	check(graph.load_world(), "road graph loads")
	var with_z := 0
	var bad := 0
	for e: RoadGraph.Edge in graph.edges:
		if e.z.is_empty():
			var p := e.point_at(e.length * 0.5)
			if absf(e.y_at(e.length * 0.5) - Terrain.height(p.x, p.y)) > 0.001:
				bad += 1
		else:
			with_z += 1
			if absf(e.y_at(0.0) - e.z[0]) > 0.001 or absf(e.y_at(e.length) - e.z[e.z.size() - 1]) > 0.001:
				bad += 1
	check(with_z > 30 and bad == 0, "graph edges: %d bridge / tunnel edges carry a height profile, the rest follow the ground" % with_z)
	# a traffic car on a bridge edge rides the deck
	var bridge_edge := -1
	var best := 1.0e9
	for ei in graph.edges.size():
		var e: RoadGraph.Edge = graph.edges[ei]
		if not e.z.is_empty():
			var d := e.point_at(e.length * 0.5).distance_to(Vector2(-2778.0, 6101.0))
			if d < best:
				best = d
				bridge_edge = ei
	var npc := NpcCar.new()
	root.add_child(npc)
	npc.place(graph, bridge_edge, 1, graph.edges[bridge_edge].length * 0.5)
	await frames(2)          # (a kinematic body takes its new transform at the next physics step)
	var ey := (graph.edges[bridge_edge] as RoadGraph.Edge).y_at(graph.edges[bridge_edge].length * 0.5)
	var np := npc.global_position
	check(absf(np.y - (ey + NpcCar.Y)) < 0.05 and ey - Terrain.height(np.x, np.z) > 3.0,
		"traffic: a car on the bridge drives on the deck (%.1f m above the valley)" % (np.y - Terrain.height(np.x, np.z)))
	npc.queue_free()


## A real car drives up a steep road.
func _hill_drive() -> void:
	var data := WorldData.load_chunk(10, -5)
	var best_g := 0.0
	var lo := Vector2.ZERO
	var hi := Vector2.ZERO
	for r: Dictionary in data["r"]:
		if r.get("st", 0) != 0 or r["hw"] == "service" or int(r.get("l", 0)) == 0:
			continue
		var p: Array = r["p"]
		for i in p.size() - 1:
			var a := Vector2(p[i][0], p[i][1])
			var b := Vector2(p[i + 1][0], p[i + 1][1])
			if a.distance_to(b) < 40.0:
				continue
			var g := absf(Terrain.height(b.x, b.y) - Terrain.height(a.x, a.y)) / a.distance_to(b)
			if g > best_g:
				best_g = g
				lo = a if Terrain.height(a.x, a.y) < Terrain.height(b.x, b.y) else b
				hi = b if lo == a else a
	check(best_g > 0.07, "hill: a road with a %.0f %% grade exists in the test area" % (best_g * 100.0))
	var nodes := _load_block(lo.x, lo.y, 1)
	await frames(3)
	var dir := (hi - lo).normalized()
	var car := Car.new()
	root.add_child(car)
	car.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), Vector3(lo.x, Terrain.height(lo.x, lo.y) + 1.0, lo.y))
	car.reset_motion()
	await frames(60)
	var y0 := car.global_position.y
	var above := y0 - Terrain.height(car.global_position.x, car.global_position.z)
	check(above > 0.0 and above < 1.0, "hill: the car stands on the slope (%.2f m above the ground)" % above)
	car.driven = true
	car.throttle = 1.0
	await frames(420)
	var gain := car.global_position.y - y0
	var on_top := car.global_position.y - Terrain.height(car.global_position.x, car.global_position.z)
	check(gain > 1.5 and on_top > 0.0 and on_top < 1.2,
		"hill: full throttle climbs the %.0f %% road (+%.1f m in 7 s, %.0f km/h, %.2f m above the ground)" % [best_g * 100.0, gain, car.speed_kmh(), on_top])
	for n: Node in nodes:
		n.queue_free()
	car.queue_free()
