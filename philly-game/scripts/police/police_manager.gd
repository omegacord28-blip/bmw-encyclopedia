class_name PoliceManager
extends Node3D
## Wanted level (0-5 stars) and the police response.
## Crimes raise the level; more stars = more cruisers. Patrol cars already in
## traffic join the chase, the rest are dispatched 90-190 m away on the road graph.
## Escape: get out of the search area around where you were last seen (120 + 40 m
## per star) and stay out of sight for 8 + 4*stars seconds -> stars cleared.
## Busted: a stopped cruiser next to you while you are on foot or nearly stopped.

signal stars_changed(stars: int)
signal busted
signal evaded
signal cop_exploded(pos: Vector3)

const MAX_STARS := 5
const COPS_FOR := [0, 2, 3, 4, 5, 6]
const SIGHT := 110.0
const SPAWN_MIN := 90.0
const SPAWN_MAX := 190.0
const DESPAWN := 380.0
const BUST_TIME := 2.5
const FIELD_CUTOFF := 1600.0
const HELI_STARS := 4                     # a helicopter joins at this wanted level
const MAX_ROADBLOCKS := [0, 0, 0, 1, 2, 2]     # per wanted level; only against a driver

var graph: RoadGraph
var traffic: TrafficManager
var loader: ChunkLoader            # cruisers only appear where the ground is loaded
var target: Node3D
var target_on_foot := true
var stars := 0
var cops: Array[PoliceCar] = []
var field := {}            # node id -> metres to the target's nearest node
var target_edge := -1      # road the target is on
var target_road_dist := 999.0   # how far the target stands from that road (m)
var unseen := 0.0
var last_seen := Vector2.ZERO    # centre of the search area
var since_seen := 0.0            # seconds since a cruiser last had you in sight
var bust_time := 0.0

var heli: PoliceHeli
var roadblocks: Array[Roadblock] = []

var _rb_timer := 0.0
var _field_timer := 0.0
var _spawn_timer := 0.0
var _dispatch_fail := 0          # consecutive dispatches that found no spot with a short road to the target
var _crime_cd := {}
var _rng := RandomNumberGenerator.new()


func setup(g: RoadGraph, t: TrafficManager) -> void:
	graph = g
	traffic = t
	_rng.randomize()


func target_pos2() -> Vector2:
	return Vector2(target.global_position.x, target.global_position.z)


func target_vel2() -> Vector2:
	var v := Vector3.ZERO
	if target is RigidBody3D:
		v = (target as RigidBody3D).linear_velocity
	elif target is CharacterBody3D:
		v = (target as CharacterBody3D).velocity
	return Vector2(v.x, v.z)


func evasion_needed() -> float:
	return 8.0 + 4.0 * stars


func search_radius() -> float:
	return 120.0 + 40.0 * stars


## Out of sight and outside the search area: the stars are about to go.
func escaping() -> bool:
	return stars > 0 and unseen > 1.5 and target != null and target_pos2().distance_to(last_seen) > search_radius()


## kind: "carjack", "ped", "ram_police", ... Same kind counts once per 3 s.
## Hitting pedestrians only escalates past 2 stars when police are nearby.
func report_crime(kind: String, at: Vector2, severity := 1) -> void:
	if _crime_cd.get(kind, 0.0) > 0.0:
		return
	_crime_cd[kind] = 3.0
	if kind == "ped" and stars >= 2 and not _cop_near(at, 120.0):
		return
	last_seen = at
	set_stars(stars + severity)


func set_stars(n: int) -> void:
	n = clampi(n, 0, MAX_STARS)
	if n == stars:
		unseen = 0.0
		return
	var was := stars
	stars = n
	unseen = 0.0
	if was == 0 and n > 0:
		_field_timer = 0.0
		if target != null:
			last_seen = target_pos2()
		_join_patrols()
	stars_changed.emit(stars)


## Removes every cruiser (after an arrest or a respawn).
func clear() -> void:
	for c in cops:
		c.queue_free()
	cops.clear()
	set_stars(0)
	bust_time = 0.0
	_stand_down(true)


func blips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var blink := int(Time.get_ticks_msec() / 250) % 2 == 0
	for c in cops:
		if c.chasing and not c.wrecked:
			out.append({"pos": c.pos2(), "color": Color(1, 0.15, 0.1) if blink else Color(0.2, 0.4, 1.0)})
	if heli != null and not heli.leaving:
		out.append({"pos": heli.pos2(), "color": Color(1, 1, 1) if blink else Color(0.3, 0.6, 1.0)})
	for rb in roadblocks:
		out.append({"pos": rb.center, "color": Color(1, 0.15, 0.1) if blink else Color(0.2, 0.4, 1.0)})
	return out


