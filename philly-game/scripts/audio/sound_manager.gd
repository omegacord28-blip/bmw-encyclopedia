class_name SoundManager
extends Node
## Audio system: engine, music, ambient. All synth-generated on-the-fly.

var engine_player: AudioStreamPlayer
var music_player: AudioStreamPlayer
var ambient_player: AudioStreamPlayer
var _car: Car


func _init() -> void:
	name = "SoundManager"

	engine_player = AudioStreamPlayer.new()
	engine_player.name = "EnginePlayer"
	engine_player.bus = &"Master"
	add_child(engine_player)

	music_player = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.bus = &"Master"
	music_player.volume_db = -6.0
	add_child(music_player)

	ambient_player = AudioStreamPlayer.new()
	ambient_player.name = "AmbientPlayer"
	ambient_player.bus = &"Master"
	ambient_player.volume_db = -18.0
	add_child(ambient_player)

	call_deferred(&"_init_audio")


func _init_audio() -> void:
	_gen_engine_sound()
	_gen_music()
	_gen_ambient()
	if _car != null:
		engine_player.play()
		music_player.play()
		ambient_player.play()


func setup(car: Car) -> void:
	_car = car
	if engine_player.stream != null:
		engine_player.play()
		music_player.play()
		ambient_player.play()


func _gen_engine_sound() -> void:
	engine_player.stream = AudioGenerator.synth_engine_loop(2.0)


func _gen_music() -> void:
	music_player.stream = AudioGenerator.synth_music_loop(8.0)


func _gen_ambient() -> void:
	ambient_player.stream = AudioGenerator.synth_ambient_hum(4.0)


func _process(delta: float) -> void:
	if _car == null:
		return

	var speed := _car.speed_kmh()
	var pitch := 0.6 + clampf(speed / 60.0, 0.0, 0.8)
	engine_player.pitch_scale = pitch

	var vol := -80.0 if speed < 1.0 else -16.0 + clampf((speed - 1.0) / 40.0, 0.0, 14.0)
	engine_player.volume_db = vol

	if not engine_player.playing:
		engine_player.play()
	if not music_player.playing:
		music_player.play()
	if not ambient_player.playing:
		ambient_player.play()
