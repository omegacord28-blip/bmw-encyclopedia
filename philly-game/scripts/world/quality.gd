class_name Quality
extends Node
## Graphics quality: three presets, and an automatic step down when the frame rate stays under
## FPS_FLOOR (it never steps up on its own, so it cannot oscillate; the player can pick any level).
## Low: 75 % render scale, per-vertex lighting, 2-chunk view. Medium: native resolution, per-pixel
## lighting. High: + 2x MSAA, sun shadows, 3-chunk view, denser traffic.

signal changed(level: int, automatic: bool)

const NAMES := ["Низька", "Середня", "Висока"]
const FPS_FLOOR := 27.0
const BAD_SECONDS := 5            # consecutive seconds under the floor before stepping down
const GRACE := 12.0               # seconds after start / after a change before judging the frame rate
const PRESETS := [
	{"scale": 0.75, "msaa": Viewport.MSAA_DISABLED, "pixel": false, "shadows": false, "radius": 2.0,
		"trees": 140.0, "npcs": 8, "peds": 28, "rain": 0.35},
	{"scale": 1.0, "msaa": Viewport.MSAA_DISABLED, "pixel": true, "shadows": false, "radius": 2.6,
		"trees": 200.0, "npcs": 12, "peds": 40, "rain": 0.6},
	{"scale": 1.0, "msaa": Viewport.MSAA_2X, "pixel": true, "shadows": true, "radius": 3.0,
		"trees": 260.0, "npcs": 14, "peds": 50, "rain": 1.0},
]

var level := 2
var auto := true
var loader: ChunkLoader
var traffic: TrafficManager
var peds: PedestrianManager
var weather: Weather
var sun: DirectionalLight3D

var _bad := 0
var _grace := GRACE
var _tick := 1.0


func setup(l: ChunkLoader, t: TrafficManager, p: PedestrianManager, s: DirectionalLight3D) -> void:
	loader = l
	traffic = t
	peds = p
	sun = s
	var d := SaveData.load_data()
	level = int(d["quality"])
	auto = bool(d["auto_quality"])
	apply(level)


func label() -> String:
	return "Графіка: %s%s" % [NAMES[level], " (авто)" if auto else ""]


## Player taps the button: next level, automatic stepping off.
func cycle() -> void:
	auto = false
	apply((level + 1) % 3)
	SaveData.set_quality(level, auto)
	changed.emit(level, false)


## Picks a level from the settings screen; `automatic` = step down by itself when the frame rate is low.
func set_level(lv: int, automatic: bool) -> void:
	auto = automatic
	apply(lv)
	SaveData.set_quality(level, auto)


func apply(lv: int) -> void:
	level = clampi(lv, 0, 2)
	var p: Dictionary = PRESETS[level]
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = p["scale"]
		vp.msaa_3d = p["msaa"]
	WorldMaterials.set_per_pixel(p["pixel"])
	if TreeMeshes.material() != null:
		TreeMeshes.material().shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if p["pixel"] \
			else BaseMaterial3D.SHADING_MODE_PER_VERTEX
	ChunkBuilder.shadows = p["shadows"]
	ChunkBuilder.tree_range = p["trees"]
	ChunkBuilder.occluders = level >= 1                 # the occlusion test costs a little CPU: not on the low preset
	if sun != null:
		sun.shadow_enabled = p["shadows"]
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 85.0
		sun.shadow_bias = 0.08
	if loader != null:
		loader.load_radius = p["radius"]
		loader.unload_radius = p["radius"] + 1.5
		loader.apply_quality(p["shadows"], p["trees"])
	if traffic != null:
		traffic.max_npcs = p["npcs"]
	if peds != null:
		peds.limit = p["peds"]
	if weather != null:
		weather.set_density(p["rain"])
	_bad = 0
	_grace = GRACE


func _process(delta: float) -> void:
	_grace -= delta
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	if not auto or _grace > 0.0 or level == 0 or DisplayServer.get_name() == "headless":
		return
	if Engine.get_frames_per_second() < FPS_FLOOR:
		_bad += 1
		if _bad >= BAD_SECONDS:
			apply(level - 1)
			SaveData.set_quality(level, true)
			changed.emit(level, true)
	else:
		_bad = 0
