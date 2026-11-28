class_name UiTheme
extends RefCounted
## Big, touch-friendly theme shared by all menus.

static func _box(col: Color, border: Color = Color(1, 1, 1, 0.55)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(14)
	s.set_border_width_all(2)
	s.border_color = border
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	return s

static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 26
	t.set_font_size("font_size", "Button", 28)
	t.set_font_size("font_size", "Label", 26)
	t.set_stylebox("normal", "Button", _box(Color(0.04, 0.38, 0.46, 0.92)))
	t.set_stylebox("hover", "Button", _box(Color(0.06, 0.5, 0.58, 0.95)))
	t.set_stylebox("pressed", "Button", _box(Color(0.95, 0.75, 0.2, 0.95), Color.WHITE))
	t.set_stylebox("disabled", "Button", _box(Color(0.2, 0.2, 0.22, 0.7), Color(1, 1, 1, 0.2)))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), Color(1, 0.9, 0.4)))
	t.set_color("font_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.4))
	t.set_color("font_color", "Label", Color.WHITE)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.8))
	t.set_constant("outline_size", "Label", 6)
	return t

static func button(text: String, min_w: float = 420.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 68)
	return b
