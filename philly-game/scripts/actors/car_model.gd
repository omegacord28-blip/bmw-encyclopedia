class_name CarModel
extends RefCounted
## Shared car visuals and dimensions (player cars, NPC traffic, police). Nose is -Z.

enum { SEDAN, HATCH, SUV, PICKUP, VAN, TAXI, POLICE }

## Physics layers: 1 = ground and buildings, 2 = vehicles, 3 (value 4) = the player.
## A ray with mask LAYER_WORLD sees walls but looks through cars.
const LAYER_WORLD := 1
const LAYER_VEHICLES := 2
const LAYER_PLAYER := 4

const PALETTE := [
	Color(0.12, 0.28, 0.65), Color(0.75, 0.12, 0.12), Color(0.85, 0.85, 0.85),
	Color(0.12, 0.12, 0.14), Color(0.55, 0.55, 0.6), Color(0.2, 0.42, 0.3),
	Color(0.45, 0.08, 0.1), Color(0.75, 0.72, 0.65), Color(0.25, 0.3, 0.38),
	Color(0.9, 0.45, 0.1),
]
const TAXI_YELLOW := Color(0.95, 0.75, 0.1)
const GLASS := Color(0.32, 0.42, 0.52)
const HEADLIGHT := Color(1.0, 0.97, 0.8)
const TAILLIGHT := Color(0.75, 0.05, 0.05)
const TYPE_NAMES := ["Седан", "Хетчбек", "Позашляховик", "Пікап", "Фургон", "Таксі", "Поліція"]

## [width, body height, length, wheel z, mass]
const DIMS := {
	SEDAN: [1.85, 0.62, 4.6, 1.42, 1350.0],
	HATCH: [1.75, 0.62, 3.95, 1.25, 1150.0],
	SUV: [1.95, 0.85, 4.75, 1.48, 1900.0],
	PICKUP: [2.0, 0.8, 5.4, 1.75, 2000.0],
	VAN: [1.98, 1.85, 5.1, 1.6, 2200.0],
	TAXI: [1.85, 0.62, 4.6, 1.42, 1350.0],
	POLICE: [1.9, 0.64, 4.85, 1.5, 1600.0],
}


static func random_type(rng: RandomNumberGenerator) -> int:
	var r := rng.randf()
	if r < 0.34: return SEDAN
	if r < 0.52: return HATCH
	if r < 0.74: return SUV
	if r < 0.85: return PICKUP
	if r < 0.93: return VAN
	return TAXI


static func random_color(rng: RandomNumberGenerator, type: int) -> Color:
	if type == TAXI:
		return TAXI_YELLOW
	if type == POLICE:
		return Color(0.06, 0.07, 0.1)
	return PALETTE[rng.randi() % PALETTE.size()]


static func width(type: int) -> float: return DIMS[type][0]
static func length(type: int) -> float: return DIMS[type][2]
static func wheel_z(type: int) -> float: return DIMS[type][3]
static func mass(type: int) -> float: return DIMS[type][4]


## Collision box covering body + cabin.
static func add_collision(parent: CollisionObject3D, type: int) -> void:
	var d: Array = DIMS[type]
	var top := 1.95 if type == VAN else (1.75 if type in [SUV, PICKUP] else 1.42)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(d[0], top - 0.25, d[2])
	cs.shape = box
	cs.position = Vector3(0.0, 0.25 + (top - 0.25) * 0.5, 0.0)
	parent.add_child(cs)


static func _mat(col: Color, rough := 0.5, emit := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	if col.r + col.g + col.b > 0.6 and not emit:
		mat.metallic = 0.25
	if emit:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 1.5
	return mat


static func add_box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, emit := false) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	m.material = _mat(col, 0.35 if col == GLASS else 0.55, emit)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	parent.add_child(mi)
	return mi


