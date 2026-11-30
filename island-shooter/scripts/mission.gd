class_name Mission
extends Node
## Mission flow: land -> cross the jungle -> capture the base -> escape by boat.
## Also writes / restores checkpoint saves.

const OBJECTIVES := [
	"Вийди на берег, озбройся (пункти біля пляжу) і доторкнись до прапора",
	"Пройди джунглями на захід до села",
	"Захопи базу: знайди радіовузол у штабі та утримуй кнопку",
	"Біжи до човна на пляжі (джип у селі допоможе)",
	"Відплий на човні до сигнального буя в морі",
]

const OBJECTIVES_2 := [
	"Нічний рейд: озбройся на пристані й знайди полонену в клітці (західний табір)",
	"Відведи полонену до села — вона йде за вами і може їхати в джипі чи човні",
	"Підірви паливний склад бази (червоні бочки біля південно-східної вежі)",
	"Повертайся з полоненою на пристань",
]

var stage: int = 0
var hostage: Hostage = null
const OBJECTIVES_3 := [
	"Оборона села: готуйтеся — збирайте набої, займіть позицію (найманці вже йдуть)",
	"Хвиля 1 з 3: відбийте атаку на село",
	"Хвиля 2 з 3: важкі найманці та офіцер",
	"Хвиля 3 з 3: остання атака з патрульним джипом",
	"Евакуація: доберіться до пристані на заході",
]
var wave: Array = []
var _prep: float = 0.0
var _push_t: float = 0.0
var cage: PrisonCage = null
var elapsed: float = 0.0
var finished: bool = false
var extract_pos := Vector3.ZERO
var main: Node
var _t: float = 0.0
var _beacon: Node3D = null
var _interceptors: bool = false

func setup(p_main: Node) -> void:
	main = p_main
	var spawn: Vector3 = main.world.boat_spawn()
	extract_pos = Vector3(spawn.x, 0.0, spawn.z + 140.0)
	Game.checkpoint_reached.connect(_on_checkpoint)
	Game.mission_event.connect(_on_event)

func start(from_stage: int) -> void:
	stage = from_stage
	_apply_stage(true)

func _apply_stage(silent: bool = false) -> void:
	var hud: HUD = main.hud
	_update_side()
	hud.set_objective(_objs()[stage], _marker())
	if Game.mission_id != 1:
		if not silent:
			hud.banner("НОВА ЦІЛЬ", 2.5)
			Sfx.play("pickup")
		return
	if stage == 4 and _beacon == null:
		_make_beacon()
	if stage == 4 and not _interceptors:
		_spawn_interceptors()
	if not silent:
		hud.banner("НОВА ЦІЛЬ", 2.5)
		Sfx.play("pickup")

func _objs() -> Array:
	return [OBJECTIVES, OBJECTIVES, OBJECTIVES_2, OBJECTIVES_3][Game.mission_id]

func _marker() -> Variant:
	if Game.mission_id == 3:
		return Game.poi["jetty"] if stage == 4 else Game.poi["village"]
	if Game.mission_id == 2:
		match stage:
			0: return Game.poi.get("cage")
			1: return Game.poi["village"]
			2: return Game.poi["depot"]
			3: return Game.poi["jetty"]
		return null
	match stage:
		0: return Game.poi["landing"] + Vector3(10, 0, -8)
		1: return Game.poi["village"]
		2: return Game.poi["terminal"]
		3: return main.world.boat_spawn()
		4: return extract_pos
	return null

func _make_beacon() -> void:
	_beacon = Node3D.new()
	main.add_child(_beacon)
	_beacon.global_position = extract_pos
	var m := MeshLib.cyl_node(_beacon, Vector3(0, 12, 0), 0.5, 24.0, Color(1.0, 0.85, 0.2), false) as MeshInstance3D
	m.material_override = MeshLib.mat(Color(1.0, 0.85, 0.2), 0.5, true)
	var ring := MeshLib.cyl_node(_beacon, Vector3(0, 0.4, 0), 2.5, 0.8, Color(1.0, 0.4, 0.1), false) as MeshInstance3D
	ring.material_override = MeshLib.mat(Color(1.0, 0.4, 0.1), 0.5, true)
	var l := OmniLight3D.new()
	l.position = Vector3(0, 6, 0)
	l.omni_range = 30.0
	l.light_color = Color(1, 0.8, 0.3)
	_beacon.add_child(l)

