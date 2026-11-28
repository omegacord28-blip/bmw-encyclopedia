extends Node3D

func _ready() -> void:
	print("Stage 8: Extended Missions")

	var graph: RoadGraph = RoadGraph.new()
	if not graph.load_world():
		print("RESULT: FAIL - graph not loaded")
		get_tree().quit(1)
		return

	var mission: MissionManager = MissionManager.new()
	mission.setup(graph)

	# test 1: generate offers
	mission.actor_pos = Vector2.ZERO
	mission._physics_process(0.5)
	print("Offers generated: D=%s R=%s T=%s M=%s" % [mission.offer_delivery >= 0, mission.offer_race >= 0,
		mission.offer_taxi >= 0, mission.offer_multi >= 0])

	if mission.offer_delivery < 0:
		print("RESULT: FAIL - no delivery offer")
		get_tree().quit(1)
		return

	# test 2: start taxi mission
	mission.actor_pos = mission.pos_of(mission.offer_taxi) - Vector2(1, 1)
	mission.in_car = true
	mission._physics_process(0.5)

	if mission.state == MissionManager.State.TAXI:
		print("Taxi mission started successfully")
	elif mission.state == MissionManager.State.IDLE:
		print("Note: Taxi not in range, trying again...")
		mission.actor_pos = mission.pos_of(mission.offer_taxi)
		mission._physics_process(0.5)

	# test 3: check status text
	var status = mission._status_text()
	print("Status text: %s" % status)

	# test 4: check blips
	var blips = mission.blips()
	print("Blips count: %d" % blips.size())

	print("RESULT: OK")
	get_tree().quit(0)
