extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage16.gd
## Stage 16: police helicopter (4+ stars) and roadblocks (3+ stars).

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


var police_ref: PoliceManager


## Waits n physics frames; while a scenario is running the player must not be arrested.
func frames(n: int) -> void:
	for i in n:
		if police_ref != null:
			police_ref.bust_time = 0.0
		await physics_frame


func _at(x: float, z: float, dy: float) -> Vector3:
	return Vector3(x, Terrain.height(x, z) + dy, z)


func _init() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:
		await process_frame
	for i in 5:
		await physics_frame
	var loader: ChunkLoader = main._loader
	var police: PoliceManager = main._police
	police_ref = police
	var player: Player = main._player
	var car: Car = main._car
	main._quality.apply(2)
	loader.load_around_now(2)
	await frames(10)
	main._enter(car)
	var tp := police.target_pos2()

	# ------------------------------------------------------------ helicopter
	police.set_stars(3)
	await frames(30)
	check(police.heli == null, "3 stars: no helicopter yet")
	police.set_stars(4)
	await frames(10)
	var heli: PoliceHeli = police.heli
	check(heli != null, "4 stars: a helicopter is called")
	check(heli.global_position.y - Terrain.height(heli.global_position.x, heli.global_position.z) > 25.0,
		"it flies high above the ground (%.0f m)" % (heli.global_position.y - Terrain.height(heli.global_position.x, heli.global_position.z)))
	var start_d := heli.pos2().distance_to(police.target_pos2())
	var arrived := false
	for i in 60 * 30:
		police.bust_time = 0.0
		await physics_frame
		if heli.pos2().distance_to(police.target_pos2()) < 60.0:
			arrived = true
			break
	check(arrived and start_d > 300.0, "it flies in from %.0f m and circles you" % start_d)
	var saw := false
	for i in 60 * 8:
		police.bust_time = 0.0
		await physics_frame
		if heli.sees:
			saw = true
			break
	check(saw, "in the open it has a clear line to you (searchlight on: %s)" % str(heli._light.visible))
	var blip := false
	for b in police.blips():
		if (b["pos"] as Vector2).distance_to(heli.pos2()) < 1.0:
			blip = true
	check(blip, "the helicopter is on the minimap")
	check(police.since_seen == 0.0 or police.unseen == 0.0, "while it sees you the chase stays alive")

	# hiding: inside the Bristol Road tunnel (roof slab above) the line is blocked
	var tdata := WorldData.load_chunk(5, -16)
	var tn: Dictionary = (tdata["tn"] as Array)[0]
	var tp0: Array = tn["p"]
	var mx := (float(tp0[0][0]) + float(tp0[tp0.size() - 1][0])) * 0.5
	var mz := (float(tp0[0][1]) + float(tp0[tp0.size() - 1][1])) * 0.5
	var floor_y := (float(tn["z"][0]) + float(tn["z"][tn["z"].size() - 1])) * 0.5
	var top_y := (float(tn["top"][0]) + float(tn["top"][tn["top"].size() - 1])) * 0.5
	var home := car.global_transform
	car.global_position = Vector3(mx, floor_y + 0.7, mz)
	car.linear_velocity = Vector3.ZERO
	car.reset_motion()
	loader.target = car
	loader.load_around_now(1)
	await frames(10)
	heli.global_position = Vector3(mx, top_y + 30.0, mz)
	heli._vel = Vector3.ZERO
	var hidden := true
	for i in 12:
		await frames(5)
		heli.global_position = Vector3(mx, top_y + 30.0, mz)      # keep it right overhead
		hidden = hidden and not heli.sees
	check(hidden, "under the tunnel slab the helicopter cannot see you")
	car.global_transform = home
	car.linear_velocity = Vector3.ZERO
	car.reset_motion()
	loader.target = car
	loader.load_around_now(2)
	await frames(10)
	heli.global_position = _at(home.origin.x + 25.0, home.origin.z, 40.0)      # (the tunnel is 3 km away: call it back)
	heli._vel = Vector3.ZERO
	saw = false
	for i in 60 * 10:
		police.bust_time = 0.0
		await physics_frame
		if heli.sees:
			saw = true
			break
	check(saw, "back in the open it sees you again")

	# it goes away when the wanted level drops
	police.set_stars(3)
	await frames(5)
	check(heli.leaving and not police.blips().any(func(b: Dictionary) -> bool: return (b["pos"] as Vector2).distance_to(heli.pos2()) < 1.0),
		"at 3 stars it leaves (and is off the minimap)")
	await frames(60 * 11)
	check(police.heli == null, "...and is gone")

	# ------------------------------------------------------------ roadblocks
	police.set_stars(0)
	await frames(10)
	check(police.roadblocks.is_empty(), "no wanted level: no roadblocks")
	car.global_transform = home
	var fwd := -car.global_transform.basis.z
	var dir2 := Vector2(fwd.x, fwd.z).normalized()
	police.set_stars(3)
	var block: Roadblock = null
	for i in 60 * 6:
		car.linear_velocity = fwd * 14.0                       # (hold the speed: Main feeds the HUD into the car)
		police.bust_time = 0.0
		await physics_frame
		if not police.roadblocks.is_empty():
			block = police.roadblocks[0]
			break
	check(block != null, "3 stars, driving: a roadblock is set up")
	var tp1 := police.target_pos2()
	var rel := block.center - tp1
	check(rel.length() > 140.0 and rel.length() < 290.0 and rel.normalized().dot(dir2) > 0.75,
		"it is %.0f m ahead on your road (%.0f degrees off your direction)" % [rel.length(), rad_to_deg(acos(clampf(rel.normalized().dot(dir2), -1.0, 1.0)))])
	check(block.get_child_count() >= 3 and block._bars.size() == 2, "two cruisers with light bars and a barrier")
	loader.load_around_now(2)
	await frames(30)
	var c0: Node3D = block.get_node("Cruiser0")
	var ray := PhysicsRayQueryParameters3D.create(c0.global_position + Vector3(0, 6, 0), c0.global_position + Vector3(0, -2, 0), 1)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and hit["position"].y > c0.global_position.y + 0.8, "the cruisers are solid")
	police.set_stars(5)
	for i in 60 * 14:
		car.linear_velocity = fwd * 14.0
		police.bust_time = 0.0
		await physics_frame
		if police.roadblocks.size() >= 2:
			break
	check(police.roadblocks.size() <= 2, "5 stars: at most two roadblocks (%d)" % police.roadblocks.size())
	# once passed, a roadblock is removed
	var first := police.roadblocks[0]
	car.global_position = Vector3(first.center.x + dir2.x * 130.0, car.global_position.y, first.center.y + dir2.y * 130.0)
	car.reset_motion()
	for i in 20:
		car.linear_velocity = fwd * 14.0
		police.bust_time = 0.0
		await physics_frame
	check(not police.roadblocks.has(first), "a roadblock you have passed is removed")
	police.set_stars(0)
	await frames(5)
	check(police.roadblocks.is_empty() and police.heli == null or police.heli.leaving, "the end of the chase removes the roadblocks")

	# on foot there are no roadblocks
	car.linear_velocity = Vector3.ZERO
	car.reset_motion()
	await frames(30)
	main._on_interact()
	check(main._state == 0, "out of the car")
	police.set_stars(3)
	await frames(60 * 3)
	check(police.roadblocks.is_empty(), "on foot: no roadblocks")
	police.clear()
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