func _physics_process(delta: float) -> void:
	for k: String in _crime_cd.keys():
		_crime_cd[k] -= delta
	if graph == null or target == null:
		return
	var tp := target_pos2()

	for i in range(cops.size() - 1, -1, -1):
		var c := cops[i]
		var d := c.pos2().distance_to(tp)
		if d > DESPAWN or c.global_position.y < Terrain.height(c.global_position.x, c.global_position.z) - 5.0 or (c.stuck_for > 8.0 and d > 12.0 and not c.wrecked) \
				or (c.wrecked and c.idle_time > 8.0) or (stars == 0 and (c.idle_time > 25.0 or (c.idle_time > 4.0 and d > 70.0))):
			c.queue_free()
			cops.remove_at(i)
	for c in cops:
		c.chasing = stars > 0
	if stars == 0:
		bust_time = 0.0
		_stand_down(false)
		return

	_field_timer -= delta
	if _field_timer <= 0.0:
		_field_timer = 1.0
		_update_field(tp)

	_spawn_timer -= delta
	if active_cops() < COPS_FOR[stars] and _spawn_timer <= 0.0:
		_spawn_timer = 2.0
		_dispatch(tp)

	var seen := false
	var close := false
	for c in cops:
		if c.wrecked or c.burning:
			continue
		var d := c.pos2().distance_to(tp)
		if d < SIGHT:
			seen = true
		if d < (8.0 if target_on_foot else 9.0) and c.linear_velocity.length() < 4.0:
			close = true
		elif d < 45.0 and c.stuck_for > 5.0:      # cannot get closer: the officers run the rest of the way
			close = true
	_update_heli(tp)
	if heli != null and heli.sees and not heli.leaving:
		seen = true                  # the helicopter has you in its searchlight
	_update_roadblocks(delta, tp)
	since_seen = 0.0 if seen else since_seen + delta
	if seen:
		unseen = 0.0
		last_seen = tp
	elif tp.distance_to(last_seen) > search_radius():
		unseen += delta
	else:
		unseen = 0.0
	if unseen > evasion_needed():
		set_stars(0)
		evaded.emit()
		return

	var slow := target_on_foot or target_vel2().length() < 2.0
	bust_time = bust_time + delta if (slow and close) else maxf(bust_time - delta * 0.5, 0.0)
	if bust_time > BUST_TIME:
		bust_time = 0.0
		busted.emit()


## The helicopter comes at HELI_STARS and goes when the wanted level drops below it.
func _update_heli(tp: Vector2) -> void:
	if heli != null and heli.done:
		heli.queue_free()
		heli = null
	if stars >= HELI_STARS:
		if heli == null:
			heli = PoliceHeli.new()
			heli.target = target
			add_child(heli)
			var ang := _rng.randf() * TAU
			var p := tp + Vector2(cos(ang), sin(ang)) * 450.0
			heli.global_position = Vector3(p.x, Terrain.height(p.x, p.y) + PoliceHeli.ALTITUDE + 30.0, p.y)
		elif heli.leaving:
			heli.leaving = false
	elif heli != null and not heli.leaving:
		heli.leave()


## Roadblocks at 3+ stars against a driver: one or two, 150-280 m ahead along the direction of travel.
func _update_roadblocks(delta: float, tp: Vector2) -> void:
	var v := target_vel2()
	for i in range(roadblocks.size() - 1, -1, -1):
		var rb := roadblocks[i]
		var rel := rb.center - tp
		var behind := v.length() > 3.0 and rel.dot(v.normalized()) < -50.0
		if stars < 3 or target_on_foot or rel.length() > 520.0 or behind:
			rb.queue_free()
			roadblocks.remove_at(i)
	if stars < 3 or target_on_foot or v.length() < 6.0:
		return
	_rb_timer -= delta
	if _rb_timer > 0.0 or roadblocks.size() >= int(MAX_ROADBLOCKS[stars]):
		return
	_rb_timer = 6.0
	_place_roadblock(tp, v.normalized())


func _place_roadblock(tp: Vector2, dir: Vector2) -> void:
	var ahead := tp + dir * 215.0
	var best: Roadblock = null
	var best_score := -INF
	var found := {}
	for ei in graph.edges_near(ahead, 100.0):
		var e := graph.edges[ei]
		if not e.z.is_empty() or e.width < 5.0:          # not on a bridge or in a tunnel
			continue
		var s := 8.0
		while s < e.length - 8.0:
			var p := e.point_at(s)
			var rel := p - tp
			var d := rel.length()
			if d >= 150.0 and d <= 280.0 and rel.normalized().dot(dir) > 0.8 \
					and absf(e.y_at(s) - target.global_position.y) < 5.0 \
					and (loader == null or loader.has_ground(Vector3(p.x, 0.0, p.y))):
				var clear := true
				for rb in roadblocks:
					if rb.center.distance_to(p) < 90.0:
						clear = false
				if clear:
					var score := rel.normalized().dot(dir) * 100.0 - absf(d - 215.0) * 0.2
					if score > best_score:
						best_score = score
						found = {"p": p, "y": e.y_at(s), "t": e.tangent_at(s), "w": e.width}
			s += 12.0
	if found.is_empty():
		return
	best = Roadblock.new()
	add_child(best)
	best.setup(found["p"], found["y"], found["t"], found["w"])
	roadblocks.append(best)


