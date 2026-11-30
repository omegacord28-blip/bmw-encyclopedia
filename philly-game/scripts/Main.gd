extends Node3D
## Game root: world streaming, player on foot / in any car, traffic, pedestrians,
## police and wanted level, missions, navigation, day/night, sound.

enum State { ON_FOOT, IN_CAR }

const ENTER_DISTANCE := 4.5
const JACK_DISTANCE := 5.0
const JACK_MAX_SPEED := 7.0   # m/s: you can pull a driver out of a slow-moving car
const MAX_EXIT_SPEED := 8.0   # m/s
const MAX_PARKED := 4
const AUTOSAVE_EVERY := 10.0   # seconds

var _state := State.ON_FOOT
var _cam: ChaseCamera
var _loader: ChunkLoader
var _hud: Hud
var _player: Player
var _car: Car                     # current (or last driven) car
var _cars: Array[Car] = []        # every car the player owns or left parked
var _graph: RoadGraph
var _lights: TrafficLights
var _traffic: TrafficManager
var _peds: PedestrianManager
var _mission: MissionManager
var _police: PoliceManager
var _services: ServiceManager
var _quality: Quality
var _route_line: RouteLine
var _places_mgr: PlacesManager
var _route_label := ""
var _route_timer := 0.0
var _water_time := 0.0
var _drowning := false
var _safe_pos := Vector3.ZERO       # last place with ground under it
var _safe_timer := 0.0
var _last_place := -1
var _hit_cd := 0.0
var _daynight: DayNight
var _weather: Weather
var _navigator: Navigator
var _sound: SoundManager
var _radio: Radio
var _env: Environment
var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _map_timer := 0.0
var _hud_timer := 0.0
var _spawn_car := Transform3D.IDENTITY
var _meta: Dictionary = {}
var _last_car_pos := Vector3.ZERO
var _save_timer := AUTOSAVE_EVERY


