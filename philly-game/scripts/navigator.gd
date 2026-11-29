class_name Navigator
extends RefCounted
## Route planner using the road graph. Calculates shortest paths and provides
## turn-by-turn guidance.

var graph: RoadGraph
var route: Array[Vector2i] = []  # sequence of (edge_idx, direction) pairs
var route_progress := 0.0  # meters along current edge
var current_edge_idx := -1
var current_direction := 0
var dest_node := -1


func _init(g: RoadGraph) -> void:
	graph = g


## Plan route from nearest node to `dest_pos`. Returns true if path found.
func plan_to(start_pos: Vector3, dest_pos: Vector3) -> bool:
	var start_node := nearest_node(Vector2(start_pos.x, start_pos.z))
	var dest_node_cand := nearest_node(Vector2(dest_pos.x, dest_pos.z))
	return plan_between_nodes(start_node, dest_node_cand)


func nearest_node(p: Vector2) -> int:
	var best := -1
	var best_d := INF
	for id: int in graph.nodes:
		var d: float = (graph.nodes[id] as RoadGraph.GNode).pos.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = id
	return best


## Plan route between two nodes. Returns true if path found.
func plan_between_nodes(start_id: int, dest_id: int) -> bool:
	if not graph.nodes.has(start_id) or not graph.nodes.has(dest_id):
		return false
	if start_id == dest_id:
		route.clear()
		dest_node = dest_id
		route_progress = 0.0
		current_edge_idx = 0
		return true

	var dist := graph.dijkstra(start_id)
	if not dist.has(dest_id):
		return false  # unreachable

	# reconstruct path by backtracking: at each node, find the edge that minimizes distance
	var path: Array[int] = [dest_id]
	var curr := dest_id
	while curr != start_id:
		var best_prev := -1
		var best_dist: float = dist[curr]
		for ei in graph.nodes[curr].edges:
			var e := graph.edges[ei]
			var prev_id := -1
			if e.b == curr and not e.oneway:
				prev_id = e.a
			elif e.a == curr:
				prev_id = e.b
			if prev_id >= 0 and dist.has(prev_id):
				var candidate_dist: float = dist[prev_id] + e.length
				if abs(candidate_dist - best_dist) < 0.1:
					best_prev = prev_id
					break
		if best_prev < 0:
			return false
		path.append(best_prev)
		curr = best_prev

	path.reverse()

	# convert node path to edge+direction path
	route.clear()
	for i in range(1, path.size()):
		var from_node := path[i - 1]
		var to_node := path[i]
		for ei in graph.nodes[from_node].edges:
			var e := graph.edges[ei]
			if e.a == from_node and e.b == to_node:
				route.append(Vector2i(ei, 1))
				break
			elif e.b == from_node and e.a == to_node and not e.oneway:
				route.append(Vector2i(ei, -1))
				break

	dest_node = dest_id
	route_progress = 0.0
	current_edge_idx = 0
	return true


## Update progress along route (car has moved `distance` meters). Returns true if destination reached.
func advance(distance: float) -> bool:
	if dest_node < 0:
		return false
	route_progress += distance
	while current_edge_idx < route.size() and route_progress >= graph.edges[route[current_edge_idx].x].length:
		route_progress -= graph.edges[route[current_edge_idx].x].length
		current_edge_idx += 1
	return current_edge_idx >= route.size()


## Current street name and next turn info.
func guidance() -> Dictionary:
	if current_edge_idx < 0 or current_edge_idx >= route.size():
		return {"street": "", "next_turn": "", "distance_to_turn": 0.0}

	var ei := route[current_edge_idx].x
	var edge := graph.edges[ei]
	var street := edge.street if edge.street else "[unnamed]"

	var next_turn := ""
	var dist_to_turn := edge.length - route_progress

	if current_edge_idx < route.size() - 1:
		var next_ei := route[current_edge_idx + 1].x
		var next_edge := graph.edges[next_ei]
		var current_node := graph.edges[ei].b if route[current_edge_idx].y > 0 else graph.edges[ei].a

		# compute turn angle
		var curr_dir := edge.tangent_at(edge.length) if route[current_edge_idx].y > 0 else -edge.tangent_at(0.0)
		var next_dir := next_edge.tangent_at(0.0) if route[current_edge_idx + 1].y > 0 else -next_edge.tangent_at(next_edge.length)
		var cross := curr_dir.cross(next_dir)
		var dot := curr_dir.dot(next_dir)
		var angle := atan2(cross, dot)

		if abs(angle) < 0.3:
			next_turn = "straight"
		elif angle > 0.3:
			next_turn = "turn right"   # +z is south, so a positive cross product is clockwise
		else:
			next_turn = "turn left"

		next_turn += " to " + (next_edge.street if next_edge.street else "[unnamed]")
	else:
		next_turn = "destination ahead"

	return {
		"street": street,
		"next_turn": next_turn,
		"distance_to_turn": dist_to_turn
	}


## Route as list of edge indices for visualization.
func route_edges() -> Array[int]:
	var edges: Array[int] = []
	for ei in route:
		edges.append(ei.x)
	return edges


## Remaining distance to destination (meters).
func distance_remaining() -> float:
	if current_edge_idx < 0 or current_edge_idx >= route.size():
		return 0.0
	var dist := graph.edges[route[current_edge_idx].x].length - route_progress
	for i in range(current_edge_idx + 1, route.size()):
		dist += graph.edges[route[i].x].length
	return dist
