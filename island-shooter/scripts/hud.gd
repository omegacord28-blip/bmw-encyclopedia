class_name HUD
extends CanvasLayer

var touch: TouchControls
var fps_label: Label
var water_overlay: ColorRect

func _ready() -> void:
	Game.hud = self
	layer = 10
	touch = TouchControls.new()
	touch.name = "Touch"
	add_child(touch)
	fps_label = Label.new()
	fps_label.position = Vector2(560, 6)
	fps_label.add_theme_font_size_override("font_size", 14)
	add_child(fps_label)
	water_overlay = ColorRect.new()
	water_overlay.color = Color(0.0, 0.35, 0.55, 0.35)
	water_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	water_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	water_overlay.visible = false
	add_child(water_overlay)
	move_child(water_overlay, 0)

func _process(_d: float) -> void:
	fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	var p = Game.player
	if p:
		water_overlay.visible = p.underwater
