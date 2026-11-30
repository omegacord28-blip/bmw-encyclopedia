class_name PedestrianManager
extends Node3D
## Pedestrians that stroll along sidewalks of the road graph. They keep to one
## side of the street and take the corner on that side at every junction (so they
## circle blocks); dead end -> turn around. They never cut across the asphalt: at a corner they switch
## streets where the two pavement lines meet (`_plan`), a turn-around keeps the same pavement, and
## a scared pedestrian runs along the pavement, not over the road. The only asphalt they walk
## on is the mouth of a side street they cross straight on (a bit faster).
## They jump away from speeding cars, flee from carjackings and fall when hit.
## Drawn with 4 MultiMeshes (torso, head, arms, legs) with swinging limbs.

signal hit(pos: Vector2, by_player: bool)

enum { WALK, FLEE, RETURN, DOWN }

const SPAWN_MIN := 20.0
const SPAWN_MAX := 140.0
const DESPAWN := 190.0
const SIDEWALK_MID := 1.0     # lateral offset from the kerb line (sidewalk is 2 m wide)
const SHIRTS := [
	Color(0.8, 0.2, 0.2), Color(0.2, 0.4, 0.8), Color(0.2, 0.6, 0.3), Color(0.9, 0.75, 0.2),
	Color(0.5, 0.5, 0.55), Color(0.15, 0.15, 0.18), Color(0.88, 0.88, 0.88), Color(0.6, 0.3, 0.6),
	Color(0.95, 0.5, 0.15), Color(0.3, 0.75, 0.8), Color(0.45, 0.3, 0.2),
]
const PANTS := [
	Color(0.18, 0.24, 0.38), Color(0.1, 0.1, 0.12), Color(0.62, 0.55, 0.4), Color(0.4, 0.4, 0.42),
	Color(0.3, 0.22, 0.15),
]
const HAIRS := [
	Color(0.08, 0.06, 0.05), Color(0.2, 0.12, 0.07), Color(0.36, 0.22, 0.1), Color(0.78, 0.62, 0.3),
	Color(0.55, 0.22, 0.1), Color(0.6, 0.6, 0.6), Color(0.1, 0.08, 0.08),
]
const SKINS := [
	Color(0.96, 0.8, 0.67), Color(0.87, 0.68, 0.52), Color(0.72, 0.52, 0.36),
	Color(0.55, 0.38, 0.25), Color(0.4, 0.27, 0.18),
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
	var state := WALK
	var vel := Vector2.ZERO
	var timer := 0.0
	var yaw := 0.0
	var stride := 0.0
	var shirt := Color.WHITE
	var pants := Color.BLACK
	var skin := Color.WHITE
	var hair := Color.BLACK
	var stray := false       # carjacked driver: still on the road, running for the nearest pavement
	var cur := 1.4           # speed this frame (limb swing)
	var planned := false
	var next := Vector2i(-1, 1)     # (edge, direction) after the next junction
	var next_side := 1
	var next_s := 0.0
	var corner := 0.0               # remaining distance on this edge at which the switch happens (< 0 = past the node)
	var cross_half := 0.0           # half width of the streets crossed straight on at the next junction
	var kink := Vector2.ZERO        # small leftover offset after a switch, fades out
	var target := Vector2.ZERO      # stray: the pavement point to run to

var max_peds := 50           # size of the draw buffers
var limit := 50              # how many may be alive (quality setting)
var graph: RoadGraph
var reference: Node3D
var peds: Array[Ped] = []
## Cars that can run pedestrians over: [{node: Node3D, by_player: bool}], set every frame by Main.
var danger: Array[Dictionary] = []

var _near := PackedInt32Array()     # edges around the player, refreshed once a second
var _near_timer := 0.0
var _torso: MultiMesh
var _head: MultiMesh
var _hair: MultiMesh
var _arms: MultiMesh
var _hands: MultiMesh
var _legs: MultiMesh
var _rng := RandomNumberGenerator.new()
var _hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)


