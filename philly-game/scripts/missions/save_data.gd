class_name SaveData
extends RefCounted
## Tiny persistent profile in user://save.json: money, best race time, graphics quality.

static var path := "user://save.json"
static var _data := {}
## The game position is saved only where this is true (not in headless test runs, unless a test asks for it).
static var game_enabled := DisplayServer.get_name() != "headless"


## Settings screen values and their limits (key -> [default, min, max]; bools and ints have no limits).
const SETTINGS := {
	"steer_mode": [0, 0, 3],          # 0 joystick, 1 arrows, 2 wheel, 3 tilt
	"left_hand": false,               # mirror the layout
	"sensitivity": [1.0, 0.5, 1.6],   # steering gain
	"button_scale": [1.0, 0.8, 1.4],
	"button_opacity": [0.9, 0.4, 1.0],
	"tilt_invert": false,
	"tilt_neutral": 0.0,              # accelerometer x at the neutral pose, m/s2
	"volume": [0.8, 0.0, 1.0],
	"weather_mode": [-1, -1, 3],      # -1 automatic, else a Weather state
	"radio": [-1, -1, 2],             # car radio: -1 off, else the station
	"radio_volume": [0.7, 0.0, 1.0],
}


static func _defaults() -> Dictionary:
	var d := {"money": 0, "best_race": 0.0, "quality": 2, "auto_quality": true}
	for k: String in SETTINGS:
		var spec: Variant = SETTINGS[k]
		d[k] = (spec as Array)[0] if spec is Array else spec
	return d


static func load_data() -> Dictionary:
	_data = _defaults()
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		if parsed is Dictionary:
			_data["money"] = int(parsed.get("money", 0))
			_data["best_race"] = float(parsed.get("best_race", 0.0))
			_data["quality"] = clampi(int(parsed.get("quality", 2)), 0, 2)
			_data["auto_quality"] = bool(parsed.get("auto_quality", true))
			for k: String in SETTINGS:
				if parsed.has(k):
					_data[k] = _clean(k, parsed[k])
			if parsed.get("game") is Dictionary:
				_data["game"] = parsed["game"]
	return _data.duplicate()


## A setting value forced into its type and range.
static func _clean(key: String, v: Variant) -> Variant:
	var spec: Variant = SETTINGS[key]
	if not (v is int or v is float or v is bool or v is String):      # null, arrays ... from a damaged file
		return (spec as Array)[0] if spec is Array else spec
	if spec is Array:
		var a: Array = spec
		if a[0] is int:
			return clampi(int(v), int(a[1]), int(a[2]))
		return clampf(float(v), float(a[1]), float(a[2]))
	if spec is bool:
		return bool(v)
	return float(v)


static func get_setting(key: String) -> Variant:
	if _data.is_empty():
		load_data()
	return _data[key]


static func set_setting(key: String, value: Variant) -> void:
	if _data.is_empty():
		load_data()
	_data[key] = _clean(key, value)
	_save()


## The saved game position: {x, y, z, yaw, in_car, hours, car: {x, y, z, yaw, t, c, h, u}} or {} when there is none
## (or it is damaged: every number must be finite and the car record complete).
static func load_game() -> Dictionary:
	if _data.is_empty():
		load_data()
	var g: Variant = _data.get("game")
	if not (g is Dictionary) or not _valid_game(g):
		return {}
	return (g as Dictionary).duplicate(true)


static func _valid_game(g: Dictionary) -> bool:
	for k in ["x", "y", "z", "yaw", "hours"]:
		if not _finite(g.get(k)):
			return false
	var c: Variant = g.get("car")
	if not (c is Dictionary):
		return false
	for k in ["x", "y", "z", "yaw", "t", "h"]:
		if not _finite((c as Dictionary).get(k)):
			return false
	return (c as Dictionary).get("c") is String and (c as Dictionary).get("u") is Array


static func _finite(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


static func save_game(g: Dictionary) -> void:
	if _data.is_empty():
		load_data()
	_data["game"] = g
	_save()


static func clear_game() -> void:
	if _data.is_empty():
		load_data()
	_data.erase("game")
	_save()


## New game: money, best race and the saved game go; settings (controls, graphics, volume ...) stay.
static func reset_progress() -> void:
	if _data.is_empty():
		load_data()
	_data["money"] = 0
	_data["best_race"] = 0.0
	_data.erase("game")
	_save()


static func write(money: int, best_race: float) -> void:
	if _data.is_empty():
		load_data()
	_data["money"] = money
	_data["best_race"] = best_race
	_save()


static func set_quality(level: int, auto: bool) -> void:
	if _data.is_empty():
		load_data()
	_data["quality"] = level
	_data["auto_quality"] = auto
	_save()


static func _save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_data))
