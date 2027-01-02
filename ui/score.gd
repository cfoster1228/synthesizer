extends "res://ui/widgets.gd".Widget
## A sheet of music, as large as the screen and the knobs together. Lessons use
## it to show notes and rhythms (App.score, see docs/MODDING.md), and the big grid
## to show a pattern as it would be printed.
##
## "kind" says what is on the sheet: "notes" on a staff, a "rhythm" on one line,
## or one of the pictures in ui/pictures.gd.

signal staff_hit(note: int)
signal picture_hit(what: int)

const Draw = preload("res://ui/draw.gd")
const Theory = preload("res://core/music/theory.gd")
const Notation = preload("res://core/music/notation.gd")
const Pictures = preload("res://ui/pictures.gd")
## Clefs, heads, rests and accidentals. It is a font, but not named like one:
## Godot would want to import it first, and this way there is nothing to import.
const SIGNS_FILE := "res://ui/notes.signs"

# where things are in the font
const TREBLE := 0xE050
const BASS := 0xE062
const DIGITS := 0xE080
const HEADS := {48: 0xE0A2, 24: 0xE0A3, 12: 0xE0A4}
const CROSS := 0xE0A9
const RESTS := {48: 0xE4E3, 24: 0xE4E4, 12: 0xE4E5, 6: 0xE4E6, 3: 0xE4E7}
const FLAGS := {6: [0xE240, 0xE241], 3: [0xE242, 0xE243]}
const ACCIDENTALS := {1: 0xE262, 0: 0xE261, -1: 0xE260}
const THREE := 0xE883

## Lines and spaces are counted in letters: C0 is 0, D0 is 1, middle C is 28.
const MIDDLE_C := 28
const BOTTOM := {"treble": 30, "bass": 18}
const SHARPS: PackedInt32Array = [38, 35, 39, 36, 33, 37, 34]
const FLATS: PackedInt32Array = [34, 37, 33, 36, 32, 35, 31]

## What to show instead of App.score (the big grid sets this).
var own: Dictionary = {}

static var signs: FontFile

var _sp := 8.0                  # the distance between two lines
var _systems: Array = []        # [{rect, from, to, x0, x1, staves: {clef: y of the top line}}]
var _heads: Dictionary = {}     # event -> where its head is
var _room: Array = []            # for each bar: [[tick inside it, share of its width], ...]
var _cursor: Cursor
var _touch_step := -1000


func _init() -> void:
	super()
	hint_name = "score"
	if signs == null:
		signs = FontFile.new()
		signs.data = FileAccess.get_file_as_bytes(SIGNS_FILE)
	_cursor = Cursor.new()
	_cursor.sheet = self
	add_child(_cursor)


func sheet() -> Dictionary:
	return own if not own.is_empty() else App.score


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _cursor != null:
		_cursor.size = size


func refresh() -> void:
	queue_redraw()
	_cursor.queue_redraw()


func _ink() -> Color:
	return App.color("key_black")


func _paper() -> Color:
	return App.color("key_white")


func _pale() -> Color:
	return App.color("key_black").lerp(App.color("key_white"), 0.45)


func _draw() -> void:
	var s := sheet()
	Draw.box(self, Rect2(Vector2(-3, -3), size + Vector2(6, 6)), App.color("panel_lo"), 11.0)
	Draw.box(self, Rect2(Vector2.ZERO, size), _paper(), 9.0)
	if s.is_empty():
		return
	match String(s.get("kind", "notes")):
		"notes", "rhythm":
			_draw_sheet(s)
		_:
			Pictures.draw(self, s)
	if hinted():
		draw_hint(Rect2(Vector2.ZERO, size), 9.0)


# --------------------------------------------------------------- the layout

static func bar_ticks(s: Dictionary) -> int:
	return int(s.get("beats", 4)) * Notation.QUARTER


