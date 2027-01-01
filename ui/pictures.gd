extends RefCounted
## Pictures for the lessons on how music works, drawn on the sheet in
## ui/score.gd. Each is alive: it shows what is being played right now.
##
##   comb     the overtones of one or two notes, and where they meet
##   circle   the twelve notes in fifths, a circle that closes
##   fifths   the same as a line, with a window of seven around the key
##   family   the seven chords of a key, by what they do
##   voices   the last few chords, and how far each finger had to move
##   tune     the line of the chosen track over the chords of the others
##   coach    a list of what makes a tune work, with ticks

const Draw = preload("res://ui/draw.gd")
const Theory = preload("res://core/music/theory.gd")
const Melody = preload("res://core/music/melody.gd")
const Sounds = preload("res://core/sounds.gd")
const Patterns = preload("res://core/patterns.gd")

const PULLS: PackedStringArray = ["AT HOME", "ON THE WAY", "PULLS BACK HOME"]


static func draw(c: Control, s: Dictionary) -> void:
	match String(s["kind"]):
		"comb":
			_comb(c, s)
		"circle":
			_circle(c, s)
		"fifths":
			_fifths(c, s)
		"family":
			_family(c, s)
		"voices":
			_voices(c, s)
		"tune":
			_tune(c, s)
		"coach":
			_coach(c, s)


## What lies under a finger: a note (0 to 11), a chord of the family (0 to 6), or -1.
static func hit(c: Control, s: Dictionary, pos: Vector2, phase: int) -> int:
	if phase != 0:
		return -1
	var best := -1
	var near := 24.0                             # a little beside it is fine
	for spot: Array in s.get("spots", []):
		var r: Rect2 = spot[0]
		if r.has_point(pos) and r.size.x > 40.0:
			return int(spot[1])
		var d := pos.distance_to(r.get_center())
		if r.size.x <= 40.0 and d < near:
			near = d
			best = int(spot[1])
	return best


static func _ink() -> Color:
	return App.color("key_black")


static func _pale() -> Color:
	return App.color("key_black").lerp(App.color("key_white"), 0.45)


static func _good() -> Color:
	return App.color("play").darkened(0.28)


static func _bad() -> Color:
	return App.color("rec")


## The notes a picture is about: given by the lesson, or the last ones played.
static func _notes(s: Dictionary) -> Array:
	if s.has("notes"):
		return s["notes"]
	var now: Array = App.sounding_notes()
	if not now.is_empty():
		s["last"] = now.duplicate()
	return s.get("last", [])


# -------------------------------------------------------------------- comb

## How rough two pure tones sound together: 0 smooth, 1 as rough as it gets
## (Plomp and Levelt's measurements in Sethares' formula, with a slightly finer
## ear, so that a minor third around middle C counts as mild).
static func rough(f1: float, f2: float) -> float:
	var d := 1.5 * absf(f2 - f1) * 0.24 / (0.0207 * minf(f1, f2) + 18.96)
	return clampf((exp(-3.51 * d) - exp(-5.75 * d)) * 5.53, 0.0, 1.0)


## The simplest ratio close to a distance in half steps: [3, 2] for 7.
static func ratio(half_steps: int) -> Array:
	return [[1, 1], [16, 15], [9, 8], [6, 5], [5, 4], [4, 3], [45, 32], [3, 2], [8, 5], [5, 3], [9, 5], [15, 8], [2, 1]][posmod(half_steps, 12) if half_steps != 12 else 12]


