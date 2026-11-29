class_name Hud
extends CanvasLayer
## Info labels + touch controls. Keyboard and touch are merged in the get_*()
## helpers, so game code never cares where the input came from.

signal interact_pressed
signal camera_pressed
signal time_pressed
signal quality_pressed
signal weather_pressed

signal map_pressed

var move_stick := VirtualJoystick.new()
var look_stick := VirtualJoystick.new()
var gas_btn := TouchButton.new("ГАЗ", 75.0)
var brake_btn := TouchButton.new("ГАЛЬМО", 60.0)
var interact_btn := TouchButton.new("Сісти", 58.0)
var cam_btn := TouchButton.new("Камера", 46.0)
var time_btn := TouchButton.new("+3 год", 40.0)
var quality_btn := TouchButton.new("Графіка", 46.0)
var weather_btn := TouchButton.new("Погода", 46.0)
var map_btn := TouchButton.new("Карта", 46.0)
var map := MapScreen.new()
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
var _credits_btn := Button.new()
var _in_car := false


func _ready() -> void:
	_flash.color = Color(0.85, 0.0, 0.0, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	process_mode = Node.PROCESS_MODE_ALWAYS       # the map screen runs while the game is paused
	for c: Control in [move_stick, look_stick, gas_btn, brake_btn, interact_btn, cam_btn, time_btn, quality_btn, weather_btn, map_btn, _attrib,
			minimap, stars, bars, _clock, _mission, _money, _navigation, _toast, _big, _info, _street, _notice, _speed, _credits_btn, _credits, map]:
		add_child(c)
	_style(_info, 22, 6)
	_style(_street, 34, 8)
	_style(_speed, 54, 8)
	_style(_clock, 30, 6)
	_style(_mission, 26, 6)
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

	_credits_btn.text = "Автори"
	_credits_btn.custom_minimum_size = Vector2(150, 56)
	_credits_btn.pressed.connect(func() -> void: _credits.visible = not _credits.visible)
	interact_btn.tapped.connect(func() -> void: interact_pressed.emit())
	cam_btn.tapped.connect(func() -> void: camera_pressed.emit())
	time_btn.tapped.connect(func() -> void: time_pressed.emit())
	quality_btn.tapped.connect(func() -> void: quality_pressed.emit())
	weather_btn.tapped.connect(func() -> void: weather_pressed.emit())
	_attrib.text = "© учасники OpenStreetMap · ліцензія ODbL · висоти: USGS 3DEP"
	_style(_attrib, 15, 4)
	_attrib.modulate = Color(1, 1, 1, 0.75)
	_attrib.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.clicked.connect(func(_p: Vector2) -> void: map_pressed.emit())
	map_btn.tapped.connect(func() -> void: map_pressed.emit())

	get_viewport().size_changed.connect(_layout)
	set_context(false, false)
	_layout()


func _style(l: Label, size: int, outline: int) -> void:
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)


func _place(c: Control, center: Vector2) -> void:
	c.position = center - c.size * 0.5


func _layout() -> void:
	var s := Vector2(get_viewport().get_visible_rect().size)
	move_stick.position = Vector2(30, s.y - move_stick.size.y - 30)
	look_stick.position = Vector2(s.x - look_stick.size.x - 30, s.y - look_stick.size.y - 30)
	_place(gas_btn, Vector2(s.x - 120, s.y - 150))
	_place(brake_btn, Vector2(s.x - 300, s.y - 110))
	_place(interact_btn, Vector2(s.x - 90, s.y - 340))
	_place(cam_btn, Vector2(s.x - 70, 135))
	_place(time_btn, Vector2(s.x - 70, 232))
	_place(quality_btn, Vector2(s.x - 170, 232))
	_place(weather_btn, Vector2(s.x - 270, 232))
	_place(map_btn, Vector2(s.x - 170, 135))
	map.position = Vector2.ZERO
	map.size = s
	_attrib.position = Vector2(s.x * 0.5 - 150, s.y - 26)
	minimap.position = Vector2(14, 104)
	_clock.position = Vector2(s.x * 0.5 - 40, 56)
	_mission.size = Vector2(s.x * 0.6, 34)
	_mission.position = Vector2(s.x * 0.2, 96)
	_money.position = Vector2(14, 342)
	bars.position = Vector2(14, 386)
	_flash.size = s
	_navigation.size = Vector2(s.x * 0.6, 50)
	_navigation.position = Vector2(s.x * 0.2, 136)
	_toast.size = Vector2(s.x * 0.8, 50)
	_toast.position = Vector2(s.x * 0.1, 150)
	_big.size = Vector2(s.x, 120)
	_big.position = Vector2(0, s.y * 0.32)
	stars.position = Vector2(s.x - 170 - stars.size.x - 16, 18)
	_credits_btn.position = Vector2(s.x - 170, 14)
	_info.position = Vector2(14, 10)
	_street.position = Vector2(s.x * 0.5 - 200, 14)
	_speed.position = Vector2(s.x * 0.5 - 90, s.y - 90)
	_notice.position = Vector2(14, 70)
	_credits.position = (s - _credits.custom_minimum_size) * 0.5


## Shows the controls that make sense right now.
func set_context(in_car: bool, can_interact: bool, jack := false) -> void:
	_in_car = in_car
	look_stick.visible = not in_car
	gas_btn.visible = in_car
	brake_btn.visible = in_car
	_speed.visible = in_car
	interact_btn.visible = can_interact
	interact_btn.set_label("Вийти" if in_car else ("Викрасти" if jack else "Сісти"))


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


func get_move() -> Vector2:
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return (kb + move_stick.output).limit_length(1.0)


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
