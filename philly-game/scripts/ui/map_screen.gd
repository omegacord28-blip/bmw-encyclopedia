class_name MapScreen
extends Control
## Full-screen map of the whole area (the game is paused while it is open): pan with one finger,
## zoom with two (or the +/- buttons), tap the map to put a waypoint (tapping near a named place
## snaps to it), filter places by category. North is up.

signal waypoint_set(world_pos: Vector2, label: String)
signal route_cancelled
signal closed

const GROUPS := [
	["Усе", []],
	["Їжа", ["restaurant", "fast_food", "cafe"]],
	["Магазини", ["shop"]],
	["Авто", ["fuel", "car_repair"]],
	["Медицина", ["pharmacy", "clinic", "hospital"]],
	["Інше", ["bank", "school", "place_of_worship", "police", "fire_station"]],
]
const KIND_COLOR := {
	"restaurant": Color(1.0, 0.6, 0.15), "fast_food": Color(1.0, 0.6, 0.15), "cafe": Color(1.0, 0.6, 0.15),
	"shop": Color(0.35, 0.65, 1.0), "fuel": Color(1.0, 0.3, 0.3), "car_repair": Color(0.3, 0.85, 1.0),
	"pharmacy": Color(0.4, 1.0, 0.5), "clinic": Color(0.4, 1.0, 0.5), "hospital": Color(1.0, 0.35, 0.45),
	"bank": Color(0.7, 0.9, 0.3), "school": Color(0.75, 0.5, 1.0), "place_of_worship": Color(0.8, 0.8, 0.8),
	"police": Color(0.3, 0.4, 1.0), "fire_station": Color(1.0, 0.4, 0.2),
}
const KIND_NAME := {
	"restaurant": "Ресторан", "fast_food": "Фастфуд", "cafe": "Кафе", "shop": "Магазин", "fuel": "АЗС",
	"car_repair": "СТО", "pharmacy": "Аптека", "clinic": "Клініка", "hospital": "Лікарня", "bank": "Банк",
	"school": "Школа", "place_of_worship": "Церква", "police": "Поліція", "fire_station": "Пожежна",
}
const MIN_SCALE := 0.03      # px per metre
const MAX_SCALE := 3.0

var center := Vector2.ZERO
var scale_ := 0.2
var player := Vector2.ZERO
var heading := 0.0
var blips: Array[Dictionary] = []
var route := PackedVector2Array()
var dest := Vector2.ZERO
var dest_label := ""
var has_dest := false
var route_text := ""

var _streets: Array[Dictionary] = []
var _places: Array[Dictionary] = []
var _group := 0
var _touches := {}
var _press_pos := Vector2.ZERO
var _press_time := 0
var _moved := 0.0
var _pinch_dist := 0.0
var _pinch_scale := 1.0
var _close := Button.new()
var _cancel := Button.new()
var _center_btn := Button.new()
var _zoom_in := Button.new()
var _zoom_out := Button.new()
var _chips: Array[Button] = []


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	clip_contents = true


func setup(streets: Array, places: Array) -> void:
	for s: Dictionary in streets:
		var pts := PackedVector2Array()
		for p: Array in s["p"]:
			pts.append(Vector2(p[0], p[1]))
		if pts.size() < 2:
			continue
		var r := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			r = r.expand(p)
		_streets.append({"pts": pts, "bbox": r, "hw": String(s["hw"]), "name": String(s["n"])})
	for p: Dictionary in places:
		_places.append({"pos": Vector2(p["x"], p["z"]), "name": String(p["n"]), "kind": String(p["k"])})
	var buttons := [[_close, "✕ Закрити"], [_cancel, "Скасувати маршрут"], [_center_btn, "◎ Я"], [_zoom_in, "+"], [_zoom_out, "−"]]
	for b: Array in buttons:
		var btn: Button = b[0]
		btn.text = b[1]
		btn.custom_minimum_size = Vector2(70, 70)
		btn.add_theme_font_size_override("font_size", 26)
		btn.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(btn)
	_close.pressed.connect(close)
	_cancel.pressed.connect(func() -> void:
		has_dest = false
		route = PackedVector2Array()
		route_text = ""
		route_cancelled.emit()
		queue_redraw())
	_center_btn.pressed.connect(func() -> void:
		center = player
		queue_redraw())
	_zoom_in.pressed.connect(func() -> void: _zoom(1.5, size * 0.5))
	_zoom_out.pressed.connect(func() -> void: _zoom(1.0 / 1.5, size * 0.5))
	for i in GROUPS.size():
		var chip := Button.new()
		chip.text = String(GROUPS[i][0])
		chip.toggle_mode = true
		chip.add_theme_font_size_override("font_size", 22)
		chip.custom_minimum_size = Vector2(120, 58)
		chip.process_mode = Node.PROCESS_MODE_ALWAYS
		chip.pressed.connect(_pick_group.bind(i))
		add_child(chip)
		_chips.append(chip)
	_chips[0].button_pressed = true
	resized.connect(_layout)


