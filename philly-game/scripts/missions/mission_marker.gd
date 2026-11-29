class_name MissionMarker
extends Node3D
## Glowing light column with a floating letter, drawn at a world position.

var radius := 5.0
var _label := Label3D.new()
var _mesh := MeshInstance3D.new()
var _mat := StandardMaterial3D.new()
var _t := 0.0


func _init(col := Color.WHITE, text := "", r := 5.0, h := 14.0) -> void:
	radius = r
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = h
	cyl.cap_top = false
	cyl.cap_bottom = false
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(col.r, col.g, col.b, 0.32)
	cyl.material = _mat
	_mesh.mesh = cyl
	_mesh.position.y = h * 0.5
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_label.text = text
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.03
	_label.font_size = 96
	_label.outline_size = 16
	_label.modulate = col
	_label.position.y = h + (2.0 if h > 1.0 else 3.0)
	_label.no_depth_test = true
	add_child(_label)


func _process(delta: float) -> void:
	_t += delta
	var k := 1.0 + 0.07 * sin(_t * 4.0)
	_mesh.scale = Vector3(k, 1.0, k)
