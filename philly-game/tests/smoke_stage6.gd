extends Node3D

func _ready() -> void:
	print("Stage 6: Navigation & Route Planning")

	var graph: RoadGraph = RoadGraph.new()
	if not graph.load_world():
		print("RESULT: FAIL - graph not loaded")
		get_tree().quit(1)
		return

	var nav: Navigator = Navigator.new(graph)

	var src_node: int = 0
	var dst_node: int = graph.nodes.keys()[-1] as int
	if not nav.plan_between_nodes(src_node, dst_node):
		print("RESULT: FAIL - could not plan route")
		get_tree().quit(1)
		return

	var dist: float = nav.distance_remaining()
	print("Route distance: %.1f m" % dist)
	if dist <= 0.0:
		print("RESULT: FAIL - route has no distance")
		get_tree().quit(1)
		return

	var g: Dictionary = nav.guidance()
	print("Current guidance: %s / %s" % [g["street"], g["next_turn"]])

	nav.advance(50.0)
	print("After advancing 50 m, remaining: %.1f m" % nav.distance_remaining())

	var orig_dist: float = nav.distance_remaining()
	nav.advance(orig_dist + 1.0)
	var reached: bool = nav.distance_remaining() <= 0.0
	print("Destination reached: %s" % reached)

	print("RESULT: OK")
	get_tree().quit(0)
