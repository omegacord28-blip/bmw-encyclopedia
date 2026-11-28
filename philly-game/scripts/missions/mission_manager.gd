class_name MissionManager
extends Node3D
## Two mission types, both generated on the road graph:
##  * Delivery (yellow): enter the marker to pick up the package, bring it to the
##    green marker before the timer runs out. Works on foot or by car.
##  * Race (blue): needs the car. Pass 5 checkpoints in order before time runs out.
## Time limits come from real driving distances (Dijkstra over one-way roads).

signal status_changed(text: String)
signal toast(text: String)
signal money_changed(amount: int)

enum State { IDLE, DELIVERY, RACE }

const OFFER_RADIUS := 5.0
const DROP_RADIUS := 8.0
const CHECKPOINT_RADIUS := 9.0
const COL_DELIVERY := Color(1.0, 0.85, 0.1)
const COL_RACE := Color(0.2, 0.55, 1.0)
const COL_DROP := Color(0.2, 1.0, 0.35)
const COL_CP := Color(1.0, 1.0, 1.0)

var graph: RoadGraph
var state := State.IDLE
var money := 0
var best_race := 0.0
var actor_pos := Vector2.ZERO     # set by Main every physics frame
var in_car := false

var offer_delivery := -1          # node ids
var offer_race := -1
var drop_node := -1
var checkpoints: Array[int] = []
var cp_index := 0
var time_left := 0.0
var elapsed := 0.0
var status := ""

var _markers := {}                # key -> MissionMarker
var _rng := RandomNumberGenerator.new()
var _cooldown := 1.0
var _hint_cd := 0.0
var _status_timer := 0.0


func setup(g: RoadGraph) -> void:
	graph = g
	_rng.randomize()
	var d := SaveData.load_data()
	money = d["money"]
	best_race = d["best_race"]
	money_changed.emit(money)


func pos_of(node_id: int) -> Vector2:
	return (graph.nodes[node_id] as RoadGraph.GNode).pos


## Things the minimap should show: [{pos: Vector2, color: Color}]
func blips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if state == State.IDLE:
		if offer_delivery >= 0:
			out.append({"pos": pos_of(offer_delivery), "color": COL_DELIVERY})
		if offer_race >= 0:
			out.append({"pos": pos_of(offer_race), "color": COL_RACE})
	elif state == State.DELIVERY:
		out.append({"pos": pos_of(drop_node), "color": COL_DROP})
	elif state == State.RACE:
		for k in 2:
			if cp_index + k < checkpoints.size():
				out.append({"pos": pos_of(checkpoints[cp_index + k]), "color": COL_CP})
	return out


func _physics_process(delta: float) -> void:
	if graph == null:
		return
	_hint_cd -= delta
	match state:
		State.IDLE:
			_cooldown -= delta
			if (offer_delivery < 0 or offer_race < 0) and _cooldown <= 0.0:
				_generate_offers()
			if offer_delivery >= 0 and actor_pos.distance_to(pos_of(offer_delivery)) < OFFER_RADIUS:
				_start_delivery()
			elif offer_race >= 0 and actor_pos.distance_to(pos_of(offer_race)) < OFFER_RADIUS:
				if in_car:
					_start_race()
				elif _hint_cd <= 0.0:
					_hint_cd = 4.0
					toast.emit("Get in a car to start the race")
		State.DELIVERY:
			time_left -= delta
			if actor_pos.distance_to(pos_of(drop_node)) < DROP_RADIUS:
				_finish(true, 150 + int(time_left * 2.0), "Delivered!")
			elif time_left <= 0.0:
				_finish(false, 0, "Too late - delivery failed")
		State.RACE:
			time_left -= delta
			elapsed += delta
			if not in_car:
				_finish(false, 0, "You left the car - race over")
			elif actor_pos.distance_to(pos_of(checkpoints[cp_index])) < CHECKPOINT_RADIUS:
				cp_index += 1
				if cp_index >= checkpoints.size():
					_finish(true, 300 + int(time_left * 5.0), "Race finished in %s!" % _fmt(elapsed))
				else:
					toast.emit("Checkpoint %d/%d" % [cp_index, checkpoints.size()])
			elif time_left <= 0.0:
				_finish(false, 0, "Out of time - race failed")
	_sync_markers()
	_status_timer -= delta
	if _status_timer <= 0.0:
		_status_timer = 0.2
		status = _status_text()
		status_changed.emit(status)


# ------------------------------------------------------------------ generation
func _generate_offers() -> void:
	var avoid: Array[Vector2] = []
	offer_delivery = _pick_node(actor_pos, 70.0, 220.0, avoid)
	avoid.append(pos_of(offer_delivery))
	offer_race = _pick_node(actor_pos, 70.0, 220.0, avoid)


