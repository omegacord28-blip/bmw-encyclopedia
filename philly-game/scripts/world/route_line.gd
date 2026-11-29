class_name RouteLine
extends MeshInstance3D
## Glowing ribbon painted on the road along the GPS route ahead of the player.

const WIDTH := 1.5
const Y := 0.31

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


## `points`: route polyline in world xz.
func show_route(points: PackedVector2Array) -> void:
	if points.size() < 2:
		mesh = null
		return
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var n := PackedVector3Array()
	var col := Color(0.2, 0.85, 1.0)
	for i in points.size() - 1:
		var d := points[i + 1] - points[i]
		if d.length() < 0.05:
			continue
		var side := Vector2(-d.y, d.x).normalized() * WIDTH * 0.5
		var a0 := points[i] - side
		var b0 := points[i] + side
		var a1 := points[i + 1] - side
		var b1 := points[i + 1] + side
		for p: Vector2 in [a0, b0, b1, a0, b1, a1]:
			v.append(Vector3(p.x, Y, p.y))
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