func _draw_sheet(s: Dictionary) -> void:
	var events: Array = s.get("events", [])
	var bar := bar_ticks(s)
	var total := maxi(Notation.length(events), 1)
	@warning_ignore("integer_division")
	var bars := maxi((total + bar - 1) / bar, 1)
	var lines := clampi(int(s.get("lines", 1)), 1, 4)
	@warning_ignore("integer_division")
	var per_line := (bars + lines - 1) / lines
	_systems.clear()
	_heads.clear()
	# room for the letters above and below
	var above: Array = s.get("above", [])
	var over := 17.0 if not above.is_empty() else 0.0
	var under := 17.0 if bool(s.get("names", false)) or bool(s.get("count", false)) or bool(s.get("numbers", false)) else 0.0
	var rhythm: bool = String(s.get("kind", "notes")) == "rhythm"
	var high := size.y / lines
	# how far notes reach over and under the staff
	var reach := _reach(events, _clefs(s, events))
	var need: float = reach[0] + reach[1] + (4.0 if not rhythm else 0.0)
	if _clefs(s, events).size() > 1:
		need += 8.0
	_sp = clampf((high - over - under - 10.0) / need, 4.6, 12.0 if not rhythm else 13.0)
	# notes that come quickly after each other need smaller heads
	_sp = clampf((size.x - 110.0) / per_line * _spread(events, bar, bars, rhythm) / 1.75, 4.6, _sp)
	for i in lines:
		var from := i * per_line
		if from >= bars:
			break
		var r := Rect2(0, i * high, size.x, high)
		_draw_system(s, events, r, from * bar, mini(from + per_line, bars) * bar, per_line, reach, over, under, i == 0)
	if not _systems.is_empty():
		for it: Array in s.get("placed", []):
			_draw_ghost(s, int(it[0]), float(it[1]), "good")
		if int(s.get("ghost", -1)) >= 0 and String(s.get("ghost_mark", "")) != "good":
			_draw_ghost(s, int(s["ghost"]), float(s.get("ghost_x", size.x * 0.5)), String(s.get("ghost_mark", "")))


func _clefs(s: Dictionary, events: Array) -> Array:
	match String(s.get("clef", "")):
		"treble":
			return ["treble"]
		"bass":
			return ["bass"]
		"grand":
			return ["treble", "bass"]
	var low := 0
	var high := 0
	for ev: Dictionary in events:
		for n in ev["notes"]:
			if int(n) < 57:
				low += 1
			else:
				high += 1
	return ["bass"] if low > high else ["treble"]


## Spaces needed above and below the staff (or around the line of a rhythm).
func _reach(events: Array, clefs: Array) -> Array:
	if String(sheet().get("kind", "notes")) == "rhythm":
		return [5.2, 2.6]
	var up := 1.6
	var down := 1.6
	for ev: Dictionary in events:
		for n in ev["notes"]:
			var st := staff_step(int(n))
			var clef := _clef_of(int(n), clefs)
			var b: int = BOTTOM[clef]
			if clef == clefs[0]:
				up = maxf(up, (st - b - 8) * 0.5 + 1.2)
			if clef == clefs[-1]:
				down = maxf(down, (b - st) * 0.5 + 1.2)
	if bool(sheet().get("touch", false)):
		up = maxf(up, 2.6)
		down = maxf(down, 2.6)
	return [up, down]


static func _clef_of(note: int, clefs: Array) -> String:
	if clefs.size() == 1:
		return clefs[0]
	return "treble" if note >= 60 else "bass"


## How a note of an event is written: as its chord wants it, if there is one.
static func spelled(ev: Dictionary, note: int) -> Dictionary:
	return Theory.spell_in_chord(note, ev["chord"]) if ev.has("chord") else Theory.spell(note)


## Lines and spaces from C0 upwards.
static func staff_step(note: int) -> int:
	var w := Theory.spell(note)
	return int(w["octave"]) * 7 + int(w["letter"])


func _y(step: float, clef: String, system: Dictionary) -> float:
	return float(system["staves"][clef]) + (int(BOTTOM[clef]) + 8 - step) * 0.5 * _sp


func _sign(code: int, at: Vector2, color: Color, z: float = 1.0) -> void:
	draw_char(signs, at, String.chr(code), roundi(_sp * 4.0 * z), color)


func _signature(s: Dictionary) -> int:
	return int(s["signature"]) if s.has("signature") else Theory.signature(int(App.song["key"]), String(App.song["scale"]))