## The boxes a car body is made of: [{size, pos, col, emit, body}]. `body` boxes carry the paint colour
## `col`; the rest (glass, lights, bumpers, trim) have fixed colours.
static func body_boxes(type: int, col: Color) -> Array:
	var out := []
	var d: Array = DIMS[type]
	var w: float = d[0]
	var h: float = d[1]
	var l: float = d[2]
	var dark := Color(0.08, 0.08, 0.09)
	var put := func(size: Vector3, pos: Vector3, c: Color, emit := false, is_body := false) -> void:
		out.append({"size": size, "pos": pos, "col": c, "emit": emit, "body": is_body})
	match type:
		VAN:
			put.call(Vector3(w, h, l - 0.6), Vector3(0, 0.3 + h * 0.5, 0.3), col, false, true)
			put.call(Vector3(w, 0.75, 0.75), Vector3(0, 0.68, -l * 0.5 + 0.38), col, false, true)
			put.call(Vector3(w - 0.12, 0.7, 0.08), Vector3(0, 1.45, -l * 0.5 + 0.62), GLASS)
			put.call(Vector3(w + 0.02, 0.45, 1.0), Vector3(0, 1.55, -l * 0.5 + 1.25), GLASS)
		PICKUP:
			put.call(Vector3(w, h, l), Vector3(0, 0.3 + h * 0.5, 0), col, false, true)
			put.call(Vector3(w - 0.1, 0.7, 1.9), Vector3(0, 0.3 + h + 0.35, -0.55), col, false, true)
			put.call(Vector3(w - 0.06, 0.48, 1.7), Vector3(0, 0.3 + h + 0.38, -0.55), GLASS)
			put.call(Vector3(w - 0.3, 0.05, 2.1), Vector3(0, 0.3 + h + 0.01, 1.45), dark)
			for sx in [-1.0, 1.0]:
				put.call(Vector3(0.08, 0.38, 2.2), Vector3(sx * (w * 0.5 - 0.04), 0.3 + h + 0.19, 1.45), col, false, true)
			put.call(Vector3(w, 0.38, 0.08), Vector3(0, 0.3 + h + 0.19, l * 0.5 - 0.04), col, false, true)
		_:
			var cab_l := l * 0.47
			var cab_z := 0.15
			var cab_h := 0.55
			if type == HATCH:
				cab_l = l * 0.55
				cab_z = 0.45
			elif type == SUV:
				cab_l = l * 0.62
				cab_z = 0.4
				cab_h = 0.68
			put.call(Vector3(w, h, l), Vector3(0, 0.3 + h * 0.5, 0), col, false, true)
			var roof_col := col
			var roof_body := true
			if type == POLICE:
				put.call(Vector3(w + 0.02, h * 0.62, l * 0.42), Vector3(0, 0.3 + h * 0.55, 0.1), Color(0.95, 0.95, 0.95))
				roof_col = Color(0.95, 0.95, 0.95)
				roof_body = false
			put.call(Vector3(w - 0.2, cab_h, cab_l), Vector3(0, 0.3 + h + cab_h * 0.5, cab_z), roof_col, false, roof_body)
			put.call(Vector3(w - 0.16, cab_h - 0.14, cab_l - 0.2), Vector3(0, 0.3 + h + cab_h * 0.5, cab_z), GLASS)
			if type == TAXI:
				put.call(Vector3(0.75, 0.22, 0.3), Vector3(0, 0.3 + h + cab_h + 0.11, cab_z), Color(1, 1, 0.85), true)
	put.call(Vector3(0.38, 0.12, 0.06), Vector3(-w * 0.5 + 0.3, 0.3 + h * 0.6, -l * 0.5 - 0.01), HEADLIGHT, true)
	put.call(Vector3(0.38, 0.12, 0.06), Vector3(w * 0.5 - 0.3, 0.3 + h * 0.6, -l * 0.5 - 0.01), HEADLIGHT, true)
	put.call(Vector3(0.34, 0.12, 0.06), Vector3(-w * 0.5 + 0.28, 0.3 + h * 0.6, l * 0.5 + 0.01), TAILLIGHT, true)
	put.call(Vector3(0.34, 0.12, 0.06), Vector3(w * 0.5 - 0.28, 0.3 + h * 0.6, l * 0.5 + 0.01), TAILLIGHT, true)
	put.call(Vector3(w + 0.04, 0.16, 0.12), Vector3(0, 0.36, -l * 0.5), dark)
	put.call(Vector3(w + 0.04, 0.16, 0.12), Vector3(0, 0.36, l * 0.5), dark)
	return out


## Builds the body. Returns the police light bar node ([red, blue] meshes in its
## meta "lamps"), or null for other types.
static func add_body(parent: Node3D, col: Color, type := SEDAN) -> Node3D:
	var d: Array = DIMS[type]
	var h: float = d[1]
	for b: Dictionary in body_boxes(type, col):
		add_box(parent, b["size"], b["pos"], b["col"], b["emit"])
	if type != POLICE:
		return null
	var dark := Color(0.08, 0.08, 0.09)
	var bar := Node3D.new()
	bar.position = Vector3(0, 0.3 + h + 0.55 + 0.08, 0.15)
	parent.add_child(bar)
	add_box(bar, Vector3(1.2, 0.1, 0.26), Vector3.ZERO, dark)
	var red := add_box(bar, Vector3(0.52, 0.12, 0.24), Vector3(-0.32, 0.08, 0), Color(0.35, 0.02, 0.02))
	var blue := add_box(bar, Vector3(0.52, 0.12, 0.24), Vector3(0.32, 0.08, 0), Color(0.02, 0.05, 0.35))
	bar.set_meta("lamps", [red, blue, _mat(Color(1.0, 0.08, 0.05), 0.5, true), _mat(Color(0.1, 0.3, 1.0), 0.5, true)])
	return bar


