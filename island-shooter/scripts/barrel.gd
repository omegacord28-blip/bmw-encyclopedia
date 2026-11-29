class_name ExplosiveBarrel
extends StaticBody3D

var hp: float = 30.0
var _gone: bool = false

func _ready() -> void:
	collision_layer = 1
	add_to_group("damageable")
	MeshLib.cyl_node(self, Vector3(0, 0.55, 0), 0.36, 1.1, Color(0.75, 0.12, 0.08), false)
	MeshLib.cyl_node(self, Vector3(0, 0.55, 0), 0.375, 0.12, Color(0.95, 0.85, 0.2), false)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.38
	sh.height = 1.1
	cs.shape = sh
	cs.position.y = 0.55
	add_child(cs)

func take_hit(dmg: float, _p: Vector3, _d: Vector3, _h: bool, src: String) -> int:
	if _gone:
		return 0
	hp -= dmg
	if hp <= 0.0:
		_gone = true
		remove_from_group("damageable")
		if src == "barrel" or src == "grenade":
			get_tree().create_timer(randf_range(0.12, 0.35)).timeout.connect(_explode)
		else:
			_explode()
		return 2
	return 1

func _explode() -> void:
	Game.ach_event("barrel")
	if not is_inside_tree():
		return
	Game.explosion_damage(global_position + Vector3(0, 0.6, 0), 7.5, 130.0, "barrel")
	queue_free()