## Shares out the width of every bar: a longer note gets more of it, but a half
## note not twice as much as a quarter. Only a rhythm to tap along with keeps
## its true proportions. Returns the smallest share anyone gets.
func _spread(events: Array, bar: int, bars: int, even: bool) -> float:
	_room.clear()
	var starts: Array = []
	for b in bars:
		starts.append({0: true})
	for ev: Dictionary in events:
		@warning_ignore("integer_division")
		var b := int(ev["at"]) / bar
		if b < bars:
			starts[b][int(ev["at"]) % bar] = true
	var least := 1.0
	for b in bars:
		var at: Array = (starts[b] as Dictionary).keys()
		at.sort()
		at.append(bar)
		var sum := 0.0
		var row: Array = [[0.0, 0.0]]
		for i in range(1, at.size()):
			var long := float(int(at[i]) - int(at[i - 1]))
			sum += long if even else pow(long, 0.62)
			row.append([float(at[i]), sum])
		for i in range(1, row.size()):
			row[i][1] = float(row[i][1]) / sum
			if i < row.size() - 1:               # after the last one comes the bar line, which is thin
				least = minf(least, float(row[i][1]) - float(row[i - 1][1]))
		_room.append(row)
	return least


## Where a moment is, left to right.
func x_of(tick: float, system: Dictionary) -> float:
	var bar := float(bar_ticks(sheet()))
	var per: float = system["bar_w"]
	var b := floorf((tick - float(system["from"])) / bar)
	var inside := tick - float(system["from"]) - b * bar
	var lead: float = system["lead"]
	var share := inside / bar
	var n := roundi(float(system["from"]) / bar + b)
	if n >= 0 and n < _room.size():
		var row: Array = _room[n]
		for i in range(1, row.size()):
			if inside <= float(row[i][0]):
				share = lerpf(row[i - 1][1], row[i][1], (inside - float(row[i - 1][0])) / (float(row[i][0]) - float(row[i - 1][0])))
				break
	return float(system["x0"]) + b * per + lead + share * (per - lead - _sp * 0.5)


func system_at(tick: float) -> Dictionary:
	for q: Dictionary in _systems:
		if tick >= float(q["from"]) and tick < float(q["to"]):
			return q
	return {}


# -------------------------------------------------------------- the drawing

func _draw_system(s: Dictionary, events: Array, r: Rect2, from: int, to: int, per_line: int, reach: Array, over: float, under: float, first: bool) -> void:
	var rhythm: bool = String(s.get("kind", "notes")) == "rhythm"
	var clefs := _clefs(s, events)
	var ink := _ink()
	var pale := _pale()
	var left := 10.0
	var right := size.x - 10.0
	var staves := {}
	var spare: float = r.size.y - over - under - (reach[0] + reach[1] + (0.0 if rhythm else 4.0) + (8.0 if clefs.size() > 1 else 0.0)) * _sp
	var top: float = r.position.y + over + maxf(spare * 0.5, 2.0) + reach[0] * _sp
	var bottom := top
	if rhythm:
		staves["rhythm"] = top
		draw_line(Vector2(left, top), Vector2(right, top), pale, 1.5)
	else:
		for i in clefs.size():
			var y := top + i * 8.0 * _sp
			staves[clefs[i]] = y
			for q in 5:
				draw_line(Vector2(left, y + q * _sp), Vector2(right, y + q * _sp), pale, 1.2)
			bottom = y + 4.0 * _sp
		draw_line(Vector2(left, top), Vector2(left, bottom), ink, 1.5)
	var x := left + _sp * 0.6
	if not rhythm:
		for clef: String in clefs:
			var y: float = staves[clef]
			_sign(TREBLE if clef == "treble" else BASS, Vector2(x, y + (3.0 if clef == "treble" else 1.0) * _sp), ink)
		x += 3.2 * _sp
		var sig := _signature(s)
		for i in absi(sig):
			for clef: String in clefs:
				var st := (SHARPS[i] if sig > 0 else FLATS[i]) - (14 if clef == "bass" else 0)
				_sign(ACCIDENTALS[signi(sig)], Vector2(x, float(staves[clef]) + (int(BOTTOM[clef]) + 8 - st) * 0.5 * _sp), ink)
			x += (1.0 if sig > 0 else 0.9) * _sp
		if sig != 0:
			x += 0.6 * _sp
	if first and not bool(s.get("no_meter", false)):
		for clef: String in staves:
			var mid: float = staves[clef] + (0.0 if rhythm else 2.0 * _sp)
			_sign(DIGITS + int(s.get("beats", 4)), Vector2(x, mid - _sp), ink)
			_sign(DIGITS + 4, Vector2(x, mid + _sp), ink)
		x += 2.1 * _sp
	var system := {"rect": r, "from": from, "to": to, "x0": x, "x1": right, "staves": staves, "lead": _sp * 1.5,
		"bar_w": (right - x) / per_line, "top": top, "bottom": bottom, "rhythm": rhythm}
	_systems.append(system)
	var bar := bar_ticks(s)
	# bar lines
	@warning_ignore("integer_division")
	var here := (to - from) / bar
	for b in here:
		var bx: float = x + (b + 1) * float(system["bar_w"])
		var y0 := top - (1.6 * _sp if rhythm else 0.0)
		var y1 := bottom + (1.6 * _sp if rhythm else 0.0)
		if from + (b + 1) * bar >= Notation.length(events):
			draw_line(Vector2(right - 6.0, y0), Vector2(right - 6.0, y1), ink, 1.5)
			draw_line(Vector2(right - 1.5, y0), Vector2(right - 1.5, y1), ink, 3.5)
		else:
			draw_line(Vector2(bx, y0), Vector2(bx, y1), ink, 1.5)
	if clefs.size() == 1:
		_draw_events(s, events, system, clefs)
	else:
		for clef: String in clefs:                        # each staff has its own stems
			_draw_events(s, _one_staff(events, clef, clefs), system, clefs)
	# words above and below
	for it: Array in s.get("above", []):
		if float(it[0]) >= from and float(it[0]) < to:
			Draw.label(self, Vector2(x_of(float(it[0]), system), r.position.y + 15.0), String(it[1]), 14, App.color("rec").lerp(ink, 0.35))
	if under > 0.0:
		_draw_words(s, events, system, r.end.y - 5.0)


