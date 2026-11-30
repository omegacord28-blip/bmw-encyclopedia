class_name StreetObjects
extends RefCounted
## Stage 23: the small mapped things of a street, built from the chunk's `fe` (barrier polylines) and `ob`
## (single objects) lists of tools/convert.py. Everything here is OpenStreetMap data (fences, walls, hedges,
## guard rails, lamps, signs, hydrants, benches, post boxes, bins, bollards, gates, speed bumps, flags);
## the stairs (`highway=steps`) are drawn by build_steps(). Pure data in, vertices out: safe on a worker thread.

const FENCE_GREY := Color(0.52, 0.54, 0.56)
const WALL_STONE := Color(0.66, 0.62, 0.57)
const WALL_CAP := Color(0.74, 0.72, 0.68)
const RETAIN_CONCRETE := Color(0.58, 0.58, 0.56)
const HEDGE_GREEN := Color(0.16, 0.34, 0.14)
const HEDGE_TOP := Color(0.20, 0.42, 0.17)
const RAIL_STEEL := Color(0.72, 0.74, 0.76)
const JERSEY := Color(0.70, 0.70, 0.68)
const WOOD := Color(0.45, 0.32, 0.20)
const IRON := Color(0.30, 0.31, 0.33)
const HYDRANT_RED := Color(0.78, 0.10, 0.08)
const SIGN_POLE := Color(0.60, 0.60, 0.62)
const ASPHALT_BUMP := Color(0.24, 0.24, 0.26)
const MARK_YELLOW := Color(0.92, 0.78, 0.15)
const STEP_CONCRETE := Color(0.68, 0.67, 0.64)
const STEP_RISER := Color(0.50, 0.49, 0.47)
const STEP_RISE := 0.17
const STEP_RUN := 0.30
const COLLIDE_MIN_H := 0.6                       # barriers lower than this do not block anything


static func add_all(b: ChunkBuilder, data: Dictionary) -> void:
	for f: Dictionary in data.get("fe", []):
		_barrier(b, f)
	for o: Dictionary in data.get("ob", []):
		_object(b, o)


# ------------------------------------------------------------------ barriers
## One barrier polyline. Kinds: 1 fence, 2 wall, 3 hedge, 4 retaining wall, 5 guard rail, 6 jersey barrier,
## 7 handrail. Each straight piece is cut into <= 3 m panels so it follows the ground.
static func _barrier(b: ChunkBuilder, f: Dictionary) -> void:
	var kind := int(f.get("k", 1))
	var h := float(f.get("h", 1.5))
	var pts := b._poly(f["p"])
	var s: ChunkBuilder.Surf = b.props["props"]
	for i in pts.size() - 1:
		var a := pts[i]
		var c := pts[i + 1]
		var len := a.distance_to(c)
		if len < 0.2:
			continue
		var dir := (c - a) / len
		var nrm := Vector2(-dir.y, dir.x)
		var n := maxi(1, int(ceil(len / 3.0)))
		var panel := len / float(n)
		for k in n:
			var p0 := a + dir * (panel * float(k))
			var p1 := a + dir * (panel * float(k + 1))
			var mid := (p0 + p1) * 0.5
			var y := minf(b._ty(p0), b._ty(p1)) - 0.12
			match kind:
				1:
					_fence_panel(b, s, p0, p1, mid, dir, nrm, y, h)
				2:
					b._oriented_box(s, mid, dir, nrm, y, y + h, panel, 0.3, WALL_STONE)
					b._oriented_box(s, mid, dir, nrm, y + h, y + h + 0.08, panel, 0.42, WALL_CAP)
				3:
					b._oriented_box(s, mid, dir, nrm, y, y + h * 0.82, panel, 0.85, HEDGE_GREEN)
					b._oriented_box(s, mid, dir, nrm, y + h * 0.82, y + h, panel, 0.6, HEDGE_TOP)
				4:
					b._oriented_box(s, mid, dir, nrm, y, y + h, panel, 0.4, RETAIN_CONCRETE)
				5:
					_guard_rail_panel(b, s, p0, p1, mid, dir, nrm, y)
				6:
					b._oriented_box(s, mid, dir, nrm, y, y + 0.35, panel, 0.6, JERSEY)
					b._oriented_box(s, mid, dir, nrm, y + 0.35, y + 0.8, panel, 0.28, JERSEY)
				_:
					_handrail_panel(b, s, p0, p1, mid, dir, nrm, y, h)
			if h >= COLLIDE_MIN_H and kind != 7:
				var thick := 0.85 if kind == 3 else (0.6 if kind == 6 else 0.3)
				var top := h if kind != 5 else 0.85
				b._obox_collision(Vector3(mid.x, y + top * 0.5, mid.y), atan2(-dir.y, dir.x),
					Vector3(panel * 0.5, top * 0.5, thick * 0.5))


