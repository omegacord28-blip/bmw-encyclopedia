class_name Hostage
extends CharacterBody3D
## Rescued prisoner (mission 2). Waits in a cage, then follows the player and rides along in vehicles.

var following: bool = false
var _riding: Node3D = null
var _legs: Array[Node3D] = []
var _anim: float = 0.0
var _body: Node3D

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	floor_snap_length = 0.6
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	add_child(cs)
	_body = Node3D.new()
	add_child(_body)
	for sx in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(sx * 0.11, 0.8, 0)
		WeaponDefs._vb(leg, Vector3(0, -0.4, 0), Vector3(0.15, 0.8, 0.18), Color(0.25, 0.3, 0.45))
		_body.add_child(leg)
		_legs.append(leg)
	WeaponDefs._vb(_body, Vector3(0, 1.12, 0), Vector3(0.44, 0.6, 0.26), Color(0.9, 0.88, 0.8))
	WeaponDefs._vb(_body, Vector3(0, 1.48, 0), Vector3(0.15, 0.16, 0.15), Color(0.72, 0.52, 0.38))
	WeaponDefs._vb(_body, Vector3(0, 1.58, 0.04), Vector3(0.2, 0.12, 0.2), Color(0.18, 0.1, 0.06))
	for sx in [-1.0, 1.0]:
		WeaponDefs._vb(_body, Vector3(sx * 0.29, 1.15, 0), Vector3(0.1, 0.5, 0.1), Color(0.72, 0.52, 0.38))
	var tag := Label3D.new()
	tag.text = "Полонена"
	tag.position = Vector3(0, 2.0, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.005
	tag.font_size = 40
	tag.outline_size = 8
	tag.modulate = Color(0.6, 1.0, 0.7)
	add_child(tag)

func _physics_process(delta: float) -> void:
	var p := Game.player as Player
	if not following or p == null or p.dead:
		velocity = Vector3(0, -2.0 if is_on_floor() else velocity.y - 20.0 * delta, 0)
		move_and_slide()
		return
	# ride along in the player's vehicle
	if p.in_vehicle != null:
		_riding = p.in_vehicle as Node3D
		visible = false
		global_position = _riding.global_position + Vector3(0, 0.5, 0)
		velocity = Vector3.ZERO
		return
	if _riding != null:
		_riding = null
		visible = true
		_place_near(p, p.global_transform.basis.x * 1.6)
	var to := p.global_position - global_position
	to.y = 0.0
	var d := to.length()
	if d > 45.0:
		_place_near(p, p.global_transform.basis.z * 3.0)
		return
	var speed := 0.0
	if d > 3.2:
		speed = 6.0 if d > 9.0 else 3.6
	var dir := to.normalized() if d > 0.1 else Vector3.ZERO
	velocity.x = move_toward(velocity.x, dir.x * speed, 25.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, 25.0 * delta)
	velocity.y = -2.0 if is_on_floor() else velocity.y - 20.0 * delta
	if speed > 0.0:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-8.0 * delta))
	move_and_slide()
	var hs := Vector2(velocity.x, velocity.z).length()
	_anim += delta * (3.0 + hs * 1.6)
	var sw := sin(_anim) * clampf(hs / 3.0, 0.0, 1.0) * 0.7
	_legs[0].rotation.x = sw
	_legs[1].rotation.x = -sw

func _place_near(p: Player, off: Vector3) -> void:
	var w := Game.world as IslandWorld
	var pos := p.global_position + off
	pos.y = maxf(w.get_height(pos.x, pos.z), w.water_level_at(pos.x, pos.z) - 1.0) + 0.3
	global_position = pos
	velocity = Vector3.ZERO

func near_player(radius: float) -> bool:
	var p := Game.player as Player
	if p == null:
		return false
	return _riding != null or global_position.distance_to(p.global_position) < radius