func _layout() -> void:
	_close.position = Vector2(size.x - 190, 12)
	_close.size = Vector2(178, 64)
	_cancel.position = Vector2(size.x - 400, 12)
	_cancel.size = Vector2(200, 64)
	_center_btn.position = Vector2(size.x - 90, size.y - 190)
	_center_btn.size = Vector2(78, 64)
	_zoom_in.position = Vector2(size.x - 90, size.y - 300)
	_zoom_in.size = Vector2(78, 64)
	_zoom_out.position = Vector2(size.x - 90, size.y - 100)
	_zoom_out.size = Vector2(78, 64)
	for i in _chips.size():
		_chips[i].position = Vector2(14 + i * 126, size.y - 72)
		_chips[i].size = Vector2(120, 58)


func _pick_group(i: int) -> void:
	_group = i
	for k in _chips.size():
		_chips[k].button_pressed = k == i
	queue_redraw()


func open(at: Vector2, head: float, bl: Array, rt: PackedVector2Array, d: Vector2, d_label: String, d_on: bool, text: String) -> void:
	player = at
	center = at
	heading = head
	blips.clear()
	for b: Dictionary in bl:
		blips.append(b)
	route = rt
	dest = d
	dest_label = d_label
	has_dest = d_on
	route_text = text
	_cancel.visible = d_on
	visible = true
	_layout()
	queue_redraw()


func close() -> void:
	visible = false
	closed.emit()


func _world_to_screen(p: Vector2) -> Vector2:
	return size * 0.5 + (p - center) * scale_


func _screen_to_world(p: Vector2) -> Vector2:
	return center + (p - size * 0.5) / scale_


func _zoom(f: float, about: Vector2) -> void:
	var before := _screen_to_world(about)
	scale_ = clampf(scale_ * f, MIN_SCALE, MAX_SCALE)
	center += before - _screen_to_world(about)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = t.position
			if _touches.size() == 1:
				_press_pos = t.position
				_press_time = Time.get_ticks_msec()
				_moved = 0.0
			elif _touches.size() == 2:
				var ps: Array = _touches.values()
				_pinch_dist = (ps[0] as Vector2).distance_to(ps[1])
				_pinch_scale = scale_
		else:
			var was_single := _touches.size() == 1
			_touches.erase(t.index)
			if was_single and _moved < 14.0 and Time.get_ticks_msec() - _press_time < 500:
				_tap(t.position)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touches[d.index] = d.position
		if _touches.size() >= 2:
			var ps: Array = _touches.values()
			var dist: float = (ps[0] as Vector2).distance_to(ps[1])
			if _pinch_dist > 1.0:
				var mid: Vector2 = ((ps[0] as Vector2) + (ps[1] as Vector2)) * 0.5
				var target := clampf(_pinch_scale * dist / _pinch_dist, MIN_SCALE, MAX_SCALE)
				_zoom(target / scale_, mid)
			_moved = 999.0
		else:
			center -= d.relative / scale_
			_moved += d.relative.length()
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.25, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(0.8, mb.position)


func _tap(screen: Vector2) -> void:
	# snap to a named place within 28 px, otherwise use the tapped point
	var best := 28.0
	var label := ""
	var at := _screen_to_world(screen)
	for p: Dictionary in _places:
		if not _shown(p):
			continue
		var d := _world_to_screen(p["pos"]).distance_to(screen)
		if d < best:
			best = d
			at = p["pos"]
			label = "%s «%s»" % [KIND_NAME.get(p["kind"], ""), p["name"]]
	dest = at
	dest_label = label
	has_dest = true
	_cancel.visible = true
	waypoint_set.emit(at, label)
	queue_redraw()