func _ready() -> void:
	_setup_inputs()
	_setup_environment()
	_daynight = DayNight.new()
	_daynight.name = "DayNight"
	add_child(_daynight)
	_daynight.setup(_env, _sun, _sky_mat)

	_sound = SoundManager.new()
	add_child(_sound)
	_sound.daynight = _daynight
	_radio = Radio.new()
	add_child(_radio)
	_radio.set_volume(float(SaveData.get_setting("radio_volume")))
	_radio.set_station(int(SaveData.get_setting("radio")), false)

	_hud = Hud.new()
	add_child(_hud)
	_cam = ChaseCamera.new()
	add_child(_cam)
	_cam.current = true
	_weather = Weather.new()
	_weather.name = "Weather"
	add_child(_weather)
	_weather.setup(_env, _daynight, _cam)
	_sound.weather = _weather
	_weather.changed.connect(func(s: int) -> void: _hud.toast(Weather.TOASTS[s], 3.0))
	_weather.set_mode(int(SaveData.get_setting("weather_mode")), false)
	_weather.snap()
	_apply_volume(float(SaveData.get_setting("volume")))
	_hud.settings.weather_mode_changed.connect(func(mode: int) -> void:
		_weather.set_mode(mode)
		if mode < 0:
			_hud.toast("Погода: авто", 2.0))
	_hud.settings.time_skip.connect(func(h: float) -> void: _daynight.advance(h))
	_hud.settings.time_set.connect(func(h: float) -> void: _daynight.set_hour(h))
	_hud.settings.volume_changed.connect(_apply_volume)
	_hud.settings.radio_volume_changed.connect(_radio.set_volume)
	_hud.radio_pressed.connect(_next_station)
	_hud.menu_pressed.connect(_hud.settings.open_screen)
	_hud.set_notice("Завантаження карти…")
	await get_tree().process_frame      # let the loading notice reach the screen first
	await get_tree().process_frame

	MapPacks.mount_all()                # detailed map packs (test areas) replace chunks of the base map
	_meta = WorldData.load_meta()
	Terrain.setup()                     # real ground elevation (the ground is flat if the data is missing)
	if _meta.is_empty():
		_hud.set_notice("Немає даних карти. Запустіть tools/fetch_osm.py і tools/convert.py (див. README).")
		_cam.position = Vector3(0, 30, 0)
		return
	if _meta.get("synthetic", false):
		_hud.set_notice("ТЕСТОВА КАРТА — не справжні вулиці")

	_player = Player.new()
	add_child(_player)
	_player.hurt_taken.connect(_hud.damage_flash)
	_player.footstep.connect(_sound.play_step)
	_player.died.connect(_on_wasted)
	_car = Car.new()
	add_child(_car)
	_register_car(_car)
	_sound.setup(_car)
	_loader = ChunkLoader.new()
	_loader.name = "ChunkLoader"
	add_child(_loader)
	_loader.setup(_meta, _player)

	_graph = RoadGraph.new()
	if _graph.load_world():
		_navigator = Navigator.new(_graph)
		_lights = TrafficLights.new()
		_lights.name = "TrafficLights"
		add_child(_lights)
		_lights.setup(_graph)
		_traffic = TrafficManager.new()
		_traffic.name = "Traffic"
		add_child(_traffic)
		_traffic.setup(_graph, _lights, _player, _car, _player)
		_peds = PedestrianManager.new()
		_peds.name = "Pedestrians"
		add_child(_peds)
		_peds.setup(_graph, _player)
		_peds.hit.connect(_on_ped_hit)
		_police = PoliceManager.new()
		_police.name = "Police"
		add_child(_police)
		_police.setup(_graph, _traffic)
		_police.loader = _loader
		_police.target = _player
		_police.busted.connect(_on_busted)
		_police.cop_exploded.connect(_on_explosion.bind(null))
		_police.evaded.connect(func() -> void: _hud.big_message("ВИ ВІДІРВАЛИСЯ", Color(0.5, 1.0, 0.5), 2.5))
		_mission = MissionManager.new()
		_mission.name = "Missions"
		add_child(_mission)
		_mission.police = _police
		_mission.status_changed.connect(_hud.set_mission)
		_mission.toast.connect(_hud.toast)
		_mission.money_changed.connect(_hud.set_money)
		_mission.setup(_graph, WorldData.load_places())
		_places_mgr = PlacesManager.new()
		_places_mgr.name = "Places"
		add_child(_places_mgr)
		_places_mgr.setup(WorldData.load_places())
		_services = ServiceManager.new()
		_services.name = "Services"
		add_child(_services)
		_services.setup(_graph, WorldData.load_services())
		_services.reference = _player
	else:
		push_warning("graph.osmc missing: no traffic. Re-run tools/convert.py")

	_daynight.car = _car
	_hud.minimap.setup(WorldData.load_streets())
	_hud.map.setup(WorldData.load_streets(), WorldData.load_places())
	_hud.map_pressed.connect(_open_map)
	_hud.map.waypoint_set.connect(set_navigation_destination)
	_hud.map.route_cancelled.connect(_cancel_route)
	_hud.map.closed.connect(func() -> void: get_tree().paused = false)
	_route_line = RouteLine.new()
	add_child(_route_line)
	_quality = Quality.new()
	_quality.name = "Quality"
	add_child(_quality)
	_quality.weather = _weather
	_quality.setup(_loader, _traffic, _peds, _sun)
	_quality.changed.connect(func(_lv: int, automatic: bool) -> void:
		_hud.toast(_quality.label() + (" — кадрів замало, знижено" if automatic else ""), 3.0))
	_hud.settings.quality_changed.connect(_quality.set_level)
	_find_spawn()
	_reset_actors()
	if _restore_game():
		_hud.toast("Гру продовжено", 2.5)
	_loader.load_around_now(1)          # the first frame already shows the surroundings
	_hud.set_notice("")
	_hud.interact_pressed.connect(_on_interact)
	_hud.camera_pressed.connect(_cam.cycle_mode)
	_hud.tune_pressed.connect(_open_shop)
	_hud.shop.buy_requested.connect(_buy_tune)
	_hud.settings.new_game_requested.connect(_new_game)
	_hud.menu_pressed.connect(_autosave)


## Puts the car on a straight stretch of a main road close to the map centre.
func _find_spawn() -> void:
	var best := INF
	var pos := Vector2.ZERO
	var dir := Vector2(0, -1)
	for s: Dictionary in WorldData.load_streets():
		var penalty := 0.0 if String(s["hw"]) in ["primary", "secondary", "tertiary"] else 150.0
		var pts: Array = s["p"]
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			if a.distance_to(b) < 25.0:
				continue
			var mid := (a + b) * 0.5
			if mid.length() + penalty < best:
				best = mid.length() + penalty
				pos = mid
				dir = (b - a).normalized()
	var right := Vector2(-dir.y, dir.x)
	var p := pos + right * 1.8   # right-hand lane
	var yaw := atan2(-dir.x, -dir.y)
	_spawn_car = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, Terrain.height(p.x, p.y) + 1.0, p.y))


func _reset_actors() -> void:
	_state = State.ON_FOOT
	_car.driven = false
	_car.global_transform = _spawn_car
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO
	_car.repair()
	var side := _spawn_car.basis.x * 3.6
	_player.set_active(true)
	_player.global_position = _spawn_car.origin + side + Vector3(0, 0.3, 0)
	_player.velocity = Vector3.ZERO
	_loader.target = _player
	_loader.ensure_loaded_at(_spawn_car.origin)
	_cam.set_context(true)
	_cam.yaw = _spawn_car.basis.get_euler().y