func _advance(to: int) -> void:
	if to <= stage or finished:
		return
	stage = to
	_apply_stage()

func _on_checkpoint(id: String, pos: Vector3) -> void:
	if id == "beach" and Game.mission_id == 1:
		_advance(1)
	save_game(id)

func masts_destroyed() -> int:
	var n := 0
	for k in Game.collected:
		if str(k).begins_with("mast_"):
			n += 1
	return n

func _update_side() -> void:
	var n := masts_destroyed()
	main.hud.side_text = "Радіомачти знищено: %d / 3%s" % [n, " — зв'язок бази перервано" if n >= 3 else ""]
	if n >= 3:
		Game.unlock("masts")
	if n >= 3 and main.structures.director:
		main.structures.director.waves_left = 0

func _on_event(id: String) -> void:
	if id == "cage_opened":
		_advance(1)
		save_game("cage")
		return
	if id == "mast_destroyed":
		_update_side()
		var n := masts_destroyed()
		main.hud.message("Радіомачту знищено (%d / 3)" % n if n < 3 else "Усі радіомачти знищено — підкріплення не прийде!", 4.0)
		return
	if id == "base_captured":
		var hud: HUD = main.hud
		hud.banner("БАЗУ ЗАХОПЛЕНО", 3.5)
		set_flag_captured()
		_advance(3)
		var p := Game.player as Player
		Game.alarm.emit(p.global_position)
		if main.structures.director:
			main.structures.director._pending = 5.0
			main.structures.director._cd = 0.0
		hud.message("Найманці контратакують! Тікайте!", 4.0)
		get_tree().create_timer(14.0).timeout.connect(spawn_heli)

func set_flag_captured() -> void:
	var f: MeshInstance3D = main.structures.flag_mesh
	if f:
		f.material_override = MeshLib.mat(Color(0.12, 0.38, 0.8), 0.8, true)

