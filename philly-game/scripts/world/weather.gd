class_name Weather
extends Node
## Weather: clear / overcast / rain / fog. Changes ease in over several seconds.
##   sky + sun   : DayNight.overcast greys the sky and dims the sun
##   fog         : Environment.fog_density
##   rain        : CPUParticles3D that follow the camera (amount from the Quality preset) + a synthesised
##                 rain loop; wet ground darkens and turns glossy (WorldMaterials.set_wet), it dries slowly
##   driving     : Car.grip_scale (tyres slip more on wet roads), NpcCar.weather_speed (traffic slows down),
##                 headlights come on in rain and fog
## The cycle changes the weather every 100-220 s; the settings screen picks a state by hand (Weather.set_mode).
## (No automatic changes in headless runs, so tests stay deterministic.)

signal changed(state: int)

enum { CLEAR, CLOUDY, RAIN, FOG }

const NAMES := ["Ясно", "Хмарно", "Дощ", "Туман"]
const TOASTS := ["Розпогодилось", "Небо затягнуло хмарами", "Почався дощ", "Опустився туман"]
const FOG_DENSITY := [0.0015, 0.0022, 0.0038, 0.011]
const OVERCAST := [0.0, 0.6, 0.9, 0.75]
const WETNESS := [0.0, 0.0, 1.0, 0.3]
const RAIN_AMOUNT := [0.0, 0.0, 1.0, 0.0]
const FOGGY := [0.0, 0.0, 0.0, 1.0]
const WEIGHTS := [40, 25, 25, 10]
const RAIN_PARTICLES := 700

var state := CLEAR
var auto := true
var density := 1.0              # particle amount factor (Quality)
var overcast := 0.0             # eased values, 0..1
var wetness := 0.0
var rain := 0.0
var fog := 0.0
var fog_density := FOG_DENSITY[CLEAR]

var env: Environment
var daynight: DayNight
var camera: Camera3D

var _timer := 90.0
var _rng := RandomNumberGenerator.new()
var _fx := CPUParticles3D.new()
var _snd := AudioStreamPlayer.new()
var _last_amount := -1


func setup(e: Environment, dn: DayNight, cam: Camera3D) -> void:
	env = e
	daynight = dn
	camera = cam
	_rng.randomize()
	_timer = _rng.randf_range(90.0, 150.0)
	_fx.name = "Rain"
	_fx.lifetime = 1.0
	_fx.local_coords = false
	_fx.top_level = true
	_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_fx.emission_box_extents = Vector3(22.0, 0.5, 22.0)
	_fx.direction = Vector3(0.12, -1.0, 0.0)
	_fx.spread = 2.0
	_fx.initial_velocity_min = 24.0
	_fx.initial_velocity_max = 28.0
	_fx.gravity = Vector3.ZERO
	_fx.particle_flag_align_y = true
	_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	var streak := BoxMesh.new()
	streak.size = Vector3(0.02, 0.7, 0.02)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.8, 0.86, 0.96, 0.55)
	streak.material = mat
	_fx.mesh = streak
	_fx.emitting = false
	_set_amount()
	add_child(_fx)
	_snd.name = "RainSound"
	_snd.stream = AudioGenerator.synth_rain()
	_snd.volume_db = -60.0
	add_child(_snd)


func label() -> String:
	return NAMES[state]


## Next state by hand (the button); automatic changes pause for a few minutes.
func cycle() -> void:
	set_state((state + 1) % NAMES.size())
	_timer = 300.0


## From the settings screen: -1 = automatic changes, otherwise that weather stays until it is changed.
func set_mode(mode: int, announce := true) -> void:
	if mode < 0:
		auto = true
		_timer = _rng.randf_range(100.0, 220.0)
	else:
		auto = false
		set_state(mode, announce)


func set_state(s: int, announce := true) -> void:
	s = clampi(s, 0, NAMES.size() - 1)
	if s == state:
		return
	state = s
	if announce:
		changed.emit(s)


## Jumps the eased values to the current state's targets (tests, screenshots).
func snap() -> void:
	overcast = OVERCAST[state]
	wetness = WETNESS[state]
	rain = RAIN_AMOUNT[state]
	fog = FOGGY[state]
	_apply()
	if daynight != null:
		daynight._apply()


func set_density(f: float) -> void:
	density = f
	_set_amount()


func _set_amount() -> void:
	var n := maxi(int(RAIN_PARTICLES * density), 16)
	if n != _last_amount:
		_last_amount = n
		_fx.amount = n


func _pick_next() -> int:
	var total := 0
	for k in NAMES.size():
		if k != state:
			total += int(WEIGHTS[k])
	var r := _rng.randi() % total
	for k in NAMES.size():
		if k == state:
			continue
		r -= int(WEIGHTS[k])
		if r < 0:
			return k
	return CLEAR


func _process(delta: float) -> void:
	if env == null:
		return
	if auto and DisplayServer.get_name() != "headless":
		_timer -= delta
		if _timer <= 0.0:
			_timer = _rng.randf_range(100.0, 220.0)
			set_state(_pick_next())
	overcast = move_toward(overcast, OVERCAST[state], delta / 14.0)
	rain = move_toward(rain, RAIN_AMOUNT[state], delta / 8.0)
	fog = move_toward(fog, FOGGY[state], delta / 14.0)
	# the ground gets wet quickly and dries slowly
	var wet_target: float = WETNESS[state]
	wetness = move_toward(wetness, wet_target, delta / (10.0 if wet_target > wetness else 120.0))
	_apply()
	if camera != null:
		_fx.global_position = camera.global_position + Vector3(0.0, 12.0, 0.0)


func _apply() -> void:
	fog_density = lerpf(FOG_DENSITY[CLEAR], FOG_DENSITY[CLOUDY], clampf(overcast / 0.6, 0.0, 1.0))
	fog_density = lerpf(fog_density, FOG_DENSITY[RAIN], rain)
	fog_density = lerpf(fog_density, FOG_DENSITY[FOG], fog)
	env.fog_density = fog_density
	if daynight != null:
		daynight.overcast = maxf(overcast, fog * OVERCAST[FOG])
		daynight.dark_weather = rain > 0.3 or fog > 0.3
	WorldMaterials.set_wet(wetness)
	Car.grip_scale = 1.0 - 0.28 * wetness - 0.08 * fog
	NpcCar.weather_speed = 1.0 - 0.18 * rain - 0.3 * fog
	_fx.emitting = rain > 0.05
	if rain > 0.02:
		if not _snd.playing:
			_snd.play()
		_snd.volume_db = lerpf(-46.0, -15.0, clampf(rain, 0.0, 1.0))
	elif _snd.playing:
		_snd.stop()
