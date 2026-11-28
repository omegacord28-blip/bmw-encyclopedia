class_name TouchControls
extends Control
## On-screen controls: floating virtual stick (left), swipe-look (right) and buttons.
## Everything is drawn and hit-tested manually so multi-touch is reliable.

const BUTTONS := {
	"fire": {"off": Vector2(-150, -150), "r": 70.0, "label": "ВОГОНЬ"},
	"aim": {"off": Vector2(-310, -70), "r": 44.0, "label": "ПРИЦІЛ"},
	"reload": {"off": Vector2(-290, -215), "r": 42.0, "label": "ПЕРЕЗ."},
	"jump": {"off": Vector2(-95, -300), "r": 44.0, "label": "СТРИБ"},
	"crouch": {"off": Vector2(-95, -410), "r": 40.0, "label": "ПРИСІСТИ"},
	"swap": {"off": Vector2(-420, -160), "r": 40.0, "label": "ЗБРОЯ"},
	"grenade": {"off": Vector2(-440, -270), "r": 40.0, "label": "ГРАНАТА"},
	"interact": {"off": Vector2(-250, -345), "r": 50.0, "label": "СІСТИ"},
	"pause": {"top": 0.5, "off": Vector2(0, 36), "r": 26.0, "label": "II"},
}

var _touches: Dictionary = {}     # finger index -> {"kind":..., ...}
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _stick_active := false
var interact_visible := false
var _last_ev := "немає подій"
var _ev_count: int = 0
var interact_label := "СІСТИ"
var _btn_down: Dictionary = {}
var aim_on := false
var crouch_on := false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = Game.is_mobile or true

func _btn_center(name: String) -> Vector2:
	var off: Vector2 = BUTTONS[name]["off"]
	if BUTTONS[name].has("top"):
		return Vector2(size.x * float(BUTTONS[name]["top"]) + off.x, off.y)
	return Vector2(size.x + off.x, size.y + off.y)

func _hit_button(p: Vector2) -> String:
	for name in BUTTONS:
		if name == "interact" and not interact_visible:
			continue
		var r: float = BUTTONS[name]["r"] * 1.18
		if p.distance_to(_btn_center(name)) <= r:
			return name
	return ""

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_ev_count += 1
		_last_ev = "%s #%d pos=(%d,%d)" % ["touch" if event is InputEventScreenTouch else "drag", event.index, event.position.x, event.position.y]
	if get_tree().paused or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, event.relative)

func _press(idx: int, p: Vector2) -> void:
	var b := _hit_button(p)
	if b != "":
		_touches[idx] = {"kind": "btn", "name": b}
		_btn_down[b] = true
		match b:
			"fire": Ctl.held["fire"] = true
			"interact":
				Ctl.held["interact"] = true
				Ctl.press("interact")
			_: Ctl.press(b)
		return
	if p.x < size.x * 0.5 and p.y > size.y * 0.15 and not _stick_active:
		_touches[idx] = {"kind": "stick"}
		_stick_active = true
		_stick_origin = p
		_stick_pos = p
		return
	_touches[idx] = {"kind": "look"}

func _release(idx: int) -> void:
	if not _touches.has(idx):
		return
	var t: Dictionary = _touches[idx]
	match t["kind"]:
		"btn":
			_btn_down.erase(t["name"])
			if t["name"] == "fire":
				Ctl.held["fire"] = false
			elif t["name"] == "interact":
				Ctl.held["interact"] = false
		"stick":
			_stick_active = false
			Ctl.touch_move = Vector2.ZERO
	_touches.erase(idx)

func _drag(idx: int, p: Vector2, rel: Vector2) -> void:
	if not _touches.has(idx):
		return
	var t: Dictionary = _touches[idx]
	match t["kind"]:
		"stick":
			_stick_pos = p
			var d := p - _stick_origin
			var radius := 100.0
			if d.length() > radius:
				_stick_origin = p - d.normalized() * radius
				d = d.normalized() * radius
			var v := d / radius
			if v.length() < 0.12:
				v = Vector2.ZERO
			Ctl.touch_move = Vector2(v.x, -v.y)
		"look":
			Ctl.look_px += rel
		"btn":
			if t["name"] == "fire":
				Ctl.look_px += rel * 0.8   # allow aiming while holding fire

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	draw_string(ThemeDB.fallback_font, Vector2(20, size.y - 8), "сенсор: %d подій | %s | екран %dx%d | стік (%.2f, %.2f) | палець: %d" % [_ev_count, _last_ev, size.x, size.y, Ctl.touch_move.x, Ctl.touch_move.y, _touches.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 0.5, 0.8))
	if not (Game.is_mobile or not Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		return
	var font := ThemeDB.fallback_font
	# stick
	var home := Vector2(190, size.y - 170)
	var o := _stick_origin if _stick_active else home
	draw_circle(o, 100.0, Color(1, 1, 1, 0.07))
	draw_arc(o, 100.0, 0, TAU, 40, Color(1, 1, 1, 0.35), 3.0)
	var knob := _stick_pos if _stick_active else home
	if _stick_active:
		knob = o + (_stick_pos - o).limit_length(100.0)
	draw_circle(knob, 42.0, Color(1, 1, 1, 0.28))
	for name in BUTTONS:
		if name == "interact" and not interact_visible:
			continue
		var c := _btn_center(name)
		var r: float = BUTTONS[name]["r"]
		var down: bool = _btn_down.has(name)
		var on: bool = (name == "aim" and aim_on) or (name == "crouch" and crouch_on)
		var fill := Color(1, 0.35, 0.25, 0.38) if name == "fire" else Color(1, 1, 1, 0.16)
		if down or on:
			fill = Color(1, 0.9, 0.3, 0.5)
		draw_circle(c, r, fill)
		draw_arc(c, r, 0, TAU, 36, Color(1, 1, 1, 0.55), 2.5)
		var label: String = BUTTONS[name]["label"]
		if name == "interact":
			label = interact_label
		var fs := 15 if r < 60 else 20
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(font, c + Vector2(-ts.x * 0.5, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.92))