static func _comb(c: Control, s: Dictionary) -> void:
	var notes := _notes(s)
	var w := c.size.x
	var h := c.size.y
	if notes.is_empty():
		Draw.label(c, Vector2(w * 0.5, h * 0.5 + 5.0), String(s.get("empty", "Play a note.")), 16, _pale(), 1)
		return
	notes = notes.duplicate()
	notes.sort()
	var f: Array = [Theory.freq(notes[0])]
	if notes.size() > 1 and int(notes[-1]) != int(notes[0]):
		f.append(Theory.freq(notes[-1]))
	var teeth := int(s.get("teeth", 12))
	var left := 86.0
	var right := w - (112.0 if f.size() > 1 else 16.0)
	var top: float = float(f[0]) * (teeth + 0.6)
	var mid := h * 0.5 + 2.0
	var x_of := func(hz: float) -> float: return left + hz / top * (right - left)
	# with "mix" the teeth are as tall as this sound's overtones are loud
	var loud: Array = Sounds.OVERTONES.get(String(App.slot()["name"]), []) if bool(s.get("mix", false)) else []
	c.draw_line(Vector2(left, mid), Vector2(right, mid), _pale(), 1.2)
	# how each pair of neighbors gets on
	var sum := 0.0
	var all := 0.0
	var state := [{}, {}]
	if f.size() > 1:
		for a in range(1, teeth + 1):
			for b in range(1, teeth + 1):
				var fa: float = f[0] * a
				var fb: float = f[1] * b
				if fb > top or absf(fa - fb) > fa * 0.2:
					continue
				var meets := absf(fa - fb) < fa * 0.012
				var weight := 1.0 / (a * b)
				var r := 0.0 if meets else rough(fa, fb)
				sum += r * weight
				r = clampf(r * pow(weight, 0.35) * 1.5, 0.0, 1.0)        # what is loud shows more
				for it: Array in [[0, a], [1, b]]:
					var old: Array = state[it[0]].get(it[1], [0.0, false])
					state[it[0]][it[1]] = [maxf(old[0], r), old[1] or meets]
	all = clampf(sum / 1.4, 0.0, 1.0)                    # a half step at middle C is the full measure
	for k in f.size():
		var up: bool = k == 0
		var n := int(floorf(top / float(f[k])))
		for i in range(1, n + 1):
			var x: float = x_of.call(float(f[k]) * i)
			var tall := (h * 0.5 - 30.0) * (0.45 + 0.55 / sqrt(i))
			if not loud.is_empty():
				tall = (h * 0.5 - 24.0) * clampf(1.0 + (float(loud[i - 1]) if i <= loud.size() else -60.0) / 46.0, 0.03, 1.0)
			var st: Array = state[k].get(i, [0.0, false])
			var col := _ink() if f.size() == 1 else (_good() if st[1] else _pale().lerp(_bad(), float(st[0])))
			var y := mid - tall if up else mid + tall
			c.draw_line(Vector2(x, mid), Vector2(x, y), col, 5.0 if st[1] or f.size() == 1 else 3.5)
			if f.size() == 1:
				# which note each overtone is
				var midi := 69.0 + 12.0 * log(float(f[0]) * i / 440.0) / log(2.0)
				Draw.label(c, Vector2(x, y - 7.0), Theory.note_name(roundi(midi), false), 14, _good() if i in s.get("lit", []) else _ink(), 1)
				Draw.label(c, Vector2(x, mid + 17.0), str(i), 13, _pale(), 1)
		var name := Theory.note_name(int(notes[0]) if k == 0 else int(notes[-1]))
		Draw.label(c, Vector2(14, mid + (-14.0 if up else 26.0)), name, 18, _ink())
		Draw.label(c, Vector2(14, mid + (-34.0 if up else 46.0)), "%d Hz" % roundi(float(f[k])), 12, _pale())
	if f.size() == 1:
		return
	# the verdict
	var half := int(notes[-1]) - int(notes[0])
	var q := ratio(half)
	var bx := right + 14.0
	Draw.label(c, Vector2(bx, 24), "%d : %d" % [q[0] * (1 if half <= 12 else int(pow(2, floorf(half / 12.0)))), q[1]], 19, _ink())
	Draw.fit(c, Vector2(bx, 42), Theory.interval_name(half), 12, _pale(), 96.0, 0)
	var bar := Rect2(bx, h * 0.5 - 4.0, 90.0, 12.0)
	Draw.box(c, bar, _pale().lerp(App.color("key_white"), 0.55), 6.0)
	var shown := pow(all, 0.7)
	Draw.box(c, Rect2(bar.position, Vector2(maxf(bar.size.x * shown, 12.0), 12.0)), _good().lerp(_bad(), shown), 6.0)
	Draw.label(c, Vector2(bx, h * 0.5 + 28.0), "smooth" if all < 0.125 else ("a little rough" if all < 0.45 else "rough"), 14, _good().lerp(_bad(), shown))


