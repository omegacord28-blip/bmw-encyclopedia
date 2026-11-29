extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage3.gd
## Simulates 3 minutes of traffic and checks lights + NPC behaviour.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _init() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:      # Main shows a loading notice for two frames first
		await process_frame
	for i in 5:
		await physics_frame
	var lights: TrafficLights = main._lights
	var traffic: TrafficManager = main._traffic
	var graph: RoadGraph = main._graph
	check(graph.edges.size() > 50, "graph loaded: %d edges, %d nodes" % [graph.edges.size(), graph.nodes.size()])
	check(lights.head_count() > 20, "%d signal heads built" % lights.head_count())

	# --- cycle: opposite axes are never green/yellow at the same time, both get green
	var conflict := false
	var seen_green := [false, false]
	var t := 0.0
	while t < TrafficLights.PERIOD:
		lights.time = t
		for g in 3:
			var a := lights.group_state(g, 0)
			var b := lights.group_state(g, 1)
			if a != TrafficLights.RED and b != TrafficLights.RED:
				conflict = true
			if g == 0:
				seen_green[0] = seen_green[0] or a == TrafficLights.GREEN
				seen_green[1] = seen_green[1] or b == TrafficLights.GREEN
		t += 0.25
	check(not conflict, "crossing axes are never both open")
	check(seen_green[0] and seen_green[1], "both axes get a green phase")
	lights.time = 0.0

	# --- traffic
	var prev_to_line := {}
	var red_runs := 0
	var crossings := 0
	var max_cars := 0
	var travelled := {}
	var last_pos := {}
	var min_gap := 999.0
	for f in 60 * 180:
		await physics_frame
		max_cars = maxi(max_cars, traffic.npc_count())
		for n: NpcCar in traffic.npcs:
			var id := n.get_instance_id()
			var p := n.pos2()
			if last_pos.has(id):
				travelled[id] = travelled.get(id, 0.0) + p.distance_to(last_pos[id])
			last_pos[id] = p
			var e: RoadGraph.Edge = graph.edges[n.edge_idx]
			var end_id := e.b if n.dir > 0 else e.a
			var node: RoadGraph.GNode = graph.nodes[end_id]
			if node.sig < 0:
				prev_to_line.erase(id)
				continue
			var rem := (e.length - n.s) if n.dir > 0 else n.s
			var to_line := rem - node.stop_off
			var key := Vector2i(n.edge_idx, n.dir)
			if prev_to_line.has(id) and prev_to_line[id][0] == key:
				if prev_to_line[id][1] >= 0.0 and to_line < 0.0:
					crossings += 1
					var red_now := lights.state_for(n.edge_idx, n.dir) == TrafficLights.RED
					lights.time -= 0.5   # only count it if the light had already been red for 0.5 s
					var red_before := lights.state_for(n.edge_idx, n.dir) == TrafficLights.RED
					lights.time += 0.5
					if red_now and red_before and n.speed > 1.5:
						red_runs += 1
						print("  violation: t=%.1f speed=%.1f prev_to_line=%.2f now=%.2f edge=%d dir=%d" % [lights.time, n.speed, prev_to_line[id][1], to_line, n.edge_idx, n.dir])
			prev_to_line[id] = [key, to_line]
			for m: NpcCar in traffic.npcs:
				if m != n:
					min_gap = minf(min_gap, m.pos2().distance_to(p))
	var moving := 0
	for id in travelled:
		if travelled[id] > 100.0:
			moving += 1
	check(max_cars >= traffic.max_npcs - 2, "population reached %d cars" % max_cars)
	check(moving >= 5, "%d cars travelled >100 m" % moving)
	check(crossings > 3, "%d stop-line crossings observed" % crossings)
	check(red_runs == 0, "no car ran a red light (%d violations)" % red_runs)
	print("closest NPC pair: %.1f m" % min_gap)
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