func _process(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	Game.play_time = elapsed
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.25
	var p := Game.player as Player
	if p == null or p.dead:
		return
	if Game.mission_id == 3:
		_process_m3(p, 0.25)
	elif Game.mission_id == 2:
		_process_m2(p)
	else:
		_process_m1(p)
	main.hud.has_marker = _marker() != null
	var mk2: Variant = _marker()
	if mk2 != null:
		main.hud.objective_pos = mk2

func _process_m2(p: Player) -> void:
	match stage:
		1:
			if hostage and hostage.global_position.distance_to(Game.poi["village"]) < 30.0 and hostage.following:
				main.hud.message("Полонена в безпеці в селі. Тепер — склад пального.", 4.0)
				_advance(2)
		2:
			if get_tree().get_nodes_in_group("fuel_depot").is_empty():
				main.hud.banner("СКЛАД ЗНИЩЕНО", 3.0)
				Game.alarm.emit(p.global_position)
				_advance(3)
		3:
			if p.global_position.distance_to(Game.poi["jetty"]) < 28.0 and (hostage == null or hostage.near_player(25.0)):
				_victory()
			elif p.global_position.distance_to(Game.poi["jetty"]) < 28.0 and Engine.get_process_frames() % 240 == 0:
				main.hud.message("Зачекайте на полонену!", 2.0)

func _process_m1(p: Player) -> void:
	match stage:
		1:
			if p.global_position.distance_to(Game.poi["village"]) < 45.0:
				main.hud.message("Село захоплене найманцями. Діяйте тихо.", 3.5)
				_advance(2)
		3:
			if p.in_vehicle is Boat:
				_advance(4)
		4:
			if p.in_vehicle is Boat and Vector2(p.global_position.x - extract_pos.x, p.global_position.z - extract_pos.z).length() < 28.0:
				_victory()

func _victory() -> void:
	finished = true
	Game.unlock(["", "escape", "rescue", "defender"][Game.mission_id])
	Game.earn([0, 500, 700, 800][Game.mission_id], "за місію")
	main.hud.banner(["", "ВДАЛОСЯ ВТЕКТИ!", "РЕЙД УСПІШНИЙ!", "СЕЛО ВИСТОЯЛО!"][Game.mission_id], 3.0)
	Sfx.play("pickup")
	await get_tree().create_timer(2.5).timeout
	main.screens.show_victory(elapsed)

# ------------------------------------------------------------------ save / load
func save_game(cp_id: String) -> void:
	var p := Game.player as Player
	if p == null or p.dead:
		return
	var pos := p.global_position
	var d := {
		"cp": cp_id,
		"mission": Game.mission_id,
		"pos": [pos.x, pos.y, pos.z],
		"yaw": p.rotation.y,
		"health": p.health,
		"armor": p.armor,
		"weapons": p.weapons.to_dict(),
		"stage": stage,
		"killed": Game.killed.keys(),
		"collected": Game.collected.keys(),
		"kills": Game.kills,
		"time": elapsed,
		"tod": main.world.tod,
	}
	Game.write_save(d)
	main.hud.message("Збережено", 2.0)

func restore(d: Dictionary) -> void:
	var p := Game.player as Player
	var pos: Array = d["pos"]
	p.global_position = Vector3(pos[0], pos[1] + 0.5, pos[2])
	p.rotation.y = float(d.get("yaw", 0.0))
	p.health = maxf(float(d["health"]), 40.0)
	p.armor = float(d["armor"])
	p.weapons.from_dict(d["weapons"])
	elapsed = float(d.get("time", 0.0))
	main.world.tod = float(d.get("tod", 9.0))
	if Game.mission_id == 2 and int(d["stage"]) >= 1 and cage:
		cage.open(true)
		if hostage:
			hostage.global_position = p.global_position + p.global_transform.basis.x * 1.6
	if Game.mission_id == 1 and int(d["stage"]) >= 3:
		set_flag_captured()
		for n in get_tree().get_nodes_in_group("interactable"):
			if n is RadioTerminal:
				(n as RadioTerminal).captured = true
	start(int(d["stage"]))
	if Game.mission_id == 3 and stage >= 1 and stage <= 3:
		_spawn_wave(stage)

func _spawn_interceptors() -> void:
	_interceptors = true
	var spawn: Vector3 = main.world.boat_spawn()
	for side in [-1.0, 1.0]:
		var pb := PatrolBoat.new()
		main.add_child(pb)
		pb.global_position = Vector3(spawn.x + side * 90.0, 0.6, spawn.z + 110.0)
		pb.rotation.y = PI * 0.5 * side
		pb.alerted = true
	main.hud.message("Катери найманців перехоплюють! Відстрілюйтесь із кулемета на носі.", 4.5)

func setup_mission2() -> void:
	var w: IslandWorld = main.world
	var cx: float = w.sites["camp_c"]["x"]
	var cz: float = w.sites["camp_c"]["z"]
	var pos := Vector3(cx, w.get_height(cx, cz - 11.0), cz - 11.0)
	cage = PrisonCage.new()
	main.add_child(cage)
	cage.global_position = pos
	hostage = Hostage.new()
	main.add_child(hostage)
	hostage.global_position = pos + Vector3(0, 0.3, 0)
	cage.hostage = hostage
	Game.poi["cage"] = pos

# ------------------------------------------------------------------ mission 3: village defence
func start_mission3() -> void:
	_prep = 35.0

func _wave_spawns() -> Array[Vector3]:
	var w: IslandWorld = main.world
	var v: Vector3 = Game.poi["village"]
	var out: Array[Vector3] = []
	for p in w.patrol_route:
		var d := Vector2(p.x - v.x, p.z - v.z).length()
		if d > 115.0 and d < 170.0:
			out.append(p)
	if out.is_empty():
		out.append(v + Vector3(140, 0, 0))
	return out

func _spawn_wave(n: int) -> void:
	wave.clear()
	var spawns := _wave_spawns()
	var comp := {
		1: [["rifle", "soldier"], ["rifle", "soldier"], ["rifle", "soldier"], ["shotgun", "soldier"], ["rifle", "soldier"]],
		2: [["rifle", "soldier"], ["rifle", "soldier"], ["shotgun", "heavy"], ["pistol", "officer"], ["rifle", "soldier"], ["shotgun", "soldier"]],
		3: [["rifle", "heavy"], ["shotgun", "heavy"], ["rifle", "soldier"], ["rifle", "soldier"], ["rifle", "soldier"], ["pistol", "officer"], ["rifle", "soldier"]],
	}
	var list: Array = comp.get(n, comp[1])
	var p := Game.player as Player
	var w: IslandWorld = main.world
	for i in list.size():
		var sp: Vector3 = spawns[(i * 7 + n * 3) % spawns.size()]
		var off := Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
		var pos := sp + off
		pos.y = w.get_height(pos.x, pos.z)
		var e := Enemy.spawn(main.structures.enemies, "w%d_%d_%d" % [n, i, randi() % 100000], pos, list[i][0], list[i][1], [] as Array[Vector3], 0.0, "wave")
		if e:
			e.force_alert(Game.poi["village"] if p == null else p.global_position)
			wave.append(e)
	if n == 3:
		spawn_heli()
		var pj := PatrolJeep.new()
		main.add_child(pj)
		pj.global_position = spawns[0] + Vector3(0, 1.2, 0)
		pj.alerted = true
		wave.append(pj)
	main.hud.banner("ХВИЛЯ %d" % n, 2.5)
	Sfx.play("warn")

func _alive_wave() -> int:
	var n := 0
	for e in wave:
		if not is_instance_valid(e):
			continue
		if e is Enemy and not (e as Enemy).dead:
			n += 1
		elif e is PatrolJeep and not (e as PatrolJeep).seat.dead:
			n += 1
	return n

func _resupply() -> void:
	var v: Vector3 = Game.poi["village"]
	var tag := str(randi() % 100000)
	Pickup.spawn(v + Vector3(2, 0, 4), "ammo", "", 40, "")
	Pickup.spawn(v + Vector3(-2, 0, 4), "health", "", 40, "")
	Pickup.spawn(v + Vector3(0, 0, 6), "armor", "", 40, "")
	Pickup.spawn(v + Vector3(4, 0, 6), "grenade", "", 2, "")
	main.hud.message("Селяни принесли припаси до криниці", 3.0)

func _process_m3(p: Player, dt: float) -> void:
	if stage == 0:
		_prep -= dt
		main.hud.side_text = "Хвиля почнеться через %d с" % int(maxf(_prep, 0.0))
		if _prep <= 0.0:
			_advance(1)
			_spawn_wave(1)
			save_game("wave1")
		return
	if stage >= 1 and stage <= 3:
		if _between:
			return
		var alive := _alive_wave()
		main.hud.side_text = "Хвиля %d з 3 — ворогів: %d" % [stage, alive]
		# keep the attackers pushing towards the player
		_push_t -= dt
		if _push_t <= 0.0:
			_push_t = 3.0
			for e in wave:
				if is_instance_valid(e) and e is Enemy and not (e as Enemy).dead and not (e as Enemy).can_see:
					(e as Enemy).force_alert(p.global_position)
		if alive == 0:
			if stage < 3:
				_resupply()
				_prep = 20.0
				_advance(stage + 1)
				_between = true
			else:
				_advance(4)
				main.hud.side_text = ""
				save_game("evac")
		return
	if stage == 4:
		main.hud.side_text = ""
		if p.global_position.distance_to(Game.poi["jetty"]) < 28.0:
			_victory()

var _between: bool = false

func _physics_process(delta: float) -> void:
	# short breather between waves: the next wave spawns after a countdown
	if Game.mission_id != 3 or not _between or finished:
		return
	_prep -= delta
	main.hud.side_text = "Наступна хвиля через %d с" % int(maxf(_prep, 0.0))
	if _prep <= 0.0:
		_between = false
		_spawn_wave(stage)
		save_game("wave%d" % stage)

func spawn_heli() -> void:
	if finished or not is_inside_tree():
		return
	var p := Game.player as Player
	var base := p.global_position if p else Vector3.ZERO
	var h := Helicopter.new()
	main.add_child(h)
	var ang := randf() * TAU
	h.global_position = base + Vector3(cos(ang) * 280.0, 70.0, sin(ang) * 280.0)
