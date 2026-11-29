class_name PoliceHeli
extends Node3D
## Police helicopter (4-5 stars). It flies in from a distance, then circles the target at ALTITUDE m above
## the ground near it, lights it with a searchlight and keeps the wanted level alive: PoliceManager treats
## the target as seen while `sees` is true. `sees` needs a clear line from the helicopter to the target
## (a ray against the world layer), so tunnels, bridge decks, buildings and hills hide you from it.
## When the wanted level drops it climbs away and removes itself (`done`).

const ALTITUDE := 36.0
const ORBIT_R := 30.0
const SPEED := 38.0
const SIGHT_RANGE := 340.0
const BODY := Color(0.07, 0.09, 0.16)

static var audio := true          # tests may switch the rotor sound off

var target: Node3D
var sees := false
var leaving := false
var done := false
var age := 0.0

var _rotor := Node3D.new()
var _tail_rotor := Node3D.new()
var _light := SpotLight3D.new()
var _beam := MeshInstance3D.new()
var _strobe: Array[MeshInstance3D] = []
var _strobe_mats: Array[StandardMaterial3D] = []
var _snd := AudioStreamPlayer3D.new()
var _angle := randf() * TAU
var _vel := Vector3.ZERO
var _away := 0.0
var _sight_t := 0.0
var _leave_time := 0.0


func _init() -> void:
	name = "PoliceHeli"
	CarModel.add_box(self, Vector3(2.0, 1.7, 4.4), Vector3.ZERO, BODY)
	CarModel.add_box(self, Vector3(1.7, 1.0, 1.5), Vector3(0.0, 0.15, -2.25), CarModel.GLASS)
	CarModel.add_box(self, Vector3(0.55, 0.55, 5.0), Vector3(0.0, 0.4, 4.6), BODY)
	CarModel.add_box(self, Vector3(0.18, 1.4, 0.8), Vector3(0.0, 1.0, 6.9), BODY)
	CarModel.add_box(self, Vector3(0.9, 0.12, 0.5), Vector3(0.0, 1.0, 1.6), Color(0.15, 0.15, 0.17))
	for side in [-1.0, 1.0]:
		CarModel.add_box(self, Vector3(0.12, 0.12, 3.8), Vector3(side * 1.05, -1.2, 0.2), Color(0.15, 0.15, 0.17))
		CarModel.add_box(self, Vector3(0.1, 0.5, 0.1), Vector3(side * 0.95, -0.9, -0.9), Color(0.15, 0.15, 0.17))
		CarModel.add_box(self, Vector3(0.1, 0.5, 0.1), Vector3(side * 0.95, -0.9, 1.2), Color(0.15, 0.15, 0.17))
	# main rotor: two crossed blades spinning about the mast
	_rotor.position = Vector3(0.0, 1.25, 0.2)
	add_child(_rotor)
	CarModel.add_box(_rotor, Vector3(9.2, 0.05, 0.32), Vector3.ZERO, Color(0.05, 0.05, 0.06))
	CarModel.add_box(_rotor, Vector3(0.32, 0.05, 9.2), Vector3.ZERO, Color(0.05, 0.05, 0.06))
	_tail_rotor.position = Vector3(0.25, 1.3, 6.95)
	add_child(_tail_rotor)
	CarModel.add_box(_tail_rotor, Vector3(0.05, 1.5, 0.12), Vector3.ZERO, Color(0.05, 0.05, 0.06))
	# red / blue strobes under the belly
	for k in 2:
		var mi := CarModel.add_box(self, Vector3(0.35, 0.16, 0.35), Vector3(-0.5 + k * 1.0, -0.95, -0.6), Color(0.1, 0.1, 0.12))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.1, 0.05) if k == 0 else Color(0.15, 0.35, 1.0)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 3.0
		_strobe.append(mi)
		_strobe_mats.append(mat)
	# navigation lights: white on the tail fin, red on the nose
	for nav in [[Vector3(0.0, 1.75, 7.0), Color(1, 1, 1)], [Vector3(0.0, 0.2, -3.05), Color(1, 0.1, 0.05)]]:
		var lamp := CarModel.add_box(self, Vector3(0.22, 0.22, 0.22), nav[0], nav[1], true)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# searchlight + a faint visible cone of light
	var cone := CylinderMesh.new()
	cone.top_radius = 6.0
	cone.bottom_radius = 0.2
	cone.height = 1.0
	cone.radial_segments = 14
	cone.rings = 1
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam_mat.albedo_color = Color(1.0, 0.95, 0.8, 0.06)
	cone.material = beam_mat
	_beam.mesh = cone
	_beam.top_level = true
	_beam.visible = false
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	_light.position = Vector3(0.0, -0.9, -1.2)
	_light.spot_range = 150.0
	_light.spot_angle = 13.0
	_light.light_energy = 7.0
	_light.light_color = Color(1.0, 0.97, 0.88)
	_light.visible = false
	add_child(_light)
	_snd.stream = AudioGenerator.synth_rotor()
	_snd.unit_size = 40.0
	_snd.max_distance = 800.0
	_snd.volume_db = -2.0
	add_child(_snd)


