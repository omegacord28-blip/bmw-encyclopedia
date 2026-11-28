extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage4.gd
## Pedestrians stay on sidewalks, minimap shows real street names, day/night works.

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func dist_to_edge(e: RoadGraph.Edge, p: Vector2) -> float:
	var best := INF
	for i in e.pts.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, e.pts[i], e.pts[i + 1])))
	return best


func _init() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await physics_frame
	var graph: RoadGraph = main._graph
	var peds: PedestrianManager = main._peds

	# --- pedestrians
	var samples := 0
	var on_sidewalk := 0
	var moved := {}
	var start := {}
	var peak := 0
	for f in 60 * 90:
		await physics_frame
		peak = maxi(peak, peds.ped_count())
		if f % 30 == 0:
			for p in peds.peds:
				var e := graph.edges[p.edge_idx]
				var d := dist_to_edge(e, p.pos)
				samples += 1
				if d >= e.width * 0.5 + 0.3 and d <= e.width * 0.5 + 2.3:
					on_sidewalk += 1
				var id := p.get_instance_id()
				if not start.has(id):
					start[id] = p.pos
				moved[id] = maxf(moved.get(id, 0.0), p.pos.distance_to(start[id]))
	check(peak >= peds.max_peds - 3, "pedestrian population reached %d" % peak)
	var walkers := 0
	for id in moved:
		if moved[id] > 20.0:
			walkers += 1
	check(walkers >= 15, "%d pedestrians walked >20 m" % walkers)
	var ratio := float(on_sidewalk) / maxf(samples, 1)
	check(ratio > 0.93, "pedestrians on sidewalks: %.1f%% of %d samples" % [ratio * 100.0, samples])

	# --- minimap
	var mm: Minimap = main._hud.minimap
	var blvd := Vector2.ZERO
	for st in WorldData.load_streets():
		if st["n"] == "Sample Boulevard":
			blvd = Vector2(st["p"][3][0], st["p"][3][1])
			break
	mm.update_view(blvd, 0.0, 0.0, 150.0)
	var names: Array = mm.labels.map(func(l: Dictionary) -> String: return l["text"])
	check("Sample Boulevard" in names, "minimap labels: %s" % str(names))
	check(mm.labels.size() >= 3 and mm.labels.size() <= 7, "label count %d" % mm.labels.size())
	var rects: Array[Rect2] = []
	var overlap := false
	for l in mm.labels:
		var r := Rect2(l["pos"] + Vector2(0, -12), Vector2(l["text"].length() * 7.0, 14))
		for o in rects:
			overlap = overlap or o.intersects(r)
		rects.append(r)
	check(not overlap, "labels do not overlap")

	# --- day / night
	var dn: DayNight = main._daynight
	dn.hours = 12.0
	dn._apply()
	check(dn.night_factor() < 0.05 and dn.sun.light_energy > 0.9, "noon: bright (energy %.2f)" % dn.sun.light_energy)
	check(main._car._lights[0].visible == false, "noon: headlights off")
	dn.hours = 0.0
	dn._apply()
	check(dn.night_factor() > 0.95 and not dn.sun.visible, "midnight: dark, sun off")
	check(main._car._lights[0].visible, "midnight: headlights on")
	dn.hours = 18.0
	dn._apply()
	check(dn.sun.light_color.b < 0.6, "sunset: warm sun colour (b=%.2f)" % dn.sun.light_color.b)
	dn.hours = 23.5
	check(dn.clock_text() == "23:30", "clock text %s" % dn.clock_text())
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
