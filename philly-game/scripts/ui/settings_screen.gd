class_name SettingsScreen
extends Control
## Full-screen settings (the "Меню" button, Esc or the Android back button). The game is paused while it is
## open. Four pages: controls (steering mode, hand, sensitivity, button size / opacity, tilt), graphics,
## weather and time, sound and other. Every change is applied at once and written to the profile (SaveData).
## Big toggle buttons and sliders: they work with one finger (the engine turns touches into mouse clicks).

signal quality_changed(level: int, auto: bool)
signal weather_mode_changed(mode: int)
signal time_skip(hours: float)
signal time_set(hour: float)
signal volume_changed(volume: float)
signal radio_volume_changed(volume: float)
signal new_game_requested
signal closed

const PAGES := ["Керування", "Графіка", "Погода і час", "Звук і інше"]
const MODE_NAMES := ["Джойстик", "Стрілки", "Кермо", "Нахил"]
const MODE_HELP := [
	"Лівий джойстик: тягніть вліво / вправо, щоб повернути кермо.",
	"Дві стрілки внизу: тримайте, щоб повертати; відпустіть — кермо вирівнюється.",
	"Екранне кермо: покладіть палець і крутіть його по колу, як справжнє.",
	"Нахиляйте телефон, як кермо. Спершу натисніть «Відкалібрувати» в зручному положенні.",
]
const QUALITY_NAMES := ["Низька", "Середня", "Висока"]
const QUALITY_HELP := [
	"75 % роздільності, вершинне освітлення, без тіней, ближча видимість, менше машин і людей. Найплавніше.",
	"Повна роздільність, попіксельне освітлення, середня видимість.",
	"Згладжування, тіні від сонця, найдальша видимість, густий рух, повний дощ.",
]
const WEATHER_NAMES := ["Авто", "Ясно", "Хмарно", "Дощ", "Туман"]
const TIME_NAMES := ["Ранок", "День", "Вечір", "Ніч"]
const TIME_HOURS := [7.0, 13.0, 19.0, 23.5]

const BG := Color(0.02, 0.03, 0.06, 0.9)
const PANEL := Color(0.08, 0.1, 0.16, 0.98)
const BTN := Color(0.15, 0.18, 0.27)
const ACCENT := Color(0.16, 0.52, 0.95)

var hud: Hud

var _panel := PanelContainer.new()
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _segments := {}                  # name -> Array[Button]
var _sliders := {}                   # name -> HSlider
var _value_labels := {}              # name -> Label
var _checks := {}                    # name -> toggle Button
var _mode_help := Label.new()
var _quality_help := Label.new()
var _tilt_row := HBoxContainer.new()
var _tilt_bar := TiltBar.new()
var _grabber: ImageTexture
var _syncing := false
var _confirm_new := false
var _new_game_btn: Button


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
	_grabber = _circle(26, Color(1, 1, 1))
	_build()


