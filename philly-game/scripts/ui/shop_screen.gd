class_name ShopScreen
extends Control
## Tuning shop of a repair shop (СТО): four upgrades for the car you are in, three levels each. The game is
## paused while it is open. The screen only shows and asks (`buy_requested`); Main takes the money and tunes the car.

signal buy_requested(index: int)
signal closed

const BG := Color(0.02, 0.03, 0.06, 0.9)
const PANEL := Color(0.08, 0.1, 0.16, 0.98)
const PIP_ON := Color(0.3, 0.95, 0.4)
const PIP_OFF := Color(1, 1, 1, 0.16)

var _panel := PanelContainer.new()
var _title: Label
var _cash: Label
var _message: Label
var _rows: Array[Dictionary] = []          # {pips: Array[Panel], effect: Label, buy: Button}
var _car: Car
var _money := 0


func _init() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 20
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(18)
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 1, 1, 0.25)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	_build()


func _pip(on: bool) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(34, 34)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := SettingsScreen.flat_style(PIP_ON if on else PIP_OFF)
	sb.set_corner_radius_all(8)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	_panel.add_child(root)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	_title = SettingsScreen.make_label("Тюнінг", 38)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_cash = SettingsScreen.make_label("$0", 38, Color(0.5, 1.0, 0.5))
	_cash.autowrap_mode = TextServer.AUTOWRAP_OFF
	_cash.custom_minimum_size = Vector2(160, 0)
	_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_cash)
	var close := SettingsScreen.make_button("Закрити")
	close.custom_minimum_size = Vector2(220, 64)
	close.add_theme_stylebox_override("normal", SettingsScreen.flat_style(Color(0.75, 0.18, 0.18)))
	close.pressed.connect(close_screen)
	head.add_child(close)
	root.add_child(head)
	for i in Car.TUNE_NAMES.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		var name := SettingsScreen.make_label(String(Car.TUNE_NAMES[i]), 30)
		name.custom_minimum_size = Vector2(170, 0)
		row.add_child(name)
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 8)
		pips.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(pips)
		var pip_nodes: Array[Panel] = []
		for k in Car.TUNE_MAX:
			var p := _pip(false)
			pips.add_child(p)
			pip_nodes.append(p)
		var effect := SettingsScreen.make_label(String(Car.TUNE_EFFECTS[i]) + " за рівень", 22, Color(0.78, 0.85, 1.0))
		effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(effect)
		var buy := SettingsScreen.make_button("")
		buy.custom_minimum_size = Vector2(250, 66)
		buy.pressed.connect(func() -> void: buy_requested.emit(i))
		row.add_child(buy)
		root.add_child(row)
		_rows.append({"pips": pip_nodes, "effect": effect, "buy": buy})
	_message = SettingsScreen.make_label("", 26, Color(1.0, 0.9, 0.4))
	_message.custom_minimum_size = Vector2(0, 40)
	root.add_child(_message)


## Puts the shop in line with the car and the wallet.
func refresh(car: Car, money: int) -> void:
	_car = car
	_money = money
	_title.text = "Тюнінг — %s" % CarModel.TYPE_NAMES[car.car_type]
	_cash.text = "$%d" % money
	for i in _rows.size():
		var lv := car.tune[i]
		var pips: Array = _rows[i]["pips"]
		for k in pips.size():
			var sb := SettingsScreen.flat_style(PIP_ON if k < lv else PIP_OFF)
			sb.set_corner_radius_all(8)
			(pips[k] as Panel).add_theme_stylebox_override("panel", sb)
		var buy: Button = _rows[i]["buy"]
		if lv >= Car.TUNE_MAX:
			buy.text = "МАКСИМУМ"
			buy.disabled = true
			buy.add_theme_color_override("font_disabled_color", Color(0.5, 1.0, 0.55))
		else:
			var cost: int = Car.TUNE_COST[lv]
			buy.text = "Купити  $%d" % cost
			buy.disabled = false
			buy.add_theme_color_override("font_color", Color.WHITE if money >= cost else Color(1.0, 0.5, 0.5))


func price_text(index: int) -> String:
	return (_rows[index]["buy"] as Button).text


func message(text: String) -> void:
	_message.text = text


func open_screen(car: Car, money: int) -> void:
	if visible:
		return
	refresh(car, money)
	message("")
	visible = true
	get_tree().paused = true


func close_screen() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	closed.emit()


func layout() -> void:
	var s := size
	var w := minf(1100.0, s.x - 30.0)
	var h := minf(560.0, s.y - 20.0)
	_panel.size = Vector2(w, h)
	_panel.position = (s - Vector2(w, h)) * 0.5
