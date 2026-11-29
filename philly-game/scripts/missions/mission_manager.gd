class_name MissionManager
extends Node3D
## Missions generated on the road graph: delivery (yellow), race (blue), taxi
## (orange), multi-stop delivery (brown) and escape (red: you get 3 stars and must
## lose the police). Time limits come from real driving distances (Dijkstra).

signal status_changed(text: String)
signal toast(text: String)
signal money_changed(amount: int)

enum State { IDLE, DELIVERY, RACE, TAXI, MULTI_DELIVERY, POLICE_CHASE }

const OFFER_RADIUS := 5.0
const DROP_RADIUS := 8.0
const CHECKPOINT_RADIUS := 9.0
const COL_DELIVERY := Color(1.0, 0.85, 0.1)
const COL_RACE := Color(0.2, 0.55, 1.0)
const COL_DROP := Color(0.2, 1.0, 0.35)
const COL_CP := Color(1.0, 1.0, 1.0)
const COL_TAXI := Color(1.0, 0.6, 0.0)
const COL_MULTI := Color(1.0, 0.7, 0.2)
const COL_POLICE := Color(1.0, 0.1, 0.1)

var graph: RoadGraph
var state := State.IDLE
var money := 0
var best_race := 0.0
var actor_pos := Vector2.ZERO     # set by Main every physics frame
var in_car := false

var offer_delivery := -1          # node ids
var offer_race := -1
var offer_taxi := -1
var offer_multi := -1
var offer_police := -1
var drop_node := -1
var checkpoints: Array[int] = []
var cp_index := 0
var multi_stops: Array[int] = []
var multi_visited: Array[bool] = []
var passenger_in_car := false
var police: PoliceManager
var busted_flag := false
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
		if offer_taxi >= 0:
			out.append({"pos": pos_of(offer_taxi), "color": COL_TAXI})
		if offer_multi >= 0:
			out.append({"pos": pos_of(offer_multi), "color": COL_MULTI})
		if offer_police >= 0:
			out.append({"pos": pos_of(offer_police), "color": COL_POLICE})
	elif state == State.DELIVERY:
		out.append({"pos": pos_of(drop_node), "color": COL_DROP})
	elif state == State.RACE:
		for k in 2:
			if cp_index + k < checkpoints.size():
				out.append({"pos": pos_of(checkpoints[cp_index + k]), "color": COL_CP})
	elif state == State.TAXI:
		out.append({"pos": pos_of(drop_node), "color": COL_DROP})
	elif state == State.MULTI_DELIVERY:
		for i in multi_stops.size():
			var col := Color(0.5, 1.0, 0.5) if multi_visited[i] else COL_MULTI
			out.append({"pos": pos_of(multi_stops[i]), "color": col})
	return out


