class_name RoadGraph
extends RefCounted
## Road graph from data/world/graph.osmc (written by tools/convert.py).
## Edges join junction nodes; a two-way edge can be driven in both directions
## (dir +1 = a->b, dir -1 = b->a).

const SPEED := {  # m/s
	"motorway": 24.0, "motorway_link": 14.0, "trunk": 18.0, "trunk_link": 12.0,
	"primary": 14.0, "primary_link": 10.0, "secondary": 12.0, "secondary_link": 9.0,
	"tertiary": 11.0, "tertiary_link": 9.0, "unclassified": 9.0, "residential": 8.5,
	"living_street": 5.0,
}


class Edge:
	var a := 0
	var b := 0
	var pts := PackedVector2Array()
	var cum := PackedFloat32Array()
	var length := 0.0
	var width := 7.0
	var oneway := false
	var speed := 8.0
	var street := ""
	var sidewalk := true
	var z := PackedFloat32Array()      # road height per vertex on bridges / in tunnels; empty = on the ground

	func _segment(s: float) -> int:
		for i in range(1, cum.size()):
			if s <= cum[i]:
				return i - 1
		return cum.size() - 2

	func point_at(s: float) -> Vector2:
		s = clampf(s, 0.0, length)
		var i := _segment(s)
		var seg := cum[i + 1] - cum[i]
		var t := 0.0 if seg < 0.001 else (s - cum[i]) / seg
		return pts[i].lerp(pts[i + 1], t)

	## Height of the road surface line at arc length s: the deck / floor profile on a structure, else the ground.
	func y_at(s: float) -> float:
		s = clampf(s, 0.0, length)
		var i := _segment(s)
		var seg := cum[i + 1] - cum[i]
		var t := 0.0 if seg < 0.001 else (s - cum[i]) / seg
		if z.size() == pts.size():
			return lerpf(z[i], z[i + 1], t)
		var p := pts[i].lerp(pts[i + 1], t)
		return Terrain.height(p.x, p.y)

	## Unit direction of travel in the +dir sense of increasing s.
	func tangent_at(s: float) -> Vector2:
		var i := _segment(clampf(s, 0.0, length))
		var d := pts[i + 1] - pts[i]
		return d.normalized() if d.length_squared() > 1e-6 else Vector2(0, -1)

	## Lateral offset of the driving lane from the centre line.
	func lane_offset() -> float:
		return 0.0 if oneway else clampf(width * 0.25, 1.2, 3.0)


class GNode:
	var id := 0
	var pos := Vector2.ZERO
	var sig := -1            # signal group id, -1 = no light
	var stop := false        # stop sign
	var stop_off := 6.0      # distance of the stop line before the node centre
	var y := 0.0             # height of the road at the node (the deck on a bridge)
	var edges: Array[int] = []

const GRID := 100.0

var nodes := {}              # int -> GNode
var edges: Array[Edge] = []
var _grid := {}              # Vector2i -> PackedInt32Array of edge indices touching that cell


func load_world() -> bool:
	var data: Variant = WorldData.read_json(WorldData.ROOT + "graph.osmc")
	if not data is Dictionary:
		return false
	for n: Array in data["nodes"]:
		var g := GNode.new()
		g.id = int(n[0])
		g.pos = Vector2(n[1], n[2])
		g.sig = int(n[3])
		g.stop = int(n[4]) == 1
		nodes[g.id] = g
	for e: Dictionary in data["edges"]:
		var ed := Edge.new()
		ed.a = int(e["a"])
		ed.b = int(e["b"])
		ed.width = float(e["w"])
		ed.oneway = int(e["o"]) == 1
		ed.speed = SPEED.get(String(e["hw"]), 8.0)
		ed.street = String(e["n"])
		ed.sidewalk = int(e.get("sw", 1)) == 1
		for zz in e.get("z", []):
			ed.z.append(float(zz))
		var acc := 0.0
		for i in e["p"].size():
			var p := Vector2(e["p"][i][0], e["p"][i][1])
			ed.pts.append(p)
			if i > 0:
				acc += ed.pts[i - 1].distance_to(p)
			ed.cum.append(acc)
		ed.length = acc
		if acc < 1.0:
			continue
		var idx := edges.size()
		edges.append(ed)
		nodes[ed.a].edges.append(idx)
		if ed.b != ed.a:
			nodes[ed.b].edges.append(idx)
	_build_grid()
	for g: GNode in nodes.values():
		if not g.edges.is_empty():
			var e := edges[g.edges[0]]
			g.y = e.y_at(0.0 if e.a == g.id else e.length)
	# the stop line sits before the widest crossing road
	for g: GNode in nodes.values():
		var w := 0.0
		for ei in g.edges:
			w = maxf(w, edges[ei].width)
		g.stop_off = maxf(w * 0.5 + 2.0, 6.0)
	return not edges.is_empty()


