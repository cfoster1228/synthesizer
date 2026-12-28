extends Control
## The strip along the top. Normally it names the notes and chords being
## played, and holds the pattern buttons in the modes that have patterns;
## during a lesson it becomes the teacher.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")

var lessons: Node
var _toast := ""
var _toast_until := 0
var _toast_at := 0
var _back: W.Btn
var _hear: W.Btn
var _next: W.Btn
var _close: W.Btn
var _pattern: W.Selector
var _run: W.Btn
var _clear: W.Btn
var _last_sig := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_back = _make("", "lesson_back", "left")
	_hear = _make("HEAR IT", "lesson_hear", "")
	_next = _make("NEXT", "lesson_next", "")
	_close = _make("X", "lesson_close", "")
	_back.hit.connect(func(): lessons.back())
	_hear.hit.connect(func(): lessons.replay_demo())
	_next.hit.connect(func(): lessons.next())
	_close.hit.connect(func(): lessons.stop())
	_pattern = W.Selector.new("PATTERN", "pattern")
	_pattern.step.connect(func(dir: int): App.set_pattern(posmod(int(App.song["pattern"]) + dir, Cfg.PATTERNS)))
	add_child(_pattern)
	_run = _make("RUN", "run", "")
	_run.hit.connect(func(): App.set_pattern_run(_which_run(), not bool(App.song[_which_run()])))
	_clear = _make("CLEAR", "clear", "")
	_clear.hit.connect(_on_clear)
	App.toast.connect(show_toast)
	# a message steps aside once it has been up for a moment and someone plays
	App.note_played.connect(func(_n: int, _v: float):
		if Time.get_ticks_msec() - _toast_at > 1500:
			_toast_until = 0)
	App.changed.connect(func(what: String):
		if what in ["mode", "pattern", "song", "select", "fam", "theme"]:
			_layout())
	lessons.updated.connect(_layout)
	resized.connect(_layout)
	_layout()


func _make(text: String, hint: String, glyph: String) -> W.Btn:
	var b := W.Btn.new(text, hint)
	b.glyph = glyph
	b.small = true
	add_child(b)
	return b


func _which_run() -> String:
	match App.mode:
		"drum": return "drum_on"
		"fam": return "fam_on" if App.part == "voice" else "kick_on"
	return "seq_on"


func _on_clear() -> void:
	match App.mode:
		"drum":
			App.clear_pattern("drums")
		"fam":
			App.clear_pattern("fam")
			App.toast.emit("FAM's steps are cleared. UNDO on the DICE page brings them back.")
		"seq":
			if App.sel_step >= 0:
				App.clear_step(App.sel_step)
			else:
				App.clear_pattern("notes")


func show_toast(text: String) -> void:
	_toast = text
	_toast_at = Time.get_ticks_msec()
	_toast_until = _toast_at + 4500
	queue_redraw()


func _slim() -> bool:
	return size.y < 48.0


func _tools_width() -> float:
	return (_clear.position.x + _clear.size.x - _pattern.position.x) if _pattern.visible else 0.0


func refresh_tools() -> void:
	_pattern.set_text(str(int(App.song["pattern"]) + 1))
	_run.set_lit(bool(App.song[_which_run()]))
	_clear.set_text("ERASE STEP" if App.mode == "seq" and App.sel_step >= 0 else "CLEAR")


func _layout() -> void:
	var on: bool = lessons.active()
	var bh := 32.0 if size.y > 70.0 else 30.0
	var y := size.y - bh - 5.0
	var x := size.x - 6.0
	_close.visible = on
	_next.visible = on
	_hear.visible = on and lessons.has_demo()
	_back.visible = on and lessons.index > 0 and not lessons.completed
	for it: Array in [[_close, 34.0], [_next, 86.0 if lessons.completed else 62.0], [_hear, 68.0], [_back, 34.0]]:
		x -= float(it[1])
		it[0].position = Vector2(x, y)
		it[0].size = Vector2(it[1], bh)
		x -= 5.0
	_next.set_text("NEXT LESSON" if lessons.completed and lessons.next_lesson_id() != "" else ("DONE" if lessons.completed else ("NEXT" if lessons.solved else "SKIP")))
	_next.set_lit(lessons.solved)
	var tools: bool = not on and App.mode in ["drum", "seq", "fam"]
	_pattern.visible = tools
	_run.visible = tools
	_clear.visible = tools
	if tools:
		var h := size.y if _slim() else size.y - 14.0
		var top := (size.y - h) * 0.5
		var widths := [104.0, 52.0, 76.0] if _slim() else [130.0, 74.0, 104.0]
		x = size.x - (0.0 if _slim() else 8.0)
		var i := 2
		for c: Control in [_clear, _run, _pattern]:
			x -= widths[i]
			c.position = Vector2(x, top)
			c.size = Vector2(widths[i], h)
			x -= 5.0
			i -= 1
		refresh_tools()
	queue_redraw()