## What is written on one of two staves. What is empty there gets no sign.
func _one_staff(events: Array, clef: String, clefs: Array) -> Array:
	var out: Array = []
	for ev: Dictionary in events:
		var e := ev.duplicate()
		if bool(ev["pitched"]) and not bool(ev["rest"]):
			e["notes"] = (ev["notes"] as Array).filter(func(n) -> bool: return _clef_of(int(n), clefs) == clef)
			if (e["notes"] as Array).is_empty():
				e["gone"] = true
		out.append(e)
	return out


func _draw_words(s: Dictionary, events: Array, system: Dictionary, y: float) -> void:
	var bar := bar_ticks(s)
	var fs := 13
	var dim := _pale()
	if bool(s.get("count", false)):
		# every beat gets its number, and what falls between is said as well
		var said := {}
		for ev: Dictionary in events:
			if int(ev["at"]) >= int(system["from"]) and int(ev["at"]) < int(system["to"]):
				said[int(ev["at"])] = not (bool(ev["rest"]) or bool(ev["held"]))
		for t in range(int(system["from"]), int(system["to"]), Notation.QUARTER):
			if not said.has(t):
				said[t] = false
		for t: int in said:
			Draw.label(self, Vector2(x_of(t, system) + 0.65 * _sp, y), Notation.count_word(t, bar), fs, _ink() if said[t] else dim, 1)
		return
	for i in events.size():
		var ev: Dictionary = events[i]
		if bool(ev["rest"]) or bool(ev["held"]) or int(ev["at"]) < int(system["from"]) or int(ev["at"]) >= int(system["to"]) or (ev["notes"] as Array).is_empty():
			continue
		var n := int(ev["notes"][-1])
		var word := String(spelled(ev, n)["name"])
		if bool(s.get("numbers", false)):
			var d := Theory.degree_of(n, int(App.song["key"]), String(App.song["scale"]))
			word = str(d + 1) if d >= 0 else "-"
		Draw.label(self, Vector2(x_of(float(ev["at"]), system) + 0.65 * _sp, y), word, fs, _ink(), 1)


## The color of a note: its mark, or plain ink.
func _mark_color(s: Dictionary, i: int) -> Color:
	match String((s.get("marks", {}) as Dictionary).get(i, "")):
		"good":
			return App.color("play").darkened(0.3)
		"early", "late":
			return App.color("hint").darkened(0.25)
		"bad", "miss":
			return App.color("rec").darkened(0.1)
	return _ink()


