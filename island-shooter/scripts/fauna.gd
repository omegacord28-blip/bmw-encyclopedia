class_name Fauna
extends Node3D
## Seagulls circling over the coast. Cheap: a handful of tiny meshes, updated only when near the player.

class Gull:
	var node: Node3D
	var wl: Node3D
	var wr: Node3D
	var center := Vector3.ZERO
	var radius: float = 40.0
	var height: float = 30.0
	var speed: float = 0.2
	var phase: float = 0.0

var _gulls: Array[Gull] = []
var _t: float = 0.0

func build(world: IslandWorld, count: int = 12) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in count:
		var ang := rng.randf() * TAU
		var r := world.coast_radius(ang) + rng.randf_range(-30.0, 20.0)
		var g := Gull.new()
		g.center = Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		g.radius = rng.randf_range(25.0, 60.0)
		g.height = rng.randf_range(22.0, 48.0)
		g.speed = rng.randf_range(0.12, 0.24) * (1.0 if rng.randf() < 0.5 else -1.0)
		g.phase = rng.randf() * TAU
		g.node = Node3D.new()
		var white := Color(0.95, 0.95, 0.96)
		WeaponDefs._vb(g.node, Vector3.ZERO, Vector3(0.3, 0.25, 1.0), white)
		WeaponDefs._vb(g.node, Vector3(0, 0.05, -0.55), Vector3(0.2, 0.2, 0.3), white)
		g.wl = Node3D.new()
		g.wr = Node3D.new()
		WeaponDefs._vb(g.wl, Vector3(-0.6, 0, 0), Vector3(1.2, 0.04, 0.5), Color(0.85, 0.86, 0.88))
		WeaponDefs._vb(g.wr, Vector3(0.6, 0, 0), Vector3(1.2, 0.04, 0.5), Color(0.85, 0.86, 0.88))
		g.node.add_child(g.wl)
		g.node.add_child(g.wr)
		add_child(g.node)
		_gulls.append(g)

func _process(delta: float) -> void:
	_t += delta
	var p := Game.player as Player
	var ppos := p.global_position if p else Vector3.ZERO
	for g in _gulls:
		var a := g.phase + _t * g.speed
		var pos := g.center + Vector3(cos(a) * g.radius, g.height + sin(a * 3.0) * 2.0, sin(a) * g.radius)
		g.node.visible = pos.distance_to(ppos) < 320.0
		if not g.node.visible:
			continue
		var dir := Vector3(-sin(a), 0.0, cos(a)) * signf(g.speed)
		g.node.global_position = pos
		g.node.look_at(pos + dir, Vector3.UP)
		var flap := sin(_t * 7.0 + g.phase * 5.0) * 0.5
		g.wl.rotation.z = flap + 0.1
		g.wr.rotation.z = -flap - 0.1
		g.node.rotation.z += -0.25 * signf(g.speed)