static func _post(b: ChunkBuilder, s: ChunkBuilder.Surf, p: Vector2, y: float, h: float, col: Color, w := 0.1) -> void:
	ChunkBuilder.box_surf(s, Vector3(p.x, y, p.y), Vector3(w, h, w), col)


## Chain-link / wire fence: posts, a top rail, a bottom rail and thin wires (an opaque panel would look like a wall).
static func _fence_panel(b: ChunkBuilder, s: ChunkBuilder.Surf, p0: Vector2, p1: Vector2, mid: Vector2, dir: Vector2,
		nrm: Vector2, y: float, h: float) -> void:
	_post(b, s, p0, y, h, FENCE_GREY)
	_post(b, s, p1, y, h, FENCE_GREY)
	var len := p0.distance_to(p1)
	b._oriented_box(s, mid, dir, nrm, y + h - 0.06, y + h, len, 0.05, FENCE_GREY)
	b._oriented_box(s, mid, dir, nrm, y + 0.12, y + 0.17, len, 0.04, FENCE_GREY)
	var wires := maxi(2, int(len / 0.5))
	for i in range(1, wires):
		var c := p0.lerp(p1, float(i) / float(wires))
		b._oriented_box(s, c, dir, nrm, y + 0.17, y + h - 0.06, 0.025, 0.025, FENCE_GREY.darkened(0.25))


static func _guard_rail_panel(b: ChunkBuilder, s: ChunkBuilder.Surf, p0: Vector2, p1: Vector2, mid: Vector2, dir: Vector2,
		nrm: Vector2, y: float) -> void:
	_post(b, s, p0, y, 0.85, IRON, 0.12)
	_post(b, s, p1, y, 0.85, IRON, 0.12)
	var len := p0.distance_to(p1)
	b._oriented_box(s, mid + nrm * 0.08, dir, nrm, y + 0.55, y + 0.85, len, 0.08, RAIL_STEEL)


static func _handrail_panel(b: ChunkBuilder, s: ChunkBuilder.Surf, p0: Vector2, p1: Vector2, mid: Vector2, dir: Vector2,
		nrm: Vector2, y: float, h: float) -> void:
	_post(b, s, p0, y, h, IRON, 0.06)
	_post(b, s, p1, y, h, IRON, 0.06)
	b._oriented_box(s, mid, dir, nrm, y + h - 0.05, y + h, p0.distance_to(p1), 0.05, IRON)
	b._oriented_box(s, mid, dir, nrm, y + h * 0.5, y + h * 0.5 + 0.04, p0.distance_to(p1), 0.04, IRON)


