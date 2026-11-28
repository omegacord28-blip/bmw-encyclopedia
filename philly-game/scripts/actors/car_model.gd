class_name CarModel
extends RefCounted
## Shared car visuals (player car and NPC cars).

const PALETTE := [
	Color(0.12, 0.28, 0.65), Color(0.75, 0.12, 0.12), Color(0.85, 0.85, 0.85),
	Color(0.12, 0.12, 0.14), Color(0.88, 0.75, 0.15), Color(0.2, 0.5, 0.3),
	Color(0.55, 0.55, 0.6), Color(0.9, 0.45, 0.1),
]


static func add_box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> void:
	var m := BoxMesh.new()
	m.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.6
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	parent.add_child(mi)


## Body, cabin and lights (nose is -Z). Wheels are added separately.
static func add_body(parent: Node3D, col: Color) -> void:
	add_box(parent, Vector3(1.9, 0.6, 4.2), Vector3(0.0, 0.5, 0.0), col)
	add_box(parent, Vector3(1.6, 0.55, 2.1), Vector3(0.0, 1.05, 0.25), Color(0.65, 0.78, 0.9))
	add_box(parent, Vector3(1.5, 0.08, 0.1), Vector3(0.0, 0.62, -2.1), Color(1.0, 0.95, 0.7))
	add_box(parent, Vector3(1.5, 0.08, 0.1), Vector3(0.0, 0.62, 2.1), Color(0.8, 0.1, 0.1))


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


static func add_static_wheels(parent: Node3D) -> void:
	for x in [-0.95, 0.95]:
		for z in [-1.3, 1.3]:
			var w := wheel_mesh()
			w.position = Vector3(x, 0.2, z)
			parent.add_child(w)
