class_name PrisonCage
extends StaticBody3D
## Bamboo cage holding the hostage. Hold the interact button to break the lock.

var hold_time: float = 3.0
var progress: float = 0.0
var opened: bool = false
var hostage: Hostage
var _door: Node3D

func _ready() -> void:
	collision_layer = 1
	add_to_group("interactable")
	var bamboo := Color(0.55, 0.45, 0.25)
	MeshLib.box_node(self, Vector3(0, 0.08, 0), Vector3(2.6, 0.16, 2.6), Color(0.4, 0.3, 0.18), false)
	MeshLib.box_node(self, Vector3(0, 2.5, 0), Vector3(2.8, 0.12, 2.8), bamboo, false)
	for side in [[Vector3(0, 0, -1.25), Vector3(1, 0, 0)], [Vector3(-1.25, 0, 0), Vector3(0, 0, 1)], [Vector3(1.25, 0, 0), Vector3(0, 0, 1)]]:
		var c: Vector3 = side[0]
		var a: Vector3 = side[1]
		for k in 7:
			MeshLib.box_node(self, c + a * (-1.2 + k * 0.4) + Vector3(0, 1.25, 0), Vector3(0.08, 2.5, 0.08), bamboo, false)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.6, 2.5, 0.15) if a.x > 0.5 else Vector3(0.15, 2.5, 2.6)
		cs.shape = bs
		cs.position = c + Vector3(0, 1.25, 0)
		add_child(cs)
	_door = Node3D.new()
	add_child(_door)
	for k in 7:
		MeshLib.box_node(_door, Vector3(-1.2 + k * 0.4, 1.25, 1.25), Vector3(0.08, 2.5, 0.08), bamboo, false)
	var dcs := StaticBody3D.new()
	var dcol := CollisionShape3D.new()
	var dbs := BoxShape3D.new()
	dbs.size = Vector3(2.6, 2.5, 0.15)
	dcol.shape = dbs
	dcol.position = Vector3(0, 1.25, 1.25)
	dcs.add_child(dcol)
	_door.add_child(dcs)

func get_prompt(_p: Player) -> String:
	return "" if opened else "Звільнити полонену (утримуй)"

func interact(_p: Player) -> void:
	open(false)

func open(silent: bool) -> void:
	if opened:
		return
	opened = true
	if _door:
		_door.queue_free()
		_door = null
	if hostage:
		hostage.following = true
	if not silent:
		Sfx.play("door")
		if Game.hud:
			Game.hud.message("Полонена: «Дякую! Я йду за вами.»", 4.0)
		Game.mission_event.emit("cage_opened")
