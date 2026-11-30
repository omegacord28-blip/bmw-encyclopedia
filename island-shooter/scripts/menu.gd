extends Control
## Main menu (the project's start scene).

var _root: VBoxContainer
var _settings: SettingsPanel
var _loading: Label
var _t: float = 0.0

func _ready() -> void:
	theme = UiTheme.make()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 16)
	center.add_child(_root)
	var title := Label.new()
	title.text = "ІЛХА-ВЕРДЕ"
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_constant_override("outline_size", 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(title)
	var sub := Label.new()
	sub.text = "Тропічний острів. Найманці. Один шлях — відплисти."
	sub.add_theme_font_size_override("font_size", 24)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(sub)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	_root.add_child(spacer)
	var cont := UiTheme.button("Продовжити")
	cont.disabled = not Game.has_save()
	cont.pressed.connect(func(): _start(true))
	_root.add_child(cont)
	var new_btn := UiTheme.button("Нова гра")
	new_btn.pressed.connect(_choose_mission)
	_root.add_child(new_btn)
	var shop_btn := UiTheme.button("Арсенал  ($%d)" % Game.money)
	shop_btn.pressed.connect(_open_shop)
	_root.add_child(shop_btn)
	var ach_btn := UiTheme.button("Досягнення (%d / %d)" % [Game.ach.size(), Achievements.LIST.size()])
	ach_btn.pressed.connect(_open_achievements)
	_root.add_child(ach_btn)
	var set_btn := UiTheme.button("Налаштування")
	set_btn.pressed.connect(_open_settings)
	_root.add_child(set_btn)
	if not OS.has_feature("web"):
		var quit := UiTheme.button("Вихід")
		quit.pressed.connect(func(): get_tree().quit())
		_root.add_child(quit)
	for c in _root.get_children():
		if c is Button:
			c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if OS.get_environment("ISLAND_SHOP") != "":
		_open_shop.call_deferred()
	_loading = Label.new()
	_loading.text = "Завантаження острова..."
	_loading.set_anchors_preset(Control.PRESET_CENTER)
	_loading.add_theme_font_size_override("font_size", 40)
	_loading.visible = false
	add_child(_loading)

func _open_settings() -> void:
	_root.visible = false
	_settings = SettingsPanel.new()
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(760, minf(size.y - 20.0, 680.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.add_child(_settings)
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.add_child(sc)
	add_child(c)
	_settings.closed.connect(func():
		c.queue_free()
		_root.visible = true)

var _shop_layer: Control = null

func _open_shop() -> void:
	_root.visible = false
	if _shop_layer:
		_shop_layer.queue_free()
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_layer = c
	var dim := ColorRect.new()
	dim.color = Color(0, 0.05, 0.1, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	c.tree_exited.connect(dim.queue_free)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(900, minf(size.y - 20.0, 700.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c.add_child(sc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var t := Label.new()
	t.text = "АРСЕНАЛ   $ %d" % Game.money
	t.add_theme_font_size_override("font_size", 42)
	t.add_theme_color_override("font_color", Color(0.65, 1.0, 0.55))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_shop_header(v, "Стартова зброя (до 2 у спорядженні)")
	for w in Shop.WEAPONS:
		var id: String = w[0]
		var price: int = w[2]
		if Game.owned.has(id):
			var inl: bool = id in Game.loadout
			_shop_row(v, w[1], "У спорядженні" if inl else "Взяти з собою", inl, func():
				if id in Game.loadout:
					Game.loadout.erase(id)
				else:
					if Game.loadout.size() >= 2:
						Game.loadout.pop_front()
					Game.loadout.append(id)
				Game.save_settings()
				_open_shop())
		else:
			_shop_row(v, w[1], "Купити $%d" % price, false, func():
				if Shop.buy(price):
					Game.owned[id] = true
					if Game.loadout.size() < 2:
						Game.loadout.append(id)
					Game.save_settings()
					Sfx.play("pickup")
				_open_shop(), Game.money < price)
	_shop_header(v, "Модулі (постійно на зброї)")
	for m in Shop.MODS:
		var mid: String = m[0]
		var mprice: int = m[2]
		if Game.owned.has(mid):
			_shop_row(v, m[1], "Куплено", true, func(): pass, true)
		else:
			_shop_row(v, m[1], "Купити $%d" % mprice, false, func():
				if Shop.buy(mprice):
					Game.owned[mid] = true
					Game.save_settings()
					Sfx.play("pickup")
				_open_shop(), Game.money < mprice)
	_shop_header(v, "Навички")
	for sk in Shop.SKILLS:
		var sid: String = sk[0]
		var lvl := Shop.skill(sid)
		var prices: Array = sk[3]
		var label := "%s  (%d/3) — %s" % [sk[1], lvl, sk[2]]
		if lvl >= 3:
			_shop_row(v, label, "Максимум", true, func(): pass, true)
		else:
			var sprice: int = prices[lvl]
			_shop_row(v, label, "Рівень %d: $%d" % [lvl + 1, sprice], false, func():
				if Shop.buy(sprice):
					Game.skills[sid] = Shop.skill(sid) + 1
					Game.save_settings()
					Sfx.play("pickup")
				_open_shop(), Game.money < sprice)
	var back := UiTheme.button("Назад", 680)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func():
		c.queue_free()
		_shop_layer = null
		get_tree().reload_current_scene())
	v.add_child(back)
	add_child(c)

func _shop_header(v: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	v.add_child(l)

func _shop_row(v: Control, title: String, btn_text: String, active: bool, fn: Callable, disabled: bool = false) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = title
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 20)
	row.add_child(l)
	var b := UiTheme.button(btn_text, 250)
	b.custom_minimum_size = Vector2(250, 58)
	b.add_theme_font_size_override("font_size", 20)
	b.disabled = disabled
	if active:
		b.add_theme_color_override("font_color", Color(0.6, 1.0, 0.55))
	b.pressed.connect(fn)
	row.add_child(b)
	v.add_child(row)

func _open_achievements() -> void:
	_root.visible = false
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(820, minf(size.y - 30.0, 680.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c.add_child(sc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var t := Label.new()
	t.text = "ДОСЯГНЕННЯ  %d / %d" % [Game.ach.size(), Achievements.LIST.size()]
	t.add_theme_font_size_override("font_size", 40)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	for a in Achievements.LIST:
		var got: bool = Game.ach.has(a[0])
		var l := Label.new()
		l.text = ("[+]  " if got else "[  ]  ") + a[1] + "\n      " + a[2]
		l.add_theme_font_size_override("font_size", 22)
		l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35) if got else Color(0.8, 0.85, 0.9, 0.75))
		v.add_child(l)
	var back := UiTheme.button("Назад", 680)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func():
		c.queue_free()
		_root.visible = true)
	v.add_child(back)
	add_child(c)

func _choose_mission() -> void:
	_root.visible = false
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	c.add_child(v)
	var t := Label.new()
	t.text = "ОБЕРІТЬ МІСІЮ"
	t.add_theme_font_size_override("font_size", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var missions := [[1, "Місія 1: Втеча з острова"], [2, "Місія 2: Нічний рейд"], [3, "Місія 3: Оборона села"]]
	for mdef in missions:
		var b := UiTheme.button("%s  (%s)" % [mdef[1], Game.record_text(mdef[0])], 680)
		var id: int = mdef[0]
		b.pressed.connect(func():
			Game.mission_id = id
			_start(false))
		v.add_child(b)
	var back := UiTheme.button("Назад", 680)
	back.pressed.connect(func():
		c.queue_free()
		_root.visible = true)
	v.add_child(back)
	add_child(c)

func _start(load_save: bool) -> void:
	Game.pending_load = Game.read_save() if load_save else {}
	if load_save:
		Game.mission_id = int(Game.pending_load.get("mission", 1))
	if not load_save:
		Game.delete_save()
	_root.visible = false
	_loading.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/main.tscn")

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	var s := size
	# sky gradient
	var top := Color(0.10, 0.45, 0.82)
	var hor := Color(0.70, 0.88, 0.98)
	for i in 24:
		var u := float(i) / 24.0
		draw_rect(Rect2(0, s.y * 0.62 * u, s.x, s.y * 0.62 / 24.0 + 1), top.lerp(hor, u))
	draw_circle(Vector2(s.x * 0.78, s.y * 0.26), 64.0, Color(1.0, 0.95, 0.75))
	draw_circle(Vector2(s.x * 0.78, s.y * 0.26), 92.0, Color(1.0, 0.95, 0.75, 0.25))
	# sea
	draw_rect(Rect2(0, s.y * 0.62, s.x, s.y * 0.38), Color(0.1, 0.78, 0.78))
	for k in 6:
		var y := s.y * (0.66 + k * 0.05)
		var pts := PackedVector2Array()
		for x in range(0, int(s.x) + 20, 20):
			pts.append(Vector2(x, y + sin(x * 0.02 + _t * 1.3 + k) * 5.0))
		draw_polyline(pts, Color(1, 1, 1, 0.25), 2.0)
	# island + palms
	var island := PackedVector2Array([Vector2(s.x * 0.05, s.y * 0.7), Vector2(s.x * 0.2, s.y * 0.6), Vector2(s.x * 0.4, s.y * 0.57), Vector2(s.x * 0.6, s.y * 0.62), Vector2(s.x * 0.75, s.y * 0.7)])
	draw_colored_polygon(island, Color(0.18, 0.5, 0.2))
	for px in [0.15, 0.3, 0.52, 0.66]:
		var bx: float = s.x * px
		var by: float = s.y * 0.66
		draw_line(Vector2(bx, by), Vector2(bx + 14, by - 110), Color(0.35, 0.25, 0.15), 8.0)
		for a in 7:
			var ang := -PI + a * PI / 6.0 + sin(_t * 1.2 + px * 9.0) * 0.08
			draw_line(Vector2(bx + 14, by - 110), Vector2(bx + 14, by - 110) + Vector2(cos(ang), sin(ang) * 0.6 + 0.25) * 70.0, Color(0.15, 0.6, 0.2), 9.0)
	draw_rect(Rect2(0, s.y * 0.8, s.x, s.y * 0.2), Color(0.95, 0.87, 0.65))
	draw_rect(Rect2(0, 0, s.x, s.y), Color(0, 0, 0, 0.18))
