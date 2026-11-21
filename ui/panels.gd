extends Control
## The three pop-up panels: LEARN (lessons), MODS (screens and themes) and
## FILE (projects, export, sampler, set-up). Built from ordinary Godot
## controls.

const Cfg = preload("res://core/config.gd")

var lessons: Node
var screen: Control
var _panel: PanelContainer
var _body: VBoxContainer
var _title: Label
var _which := ""
var _file_dialog: FileDialog
var _laps := 4
var _lesson_list: ItemList
var _lesson_ids: Array = []
var _lesson_info: Label


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = _make_theme()
	_panel = PanelContainer.new()
	_panel.position = Vector2(240, 60)
	_panel.size = Vector2(800, 600)
	add_child(_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	_panel.add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(close)
	head.add_child(close_btn)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_body)
	App.changed.connect(_on_changed)


func _on_changed(what: String) -> void:
	if what == "theme":
		theme = _make_theme()
	if visible and _which == "file" and (what == "song" or what == "sample"):
		open("file")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		close()


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	_which = ""


func open(which: String) -> void:
	_which = which
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	match which:
		"learn":
			_build_learn()
		"mods":
			_build_mods()
		"file":
			_build_file()
	visible = true


# --------------------------------------------------------------- helpers

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var panel := StyleBoxFlat.new()
	panel.bg_color = App.color("panel")
	panel.set_corner_radius_all(16)
	panel.set_border_width_all(2)
	panel.border_color = App.color("edge")
	t.set_stylebox("panel", "PanelContainer", panel)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = App.color("button")
		if state == "hover":
			sb.bg_color = App.color("button").lightened(0.1)
		elif state == "pressed":
			sb.bg_color = App.color("button_on")
		elif state == "disabled":
			sb.bg_color = App.color("panel_lo")
		elif state == "focus":
			sb.bg_color = Color.TRANSPARENT
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 9
		sb.content_margin_bottom = 9
		t.set_stylebox(state, "Button", sb)
	t.set_color("font_color", "Button", App.color("button_text"))
	t.set_color("font_hover_color", "Button", App.color("button_text"))
	t.set_color("font_pressed_color", "Button", App.color("button_text_on"))
	t.set_color("font_disabled_color", "Button", App.color("label_dim"))
	t.set_color("font_color", "Label", App.color("label"))
	var field := StyleBoxFlat.new()
	field.bg_color = App.color("panel_lo")
	field.set_corner_radius_all(8)
	field.content_margin_left = 12
	field.content_margin_right = 12
	field.content_margin_top = 8
	field.content_margin_bottom = 8
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field)
	t.set_color("font_color", "LineEdit", App.color("label"))
	t.set_stylebox("panel", "ItemList", field)
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	var sel := StyleBoxFlat.new()
	sel.bg_color = App.color("button")
	sel.set_corner_radius_all(6)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	t.set_color("font_color", "ItemList", App.color("label"))
	t.set_color("font_selected_color", "ItemList", App.color("screen_c"))
	t.set_color("font_disabled_color", "ItemList", App.color("screen_b"))
	t.set_constant("v_separation", "ItemList", 6)
	return t


func _label(text: String, dim: bool = false, size_px: int = 16) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size_px)
	if dim:
		l.add_theme_color_override("font_color", App.color("label_dim"))
	return l


func _heading(text: String) -> Label:
	var l := _label(text.to_upper(), false, 13)
	l.add_theme_color_override("font_color", App.color("hint"))
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	if action.is_valid():
		b.pressed.connect(action)
	return b


func _row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	return h


# ------------------------------------------------------------------ learn