## No wanted level (or an arrest): roadblocks vanish and the helicopter flies away (`now`: gone at once).
func _stand_down(now: bool) -> void:
	for rb in roadblocks:
		rb.queue_free()
	roadblocks.clear()
	if heli != null:
		if now:
			heli.queue_free()
			heli = null
		else:
			heli.leave()
			if heli.done:
				heli.queue_free()
				heli = null


## The road the target is on is the nearest road *segment* (not the nearest junction, which can be on a
## parallel street behind a block). The distance field is measured from both ends of that road.
func _update_field(tp: Vector2) -> void:
	var best := -1
	var best_d := 70.0
	var best_s := 0.0
	var ty := target.global_position.y
	for ei in graph.edges_near(tp, 70.0):
		var e := graph.edges[ei]
		for i in e.pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(tp, e.pts[i], e.pts[i + 1])
			var d := q.distance_to(tp)
			if d < best_d:
				var s := e.cum[i] + q.distance_to(e.pts[i])
				# a bridge over the target (or a road under it) is not the road it stands on
				if not e.z.is_empty() and absf(e.y_at(s) - ty) > 4.0:
					continue
				best_d = d
				best = ei
				best_s = s
	target_road_dist = best_d if best >= 0 else 999.0
	if best < 0:
		var n := graph.nearest_node(tp)
		field = graph.dijkstra(n, true, FIELD_CUTOFF)
		target_edge = -1
		return
	var e := graph.edges[best]
	var da := graph.dijkstra(e.a, true, FIELD_CUTOFF)
	var db := graph.dijkstra(e.b, true, FIELD_CUTOFF)
	var merged := {}
	for id: int in da:
		merged[id] = float(da[id]) + best_s
	for id: int in db:
		var v := float(db[id]) + (e.length - best_s)
		if not merged.has(id) or v < merged[id]:
			merged[id] = v
	field = merged
	target_edge = best


func active_cops() -> int:
	var n := 0
	for c in cops:
		if not c.wrecked and not c.burning:
			n += 1
	return n


func _cop_near(at: Vector2, r: float) -> bool:
	for c in cops:
		if c.pos2().distance_to(at) < r:
			return true
	if traffic != null:
		for n in traffic.npcs:
			if n.is_police() and n.pos2().distance_to(at) < r:
				return true
	return false


## Patrol cars in traffic within 220 m switch on lights and siren.
func _join_patrols() -> void:
	if traffic == null:
		return
	var tp := target_pos2()
	for n: NpcCar in traffic.npcs.duplicate():
		if n.is_police() and n.pos2().distance_to(tp) < 220.0 and active_cops() < COPS_FOR[stars]:
			var f := n.forward2()
			var xf := n.global_transform
			xf.origin.y += 0.5                      # (traffic cars drive a few cm above the road)
			_add_cop(xf, Vector3(f.x, 0.0, f.y) * n.speed)
			traffic.remove_npc(n)


func _dispatch(tp: Vector2) -> void:
	var occupied := PackedVector2Array()
	for c in cops:
		occupied.append(c.pos2())
	if traffic != null:
		for n in traffic.npcs:
			occupied.append(n.pos2())
	var near := graph.edges_near(tp, SPAWN_MAX)
	if near.is_empty():
		return
	for attempt in 40:
		var ei := near[_rng.randi() % near.size()]
		var e := graph.edges[ei]
		if e.length < 20.0:
			continue
		var s := _rng.randf_range(6.0, e.length - 6.0)
		var p := e.point_at(s)
		var d := p.distance_to(tp)
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		if loader != null and not loader.has_ground(Vector3(p.x, 0.0, p.y)):
			continue
		# a cruiser that would have to detour for minutes (across a valley, round a block) is no use: prefer
		# spots whose road to the target is not much longer than the straight line
		if _dispatch_fail < 3 and not field.is_empty():
			var rd := minf(float(field.get(e.a, 1.0e9)) + s, float(field.get(e.b, 1.0e9)) + e.length - s)
			if rd > maxf(260.0, d * 1.8):
				continue
		var free := true
		for o in occupied:
			if o.distance_to(p) < 14.0:
				free = false
				break
		if not free:
			continue
		var t := e.tangent_at(s)
		if t.dot(tp - p) < 0.0:
			t = -t
		var lane := 0.0 if e.oneway else e.width * 0.25
		var q := p + Vector2(-t.y, t.x) * lane
		var yaw := atan2(-t.x, -t.y)
		_add_cop(Transform3D(Basis(Vector3.UP, yaw), Vector3(q.x, e.y_at(s) + 0.7, q.y)), Vector3(t.x, 0.0, t.y) * 8.0)   # (on the deck if the road is a bridge)
		_dispatch_fail = 0
		return
	_dispatch_fail += 1


func _add_cop(xf: Transform3D, vel: Vector3) -> void:
	var cop := PoliceCar.new()
	cop.manager = self
	xf.basis = Basis(Vector3.UP, xf.basis.get_euler().y)
	cop.transform = xf
	add_child(cop)
	cop.linear_velocity = vel
	cop.reset_motion()
	cop.exploded.connect(func(pos: Vector3) -> void:
		report_crime("kill_cop", Vector2(pos.x, pos.z))
		cop_exploded.emit(pos))
	cops.append(cop)
