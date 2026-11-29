class_name PlacesManager
extends Node3D
## Floating name tags (real OSM names) over the nearest named places: restaurants, shops, banks,
## schools, churches... Only the few closest to the player get a Label3D.

const SHOW_DIST := 60.0
const MAX_LABELS := 7
const TAG_HEIGHT := 9.0

var places: Array[Dictionary] = []      # {pos: Vector2, name, kind}
var reference: Node3D

var _labels := {}                       # place index -> Label3D
var _timer := 0.0


func setup(raw: Array) -> void:
	for p: Dictionary in raw:
		places.append({"pos": Vector2(p["x"], p["z"]), "name": String(p["n"]), "kind": String(p["k"])})


func _process(delta: float) -> void:
	if reference == null:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.35
	var ref := Vector2(reference.global_position.x, reference.global_position.z)
	var near: Array[Vector2] = []              # (distance, index)
	for i in places.size():
		var d: float = (places[i]["pos"] as Vector2).distance_to(ref)
		if d < SHOW_DIST:
			near.append(Vector2(d, i))
	near.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var keep := {}
	for k in mini(near.size(), MAX_LABELS):
		var idx := int(near[k].y)
		keep[idx] = near[k].x
		if not _labels.has(idx):
			_make_label(idx)
		(_labels[idx] as Label3D).modulate.a = clampf((SHOW_DIST - near[k].x) / 20.0, 0.0, 1.0)
	for idx: int in _labels.keys():
		if not keep.has(idx):
			(_labels[idx] as Label3D).queue_free()
			_labels.erase(idx)


func _make_label(idx: int) -> void:
	var p: Dictionary = places[idx]
	var l := Label3D.new()
	l.text = "%s\n%s" % [p["name"], MapScreen.KIND_NAME.get(p["kind"], "")]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 56
	l.outline_size = 14
	l.pixel_size = 0.014
	l.no_depth_test = true
	l.modulate = MapScreen.KIND_COLOR.get(p["kind"], Color.WHITE).lightened(0.35)
	l.position = Vector3(p["pos"].x, Terrain.height(p["pos"].x, p["pos"].y) + TAG_HEIGHT, p["pos"].y)
	add_child(l)
	_labels[idx] = l
