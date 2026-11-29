class_name AIDirector
extends Node
## Global enemy logic: HUD alert level, reinforcements after alarms, enemy LOD.

var base_center := Vector3.ZERO
var reinforce_spawns: Array[Vector3] = []
var waves_left: int = 3
var _cd: float = 0.0
var _tick: float = 0.0
var _pending: float = -1.0
var _wave_n: int = 0
var _alarm_hold: float = 0.0
var _enemy_root: Node

func _ready() -> void:
	Game.alarm.connect(_on_alarm)

func setup(root: Node, p_base: Vector3, spawns: Array[Vector3]) -> void:
	_enemy_root = root
	base_center = p_base
	reinforce_spawns = spawns

func _on_alarm(pos: Vector3) -> void:
	_alarm_hold = 20.0
	if pos.distance_to(base_center) < 100.0 and waves_left > 0 and _cd <= 0.0 and _pending < 0.0:
		_pending = 9.0
		if Game.hud:
			Game.hud.message("Найманці викликали підкріплення!", 3.5)

func _process(delta: float) -> void:
	_cd = maxf(0.0, _cd - delta)
	_alarm_hold = maxf(0.0, _alarm_hold - delta)
	if _pending >= 0.0:
		_pending -= delta
		if _pending < 0.0:
			_spawn_wave()
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.4
	var p := Game.player as Player
	if p == null:
		return
	var lvl := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var en := e as Enemy
		var d := en.global_position.distance_to(p.global_position)
		var act := d < 190.0 or en.state == Enemy.S.COMBAT
		if act != en.active:
			en.active = act
			en.set_physics_process(act)
		en.visible = d < 260.0
		if en.alert_state > lvl and d < 160.0:
			lvl = en.alert_state
	if lvl == 0 and _alarm_hold > 0.0:
		lvl = 2
	if Game.hud:
		Game.hud.alert_level = lvl

func _spawn_wave() -> void:
	waves_left -= 1
	_cd = 40.0
	_wave_n += 1
	var p := Game.player as Player
	if p == null or reinforce_spawns.is_empty():
		return
	var n := 0
	for i in 3:
		var sp := reinforce_spawns[(i + _wave_n) % reinforce_spawns.size()]
		var weap := "rifle" if i != 2 else "shotgun"
		var e := Enemy.spawn(_enemy_root, "reinf_%d_%d" % [_wave_n, i], sp + Vector3(i * 1.5, 0, 0), weap, "heavy" if (i == 2 and _wave_n >= 2) else "soldier", [] as Array[Vector3], 0.0, "reinforce")
		if e:
			e.force_alert(p.global_position)
			n += 1
	if Game.hud:
		Game.hud.message("Прибуло підкріплення!", 3.0)
