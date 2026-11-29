class_name RouteLine
extends MeshInstance3D
## Glowing ribbon painted on the road along the GPS route ahead of the player.

const WIDTH := 1.5
const Y := 0.31
const STEP := 4.0

var _mat := StandardMaterial3D.new()
var _t := 0.0


func _init() -> void:
	name = "RouteLine"
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.vertex_color_use_as_albedo = true
	_mat.albedo_color = Color(1, 1, 1, 0.6)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true


func _process(delta: float) -> void:
	_t += delta
	_mat.albedo_color.a = 0.5 + 0.2 * sin(_t * 4.0)


func clear() -> void:
	mesh = null


## `points`: route polyline in world xz; `zs` (optional, same size): road height on bridges / in tunnels,
## NAN where the route follows the ground. The ribbon is resampled every STEP metres so it hugs the hills.
func show_route(points: PackedVector2Array, zs := PackedFloat32Array()) -> void:
	if points.size() < 2:
		mesh = null
		return
	var has_z := zs.size() == points.size()
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var n := PackedVector3Array()
	var col := Color(0.2, 0.85, 1.0)
	for i in points.size() - 1:
		var d := points[i + 1] - points[i]
		var seg_len := d.length()
		if seg_len < 0.05:
			continue
		var side := Vector2(-d.y, d.x).normalized() * WIDTH * 0.5
		var steps := maxi(int(ceil(seg_len / STEP)), 1)
		for k in steps:
			var t0 := float(k) / float(steps)
			var t1 := float(k + 1) / float(steps)
			var q0 := points[i].lerp(points[i + 1], t0)
			var q1 := points[i].lerp(points[i + 1], t1)
			var y0 := Terrain.height(q0.x, q0.y) + Y
			var y1 := Terrain.height(q1.x, q1.y) + Y
			if has_z and is_finite(zs[i]) and is_finite(zs[i + 1]):
				y0 = lerpf(zs[i], zs[i + 1], t0) + Y
				y1 = lerpf(zs[i], zs[i + 1], t1) + Y
			var a0 := Vector3(q0.x - side.x, y0, q0.y - side.y)
			var b0 := Vector3(q0.x + side.x, y0, q0.y + side.y)
			var a1 := Vector3(q1.x - side.x, y1, q1.y - side.y)
			var b1 := Vector3(q1.x + side.x, y1, q1.y + side.y)
			for p: Vector3 in [a0, b0, b1, a0, b1, a1]:
				v.append(p)
				c.append(col)
				n.append(Vector3.UP)
	if v.is_empty():
		mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, _mat)
	mesh = m