func _physics_process(delta: float) -> void:
	if graph == null:
		return
	_hint_cd -= delta
	match state:
		State.IDLE:
			_cooldown -= delta
			if (offer_delivery < 0 or offer_race < 0 or offer_taxi < 0 or offer_multi < 0 or offer_police < 0) and _cooldown <= 0.0:
				_generate_offers()
			if offer_delivery >= 0 and actor_pos.distance_to(pos_of(offer_delivery)) < OFFER_RADIUS:
				_start_delivery()
			elif offer_race >= 0 and actor_pos.distance_to(pos_of(offer_race)) < OFFER_RADIUS:
				if in_car:
					_start_race()
				elif _hint_cd <= 0.0:
					_hint_cd = 4.0
					toast.emit("Сядьте в машину, щоб почати гонку")
			elif offer_taxi >= 0 and actor_pos.distance_to(pos_of(offer_taxi)) < OFFER_RADIUS:
				if in_car:
					_start_taxi()
				elif _hint_cd <= 0.0:
					_hint_cd = 4.0
					toast.emit("Сядьте в машину, щоб забрати пасажира")
			elif offer_multi >= 0 and actor_pos.distance_to(pos_of(offer_multi)) < OFFER_RADIUS:
				if in_car:
					_start_multi_delivery()
				elif _hint_cd <= 0.0:
					_hint_cd = 4.0
					toast.emit("Сядьте в машину для доставки")
			elif offer_police >= 0 and actor_pos.distance_to(pos_of(offer_police)) < OFFER_RADIUS:
				if in_car:
					_start_police_chase()
				elif _hint_cd <= 0.0:
					_hint_cd = 4.0
					toast.emit("Сядьте в машину, щоб почати втечу")
		State.DELIVERY:
			time_left -= delta
			if actor_pos.distance_to(pos_of(drop_node)) < DROP_RADIUS:
				_finish(true, 150 + int(time_left * 2.0), "Доставлено!")
			elif time_left <= 0.0:
				_finish(false, 0, "Запізно — доставку провалено")
		State.RACE:
			time_left -= delta
			elapsed += delta
			if not in_car:
				_finish(false, 0, "Ви вийшли з машини — гонку завершено")
			elif actor_pos.distance_to(pos_of(checkpoints[cp_index])) < CHECKPOINT_RADIUS:
				cp_index += 1
				if cp_index >= checkpoints.size():
					_finish(true, 300 + int(time_left * 5.0), "Гонку пройдено за %s!" % _fmt(elapsed))
				else:
					toast.emit("Контрольна точка %d/%d" % [cp_index, checkpoints.size()])
			elif time_left <= 0.0:
				_finish(false, 0, "Час вийшов — гонку провалено")
		State.TAXI:
			time_left -= delta
			if not in_car:
				_finish(false, 0, "Ви покинули пасажира!")
			elif passenger_in_car and actor_pos.distance_to(pos_of(drop_node)) < DROP_RADIUS:
				_finish(true, 200 + int(time_left * 2.0), "Пасажира доставлено!")
			elif time_left <= 0.0:
				_finish(false, 0, "Запізно — пасажир пішов")
		State.MULTI_DELIVERY:
			time_left -= delta
			if not in_car:
				_finish(false, 0, "Ви покинули машину з вантажем!")
			else:
				for i in multi_stops.size():
					if not multi_visited[i] and actor_pos.distance_to(pos_of(multi_stops[i])) < DROP_RADIUS:
						multi_visited[i] = true
						toast.emit("Доставлено на точку %d/%d" % [i + 1, multi_stops.size()])
				if multi_visited.all(func(v: bool) -> bool: return v):
					_finish(true, 250 + int(time_left * 2.0), "Усі доставки виконано!")
				elif time_left <= 0.0:
					_finish(false, 0, "Час вийшов — доставку провалено")
		State.POLICE_CHASE:
			time_left -= delta
			if busted_flag:
				_finish(false, 0, "Вас затримали — втечу провалено")
			elif police == null or police.stars == 0:
				_finish(true, 500 + int(time_left * 3.0), "Ви втекли від поліції!")
			elif time_left <= 0.0:
				_finish(false, 0, "Час вийшов — поліція вас оточила")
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
	avoid.append(pos_of(offer_race))
	offer_taxi = _pick_node(actor_pos, 70.0, 220.0, avoid)
	avoid.append(pos_of(offer_taxi))
	offer_multi = _pick_node(actor_pos, 70.0, 220.0, avoid)
	avoid.append(pos_of(offer_multi))
	offer_police = _pick_node(actor_pos, 90.0, 240.0, avoid)
	_cooldown = 8.0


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
	toast.emit("Посилку взято! Доставте за %s" % _fmt(time_left))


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
		toast.emit("Тут немає маршруту для гонки")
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
	toast.emit("СТАРТ! %d точок, %s" % [cps.size(), _fmt(time_left)])


func _start_taxi() -> void:
	var dist := graph.dijkstra(offer_taxi)
	var cands: Array[int] = []
	for id: int in dist:
		if dist[id] >= 400.0 and dist[id] <= 1600.0:
			cands.append(id)
	if cands.is_empty():
		var far := -1.0
		for id: int in dist:
			if dist[id] > far:
				far = dist[id]
				cands = [id]
	drop_node = cands[_rng.randi() % cands.size()]
	var route: float = dist[drop_node]
	time_left = route / 8.5 + 30.0
	passenger_in_car = true
	state = State.TAXI
	offer_taxi = -1
	offer_multi = -1
	toast.emit("Пасажир у машині! Довезіть за %s" % _fmt(time_left))


func _start_multi_delivery() -> void:
	multi_stops.clear()
	multi_visited.clear()
	var pickup := offer_multi
	var dist := graph.dijkstra(pickup)

	var total_route := 0.0
	for stop in 3:
		var cands: Array[int] = []
		for id: int in dist:
			if dist[id] >= 200.0 and dist[id] <= 800.0 and not multi_stops.has(id):
				var too_close := false
				for s in multi_stops:
					if pos_of(s).distance_to(pos_of(id)) < 50.0:
						too_close = true
				if not too_close:
					cands.append(id)
		if cands.is_empty():
			break
		var nxt := cands[_rng.randi() % cands.size()]
		multi_stops.append(nxt)
		multi_visited.append(false)
		total_route += dist[nxt]

	if multi_stops.size() < 3:
		toast.emit("Тут замало маршрутів для доставки")
		offer_multi = -1
		_cooldown = 1.0
		return

	time_left = total_route / 8.0 + 20.0
	state = State.MULTI_DELIVERY
	offer_delivery = -1
	offer_multi = -1
	toast.emit("Доставка на %d точок за %s" % [multi_stops.size(), _fmt(time_left)])


