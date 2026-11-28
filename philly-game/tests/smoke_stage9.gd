extends Node3D

func _ready() -> void:
	print("Stage 9: Police Chase Mode")

	var graph: RoadGraph = RoadGraph.new()
	if not graph.load_world():
		print("RESULT: FAIL - graph not loaded")
		get_tree().quit(1)
		return

	var mission: MissionManager = MissionManager.new()
	mission.setup(graph)
	mission.actor_pos = Vector2.ZERO
	mission.in_car = true

	# Generate offers
	mission._physics_process(0.5)
	print("Police offer available: %s" % (mission.offer_police >= 0))

	if mission.offer_police < 0:
		print("RESULT: FAIL - no police offer")
		get_tree().quit(1)
		return

	# Start chase
	mission.actor_pos = mission.pos_of(mission.offer_police)
	mission._physics_process(0.5)

	if mission.state == MissionManager.State.POLICE_CHASE:
		print("Police chase started successfully")
		print("Police initial pos: %.1f, %.1f" % [mission.police_pos.x, mission.police_pos.y])
		print("Time left: %s" % mission._fmt(mission.time_left))
	else:
		print("RESULT: FAIL - police chase not started, state=%d" % mission.state)
		get_tree().quit(1)
		return

	# Simulate movement
	for frame in 10:
		mission.actor_pos += Vector2(50, 0)
		mission._physics_process(0.1)

	var dist_to_police := mission.actor_pos.distance_to(mission.police_pos)
	print("After movement, distance to police: %.1f m" % dist_to_police)
	print("Status: %s" % mission._status_text())

	print("RESULT: OK")
	get_tree().quit(0)