func _draw_events(s: Dictionary, events: Array, system: Dictionary, clefs: Array) -> void:
	var rhythm: bool = system["rhythm"]
	var beamed := {}
	for run: Array in Notation.beams(events.map(func(e: Dictionary) -> Dictionary: return e if not e.has("gone") else e.merged({"rest": true}, true)), Notation.QUARTER):
		for i: int in run:
			beamed[i] = run
	var sig := _signature(s)
	var altered := {}                                     # what each line says in this bar
	var altered_bar := -1
	var pending := {}                                     # beams to draw once all heads are known
	var next_at := int(s.get("at", -1))
	for i in events.size():
		var ev: Dictionary = events[i]
		var at := int(ev["at"])
		if at < int(system["from"]) or at >= int(system["to"]) or ev.has("gone"):
			continue
		@warning_ignore("integer_division")
		var b := at / bar_ticks(s)
		if b != altered_bar:
			altered_bar = b
			altered = {}
		var x := x_of(at, system)
		var color := _mark_color(s, i)
		if bool(ev["rest"]):
			_draw_rest(ev, x, system, clefs, color, s)
			continue
		var steps: Array = []                             # [y, step, clef]
		if rhythm or not bool(ev["pitched"]):
			steps.append([float(system["staves"].values()[0]) + (0.0 if rhythm else 2.0 * _sp), 0, ""])
		else:
			for n in ev["notes"]:
				var clef := _clef_of(int(n), clefs)
				var w := spelled(ev, int(n))
				var st := int(w["octave"]) * 7 + int(w["letter"])
				steps.append([_y(st, clef, system), st, clef, int(n), w, 0.0])
			if steps.size() > 1:
				_part_neighbors(steps, system, int(ev["base"]) >= 48)
		if i == next_at:
			var glow := App.color("hint")
			for q: Array in steps:
				Draw.disc(self, Vector2(x + 0.65 * _sp, q[0]), _sp * 1.45, Color(glow, 0.75))
		_heads[i] = Vector2(x + 0.65 * _sp, steps[0][0])
		# lines for notes beyond the staff, and accidentals
		for q: Array in steps:
			if q[2] == "":
				continue
			_ledgers(x + float(q[5]), q, system)
			var w: Dictionary = q[4]
			var usual := _signature_says(int(w["letter"]), sig)
			var said: int = altered.get(q[1], usual)
			if int(w["acc"]) != said and not bool(ev["held"]):
				_sign(ACCIDENTALS[clampi(int(w["acc"]), -1, 1)], Vector2(x - 1.25 * _sp + minf(q[5], 0.0), q[0]), color)
				altered[q[1]] = int(w["acc"])
		for q: Array in steps:
			var head: int = HEADS.get(maxi(int(ev["base"]), 12), 0xE0A4)
			if not bool(ev["pitched"]) and int(ev["base"]) <= 12 and bool(s.get("crosses", false)):
				head = CROSS
			_sign(head, Vector2(x + (float(q[5]) if q.size() > 5 else 0.0), q[0]), color)
			if bool(ev["dot"]):
				var lift := 0.5 * _sp if rhythm or posmod(int(q[1]) - (int(BOTTOM[q[2]]) if q[2] != "" else 0), 2) == 0 else 0.0
				Draw.disc(self, Vector2(x + (2.0 if int(ev["base"]) >= 48 else 1.85) * _sp, q[0] - lift), maxf(_sp * 0.2, 1.6), color)
		if bool(ev["tie"]) and i + 1 < events.size():
			_draw_tie(x, steps, x_of(float(events[i + 1]["at"]), system) if int(events[i + 1]["at"]) < int(system["to"]) else float(system["x1"]), system, color)
		if int(ev["base"]) >= 48:
			continue
		var low := -INF
		var high := INF
		for q: Array in steps:
			low = maxf(low, q[0])
			high = minf(high, q[0])
		var stem := {"i": i, "x": x, "low": low, "high": high, "color": color, "mid": _middle(steps, system)}
		if beamed.has(i):
			var run: Array = beamed[i]
			if not pending.has(run[0]):
				pending[run[0]] = []
			pending[run[0]].append(stem)
			if i == run[-1]:
				_draw_beam(events, pending[run[0]], rhythm)
		else:
			_draw_stem(ev, stem, rhythm)
	_draw_threes(events, system)