func setup(g: RoadGraph, ref: Node3D) -> void:
	graph = g
	reference = ref
	_rng.randomize()
	_torso = _make_multimesh(PersonShape.torso(), max_peds)
	_head = _make_multimesh(PersonShape.head(), max_peds)
	_hair = _make_multimesh(PersonShape.hair(), max_peds)
	_arms = _make_multimesh(PersonShape.arm(), max_peds * 2)
	_hands = _make_multimesh(PersonShape.hand(), max_peds * 2)
	_legs = _make_multimesh(PersonShape.leg(), max_peds * 2)


func ped_count() -> int:
	return peds.size()


## A driver dragged out of a carjacked car runs for the nearest pavement (and then walks on like anyone else).
func spawn_fleeing(pos: Vector2, from: Vector2) -> void:
	if peds.size() >= max_peds:
		peds.remove_at(0)
	var p := _new_ped()
	p.pos = pos
	p.stray = true
	var best := INF
	for ei in graph.edges_near(pos, 45.0):
		var e := graph.edges[ei]
		if not e.sidewalk or e.length < 4.0:
			continue
		for i in e.pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(pos, e.pts[i], e.pts[i + 1])
			var d := q.distance_to(pos)
			if d < best:
				best = d
				p.edge_idx = ei
				var seg := e.cum[i + 1] - e.cum[i]
				var tt := 0.0 if seg < 0.001 else e.pts[i].distance_to(q) / (e.pts[i + 1] - e.pts[i]).length()
				p.s = e.cum[i] + tt * seg
	if best == INF:                                 # no pavement around: just run away
		p.stray = true
		p.state = RETURN
		p.target = pos + (pos - from).normalized() * 25.0
		peds.append(p)
		return
	var e2 := graph.edges[p.edge_idx]
	p.dir = 1 if _rng.randf() < 0.5 else -1
	var t := e2.tangent_at(p.s) * p.dir
	var rn := Vector2(-t.y, t.x)
	var centre := e2.point_at(p.s)
	p.side = 1 if (pos - centre).dot(rn) >= 0.0 else -1
	p.target = centre + rn * (p.side * (e2.width * 0.5 + SIDEWALK_MID))
	p.state = RETURN
	peds.append(p)


## Explosion: everyone within `radius` falls, everyone a bit farther runs.
func knock_area(at: Vector2, radius: float) -> void:
	for p in peds:
		if p.state == DOWN:
			continue
		var away := p.pos - at
		if away.length() < radius:
			p.state = DOWN
			p.timer = 14.0
			p.vel = away.normalized() * 6.0
			p.yaw = atan2(away.x, away.y)
		elif away.length() < radius * 3.0:
			_flee(p, at, 4.0)


## Everyone within `radius` of `at` runs away from it.
func scare(at: Vector2, radius: float) -> void:
	for p in peds:
		if p.state != DOWN and p.pos.distance_to(at) < radius:
			_flee(p, at, 3.0)


## Run away from `from` along the pavement (the way the street lets us): the walk direction turns to face away.
func _flee(p: Ped, from: Vector2, seconds: float) -> void:
	if p.stray:
		return
	var e := graph.edges[p.edge_idx]
	var away := p.pos - from
	var t := e.tangent_at(p.s)
	var want := 1 if away.dot(t) >= 0.0 else -1
	if away.length() < 0.1:
		want = 1 if _rng.randf() < 0.5 else -1
	if want != p.dir:                               # turn round on the same pavement: the same physical offset
		p.dir = want
		p.side = -p.side
		p.planned = false
	p.state = FLEE
	p.timer = seconds


