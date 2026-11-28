class_name Hud
extends CanvasLayer
## Debug HUD + touch controls for the stage-1 fly camera.

var move_stick: VirtualJoystick
var look_stick: VirtualJoystick
var vertical := 0.0

var _info := Label.new()
var _street := Label.new()
var _notice := Label.new()
var _credits := Credits.new()
var _credits_btn := Button.new()
var _up := Button.new()
var _down := Button.new()


func _ready() -> void:
	move_stick = VirtualJoystick.new()
	look_stick = VirtualJoystick.new()
	for c: Control in [move_stick, look_stick, _info, _street, _notice, _credits_btn, _up, _down, _credits]:
		add_child(c)

	_info.add_theme_font_size_override("font_size", 22)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 6)
	_street.add_theme_font_size_override("font_size", 34)
	_street.add_theme_color_override("font_outline_color", Color.BLACK)
	_street.add_theme_constant_override("outline_size", 8)
	_notice.add_theme_font_size_override("font_size", 24)
	_notice.add_theme_color_override("font_color", Color(1, 0.8, 0.2))
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.add_theme_constant_override("outline_size", 6)

	_credits_btn.text = "Credits"
	_credits_btn.custom_minimum_size = Vector2(150, 56)
	_credits_btn.pressed.connect(func() -> void: _credits.visible = not _credits.visible)

	for pair: Array in [[_up, "▲", 1.0], [_down, "▼", -1.0]]:
		var b: Button = pair[0]
		b.text = pair[1]
		b.custom_minimum_size = Vector2(110, 90)
		b.focus_mode = Control.FOCUS_NONE
		var sign_: float = pair[2]
		b.button_down.connect(func() -> void: vertical += sign_)
		b.button_up.connect(func() -> void: vertical -= sign_)

	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var s := Vector2(get_viewport().get_visible_rect().size)
	move_stick.position = Vector2(30, s.y - move_stick.size.y - 30)
	look_stick.position = Vector2(s.x - look_stick.size.x - 150, s.y - look_stick.size.y - 30)
	_up.position = Vector2(s.x - 130, s.y - 250)
	_down.position = Vector2(s.x - 130, s.y - 140)
	_credits_btn.position = Vector2(s.x - 170, 14)
	_info.position = Vector2(14, 10)
	_street.position = Vector2(s.x * 0.5 - 200, 14)
	_notice.position = Vector2(14, 70)
	_credits.position = (s - _credits.custom_minimum_size) * 0.5


func set_notice(text: String) -> void:
	_notice.text = text


func update_info(text: String, street: String) -> void:
	_info.text = text
	_street.text = street