# ------------------------------------------------------ twelve notes in fifths

static func _circle(c: Control, s: Dictionary) -> void:
	var r := c.size.y * 0.5 - 16.0
	var mid := Vector2(minf(c.size.x * 0.3, r + 60.0), c.size.y * 0.5)
	var seen: Dictionary = s.get("seen", {})
	var now: Array = App.sounding_notes()
	var spots: Array = []
	var in_key: bool = bool(s.get("key", false))
	var at := func(i: float) -> Vector2: return mid + Vector2(sin(TAU * i / 12.0), -cos(TAU * i / 12.0)) * r
	# the way so far
	var order: Array = s.get("path", [])
	for i in 12:
		var a: Vector2 = at.call(i)
		var z: Vector2 = at.call(i + 1)
		var walked: bool = order.has([i, (i + 1) % 12])
		c.draw_line(a, z, _good() if walked else _pale().lerp(App.color("key_white"), 0.4), 3.0 if walked else 1.5, true)
	for i in 12:
		var pc := i * 7 % 12
		var p: Vector2 = at.call(i)
		var on := now.any(func(n) -> bool: return int(n) % 12 == pc)
		var lit: bool = seen.has(pc) or (in_key and Theory.in_scale(pc, int(App.song["key"]), String(App.song["scale"])))
		Draw.disc(c, p, 14.0 if not on else 17.0, App.color("hint") if on else (App.color("in_scale") if lit else App.color("key_white").darkened(0.12)))
		Draw.label(c, p + Vector2(0, 5), Theory.pitch_class_name(pc), 14, _ink(), 1)
		spots.append([Rect2(p - Vector2(18, 18), Vector2(36, 36)), pc])
	s["spots"] = spots
	_words_beside(c, s, mid.x + r + 42.0)


static func _words_beside(c: Control, s: Dictionary, x: float) -> void:
	var y := 30.0
	for line: String in s.get("words", []):
		Draw.fit(c, Vector2(x, y), line, 16, _ink(), c.size.x - x - 12.0, 0)
		y += 24.0


static func _fifths(c: Control, s: Dictionary) -> void:
	var key := int(App.song["key"])
	var sc := String(App.song["scale"])
	var t := Theory.signature(key, sc)                    # the window goes from t - 1 to t + 5
	var shown := 15
	var w := (c.size.x - 20.0) / shown
	var first := clampi(t + 2 - 7, -8, -1)
	var y := c.size.y * 0.5
	var high := clampf(c.size.y * 0.4, 44.0, 90.0)
	var spots: Array = []
	var now: Array = App.sounding_notes()
	var x0 := 10.0 + (t - 1 - first) * w
	Draw.box(c, Rect2(x0 - 3.0, y - high * 0.5 - 5.0, 7.0 * w + 6.0, high + 10.0), Color(App.color("in_scale"), 0.45), 12.0, 2.5, _good())
	for i in shown:
		var at := first + i
		var letter := Theory.LINE[posmod(at + 1, 7)]
		var acc := floori((at + 1) / 7.0)
		var pc := posmod(Theory.LETTER_NOTES[letter] + acc, 12)
		var r := Rect2(10.0 + i * w + 2.0, y - high * 0.5, w - 4.0, high)
		var inside := at >= t - 1 and at <= t + 5
		var on := now.any(func(n) -> bool: return int(n) % 12 == pc) and (inside or not Theory.in_scale(pc, key, sc))
		Draw.box(c, r, App.color("hint") if on else (App.color("key_white").lightened(0.5) if inside else App.color("key_white").darkened(0.06)), 8.0)
		var name := Theory.LETTERS[letter] + ("#".repeat(acc) if acc > 0 else "b".repeat(-acc))
		if inside and pc == key:
			Draw.disc(c, r.get_center() + Vector2(0, -1), minf(w * 0.42, 17.0), _good())
		Draw.fit(c, r.get_center() + Vector2(0, 5), name, 17, App.color("key_white") if inside and pc == key else (_ink() if inside else _pale()), w - 6.0)
		spots.append([r, pc])
	s["spots"] = spots
	var flats := "%d sharp%s" % [t, "" if t == 1 else "s"] if t > 0 else ("%d flat%s" % [-t, "" if t == -1 else "s"] if t < 0 else "no sharps, no flats")
	Draw.label(c, Vector2(12, 22), "%s %s" % [Theory.key_name(key, sc), sc], 17, _ink())
	Draw.label(c, Vector2(c.size.x - 12, 22), flats, 14, _pale(), 2)
	Draw.label(c, Vector2(12, c.size.y - 12), "flats", 13, _pale())
	Draw.label(c, Vector2(c.size.x - 12, c.size.y - 12), "sharps", 13, _pale(), 2)
	Draw.label(c, Vector2(clampf(x0 + 3.5 * w, 150.0, c.size.x - 150.0), c.size.y - 12), String(s.get("foot", "each one is a fifth above the one on its left")), 13, _ink(), 1)


