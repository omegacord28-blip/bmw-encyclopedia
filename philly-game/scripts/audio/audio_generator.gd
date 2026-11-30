class_name AudioGenerator
extends RefCounted
## Procedural looping sounds as 16-bit mono AudioStreamWAV.

const RATE := 22050


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples.size()
	return wav


## Engine idle loop: 40 Hz firing pulses with harmonics. 0.5 s holds whole cycles, so it loops seamlessly.
static func synth_engine_loop() -> AudioStreamWAV:
	var n := RATE / 2
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var ph := TAU * 40.0 * t
		var v := sin(ph) * 0.45 + sin(ph * 2.0) * 0.25 + sin(ph * 3.0) * 0.12 + sin(ph * 5.0) * 0.06
		v *= 0.75 + 0.25 * sin(ph * 0.5)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		s[i] = v * 0.7 + lp * 0.12
	return _to_wav(s)


## Distant city traffic rumble: low-passed noise, crossfaded so the loop has no click.
static func synth_city_ambience() -> AudioStreamWAV:
	var n := RATE * 3
	var fade := RATE / 4
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var a := 0.0
	var b := 0.0
	for i in raw.size():
		a = lerpf(a, rng.randf_range(-1.0, 1.0), 0.02)
		b = lerpf(b, rng.randf_range(-1.0, 1.0), 0.2)
		raw[i] = a * 2.2 + b * 0.08
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		s[i] = raw[i]
	for i in fade:
		var k := float(i) / fade
		s[i] = raw[n + i] * (1.0 - k) + raw[i] * k
	return _to_wav(s)


## Rain: a bed of hiss (high-passed noise) with random drop clicks, crossfaded into a seamless 3 s loop.
static func synth_rain() -> AudioStreamWAV:
	var n := RATE * 3
	var fade := RATE / 4
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var lp := 0.0
	var click := 0.0
	for i in raw.size():
		var w := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, w, 0.22)
		if rng.randf() < 0.004:
			click = rng.randf_range(0.5, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		click *= 0.86
		raw[i] = (w - lp) * 0.34 + click * 0.28
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		s[i] = raw[i]
	for i in fade:
		var k := float(i) / fade
		s[i] = raw[n + i] * (1.0 - k) + raw[i] * k
	return _to_wav(s)


## Helicopter rotor: 14 thumps a second (whole cycles, so a 1 s loop is seamless) over a low turbine hiss.
static func synth_rotor() -> AudioStreamWAV:
	var n := RATE
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var ph := fmod(t * 14.0, 1.0)
		var env := exp(-ph * 8.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.12)
		s[i] = sin(TAU * 62.0 * t) * env * 0.55 + lp * env * 0.5 + lp * 0.06
	return _to_wav(s)


static var _siren: AudioStreamWAV

## US-style "wail" siren, 3 s per sweep. Mean pitch 1000 Hz over a symmetric sweep keeps
## the phase whole at the loop point, so it loops without a click. Generated once, shared.
static func siren() -> AudioStreamWAV:
	if _siren != null:
		return _siren
	var n := RATE * 3
	var s := PackedFloat32Array()
	s.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / n
		var tri := 1.0 - 4.0 * absf(t - 0.5)           # -1 .. 1 .. -1
		var f := 1000.0 + 350.0 * tri
		ph += TAU * f / RATE
		s[i] = (sin(ph) * 0.6 + sin(ph * 2.0) * 0.18 + sin(ph * 3.0) * 0.08) * 0.8
	_siren = _to_wav(s)
	return _siren


static var _explosion: AudioStreamWAV

## 1.4 s boom: low-passed noise burst with a fast attack and long exponential decay. Not looped.
static func explosion() -> AudioStreamWAV:
	if _explosion != null:
		return _explosion
	var n := int(RATE * 1.4)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / RATE
		a = lerpf(a, rng.randf_range(-1.0, 1.0), 0.08)
		b = lerpf(b, rng.randf_range(-1.0, 1.0), 0.5)
		var env := exp(-t * 3.2) * minf(t / 0.004, 1.0)
		s[i] = (a * 2.8 + b * 0.35 * exp(-t * 12.0)) * env
	_explosion = _to_wav(s)
	_explosion.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return _explosion


## A one-shot (no loop) 16-bit mono stream.
static func _one_shot(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := _to_wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav


## A footstep on pavement: a short thud plus a dry click, `variant` 0..2 changes the pitch a little.
static func footstep(variant: int) -> AudioStreamWAV:
	var n := int(RATE * 0.11)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31 + variant
	var f := 95.0 + 18.0 * variant
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.35)
		s[i] = (sin(TAU * f * t) * exp(-t * 55.0) * 0.8 + lp * exp(-t * 70.0) * 0.55) * 0.9
	return _one_shot(s)


## A bird: two or three quick rising / falling whistles.
static func bird_chirp(variant: int) -> AudioStreamWAV:
	var notes := 2 + variant % 2
	var n := int(RATE * (0.12 * notes + 0.05))
	var s := PackedFloat32Array()
	s.resize(n)
	var base := 2400.0 + 500.0 * float(variant)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := int(t / 0.12)
		var u := fmod(t, 0.12) / 0.12
		var env := sin(PI * u) * (1.0 if k < notes else 0.0)
		var f := base * (1.0 + 0.25 * u * (1.0 if (k + variant) % 2 == 0 else -1.0)) + 200.0 * float(k)
		ph += TAU * f / RATE
		s[i] = (sin(ph) + 0.25 * sin(ph * 2.0)) * env * 0.35
	return _one_shot(s)


## Crickets at night: a 2 s loop of 4 kHz chirp bursts (whole bursts, so it repeats without a click).
static func crickets() -> AudioStreamWAV:
	var n := RATE * 2
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var u := fmod(t, 0.5) / 0.5                          # four chirp groups per loop, each of 3 pulses
		var pulse := fmod(u * 3.0, 1.0)
		var env := (1.0 if u < 0.62 else 0.0) * (0.5 + 0.5 * sin(PI * pulse))
		s[i] = sin(TAU * 4300.0 * t + 6.0 * sin(TAU * 40.0 * t)) * env * 0.12
	return _to_wav(s)


## Tuning between radio stations: a sweep of filtered noise with a whistle, 0.35 s.
static func tune_static() -> AudioStreamWAV:
	var n := int(RATE * 0.35)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := sin(PI * t / 0.35)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.45)
		var whistle := sin(TAU * (500.0 + 2600.0 * t / 0.35) * t) * 0.18
		s[i] = (lp * 0.5 + whistle) * env
	return _one_shot(s)