func _build_learn() -> void:
	_title.text = "Lessons"
	_body.add_child(_label("Each lesson takes a few minutes. The instrument listens while you play and moves on when you get it. Start at the top if this is all new.", true, 15))
	var row := _row()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	_lesson_list = ItemList.new()
	_lesson_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lesson_list.size_flags_stretch_ratio = 1.2
	_lesson_list.custom_minimum_size = Vector2(380, 380)
	row.add_child(_lesson_list)
	_lesson_ids.clear()
	var unit := ""
	var number := 0
	var suggested: String = lessons.suggested()
	var select := -1
	for l in lessons.lessons:
		if String(l["unit"]) != unit:
			unit = String(l["unit"])
			var h := _lesson_list.add_item(unit.to_upper())
			_lesson_list.set_item_disabled(h, true)
			_lesson_list.set_item_selectable(h, false)
			_lesson_ids.append("")
		number += 1
		var done: bool = lessons.is_done(String(l["id"]))
		var idx := _lesson_list.add_item("  %s %d.  %s" % ["✓" if done else "   ", number, String(l["title"])])
		_lesson_ids.append(String(l["id"]))
		if String(l["id"]) == suggested:
			select = idx
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 12)
	row.add_child(side)
	_lesson_info = _label("", false, 16)
	_lesson_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(_lesson_info)
	side.add_child(_button("Start this lesson", _start_selected))
	_lesson_list.item_selected.connect(_show_lesson)
	_lesson_list.item_activated.connect(func(_i: int): _start_selected())
	if select >= 0:
		_lesson_list.select(select)
		_lesson_list.ensure_current_is_visible()
		_show_lesson(select)


func _show_lesson(i: int) -> void:
	var id: String = _lesson_ids[i]
	var li: int = lessons.lesson_index(id)
	if li < 0:
		return
	var l: Dictionary = lessons.lessons[li]
	_lesson_info.text = "%s\n\n%s\n\nAbout %d minutes, %d steps." % [
		String(l["title"]), String(l.get("summary", "")), int(l.get("minutes", 3)), (l["steps"] as Array).size(),
	]


func _start_selected() -> void:
	var picked := _lesson_list.get_selected_items()
	if picked.is_empty():
		return
	var id: String = _lesson_ids[picked[0]]
	if id != "":
		close()
		lessons.start(id)


# ------------------------------------------------------------------- mods

func _build_mods() -> void:
	_title.text = "Mods"
	_body.add_child(_label("Every screen on this device is a small script, and you can add your own. Tap the device's screen to flip between the working screen and the visual chosen here.", true, 15))
	var row := _row()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	left.add_child(_heading("Visuals"))
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(320, 250)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(list)
	var ids: PackedStringArray = App.mods.visuals()
	var current: String = screen.current_visual()
	for id in ids:
		var e: Dictionary = App.mods.screens[id]
		var i := list.add_item(String(e["title"]) + ("   (yours)" if e["user"] else ""))
		if id == current:
			list.select(i)
	list.item_selected.connect(func(i: int):
		App.settings["visual"] = ids[i]
		App.save_settings()
		screen.set_visual(true))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	row.add_child(right)
	right.add_child(_heading("Theme"))
	var themes := ItemList.new()
	themes.custom_minimum_size = Vector2(300, 120)
	right.add_child(themes)
	var theme_ids: Array = App.mods.themes.keys()
	for id in theme_ids:
		var i := themes.add_item(String(App.mods.themes[id].get("name", id)))
		if id == String(App.settings["theme"]):
			themes.select(i)
	themes.item_selected.connect(func(i: int):
		App.set_theme(String(theme_ids[i]))
		App.save_settings())
	right.add_child(_heading("Your mods folder"))
	right.add_child(_label(App.mods.user_path(), true, 12))
	var buttons := _row()
	right.add_child(buttons)
	buttons.add_child(_button("Open folder", func(): OS.shell_open(App.mods.user_path())))
	buttons.add_child(_button("Reload mods", _reload_mods))
	var replaced: PackedStringArray = []
	for id in App.mods.screens:
		var e: Dictionary = App.mods.screens[id]
		if e["user"] and e["kind"] != "visual":
			replaced.append("%s replaces the %s screen" % [e["title"], e["kind"]])
	if not replaced.is_empty():
		right.add_child(_label("\n".join(replaced), true, 13))
	if not App.mods.errors.is_empty():
		var err := _label("\n".join(App.mods.errors), false, 13)
		err.add_theme_color_override("font_color", App.color("rec"))
		right.add_child(err)


func _reload_mods() -> void:
	App.mods.scan()
	lessons.load_all()
	App.set_theme(String(App.settings["theme"]))
	App.changed.emit("mods")
	App.toast.emit("Mods reloaded.")
	open("mods")


# ------------------------------------------------------------------- file

