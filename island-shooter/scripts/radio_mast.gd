class_name RadioMast
extends StaticBody3D
## Optional objective: destroy the radio masts in the camps to cut the base's communications.

var site: String = ""
var hp: float = 160.0
var _gone: bool = false

func _ready() -> void:
	collision_layer = 1
	add_to_group("damageable")
	var steel := Color(0.55, 0.57, 0.6)
	MeshLib.cyl_node(self, Vector3(0, 5.5, 0), 0.18, 11.0, steel, false)
	for i in 4:
		MeshLib.cyl_node(self, Vector3(0, 2.0 + i * 2.6, 0), 0.22, 0.7, Color(0.85, 0.15, 0.1) if i % 2 == 0 else Color(0.95, 0.95, 0.95), false)
	MeshLib.box_node(self, Vector3(0.5, 9.5, 0), Vector3(1.1, 0.08, 0.5), steel, false)
	var beacon := MeshLib.cyl_node(self, Vector3(0, 11.2, 0), 0.14, 0.3, Color(1, 0.1, 0.1), false) as MeshInstance3D
	beacon.material_override = MeshLib.mat(Color(1, 0.1, 0.1), 0.5, true)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.4
	sh.height = 11.0
	cs.shape = sh
	cs.position.y = 5.5
	add_child(cs)

func take_hit(dmg: float, _p: Vector3, _d: Vector3, _h: bool, _s: String) -> int:
	if _gone:
		return 0
	hp -= dmg
	if hp <= 0.0:
		_destroy()
		return 2
	return 1

func _destroy() -> void:
	_gone = true
	remove_from_group("damageable")
	Game.collected["mast_" + site] = true
	Game.explosion_damage(global_position + Vector3(0, 1.0, 0), 5.0, 50.0, "mast")
	Game.earn(100, "мачта")
	Game.mission_event.emit("mast_destroyed")
	queue_free()