# ------------------------------------------------------------------ saved game
## What the profile keeps: where you are, the car you drive (type, colour, damage, tuning) and the time of day.
func _game_record() -> Dictionary:
	var a: Node3D = _player if _state == State.ON_FOOT else _car
	var cp := _car.global_position
	var rec := _car.record()
	rec["x"] = cp.x
	rec["y"] = cp.y
	rec["z"] = cp.z
	rec["yaw"] = _car.heading()
	return {"x": a.global_position.x, "y": a.global_position.y, "z": a.global_position.z,
		"yaw": _car.heading() if _state == State.IN_CAR else _cam.yaw,
		"in_car": _state == State.IN_CAR, "hours": _daynight.hours, "car": rec}


## Writes the game position to the profile. Not while dead, drowning, in a wreck or with no ground under you.
func _autosave() -> void:
	if not SaveData.game_enabled or _player == null or _car == null or not is_instance_valid(_car) or _loader == null:
		return
	if _player.health <= 0.0 or _drowning or _car.wrecked or _car.burning or _car.flooded:
		return
	var a: Node3D = _player if _state == State.ON_FOOT else _car
	if not _loader.has_ground(a.global_position) or _below_ground(a.global_position, 3.0) or _below_ground(_car.global_position, 3.0):
		return
	SaveData.save_game(_game_record())


## A sane height for a saved position: the saved one if it is near the ground, else the ground itself.
func _saved_y(p: Vector3) -> float:
	var gy := Terrain.height(p.x, p.z)
	return p.y if (p.y > gy - 0.6 and p.y < gy + 40.0) else gy + 0.6


## Puts you back where the profile says (same car, same place, same time). False = nothing usable saved,
## the normal start stays.
func _restore_game() -> bool:
	if not SaveData.game_enabled:
		return false
	var g := SaveData.load_game()
	if g.is_empty():
		return false
	var cd: Dictionary = g["car"]
	var cpos := Vector3(float(cd["x"]), float(cd["y"]), float(cd["z"]))
	var ppos := Vector3(float(g["x"]), float(g["y"]), float(g["z"]))
	for p: Vector3 in [cpos, ppos]:
		if not _loader.in_world(_loader.chunk_of(p)):
			return false
	_loader.ensure_loaded_at(cpos)
	_loader.ensure_loaded_at(ppos)
	for p: Vector3 in [cpos, ppos]:
		if not _loader.has_ground(p):
			return false
	var car := Car.from_record(cd)
	car.transform = Transform3D(Basis(Vector3.UP, float(cd["yaw"])), Vector3(cpos.x, _saved_y(cpos) + 0.15, cpos.z))
	_replace_car(car)
	_state = State.ON_FOOT
	_player.set_active(true)
	_player.global_position = Vector3(ppos.x, _saved_y(ppos) + 0.3, ppos.z)
	_player.velocity = Vector3.ZERO
	_loader.target = _player
	_cam.set_context(true)
	_cam.yaw = float(g["yaw"])
	if bool(g["in_car"]):
		_enter(car)
	_daynight.set_hour(float(g["hours"]))
	_last_place = _services.place_at(Vector2(ppos.x, ppos.z), bool(g["in_car"])) if _services != null else -1
	return true


## The current car goes away and `car` (already placed) takes its place.
func _replace_car(car: Car) -> void:
	var old := _car
	if old != null and is_instance_valid(old):
		_cars.erase(old)
		old.queue_free()
	add_child(car)
	car.reset_motion()
	_register_car(car)
	_set_current_car(car)


## Settings -> Нова гра: money, record, mission, car, tuning and position all start again.
func _new_game() -> void:
	if _player == null:
		return
	SaveData.reset_progress()
	if _mission != null:
		_mission.reset_progress()
	if _police != null:
		_police.clear()
	var fresh := Car.new(CarModel.SEDAN, CarModel.PALETTE[0])
	fresh.transform = _spawn_car
	_replace_car(fresh)
	_player.heal(Player.MAX_HEALTH)
	_reset_actors()
	_daynight.set_hour(10.0)
	_last_place = -2
	_hud.toast("Нова гра", 2.5)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_autosave()


# ------------------------------------------------------------------ tuning shop
## In a car, almost stopped, inside the zone of a repair shop.
func _can_tune() -> bool:
	return _state == State.IN_CAR and _services != null and not _car.wrecked and not _car.burning \
		and _car.linear_velocity.length() < 4.0 \
		and _services.place_at(Vector2(_car.global_position.x, _car.global_position.z), true) >= 0


func _open_shop() -> void:
	if _player == null or _mission == null or not _can_tune() or _hud.settings.visible or _hud.map.visible:
		return
	_hud.shop.open_screen(_car, _mission.money)


func _buy_tune(index: int) -> void:
	var level := _car.tune[index]
	if level >= Car.TUNE_MAX:
		return
	var cost: int = Car.TUNE_COST[level]
	if _mission.money < cost:
		_hud.shop.message("Не вистачає грошей: потрібно $%d" % cost)
		return
	_mission.charge(cost)
	_car.set_tune(index, level + 1)
	_hud.shop.refresh(_car, _mission.money)
	_hud.shop.message("%s: рівень %d. Дякуємо!" % [Car.TUNE_NAMES[index], level + 1])
	_autosave()