## Two notes of a chord that are right next to each other don't fit on the same
## side of a stem: one of them moves over.
func _part_neighbors(steps: Array, system: Dictionary, whole: bool) -> void:
	steps.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var wide := (1.72 if whole else 1.18) * _sp
	if whole or (float(steps[0][0]) + float(steps[-1][0])) * 0.5 > _middle(steps, system) + 0.1:
		for i in range(1, steps.size()):
			if int(steps[i][1]) - int(steps[i - 1][1]) == 1 and steps[i - 1][5] == 0.0 and steps[i][2] == steps[i - 1][2]:
				steps[i][5] = wide
	else:
		for i in range(steps.size() - 2, -1, -1):
			if int(steps[i + 1][1]) - int(steps[i][1]) == 1 and steps[i + 1][5] == 0.0 and steps[i][2] == steps[i + 1][2]:
				steps[i][5] = -wide


## The height of the middle line of the staff a note is on.
func _middle(steps: Array, system: Dictionary) -> float:
	return INF if steps[0][2] == "" else float(system["staves"][steps[0][2]]) + 2.0 * _sp


static func _signature_says(letter: int, sig: int) -> int:
	for i in absi(sig):
		if posmod(SHARPS[i] if sig > 0 else FLATS[i], 7) == letter:
			return signi(sig)
	return 0


func _ledgers(x: float, q: Array, system: Dictionary) -> void:
	var b: int = BOTTOM[q[2]]
	var st: int = q[1]
	for l in range(b - 2, st - 1, -2):
		var y := _y(l, q[2], system)
		draw_line(Vector2(x - 0.45 * _sp, y), Vector2(x + 1.75 * _sp, y), _pale(), 1.3)
	for l in range(b + 10, st + 1, 2):
		var y := _y(l, q[2], system)
		draw_line(Vector2(x - 0.45 * _sp, y), Vector2(x + 1.75 * _sp, y), _pale(), 1.3)


func _draw_rest(ev: Dictionary, x: float, system: Dictionary, clefs: Array, color: Color, s: Dictionary) -> void:
	var base := int(ev["base"])
	for clef: String in system["staves"]:
		if clefs.size() > 1 and clef != clefs[0] and bool(s.get("one_rest", false)):
			continue
		var mid: float = float(system["staves"][clef]) + (0.0 if bool(system["rhythm"]) else 2.0 * _sp)
		var at := Vector2(x, mid - (_sp if base == 48 and not bool(system["rhythm"]) else 0.0))
		if base == 48:                                    # a whole bar of nothing stands in its middle
			at.x = x + (float(system["bar_w"]) - float(system["lead"])) * 0.5 - _sp
		_sign(RESTS[base], at, color)
		if bool(ev["dot"]):
			Draw.disc(self, at + Vector2(1.6 * _sp, -0.5 * _sp), maxf(_sp * 0.2, 1.6), color)


func _draw_stem(ev: Dictionary, stem: Dictionary, rhythm: bool) -> void:
	var up: bool = rhythm or (float(stem["low"]) + float(stem["high"])) * 0.5 > float(stem["mid"]) + 0.1
	var x: float = float(stem["x"]) + (1.24 * _sp if up else 0.06 * _sp)
	var from: float = (float(stem["low"]) - 0.17 * _sp) if up else (float(stem["high"]) + 0.17 * _sp)
	var to: float = (float(stem["high"]) - 3.5 * _sp) if up else (float(stem["low"]) + 3.5 * _sp)
	draw_line(Vector2(x, from), Vector2(x, to), stem["color"], maxf(_sp * 0.13, 1.2))
	if FLAGS.has(int(ev["base"])):
		_sign(FLAGS[int(ev["base"])][0 if up else 1], Vector2(x - maxf(_sp * 0.065, 0.6), to), stem["color"])


