class_name Navigator
extends RefCounted
## GPS on the road graph. plan_to() finds the shortest drivable route (A*, one-way streets
## respected) and turns it into a polyline; update() snaps the player's position to that line, so
## progress follows where you really are. Leaving the route for OFF_ROUTE_TIME seconds replans
## from the current position.

const OFF_ROUTE_DIST := 40.0
const OFF_ROUTE_TIME := 2.5
const ARRIVE_DIST := 22.0
const STRAIGHT := 0.4          # rad: smaller turns are not announced

var graph: RoadGraph
var active := false
var dest := Vector2.ZERO
var path := PackedVector2Array()
var path_z := PackedFloat32Array()     # deck height at path points on bridges / in tunnels, else NAN
var cum := PackedFloat32Array()
var progress := 0.0                    # arc length of the position's projection on the path
var turns: Array[Dictionary] = []      # {s: arc length of the junction, text, street}
var ranges: Array[Dictionary] = []     # {s0, s1, street}: which street each part of the path is on
var off_route := false

var _off_time := 0.0
var _seg := 0


func _init(g: RoadGraph) -> void:
	graph = g


func clear() -> void:
	active = false
	path = PackedVector2Array()
	path_z = PackedFloat32Array()
	cum = PackedFloat32Array()
	turns.clear()
	ranges.clear()
	progress = 0.0
	_off_time = 0.0
	off_route = false


## Plan from a world position to a world position. Returns true if a route exists.
func plan_to(start_pos: Vector3, dest_pos: Vector3) -> bool:
	return plan_from(Vector2(start_pos.x, start_pos.z), Vector2(dest_pos.x, dest_pos.z))


func plan_from(start: Vector2, goal: Vector2) -> bool:
	var a := graph.nearest_node(start)
	var b := graph.nearest_node(goal)
	if a < 0 or b < 0:
		return false
	var steps := graph.route(a, b)
	if steps.is_empty() and a != b:
		return false
	clear()
	dest = goal
	var pts := PackedVector2Array([start])
	var zs := PackedFloat32Array([NAN])
	var street_of: Array[String] = [""]
	var node_pos := (graph.nodes[a] as RoadGraph.GNode).pos
	if node_pos.distance_to(start) > 1.0:
		pts.append(node_pos)
		zs.append(NAN)
		street_of.append("")
	var junction_idx: Array[int] = []      # index in pts of the junction that starts each edge
	for st in steps:
		var e := graph.edges[st.x]
		var seq := e.pts if st.y > 0 else _reversed(e.pts)
		var zseq := e.z if st.y > 0 else _reversed_f(e.z)
		junction_idx.append(pts.size() - 1)
		for k in range(1, seq.size()):
			pts.append(seq[k])
			zs.append(zseq[k] if zseq.size() == seq.size() else NAN)
			street_of.append(e.street)
	if pts[pts.size() - 1].distance_to(goal) > 1.0:
		pts.append(goal)
		zs.append(NAN)
		street_of.append("")
	path = pts
	path_z = zs
	cum = PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + pts[i].distance_to(pts[i - 1]))
	# turns and street ranges
	for k in range(1, steps.size()):
		var e_in := graph.edges[steps[k - 1].x]
		var e_out := graph.edges[steps[k].x]
		var d_in := _end_dir(e_in, steps[k - 1].y)
		var d_out := _start_dir(e_out, steps[k].y)
		var ang := atan2(d_in.x * d_out.y - d_in.y * d_out.x, d_in.dot(d_out))
		if absf(ang) > STRAIGHT or e_in.street != e_out.street:
			var text := "прямо"
			if ang > STRAIGHT:
				text = "праворуч"
			elif ang < -STRAIGHT:
				text = "ліворуч"
			turns.append({"s": cum[junction_idx[k]], "text": text, "street": e_out.street})
	var s0 := 0.0
	var cur := ""
	for i in range(1, pts.size()):
		if street_of[i] != cur and street_of[i] != "":
			if cur != "" or i > 1:
				ranges.append({"s0": s0, "s1": cum[i - 1], "street": cur})
			s0 = cum[i - 1]
			cur = street_of[i]
	ranges.append({"s0": s0, "s1": cum[cum.size() - 1], "street": cur})
	active = true
	return true


