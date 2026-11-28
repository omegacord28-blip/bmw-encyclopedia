class_name PedestrianManager
extends Node3D
## Pedestrians that stroll along sidewalks of the road graph. They keep to one
## side of the street, take the corner on that side at every junction (so they
## circle blocks) and turn around at dead ends. They never step onto the
## roadway and have no collision (ghosts) yet.
## All pedestrians are drawn with 2 MultiMeshes (bodies, heads) = 2 draw calls.

const SPAWN_MIN := 20.0
const SPAWN_MAX := 140.0
const DESPAWN := 190.0
const SIDEWALK_MID := 1.0     # lateral offset from the kerb line (sidewalk is 2 m wide)
const BODY_COLORS := [
	Color(0.8, 0.2, 0.2), Color(0.2, 0.4, 0.8), Color(0.2, 0.6, 0.3), Color(0.9, 0.75, 0.2),
	Color(0.5, 0.5, 0.55), Color(0.15, 0.15, 0.18), Color(0.85, 0.85, 0.85), Color(0.6, 0.3, 0.6),
]

class Ped:
	var edge_idx := 0
	var dir := 1
	var s := 0.0
	var speed := 1.4
	var side := 1            # +1 = right of travel, -1 = left
	var fwd := Vector2(0, -1)
	var nrm := Vector2(1, 0)
	var lat := 1.0
	var pos := Vector2.ZERO
	var phase := 0.0

var max_peds := 40
var graph: RoadGraph
var reference: Node3D
var peds: Array[Ped] = []

var _body: MultiMesh
var _head: MultiMesh
var _rng := RandomNumberGenerator.new()
var _hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)


func setup(g: RoadGraph, ref: Node3D) -> void:
	graph = g
	reference = ref
	_rng.randomize()
	_body = _make_multimesh(true)
	_head = _make_multimesh(false)
	for i in max_peds:
		_body.set_instance_transform(i, _hidden)
		_head.set_instance_transform(i, _hidden)


func ped_count() -> int:
	return peds.size()


func _make_multimesh(is_body: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = is_body
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	if is_body:
		var cap := CapsuleMesh.new()
		cap.radius = 0.25
		cap.height = 1.3
		mat.vertex_color_use_as_albedo = true
		cap.material = mat
		mm.mesh = cap
	else:
		var sph := SphereMesh.new()
		sph.radius = 0.17
		sph.height = 0.34
		mat.albedo_color = Color(0.9, 0.72, 0.58)
		sph.material = mat
		mm.mesh = sph
	mm.instance_count = max_peds
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mm


func _process(delta: float) -> void:
	if graph == null or reference == null:
		return
	var ref := Vector2(reference.global_position.x, reference.global_position.z)
	for p in peds:
		_step(p, delta)
	for i in range(peds.size() - 1, -1, -1):
		if peds[i].pos.distance_to(ref) > DESPAWN:
			peds.remove_at(i)
	for k in 3:
		if peds.size() < max_peds:
			_try_spawn(ref)
	var t := Time.get_ticks_msec() * 0.001
	for i in max_peds:
		if i >= peds.size():
			_body.set_instance_transform(i, _hidden)
			_head.set_instance_transform(i, _hidden)
			continue
		var p := peds[i]
		var bob := absf(sin(t * 6.0 + p.phase)) * 0.05
		var b := Basis(Vector3.UP, atan2(-p.fwd.x, -p.fwd.y))
		var y0 := ChunkBuilder.Y_SIDEWALK
		_body.set_instance_transform(i, Transform3D(b, Vector3(p.pos.x, y0 + 0.75 + bob, p.pos.y)))
		_body.set_instance_color(i, BODY_COLORS[(i * 5 + int(p.phase)) % BODY_COLORS.size()])
		_head.set_instance_transform(i, Transform3D(b, Vector3(p.pos.x, y0 + 1.55 + bob, p.pos.y)))


func _try_spawn(ref: Vector2) -> void:
	for attempt in 12:
		var ei := _rng.randi() % graph.edges.size()
		var e := graph.edges[ei]
		if not e.sidewalk or e.length < 12.0:
			continue
		var p := Ped.new()
		p.edge_idx = ei
		p.dir = 1 if _rng.randf() < 0.5 else -1
		p.s = _rng.randf_range(2.0, e.length - 2.0)
		p.side = 1 if _rng.randf() < 0.5 else -1
		p.speed = _rng.randf_range(1.0, 1.7)
		p.phase = _rng.randf() * 6.0
		var t := e.tangent_at(p.s) * p.dir
		p.fwd = t
		p.nrm = Vector2(-t.y, t.x)
		p.lat = p.side * (e.width * 0.5 + SIDEWALK_MID)
		p.pos = e.point_at(p.s) + p.nrm * p.lat
		var d := p.pos.distance_to(ref)
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		peds.append(p)
		return


func _step(p: Ped, delta: float) -> void:
	var e := graph.edges[p.edge_idx]
	p.s += p.dir * p.speed * delta
	if p.dir > 0 and p.s >= e.length:
		_turn(p, e, e.b, p.s - e.length)
	elif p.dir < 0 and p.s <= 0.0:
		_turn(p, e, e.a, -p.s)
	e = graph.edges[p.edge_idx]
	var t := e.tangent_at(p.s) * p.dir
	var k := 1.0 - exp(-6.0 * delta)
	p.fwd = _safe(p.fwd.lerp(t, k), t)
	p.nrm = _safe(p.nrm.lerp(Vector2(-t.y, t.x), k), Vector2(-t.y, t.x))
	p.lat = move_toward(p.lat, p.side * (e.width * 0.5 + SIDEWALK_MID), 2.5 * delta)
	p.pos = e.point_at(p.s) + p.nrm * p.lat


## At a junction: take the corner on our own side (right-handers turn right as
## far as possible, left-handers left). No exit -> turn around on the same
## physical sidewalk (our left becomes our right).
func _turn(p: Ped, e: RoadGraph.Edge, node_id: int, over: float) -> void:
	var opts := graph.walk_exits(node_id, p.edge_idx)
	if opts.is_empty():
		p.dir = -p.dir
		p.side = -p.side
		p.s = clampf(over if p.dir > 0 else e.length - over, 0.0, e.length)
		return
	var t_in := e.tangent_at(e.length if p.dir > 0 else 0.0) * p.dir
	var best := opts[0]
	var best_angle := -INF if p.side > 0 else INF
	for o in opts:
		var ne := graph.edges[o.x]
		var t_out := ne.tangent_at(0.0 if o.y > 0 else ne.length) * o.y
		var ang := atan2(t_in.x * t_out.y - t_in.y * t_out.x, t_in.dot(t_out))
		if (p.side > 0 and ang > best_angle) or (p.side < 0 and ang < best_angle):
			best_angle = ang
			best = o
	var ne2 := graph.edges[best.x]
	p.edge_idx = best.x
	p.dir = best.y
	p.s = clampf(over if p.dir > 0 else ne2.length - over, 0.0, ne2.length)


static func _safe(v: Vector2, fallback: Vector2) -> Vector2:
	return v.normalized() if v.length() > 0.01 else fallback