func set_route(rt: PackedVector2Array, text: String) -> void:
	route = rt
	route_text = text
	queue_redraw()


func _shown(p: Dictionary) -> bool:
	var kinds: Array = GROUPS[_group][1]
	return kinds.is_empty() or String(p["kind"]) in kinds


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.13))
	var view := Rect2(_screen_to_world(Vector2.ZERO), size / scale_)
	var show_minor := scale_ > 0.11
	for st: Dictionary in _streets:
		var hw: String = st["hw"]
		var minor: bool = hw in ["residential", "unclassified", "living_street"]
		if minor and not show_minor:
			continue
		if not (st["bbox"] as Rect2).intersects(view):
			continue
		var pts: PackedVector2Array = st["pts"]
		var scr := PackedVector2Array()
		for p in pts:
			scr.append(_world_to_screen(p))
		var w := 2.0
		var col := Color(0.42, 0.45, 0.52)
		match hw:
			"motorway", "trunk", "primary":
				w = 5.0
				col = Color(1.0, 0.82, 0.38)
			"secondary":
				w = 4.0
				col = Color(1.0, 0.93, 0.7)
			"tertiary":
				w = 3.0
				col = Color(0.85, 0.85, 0.9)
		draw_polyline(scr, col, clampf(w * (0.6 + scale_ * 2.0), 1.0, 9.0))
	if scale_ > 0.5:     # zoomed in: names of the big streets
		var font := ThemeDB.fallback_font
		var named := 0
		for st: Dictionary in _streets:
			if named > 14 or String(st["name"]) == "" or not (st["bbox"] as Rect2).intersects(view):
				continue
			var pts: PackedVector2Array = st["pts"]
			var mid := _world_to_screen(pts[pts.size() / 2])
			if Rect2(Vector2.ZERO, size).has_point(mid):
				draw_string_outline(font, mid, String(st["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 4, Color.BLACK)
				draw_string(font, mid, String(st["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.9, 0.9, 0.95))
				named += 1
	# places
	var font2 := ThemeDB.fallback_font
	var labelled := 0
	for p: Dictionary in _places:
		if not _shown(p) or not view.has_point(p["pos"]):
			continue
		var sp := _world_to_screen(p["pos"])
		var c: Color = KIND_COLOR.get(p["kind"], Color.WHITE)
		draw_circle(sp, 7.0, Color(0, 0, 0, 0.8))
		draw_circle(sp, 5.0, c)
		if scale_ > 0.9 and labelled < 40:
			draw_string_outline(font2, sp + Vector2(9, 5), String(p["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 4, Color.BLACK)
			draw_string(font2, sp + Vector2(9, 5), String(p["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, c.lightened(0.3))
			labelled += 1
	for b: Dictionary in blips:
		var sp := _world_to_screen(b["pos"])
		draw_circle(sp, 9.0, Color.WHITE)
		draw_circle(sp, 6.5, b["color"])
	if route.size() >= 2:
		var rs := PackedVector2Array()
		for p in route:
			rs.append(_world_to_screen(p))
		draw_polyline(rs, Color(0.2, 0.85, 1.0, 0.95), 6.0)
	if has_dest:
		var dp := _world_to_screen(dest)
		draw_circle(dp, 13.0, Color.WHITE)
		draw_circle(dp, 9.0, Color(0.95, 0.2, 0.25))
		draw_line(dp, dp + Vector2(0, -34), Color.WHITE, 3.0)
	# the player
	var pp := _world_to_screen(player)
	var fwd := Vector2(sin(heading), cos(heading)) * -1.0
	var side := Vector2(-fwd.y, fwd.x)
	draw_colored_polygon(PackedVector2Array([pp + fwd * 16, pp - fwd * 10 + side * 10, pp - fwd * 4, pp - fwd * 10 - side * 10]),
		Color(0.2, 0.7, 1.0))
	# header
	var head := "Торкніться карти, щоб поставити мітку · два пальці — масштаб"
	if has_dest:
		head = "Мітка: %s%s" % [dest_label if dest_label != "" else "на карті", ("  ·  " + route_text) if route_text != "" else ""]
	draw_rect(Rect2(0, 0, size.x - 410, 88), Color(0, 0, 0, 0.55))
	draw_string(ThemeDB.fallback_font, Vector2(16, 52), head, HORIZONTAL_ALIGNMENT_LEFT, size.x - 430, 26, Color.WHITE)
