class_name Hud
extends CanvasLayer
## Info labels + touch controls. Keyboard and touch are merged in the get_*()
## helpers, so game code never cares where the input came from.

signal interact_pressed
signal camera_pressed
signal map_pressed
signal menu_pressed
signal tune_pressed
signal radio_pressed

## Steering modes (setting "steer_mode").
enum { STEER_STICK, STEER_ARROWS, STEER_WHEEL, STEER_TILT }
const TILT_RANGE := 4.5          # m/s2 of sideways acceleration for full lock (about 27 degrees of tilt)
const TILT_DEAD := 0.05

var move_stick := VirtualJoystick.new()
var look_stick := VirtualJoystick.new()
var wheel := SteeringWheel.new()
var left_btn := TouchButton.new("", 66.0, Color(0.45, 0.8, 1.0), "left")
var right_btn := TouchButton.new("", 66.0, Color(0.45, 0.8, 1.0), "right")
var tilt_bar := TiltBar.new()
var gas_btn := TouchButton.new("ГАЗ", 78.0, Color(0.3, 0.95, 0.4))
var brake_btn := TouchButton.new("ГАЛЬМО", 62.0, Color(1.0, 0.3, 0.25))
var interact_btn := TouchButton.new("Сісти", 62.0, Color(1.0, 0.85, 0.2))
var tune_btn := TouchButton.new("Тюнінг", 54.0, Color(0.25, 0.85, 1.0))
var cam_btn := TouchButton.new("Камера", 46.0, Color(0.75, 0.88, 1.0))
var map_btn := TouchButton.new("Карта", 46.0, Color(0.75, 0.88, 1.0))
var radio_btn := TouchButton.new("Радіо", 46.0, Color(0.85, 0.7, 1.0))
var menu_btn := TouchButton.new("Меню", 46.0, Color(1.0, 1.0, 1.0))
var settings := SettingsScreen.new()
var shop := ShopScreen.new()
var map := MapScreen.new()

# settings (see SaveData.SETTINGS); apply_settings() reads them
var steer_mode := STEER_STICK
var left_hand := false
var sensitivity := 1.0
var button_scale := 1.0
var button_opacity := 0.9
var tilt_invert := false
var tilt_neutral := 0.0
var tilt_override: Variant = null      # tests: a Vector3 that replaces the accelerometer
var minimap := Minimap.new()
var stars := StarsDisplay.new()
var bars := HealthBars.new()

var _info := Label.new()
var _street := Label.new()
var _notice := Label.new()
var _speed := Label.new()
var _clock := Label.new()
var _mission := Label.new()
var _money := Label.new()
var _navigation := Label.new()
var _toast := Label.new()
var _toast_time := 0.0
var _big := Label.new()
var _attrib := Label.new()
var _flash := ColorRect.new()
var _big_time := 0.0
var _credits := Credits.new()
var _in_car := false
var _can_interact := false
var _can_tune := false
var _jack := false
var _arrow := 0.0                 # eased value of the two arrow buttons
var _tilt := 0.0                  # filtered tilt steering


