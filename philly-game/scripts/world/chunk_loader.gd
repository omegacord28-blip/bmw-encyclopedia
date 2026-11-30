class_name ChunkLoader
extends Node3D
## Streams chunks in/out around `target`. Reading + parsing the JSON and building all vertex arrays
## runs on WorkerThreadPool threads (ChunkBuilder.prepare); the main thread only turns finished
## arrays into nodes (ChunkBuilder.assemble), at most MAX_ASSEMBLE_MS per frame, so walking or
## driving across the 12 x 20 km map does not stutter.

const MAX_JOBS := 3                # chunks being prepared at the same time
const MAX_ASSEMBLE_MS := 4.0       # main-thread budget per frame for creating chunk nodes

var target: Node3D
var chunk_size := 250.0
var load_radius := 3.0      # in chunks
var unload_radius := 4.5

var _available := {}        # Vector2i -> true (a chunk file exists)
var _bounds := Rect2i()     # chunks inside the map's bounding box are ground even without a file
var _loaded := {}           # Vector2i -> {"node": Node3D, "roads": Array, "water": Array}
var _jobs := {}             # Vector2i -> WorkerThreadPool task id
var _done := {}             # Vector2i -> prepared dictionary (filled by workers)
var _mutex := Mutex.new()
var _queue: Array[Vector2i] = []
var _timer := 0.0
var _taken := {}            # Vector2i -> {instance index: true}: parked cars that were driven away


func setup(meta: Dictionary, target_node: Node3D) -> void:
	target = target_node
	chunk_size = float(meta.get("chunk_size", 250.0))
	for c: Array in meta.get("chunks", []):
		_available[Vector2i(int(c[0]), int(c[1]))] = true
	var b: Array = meta.get("bounds", [])
	if b.size() == 4:
		_bounds = Rect2i(int(b[0]), int(b[1]), int(b[2]) - int(b[0]) + 1, int(b[3]) - int(b[1]) + 1)
	_timer = 0.0


func _exit_tree() -> void:
	for id: int in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(id)
	_jobs.clear()


func loaded_count() -> int:
	return _loaded.size()


func pending_count() -> int:
	return _queue.size() + _jobs.size()


## True when this chunk is part of the map (has data or lies inside its bounding box).
func in_world(key: Vector2i) -> bool:
	return _available.has(key) or _bounds.has_point(key)


func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / chunk_size), floori(p.z / chunk_size))


func _center_of(key: Vector2i) -> Vector3:
	return Vector3((key.x + 0.5) * chunk_size, 0.0, (key.y + 0.5) * chunk_size)


func _process(delta: float) -> void:
	if target == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.25
		_refresh()
	# start new jobs
	while _jobs.size() < MAX_JOBS and not _queue.is_empty():
		var key: Vector2i = _queue.pop_front()
		if not _loaded.has(key) and not _jobs.has(key) and in_world(key):
			_jobs[key] = WorkerThreadPool.add_task(_prepare_job.bind(key))
	# turn finished jobs into nodes within the frame budget
	var t0 := Time.get_ticks_usec()
	for key: Vector2i in _jobs.keys():
		if not WorkerThreadPool.is_task_completed(_jobs[key]):
			continue
		WorkerThreadPool.wait_for_task_completion(_jobs[key])
		_jobs.erase(key)
		_mutex.lock()
		var prep: Variant = _done.get(key)
		_done.erase(key)
		_mutex.unlock()
		if prep != null and not _loaded.has(key) and _wanted(key):
			_install(key, prep)
		if (Time.get_ticks_usec() - t0) / 1000.0 > MAX_ASSEMBLE_MS:
			break


## Runs on a worker thread: no scene tree, no rendering or physics server access.
func _prepare_job(key: Vector2i) -> void:
	var data := _chunk_data(key)
	var prep := ChunkBuilder.prepare(data, _center_of(key), chunk_size)
	_mutex.lock()
	_done[key] = prep
	_mutex.unlock()


## The chunk's JSON; an unmapped chunk inside the bounding box is plain ground.
func _chunk_data(key: Vector2i) -> Dictionary:
	var data := WorldData.load_chunk(key.x, key.y) if _available.has(key) else {}
	if data.is_empty():
		data = {"cx": key.x, "cz": key.y}
	return data


func _wanted(key: Vector2i) -> bool:
	return target == null or Vector2(key - chunk_of(target.global_position)).length() <= unload_radius


func _install(key: Vector2i, prep: Dictionary) -> void:
	var node := ChunkBuilder.assemble(prep, _center_of(key))
	add_child(node)
	var water: Array = []
	for poly: PackedVector2Array in prep["water"]:
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		water.append({"poly": poly, "rect": r})
	_loaded[key] = {"node": node, "roads": prep["roads"], "water": water,
		"pbuf": prep["parked"][1], "pcount": int(prep["parked"][0])}
	for i: int in _taken.get(key, {}):
		_hide_parked(_loaded[key], i)


