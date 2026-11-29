class_name TrafficManager
extends Node3D
## Keeps ~max_npcs cars alive on the road graph around the active player:
## spawns them in a ring around the player, recycles those that are far away or stuck.

const SPAWN_MIN := 110.0
const SPAWN_MAX := 260.0
const DESPAWN := 340.0
const STUCK_LIMIT := 25.0

const POLICE_SHARE := 0.08

var max_npcs := 14
var graph: RoadGraph
var lights: TrafficLights
var reference: Node3D                 # whoever the world streams around
var player_car: Node3D
var player_foot: Node3D
var player_on_foot := true
var obstacles: Array[Node3D] = []     # parked player cars, police cars: NPCs keep distance to them
var allow_police := true              # patrol cars in normal traffic
var npcs: Array[NpcCar] = []

var _rng := RandomNumberGenerator.new()
var _spawn_timer := 0.0


func setup(g: RoadGraph, l: TrafficLights, ref: Node3D, car: Node3D, foot: Node3D) -> void:
	graph = g
	lights = l
	reference = ref
	player_car = car
	player_foot = foot
	_rng.randomize()


func npc_count() -> int:
	return npcs.size()


func _physics_process(delta: float) -> void:
	if graph == null or reference == null:
		return
	var ref := Vector2(reference.global_position.x, reference.global_position.z)

	var all := PackedVector2Array()
	for n in npcs:
		all.append(n.pos2())
	all.append(Vector2(player_car.global_position.x, player_car.global_position.z))
	var sirens := PackedVector2Array()
	for i in obstacles.size():
		var o: Variant = obstacles[i]
		if is_instance_valid(o) and o != player_car:
			var p3: Vector3 = (o as Node3D).global_position
			all.append(Vector2(p3.x, p3.z))
			if o is PoliceCar and (o as PoliceCar).chasing:
				sirens.append(Vector2(p3.x, p3.z))
	if player_on_foot:
		all.append(Vector2(player_foot.global_position.x, player_foot.global_position.z))
	for i in npcs.size():
		npcs[i].yield_to = sirens
		npcs[i].step(delta, graph, lights, all, i)

	for i in range(npcs.size() - 1, -1, -1):
		var n := npcs[i]
		if n.dead or n.stuck_time > STUCK_LIMIT or n.pos2().distance_to(ref) > DESPAWN:
			n.queue_free()
			npcs.remove_at(i)

	_spawn_timer -= delta
	if npcs.size() > max_npcs + 2:      # quality lowered: retire the farthest car
		var far: NpcCar = null
		var far_d := -1.0
		for n in npcs:
			var d := n.pos2().distance_to(ref)
			if d > far_d:
				far_d = d
				far = n
		if far != null:
			remove_npc(far)
	if npcs.size() < max_npcs and _spawn_timer <= 0.0:
		_spawn_timer = 0.4 if npcs.size() > 3 else 0.0
		_try_spawn(ref, all)


func _try_spawn(ref: Vector2, occupied: PackedVector2Array) -> void:
	var near := graph.edges_near(ref, SPAWN_MAX)
	if near.is_empty():
		return
	for attempt in 30:
		var ei := near[_rng.randi() % near.size()]
		var e := graph.edges[ei]
		if e.length < 25.0:
			continue
		var dir := 1 if e.oneway else (1 if _rng.randf() < 0.5 else -1)
		var dist := _rng.randf_range(8.0, e.length - 8.0)
		var end_node: RoadGraph.GNode = graph.nodes[e.b if dir > 0 else e.a]
		var rem := (e.length - dist) if dir > 0 else dist
		if rem < end_node.stop_off + 12.0:
			continue   # never appear right at (or past) a stop line
		var p := e.point_at(dist)
		var d := p.distance_to(ref)
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		var free := true
		for o in occupied:
			if o.distance_to(p) < 14.0:
				free = false
				break
		if not free:
			continue
		var npc := NpcCar.new(allow_police and _rng.randf() < POLICE_SHARE)
		npc.place(graph, ei, dir, dist)   # position first: a body added at the origin would shove the player's car
		add_child(npc)
		npcs.append(npc)
		return


## Takes a car out of traffic (it is being carjacked or replaced by a chasing police car).
func remove_npc(npc: NpcCar) -> void:
	npcs.erase(npc)
	npc.queue_free()


func nearest_npc(p: Vector3, radius: float) -> NpcCar:
	var best: NpcCar = null
	var best_d := radius
	for n in npcs:
		var d := n.global_position.distance_to(p)
		if d < best_d:
			best_d = d
			best = n
	return best
