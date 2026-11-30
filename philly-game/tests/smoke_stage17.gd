extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage17.gd
## Stage 17: settings screen (steering mode, hand, sensitivity, button size / opacity, graphics, weather,
## time, volume), the four steering controls, the mirrored layout and the saved profile.

var fails := 0
const TEST_SAVE := "user://smoke17.json"


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


## Presses one of the settings screen's segmented buttons the way a finger does.
func press(s: SettingsScreen, group: String, index: int) -> void:
	var b: Button = (s._segments[group] as Array)[index]
	b.button_pressed = true
	b.pressed.emit()


func slide(s: SettingsScreen, name: String, v: float) -> void:
	(s._sliders[name] as HSlider).value = v


func setting(key: String) -> Variant:
	return SaveData.get_setting(key)


## Circle (centre, radius) or rectangle of a visible touch control.
func _shape(c: Control) -> Dictionary:
	var ctr := c.position + c.size * 0.5
	if c is TiltBar:
		return {"rect": Rect2(c.position, c.size)}
	var r: float = c.get("radius")
	return {"c": ctr, "r": r}


func _overlap(a: Control, b: Control) -> bool:
	var sa := _shape(a)
	var sb := _shape(b)
	if sa.has("c") and sb.has("c"):
		return (sa["c"] as Vector2).distance_to(sb["c"]) < float(sa["r"]) + float(sb["r"]) - 1.0
	var circ := sa if sa.has("c") else sb
	var rect: Rect2 = (sb if sa.has("c") else sa)["rect"]
	var nearest := Vector2(clampf(circ["c"].x, rect.position.x, rect.end.x), clampf(circ["c"].y, rect.position.y, rect.end.y))
	return nearest.distance_to(circ["c"]) < float(circ["r"]) - 1.0


func _inside(c: Control, s: Vector2) -> bool:
	var sh := _shape(c)
	var r: Rect2
	if sh.has("c"):
		r = Rect2(sh["c"] - Vector2(sh["r"], sh["r"]), Vector2(sh["r"], sh["r"]) * 2.0)
	else:
		r = sh["rect"]
	return r.position.x >= -0.5 and r.position.y >= -0.5 and r.end.x <= s.x + 0.5 and r.end.y <= s.y + 0.5


func _visible_controls(h: Hud) -> Array[Control]:
	var out: Array[Control] = []
	for c in h._touch_controls():
		if c.visible:
			out.append(c)
	return out


