class_name SaveData
extends RefCounted
## Tiny persistent profile (money, best race time) in user://save.json.

static var path := "user://save.json"


static func load_data() -> Dictionary:
	var d := {"money": 0, "best_race": 0.0}
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		if parsed is Dictionary:
			d["money"] = int(parsed.get("money", 0))
			d["best_race"] = float(parsed.get("best_race", 0.0))
	return d


static func write(money: int, best_race: float) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"money": money, "best_race": best_race}))