func _draw_beam(events: Array, stems: Array, rhythm: bool) -> void:
	var low := 0.0
	for q: Dictionary in stems:
		low += (float(q["low"]) + float(q["high"])) * 0.5 - float(q["mid"])
	var up := rhythm or low > 0.1
	var dx := 1.24 * _sp if up else 0.06 * _sp
	var a: Dictionary = stems[0]
	var z: Dictionary = stems[-1]
	var x0: float = float(a["x"]) + dx
	var x1: float = float(z["x"]) + dx
	var ya: float = float(a["high"]) if up else float(a["low"])
	var yz: float = float(z["high"]) if up else float(z["low"])
	var lean := clampf((yz - ya) * 0.5, -_sp, _sp)
	# the beam stays clear of every head on the way
	var base := INF if up else -INF
	for q: Dictionary in stems:
		var t := (float(q["x"]) + dx - x0) / maxf(x1 - x0, 1.0)
		base = minf(base, float(q["high"]) - 3.1 * _sp - lean * t) if up else maxf(base, float(q["low"]) + 3.1 * _sp - lean * t)
	var thick := 0.5 * _sp
	var toward := 0.75 * _sp if up else -0.75 * _sp
	var line := func(from: float, to: float, level: int, color: Color) -> void:
		var y0 := base + lean * (from - x0) / maxf(x1 - x0, 1.0) + toward * level
		var y1 := base + lean * (to - x0) / maxf(x1 - x0, 1.0) + toward * level
		draw_colored_polygon(PackedVector2Array([Vector2(from, y0 - thick * 0.5), Vector2(to, y1 - thick * 0.5), Vector2(to, y1 + thick * 0.5), Vector2(from, y0 + thick * 0.5)]), color)
	line.call(x0 - 0.5, x1 + 0.5, 0, _ink())
	for k in stems.size():
		var q: Dictionary = stems[k]
		var x: float = float(q["x"]) + dx
		var y := base + lean * (x - x0) / maxf(x1 - x0, 1.0)
		var from: float = (float(q["low"]) - 0.17 * _sp) if up else (float(q["high"]) + 0.17 * _sp)
		draw_line(Vector2(x, from), Vector2(x, y), q["color"], maxf(_sp * 0.13, 1.2))
		if int(events[q["i"]]["base"]) > 3:
			continue
		# a second beam for sixteenths, or a stub of one
		var after: bool = k + 1 < stems.size() and int(events[stems[k + 1]["i"]]["base"]) <= 3
		var before: bool = k > 0 and int(events[stems[k - 1]["i"]]["base"]) <= 3
		if after:
			line.call(x, float(stems[k + 1]["x"]) + dx, 1, _ink())
		elif not before:
			line.call(x - 1.1 * _sp if k > 0 else x, x if k > 0 else x + 1.1 * _sp, 1, _ink())


## The little 3 over notes that come in threes.
func _draw_threes(events: Array, system: Dictionary) -> void:
	var i := 0
	while i < events.size():
		if not bool(events[i]["three"]):
			i += 1
			continue
		var from := i
		var sum := 0
		while i < events.size() and bool(events[i]["three"]) and sum % Notation.QUARTER != 0 or i == from:
			sum += int(events[i]["len"])
			i += 1
			if i >= events.size():
				break
		var t0 := float(events[from]["at"])
		if t0 < float(system["from"]) or t0 >= float(system["to"]):
			continue
		var x0 := x_of(t0, system)
		var x1 := x_of(float(events[i - 1]["at"]), system) + 1.3 * _sp
		var y: float = float(system["top"]) - (4.3 * _sp if bool(system["rhythm"]) else 1.2 * _sp)
		var cx := (x0 + x1) * 0.5
		_sign(THREE, Vector2(cx - 0.55 * _sp, y + 0.3 * _sp), _ink())
		for side in 2:
			var a := x0 if side == 0 else cx + 0.9 * _sp
			var z := cx - 0.9 * _sp if side == 0 else x1
			draw_line(Vector2(a, y - 0.4 * _sp), Vector2(z, y - 0.4 * _sp), _pale(), 1.2)
			var end := a if side == 0 else z
			draw_line(Vector2(end, y - 0.4 * _sp), Vector2(end, y + 0.2 * _sp), _pale(), 1.2)


func _draw_tie(x: float, steps: Array, x1: float, system: Dictionary, color: Color) -> void:
	for q: Array in steps:
		var over: bool = not bool(system["rhythm"]) and q[2] != "" and float(q[0]) <= _middle(steps, system) + 0.1
		var side := -1.0 if over else 1.0
		var a := Vector2(x + 1.1 * _sp, float(q[0]) + side * 0.8 * _sp)
		var z := Vector2(x1 + 0.2 * _sp, a.y)
		var pts := PackedVector2Array()
		for k in 13:
			var t := k / 12.0
			pts.append(Vector2(lerpf(a.x, z.x, t), a.y + side * sin(PI * t) * 0.75 * _sp))
		draw_polyline(pts, color, maxf(_sp * 0.18, 1.5), true)


