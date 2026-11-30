extends SceneTree
## Builds a map pack:   godot --headless --path . -s tools/make_pack.gd -- ta1
## Reads source/twin_packs/<area>/ (written by tools/twin.py build: manifest.osmc and chunks/*.osmc) and writes
## packs/twin_<area>.pck holding res://data/twin/<area>/... (see scripts/world/map_packs.gd).
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <area>")
		quit(1)
		return
	var area: String = args[0]
	var src_root := ProjectSettings.globalize_path("res://source/twin_packs/%s/" % area)
	var out_dir := ProjectSettings.globalize_path("res://packs/")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var out := out_dir.path_join("twin_%s.pck" % area)
	var packer := PCKPacker.new()
	if packer.pck_start(out) != OK:
		push_error("cannot write " + out)
		quit(1)
		return
	var n := 0
	var bytes := 0
	var stack := [""]
	while not stack.is_empty():
		var rel: String = stack.pop_back()
		for f in DirAccess.get_files_at(src_root + rel):
			var from := src_root + rel + f
			packer.add_file("res://data/twin/%s/%s%s" % [area, rel, f], from)
			n += 1
			bytes += FileAccess.get_file_as_bytes(from).size()
		for d in DirAccess.get_directories_at(src_root + rel):
			stack.append(rel + d + "/")
	var err := packer.flush()
	print("pack %s: %d files, %.2f MB -> %s (flush %s)" % [area, n, bytes / 1048576.0, out, "ok" if err == OK else str(err)])
	quit(0 if err == OK and n > 0 else 1)