func _ready() -> void:
	_flash.color = Color(0.85, 0.0, 0.0, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	process_mode = Node.PROCESS_MODE_ALWAYS       # the map screen runs while the game is paused
	for c: Control in [move_stick, look_stick, wheel, left_btn, right_btn, tilt_bar, gas_btn, brake_btn, interact_btn, tune_btn, cam_btn, map_btn, radio_btn,
			menu_btn, _attrib, minimap, stars, bars, _clock, _mission, _money, _navigation, _toast, _big, _info, _street, _notice,
			_speed, _credits, map, settings, shop]:
		add_child(c)
	settings.hud = self
	_style(_info, 22, 6)
	_style(_street, 34, 8)
	_style(_speed, 54, 8)
	_style(_clock, 30, 6)
	_style(_mission, 22, 5)
	_style(_money, 30, 6)
	_style(_navigation, 20, 5)
	_style(_toast, 40, 8)
	_style(_big, 84, 14)
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_money.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	_mission.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	_navigation.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
	_toast.add_theme_color_override("font_color", Color(1.0, 1.0, 0.7))
	_mission.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_navigation.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style(_notice, 24, 6)
	_notice.add_theme_color_override("font_color", Color(1, 0.8, 0.2))

	interact_btn.tapped.connect(func() -> void: interact_pressed.emit())
	cam_btn.tapped.connect(func() -> void: camera_pressed.emit())
	menu_btn.tapped.connect(func() -> void: menu_pressed.emit())
	tune_btn.tapped.connect(func() -> void: tune_pressed.emit())
	radio_btn.tapped.connect(func() -> void: radio_pressed.emit())
	_attrib.text = "© учасники OpenStreetMap · ліцензія ODbL · висоти: USGS 3DEP"
	_style(_attrib, 15, 4)
	_attrib.modulate = Color(1, 1, 1, 0.75)
	_attrib.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.clicked.connect(func(_p: Vector2) -> void: map_pressed.emit())
	map_btn.tapped.connect(func() -> void: map_pressed.emit())

	get_viewport().size_changed.connect(_layout)
	apply_settings()


func _style(l: Label, size: int, outline: int) -> void:
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)


func _place(c: Control, center: Vector2) -> void:
	c.position = center - c.size * 0.5


## Reads the control settings from the profile and rebuilds the layout.
func apply_settings() -> void:
	steer_mode = int(SaveData.get_setting("steer_mode"))
	left_hand = bool(SaveData.get_setting("left_hand"))
	sensitivity = float(SaveData.get_setting("sensitivity"))
	button_scale = float(SaveData.get_setting("button_scale"))
	button_opacity = float(SaveData.get_setting("button_opacity"))
	tilt_invert = bool(SaveData.get_setting("tilt_invert"))
	tilt_neutral = float(SaveData.get_setting("tilt_neutral"))
	for c: Control in _touch_controls():
		if c is TouchButton:
			(c as TouchButton).set_scale_factor(button_scale)
		else:
			# the wheel is the biggest control: it stops growing at 115 % so the action button still fits above it
			c.call("set_scale_factor", minf(button_scale, 1.15) if c == wheel else button_scale)
		c.modulate.a = button_opacity
	_layout()
	set_context(_in_car, _can_interact, _jack, _can_tune)


func _touch_controls() -> Array[Control]:
	return [move_stick, look_stick, wheel, left_btn, right_btn, tilt_bar, gas_btn, brake_btn, interact_btn, tune_btn, cam_btn, map_btn, radio_btn, menu_btn]


## x of a point `x` px from the left edge; with left-hand mode it is mirrored to the right edge.
func _mx(x: float, w: float) -> float:
	return w - x if left_hand else x


func _layout() -> void:
	layout_for(Vector2(get_viewport().get_visible_rect().size))


