class_name Radio
extends Node
## The car radio: three stations (pre-rendered by tools/make_radio.py into assets/audio) and "off". `next()` tunes to
## the next one with a burst of static. It plays only while `listening` (you sit in a car) and the game is not paused.

signal tuned(station: int)

const STATIONS := [
	{"name": "Philly Rock 101.1", "file": "res://assets/audio/radio_rock.wav"},
	{"name": "Jazz Avenue 89.5", "file": "res://assets/audio/radio_jazz.wav"},
	{"name": "Beat Block 95.3", "file": "res://assets/audio/radio_beat.wav"},
]
const BASE_DB := -7.0

var station := -1                  # -1 = off
var listening := false
var volume := 0.7                  # 0..1, the settings slider

var _player := AudioStreamPlayer.new()
var _static := AudioStreamPlayer.new()
var _streams := {}


func _ready() -> void:
	name = "Radio"
	_static.stream = AudioGenerator.tune_static()
	_static.volume_db = -14.0
	add_child(_player)
	add_child(_static)
	_apply_volume()


func station_name(i: int) -> String:
	return "Радіо вимкнено" if i < 0 or i >= STATIONS.size() else String(STATIONS[i]["name"])


func _stream_of(i: int) -> AudioStreamWAV:
	if not _streams.has(i):
		var wav := load(String(STATIONS[i]["file"])) as AudioStreamWAV
		if wav != null:
			wav = wav.duplicate() as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = wav.data.size() / 2          # 16-bit mono: samples
		_streams[i] = wav
	return _streams[i]


## Station i (-1 = off); with `static_burst` the tuning noise plays first.
func set_station(i: int, static_burst := true) -> void:
	station = clampi(i, -1, STATIONS.size() - 1)
	_player.stop()
	if station >= 0:
		_player.stream = _stream_of(station)
		if listening:
			_player.play(randf() * 20.0)
	if static_burst and listening and station >= -1:
		_static.play()
	tuned.emit(station)


func next() -> void:
	set_station(station + 1 if station + 1 < STATIONS.size() else -1)


func set_listening(on: bool) -> void:
	if on == listening:
		return
	listening = on
	if not on:
		_player.stop()
	elif station >= 0:
		_player.play(randf() * 20.0)


func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	_apply_volume()


func _apply_volume() -> void:
	_player.volume_db = BASE_DB + (linear_to_db(volume) if volume > 0.01 else -60.0)


func is_playing() -> bool:
	return _player.playing
