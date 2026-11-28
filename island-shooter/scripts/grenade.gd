class_name Grenade
extends RigidBody3D

var fuse: float = 2.6
var _mesh: MeshInstance3D

func _ready() -> void:
	mass = 0.4
	collision_layer = 0
	collision_mask = 1 | 4 | 8
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.8
	physics_material_override = pm
	continuous_cd = true
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.12
	cs.shape = sh
	add_child(cs)
	_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.1
	sm.height = 0.2
	sm.radial_segments = 8
	sm.rings = 4
	_mesh.mesh = sm
	_mesh.material_override = MeshLib.mat(Color(0.2, 0.28, 0.15), 0.5)
	add_child(_mesh)

func _physics_process(delta: float) -> void:
	fuse -= delta
	var wl: float = Game.world.water_level_at(global_position.x, global_position.z)
	if global_position.y < wl - 0.1:
		linear_velocity *= 0.85
		if fuse <= 0.0:
			Fx.splash(Vector3(global_position.x, wl, global_position.z))
			queue_free()
			return
	if fuse <= 0.0:
		Game.explosion_damage(global_position, 9.0, 150.0, "grenade")
		queue_free()
