class_name Pickup
extends Area3D
## Collectable: health, armor, ammo, grenades or a weapon.

var kind: String = "health"
var arg: String = ""
var amount: int = 25
var pid: String = ""
var _mesh: Node3D
var _t: float = 0.0

static func spawn(pos: Vector3, p_kind: String, p_arg: String = "", p_amount: int = 25, p_id: String = "") -> Pickup:
	var p := Pickup.new()
	p.kind = p_kind
	p.arg = p_arg
	p.amount = p_amount
	p.pid = p_id
	Game.main.add_child(p)
	p.global_position = pos
	return p

func _ready() -> void:
	if pid != "" and Game.collected.has(pid):
		queue_free()
		return
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 1.3
	cs.shape = sh
	cs.position.y = 0.7
	add_child(cs)
	_mesh = Node3D.new()
	_mesh.position.y = 0.7
	add_child(_mesh)
	match kind:
		"health":
			WeaponDefs._vb(_mesh, Vector3.ZERO, Vector3(0.42, 0.3, 0.3), Color(0.92, 0.92, 0.92))
			WeaponDefs._vb(_mesh, Vector3(0, 0, 0.16), Vector3(0.28, 0.08, 0.02), Color(0.9, 0.1, 0.1))
			WeaponDefs._vb(_mesh, Vector3(0, 0, 0.16), Vector3(0.08, 0.24, 0.02), Color(0.9, 0.1, 0.1))
		"armor":
			WeaponDefs._vb(_mesh, Vector3.ZERO, Vector3(0.45, 0.5, 0.2), Color(0.15, 0.3, 0.5))
			WeaponDefs._vb(_mesh, Vector3(0, 0.05, 0.11), Vector3(0.3, 0.3, 0.02), Color(0.3, 0.55, 0.85))
		"grenade":
			var g := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.15
			sm.height = 0.3
			g.mesh = sm
			g.material_override = MeshLib.mat(Color(0.2, 0.3, 0.15))
			_mesh.add_child(g)
		"ammo":
			WeaponDefs._vb(_mesh, Vector3.ZERO, Vector3(0.45, 0.25, 0.28), Color(0.35, 0.4, 0.2))
			WeaponDefs._vb(_mesh, Vector3(0, 0.14, 0), Vector3(0.4, 0.04, 0.24), Color(0.9, 0.75, 0.2))
		"mod":
			WeaponDefs._vb(_mesh, Vector3.ZERO, Vector3(0.4, 0.22, 0.3), Color(0.15, 0.16, 0.18))
			WeaponDefs._vb(_mesh, Vector3(0, 0.12, 0), Vector3(0.3, 0.03, 0.2), Color(0.95, 0.7, 0.15))
		"weapon":
			var m := WeaponDefs.build_model(arg)
			m.rotation.y = PI / 2.0
			m.scale = Vector3.ONE * 1.3
			_mesh.add_child(m)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.45
	tm.outer_radius = 0.55
	tm.rings = 12
	tm.ring_segments = 6
	ring.mesh = tm
	var rc: Color = {"health": Color(1, 0.3, 0.3), "armor": Color(0.4, 0.6, 1), "weapon": Color(1, 0.9, 0.5), "mod": Color(1.0, 0.6, 0.1)}.get(kind, Color(0.8, 1, 0.5))
	ring.material_override = MeshLib.mat(rc, 0.5, true)
	ring.position.y = 0.08
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	body_entered.connect(_on_body)

func _process(delta: float) -> void:
	_t += delta
	_mesh.rotation.y += delta * 1.8
	_mesh.position.y = 0.75 + sin(_t * 2.5) * 0.07

func _on_body(body: Node3D) -> void:
	if not (body is Player):
		return
	var p := body as Player
	var msg := ""
	match kind:
		"health":
			if p.health >= p.max_health:
				return
			p.heal(amount)
			msg = "+%d здоров'я" % amount
		"armor":
			if p.armor >= 100.0:
				return
			p.add_armor(amount)
			msg = "+%d броні" % amount
		"grenade":
			if not p.weapons.add_grenades(amount):
				return
			msg = "+ граната"
		"ammo":
			msg = p.weapons.add_ammo_for_current(amount)
			if msg == "":
				return
		"weapon":
			msg = p.weapons.give_weapon(arg, amount)
		"mod":
			msg = p.weapons.add_mod(arg)
			if msg == "":
				return
	if pid != "":
		Game.collected[pid] = true
	if Game.hud:
		Game.hud.message(msg)
	Sfx.play("pickup")
	queue_free()
