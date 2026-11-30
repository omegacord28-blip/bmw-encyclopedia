class_name DayNight
extends Node
## Day/night cycle: moves the sun, recolours sky / fog / ambient light and
## switches the player car's headlights on at night.

var hours := 10.0
var day_length := 600.0    # real seconds for 24 in-game hours

var env: Environment
var sun: DirectionalLight3D
var sky: ProceduralSkyMaterial
var car: Car
var overcast := 0.0          # 0 clear .. 1 heavy cloud (set by Weather): greys the sky, dims the sun
var dark_weather := false    # rain / fog: headlights on

var _timer := 0.0


func setup(e: Environment, s: DirectionalLight3D, sk: ProceduralSkyMaterial) -> void:
	env = e
	sun = s
	sky = sk
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_apply()


func advance(h: float) -> void:
	hours = fposmod(hours + h, 24.0)
	_apply()


func set_hour(h: float) -> void:
	hours = fposmod(h, 24.0)
	_apply()


func clock_text() -> String:
	return "%02d:%02d" % [int(hours), int((hours - floor(hours)) * 60.0)]


## 0 = full day, 1 = night.
func night_factor() -> float:
	return 1.0 - smoothstep(-0.12, 0.28, _sun_height())


func _sun_height() -> float:
	return sin(hours / 24.0 * TAU - PI / 2.0)    # 6:00 -> 0, 12:00 -> 1, 18:00 -> 0


func _process(delta: float) -> void:
	hours = fposmod(hours + delta * 24.0 / day_length, 24.0)
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.1
		_apply()


func _apply() -> void:
	if env == null:
		return
	var h := _sun_height()
	var day := smoothstep(-0.12, 0.28, h)
	var warm := clampf(1.0 - absf(h) / 0.3, 0.0, 1.0)

	var grey := clampf(overcast, 0.0, 1.0)
	sun.rotation_degrees = Vector3(-h * 70.0, 90.0 - (hours - 6.0) * 15.0, 0.0)
	sun.light_energy = day * 1.1 * (1.0 - 0.72 * grey)
	sun.visible = day > 0.01
	sun.light_color = Color(1.0, 0.97, 0.9).lerp(Color(1.0, 0.6, 0.35), warm * (1.0 - grey)).lerp(Color(0.9, 0.93, 1.0), grey * 0.6)

	var top := Color(0.02, 0.03, 0.08).lerp(Color(0.25, 0.45, 0.8), day)
	var horizon := Color(0.05, 0.06, 0.12).lerp(Color(0.7, 0.78, 0.88), day)
	horizon = horizon.lerp(Color(0.95, 0.55, 0.3), warm * 0.55 * (1.0 - grey))
	if grey > 0.0:      # an overcast sky: flat grey, dark at night
		var lum := lerpf(0.16, 0.74, day)
		top = top.lerp(Color(lum * 0.82, lum * 0.86, lum * 0.92), grey * 0.85)
		horizon = horizon.lerp(Color(lum, lum * 1.02, lum * 1.07), grey * 0.9)
	sky.sky_top_color = top
	sky.sky_horizon_color = horizon
	sky.ground_horizon_color = horizon
	sky.ground_bottom_color = top.darkened(0.3)
	env.fog_light_color = horizon * 0.9
	env.ambient_light_color = Color(0.10, 0.12, 0.25).lerp(Color(0.72, 0.78, 0.9), day)
	env.ambient_light_energy = lerpf(0.8, 1.0, day) * (1.0 - 0.12 * grey)
	WorldMaterials.set_night(1.0 - day)
	if car != null:
		car.set_headlights(night_factor() > 0.5 or dark_weather)
