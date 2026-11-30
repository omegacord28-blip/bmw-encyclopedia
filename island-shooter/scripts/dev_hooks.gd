class_name DevHooks
extends Node
## Developer-only automation (screenshots / headless behaviour tests) driven by environment variables.
## ISLAND_SHOT=file.png  ISLAND_POS="x,y,z,yaw,pitch"  ISLAND_TOD=hour  ISLAND_HOLD=1  ISLAND_WEAPON=id
## ISLAND_FIRE=1  ISLAND_ENTER=boat|jeep  ISLAND_DRIVE=1  ISLAND_AITEST=1  ISLAND_VTEST=1

var m: Node3D
var _f: int = 0
var _hold := Vector3.ZERO

func _process(_d: float) -> void:
	_f += 1
	var player: Player = m.player
	var world: IslandWorld = m.world
	if OS.get_environment("ISLAND_AITEST") != "":
		_ai(player, world)
		return
	if OS.get_environment("ISLAND_VTEST") != "":
		_veh(player, world)
		return
	if OS.get_environment("ISLAND_SHOPTEST") != "":
		if _f == 5:
			print("SHOP start: slots=", player.weapons.slots, " mods=", player.weapons.mods.keys(), " hp=", player.health, "/", player.max_health, " armor=", player.armor, " grenades=", player.weapons.grenades, " money=", Game.money)
			player.weapons._select(2)
			var am: Dictionary = player.weapons.ammo["rifle"]
			am["mag"] = 5
			player.weapons.start_reload()
			print("SHOP reload time=", snappedf(player.weapons.reload_left, 0.01), " (base 2.0)")
			var e: Enemy = get_tree().get_nodes_in_group("enemies")[0]
			e.take_hit(9999.0, e.global_position + Vector3(0, 1.7, 0), Vector3.ZERO, true, "rifle")
			print("SHOP after headshot kill: money=", Game.money, " earned=", Game.earned_this_mission)
			print("SHOP noise mult=", Shop.noise_mult())
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_HTEST") != "":
		var hs := get_tree().get_nodes_in_group("enemy_boats").filter(func(n): return n is Helicopter)
		if _f == 5:
			player.global_position = Vector3(300, 0, 0)
			player.global_position = Vector3(40, (m.world as IslandWorld).get_height(40, 300) + 1.0, 300)
			_hold = player.global_position
			m.mission.spawn_heli()
			player.weapons.give_weapon("rpg", 6)
		if _hold != Vector3.ZERO:
			player.global_position = _hold
			player.velocity = Vector3.ZERO
		var h: Helicopter = hs[0] if not hs.is_empty() else null
		if _f % 120 == 0:
			print("HTEST t=", _f / 60, "s heli=", "none" if h == null else "d=%d hp=%d shots=%d losfail=%d y=%d" % [int(h.global_position.distance_to(player.global_position)), int(h.hp), h.shots, h.los_fail, int(h.global_position.y - player.global_position.y)], " player_hp=", int(player.health), " ach=", Game.ach.has("heli"))
		if h and _f >= 900 and _f % 90 == 0 and player.weapons.cooldown <= 0.0 and player.weapons.reload_left <= 0.0:
			# aim at the helicopter (lead a little) and fire a rocket
			var tgt := h.global_position + h.velocity * (h.global_position.distance_to(player.global_position) / 70.0)
			var to := tgt - player.cam.global_position
			player.rotation.y = atan2(-to.x, -to.z)
			player.pitch = atan2(to.y, Vector2(to.x, to.z).length())
			player.head.rotation.x = player.pitch
			player.weapons._shoot()
		if _f == 2400:
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_M3LIVE") != "":
		var mi: Mission = m.mission
		if mi._prep > 1.0 and mi.stage == 0:
			mi._prep = 0.5
		if _f % 300 == 0 and not mi.wave.is_empty():
			var ds := []
			for e in mi.wave:
				if is_instance_valid(e) and e is Enemy and not e.dead:
					ds.append(int(e.global_position.distance_to(player.global_position)))
			print("M3LIVE t=", _f / 60, "s stage=", mi.stage, " dists=", ds, " hp=", int(player.health), " armor=", int(player.armor))
		if _f == 2700:
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_M3TEST") != "":
		var mi: Mission = m.mission
		if _f == 3:
			var ve := 0
			for e in get_tree().get_nodes_in_group("enemies"):
				if (e as Node3D).global_position.distance_to(Game.poi["village"]) < 50.0:
					ve += 1
			print("M3 start: mission=", Game.mission_id, " stage=", mi.stage, " tod=", snappedf(world.tod, 0.1), " rain=", (m.get_node("Weather") as Weather)._target, " village_enemies=", ve, " slots=", player.weapons.slots)
		if mi._prep > 1.0:
			mi._prep = 0.5
		if _f % 30 == 0 and mi.stage >= 1 and mi.stage <= 3 and not mi._between and not mi.wave.is_empty():
			print("M3 wave ", mi.stage, " size=", mi.wave.size(), " alive=", mi._alive_wave(), " side='", m.hud.side_text, "'")
			for e in mi.wave:
				if is_instance_valid(e):
					if e is Enemy:
						e.take_hit(9999.0, e.global_position, Vector3.ZERO, false, "test")
					elif e is PatrolJeep:
						e.seat.blow_up()
		if mi.stage == 4 and _f % 30 == 0:
			print("M3 evac stage, save stage=", Game.read_save().get("stage"))
			player.global_position = Game.poi["jetty"] + Vector3(8, 1.4, 0)
		if mi.finished:
			print("M3 finished=true ach_defender=", Game.ach.has("defender"))
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_M2TEST") != "":
		var mi: Mission = m.mission
		var hs: Hostage = mi.hostage
		var reloaded := Game.has_meta("m2reloaded")
		if _f == 5:
			print("M2 start: mission=", Game.mission_id, " stage=", mi.stage, " tod=", snappedf(world.tod, 0.1), " pos=", player.global_position.snapped(Vector3.ONE), " reloaded=", reloaded, " cage_open=", mi.cage.opened, " hostage_follow=", hs.following)
			if reloaded:
				player.global_position = Game.poi["jetty"] + Vector3(8, 1.4, 0)
		if reloaded:
			if _f == 60:
				print("M2 after reload: hostage dist=", int(hs.global_position.distance_to(player.global_position)), " finished=", mi.finished)
				get_tree().quit()
			return
		if _f == 10:
			player.global_position = mi.cage.global_position + Vector3(0, 0.5, 4)
			mi.cage.interact(player)
		if _f == 20:
			print("M2 cage opened: stage=", mi.stage, " follow=", hs.following)
			player.global_position = Game.poi["village"] + Vector3(0, 1.0, 10)
		if _f == 120:
			print("M2 at village: hostage d_village=", int(hs.global_position.distance_to(Game.poi["village"])), " stage=", mi.stage)
			for b in get_tree().get_nodes_in_group("fuel_depot"):
				b.take_hit(999.0, Vector3.ZERO, Vector3.ZERO, false, "test")
		if _f == 200:
			print("M2 depot: left=", get_tree().get_nodes_in_group("fuel_depot").size(), " stage=", mi.stage)
			mi.save_game("test")
			Game.set_meta("m2reloaded", true)
			Game.pending_load = Game.read_save()
			print("M2 save mission=", Game.pending_load.get("mission"), " stage=", Game.pending_load.get("stage"))
			get_tree().reload_current_scene()
		return
	if OS.get_environment("ISLAND_JTEST") != "":
		var pj: PatrolJeep = m.get_node("PatrolJeep")
		if _f == 2 and OS.get_environment("ISLAND_ENGAGE") != "":
			_hold = pj.global_position + Vector3(25, 3, 25)
			_hold.y = (m.world as IslandWorld).get_height(_hold.x, _hold.z) + 1.0
		elif _f == 2:
			print("JTEST route points=", pj.route.size(), " start=", pj.global_position.snapped(Vector3.ONE))
			player.global_position = Vector3(300, 60, 0)
			_hold = player.global_position
		player.global_position = _hold
		if _f % 180 == 0:
			print("JTEST t=", _f / 60, "s hp=", player.health, " alerted=", pj.alerted, " see=", pj._can_see, " pos=", pj.global_position.snapped(Vector3.ONE), " v=", snappedf(pj.linear_velocity.length(), 0.1), " wp=", pj._i, " up=", snappedf(pj.global_transform.basis.y.y, 0.01), " road_d=", snappedf((m.world as IslandWorld).road_dist_at(pj.global_position.x, pj.global_position.z), 0.1))
		if _f == 3600:
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_PTEST") != "":
		var boat: Boat = m.boats[0]
		if _f == 5:
			boat.seat.enter(player)
			m.mission.stage = 3
			m.mission._advance(4)
			Ctl.touch_move = Vector2(0, 0.6)
		if _f % 120 == 0:
			var info := []
			for pb in get_tree().get_nodes_in_group("enemy_boats"):
				info.append("%s d=%d hp=%d al=%s" % [pb.name, int(pb.global_position.distance_to(boat.global_position)), int(pb.seat.hp), pb.alerted])
			print("PTEST t=", _f, " boat=", boat.global_position.snapped(Vector3.ONE), " boat_hp=", int(boat.seat.hp), " hp=", player.health, " ", info)
		if _f == 500:
			for pb in get_tree().get_nodes_in_group("enemy_boats"):
				pb.take_hit(999.0, pb.global_position, Vector3.ZERO, false, "test")
			print("PTEST kills=", Game.kills, " enemy boats left=", get_tree().get_nodes_in_group("enemy_boats").size())
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_NTEST") != "":
		if _f == 10:
			var roles := {}
			for e in get_tree().get_nodes_in_group("enemies"):
				roles[e.role] = roles.get(e.role, 0) + 1
			print("NTEST roles=", roles)
			var en: Enemy = null
			for e in get_tree().get_nodes_in_group("enemies"):
				if e.role == "soldier":
					en = e
					break
			player.global_position = en.global_position + Vector3(0, 0.5, 18)
			en.last_known = player.global_position
			Enemy._last_nade_ms = -100000
			var before := get_tree().get_nodes_in_group("damageable").size()
			for i in 6:
				en._nade_cd = 0.0
				en._try_grenade(player)
			var nades := 0
			for c in m.get_children():
				if c is Grenade:
					nades += 1
			print("NTEST enemy grenades thrown=", nades)
			player.weapons.give_weapon("rifle", 90)
			print("NTEST mods: ", player.weapons.add_mod("suppressor"), " | ", player.weapons.add_mod("extmag"), " | ", player.weapons.add_mod("scope"))
			var cd := player.weapons.current_def()
			print("NTEST rifle def: name=", cd["name"], " mag=", cd["mag"], " noise=", cd["noise"], " ads=", cd["ads_fov"])
			var hv: Enemy = null
			for e in get_tree().get_nodes_in_group("enemies"):
				if e.role == "heavy":
					hv = e
			print("NTEST heavy hp=", hv.health, " head_mult=", hv.head_multiplier())
		if _f == 260:
			print("NTEST after fuse: player hp=", player.health, " grenades left=", m.get_children().filter(func(c): return c is Grenade).size())
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_STEST") != "":
		if _f == 5:
			var n := 0
			for mast in get_tree().get_nodes_in_group("damageable"):
				if mast is RadioMast:
					n += 1
					mast.take_hit(999.0, Vector3.ZERO, Vector3.ZERO, false, "test")
			print("STEST masts found=", n)
		if _f == 20:
			print("STEST destroyed=", m.mission.masts_destroyed(), " waves_left=", m.structures.director.waves_left, " side=", m.hud.side_text)
			get_tree().quit()
		return
	if OS.get_environment("ISLAND_TTEST") != "":
		_touch(player)
		return
	if OS.get_environment("ISLAND_WTEST") != "":
		if _f == 60: Ctl.touch_move = Vector2(0, 1)
		if _f % 60 == 0: print("WALK f=", _f, " pos=", player.global_position.snapped(Vector3.ONE*0.1), " vel=", player.velocity.snapped(Vector3.ONE*0.1), " floor=", player.is_on_floor(), " move=", Ctl.move)
		if _f == 300: get_tree().quit()
		return
	if OS.get_environment("ISLAND_MTEST") != "":
		_mission(player, world)
		return
	var path := OS.get_environment("ISLAND_SHOT")
	if OS.get_environment("ISLAND_HOLD") != "" and _hold != Vector3.ZERO:
		player.health = 100.0
		player.global_position = _hold
		player.velocity = Vector3.ZERO
	if OS.get_environment("ISLAND_DRIVE") != "":
		Ctl.touch_move = Vector2(0.15, 1)
	if OS.get_environment("ISLAND_HELI") != "" and _f > 1:
		for hh in get_tree().get_nodes_in_group("enemy_boats"):
			if hh is Helicopter:
				var to: Vector3 = hh.global_position - player.cam.global_position
				player.rotation.y = atan2(-to.x, -to.z) + 0.12
				player.pitch = atan2(to.y, Vector2(to.x, to.z).length())
				player.head.rotation.x = player.pitch
	if _f == 1:
		var pos := OS.get_environment("ISLAND_POS")
		if pos != "":
			var p := pos.split(",")
			player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
			player.rotation.y = deg_to_rad(float(p[3]))
			player.pitch = deg_to_rad(float(p[4]))
			player.head.rotation.x = player.pitch
			_hold = player.global_position
		var tod := OS.get_environment("ISLAND_TOD")
		if tod != "":
			world.tod = float(tod)
			Game.day_night = false
		if OS.get_environment("ISLAND_HELI") != "":
			var hh := Helicopter.new()
			m.add_child(hh)
			hh.global_position = player.global_position + Vector3(0, 30, -45)
			player.weapons.give_weapon("rpg", 4)
		if OS.get_environment("ISLAND_RAIN") != "":
			var wt: Weather = m.get_node("Weather")
			wt.rain = 1.0
			wt._target = 1.0
			wt._timer = 9999.0
		if OS.get_environment("ISLAND_LIGHT") != "":
			player.light.visible = true
		if OS.get_environment("ISLAND_MAP") != "":
			Game.hud.map_open = true
		var w := OS.get_environment("ISLAND_WEAPON")
		if w != "":
			player.weapons.give_weapon(w, 60)
		if OS.get_environment("ISLAND_STAGE") != "":
			m.mission._advance(int(OS.get_environment("ISLAND_STAGE")))
		match OS.get_environment("ISLAND_ENTER"):
			"boat": m.boats[0].seat.enter(player)
			"jeep": m.jeeps[0].seat.enter(player)
	if _f == 60 and OS.get_environment("ISLAND_FIRE") != "":
		Ctl.held["fire"] = true
	if _f == 70:
		Ctl.held["fire"] = false
	if _f == 85 and path != "":
		print("STATS draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " objects=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	if _f % 10 == 0 and OS.get_environment("ISLAND_TRACE") != "":
		print("TRACE f=", _f, " t=", Time.get_ticks_msec(), " fps=", Engine.get_frames_per_second(), " hp=", player.health, " nades=", m.get_children().filter(func(c): return c is Grenade).size(), " lights=", m.find_children("*", "OmniLight3D", true, false).size())
	if OS.get_environment("ISLAND_POSE") != "" and _f >= 60:
		var i := 0
		for e in get_tree().get_nodes_in_group("enemies"):
			if (e as Node3D).global_position.distance_to(player.global_position) < 40.0:
				if e.role == "officer":
					e._gesture_t = 0.7
				elif i % 2 == 0:
					e._kneel_t = 5.0
				i += 1
	if OS.get_environment("ISLAND_RELOAD") != "" and _f == 85:
		player.weapons.reload_left = 0.0
		var am: Dictionary = player.weapons.ammo[player.weapons.current_id()]
		am["mag"] = 3
		player.weapons.start_reload()
		player.weapons.reload_left = player.weapons.current_def()["reload"] * 0.62
	if _f == 90 and path != "":
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()

func _ai(player: Player, world: IslandWorld) -> void:
	if _f == 1:
		var cx: float = world.sites["camp_b"]["x"]
		var cz: float = world.sites["camp_b"]["z"]
		player.global_position = Vector3(cx + 6.0, world.get_height(cx + 6.0, cz + 30.0) + 1.0, cz + 30.0)
		_hold = player.global_position
		Game.day_night = false
		world.tod = 12.0
	if _f < 400:
		player.global_position = _hold
		player.velocity = Vector3.ZERO
	if _f == 150:
		Game.noise.emit(player.global_position, 85.0, "shot")
	if _f == 400:
		player.global_position = Vector3(300, 60, 0)
	if _f % 100 == 0:
		var counts := {}
		for e in get_tree().get_nodes_in_group("enemies"):
			var en := e as Enemy
			if en.global_position.distance_to(player.global_position) < 90.0:
				var key := "%d/t%d" % [en.state, en.tactic]
				counts[key] = counts.get(key, 0) + 1
		print("AI t=", _f, " states=", counts, " hp=", player.health)
	if _f == 900:
		get_tree().quit()

func _veh(player: Player, world: IslandWorld) -> void:
	Game.day_night = false
	var jeep: Jeep = m.jeeps[0]
	var boat: Boat = m.boats[0]
	if _f == 1:
		player.global_position = jeep.global_position + Vector3(-2.5, 1.0, 0)
	if _f == 120:
		jeep.global_position = Vector3(-120, world.get_height(-120, 200) + 1.5, 200)
		jeep.seat.enter(player)
		Ctl.touch_move = Vector2(0, 1)
	if _f > 120 and _f < 480 and _f % 30 == 0:
		print("JEEP t=", _f, " ai=", jeep.ai, " eng=", int(jeep.engine_force), " pos=", jeep.global_position.snapped(Vector3.ONE), " speed=", snappedf(jeep.linear_velocity.length(), 0.1), " up=", snappedf(jeep.global_transform.basis.y.y, 0.01))
	if _f == 500:
		Ctl.touch_move = Vector2.ZERO
		jeep.seat.exit()
		player.global_position = boat.global_position + Vector3(-2.5, 1.0, 0)
	if _f == 540:
		boat.seat.enter(player)
		Ctl.touch_move = Vector2(0, 1)
	if _f > 540 and _f % 120 == 0:
		print("BOAT t=", _f, " speed=", snappedf(boat.linear_velocity.length(), 0.1), " y=", snappedf(boat.global_position.y, 0.01))
	if _f == 900:
		get_tree().quit()

func _mission(player: Player, world: IslandWorld) -> void:
	Game.day_night = false
	var reloaded := Game.has_meta("reloaded")
	if reloaded:
		if _f == 30:
			print("MISSION after reload: stage=", m.mission.stage, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " hp=", player.health, " weapons=", player.weapons.slots, " killed=", Game.killed.size(), " kills=", Game.kills)
			# capture the base through the real event, then run to the boat and win
			Game.mission_event.emit("base_captured")
		if _f == 40:
			print("MISSION stage after capture=", m.mission.stage, " flag/terminal ok")
			m.boats[0].seat.enter(player)
		if _f == 60:
			print("MISSION stage in boat=", m.mission.stage)
			m.boats[0].global_position = m.mission.extract_pos + Vector3(0, 0.5, 0)
		if _f == 140:
			print("MISSION finished=", m.mission.finished, " stage=", m.mission.stage)
			get_tree().quit()
		return
	if _f == 5:
		player.weapons.give_weapon("rifle", 90)
		Game.killed["e001"] = true
		Game.kills = 3
		player.health = 77.0
		m.mission.stage = 1
		Game.checkpoint_reached.emit("village", player.global_position)
	if _f == 15:
		print("SAVE exists=", Game.has_save(), " keys=", Game.read_save().keys())
		Game.set_meta("reloaded", true)
		Game.pending_load = Game.read_save()
		get_tree().reload_current_scene()

func _ev_touch(idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)

func _ev_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)