func _process(_dt: float) -> void:
	# redraw only when what we show has changed
	var sig := "%s|%s|%d|%s|%d|%d" % [
		str(App.sounding_notes()), App.project_name, int(Time.get_ticks_msec() < _toast_until),
		App.busy, int(App.progress * 100.0), int(App.engine.pos) >> 12,
	]
	if sig != _last_sig:
		_last_sig = sig
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if _pattern.visible and _slim():
		r.size.x = _pattern.position.x - 5.0
	Draw.box(self, r, App.color("panel_lo"), 10.0)
	if lessons.active():
		_draw_lesson()
	else:
		_draw_status()


## What is sounding, in words: a headline and a detail.
func _words() -> Array:
	var notes: Array = App.sounding_notes()
	var key := int(App.song["key"])
	var scale_name := String(App.song["scale"])
	var where := "%s %s" % [Theory.pitch_class_name(key), scale_name]
	if notes.is_empty():
		return [where, Theory.scale_note_names(key, scale_name), false]
	var names: PackedStringArray = []
	for n in notes:
		names.append(Theory.note_name(int(n)))
	var line := "  ".join(names)
	var detail := ""
	if notes.size() == 1:
		var deg := Theory.degree_of(int(notes[0]), key, scale_name)
		detail = ("note %d of %s" % [deg + 1, where]) if deg >= 0 else ("not in %s" % where)
	else:
		var chord := Theory.detect_chord(notes)
		if not chord.is_empty():
			if String(chord["quality"]) == "interval":
				detail = "interval: " + String(chord["words"])
			else:
				line += "  =  " + String(chord["name"])
				detail = String(chord["words"])
				var rn := Theory.roman(chord, key, scale_name)
				if rn != "":
					detail += ", chord %s in %s" % [rn, where]
	return [line, detail, true]