# ------------------------------------------------------------------ cars
func _register_car(car: Car) -> void:
	_cars.append(car)
	car.crashed.connect(_on_car_crash.bind(car))
	car.impact.connect(_on_car_impact.bind(car))
	car.caught_fire.connect(func() -> void:
		if car == _car and _state == State.IN_CAR:
			_hud.big_message("МАШИНА ГОРИТЬ!", Color(1.0, 0.55, 0.1), 2.0)
			_hud.toast("Вийдіть, поки не вибухнула!", 3.0))
	car.exploded.connect(_on_explosion.bind(car))
	if _cars.size() > MAX_PARKED:
		var far: Car = null
		var far_d := -1.0
		for c in _cars:
			var d := c.global_position.distance_to(car.global_position)
			if c != car and c != _car and d > far_d:
				far_d = d
				far = c
		if far != null:
			_cars.erase(far)
			far.queue_free()
	_cam.exclude.clear()
	_cam.exclude.append(_player.get_rid())
	for c in _cars:
		_cam.exclude.append(c.get_rid())


func _set_current_car(car: Car) -> void:
	if _car != null and _car != car and is_instance_valid(_car):
		_car.set_headlights(false)
	car.freeze = false
	_car = car
	_daynight.car = car
	_sound.setup(car)
	if _traffic != null:
		_traffic.player_car = car


## A car left behind keeps its place when its chunk is unloaded: with no ground under it, it is frozen
## (otherwise it would drop out of the map), and it thaws as soon as the ground is built again.
func _hold_parked_cars() -> void:
	for c in _cars:
		if not is_instance_valid(c):
			continue
		var held := c != _car or _state != State.IN_CAR
		var ground := _loader.has_ground(c.global_position)
		var want_frozen := held and not ground and not _below_ground(c.global_position, 6.0)
		if want_frozen != c.freeze:
			c.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			c.freeze = want_frozen


## True when `p` has dropped `depth` metres below the ground at its own position (fell off the map).
func _below_ground(p: Vector3, depth: float) -> bool:
	return p.y < Terrain.height(p.x, p.z) - depth


## What the interact button would act on right now: a Car (enter), an NpcCar (carjack), a parked car
## (Dictionary from ChunkLoader.parked_near: take it) or null.
func _interact_target() -> Variant:
	var p := _player.global_position
	var best: Variant = null
	var best_d := ENTER_DISTANCE
	for c in _cars:
		var d := c.global_position.distance_to(p)
		if d < best_d and not c.wrecked and not c.burning:
			best_d = d
			best = c
	if best == null and _traffic != null:
		var n := _traffic.nearest_npc(p, JACK_DISTANCE)
		if n != null and n.speed < JACK_MAX_SPEED:
			best = n
	if best == null:
		var parked := _loader.parked_near(p, ENTER_DISTANCE)
		if not parked.is_empty():
			best = parked
	return best


func _on_interact() -> void:
	if _player == null:
		return
	if _state == State.ON_FOOT:
		var t: Variant = _interact_target()
		if t is Car:
			_enter(t)
		elif t is NpcCar:
			_carjack(t)
		elif t is Dictionary:
			_steal_parked(t)
	else:
		if _car.linear_velocity.length() > MAX_EXIT_SPEED and not _car.burning and not _car.wrecked:
			return
		_state = State.ON_FOOT
		_car.driven = false
		_car.throttle = 0.0
		_car.brake_in = 0.0
		_car.steer_in = 0.0
		_player.global_position = _car.global_position - _car.global_transform.basis.x * (CarModel.width(_car.car_type) * 0.5 + 1.3) + Vector3(0, 0.3, 0)
		_player.velocity = Vector3.ZERO
		_player.set_active(true)
		_loader.target = _player
		_cam.set_context(true)
	_autosave()


func _enter(car: Car) -> void:
	_set_current_car(car)
	_state = State.IN_CAR
	_player.set_active(false)
	car.driven = true
	_loader.target = car
	_cam.set_context(false)


## Get into a parked car: it turns into a real car at the same spot (same colour). Nobody is in it,
## so it is no crime unless a police car is close by.
func _steal_parked(info: Dictionary) -> void:
	var pos: Vector3 = info["pos"]
	var car := Car.new(CarModel.SEDAN, info["color"])
	car.transform = Transform3D(Basis(Vector3.UP, float(info["yaw"])), pos + Vector3(0.0, 0.5, 0.0))
	add_child(car)
	car.reset_motion()
	_loader.take_parked(info["key"], int(info["index"]))
	_register_car(car)
	var at := Vector2(pos.x, pos.z)
	if _police != null and _police._cop_near(at, 70.0):
		_police.report_crime("steal", at, 1)
		_hud.toast("Вас бачила поліція!", 2.0)
	else:
		_hud.toast("Ви сіли в припарковану машину", 2.0)
	_enter(car)


