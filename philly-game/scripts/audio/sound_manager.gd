class_name SoundManager
extends Node
## Engine sound for the player's car (pitch follows speed), a city ambience bed, footsteps, birds by day and
## crickets by night (not in rain).

var engine_player := AudioStreamPlayer.new()
var ambient_player := AudioStreamPlayer.new()
var _car: Car
var daynight: DayNight
var weather: Weather
var _steps: Array[AudioStreamPlayer] = []
var _step_streams: Array[AudioStreamWAV] = []
var _step_i := 0
var _birds: Array[AudioStreamPlayer] = []
var _bird_streams: Array[AudioStreamWAV] = []
var _bird_t := 4.0
var _crickets := AudioStreamPlayer.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "SoundManager"
	engine_player.stream = AudioGenerator.synth_engine_loop()
	ambient_player.stream = AudioGenerator.synth_city_ambience()
	ambient_player.volume_db = -20.0
	add_child(engine_player)
	add_child(ambient_player)
	ambient_player.play()
	_rng.randomize()
	for v in 3:
		_step_streams.append(AudioGenerator.footstep(v))
	for v in 4:
		_bird_streams.append(AudioGenerator.bird_chirp(v))
	for i in 2:
		var sp := AudioStreamPlayer.new()
		add_child(sp)
		_steps.append(sp)
		var bp := AudioStreamPlayer.new()
		add_child(bp)
		_birds.append(bp)
	_crickets.stream = AudioGenerator.crickets()
	_crickets.volume_db = -60.0
	add_child(_crickets)


func setup(car: Car) -> void:
	_car = car


## A foot comes down: a quiet thud, louder when running.
func play_step(strength: float) -> void:
	var sp := _steps[_step_i % _steps.size()]
	_step_i += 1
	sp.stream = _step_streams[_rng.randi() % _step_streams.size()]
	sp.volume_db = -22.0 + 9.0 * strength
	sp.pitch_scale = _rng.randf_range(0.9, 1.12)
	sp.play()


## Birds by day, crickets by night, nothing in the rain (the settings pause the tree, so this only runs in play).
func _ambience(delta: float) -> void:
	var night := daynight.night_factor() if daynight != null else 0.0
	var rain := weather.rain if weather != null else 0.0
	var calm := rain < 0.25
	var want_birds := calm and night < 0.35
	_bird_t -= delta
	if _bird_t <= 0.0:
		_bird_t = _rng.randf_range(2.5, 8.0)
		if want_birds:
			var bp := _birds[_rng.randi() % _birds.size()]
			bp.stream = _bird_streams[_rng.randi() % _bird_streams.size()]
			bp.volume_db = _rng.randf_range(-27.0, -19.0)
			bp.pitch_scale = _rng.randf_range(0.85, 1.25)
			bp.play()
	var want_crickets := calm and night > 0.6
	var target_db := -27.0 if want_crickets else -60.0
	if not _crickets.playing and want_crickets:
		_crickets.play()
	_crickets.volume_db = move_toward(_crickets.volume_db, target_db, 30.0 * delta)
	if _crickets.playing and not want_crickets and _crickets.volume_db <= -59.0:
		_crickets.stop()


func _process(delta: float) -> void:
	_ambience(delta)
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
