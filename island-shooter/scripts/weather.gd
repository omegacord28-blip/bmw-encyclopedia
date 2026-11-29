class_name Weather
extends Node3D
## Occasional rain: darker sky, denser fog, rain streaks around the camera, shorter enemy sight.

var world: IslandWorld
var rain: float = 0.0
var _target: float = 0.0
var _timer: float = 200.0
var _drops: CPUParticles3D

func setup(w: IslandWorld) -> void:
	world = w
	_drops = CPUParticles3D.new()
	_drops.amount = 380
	_drops.lifetime = 0.9
	_drops.local_coords = false
	_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_drops.emission_box_extents = Vector3(18, 0.5, 18)
	_drops.direction = Vector3(0.1, -1, 0)
	_drops.spread = 3.0
	_drops.initial_velocity_min = 22.0
	_drops.initial_velocity_max = 28.0
	_drops.gravity = Vector3(0, -8, 0)
	_drops.particle_flag_align_y = true
	var bm := BoxMesh.new()
	bm.size = Vector3(0.012, 0.45, 0.012)
	_drops.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.86, 0.95, 0.45)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drops.material_override = m
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.emitting = false
	add_child(_drops)

func _process(delta: float) -> void:
	if not Game.weather:
		_target = 0.0
	else:
		_timer -= delta
		if _timer <= 0.0:
			if _target > 0.5:
				_target = 0.0
				_timer = randf_range(240.0, 420.0)
			else:
				_target = 1.0
				_timer = randf_range(70.0, 130.0)
				if Game.hud:
					Game.hud.message("Починається дощ — видимість погіршилась.", 3.0)
	rain = move_toward(rain, _target, delta / 12.0)
	world.rain = rain
	var cam := get_viewport().get_camera_3d()
	if cam:
		_drops.global_position = cam.global_position + Vector3(0, 12, 0)
	var p := Game.player as Player
	_drops.emitting = rain > 0.08 and not (p != null and p.underwater)
	Sfx.set_rain(rain if not (p != null and p.underwater) else 0.0)
