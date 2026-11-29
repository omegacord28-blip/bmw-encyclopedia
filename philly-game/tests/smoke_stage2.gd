extends SceneTree
## Headless smoke test:  godot --headless -s tests/smoke_stage2.gd
## Loads Main.tscn, checks the player stands on the ground, enters the car,
## drives forward, steers right, brakes, exits.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _init() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await frames(90)
	var player: Player = main._player
	var car: Car = main._car
	check(player.is_on_floor(), "player stands on ground (y=%.2f)" % player.global_position.y)
	var above := car.global_position.y - Terrain.height(car.global_position.x, car.global_position.z)
	check(absf(above - 0.45) < 0.5, "car rests on the real ground (%.2f m above it, y=%.1f)" % [above, car.global_position.y])
	check(car.linear_velocity.length() < 0.5, "parked car is still")

	var start := player.global_position
	Input.action_press("move_forward")
	await frames(60)
	Input.action_release("move_forward")
	check(player.global_position.distance_to(start) > 3.0, "player walks (%.1f m)" % player.global_position.distance_to(start))

	player.global_position = car.global_position + Vector3(2.5, 0.3, 0)
	await frames(5)
	main._on_interact()
	check(main._state == 1, "entered the car")

	var p0 := car.global_position
	var fwd0 := -car.global_transform.basis.z
	Input.action_press("move_forward")
	await frames(240)
	var moved := car.global_position - p0
	check(moved.length() > 15.0, "car drives (%.1f m, %.1f km/h)" % [moved.length(), car.speed_kmh()])
	check(moved.normalized().dot(fwd0) > 0.9, "moves along its forward (-Z) axis")

	var h0 := car.heading()
	Input.action_press("move_right")
	await frames(90)
	var dh := angle_difference(h0, car.heading())
	Input.action_release("move_right")
	Input.action_release("move_forward")
	check(dh < -0.1, "steer right turns heading clockwise (dh=%.2f)" % dh)

	Input.action_press("move_back")
	await frames(240)
	Input.action_release("move_back")
	check(car.forward_speed() < 1.0, "brake slows down / reverses (fwd %.1f m/s)" % car.forward_speed())

	main._on_interact()
	await frames(30)
	check(main._state == 0, "exited the car")
	check(player.global_position.distance_to(car.global_position) < 4.0, "player next to car")
	var feet := player.global_position.y - Terrain.height(player.global_position.x, player.global_position.z)
	check(feet < 2.0 and feet > -0.5, "player on ground after exit (%.2f m above it)" % feet)
	# building collision: a ray dropped on a building's centroid must hit its roof
	var key: Vector2i = main._loader.chunk_of(car.global_position)
	var data := WorldData.load_chunk(key.x, key.y)
	var b: Dictionary = data["b"][0]
	var gy := Terrain.height(float(b["p"][0][0]), float(b["p"][0][1]))
	var c := Vector3(float(b["p"][0][0]), gy + 40.0, float(b["p"][0][1]))
	var hit := car.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(c, c + Vector3(0, -60, 0), 1))
	check(not hit.is_empty() and hit["position"].y > gy + 2.5, "building has collision (roof %.1f m above the ground, h=%.1f)" % [
		hit["position"].y - gy if not hit.is_empty() else -1.0, float(b["h"])])
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
