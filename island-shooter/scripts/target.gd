class_name TargetDummy
extends StaticBody3D
## Training target on the beach: shows damage numbers, never breaks.

var _flash: float = 0.0
var _board: MeshInstance3D

func _ready() -> void:
	collision_layer = 1
	WeaponDefs._vb(self, Vector3(0, 0.9, 0), Vector3(0.12, 1.8, 0.12), Color(0.4, 0.28, 0.16))
	_board = WeaponDefs._vb(self, Vector3(0, 1.55, 0.05), Vector3(0.9, 0.9, 0.06), Color(0.92, 0.9, 0.85))
	WeaponDefs._vb(self, Vector3(0, 1.55, 0.09), Vector3(0.55, 0.55, 0.02), Color(0.85, 0.15, 0.12))
	WeaponDefs._vb(self, Vector3(0, 1.55, 0.1), Vector3(0.2, 0.2, 0.02), Color(0.95, 0.95, 0.9))
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.9, 1.8, 0.2)
	cs.shape = sh
	cs.position.y = 0.9
	add_child(cs)

func is_head_hit(p: Vector3) -> bool:
	return p.y - global_position.y > 1.9

func take_hit(dmg: float, hit_pos: Vector3, _dir: Vector3, headshot: bool, _src: String) -> int:
	Fx.damage_number(hit_pos + Vector3(0, 0.3, 0), str(int(dmg)), Color(1, 0.4, 0.3) if headshot else Color(1, 1, 1))
	_flash = 0.15
	_board.material_override = MeshLib.mat(Color(1.0, 0.5, 0.4))
	get_tree().create_timer(0.15).timeout.connect(func(): if is_instance_valid(_board): _board.material_override = MeshLib.mat(Color(0.92, 0.9, 0.85)))
	return 1
