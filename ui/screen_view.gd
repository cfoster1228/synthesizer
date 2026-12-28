extends Control
## The device's screen. It shows one screen script at a time: either the one
## that belongs to the current mode, or (after tapping the screen) the
## chosen visual.
##
## Screens draw on a canvas about 480 by 240 units (400 or so wide on a
## phone, so words stay readable); it is scaled to the room there is.

const ScreenMod = preload("res://core/screen_mod.gd")

var mod: ScreenMod
var mod_id := ""
var show_visual := false
var _problem := ""
var _canvas: Control


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_canvas)
	add_child(_canvas)
	resized.connect(_fit)
	App.note_played.connect(_on_note)
	App.note_released.connect(_on_note_off)
	App.drum_played.connect(_on_drum)
	App.kick_played.connect(_on_kick)
	App.voice_played.connect(_on_voice)
	App.step_reached.connect(_on_step)
	App.changed.connect(_on_changed)
	pick()


func _fit() -> void:
	if size.x < 8.0:
		return                                  # not laid out yet
	var wide := 480.0 if size.x > 440.0 else 400.0
	var z := size.x / wide
	_canvas.scale = Vector2(z, z)
	_canvas.size = size / z
	if mod != null:
		mod.w = _canvas.size.x
		mod.h = _canvas.size.y


func _on_note(n: int, v: float) -> void:
	if mod != null:
		mod.note_on(n, v)


func _on_note_off(n: int) -> void:
	if mod != null:
		mod.note_off(n)


func _on_drum(d: int) -> void:
	if mod != null:
		mod.drum(d)


## FAM's kick counts as a kick drum for screens that react to drums.
func _on_kick(v: float) -> void:
	if mod != null:
		mod.kick(v)
		mod.drum(0)


func _on_voice(n: int) -> void:
	if mod != null:
		mod.voice(n)


func _on_step(step: int) -> void:
	if mod == null:
		return
	mod.beat(step)
	# drums played by the pattern should reach visuals too
	if bool(App.song["drum_on"]):
		var rows: Array = App.cur_pattern()["drums"]
		for d in rows.size():
			if int(rows[d][step]) > 0:
				mod.drum(d)


func _on_changed(what: String) -> void:
	if what == "mode" or what == "slot" or what == "mods" or what == "song":
		pick()


func kind_for_mode() -> String:
	if App.mode == "synth":
		return "synth:" + App.engine_id()
	return App.mode


func current_visual() -> String:
	var list := App.mods.visuals()
	var want := String(App.settings.get("visual", ""))
	if list.has(want):
		return want
	return list[0] if list.size() > 0 else ""


func pick() -> void:
	var id := current_visual() if show_visual else App.mods.screen_for(kind_for_mode())
	if id == "" and show_visual:
		show_visual = false
		id = App.mods.screen_for(kind_for_mode())
	if id == mod_id and mod != null:
		return
	mod_id = id
	mod = App.mods.make(id)
	_problem = "" if mod != null else "No screen for \"%s\"" % kind_for_mode()
	if mod != null:
		_fit()
		mod.time = 0.0
		mod.start()
	_canvas.queue_redraw()


func set_visual(on: bool) -> void:
	show_visual = on
	mod_id = ""
	mod = null
	pick()
	App.view_visual = show_visual
	App.changed.emit("view")


func _gui_input(ev: InputEvent) -> void:
	var pressed := false
	var pos := Vector2.ZERO
	if ev is InputEventScreenTouch:
		pressed = ev.pressed
		pos = ev.position
	elif ev is InputEventMouseButton and ev.device != InputEvent.DEVICE_ID_EMULATION and ev.button_index == MOUSE_BUTTON_LEFT:
		pressed = ev.pressed
		pos = ev.position
	else:
		return
	if mod != null:
		mod.touch(pos / _canvas.scale.x, pressed)
	if pressed:
		App.buzz(0.25)
		set_visual(not show_visual)
	accept_event()


func _process(dt: float) -> void:
	if mod != null:
		mod.time += dt
		mod.update(dt)
	_canvas.queue_redraw()


func _draw_canvas() -> void:
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), App.color("screen_bg"))
	if mod != null:
		mod.draw(_canvas)
	else:
		_canvas.draw_string(ThemeDB.fallback_font, Vector2(16, _canvas.size.y * 0.5), _problem, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, App.color("screen_dim"))
	if (App.hint.get("controls", []) as Array).has("screen"):
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		_canvas.draw_rect(Rect2(Vector2(2, 2), _canvas.size - Vector2(4, 4)), Color(App.color("hint"), 0.4 + 0.6 * pulse), false, 3.0)
