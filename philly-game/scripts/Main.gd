extends Node3D
## Stage 0: Basic player, car, camera, touch controls. Clean minimal architecture.

enum State { ON_FOOT, IN_CAR }

const ENTER_DISTANCE := 4.5
const MAX_EXIT_SPEED := 8.0

var _state := State.ON_FOOT
var _player: Player
var _car: Car
var _cam: ChaseCamera
var _hud: Hud
var _env: Environment
var _sun: DirectionalLight3D
var _spawn_car := Transform3D.IDENTITY


func _ready() -> void:
	_setup_inputs()
	_setup_environment()

	_hud = Hud.new()
	add_child(_hud)

	_cam = ChaseCamera.new()
	add_child(_cam)
	_cam.current = true

	_player = Player.new()
	_car = Car.new()
	add_child(_player)
	add_child(_car)

	_spawn_at_origin()
	_reset_actors()
	_cam.exclude = [_player.get_rid(), _car.get_rid()]
	_hud.interact_pressed.connect(_on_interact)
	_hud.camera_pressed.connect(_cam.cycle_mode)


func _spawn_at_origin() -> void:
	var yaw := 0.0
	_spawn_car = Transform3D(Basis(Vector3.UP, yaw), Vector3(0.0, 1.0, -10.0))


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
		_cam.set_context(true)


func _process(delta: float) -> void:
	if _player == null:
		return
	if Input.is_action_just_pressed("interact"):
		_on_interact()
	if Input.is_action_just_pressed("cam_next"):
		_cam.cycle_mode()
	_player.visible = _state == State.ON_FOOT and _cam.mode != 2

	var active: Node3D = _player if _state == State.ON_FOOT else _car
	var near_car := _player.global_position.distance_to(_car.global_position) <= ENTER_DISTANCE
	var can_exit := _car.linear_velocity.length() <= MAX_EXIT_SPEED
	_hud.set_context(_state == State.IN_CAR,
		(_state == State.ON_FOOT and near_car) or (_state == State.IN_CAR and can_exit))
	_hud.update_info("%.0f FPS | x %.0f z %.0f" % [
		Engine.get_frames_per_second(), active.global_position.x, active.global_position.z],
		"", _car.speed_kmh())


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
	_env = env
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_light_color = Color(0.72, 0.78, 0.86)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = false
	_sun.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	add_child(_sun)

	# Simple ground plane for testing
	var ground := MeshInstance3D.new()
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(500, 500)
	ground.mesh = plane_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.4, 0.5, 0.3)
	ground.material_override = mat
	var static_body := StaticBody3D.new()
	static_body.add_child(ground)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(500, 1, 500)
	shape.shape = box
	shape.position.y = -0.5
	static_body.add_child(shape)
	add_child(static_body)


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