func _init() -> void:
	DirAccess.remove_absolute(TEST_SAVE)
	SaveData.path = TEST_SAVE
	SaveData._data = {}
	PoliceHeli.audio = false

	# ---------------------------------------------------------------- the saved profile
	var d := SaveData.load_data()
	check(int(d["steer_mode"]) == 0 and not bool(d["left_hand"]) and is_equal_approx(float(d["sensitivity"]), 1.0), "defaults: joystick, right hand, sensitivity 100 %")
	check(int(d["weather_mode"]) == -1 and is_equal_approx(float(d["volume"]), 0.8), "defaults: automatic weather, volume 80 %")
	SaveData.set_setting("steer_mode", 9)
	SaveData.set_setting("sensitivity", 5.0)
	SaveData.set_setting("button_scale", 0.1)
	SaveData.set_setting("weather_mode", 17)
	check(int(setting("steer_mode")) == 3 and is_equal_approx(float(setting("sensitivity")), 1.6)
		and is_equal_approx(float(setting("button_scale")), 0.8) and int(setting("weather_mode")) == 3, "settings are clamped to their limits")
	SaveData.set_setting("steer_mode", 2)
	SaveData.set_setting("left_hand", true)
	SaveData.set_setting("tilt_invert", true)
	SaveData.set_setting("tilt_neutral", 1.25)
	SaveData.set_setting("volume", 0.35)
	SaveData._data = {}                                        # a new run: read the file back
	d = SaveData.load_data()
	check(int(d["steer_mode"]) == 2 and bool(d["left_hand"]) and bool(d["tilt_invert"]) and is_equal_approx(float(d["tilt_neutral"]), 1.25)
		and is_equal_approx(float(d["volume"]), 0.35), "settings survive a restart")
	var f := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	f.store_string('{"money": 12, "steer_mode": "junk", "left_hand": 3, "sensitivity": null, "quality": 1}')
	f.close()
	SaveData._data = {}
	d = SaveData.load_data()
	check(int(d["money"]) == 12 and int(d["quality"]) == 1 and int(d["steer_mode"]) in [0, 1, 2, 3]
		and float(d["sensitivity"]) >= 0.5, "a damaged profile still loads (old keys kept, bad values cleaned)")
	DirAccess.remove_absolute(TEST_SAVE)
	SaveData._data = {}
	SaveData.load_data()
	SaveData.set_setting("volume", 0.8)

	# ---------------------------------------------------------------- the game
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_quality") == null:
		await process_frame
	await frames(8)
	var hud: Hud = main._hud
	var st: SettingsScreen = hud.settings
	var car: Car = main._car
	var player: Player = main._player
	var quality: Quality = main._quality
	var weather: Weather = main._weather

	# nothing for graphics / weather / time on the main screen any more
	check(not hud.has_signal("quality_pressed") and not hud.has_signal("weather_pressed") and not hud.has_signal("time_pressed"), "no graphics / weather / time buttons on the main screen")
	var labels := ""
	for c in hud._touch_controls():
		if c is TouchButton:
			labels += (c as TouchButton).label + "|"
	check(not ("Графіка" in labels or "Погода" in labels or "+3" in labels) and "Меню" in labels, "the main screen has only gameplay buttons and «Меню» (%s)" % labels)
	check(hud.menu_btn.visible and hud.map_btn.visible and hud.cam_btn.visible, "menu / map / camera buttons are visible")

	# ---------------------------------------------------------------- settings screen: open, close, keys
	check(not st.visible and not paused, "the settings are closed at the start")
	hud.menu_pressed.emit()
	check(st.visible and paused, "«Меню» opens the settings and pauses the game")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	st._input(ev)
	check(not st.visible and not paused, "Esc closes the settings and resumes the game")
	st._input(ev)
	check(st.visible and paused, "Esc opens the settings")
	st.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not st.visible and not paused, "the Android back button closes the settings")
	st.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(st.visible and paused, "the Android back button opens the settings")
	for i in st._tab_buttons.size():
		st.show_page(i)
		var shown := 0
		for p in st._pages:
			if p.visible:
				shown += 1
		check(shown == 1 and st._pages[i].visible, "settings page %d «%s» shows alone" % [i, SettingsScreen.PAGES[i]])
	st.show_page(0)
	var closed := [false]
	st.closed.connect(func() -> void: closed[0] = true)
	st.close_screen()
	check(closed[0] and not paused, "closing the settings emits `closed` and unpauses")

	# ---------------------------------------------------------------- steering mode / layout on foot
	st.open_screen()
	press(st, "steer_mode", 0)
	check(hud.steer_mode == Hud.STEER_STICK and int(setting("steer_mode")) == 0, "mode «Джойстик» is stored and applied")
	check(not st._tilt_row.visible, "tilt tools are hidden unless the mode is «Нахил»")
	press(st, "steer_mode", 3)
	check(st._tilt_row.visible and hud.steer_mode == Hud.STEER_TILT, "mode «Нахил» shows the tilt tools")
	var inv: Button = st._checks["tilt_invert"]
	inv.button_pressed = true
	check(bool(setting("tilt_invert")) and hud.tilt_invert and "УВІМК" in inv.text, "«Інвертувати» is a visible on / off switch: stored, applied, says so")
	inv.button_pressed = false
	check(not bool(setting("tilt_invert")) and not hud.tilt_invert and "вимк" in inv.text, "…and switches off again")
	press(st, "steer_mode", 0)
	st.close_screen()
	hud.set_context(false, false)
	check(hud.move_stick.visible and hud.look_stick.visible and not hud.gas_btn.visible and not hud.wheel.visible, "on foot: move stick + look stick")

	# ---------------------------------------------------------------- every combination: visible, on screen, not overlapping
	var bad_overlap := 0
	var bad_inside := 0
	var tested := 0
	var first_bad := ""
	for size in [Vector2(1280, 720), Vector2(1560, 720), Vector2(2000, 720), Vector2(1280, 960), Vector2(1280, 1100)]:
		for scale in [0.8, 1.0, 1.4]:
			for hand in [false, true]:
				for mode in 4:
					SaveData.set_setting("steer_mode", mode)
					SaveData.set_setting("button_scale", scale)
					SaveData.set_setting("left_hand", hand)
					hud.apply_settings()
					hud.layout_for(size)
					for ctx in [[false, false, false], [false, true, false], [true, false, false], [true, true, false], [true, true, true]]:
						hud.set_context(ctx[0], ctx[1], false, ctx[2])
						var ctrls := _visible_controls(hud)
						tested += 1
						for c in ctrls:
							if not _inside(c, size):
								bad_inside += 1
								if first_bad == "":
									first_bad = "outside %s car=%s btn=%s size=%s scale=%.1f hand=%s mode=%d" % [c.get_class(), ctx[0], c.get("label"), size, scale, hand, mode]
						for i in ctrls.size():
							for j in range(i + 1, ctrls.size()):
								if _overlap(ctrls[i], ctrls[j]):
									bad_overlap += 1
									if first_bad == "":
										first_bad = "overlap %s/%s car=%s interact=%s size=%s scale=%.1f hand=%s mode=%d" % [ctrls[i].get("label"), ctrls[j].get("label"), ctx[0], ctx[1], size, scale, hand, mode]
	print("      layouts tested: %d, first problem: %s" % [tested, first_bad])
	check(bad_overlap == 0, "no two visible controls overlap in any layout (%d overlaps)" % bad_overlap)
	check(bad_inside == 0, "every visible control is fully on screen in any layout (%d outside)" % bad_inside)
	# reset to the defaults for the next checks
	SaveData.set_setting("button_scale", 1.0)
	SaveData.set_setting("left_hand", false)
	SaveData.set_setting("steer_mode", 0)
	hud.apply_settings()
	hud.layout_for(Vector2(1560, 720))

	# ---------------------------------------------------------------- which control shows in a car
	var expected := {0: "move_stick", 1: "arrows", 2: "wheel", 3: "tilt_bar"}
	for mode in 4:
		SaveData.set_setting("steer_mode", mode)
		hud.apply_settings()
		hud.set_context(true, false)
		var stick_on := hud.move_stick.visible
		var arrows_on := hud.left_btn.visible and hud.right_btn.visible
		var wheel_on := hud.wheel.visible
		var tilt_on := hud.tilt_bar.visible
		var only := (stick_on == (mode == 0)) and (arrows_on == (mode == 1)) and (wheel_on == (mode == 2)) and (tilt_on == (mode == 3))
		check(only and hud.gas_btn.visible and hud.brake_btn.visible and not hud.look_stick.visible, "in a car, mode %d shows only its own steering control (%s) plus gas and brake" % [mode, expected[mode]])

	# ---------------------------------------------------------------- the steering outputs
	SaveData.set_setting("sensitivity", 1.0)
	SaveData.set_setting("steer_mode", 1)
	hud.apply_settings()
	hud.set_context(true, false)
	check(absf(hud.get_steer()) < 0.01, "arrows: no steering without a touch")
	hud.right_btn.held = true
	for i in 10:
		hud._update_steering(0.016)
	var early := hud.get_steer()
	for i in 80:
		hud._update_steering(0.016)
	check(early > 0.1 and early < 0.9 and hud.get_steer() > 0.99, "arrows: right ramps up smoothly to full lock (%.2f -> %.2f)" % [early, hud.get_steer()])
	hud.right_btn.held = false
	hud.left_btn.held = true
	for i in 120:
		hud._update_steering(0.016)
	check(hud.get_steer() < -0.99, "arrows: left gives -1")
	hud.left_btn.held = false
	for i in 60:
		hud._update_steering(0.016)
	check(absf(hud.get_steer()) < 0.01, "arrows: let go and the wheel centres")

	SaveData.set_setting("steer_mode", 2)
	hud.apply_settings()
	hud.wheel.output = 0.5
	check(is_equal_approx(hud.get_steer(), 0.5), "wheel: output 0.5 steers 0.5")
	SaveData.set_setting("sensitivity", 0.5)
	hud.apply_settings()
	check(is_equal_approx(hud.get_steer(), 0.25), "sensitivity 50 % halves it")
	SaveData.set_setting("sensitivity", 1.6)
	hud.apply_settings()
	hud.wheel.output = 0.9
	check(is_equal_approx(hud.get_steer(), 1.0), "sensitivity 160 % never goes past full lock")
	hud.wheel.output = 0.0
	SaveData.set_setting("sensitivity", 1.0)

	SaveData.set_setting("steer_mode", 3)
	SaveData.set_setting("tilt_invert", false)
	SaveData.set_setting("tilt_neutral", 0.0)
	hud.apply_settings()
	hud.tilt_override = Vector3(0.0, 0.0, 9.8)
	check(absf(hud.tilt_value()) < 0.001, "tilt: phone flat -> 0")
	hud.tilt_override = Vector3(-4.5, 0.0, 8.7)        # right edge down: the sensor shows minus gravity
	check(hud.tilt_value() > 0.99, "tilt: right edge down steers right (%.2f)" % hud.tilt_value())
	hud.tilt_override = Vector3(4.5, 0.0, 8.7)
	check(hud.tilt_value() < -0.99, "tilt: left edge down steers left (%.2f)" % hud.tilt_value())
	hud.tilt_override = Vector3(-0.15, 0.0, 9.8)
	check(hud.tilt_value() == 0.0, "tilt: a tiny wobble is ignored (dead zone)")
	hud.tilt_override = Vector3(-2.25, 0.0, 9.5)
	var half := hud.tilt_value()
	check(half > 0.4 and half < 0.6, "tilt: half the angle gives about half the steering (%.2f)" % half)
	for i in 60:
		hud._update_steering(0.016)
	check(hud.get_steer() > 0.4 and hud.get_steer() < 0.6, "tilt: filtered steering follows (%.2f)" % hud.get_steer())
	SaveData.set_setting("tilt_invert", true)
	hud.apply_settings()
	check(hud.tilt_value() < -0.4, "tilt: «Інвертувати» flips the direction")
	SaveData.set_setting("tilt_invert", false)
	hud.apply_settings()
	hud.tilt_override = Vector3(-3.0, 0.0, 9.0)        # hold the phone slightly tilted and calibrate
	hud.calibrate_tilt()
	check(absf(hud.tilt_value()) < 0.001 and is_equal_approx(float(setting("tilt_neutral")), -3.0), "tilt: «Відкалібрувати» makes the current pose neutral and saves it")
	hud.tilt_override = Vector3(-4.5, 0.0, 8.7)
	check(hud.tilt_value() > 0.2 and hud.tilt_value() < 0.5, "tilt: steering is relative to the calibrated pose (%.2f)" % hud.tilt_value())
	hud.tilt_override = null
	SaveData.set_setting("tilt_neutral", 0.0)

	# ---------------------------------------------------------------- left-handed layout, size, opacity
	SaveData.set_setting("steer_mode", 0)
	SaveData.set_setting("left_hand", false)
	hud.apply_settings()
	hud.layout_for(Vector2(1560, 720))
	hud.set_context(true, true)
	var gas_right := hud.gas_btn.position.x + hud.gas_btn.size.x * 0.5
	var stick_left := hud.move_stick.position.x + hud.move_stick.size.x * 0.5
	check(gas_right > 780.0 and stick_left < 780.0, "right-handed: pedals on the right, steering on the left")
	press(st, "left_hand", 1)
	hud.layout_for(Vector2(1560, 720))
	gas_right = hud.gas_btn.position.x + hud.gas_btn.size.x * 0.5
	stick_left = hud.move_stick.position.x + hud.move_stick.size.x * 0.5
	check(hud.left_hand and gas_right < 780.0 and stick_left > 780.0 and bool(setting("left_hand")), "left-handed: everything mirrored (pedals left, steering right) and stored")
	press(st, "left_hand", 0)
	var r0 := hud.gas_btn.radius
	slide(st, "button_scale", 1.4)
	check(is_equal_approx(hud.gas_btn.radius, r0 * 1.4) and is_equal_approx(hud.move_stick.radius, VirtualJoystick.BASE_RADIUS * 1.4)
		and is_equal_approx(hud.wheel.radius, SteeringWheel.BASE_RADIUS * 1.15), "«Розмір кнопок» scales the buttons and the stick (the wheel stops at 115 %)")
	slide(st, "button_opacity", 0.5)
	check(is_equal_approx(hud.gas_btn.modulate.a, 0.5) and is_equal_approx(hud.move_stick.modulate.a, 0.5), "«Видимість кнопок» sets their opacity")
	slide(st, "button_scale", 1.0)
	slide(st, "button_opacity", 0.9)

	# ---------------------------------------------------------------- graphics, weather, time, sound from the settings
	press(st, "quality", 0)
	check(quality.level == 0 and int(setting("quality")) == 0, "graphics «Низька» applied and saved")
	press(st, "quality", 2)
	check(quality.level == 2 and int(setting("quality")) == 2, "graphics «Висока» applied and saved")
	(st._checks["auto_quality"] as Button).button_pressed = false
	check(not quality.auto and not bool(setting("auto_quality")), "turning off automatic lowering is stored")
	press(st, "weather_mode", 3)
	check(weather.state == Weather.RAIN and not weather.auto and int(setting("weather_mode")) == 2, "weather «Дощ» is set and stays (no automatic changes)")
	press(st, "weather_mode", 4)
	check(weather.state == Weather.FOG and not weather.auto, "weather «Туман»")
	press(st, "weather_mode", 0)
	check(weather.auto and int(setting("weather_mode")) == -1, "weather «Авто» turns the automatic changes back on")
	press(st, "weather_mode", 1)
	check(weather.state == Weather.CLEAR and not weather.auto, "weather «Ясно»")
	var dn: DayNight = main._daynight
	press(st, "time_of_day", 3)
	check(absf(dn.hours - 23.5) < 0.2, "time «Ніч» jumps the clock to night (%s)" % dn.clock_text())
	press(st, "time_of_day", 0)
	check(absf(dn.hours - 7.0) < 0.2, "time «Ранок» -> 07:00 (%s)" % dn.clock_text())
	var t0 := dn.hours
	st.time_skip.emit(3.0)
	check(absf(fposmod(dn.hours - t0, 24.0) - 3.0) < 0.2, "«Проспати 3 години» moves the clock by 3 h")
	slide(st, "volume", 0.5)
	check(is_equal_approx(float(setting("volume")), 0.5) and absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.5)) < 0.1, "volume slider changes the master volume and is saved")
	slide(st, "volume", 0.0)
	check(AudioServer.get_bus_volume_db(0) <= -60.0, "volume 0 mutes")
	slide(st, "volume", 0.8)
	check(not st._value_labels.is_empty() and (st._value_labels["volume"] as Label).text == "80 %", "slider values are shown as percentages")

	# a new run reads it all back
	SaveData.set_setting("steer_mode", 2)
	SaveData.set_setting("left_hand", true)
	SaveData._data = {}
	var h2 := Hud.new()
	root.add_child(h2)
	await process_frame
	check(h2.steer_mode == Hud.STEER_WHEEL and h2.left_hand, "a fresh HUD starts with the saved steering mode and hand")
	h2.queue_free()
	SaveData.set_setting("steer_mode", 0)
	SaveData.set_setting("left_hand", false)
	hud.apply_settings()
	hud.set_context(false, false)

	# ---------------------------------------------------------------- reset button
	st.open_screen()
	SaveData.set_setting("steer_mode", 3)
	SaveData.set_setting("sensitivity", 1.4)
	SaveData.set_setting("button_scale", 1.3)
	hud.apply_settings()
	st.sync_from_profile()
	var reset: Button
	for b in st._pages[3].find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Скинути"):
			reset = b
	check(reset != null, "the settings have a «Скинути налаштування керування» button")
	if reset != null:
		reset.pressed.emit()
		check(int(setting("steer_mode")) == 0 and is_equal_approx(float(setting("sensitivity")), 1.0) and is_equal_approx(float(setting("button_scale")), 1.0)
			and hud.steer_mode == 0, "reset puts the control settings back to the defaults")
	# the credits (OpenStreetMap / ODbL / USGS) are reachable from the menu
	var cr: Button
	for b in st._pages[3].find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Автори"):
			cr = b
	check(cr != null, "the settings have an «Автори та джерела даних» button")
	if cr != null:
		cr.pressed.emit()
		check(hud._credits.visible and not st.visible and not paused and "OpenStreetMap" in Credits.TEXT and "USGS" in Credits.TEXT, "it opens the credits (OSM / ODbL, USGS) and closes the menu")
		hud._credits.visible = false
	st.close_screen()

	# ---------------------------------------------------------------- driving with each steering mode
	player.global_position = car.global_position + car.global_transform.basis.x * 2.5 + Vector3(0, 0.3, 0)
	await frames(10)
	main._on_interact()
	check(main._state == 1, "enter the car")
	await frames(20)
	# stick
	SaveData.set_setting("steer_mode", 0)
	hud.apply_settings()
	hud.move_stick.output = Vector2(0.7, 0.0)
	await frames(2)
	check(is_equal_approx(car.steer_in, 0.7), "car, joystick mode: steer_in = stick x (%.2f)" % car.steer_in)
	hud.move_stick.output = Vector2.ZERO
	# arrows
	SaveData.set_setting("steer_mode", 1)
	hud.apply_settings()
	hud.right_btn.held = true
	await frames(60)
	check(car.steer_in > 0.95, "car, arrows mode: holding the right arrow steers right (%.2f)" % car.steer_in)
	hud.right_btn.held = false
	await frames(60)
	check(absf(car.steer_in) < 0.05, "car, arrows mode: release centres the steering (%.2f)" % car.steer_in)
	# wheel
	SaveData.set_setting("steer_mode", 2)
	hud.apply_settings()
	hud.wheel.output = -0.6
	await frames(2)
	check(is_equal_approx(car.steer_in, -0.6), "car, wheel mode: steer_in = wheel (%.2f)" % car.steer_in)
	hud.wheel.output = 0.0
	# tilt
	SaveData.set_setting("steer_mode", 3)
	hud.apply_settings()
	hud.tilt_override = Vector3(-4.5, 0.0, 8.7)
	await frames(60)
	check(car.steer_in > 0.95, "car, tilt mode: tilting right steers right (%.2f)" % car.steer_in)
	hud.tilt_override = Vector3(0.0, 0.0, 9.8)
	await frames(60)
	check(absf(car.steer_in) < 0.05, "car, tilt mode: phone level -> straight (%.2f)" % car.steer_in)
	hud.tilt_override = null
	# the car really turns the way the wheel says
	SaveData.set_setting("steer_mode", 2)
	hud.apply_settings()
	car.global_position = car.global_position            # keep
	var y0 := car.heading()
	hud.wheel.output = 0.8
	Input.action_press("move_forward")
	await frames(90)
	Input.action_release("move_forward")
	var turned := angle_difference(y0, car.heading())
	hud.wheel.output = 0.0
	check(absf(turned) > 0.15, "car, wheel mode: the car turns (%.2f rad)" % turned)
	# the car stands still while the settings are open
	st.open_screen()
	var p0 := car.global_position
	await frames(30)
	check(car.global_position.distance_to(p0) < 0.01, "the game is paused while the settings are open")
	st.close_screen()
	check(not paused, "…and runs again after closing")

	# the profile after all of that is readable, and the quality save of the regression tests stays valid
	SaveData._data = {}
	d = SaveData.load_data()
	check(int(d["quality"]) in [0, 1, 2], "profile is still valid at the end")

	DirAccess.remove_absolute(TEST_SAVE)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
