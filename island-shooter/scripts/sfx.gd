extends Node
## Fully procedural audio (no audio files): gunshots, explosions, surf, wind, birds,
## engines, footsteps. Drop real files into res://audio/<name>.ogg/.wav to override a sound.

const RATE := 22050
const LOW_RATE := 11025

var _streams: Dictionary = {}
var _pool2d: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _surf: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _eng: Dictionary = {}
var _bird_t: float = 4.0
var _step_dist: float = 0.0
var _underwater: bool = false
var _lowpass := AudioEffectLowPassFilter.new()
var _music_calm: AudioStreamPlayer
var _music_combat: AudioStreamPlayer
var _cicada: AudioStreamPlayer
var _crickets: AudioStreamPlayer
var _combat_mix: float = 0.0
var _world_bus: int = 0
var _music_bus: int = 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 4242
	_setup_buses()
	var _t0 := Time.get_ticks_msec()
	_build_streams()
	print("[load] audio %d ms" % (Time.get_ticks_msec() - _t0))
	if OS.get_environment("ISLAND_DUMPAUDIO") != "":
		for k in ["music_calm", "music_combat", "cicada", "crickets", "bark0", "step_sand", "step_wood"]:
			(_streams[k] as AudioStreamWAV).save_to_wav(OS.get_environment("ISLAND_DUMPAUDIO") + "/" + k + ".wav")
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "World"
		add_child(p)
		_pool2d.append(p)
	_surf = _loop_player("surf", -40.0)
	_wind = _loop_player("wind", -40.0)
	_rain = _loop_player("rain", -80.0)
	for k in ["boat", "jeep"]:
		var p := _loop_player("eng_" + k, -80.0)
		_eng[k] = p
	_cicada = _loop_player("cicada", -80.0)
	_crickets = _loop_player("crickets", -80.0)
	_music_calm = _loop_player("music_calm", -80.0)
	_music_combat = _loop_player("music_combat", -80.0)
	_music_calm.bus = "Music"
	_music_combat.bus = "Music"
	apply_music_volume()

func _setup_buses() -> void:
	# World: all game sounds, with a light reverb tail and the underwater low-pass
	_world_bus = AudioServer.bus_count
	AudioServer.add_bus(_world_bus)
	AudioServer.set_bus_name(_world_bus, "World")
	AudioServer.set_bus_send(_world_bus, "Master")
	_lowpass.cutoff_hz = 900.0
	AudioServer.add_bus_effect(_world_bus, _lowpass, 0)
	AudioServer.set_bus_effect_enabled(_world_bus, 0, false)
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.55
	rev.damping = 0.6
	rev.wet = 0.12
	rev.dry = 1.0
	rev.predelay_msec = 60.0
	AudioServer.add_bus_effect(_world_bus, rev, 1)
	_music_bus = AudioServer.bus_count
	AudioServer.add_bus(_music_bus)
	AudioServer.set_bus_name(_music_bus, "Music")
	AudioServer.set_bus_send(_music_bus, "Master")

func apply_music_volume() -> void:
	AudioServer.set_bus_volume_db(_music_bus, linear_to_db(maxf(Game.music, 0.001)))