## The nearest parked car within `radius` of `p` (xz), or {}:
## {key, index, pos (world, on the ground), yaw, color}. Cars already taken are skipped.
func parked_near(p: Vector3, radius: float) -> Dictionary:
	var pc := chunk_of(p)
	var best := {}
	var best_d := radius
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := pc + Vector2i(dx, dz)
			var entry: Variant = _loaded.get(key)
			if entry == null or int(entry["pcount"]) == 0:
				continue
			var buf: PackedFloat32Array = entry["pbuf"]
			var taken: Dictionary = _taken.get(key, {})
			var c := _center_of(key)
			for i in int(entry["pcount"]):
				if taken.has(i):
					continue
				var o := i * 16
				var wx := c.x + buf[o + 3]
				var wz := c.z + buf[o + 11]
				var d := Vector2(wx - p.x, wz - p.z).length()
				if d < best_d and absf(buf[o + 7] - p.y) < 4.0:
					best_d = d
					best = {"key": key, "index": i, "pos": Vector3(wx, buf[o + 7], wz),
						"yaw": atan2(buf[o + 2], buf[o + 10]),
						"color": Color(buf[o + 12], buf[o + 13], buf[o + 14])}
	return best


## A parked car is driven away: it disappears (and stays gone while the chunk is unloaded and reloaded).
func take_parked(key: Vector2i, index: int) -> void:
	var t: Dictionary = _taken.get(key, {})
	t[index] = true
	_taken[key] = t
	var entry: Variant = _loaded.get(key)
	if entry != null:
		_hide_parked(entry, index)


func taken_count() -> int:
	var n := 0
	for t: Dictionary in _taken.values():
		n += t.size()
	return n


func _hide_parked(entry: Dictionary, i: int) -> void:
	var node: Node3D = entry["node"]
	var mmi := node.get_node_or_null("ParkedCars") as MultiMeshInstance3D
	var buf: PackedFloat32Array = entry["pbuf"]
	if mmi != null and i * 16 + 11 < buf.size():
		var o := i * 16
		mmi.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO),
			Vector3(buf[o + 3], buf[o + 7], buf[o + 11])))
	var body := node.get_node_or_null("ParkedBoxes")
	if body != null and i < body.get_child_count():
		(body.get_child(i) as CollisionShape3D).set_deferred("disabled", true)


## True when the ground under `pos` has collision (its chunk is built).
func has_ground(pos: Vector3) -> bool:
	return _loaded.has(chunk_of(pos))


## Builds the chunk under `pos` right now (so physics bodies never fall through).
func ensure_loaded_at(pos: Vector3) -> void:
	var key := chunk_of(pos)
	if not in_world(key) or _loaded.has(key):
		return
	if _jobs.has(key):
		WorkerThreadPool.wait_for_task_completion(_jobs[key])
		_jobs.erase(key)
		_mutex.lock()
		var prep: Variant = _done.get(key)
		_done.erase(key)
		_mutex.unlock()
		if prep != null:
			_install(key, prep)
		return
	_install(key, ChunkBuilder.prepare(_chunk_data(key), _center_of(key), chunk_size))


## Loads everything around the target immediately (used once at start so the first frame has a city).
func load_around_now(chunks: int) -> void:
	var pc := chunk_of(target.global_position)
	for dx in range(-chunks, chunks + 1):
		for dz in range(-chunks, chunks + 1):
			ensure_loaded_at(Vector3((pc.x + dx + 0.5) * chunk_size, 0.0, (pc.y + dz + 0.5) * chunk_size))


func _refresh() -> void:
	ensure_loaded_at(target.global_position)
	var pc := chunk_of(target.global_position)
	var r := int(ceil(load_radius))
	var want: Array[Vector2i] = []
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			if Vector2(dx, dz).length() > load_radius:
				continue
			var key := pc + Vector2i(dx, dz)
			if in_world(key) and not _loaded.has(key) and not _jobs.has(key):
				want.append(key)
	want.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - pc).length_squared() < Vector2(b - pc).length_squared())
	_queue = want

	for key: Vector2i in _loaded.keys():
		if Vector2(key - pc).length() > unload_radius:
			(_loaded[key]["node"] as Node3D).queue_free()
			_loaded.erase(key)


## Re-applies quality settings that live on already built chunks.
func apply_quality(shadows: bool, tree_range: float) -> void:
	for entry: Dictionary in _loaded.values():
		for child in (entry["node"] as Node3D).get_children():
			if child is MeshInstance3D and (child.name == "BuildingsHi" or child.name == "TerrainHi"):
				(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif child is OccluderInstance3D:
				(child as OccluderInstance3D).visible = ChunkBuilder.occluders
			elif child is MultiMeshInstance3D:
				var mmi := child as MultiMeshInstance3D
				mmi.visibility_range_end = tree_range
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## True when `p` (world xz) is inside a mapped lake / river polygon of a loaded chunk.
func water_at(p: Vector2) -> bool:
	var entry: Variant = _loaded.get(Vector2i(floori(p.x / chunk_size), floori(p.y / chunk_size)))
	if entry == null:
		return false
	for w: Dictionary in entry["water"]:
		if (w["rect"] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, w["poly"]):
			return true
	return false


## Name of the nearest named drivable road within ~20 m of `pos` ("" if none).
func street_at(pos: Vector3) -> String:
	var pc := chunk_of(pos)
	var p := Vector2(pos.x, pos.z)
	var best := 20.0
	var best_name := ""
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var entry: Variant = _loaded.get(pc + Vector2i(dx, dz))
			if entry == null:
				continue
			for r: Dictionary in entry["roads"]:
				var nm: String = r.get("n", "")
				if nm == "":
					continue
				var pts: Array = r["p"]
				for i in pts.size() - 1:
					var a := Vector2(pts[i][0], pts[i][1])
					var b := Vector2(pts[i + 1][0], pts[i + 1][1])
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					if d < best:
						best = d
						best_name = nm
	return best_name
