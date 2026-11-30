class_name PedestrianManager
extends Node3D
## Pedestrians that stroll along sidewalks of the road graph. They keep to one
## side of the street and take the corner on that side at every junction (so they
## circle blocks); dead end -> turn around.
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
	var stray := false       # carjacked driver: no sidewalk to return to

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


## A driver dragged out of a carjacked car runs away from `from`.
func spawn_fleeing(pos: Vector2, from: Vector2) -> void:
	if peds.size() >= max_peds:
		peds.remove_at(0)
	var p := _new_ped()
	p.pos = pos
	p.stray = true
	_flee(p, from, 4.0)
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


func _flee(p: Ped, from: Vector2, seconds: float) -> void:
	var away := p.pos - from
	if away.length() < 0.1:
		away = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	p.state = FLEE
	p.vel = away.normalized() * _rng.randf_range(4.0, 5.5)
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
			var spd := p.vel.length() if p.state != WALK else p.speed
			var amp := clampf(spd / 5.0, 0.25, 0.95)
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
			p.pos += p.vel * delta
			p.yaw = lerp_angle(p.yaw, atan2(-p.vel.x, -p.vel.y), 10.0 * delta)
			p.stride += delta * p.vel.length() * 2.6
			if p.timer <= 0.0:
				p.state = RETURN
			return
		RETURN:
			if p.stray:
				p.pos += p.vel.normalized() * 1.5 * delta
				p.stride += delta * 4.0
				return
			var e := graph.edges[p.edge_idx]
			var home := e.point_at(p.s) + p.nrm * p.lat
			var to := home - p.pos
			if to.length() < 0.3:
				p.state = WALK
				return
			p.vel = to.normalized() * 1.6
			p.pos += p.vel * delta
			p.yaw = lerp_angle(p.yaw, atan2(-p.vel.x, -p.vel.y), 8.0 * delta)
			p.stride += delta * 4.5
			return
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
	p.yaw = atan2(-p.fwd.x, -p.fwd.y)
	p.stride += delta * (2.5 + p.speed * 1.8)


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
