class_name Fx
extends RefCounted
## Short-lived visual effects. Everything frees itself.

static func _later(node: Node, t: float) -> void:
	Game.main.get_tree().create_timer(t).timeout.connect(node.queue_free)

static func tracer(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < 1.5:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.03, length)
	mi.mesh = bm
	mi.material_override = MeshLib.mat(Color(1.0, 0.85, 0.45), 1.0, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Game.main.add_child(mi)
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	mi.look_at_from_position(a.lerp(b, 0.5), b, up)
	_later(mi, 0.05)

static func _burst(pos: Vector3, dir: Vector3, color: Color, amount: int, speed_min: float, speed_max: float, spread: float, size: float, life: float, grav: float = -9.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 1.0
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.gravity = Vector3(0, grav, 0)
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 4
	m.rings = 2
	p.mesh = m
	p.material_override = MeshLib.mat(color, 1.0, true)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Game.main.add_child(p)
	p.global_position = pos
	p.emitting = true
	_later(p, life + 0.4)

static func impact(pos: Vector3, normal: Vector3, kind: String = "dirt") -> void:
	match kind:
		"blood": _burst(pos, normal, Color(0.7, 0.05, 0.05), 7, 1.5, 4.0, 60.0, 0.045, 0.5)
		"water": splash(pos)
		"metal": _burst(pos, normal, Color(1.0, 0.8, 0.3), 6, 3.0, 7.0, 45.0, 0.03, 0.3)
		_: _burst(pos, normal, Color(0.65, 0.55, 0.38), 6, 1.5, 4.0, 55.0, 0.05, 0.5)

static func splash(pos: Vector3) -> void:
	_burst(pos, Vector3.UP, Color(0.85, 0.95, 1.0), 14, 3.0, 6.0, 28.0, 0.07, 0.8)

static func damage_number(pos: Vector3, text: String, color: Color = Color(1, 1, 1)) -> void:
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.007
	l.font_size = 48
	l.outline_size = 10
	Game.main.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position:y", pos.y + 1.0, 0.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)

static func explosion(pos: Vector3, radius: float) -> void:
	var fb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 10
	sm.rings = 6
	fb.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.15, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.1)
	mat.emission_energy_multiplier = 3.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb.material_override = mat
	fb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Game.main.add_child(fb)
	fb.global_position = pos
	fb.scale = Vector3.ONE * 0.3
	var tw := fb.create_tween()
	tw.set_parallel(true)
	tw.tween_property(fb, "scale", Vector3.ONE * radius * 0.55, 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(fb.queue_free)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 6.0
	light.omni_range = radius * 3.0
	Game.main.add_child(light)
	light.global_position = pos + Vector3(0, 1, 0)
	var lt := light.create_tween()
	lt.tween_property(light, "light_energy", 0.0, 0.3)
	lt.tween_callback(light.queue_free)
	_burst(pos, Vector3.UP, Color(0.25, 0.22, 0.2), 16, 3.0, 8.0, 70.0, 0.25, 1.4, -2.0)
	_burst(pos, Vector3.UP, Color(1.0, 0.7, 0.2), 20, 6.0, 13.0, 90.0, 0.07, 0.8)
	Sfx.play("explosion", pos)
	if Game.player and is_instance_valid(Game.player):
		var d: float = Game.player.global_position.distance_to(pos)
		if d < 40.0:
			Game.player.shake(0.4 * (1.0 - d / 40.0))

static var _decals: Array[Node3D] = []

static func _decal(pos: Vector3, normal: Vector3, size: float, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	mi.mesh = qm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.7
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Game.main.add_child(mi)
	var n := normal.normalized()
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.FORWARD
	mi.look_at_from_position(pos + n * 0.015, pos + n, up)
	mi.rotate_object_local(Vector3.FORWARD, randf() * TAU)
	_decals.append(mi)
	while _decals.size() > 48:
		var old: Node3D = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()

static func bullet_hole(pos: Vector3, normal: Vector3) -> void:
	_decal(pos, normal, 0.13, Color(0.08, 0.07, 0.06, 0.85))

static func blood_pool(pos: Vector3) -> void:
	_decal(pos, Vector3.UP, randf_range(0.9, 1.4), Color(0.35, 0.02, 0.02, 0.8))
