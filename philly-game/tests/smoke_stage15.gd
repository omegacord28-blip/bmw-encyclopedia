extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage15.gd
## Stage 15: parked cars can be taken and driven; weather (rain, fog, wet roads, grip, traffic).

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _at(x: float, z: float, dy: float) -> Vector3:
	return Vector3(x, Terrain.height(x, z) + dy, z)


func _world_ray(from: Vector3, depth: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -depth, 0.0), 1)   # world layer only
	return root.get_world_3d().direct_space_state.intersect_ray(q)


func _init() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:
		await process_frame
	for i in 5:
		await physics_frame
	var loader: ChunkLoader = main._loader
	var player: Player = main._player
	var police: PoliceManager = main._police
	main._quality.apply(2)

	# ------------------------------------------------------------ parked cars
	var lot := _at(130.0, 735.0, 1.0)
	player.global_position = lot
	loader.target = player
	loader.load_around_now(1)
	await frames(10)
	var info := loader.parked_near(lot, 80.0)
	check(not info.is_empty(), "a parked car is found in the lot")
	var pos: Vector3 = info["pos"]
	var key: Vector2i = info["key"]
	var idx: int = info["index"]
	var node: Node3D = loader._loaded[key]["node"]
	var body: Node = node.get_node("ParkedBoxes")
	var mm: MultiMesh = (node.get_node("ParkedCars") as MultiMeshInstance3D).multimesh
	check(body.get_child_count() == mm.instance_count and mm.instance_count > 3,
		"every parked car has its own collision box (%d)" % body.get_child_count())
	var before := _world_ray(pos + Vector3(0, 4, 0), 8.0)
	check(not before.is_empty() and before["position"].y > pos.y + 0.9, "the parked car is solid (roof %.2f m above its base)" % (before["position"].y - pos.y if not before.is_empty() else -1.0))
	check(not (body.get_child(idx) as CollisionShape3D).disabled, "its box is switched on")

	player.global_position = pos + Vector3(2.8, 0.6, 0.0)
	await frames(5)
	var near_car := loader.parked_near(player.global_position, 4.5)
	check(not near_car.is_empty() and near_car["index"] == idx, "standing beside it, it is the car the Enter button offers")
	var old_car: Car = main._car
	var n_cars: int = main._cars.size()
	main._on_interact()
	check(main._state == 1 and main._car != old_car, "interact: you sit in a different car")
	check(main._car.car_type == CarModel.SEDAN and main._cars.has(main._car) and main._cars.size() == n_cars + 1, "it is a real, registered car")
	var c0: Color = info["color"]
	check(absf(main._car.color.r - c0.r) < 0.01 and absf(main._car.color.b - c0.b) < 0.01, "same colour as the parked one")
	check(police.stars == 0, "taking an empty parked car is no crime when no police is near")
	check(loader.taken_count() == 1 and loader.parked_near(pos, 1.5).is_empty(), "the spot is empty now")
	await frames(3)
	check((body.get_child(idx) as CollisionShape3D).disabled, "its collision box is gone")
	var after := _world_ray(pos + Vector3(0, 4, 0), 8.0)
	check(not after.is_empty() and absf(after["position"].y - (Terrain.height(pos.x, pos.z) + ChunkBuilder.Y_ROAD)) < 0.1,
		"a ray through the empty spot hits the ground")
	var p0: Vector3 = main._car.global_position
	Input.action_press("move_forward")
	await frames(150)
	Input.action_release("move_forward")
	check(main._car.global_position.distance_to(p0) > 5.0, "the new car drives (%.1f m)" % main._car.global_position.distance_to(p0))

	# an empty spot stays empty when the chunk is unloaded and built again
	main._car.linear_velocity = Vector3.ZERO
	main._car.driven = false
	main._on_interact()
	check(main._state == 0, "you step out of the car you took")
	player.global_position = _at(-3000.0, 6000.0, 1.0)
	loader.target = player
	loader.load_around_now(1)
	var waited := 0
	while loader.has_ground(pos) and waited < 600:
		await physics_frame
		waited += 1
	check(not loader.has_ground(pos), "the parking lot was unloaded (%d frames)" % waited)
	loader.ensure_loaded_at(pos)
	await frames(3)
	var node2: Node3D = loader._loaded[key]["node"]
	check(loader.parked_near(pos, 1.5).is_empty() and (node2.get_node("ParkedBoxes").get_child(idx) as CollisionShape3D).disabled,
		"after the chunk is rebuilt the car is still gone")

	# with a police car near, it is a crime
	var other := {}
	for off: Vector3 in [Vector3(25, 0, 0), Vector3(-25, 0, 0), Vector3(0, 0, 25), Vector3(0, 0, -25), Vector3(35, 0, 35)]:
		var cand := loader.parked_near(pos + off, 10.0)
		if not cand.is_empty() and (cand["pos"] as Vector3).distance_to(main._car.global_position) > 10.0:
			other = cand
			break
	check(not other.is_empty(), "another parked car exists")
	var opos: Vector3 = other["pos"]
	police._add_cop(Transform3D(Basis(), opos + Vector3(25.0, 1.0, 0.0)), Vector3.ZERO)
	police.cops[0].chasing = false
	player.global_position = opos + Vector3(2.8, 0.6, 0.0)
	loader.target = player
	await frames(5)
	main._on_interact()
	check(main._state == 1 and police.stars >= 1, "with a police car 25 m away the theft gives %d star(s) (state %d, cops %d, near %s, car %s)" % [
		police.stars, main._state, police.cops.size(), str(police._cop_near(Vector2(opos.x, opos.z), 70.0)), str(main._car.global_position.distance_to(opos))])
	main._on_interact()
	police.clear()

	# ------------------------------------------------------------ weather
	var weather: Weather = main._weather
	weather.auto = false
	var env: Environment = main._env
	check(weather.state == Weather.CLEAR and WorldMaterials.wet == 0.0 and Car.grip_scale == 1.0, "it starts clear and dry")
	var fog_clear := env.fog_density
	var asphalt := WorldMaterials.get_mat("asphalt")
	var dry_rough := asphalt.roughness
	# braking on a dry road (the same stretch is measured again in the rain below)
	player.global_position = _at(main._spawn_car.origin.x, main._spawn_car.origin.z, 1.0)
	loader.target = player
	loader.load_around_now(1)
	await frames(10)
	var dry_speed := await _brake_speed(main)
	var seen := [0]
	weather.changed.connect(func(_s: int) -> void: seen[0] += 1)
	weather.set_state(Weather.RAIN)
	weather.snap()
	check(env.fog_density > fog_clear * 1.8, "rain: denser fog (%.4f -> %.4f)" % [fog_clear, env.fog_density])
	check(asphalt.roughness < dry_rough - 0.3 and WorldMaterials.wet > 0.99, "rain: wet asphalt is glossy (roughness %.2f -> %.2f)" % [dry_rough, asphalt.roughness])
	check(Car.grip_scale < 0.78 and NpcCar.weather_speed < 0.88, "rain: tyres slip (grip %.2f), traffic slows (x%.2f)" % [Car.grip_scale, NpcCar.weather_speed])
	check(weather._fx.emitting and weather._snd.playing, "rain: drops fall and the rain sound plays")
	check(main._daynight.overcast > 0.85 and main._daynight.dark_weather and main._sun.light_energy < 0.45, "rain: grey sky, dim sun, headlights on (sun %.2f)" % main._sun.light_energy)
	check(seen[0] == 1, "the change was announced once")

	# braking on a wet road takes longer
	var wet_speed := await _brake_speed(main)
	check(wet_speed > dry_speed + 0.7, "hard braking from 16 m/s for 1.5 s: %.1f m/s left on a dry road, %.1f m/s on a wet one" % [dry_speed, wet_speed])

	# it dries slowly after the rain
	weather.set_state(Weather.CLEAR)
	for i in 5:
		weather._process(1.0)
	check(weather.rain < 0.65 and weather.wetness > 0.95, "after rain the ground is still wet (rain %.2f, wet %.2f)" % [weather.rain, weather.wetness])
	for i in 60:
		weather._process(5.0)
	check(weather.wetness == 0.0 and WorldMaterials.wet == 0.0 and absf(asphalt.roughness - dry_rough) < 0.01 and Car.grip_scale > 0.999,
		"...and dries completely (roughness back to %.2f, grip %.2f)" % [asphalt.roughness, Car.grip_scale])
	check(not weather._snd.playing and not weather._fx.emitting and absf(env.fog_density - fog_clear) < 0.0001, "the rain stopped, the fog cleared")

	# fog and the manual cycle
	weather.set_state(Weather.FOG)
	weather.snap()
	check(env.fog_density > 0.008 and NpcCar.weather_speed < 0.75, "fog: thick (%.4f), traffic crawls (x%.2f)" % [env.fog_density, NpcCar.weather_speed])
	weather.set_state(Weather.CLEAR, false)
	weather.snap()
	var order := []
	for i in 4:
		weather.cycle()
		order.append(weather.state)
	check(order == [Weather.CLOUDY, Weather.RAIN, Weather.FOG, Weather.CLEAR], "the button cycles clear > cloudy > rain > fog > clear")
	weather.snap()

	# the automatic cycle picks something different every time
	var w2 := Weather.new()
	w2._rng.seed = 5
	var all_different := true
	var st := Weather.CLEAR
	for i in 40:
		w2.state = st
		var nx := w2._pick_next()
		all_different = all_different and nx != st
		st = nx
	check(all_different, "automatic changes never repeat the same weather")

	# the rain follows the quality preset
	main._quality.apply(0)
	check(weather._last_amount < Weather.RAIN_PARTICLES * 0.5, "Low quality: fewer raindrops (%d)" % weather._last_amount)
	main._quality.apply(2)
	check(weather._last_amount == Weather.RAIN_PARTICLES, "High quality: full rain (%d)" % weather._last_amount)
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)


## Speed (m/s) left after braking hard for 1.5 s from 16 m/s, in the current weather.
func _brake_speed(main: Node) -> float:
	var car: Car = main._car
	main._enter(car)
	car.global_transform = main._spawn_car
	car.linear_velocity = -car.global_transform.basis.z * 16.0
	car.angular_velocity = Vector3.ZERO
	car.reset_motion()
	await frames(20)
	Input.action_press("move_back")          # (Main feeds the HUD / keys into the car every frame)
	await frames(90)
	Input.action_release("move_back")
	var left := car.linear_velocity.length()
	car.linear_velocity = Vector3.ZERO
	main._on_interact()
	return left