# --------------------------------------------------------- the chords of a key

static func _family(c: Control, s: Dictionary) -> void:
	var key := int(App.song["key"])
	var sc := String(App.song["scale"])
	var cs := Theory.chord_scale(sc)
	var now := Theory.detect_chord(App.sounding_notes())
	var spots: Array = []
	var place := {}
	var col := c.size.x / 3.0
	for group in 3:
		var x := group * col
		if group > 0:
			c.draw_line(Vector2(x, 12), Vector2(x, c.size.y - 12), _pale().lerp(App.color("key_white"), 0.5), 1.2)
		Draw.label(c, Vector2(x + col * 0.5, 21), PULLS[group], 12, _pale(), 1)
		var members: Array = []
		for d in 7:
			if Theory.pull(key + int(Theory.scale_intervals(cs)[d]), key, sc) == group:
				members.append(d)
		if group == 0:
			members = [0, 5, 2]
		var w := (col - 16.0) / members.size()
		for i in members.size():
			var d: int = members[i]
			var notes := Theory.diatonic_chord(60 + key + int(Theory.scale_intervals(cs)[d]), key, sc)
			var chord := Theory.detect_chord(Array(notes))
			var big: bool = d in [0, 3, 4]
			var r := Rect2(x + 8.0 + i * w + 3.0, 32.0 if big else 42.0, w - 6.0, c.size.y - (44.0 if big else 62.0))
			var on: bool = not now.is_empty() and String(now["quality"]) != "interval" and int(now["root"]) == int(chord["root"])
			Draw.box(c, r, App.color("hint") if on else App.color("key_white").lightened(0.6 if big else 0.35), 10.0, 1.5, _pale())
			var numeral := Theory.roman(chord, key, sc)
			Draw.label(c, r.get_center() + Vector2(0, 1), numeral, 24 if big else 19, _ink(), 1)
			Draw.label(c, r.get_center() + Vector2(0, 21), String(chord["name"]), 15, _pale() if not on else _ink(), 1)
			spots.append([r, d])
			place[d] = r.get_center()
	s["spots"] = spots