# ------------------------------------------------------------------ single objects
static func _object(b: ChunkBuilder, o: Dictionary) -> void:
	var kind := String(o.get("k", ""))
	var pos := b._v2([o["x"], o["z"]])
	var s: ChunkBuilder.Surf = b.props["props"]
	var on_road := float(o.get("w", 0.0)) > 0.0
	var dir := Vector2(float(o.get("dx", 0.0)), float(o.get("dz", 0.0)))
	if dir.length() < 0.1:                                  # not on a road: face any way (the same way every time)
		var a := float(ChunkBuilder._hash(int(float(o["x"]) * 10.0), int(float(o["z"]) * 10.0)) % 628) * 0.01
		dir = Vector2(cos(a), sin(a))
	dir = dir.normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var y := b._ty(pos) + (ChunkBuilder.Y_ROAD if on_road else 0.06)
	match kind:
		"lamp":
			_lamp(b, pos, nrm, y)
		"bollard":
			ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.16, 0.95, 0.16), IRON)
			ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.7, pos.y), Vector3(0.17, 0.08, 0.17), MARK_YELLOW)
			b._box_collision(Vector3(pos.x, y, pos.y), Vector3(0.2, 0.95, 0.2))
		"gate":
			_gate(b, s, pos, dir, nrm, y, float(o.get("w", 0.0)))
		"bench":
			_bench(b, s, pos, dir, nrm, y)
		"postbox":
			ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.5, 1.05, 0.45), Color(0.12, 0.25, 0.55))
			ChunkBuilder.box_surf(s, Vector3(pos.x, y + 1.05, pos.y), Vector3(0.44, 0.1, 0.4), Color(0.12, 0.25, 0.55).darkened(0.15))
		"bin":
			ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.5, 0.85, 0.5), Color(0.12, 0.28, 0.16))
			ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.85, pos.y), Vector3(0.55, 0.06, 0.55), IRON)
		"bike":
			for k: float in [-0.35, 0.35]:
				ChunkBuilder.box_surf(s, Vector3(pos.x + nrm.x * k, y, pos.y + nrm.y * k), Vector3(0.05, 0.8, 0.05), IRON)
			b._oriented_box(s, pos, nrm, dir, y + 0.75, y + 0.8, 0.75, 0.05, IRON)
		"hydrant":
			_hydrant(b, s, pos, y)
		"yield":
			_sign_pole(b, s, pos, y, 2.2)
			_triangle_sign(b, s, pos, nrm, y + 2.2)
		"busstop":
			_sign_pole(b, s, pos, y, 2.6)
			b._oriented_box(s, pos + Vector2(0, 0), nrm, dir, y + 2.0, y + 2.7, 0.55, 0.05, Color(0.1, 0.32, 0.72))
		"sign":
			_sign_pole(b, s, pos, y, 2.3)
			var v := String(o.get("v", ""))
			var plate := Color(0.85, 0.12, 0.12) if v.contains("stop") else Color(0.94, 0.94, 0.92)
			b._oriented_box(s, pos, nrm, dir, y + 1.7, y + 2.45, 0.6, 0.04, plate)
			if not v.contains("stop"):
				b._oriented_box(s, pos, nrm, dir, y + 1.74, y + 2.41, 0.5, 0.045, Color(0.08, 0.08, 0.1))
				b._oriented_box(s, pos, nrm, dir, y + 1.78, y + 2.37, 0.42, 0.05, plate)
		"bump":
			if on_road:
				_bump(b, s, pos, dir, nrm, y, float(o.get("w", 6.0)), String(o.get("v", "bump")))
		"flag":
			_flag(b, s, pos, nrm, dir, y)
		"picnic":
			b._oriented_box(s, pos, dir, nrm, y + 0.72, y + 0.78, 1.8, 0.75, WOOD)
			for k: float in [-0.55, 0.55]:
				b._oriented_box(s, pos + nrm * k, dir, nrm, y + 0.42, y + 0.46, 1.8, 0.28, WOOD)
				ChunkBuilder.box_surf(s, Vector3(pos.x + dir.x * 0.7, y, pos.y + dir.y * 0.7), Vector3(0.08, 0.72, 0.08), WOOD.darkened(0.2))
				ChunkBuilder.box_surf(s, Vector3(pos.x - dir.x * 0.7, y, pos.y - dir.y * 0.7), Vector3(0.08, 0.72, 0.08), WOOD.darkened(0.2))


static func _sign_pole(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, y: float, h: float) -> void:
	ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.08, h, 0.08), SIGN_POLE)


static func _triangle_sign(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, nrm: Vector2, y: float) -> void:
	var z := Vector2.ZERO
	var red := Color(0.80, 0.10, 0.10)
	var face := Vector3(nrm.y, 0.0, -nrm.x)             # the sign faces along the road (both sides drawn)
	var l := Vector3(pos.x - nrm.x * 0.45, y + 0.8, pos.y - nrm.y * 0.45)
	var r := Vector3(pos.x + nrm.x * 0.45, y + 0.8, pos.y + nrm.y * 0.45)
	var t := Vector3(pos.x, y + 0.0, pos.y)
	s.tri(l, r, t, face, red, z, z, z)
	s.tri(l, t, r, -face, red, z, z, z)
	var l2 := l.lerp(t, 0.18) + (r - l) * 0.1
	var r2 := r.lerp(t, 0.18) - (r - l) * 0.1
	var t2 := t.lerp((l + r) * 0.5, 0.26)
	var white := Color(0.95, 0.95, 0.94)
	s.tri(l2 + face * 0.01, r2 + face * 0.01, t2 + face * 0.01, face, white, z, z, z)
	s.tri(l2 - face * 0.01, t2 - face * 0.01, r2 - face * 0.01, -face, white, z, z, z)


