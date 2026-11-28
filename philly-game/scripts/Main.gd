extends Node3D
## Stage 1: static OSM city, free-fly camera, chunk streaming.

const SPAWN_HEIGHT := 70.0

var _cam: FlyCamera
var _loader: ChunkLoader
var _hud: Hud
var _hud_timer := 0.0
var _meta: Dictionary = {}


func _ready() -> void:
	_setup_inputs()
	_setup_environment()

	_meta = WorldData.load_meta()
	_cam = FlyCamera.new()
	_cam.name = "FlyCamera"
	add_child(_cam)
	_cam.current = true
	_cam.position = Vector3(0.0, SPAWN_HEIGHT, 0.0)

	_hud = Hud.new()
	add_child(_hud)

	if _meta.is_empty():
		_hud.set_notice("No map data. Run tools/fetch_osm.py and tools/convert.py (see README).")
		return
	if _meta.get("synthetic", false):
		_hud.set_notice("SYNTHETIC SAMPLE DATA — not a real map")
	_loader = ChunkLoader.new()
	_loader.name = "ChunkLoader"
	add_child(_loader)
	_loader.setup(_meta, _cam)


func _process(delta: float) -> void:
	_cam.move_stick = _hud.move_stick.output
	_cam.look_stick = _hud.look_stick.output
	_cam.vertical = _hud.vertical
	_hud_timer -= delta
	if _hud_timer > 0.0:
		return
	_hud_timer = 0.25
	var text := "%d FPS" % Engine.get_frames_per_second()
	var street := ""
	if _loader != null:
		text += "  |  chunks %d (+%d)  |  x %.0f z %.0f" % [
			_loader.loaded_count(), _loader.pending_count(), _cam.position.x, _cam.position.z]
		street = _loader.street_at(_cam.global_position)
	_hud.update_info(text, street)


func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_light_color = Color(0.72, 0.78, 0.86)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = false   # shadows are too costly for the mobile target
	add_child(sun)


func _setup_inputs() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"move_up": KEY_E, "move_down": KEY_Q, "sprint": KEY_SHIFT,
	}
	for action: String in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
