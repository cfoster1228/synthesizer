extends "res://ui/widgets.gd".Widget
## The big grid: one bar of the pattern, large enough to draw in. In DRUM it
## shows all eight drums, in SEQ the notes of one track, one row for each note
## of the scale, with two rows below for accents and slides. Squares whose note
## belongs to the chord the other tracks play at that moment are a shade greener.

const W = preload("res://ui/widgets.gd")
const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Patterns = preload("res://core/patterns.gd")
const Draw = preload("res://ui/draw.gd")
const Melody = preload("res://core/music/melody.gd")

const MARKS: PackedStringArray = ["accent", "slide"]

var playhead := -1
var _held: Dictionary = {}          # finger -> what it is doing
var _chords: Array = []             # the chord under each half bar
var _chords_old := true


func _init() -> void:
	super()
	hint_name = "grid"


func _ready() -> void:
	App.changed.connect(func(what: String):
		if not what in ["knobs", "page", "transport", "fx", "mix", "score", "choices", "map"]:
			_chords_old = true)


## The chords the other tracks play, for the tune on this one.
func chords() -> Array:
	if _chords_old:
		_chords_old = false
		_chords = [] if _drums() else Melody.harmony(App.cur_pattern(), int(App.song["lane"]))
	return _chords


func _drums() -> bool:
	return App.mode == "drum"


## Room for the names on the left.
func _side() -> float:
	return clampf(size.x * 0.115, 74.0, 120.0)


func _mark_h() -> float:
	return 0.0 if _drums() else clampf(size.y * 0.085, 24.0, 36.0)


## Room for the names of the chords above the squares, if there are any.
func _head() -> float:
	return 19.0 if chords().any(func(c: Dictionary) -> bool: return not c.is_empty()) else 0.0


## How many notes fit, top to bottom.
func rows() -> int:
	if _drums():
		return Cfg.DRUMS
	return clampi(int((size.y - _head() - 2.0 * _mark_h() - 6.0) / 25.0), 8, 16)


func _row_h() -> float:
	return (size.y - _head() - (2.0 * _mark_h() + 6.0 if not _drums() else 0.0)) / rows()


## The note of a row, counted from the bottom.
func row_note(i: int) -> int:
	return Theory.degree_note(i, int(App.song["key"]), String(App.song["scale"]), int(App.song["octave"]))


## Row of a note, or -1 below, 1000 above. Notes from outside the scale sit on
## the row underneath them.
func _note_row(note: int) -> int:
	if note < row_note(0):
		return -1
	var n := rows()
	if note >= row_note(n):
		return 1000
	for i in range(n - 1, -1, -1):
		if note >= row_note(i):
			return i
	return -1


func _step_at(x: float) -> int:
	return clampi(int((x - _side()) / ((size.x - _side()) / Cfg.STEPS)), 0, Cfg.STEPS - 1)


func set_playhead(p: int) -> void:
	if p != playhead:
		playhead = p
		queue_redraw()


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if phase == W.DOWN:
		_press(id, pos)
	elif phase == W.MOVE and _held.has(id):
		_drag(_held[id], pos)
	elif phase == W.UP and _held.has(id):
		var h: Dictionary = _held[id]
		_held.erase(id)
		if h["what"] == "note" and h["was"] and not h["moved"]:
			App.toggle_note(h["step"], h["note"])
		if h.has("sound"):
			App.release(h["sound"])


func _press(id: int, pos: Vector2) -> void:
	if not Rect2(Vector2.ZERO, size).has_point(pos):
		return
	var row := int(maxf(pos.y - _head(), 0.0) / _row_h())
	var side := pos.x < _side()
	var step := App.bar * Cfg.STEPS + _step_at(pos.x)
	App.buzz(0.3)
	if _drums():
		row = clampi(row, 0, Cfg.DRUMS - 1)
		if App.sel_drum != row:
			App.select_drum(row)
		if side:
			App.hit_drum(row)
			return
		var value := (int(App.cur_pattern()["drums"][row][step]) + 1) % 3
		App.set_drum_step(row, step, value)
		if value > 0 and not App.engine.playing:
			App.hit_drum(row, 0.72 if value == 1 else 1.0)
		_held[id] = {"what": "drum", "row": row, "value": value, "step": step}
		return
	var top := size.y - 2.0 * _mark_h()
	if pos.y >= top:
		if not side:
			App.toggle_mark(step, MARKS[clampi(int((pos.y - top) / _mark_h()), 0, 1)])
		return
	if pos.y >= top - 6.0:
		return
	var note := row_note(rows() - 1 - clampi(row, 0, rows() - 1))
	var source := "grid%d" % id
	if side:
		App.press(source, note)
		_held[id] = {"what": "key", "sound": source}
		return
	var st = Patterns.note_at(App.cur_pattern(), int(App.song["lane"]), step)
	# a note from outside the scale is on this row too, if there is one
	if st != null and not (st["n"] as Array).has(note):
		for n in st["n"]:
			if _note_row(int(n)) == rows() - 1 - row:
				note = int(n)
	var was: bool = st != null and (st["n"] as Array).has(note)
	if not was:
		if App.engine_id() in ["acid", "chopper"] and st != null:
			(st["n"] as Array).clear()       # these play one note at a time
			(st["n"] as Array).append(note)
			App._pattern_changed()
		else:
			App.toggle_note(step, note)
	App.sel_step = -1
	_held[id] = {"what": "note", "step": step, "note": note, "was": was, "moved": false}
	if not App.engine.playing:
		App.auto_note = true
		App.press(source, note)
		App.auto_note = false
		_held[id]["sound"] = source


