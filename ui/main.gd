extends Control
## Lays out the device and keeps every control in step with the App.
## Positions are in a fixed 1280 x 720 design space; Godot scales the whole
## thing to the window.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const ScreenView = preload("res://ui/screen_view.gd")
const InfoBar = preload("res://ui/info_bar.gd")
const Panels = preload("res://ui/panels.gd")
const LessonPlayer = preload("res://ui/lesson_player.gd")
const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Song = preload("res://core/song.gd")
const Fx = preload("res://core/audio/fx.gd")

const SCREEN_RECT := Rect2(40, 98, 480, 240)
const KNOB_X := 556.0
const KNOB_W := 172.0
const ROW1_Y := 354.0
const ROW2_Y := 406.0
const ROW_H := 44.0
const KEYS_RECT := Rect2(24, 462, 1232, 248)

var lessons: LessonPlayer
var info: InfoBar
var screen: ScreenView
var panels: Panels
var knobs: Array[W.Knob] = []
var tabs: Array[W.Btn] = []
var mode_btns: Dictionary = {}
var btn_rec: W.Btn
var btn_play: W.Btn
var btn_stop: W.Btn
var btn_loop: W.Btn
var btn_click: W.Btn
var tempo: W.Selector
var context: Control
var ctx: Dictionary = {}
var keys: W.Keys
var pads: W.Pads
var _rec_state := -1
var _play_state := -1


func _ready() -> void:
	lessons = LessonPlayer.new()
	lessons.name = "Lessons"
	add_child(lessons)

	info = InfoBar.new()
	info.lessons = lessons
	_place(info, Rect2(16, 6, 1248, 78))

	screen = ScreenView.new()
	_place(screen, SCREEN_RECT)

	for i in 4:
		var k := W.Knob.new(i)
		k.turned.connect(func(v: float): App.set_knob(i, v))
		_place(k, Rect2(KNOB_X + i * KNOB_W, 92, KNOB_W - 8, 190))
		knobs.append(k)
	for i in 5:
		var t := W.Btn.new("", "page%d" % i)
		t.small = true
		t.hit.connect(func(): App.set_page(i))
		_place(t, Rect2(KNOB_X + i * 137.0, 298, 131, 40))
		tabs.append(t)

	# row 1: modes, transport, tempo, panels
	var x := 24.0
	for m in App.MODES:
		var b := W.Btn.new(String(App.MODE_TITLES[m]), "mode_" + m)
		b.hit.connect(func(): App.set_mode(m))
		_place(b, Rect2(x, ROW1_Y, 88, ROW_H))
		mode_btns[m] = b
		x += 94.0
	x += 12.0
	btn_rec = _glyph_btn("rec", "rec", x, 68)
	btn_rec.accent = "rec"
	btn_rec.hit.connect(App.toggle_record)
	x += 74.0
	btn_play = _glyph_btn("play", "play", x, 68)
	btn_play.accent = "play"
	btn_play.hit.connect(App.toggle_play)
	x += 74.0
	btn_stop = _glyph_btn("stop", "stop", x, 68)
	btn_stop.hit.connect(App.stop)
	x += 74.0
	btn_loop = _glyph_btn("loop", "loop", x, 68)
	btn_loop.hit.connect(func(): App.set_loop_on(not bool(App.song["loop_on"])))
	x += 74.0
	btn_click = _glyph_btn("click", "click", x, 68)
	btn_click.hit.connect(func(): App.set_metronome(not bool(App.song["metronome"])))
	x += 80.0
	tempo = W.Selector.new("TEMPO", "tempo")
	tempo.step.connect(func(dir: int): App.set_tempo(float(App.song["bpm"]) + dir * 2.0))
	_place(tempo, Rect2(x, ROW1_Y, 124, ROW_H))
	x = 1018.0
	for which in ["learn", "mods", "file"]:
		var b := W.Btn.new(which.to_upper(), which)
		b.hit.connect(func(): panels.open(which))
		_place(b, Rect2(x, ROW1_Y, 74, ROW_H))
		x += 80.0

	context = Control.new()
	context.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(context, Rect2(0, ROW2_Y, 1280, ROW_H))

	keys = W.Keys.new()
	_place(keys, KEYS_RECT)
	pads = W.Pads.new()
	_place(pads, KEYS_RECT)

	panels = Panels.new()
	panels.lessons = lessons
	panels.screen = screen
	add_child(panels)

	App.changed.connect(_on_changed)
	App.request_view.connect(screen.set_visual)
	_build_context()
	_refresh_all()

	var args := OS.get_cmdline_user_args()
	# test helpers: "-- --tour=<folder>" takes screenshots, "-- --solve" plays every lesson
	for a in args:
		var helper := ""
		if a.begins_with("--tour"):
			helper = "res://tests/tour.gd"
		elif a.begins_with("--solve"):
			helper = "res://tests/lesson_solver.gd"
		elif a.begins_with("--selftest"):
			helper = "res://tests/selftest.gd"
		if helper != "":
			var node: Node = load(helper).new()
			node.set("main", self)
			node.set("arg", a)
			add_child(node)
	if args.is_empty() and (App.settings["lessons_done"] as Dictionary).is_empty() and not bool(App.settings.get("welcomed", false)):
		App.settings["welcomed"] = true
		App.save_settings()
		panels.open("learn")