## Places everything for a screen of size `s` (also used by the tests with other sizes).
func layout_for(s: Vector2) -> void:
	var pad := 28.0
	# bottom-left (bottom-right when left-handed): move stick / steering; opposite side: pedals, look stick
	for c: Control in [move_stick, wheel]:
		c.position = Vector2(_mx(pad, s.x) - (c.size.x if left_hand else 0.0), s.y - c.size.y - pad)
	var ar := left_btn.radius
	_place(left_btn, Vector2(_mx(pad + ar, s.x), s.y - pad - ar - 10.0))
	_place(right_btn, Vector2(_mx(pad + ar * 3.0 + 26.0, s.x), s.y - pad - ar - 10.0))
	tilt_bar.position = Vector2(_mx(pad, s.x) - (tilt_bar.size.x if left_hand else 0.0), s.y - tilt_bar.size.y - pad - 10.0)
	var gr := gas_btn.radius
	var br := brake_btn.radius
	var rx := func(x: float) -> float: return s.x - x if not left_hand else x
	_place(gas_btn, Vector2(rx.call(pad + gr), s.y - pad - gr - 10.0))
	_place(brake_btn, Vector2(rx.call(pad + gr * 2.0 + 26.0 + br), s.y - pad - br - 10.0))
	look_stick.position = Vector2(s.x - look_stick.size.x - pad if not left_hand else pad, s.y - look_stick.size.y - pad)
	# the action button always sits on the right, above whatever stands in the right-hand corner: the pedals and
	# the look stick, or (left-handed) the steering controls
	var stack_top := minf(gas_btn.position.y, look_stick.position.y + look_stick.size.y * 0.5 - look_stick.radius)
	var stack_x := look_stick.position.x + look_stick.size.x * 0.5
	if left_hand:
		stack_top = minf(minf(move_stick.position.y + move_stick.size.y * 0.5 - move_stick.radius, wheel.position.y + wheel.size.y * 0.5 - wheel.radius),
			minf(left_btn.position.y, tilt_bar.position.y))
		stack_x = move_stick.position.x + move_stick.size.x * 0.5
	_place(interact_btn, Vector2(stack_x, stack_top - 16.0 - interact_btn.radius))
	_place(tune_btn, Vector2(stack_x - interact_btn.radius - 14.0 - tune_btn.radius, stack_top - 16.0 - interact_btn.radius))
	# top right: camera, map, menu
	var tr := menu_btn.radius
	var ty := 62.0 + tr
	_place(menu_btn, Vector2(s.x - 14.0 - tr, ty))
	_place(map_btn, Vector2(s.x - 14.0 - tr * 3.0 - 14.0, ty))
	_place(cam_btn, Vector2(s.x - 14.0 - tr * 5.0 - 28.0, ty))
	_place(radio_btn, Vector2(s.x - 14.0 - tr * 7.0 - 42.0, ty))
	map.position = Vector2.ZERO
	map.size = s
	settings.position = Vector2.ZERO
	settings.size = s
	settings.layout()
	shop.position = Vector2.ZERO
	shop.size = s
	shop.layout()
	_attrib.position = Vector2(s.x * 0.5 - 150, s.y - 26)
	minimap.position = Vector2(14, 104)
	_clock.position = Vector2(s.x * 0.5 - 40, 56)
	var row_left := s.x - 14.0 - tr * 7.0 - 42.0 - tr          # the mission line stays clear of the top-right buttons
	var mission_w := minf(s.x * 0.6, (row_left - s.x * 0.5 - 8.0) * 2.0)
	_mission.add_theme_font_size_override("font_size", int(clampf(22.0 * mission_w / 820.0, 14.0, 22.0)))     # the hint shrinks to fit
	_mission.size = Vector2(mission_w, 34)
	_mission.position = Vector2(s.x * 0.5 - mission_w * 0.5, 96)
	_money.position = Vector2(14, 342)
	bars.position = Vector2(14, 386)
	_flash.size = s
	_navigation.size = Vector2(s.x * 0.6, 50)
	_navigation.position = Vector2(s.x * 0.2, 136)
	_toast.size = Vector2(s.x * 0.8, 50)
	_toast.position = Vector2(s.x * 0.1, 150)
	_big.size = Vector2(s.x, 120)
	_big.position = Vector2(0, s.y * 0.32)
	stars.position = Vector2(s.x - stars.size.x - 16, 14)
	_info.position = Vector2(14, 10)
	_street.position = Vector2(s.x * 0.5 - 200, 14)
	_speed.position = Vector2(s.x * 0.5 - 90, s.y - 90)
	_notice.position = Vector2(14, 70)
	_credits.position = (s - _credits.custom_minimum_size) * 0.5
	_credits.z_index = 10


## Shows the controls that make sense right now. In a car only the chosen steering control is shown.
func set_context(in_car: bool, can_interact: bool, jack := false, can_tune := false) -> void:
	_in_car = in_car
	_can_interact = can_interact
	_jack = jack
	_can_tune = can_tune and in_car
	look_stick.visible = not in_car
	move_stick.visible = not in_car or steer_mode == STEER_STICK
	wheel.visible = in_car and steer_mode == STEER_WHEEL
	left_btn.visible = in_car and steer_mode == STEER_ARROWS
	right_btn.visible = in_car and steer_mode == STEER_ARROWS
	tilt_bar.visible = in_car and steer_mode == STEER_TILT
	gas_btn.visible = in_car
	brake_btn.visible = in_car
	_speed.visible = in_car
	interact_btn.visible = can_interact
	tune_btn.visible = _can_tune
	radio_btn.visible = in_car
	interact_btn.set_label("Вийти" if in_car else ("Викрасти" if jack else "Сісти"))