# ------------------------------------------------------ a finger on the staff

## The note of the key that belongs to a line or space.
func note_of_step(step: int) -> int:
	var letter := posmod(step, 7)
	@warning_ignore("integer_division")
	return (step / 7 + 1) * 12 + Theory.LETTER_NOTES[letter] + _signature_says(letter, _signature(sheet()))


func _pointer(_id: int, pos: Vector2, phase: int) -> void:
	var s := sheet()
	if not String(s.get("kind", "notes")) in ["notes", "rhythm"]:
		var what := Pictures.hit(self, s, pos, phase)
		if what >= 0:
			picture_hit.emit(what)
		return
	if not bool(s.get("touch", false)) or _systems.is_empty():
		return
	if phase == UP:
		_touch_step = -1000
		return
	var q: Dictionary = _systems[0]
	var best := ""
	var off := INF
	for clef: String in q["staves"]:
		var d := absf(pos.y - float(q["staves"][clef]) - 2.0 * _sp)
		if d < off:
			off = d
			best = clef
	var step := int(BOTTOM[best]) + 8 - roundi((pos.y - float(q["staves"][best])) / (0.5 * _sp))
	step = clampi(step, int(BOTTOM[best]) - 4, int(BOTTOM[best]) + 12)
	if step == _touch_step or (phase == MOVE and _touch_step == -1000):
		return
	_touch_step = step
	var n := note_of_step(step)
	s["ghost"] = n
	s["ghost_x"] = pos.x
	s["ghost_mark"] = ""
	staff_hit.emit(n)
	refresh()


## A note put on the staff with a finger.
func _draw_ghost(s: Dictionary, note: int, where: float, mark: String) -> void:
	var q: Dictionary = _systems[0]
	var clef := _clef_of(note, _clefs(s, s.get("events", [])))
	var x := clampf(where - 0.65 * _sp, float(q["x0"]) + _sp, size.x - 4.0 * _sp)
	var st := staff_step(note)
	var it := [_y(st, clef, q), st, clef, note]
	_ledgers(x, it, q)
	var color: Color = {"good": App.color("play").darkened(0.3), "bad": App.color("rec")}.get(mark, App.color("screen_d").darkened(0.35))
	_sign(0xE0A4, Vector2(x, it[0]), color)
	var up: bool = it[0] > float(q["staves"][clef]) + 2.0 * _sp + 0.1
	var sx := x + (1.24 * _sp if up else 0.06 * _sp)
	draw_line(Vector2(sx, it[0]), Vector2(sx, it[0] + (-3.5 if up else 3.5) * _sp), color, maxf(_sp * 0.13, 1.2))
	if bool(s.get("ghost_name", true)):
		Draw.label(self, Vector2(x + 2.3 * _sp, it[0] + 5.0), Theory.note_name(note, false), 15, color)


## The line that moves with the music. It has a layer of its own, so the sheet
## isn't drawn anew for every picture. It also watches the keys for the
## pictures, which show what is being held.
class Cursor extends Control:
	var sheet
	var _shown := -1.0
	var _held: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_dt: float) -> void:
		if not sheet.is_visible_in_tree():
			return
		if not String(sheet.sheet().get("kind", "notes")) in ["notes", "rhythm"]:
			var now: Array = App.sounding_notes()
			if now != _held:
				_held = now
				sheet.queue_redraw()
		var t := -1.0
		if bool(sheet.sheet().get("line", false)):
			t = App.pattern_tick() if sheet.sheet().has("pattern") else App.score_tick()
		if t != _shown:
			_shown = t
			queue_redraw()

	func _draw() -> void:
		if _shown < 0.0:
			return
		var q: Dictionary = sheet.system_at(_shown)
		if q.is_empty():
			return
		var x: float = sheet.x_of(_shown, q) + 0.65 * float(sheet._sp)
		var z: float = sheet._sp
		var c := App.color("screen_a")
		draw_line(Vector2(x, float(q["top"]) - 2.6 * z), Vector2(x, float(q["bottom"]) + 2.0 * z), Color(c, 0.85), 2.0)
