extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage22.gd
## Stage 22: the car radio (three stations, button / R, saved station and volume), footsteps, birds by day,
## crickets by night.

var fails := 0
const TEST_SAVE := "user://smoke22.json"


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## [sample rate, channels, bits, sample count, first, last, rms, peak] of a 16-bit WAV file.
func _wav_info(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var bytes := f.get_buffer(f.get_length())
	var rate := bytes.decode_u32(24)
	var ch := bytes.decode_u16(22)
	var bits := bytes.decode_u16(34)
	var data := 44
	var count := (bytes.size() - data) / 2
	var sum := 0.0
	var peak := 0.0
	for i in range(0, count, 7):
		var v := float(bytes.decode_s16(data + i * 2)) / 32768.0
		sum += v * v
		peak = maxf(peak, absf(v))
	return [rate, ch, bits, count, float(bytes.decode_s16(data)) / 32768.0, float(bytes.decode_s16(data + (count - 1) * 2)) / 32768.0, sqrt(sum / (count / 7.0)), peak]


func _init() -> void:
	DirAccess.remove_absolute(TEST_SAVE)
	SaveData.path = TEST_SAVE
	SaveData._data = {}
	SaveData.game_enabled = false
	PoliceHeli.audio = false

	# ---------------------------------------------------------------- the station files
	var rms := []
	var starts := []
	for name in ["rock", "jazz", "beat"]:
		var info := _wav_info("res://assets/audio/radio_%s.wav" % name)
		check(not info.is_empty() and info[0] == 16000 and info[1] == 1 and info[2] == 16, "%s: 16 kHz mono 16-bit" % name)
		var secs := float(info[3]) / float(info[0])
		check(secs > 40.0 and secs < 75.0, "%s: %.0f s long" % [name, secs])
		check(info[6] > 0.08 and info[7] < 1.0 and info[7] > 0.5, "%s: audible (rms %.2f, peak %.2f)" % [name, info[6], info[7]])
		check(absf(float(info[4]) - float(info[5])) < 0.35, "%s: its end meets its start, so the loop does not click (%.2f -> %.2f)" % [name, info[5], info[4]])
		rms.append(info[6])
		starts.append(info[4])
	check(not (is_equal_approx(rms[0], rms[1]) and is_equal_approx(rms[1], rms[2])), "the three stations differ")

	# ---------------------------------------------------------------- the Radio node
	var radio := Radio.new()
	root.add_child(radio)
	await _frames(2)
	check(radio.station == -1 and not radio.is_playing() and radio.station_name(-1) == "Радіо вимкнено", "the radio starts off")
	radio.set_station(0, false)
	check(radio.station == 0 and not radio.is_playing(), "a station is chosen but silent while nobody listens")
	radio.set_listening(true)
	check(radio.is_playing(), "…and plays when you sit in a car")
	var wav := radio._stream_of(0) as AudioStreamWAV
	check(wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == wav.data.size() / 2, "the station loops over its whole length")
	var seen := []
	for i in 4:
		radio.next()
		seen.append(radio.station)
	check(seen == [1, 2, -1, 0], "the button goes through the stations and off: %s" % str(seen))
	check(radio.station_name(1) == "Jazz Avenue 89.5" and radio.station_name(2) == "Beat Block 95.3", "stations have names")
	radio.set_listening(false)
	check(not radio.is_playing(), "leaving the car stops the music")
	radio.set_volume(0.0)
	check(radio._player.volume_db < -50.0, "volume 0 mutes it")
	radio.set_volume(1.0)
	check(radio._player.volume_db > Radio.BASE_DB - 1.0, "full volume plays at the base level")

	# ---------------------------------------------------------------- generated sounds
	var ok := true
	for v in 3:
		var fs := AudioGenerator.footstep(v)
		ok = ok and fs.loop_mode == AudioStreamWAV.LOOP_DISABLED and fs.data.size() > 1500 and fs.data.size() < 6000
	check(ok, "three footstep sounds (short one-shots)")
	var bird := AudioGenerator.bird_chirp(0)
	check(bird.loop_mode == AudioStreamWAV.LOOP_DISABLED and bird.data.size() > 4000, "a bird chirp")
	var cr := AudioGenerator.crickets()
	check(cr.loop_mode == AudioStreamWAV.LOOP_FORWARD and cr.data.size() == AudioGenerator.RATE * 4, "crickets loop over 2 s")
	check(AudioGenerator.tune_static().data.size() > 10000, "tuning static")

	# ---------------------------------------------------------------- the game
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:
		await process_frame
	await _frames(5)
	var hud: Hud = main._hud
	var player: Player = main._player
	var car: Car = main._car
	var mradio: Radio = main._radio
	check(InputMap.has_action("radio"), "R is the radio key")
	check(not hud.radio_btn.visible and not mradio.listening, "on foot: no radio button, nobody listening")
	main._next_station()
	check(mradio.station == -1, "on foot the radio cannot be tuned")

	# footsteps
	var steps := [0]
	player.footstep.connect(func(_s: float) -> void: steps[0] += 1)
	Input.action_press("move_forward")
	await _frames(120)
	Input.action_release("move_forward")
	check(steps[0] >= 4, "walking makes footsteps (%d in 2 s)" % steps[0])
	main._sound.play_step(1.0)
	var playing := 0
	for sp in main._sound._steps:
		if sp.playing:
			playing += 1
	check(playing >= 1, "a footstep sound plays")

	# the car
	player.global_position = car.global_position + car.global_transform.basis.x * 2.5 + Vector3(0, 0.3, 0)
	await _frames(10)
	main._on_interact()
	await _frames(30)
	check(main._state == 1 and hud.radio_btn.visible and mradio.listening, "in a car: the radio button shows and the radio listens")
	hud.radio_pressed.emit()
	check(mradio.station == 0 and int(SaveData.get_setting("radio")) == 0 and mradio.is_playing(), "the button tunes to the first station, it plays and is saved")
	await _frames(3)
	check(mradio.is_playing(), "…and keeps playing")
	hud.radio_pressed.emit()
	check(mradio.station == 1 and int(SaveData.get_setting("radio")) == 1, "the next press: %s" % mradio.station_name(mradio.station))
	hud.settings.open_screen()
	var slider: HSlider = hud.settings._sliders["radio_volume"]
	slider.value = 0.3
	hud.settings.close_screen()
	check(is_equal_approx(mradio.volume, 0.3) and is_equal_approx(float(SaveData.get_setting("radio_volume")), 0.3), "the radio volume slider in the settings works and is saved")
	main._on_interact()
	await _frames(10)
	check(main._state == 0 and not mradio.listening and not mradio.is_playing(), "getting out stops the music")

	# birds by day, crickets by night, nothing in the rain
	var sm: SoundManager = main._sound
	main._weather.auto = false
	main._weather.set_state(Weather.CLEAR, false)
	main._weather.snap()
	main._daynight.set_hour(12.0)
	sm._bird_t = 0.0
	sm._ambience(0.1)
	var chirping := false
	for bp in sm._birds:
		chirping = chirping or bp.playing
	check(chirping and not sm._crickets.playing, "by day: birds, no crickets")
	main._daynight.set_hour(23.5)
	for i in 30:
		sm._ambience(0.1)
	check(sm._crickets.playing and sm._crickets.volume_db > -45.0, "at night: crickets fade in (%.0f dB)" % sm._crickets.volume_db)
	for bp in sm._birds:
		bp.stop()
	sm._bird_t = 0.0
	sm._ambience(0.1)
	chirping = false
	for bp in sm._birds:
		chirping = chirping or bp.playing
	check(not chirping, "no birds at night")
	main._weather.set_state(Weather.RAIN, false)
	main._weather.snap()
	main._daynight.set_hour(12.0)
	sm._bird_t = 0.0
	sm._ambience(0.1)
	chirping = false
	for bp in sm._birds:
		chirping = chirping or bp.playing
	check(not chirping, "no birds in the rain")

	DirAccess.remove_absolute(TEST_SAVE)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)
