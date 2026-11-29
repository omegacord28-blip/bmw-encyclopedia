class_name SaveData
extends RefCounted
## Tiny persistent profile in user://save.json: money, best race time, graphics quality.

static var path := "user://save.json"
static var _data := {}


static func _defaults() -> Dictionary:
	return {"money": 0, "best_race": 0.0, "quality": 2, "auto_quality": true}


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
	return _data.duplicate()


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
