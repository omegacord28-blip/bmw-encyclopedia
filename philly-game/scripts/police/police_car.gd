class_name PoliceCar
extends Car
## Chasing police cruiser: a physics car driven by AI. Far away it follows the
## PoliceManager's distance field on the road graph (shortest way to the target,
## one-way streets ignored); within RAM_RANGE it drives straight at the target
## to box it in. Reverses out when stuck. Light bar + siren while chasing.

const RAM_RANGE := 38.0
const OFF_ROAD_RANGE := 170.0
const TOP_SPEED := 26.0       # m/s
const CORNER_SPEED := 7.0

var manager: PoliceManager
var chasing := true
var idle_time := 0.0          # seconds since the chase ended
var stuck_for := 0.0          # seconds without moving 3 m

var _anchor := Vector2.ZERO

var _next_node := -1
var _wps := PackedVector2Array()
var _wp_i := 0
var _corner_speed := TOP_SPEED   # safe speed at _next_node for the turn we will take there
var _stuck := 0.0
var _reverse := 0.0
var _lamp_phase := 0.0
var _siren := AudioStreamPlayer3D.new()


func _init() -> void:
	super(CarModel.POLICE, Color(0.06, 0.07, 0.1))
	name = "PoliceCar"
	driven = true
	_lamp_phase = randf()


func _ready() -> void:
	_siren.stream = AudioGenerator.siren()
	_siren.unit_size = 14.0
	_siren.max_distance = 260.0
	_siren.volume_db = -4.0
	_siren.position.y = 1.2
	add_child(_siren)
	_siren.play(randf() * 2.9)


func pos2() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func _physics_process(delta: float) -> void:
	_drive(delta)
	super(delta)


func _drive(delta: float) -> void:
	_lamp_phase += delta * 2.6
	CarModel.flash_bar(light_bar, _lamp_phase, chasing and not wrecked and not burning)
	if not chasing or manager == null or wrecked or burning:
		if _siren.playing:
			_siren.stop()
		driven = false
		idle_time += delta
		return
	driven = true
	idle_time = 0.0
	if not _siren.playing:
		_siren.play(randf() * 2.9)

	var pos := pos2()
	if pos.distance_to(_anchor) > 3.0:
		_anchor = pos
		stuck_for = 0.0
	else:
		stuck_for += delta
	var tgt := manager.target_pos2()
	var tvel := manager.target_vel2()
	var dist := pos.distance_to(tgt)
	var aim: Vector2
	# off-road target (parking lot, park, yard): leave the streets and drive at it across open ground
	var off_road := (manager.target_edge < 0 or manager.target_road_dist > 15.0) and dist < OFF_ROAD_RANGE
	if (dist < RAM_RANGE or off_road) and _clear_line(tgt):
		aim = tgt + tvel * clampf(dist / 18.0, 0.0, 1.2)
		_next_node = -1
	else:
		aim = _route_aim(pos, tgt)

	var fwd := forward_speed()
	var steer := _steer_toward(aim)
	if _reverse > 0.0:
		_reverse -= delta
		throttle = 0.0
		brake_in = 1.0
		steer_in = -steer
		return
	steer_in = steer

	var want := lerpf(TOP_SPEED, CORNER_SPEED, clampf(absf(steer) * 1.5, 0.0, 1.0))
	if _next_node >= 0:
		var to_node := pos.distance_to((manager.graph.nodes[_next_node] as RoadGraph.GNode).pos)
		want = minf(want, sqrt(_corner_speed * _corner_speed + 2.0 * 5.0 * maxf(to_node - 6.0, 0.0)))
	if dist < RAM_RANGE:
		var tspeed := tvel.length()
		if manager.target_on_foot:
			want = clampf((dist - 5.0) * 0.8, 0.0, 12.0)
		else:
			# brake smoothly to a stop ~7 m away (or behind whatever already boxes the target in)
			var gap := dist - 7.0
			var block := _blocker_ahead(fwd)
			if block.x < INF and block.distance_to(tgt) < 12.0:
				gap = minf(gap, pos.distance_to(block) - CarModel.length(car_type) * 0.5 - 3.0)
			want = minf(tspeed + 4.0 if tspeed > 3.0 else TOP_SPEED, sqrt(2.0 * 4.0 * maxf(gap, 0.0)))
	elif _blocker_ahead(fwd).x < INF:
		steer_in = clampf(steer - 0.6, -1.0, 1.0)     # overtake on the left (oncoming lane)
	if want < 0.5:
		throttle = 0.0
		brake_in = 0.8 if fwd > 1.0 else 0.0
	elif fwd < want:
		throttle = 1.0
		brake_in = 0.0
	elif fwd > want + (0.5 if dist < RAM_RANGE else 3.0):
		throttle = 0.0
		brake_in = 1.0 if dist < RAM_RANGE else 0.7
	else:
		throttle = 0.25
		brake_in = 0.0

	if throttle > 0.5 and fwd < 1.0:
		_stuck += delta
	else:
		_stuck = maxf(_stuck - delta, 0.0)
	if _stuck > 1.6:
		_stuck = 0.0
		_reverse = 1.4
		_next_node = -1


