class_name PerfGovernor
extends Node
## Keeps the frame rate playable: lowers the 3D render scale when FPS stays low,
## raises it again (up to the chosen quality's scale) when there is headroom.

const MIN_SCALE := 0.5
var _t: float = 0.0
var _low: int = 0
var _high: int = 0

func _process(delta: float) -> void:
	if not Game.auto_res:
		return
	_t += delta
	if _t < 1.0:
		return
	_t = 0.0
	var vp := get_viewport()
	var fps := Engine.get_frames_per_second()
	var cap: float = [0.62, 0.8, 1.0][Game.quality]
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
