extends Node
## Global state: settings, references to the main objects, save data.

signal settings_changed
signal noise(pos: Vector3, radius: float, source: String)
signal alarm(pos: Vector3)
signal mission_event(id: String)
signal checkpoint_reached(id: String, pos: Vector3)

const SETTINGS_PATH := "user://settings.cfg"
const SAVE_PATH := "user://save.json"

var sensitivity: float = 1.0
var quality: int = 1            # 0 low, 1 medium, 2 high
var day_night: bool = true
var volume: float = 1.0
var music: float = 0.7
var invert_y: bool = false
var difficulty: int = 1           # 0 easy, 1 normal, 2 hard
var btn_scale: float = 1.0
var auto_res: bool = true
var show_fps: bool = false
var quality_auto_done: bool = false   # one-time auto upgrade to High on strong phones
var weather: bool = true
var shots: int = 0
var hits: int = 0
var heads: int = 0

# Live references (untyped on purpose: avoids cyclic script dependencies).
var world = null
var player = null
var hud = null
var main = null

var is_mobile: bool = false
var collected: Dictionary = {}     # persistent ids of picked-up items
var killed: Dictionary = {}        # persistent ids of dead enemies
var kills: int = 0
var pending_load: Dictionary = {}
var mission_id: int = 1
var records: Dictionary = {}       # mission id (string) -> best time in seconds
var ach: Dictionary = {}           # unlocked achievement ids
var money: int = 0
var owned: Dictionary = {}         # bought weapons / mods
var skills: Dictionary = {}        # skill id -> level
var loadout: Array = []            # up to 2 weapon ids given at mission start
var earned_this_mission: int = 0
var ach_stats: Dictionary = {}     # lifetime counters
var play_time: float = 0.0
var cover_points: Array[Vector3] = []
var poi: Dictionary = {}           # points of interest filled by Structures

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	is_mobile = OS.has_feature("mobile") or OS.has_feature("android")
	if is_mobile:
		quality = 1
	load_settings()
	if OS.get_environment("ISLAND_SHOPTEST") != "":
		money = 1250
		owned = {"rifle": true, "sniper": true, "suppressor": true}
		loadout = ["rifle", "sniper"]
		skills = {"health": 2, "armor": 1, "reload": 3, "grenades": 1, "stealth": 2}
	if OS.get_environment("ISLAND_QUALITY") != "":
		quality = int(OS.get_environment("ISLAND_QUALITY"))

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	sensitivity = cf.get_value("input", "sensitivity", 1.0)
	invert_y = cf.get_value("input", "invert_y", false)
	quality = cf.get_value("video", "quality", 1)
	quality_auto_done = cf.get_value("video", "quality_auto_done", false)
	day_night = cf.get_value("video", "day_night", true)
	volume = cf.get_value("audio", "volume", 1.0)
	music = cf.get_value("audio", "music", 0.7)
	difficulty = cf.get_value("game", "difficulty", 1)
	btn_scale = cf.get_value("input", "btn_scale", 1.0)
	auto_res = cf.get_value("video", "auto_res", true)
	show_fps = cf.get_value("video", "show_fps", false)
	weather = cf.get_value("video", "weather", true)
	records = cf.get_value("progress", "records", {})
	ach = cf.get_value("progress", "ach", {})
	money = cf.get_value("progress", "money", 0)
	owned = cf.get_value("progress", "owned", {})
	skills = cf.get_value("progress", "skills", {})
	loadout = cf.get_value("progress", "loadout", [])
	ach_stats = cf.get_value("progress", "ach_stats", {})

func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("input", "sensitivity", sensitivity)
	cf.set_value("input", "invert_y", invert_y)
	cf.set_value("video", "quality", quality)
	cf.set_value("video", "quality_auto_done", quality_auto_done)
	cf.set_value("video", "day_night", day_night)
	cf.set_value("audio", "volume", volume)
	cf.set_value("audio", "music", music)
	cf.set_value("game", "difficulty", difficulty)
	cf.set_value("input", "btn_scale", btn_scale)
	cf.set_value("video", "auto_res", auto_res)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("video", "weather", weather)
	cf.set_value("progress", "records", records)
	cf.set_value("progress", "ach", ach)
	cf.set_value("progress", "money", money)
	cf.set_value("progress", "owned", owned)
	cf.set_value("progress", "skills", skills)
	cf.set_value("progress", "loadout", loadout)
	cf.set_value("progress", "ach_stats", ach_stats)
	cf.save(SETTINGS_PATH)
	settings_changed.emit()