## No building between us and `p` (cars do not count).
func _clear_line(p: Vector2) -> bool:
	var from := global_position + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, Vector3(p.x, from.y, p.y), CarModel.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Where a car right in front of us is (xz), or Vector2(INF, INF) if the way is clear.
func _blocker_ahead(fwd: float) -> Vector2:
	var from := global_position + Vector3.UP * 0.8
	var ahead := -global_transform.basis.z * clampf(6.0 + fwd * 0.8, 6.0, 20.0)
	var q := PhysicsRayQueryParameters3D.create(from, from + ahead, 0xFFFFFFFF, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit["collider"] is NpcCar or hit["collider"] is Car):
		return Vector2(INF, INF)
	var p: Vector3 = hit["position"]
	return Vector2(p.x, p.z)


## -1 (hard left) .. +1 (hard right) towards `aim`.
func _steer_toward(aim: Vector2) -> float:
	var to := Vector3(aim.x - global_position.x, 0.0, aim.y - global_position.z)
	var local := global_transform.basis.transposed() * to
	return clampf(atan2(local.x, -local.z) / 0.45, -1.0, 1.0)


## Next point to drive at while following the road graph towards the target.
func _route_aim(pos: Vector2, tgt: Vector2) -> Vector2:
	var g := manager.graph
	if _next_node == -2:
		# on the target's street: follow it up to the target, replan if the target gets away
		if pos.distance_to(tgt) > 90.0:
			_next_node = -1
		else:
			while _wp_i < _wps.size() and pos.distance_to(_wps[_wp_i]) < 8.0:
				_wp_i += 1
			return _wps[_wp_i] if _wp_i < _wps.size() else tgt
	if _next_node < 0 or not g.nodes.has(_next_node):
		_next_node = _node_ahead(pos)
		_wps = PackedVector2Array([(g.nodes[_next_node] as RoadGraph.GNode).pos])
		_wp_i = 0
	while _wp_i < _wps.size() - 1 and pos.distance_to(_wps[_wp_i]) < 8.0:
		_wp_i += 1
	var node: RoadGraph.GNode = g.nodes[_next_node]
	if pos.distance_to(node.pos) < 10.0:
		_choose_next_edge(node, tgt)
	return _wps[_wp_i]


## Nearest junction, strongly preferring ones in front of the car (no U-turn into a wall).
func _node_ahead(pos: Vector2) -> int:
	var g := manager.graph
	var f3 := -global_transform.basis.z
	var fwd2 := Vector2(f3.x, f3.z).normalized()
	var best := -1
	var best_score := INF
	for id: int in g.nodes:
		var gn: RoadGraph.GNode = g.nodes[id]
		var to: Vector2 = gn.pos - pos
		var d := to.length()
		if d > 400.0 or absf(gn.y - global_position.y) > 4.5:      # (not a junction on the level above / below)
			continue
		var score := d + (80.0 if to.dot(fwd2) < 0.0 else 0.0)
		if score < best_score:
			best_score = score
			best = id
	return best if best >= 0 else g.nearest_node(pos)


