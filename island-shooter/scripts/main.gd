extends Node3D
## Entry point of a play session: builds the world, structures, enemies, vehicles,
## player, HUD, mission and screens. Restores a checkpoint save when requested.

var world: IslandWorld
var player: Player
var hud: HUD
var structures: Structures
var mission: Mission
var screens: Screens
var boats: Array[Boat] = []
var jeeps: Array[Jeep] = []

func _ready() -> void:
	Game.main = self
	Game.cover_points.clear()
	Game.kills = 0
	Game.earned_this_mission = 0
	Game.shots = 0
	Game.hits = 0
	Game.heads = 0
	Game.killed = {}
	Game.collected = {}
	if OS.get_environment("ISLAND_MISSION") != "":
		Game.mission_id = int(OS.get_environment("ISLAND_MISSION"))
	var save: Dictionary = Game.pending_load
	Game.pending_load = {}
	if not save.is_empty():
		Game.mission_id = int(save.get("mission", 1))
	if not save.is_empty():
		for k in save["killed"]:
			Game.killed[str(k)] = true
		for k in save["collected"]:
			Game.collected[str(k)] = true
		Game.kills = int(save["kills"])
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
	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	structures.build(world)
	var weather := Weather.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(world)
	var fauna := Fauna.new()
	fauna.name = "Fauna"
	add_child(fauna)
	fauna.build(world, 12 if Game.quality > 0 else 6)
	_spawn_vehicles()
	_spawn_training_range()
	_spawn_pickups()
	player.damaged.connect(func(_a, from): hud.damage_flash(from); Sfx.play("hurt", null, -4.0))
	player.died.connect(_on_player_died)
	mission = Mission.new()
	mission.name = "Mission"
	add_child(mission)
	mission.setup(self)
	if Game.mission_id == 2:
		mission.setup_mission2()
	screens = Screens.new()
	screens.name = "Screens"
	add_child(screens)
	player.max_health = Shop.max_health()
	if save.is_empty():
		Shop.equip(player)
	if save.is_empty() and Game.mission_id == 2:
		_start_mission2()
		mission.start(0)
	elif save.is_empty() and Game.mission_id == 3:
		_start_mission3()
		mission.start(0)
		mission.start_mission3()
	elif save.is_empty():
		mission.start(0)
		hud.message("Острів Ілха-Верде. Озбройтесь на пляжі — мішені для тренування тут же.", 6.0)
	else:
		mission.restore(save)
		hud.message("Збереження завантажено", 2.5)
	if not Game.is_mobile:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if OS.get_environment("ISLAND_SHOT") == "":
		var gov := PerfGovernor.new()
		add_child(gov)
	if save.is_empty():
		_tutorial()
	Game.alarm.connect(_on_alarm_hint)
	if OS.get_environment("ISLAND_SHOT") != "" or OS.get_environment("ISLAND_AITEST") != "" or OS.get_environment("ISLAND_VTEST") != "" or OS.get_environment("ISLAND_MTEST") != "" or OS.get_environment("ISLAND_WTEST") != "" or OS.get_environment("ISLAND_TTEST") != "" or OS.get_environment("ISLAND_STEST") != "" or OS.get_environment("ISLAND_NTEST") != "" or OS.get_environment("ISLAND_PTEST") != "" or OS.get_environment("ISLAND_JTEST") != "" or OS.get_environment("ISLAND_M2TEST") != "" or OS.get_environment("ISLAND_M3TEST") != "" or OS.get_environment("ISLAND_M3LIVE") != "" or OS.get_environment("ISLAND_HTEST") != "" or OS.get_environment("ISLAND_SHOPTEST") != "":
		var dev := DevHooks.new()
		dev.m = self
		add_child(dev)

var _hints: Dictionary = {}

func _start_mission3() -> void:
	var v: Vector3 = Game.poi["village"]
	player.global_position = v + Vector3(4, 1.0, 8)
	player.weapons.give_weapon("rifle", 150)
	player.weapons.give_weapon("shotgun", 24)
	Pickup.spawn(v + Vector3(6, 0, 2), "weapon", "rpg", 4, "m3_rpg")
	player.weapons.add_grenades(3)
	player.armor = 50.0
	world.tod = 18.2
	var wt: Weather = get_node_or_null("Weather")
	if wt:
		wt._target = 1.0
		wt.rain = 0.6
		wt._timer = 9999.0
	for s in [["ammo", "", 40, Vector3(-3, 0, 3)], ["health", "", 50, Vector3(3, 0, -3)], ["ammo", "", 40, Vector3(-6, 0, -6)]]:
		Pickup.spawn(v + s[3], s[0], s[1], s[2], "m3_%s_%d" % [s[0], int(s[3].x)])
	for lp in [Vector3(10, 0, 0), Vector3(-12, 0, 8), Vector3(0, 0, -16), Vector3(14, 0, 16)]:
		var at: Vector3 = v + lp
		at.y = world.get_height(at.x, at.z)
		MeshLib.cyl_node(self, at + Vector3(0, 1.4, 0), 0.06, 2.8, Color(0.3, 0.25, 0.2), false)
		var lamp := MeshLib.box_node(self, at + Vector3(0, 2.9, 0), Vector3(0.3, 0.35, 0.3), Color(1.0, 0.75, 0.35), false) as MeshInstance3D
		lamp.material_override = MeshLib.mat(Color(1.0, 0.75, 0.35), 0.5, true)
		var ol := OmniLight3D.new()
		ol.light_color = Color(1.0, 0.75, 0.4)
		ol.omni_range = 14.0
		ol.light_energy = 1.4
		add_child(ol)
		ol.global_position = at + Vector3(0, 2.7, 0)
	hud.message("Найманці йдуть на село. Займіть позицію між хатинами — у вас 35 секунд.", 6.0)

