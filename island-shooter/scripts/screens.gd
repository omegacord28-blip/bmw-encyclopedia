class_name Screens
extends CanvasLayer
## Pause, death and victory overlays.

var _panel: Control = null
var _locked: bool = false     # death / victory: pause key disabled

func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_d: float) -> void:
	if Ctl.take("pause") and not _locked:
		if _panel == null:
			show_pause()
		else:
			hide_panel()

func _make(title: String, color: Color) -> VBoxContainer:
	hide_panel(false)
	_panel = Control.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.theme = UiTheme.make()
	var dim := ColorRect.new()
	dim.color = color
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(dim)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	c.add_child(v)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 64)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	add_child(_panel)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Ctl.reset()
	return v

func _btn(v: Control, text: String, fn: Callable) -> void:
	var b := UiTheme.button(text, 520)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(fn)
	v.add_child(b)

func hide_panel(resume: bool = true) -> void:
	if _panel:
		_panel.queue_free()
		_panel = null
	if resume:
		get_tree().paused = false
		if not Game.is_mobile:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		Ctl.reset()

func show_pause() -> void:
	var v := _make("ПАУЗА", Color(0, 0.05, 0.1, 0.6))
	_btn(v, "Продовжити", func(): hide_panel())
	_btn(v, "Налаштування", func(): _settings())
	_btn(v, "Головне меню", _to_menu)

func _settings() -> void:
	var v := _make("", Color(0, 0.05, 0.1, 0.75))
	v.get_child(0).queue_free()
	var sp := SettingsPanel.new()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(760, minf(get_viewport().get_visible_rect().size.y - 40.0, 680.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(sp)
	v.add_child(sc)
	sp.closed.connect(func(): show_pause())

func show_death() -> void:
	_locked = true
	var v := _make("ВИ ЗАГИНУЛИ", Color(0.35, 0.0, 0.0, 0.6))
	if Game.has_save():
		_btn(v, "З останнього збереження", _reload_save)
	_btn(v, "Почати спочатку", _restart_new)
	_btn(v, "Головне меню", _to_menu)

func show_victory(seconds: float) -> void:
	_locked = true
	var v := _make("МІСІЮ ВИКОНАНО", Color(0.0, 0.2, 0.25, 0.7))
	var is_record := Game.record_time(Game.mission_id, seconds)
	var l := Label.new()
	var acc := int(100.0 * Game.hits / maxf(Game.shots, 1.0))
	var masts := 0
	for k in Game.collected:
		if str(k).begins_with("mast_"):
			masts += 1
	l.text = ("НОВИЙ РЕКОРД ЧАСУ!\n" if is_record else "") + (["", "Ви відплили з острова.\n", "Полонену врятовано, паливний склад знищено.\n", "Село вистояло — усі хвилі відбито.\n"][Game.mission_id]) + "Ліквідовано найманців: %d\nВлучність: %d%%  |  Постріли в голову: %d\nРадіомачт знищено: %d з 3\nЗароблено: $%d (усього $%d)\nЧас: %d хв %02d с" % [Game.kills, acc, Game.heads, masts, Game.earned_this_mission, Game.money, int(seconds) / 60, int(seconds) % 60]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	Game.delete_save()
	_btn(v, "Нова гра", _restart_new)
	_btn(v, "Головне меню", _to_menu)

func _reload_save() -> void:
	Game.pending_load = Game.read_save()
	Game.mission_id = int(Game.pending_load.get("mission", 1))
	get_tree().paused = false
	get_tree().reload_current_scene()

func _restart_new() -> void:
	Game.pending_load = {}
	Game.delete_save()
	get_tree().paused = false
	get_tree().reload_current_scene()

func _to_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