func _place(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size
	add_child(c)


func _glyph_btn(glyph: String, hint: String, x: float, w: float) -> W.Btn:
	var b := W.Btn.new("", hint)
	b.glyph = glyph
	_place(b, Rect2(x, ROW1_Y, w, ROW_H))
	return b


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), App.color("body"))
	# the screen sits in a bezel; the knobs in a shallow tray
	Draw.box(self, Rect2(24, 90, 512, 256), App.color("panel_lo"), 14.0, 2.0, App.color("edge"))
	Draw.box(self, Rect2(546, 90, 710, 256), App.color("panel"), 14.0)
	draw_line(Vector2(24, ROW2_Y + ROW_H + 6), Vector2(1256, ROW2_Y + ROW_H + 6), App.color("panel"), 2.0)


# ---------------------------------------------------------- context row

func _add(c: Control, x: float, w: float) -> float:
	c.position = Vector2(x, 0)
	c.size = Vector2(w, ROW_H)
	context.add_child(c)
	return x + w + 8.0


func _build_context() -> void:
	for c in context.get_children():
		context.remove_child(c)
		c.queue_free()
	ctx = {}
	var x := 24.0
	match App.mode:
		"synth":
			var eng := W.Selector.new("ENGINE", "engine")
			eng.step.connect(App.step_engine)
			x = _add(eng, x, 176)
			ctx["engine"] = eng
			var slots: Array = []
			for i in Cfg.SLOTS:
				var b := W.Btn.new(str(i + 1), "slot%d" % (i + 1))
				b.hit.connect(func(): App.set_slot(i))
				x = _add(b, x, 44) - 4.0
				slots.append(b)
			ctx["slots"] = slots
			x += 6.0
			var fx := W.Selector.new("EFFECT", "fx")
			fx.step.connect(func(dir: int): App.set_fx(int(App.slot()["fx"]) + dir))
			x = _add(fx, x, 124)
			ctx["fx"] = fx
			var oct := W.Selector.new("OCTAVE", "octave")
			oct.step.connect(func(dir: int): App.set_octave(int(App.song["octave"]) + dir))
			x = _add(oct, x, 88)
			ctx["octave"] = oct
			var lock := W.Btn.new("LOCK", "lock")
			lock.hit.connect(func(): App.set_lock(not bool(App.song["lock"])))
			x = _add(lock, x, 62)
			ctx["lock"] = lock
			var key := W.Selector.new("KEY", "key")
			key.step.connect(func(dir: int): App.set_key(int(App.song["key"]) + dir))
			x = _add(key, x, 82)
			ctx["key"] = key
			var scale_sel := W.Selector.new("SCALE", "scale")
			scale_sel.step.connect(App.step_scale)
			x = _add(scale_sel, x, 164)
			ctx["scale"] = scale_sel
			var chord := W.Btn.new("CHORD", "chord")
			chord.hit.connect(func(): App.set_chord(int(App.song["chord"]) + 1))
			x = _add(chord, x, 1256.0 - x)
			ctx["chord"] = chord
		"drum", "seq":
			var steps := W.Steps.new()
			steps.step_hit.connect(_on_step_hit)
			x = _add(steps, x, 872)
			ctx["steps"] = steps
			var pat := W.Selector.new("PATTERN", "pattern")
			pat.step.connect(func(dir: int): App.set_pattern(posmod(int(App.song["pattern"]) + dir, Cfg.PATTERNS)))
			x = _add(pat, x, 110)
			ctx["pattern"] = pat
			var run := W.Btn.new("RUN", "run")
			var which := "drum_on" if App.mode == "drum" else "seq_on"
			run.hit.connect(func(): App.set_pattern_run(which, not bool(App.song[which])))
			x = _add(run, x, 70)
			ctx["run"] = run
			var clear := W.Btn.new("CLEAR", "clear")
			clear.hit.connect(_on_clear)
			x = _add(clear, x, 1256.0 - x)
			ctx["clear"] = clear
		"tape", "mix":
			var tracks: Array = []
			for t in Cfg.TRACKS:
				var b := W.Btn.new("TRACK %d" % (t + 1), "track%d" % (t + 1))
				b.hit.connect(func(): App.set_track(t))
				x = _add(b, x, 96)
				tracks.append(b)
			ctx["tracks"] = tracks
			x += 8.0
			var mute := W.Btn.new("MUTE", "mute")
			mute.hit.connect(func(): App.toggle_mute(int(App.song["track"])))
			x = _add(mute, x, 80)
			ctx["mute"] = mute
			var undo := W.Btn.new("UNDO TAKE", "undo")
			undo.hit.connect(App.undo_take)
			x = _add(undo, x, 110)
			var erase := W.Btn.new("ERASE", "erase")
			erase.hit.connect(func(): App.erase_track(int(App.song["track"])))
			x = _add(erase, x, 84)
			var count := W.Btn.new("COUNT-IN", "count_in")
			count.hit.connect(func(): App.set_count_in(not bool(App.song["count_in"])))
			x = _add(count, x, 104)
			ctx["count"] = count
			var rew := W.Btn.new("", "rewind")
			rew.glyph = "rewind"
			rew.hit.connect(func():
				App.engine.rewind()
				App.changed.emit("transport")
			)
			x = _add(rew, x, 60)
			var export_btn := W.Btn.new("EXPORT WAV", "export")
			export_btn.hit.connect(func(): App.export_wav("", 4))
			_add(export_btn, 1256.0 - 132.0, 132)
	_refresh_context()