static func _hydrant(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, y: float) -> void:
	ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.24, 0.62, 0.24), HYDRANT_RED)
	ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.62, pos.y), Vector3(0.3, 0.07, 0.3), HYDRANT_RED.darkened(0.15))
	ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.69, pos.y), Vector3(0.16, 0.09, 0.16), HYDRANT_RED)
	ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.34, pos.y), Vector3(0.5, 0.11, 0.11), HYDRANT_RED)
	ChunkBuilder.box_surf(s, Vector3(pos.x, y + 0.34, pos.y), Vector3(0.11, 0.11, 0.42), HYDRANT_RED)


static func _bench(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, dir: Vector2, nrm: Vector2, y: float) -> void:
	b._oriented_box(s, pos, dir, nrm, y + 0.44, y + 0.49, 1.6, 0.45, WOOD)
	b._oriented_box(s, pos - nrm * 0.2, dir, nrm, y + 0.5, y + 0.9, 1.6, 0.05, WOOD)
	for k: float in [-0.7, 0.7]:
		b._oriented_box(s, pos + dir * k, dir, nrm, y, y + 0.44, 0.06, 0.42, IRON)


static func _gate(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, dir: Vector2, nrm: Vector2, y: float, w: float) -> void:
	# two posts across the way and a raised barrier arm (a gate never blocks: nothing is simulated here)
	var half := clampf(w * 0.5, 1.4, 4.0) if w > 0.0 else 1.6
	var a := pos + nrm * half
	var c := pos - nrm * half
	for p: Vector2 in [a, c]:
		ChunkBuilder.box_surf(s, Vector3(p.x, y, p.y), Vector3(0.14, 1.3, 0.14), IRON)
	b._oriented_box(s, (pos + a) * 0.5 + Vector2.ZERO, nrm, dir, y + 1.1, y + 1.2, half, 0.06, Color(0.9, 0.2, 0.15))


static func _lamp(b: ChunkBuilder, foot: Vector2, nrm: Vector2, y: float) -> void:
	var lamp: ChunkBuilder.Surf = b.props["lamp_head"]
	var pole: ChunkBuilder.Surf = b.props["props"]
	ChunkBuilder.box_surf(pole, Vector3(foot.x, y, foot.y), Vector3(0.14, 6.6, 0.14), Color(0.34, 0.35, 0.37))
	var head := foot + nrm * 0.9
	ChunkBuilder.box_surf(lamp, Vector3(head.x, y + 6.6, head.y), Vector3(0.55, 0.16, 0.55), Color(0.92, 0.9, 0.82))
	b._oriented_box(pole, (foot + head) * 0.5, nrm, Vector2(-nrm.y, nrm.x), y + 6.55, y + 6.63, 0.9, 0.08, Color(0.34, 0.35, 0.37))
	b._light_spot(b.ground["lamp_pool"], head + nrm * 0.5, y + 0.035, 4.2)


## Speed bump / hump / table / cushion: a low asphalt ridge across the road with yellow stripes on top.
static func _bump(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, dir: Vector2, nrm: Vector2, y: float, w: float,
		kind: String) -> void:
	var run := 0.9
	var hgt := 0.07
	match kind:
		"hump":
			run = 3.2
			hgt = 0.09
		"table":
			run = 5.0
			hgt = 0.10
		"cushion":
			run = 1.8
			hgt = 0.08
	var across := minf(w, 9.0)
	b._oriented_box(s, pos, nrm, dir, y, y + hgt, across, run, ASPHALT_BUMP)
	var stripes := 5 if kind == "bump" else 7
	for i in stripes:
		var t := (float(i) + 0.5) / float(stripes) - 0.5
		b._oriented_box(s, pos + nrm * (t * across), nrm, dir, y + hgt, y + hgt + 0.004, across / float(stripes) * 0.5, run * 0.8, MARK_YELLOW)
	b._obox_collision(Vector3(pos.x, y + hgt * 0.5, pos.y), atan2(-nrm.y, nrm.x), Vector3(across * 0.5, hgt * 0.5, run * 0.5))