func _start_mission2() -> void:
	var j: Vector3 = Game.poi["jetty"]
	player.global_position = Vector3(j.x + 8.0, 1.4, j.z)
	player.rotation.y = -PI * 0.5
	world.tod = 21.5
	for s in [["weapon", "rifle", 90, Vector3(11, 0, 1.0)], ["grenade", "", 2, Vector3(13, 0, -1.0)], ["armor", "", 50, Vector3(15, 0, 1.0)]]:
		var at: Vector3 = j + s[3]
		at.y = 1.0
		Pickup.spawn(at, s[0], s[1], s[2], "m2_" + str(s[0]))
	hud.message("Нічний рейд. Ліхтар — кнопка «ЛІХТАР» (або F), але він вас видає.", 6.0)

func _on_alarm_hint(_p: Vector3) -> void:
	_hint("stealth", "Порада: присядьте (ПРИСІСТИ) і тримайтесь у тіні — вас помічатимуть пізніше.")

func _hint(key: String, text: String) -> void:
	if _hints.has(key):
		return
	_hints[key] = true
	hud.message(text, 5.0)

func _tutorial() -> void:
	var steps := [
		[4.0, "Лівий стік — рух (до краю — біг), свайп по правій половині — огляд."],
		[10.0, "ВОГОНЬ — постріл, ПРИЦІЛ — приціл, ПЕРЕЗ. — перезарядка, ГРАНАТА — кидок."],
		[16.0, "Зброя й аптечки лежать на пляжі. Підійдіть, щоб підібрати."],
		[24.0, "Ціль (жовта мітка) — на міні-карті та над екраном."],
	]
	for s in steps:
		await get_tree().create_timer(float(s[0])).timeout
		if not is_instance_valid(hud) or player.dead:
			return
		hud.message(s[1], 5.0)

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
	var pb := PatrolBoat.new()
	pb.name = "PatrolNorth"
	add_child(pb)
	var na := -PI * 0.5
	var nr := world.coast_radius(na) + 80.0
	pb.global_position = Vector3(cos(na) * nr, 0.6, sin(na) * nr)
	var j1 := Jeep.new()
	j1.name = "JeepVillage"
	add_child(j1)
	j1.global_position = Game.poi["jeep_village"]
	var ca := Vector3(world.sites["camp_a"]["x"] + 14.0, 0, world.sites["camp_a"]["z"] + 12.0)
	var j2 := Jeep.new()
	j2.name = "JeepCamp"
	add_child(j2)
	j2.global_position = Vector3(ca.x, world.get_height(ca.x, ca.z) + 1.0, ca.z)
	j2.rotation.y = 2.0
	jeeps = [j1, j2]
	if not world.patrol_route.is_empty():
		var pj := PatrolJeep.new()
		pj.name = "PatrolJeep"
		add_child(pj)
		var start: Vector3 = world.patrol_route[world.patrol_route.size() / 3]
		pj.global_position = start + Vector3(0, 1.2, 0)

func _spawn_training_range() -> void:
	var base := world.landing_spawn()
	for i in 4:
		var t := TargetDummy.new()
		add_child(t)
		t.global_position = world.ground_pos(base.x - 9.0 + i * 6.0, base.z - 24.0 - (i % 2) * 14.0)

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
		Pickup.spawn(world.ground_pos(b.x + s[3].x, b.z + s[3].z), s[0], s[1], s[2], "start_%d" % i)
		i += 1
	# extra supplies at the villages / camps so the player can restock
	for key in ["village", "camp_a", "camp_b", "camp_c"]:
		var c: Vector3 = Game.poi["village"] if key == "village" else Vector3(world.sites[key]["x"], world.sites[key]["h"], world.sites[key]["z"])
		Pickup.spawn(c + Vector3(3, 0, 3), "health", "", 30, "sup_h_" + key)
		Pickup.spawn(c + Vector3(-3, 0, 3), "ammo", "", 30, "sup_a_" + key)
	var mod_spots := {"suppressor": "camp_a", "extmag": "village", "scope": "camp_c"}
	for mod in mod_spots:
		var key: String = mod_spots[mod]
		var mc: Vector3 = Game.poi["village"] if key == "village" else Vector3(world.sites[key]["x"], world.sites[key]["h"], world.sites[key]["z"])
		Pickup.spawn(mc + Vector3(0, 0, -6), "mod", mod, 1, "mod_" + mod)
	Pickup.spawn(Game.poi["terminal"] + Vector3(2.5, 0, 1.5), "weapon", "rpg", 4, "rpg_base")
	var base_c: Vector3 = Game.poi["base"]
	Pickup.spawn(base_c + Vector3(-2, 0, -4), "armor", "", 50, "sup_arm_base")
	Pickup.spawn(base_c + Vector3(2, 0, -4), "health", "", 50, "sup_h_base")

func _on_player_died() -> void:
	if player.in_vehicle and player.in_vehicle.has_method("get") and player.in_vehicle.get("seat"):
		(player.in_vehicle.get("seat") as VehicleSeat).exit()
	hud.banner("ВИ ЗАГИНУЛИ", 2.0)
	await get_tree().create_timer(2.0).timeout
	screens.show_death()

func _physics_process(_delta: float) -> void:
	# keep the player near the island: far out at sea there is no ground
	var p := Vector2(player.global_position.x, player.global_position.z)
	if p.length() > 620.0 and not player.dead and player.in_vehicle == null:
		player.take_damage(4.0 * _delta, player.global_position, true)
		if Engine.get_physics_frames() % 120 == 0:
			hud.message("Занадто далеко від острова! Поверніться.", 2.0)
