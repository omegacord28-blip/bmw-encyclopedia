class_name NpcCar
extends AnimatableBody3D
## AI car that follows RoadGraph edges (right-hand traffic). It is kinematic
## (cheap) but solid: the player's car and the pedestrian collide with it.
## Stops for red/yellow lights, stop signs and anything in front of it.

const ACCEL := 3.0
const BRAKE := 4.5
const Y := 0.22

## Traffic slows down in rain and fog (set by Weather).
static var weather_speed := 1.0

var edge_idx := 0
var dir := 1
var s := 0.0
var speed := 0.0
var _tail_mat: StandardMaterial3D
var _brake_lit := false
var dead := false
var stuck_time := 0.0
var car_type := CarModel.SEDAN
var color := Color.WHITE
var light_bar: Node3D
var yield_to := PackedVector2Array()   # chasing police cars: pull over to the right and slow down

var _edge: RoadGraph.Edge
var _fwd := Vector2(0, -1)
var _nrm := Vector2(1, 0)
var _lat := 0.0
var _cleared_node := -1
var _stop_wait := 0.0
var _rng := RandomNumberGenerator.new()


func _init(police := false) -> void:
	name = "NpcCar"
	_rng.randomize()
	collision_layer = CarModel.LAYER_VEHICLES
	collision_mask = CarModel.LAYER_WORLD | CarModel.LAYER_VEHICLES | CarModel.LAYER_PLAYER
	car_type = CarModel.POLICE if police else CarModel.random_type(_rng)
	color = CarModel.random_color(_rng, car_type)
	CarModel.add_collision(self, car_type)
	light_bar = CarModel.add_body(self, color, car_type)
	_tail_mat = get_meta("tail_mat") as StandardMaterial3D
	CarModel.add_static_wheels(self, car_type)


func is_police() -> bool:
	return car_type == CarModel.POLICE


func forward2() -> Vector2:
	return _fwd


func place(graph: RoadGraph, edge: int, direction: int, dist: float) -> void:
	_set_edge(graph, edge, direction)
	s = dist
	speed = _edge.speed * 0.6
	var t := _edge.tangent_at(s) * dir
	_fwd = t
	_nrm = Vector2(-t.y, t.x)
	_lat = _edge.lane_offset()
	_apply()


func pos2() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func _set_edge(graph: RoadGraph, edge: int, direction: int) -> void:
	edge_idx = edge
	_edge = graph.edges[edge]
	dir = direction


## `others`: xz positions of everything this car must not drive into; `skip` is own index in it.
func step(delta: float, graph: RoadGraph, lights: TrafficLights, others: PackedVector2Array, skip: int) -> void:
	var rem := (_edge.length - s) if dir > 0 else s
	var end_id := _edge.b if dir > 0 else _edge.a
	var node: RoadGraph.GNode = graph.nodes[end_id]
	var to_line := rem - node.stop_off
	var target := _edge.speed * weather_speed

	# traffic light: stop for red; for yellow only if we can stop comfortably
	if node.sig >= 0 and to_line > -1.0:
		var st := lights.state_for(edge_idx, dir)
		var stop_dist := speed * speed / (2.0 * 6.0) + 1.0
		if st == TrafficLights.RED or (st == TrafficLights.YELLOW and to_line > stop_dist):
			target = minf(target, sqrt(2.0 * BRAKE * maxf(to_line, 0.0)))
	elif node.stop and _cleared_node != end_id and to_line > -1.0:
		target = minf(target, sqrt(2.0 * BRAKE * maxf(to_line, 0.0)))
		if speed < 0.3 and to_line < 2.0:
			_stop_wait += delta
			if _stop_wait > 1.5:
				_cleared_node = end_id
				_stop_wait = 0.0
	# keep distance to whatever is ahead
	var me := pos2()
	var right := Vector2(-_fwd.y, _fwd.x)
	for i in others.size():
		if i == skip:
			continue
		var d := others[i] - me
		var fd := d.dot(_fwd)
		if fd > 0.5 and fd < 35.0 and absf(d.dot(right)) < 2.2:
			target = minf(target, sqrt(2.0 * BRAKE * maxf(fd - CarModel.length(car_type) - 1.0, 0.0)))

	var pull_over := 0.0
	for sp in yield_to:
		var d := sp - me
		if d.length() < 35.0 and d.dot(_fwd) < 4.0:
			pull_over = 2.2
			target = minf(target, 2.5)
	speed = move_toward(speed, target, (ACCEL if target > speed else BRAKE * 1.6) * delta)
	var braking := target < speed - 0.15
	if braking != _brake_lit and _tail_mat != null:
		_brake_lit = braking
		_tail_mat.emission_energy_multiplier = CarShape.TAIL_BRAKE if braking else CarShape.TAIL_DIM
	stuck_time = stuck_time + delta if speed < 0.2 else 0.0

	s += dir * speed * delta
	if dir > 0 and s >= _edge.length:
		_enter_node(graph, end_id, s - _edge.length)
	elif dir < 0 and s <= 0.0:
		_enter_node(graph, end_id, -s)

	var t := _edge.tangent_at(s) * dir
	var k := 1.0 - exp(-8.0 * delta)
	_fwd = _safe_norm(_fwd.lerp(t, k), t)
	var nt := Vector2(-t.y, t.x)
	_nrm = _safe_norm(_nrm.lerp(nt, k), nt)
	_lat = move_toward(_lat, _edge.lane_offset() + pull_over, 3.0 * delta)
	_apply()


func _enter_node(graph: RoadGraph, node_id: int, over: float) -> void:
	var options := graph.exits(node_id, edge_idx)
	if options.is_empty():
		dead = true
		return
	var pick := options[_rng.randi() % options.size()]
	_set_edge(graph, pick.x, pick.y)
	s = clampf(over if dir > 0 else _edge.length - over, 0.0, _edge.length)


func _apply() -> void:
	var c := _edge.point_at(s) + _nrm * _lat
	var yaw := atan2(-_fwd.x, -_fwd.y)
	# height of the road under the car (deck / floor profile on structures, else the ground), and the
	# pitch of the road ahead so the car climbs hills nose up
	var ahead := _edge.y_at(s + dir * 1.7)
	var behind := _edge.y_at(s - dir * 1.7)
	var gy := _edge.y_at(s) if not _edge.z.is_empty() else Terrain.height(c.x, c.y)
	var pitch := atan2(ahead - behind, 3.4)
	var t := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), Vector3(c.x, gy + Y, c.y))
	if is_inside_tree():
		global_transform = t
	else:
		transform = t   # parent (TrafficManager) sits at the origin


static func _safe_norm(v: Vector2, fallback: Vector2) -> Vector2:
	return v.normalized() if v.length() > 0.01 else fallback
