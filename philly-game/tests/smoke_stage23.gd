extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage23.gd
## Stage 23: digital-twin foundation - the street objects of OpenStreetMap (barriers, lamps, signs, hydrants, benches,
## bumps, stairs), data provenance, the over-and-under bridge of test area TA-1, the map pack mechanism.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _ray_down(from: Vector3, depth: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -depth, 0.0))
	return root.get_world_3d().direct_space_state.intersect_ray(q)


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


## Vertices of a "props" surface whose colour is within 0.02 of `col`.
func _colored(prep: Dictionary, col: Color) -> int:
	var n := 0
	for entry: Array in prep["props"]:
		if entry[0] != "props":
			continue
		for c in (entry[1][Mesh.ARRAY_COLOR] as PackedColorArray):
			if absf(c.r - col.r) < 0.02 and absf(c.g - col.g) < 0.02 and absf(c.b - col.b) < 0.02:
				n += 1
	return n


func _empty_chunk(cx: int, cz: int) -> Dictionary:
	return {"cx": cx, "cz": cz, "b": [], "r": [], "a": [], "rl": [], "sg": [], "st": [], "cr": [], "poi": [], "wl": [], "tr": [],
		"tn": [], "fe": [], "ob": []}


func _init() -> void:
	Terrain.setup()

	# ---------------------------------------------------------------- the objects of OSM, in the real data
	var d := WorldData.load_chunk(7, 13)
	var kinds := {}
	for o: Dictionary in d.get("ob", []):
		kinds[o["k"]] = int(kinds.get(o["k"], 0)) + 1
	check(int(kinds.get("bench", 0)) >= 5 and kinds.has("flag") and kinds.has("bin") and kinds.has("bike"),
		"chunk (7,13): the mapped benches, flag pole, bins and bike racks are in the data: %s" % str(kinds))
	var pv: Dictionary = d.get("pv", {})
	check(pv.has("b") and pv.has("ob"), "every chunk carries its provenance counters (%s)" % str(pv))
	var prep := ChunkBuilder.prepare(d, Vector3(7.5 * 250.0, 0.0, 13.5 * 250.0), 250.0)
	check(_colored(prep, StreetObjects.WOOD) > 100, "benches are built (%d wood vertices)" % _colored(prep, StreetObjects.WOOD))
	var flag_red := _colored(prep, Color(0.75, 0.10, 0.15))
	check(flag_red > 0, "the US flag is built (%d red vertices)" % flag_red)

	# ---------------------------------------------------------------- barriers
	var wall := _empty_chunk(0, 0)
	wall["fe"] = [{"k": 2, "h": 1.8, "p": [[-20.0, 0.0], [-5.0, 0.0]]},               # a wall
		{"k": 3, "h": 1.4, "p": [[5.0, -10.0], [5.0, 5.0]]},                         # a hedge
		{"k": 1, "h": 1.8, "p": [[10.0, 10.0], [25.0, 10.0]]},                       # a chain-link fence
		{"k": 5, "h": 0.8, "p": [[10.0, -20.0], [30.0, -20.0]]}]                      # a guard rail
	var base_faces: int = (ChunkBuilder.prepare(_empty_chunk(0, 0), Vector3(125, 0, 125), 250.0)["col"] as PackedVector3Array).size()
	var wp := ChunkBuilder.prepare(wall, Vector3(125, 0, 125), 250.0)
	check(wp["col"].size() > base_faces + 100, "walls, hedges, fences and guard rails block: %d collision triangles" % ((wp["col"].size() - base_faces) / 3))
	check(_colored(wp, StreetObjects.WALL_STONE) > 0 and _colored(wp, StreetObjects.HEDGE_GREEN) > 0 and _colored(wp, StreetObjects.RAIL_STEEL) > 0,
		"…and are drawn in their own materials (stone, hedge, steel)")

	# ---------------------------------------------------------------- speed bump and stairs
	var br := _empty_chunk(0, 0)
	br["ob"] = [{"k": "bump", "x": 125.0, "z": 125.0, "dx": 1.0, "dz": 0.0, "w": 7.0, "v": "bump"}]
	var bp := ChunkBuilder.prepare(br, Vector3(125, 0, 125), 250.0)
	check(_colored(bp, StreetObjects.MARK_YELLOW) > 0 and bp["col"].size() > base_faces, "a speed bump: yellow stripes and a collision ridge")
	var st := _empty_chunk(0, 0)
	st["r"] = [{"i": 1, "n": "", "hw": "steps", "w": 1.2, "l": 0, "o": 0, "sw": 0, "sd": 0, "br": 0, "p": [[100.0, 100.0], [100.0, 106.0]], "k": [1, 2]}]
	var sp := ChunkBuilder.prepare(st, Vector3(125, 0, 125), 250.0)
	check(_colored(sp, StreetObjects.STEP_CONCRETE) >= 18 * 6 and _colored(sp, StreetObjects.STEP_CONCRETE) <= 24 * 6,
		"stairs: about one tread per 30 cm of a 6 m flight (%d vertices)" % _colored(sp, StreetObjects.STEP_CONCRETE))

	# ---------------------------------------------------------------- TA-1: over and under at the Woodhaven Road overpass
	var nodes := _load_block(2164.0, 3576.0, 1)
	await frames(4)
	var deck := _ray_down(Vector3(2165.1, 80.0, 3577.3), 120.0)
	var floor_hit := _ray_down(Vector3(2165.1, (deck["position"].y if not deck.is_empty() else 34.0) - 1.5, 3577.3), 40.0)
	check(not deck.is_empty() and not floor_hit.is_empty() and deck["position"].y - floor_hit["position"].y > 4.0,
		"TA-1: the deck of Woodhaven Road is %.1f m above the road under it" % (deck["position"].y - floor_hit["position"].y if not floor_hit.is_empty() and not deck.is_empty() else -1.0))
	# a car on the deck, a car on the street below, driving at the same time through the same spot
	var top := Car.new()
	var low := Car.new()
	root.add_child(top)
	root.add_child(low)
	var dt := Vector2(2154.74 - 2173.0, 3565.25 - 3586.45).normalized()           # along the deck (north-west)
	var dl := Vector2(2182.76 - 2138.86, 3561.77 - 3600.52).normalized()          # along Thornton Road (north-east)
	var p_top := Vector2(2173.0, 3586.45) + dt * 4.0
	var p_low := Vector2(2165.1, 3577.3) - dl * 16.0
	top.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dt.x, -dt.y)), Vector3(p_top.x, 34.0 + 1.0, p_top.y))
	low.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dl.x, -dl.y)), Vector3(p_low.x, Terrain.height(p_low.x, p_low.y) + 1.0, p_low.y))
	top.reset_motion()
	low.reset_motion()
	await frames(40)
	var top_y0 := top.global_position.y
	var low_y0 := low.global_position.y
	top.driven = true
	low.driven = true
	top.throttle = 0.7
	low.throttle = 0.7
	var top_min := 1000.0
	var low_max := -1000.0
	var passed_top := false
	var passed_low := false
	for i in 420:
		await physics_frame
		top_min = minf(top_min, top.global_position.y)
		low_max = maxf(low_max, low.global_position.y)
		var tp := Vector2(top.global_position.x, top.global_position.z)
		var lp := Vector2(low.global_position.x, low.global_position.z)
		passed_top = passed_top or (tp - Vector2(2165.1, 3577.3)).dot(dt) > 3.0
		passed_low = passed_low or (lp - Vector2(2165.1, 3577.3)).dot(dl) > 3.0
	check(passed_top and top_min > top_y0 - 1.2,
		"TA-1: the car on the deck drives across it and stays up (lowest %.1f m, started %.1f m)" % [top_min, top_y0])
	check(passed_low and low_max < top_y0 - 2.0,
		"TA-1: the car on the street drives under the bridge (highest %.1f m, deck %.1f m)" % [low_max, top_y0])
	top.queue_free()
	low.queue_free()
	for n: Node in nodes:
		n.queue_free()

	# ---------------------------------------------------------------- occluders: boxes inside the big buildings
	var ob := _empty_chunk(0, 0)
	ob["b"] = [{"i": 1, "p": [[100.0, 100.0], [124.0, 100.0], [124.0, 112.0], [100.0, 112.0]], "h": 10.0},                 # a block
		{"i": 2, "p": [[10.0, 10.0], [40.0, 10.0], [40.0, 18.0], [20.0, 18.0], [20.0, 30.0], [10.0, 30.0]], "h": 9.0},     # an L: no box
		{"i": 3, "p": [[60.0, 60.0], [66.0, 60.0], [66.0, 66.0], [60.0, 66.0]], "h": 12.0}]                               # too small
	var op := ChunkBuilder.prepare(ob, Vector3(125, 0, 125), 250.0)
	var overts: PackedVector3Array = op["occluder"][0]
	var oidx: PackedInt32Array = op["occluder"][1]
	check(overts.size() == 8 and oidx.size() == 36, "occluders: one box for the big rectangular block, none for the L-shaped or the small one (%d vertices)" % overts.size())
	var inside := true
	for v in overts:
		inside = inside and v.x > 100.0 - 125.0 + 0.4 and v.x < 124.0 - 125.0 - 0.4 and v.z > 100.0 - 125.0 + 0.4 and v.z < 112.0 - 125.0 - 0.4 and v.y < Terrain.height(125.0, 125.0) + 10.0 + 0.5
	check(inside, "…and it lies inside the walls and below the roof")
	var onode := ChunkBuilder.assemble(op, Vector3(125, 0, 125))
	check(onode.get_node_or_null("Occluder") is OccluderInstance3D and (onode.get_node("Occluder") as OccluderInstance3D).visible, "the chunk node carries an OccluderInstance3D")
	onode.free()
	var rp := ChunkBuilder.prepare(WorldData.load_chunk(9, 14), Vector3(9.5 * 250.0, 0.0, 14.5 * 250.0), 250.0)
	check((rp["occluder"][1] as PackedInt32Array).size() % 36 == 0, "a real chunk gets %d occluder boxes" % ((rp["occluder"][1] as PackedInt32Array).size() / 36))

	# ---------------------------------------------------------------- LOD, instancing, asynchronous streaming
	var lod := ChunkBuilder.assemble(rp, Vector3(9.5 * 250.0, 0.0, 14.5 * 250.0))
	var th := lod.get_node("TerrainHi") as MeshInstance3D
	var tl := lod.get_node("TerrainLo") as MeshInstance3D
	var bh := lod.get_node("BuildingsHi") as MeshInstance3D
	var bl := lod.get_node("BuildingsLo") as MeshInstance3D
	check(th.visibility_range_end == ChunkBuilder.TERRAIN_LOD and tl.visibility_range_begin == ChunkBuilder.TERRAIN_LOD
		and bh.visibility_range_end == ChunkBuilder.LOD_SWITCH and bl.visibility_range_begin == ChunkBuilder.LOD_SWITCH,
		"LOD: terrain and buildings switch between two meshes at %.0f m" % ChunkBuilder.LOD_SWITCH)
	var mmi := 0
	var inst := 0
	for c in lod.get_children():
		if c is MultiMeshInstance3D:
			mmi += 1
			inst += (c as MultiMeshInstance3D).multimesh.instance_count
	check(mmi >= 1 and inst >= 20, "instancing: trees and parked cars are %d MultiMeshes with %d instances" % [mmi, inst])
	var draw := 0
	for c in lod.get_children():
		if c is MeshInstance3D:
			draw += 1
	check(draw <= 8, "a chunk costs at most %d mesh draws (ground, terrain x2, buildings x2, props)" % draw)
	lod.free()
	check(ChunkLoader.MAX_JOBS >= 2 and ChunkLoader.MAX_ASSEMBLE_MS <= 6.0, "streaming: %d worker jobs, %.0f ms per frame for creating nodes" % [ChunkLoader.MAX_JOBS, ChunkLoader.MAX_ASSEMBLE_MS])
	var q := Quality.new()
	q.apply(0)
	var off := ChunkBuilder.occluders
	q.apply(2)
	check(not off and ChunkBuilder.occluders, "the low graphics preset turns occlusion culling off, medium and high turn it on")
	q.free()

	# ---------------------------------------------------------------- map packs
	var base_chunk := WorldData.load_chunk(8, 13)
	check(not base_chunk.has("pack"), "before a pack is mounted the chunk comes from the base map")
	var dir := ProjectSettings.globalize_path("user://smoke23_pack/")
	DirAccess.make_dir_recursive_absolute(dir)
	var packer := PCKPacker.new()
	var pck := dir.path_join("twin_zz.pck")
	packer.pck_start(pck)
	var man_path := dir.path_join("manifest.osmc")
	var man_file := FileAccess.open(man_path, FileAccess.WRITE)
	man_file.store_string(JSON.stringify({"version": 1, "area": "zz", "name": "Test pack"}))
	man_file.close()
	var chunk_path := dir.path_join("c_8_13.osmc")
	var chunk_file := FileAccess.open(chunk_path, FileAccess.WRITE)
	var marked := base_chunk.duplicate()
	marked["pack"] = "zz"
	chunk_file.store_string(JSON.stringify(marked))
	chunk_file.close()
	packer.add_file("res://data/twin/zz/manifest.osmc", man_path)
	packer.add_file("res://data/twin/zz/chunks/c_8_13.osmc", chunk_path)
	check(packer.flush() == OK and FileAccess.file_exists(pck), "a pack is written with PCKPacker")
	MapPacks.user_dir = "user://smoke23_pack/"
	MapPacks.bundled_dir = "res://no_such_packs/"
	check(MapPacks.mount_all() == 1 and MapPacks.areas.has("zz"), "the pack is mounted and its manifest is read")
	var from_pack := WorldData.load_chunk(8, 13)
	check(String(from_pack.get("pack", "")) == "zz" and MapPacks.area_of(Vector2i(8, 13)) == "zz", "a chunk of the pack replaces the one of the base map")
	check(not WorldData.load_chunk(8, 14).has("pack"), "the other chunks still come from the base map")
	if FileAccess.file_exists("res://packs/twin_ta1.pck"):
		var bytes := FileAccess.get_file_as_bytes("res://packs/twin_ta1.pck")
		var tmp := FileAccess.open("user://smoke23_pack/twin_ta1.pck", FileAccess.WRITE)
		tmp.store_buffer(bytes)
		tmp.close()
		check(MapPacks.mount("user://smoke23_pack/twin_ta1.pck") and MapPacks.areas.has("ta1") and MapPacks.areas.has("zz"), "the TA-1 pack that ships with the game mounts")
		var ta := WorldData.load_chunk(9, 13)
		check(String(ta.get("pack", "")) == "ta1" and (MapPacks.areas["ta1"]["chunks"] as Array).size() == 4 and MapPacks.areas["ta1"].has("provenance"),
			"…it holds the four chunks of TA-1 and the provenance numbers")
	else:
		check(false, "packs/twin_ta1.pck exists (python3 tools/twin.py build && pack)")
	if MapPacks.areas.has("ta1"):
		var fresh := true
		for c: Array in MapPacks.areas["ta1"]["chunks"]:
			var packed := WorldData.load_chunk(int(c[0]), int(c[1]))
			var basef: Variant = WorldData.read_json("res://data/world/chunks/c_%d_%d.osmc" % [int(c[0]), int(c[1])])
			packed.erase("pack")
			fresh = fresh and basef is Dictionary and JSON.stringify(packed, "", true) == JSON.stringify(basef, "", true)
		check(fresh, "the shipped TA-1 pack is up to date with data/world (rebuild: tools/twin.py build && pack)")
	for f in ["twin_zz.pck", "twin_ta1.pck", "manifest.osmc", "c_8_13.osmc"]:
		DirAccess.remove_absolute(dir.path_join(f))

	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