func _drag(h: Dictionary, pos: Vector2) -> void:
	var step := App.bar * Cfg.STEPS + _step_at(pos.x)
	match h["what"]:
		"drum":
			if step != h["step"]:
				h["step"] = step
				if int(App.cur_pattern()["drums"][h["row"]][step]) != int(h["value"]):
					App.set_drum_step(h["row"], step, h["value"])
		"note":
			var length := maxi(step - int(h["step"]) + 1, 1)
			if step != h["step"] or h["moved"]:
				if not h["moved"]:
					App.remember_pattern(true)
				h["moved"] = true
				App.set_note_length(h["step"], length)


func _process(_dt: float) -> void:
	if hinted() or not (App.hint.get("steps", []) as Array).is_empty() or not (App.hint.get("cells", []) as Array).is_empty():
		queue_redraw()


func _draw() -> void:
	var side := _side()
	var cw := (size.x - side) / Cfg.STEPS
	var rh := _row_h()
	var n := rows()
	var dim := App.color("label_dim")
	var ink := App.color("label")
	var drums := _drums()
	var pat := App.cur_pattern()
	var first: int = App.bar * Cfg.STEPS
	var under: Array = [] if drums else chords().slice(App.bar * 2, App.bar * 2 + 2)
	var known: bool = under.any(func(c: Dictionary) -> bool: return not c.is_empty())
	Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel_lo"), 10.0)
	# the squares
	var head := _head()
	for i in n:
		var y := head + i * rh
		var root := not drums and posmod(row_note(n - 1 - i) - int(App.song["key"]), 12) == 0
		var name_box := Rect2(3.0, y + 1.5, side - 6.0, rh - 3.0)
		var name: String = App.drum_name(i) if drums else Theory.note_name(row_note(n - 1 - i))
		var lit: bool = i == App.sel_drum if drums else root
		Draw.box(self, name_box, App.color("button").lerp(App.color("screen_b"), 0.35 if lit else 0.0), 6.0)
		Draw.fit(self, Vector2(side * 0.5, y + rh * 0.5 + 4.5), name, 12 if rh < 30.0 else 13, ink, side - 12.0)
		for s in Cfg.STEPS:
			@warning_ignore("integer_division")
			var base := App.color("button") if (s / 4) % 2 == 0 else App.color("button").lightened(0.06)
			if known:
				@warning_ignore("integer_division")
				var c: Dictionary = under[s / 8]
				if not c.is_empty() and Melody.fits(row_note(n - 1 - i), c):
					base = base.lerp(App.color("screen_b"), 0.24)
			elif root:
				base = base.lerp(App.color("screen_b"), 0.13)
			if s == playhead:
				base = base.lightened(0.16)
			draw_rect(Rect2(side + s * cw + 1.0, y + 1.0, cw - 2.0, rh - 2.0), base.darkened(0.18))
	if drums:
		_draw_drums(pat, first, side, cw, rh)
	else:
		for h in under.size():
			if known and not (under[h] as Dictionary).is_empty() and (h == 0 or under[h].get("name") != under[0].get("name")):
				Draw.label(self, Vector2(side + h * 8 * cw + 5.0, 14.0), String(under[h]["name"]), 13, App.color("screen_b"))
		if known:
			Draw.label(self, Vector2(side * 0.5, 14.0), "CHORD", 11, dim, 1)
		_draw_notes(pat, first, side, cw, rh, n)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	# lessons point at single squares: [row, step], the row of a drum or a note number
	for c in App.hint.get("cells", []):
		var row := int(c[0]) if drums else n - 1 - _note_row(int(c[0]))
		var s := int(c[1]) - first
		if row >= 0 and row < n and s >= 0 and s < Cfg.STEPS:
			Draw.box(self, Rect2(side + s * cw, head + row * rh, cw, rh), Color.TRANSPARENT, 5.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))
	if hinted():
		draw_hint(Rect2(Vector2.ZERO, size), 10.0)
	for s in 4:
		draw_line(Vector2(side + s * 4 * cw, 2.0), Vector2(side + s * 4 * cw, size.y - 2.0), Color(dim, 0.55), 1.0)


