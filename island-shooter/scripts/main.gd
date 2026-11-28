extends Node3D
## Entry point: builds the world, the player and the HUD.

var world: IslandWorld
var player: Player
var hud: HUD

func _ready() -> void:
	Game.main = self
	world = IslandWorld.new()
	world.name = "World"
	add_child(world)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.global_position = world.landing_spawn()
	player.rotation.y = 0.0         # look north, inland
	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	if not Game.is_mobile:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---- developer hook: ISLAND_SHOT=/path.png [ISLAND_POS="x,y,z,yaw,pitch"] [ISLAND_TOD=hour]
var _shot_frames: int = 0

func _process(_d: float) -> void:
	var path := OS.get_environment("ISLAND_SHOT")
	if path == "":
		return
	_shot_frames += 1
	if OS.get_environment("ISLAND_DIVE") != "":
		Ctl.touch_move = Vector2(0, 1)
	if _shot_frames == 1:
		var pos := OS.get_environment("ISLAND_POS")
		if pos != "":
			var p := pos.split(",")
			player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
			player.rotation.y = deg_to_rad(float(p[3]))
			player.pitch = deg_to_rad(float(p[4]))
			player.head.rotation.x = player.pitch
		var tod := OS.get_environment("ISLAND_TOD")
		if tod != "":
			world.tod = float(tod)
			Game.day_night = false
	if _shot_frames == 90:
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()