## Pull the driver out of a traffic car and take it. A crime: +1 star (+2 for a police car).
func _carjack(npc: NpcCar) -> void:
	var xf := npc.global_transform
	xf.origin.y = npc.global_position.y + 0.4
	xf.basis = Basis(Vector3.UP, xf.basis.get_euler().y)        # level, even if the traffic car was tilted
	var f := npc.forward2()
	var car := Car.new(npc.car_type, npc.color)
	car.transform = xf
	add_child(car)
	car.linear_velocity = Vector3(f.x, 0.0, f.y) * npc.speed
	car.reset_motion()
	var at := Vector2(xf.origin.x, xf.origin.z)
	var door := xf.origin - xf.basis.x * (CarModel.width(npc.car_type) * 0.5 + 0.6)
	var police := npc.is_police()
	_traffic.remove_npc(npc)
	_register_car(car)
	_peds.spawn_fleeing(Vector2(door.x, door.z), Vector2(_player.global_position.x, _player.global_position.z))
	_peds.scare(at, 16.0)
	_police.report_crime("carjack", at, 2 if police else 1)
	_hud.toast("Викрадено: %s" % CarModel.TYPE_NAMES[npc.car_type], 2.0)
	_enter(car)


func _on_car_crash(other: Node, speed: float, car: Car) -> void:
	if _police == null or car != _car or _state != State.IN_CAR:
		return
	if not (other is PoliceCar or (other is NpcCar and (other as NpcCar).is_police())):
		return
	# only when you drive into them, not when a cruiser boxes you in
	var mine := car._prev_vel.length()
	var theirs := (other as RigidBody3D).linear_velocity.length() if other is RigidBody3D else (other as NpcCar).speed
	if mine > 5.0 and mine > theirs:
		_police.report_crime("ram_police", Vector2(car.global_position.x, car.global_position.z))


func _on_ped_hit(pos: Vector2, by_player: bool) -> void:
	_peds.scare(pos, 18.0)
	if by_player:
		_police.report_crime("ped", pos)


func _on_busted() -> void:
	var fine := 100 + 150 * _police.stars
	var taken := _mission.charge(fine) if _mission != null else 0
	if _mission != null and _mission.state == MissionManager.State.POLICE_CHASE:
		_mission.busted_flag = true
	_police.clear()
	if _state == State.IN_CAR:
		_car.driven = false
	_reset_actors()
	_hud.big_message("ЗААРЕШТОВАНО", Color(1.0, 0.25, 0.2), 3.0)
	_hud.toast("Штраф: $%d" % taken, 3.5)


## Lakes and rivers: wading slows you down and you drown after 6 s; a car that drives in stalls, and
## after ~2 s the driver is thrown out and the car is written off.
func _check_water(delta: float, a: Node3D) -> void:
	var wet := _loader.water_at(Vector2(a.global_position.x, a.global_position.z))
	if not wet:
		if _water_time > 0.0:
			_player.speed_scale = 1.0
		_water_time = 0.0
		return
	_water_time += delta
	if _state == State.IN_CAR:
		_car.flooded = true
		if _water_time > 2.0:
			_car.sink()
			_on_interact()                # climb out (a wrecked car may be left at any speed)
			_hud.toast("Машина потонула!", 3.0)
			_water_time = 0.0
		return
	_player.speed_scale = 0.5
	if _water_time > 0.5 and _water_time - delta <= 0.5:
		_hud.toast("Ви у воді — вибирайтеся на берег!", 3.0)
	if _water_time > 6.0 and _player.health > 0.0:
		_drowning = true
		_player.hurt(Player.MAX_HEALTH * 2.0)


## Past the edge of the mapped area there is no ground: put the player back where there was some.
func _fell_off_map() -> void:
	_hud.toast("Межа карти — повертаємо назад", 2.5)
	var p := _safe_pos if _safe_pos != Vector3.ZERO else _spawn_car.origin
	var from_car := _state == State.IN_CAR
	_loader.ensure_loaded_at(p)
	if from_car:
		_car.global_transform = Transform3D(Basis(Vector3.UP, _car.heading() + PI), p + Vector3(0, 1.0, 0))
		_car.linear_velocity = Vector3.ZERO
		_car.angular_velocity = Vector3.ZERO
		_car.reset_motion()
	else:
		_player.global_position = p + Vector3(0, 0.4, 0)
		_player.velocity = Vector3.ZERO


## Driver injuries from hard knocks.
func _on_car_impact(dv: float, car: Car) -> void:
	if car == _car and _state == State.IN_CAR and dv > 9.0:
		_player.hurt((dv - 9.0) * 4.0)


