class_name Rocket
extends Node3D
## RPG rocket: flies straight (slight drop), explodes on contact or after 4 s.

var velocity := Vector3.ZERO
var life: float = 4.0
var exclude: Array[RID] = []
var _trail: CPUParticles3D

func _ready() -> void:
	WeaponDefs._vc(self, Vector3(0, 0, 0), 0.045, 0.45, Color(0.3, 0.33, 0.25))
	var tip := WeaponDefs._vc(self, Vector3(0, 0, -0.3), 0.07, 0.18, Color(0.35, 0.38, 0.3))
	tip.scale = Vector3(1, 1, 1)
	var glow := WeaponDefs._vc(self, Vector3(0, 0, 0.26), 0.035, 0.06, Color(1.0, 0.6, 0.2))
	glow.material_override = MeshLib.mat(Color(1.0, 0.6, 0.2), 0.5, true)
	_trail = CPUParticles3D.new()
	_trail.amount = 40
	_trail.lifetime = 0.9
	_trail.local_coords = false
	_trail.direction = Vector3(0, 0.3, 1)
	_trail.spread = 25.0
	_trail.initial_velocity_min = 0.3
	_trail.initial_velocity_max = 1.0
	_trail.gravity = Vector3(0, 0.6, 0)
	_trail.scale_amount_min = 1.0
	_trail.scale_amount_max = 2.5
	var sm := SphereMesh.new()
	sm.radius = 0.1
	sm.height = 0.2
	sm.radial_segments = 6
	sm.rings = 3
	_trail.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.75, 0.72, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail.material_override = m
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.position = Vector3(0, 0, 0.3)
	add_child(_trail)

func _physics_process(delta: float) -> void:
	life -= delta
	velocity.y -= 2.0 * delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4 | 8, exclude)
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	var w := Game.world as IslandWorld
	if not res.is_empty():
		_boom(res["position"])
		return
	# proximity fuse against helicopters
	for h in get_tree().get_nodes_in_group("enemy_boats"):
		if h is Helicopter and (h as Node3D).global_position.distance_to(to) < 5.0:
			_boom(to)
			return
	if to.y < w.water_level_at(to.x, to.z):
		Fx.splash(to)
		_boom(to)
		return
	global_position = to
	if velocity.length() > 0.1:
		look_at(to + velocity, Vector3.UP if absf(velocity.normalized().y) < 0.98 else Vector3.RIGHT)
	if life <= 0.0:
		_boom(global_position)

func _boom(at: Vector3) -> void:
	Game.explosion_damage(at, 6.5, 170.0, "rocket")
	queue_free()
