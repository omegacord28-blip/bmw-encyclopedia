extends Node
## Global state: settings, references to the main objects, save data.

signal settings_changed

const SETTINGS_PATH := "user://settings.cfg"
const SAVE_PATH := "user://save.json"

var sensitivity: float = 1.0
var quality: int = 1            # 0 low, 1 medium, 2 high
var day_night: bool = true
var volume: float = 1.0
var invert_y: bool = false

# Live references (untyped on purpose: avoids cyclic script dependencies).
var world = null
var player = null
var hud = null
var main = null

var is_mobile: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	is_mobile = OS.has_feature("mobile") or OS.has_feature("android")
	load_settings()

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	sensitivity = cf.get_value("input", "sensitivity", 1.0)
	invert_y = cf.get_value("input", "invert_y", false)
	quality = cf.get_value("video", "quality", 1)
	day_night = cf.get_value("video", "day_night", true)
	volume = cf.get_value("audio", "volume", 1.0)

func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("input", "sensitivity", sensitivity)
	cf.set_value("input", "invert_y", invert_y)
	cf.set_value("video", "quality", quality)
	cf.set_value("video", "day_night", day_night)
	cf.set_value("audio", "volume", volume)
	cf.save(SETTINGS_PATH)
	settings_changed.emit()

func view_far() -> float:
	return [450.0, 700.0, 1100.0][quality]

func veg_scale() -> float:
	return [0.7, 1.0, 1.3][quality]

func apply_graphics(vp: Viewport, sun: DirectionalLight3D) -> void:
	vp.scaling_3d_scale = [0.62, 0.8, 1.0][quality]
	vp.msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	if sun:
		sun.shadow_enabled = quality > 0
		sun.directional_shadow_max_distance = [40.0, 70.0, 130.0][quality]
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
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