## Cheapest way on from `node` (edge index and far node), not going back along `from_edge`.
func _best_exit(node: RoadGraph.GNode, tgt: Vector2, from_edge: int) -> Vector2i:
	var g := manager.graph
	var best := Vector2i(-1, -1)
	var best_cost := INF
	for ei in node.edges:
		if ei == from_edge and node.edges.size() > 1:
			continue
		var e := g.edges[ei]
		var other := e.b if e.a == node.id else e.a
		if other == node.id:
			continue
		var rest: float = manager.field.get(other, (g.nodes[other] as RoadGraph.GNode).pos.distance_to(tgt) * 1.4 + 2000.0)
		if e.length + rest < best_cost:
			best_cost = e.length + rest
			best = Vector2i(ei, other)
	return best


## Direction of edge `ei` leaving node `from_id` (first segment).
func _leave_dir(ei: int, from_id: int) -> Vector2:
	var e := manager.graph.edges[ei]
	var n := e.pts.size()
	return (e.pts[1] - e.pts[0]).normalized() if e.a == from_id else (e.pts[n - 2] - e.pts[n - 1]).normalized()


func _choose_next_edge(node: RoadGraph.GNode, tgt: Vector2) -> void:
	var g := manager.graph
	if node.edges.has(manager.target_edge):
		var te := g.edges[manager.target_edge]
		var tp := te.pts.duplicate()
		if te.a != node.id:
			tp.reverse()
		_wps = PackedVector2Array()
		for i in range(1, tp.size()):
			var q := Geometry2D.get_closest_point_to_segment(tgt, tp[i - 1], tp[i])
			if q.distance_to(tp[i]) > 0.5:
				_wps.append(q)
				break
			_wps.append(tp[i])
		_wp_i = 0
		_next_node = -2
		return
	var field := manager.field
	var best_ei := -1
	var best_other := -1
	var best_cost := INF
	for ei in node.edges:
		var e := g.edges[ei]
		var other := e.b if e.a == node.id else e.a
		if other == node.id:
			continue
		var rest: float = field.get(other, (g.nodes[other] as RoadGraph.GNode).pos.distance_to(tgt) * 1.4 + 2000.0)
		var cost := e.length + rest
		if cost < best_cost:
			best_cost = cost
			best_ei = ei
			best_other = other
	if best_ei < 0:
		_wps = PackedVector2Array([tgt])
		_wp_i = 0
		return
	var e := g.edges[best_ei]
	var pts := e.pts.duplicate()
	if e.a != node.id:
		pts.reverse()
	var lane := 0.0 if e.oneway else e.width * 0.25
	_wps = PackedVector2Array()
	for i in range(1, pts.size()):
		var t := (pts[i] - pts[i - 1]).normalized()
		_wps.append(pts[i] + Vector2(-t.y, t.x) * lane)
	_wp_i = 0
	_next_node = best_other
	# how sharp is the turn after this edge? -> how fast we may arrive there
	_corner_speed = 12.0
	var nxt: RoadGraph.GNode = g.nodes[best_other]
	if not nxt.edges.has(manager.target_edge):
		var after := _best_exit(nxt, tgt, best_ei)
		if after.x >= 0:
			var d_in := -_leave_dir(best_ei, best_other)
			var d_out := _leave_dir(after.x, best_other)
			var ang := acos(clampf(d_in.dot(d_out), -1.0, 1.0))
			_corner_speed = lerpf(TOP_SPEED, 6.0, clampf(ang / (PI * 0.5), 0.0, 1.0))
