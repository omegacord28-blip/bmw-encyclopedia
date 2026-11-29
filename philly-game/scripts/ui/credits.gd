class_name Credits
extends PanelContainer
## Credits / attribution screen. "© OpenStreetMap contributors" is required by
## the ODbL licence of the map data.

const TEXT := """[center][b]Philly Sandbox[/b][/center]

[b]Дані карти:[/b] © учасники OpenStreetMap (OpenStreetMap contributors).
Дані доступні за ліцензією Open Database License (ODbL) 1.0:
https://www.openstreetmap.org/copyright
Вулиці, будинки, парки, ліси, водойми, струмки, парковки, світлофори та місця
(АЗС, аптеки, лікарні, СТО) узято з OSM для району Північно-Східної
Філадельфії (приблизно ZIP 19115, 19116, Саутгемптон). Дані змінено:
перетворено на ігрові ділянки, висоти будинків оцінено за тегами.
Дерева й ліхтарі додано правилами (без прив'язки до OSM), де в карті їх немає.

[b]Рельєф:[/b] USGS 3D Elevation Program (3DEP), цифрова модель висот 1 м
(проєкт PA_17County_D24), громадське надбання: https://www.usgs.gov/3d-elevation-program
Висоти осереднено до сітки 3,9 м; русла водойм і тунелі вирізано, мости
розраховано між опорами. Мости й тунелі — за тегами OSM.

Рушій Godot Engine (ліцензія MIT): https://godotengine.org/license
Текстури створено програмно (tools/make_textures.py).

Незалежний проєкт, не пов'язаний з жодною комерційною грою."""


func _init() -> void:
	visible = false
	custom_minimum_size = Vector2(820, 470)
	var box := VBoxContainer.new()
	add_child(box)
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = false              # long text scrolls instead of growing past the screen
	label.scroll_active = true
	label.custom_minimum_size = Vector2(780, 360)
	label.text = TEXT
	box.add_child(label)
	var close := Button.new()
	close.text = "Закрити"
	close.custom_minimum_size = Vector2(0, 60)
	close.pressed.connect(func() -> void: visible = false)
	box.add_child(close)
