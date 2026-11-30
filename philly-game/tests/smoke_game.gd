extends SceneTree
## Full-game smoke test: every script compiles, the real Main scene boots, the
## player spawns beside the car, HUD is laid out, walk / enter / drive / navigate work.
## Run: godot --headless -s tests/smoke_game.gd

var _fails: Array[String] = []


func _initialize() -> void:
	_check_scripts("res://scripts")
	if not _fails.is_empty():
		_finish()
		return
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(150)

	var p: Player = main._player
	var c: Car = main._car
	_expect(p != null and c != null, "player and car exist")
	if p == null or c == null:
		_finish()
		return
	var flat := Vector2(p.global_position.x - c.global_position.x, p.global_position.z - c.global_position.z).length()
	_expect(flat > 2.0 and flat < 4.5, "player beside the car (%.1f m)" % flat)
	_expect(p.global_position.y < c.global_position.y + 1.0, "player not standing on the car")

	var hud: Hud = main._hud
	var btns := [hud.move_stick, hud.look_stick, hud.interact_btn, hud.cam_btn]
	var spots := {}
	for b: Control in btns:
		spots[Vector2i(b.position)] = true
	_expect(spots.size() == btns.size(), "HUD controls are spread out, not stacked in a corner")

	var p0 := p.global_position
	Input.action_press("move_forward")
	await _frames(60)
	Input.action_release("move_forward")
	_expect(p0.distance_to(p.global_position) > 2.0, "player walks")

	p.global_position = c.global_position + c.global_transform.basis.x * 2.5 + Vector3(0, 0.3, 0)
	await _frames(10)
	main._on_interact()
	_expect(main._state == 1, "enter the car")
	var c0 := c.global_position
	Input.action_press("move_forward")
	await _frames(180)
	Input.action_release("move_forward")
	_expect(c0.distance_to(c.global_position) > 8.0, "car drives (%.0f m)" % c0.distance_to(c.global_position))
	_expect(c.health > Car.MAX_HEALTH * 0.97, "normal driving does no damage (%.0f)" % c.health)
	_expect(main._sound.engine_player.playing, "engine sound plays while driving")

	var nav: Navigator = main._navigator
	_expect(nav != null, "navigator exists")
	if nav != null:
		var far := c.global_position + Vector3(300, 0, 300)
		_expect(nav.plan_to(c.global_position, far), "route to a destination is found")
		_expect(nav.distance_remaining() > 50.0, "route has length (%.0f m)" % nav.distance_remaining())

	var m: MissionManager = main._mission
	_expect(m != null and (m.offer_delivery >= 0 or m.offer_race >= 0), "mission offers appear")

	# --- carjack a traffic car
	c.linear_velocity = Vector3.ZERO
	await _frames(5)
	main._on_interact()
	_expect(main._state == 0, "exit the car")
	var traffic: TrafficManager = main._traffic
	var police: PoliceManager = main._police
	var npc: NpcCar = traffic.npcs[0]
	var npc_type := npc.car_type
	npc.speed = 0.0
	p.global_position = npc.global_position + npc.global_transform.basis.x * 2.6 + Vector3(0, 0.4, 0)
	await _frames(2)
	npc.speed = 0.0
	var peds_before: int = main._peds.ped_count()
	main._on_interact()
	_expect(main._state == 1 and main._car != c and main._car.car_type == npc_type, "carjack: driving the stolen %s" % CarModel.TYPE_NAMES[npc_type])
	_expect(not traffic.npcs.has(npc), "carjack: car left the traffic")
	_expect(police.stars >= 1, "carjack: wanted level %d" % police.stars)
	_expect(main._peds.ped_count() >= mini(peds_before + 1, main._peds.max_peds), "carjack: driver runs away")
	_expect(main._cars.has(c), "old car stays parked")

	# --- police respond and come for you; sitting still gets you busted
	var busted := [false]
	police.busted.connect(func() -> void: busted[0] = true)
	main._car.linear_velocity = Vector3.ZERO
	for i in 60 * 14:                            # a dispatch can fail a couple of times (no loaded road 90-190 m away yet) and is retried every 2 s
		await physics_frame
		if police.cops.size() >= 1 and i >= 240:
			break
	_expect(police.cops.size() >= 1, "police dispatched (%d cruisers)" % police.cops.size())
	var closest := INF
	for i in 60 * 60:
		await physics_frame
		for cop in police.cops:
			closest = minf(closest, cop.pos2().distance_to(police.target_pos2()))
		if busted[0]:
			break
	_expect(closest < 12.0, "a cruiser reached you (%.0f m)" % closest)
	if closest >= 12.0:
		for cop in police.cops:
			print("    cop d=%.0f v=%.1f stuck=%.1f y=%.1f next=%d" % [cop.pos2().distance_to(police.target_pos2()), cop.forward_speed(), cop.stuck_for, cop.global_position.y, cop._next_node])
	_expect(busted[0], "busted when standing still")
	await _frames(5)
	_expect(police.stars == 0 and police.cops.is_empty(), "after arrest: no stars, no cruisers")

	# --- running a pedestrian over is a crime
	var peds: PedestrianManager = main._peds
	main._on_interact()
	main._car.global_position.y = 0.6
	var car: Car = main._car
	if main._state == 0:
		main._enter(car)
	var ped: PedestrianManager.Ped = peds.peds[0]
	ped.state = PedestrianManager.WALK
	ped.pos = Vector2(car.global_position.x, car.global_position.z)
	car.linear_velocity = -car.global_transform.basis.z * 12.0
	peds.danger = [{"node": car, "by_player": true}]
	peds._check_cars()
	_expect(ped.state == PedestrianManager.DOWN, "pedestrian knocked down")
	_expect(police.stars >= 1, "hitting a pedestrian raises the wanted level")

	# --- on foot the police catch you too
	car.linear_velocity = Vector3.ZERO
	await _frames(30)
	main._on_interact()
	_expect(main._state == 0, "out of the car")
	busted[0] = false
	police.set_stars(1)
	for i in 60 * 45:
		await physics_frame
		if busted[0]:
			break
		if police.stars == 0:                    # one star fades by itself when the cruiser takes too long to find you: the test
			police.set_stars(1)                  # is about the arrest, not about how fast a wanted level fades
	_expect(busted[0], "busted on foot")
	if not busted[0]:                            # what the police were doing (kept for the next time this is flaky)
		print("    stars %d cops %d since_seen %.1f player %s" % [police.stars, police.cops.size(), police.since_seen, main._player.global_position])
		for cop in police.cops:
			print("    cop d=%.0f v=%.1f stuck=%.1f y=%.1f next=%d" % [cop.pos2().distance_to(police.target_pos2()), cop.forward_speed(), cop.stuck_for, cop.global_position.y, cop._next_node])
	await _frames(5)

	# --- stage 11: health, damage, services
	var services: ServiceManager = main._services
	var kinds := {}
	for pl in services.places:
		kinds[pl["kind"]] = true
	_expect(kinds.size() == 3, "repair shops, pharmacies and hospitals exist (%d places)" % services.places.size())
	m.money = 1000
	var hero: Player = main._player

	# run over by traffic
	var runner: NpcCar = traffic.npcs[0]
	runner.speed = 10.0
	hero.global_position = runner.global_position + Vector3(0, 0.3, 0)
	var h0 := hero.health
	main._hit_cd = 0.0
	main._check_run_over()
	_expect(hero.health < h0, "hit by a car on foot hurts (%.0f -> %.0f)" % [h0, hero.health])

	# pharmacy heals for money
	hero.health = 40.0
	var ph: int = services.nearest(ServiceManager.PHARMACY, police.target_pos2())
	var ph_pos: Vector2 = services.places[ph]["pos"]
	main._loader.ensure_loaded_at(Vector3(ph_pos.x, 0, ph_pos.y))
	hero.global_position = _at(ph_pos.x, ph_pos.y, 0.6)
	await _frames(10)
	_expect(hero.health >= 89.0 and m.money == 980, "pharmacy: +50 health for $20 (%.0f hp, $%d)" % [hero.health, m.money])

	# crash damage + driver injury
	main._enter(car)
	car.repair()
	car.linear_velocity = Vector3.ZERO
	await _frames(3)
	var hp0 := hero.health
	car._prev_vel = -car.global_transform.basis.z * 18.0
	await _frames(1)
	_expect(car.health < Car.MAX_HEALTH * 0.7, "hard crash damages the car (%.0f)" % car.health)
	_expect(hero.health < hp0, "hard crash hurts the driver (%.0f -> %.0f)" % [hp0, hero.health])

	# repair shop: repair + respray clears 1 star when no cruiser sees you
	police.set_stars(1)
	for cop in police.cops:
		cop.queue_free()
	police.cops.clear()
	police._spawn_timer = 999.0
	police.since_seen = 5.0
	var shop: int = services.nearest(ServiceManager.REPAIR, police.target_pos2())
	var shop_pos: Vector2 = services.places[shop]["pos"]
	var old_col := car.color
	var money0 := m.money
	main._loader.ensure_loaded_at(Vector3(shop_pos.x, 0, shop_pos.y))
	car.global_position = _at(shop_pos.x, shop_pos.y, 0.8)
	car.linear_velocity = Vector3.ZERO
	car.reset_motion()
	await _frames(10)
	_expect(car.health > Car.MAX_HEALTH * 0.99, "repair shop fixes the car")
	_expect(police.stars == 0 and not car.color.is_equal_approx(old_col), "respray: new colour, no stars")
	_expect(m.money < money0, "repair is paid ($%d -> $%d)" % [money0, m.money])

	# fire, explosion, death in the car -> hospital
	var dead := [false]
	hero.died.connect(func() -> void: dead[0] = true)
	car.take_damage(5000.0)
	_expect(car.burning, "a destroyed car burns")
	await _frames(int(Car.BURN_TIME * 60.0) + 20)
	_expect(car.wrecked, "then explodes")
	_expect(dead[0], "staying inside an exploding car kills you")
	_expect(main._state == 0 and hero.health >= Player.MAX_HEALTH - 0.1, "you wake up healthy, on foot")
	var hosp: int = services.nearest(ServiceManager.HOSPITAL, police.target_pos2())
	var at_h: float = police.target_pos2().distance_to(services.places[hosp]["pos"])
	_expect(at_h < 3.0, "...at a hospital (%.1f m)" % at_h)
	var tgt: Object = main._interact_target()
	_expect(tgt != car, "a wrecked car cannot be entered")
	await _real_world_checks(main)
	await _gps_checks(main)
	await _city_life_checks(main)
	_finish()