func _on_step_hit(i: int) -> void:
	if App.mode == "drum":
		App.toggle_drum_step(i)
	else:
		App.select_step(i)


func _on_clear() -> void:
	if App.mode == "drum":
		App.clear_pattern("drums")
	elif App.sel_step >= 0:
		App.clear_step(App.sel_step)
	else:
		App.clear_pattern("notes")


# -------------------------------------------------------------- refresh

func _on_changed(what: String) -> void:
	match what:
		"mode":
			_build_context()
			_refresh_all()
		"song", "theme", "mods":
			_build_context()
			_refresh_all()
			queue_redraw()
		"page", "knobs":
			_refresh_knobs()
		"transport", "tape":
			_refresh_transport()
			_refresh_context()
			_refresh_knobs()
		_:
			_refresh_context()
			if what == "scale" or what == "slot":
				keys.refresh()
				_refresh_knobs()
			if what == "tape" or what == "mix" or what == "select":
				_refresh_knobs()


func _refresh_all() -> void:
	for m in mode_btns:
		(mode_btns[m] as W.Btn).set_lit(m == App.mode)
	keys.visible = App.mode != "drum"
	pads.visible = App.mode == "drum"
	keys.refresh()
	pads.queue_redraw()
	_refresh_knobs()
	_refresh_transport()
	_refresh_context()
	info.queue_redraw()
	for c in get_children():
		if c is W.Widget:
			c.queue_redraw()