# ------------------------------------------------------------------ building blocks
static func _circle(r: int, col: Color) -> ImageTexture:
	var img := Image.create(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	for y in r * 2:
		for x in r * 2:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(col.r, col.g, col.b, clampf(r - d, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func style_button(b: Button, selected_look := false) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		var pressed: bool = state == "pressed" or state == "hover_pressed"
		sb.bg_color = ACCENT if pressed else BTN
		if state == "hover" and not selected_look:
			sb.bg_color = BTN.lightened(0.08)
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_font_size_override("font_size", 26)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.custom_minimum_size = Vector2(0, 62)


static func make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	style_button(b)
	return b


static func make_label(text: String, size := 26, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Toggle buttons in a row, one selected. `pick(index)` is called when the user presses one.
func _segment(name: String, titles: Array, pick: Callable) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	var buttons: Array[Button] = []
	for i in titles.size():
		var b := make_button(String(titles[i]))
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			if not _syncing:
				pick.call(i))
		box.add_child(b)
		buttons.append(b)
	_segments[name] = buttons
	return box


func _select(name: String, index: int) -> void:
	var buttons: Array = _segments[name]
	for i in buttons.size():
		(buttons[i] as Button).set_pressed_no_signal(i == index)


func _slider_row(name: String, title: String, lo: float, hi: float, step: float, on_change: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var t := make_label(title)
	t.custom_minimum_size = Vector2(290, 0)
	row.add_child(t)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(300, 54)
	s.add_theme_icon_override("grabber", _grabber)
	s.add_theme_icon_override("grabber_highlight", _grabber)
	s.add_theme_icon_override("grabber_disabled", _grabber)
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color(1, 1, 1, 0.22)
	rail.set_corner_radius_all(6)
	rail.content_margin_top = 6
	rail.content_margin_bottom = 6
	s.add_theme_stylebox_override("slider", rail)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(6)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	row.add_child(s)
	var v := make_label("", 26)
	v.custom_minimum_size = Vector2(90, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	s.value_changed.connect(func(x: float) -> void:
		v.text = "%d %%" % int(round(x * (100.0 if hi <= 2.0 else 1.0)))
		if not _syncing:
			on_change.call(x))
	_sliders[name] = s
	_value_labels[name] = v
	return row


## A big on / off button: the accent colour and the text say which.
func _check(name: String, text: String, on_toggle: Callable) -> Button:
	var c := make_button(text)
	c.toggle_mode = true
	c.set_meta("title", text)
	c.toggled.connect(func(on: bool) -> void:
		_refresh_check(c)
		if not _syncing:
			on_toggle.call(on))
	_checks[name] = c
	_refresh_check(c)
	return c


func _refresh_check(c: Button) -> void:
	c.text = "%s: %s" % [c.get_meta("title"), "УВІМК." if c.button_pressed else "вимк."]


func _page() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return v


# ------------------------------------------------------------------ the pages
func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	_panel.add_child(root)
	var head := HBoxContainer.new()
	var title := make_label("Налаштування", 38)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := make_button("Закрити")
	close.custom_minimum_size = Vector2(220, 64)
	close.add_theme_stylebox_override("normal", flat_style(Color(0.75, 0.18, 0.18)))
	close.pressed.connect(close_screen)
	head.add_child(close)
	root.add_child(head)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	var tabs := VBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	tabs.custom_minimum_size = Vector2(250, 0)
	body.add_child(tabs)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(content)
	var group := ButtonGroup.new()
	for i in PAGES.size():
		var tb := make_button(String(PAGES[i]))
		tb.toggle_mode = true
		tb.button_group = group
		tb.custom_minimum_size = Vector2(0, 76)
		tb.pressed.connect(func() -> void: show_page(i))
		tabs.add_child(tb)
		_tab_buttons.append(tb)
	_pages = [_build_controls(), _build_graphics(), _build_weather(), _build_other()]
	for p in _pages:
		content.add_child(p)
	show_page(0)


static func flat_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 1, 1, 0.4)
	return sb


func _build_controls() -> Control:
	var p := _page()
	p.add_child(make_label("Кермо", 28, Color(0.7, 0.85, 1.0)))
	p.add_child(_segment("steer_mode", MODE_NAMES, func(i: int) -> void:
		_store("steer_mode", i)
		_update_help()))
	_mode_help.add_theme_font_size_override("font_size", 22)
	_mode_help.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
	_mode_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_help.custom_minimum_size = Vector2(0, 58)
	p.add_child(_mode_help)
	var hand := HBoxContainer.new()
	hand.add_theme_constant_override("separation", 14)
	var ht := make_label("Керування для")
	ht.custom_minimum_size = Vector2(290, 0)
	hand.add_child(ht)
	var hs := _segment("left_hand", ["Правші", "Лівші"], func(i: int) -> void: _store("left_hand", i == 1))
	hs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand.add_child(hs)
	p.add_child(hand)
	p.add_child(_slider_row("sensitivity", "Чутливість керма", 0.5, 1.6, 0.05, func(x: float) -> void: _store("sensitivity", x)))
	p.add_child(_slider_row("button_scale", "Розмір кнопок", 0.8, 1.4, 0.05, func(x: float) -> void: _store("button_scale", x)))
	p.add_child(_slider_row("button_opacity", "Видимість кнопок", 0.4, 1.0, 0.05, func(x: float) -> void: _store("button_opacity", x)))
	_tilt_row.add_theme_constant_override("separation", 14)
	var cal := make_button("Відкалібрувати")
	cal.custom_minimum_size = Vector2(250, 62)
	cal.pressed.connect(func() -> void:
		if hud != null:
			hud.calibrate_tilt())
	_tilt_row.add_child(cal)
	var inv := _check("tilt_invert", "Інвертувати", func(on: bool) -> void: _store("tilt_invert", on))
	inv.custom_minimum_size = Vector2(250, 62)
	_tilt_row.add_child(inv)
	_tilt_bar.custom_minimum_size = Vector2(300, 62)
	_tilt_bar.size = Vector2(300, 62)
	_tilt_row.add_child(_tilt_bar)
	p.add_child(_tilt_row)
	return p


func _build_graphics() -> Control:
	var p := _page()
	p.add_child(make_label("Якість графіки", 28, Color(0.7, 0.85, 1.0)))
	p.add_child(_segment("quality", QUALITY_NAMES, func(i: int) -> void:
		quality_changed.emit(i, bool((_checks["auto_quality"] as Button).button_pressed))
		_update_help()))
	_quality_help.add_theme_font_size_override("font_size", 22)
	_quality_help.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
	_quality_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quality_help.custom_minimum_size = Vector2(0, 80)
	p.add_child(_quality_help)
	p.add_child(_check("auto_quality", "Авто-зниження якості (< 27 к/с)", func(on: bool) -> void:
		quality_changed.emit(_selected("quality"), on)))
	p.add_child(make_label("Автозниження ніколи не підвищує якість само: ви вибираєте рівень тут.", 20, Color(0.7, 0.75, 0.85)))
	return p


func _build_weather() -> Control:
	var p := _page()
	p.add_child(make_label("Погода", 28, Color(0.7, 0.85, 1.0)))
	p.add_child(_segment("weather_mode", WEATHER_NAMES, func(i: int) -> void:
		SaveData.set_setting("weather_mode", i - 1)
		weather_mode_changed.emit(i - 1)))
	p.add_child(make_label("«Авто» — погода змінюється сама кожні 2–4 хвилини. Інакше лишається обрана.", 20, Color(0.7, 0.75, 0.85)))
	p.add_child(make_label("Час доби", 28, Color(0.7, 0.85, 1.0)))
	p.add_child(_segment("time_of_day", TIME_NAMES, func(i: int) -> void:
		time_set.emit(float(TIME_HOURS[i]))
		_select("time_of_day", -1)))
	var skip := make_button("Проспати 3 години")
	skip.custom_minimum_size = Vector2(0, 62)
	skip.pressed.connect(func() -> void: time_skip.emit(3.0))
	p.add_child(skip)
	return p


func _build_other() -> Control:
	var p := _page()
	p.add_child(_slider_row("volume", "Гучність", 0.0, 1.0, 0.05, func(x: float) -> void:
		SaveData.set_setting("volume", x)
		volume_changed.emit(x)))
	p.add_child(_slider_row("radio_volume", "Гучність радіо", 0.0, 1.0, 0.05, func(x: float) -> void:
		SaveData.set_setting("radio_volume", x)
		radio_volume_changed.emit(x)))
	var cr := make_button("Автори та джерела даних")
	cr.pressed.connect(func() -> void:
		close_screen()
		if hud != null:
			hud.show_credits())
	p.add_child(cr)
	var reset := make_button("Скинути налаштування керування")
	reset.pressed.connect(func() -> void:
		for k in ["steer_mode", "left_hand", "sensitivity", "button_scale", "button_opacity", "tilt_invert", "tilt_neutral"]:
			var spec: Variant = SaveData.SETTINGS[k]
			SaveData.set_setting(k, (spec as Array)[0] if spec is Array else spec)
		if hud != null:
			hud.apply_settings()
		sync_from_profile())
	p.add_child(reset)
	var new_game := make_button("Нова гра (гроші, машина, позиція)")
	new_game.add_theme_stylebox_override("normal", flat_style(Color(0.55, 0.2, 0.2)))
	new_game.pressed.connect(func() -> void:
		if not _confirm_new:
			_confirm_new = true
			new_game.text = "Ще раз: усе буде втрачено!"
			return
		_confirm_new = false
		new_game.text = "Нова гра (гроші, машина, позиція)"
		new_game_requested.emit()
		close_screen())
	_new_game_btn = new_game
	p.add_child(new_game)
	p.add_child(make_label("Прогрес (місце, машина, тюнінг, гроші) зберігається сам. Esc або «Назад» відкриває / закриває це меню.", 20, Color(0.7, 0.75, 0.85)))
	return p


# ------------------------------------------------------------------ logic
func _selected(name: String) -> int:
	var buttons: Array = _segments[name]
	for i in buttons.size():
		if (buttons[i] as Button).button_pressed:
			return i
	return 0


## Stores a control setting and applies it.
func _store(key: String, value: Variant) -> void:
	SaveData.set_setting(key, value)
	if hud != null:
		hud.apply_settings()
	_update_tilt_row()


func _update_help() -> void:
	_mode_help.text = String(MODE_HELP[clampi(_selected("steer_mode"), 0, 3)])
	_quality_help.text = String(QUALITY_HELP[clampi(_selected("quality"), 0, 2)])


func _update_tilt_row() -> void:
	_tilt_row.visible = _selected("steer_mode") == Hud.STEER_TILT


func show_page(i: int) -> void:
	if _confirm_new and _new_game_btn != null:
		_confirm_new = false
		_new_game_btn.text = "Нова гра (гроші, машина, позиція)"
	for k in _pages.size():
		_pages[k].visible = k == i
	for k in _tab_buttons.size():
		_tab_buttons[k].set_pressed_no_signal(k == i)


## Puts the widgets in line with the profile (without applying anything).
func sync_from_profile() -> void:
	_syncing = true
	var d := SaveData.load_data()
	_select("steer_mode", int(d["steer_mode"]))
	_select("left_hand", 1 if bool(d["left_hand"]) else 0)
	for k in ["sensitivity", "button_scale", "button_opacity", "volume", "radio_volume"]:
		(_sliders[k] as HSlider).value = float(d[k])
		(_sliders[k] as HSlider).value_changed.emit(float(d[k]))
	(_checks["tilt_invert"] as Button).button_pressed = bool(d["tilt_invert"])
	_refresh_check(_checks["tilt_invert"])
	_select("quality", int(d["quality"]))
	(_checks["auto_quality"] as Button).button_pressed = bool(d["auto_quality"])
	_refresh_check(_checks["auto_quality"])
	_select("weather_mode", int(d["weather_mode"]) + 1)
	_select("time_of_day", -1)
	_update_help()
	_update_tilt_row()
	_syncing = false


func open_screen() -> void:
	if visible:
		return
	sync_from_profile()
	show_page(0)
	visible = true
	get_tree().paused = true


func close_screen() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	closed.emit()


func toggle() -> void:
	if visible:
		close_screen()
	else:
		open_screen()


func layout() -> void:
	var s := size
	var w := minf(1180.0, s.x - 30.0)
	var h := minf(690.0, s.y - 20.0)
	_panel.size = Vector2(w, h)
	_panel.position = (s - Vector2(w, h)) * 0.5


func _ready() -> void:
	if not InputMap.has_action("menu"):
		InputMap.add_action("menu")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_ESCAPE
		InputMap.action_add_event("menu", ev)


## Esc on a keyboard.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_action_pressed("menu") and not event.is_echo():
		_back()
		get_viewport().set_input_as_handled()


## The Android "back" button / gesture.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_back()


## Back closes the map if it is open, otherwise toggles this screen.
func _back() -> void:
	if hud != null and hud.shop.visible:
		hud.shop.close_screen()
	elif hud != null and hud.map.visible:
		hud.map.close()
	else:
		toggle()


func _process(_delta: float) -> void:
	if visible and hud != null:
		_tilt_bar.value = hud._tilt