static func _voices(c: Control, s: Dictionary) -> void:
	var list: Array = s.get("chords", [])
	if list.is_empty():
		Draw.label(c, Vector2(c.size.x * 0.5, c.size.y * 0.5 + 5.0), String(s.get("empty", "Play a chord.")), 16, _pale(), 1)
		return
	var n := int(s.get("columns", 4))
	var shown := list.slice(maxi(list.size() - n, 0))
	var low := 200
	var high := 0
	for chord: Array in shown:
		low = mini(low, int(chord.min()))
		high = maxi(high, int(chord.max()))
	high = maxi(high, low + 12)
	var w := (c.size.x - 120.0) / n
	# how high each note is drawn; neighbors make room for each other
	var heights: Array = []
	for chord: Array in shown:
		var at := {}
		var sorted := chord.duplicate()
		sorted.sort()
		var before := INF
		for note in sorted:
			before = minf(c.size.y - 30.0 - (int(note) - low) / float(high - low) * (c.size.y - 62.0), before - 16.0)
			at[int(note)] = before
		var over := 32.0 - before                    # pushed out at the top: back down again
		if over > 0.0:
			var floor_ := INF
			sorted.reverse()
			for note in sorted:
				at[int(note)] = maxf(at[int(note)], 32.0 if floor_ == INF else floor_ + 16.0)
				floor_ = at[int(note)]
		heights.append(at)
	for i in shown.size():
		var x := 60.0 + (i + 0.5) * w
		var chord: Array = shown[i]
		if i > 0:
			var moved := 0
			for pair: Array in lead(shown[i - 1], chord):
				var d := absi(int(pair[1]) - int(pair[0]))
				moved += d
				c.draw_line(Vector2(x - w + 34.0, heights[i - 1][int(pair[0])]), Vector2(x - 34.0, heights[i][int(pair[1])]), _good() if d <= 2 else App.color("rec"), 4.0 if d <= 2 else 2.5, true)
			Draw.label(c, Vector2(x - w * 0.5, c.size.y - 8.0), "%d half steps" % moved if moved != 1 else "1 half step", 13, _good() if moved <= 5 else _bad(), 1)
		var what := Theory.detect_chord(chord)
		Draw.label(c, Vector2(x, 20), String(what.get("name", "?")), 17, _ink(), 1)
		for note in chord:
			var p := Vector2(x, heights[i][int(note)])
			Draw.box(c, Rect2(p - Vector2(28, 9), Vector2(56, 18)), App.color("screen_b") if int(note) % 12 == int(what.get("root", -1)) else App.color("screen_c"), 9.0)
			Draw.label(c, p + Vector2(0, 5), Theory.name_in_chord(int(note), what), 13, _ink(), 1)


## Which finger goes where when one chord follows another: each to the nearest
## note, lowest first, so that none crosses another.
static func lead(from: Array, to: Array) -> Array:
	var a := from.duplicate()
	var b := to.duplicate()
	a.sort()
	b.sort()
	var out: Array = []
	if a.size() == b.size():
		for i in a.size():
			out.append([a[i], b[i]])
		return out
	for n in b:
		var best = a[0]
		for m in a:
			if absi(int(m) - int(n)) < absi(int(best) - int(n)):
				best = m
		out.append([best, n])
	return out


static func distance(from: Array, to: Array) -> int:
	var sum := 0
	for pair: Array in lead(from, to):
		sum += absi(int(pair[1]) - int(pair[0]))
	return sum


# ------------------------------------------------------------------ a tune

static func _tune(c: Control, s: Dictionary) -> void:
	var pat: Dictionary = App.cur_pattern()
	var lane := int(App.song["lane"])
	var steps := Patterns.steps(pat)
	var under := Melody.harmony(pat, lane)
	var notes := Melody.tune(pat, lane)
	var left := 12.0
	var w := (c.size.x - 24.0) / steps
	var top := 30.0
	var bottom := c.size.y - 12.0
	# the chords, as columns
	var h := 0
	while h < under.size():
		var n := 1
		while h + n < under.size() and under[h + n].get("name", "") == under[h].get("name", ""):
			n += 1
		var r := Rect2(left + h * Melody.HALF * w + 1.5, 7.0, n * Melody.HALF * w - 3.0, c.size.y - 14.0)
		Draw.box(c, r, App.color("key_white").darkened(0.05 if (h / 2) % 2 == 0 else 0.1), 7.0)
		Draw.label(c, Vector2(r.position.x + 8.0, 23.0), String(under[h].get("name", "")), 14, App.color("rec").lerp(_ink(), 0.35))
		h += n
	for b in range(4, steps, 4):
		c.draw_line(Vector2(left + b * w, top), Vector2(left + b * w, bottom), Color(_pale(), 0.5 if b % 16 == 0 else 0.18), 1.5 if b % 16 == 0 else 1.0)
	if notes.is_empty():
		Draw.label(c, Vector2(c.size.x * 0.5, c.size.y * 0.5 + 8.0), String(s.get("empty", "Your tune goes here.")), 16, _pale(), 1)
		return
	var low := 200
	var high := 0
	for q: Dictionary in notes:
		low = mini(low, q["n"])
		high = maxi(high, q["n"])
	var span := maxi(high - low, 7)
	var before := Vector2.ZERO
	for q: Dictionary in notes:
		var x := left + int(q["at"]) * w
		var y := bottom - 8.0 - (int(q["n"]) - low) / float(span) * (bottom - top - 18.0)
		@warning_ignore("integer_division")
		var fits := Melody.fits(q["n"], under[int(q["at"]) / Melody.HALF])
		var own := Theory.in_scale(q["n"], int(App.song["key"]), String(App.song["scale"]))
		var col := _good() if fits else (App.color("screen_d").darkened(0.15) if own else _bad())
		if before != Vector2.ZERO:
			c.draw_line(before, Vector2(x, y), Color(_pale(), 0.5), 1.5, true)
		Draw.box(c, Rect2(x + 1.0, y - 6.0, maxf(mini(int(q["len"]), steps - int(q["at"])) * w - 2.0, 7.0), 12.0), col, 5.0)
		if w * int(q["len"]) > 20.0:
			@warning_ignore("integer_division")
			Draw.label(c, Vector2(x + w * int(q["len"]) * 0.5, y + 4.5), Theory.name_in_chord(q["n"], under[int(q["at"]) / Melody.HALF]), 11, App.color("key_white"), 1)
		before = Vector2(x + int(q["len"]) * w, y)


