class_name Minimap
extends Control
## Heading-up minimap drawn from streets.osmc: real street names, road classes
## and an arrow for the player. Geometry is prepared in update_view() (testable
## without rendering); _draw() only paints it.

signal clicked(world_pos: Vector2)

const SIZE := 230.0
const FONT_SIZE := 13

var labels: Array[Dictionary] = []     # {text, pos}  - what is currently shown
var _streets: Array[Dictionary] = []   # {name, hw, pts, bbox}
var _lines: Array[Dictionary] = []     # {a, b, w, c}
var _route_lines: Array[Dictionary] = []  # {a, b}
var _arrow := 0.0
var _center := Vector2.ZERO
var _cam_yaw := 0.0
var _scale := 1.0
var _blips: Array[Dictionary] = []   # {p: Vector2 (screen), c: Color, edge: bool}


func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = custom_minimum_size
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)


func setup(streets: Array) -> void:
	for s: Dictionary in streets:
		var pts := PackedVector2Array()
		for p: Array in s["p"]:
			pts.append(Vector2(p[0], p[1]))
		if pts.size() < 2:
			continue
		var r := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			r = r.expand(p)
		_streets.append({"name": String(s["n"]), "hw": String(s["hw"]), "pts": pts, "bbox": r})


## center: world xz of the player. cam_yaw rotates the map so the view
## direction points up. actor_heading is the player's/ car's own heading.
func update_view(center: Vector2, cam_yaw: float, actor_heading: float, radius: float,
		blips: Array = [], route: PackedVector2Array = PackedVector2Array()) -> void:
	var scale := SIZE * 0.5 / radius
	var mid := Vector2(SIZE, SIZE) * 0.5
	var view := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_center = center
	_cam_yaw = cam_yaw
	_scale = scale
	_lines.clear()
	_route_lines.clear()
	for i in route.size() - 1:
		_route_lines.append({"a": mid + (route[i] - center).rotated(cam_yaw) * scale,
			"b": mid + (route[i + 1] - center).rotated(cam_yaw) * scale})
	var cands := {}       # street name -> [{d, pos}] label anchor candidates (world xz)
	for st: Dictionary in _streets:
		if not (st["bbox"] as Rect2).intersects(view):
			continue
		var pts: PackedVector2Array = st["pts"]
		var style := _style(st["hw"])
		var nm: String = st["name"]
		for i in pts.size() - 1:
			var a := mid + (pts[i] - center).rotated(cam_yaw) * scale
			var b := mid + (pts[i + 1] - center).rotated(cam_yaw) * scale
			if (a.x < -10 and b.x < -10) or (a.y < -10 and b.y < -10) \
					or (a.x > SIZE + 10 and b.x > SIZE + 10) or (a.y > SIZE + 10 and b.y > SIZE + 10):
				continue
			_lines.append({"a": a, "b": b, "w": style[0], "c": style[1]})
			if nm == "":
				continue
			var cp := Geometry2D.get_closest_point_to_segment(center, pts[i], pts[i + 1])
			var d := cp.distance_to(center)
			if d < radius * 0.85:
				if not cands.has(nm):
					cands[nm] = []
				cands[nm].append({"d": d, "pos": cp})
				cands[nm].append({"d": d + 1.0, "pos": (pts[i] + pts[i + 1]) * 0.5})

	# label the closest streets; each tries its anchors until one does not collide
	labels.clear()
	var names := cands.keys()
	names.sort_custom(func(x: String, y: String) -> bool: return _min_d(cands[x]) < _min_d(cands[y]))
	var taken: Array[Rect2] = []
	for nm: String in names:
		if labels.size() >= 7:
			break
		var list: Array = cands[nm]
		list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["d"] < y["d"])
		var w := nm.length() * 7.0
		for c: Dictionary in list.slice(0, 6):
			var sp: Vector2 = mid + (c["pos"] - center).rotated(cam_yaw) * scale
			sp.x = clampf(sp.x - w * 0.5, 3.0, SIZE - w - 3.0)
			sp.y = clampf(sp.y, 14.0, SIZE - 4.0)
			var rect := Rect2(sp + Vector2(0, -12), Vector2(w, 14))
			var clash := false
			for t in taken:
				if t.intersects(rect):
					clash = true
					break
			if not clash:
				taken.append(rect)
				labels.append({"text": nm, "pos": sp})
				break
	_blips.clear()
	for b: Dictionary in blips:
		var sp: Vector2 = (b["pos"] - center).rotated(cam_yaw) * scale
		var edge := sp.length() > SIZE * 0.46
		if edge:
			sp = sp.normalized() * SIZE * 0.46
		_blips.append({"p": mid + sp, "c": b["color"], "edge": edge})
	_arrow = cam_yaw - actor_heading

	queue_redraw()


func _min_d(list: Array) -> float:
	var m := INF
	for c: Dictionary in list:
		m = minf(m, c["d"])
	return m


func _style(hw: String) -> Array:
	match hw:
		"motorway", "trunk", "primary":
			return [5.0, Color(1.0, 0.85, 0.4)]
		"secondary":
			return [4.0, Color(1.0, 0.95, 0.7)]
		"tertiary":
			return [3.0, Color(0.95, 0.95, 0.95)]
	return [2.0, Color(0.7, 0.72, 0.78)]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.1, 0.14, 0.78))
	for l in _lines:
		draw_line(l["a"], l["b"], l["c"], l["w"])
	for r in _route_lines:
		draw_line(r["a"], r["b"], Color(0.25, 0.85, 1.0), 4.0)
	var font := ThemeDB.fallback_font
	for l in labels:
		draw_string_outline(font, l["pos"], l["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color.BLACK)
		draw_string(font, l["pos"], l["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE)
	for b in _blips:
		draw_circle(b["p"], 5.0 if b["edge"] else 8.0, Color.WHITE)
		draw_circle(b["p"], 3.5 if b["edge"] else 6.0, b["c"])
	var c := size * 0.5
	var fwd := Vector2(sin(_arrow), -cos(_arrow))
	var side := Vector2(-fwd.y, fwd.x)
	draw_colored_polygon(PackedVector2Array([c + fwd * 11.0, c - fwd * 7.0 + side * 7.0, c - fwd * 3.0,
		c - fwd * 7.0 - side * 7.0]), Color(0.2, 0.7, 1.0))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.5), false, 2.0)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		var mid := Vector2(SIZE, SIZE) * 0.5
		var screen_pos: Vector2 = (event as InputEventScreenTouch).position - global_position
		var relative: Vector2 = screen_pos - mid
		var world_offset: Vector2 = relative.rotated(-_cam_yaw) / _scale
		var world_pos: Vector2 = _center + world_offset
		clicked.emit(world_pos)
		get_tree().root.set_input_as_handled()