## One body part of every pedestrian: a shared mesh (vertex colours x the instance colour).
func _make_multimesh(shape: ArrayMesh, count: int) -> MultiMesh:
	var mesh := shape.duplicate() as ArrayMesh
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mesh.surface_set_material(0, mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, _hidden)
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
	_check_cars()
	for i in range(peds.size() - 1, -1, -1):
		var p := peds[i]
		var gone := p.pos.distance_to(ref) > DESPAWN
		gone = gone or (p.state == DOWN and p.timer <= 0.0)
		gone = gone or (p.stray and p.state != FLEE and p.pos.distance_to(ref) > 35.0)
		if gone:
			peds.remove_at(i)
	_near_timer -= delta
	if _near_timer <= 0.0:
		_near_timer = 1.0
		_near = graph.edges_near(ref, SPAWN_MAX)
	while peds.size() > limit:
		peds.pop_back()
	for k in 3:
		if peds.size() < limit:
			_try_spawn(ref)
	_draw_peds()


func _draw_peds() -> void:
	for i in max_peds:
		if i >= peds.size():
			_torso.set_instance_transform(i, _hidden)
			_head.set_instance_transform(i, _hidden)
			_hair.set_instance_transform(i, _hidden)
			for k in 2:
				_arms.set_instance_transform(i * 2 + k, _hidden)
				_hands.set_instance_transform(i * 2 + k, _hidden)
				_legs.set_instance_transform(i * 2 + k, _hidden)
			continue
		var p := peds[i]
		var y0 := Terrain.height(p.pos.x, p.pos.y) + ChunkBuilder.Y_SIDEWALK      # stands on the pavement
		var root: Transform3D
		var sw := 0.0
		if p.state == DOWN:
			root = Transform3D(Basis(Vector3.UP, p.yaw) * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(p.pos.x, y0 + 0.13, p.pos.y))
		else:
			var amp := clampf(p.cur / 5.0, 0.25, 0.95)
			sw = sin(p.stride) * amp
			var bob := absf(cos(p.stride)) * 0.04 * amp
			root = Transform3D(Basis(Vector3.UP, p.yaw), Vector3(p.pos.x, y0 + bob, p.pos.y))
		_torso.set_instance_transform(i, root * Transform3D(Basis(), Vector3(0, 1.16, 0)))
		_torso.set_instance_color(i, p.shirt)
		var head_t := root * Transform3D(Basis(Vector3.UP, sin(p.stride * 0.5) * 0.12 * float(p.state == WALK)), Vector3(0, 1.6, 0))
		_head.set_instance_transform(i, head_t)
		_head.set_instance_color(i, p.skin)
		_hair.set_instance_transform(i, head_t)
		_hair.set_instance_color(i, p.hair)
		for k in 2:
			var sx := -1.0 if k == 0 else 1.0
			var a := sw if k == 0 else -sw
			var arm_t := root * Transform3D(Basis(Vector3.RIGHT, a), Vector3(sx * 0.28, 1.42, 0))
			_arms.set_instance_transform(i * 2 + k, arm_t)
			_arms.set_instance_color(i * 2 + k, p.shirt)
			_hands.set_instance_transform(i * 2 + k, arm_t)
			_hands.set_instance_color(i * 2 + k, p.skin)
			_legs.set_instance_transform(i * 2 + k, root * Transform3D(Basis(Vector3.RIGHT, -a), Vector3(sx * 0.11, 0.87, 0)))
			_legs.set_instance_color(i * 2 + k, p.pants)


func _new_ped() -> Ped:
	var p := Ped.new()
	p.speed = _rng.randf_range(1.0, 1.7)
	p.phase = _rng.randf() * 6.0
	p.stride = p.phase
	p.shirt = SHIRTS[_rng.randi() % SHIRTS.size()]
	p.pants = PANTS[_rng.randi() % PANTS.size()]
	p.skin = SKINS[_rng.randi() % SKINS.size()]
	p.hair = HAIRS[_rng.randi() % HAIRS.size()]
	return p