func _loop_player(stream_name: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = _streams[stream_name]
	p.volume_db = db
	p.bus = "World"
	add_child(p)
	p.play()
	return p

# ------------------------------------------------------------------ API
func play(sound: String, pos: Variant = null, vol_db: float = 0.0) -> void:
	if not _streams.has(sound):
		return
	if pos is Vector3:
		var pl := _get3d()
		pl.stream = _streams[sound]
		pl.volume_db = vol_db
		pl.global_position = pos
		pl.pitch_scale = _rng.randf_range(0.94, 1.06)
		pl.play()
		if sound.begins_with("shot_") or sound == "explosion":
			_echo(sound, pos, vol_db)
	else:
		var p2 := _get2d()
		p2.stream = _streams[sound]
		p2.volume_db = vol_db
		p2.pitch_scale = _rng.randf_range(0.96, 1.04)
		p2.play()
		if (sound.begins_with("shot_") and sound != "shot_suppressed") or sound == "explosion" or sound == "rocket":
			_echo(sound, null, vol_db)

func _echo(sound: String, pos: Variant, vol_db: float) -> void:
	# distant slap-back from the jungle / hills: a later, quieter, darker copy
	var delay := _rng.randf_range(0.28, 0.55)
	get_tree().create_timer(delay).timeout.connect(_play_echo.bind(sound, pos, vol_db - 13.0))

func _play_echo(sound: String, pos: Variant, vol_db: float) -> void:
	if pos is Vector3:
		var pl := _get3d()
		pl.stream = _streams[sound]
		pl.volume_db = vol_db
		pl.global_position = pos
		pl.pitch_scale = 0.82
		pl.play()
	else:
		var p2 := _get2d()
		p2.stream = _streams[sound]
		p2.volume_db = vol_db
		p2.pitch_scale = 0.82
		p2.play()

func stream(sound: String) -> AudioStream:
	return _streams.get(sound)

func _heli_loop() -> AudioStreamWAV:
	# 1 s loop, 14 blade "chops" per second over low rumbling noise
	var n := LOW_RATE
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	for i in n:
		var t := float(i) / LOW_RATE
		f += (_noise() - f) * 0.12
		var chop := pow(absf(sin(PI * 14.0 * t)), 8.0)
		out[i] = f * (0.35 + 1.4 * chop) * 1.6 + sin(TAU * 42.0 * t) * 0.12
	return _wav(out, true, LOW_RATE)

func engine(which: String, speed01: float, throttle: float) -> void:
	var p: AudioStreamPlayer = _eng.get(which)
	if p == null:
		return
	if speed01 < 0.0:
		p.volume_db = lerpf(p.volume_db, -80.0, 0.2)
		return
	var base := 0.75 if which == "jeep" else 0.85
	p.pitch_scale = base + clampf(speed01, 0.0, 1.2) * 1.5 + absf(throttle) * 0.15
	p.volume_db = lerpf(p.volume_db, -9.0 + absf(throttle) * 3.0, 0.15)

func set_rain(v: float) -> void:
	_rain.volume_db = lerpf(_rain.volume_db, lerpf(-80.0, -15.0, v) if v > 0.02 else -80.0, 0.1)

func set_underwater(on: bool) -> void:
	if on == _underwater:
		return
	_underwater = on
	AudioServer.set_bus_effect_enabled(_world_bus, 0, on)

func _get2d() -> AudioStreamPlayer:
	for p in _pool2d:
		if not p.playing:
			return p
	return _pool2d[0]

func _get3d() -> AudioStreamPlayer3D:
	for p in _pool3d:
		if not p.playing:
			return p
	if _pool3d.size() < 18:
		var n := AudioStreamPlayer3D.new()
		n.bus = "World"
		n.unit_size = 14.0
		n.max_distance = 320.0
		add_child(n)
		_pool3d.append(n)
		return n
	return _pool3d[0]

# ------------------------------------------------------------------ ambience, footsteps
func _process(delta: float) -> void:
	var p := Game.player as Player
	var w := Game.world as IslandWorld
	if p == null or w == null or not is_instance_valid(p):
		_surf.volume_db = lerpf(_surf.volume_db, -80.0, 0.1)
		_wind.volume_db = lerpf(_wind.volume_db, -80.0, 0.1)
		_cicada.volume_db = -80.0
		_crickets.volume_db = -80.0
		_music_combat.volume_db = lerpf(_music_combat.volume_db, -80.0, 0.1)
		_music_calm.volume_db = lerpf(_music_calm.volume_db, -16.0, 0.05)
		return
	set_underwater(p.underwater)
	var pos := p.global_position
	var d := Vector2(pos.x, pos.z).length()
	var t := w.coast_radius(atan2(pos.z, pos.x)) - d     # >0 inland, <0 at sea
	var near_shore := clampf(1.0 - absf(t) / 110.0, 0.0, 1.0)
	var surf_db := -34.0 + near_shore * 28.0 + (4.0 if t < 0.0 else 0.0)
	var wind_db := -30.0 + clampf(pos.y / 40.0, 0.0, 1.0) * 8.0 + (5.0 if t < -20.0 else 0.0) + clampf(t / 300.0, 0.0, 1.0) * 3.0
	if p.in_vehicle:
		var sp: float = p.in_vehicle.linear_velocity.length()
		wind_db += clampf(sp / 15.0, 0.0, 1.0) * 6.0
	if p.underwater:
		surf_db -= 6.0
		wind_db = -60.0
	_surf.volume_db = lerpf(_surf.volume_db, surf_db, 1.0 - exp(-2.0 * delta))
	# insects: cicadas by day, crickets at night, deep in the jungle
	var jungle := clampf((t - 30.0) / 120.0, 0.0, 1.0) * (0.0 if p.underwater else 1.0)
	var cic_db := -60.0 + 40.0 * jungle * w.day_factor * (1.0 - w.rain)
	var cri_db := -60.0 + 42.0 * clampf(t / 60.0, 0.0, 1.0) * (1.0 - w.day_factor) * (1.0 - w.rain) * (0.0 if p.underwater else 1.0)
	_cicada.volume_db = lerpf(_cicada.volume_db, cic_db, 1.0 - exp(-1.0 * delta))
	_crickets.volume_db = lerpf(_crickets.volume_db, cri_db, 1.0 - exp(-1.0 * delta))
	# music: calm marimba <-> combat rhythm, following the alert level
	var lvl: int = Game.hud.alert_level if Game.hud else 0
	_combat_mix = move_toward(_combat_mix, 1.0 if lvl >= 2 else 0.0, delta / (1.5 if lvl >= 2 else 6.0))
	_music_calm.volume_db = lerpf(-40.0, -14.0, 1.0 - _combat_mix)
	_music_combat.volume_db = lerpf(-40.0, -11.0, _combat_mix)
	_wind.volume_db = lerpf(_wind.volume_db, wind_db, 1.0 - exp(-2.0 * delta))
	# birds, daytime, on land
	_bird_t -= delta
	if _bird_t <= 0.0:
		_bird_t = _rng.randf_range(2.5, 8.0)
		if w.day_factor > 0.4 and t > 5.0 and not p.underwater:
			var ang := _rng.randf() * TAU
			var r := _rng.randf_range(15.0, 55.0)
			play("bird%d" % _rng.randi_range(0, 3), pos + Vector3(cos(ang) * r, _rng.randf_range(4.0, 12.0), sin(ang) * r), -6.0)
	# footsteps
	if p.in_vehicle == null and not p.dead and p.is_on_floor():
		var sp2 := Vector2(p.velocity.x, p.velocity.z).length()
		if sp2 > 0.8:
			_step_dist += sp2 * delta
			var stride := 2.2 if sp2 > 6.0 else (1.6 if not p.crouching else 1.3)
			if _step_dist > stride:
				_step_dist = 0.0
				var wet := w.water_level_at(pos.x, pos.z) - pos.y > 0.1
				var gh := w.get_height(pos.x, pos.z)
				var surface := "splash_step" if wet else ("step_wood" if pos.y > gh + 0.35 else ("step_sand" if gh < 2.4 else "step"))
				play(surface, null, -12.0 if p.crouching else -6.0)
	elif p.swimming and Vector2(p.velocity.x, p.velocity.z).length() > 1.0:
		_step_dist += delta
		if _step_dist > 0.9:
			_step_dist = 0.0
			play("splash_step", null, -10.0)

# ------------------------------------------------------------------ synthesis
func _wav(samples: PackedFloat32Array, loop: bool = false, rate: int = RATE) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w

func _noise() -> float:
	return _rng.randf() * 2.0 - 1.0

func _burst(len_s: float, decay: float, lp: float, thump_hz: float, thump: float, gain: float = 0.9) -> AudioStreamWAV:
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	for i in n:
		var t := float(i) / RATE
		f += (_noise() - f) * lp
		var env := exp(-t * decay)
		var th := sin(TAU * thump_hz * t * (1.0 - 0.55 * t / len_s)) * exp(-t * decay * 0.7) * thump
		out[i] = (f * env * 1.6 + th) * gain
	_fade_tail(out, 0.03)
	return _wav(out)

func _fade_tail(a: PackedFloat32Array, secs: float) -> void:
	var n := int(secs * RATE)
	for i in n:
		a[a.size() - 1 - i] *= float(i) / n

func _sweep_noise(len_s: float, lp_start: float, lp_end: float, gain: float, peak: float = 0.5) -> AudioStreamWAV:
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	for i in n:
		var u := float(i) / n
		var lp := lerpf(lp_start, lp_end, u)
		f += (_noise() - f) * lp
		out[i] = f * sin(PI * pow(u, peak)) * gain
	return _wav(out)

func _tone_seq(notes: Array, dur: float, gain: float = 0.4) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for nt in notes:
		var s0 := int(nt[0] * RATE)
		var ln := int(nt[1] * RATE)
		for i in ln:
			if s0 + i >= n:
				break
			var t := float(i) / RATE
			out[s0 + i] += sin(TAU * nt[2] * t) * sin(PI * float(i) / ln) * gain
	return _wav(out)

func _chirp(seed_v: int) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var dur := 0.9
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var t0 := 0.0
	var notes := r.randi_range(2, 5)
	var base := r.randf_range(2200.0, 3800.0)
	for k in notes:
		var ln := r.randf_range(0.05, 0.12)
		var f0 := base * r.randf_range(0.8, 1.3)
		var f1 := f0 * r.randf_range(0.6, 1.6)
		var phase := 0.0
		var start := int(t0 * RATE)
		var cnt := int(ln * RATE)
		for i in cnt:
			if start + i >= n:
				break
			var u := float(i) / cnt
			var f := lerpf(f0, f1, u) + sin(u * 40.0) * 120.0
			phase += TAU * f / RATE
			out[start + i] += sin(phase) * sin(PI * u) * 0.35
		t0 += ln + r.randf_range(0.03, 0.09)
	return _wav(out)

func _loop_noise(secs: float, lp: float, swell_period: float, floor_v: float, gain: float, lp2: float = 0.0) -> AudioStreamWAV:
	var n := int(secs * LOW_RATE)
	var xf := int(0.4 * LOW_RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + xf)
	var f := 0.0
	var f2 := 0.0
	for i in n + xf:
		var nz := _noise()
		f += (nz - f) * lp
		f2 += (nz - f2) * (lp2 if lp2 > 0.0 else lp)
		raw[i] = f * 1.0 + (f2 - f) * 0.5
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var v := raw[i]
		if i < xf:
			var u := float(i) / xf
			v = raw[i] * u + raw[n + i] * (1.0 - u)
		var t := float(i) / LOW_RATE
		var sw := floor_v + (1.0 - floor_v) * pow(0.5 + 0.5 * sin(TAU * t / swell_period - 1.2), 2.0)
		out[i] = v * sw * gain
	return _wav(out, true, LOW_RATE)

func _engine(f0: float, cycles: int, rough: float) -> AudioStreamWAV:
	var n := int(float(cycles) / f0 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var ph := TAU * float(i) / n * cycles
		var v := 0.0
		for h in range(1, 9):
			v += sin(ph * h + sin(ph * 0.5) * rough) / float(h) * (1.0 if h % 2 == 1 else 0.6)
		out[i] = v * 0.22 * (0.85 + 0.15 * sin(ph * 0.5))
	return _wav(out, true)

func _voice(f0: float, dur: float, drop: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var u := float(i) / n
		var f := f0 * (1.0 - drop * u) * (1.0 + 0.03 * sin(u * 60.0))
		ph += f / RATE
		var saw := fposmod(ph, 1.0) * 2.0 - 1.0
		lp += (saw - lp) * 0.16
		out[i] = lp * sin(PI * pow(u, 0.6)) * 0.7
	return _wav(out)

func _build_streams() -> void:
	_streams["shot_pistol"] = _burst(0.28, 24.0, 0.55, 150.0, 0.35)
	_streams["shot_rifle"] = _burst(0.32, 19.0, 0.45, 115.0, 0.5)
	_streams["shot_shotgun"] = _burst(0.55, 11.0, 0.33, 85.0, 0.8)
	_streams["shot_sniper"] = _burst(0.8, 8.0, 0.28, 70.0, 0.9)
	_streams["explosion"] = _burst(1.7, 2.4, 0.07, 48.0, 1.0, 1.0)
	_streams["knife"] = _sweep_noise(0.22, 0.5, 0.15, 0.5)
	_streams["throw"] = _sweep_noise(0.3, 0.12, 0.3, 0.5)
	_streams["reload"] = _tone_seq([[0.02, 0.04, 900.0], [0.3, 0.05, 600.0], [0.38, 0.06, 1200.0]], 0.5, 0.35)
	_streams["empty"] = _tone_seq([[0.0, 0.03, 500.0]], 0.06, 0.4)
	_streams["swap"] = _tone_seq([[0.0, 0.04, 700.0], [0.07, 0.04, 900.0]], 0.15, 0.3)
	_streams["shot_suppressed"] = _burst(0.15, 30.0, 0.25, 0.0, 0.0, 0.45)
	_streams["warn"] = _tone_seq([[0.0, 0.08, 1200.0], [0.12, 0.08, 1200.0]], 0.22, 0.4)
	_streams["hit_tick"] = _tone_seq([[0.0, 0.03, 1900.0]], 0.05, 0.35)
	_streams["kill"] = _tone_seq([[0.0, 0.04, 1500.0], [0.05, 0.06, 1000.0]], 0.12, 0.4)
	_streams["pickup"] = _tone_seq([[0.0, 0.09, 880.0], [0.09, 0.12, 1320.0]], 0.25, 0.3)
	_streams["step"] = _burst(0.12, 38.0, 0.22, 90.0, 0.2, 0.6)
	_streams["splash_step"] = _burst(0.28, 12.0, 0.4, 0.0, 0.0, 0.7)
	_streams["door"] = _burst(0.25, 14.0, 0.15, 70.0, 0.6, 0.8)
	_streams["hurt"] = _voice(210.0, 0.3, 0.45)
	_streams["death"] = _voice(190.0, 0.7, 0.7)
	_streams["shout"] = _voice(150.0, 0.45, 0.25)
	for i in 4:
		_streams["bird%d" % i] = _chirp(100 + i * 17)
	_streams["surf"] = _loop_noise(6.0, 0.07, 6.0, 0.25, 1.5, 0.35)
	_streams["wind"] = _loop_noise(5.0, 0.03, 5.0, 0.4, 1.1)
	_streams["rain"] = _loop_noise(4.0, 0.45, 4.0, 0.85, 0.55, 0.7)
	_streams["heli"] = _heli_loop()
	_streams["step_sand"] = _burst(0.18, 22.0, 0.45, 0.0, 0.0, 0.5)
	_streams["step_wood"] = _burst(0.14, 30.0, 0.18, 160.0, 0.6, 0.7)
	_streams["cicada"] = _cicada_loop()
	_streams["crickets"] = _crickets_loop()
	_streams["music_calm"] = _music_calm_loop()
	_streams["music_combat"] = _music_combat_loop()
	for i in 3:
		_streams["bark%d" % i] = _voice(160.0 + i * 25.0, 0.35 + i * 0.08, 0.15 + i * 0.1)
	_streams["rocket"] = _sweep_noise(0.9, 0.5, 0.08, 0.9, 0.2)
	_streams["eng_boat"] = _engine(60.0, 30, 1.2)
	_streams["eng_jeep"] = _engine(40.0, 20, 0.8)
	# optional overrides from res://audio/
	for key in _streams.keys():
		for ext in [".ogg", ".wav"]:
			var path := "res://audio/%s%s" % [key, ext]
			if ResourceLoader.exists(path):
				_streams[key] = load(path)

# ------------------------------------------------------------------ insects & music
func _cicada_loop() -> AudioStreamWAV:
	var n := RATE * 3
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var pulse := pow(absf(sin(PI * 55.0 * t)), 4.0)
		var swell := 0.55 + 0.45 * sin(TAU * t / 3.0)
		out[i] = sin(TAU * 4300.0 * t) * pulse * swell * 0.18 + sin(TAU * 4720.0 * t) * pulse * 0.06
	return _wav(out, true)

func _crickets_loop() -> AudioStreamWAV:
	var n := int(RATE * 2.4)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var ph := fposmod(t, 0.6)
		var on := 0.0
		for k in 3:
			var c := ph - k * 0.05
			if c > 0.0 and c < 0.035:
				on = sin(PI * c / 0.035)
		out[i] = sin(TAU * 4600.0 * t) * on * 0.22
	return _wav(out, true)

func _marimba(out: PackedFloat32Array, start: float, freq: float, amp: float, rate: int) -> void:
	var s0 := int(start * rate)
	var ln := int(0.9 * rate)
	for i in ln:
		var idx := (s0 + i) % out.size()
		var t := float(i) / rate
		var env := exp(-t * 6.0)
		out[idx] += (sin(TAU * freq * t) + 0.25 * sin(TAU * freq * 4.0 * t) * exp(-t * 18.0)) * env * amp

func _note(semitones_from_a4: int) -> float:
	return 440.0 * pow(2.0, semitones_from_a4 / 12.0)

func _music_calm_loop() -> AudioStreamWAV:
	# 8 s loop: C - Am - F - G, marimba arpeggios over a soft pad
	var rate := LOW_RATE
	var n := rate * 8
	var out := PackedFloat32Array()
	out.resize(n)
	var chords := [[-9, -5, -2, 3], [-12, -9, -5, 0], [-16, -12, -9, -4], [-14, -10, -7, -2]]
	var pattern := [0, 1, 2, 3, 2, 1, 2, 3]
	for c in 4:
		var chord: Array = chords[c]
		for k in 8:
			var note: int = chord[pattern[k]]
			_marimba(out, c * 2.0 + k * 0.25, _note(note), 0.22 if k % 4 == 0 else 0.15, rate)
		for i in int(2.0 * rate):
			var t := float(i) / rate
			var idx := int(c * 2.0 * rate) + i
			var env := minf(t / 0.4, 1.0) * minf((2.0 - t) / 0.4, 1.0)
			var v := 0.0
			for note in chord:
				v += sin(TAU * _note(int(note) - 12) * t)
			out[idx] += v * 0.025 * env
	return _wav(out, true, rate)

func _music_combat_loop() -> AudioStreamWAV:
	# 4 s loop at 120 BPM (2 bars): kick, snare, hats, driving A-minor bass and stabs
	var rate := LOW_RATE
	var n := rate * 4
	var out := PackedFloat32Array()
	out.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var beat := 0.5
	for b in 8:
		var bt := b * beat
		# kick
		for i in int(0.25 * rate):
			var t := float(i) / rate
			var idx := (int(bt * rate) + i) % n
			out[idx] += sin(TAU * (110.0 - 70.0 * minf(t / 0.08, 1.0)) * t) * exp(-t * 14.0) * 0.6
		# snare on 2 and 4
		if b % 2 == 1:
			var f := 0.0
			for i in int(0.2 * rate):
				var t := float(i) / rate
				f += ((r.randf() * 2.0 - 1.0) - f) * 0.6
				out[(int(bt * rate) + i) % n] += (f * 0.4 + sin(TAU * 190.0 * t) * 0.15) * exp(-t * 16.0)
		# hats on 8ths
		for h in 2:
			var ht := bt + h * beat * 0.5
			for i in int(0.05 * rate):
				var t := float(i) / rate
				out[(int(ht * rate) + i) % n] += (r.randf() * 2.0 - 1.0) * exp(-t * 60.0) * 0.12
	# bass line (16ths), A minor riff
	var riff := [-24, -24, -21, -24, -19, -24, -17, -19]
	for k in 32:
		var st := k * 0.125
		var note: int = riff[(k / 2) % riff.size()]
		var f0 := _note(note)
		for i in int(0.12 * rate):
			var t := float(i) / rate
			var ph := fposmod(f0 * t, 1.0)
			out[(int(st * rate) + i) % n] += (ph * 2.0 - 1.0) * 0.13 * exp(-t * 9.0)
	# tension stabs
	for st in [0.0, 1.75, 2.0, 3.5]:
		for i in int(0.3 * rate):
			var t := float(i) / rate
			var v := sin(TAU * _note(0) * t) + sin(TAU * _note(3) * t) + sin(TAU * _note(7) * t)
			out[(int(st * rate) + i) % n] += v * 0.05 * exp(-t * 7.0)
	for i in n:
		out[i] = clampf(out[i], -1.0, 1.0)
	return _wav(out, true, rate)