func _ready() -> void:
	if audio:
		_snd.play()


func pos2() -> Vector2:
	return Vector2(global_position.x, global_position.z)


## Fly away; the node frees itself soon after.
func leave() -> void:
	if leaving:
		return
	leaving = true
	sees = false
	_light.visible = false
	_beam.visible = false
	var d := Vector2(global_position.x, global_position.z) - (Vector2(target.global_position.x, target.global_position.z) if target != null else Vector2.ZERO)
	_away = atan2(d.x, d.y) if d.length() > 1.0 else randf() * TAU


func _physics_process(delta: float) -> void:
	age += delta
	_rotor.rotation.y += 38.0 * delta
	_tail_rotor.rotation.x += 55.0 * delta
	var blink := fmod(age * 3.0, 1.0) < 0.5
	(_strobe[0] as MeshInstance3D).material_override = _strobe_mats[0] if blink else null
	(_strobe[1] as MeshInstance3D).material_override = _strobe_mats[1] if not blink else null
	if leaving:
		_vel = _vel.lerp(Vector3(sin(_away), 0.3, cos(_away)) * SPEED, 1.0 - exp(-0.8 * delta))
		global_position += _vel * delta
		_snd.volume_db = maxf(_snd.volume_db - 6.0 * delta, -30.0)
		_leave_time += delta
		if _leave_time > 9.0:
			done = true
		return
	if target == null:
		return
	var tp := target.global_position
	_angle += 0.28 * delta
	var want_xz := Vector2(tp.x, tp.z) + Vector2(cos(_angle), sin(_angle)) * ORBIT_R
	var level := maxf(Terrain.height(want_xz.x, want_xz.y), tp.y)
	var want := Vector3(want_xz.x, level + ALTITUDE, want_xz.y)
	var to := want - global_position
	var spd := minf(SPEED, to.length() * 0.6 + 2.0)
	_vel = _vel.lerp(to.normalized() * spd, 1.0 - exp(-1.2 * delta))
	global_position += _vel * delta
	var f := Vector2(tp.x - global_position.x, tp.z - global_position.z)
	if f.length() > 1.0:
		rotation.y = lerp_angle(rotation.y, atan2(-f.x, -f.y), 1.0 - exp(-2.0 * delta))
	# bank a little into the turn
	rotation.z = lerpf(rotation.z, clampf(-_vel.x * 0.01, -0.2, 0.2), 1.0 - exp(-2.0 * delta))
	_sight_t -= delta
	if _sight_t <= 0.0:
		_sight_t = 0.2
		_check_sight(tp)
	_light.visible = sees
	_beam.visible = sees
	if sees:
		_light.look_at(tp + Vector3.UP, Vector3.UP)
		_point_beam(tp + Vector3.UP)


## The cone of light runs from the searchlight to the target (mesh Y axis = the beam, wide end at the target).
func _point_beam(to: Vector3) -> void:
	var from := _light.global_position
	var d := to - from
	var len := d.length()
	if len < 1.0:
		return
	var dir := d / len
	var x := dir.cross(Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD).normalized()
	var z := x.cross(dir)
	_beam.global_transform = Transform3D(Basis(x, dir * len, z), from + d * 0.5)


## A clear line to the target within SIGHT_RANGE (world layer only: cars and people do not block it).
func _check_sight(tp: Vector3) -> void:
	var from := global_position + Vector3(0.0, -0.9, 0.0)
	var to := tp + Vector3(0.0, 1.0, 0.0)
	if from.distance_to(to) > SIGHT_RANGE:
		sees = false
		return
	var q := PhysicsRayQueryParameters3D.create(from, to, CarModel.LAYER_WORLD)
	sees = get_world_3d().direct_space_state.intersect_ray(q).is_empty()