func _try_spawn(ref: Vector2) -> void:
	if _near.is_empty():
		return
	for attempt in 12:
		var ei := _near[_rng.randi() % _near.size()]
		var e := graph.edges[ei]
		if not e.sidewalk or e.length < 12.0:
			continue
		var p := _new_ped()
		p.edge_idx = ei
		p.dir = 1 if _rng.randf() < 0.5 else -1
		p.s = _rng.randf_range(2.0, e.length - 2.0)
		p.side = 1 if _rng.randf() < 0.5 else -1
		var t := e.tangent_at(p.s) * p.dir
		p.fwd = t
		p.nrm = Vector2(-t.y, t.x)
		p.lat = p.side * (e.width * 0.5 + SIDEWALK_MID)
		p.pos = e.point_at(p.s) + p.nrm * p.lat
		p.yaw = atan2(-t.x, -t.y)
		var d := p.pos.distance_to(ref)
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		peds.append(p)
		return


## Knock down pedestrians inside a fast car's footprint; scare the ones in its path.
func _check_cars() -> void:
	for entry in danger:
		var node: Variant = entry["node"]
		if not is_instance_valid(node) or not (node is RigidBody3D):
			continue
		var car: RigidBody3D = node
		var v := car.linear_velocity
		var spd := v.length()
		if spd < 3.0:
			continue
		var by_player: bool = entry["by_player"]
		var inv := car.global_transform.affine_inverse()
		var hw := 1.3
		var hl := 2.9
		for p in peds:
			if p.state == DOWN:
				continue
			var local := inv * Vector3(p.pos.x, car.global_position.y, p.pos.y)
			if absf(local.x) < hw and absf(local.z) < hl:
				p.state = DOWN
				p.timer = 14.0
				p.vel = Vector2(v.x, v.z) * 0.6
				p.yaw = atan2(v.x, v.z)
				hit.emit(p.pos, by_player)
			elif by_player and spd > 6.0 and p.state == WALK and absf(local.x) < 4.0 and local.z < 0.0 and local.z > -12.0:
				_flee(p, Vector2(car.global_position.x, car.global_position.z), 2.0)


func _step(p: Ped, delta: float) -> void:
	match p.state:
		DOWN:
			p.timer -= delta
			p.pos += p.vel * delta
			p.vel *= exp(-3.0 * delta)
			return
		FLEE:
			p.timer -= delta
			if p.timer <= 0.0:
				p.state = WALK
			_walk(p, delta, 3.2)
			return
		RETURN:                                     # a carjacked driver running for the pavement
			var to := p.target - p.pos
			if to.length() < 0.4:
				p.state = WALK
				p.stray = false
				p.planned = false
				p.kink = Vector2.ZERO
				return
			var v := to.normalized() * 4.5
			p.pos += v * delta
			p.cur = 4.5
			p.yaw = lerp_angle(p.yaw, atan2(-v.x, -v.y), 10.0 * delta)
			p.stride += delta * 11.0
			return
	_walk(p, delta, 1.0)


func _remaining(p: Ped, e: RoadGraph.Edge) -> float:
	return e.length - p.s if p.dir > 0 else p.s


## Where the pedestrian stands for its s on edge `e`: on the pavement line, one half-width plus 1 m from the centre
## line, on its own side. Beyond the ends of the edge the line simply goes on straight.
func _nominal(p: Ped, e: RoadGraph.Edge) -> Vector2:
	var sc := clampf(p.s, 0.0, e.length)
	var tg := e.tangent_at(sc)
	var t := tg * p.dir
	return e.point_at(sc) + tg * (p.s - sc) + Vector2(-t.y, t.x) * (p.side * (e.width * 0.5 + SIDEWALK_MID))


func _walk(p: Ped, delta: float, mult: float) -> void:
	var e := graph.edges[p.edge_idx]
	if not p.planned:
		_plan(p, e)
	var spd := p.speed * mult
	if p.cross_half > 0.0 and absf(_remaining(p, e)) < p.cross_half:
		spd *= 1.5                                  # hurry over the mouth of a side street
	p.cur = spd
	p.s += p.dir * spd * delta
	if _remaining(p, e) <= p.corner:
		_switch(p, p.corner - _remaining(p, e))
		e = graph.edges[p.edge_idx]
	var nominal := _nominal(p, e)
	p.kink *= exp(-6.0 * delta)
	p.pos = nominal + p.kink
	var tg := e.tangent_at(clampf(p.s, 0.0, e.length))
	var t := tg * p.dir
	var k := 1.0 - exp(-8.0 * delta)
	p.fwd = _safe(p.fwd.lerp(t, k), t)
	p.nrm = Vector2(-t.y, t.x)
	p.lat = p.side * (e.width * 0.5 + SIDEWALK_MID)
	p.yaw = atan2(-p.fwd.x, -p.fwd.y)
	p.stride += delta * (2.5 + spd * 1.8)


