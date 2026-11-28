class_name RadioTerminal
extends StaticBody3D
## Capture objective in the mercenary HQ. Hold the interact button to hack it.

var hold_time: float = 7.0
var progress: float = 0.0
var captured: bool = false
var _screen: MeshInstance3D

func _ready() -> void:
	collision_layer = 1
	add_to_group("interactable")
	MeshLib.box_node(self, Vector3(0, 0.55, 0), Vector3(1.4, 1.1, 0.7), Color(0.22, 0.24, 0.26))
	_screen = MeshLib.box_node(self, Vector3(0, 1.25, 0.05), Vector3(1.1, 0.6, 0.08), Color(1.0, 0.25, 0.2), false) as MeshInstance3D
	_screen.material_override = MeshLib.mat(Color(1.0, 0.25, 0.2), 0.5, true)
	MeshLib.cyl_node(self, Vector3(0.5, 1.7, 0), 0.03, 1.2, Color(0.5, 0.5, 0.5), false)
	var l := OmniLight3D.new()
	l.omni_range = 6.0
	l.light_color = Color(1, 0.3, 0.25)
	l.light_energy = 0.8
	l.position = Vector3(0, 1.6, 0.6)
	add_child(l)

func get_prompt(_p: Player) -> String:
	if captured:
		return ""
	return "Захопити радіовузол (утримуй)"

func interact(_p: Player) -> void:
	captured = true
	_screen.material_override = MeshLib.mat(Color(0.2, 0.9, 0.4), 0.5, true)
	Game.mission_event.emit("base_captured")