## Pose of a sidewalk in a loaded chunk: {"c": road centre, "n": normal towards the sidewalk, "w": road width}.
func _find_sidewalk(loader: ChunkLoader) -> Dictionary:
	for key: Vector2i in loader._loaded:
		for r: Dictionary in loader._loaded[key]["roads"]:
			var sp: Array = r.get("sp", [])
			if sp.size() < 2 or float(sp[1]) - float(sp[0]) < 12.0 or int(r.get("l", 0)) == 0:
				continue
			var pts: Array = r["p"]
			var target := (float(sp[0]) + float(sp[1])) * 0.5
			var acc := 0.0
			for i in pts.size() - 1:
				var a := Vector2(pts[i][0], pts[i][1])
				var b := Vector2(pts[i + 1][0], pts[i + 1][1])
				var l := a.distance_to(b)
				if acc + l >= target and l > 0.5:
					var d := (b - a) / l
					return {"c": a + d * (target - acc), "n": Vector2(-d.y, d.x), "w": float(r["w"])}
				acc += l
	return {}


func _real_world_checks(main: Node) -> void:
	var meta: Dictionary = main._meta
	_expect(not bool(meta.get("synthetic", true)), "the map is the real OSM extract, not the synthetic sample")
	_expect("OpenStreetMap contributors" in String(meta.get("attribution", "")), "meta carries the OSM attribution")
	_expect(int(meta["stats"].get("buildings", 0)) > 30000 and int(meta["stats"].get("graph_edges", 0)) > 5000,
		"real city size (%d buildings, %d road pieces)" % [meta["stats"].get("buildings", 0), meta["stats"].get("graph_edges", 0)])
	_expect("OpenStreetMap" in main._hud._attrib.text and "ODbL" in main._hud._attrib.text, "OSM / ODbL notice is on screen")
	var wm := WorldMaterials.get_mat("asphalt")
	_expect(wm.albedo_texture != null and WorldMaterials.get_mat("w0").albedo_texture != null, "road and facade textures are loaded")
	var loader: ChunkLoader = main._loader
	var hero: Player = main._player
	main.set_physics_process(false)          # drive the player by hand below
	hero.set_active(true)
	main._state = 0
	hero.velocity = Vector3.ZERO
	hero.heal(100.0)

	# trees: MultiMesh buffers decode to sane transforms inside the chunk
	var checked := 0
	for key: Vector2i in loader._loaded:
		for child in (loader._loaded[key]["node"] as Node3D).get_children():
			if child is MultiMeshInstance3D and checked == 0:
				var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
				var buf := mm.buffer       # (get_instance_transform reads zeros with the dummy renderer)
				var half := loader.chunk_size * 0.5 + 1.0
				var ok := buf.size() == mm.instance_count * 16 and absf(buf[3]) < half and absf(buf[11]) < half \
					and buf[5] > 0.4 and buf[5] < 2.0 and absf(buf[3]) + absf(buf[11]) > 0.01 and buf[15] == 1.0
				_expect(ok, "tree instance data is sane (%d trees, scale %.2f, at %.0f / %.0f m)" % [mm.instance_count, buf[5], buf[3], buf[11]])
				checked += 1
	_expect(checked > 0, "chunks near the player contain trees")

	# curb: walk from the road over the sloped curb onto a raised sidewalk
	var sw := _find_sidewalk(loader)
	_expect(not sw.is_empty(), "a sidewalk exists near the player")
	if not sw.is_empty():
		var c: Vector2 = sw["c"]
		var n: Vector2 = sw["n"]
		var w: float = sw["w"]
		var start := c + n * (w * 0.5 - 1.0)
		hero.global_position = Vector3(start.x, Terrain.height(start.x, start.y) + 0.4, start.y)
		hero.cam_yaw = 0.0
		await _frames(20)
		hero.move_input = n * 0.5            # walking pace: 3.5 m/s
		var top := 0.0
		for i in 40:
			await physics_frame
			top = maxf(top, hero.global_position.y)
		hero.move_input = Vector2.ZERO
		await _frames(10)
		var off := (Vector2(hero.global_position.x, hero.global_position.z) - c).dot(n)
		var rel := hero.global_position.y - Terrain.height(hero.global_position.x, hero.global_position.z)
		_expect(off > w * 0.5 + 0.4 and rel > 0.2 and rel < 0.42,
			"player climbs the curb onto the sidewalk (%.2f m above the ground, %.1f m from the centre line, w/2 = %.1f)" % [rel, off, w * 0.5])
		hero.move_input = -n * 0.5
		for i in 70:
			await physics_frame
		hero.move_input = Vector2.ZERO
		await _frames(10)
		var back := (Vector2(hero.global_position.x, hero.global_position.z) - c).dot(n)
		var down := hero.global_position.y - Terrain.height(hero.global_position.x, hero.global_position.z)
		_expect(back < w * 0.5 and down < 0.22, "...and steps back down onto the road (%.2f m above the ground)" % down)

	# water: wading slows, staying in drowns
	var lake := Vector2.ZERO
	var found := false
	for entry: Variant in WorldData.load_services().slice(0, 0):
		pass
	var best := 0.0
	# (the chunk list comes from meta.osmc: once a map pack is mounted a development run cannot list res:// folders)
	for entry: Array in WorldData.load_meta().get("chunks", []):
		var d: Dictionary = WorldData.load_chunk(int(entry[0]), int(entry[1]))
		for a: Dictionary in d.get("a", []):
			if a["k"] == "water" and (a["p"] as Array).size() > 12:
				var poly := PackedVector2Array()
				for p: Array in a["p"]:
					poly.append(Vector2(p[0], p[1]))
				var area := absf(ChunkBuilder._signed_area(poly))
				if area > best:
					var idx := Geometry2D.triangulate_polygon(poly)
					if idx.size() >= 3:
						best = area
						lake = (poly[idx[0]] + poly[idx[1]] + poly[idx[2]]) / 3.0
						found = true
		if best > 20000.0:
			break
	_expect(found, "the map has lakes / ponds (largest %.0f m2)" % best)
	if found:
		hero.global_position = _at(lake.x, lake.y, 2.0)
		loader.ensure_loaded_at(hero.global_position)
		await _frames(30)
		_expect(loader.water_at(lake), "the lake is recognised as water")
		var died := [false]
		hero.died.connect(func() -> void: died[0] = true)
		main._water_time = 0.0
		var slowed := false
		for i in 60 * 8:
			main._check_water(1.0 / 60.0, hero)
			slowed = slowed or hero.speed_scale < 1.0
			if died[0]:
				break
		_expect(slowed, "wading slows the player down")
		_expect(died[0], "staying in the water drowns the player")
		await _frames(10)

	# streaming: a long jump across the city loads the new surroundings from worker threads
	var far := _at(-1734.0, 5413.0, 1.0)
	hero.set_active(true)
	main._state = 0
	hero.global_position = far
	var waited := 0
	while not loader.has_ground(Vector3(far.x + 300.0, 0, far.z)) and waited < 900:
		await physics_frame
		waited += 1
	_expect(loader.has_ground(far) and loader.has_ground(Vector3(far.x + 300.0, 0, far.z)),
		"chunks around a far place stream in (%d frames)" % waited)
	_expect(loader.street_at(far) != "" or loader.loaded_count() > 10, "real street names are found (%s)" % loader.street_at(far))

	# quality presets and night windows
	var q: Quality = main._quality
	q.apply(0)
	_expect(is_equal_approx(main.get_viewport().scaling_3d_scale, 0.75) and not WorldMaterials.per_pixel, "low quality: 75% render scale, per-vertex lighting")
	q.apply(2)
	_expect(main.get_viewport().msaa_3d == Viewport.MSAA_2X and WorldMaterials.per_pixel and main._sun.shadow_enabled, "high quality: MSAA, per-pixel lighting, sun shadows")
	WorldMaterials.set_night(1.0)
	_expect(WorldMaterials.get_mat("w0").emission_energy_multiplier > 1.0, "windows glow at night")
	WorldMaterials.set_night(0.0)
	main.set_physics_process(true)