static func _reversed(p: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(p.size() - 1, -1, -1):
		out.append(p[i])
	return out


static func _reversed_f(p: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(p.size() - 1, -1, -1):
		out.append(p[i])
	return out


static func _start_dir(e: RoadGraph.Edge, dir: int) -> Vector2:
	var n := e.pts.size()
	return (e.pts[1] - e.pts[0]).normalized() if dir > 0 else (e.pts[n - 2] - e.pts[n - 1]).normalized()


static func _end_dir(e: RoadGraph.Edge, dir: int) -> Vector2:
	var n := e.pts.size()
	return (e.pts[n - 1] - e.pts[n - 2]).normalized() if dir > 0 else (e.pts[0] - e.pts[1]).normalized()


func length() -> float:
	return cum[cum.size() - 1] if not cum.is_empty() else 0.0


func distance_remaining() -> float:
	return maxf(length() - progress, 0.0) if active else 0.0


## Snap `pos` (world xz) to the route. Returns "arrived", "off" (time to replan) or "".
func update(pos: Vector2, delta: float) -> String:
	if not active or path.size() < 2:
		return ""
	var best_d := INF
	var best_s := progress
	var lo := maxi(_seg - 3, 0)
	var hi := mini(_seg + 40, path.size() - 2)
	for pass_i in 2:
		for i in range(lo, hi + 1):
			var q := Geometry2D.get_closest_point_to_segment(pos, path[i], path[i + 1])
			var d := q.distance_to(pos)
			if d < best_d:
				best_d = d
				best_s = cum[i] + q.distance_to(path[i])
				_seg = i
		if best_d < OFF_ROUTE_DIST or pass_i == 1:
			break
		lo = 0                    # lost: look at the whole route
		hi = path.size() - 2
	progress = best_s
	if length() - progress < ARRIVE_DIST and pos.distance_to(dest) < ARRIVE_DIST * 2.5:
		return "arrived"
	if best_d > OFF_ROUTE_DIST:
		_off_time += delta
		off_route = true
		if _off_time > OFF_ROUTE_TIME:
			_off_time = 0.0
			return "off"
	else:
		_off_time = 0.0
		off_route = false
	return ""


## Current street name, the next announced turn and the distance to it.
func guidance() -> Dictionary:
	if not active:
		return {"street": "", "next_turn": "", "distance_to_turn": 0.0}
	var street := ""
	for r in ranges:
		if progress >= float(r["s0"]) and progress <= float(r["s1"]) + 0.1:
			street = String(r["street"])
			break
	for t in turns:
		if float(t["s"]) > progress + 3.0:
			var nm := String(t["street"])
			var text := String(t["text"]) + (" на " + nm if nm != "" else "")
			return {"street": street, "next_turn": text, "distance_to_turn": float(t["s"]) - progress}
	return {"street": street, "next_turn": "до цілі", "distance_to_turn": distance_remaining()}


## The part of the route ahead of the player, at most `max_len` metres, as world xz points.
func route_ahead(max_len: float) -> PackedVector2Array:
	return _ahead(max_len)[0]


## Heights belonging to route_ahead(): the deck / floor height on bridges and in tunnels, NAN on the ground.
func route_ahead_z(max_len: float) -> PackedFloat32Array:
	return _ahead(max_len)[1]


func _ahead(max_len: float) -> Array:
	var out := PackedVector2Array()
	var oz := PackedFloat32Array()
	if not active:
		return [out, oz]
	var end_s := progress + max_len
	for i in path.size() - 1:
		if cum[i + 1] < progress:
			continue
		if cum[i] > end_s:
			break
		if out.is_empty():
			var t := clampf((progress - cum[i]) / maxf(cum[i + 1] - cum[i], 0.01), 0.0, 1.0)
			out.append(path[i].lerp(path[i + 1], t))
			oz.append(lerpf(path_z[i], path_z[i + 1], t) if (is_finite(path_z[i]) and is_finite(path_z[i + 1])) else NAN)
		out.append(path[i + 1])
		oz.append(path_z[i + 1])
	return [out, oz]