func _refresh_knobs() -> void:
	var infos: Array = App.knob_info()
	for i in 4:
		knobs[i].set_info(infos[i], i == App.sel_knob)
	var pages := App.pages()
	for i in tabs.size():
		tabs[i].visible = i < pages.size()
		if i < pages.size():
			tabs[i].set_text(pages[i])
			tabs[i].set_lit(i == App.page)
			tabs[i].hint_name = "page_" + pages[i]


func _refresh_transport() -> void:
	btn_loop.set_lit(bool(App.song["loop_on"]))
	btn_click.set_lit(bool(App.song["metronome"]))
	tempo.set_text("%d" % int(App.song["bpm"]))
	_rec_state = -1
	_play_state = -1


func _refresh_context() -> void:
	match App.mode:
		"synth":
			if not ctx.has("engine"):
				return
			(ctx["engine"] as W.Selector).set_text(String(App.engine_info()["name"]))
			var slots: Array = ctx["slots"]
			for i in slots.size():
				(slots[i] as W.Btn).set_lit(i == int(App.song["slot"]))
			(ctx["fx"] as W.Selector).set_text(Fx.NAMES[int(App.slot()["fx"])])
			(ctx["octave"] as W.Selector).set_text(str(int(App.song["octave"])))
			(ctx["lock"] as W.Btn).set_lit(bool(App.song["lock"]))
			(ctx["key"] as W.Selector).set_text(Theory.pitch_class_name(int(App.song["key"])))
			(ctx["scale"] as W.Selector).set_text(String(App.song["scale"]))
			var ch := int(App.song["chord"])
			(ctx["chord"] as W.Btn).set_text(["CHORD", "CHORD 3", "CHORD 4"][ch])
			(ctx["chord"] as W.Btn).set_lit(ch > 0)
		"drum", "seq":
			if not ctx.has("steps"):
				return
			var levels := PackedInt32Array()
			levels.resize(Cfg.STEPS)
			var pat := App.cur_pattern()
			if App.mode == "drum":
				for i in Cfg.STEPS:
					levels[i] = int(pat["drums"][App.sel_drum][i])
				(ctx["steps"] as W.Steps).set_state(levels, -1)
				(ctx["run"] as W.Btn).set_lit(bool(App.song["drum_on"]))
			else:
				for i in Cfg.STEPS:
					levels[i] = 0 if pat["notes"][i] == null else 1
				(ctx["steps"] as W.Steps).set_state(levels, App.sel_step)
				(ctx["run"] as W.Btn).set_lit(bool(App.song["seq_on"]))
				(ctx["clear"] as W.Btn).set_text("ERASE STEP" if App.sel_step >= 0 else "CLEAR")
			(ctx["pattern"] as W.Selector).set_text(str(int(App.song["pattern"]) + 1))
		"tape", "mix":
			if not ctx.has("tracks"):
				return
			var tracks: Array = ctx["tracks"]
			var t_sel := int(App.song["track"])
			for t in tracks.size():
				(tracks[t] as W.Btn).set_lit(t == t_sel)
			(ctx["mute"] as W.Btn).set_lit(int(App.song["mutes"][t_sel]) != 0)
			(ctx["count"] as W.Btn).set_lit(bool(App.song["count_in"]))


func _process(_dt: float) -> void:
	# things the audio thread changes on its own
	var e = App.engine
	var rec := 2 if e.recording else (1 if e.count_in_left > 0 else 0)
	if rec == 1:
		rec = 1 + (int(Time.get_ticks_msec() / 250.0) % 2) * 10
	if rec != _rec_state:
		_rec_state = rec
		btn_rec.set_lit(rec == 2 or rec == 11)
	var play := 1 if e.playing else 0
	if play != _play_state:
		_play_state = play
		btn_play.set_lit(e.playing)
	if ctx.has("steps"):
		(ctx["steps"] as W.Steps).set_playhead(e.cur_step if e.playing else -1)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.physical_keycode == KEY_F11:
		var mode := DisplayServer.window_get_mode()
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if mode == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)