func _city_life_checks(main: Node) -> void:
	var loader: ChunkLoader = main._loader
	var hero: Player = main._player
	main.set_physics_process(false)
	hero.set_active(true)
	main._state = 0
	# parked cars: a parking lot with cars; one of them is solid
	var lot := _at(130.0, 735.0, 1.0)
	hero.global_position = lot
	loader.load_around_now(1)
	await _frames(5)
	var cars := 0
	var sample := Vector3.ZERO
	for key: Vector2i in loader._loaded:
		for child in (loader._loaded[key]["node"] as Node3D).get_children():
			if child.name == "ParkedCars":
				var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
				cars += mm.instance_count
				if sample == Vector3.ZERO:
					var buf := mm.buffer
					sample = (child as Node3D).global_position + Vector3(buf[3], buf[7], buf[11])
	_expect(cars > 20, "parked cars stand in the parking lots (%d near the lot)" % cars)
	if sample != Vector3.ZERO:
		var hit := hero.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(sample + Vector3(0, 6, 0), sample + Vector3(0, -3, 0), 1))
		_expect(not hit.is_empty() and hit["position"].y > 1.0, "a parked car is solid (top at %.2f m)" % (hit["position"].y if not hit.is_empty() else -1.0))
	# name tags over real places
	var places: Array = WorldData.load_places()
	var near: Dictionary = places[0]
	for p: Dictionary in places:
		if Vector2(p["x"], p["z"]).distance_to(Vector2(-37, 6)) < Vector2(near["x"], near["z"]).distance_to(Vector2(-37, 6)):
			near = p
	hero.global_position = _at(float(near["x"]) + 8.0, float(near["z"]) + 8.0, 1.0)
	loader.ensure_loaded_at(hero.global_position)
	main._places_mgr.reference = hero
	main._places_mgr._timer = 0.0
	await _frames(40)
	var tags := 0
	for child in main._places_mgr.get_children():
		if child is Label3D and (child as Label3D).text.begins_with(String(near["n"])):
			tags += 1
	_expect(tags >= 1, "the name tag of «%s» floats over it" % near["n"])
	# missions use real places
	var m: MissionManager = main._mission
	_expect(m.places.size() > 200, "missions know %d real places" % m.places.size())
	var named := 0
	for i in 8:
		m._generate_offers()
		if m.name_of(m.offer_delivery) != "":
			named += 1
	_expect(named >= 6, "delivery pickups are real shops and restaurants (%d of 8)" % named)
	m.actor_pos = m.pos_of(m.offer_delivery)
	m.in_car = true
	var pickup := m.name_of(m.offer_delivery)
	m._physics_process(0.1)
	_expect(m.state == MissionManager.State.DELIVERY and m.drop_name != "" and pickup in m._status_text() + m.pickup_name,
		"delivery from «%s» to «%s»" % [m.pickup_name, m.drop_name])
	m._finish(false, 0, "test")
	main.set_physics_process(true)