func _start_police_chase() -> void:
	time_left = 180.0
	busted_flag = false
	if police != null:
		police.set_stars(maxi(police.stars, 3))
	state = State.POLICE_CHASE
	offer_delivery = -1
	offer_race = -1
	offer_taxi = -1
	offer_multi = -1
	offer_police = -1
	toast.emit("ВТЕЧА! Відірвіться від поліції за %s" % _fmt(time_left))


## Ends the running mission as failed (the player died...).
func fail_active(message: String) -> void:
	if state != State.IDLE:
		_finish(false, 0, message)


## Takes up to `amount` dollars (fines). Returns what was actually taken.
func charge(amount: int) -> int:
	var taken := mini(amount, money)
	money -= taken
	money_changed.emit(money)
	SaveData.write(money, best_race)
	return taken


func _finish(success: bool, reward: int, message: String) -> void:
	if success:
		money += reward
		if state == State.RACE and (best_race <= 0.0 or elapsed < best_race):
			if best_race > 0.0:
				message += " НОВИЙ РЕКОРД!"
			best_race = elapsed
		message += "  +$%d" % reward
		money_changed.emit(money)
		SaveData.write(money, best_race)
	toast.emit(message)
	state = State.IDLE
	drop_node = -1
	checkpoints.clear()
	cp_index = 0
	multi_stops.clear()
	multi_visited.clear()
	passenger_in_car = false
	busted_flag = false
	_cooldown = 2.5


# ------------------------------------------------------------------ presentation
func _status_text() -> String:
	match state:
		State.DELIVERY:
			return "ДОСТАВКА  %d м  %s" % [int(actor_pos.distance_to(pos_of(drop_node))), _fmt(time_left)]
		State.RACE:
			return "ГОНКА  точка %d/%d  %s" % [cp_index + 1, checkpoints.size(), _fmt(time_left)]
		State.TAXI:
			return "ТАКСІ  %d м  %s" % [int(actor_pos.distance_to(pos_of(drop_node))), _fmt(time_left)]
		State.MULTI_DELIVERY:
			var done := multi_visited.count(true)
			return "ДОСТАВКА  %d/%d точок  %s" % [done, multi_stops.size(), _fmt(time_left)]
		State.POLICE_CHASE:
			return "ВТЕЧА  відірвіться від поліції  %s" % _fmt(time_left)
	var best := "" if best_race <= 0.0 else "   рекорд гонки %s" % _fmt(best_race)
	return "Жовтий: доставка  Синій: гонка  Помаранчевий: таксі  Червоний: втеча" + best


static func _fmt(seconds: float) -> String:
	var s := maxi(int(ceil(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]


func _sync_markers() -> void:
	var want := {}
	if state == State.IDLE:
		if offer_delivery >= 0:
			want["offer_d"] = [pos_of(offer_delivery), COL_DELIVERY, "Д", OFFER_RADIUS]
		if offer_race >= 0:
			want["offer_r"] = [pos_of(offer_race), COL_RACE, "Г", OFFER_RADIUS]
		if offer_taxi >= 0:
			want["offer_t"] = [pos_of(offer_taxi), COL_TAXI, "Т", OFFER_RADIUS]
		if offer_multi >= 0:
			want["offer_m"] = [pos_of(offer_multi), COL_MULTI, "М", OFFER_RADIUS]
		if offer_police >= 0:
			want["offer_p"] = [pos_of(offer_police), COL_POLICE, "В", OFFER_RADIUS]
	elif state == State.DELIVERY:
		want["drop"] = [pos_of(drop_node), COL_DROP, "▼", DROP_RADIUS]
	elif state == State.RACE:
		want["cp0"] = [pos_of(checkpoints[cp_index]), COL_CP, str(cp_index + 1), CHECKPOINT_RADIUS]
		if cp_index + 1 < checkpoints.size():
			want["cp1"] = [pos_of(checkpoints[cp_index + 1]), COL_CP.darkened(0.45), str(cp_index + 2), CHECKPOINT_RADIUS * 0.6]
	elif state == State.TAXI:
		want["drop"] = [pos_of(drop_node), COL_DROP, "Т", DROP_RADIUS]
	elif state == State.MULTI_DELIVERY:
		for i in multi_stops.size():
			var sym := "✓" if multi_visited[i] else str(i + 1)
			want["multi_%d" % i] = [pos_of(multi_stops[i]), COL_MULTI if not multi_visited[i] else Color(0.5, 1.0, 0.5), sym, DROP_RADIUS * 0.8]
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
