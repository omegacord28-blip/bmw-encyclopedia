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

var stage: int = 0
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
	hud.set_objective(OBJECTIVES[stage], _marker())
	if stage == 4 and _beacon == null:
		_make_beacon()
	if stage == 4 and not _interceptors:
		_spawn_interceptors()
	if not silent:
		hud.banner("НОВА ЦІЛЬ", 2.5)
		Sfx.play("pickup")

func _marker() -> Variant:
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
	if id == "beach":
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
	if n >= 3 and main.structures.director:
		main.structures.director.waves_left = 0

func _on_event(id: String) -> void:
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
	main.hud.has_marker = _marker() != null
	var mk: Variant = _marker()
	if mk != null:
		main.hud.objective_pos = mk

func _victory() -> void:
	finished = true
	main.hud.banner("ВДАЛОСЯ ВТЕКТИ!", 3.0)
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
	if int(d["stage"]) >= 3:
		set_flag_captured()
		for n in get_tree().get_nodes_in_group("interactable"):
			if n is RadioTerminal:
				(n as RadioTerminal).captured = true
	start(int(d["stage"]))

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