# ------------------------------------------------------------------ parked cars
## Trim colours of the shared parked-car mesh live in a tiny palette texture (u = index), so the
## MultiMesh instance colour only tints the paint.
const TRIM := {"glass": 0, "tire": 1, "head": 2, "tail": 3, "dark": 4}
const TRIM_COLORS := [Color(0.32, 0.42, 0.52), Color(0.05, 0.05, 0.05), Color(1.0, 0.97, 0.8), Color(0.75, 0.05, 0.05), Color(0.08, 0.08, 0.09)]
static var _parked_mesh: ArrayMesh
static var _trim_texture: ImageTexture


static func trim_texture() -> ImageTexture:
	if _trim_texture == null:
		var bytes := PackedByteArray()
		for i in 8:
			var c: Color = TRIM_COLORS[mini(i, TRIM_COLORS.size() - 1)]
			bytes.append(int(c.r * 255.0))
			bytes.append(int(c.g * 255.0))
			bytes.append(int(c.b * 255.0))
		_trim_texture = ImageTexture.create_from_image(Image.create_from_data(8, 1, false, Image.FORMAT_RGB8, bytes))
	return _trim_texture


static func _trim_index(c: Color) -> int:
	if c.is_equal_approx(GLASS):
		return 0
	if c.is_equal_approx(HEADLIGHT):
		return 2
	if c.is_equal_approx(TAILLIGHT):
		return 3
	return 4


static func _emit_box(st: SurfaceTool, size: Vector3, pos: Vector3, col: Color, uv: Vector2) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var c := [Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)]
	for f: Array in [[3, 2, 6, 7, Vector3.UP], [0, 1, 5, 4, Vector3.DOWN], [0, 1, 2, 3, Vector3.FORWARD],
			[4, 5, 6, 7, Vector3.BACK], [0, 4, 7, 3, Vector3.LEFT], [1, 5, 6, 2, Vector3.RIGHT]]:
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(f[4])
			st.set_color(col)
			st.set_uv(uv)
			st.add_vertex(c[f[k]] + pos)


## One generic car (sedan proportions): surface 0 = paint (white, tinted per instance), surface 1 = trim.
static func parked_mesh() -> ArrayMesh:
	if _parked_mesh != null:
		return _parked_mesh
	var body := SurfaceTool.new()
	var trim := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b: Dictionary in body_boxes(SEDAN, Color.WHITE):
		if b["body"]:
			_emit_box(body, b["size"], b["pos"], Color.WHITE, Vector2.ZERO)
		else:
			_emit_box(trim, b["size"], b["pos"], Color.WHITE, Vector2((_trim_index(b["col"]) + 0.5) / 8.0, 0.5))
	var wx := width(SEDAN) * 0.5 - 0.02
	for x in [-wx, wx]:
		for z in [-wheel_z(SEDAN), wheel_z(SEDAN)]:
			_emit_box(trim, Vector3(0.25, 0.7, 0.7), Vector3(x, 0.2, z), Color.WHITE, Vector2(1.5 / 8.0, 0.5))
	_parked_mesh = body.commit()
	trim.commit(_parked_mesh)
	return _parked_mesh


## Flash a police light bar (phase 0..1 alternates red / blue). `on` false = dark.
static func flash_bar(bar: Node3D, phase: float, on: bool) -> void:
	if bar == null:
		return
	var lamps: Array = bar.get_meta("lamps")
	var red_on := on and fmod(phase, 1.0) < 0.5
	var blue_on := on and not red_on
	(lamps[0] as MeshInstance3D).material_override = lamps[2] if red_on else null
	(lamps[1] as MeshInstance3D).material_override = lamps[3] if blue_on else null


static func wheel_mesh() -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 0.35
	cyl.height = 0.25
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.05, 0.05)
	cyl.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.rotation_degrees.z = 90.0
	return mi


static func add_static_wheels(parent: Node3D, type := SEDAN) -> void:
	var wx := width(type) * 0.5 - 0.02
	for x in [-wx, wx]:
		for z in [-wheel_z(type), wheel_z(type)]:
			var w := wheel_mesh()
			w.position = Vector3(x, 0.2, z)
			parent.add_child(w)
