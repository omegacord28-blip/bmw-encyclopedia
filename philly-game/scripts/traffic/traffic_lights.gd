class_name TrafficLights
extends Node3D
## Signals with one shared cycle per intersection group: while axis 0 is
## green/yellow the crossing axis 1 is red, then they swap (with an all-red gap).
## Heads are drawn as 1 static mesh + 3 MultiMeshes (red/yellow/green lamps).

enum { GREEN, YELLOW, RED }

const GREEN_T := 12.0
const YELLOW_T := 3.0
const ALL_RED := 2.0
const PERIOD := 2.0 * (GREEN_T + YELLOW_T + ALL_RED)
const POLE_H := 4.6

var time := 0.0

var _approach := {}            # key (edge*2 + (1 if dir>0)) -> Vector2i(group, axis)
var _heads: Array[Dictionary] = []   # {group, axis, pos: Vector3, yaw: float}
var _mm: Array[MultiMesh] = []
var _last := PackedInt32Array()
var _timer := 0.0


static func key(edge_idx: int, dir: int) -> int:
	return edge_idx * 2 + (1 if dir > 0 else 0)


func setup(graph: RoadGraph) -> void:
	var ref := {}                       # group -> reference direction (defines axis 0)
	var poles := ChunkBuilder.Surf.new()
	for g: RoadGraph.GNode in graph.nodes.values():
		if g.sig < 0:
			continue
		for ei in g.edges:
			var e := graph.edges[ei]
			# directions in which traffic can arrive at this node on this edge
			var arrivals: Array[Vector2i] = []
			if e.b == g.id:
				arrivals.append(Vector2i(ei, 1))
			if e.a == g.id and not e.oneway:
				arrivals.append(Vector2i(ei, -1))
			for arr in arrivals:
				var prev: Vector2 = e.pts[e.pts.size() - 2] if arr.y > 0 else e.pts[1]
				var d := (g.pos - prev).normalized()
				if not ref.has(g.sig):
					ref[g.sig] = d
				var axis := 0 if absf(d.dot(ref[g.sig])) > 0.7 else 1
				_approach[key(arr.x, arr.y)] = Vector2i(g.sig, axis)
				var right := Vector2(-d.y, d.x)
				var p2 := g.pos - d * g.stop_off + right * (e.width * 0.5 + 0.8)
				var head := {"group": g.sig, "axis": axis, "pos": Vector3(p2.x, Terrain.height(p2.x, p2.y) + ChunkBuilder.Y_SIDEWALK, p2.y),
					"yaw": atan2(-d.x, -d.y)}
				_heads.append(head)
				var base: Vector3 = head["pos"]
				ChunkBuilder.box_surf(poles, base, Vector3(0.15, POLE_H, 0.15), Color(0.2, 0.2, 0.22))
				ChunkBuilder.box_surf(poles, base + Vector3(0, POLE_H - 0.1, 0), Vector3(0.42, 1.15, 0.36), Color(0.07, 0.07, 0.07))

	if _heads.is_empty():
		return
	add_child(poles.to_instance("Poles"))
	var colors := [Color(0.1, 1.0, 0.2), Color(1.0, 0.8, 0.0), Color(1.0, 0.1, 0.1)]  # GREEN, YELLOW, RED
	for c: Color in colors:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var box := BoxMesh.new()
		box.size = Vector3(0.3, 0.3, 0.08)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = c
		box.material = mat
		mm.mesh = box
		mm.instance_count = _heads.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		add_child(mmi)
		_mm.append(mm)
	_last.resize(_heads.size())
	_last.fill(-1)
	_refresh(true)


func head_count() -> int:
	return _heads.size()


## State of the light facing traffic that is about to leave `edge_idx` in `dir`.
func state_for(edge_idx: int, dir: int) -> int:
	var k := key(edge_idx, dir)
	if not _approach.has(k):
		return GREEN
	var ga: Vector2i = _approach[k]
	return group_state(ga.x, ga.y)


func group_state(group: int, axis: int) -> int:
	var t := fposmod(time + float((group * 7) % int(PERIOD)), PERIOD)
	var u := t if axis == 0 else fposmod(t - PERIOD * 0.5, PERIOD)
	if u < GREEN_T:
		return GREEN
	if u < GREEN_T + YELLOW_T:
		return YELLOW
	return RED


func _process(delta: float) -> void:
	time += delta
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.1
		_refresh(false)


func _refresh(force: bool) -> void:
	for i in _heads.size():
		var h: Dictionary = _heads[i]
		var st := group_state(h["group"], h["axis"])
		if st == _last[i] and not force:
			continue
		_last[i] = st
		var basis := Basis(Vector3.UP, h["yaw"])
		var base: Vector3 = h["pos"] + Vector3(0, POLE_H - 0.1, 0.0)
		# lamp order top->bottom: red, yellow, green; lamps sit on the +Z face (towards oncoming cars)
		var lamp_y := {RED: 0.36, YELLOW: 0.0, GREEN: -0.36}
		for lamp in [GREEN, YELLOW, RED]:
			var on: bool = lamp == st
			var origin: Vector3 = base + basis * Vector3(0, lamp_y[lamp], 0.2)
			var tr := Transform3D(basis if on else Basis.from_scale(Vector3.ZERO), origin)
			_mm[lamp].set_instance_transform(i, tr)
