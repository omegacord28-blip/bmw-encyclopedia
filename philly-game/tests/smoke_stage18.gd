extends SceneTree
## Headless test:  godot --headless -s tests/smoke_stage18.gd
## Stage 18: car tuning (physics, shop at a repair shop, prices) and the saved game
## (position, car, time of day: autosave, restore, damaged file, new game).

var fails := 0
const TEST_SAVE := "user://smoke18.json"


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame


## The nearest repair shop (СТО) to the map centre.
func _repair_shop(main: Node) -> Vector2:
	var best := INF
	var at := Vector2.ZERO
	for pl: Dictionary in main._services.places:
		if pl["kind"] == ServiceManager.REPAIR and (pl["pos"] as Vector2).length() < best:
			best = (pl["pos"] as Vector2).length()
			at = pl["pos"]
	return at


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


func _put_car(main: Node, car: Car, at: Vector2, yaw := 0.0) -> void:
	main._loader.ensure_loaded_at(Vector3(at.x, 0.0, at.y))
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, Terrain.height(at.x, at.y) + 0.8, at.y))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.reset_motion()


func _init() -> void:
	DirAccess.remove_absolute(TEST_SAVE)
	SaveData.path = TEST_SAVE
	SaveData._data = {}
	SaveData.game_enabled = true
	PoliceHeli.audio = false

	# ---------------------------------------------------------------- Car: tuning numbers and the record
	var t := Car.new(CarModel.SUV, Color(0.9, 0.45, 0.1))
	check(t.tune == [0, 0, 0, 0] and is_equal_approx(t.power_mult(), 1.0) and is_equal_approx(t.damage_mult(), 1.0), "an untuned car behaves as before")
	t.set_tune(0, 3)
	t.set_tune(1, 2)
	t.set_tune(2, 1)
	t.set_tune(3, 3)
	check(is_equal_approx(t.power_mult(), 1.45) and is_equal_approx(t.top_speed(), Car.MAX_SPEED * 1.18) and is_equal_approx(t.grip_mult(), 1.24)
		and is_equal_approx(t.brake_mult(), 1.2) and is_equal_approx(t.damage_mult(), 0.55), "tuning levels give the promised numbers")
	t.set_tune(0, 99)
	t.set_tune(1, -4)
	check(t.tune[0] == Car.TUNE_MAX and t.tune[1] == 0, "levels are clamped to 0..%d" % Car.TUNE_MAX)
	t.set_tune(0, 3)
	t.take_damage(100.0)
	check(is_equal_approx(t.health, Car.MAX_HEALTH - 55.0), "body tuning: 100 damage costs 55 health (%.1f)" % (Car.MAX_HEALTH - t.health))
	var rec := t.record()
	var back := Car.from_record(JSON.parse_string(JSON.stringify(rec)))        # through JSON like the save file
	check(back.car_type == CarModel.SUV and back.tune == [3, 0, 1, 3] and _close(back.color, Color(0.9, 0.45, 0.1)) and absf(back.health - t.health) < 0.01,
		"a car comes back from its saved record: type, colour, tuning, damage")
	var odd := Car.from_record({"t": 99, "c": "zzz", "u": [9, "x"], "h": -5})
	check(odd.car_type >= 0 and odd.car_type < CarModel.TYPE_NAMES.size() and odd.tune[0] == Car.TUNE_MAX and odd.health >= 1.0, "a damaged car record is cleaned, not trusted")
	t.free()
	back.free()
	odd.free()

	# ---------------------------------------------------------------- SaveData: the game record
	check(SaveData.load_game().is_empty(), "no saved game at first")
	var good := {"x": 10.0, "y": 5.0, "z": -20.0, "yaw": 1.0, "in_car": false, "hours": 14.5,
		"car": {"x": 12.0, "y": 5.0, "z": -22.0, "yaw": 0.5, "t": 0, "c": "1f47a6", "h": 900.0, "u": [1, 0, 0, 0]}}
	SaveData.save_game(good)
	SaveData._data = {}
	var g := SaveData.load_game()
	check(not g.is_empty() and is_equal_approx(float(g["hours"]), 14.5) and int(((g["car"] as Dictionary)["u"] as Array)[0]) == 1, "the game record survives a restart")
	var variants := {
		"no car": {"x": 1.0, "y": 1.0, "z": 1.0, "yaw": 0.0, "hours": 1.0},
		"text for a number": {"x": "far", "y": 1.0, "z": 1.0, "yaw": 0.0, "hours": 1.0, "car": good["car"]},
		"car without tuning": {"x": 1.0, "y": 1.0, "z": 1.0, "yaw": 0.0, "hours": 1.0, "car": {"x": 1.0, "y": 1.0, "z": 1.0, "yaw": 0.0, "t": 0, "h": 1.0, "c": "ffffff"}},
		"infinite": {"x": INF, "y": 1.0, "z": 1.0, "yaw": 0.0, "hours": 1.0, "car": good["car"]},
	}
	for name: String in variants:
		SaveData._data = {"game": variants[name]}
		check(SaveData.load_game().is_empty(), "a damaged record is ignored (%s)" % name)
	SaveData._data = {}
	SaveData.set_setting("steer_mode", 2)
	SaveData.write(777, 12.5)
	SaveData.save_game(good)
	SaveData.reset_progress()
	SaveData._data = {}
	var d := SaveData.load_data()
	check(int(d["money"]) == 0 and float(d["best_race"]) == 0.0 and SaveData.load_game().is_empty() and int(d["steer_mode"]) == 2,
		"new game: money, record and saved game go; settings stay")
	DirAccess.remove_absolute(TEST_SAVE)
	SaveData._data = {}

	# ---------------------------------------------------------------- the game
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	while main.get("_mission") == null:
		await process_frame
	for i in 5:
		await physics_frame
	var hud: Hud = main._hud
	var loader: ChunkLoader = main._loader
	var player: Player = main._player
	main._quality.apply(1)
	main._weather.auto = false
	var car: Car = main._car
	var spawn_car := car.global_position
	var flat := Vector2(player.global_position.x - car.global_position.x, player.global_position.z - car.global_position.z).length()
	check(flat > 2.0 and flat < 4.5, "with nothing saved the game starts at the usual spot (player %.1f m from the car)" % flat)

	# ---------------------------------------------------------------- tuning really changes the driving
	main._enter(car)
	await frames(30)

	var plain: float = await _accelerate(main, car, hud)
	car.set_tune(0, 3)
	var tuned: float = await _accelerate(main, car, hud)
	car.set_tune(0, 0)
	check(tuned > plain * 1.1, "engine tuning: faster after 2 s of full throttle (%.1f -> %.1f m/s)" % [plain, tuned])
	var brake_plain: float = await _brake(main, car, hud)
	car.set_tune(2, 3)
	var brake_tuned: float = await _brake(main, car, hud)
	car.set_tune(2, 0)
	check(brake_tuned < brake_plain - 0.5, "brake tuning: slower after 1 s of braking from 20 m/s (%.1f -> %.1f m/s)" % [brake_plain, brake_tuned])

	# ---------------------------------------------------------------- the shop at a repair shop
	var shop_at := _repair_shop(main)
	check(shop_at != Vector2.ZERO, "the map has a repair shop at (%.0f, %.0f)" % [shop_at.x, shop_at.y])
	main._reset_actors()
	main._enter(car)
	_put_car(main, car, Vector2(shop_at.x + 400.0, shop_at.y), 0.0)         # away from any shop (>= 400 m)
	await frames(20)
	await create_timer(0.5).timeout
	check(not main._can_tune() and not hud.tune_btn.visible, "away from a repair shop there is no «Тюнінг» button")
	_put_car(main, car, shop_at, 0.0)
	await frames(60)
	await create_timer(0.5).timeout
	check(main._can_tune() and hud.tune_btn.visible, "stopped inside a repair shop: the «Тюнінг» button appears")
	car.linear_velocity = Vector3(0, 0, -12)
	await frames(2)
	check(not main._can_tune(), "…but not while driving through")
	_put_car(main, car, shop_at, 0.0)
	await frames(30)
	main._on_interact()
	await frames(5)
	check(main._state == 0 and not main._can_tune(), "on foot there is no tuning")
	main._enter(car)
	_put_car(main, car, shop_at, 0.0)
	await frames(30)

	main._mission.money = 1000
	hud.tune_pressed.emit()
	check(hud.shop.visible and paused, "«Тюнінг» opens the shop and pauses the game")
	check(hud.shop.price_text(0) == "Купити  $250" and hud.shop.price_text(2) == "Купити  $250", "level 1 costs $250")
	hud.shop.buy_requested.emit(0)
	check(car.tune[0] == 1 and main._mission.money == 750, "bought engine level 1 for $250 (money %d)" % main._mission.money)
	check(hud.shop.price_text(0) == "Купити  $500", "level 2 costs $500")
	hud.shop.buy_requested.emit(0)
	check(car.tune[0] == 2 and main._mission.money == 250, "engine level 2 for $500 (money %d)" % main._mission.money)
	hud.shop.buy_requested.emit(0)
	check(car.tune[0] == 2 and main._mission.money == 250, "level 3 ($900) is refused when there is not enough money")
	hud.shop.buy_requested.emit(3)
	check(car.tune[3] == 1 and main._mission.money == 0, "…and the body upgrade level 1 still works ($250 -> 0)")
	main._mission.money = 5000
	for i in 4:
		hud.shop.buy_requested.emit(1)
	check(car.tune[1] == Car.TUNE_MAX and main._mission.money == 5000 - 250 - 500 - 900, "three tyre levels cost $1650 and the fourth request does nothing (money %d)" % main._mission.money)
	check(hud.shop.price_text(1) == "МАКСИМУМ", "a maxed upgrade says so")
	check(int(SaveData.load_data()["money"]) == main._mission.money, "the money is saved after buying")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	hud.settings._input(esc)
	check(not hud.shop.visible and not paused and not hud.settings.visible, "Esc / back closes the shop first (not the menu)")
	hud.tune_pressed.emit()
	hud.shop.close_screen()
	check(not paused, "«Закрити» resumes the game")

	# ---------------------------------------------------------------- the saved game
	car.set_tune(0, 3)
	car.set_tune(2, 2)
	main._replace_car(Car.new(CarModel.SUV, Color(0.9, 0.45, 0.1)))          # a different car, to see it come back
	var suv: Car = main._car
	suv.set_tune(0, 2)
	suv.set_tune(3, 1)
	suv.take_damage(180.0)
	_put_car(main, suv, shop_at + Vector2(0.0, 3.0), 0.7)
	main._enter(suv)
	main._daynight.set_hour(17.25)
	await frames(60)
	main._autosave()
	var saved := SaveData.load_game()
	check(not saved.is_empty() and bool(saved["in_car"]) and absf(float(saved["hours"]) - main._daynight.hours) < 0.01, "autosave writes the position, the state and the time of day")
	var sc: Dictionary = saved["car"]
	check(int(sc["t"]) == CarModel.SUV and sc["u"] == [2, 0, 0, 1] and float(sc["h"]) < Car.MAX_HEALTH - 100.0 and _close(Color.html(String(sc["c"])), Color(0.9, 0.45, 0.1)),
		"…and the car: type, tuning, damage, colour (%s)" % JSON.stringify(sc))
	check(Vector3(float(saved["x"]), float(saved["y"]), float(saved["z"])).distance_to(suv.global_position) < 0.01, "…at the car's position")
	var saved_pos := suv.global_position
	var saved_health := suv.health

	# go back to a plain start, then restore
	main._replace_car(Car.new(CarModel.SEDAN, CarModel.PALETTE[0]))
	main._reset_actors()
	main._daynight.set_hour(9.0)
	check(main._car.car_type == CarModel.SEDAN and main._state == 0, "(back at the spawn with a plain sedan)")
	var ok: bool = main._restore_game()
	var rc: Car = main._car
	check(ok and rc.car_type == CarModel.SUV and rc.tune == [2, 0, 0, 1] and _close(rc.color, Color(0.9, 0.45, 0.1)), "restore: the saved car is back (type, tuning, colour)")
	check(absf(rc.health - saved_health) < 0.5 and rc.global_position.distance_to(saved_pos) < 0.6, "restore: same damage, same place (%.2f m off)" % rc.global_position.distance_to(saved_pos))
	check(main._state == 1 and rc.driven and loader.target == rc, "restore: you are in the car again")
	check(absf(main._daynight.hours - float(saved["hours"])) < 0.01, "restore: the time of day (%s)" % main._daynight.clock_text())
	await frames(60)
	check(rc.global_position.distance_to(saved_pos) < 3.0 and rc.health > saved_health - 5.0, "the restored car stands there quietly (no crash damage)")

	# on foot, away from the car
	main._on_interact()
	await frames(5)
	var walk_to := Vector3(shop_at.x - 30.0, 0.0, shop_at.y + 12.0)
	loader.ensure_loaded_at(walk_to)
	player.global_position = Vector3(walk_to.x, Terrain.height(walk_to.x, walk_to.z) + 0.6, walk_to.z)
	main._cam.yaw = 2.2
	await frames(20)
	main._autosave()
	var s2 := SaveData.load_game()
	check(not bool(s2["in_car"]) and Vector2(float(s2["x"]) - walk_to.x, float(s2["z"]) - walk_to.z).length() < 1.5, "on foot: the player's own place is saved, not the car's")
	main._replace_car(Car.new(CarModel.SEDAN, CarModel.PALETTE[0]))
	main._reset_actors()
	check(main._restore_game() and main._state == 0, "restore on foot")
	check(Vector2(player.global_position.x - walk_to.x, player.global_position.z - walk_to.z).length() < 1.5 and absf(angle_difference(main._cam.yaw, 2.2)) < 0.01,
		"…at the same spot, looking the same way")
	check(main._car.car_type == CarModel.SUV and main._car.global_position.distance_to(saved_pos) < 3.0, "…and the car stays where it was left")

	# what must NOT be saved
	var marker := 3.0
	main._daynight.set_hour(marker)
	main._drowning = true
	main._autosave()
	check(absf(float(SaveData.load_game()["hours"]) - marker) > 1.0, "no save while drowning")
	main._drowning = false
	main._car.wrecked = true
	main._autosave()
	check(absf(float(SaveData.load_game()["hours"]) - marker) > 1.0, "no save while the car is a wreck")
	main._car.wrecked = false
	main._autosave()
	check(absf(float(SaveData.load_game()["hours"]) - marker) < 0.05, "…and saving works again afterwards")
	SaveData.clear_game()
	main.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not SaveData.load_game().is_empty(), "the app going to the background saves the game")
	SaveData.clear_game()
	main._save_timer = 0.05
	await create_timer(0.5).timeout
	check(not SaveData.load_game().is_empty(), "the autosave timer saves by itself")

	# damaged or impossible saves leave the normal start alone
	var bad := SaveData.load_game()
	bad["x"] = 5.0e6
	SaveData.save_game(bad)
	main._replace_car(Car.new(CarModel.SEDAN, CarModel.PALETTE[0]))
	main._reset_actors()
	check(not main._restore_game() and main._car.car_type == CarModel.SEDAN, "a saved position outside the map is ignored")
	bad["x"] = "far"
	SaveData._data["game"] = bad
	check(not main._restore_game(), "a record with text instead of numbers is ignored")
	SaveData.game_enabled = false
	SaveData.save_game(good)
	check(not main._restore_game(), "restoring is off when saving is off (headless default)")
	SaveData.game_enabled = true

	# ---------------------------------------------------------------- new game
	main._mission.money = 1234
	SaveData.set_setting("steer_mode", 3)
	SaveData.write(1234, 40.0)
	main._car.set_tune(0, 3)
	main._autosave()
	check(not SaveData.load_game().is_empty(), "(there is a saved game before the new game)")
	var asked := [0]
	hud.settings.new_game_requested.connect(func() -> void: asked[0] += 1)
	hud.settings.open_screen()
	hud.settings.show_page(3)
	var ng: Button
	for b in hud.settings._pages[3].find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Нова гра"):
			ng = b
	check(ng != null, "the settings have a «Нова гра» button")
	ng.pressed.emit()
	check(asked[0] == 0 and hud.settings.visible and "Ще раз" in ng.text, "the first tap only asks «Ще раз»")
	hud.settings.show_page(1)
	hud.settings.show_page(3)
	check("Нова гра" in ng.text and "Ще раз" not in ng.text, "…and leaving the page cancels it")
	ng.pressed.emit()
	ng.pressed.emit()
	check(asked[0] == 1 and not hud.settings.visible and not paused, "the second tap starts a new game and closes the menu")
	check(main._mission.money == 0 and int(SaveData.load_data()["money"]) == 0 and main._car.tune == [0, 0, 0, 0] and main._car.car_type == CarModel.SEDAN,
		"new game: no money, a plain sedan")
	check(SaveData.load_game().is_empty() and int(SaveData.get_setting("steer_mode")) == 3, "new game: saved game gone, the settings stay")
	var fl := Vector2(main._player.global_position.x - main._car.global_position.x, main._player.global_position.z - main._car.global_position.z).length()
	check(main._car.global_position.distance_to(spawn_car) < 2.0 and fl > 2.0 and fl < 4.5 and main._state == 0, "new game: back at the start next to the car")

	DirAccess.remove_absolute(TEST_SAVE)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(0 if fails == 0 else 1)


## Full throttle for 2 s from rest at the spawn; returns the speed (m/s).
func _accelerate(main: Node, car: Car, hud: Hud) -> float:
	main._reset_actors()
	main._enter(car)
	car.reset_motion()
	await frames(30)
	hud.gas_btn.held = true
	await frames(120)
	hud.gas_btn.held = false
	return car.linear_velocity.length()


## From 20 m/s, brake for 1 s; returns the speed left (m/s).
func _brake(main: Node, car: Car, hud: Hud) -> float:
	main._reset_actors()
	main._enter(car)
	await frames(30)
	car.linear_velocity = -car.global_transform.basis.z * 20.0
	car.reset_motion()
	hud.brake_btn.held = true
	await frames(60)
	hud.brake_btn.held = false
	return car.linear_velocity.length()
