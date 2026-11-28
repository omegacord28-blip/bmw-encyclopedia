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
	var edges: Array[int] = []

var nodes := {}              # int -> GNode
var edges: Array[Edge] = []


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
	# the stop line sits before the widest crossing road
	for g: GNode in nodes.values():
		var w := 0.0
		for ei in g.edges:
			w = maxf(w, edges[ei].width)
		g.stop_off = maxf(w * 0.5 + 2.0, 6.0)
	return not edges.is_empty()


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
