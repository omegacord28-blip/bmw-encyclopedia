class_name ChunkLoader
extends Node3D
## Streams chunks in/out around `target`. One chunk is built per frame to keep
## frame times flat. TODO (perf): move JSON parsing + array building to a
## WorkerThreadPool task and only create the MeshInstance3D on the main thread.

var target: Node3D
var chunk_size := 250.0
var load_radius := 3.0      # in chunks
var unload_radius := 4.5

var _available := {}        # Vector2i -> true
var _loaded := {}           # Vector2i -> {"node": Node3D, "roads": Array}
var _queue: Array[Vector2i] = []
var _timer := 0.0


func setup(meta: Dictionary, target_node: Node3D) -> void:
	target = target_node
	chunk_size = float(meta.get("chunk_size", 250.0))
	for c: Array in meta.get("chunks", []):
		_available[Vector2i(int(c[0]), int(c[1]))] = true
	_timer = 0.0


func loaded_count() -> int:
	return _loaded.size()


func pending_count() -> int:
	return _queue.size()


func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / chunk_size), floori(p.z / chunk_size))


func _process(delta: float) -> void:
	if target == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.25
		_refresh()
	while not _queue.is_empty():
		var key: Vector2i = _queue.pop_front()
		if not _loaded.has(key) and _available.has(key):
			_load(key)
			break


## Builds the chunk under `pos` right now (so physics bodies never fall through).
## True when the ground under `pos` has collision (its chunk is built).
func has_ground(pos: Vector3) -> bool:
	return _loaded.has(chunk_of(pos))


func ensure_loaded_at(pos: Vector3) -> void:
	var key := chunk_of(pos)
	if _available.has(key) and not _loaded.has(key):
		_load(key)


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
			if _available.has(key) and not _loaded.has(key):
				want.append(key)
	want.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - pc).length_squared() < Vector2(b - pc).length_squared())
	_queue = want

	for key: Vector2i in _loaded.keys():
		if Vector2(key - pc).length() > unload_radius:
			(_loaded[key]["node"] as Node3D).queue_free()
			_loaded.erase(key)


func _load(key: Vector2i) -> void:
	var data := WorldData.load_chunk(key.x, key.y)
	if data.is_empty():
		return
	var center := Vector3((key.x + 0.5) * chunk_size, 0.0, (key.y + 0.5) * chunk_size)
	var node := ChunkBuilder.build(data, center, chunk_size)
	add_child(node)
	_loaded[key] = {"node": node, "roads": data.get("r", [])}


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
