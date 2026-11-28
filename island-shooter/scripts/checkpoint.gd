class_name Checkpoint
extends Area3D
## Save point: touch it to store progress. The flag turns green once used.

var cp_id: String = ""
var _flag: MeshInstance3D
var used: bool = false

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 3.0
	sh.height = 4.0
	cs.shape = sh
	cs.position.y = 1.5
	add_child(cs)
	MeshLib.cyl_node(self, Vector3(0, 1.5, 0), 0.06, 3.0, Color(0.85, 0.85, 0.85), false)
	_flag = MeshLib.box_node(self, Vector3(0.45, 2.7, 0), Vector3(0.9, 0.5, 0.04), Color(1.0, 0.7, 0.1), false) as MeshInstance3D
	_flag.material_override = MeshLib.mat(Color(1.0, 0.7, 0.1), 0.6, true)
	body_entered.connect(_on_body)

func _on_body(b: Node3D) -> void:
	if not (b is Player) or used:
		return
	used = true
	_flag.material_override = MeshLib.mat(Color(0.2, 0.9, 0.4), 0.6, true)
	Game.checkpoint_reached.emit(cp_id, global_position)
