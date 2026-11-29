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
	await _frames(240)
	_expect(police.cops.size() >= 1, "police dispatched (%d cruisers)" % police.cops.size())
	var closest := INF
	for i in 60 * 45:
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
	_expect(busted[0], "busted on foot")
	_finish()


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


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
