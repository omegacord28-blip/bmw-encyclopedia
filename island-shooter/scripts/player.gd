class_name Player
extends CharacterBody3D
## First-person player: walking, crouching, jumping, swimming. (Weapons come in stage 2.)

signal died
signal damaged(amount: float, from_pos: Vector3)

const WALK := 4.6
const SPRINT := 7.6
const CROUCH := 2.3
const SWIM := 3.4
const SWIM_FAST := 5.0
const JUMP := 5.2
const GRAV := 14.0

var head: Node3D
var cam: Camera3D
var capsule := CapsuleShape3D.new()
var col_shape := CollisionShape3D.new()

var pitch: float = 0.0
var crouching: bool = false
var swimming: bool = false
var underwater: bool = false
var in_vehicle: Node = null
var dead: bool = false

var health: float = 100.0
var max_health: float = 100.0
var armor: float = 0.0
var breath: float = 45.0
var noise_level: float = 0.0        # how audible the player is right now (metres)
var _head_h: float = 1.6
var _bob: float = 0.0
var _w: IslandWorld
var weapons: WeaponSystem
var _shake: float = 0.0
var interact_target: Node = null
var light: SpotLight3D

func _ready() -> void:
	Game.player = self
	_w = Game.world as IslandWorld
	collision_layer = 2
	collision_mask = 1 | 4
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.5
	capsule.radius = 0.35
	capsule.height = 1.8
	col_shape.shape = capsule
	col_shape.position.y = 0.9
	add_child(col_shape)
	head = Node3D.new()
	head.name = "Head"
	head.position.y = _head_h
	add_child(head)
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.fov = 75.0
	cam.near = 0.06
	cam.far = Game.view_far()
	head.add_child(cam)
	cam.current = true
	light = SpotLight3D.new()
	light.spot_range = 45.0
	light.spot_angle = 30.0
	light.light_energy = 3.0
	light.light_color = Color(1.0, 0.95, 0.8)
	light.shadow_enabled = false
	light.visible = false
	cam.add_child(light)
	weapons = WeaponSystem.new()
	weapons.name = "Weapons"
	add_child(weapons)
	weapons.setup(self)

func is_alive() -> bool:
	return not dead

func _physics_process(delta: float) -> void:
	if dead or in_vehicle:
		return
	_look()
	_update_interact(delta)
	var wl: float = _w.water_level_at(global_position.x, global_position.z)
	var depth: float = wl - global_position.y
	swimming = depth > 1.15
	if swimming:
		_swim(delta, wl)
	else:
		_walk(delta, depth)
	move_and_slide()
	# crouch height
	var target_h := 1.0 if crouching else 1.6
	if swimming:
		target_h = 1.5
	_head_h = lerpf(_head_h, target_h, 1.0 - exp(-12.0 * delta))
	_bob += delta * Vector2(velocity.x, velocity.z).length() * 1.6
	var bob_amt := 0.035 if is_on_floor() and not swimming else 0.0
	head.position.y = _head_h + sin(_bob) * bob_amt * clampf(Vector2(velocity.x, velocity.z).length() / 6.0, 0.0, 1.0)
	capsule.height = 1.2 if crouching else 1.8
	col_shape.position.y = capsule.height * 0.5
	# water state of the camera
	var cp := cam.global_position
	underwater = cp.y < _w.water_level_at(cp.x, cp.z) - 0.05
	_w.set_underwater(underwater)
	if underwater:
		breath -= delta
		if breath <= 0.0:
			take_damage(8.0 * delta, global_position, true)
	else:
		breath = minf(45.0, breath + delta * 12.0)

func _look() -> void:
	var l := Ctl.consume_look()
	var k := 0.0022 * Game.sensitivity * (cam.fov / 75.0)
	rotate_y(-l.x * k)
	pitch = clampf(pitch - l.y * k * (-1.0 if Game.invert_y else 1.0), deg_to_rad(-85.0), deg_to_rad(85.0))
	head.rotation.x = pitch