const ADVICE := {
	"lands": ["It lands", "Notes of the chord on beats 1 and 3."],
	"steps": ["It walks", "More steps than leaps."],
	"peak": ["One summit", "A highest note that comes only once."],
	"returns": ["It returns", "The rhythm of a bar comes back in another."],
	"breathes": ["It breathes", "A gap somewhere, best after a line."],
	"home": ["It comes home", "The last note is home."],
	"open": ["It stays open", "The last note is not home."],
	"asks": ["It asks", "Halfway it stops, but not at home."],
	"range": ["It can be sung", "Neither too flat nor too wide."],
	"roots": ["On the roots", "Every bar starts on the root of its chord."],
	"walks": ["It leads on", "The last note of a bar is next to the next root."],
}


static func _coach(c: Control, s: Dictionary) -> void:
	var said := Melody.review(App.cur_pattern(), int(App.song["lane"]))
	var blank := Melody.tune(App.cur_pattern(), int(App.song["lane"])).is_empty()
	var rules: Array = s.get("rules", ["lands", "steps", "peak", "returns", "breathes", "home"])
	var rows := ceili(rules.size() / 2.0)
	var high := (c.size.y - 12.0) / rows
	var w := c.size.x * 0.5 - 12.0
	var font := ThemeDB.fallback_font
	for i in rules.size():
		var it: Array = said.get(rules[i], [false, "?"])
		@warning_ignore("integer_division")
		var p := Vector2(12.0 + (i / rows) * (w + 8.0), 6.0 + (i % rows) * high)
		var mid := p + Vector2(14, high * 0.5)
		Draw.disc(c, mid, 11.0, _good() if it[0] else App.color("key_white").darkened(0.15))
		if it[0]:
			c.draw_polyline(PackedVector2Array([mid + Vector2(-5, 0), mid + Vector2(-1.5, 4.5), mid + Vector2(5.5, -4.5)]), App.color("key_white"), 2.6, true)
		var words: Array = ADVICE.get(rules[i], [String(rules[i]), ""])
		var text := String(words[1]) if blank else String(it[1])
		var room := w - 36.0
		var fs := 13
		while fs > 11 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		var two: bool = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room and high > 46.0
		var tall := 32.0 if not two else 46.0
		var x := p.x + 32.0
		var y := mid.y - tall * 0.5
		Draw.label(c, Vector2(x, y + 13.0), String(words[0]), 15, _ink())
		if two:
			c.draw_multiline_string(font, Vector2(x, y + 28.0), text, HORIZONTAL_ALIGNMENT_LEFT, room, fs, 2, _pale().lerp(_ink(), 0.4))
		else:
			Draw.fit(c, Vector2(x, y + 28.0), text, fs, _pale().lerp(_ink(), 0.4), room, 0)