## Chooses what comes after the node at the end of this edge, and where the two pavement lines meet there (the
## corner): the pedestrian changes street at that point, so it follows the pavements round the corner and never cuts
## across the asphalt. Right-handers take the rightmost exit, left-handers the leftmost; at a dead end the way back.
func _plan(p: Ped, e: RoadGraph.Edge) -> void:
	p.planned = true
	var node := e.b if p.dir > 0 else e.a
	var end_s := e.length if p.dir > 0 else 0.0
	var opts := graph.walk_exits(node, p.edge_idx)
	p.cross_half = 0.0
	if opts.is_empty():                              # dead end: back along the same pavement
		p.next = Vector2i(p.edge_idx, -p.dir)
		p.next_side = -p.side
		p.next_s = end_s
		p.corner = 0.0
		return
	var t_in := e.tangent_at(end_s) * p.dir
	var best := opts[0]
	var best_angle := -INF if p.side > 0 else INF
	for o in opts:
		var ne := graph.edges[o.x]
		var t_out := ne.tangent_at(0.0 if o.y > 0 else ne.length) * o.y
		var ang := atan2(t_in.x * t_out.y - t_in.y * t_out.x, t_in.dot(t_out))
		if (p.side > 0 and ang > best_angle) or (p.side < 0 and ang < best_angle):
			best_angle = ang
			best = o
	var nb := graph.edges[best.x]
	var tb := nb.tangent_at(0.0 if best.y > 0 else nb.length) * best.y
	var off_a := Vector2(-t_in.y, t_in.x) * (p.side * (e.width * 0.5 + SIDEWALK_MID))
	var off_b := Vector2(-tb.y, tb.x) * (p.side * (nb.width * 0.5 + SIDEWALK_MID))
	var cr := t_in.x * tb.y - t_in.y * tb.x
	var u := 0.0
	var v := 0.0
	if absf(cr) > 0.3:                               # where the two pavement lines cross
		var d := off_b - off_a
		u = clampf((d.x * tb.y - d.y * tb.x) / cr, -14.0, 14.0)
		v = clampf((d.x * t_in.y - d.y * t_in.x) / cr, -14.0, 14.0)
	p.next = best
	p.next_side = p.side
	p.corner = -u
	p.next_s = v if best.y > 0 else nb.length - v
	# streets crossed straight on at this node: hurry across them
	var g := graph.nodes[node] as RoadGraph.GNode
	for ei in g.edges:
		if ei != p.edge_idx and ei != best.x:
			p.cross_half = maxf(p.cross_half, graph.edges[ei].width * 0.5 + 1.0)


## Changes to the planned edge; `over` = how far past the switch point this step went (it is walked on the new edge).
func _switch(p: Ped, over: float) -> void:
	var before := p.pos
	var reversing := p.next.x == p.edge_idx
	p.edge_idx = p.next.x
	p.dir = p.next.y
	p.side = p.next_side
	if not reversing:                                 # (turning round at a dead end keeps s: the same spot on the same pavement)
		p.s = p.next_s + p.dir * over
	p.planned = false
	var e := graph.edges[p.edge_idx]
	p.kink = before - _nominal(p, e)
	if p.kink.length() > 9.0:                         # (a junction made of odd geometry: do not drag the ped over it)
		p.kink = Vector2.ZERO


static func _safe(v: Vector2, fallback: Vector2) -> Vector2:
	return v.normalized() if v.length() > 0.01 else fallback
