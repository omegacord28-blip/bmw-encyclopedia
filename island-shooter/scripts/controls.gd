extends Node
## Unified input: touch controls and keyboard/mouse (for desktop testing) write here,
## the player and vehicles read from here.

var move := Vector2.ZERO        # x: right, y: forward
var touch_move := Vector2.ZERO
var look_px := Vector2.ZERO
var held := {"fire": false, "interact": false, "sprint": false}
var slot_request := -1
var _edges := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func press(action: String) -> void:
	_edges[action] = true

func take(action: String) -> bool:
	if _edges.has(action):
		_edges.erase(action)
		return true
	return false

func consume_look() -> Vector2:
	var v := look_px
	look_px = Vector2.ZERO
	return v

func reset() -> void:
	_edges.clear()
	look_px = Vector2.ZERO
	touch_move = Vector2.ZERO
	for k in held:
		held[k] = false

func _process(_delta: float) -> void:
	var kb := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S)))
	if kb.length() > 1.0:
		kb = kb.normalized()
	move = touch_move if touch_move.length() > kb.length() else kb
	held["sprint"] = Input.is_key_pressed(KEY_SHIFT) or touch_move.length() > 0.93

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: press("jump")
			KEY_C: press("crouch")
			KEY_R: press("reload")
			KEY_E: press("interact"); held["interact"] = true
			KEY_Q: press("swap")
			KEY_G: press("grenade")
			KEY_F: press("light")
			KEY_M: press("map")
			KEY_ESCAPE: press("pause")
			KEY_1: slot_request = 0
			KEY_2: slot_request = 1
			KEY_3: slot_request = 2
			KEY_4: slot_request = 3
	elif event is InputEventKey and not event.pressed and event.keycode == KEY_E:
		held["interact"] = false
	elif event is InputEventMouseButton and not Game.is_mobile:
		if event.button_index == MOUSE_BUTTON_LEFT:
			held["fire"] = event.pressed
			if event.pressed and not Game.is_mobile and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			press("aim")
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			press("swap")
	elif event is InputEventMouseMotion and not Game.is_mobile and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_px += event.relative