func _draw_status() -> void:
	var ink := App.color("label")
	var dim := App.color("label_dim")
	var words := _words()
	var right := size.x - 10.0
	if _pattern.visible:
		right = _pattern.position.x - 12.0
	var cy := size.y * 0.5
	# a toothed wheel that turns while music plays
	var z := 0.62 if _slim() else 1.0
	var c := Vector2(20.0 if _slim() else 34.0, cy)
	for i in 8:
		var a := TAU * i / 8.0 + Time.get_ticks_msec() / 4000.0 * (1.0 if App.engine.playing else 0.0)
		draw_line(c + Vector2(cos(a), sin(a)) * 9.0 * z, c + Vector2(cos(a), sin(a)) * 16.0 * z, App.color("screen_c"), 5.0 * z, true)
	draw_circle(c, 11.0 * z, App.color("screen_c"), true, -1.0, true)
	draw_circle(c, 4.5 * z, App.color("panel_lo"), true, -1.0, true)
	var x := 40.0 if _slim() else 62.0
	var now := Time.get_ticks_msec()

	if App.busy != "":
		Draw.label(self, Vector2(x, cy + 5.0), "%s  %d%%" % [App.busy, int(App.progress * 100.0)], 15, App.color("screen_c"))
		var bar := Rect2(x + 150.0, cy - 3.0, maxf(right - x - 160.0, 40.0), 6.0)
		draw_rect(bar, App.color("button"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * App.progress, bar.size.y)), App.color("screen_c"))
		return
	if now < _toast_until:
		var font := ThemeDB.fallback_font
		var fs := 13 if _slim() else 15
		var room := right - x
		var lines := 1 if font.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= room else 2
		if lines == 2 and _slim():
			fs = 12
		draw_multiline_string(font, Vector2(x, cy + (5.0 if lines == 1 else -2.0)), _toast, HORIZONTAL_ALIGNMENT_LEFT, room, fs, 2, App.color("screen_b"))
		return

	if not _pattern.visible:                       # where we are in the song
		var bbs: Array = App.engine.position_bbs()
		var place := "bar %d.%d" % [bbs[0], bbs[1]]
		if _slim():
			Draw.label(self, Vector2(right, cy + 5.0), place, 14, ink, 2)
			right -= 70.0
		else:
			Draw.label(self, Vector2(right - 4.0, cy + 0.0), place, 20, ink, 2)
			Draw.label(self, Vector2(right - 4.0, cy + 19.0), "%s   %d bpm" % [App.project_name, int(App.song["bpm"])], 13, dim, 2)
			right -= 190.0
	var bright := App.color("screen_c") if words[2] else ink
	if _slim():
		var fs := 15
		var tw := ThemeDB.fallback_font.get_string_size(words[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		Draw.fit(self, Vector2(x, cy + 5.0), words[0], fs, bright, right - x, 0)
		if right - x - tw > 90.0:
			Draw.fit(self, Vector2(x + tw + 14.0, cy + 5.0), words[1], 12, dim, right - x - tw - 14.0, 0)
	else:
		Draw.fit(self, Vector2(x, cy), words[0], 20, bright, right - x, 0)
		Draw.fit(self, Vector2(x, cy + 19.0), words[1], 13, dim, right - x, 0)


## How big the lesson's letters can be. Long texts first push out the heading
## (the result is then negative), and only then get smaller letters.
func lesson_font_size(text: String, room: float) -> int:
	var font := ThemeDB.fallback_font
	var fs := 14 if size.y < 74.0 else 16
	if font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, room, fs).y <= size.y - 17.0:
		return fs
	while fs > 10 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, room, fs).y > size.y - 7.0:
		fs -= 1
	return -fs


func _draw_lesson() -> void:
	var font := ThemeDB.fallback_font
	var ink := App.color("label")
	var gold := App.color("hint")
	var cur: Dictionary = lessons.current
	var tight := size.y < 74.0
	var heading := true
	var buttons := 74.0 + 34.0 + 12.0
	if _hear.visible:
		buttons += 73.0
	if _back.visible:
		buttons += 39.0
	if lessons.completed:
		Draw.label(self, Vector2(10, 36), "Lesson complete.", 19, ink)
		var nid: String = lessons.next_lesson_id()
		var tail := "That was the last one. Go make something." if nid == "" else "Up next: " + String(lessons.lessons[lessons.lesson_index(nid)]["title"])
		Draw.label(self, Vector2(10, 56), tail, 13, App.color("label_dim"))
	else:
		var text: String = lessons.words()
		var room := size.x - buttons - 18.0
		var fs := lesson_font_size(text, room)
		heading = fs > 0
		fs = absi(fs)
		var top := 17.0
		if not heading:
			top = (size.y - font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, room, fs).y) * 0.5
		draw_multiline_string(font, Vector2(10, top + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, room, fs, -1, ink)
	if heading:
		Draw.label(self, Vector2(10, 13), ("%s   %s" % [String(cur.get("unit", "")), String(cur.get("title", ""))]).to_upper(), 10, gold)
	# progress dots, and a word about what you just played
	var n: int = lessons.step_count()
	var rx := size.x - 8.0
	var dot := minf(11.0, 150.0 / maxi(n, 1))
	for i in n:
		var p := Vector2(rx - (n - i) * dot + dot * 0.5, 10)
		var done: bool = i < lessons.index or lessons.completed
		draw_circle(p, 3.0, gold if done else (ink if i == lessons.index else App.color("button")), true, -1.0, true)
	if lessons.feedback != "" and not lessons.completed:
		var col := App.color("screen_b") if lessons.feedback_good else gold
		Draw.fit(self, Vector2(rx - minf(buttons, 260.0), size.y - (42.0 if tight else 44.0)), lessons.feedback, 12, col, minf(buttons, 260.0) + 2.0, 0)
