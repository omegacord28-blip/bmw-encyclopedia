extends Node3D
## Entry point: builds the world, the player and the HUD.

var world: IslandWorld
var player: Player
var hud: HUD
var structures: Structures

func _ready() -> void:
	Game.main = self
	world = IslandWorld.new()
	world.name = "World"
	add_child(world)
	structures = Structures.new()
	structures.name = "Structures"
	add_child(structures)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.global_position = world.landing_spawn()
	player.rotation.y = 0.0         # look north, inland
	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	player.damaged.connect(func(_a, from): hud.damage_flash(from))
	player.died.connect(_on_player_died)
	structures.build(world)
	_spawn_vehicles()
	_spawn_training_range()
	_spawn_pickups()
	if not Game.is_mobile:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.message("Острів Ілха-Верде. Тренувальні мішені — на пляжі.", 5.0)

var boats: Array[Boat] = []
var jeeps: Array[Jeep] = []

func _spawn_vehicles() -> void:
	var b1 := Boat.new()
	b1.name = "BoatLanding"
	add_child(b1)
	b1.global_position = world.boat_spawn() + Vector3(0, 0.6, 0)
	b1.rotation.y = PI
	var b2 := Boat.new()
	b2.name = "BoatJetty"
	add_child(b2)
	b2.global_position = Game.poi["jetty_boat"] + Vector3(0, 0.6, 0)
	b2.rotation.y = PI * 0.5
	boats = [b1, b2]
	var j1 := Jeep.new()
	j1.name = "JeepVillage"
	add_child(j1)
	j1.global_position = Game.poi["jeep_village"]
	var ca: Vector3 = Vector3(world.sites["camp_a"]["x"] + 14.0, 0, world.sites["camp_a"]["z"] + 12.0)
	var j2 := Jeep.new()
	j2.name = "JeepCamp"
	add_child(j2)
	j2.global_position = Vector3(ca.x, world.get_height(ca.x, ca.z) + 1.0, ca.z)
	j2.rotation.y = 2.0
	jeeps = [j1, j2]

func _spawn_training_range() -> void:
	var base := world.landing_spawn()
	for i in 4:
		var t := TargetDummy.new()
		add_child(t)
		var x := -9.0 + i * 6.0
		t.global_position = world.ground_pos(base.x + x, base.z - 22.0 - (i % 2) * 14.0)
		t.rotation.y = 0.0

func _spawn_pickups() -> void:
	var b := world.landing_spawn()
	var spots := [
		["weapon", "rifle", 90, Vector3(3, 0, -4)],
		["health", "", 50, Vector3(-6, 0, -8)],
		["armor", "", 50, Vector3(8, 0, -9)],
		["grenade", "", 2, Vector3(0, 0, -7)],
		["ammo", "", 30, Vector3(-1, 0, -9)],
	]
	var i := 0
	for s in spots:
		var pos := world.ground_pos(b.x + s[3].x, b.z + s[3].z)
		Pickup.spawn(pos, s[0], s[1], s[2], "start_%d" % i)
		i += 1

func _on_player_died() -> void:
	hud.banner("ВИ ЗАГИНУЛИ", 3.0)
	await get_tree().create_timer(3.0).timeout
	get_tree().reload_current_scene()

# ---- developer hook: ISLAND_SHOT=/path.png [ISLAND_POS="x,y,z,yaw,pitch"] [ISLAND_TOD=hour]
var _shot_frames: int = 0
var _hold_pos := Vector3.ZERO