func _touch(player: Player) -> void:
	var vs := get_viewport().get_visible_rect().size
	if _f == 30:
		print("TOUCH viewport=", vs, " hud_touch_vs=", Game.hud.touch._vs)
		_ev_touch(0, Vector2(190, vs.y - 170), true)
	if _f == 34:
		_ev_drag(0, Vector2(190, vs.y - 260), Vector2(0, -90))
	if _f == 36:
		# fire button (bottom-right) with a second finger, plus look swipe
		_ev_touch(1, Vector2(vs.x - 150, vs.y - 150), true)
	if _f == 40:
		_ev_touch(2, Vector2(vs.x * 0.7, vs.y * 0.4), true)
		_ev_drag(2, Vector2(vs.x * 0.7 + 60, vs.y * 0.4), Vector2(60, 0))
	if _f == 90:
		print("TOUCH move=", Ctl.touch_move, " fire=", Ctl.held["fire"], " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " yaw=", snappedf(player.rotation.y, 0.01), " ammo=", player.weapons.info()["mag"])
		_ev_touch(1, Vector2(vs.x - 150, vs.y - 150), false)
		_ev_touch(0, Vector2(190, vs.y - 260), false)
	if _f == 100:
		print("TOUCH released: move=", Ctl.touch_move, " fire=", Ctl.held["fire"])
		get_tree().quit()