func view_far() -> float:
	return [450.0, 700.0, 1100.0, 1400.0][quality]

func veg_scale() -> float:
	return [0.7, 1.0, 1.3, 1.6][quality]

func apply_graphics(vp: Viewport, sun: DirectionalLight3D) -> void:
	vp.scaling_3d_scale = [0.62, 0.8, 1.0, 1.0][quality]
	# MSAA breaks the depth texture the water shader needs on the Mobile renderer -> use FXAA
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality >= 2 else Viewport.SCREEN_SPACE_AA_DISABLED
	if sun:
		sun.shadow_enabled = quality > 0
		sun.directional_shadow_max_distance = [40.0, 75.0, 150.0, 220.0][quality]
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.shadow_blur = 1.5
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.001)))

# ---- saving -------------------------------------------------------------
func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func write_save(d: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))

func read_save() -> Dictionary:
	if not has_save():
		return {}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}

func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

# ---- shared combat helpers ------------------------------------------------
func explosion_damage(pos: Vector3, radius: float, dmg: float, source: String = "") -> void:
	Fx.explosion(pos, radius)
	noise.emit(pos, 140.0, "explosion")
	for n in get_tree().get_nodes_in_group("damageable"):
		if not is_instance_valid(n):
			continue
		var np: Vector3 = (n as Node3D).global_position + Vector3(0, 1.0, 0)
		var d := np.distance_to(pos)
		if d > radius:
			continue
		var f := 1.0 - d / radius
		n.take_hit(dmg * f, np, (np - pos).normalized(), false, source)
	if player and is_instance_valid(player):
		var pp: Vector3 = player.global_position + Vector3(0, 1.0, 0)
		var pd := pp.distance_to(pos)
		if pd < radius:
			player.take_damage(dmg * 0.8 * (1.0 - pd / radius), pos)
			player.shake(0.25 * (1.0 - pd / radius) + 0.05)

func enemy_damage_mult() -> float:
	return [0.6, 1.0, 1.4][difficulty]

func enemy_sight_mult() -> float:
	return [0.75, 1.0, 1.3][difficulty]

func enemy_health_mult() -> float:
	return [0.8, 1.0, 1.25][difficulty]

func record_time(mission: int, seconds: float) -> bool:
	var key := str(mission)
	if not records.has(key) or seconds < float(records[key]):
		records[key] = seconds
		save_settings()
		return true
	return false

func record_text(mission: int) -> String:
	var key := str(mission)
	if not records.has(key):
		return "ще не пройдено"
	var s := float(records[key])
	return "рекорд %d:%02d" % [int(s) / 60, int(s) % 60]

func unlock(id: String) -> void:
	if ach.has(id):
		return
	ach[id] = true
	save_settings()
	if hud:
		hud.toast("ДОСЯГНЕННЯ: " + Achievements.title(id))
	Sfx.play("pickup")

func ach_event(kind: String) -> void:
	ach_stats[kind] = int(ach_stats.get(kind, 0)) + 1
	var n: int = ach_stats[kind]
	match kind:
		"kill":
			unlock("first_blood")
			if n >= 50:
				unlock("veteran")
		"knife_kill":
			if n >= 5:
				unlock("silent")
		"barrel":
			if n >= 10:
				unlock("demolition")
	if heads >= 5:
		unlock("sniper")
	if n % 5 == 0:
		save_settings()

func earn(amount: int, reason: String = "") -> void:
	if amount <= 0:
		return
	money += amount
	earned_this_mission += amount
	if hud:
		hud.money_popup(amount, reason)
	save_settings()
