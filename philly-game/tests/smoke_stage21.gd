extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage21.gd
## Stage 21: pedestrians keep off the road (corners, turn-arounds, running away, a carjacked driver).

var fails := 0
var graph: RoadGraph


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _dist(e: RoadGraph.Edge, p: Vector2) -> float:
	var best := INF
	for i in e.pts.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, e.pts[i], e.pts[i + 1]).distance_to(p))
	return best


## How far into the carriageway of `e` the point is (positive = on the asphalt).
func _depth(e: RoadGraph.Edge, p: Vector2) -> float:
	return e.width * 0.5 - _dist(e, p)


func _ped_on(m: PedestrianManager, ei: int, dir: int, s: float, side: int) -> PedestrianManager.Ped:
	var p := m._new_ped()
	p.edge_idx = ei
	p.dir = dir
	p.s = s
	p.side = side
	p.speed = 1.4
	var e := graph.edges[ei]
	p.pos = m._nominal(p, e)
	var t := e.tangent_at(s) * dir
	p.fwd = t
	p.nrm = Vector2(-t.y, t.x)
	m.peds.append(p)
	return p


func _init() -> void:
	Terrain.setup()
	graph = RoadGraph.new()
	check(graph.load_world(), "road graph loads")
	var ref := Node3D.new()
	root.add_child(ref)
	ref.global_position = Vector3(0.0, 0.0, 0.0)
	var m := PedestrianManager.new()
	root.add_child(m)
	m.setup(graph, ref)
	m.limit = 0

	# ---------------------------------------------------------------- a whole city of walkers
	var total := 0
	var on_own := 0
	var on_other := 0
	var walkers := 0
	for at: Vector2 in [Vector2(0, 0), Vector2(-100, 7980), Vector2(1450, 3370), Vector2(-3000, 6000), Vector2(1200, -3000)]:
		var rf := Node3D.new()
		root.add_child(rf)
		rf.global_position = Vector3(at.x, 0.0, at.y)
		var city := PedestrianManager.new()
		root.add_child(city)
		city.setup(graph, rf)
		var start := {}
		for step in 1200:                             # 120 s
			city._process(0.1)
			if step < 60 or step % 5 != 0:
				continue
			for p in city.peds:
				if p.state == PedestrianManager.DOWN:
					continue
				total += 1
				var e: RoadGraph.Edge = graph.edges[p.edge_idx]
				if _depth(e, p.pos) > -0.3:
					on_own += 1
				else:
					for ei in graph.edges_near(p.pos, 12.0):
						if ei != p.edge_idx and _depth(graph.edges[ei], p.pos) > -0.3:
							on_other += 1
							break
				var id := p.get_instance_id()
				if not start.has(id):
					start[id] = p.pos
				if p.pos.distance_to(start[id]) > 30.0 and not start.has(-id):
					start[-id] = true
					walkers += 1
		city.queue_free()
		rf.queue_free()
	check(total > 5000 and walkers > 40, "%d pedestrian samples, %d of them walked 30 m or more" % [total, walkers])
	check(float(on_own) / total < 0.002, "on the asphalt of their own street: %.2f %% of the time" % (100.0 * on_own / total))
	check(float(on_other) / total < 0.02, "on a street they cross: %.2f %% (side streets crossed straight on, in a hurry)" % (100.0 * on_other / total))

	# ---------------------------------------------------------------- a dead end: turn round on the same pavement
	var dead := -1
	var corner := -1
	for id: int in graph.nodes:
		var g: RoadGraph.GNode = graph.nodes[id]
		if g.edges.size() == 1 and dead < 0:
			var e: RoadGraph.Edge = graph.edges[g.edges[0]]
			if e.sidewalk and e.length > 40.0 and e.width >= 5.0:
				dead = id
		if g.edges.size() == 2 and corner < 0:
			var e0: RoadGraph.Edge = graph.edges[g.edges[0]]
			var e1: RoadGraph.Edge = graph.edges[g.edges[1]]
			if e0.sidewalk and e1.sidewalk and e0.length > 40.0 and e1.length > 40.0 and e0.width >= 6.0 and e1.width >= 6.0:
				var t0 := e0.tangent_at(e0.length if e0.b == id else 0.0) * (1.0 if e0.b == id else -1.0)
				var t1 := e1.tangent_at(0.0 if e1.a == id else e1.length) * (1.0 if e1.a == id else -1.0)
				if absf(t0.x * t1.y - t0.y * t1.x) > 0.7 and e0.a != e0.b and e1.a != e1.b:
					corner = id
	check(dead >= 0 and corner >= 0, "found a dead end (node %d) and a corner (node %d) in the graph" % [dead, corner])
	if dead >= 0:
		var g: RoadGraph.GNode = graph.nodes[dead]
		var e: RoadGraph.Edge = graph.edges[g.edges[0]]
		var dir := 1 if e.b == dead else -1
		for side in [1, -1]:
			var p := _ped_on(m, g.edges[0], dir, e.length - 20.0 if dir > 0 else 20.0, side)
			var worst := -INF
			var turned := false
			var jump := 0.0
			var last := p.pos
			for i in 300:                              # 30 s: walks 20 m to the end (turns round after 14 s) and back
				m._step(p, 0.1)
				worst = maxf(worst, _depth(e, p.pos))
				jump = maxf(jump, p.pos.distance_to(last))
				last = p.pos
				if p.dir == -dir:
					turned = true
			check(turned and worst < -0.3, "dead end, side %d: turns round and never touches the asphalt (deepest %.2f m)" % [side, worst])
			check(jump < 0.5, "…and never jumps (largest step %.2f m)" % jump)
			m.peds.erase(p)
	if corner >= 0:
		var g: RoadGraph.GNode = graph.nodes[corner]
		var e0: RoadGraph.Edge = graph.edges[g.edges[0]]
		var e1: RoadGraph.Edge = graph.edges[g.edges[1]]
		for side in [1, -1]:
			var dir := 1 if e0.b == corner else -1
			var p := _ped_on(m, g.edges[0], dir, e0.length - 25.0 if dir > 0 else 25.0, side)
			var worst := -INF
			var changed := false
			var jump := 0.0
			var last := p.pos
			for i in 450:
				m._step(p, 0.1)
				worst = maxf(worst, maxf(_depth(e0, p.pos), _depth(e1, p.pos)))
				jump = maxf(jump, p.pos.distance_to(last))
				last = p.pos
				if p.edge_idx == g.edges[1]:
					changed = true
			check(changed and worst < -0.3, "corner, side %d: round the corner and onto the next street, never on the asphalt (deepest %.2f m)" % [side, worst])
			check(jump < 0.6, "…smoothly (largest step %.2f m)" % jump)
			m.peds.erase(p)

	# ---------------------------------------------------------------- running away stays on the pavement
	var run_edge := -1
	for ei in graph.edges.size():
		var e: RoadGraph.Edge = graph.edges[ei]
		if e.sidewalk and e.length > 120.0 and e.width >= 6.0 and e.pts.size() >= 2:
			run_edge = ei
			break
	if run_edge >= 0:
		var e: RoadGraph.Edge = graph.edges[run_edge]
		var p := _ped_on(m, run_edge, 1, e.length * 0.4, 1)
		var from := p.pos - e.tangent_at(p.s) * 8.0
		m._flee(p, from, 6.0)
		var worst := -INF
		var x0 := p.pos
		for i in 40:
			m._step(p, 0.1)
			worst = maxf(worst, _depth(graph.edges[p.edge_idx], p.pos))
		check(p.state == PedestrianManager.FLEE and p.cur > 3.5 and p.dir == 1, "scared: runs away from the danger, along the street (%.1f m/s)" % p.cur)
		check(worst < -0.3 and p.pos.distance_to(x0) > 10.0, "…on the pavement, not across the road (deepest %.2f m, ran %.0f m)" % [worst, p.pos.distance_to(x0)])
		for i in 60:
			m._step(p, 0.1)
		check(p.state == PedestrianManager.WALK and p.cur < 2.0, "…then calms down and walks on")
		m.peds.erase(p)
		# a carjacked driver stands in the street and runs for the pavement
		var mid := e.point_at(e.length * 0.5)
		var before := m.peds.size()
		m.spawn_fleeing(mid, mid + Vector2(3.0, 0.0))
		var d: PedestrianManager.Ped = m.peds[m.peds.size() - 1]
		check(m.peds.size() == before + 1 and d.stray and d.state == PedestrianManager.RETURN, "a carjacked driver runs for the pavement")
		for i in 150:
			m._step(d, 0.1)
		var te: RoadGraph.Edge = graph.edges[d.edge_idx]
		var dd := _dist(te, d.pos)
		check(not d.stray and d.state == PedestrianManager.WALK and dd > te.width * 0.5 + 0.3 and dd < te.width * 0.5 + 2.5,
			"…arrives (%.1f m from the centre line, street half width %.1f) and walks on like anyone else" % [dd, te.width * 0.5])
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