func _walk(delta: float, depth: float) -> void:
	if Ctl.take("crouch"):
		crouching = not crouching
	var dir := global_transform.basis * Vector3(Ctl.move.x, 0.0, -Ctl.move.y)
	var speed := WALK
	if crouching:
		speed = CROUCH
	elif Ctl.held["sprint"] and Ctl.move.y > 0.3:
		speed = SPRINT
	if depth > 0.25:
		speed *= 0.65
	var target := dir * speed
	var acc := 40.0 if is_on_floor() else 8.0
	velocity.x = move_toward(velocity.x, target.x, acc * delta)
	velocity.z = move_toward(velocity.z, target.z, acc * delta)
	if is_on_floor():
		if Ctl.take("jump"):
			velocity.y = JUMP
			crouching = false
		else:
			velocity.y = -2.0
	else:
		velocity.y -= GRAV * delta
		Ctl.take("jump")
	var moving := Vector2(velocity.x, velocity.z).length()
	noise_level = (0.0 if moving < 0.5 else (4.0 if crouching else (22.0 if speed >= SPRINT else 10.0))) * Shop.noise_mult()

func _swim(delta: float, wl: float) -> void:
	crouching = false
	Ctl.take("crouch")
	var fwd := -head.global_transform.basis.z
	var right := global_transform.basis.x
	var speed := SWIM_FAST if Ctl.held["sprint"] else SWIM
	var desired := (fwd * Ctl.move.y + right * Ctl.move.x) * speed
	if Ctl.take("jump"):
		velocity.y = 4.0
	if Ctl.move.length() < 0.1:
		desired.y = clampf((wl - 1.2 - global_position.y) * 3.0, -3.0, 3.0)
	elif global_position.y + 1.2 > wl and desired.y > 0.0:
		desired.y = 0.0
	velocity = velocity.lerp(desired, 1.0 - exp(-4.0 * delta))
	noise_level = 6.0 if Ctl.move.length() > 0.2 else 0.0

func take_damage(amount: float, from_pos: Vector3, silent: bool = false) -> void:
	if dead:
		return
	var a := amount
	if armor > 0.0 and not silent:
		var absorbed := minf(armor, a * 0.6)
		armor -= absorbed
		a -= absorbed
	health -= a
	if not silent:
		damaged.emit(amount, from_pos)
	if health <= 0.0:
		health = 0.0
		dead = true
		died.emit()

func heal(v: float) -> void:
	health = minf(max_health, health + v)

func add_armor(v: float) -> void:
	armor = minf(100.0, armor + v)

func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)

func _process(delta: float) -> void:
	if Ctl.take("light") and not dead:
		light.visible = not light.visible
		Sfx.play("swap")
	if _shake > 0.001:
		cam.h_offset = randf_range(-1.0, 1.0) * _shake * 0.15
		cam.v_offset = randf_range(-1.0, 1.0) * _shake * 0.15
		_shake = maxf(0.0, _shake - delta * 1.6)
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0

# ---- interaction (vehicles, terminal, ...) ----------------------------------
var _interact_t: float = 0.0

func _update_interact(delta: float) -> void:
	_interact_t -= delta
	if _interact_t <= 0.0:
		_interact_t = 0.12
		var best: Node = null
		var best_d := 3.6
		for n in get_tree().get_nodes_in_group("interactable"):
			if not is_instance_valid(n):
				continue
			var d := global_position.distance_to((n as Node3D).global_position)
			if d < best_d and n.get_prompt(self) != "":
				best_d = d
				best = n
		interact_target = best
		if Game.hud:
			Game.hud.prompt = best.get_prompt(self) if best else ""
			Game.hud.touch.interact_visible = best != null
			if best:
				Game.hud.touch.interact_label = best.get_prompt(self).get_slice(" ", 0).to_upper()
	if interact_target == null:
		return
	if interact_target.hold_time > 0.0:
		if Ctl.held["interact"]:
			interact_target.progress += delta / interact_target.hold_time
			if interact_target.progress >= 1.0:
				interact_target.progress = 0.0
				Ctl.held["interact"] = false
				interact_target.interact(self)
		else:
			interact_target.progress = maxf(0.0, interact_target.progress - delta * 2.0)
		Ctl.take("interact")
	elif Ctl.take("interact"):
		interact_target.interact(self)
