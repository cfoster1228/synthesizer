extends Control
## The strip along the top. Normally it names the notes and chords being
## played; during a lesson it becomes the teacher.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")

var lessons: Node
var _toast := ""
var _toast_until := 0
var _back: W.Btn
var _hear: W.Btn
var _next: W.Btn
var _close: W.Btn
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
	App.toast.connect(show_toast)
	lessons.updated.connect(_layout)
	_layout()


func _make(text: String, hint: String, glyph: String) -> W.Btn:
	var b := W.Btn.new(text, hint)
	b.glyph = glyph
	b.small = true
	add_child(b)
	return b


func show_toast(text: String) -> void:
	_toast = text
	_toast_until = Time.get_ticks_msec() + 4500
	queue_redraw()


func _layout() -> void:
	var on: bool = lessons.active()
	var y := size.y - 40.0
	var x := size.x - 12.0
	_close.visible = on
	_next.visible = on
	_hear.visible = on and lessons.has_demo()
	_back.visible = on and lessons.index > 0 and not lessons.completed
	x -= 38.0
	_close.position = Vector2(x, y)
	_close.size = Vector2(38, 32)
	x -= 106.0
	_next.position = Vector2(x, y)
	_next.size = Vector2(100, 32)
	_next.set_text("NEXT LESSON" if lessons.completed and lessons.next_lesson_id() != "" else ("DONE" if lessons.completed else ("NEXT" if lessons.solved else "SKIP")))
	_next.set_lit(lessons.solved)
	x -= 96.0
	_hear.position = Vector2(x, y)
	_hear.size = Vector2(90, 32)
	x -= 44.0
	_back.position = Vector2(x, y)
	_back.size = Vector2(38, 32)
	queue_redraw()


func _process(_dt: float) -> void:
	# redraw only when what we show has changed
	var sig := "%s|%s|%d|%s|%d|%d" % [
		str(App.sounding_notes()), App.project_name, int(Time.get_ticks_msec() < _toast_until),
		App.busy, int(App.progress * 100.0), App.engine.pos >> 12,
	]
	if sig != _last_sig:
		_last_sig = sig
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	Draw.box(self, r, App.color("panel_lo"), 12.0)
	if lessons.active():
		_draw_lesson()
	else:
		_draw_status()


func _draw_status() -> void:
	var ink := App.color("label")
	var dim := App.color("label_dim")
	# wordmark: a toothed wheel and the name
	var c := Vector2(34, size.y * 0.5)
	for i in 8:
		var a := TAU * i / 8.0 + Time.get_ticks_msec() / 4000.0 * (1.0 if App.engine.playing else 0.0)
		draw_line(c + Vector2(cos(a), sin(a)) * 9.0, c + Vector2(cos(a), sin(a)) * 16.0, App.color("screen_c"), 5.0, true)
	draw_circle(c, 11.0, App.color("screen_c"), true, -1.0, true)
	draw_circle(c, 4.5, App.color("panel_lo"), true, -1.0, true)
	Draw.label(self, Vector2(60, 34), Cfg.APP_NAME.to_upper(), 20, ink)
	Draw.label(self, Vector2(61, 54), App.project_name, 12, dim)

	# what is sounding, in words
	var notes: Array = App.sounding_notes()
	var key := int(App.song["key"])
	var scale_name := String(App.song["scale"])
	var x := 230.0
	if notes.is_empty():
		Draw.label(self, Vector2(x, 32), "%s %s" % [Theory.pitch_class_name(key), scale_name], 20, ink)
		Draw.label(self, Vector2(x, 54), "Scale notes:  " + Theory.scale_note_names(key, scale_name), 13, dim)
	else:
		var names: PackedStringArray = []
		for n in notes:
			names.append(Theory.note_name(int(n)))
		var chord := Theory.detect_chord(notes)
		var line := "  ".join(names)
		var detail := ""
		if notes.size() == 1:
			var deg := Theory.degree_of(int(notes[0]), key, scale_name)
			detail = ("Note %d of %s %s" % [deg + 1, Theory.pitch_class_name(key), scale_name]) if deg >= 0 else ("Not in %s %s" % [Theory.pitch_class_name(key), scale_name])
		elif not chord.is_empty():
			if String(chord["quality"]) == "interval":
				detail = "Interval: " + String(chord["words"])
			else:
				line += "    =  " + String(chord["name"])
				detail = String(chord["words"])
				var rn := Theory.roman(chord, key, scale_name)
				if rn != "":
					detail += "   (chord %s in %s %s)" % [rn, Theory.pitch_class_name(key), scale_name]
		Draw.label(self, Vector2(x, 32), line, 20, App.color("screen_c"))
		Draw.label(self, Vector2(x, 54), detail, 13, dim)

	# right side: messages, or where we are in the song
	var rx := size.x - 16.0
	if App.busy != "":
		Draw.label(self, Vector2(rx, 30), "%s  %d%%" % [App.busy, int(App.progress * 100.0)], 15, App.color("screen_c"), 2)
		draw_rect(Rect2(rx - 200, 42, 200, 6), App.color("button"))
		draw_rect(Rect2(rx - 200, 42, 200 * App.progress, 6), App.color("screen_c"))
	elif Time.get_ticks_msec() < _toast_until:
		draw_multiline_string(ThemeDB.fallback_font, Vector2(rx - 330, 28), _toast, HORIZONTAL_ALIGNMENT_RIGHT, 330, 13, 3, App.color("screen_b"))
	else:
		var bbs: Array = App.engine.position_bbs()
		Draw.label(self, Vector2(rx, 32), "bar %d . %d" % [bbs[0], bbs[1]], 20, ink, 2)
		Draw.label(self, Vector2(rx, 54), "%d bpm   pattern %d" % [int(App.song["bpm"]), int(App.song["pattern"]) + 1], 13, dim, 2)


func _draw_lesson() -> void:
	var font := ThemeDB.fallback_font
	var ink := App.color("label")
	var gold := App.color("hint")
	var cur: Dictionary = lessons.current
	var head := "%s   -   %s" % [String(cur.get("unit", "")), String(cur.get("title", ""))]
	Draw.label(self, Vector2(16, 17), head.to_upper(), 11, gold)
	var text_w := size.x - 330.0
	if lessons.completed:
		Draw.label(self, Vector2(16, 44), "Lesson complete.", 20, ink)
		var nid: String = lessons.next_lesson_id()
		var tail := "That was the last one. Go make something." if nid == "" else "Up next: " + String(lessons.lessons[lessons.lesson_index(nid)]["title"])
		Draw.label(self, Vector2(16, 65), tail, 13, App.color("label_dim"))
	else:
		var st: Dictionary = lessons.step()
		draw_multiline_string(font, Vector2(16, 37), String(st.get("say", "")), HORIZONTAL_ALIGNMENT_LEFT, text_w, 15, 3, ink)
	# progress dots and feedback on the right
	var n: int = lessons.step_count()
	var rx := size.x - 14.0
	var dot := minf(12.0, 250.0 / maxi(n, 1))
	for i in n:
		var p := Vector2(rx - (n - i) * dot + dot * 0.5, 13)
		var done: bool = i < lessons.index or lessons.completed
		draw_circle(p, 3.2, gold if done else (ink if i == lessons.index else App.color("button")), true, -1.0, true)
	if lessons.feedback != "" and not lessons.completed:
		var col := App.color("screen_b") if lessons.feedback_good else gold
		draw_multiline_string(font, Vector2(rx - 300, 30), lessons.feedback, HORIZONTAL_ALIGNMENT_RIGHT, 300, 12, 1, col)
