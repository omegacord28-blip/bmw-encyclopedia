class_name Credits
extends PanelContainer
## Credits / attribution screen. "© OpenStreetMap contributors" is required by
## the ODbL licence of the map data.

const TEXT := """[center][b]Philly Sandbox[/b][/center]

Map data © OpenStreetMap contributors.
Available under the Open Database License (ODbL).
https://www.openstreetmap.org/copyright

Rendered with Godot Engine (MIT licence).
https://godotengine.org/license

This is an independent project and is not affiliated with any commercial game."""


func _init() -> void:
	visible = false
	custom_minimum_size = Vector2(760, 380)
	var box := VBoxContainer.new()
	add_child(box)
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.custom_minimum_size = Vector2(720, 280)
	label.text = TEXT
	box.add_child(label)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(0, 60)
	close.pressed.connect(func() -> void: visible = false)
	box.add_child(close)