## Random junction 'rmin..rmax' metres from `ref`, at least 40 m from everything in `avoid`.
func _pick_node(ref: Vector2, rmin: float, rmax: float, avoid: Array[Vector2]) -> int:
	for widen in [1.0, 2.0, 4.0]:
		var cands: Array[int] = []
		for g: RoadGraph.GNode in graph.nodes.values():
			if g.edges.size() < 2:
				continue
			var d := g.pos.distance_to(ref)
			if d < rmin / widen or d > rmax * widen:
				continue
			var ok := true
			for a in avoid:
				if a.distance_to(g.pos) < 40.0:
					ok = false
			if ok:
				cands.append(g.id)
		if not cands.is_empty():
			return cands[_rng.randi() % cands.size()]
	return graph.nodes.keys()[0]


func _start_delivery() -> void:
	var dist := graph.dijkstra(offer_delivery)
	var cands: Array[int] = []
	for id: int in dist:
		if dist[id] >= 400.0 and dist[id] <= 1400.0:
			cands.append(id)
	if cands.is_empty():     # small map: take the farthest reachable node
		var far := -1.0
		for id: int in dist:
			if dist[id] > far:
				far = dist[id]
				cands = [id]
	drop_node = cands[_rng.randi() % cands.size()]
	var route: float = dist[drop_node]
	time_left = route / 9.0 + 25.0
	state = State.DELIVERY
	offer_delivery = -1
	offer_race = -1
	toast.emit("Package picked up! Deliver it in %s" % _fmt(time_left))


func _start_race() -> void:
	var cps: Array[int] = []
	var cur := offer_race
	var total := 0.0
	for hop in 5:
		var dist := graph.dijkstra(cur)
		var cands: Array[int] = []
		for id: int in dist:
			if dist[id] >= 130.0 and dist[id] <= 320.0 and not cps.has(id) and id != offer_race:
				var near_used := false
				for u in cps:
					if pos_of(u).distance_to(pos_of(id)) < 60.0:
						near_used = true
				if not near_used:
					cands.append(id)
		if cands.is_empty():
			break
		var nxt := cands[_rng.randi() % cands.size()]
		total += dist[nxt]
		cps.append(nxt)
		cur = nxt
	if cps.size() < 3:
		toast.emit("No race route found here")
		offer_race = -1
		_cooldown = 1.0
		return
	checkpoints = cps
	cp_index = 0
	elapsed = 0.0
	time_left = total / 10.5 + 12.0
	state = State.RACE
	offer_delivery = -1
	offer_race = -1
	toast.emit("GO! %d checkpoints, %s" % [cps.size(), _fmt(time_left)])


func _finish(success: bool, reward: int, message: String) -> void:
	if success:
		money += reward
		if state == State.RACE and (best_race <= 0.0 or elapsed < best_race):
			if best_race > 0.0:
				message += " NEW BEST!"
			best_race = elapsed
		message += "  +$%d" % reward
		money_changed.emit(money)
		SaveData.write(money, best_race)
	toast.emit(message)
	state = State.IDLE
	drop_node = -1
	checkpoints.clear()
	cp_index = 0
	_cooldown = 2.5


# ------------------------------------------------------------------ presentation
func _status_text() -> String:
	match state:
		State.DELIVERY:
			return "DELIVERY  %d m  %s" % [int(actor_pos.distance_to(pos_of(drop_node))), _fmt(time_left)]
		State.RACE:
			return "RACE  checkpoint %d/%d  %s" % [cp_index + 1, checkpoints.size(), _fmt(time_left)]
	var best := "" if best_race <= 0.0 else "   best race %s" % _fmt(best_race)
	return "Yellow: delivery   Blue: race (car)" + best


static func _fmt(seconds: float) -> String:
	var s := maxi(int(ceil(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]


func _sync_markers() -> void:
	var want := {}
	if state == State.IDLE:
		if offer_delivery >= 0:
			want["offer_d"] = [pos_of(offer_delivery), COL_DELIVERY, "D", OFFER_RADIUS]
		if offer_race >= 0:
			want["offer_r"] = [pos_of(offer_race), COL_RACE, "R", OFFER_RADIUS]
	elif state == State.DELIVERY:
		want["drop"] = [pos_of(drop_node), COL_DROP, "▼", DROP_RADIUS]
	elif state == State.RACE:
		want["cp0"] = [pos_of(checkpoints[cp_index]), COL_CP, str(cp_index + 1), CHECKPOINT_RADIUS]
		if cp_index + 1 < checkpoints.size():
			want["cp1"] = [pos_of(checkpoints[cp_index + 1]), COL_CP.darkened(0.45), str(cp_index + 2), CHECKPOINT_RADIUS * 0.6]
	for key: String in _markers.keys():
		var w: Variant = want.get(key)
		var m: MissionMarker = _markers[key]
		if w == null or absf(m.radius - float(w[3])) > 0.01 or m.get_meta("pos") != w[0]:
			m.queue_free()
			_markers.erase(key)
	for key: String in want:
		if not _markers.has(key):
			var w: Array = want[key]
			var m := MissionMarker.new(w[1], w[2], w[3])
			m.set_meta("pos", w[0])
			m.position = Vector3(w[0].x, ChunkBuilder.Y_ROAD, w[0].y)
			add_child(m)
			_markers[key] = m
