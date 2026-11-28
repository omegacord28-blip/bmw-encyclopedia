extends Node3D
## Stage 3: walk, drive, traffic lights with synced cycles, NPC traffic on the OSM road graph.

enum State { ON_FOOT, IN_CAR }

const ENTER_DISTANCE := 4.5
const MAX_EXIT_SPEED := 8.0   # m/s

var _state := State.ON_FOOT
var _cam: ChaseCamera
var _loader: ChunkLoader
var _hud: Hud
var _player: Player
var _car: Car
var _graph: RoadGraph
var _lights: TrafficLights
var _traffic: TrafficManager
var _hud_timer := 0.0
var _spawn_car := Transform3D.IDENTITY
var _meta: Dictionary = {}


func _ready() -> void:
	_setup_inputs()
	_setup_environment()

	_hud = Hud.new()
	add_child(_hud)
	_cam = ChaseCamera.new()
	add_child(_cam)
	_cam.current = true

	_meta = WorldData.load_meta()
	if _meta.is_empty():
		_hud.set_notice("No map data. Run tools/fetch_osm.py and tools/convert.py (see README).")
		_cam.position = Vector3(0, 30, 0)
		return
	if _meta.get("synthetic", false):
		_hud.set_notice("SYNTHETIC SAMPLE DATA — not a real map")

	_player = Player.new()
	_car = Car.new()
	add_child(_player)
	add_child(_car)
	_loader = ChunkLoader.new()
	_loader.name = "ChunkLoader"
	add_child(_loader)
	_loader.setup(_meta, _player)

	_graph = RoadGraph.new()
	if _graph.load_world():
		_lights = TrafficLights.new()
		_lights.name = "TrafficLights"
		add_child(_lights)
		_lights.setup(_graph)
		_traffic = TrafficManager.new()
		_traffic.name = "Traffic"
		add_child(_traffic)
		_traffic.setup(_graph, _lights, _player, _car, _player)
	else:
		push_warning("graph.osmc missing: no traffic. Re-run tools/convert.py")

	_find_spawn()
	_reset_actors()
	_cam.exclude = [_player.get_rid(), _car.get_rid()]
	_hud.interact_pressed.connect(_on_interact)
	_hud.camera_pressed.connect(_cam.cycle_mode)


## Puts the car on a straight stretch of a main road close to the map centre.
func _find_spawn() -> void:
	var best := INF
	var pos := Vector2.ZERO
	var dir := Vector2(0, -1)
	for s: Dictionary in WorldData.load_streets():
		var penalty := 0.0 if String(s["hw"]) in ["primary", "secondary", "tertiary"] else 150.0
		var pts: Array = s["p"]
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			if a.distance_to(b) < 25.0:
				continue
			var mid := (a + b) * 0.5
			if mid.length() + penalty < best:
				best = mid.length() + penalty
				pos = mid
				dir = (b - a).normalized()
	var right := Vector2(-dir.y, dir.x)
	var p := pos + right * 1.8   # right-hand lane
	var yaw := atan2(-dir.x, -dir.y)
	_spawn_car = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, 1.0, p.y))


func _reset_actors() -> void:
	_state = State.ON_FOOT
	_car.driven = false
	_car.global_transform = _spawn_car
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO
	var side := _spawn_car.basis.x * 3.6
	_player.set_active(true)
	_player.global_position = _spawn_car.origin + side + Vector3(0, 0.3, 0)
	_player.velocity = Vector3.ZERO
	_loader.target = _player
	_loader.ensure_loaded_at(_spawn_car.origin)
	_cam.set_context(true)
	_cam.yaw = _spawn_car.basis.get_euler().y


func _on_interact() -> void:
	if _player == null:
		return
	if _state == State.ON_FOOT:
		if _player.global_position.distance_to(_car.global_position) > ENTER_DISTANCE:
			return
		_state = State.IN_CAR
		_player.set_active(false)
		_car.driven = true
		_loader.target = _car
		_cam.set_context(false)
	else:
		if _car.linear_velocity.length() > MAX_EXIT_SPEED:
			return
		_state = State.ON_FOOT
		_car.driven = false
		_car.throttle = 0.0
		_car.brake_in = 0.0
		_car.steer_in = 0.0
		_player.global_position = _car.global_position - _car.global_transform.basis.x * 2.4 + Vector3(0, 0.3, 0)
		_player.velocity = Vector3.ZERO
		_player.set_active(true)
		_loader.target = _player
		_cam.set_context(true)


func _process(delta: float) -> void:
	if _player == null:
		return
	if Input.is_action_just_pressed("interact"):
		_on_interact()
	if Input.is_action_just_pressed("cam_next"):
		_cam.cycle_mode()
	_player.visible = _state == State.ON_FOOT and _cam.mode != 2
	if _traffic != null:
		_traffic.reference = _loader.target
		_traffic.player_on_foot = _state == State.ON_FOOT

	_hud_timer -= delta
	if _hud_timer > 0.0:
		return
	_hud_timer = 0.2
	var active: Node3D = _player if _state == State.ON_FOOT else _car
	var near_car := _player.global_position.distance_to(_car.global_position) <= ENTER_DISTANCE
	var can_exit := _car.linear_velocity.length() <= MAX_EXIT_SPEED
	_hud.set_context(_state == State.IN_CAR,
		(_state == State.ON_FOOT and near_car) or (_state == State.IN_CAR and can_exit))
	var npc_n := _traffic.npc_count() if _traffic != null else 0
	_hud.update_info("%d FPS  |  chunks %d (+%d)  |  cars %d  |  x %.0f z %.0f" % [
		Engine.get_frames_per_second(), _loader.loaded_count(), _loader.pending_count(), npc_n,
		active.global_position.x, active.global_position.z],
		_loader.street_at(active.global_position), _car.speed_kmh())


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var move := _hud.get_move()
	if _state == State.ON_FOOT:
		_player.move_input = move
		_player.cam_yaw = _cam.yaw
		_cam.look_input = _hud.get_look()
		_cam.follow(delta, _player.global_position, _cam.yaw)
		if _player.global_position.y < -30.0:
			_reset_actors()
	else:
		_car.steer_in = move.x
		_car.throttle = _hud.get_throttle()
		_car.brake_in = _hud.get_brake()
		_cam.look_input = Vector2.ZERO
		_cam.follow(delta, _car.global_position, _car.heading())
		if _car.global_position.y < -30.0:
			_reset_actors()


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
		"interact": KEY_F, "cam_next": KEY_C,
	}
	for action: String in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
