class_name MapPacks
extends RefCounted
## Separate resource packs of the map (stage 23): the detailed data of one test area (and, later, of any other
## area) lives in its own .pck file, not in the base game. A pack holds
##     res://data/twin/<area>/manifest.osmc          what the pack is: area, sources, licences, provenance counts
##     res://data/twin/<area>/chunks/c_<cx>_<cz>.osmc   the chunks of the area, instead of those of the base map
## and is built by tools/make_pack.gd from source/twin_packs/<area>/ (tools/twin.py build writes that folder).
##
## Where packs come from: *.pck files in user://packs/ (on Android: .../Android/data/<package>/files/packs/, so
## a bigger pack can be put there by hand or by a later download feature), and the packs shipped inside the APK
## (res://packs/*.pck), which are copied to user://packs/ first because a pack has to be a real file.
## WorldData.load_chunk() prefers a chunk from a pack to the one of the base map.

const BUNDLED_DIR := "res://packs/"
const TWIN_ROOT := "res://data/twin/"

static var user_dir := "user://packs/"
static var bundled_dir := BUNDLED_DIR
static var areas := {}                 # area key -> manifest Dictionary
static var _chunks := {}               # Vector2i -> res:// path of the chunk file in a pack
static var _mounted := {}              # pack file path -> true


## Mounts every pack; returns the number of areas that are available afterwards.
static func mount_all() -> int:
	DirAccess.make_dir_recursive_absolute(user_dir)
	for f in _files(bundled_dir, ".pck"):                    # the packs of the APK
		var dst := user_dir.path_join(f)
		var src := bundled_dir.path_join(f)
		if not FileAccess.file_exists(dst) or _size(dst) != _size(src):
			var bytes := FileAccess.get_file_as_bytes(src)
			if not bytes.is_empty():
				var out := FileAccess.open(dst, FileAccess.WRITE)
				if out != null:
					out.store_buffer(bytes)
	for f in _files(user_dir, ".pck"):
		mount(user_dir.path_join(f))
	return areas.size()


static func mount(path: String) -> bool:
	if _mounted.has(path):
		return true
	if not ProjectSettings.load_resource_pack(path):
		push_warning("map pack %s could not be loaded" % path)
		return false
	_mounted[path] = true
	_scan()
	return true


## Finds what the mounted packs hold (every res://data/twin/<area>/manifest.osmc).
static func _scan() -> void:
	areas.clear()
	_chunks.clear()
	var root := DirAccess.open(TWIN_ROOT)
	if root == null:
		return
	for area in root.get_directories():
		var man: Variant = WorldData.read_json(TWIN_ROOT + area + "/manifest.osmc")
		if not man is Dictionary:
			continue
		areas[area] = man
		for f in _files(TWIN_ROOT + area + "/chunks/", ".osmc"):
			var parts := f.get_basename().split("_")
			if parts.size() == 3:
				_chunks[Vector2i(int(parts[1]), int(parts[2]))] = TWIN_ROOT + area + "/chunks/" + f


## res:// path of the chunk if a pack supplies it, else "".
static func chunk_path(cx: int, cz: int) -> String:
	return String(_chunks.get(Vector2i(cx, cz), ""))


static func area_of(key: Vector2i) -> String:
	var p := String(_chunks.get(key, ""))
	return p.get_slice("/", 4) if not p.is_empty() else ""


static func _files(dir: String, ext: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(dir)                          # (works inside a mounted pack too; null when it is not there)
	if da == null:
		return out
	for f in da.get_files():
		var name := f.trim_suffix(".remap")
		if name.ends_with(ext):
			out.append(name)
	return out


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return 0 if f == null else f.get_length()
