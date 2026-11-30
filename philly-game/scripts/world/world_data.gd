class_name WorldData
extends RefCounted
## Reads the files written by tools/convert.py (JSON text, extension .osmc).

const ROOT := "res://data/world/"


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


static func load_meta() -> Dictionary:
	var m: Variant = read_json(ROOT + "meta.osmc")
	return m if m is Dictionary else {}


static func load_chunk(cx: int, cz: int) -> Dictionary:
	var pack := MapPacks.chunk_path(cx, cz)             # a map pack (stage 23) replaces the base chunk
	var c: Variant = read_json(pack if not pack.is_empty() else ROOT + "chunks/c_%d_%d.osmc" % [cx, cz])
	return c if c is Dictionary else {}


static func load_streets() -> Array:
	var s: Variant = read_json(ROOT + "streets.osmc")
	return s if s is Array else []


static func load_places() -> Array:
	var s: Variant = read_json(ROOT + "places.osmc")
	return s if s is Array else []


static func load_services() -> Array:
	var s: Variant = read_json(ROOT + "services.osmc")
	return s if s is Array else []