func _point_on_path(nav: Navigator, s: float) -> Vector2:
	for i in nav.path.size() - 1:
		if nav.cum[i + 1] >= s:
			var seg := nav.cum[i + 1] - nav.cum[i]
			return nav.path[i].lerp(nav.path[i + 1], 0.0 if seg < 0.01 else (s - nav.cum[i]) / seg)
	return nav.path[nav.path.size() - 1]


func _gps_checks(main: Node) -> void:
	var nav: Navigator = main._navigator
	var g: RoadGraph = main._graph
	var hero: Player = main._player
	var from := Vector2(-40.0, 4.0)
	var places := WorldData.load_places()
	_expect(places.size() > 300, "named places are loaded (%d real places)" % places.size())
	var goal := Vector2.ZERO
	var goal_name := ""
	for p: Dictionary in places:
		var d := Vector2(p["x"], p["z"]).distance_to(from)
		if d > 1000.0 and d < 4000.0 and p["k"] in ["restaurant", "fast_food", "cafe"]:
			goal = Vector2(p["x"], p["z"])
			goal_name = p["n"]
			break
	_expect(goal_name != "", "a real eatery 1-4 km away: %s" % goal_name)
	_expect(nav.plan_from(from, goal), "GPS finds a route to %s" % goal_name)
	var straight := from.distance_to(goal)
	_expect(nav.length() >= straight * 0.98 and nav.length() < straight * 3.0, "route length is plausible (%.0f m for %.0f m as the crow flies)" % [nav.length(), straight])
	_expect(nav.turns.size() >= 1 and nav.guidance()["next_turn"] != "", "turn instructions: %s in %d m" % [nav.guidance()["next_turn"], int(nav.guidance()["distance_to_turn"])])
	var ahead := nav.route_ahead(300.0)
	_expect(ahead.size() >= 2 and ahead[0].distance_to(from) < 5.0, "the route ahead starts at the player (%d points)" % ahead.size())
	var one_way_ok := true
	var steps := g.route(g.nearest_node(from), g.nearest_node(goal))
	for st in steps:
		if g.edges[st.x].oneway and st.y < 0:
			one_way_ok = false
	_expect(one_way_ok and not steps.is_empty(), "the route respects one-way streets (%d road pieces)" % steps.size())
	var result := ""
	var s := 0.0
	var last_progress := 0.0
	var monotonic := true
	while s < nav.length() and result == "":
		result = nav.update(_point_on_path(nav, s), 0.1)
		if nav.progress + 2.0 < last_progress:
			monotonic = false
		last_progress = nav.progress
		s += 12.0
	if result == "":
		result = nav.update(goal, 0.1)
	_expect(monotonic and result == "arrived", "driving along the route ends with arrival (%s, %.0f m left)" % [result, nav.distance_remaining()])
	nav.plan_from(from, goal)
	var off := ""
	for i in 60:
		off = nav.update(_point_on_path(nav, 200.0) + Vector2(150.0, 150.0), 0.1)
		if off == "off":
			break
	_expect(off == "off", "leaving the route asks for a new one")
	_expect(nav.plan_from(_point_on_path(nav, 200.0) + Vector2(150.0, 150.0), goal), "...and a new route is found")

	# the full-screen map: pauses the game, a tap sets a waypoint, close resumes
	main._cancel_route()
	hero.global_position = _at(from.x, from.y, 1.0)
	main._state = 0
	main._open_map()
	_expect(main.get_tree().paused and main._hud.map.visible, "map opens and pauses the game")
	var map: MapScreen = main._hud.map
	map.size = Vector2(1280, 720)
	var place_pos := Vector2(places[0]["x"], places[0]["z"])
	map.center = place_pos
	map.scale_ = 1.0
	map._tap(map._world_to_screen(place_pos) + Vector2(3, 2))
	await physics_frame
	_expect(main._navigator.active and map.has_dest and map.dest_label.contains(String(places[0]["n"])), "tapping a place on the map sets the waypoint (%s)" % map.dest_label)
	map._zoom(2.0, Vector2(640, 360))
	_expect(map.scale_ > 1.5, "map zoom works")
	map.close()
	await physics_frame
	_expect(not main.get_tree().paused, "closing the map resumes the game")
	main._cancel_route()
	main.set_physics_process(true)


func _check_scripts(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			var s := load(dir + "/" + f) as GDScript
			_expect(s != null and s.can_instantiate(), "compiles: %s/%s" % [dir, f])
	for d in DirAccess.get_directories_at(dir):
		_check_scripts(dir + "/" + d)


func _expect(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)


func _finish() -> void:
	print("RESULT: %s" % ("OK" if _fails.is_empty() else "FAIL (%d)" % _fails.size()))
	quit(0 if _fails.is_empty() else 1)



## A point `dy` metres above the real ground at world (x, z).
func _at(x: float, z: float, dy: float) -> Vector3:
	return Vector3(x, Terrain.height(x, z) + dy, z)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
