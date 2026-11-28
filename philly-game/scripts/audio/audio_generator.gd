class_name AudioGenerator
extends RefCounted
## Synthesize audio streams (engine, ambient) on-the-fly.

## Generate a sine-wave tone at freq Hz, duration in seconds, amplitude 0-1.
static func synth_tone(freq: float, duration: float, amplitude: float = 0.5) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	var sample_rate := 44100
	var num_samples := int(sample_rate * duration)
	var frames := PackedVector2Array()

	for i in num_samples:
		var t := float(i) / sample_rate
		var phase := 2.0 * PI * freq * t
		var sample := sin(phase) * amplitude
		frames.append(Vector2(sample, sample))

	wav.mix_rate = sample_rate
	wav.stereo = true
	wav.data = frames
	return wav


## Engine loop: low freq + harmonics, slightly noisy.
static func synth_engine_loop(duration: float = 2.0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	var sample_rate := 44100
	var num_samples := int(sample_rate * duration)
	var frames := PackedVector2Array()

	for i in num_samples:
		var t := float(i) / sample_rate
		var phase := 2.0 * PI * 80.0 * t
		var sample := 0.0
		sample += sin(phase) * 0.4
		sample += sin(phase * 2.0) * 0.2
		sample += sin(phase * 3.0) * 0.1
		sample += randf_range(-1.0, 1.0) * 0.05
		sample = clampf(sample, -1.0, 1.0)
		frames.append(Vector2(sample, sample))

	wav.mix_rate = sample_rate
	wav.stereo = true
	wav.data = frames
	return wav


## Ambient city hum: mixed low frequencies.
static func synth_ambient_hum(duration: float = 4.0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	var sample_rate := 44100
	var num_samples := int(sample_rate * duration)
	var frames := PackedVector2Array()

	for i in num_samples:
		var t := float(i) / sample_rate
		var sample := 0.0
		sample += sin(2.0 * PI * 55.0 * t) * 0.15
		sample += sin(2.0 * PI * 110.0 * t) * 0.1
		sample += sin(2.0 * PI * 220.0 * t) * 0.08
		sample = clampf(sample, -1.0, 1.0)
		frames.append(Vector2(sample, sample))

	wav.mix_rate = sample_rate
	wav.stereo = true
	wav.data = frames
	return wav


## Synth music: simple melodic loop (C major scale).
static func synth_music_loop(duration: float = 8.0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	var sample_rate := 44100
	var num_samples := int(sample_rate * duration)
	var frames := PackedVector2Array()

	var notes := [261.6, 329.6, 392.0, 440.0, 392.0, 329.6]  # C E G A G E
	var note_duration := duration / notes.size()

	for i in num_samples:
		var t := float(i) / sample_rate
		var note_idx := int((t / duration) * notes.size()) % notes.size()
		var freq := notes[note_idx]
		var phase := 2.0 * PI * freq * t
		var sample := sin(phase) * 0.3
		sample += sin(phase * 2.0) * 0.1
		frames.append(Vector2(sample, sample))

	wav.mix_rate = sample_rate
	wav.stereo = true
	wav.data = frames
	return wav
