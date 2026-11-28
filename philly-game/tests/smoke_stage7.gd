extends Node3D

func _ready() -> void:
	print("Stage 7: Sound & Atmosphere")

	var engine: AudioStreamWAV = AudioGenerator.synth_engine_loop(2.0)
	print("Engine sound generated: %d samples" % engine.data.size())
	if engine.data.is_empty():
		print("RESULT: FAIL - no engine samples")
		get_tree().quit(1)
		return

	var music: AudioStreamWAV = AudioGenerator.synth_music_loop(8.0)
	print("Music generated: %d samples" % music.data.size())
	if music.data.is_empty():
		print("RESULT: FAIL - no music samples")
		get_tree().quit(1)
		return

	var ambient: AudioStreamWAV = AudioGenerator.synth_ambient_hum(4.0)
	print("Ambient generated: %d samples" % ambient.data.size())
	if ambient.data.is_empty():
		print("RESULT: FAIL - no ambient samples")
		get_tree().quit(1)
		return

	var manager: SoundManager = SoundManager.new()
	print("SoundManager created: %s" % manager.name)
	if not manager.engine_player:
		print("RESULT: FAIL - engine_player not created")
		get_tree().quit(1)
		return

	print("RESULT: OK")
	get_tree().quit(0)