func _process(_d: float) -> void:
	_ai_test()
	_veh_test()
	var path := OS.get_environment("ISLAND_SHOT")
	if path == "":
		return
	_shot_frames += 1
	if OS.get_environment("ISLAND_HOLD") != "" and _hold_pos != Vector3.ZERO:
		player.global_position = _hold_pos
		player.velocity = Vector3.ZERO
	if OS.get_environment("ISLAND_DIVE") != "":
		Ctl.touch_move = Vector2(0, 1)
	if _shot_frames == 1 and OS.get_environment("ISLAND_ENTER") != "":
		var which := OS.get_environment("ISLAND_ENTER")
		if which == "boat":
			boats[0].seat.enter(player)
		else:
			jeeps[0].seat.enter(player)
	if OS.get_environment("ISLAND_DRIVE") != "":
		Ctl.touch_move = Vector2(0.15, 1)
	if _shot_frames == 1:
		var pos := OS.get_environment("ISLAND_POS")
		if pos != "":
			var p := pos.split(",")
			player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
			_hold_pos = player.global_position
			player.rotation.y = deg_to_rad(float(p[3]))
			player.pitch = deg_to_rad(float(p[4]))
			player.head.rotation.x = player.pitch
		var tod := OS.get_environment("ISLAND_TOD")
		if tod != "":
			world.tod = float(tod)
			Game.day_night = false
		var w := OS.get_environment("ISLAND_WEAPON")
		if w != "":
			player.weapons.give_weapon(w, 60)
	if _shot_frames == 60 and OS.get_environment("ISLAND_FIRE") != "":
		Ctl.held["fire"] = true
	if _shot_frames == 70:
		Ctl.held["fire"] = false
	if _shot_frames == 89:
		print("DBG tod=", world.tod, " sun_y=", world.sun_direction().y, " day=", world.day_factor)
	if _shot_frames == 90:
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()

var _ai_frames: int = 0
func _ai_test() -> void:
	if OS.get_environment("ISLAND_AITEST") == "":
		return
	_ai_frames += 1
	if _ai_frames == 1:
		var c: Vector3 = world.sites["camp_b"].duplicate() if false else Vector3(world.sites["camp_b"]["x"], 0, world.sites["camp_b"]["z"])
		player.global_position = Vector3(c.x + 6.0, world.get_height(c.x + 6.0, c.z + 30.0) + 1.0, c.z + 30.0)
		_hold_pos = player.global_position
		Game.day_night = false
		world.tod = 12.0
	if _ai_frames < 400:
		player.global_position = _hold_pos
		player.velocity = Vector3.ZERO
	if _ai_frames == 200:
		print("AI: firing shot noise")
		Game.noise.emit(player.global_position, 85.0, "shot")
	if _ai_frames % 100 == 0:
		var counts := {}
		var near := 0
		for e in get_tree().get_nodes_in_group("enemies"):
			var en := e as Enemy
			if en.global_position.distance_to(player.global_position) < 90.0:
				near += 1
				var key := "%d/t%d" % [en.state, en.tactic]
				counts[key] = counts.get(key, 0) + 1
		print("AI t=", _ai_frames, " near=", near, " states=", counts, " hp=", player.health)
	if _ai_frames == 900:
		get_tree().quit()

var _vt: int = 0
func _veh_test() -> void:
	if OS.get_environment("ISLAND_VTEST") == "":
		return
	_vt += 1
	Game.day_night = false
	if _vt == 1:
		player.global_position = jeeps[0].global_position + Vector3(-2.5, 1.0, 0)
		_hold_pos = Vector3.ZERO
	if _vt == 120:
		jeeps[0].global_position = Vector3(-120, world.get_height(-120, 200) + 1.5, 200); jeeps[0].seat.enter(player)
		Ctl.touch_move = Vector2(0, 1)
	if _vt > 120 and _vt < 520 and _vt % 60 == 0:
		print("JEEP t=", _vt, " yaw=", snappedf(jeeps[0].rotation.y, 0.01), " speed=", snappedf(jeeps[0].linear_velocity.length(), 0.1), " pos=", jeeps[0].global_position.snapped(Vector3.ONE * 0.1), " up=", snappedf(jeeps[0].global_transform.basis.y.y, 0.01))
	if _vt == 400:
		Ctl.touch_move = Vector2(0.6, 1)
	if _vt == 520:
		Ctl.touch_move = Vector2.ZERO
		jeeps[0].seat.exit()
		player.global_position = boats[0].global_position + Vector3(-2.5, 1.0, 0)
	if _vt == 560:
		boats[0].seat.enter(player)
		Ctl.touch_move = Vector2(0, 1)
	if _vt > 560 and _vt < 1100 and _vt % 60 == 0:
		print("BOAT t=", _vt, " speed=", snappedf(boats[0].linear_velocity.length(), 0.1), " pos=", boats[0].global_position.snapped(Vector3.ONE * 0.1), " roll=", snappedf(boats[0].global_transform.basis.y.y, 0.01))
	if _vt == 800:
		Ctl.touch_move = Vector2(-0.7, 1)
	if _vt == 1100:
		get_tree().quit()
