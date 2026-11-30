class_name HUD
extends CanvasLayer
## All 2D UI that is drawn during play: bars, ammo, crosshair, minimap, alerts, messages.

const MAP_RANGE := 170.0     # metres shown across the minimap
const MAP_SIZE := 190.0

var touch: TouchControls
var canvas: Control
var water_overlay: ColorRect

var _messages: Array = []         # {text, t}
var _hit_t: float = 0.0
var _hit_kill: bool = false
var _dmg_flash: float = 0.0
var _dmg_from := Vector3.ZERO
var _banner_text: String = ""
var _banner_t: float = 0.0
var objective: String = ""
var objective_pos := Vector3.ZERO
var has_marker: bool = false
var alert_level: int = 0           # 0 hidden, 1 suspicious, 2 alarm
var prompt: String = ""
var fps_on: bool = true
var map_open: bool = false
var side_text: String = ""
var _money_t: float = 0.0
var _money_text: String = ""
var _toast_text: String = ""
var _toast_t: float = 0.0

func _ready() -> void:
	Game.hud = self
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	water_overlay = ColorRect.new()
	water_overlay.color = Color(0.0, 0.35, 0.55, 0.30)
	water_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	water_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	water_overlay.visible = false
	add_child(water_overlay)
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_on_draw)
	add_child(canvas)
	touch = TouchControls.new()
	touch.name = "Touch"
	add_child(touch)

# ---------------------------------------------------------------- public API
func money_popup(amount: int, reason: String) -> void:
	_money_text = "+$%d %s" % [amount, reason]
	_money_t = 1.8

func toast(text: String) -> void:
	_toast_text = text
	_toast_t = 4.0

func message(text: String, t: float = 3.0) -> void:
	_messages.append({"text": text, "t": t})
	if _messages.size() > 4:
		_messages.pop_front()

func hit_marker(kill: bool) -> void:
	Sfx.play("kill" if kill else "hit_tick", null, -6.0)
	_hit_t = 0.18
	_hit_kill = kill

func damage_flash(from_pos: Vector3) -> void:
	_dmg_flash = 1.0
	_dmg_from = from_pos

func banner(text: String, t: float = 4.0) -> void:
	_banner_text = text
	_banner_t = t

func set_objective(text: String, pos: Variant = null) -> void:
	objective = text
	has_marker = pos != null
	if has_marker:
		objective_pos = pos

# ---------------------------------------------------------------- frame
func _process(delta: float) -> void:
	if Ctl.take("map"):
		map_open = not map_open
	_hit_t = maxf(0.0, _hit_t - delta)
	_toast_t = maxf(0.0, _toast_t - delta)
	_money_t = maxf(0.0, _money_t - delta)
	_dmg_flash = maxf(0.0, _dmg_flash - delta * 1.2)
	_banner_t = maxf(0.0, _banner_t - delta)
	for m in _messages:
		m["t"] -= delta
	_messages = _messages.filter(func(m): return m["t"] > 0.0)
	var p: Player = Game.player as Player
	water_overlay.visible = p != null and p.underwater
	if p != null:
		touch.crouch_on = p.crouching
	canvas.queue_redraw()

# ---------------------------------------------------------------- drawing
func _txt(pos: Vector2, s: String, fs: int, col: Color = Color.WHITE, align: int = HORIZONTAL_ALIGNMENT_LEFT, w: float = -1.0) -> void:
	var font := ThemeDB.fallback_font
	canvas.draw_string_outline(font, pos, s, align, w, fs, maxi(fs / 5, 3), Color(0, 0, 0, 0.8))
	canvas.draw_string(font, pos, s, align, w, fs, col)

