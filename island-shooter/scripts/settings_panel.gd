class_name SettingsPanel
extends VBoxContainer
## Settings: sensitivity, graphics quality, day/night cycle, volume, invert Y.

signal closed
var _quality_btn: Button
var _day_btn: Button
var _inv_btn: Button
var _sens_lbl: Label
var _vol_lbl: Label

const QUALITY := ["Низька", "Середня", "Висока"]

func _ready() -> void:
	add_theme_constant_override("separation", 14)
	alignment = BoxContainer.ALIGNMENT_CENTER
	var title := Label.new()
	title.text = "НАЛАШТУВАННЯ"
	title.add_theme_font_size_override("font_size", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	_sens_lbl = _stepper("Чутливість огляду", func(d): Game.sensitivity = clampf(Game.sensitivity + d * 0.1, 0.3, 3.0), func(): return "%.1f" % Game.sensitivity)
	_quality_btn = UiTheme.button("", 560)
	_quality_btn.pressed.connect(func():
		Game.quality = (Game.quality + 1) % 3
		_refresh()
		Game.save_settings()
		Game.apply_graphics(get_viewport(), (Game.world as IslandWorld).sun if Game.world else null))
	add_child(_quality_btn)
	_day_btn = UiTheme.button("", 560)
	_day_btn.pressed.connect(func():
		Game.day_night = not Game.day_night
		_refresh()
		Game.save_settings())
	add_child(_day_btn)
	_vol_lbl = _stepper("Гучність", func(d): Game.volume = clampf(Game.volume + d * 0.1, 0.0, 1.0); AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Game.volume, 0.001))), func(): return "%d%%" % int(Game.volume * 100.0))
	_inv_btn = UiTheme.button("", 560)
	_inv_btn.pressed.connect(func():
		Game.invert_y = not Game.invert_y
		_refresh()
		Game.save_settings())
	add_child(_inv_btn)
	var back := UiTheme.button("Назад", 560)
	back.pressed.connect(func():
		Game.save_settings()
		closed.emit())
	add_child(back)
	_refresh()

func _stepper(label_text: String, on_step: Callable, value_fn: Callable) -> Label:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(300, 0)
	row.add_child(l)
	var minus := UiTheme.button("−", 80)
	var val := Label.new()
	val.custom_minimum_size = Vector2(110, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := UiTheme.button("+", 80)
	minus.pressed.connect(func():
		on_step.call(-1.0)
		val.text = value_fn.call()
		Game.save_settings())
	plus.pressed.connect(func():
		on_step.call(1.0)
		val.text = value_fn.call()
		Game.save_settings())
	val.text = value_fn.call()
	row.add_child(minus)
	row.add_child(val)
	row.add_child(plus)
	add_child(row)
	return val

func _refresh() -> void:
	_quality_btn.text = "Графіка: %s" % QUALITY[Game.quality]
	_day_btn.text = "День і ніч: %s" % ("так" if Game.day_night else "ні")
	_inv_btn.text = "Інвертувати Y: %s" % ("так" if Game.invert_y else "ні")