func _build_file() -> void:
	_title.text = "File"
	# project
	_body.add_child(_heading("Project"))
	var row := _row()
	_body.add_child(row)
	var name_edit := LineEdit.new()
	name_edit.text = App.project_name
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.placeholder_text = "project name"
	row.add_child(name_edit)
	row.add_child(_button("Save", func(): App.save_project(name_edit.text)))
	var new_btn := _button("New", Callable())
	new_btn.pressed.connect(func():
		# starting over wipes the tape, so ask twice
		if new_btn.text == "New":
			new_btn.text = "Erase everything?"
		else:
			App.new_project()
			close()
	)
	row.add_child(new_btn)
	var projects: PackedStringArray = App.list_projects()
	if not projects.is_empty():
		var open_row := _row()
		_body.add_child(open_row)
		var list := ItemList.new()
		list.custom_minimum_size = Vector2(300, 84)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for p in projects:
			list.add_item(p)
		open_row.add_child(list)
		open_row.add_child(_button("Open", func():
			var picked := list.get_selected_items()
			if not picked.is_empty():
				close()
				App.load_project(projects[picked[0]])))
	# export
	_body.add_child(_heading("Export song as a WAV file"))
	var ex := _row()
	_body.add_child(ex)
	var what := "the loop, played %d times" % _laps if bool(App.song["loop_on"]) else "the whole tape"
	var info := _label("Exports %s (%.0f seconds)." % [what, App.export_length(_laps) / float(Cfg.SR)], true, 14)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ex.add_child(info)
	if bool(App.song["loop_on"]):
		ex.add_child(_button("Laps: %d" % _laps, func():
			_laps = 1 if _laps >= 8 else _laps * 2
			open("file")))
	ex.add_child(_button("Export", func():
		close()
		App.export_wav("", _laps)))
	if App.last_export != "":
		var shown := _row()
		_body.add_child(shown)
		var path_label := _label(App.last_export, true, 12)
		path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shown.add_child(path_label)
		shown.add_child(_button("Show in folder", func(): OS.shell_show_in_file_manager(App.last_export)))
	# sampler
	_body.add_child(_heading("Sampler sound"))
	var smp := _row()
	_body.add_child(smp)
	var seconds: float = App.engine.synth.sample_len / float(Cfg.SR)
	var smp_info := _label("Current sample: %.1f seconds. Pick the Sampler engine to play it." % seconds, true, 14)
	smp_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	smp.add_child(smp_info)
	smp.add_child(_button("Stop recording" if App.mic_recording else "Record from mic", func():
		if App.mic_recording:
			App.mic_stop()
		else:
			App.mic_start()
		open("file")))
	smp.add_child(_button("Load WAV", _pick_sample))
	# set-up
	_body.add_child(_heading("Set-up"))
	var setup := _row()
	_body.add_child(setup)
	var buffer := int(App.settings["buffer"])
	setup.add_child(_button("Audio buffer: %d ms" % int(round(buffer * 1000.0 / Cfg.SR)), func():
		var sizes := [768, 1280, 2048, 3072]
		var i := sizes.find(buffer)
		_set_buffer(sizes[(i + 1) % sizes.size()])))
	var trim := float(App.settings["latency_trim_ms"])
	setup.add_child(_button("Recording nudge: %+d ms" % int(trim), func():
		var t := trim + 10.0
		if t > 60.0:
			t = -40.0
		App.settings["latency_trim_ms"] = t
		App.update_latency()
		App.save_settings()
		open("file")))
	setup.add_child(_button("Key labels: %s" % ("on" if bool(App.settings["key_labels"]) else "off"), func():
		App.settings["key_labels"] = not bool(App.settings["key_labels"])
		App.save_settings()
		App.changed.emit("scale")
		open("file")))
	_body.add_child(_label("A bigger audio buffer cures crackling but makes keys feel slower. The nudge shifts recordings earlier (+) or later (-) if your takes land off the beat.", true, 13))


func _set_buffer(frames: int) -> void:
	App.settings["buffer"] = frames
	App.engine.target_fill = frames
	App.update_latency()
	App.save_settings()
	open("file")


func _pick_sample() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.filters = PackedStringArray(["*.wav ; WAV audio"])
		_file_dialog.use_native_dialog = true
		_file_dialog.size = Vector2i(760, 520)
		_file_dialog.file_selected.connect(func(path: String):
			App.load_sample_file(path)
			if visible:
				open("file"))
		add_child(_file_dialog)
	_file_dialog.popup_centered()
