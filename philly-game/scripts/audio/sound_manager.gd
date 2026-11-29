class_name SoundManager
extends Node
## Engine sound for the player's car (pitch follows speed) and a city ambience bed.

var engine_player := AudioStreamPlayer.new()
var ambient_player := AudioStreamPlayer.new()
var _car: Car


func _ready() -> void:
	name = "SoundManager"
	engine_player.stream = AudioGenerator.synth_engine_loop()
	ambient_player.stream = AudioGenerator.synth_city_ambience()
	ambient_player.volume_db = -20.0
	add_child(engine_player)
	add_child(ambient_player)
	ambient_player.play()


func setup(car: Car) -> void:
	_car = car


func _process(_delta: float) -> void:
	if _car == null:
		return
	if not _car.driven:
		if engine_player.playing:
			engine_player.stop()
		return
	if not engine_player.playing:
		engine_player.play()
	var kmh := _car.speed_kmh()
	engine_player.pitch_scale = 0.8 + clampf(kmh / 70.0, 0.0, 1.6) + _car.throttle * 0.15
	engine_player.volume_db = -14.0 + clampf(kmh / 12.0, 0.0, 8.0)