## A car blew up at `pos` (`car` null for police cruisers).
func _on_explosion(pos: Vector3, car: Car) -> void:
	var p2 := Vector2(pos.x, pos.z)
	if car != null and car == _car and _state == State.IN_CAR:
		_player.hurt(Player.MAX_HEALTH * 2.0)
	elif _state == State.ON_FOOT:
		var d := _player.global_position.distance_to(pos)
		if d < 8.0:
			var away := (_player.global_position - pos).normalized()
			_player.hurt(90.0 * (1.0 - d / 8.0), away * 9.0 + Vector3.UP * 4.0)
	var bodies: Array[Car] = []
	bodies.append_array(_cars)
	if _police != null:
		bodies.append_array(_police.cops)
	for c in bodies:
		var d := c.global_position.distance_to(pos)
		if c != car and d < 9.0:
			c.apply_central_impulse(((c.global_position - pos).normalized() + Vector3.UP * 0.6) * c.mass * 5.0 * (1.0 - d / 9.0))
			c.take_damage(300.0 * (1.0 - d / 9.0))
	if _peds != null:
		_peds.knock_area(p2, 6.0)


## On foot: a moving car (traffic, police, any parked car rolling) runs into the player.
func _check_run_over() -> void:
	if _hit_cd > 0.0:
		return
	var pp := _player.global_position
	var movers: Array = []
	for n in _traffic.npcs:
		var f := n.forward2()
		movers.append([n, Vector3(f.x, 0.0, f.y) * n.speed])
	for c in _cars:
		movers.append([c, c.linear_velocity])
	if _police != null:
		for c in _police.cops:
			movers.append([c, c.linear_velocity])
	for m in movers:
		var body: Node3D = m[0]
		var v: Vector3 = m[1]
		if v.length() < 4.0 or body.global_position.distance_to(pp) > 6.0:
			continue
		var local := body.global_transform.affine_inverse() * pp
		var t: int = body.car_type
		if absf(local.x) < CarModel.width(t) * 0.5 + 0.45 and absf(local.z) < CarModel.length(t) * 0.5 + 0.45:
			_hit_cd = 1.0
			_player.hurt(v.length() * 3.5, v * 0.6 + Vector3.UP * 4.0)
			return


## Entering a repair shop (by car), pharmacy or hospital (on foot).
func _check_services(at: Vector2) -> void:
	var idx := _services.place_at(at, _state == State.IN_CAR)
	if idx == _last_place:
		return
	_last_place = idx
	if idx < 0 or _mission == null:
		return
	var kind: int = _services.places[idx]["kind"]
	match kind:
		ServiceManager.REPAIR:
			_use_repair()
		ServiceManager.PHARMACY:
			_use_heal(_services.label(idx), 20, 50.0)
		ServiceManager.HOSPITAL:
			_use_heal(_services.label(idx), 50, Player.MAX_HEALTH)


func _use_repair() -> void:
	if _car.wrecked or _car.burning:
		_hud.toast("Цю машину вже не врятувати", 2.5)
		return
	var dmg := 1.0 - _car.health / Car.MAX_HEALTH
	var respray := _police.stars > 0 and _police.stars <= 2 and _police.since_seen > 1.0
	if _police.stars >= 3:
		_hud.toast("Забагато зірок — тут не перефарбують", 2.5)
	if dmg < 0.01 and not respray:
		_hud.toast("СТО: машина в порядку", 2.0)
		return
	var cost := (20 + int(dmg * 230.0) if dmg >= 0.01 else 0) + (100 if respray else 0)
	if _mission.money < cost:
		_hud.toast("Не вистачає грошей: потрібно $%d" % cost, 2.5)
		return
	_mission.charge(cost)
	_car.repair()
	if respray:
		var col := _car.color
		while col.is_equal_approx(_car.color):
			col = CarModel.PALETTE[randi() % CarModel.PALETTE.size()]
		_car.repaint(col)
		_police.set_stars(0)
		_hud.big_message("ПЕРЕФАРБОВАНО", Color(0.4, 0.9, 1.0), 2.0)
		_hud.toast("Розшук знято. Ремонт і фарба: −$%d" % cost, 3.0)
	else:
		_hud.toast("Відремонтовано: −$%d" % cost, 2.5)


func _use_heal(place: String, cost: int, amount: float) -> void:
	if _player.health >= Player.MAX_HEALTH - 0.5:
		_hud.toast("%s: ви здорові" % place, 2.0)
		return
	if _mission.money < cost:
		_hud.toast("Не вистачає грошей: потрібно $%d" % cost, 2.5)
		return
	_mission.charge(cost)
	_player.heal(amount)
	_hud.toast("%s: лікування −$%d" % [place, cost], 2.5)


