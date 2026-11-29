class_name PerfGovernor
extends Node
## Keeps the frame rate playable: lowers the 3D render scale when FPS stays low,
## raises it again (up to the chosen quality's scale) when there is headroom.

const MIN_SCALE := 0.5
var _t: float = 0.0
var _low: int = 0
var _high: int = 0

var _probe_t: float = 0.0
var _probe_sum: float = 0.0
var _probe_n: int = 0

func _probe(delta: float) -> void:
	# One-time check on the first play session: phones that hold a high frame rate on
	# Medium get High quality (fully applied from the next mission load).
	if Game.quality_auto_done or Game.quality != 1:
		return
	_probe_t += delta
	if _probe_t < 8.0:
		return
	_probe_sum += Engine.get_frames_per_second()
	_probe_n += 1
	if _probe_t < 40.0:
		return
	Game.quality_auto_done = true
	var avg := _probe_sum / maxf(_probe_n, 1.0)
	if avg >= 75.0:
		Game.quality = 3 if avg >= 105.0 else 2
		Game.apply_graphics(get_viewport(), (Game.world as IslandWorld).sun if Game.world else null)
		if Game.hud:
			Game.hud.message("Ваш телефон потужний (%d FPS) — увімкнено графіку «%s». Повністю — з наступного запуску місії." % [int(avg), SettingsPanel.QUALITY[Game.quality]], 6.0)
	Game.save_settings()

func _process(delta: float) -> void:
	_probe(delta)
	if not Game.auto_res:
		return
	_t += delta
	if _t < 1.0:
		return
	_t = 0.0
	var vp := get_viewport()
	var fps := Engine.get_frames_per_second()
	var cap: float = [0.62, 0.8, 1.0, 1.0][Game.quality]
	if fps < 27:
		_low += 1
		_high = 0
	elif fps > 55:
		_high += 1
		_low = 0
	else:
		_low = 0
		_high = 0
	if _low >= 3 and vp.scaling_3d_scale > MIN_SCALE:
		vp.scaling_3d_scale = maxf(MIN_SCALE, vp.scaling_3d_scale - 0.08)
		_low = 0
	elif _high >= 8 and vp.scaling_3d_scale < cap:
		vp.scaling_3d_scale = minf(cap, vp.scaling_3d_scale + 0.05)
		_high = 0