func _draw_drums(pat: Dictionary, first: int, side: float, cw: float, rh: float) -> void:
	for d in Cfg.DRUMS:
		var row: Array = pat["drums"][d]
		for s in Cfg.STEPS:
			var v := int(row[first + s])
			if v == 0:
				continue
			var x := Patterns.extras(pat, d, first + s)
			var r := Rect2(side + s * cw + 2.0, d * rh + 2.0, cw - 4.0, rh - 4.0)
			var c := App.color("screen_c") if v == 2 else App.color("screen_b")
			if float(x[2]) > 0.0:
				c = c.darkened(0.55 * (1.0 - clampf(float(x[2]) / 0.72, 0.0, 1.0)))
			_note_box(r, c, int(x[0]), int(x[1]), s == playhead)
			if d == App.sel_drum and first + s == App.sel_hit:
				Draw.box(self, r, Color.TRANSPARENT, 5.0, 2.0, App.color("label"))


## A lit square: split when it repeats, with a cut corner when it is left to chance.
func _note_box(r: Rect2, c: Color, repeats: int, chance: int, now: bool) -> void:
	if now:
		c = c.lightened(0.35)
	Draw.box(self, r, c, 5.0)
	for q in repeats:
		var x := r.position.x + r.size.x * (q + 1) / (repeats + 1)
		draw_line(Vector2(x, r.position.y + 2.0), Vector2(x, r.end.y - 2.0), App.color("panel_lo"), 2.0)
	if chance > 0:
		draw_colored_polygon(PackedVector2Array([Vector2(r.end.x - 9.0, r.position.y), Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + 9.0)]), App.color("panel_lo"))


func _draw_notes(pat: Dictionary, first: int, side: float, cw: float, rh: float, n: int) -> void:
	var lane := int(App.song["lane"])
	var list := Patterns.notes(pat, lane)
	var tint := App.color(["screen_a", "screen_d", "screen_c", "screen_b"][lane])
	var ink: Color = App.ink(App.color("button_text_on"), tint)
	var top := size.y - 2.0 * _mark_h()
	# how far a note from the bar before reaches into this one
	for at in range(maxi(first - 15, 0), mini(first + Cfg.STEPS, list.size())):
		var st = list[at]
		if st == null:
			continue
		var from := maxi(at - first, 0)
		var to := minf(at - first + float(st["len"]), Cfg.STEPS)
		if to <= from:
			continue
		var here := at >= first
		for note in st["n"]:
			var row := _note_row(int(note))
			if row < 0 or row >= n:
				if here:
					var ty := _head() + 3.0 if row > 0 else top - 9.0
					draw_rect(Rect2(side + from * cw + 3.0, ty, cw - 6.0, 4.0), tint)
				continue
			var r := Rect2(side + from * cw + 1.5, _head() + (n - 1 - row) * rh + 1.5, (to - from) * cw - 3.0, rh - 3.0)
			var c := tint.darkened(0.45 * (1.0 - clampf(float(st["vel"]), 0.0, 1.0)))
			if int(st.get("accent", 0)):
				c = c.lightened(0.3)
			_note_box(r, c if here else Color(c, 0.6), int(st.get("rat", 0)) if here else 0, int(st.get("cond", 0)) if here else 0, playhead >= from and playhead < to)
			if int(note) != row_note(row) and here:
				Draw.label(self, r.position + Vector2(5.0, rh * 0.5 + 3.0), "#", 12, ink)
			if not (st.get("locks", {}) as Dictionary).is_empty() and here:
				Draw.disc(self, r.position + Vector2(r.size.x - 6.0, rh * 0.5 - 1.5), 2.5, ink)
			if int(st.get("slide", 0)):
				draw_line(Vector2(r.end.x - 1.0, r.get_center().y), Vector2(minf(r.end.x + cw * 0.5, size.x), r.get_center().y), c, 4.0)
	# accents and slides
	for m in 2:
		var y := top + m * _mark_h()
		Draw.label(self, Vector2(side * 0.5, y + _mark_h() * 0.5 + 4.0), MARKS[m].to_upper(), 11, App.color("label_dim"), 1)
		for s in Cfg.STEPS:
			var st = list[first + s] if first + s < list.size() else null
			var r := Rect2(side + s * cw + 2.0, y + 2.0, cw - 4.0, _mark_h() - 4.0)
			var on: bool = st != null and int(st.get(MARKS[m], 0)) != 0
			Draw.box(self, r, App.color("screen_c") if on else (App.color("button") if st != null else App.color("button").darkened(0.35)), 5.0)