func _build_grid() -> void:
	_grid.clear()
	for ei in edges.size():
		var pts := edges[ei].pts
		var last := Vector2i(2147483647, 0)
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			for cx in range(floori(minf(a.x, b.x) / GRID), floori(maxf(a.x, b.x) / GRID) + 1):
				for cz in range(floori(minf(a.y, b.y) / GRID), floori(maxf(a.y, b.y) / GRID) + 1):
					var key := Vector2i(cx, cz)
					if key == last:
						continue
					last = key
					var cell: PackedInt32Array = _grid.get(key, PackedInt32Array())
					if cell.is_empty() or cell[cell.size() - 1] != ei:
						cell.append(ei)
					_grid[key] = cell


## Height of the road surface line at (or next to) `p`: the deck on a bridge, else the ground.
func surface_y(p: Vector2) -> float:
	var best := 12.0
	var y := Terrain.height(p.x, p.y)
	for ei in edges_near(p, 12.0):
		var e := edges[ei]
		if e.z.is_empty():
			continue
		for i in e.pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, e.pts[i], e.pts[i + 1])
			var d := q.distance_to(p)
			if d < best:
				best = d
				y = e.y_at(e.cum[i] + q.distance_to(e.pts[i]))
	return y


## Edge indices that have a piece within roughly `radius` of `p` (may include a few farther ones).
func edges_near(p: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen := {}
	for cx in range(floori((p.x - radius) / GRID), floori((p.x + radius) / GRID) + 1):
		for cz in range(floori((p.y - radius) / GRID), floori((p.y + radius) / GRID) + 1):
			for ei in _grid.get(Vector2i(cx, cz), PackedInt32Array()):
				if not seen.has(ei):
					seen[ei] = true
					out.append(ei)
	return out


## Edges (and directions) a vehicle may take when leaving `node_id`, as Vector2i(edge, dir).
## `from_edge` is where it came from; U-turn only at dead ends.
func exits(node_id: int, from_edge: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var g: GNode = nodes[node_id]
	for ei in g.edges:
		if ei == from_edge:
			continue
		var e := edges[ei]
		if e.a == node_id:
			out.append(Vector2i(ei, 1))
		if e.b == node_id and not e.oneway:
			out.append(Vector2i(ei, -1))
	if out.is_empty():
		var fe := edges[from_edge]
		if not fe.oneway:
			out.append(Vector2i(from_edge, 1 if fe.a == node_id else -1))
	return out


## Where a pedestrian may continue when it reaches `node_id` (only edges with sidewalks).
## Empty = dead end: the caller turns around.
func walk_exits(node_id: int, from_edge: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var g: GNode = nodes[node_id]
	for ei in g.edges:
		var e := edges[ei]
		if ei == from_edge or not e.sidewalk:
			continue
		if e.a == node_id:
			out.append(Vector2i(ei, 1))
		if e.b == node_id:
			out.append(Vector2i(ei, -1))
	return out


## Shortest driving distance (m) from `src` to every reachable node (respects one-way roads
## unless `undirected`). Nodes farther than `cutoff` are not expanded.
func dijkstra(src: int, undirected := false, cutoff := INF) -> Dictionary:
	var dist := {src: 0.0}
	var done := {}
	var hd := PackedFloat64Array([0.0])      # binary min-heap: distances ...
	var hn := PackedInt64Array([src])        # ... and node ids
	while hd.size() > 0:
		var d := hd[0]
		var u := hn[0]
		var last := hd.size() - 1
		hd[0] = hd[last]
		hn[0] = hn[last]
		hd.resize(last)
		hn.resize(last)
		var i := 0
		while true:
			var l := 2 * i + 1
			var m := i
			if l < hd.size() and hd[l] < hd[m]:
				m = l
			if l + 1 < hd.size() and hd[l + 1] < hd[m]:
				m = l + 1
			if m == i:
				break
			var td := hd[i]
			var tn := hn[i]
			hd[i] = hd[m]
			hn[i] = hn[m]
			hd[m] = td
			hn[m] = tn
			i = m
		if done.has(u):
			continue
		done[u] = true
		if d > cutoff:
			continue
		for ei in nodes[u].edges:
			var e := edges[ei]
			var v := -1
			if e.a == u:
				v = e.b
			elif e.b == u and (undirected or not e.oneway):
				v = e.a
			if e.a == u and e.b == u:
				continue
			if v < 0:
				continue
			var nd := d + e.length
			if not dist.has(v) or nd < dist[v]:
				dist[v] = nd
				hd.append(nd)
				hn.append(v)
				var c := hd.size() - 1
				while c > 0 and hd[(c - 1) / 2] > hd[c]:
					var p := (c - 1) / 2
					var sd := hd[p]
					var sn := hn[p]
					hd[p] = hd[c]
					hn[p] = hn[c]
					hd[c] = sd
					hn[c] = sn
					c = p
	return dist


## Id of the graph node closest to `p`: looks at the roads within 150 m first (fast), then everywhere.
func nearest_node(p: Vector2) -> int:
	var best := -1
	var best_d := INF
	for ei in edges_near(p, 150.0):
		var e := edges[ei]
		for id in [e.a, e.b]:
			var d: float = (nodes[id] as GNode).pos.distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = id
	if best >= 0:
		return best
	for id: int in nodes:
		var d: float = (nodes[id] as GNode).pos.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = id
	return best


## Shortest drivable route (A*, one-way streets respected) from node `src` to node `dst` as a list of
## Vector2i(edge index, direction +1 = a->b / -1 = b->a). Empty when unreachable or src == dst.
func route(src: int, dst: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if src == dst or not nodes.has(src) or not nodes.has(dst):
		return out
	var goal: Vector2 = (nodes[dst] as GNode).pos
	var dist := {src: 0.0}
	var came := {}              # node id -> [previous node, edge, direction] (OSM ids do not fit in 32 bits)
	var done := {}
	var hf := PackedFloat64Array([(nodes[src] as GNode).pos.distance_to(goal)])
	var hn := PackedInt64Array([src])
	while hf.size() > 0:
		var u := hn[0]
		var last := hf.size() - 1
		hf[0] = hf[last]
		hn[0] = hn[last]
		hf.resize(last)
		hn.resize(last)
		var i := 0
		while true:
			var l := 2 * i + 1
			var m := i
			if l < hf.size() and hf[l] < hf[m]:
				m = l
			if l + 1 < hf.size() and hf[l + 1] < hf[m]:
				m = l + 1
			if m == i:
				break
			var tf := hf[i]
			var tn := hn[i]
			hf[i] = hf[m]
			hn[i] = hn[m]
			hf[m] = tf
			hn[m] = tn
			i = m
		if done.has(u):
			continue
		done[u] = true
		if u == dst:
			break
		for ei in (nodes[u] as GNode).edges:
			var e := edges[ei]
			var v := -1
			var dir := 0
			if e.a == u:
				v = e.b
				dir = 1
			elif e.b == u and not e.oneway:
				v = e.a
				dir = -1
			if v < 0 or v == u or done.has(v):
				continue
			var nd: float = float(dist[u]) + e.length
			if not dist.has(v) or nd < float(dist[v]):
				dist[v] = nd
				came[v] = [u, ei, dir]
				hf.append(nd + (nodes[v] as GNode).pos.distance_to(goal))
				hn.append(v)
				var c := hf.size() - 1
				while c > 0 and hf[(c - 1) / 2] > hf[c]:
					var p := (c - 1) / 2
					var sf := hf[p]
					var sn := hn[p]
					hf[p] = hf[c]
					hn[p] = hn[c]
					hf[c] = sf
					hn[c] = sn
					c = p
	if not came.has(dst):
		return out
	var cur := dst
	while cur != src:
		var step: Array = came[cur]
		out.append(Vector2i(int(step[1]), int(step[2])))
		cur = int(step[0])
	out.reverse()
	return out
