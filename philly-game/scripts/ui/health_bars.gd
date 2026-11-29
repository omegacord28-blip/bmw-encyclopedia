class_name HealthBars
extends Control
## Player health (red) and, while driving, car health (orange). Blinks when low.

const W := 230.0
const H := 14.0

var player := 1.0
var car := -1.0        # < 0: hidden


func _init() -> void:
	custom_minimum_size = Vector2(W, H * 2.0 + 8.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(player_frac: float, car_frac: float) -> void:
	if not is_equal_approx(player_frac, player) or not is_equal_approx(car_frac, car):
		player = player_frac
		car = car_frac
		queue_redraw()


func _process(_delta: float) -> void:
	if player < 0.25 or (car >= 0.0 and car < 0.25):
		queue_redraw()


func _draw() -> void:
	_bar(0.0, player, Color(0.9, 0.15, 0.15))
	if car >= 0.0:
		_bar(H + 8.0, car, Color(1.0, 0.6, 0.1))


func _bar(y: float, frac: float, col: Color) -> void:
	var blink := frac < 0.25 and int(Time.get_ticks_msec() / 250) % 2 == 0
	draw_rect(Rect2(0, y, W, H), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(2, y + 2, (W - 4) * clampf(frac, 0.0, 1.0), H - 4), col.lightened(0.35) if blink else col)
	draw_rect(Rect2(0, y, W, H), Color(1, 1, 1, 0.5), false, 1.5)
