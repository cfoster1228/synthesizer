extends Control
## The device's screen. It shows one screen script at a time: either the one
## that belongs to the current mode, or (after tapping the screen) the
## chosen visual.
##
## Screens draw on a canvas about 480 by 240 units (400 or so wide on a
## phone, so words stay readable); it is scaled to the room there is.

const ScreenMod = preload("res://core/screen_mod.gd")
const Shapes = preload("res://core/shapes.gd")

var mod: ScreenMod
var mod_id := ""
var show_visual := false
var _problem := ""
var _canvas: Control
var _waited := 0.0
var _awake_until := 0
var _caught := false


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
		var at := maxi(App.engine.pat_step, 0)
		for d in rows.size():
			if at < rows[d].size() and int(rows[d][at]) > 0:
				mod.drum(d)


func _on_changed(what: String) -> void:
	_awake_until = Time.get_ticks_msec() + 800
	if what == "mode" or what == "slot" or what == "mods" or what == "song" or what == "map":
		pick()


func kind_for_mode() -> String:
	if App.mode == "synth":
		return "synth:" + App.engine_id()
	if App.mode == "tape" and not App.song_map.is_empty():
		return "map"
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
	if _caught and mod != null and (ev is InputEventScreenDrag or (ev is InputEventMouseMotion and ev.device != InputEvent.DEVICE_ID_EMULATION)):
		mod.drag(ev.position / _canvas.scale.x)
		accept_event()
		return
	if ev is InputEventScreenTouch:
		pressed = ev.pressed
		pos = ev.position
	elif ev is InputEventMouseButton and ev.device != InputEvent.DEVICE_ID_EMULATION and ev.button_index == MOUSE_BUTTON_LEFT:
		pressed = ev.pressed
		pos = ev.position
	else:
		return
	if pressed:
		_caught = mod != null and mod.catches(pos / _canvas.scale.x)
	if mod != null:
		mod.touch(pos / _canvas.scale.x, pressed)
	if pressed and _caught:
		App.buzz(0.2)
	elif pressed:
		App.buzz(0.25)
		set_visual(not show_visual)
	accept_event()


## Screens move sixty times a second at most, even where the display is faster,
## and doze at ten while nothing sounds and nobody touches anything.
func _process(dt: float) -> void:
	_waited += dt
	if _waited < 0.0145:
		return
	var awake: bool = show_visual or App.engine.playing or float(App.engine.out_peak) > 0.0005 or App.mic_recording
	if not awake and _waited < 0.1 and Time.get_ticks_msec() > _awake_until:
		return
	if mod != null:
		mod.time += _waited
		mod.update(_waited)
	_waited = 0.0
	_canvas.queue_redraw()


func _draw_canvas() -> void:
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), App.color("screen_bg"))
	if mod != null:
		var outside := Shapes.pixels
		Shapes.pixels = outside * _canvas.scale.x
		mod.draw(_canvas)
		Shapes.pixels = outside
	else:
		_canvas.draw_string(ThemeDB.fallback_font, Vector2(16, _canvas.size.y * 0.5), _problem, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, App.color("screen_dim"))
	if (App.hint.get("controls", []) as Array).has("screen"):
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		_canvas.draw_rect(Rect2(Vector2(2, 2), _canvas.size - Vector2(4, 4)), Color(App.color("hint"), 0.4 + 0.6 * pulse), false, 3.0)