## Health ran out: hospital bill, stars and mission gone, wake up at the nearest hospital.
func _on_wasted() -> void:
	var where := Vector2(_player.global_position.x, _player.global_position.z)
	if _state == State.IN_CAR:
		where = Vector2(_car.global_position.x, _car.global_position.z)
		_car.driven = false
	var drowned := _drowning
	_drowning = false
	_water_time = 0.0
	_player.speed_scale = 1.0
	var bill := _mission.charge(100) if _mission != null else 0
	if _mission != null:
		_mission.fail_active("Ви загинули — місію провалено")
	if _police != null:
		_police.clear()
	_player.heal(Player.MAX_HEALTH)
	var h := _services.nearest(ServiceManager.HOSPITAL, where) if _services != null else -1
	if h < 0:
		_reset_actors()
	else:
		var pos: Vector2 = _services.places[h]["pos"]
		_state = State.ON_FOOT
		_player.set_active(true)
		_player.global_position = Vector3(pos.x, Terrain.height(pos.x, pos.y) + 0.6, pos.y)
		_player.velocity = Vector3.ZERO
		_loader.target = _player
		_loader.ensure_loaded_at(_player.global_position)
		_cam.set_context(true)
	_last_place = -2      # don't charge for the hospital you wake up in
	_hud.big_message("ВИ ВТОПИЛИСЯ" if drowned else "ВИ ЗАГИНУЛИ", Color(0.85, 0.1, 0.1), 3.0)
	_hud.toast("Рахунок з лікарні: $%d" % bill, 3.5)


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if _player == null:
		return
	if Input.is_action_just_pressed("map"):
		_open_map()
	if Input.is_action_just_pressed("interact"):
		_on_interact()
	if Input.is_action_just_pressed("cam_next"):
		_cam.cycle_mode()
	_player.visible = _state == State.ON_FOOT and _cam.mode != 2
	if _traffic != null:
		_traffic.reference = _loader.target
		_traffic.player_on_foot = _state == State.ON_FOOT
	if _peds != null:
		_peds.reference = _loader.target
	if _police != null:
		_hud.stars.set_state(_police.stars, _police.escaping())
	if Input.is_action_just_pressed("time_skip"):
		_daynight.advance(3.0)
	if Input.is_action_just_pressed("tune"):
		_open_shop()
	if Input.is_action_just_pressed("radio"):
		_next_station()
	_radio.set_listening(_state == State.IN_CAR)
	_save_timer -= delta
	if _save_timer <= 0.0:
		_save_timer = AUTOSAVE_EVERY
		_autosave()
	_map_timer -= delta
	if _map_timer <= 0.0:
		_map_timer = 0.066
		var act: Node3D = _player if _state == State.ON_FOOT else _car
		var heading := _player.facing() if _state == State.ON_FOOT else _car.heading()
		var radius := 120.0 + 100.0 * clampf(_car.speed_kmh() / 90.0, 0.0, 1.0) * (1.0 if _state == State.IN_CAR else 0.0)
		var blips: Array[Dictionary] = _mission.blips() if _mission != null else []
		if _police != null:
			blips.append_array(_police.blips())
		if _services != null:
			blips.append_array(_services.blips(Vector2(act.global_position.x, act.global_position.z)))
		var route_pts := _navigator.route_ahead(radius * 1.6) if _navigator != null and _navigator.active else PackedVector2Array()
		_hud.minimap.update_view(Vector2(act.global_position.x, act.global_position.z), _cam.yaw, heading, radius, blips, route_pts)
		_hud.set_clock(_daynight.clock_text())

	_hud_timer -= delta
	if _hud_timer > 0.0:
		return
	_hud_timer = 0.2
	var active: Node3D = _player if _state == State.ON_FOOT else _car
	var target: Variant = _interact_target() if _state == State.ON_FOOT else null
	var can_exit := _car.linear_velocity.length() <= MAX_EXIT_SPEED or _car.burning or _car.wrecked
	_hud.bars.set_values(_player.health / Player.MAX_HEALTH, _car.health / Car.MAX_HEALTH if _state == State.IN_CAR else -1.0)
	_hud.set_context(_state == State.IN_CAR,
		(_state == State.ON_FOOT and target != null) or (_state == State.IN_CAR and can_exit),
		target is NpcCar, _can_tune())
	var npc_n := _traffic.npc_count() if _traffic != null else 0
	_hud.update_info("%d FPS  |  машин %d  |  x %.0f z %.0f  |  висота %.0f м" % [
		Engine.get_frames_per_second(), npc_n, active.global_position.x, active.global_position.z, active.global_position.y],
		_loader.street_at(active.global_position), _car.speed_kmh())

	if _navigator != null and _navigator.active:
		var guidance := _navigator.guidance()
		_hud.set_navigation(guidance["next_turn"], int(guidance["distance_to_turn"]), int(_navigator.distance_remaining()))
	else:
		_hud.set_navigation("", 0)


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var move := _hud.get_move()
	var a: Node3D = _player if _state == State.ON_FOOT else _car
	if _mission != null:
		_mission.actor_pos = Vector2(a.global_position.x, a.global_position.z)
		_mission.in_car = _state == State.IN_CAR
	if _police != null:
		_police.target = a
		_police.target_on_foot = _state == State.ON_FOOT
		var obstacles: Array[Node3D] = []
		obstacles.append_array(_cars)
		obstacles.append_array(_police.cops)
		_traffic.obstacles = obstacles
		var danger: Array[Dictionary] = []
		if _state == State.IN_CAR:
			danger.append({"node": _car, "by_player": true})
		for c in _police.cops:
			danger.append({"node": c, "by_player": false})
		_peds.danger = danger
	if _places_mgr != null:
		_places_mgr.reference = a
	if _services != null:
		_services.reference = a
		_check_services(Vector2(a.global_position.x, a.global_position.z))
	_check_water(delta, a)
	_hit_cd -= delta
	if _state == State.ON_FOOT and _traffic != null:
		_check_run_over()
	_safe_timer -= delta
	if _safe_timer <= 0.0 and not _below_ground(a.global_position, 0.5) and _loader.has_ground(a.global_position):
		_safe_timer = 1.0
		_safe_pos = a.global_position
	_hold_parked_cars()
	if _state == State.ON_FOOT:
		_player.move_input = move
		_player.cam_yaw = _cam.yaw
		_cam.look_input = _hud.get_look()
		_cam.follow(delta, _player.global_position, _cam.yaw)
		if _below_ground(_player.global_position, 8.0):
			_fell_off_map()
	else:
		_car.steer_in = _hud.get_steer()
		_car.throttle = _hud.get_throttle()
		_car.brake_in = _hud.get_brake()
		_cam.look_input = Vector2.ZERO
		_cam.follow(delta, _car.global_position, _car.heading())
		if _below_ground(_car.global_position, 8.0):
			_fell_off_map()

	_update_navigation(delta, a)