func _on_draw() -> void:
	var p: Player = Game.player as Player
	var sz := canvas.size
	if p == null:
		return
	var ws: WeaponSystem = p.weapons
	var c := sz * 0.5
	# ---- sniper scope
	if ws.is_scoped():
		var r := minf(sz.x, sz.y) * 0.46
		var wdt := maxf(sz.x, sz.y)
		canvas.draw_arc(c, r + wdt * 0.5, 0, TAU, 96, Color.BLACK, wdt)
		canvas.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0, 0, 0, 0.9), 2.0)
		canvas.draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0, 0, 0, 0.9), 2.0)
		canvas.draw_circle(c, 3.0, Color(1, 0.2, 0.1, 0.9))
	elif not p.in_vehicle or p.in_vehicle.has_method("has_gun"):
		_draw_crosshair(c, ws)
	# ---- damage flash
	if _dmg_flash > 0.0:
		canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.8, 0.0, 0.0, 0.28 * _dmg_flash))
		var to: Vector3 = _dmg_from - p.cam.global_position
		var fwd: Vector3 = -p.cam.global_transform.basis.z
		fwd.y = 0.0
		to.y = 0.0
		var ang: float = fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP) if to.length() > 0.1 else 0.0
		var dir := Vector2(-sin(ang), -cos(ang))
		var tip := c + dir * 170.0
		var side := Vector2(-dir.y, dir.x)
		canvas.draw_colored_polygon(PackedVector2Array([tip + dir * 30.0, tip + side * 22.0, tip - side * 22.0]), Color(1, 0.1, 0.1, 0.85 * _dmg_flash))
	if p.health < 30.0 and not p.dead:
		var pulse := 0.12 + 0.08 * sin(Time.get_ticks_msec() * 0.008)
		canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.7, 0, 0, pulse))
	_draw_minimap(p)
	if map_open:
		_draw_big_map(p, sz)
	_draw_status(p, ws, sz)
	# ---- objective + alert
	if objective != "":
		_txt(Vector2(0, 98), "ЦІЛЬ: " + objective + _dist_txt(p), 18, Color(1, 0.92, 0.5), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	if side_text != "":
		_txt(Vector2(0, 122), side_text, 15, Color(0.8, 0.95, 1.0, 0.85), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	if alert_level > 0:
		var txt := "ТРИВОГА!" if alert_level == 2 else "ПІДОЗРА..."
		var col := Color(1, 0.2, 0.15) if alert_level == 2 else Color(1, 0.85, 0.2)
		if alert_level == 2 and int(Time.get_ticks_msec() / 300) % 2 == 0:
			col = Color(1, 0.55, 0.45)
		_txt(Vector2(0, 156), txt, 24, col, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	# ---- prompt, messages, banner
	if prompt != "":
		_txt(Vector2(0, sz.y * 0.80), prompt, 22, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	var y := sz.y * 0.30
	for m in _messages:
		var a := clampf(m["t"], 0.0, 1.0)
		_txt(Vector2(0, y), m["text"], 20, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		y += 28.0
	if _banner_t > 0.0:
		var a2 := clampf(_banner_t, 0.0, 1.0)
		_txt(Vector2(0, sz.y * 0.4), _banner_text, 40, Color(1, 0.95, 0.7, a2), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	if p.underwater:
		var frac: float = p.breath / 45.0
		canvas.draw_rect(Rect2(c.x - 100, sz.y * 0.72, 200, 10), Color(0, 0, 0, 0.5))
		canvas.draw_rect(Rect2(c.x - 100, sz.y * 0.72, 200.0 * frac, 10), Color(0.5, 0.85, 1.0, 0.9))
	_txt(Vector2(16, 236), "$ %d" % Game.money, 20, Color(0.6, 1.0, 0.55))
	if _money_t > 0.0:
		_txt(Vector2(16, 262), _money_text, 16, Color(0.7, 1.0, 0.6, clampf(_money_t, 0.0, 1.0)))
	if _toast_t > 0.0:
		var ta := clampf(_toast_t, 0.0, 1.0)
		var tw := 440.0
		var tr := Rect2(sz.x * 0.5 - tw * 0.5, sz.y * 0.16, tw, 46)
		canvas.draw_rect(tr, Color(0.1, 0.08, 0.02, 0.8 * ta))
		canvas.draw_rect(tr, Color(1.0, 0.8, 0.25, ta), false, 3.0)
		_txt(Vector2(tr.position.x, tr.position.y + 31), _toast_text, 20, Color(1.0, 0.88, 0.4, ta), HORIZONTAL_ALIGNMENT_CENTER, tw)
	if Game.show_fps:
		_txt(Vector2(sz.x - 90, sz.y - 10), "FPS %d" % Engine.get_frames_per_second(), 13, Color(1, 1, 1, 0.6))

func _draw_crosshair(c: Vector2, ws: WeaponSystem) -> void:
	var gap := 6.0 + ws.spread_degrees() * 5.0
	var col := Color(1, 1, 1, 0.85)
	if ws.aiming:
		col.a = 0.5
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		canvas.draw_line(c + d * gap, c + d * (gap + 9.0), col, 2.0)
	canvas.draw_circle(c, 1.6, col)
	if _hit_t > 0.0:
		var hc := Color(1, 0.2, 0.15) if _hit_kill else Color(1, 1, 1)
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			canvas.draw_line(c + d * 8.0, c + d * 16.0, hc, 3.0)

func _draw_status(p: Player, ws: WeaponSystem, sz: Vector2) -> void:
	# health + armor (bottom centre-left, clear of stick and buttons)
	var x := 330.0
	var y := sz.y - 70.0
	canvas.draw_rect(Rect2(x, y, 280, 18), Color(0, 0, 0, 0.55))
	canvas.draw_rect(Rect2(x, y, 280.0 * p.health / maxf(p.max_health, 1.0), 18), Color(0.85, 0.15, 0.15) if p.health < 35.0 else Color(0.25, 0.8, 0.3))
	_txt(Vector2(x + 6, y + 15), "ЗДОРОВ'Я %d" % int(p.health), 13)
	canvas.draw_rect(Rect2(x, y + 24, 280, 12), Color(0, 0, 0, 0.55))
	canvas.draw_rect(Rect2(x, y + 24, 280.0 * p.armor / 100.0, 12), Color(0.3, 0.55, 0.95))
	_txt(Vector2(x + 6, y + 35), "БРОНЯ %d" % int(p.armor), 11)
	var rx := sz.x - 20.0
	if p.in_vehicle and p.in_vehicle.get("seat") != null:
		var seat: VehicleSeat = p.in_vehicle.get("seat")
		_txt(Vector2(rx - 360, 34), seat.label.capitalize() + (" — кулемет" if p.in_vehicle.has_method("has_gun") else ""), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 360)
		_txt(Vector2(rx - 360, 68), "%d км/год" % int(seat.speed_kmh()), 28, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 360)
		var frac := clampf(seat.hp / seat.max_hp, 0.0, 1.0)
		canvas.draw_rect(Rect2(rx - 200, 82, 200, 12), Color(0, 0, 0, 0.55))
		canvas.draw_rect(Rect2(rx - 200, 82, 200.0 * frac, 12), Color(0.95, 0.6, 0.15) if frac > 0.35 else Color(0.9, 0.15, 0.1))
		_txt(Vector2(rx - 360, 112), "МІЦНІСТЬ %d%%" % int(frac * 100.0), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 360)
		return
	# weapon + ammo (top right)
	var inf := ws.info()
	_txt(Vector2(rx - 360, 34), inf["name"], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 360)
	if not inf["melee"]:
		var a := "ПЕРЕЗАРЯДКА..." if inf["reloading"] else "%d / %d" % [inf["mag"], inf["reserve"]]
		var col := Color(1, 0.4, 0.3) if inf["mag"] == 0 and not inf["reloading"] else Color.WHITE
		_txt(Vector2(rx - 360, 68), a, 30, col, HORIZONTAL_ALIGNMENT_RIGHT, 360)
	_txt(Vector2(rx - 360, 96), "ГРАНАТИ: %d" % inf["grenades"], 15, Color(0.8, 0.95, 0.6), HORIZONTAL_ALIGNMENT_RIGHT, 360)
	# weapon slots
	var slots: Array = inf["slots"]
	for i in 4:
		var bx := rx - 4.0 * 50.0 + i * 50.0
		var sel: bool = i == inf["cur"]
		canvas.draw_rect(Rect2(bx, 108, 46, 22), Color(1, 0.9, 0.3, 0.45) if sel else Color(0, 0, 0, 0.4))
		if slots[i] != "":
			var short: String = {"knife": "НІЖ", "pistol": "ПІСТ", "rifle": "АВТ", "shotgun": "ДРОБ", "sniper": "СНАЙ", "rpg": "РПГ"}.get(slots[i], "?")
			_txt(Vector2(bx, 125), short, 12, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 46)

func _draw_minimap(p: Player) -> void:
	var w: IslandWorld = Game.world
	if w == null or w.minimap_tex == null:
		return
	var origin := Vector2(16, 16)
	var rect := Rect2(origin, Vector2(MAP_SIZE, MAP_SIZE))
	canvas.draw_rect(rect.grow(3), Color(0, 0, 0, 0.6))
	var tex_px := float(w.minimap_tex.get_width()) / (IslandWorld.HALF * 2.0)
	var pp := Vector2(p.global_position.x, p.global_position.z)
	var src_c := (pp + Vector2(IslandWorld.HALF, IslandWorld.HALF)) * tex_px
	var src_half := MAP_RANGE * 0.5 * tex_px
	canvas.draw_texture_rect_region(w.minimap_tex, rect, Rect2(src_c - Vector2(src_half, src_half), Vector2(src_half, src_half) * 2.0))
	var mc := origin + Vector2(MAP_SIZE, MAP_SIZE) * 0.5
	var scale := MAP_SIZE / MAP_RANGE
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.get("dead") == true:
			continue
		var d := Vector2(e.global_position.x, e.global_position.z) - pp
		var lvl: int = e.get("alert_state") if e.get("alert_state") != null else 0
		if lvl >= 2 or d.length() < 22.0:
			_map_dot(mc, d * scale, Color(1, 0.15, 0.1) if lvl >= 2 else Color(1, 0.85, 0.2), 3.0)
	for v in get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(v):
			var d2 := Vector2(v.global_position.x, v.global_position.z) - pp
			_map_dot(mc, d2 * scale, Color(0.4, 0.8, 1.0), 3.5)
	for eb in get_tree().get_nodes_in_group("enemy_boats"):
		if is_instance_valid(eb):
			var d3 := Vector2(eb.global_position.x, eb.global_position.z) - pp
			_map_dot(mc, d3 * scale, Color(1, 0.2, 0.1), 5.0)
	if has_marker:
		var dm := Vector2(objective_pos.x, objective_pos.z) - pp
		var pm := dm * scale
		var lim := MAP_SIZE * 0.5 - 6.0
		if absf(pm.x) > lim or absf(pm.y) > lim:
			pm = pm * (lim / maxf(absf(pm.x), absf(pm.y)))
		var q := mc + pm
		canvas.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -6), q + Vector2(6, 0), q + Vector2(0, 6), q + Vector2(-6, 0)]), Color(1, 0.9, 0.2))
	# player arrow (north up)
	var fwd := -p.global_transform.basis.z
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	var s2 := Vector2(-f2.y, f2.x)
	canvas.draw_colored_polygon(PackedVector2Array([mc + f2 * 8.0, mc - f2 * 5.0 + s2 * 5.0, mc - f2 * 5.0 - s2 * 5.0]), Color.WHITE)
	canvas.draw_rect(rect, Color(1, 1, 1, 0.5), false, 2.0)
	_txt(origin + Vector2(MAP_SIZE * 0.5 - 5, 15), "N", 13, Color(1, 1, 1, 0.8))

func _map_dot(mc: Vector2, off: Vector2, col: Color, r: float) -> void:
	var lim := MAP_SIZE * 0.5 - 4.0
	if absf(off.x) > lim or absf(off.y) > lim:
		return
	canvas.draw_circle(mc + off, r, col)

func _dist_txt(p: Player) -> String:
	if not has_marker:
		return ""
	return "  (%d м)" % int(Vector2(objective_pos.x - p.global_position.x, objective_pos.z - p.global_position.z).length())

func _draw_big_map(p: Player, sz: Vector2) -> void:
	var w: IslandWorld = Game.world
	if w == null or w.minimap_tex == null:
		return
	var side := minf(sz.x, sz.y) * 0.86
	var r := Rect2((sz - Vector2(side, side)) * 0.5, Vector2(side, side))
	canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.7))
	canvas.draw_texture_rect(w.minimap_tex, r, false)
	canvas.draw_rect(r, Color.WHITE, false, 3.0)
	var span := IslandWorld.HALF * 2.0
	var to_map := func(v: Vector3) -> Vector2:
		return r.position + Vector2((v.x + IslandWorld.HALF) / span, (v.z + IslandWorld.HALF) / span) * side
	for key in ["village", "base", "landing", "jetty"]:
		if Game.poi.has(key):
			var m: Vector2 = to_map.call(Game.poi[key])
			canvas.draw_circle(m, 7.0, Color(1, 1, 1, 0.9))
			canvas.draw_circle(m, 4.0, Color(0.15, 0.15, 0.15))
			var label: String = {"village": "Село", "base": "База найманців", "landing": "Висадка", "jetty": "Пристань"}[key]
			_txt(m + Vector2(10, 6), label, 18)
	for v in get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(v):
			canvas.draw_rect(Rect2(to_map.call(v.global_position) - Vector2(4, 4), Vector2(8, 8)), Color(0.4, 0.8, 1.0))
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e.get("alert_state") != null and int(e.get("alert_state")) >= 2:
			canvas.draw_circle(to_map.call(e.global_position), 4.0, Color(1, 0.15, 0.1))
	for eb in get_tree().get_nodes_in_group("enemy_boats"):
		if is_instance_valid(eb):
			canvas.draw_rect(Rect2(to_map.call(eb.global_position) - Vector2(5, 5), Vector2(10, 10)), Color(1, 0.2, 0.1))
	if has_marker:
		var q: Vector2 = to_map.call(objective_pos)
		canvas.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -11), q + Vector2(11, 0), q + Vector2(0, 11), q + Vector2(-11, 0)]), Color(1, 0.9, 0.2))
	var pp: Vector2 = to_map.call(p.global_position)
	var fwd := -p.global_transform.basis.z
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	var s2 := Vector2(-f2.y, f2.x)
	canvas.draw_colored_polygon(PackedVector2Array([pp + f2 * 12.0, pp - f2 * 8.0 + s2 * 8.0, pp - f2 * 8.0 - s2 * 8.0]), Color.WHITE)
	_txt(Vector2(0, r.position.y - 8), "КАРТА ОСТРОВА — торкніться, щоб закрити", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