static func _flag(b: ChunkBuilder, s: ChunkBuilder.Surf, pos: Vector2, nrm: Vector2, dir: Vector2, y: float) -> void:
	var h := 7.5
	ChunkBuilder.box_surf(s, Vector3(pos.x, y, pos.y), Vector3(0.1, h, 0.1), Color(0.78, 0.78, 0.8))
	var z := Vector2.ZERO
	var w := 1.3
	var tall := 0.85
	var top := y + h - 0.2
	var face := Vector3(nrm.x, 0.0, nrm.y)
	for i in 7:
		var col := Color(0.75, 0.10, 0.15) if i % 2 == 0 else Color(0.95, 0.95, 0.95)
		var y0 := top - tall * float(i + 1) / 7.0
		var y1 := top - tall * float(i) / 7.0
		var p0 := pos + dir * 0.06
		var p1 := pos + dir * (0.06 + w)
		s.quad(Vector3(p0.x, y0, p0.y), Vector3(p1.x, y0, p1.y), Vector3(p1.x, y1, p1.y), Vector3(p0.x, y1, p0.y), face, col, z, z, z, z)
	var p2 := pos + dir * (0.06 + w * 0.42)
	s.quad(Vector3(pos.x + dir.x * 0.06, top - tall * 0.54, pos.y + dir.y * 0.06), Vector3(p2.x, top - tall * 0.54, p2.y),
		Vector3(p2.x, top, p2.y), Vector3(pos.x + dir.x * 0.06, top, pos.y + dir.y * 0.06), face + Vector3(0, 0.001, 0), Color(0.15, 0.2, 0.5), z, z, z, z)


# ------------------------------------------------------------------ stairs
## `highway=steps`: flat treads and risers that follow the ground between the two ends of the way.
## pts/arcs: the way resampled (chunk-local), w: its width.
static func build_steps(b: ChunkBuilder, pts: PackedVector2Array, arcs: PackedFloat32Array, w: float) -> void:
	var total := arcs[arcs.size() - 1]
	if total < 0.9:
		return
	var s: ChunkBuilder.Surf = b.props["props"]
	var n := maxi(2, int(round(total / STEP_RUN)))
	var run := total / float(n)
	var z := Vector2.ZERO
	var prev_y := -1000.0
	for k in n:
		var sub := ChunkBuilder._sub(pts, arcs, run * float(k), run * float(k + 1))
		var sp: PackedVector2Array = sub[0]
		if sp.size() < 2:
			continue
		var p0 := sp[0]
		var p1 := sp[sp.size() - 1]
		var mid := (p0 + p1) * 0.5
		var dir := (p1 - p0).normalized()
		var nrm := Vector2(-dir.y, dir.x) * (w * 0.5)
		var yt := roundf((b._ty(mid) + 0.02) / STEP_RISE) * STEP_RISE + 0.01
		var a := Vector3(p0.x - nrm.x, yt, p0.y - nrm.y)
		var c := Vector3(p0.x + nrm.x, yt, p0.y + nrm.y)
		var d := Vector3(p1.x + nrm.x, yt, p1.y + nrm.y)
		var e := Vector3(p1.x - nrm.x, yt, p1.y - nrm.y)
		s.quad(a, c, d, e, Vector3.UP, STEP_CONCRETE, z, z, z, z)
		if prev_y > -999.0 and absf(yt - prev_y) > 0.02:
			var lo := minf(yt, prev_y)
			var hi := maxf(yt, prev_y)
			var face := Vector3(-dir.x, 0.0, -dir.y) if yt > prev_y else Vector3(dir.x, 0.0, dir.y)
			s.quad(Vector3(a.x, lo, a.z), Vector3(c.x, lo, c.z), Vector3(c.x, hi, c.z), Vector3(a.x, hi, a.z), face, STEP_RISER, z, z, z, z)
		prev_y = yt