func _setup_environment() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_light_color = Color(0.72, 0.78, 0.86)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = false   # shadows are too costly for the mobile target
	add_child(_sun)


func _fmt_dist(m: float) -> String:
	return ("%.1f км" % (m / 1000.0)) if m >= 1000.0 else ("%d м" % int(m))


## Waypoint from the map: plan a route from where the player is (on foot or by car).
func set_navigation_destination(world_pos: Vector2, label := "") -> void:
	if _navigator == null:
		return
	var a: Node3D = _player if _state == State.ON_FOOT else _car
	if _navigator.plan_to(a.global_position, Vector3(world_pos.x, 0.0, world_pos.y)):
		_route_label = label
		var text := "маршрут %s" % _fmt_dist(_navigator.length())
		_hud.map.set_route(_navigator.route_ahead(1.0e6), text)
		_hud.toast("%s: %s" % [label if label != "" else "Мітка", _fmt_dist(_navigator.length())], 2.5)
		_route_timer = 0.0
	else:
		_hud.toast("Маршрут не знайдено", 2.0)


func _cancel_route() -> void:
	if _navigator != null:
		_navigator.clear()
	_route_line.clear()
	_route_label = ""


func _open_map() -> void:
	if _player == null or _hud.map.visible:
		return
	var a: Node3D = _player if _state == State.ON_FOOT else _car
	var heading := _player.facing() if _state == State.ON_FOOT else _car.heading()
	var blips: Array[Dictionary] = _mission.blips() if _mission != null else []
	if _services != null:
		blips.append_array(_services.blips(Vector2(a.global_position.x, a.global_position.z)))
	var navigating := _navigator != null and _navigator.active
	var route_pts := _navigator.route_ahead(1.0e6) if navigating else PackedVector2Array()
	_hud.map.open(Vector2(a.global_position.x, a.global_position.z), heading, blips, route_pts,
		_navigator.dest if navigating else Vector2.ZERO, _route_label, navigating,
		("маршрут %s" % _fmt_dist(_navigator.distance_remaining())) if navigating else "")
	get_tree().paused = true


func _update_navigation(delta: float, a: Node3D) -> void:
	if _navigator == null or not _navigator.active:
		return
	var pos := Vector2(a.global_position.x, a.global_position.z)
	match _navigator.update(pos, delta):
		"arrived":
			_hud.toast("Ви на місці%s" % ((": " + _route_label) if _route_label != "" else "!"), 3.0)
			_cancel_route()
		"off":
			if _navigator.plan_from(pos, _navigator.dest):
				_hud.toast("Маршрут перебудовано", 2.0)
			else:
				_cancel_route()
	_route_timer -= delta
	if _route_timer <= 0.0 and _navigator.active:
		_route_timer = 0.4
		_route_line.show_route(_navigator.route_ahead(260.0), _navigator.route_ahead_z(260.0))


## The radio button / R: the next station (then off), only while you sit in a car.
func _next_station() -> void:
	if _state != State.IN_CAR or _player == null:
		return
	_radio.next()
	SaveData.set_setting("radio", _radio.station)
	_hud.toast("Радіо: %s" % _radio.station_name(_radio.station), 2.5)


func _apply_volume(v: float) -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(v, 0.0, 1.0)) if v > 0.001 else -80.0)


func _setup_inputs() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"interact": KEY_F, "cam_next": KEY_C, "time_skip": KEY_T, "map": KEY_M, "tune": KEY_U, "radio": KEY_R,
	}
	for action: String in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
