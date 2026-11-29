extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage5.gd
## Delivery (success + timeout), race (success, needs car, leaving the car), persistence.

var fails := 0
const SAVE := "user://test_save.json"


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


## A point `dy` metres above the real ground at world (x, z).
func _at(x: float, z: float, dy: float) -> Vector3:
	return Vector3(x, Terrain.height(x, z) + dy, z)


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _init() -> void:
	SaveData.path = SAVE
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await frames(200)
	var m: MissionManager = main._mission
	var graph: RoadGraph = main._graph
	var player: Player = main._player
	var car: Car = main._car

	# --- graph distances
	var some: int = graph.nodes.keys()[0]
	var dist := graph.dijkstra(some)
	check(dist[some] == 0.0 and dist.size() > graph.nodes.size() * 0.8, "dijkstra reaches %d/%d nodes" % [dist.size(), graph.nodes.size()])

	# --- offers
	check(m.state == MissionManager.State.IDLE and m.offer_delivery >= 0 and m.offer_race >= 0, "two mission offers exist")
	check(m.blips().size() >= 2, "at least two minimap blips")
	var markers := 0
	for c in m.get_children():
		if c is MissionMarker:
			markers += 1
	check(markers >= 2, "at least two 3D markers")

	# --- delivery: pick up, then deliver
	var money0 := m.money
	player.global_position = _at(m.pos_of(m.offer_delivery).x, m.pos_of(m.offer_delivery).y, 0.4)
	await frames(3)
	check(m.state == MissionManager.State.DELIVERY, "entering the yellow marker starts the delivery")
	var route_t := m.time_left
	check(route_t > 40.0 and route_t < 400.0, "time limit %.0f s derived from route length" % route_t)
	var drop := m.pos_of(m.drop_node)
	check(drop.distance_to(m.actor_pos) > 100.0, "drop-off is %.0f m away" % drop.distance_to(m.actor_pos))
	player.global_position = _at(drop.x, drop.y, 0.4)
	await frames(3)
	check(m.state == MissionManager.State.IDLE and m.money > money0 + 150, "delivery paid $%d" % (m.money - money0))
	check(FileAccess.file_exists(SAVE), "profile saved")

	# --- delivery timeout
	await frames(200)
	check(m.offer_delivery >= 0, "new offers appear after cooldown")
	var money1 := m.money
	player.global_position = _at(m.pos_of(m.offer_delivery).x, m.pos_of(m.offer_delivery).y, 0.4)
	await frames(3)
	m.time_left = 0.05
	player.global_position = _at(-3000.0, 6000.0, 0.4)  # (6 km away, in the Pennypack valley: nothing near, and the car's chunk unloads)
	await frames(10)
	check(m.state == MissionManager.State.IDLE and m.money == money1, "timeout fails without reward")

	# --- race needs a car
	await frames(200)
	var rpos := m.pos_of(m.offer_race)
	player.global_position = _at(rpos.x, rpos.y, 0.4)
	await frames(3)
	check(m.state == MissionManager.State.IDLE, "race does not start on foot")

	# --- race: enter the car, start, pass all checkpoints
	check(car.global_position.y > Terrain.height(car.global_position.x, car.global_position.z) - 1.0 and car.freeze,
		"a car left in an unloaded area is held in place (%.1f m above the ground)" % (car.global_position.y - Terrain.height(car.global_position.x, car.global_position.z)))
	player.global_position = car.global_position + Vector3(2.5, 0.3, 0)
	await frames(3)
	main._on_interact()
	check(main._state == 1, "in the car")
	car.global_position = _at(rpos.x, rpos.y, 0.6)
	car.linear_velocity = Vector3.ZERO
	await frames(3)
	check(m.state == MissionManager.State.RACE and m.checkpoints.size() >= 3, "race started with %d checkpoints" % m.checkpoints.size())
	var reachable := true
	var prev: int = m.checkpoints[0]
	for i in range(1, m.checkpoints.size()):
		reachable = reachable and graph.dijkstra(prev).has(m.checkpoints[i])
		prev = m.checkpoints[i]
	check(reachable, "every checkpoint is reachable from the previous one")
	var money2 := m.money
	var n: int = m.checkpoints.size()
	for i in n:
		var cp := m.pos_of(m.checkpoints[i])
		car.global_position = _at(cp.x, cp.y, 0.6)
		car.linear_velocity = Vector3.ZERO
		await frames(3)
	check(m.state == MissionManager.State.IDLE and m.money > money2 + 300, "race paid $%d" % (m.money - money2))
	check(m.best_race > 0.0, "best race time recorded (%.1f s)" % m.best_race)

	# --- leaving the car ends a race
	await frames(200)
	rpos = m.pos_of(m.offer_race)
	car.global_position = _at(rpos.x, rpos.y, 0.6)
	await frames(3)
	check(m.state == MissionManager.State.RACE, "second race started")
	car.linear_velocity = Vector3.ZERO
	main._on_interact()
	await frames(3)
	check(m.state == MissionManager.State.IDLE, "leaving the car aborts the race")

	# --- persistence
	var d := SaveData.load_data()
	check(d["money"] == m.money and absf(d["best_race"] - m.best_race) < 0.01, "saved money $%d matches" % d["money"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
