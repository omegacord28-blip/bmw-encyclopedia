class_name ServiceManager
extends Node3D
## Places the player can use: repair shops (drive in: repair, respray clears 1-2 stars),
## pharmacies and hospitals (walk in: heal; hospitals are also where you wake up).
## Real ones come from services.osmc (OSM POIs), snapped to the nearest road. Where the
## map has none within SPACING, extra ones are placed at junctions so every area has them.

enum { REPAIR, PHARMACY, HOSPITAL }

const NAMES := ["СТО", "Аптека", "Лікарня"]
const COLORS := [Color(0.25, 0.85, 1.0), Color(0.3, 1.0, 0.45), Color(1.0, 0.35, 0.4)]
const RADIUS := [6.5, 3.0, 4.0]
const SPACING := [650.0, 550.0, 1400.0]
const KIND_OF := {"car_repair": REPAIR, "pharmacy": PHARMACY, "hospital": HOSPITAL, "clinic": HOSPITAL}
const SHOW_DIST := 260.0
const BLIP_DIST := 380.0

## [{kind: int, pos: Vector2, name: String}]
var places: Array[Dictionary] = []
var graph: RoadGraph

var _markers := {}            # place index -> MissionMarker
var _marker_timer := 0.0
var reference: Node3D


func setup(g: RoadGraph, raw: Array) -> void:
	graph = g
	for p: Dictionary in raw:
		if not KIND_OF.has(p.get("k", "")):
			continue
		var kind: int = KIND_OF[p["k"]]
		var at := _snap(Vector2(p["x"], p["z"]), kind == REPAIR)
		places.append({"kind": kind, "pos": at, "name": String(p.get("n", ""))})
	_fill_gaps()


func label(i: int) -> String:
	var pl: Dictionary = places[i]
	return pl["name"] if pl["name"] != "" else NAMES[pl["kind"]]


## Index of the place whose zone contains `p` (repair shops only count in a car, the rest on foot), or -1.
func place_at(p: Vector2, in_car: bool) -> int:
	for i in places.size():
		var pl: Dictionary = places[i]
		var k: int = pl["kind"]
		if (k == REPAIR) != in_car:
			continue
		if p.distance_to(pl["pos"]) < RADIUS[k]:
			return i
	return -1


func nearest(kind: int, p: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in places.size():
		if places[i]["kind"] == kind:
			var d := p.distance_to(places[i]["pos"])
			if d < best_d:
				best_d = d
				best = i
	return best


func blips(center: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pl in places:
		if center.distance_to(pl["pos"]) < BLIP_DIST:
			out.append({"pos": pl["pos"], "color": COLORS[pl["kind"]]})
	return out


func _process(delta: float) -> void:
	if reference == null:
		return
	_marker_timer -= delta
	if _marker_timer > 0.0:
		return
	_marker_timer = 0.5
	var c := Vector2(reference.global_position.x, reference.global_position.z)
	for i in places.size():
		var near := c.distance_to(places[i]["pos"]) < SHOW_DIST
		if near and not _markers.has(i):
			var k: int = places[i]["kind"]
			var m := MissionMarker.new(COLORS[k], label(i), RADIUS[k], 0.25)   # flat ring + sign
			var pos: Vector2 = places[i]["pos"]
			m.position = Vector3(pos.x, Terrain.height(pos.x, pos.y) + ChunkBuilder.Y_ROAD, pos.y)
			add_child(m)
			_markers[i] = m
		elif not near and _markers.has(i):
			(_markers[i] as Node).queue_free()
			_markers.erase(i)


## Closest point on a road near `p`: in the lane (drive-in) or on the sidewalk on p's side.
func _snap(p: Vector2, in_lane: bool) -> Vector2:
	var n := graph.nearest_node(p)
	if n < 0:
		return p
	var best := p
	var best_d := INF
	var ids: Array[int] = [n]
	for ei in (graph.nodes[n] as RoadGraph.GNode).edges:
		var e := graph.edges[ei]
		ids.append(e.b if e.a == n else e.a)
	for id in ids:
		for ei in (graph.nodes[id] as RoadGraph.GNode).edges:
			var e := graph.edges[ei]
			for i in e.pts.size() - 1:
				var q := Geometry2D.get_closest_point_to_segment(p, e.pts[i], e.pts[i + 1])
				var d := q.distance_to(p)
				if d < best_d:
					var t := (e.pts[i + 1] - e.pts[i]).normalized()
					var nrm := Vector2(-t.y, t.x)
					if nrm.dot(p - q) < 0.0:
						nrm = -nrm
					best_d = d
					best = q + nrm * (e.width * 0.25 if in_lane else e.width * 0.5 + 1.2)
	return best


## Deterministic extra places at junctions wherever a kind is missing within SPACING.
func _fill_gaps() -> void:
	var junctions: Array[int] = []
	for id: int in graph.nodes:
		if (graph.nodes[id] as RoadGraph.GNode).edges.size() >= 2:
			junctions.append(id)
	junctions.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261129
	for i in range(junctions.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp := junctions[i]
		junctions[i] = junctions[j]
		junctions[j] = tmp
	for kind in [REPAIR, PHARMACY, HOSPITAL]:
		var cell: float = SPACING[kind]
		var grid := {}
		for pl in places:
			if pl["kind"] == kind:
				_grid_add(grid, pl["pos"], cell)
		for id in junctions:
			var node: RoadGraph.GNode = graph.nodes[id]
			if _grid_near(grid, node.pos, cell):
				continue
			var e := graph.edges[node.edges[kind % node.edges.size()]]
			if e.length < 30.0:
				continue
			var s := 16.0 if e.a == id else e.length - 16.0
			var q := e.point_at(s)
			var t := e.tangent_at(s)
			var pos := q + Vector2(-t.y, t.x) * (e.width * 0.25 if kind == REPAIR else e.width * 0.5 + 1.2)
			places.append({"kind": kind, "pos": pos, "name": ""})
			_grid_add(grid, pos, cell)


static func _grid_add(grid: Dictionary, p: Vector2, cell: float) -> void:
	var k := Vector2i(floori(p.x / cell), floori(p.y / cell))
	if not grid.has(k):
		grid[k] = []
	(grid[k] as Array).append(p)


static func _grid_near(grid: Dictionary, p: Vector2, cell: float) -> bool:
	var k := Vector2i(floori(p.x / cell), floori(p.y / cell))
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for q: Vector2 in grid.get(k + Vector2i(dx, dz), []):
				if q.distance_to(p) < cell:
					return true
	return false