func show_credits() -> void:
	_credits.visible = true


func set_mission(text: String) -> void:
	_mission.text = text


func set_money(amount: int) -> void:
	_money.text = "$ %d" % amount


func toast(text: String, seconds := 3.5) -> void:
	_toast.text = text
	_toast_time = seconds


## Red screen flash when the player gets hurt (stronger for bigger hits).
func damage_flash(amount: float) -> void:
	_flash.color.a = clampf(0.15 + amount / 120.0, 0.15, 0.55)


## Big centred message (BUSTED, ESCAPED...).
func big_message(text: String, col: Color, seconds := 3.0) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", col)
	_big_time = seconds


func _process(delta: float) -> void:
	_update_steering(delta)
	if _flash.color.a > 0.0:
		_flash.color.a = maxf(_flash.color.a - delta * 0.9, 0.0)
	if _big_time > 0.0:
		_big_time -= delta
		if _big_time <= 0.0:
			_big.text = ""
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			_toast.text = ""


func set_clock(text: String) -> void:
	_clock.text = text


func set_notice(text: String) -> void:
	_notice.text = text


func update_info(text: String, street: String, speed_kmh: float) -> void:
	_info.text = text
	_street.text = street
	_speed.text = "%d км/год" % int(round(speed_kmh))


## Walking: keyboard + the left stick.
func get_move() -> Vector2:
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return (kb + move_stick.output).limit_length(1.0)


## Driving: -1 (left) .. +1 (right) from the keyboard and the chosen steering control.
func get_steer() -> float:
	var touch := 0.0
	match steer_mode:
		STEER_STICK:
			touch = move_stick.output.x
		STEER_ARROWS:
			touch = _arrow
		STEER_WHEEL:
			touch = wheel.output
		STEER_TILT:
			touch = _tilt
	return clampf(Input.get_axis("move_left", "move_right") + touch * sensitivity, -1.0, 1.0)


func _raw_tilt() -> Vector3:
	return tilt_override if tilt_override is Vector3 else Input.get_accelerometer()


## Tilt steering is relative to the pose you calibrated in: tilt the phone like a steering wheel.
func calibrate_tilt() -> void:
	tilt_neutral = _raw_tilt().x
	SaveData.set_setting("tilt_neutral", tilt_neutral)


## The current tilt reading as a steering value, before filtering (-1..1).
func tilt_value() -> float:
	# the accelerometer reports minus gravity: the right edge down gives a negative x
	var v := -(_raw_tilt().x - tilt_neutral) / TILT_RANGE
	if tilt_invert:
		v = -v
	var m := absf(v)
	return 0.0 if m < TILT_DEAD else signf(v) * minf((m - TILT_DEAD) / (1.0 - TILT_DEAD), 1.0)


func _update_steering(delta: float) -> void:
	var target := (1.0 if right_btn.held else 0.0) - (1.0 if left_btn.held else 0.0)
	_arrow = move_toward(_arrow, target, (3.4 if target != 0.0 else 8.0) * delta)
	_tilt = lerpf(_tilt, tilt_value(), 1.0 - exp(-10.0 * delta))
	tilt_bar.value = _tilt


func get_look() -> Vector2:
	return look_stick.output


func get_throttle() -> float:
	return maxf(Input.get_action_strength("move_forward"), 1.0 if gas_btn.held else 0.0)


func get_brake() -> float:
	return maxf(Input.get_action_strength("move_back"), 1.0 if brake_btn.held else 0.0)


## GPS line: next turn, metres to it, metres to the destination. Empty text hides it.
func set_navigation(turn_text: String, distance: int, total: int = -1) -> void:
	if turn_text == "":
		_navigation.text = ""
		return
	var tail := "" if total < 0 else ("  ·  до цілі %s" % (("%.1f км" % (total / 1000.0)) if total >= 1000 else ("%d м" % total)))
	_navigation.text = "%s\n%d м%s" % [turn_text, distance, tail]
