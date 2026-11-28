extends Node
## Asset registry. Everything in the game asks for visuals by name here.
## Drop a model into res://models/<name>.glb (Kenney / Quaternius / Poly Pizza, CC0)
## and it is used instead of the built-in low-poly placeholder - no code changes needed.

const MODEL_DIR := "res://models/"

func has_model(model_name: String) -> bool:
	return ResourceLoader.exists(MODEL_DIR + model_name + ".glb") or ResourceLoader.exists(MODEL_DIR + model_name + ".tscn")

## Returns an instance of the external model, or null if only the placeholder exists.
func try_scene(model_name: String) -> Node3D:
	for ext in [".glb", ".tscn"]:
		var p: String = MODEL_DIR + model_name + ext
		if ResourceLoader.exists(p):
			var res: Resource = load(p)
			if res is PackedScene:
				return (res as PackedScene).instantiate() as Node3D
	return null

## First mesh found inside an external model (for MultiMesh use), or null.
func try_mesh(model_name: String) -> Mesh:
	var n := try_scene(model_name)
	if n == null:
		return null
	var found: Mesh = null
	var stack: Array[Node] = [n]
	while not stack.is_empty() and found == null:
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh:
			found = (cur as MeshInstance3D).mesh
		stack.append_array(cur.get_children())
	n.free()
	return found
