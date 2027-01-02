extends RefCounted
## Looks at a tune the way a friendly teacher would: which chords are under it,
## which of its notes belong to them, and what could be better.

const Cfg = preload("res://core/config.gd")
const Patterns = preload("res://core/patterns.gd")
const Theory = preload("res://core/music/theory.gd")

const HALF := 8                                  # chords are looked for in every half bar
const SHAPES: PackedStringArray = ["", "m", "7", "m7", "maj7", "dim", "sus4", "7b9"]


## The chord under every half bar of a pattern, as Theory.detect_chord gives it
## ({} where nothing plays). The track `except` is the tune and doesn't count.
static func harmony(pat: Dictionary, except: int) -> Array:
	var out: Array = []
	var steps := Patterns.steps(pat)
	@warning_ignore("integer_division")
	for h in steps / HALF:
		out.append(_chord_in(pat, except, h * HALF, (h + 1) * HALF))
	# a half bar with too little in it goes along with its neighbor
	for h in out.size():
		if (out[h] as Dictionary).is_empty():
			var other: int = h - 1 if h % 2 == 1 else h + 1
			if other < out.size() and not (out[other] as Dictionary).is_empty():
				out[h] = out[other]
			elif h > 0:
				out[h] = out[h - 1]
	# Am and Am7 in the same bar are one chord
	for h in range(0, out.size() - 1, 2):
		var a: Dictionary = out[h]
		var b: Dictionary = out[h + 1]
		if not a.is_empty() and not b.is_empty() and a["root"] == b["root"] and a["name"] != b["name"]:
			if String(a["quality"]).begins_with("m") == String(b["quality"]).begins_with("m"):
				var plain: Dictionary = a if String(a["name"]).length() <= String(b["name"]).length() else b
				out[h] = plain
				out[h + 1] = plain
	return out


static func _chord_in(pat: Dictionary, except: int, from: int, to: int) -> Dictionary:
	var weight := PackedFloat32Array()
	weight.resize(12)
	var lowest := 999
	var first := 999                             # the lowest note that starts right away carries the chord
	for lane in Patterns.LANES:
		if lane == except:
			continue
		var list: Array = Patterns.notes(pat, lane)
		if list.is_empty():
			continue
		var cycle := int(pat["lens"][lane]) if int(pat["lens"][lane]) > 0 else list.size()
		for i in range(maxi(from - 32, 0), to):
			var st = list[i % cycle] if i % cycle < list.size() else null
			if st == null:
				continue
			var end: int = i + maxi(int(st.get("len", 1)), 1)
			var over := mini(end, to) - maxi(i, from)
			if over <= 0:
				continue
			var struck: float = 3.0 if (st["n"] as Array).size() >= 3 else 1.0      # a chord says more than a line
			for n in st["n"]:
				weight[int(n) % 12] += sqrt(over) * struck
				lowest = mini(lowest, int(n))
				if i <= from + 1:
					first = mini(first, int(n))
	var sum := 0.0
	for w in weight:
		sum += w
	if sum <= 0.0:
		return {}
	if first == 999:
		first = lowest
	var best := {}
	var most := -INF
	for root in 12:
		for q in SHAPES:
			var shape := Theory.chord_shape(q)
			var inside := 0.0
			for iv in shape:
				inside += weight[(root + int(iv)) % 12]
			# notes of the chord that are missing or hardly there speak against it
			var thin := 0.0
			for iv in shape:
				thin += maxf(inside / shape.size() - weight[(root + int(iv)) % 12], 0.0)
			var points := inside - 1.5 * (sum - inside) - 0.7 * thin - 0.05 * sum * (shape.size() - 3)
			if first % 12 == root:
				points += 0.3 * sum
			if Theory.in_scale(root, Theory.key_now, Theory.scale_now):
				points += 0.02 * sum
			if points > most:
				most = points
				best = {"root": root, "quality": q, "bass": first % 12}
	# a bass alone says neither major nor minor: then the key decides
	var r: int = best["root"]
	if best["quality"] != "sus4" and weight[(r + 3) % 12] + weight[(r + 4) % 12] <= 0.0 and Theory.in_scale(r, Theory.key_now, Theory.scale_now):
		var size := 4 if String(best["quality"]) in ["7", "m7", "maj7"] else 3
		var own := Theory.detect_chord(Array(Theory.diatonic_chord(60 + r, Theory.key_now, Theory.chord_scale(Theory.scale_now), size)))
		if int(own.get("root", -1)) == r and SHAPES.has(String(own["quality"])):
			best["quality"] = own["quality"]
	best["name"] = Theory.name_in_chord(best["root"], best) + String(best["quality"])
	return best


static func fits(note: int, chord: Dictionary) -> bool:
	return chord.is_empty() or Theory.chord_shape(String(chord["quality"])).has(posmod(note - int(chord["root"]), 12))


## The names of a chord's notes: "G, B or D".
static func names(chord: Dictionary) -> String:
	var l: PackedStringArray = []
	for iv in Theory.chord_shape(String(chord["quality"])):
		l.append(Theory.name_in_chord(int(chord["root"]) + int(iv), chord))
	return ", ".join(l.slice(0, -1)) + " or " + l[-1]


## The notes of a track: [{at, len, n: the highest note}].
static func tune(pat: Dictionary, lane: int) -> Array:
	var out: Array = []
	for i in Patterns.steps(pat):
		var st = Patterns.note_at(pat, lane, i)
		if st != null and not (st["n"] as Array).is_empty():
			out.append({"at": i, "len": maxi(int(st.get("len", 1)), 1), "n": int((st["n"] as Array).max())})
	return out


static func _where(at: int) -> String:
	@warning_ignore("integer_division")
	return "Bar %d, beat %d" % [at / 16 + 1, (at % 16) / 4 + 1]


## What there is to say about a tune: {name of the rule: [ok, a sentence]}.
##   lands    the notes on beats 1 and 3 belong to the chord
##   steps    it moves mostly by step
##   peak     there is one highest place
##   returns  the rhythm of one bar comes back in another
##   breathes there is a gap somewhere
##   home     it ends on the home note
##   open     it ends somewhere else
##   asks     its first half stops on another note than home
##   roots    every bar starts on the lowest note of its chord (for a bass)
##   walks    the last note of a bar is next to the first of the next one
##   range    neither a monotone nor out of anyone's reach
static func review(pat: Dictionary, lane: int) -> Dictionary:
	var notes := tune(pat, lane)
	var under := harmony(pat, lane)
	var out := {}
	if notes.is_empty():
		for rule in ["lands", "steps", "peak", "returns", "breathes", "home", "open", "range", "asks", "roots", "walks"]:
			out[rule] = [false, "There is nothing to hear yet."]
		return out
	# ---- on the strong beats
	var strong := 0
	var good := 0
	var hint := ""
	for q: Dictionary in notes:
		var at: int = q["at"]
		if at % HALF != 0:
			continue
		strong += 1
		@warning_ignore("integer_division")
		var c: Dictionary = under[at / HALF]
		if fits(q["n"], c):
			good += 1
		elif hint == "":
			hint = "%s: %s isn't in the chord %s. Try %s." % [_where(at), Theory.name_in_chord(q["n"], c), c["name"], names(c)]
	if strong < maxi(Patterns.bars(pat), 2):
		out["lands"] = [false, "Put more notes right on beats 1 and 3."]
	else:
		out["lands"] = [good >= strong * 0.8, hint if good < strong * 0.8 else "%d of %d strong beats land on a note of the chord." % [good, strong]]
	# ---- steps and leaps
	var moves := 0
	var small := 0
	for i in range(1, notes.size()):
		var d := absi(int(notes[i]["n"]) - int(notes[i - 1]["n"]))
		if d > 0:
			moves += 1
			small += 1 if d <= 2 else 0
	out["steps"] = [moves >= 3 and small >= moves * 0.5, ("%d of %d moves are steps." % [small, moves]) if moves >= 3 and small >= moves * 0.5 else
		("Only %d of %d moves are steps. Fill a leap in with the notes between." % [small, moves] if moves >= 3 else "It hardly moves yet.")]
	# ---- one top
	var high := 0
	var low := 200
	for q: Dictionary in notes:
		high = maxi(high, q["n"])
		low = mini(low, q["n"])
	var tops := 0
	var last_top := -99
	for q: Dictionary in notes:
		if int(q["n"]) == high:
			if int(q["at"]) - last_top > 4:
				tops += 1
			last_top = int(q["at"]) + int(q["len"])
	out["peak"] = [tops == 1 and high - low >= 3, "It is %s, and it comes only once." % Theory.note_name(high, false) if tops == 1 else "%s, the highest note, comes up %d times. Once is stronger." % [Theory.note_name(high, false), tops]]
	out["range"] = [high - low >= 5 and high - low <= 16, "It spans %d half steps." % (high - low) if high - low >= 5 and high - low <= 16 else
		("Everything lies within %d half steps. Go further up once." % (high - low) if high - low < 5 else "%d half steps from bottom to top: nobody can hum that." % (high - low))]
	# ---- something comes back
	var best := 0.0
	var bars := Patterns.bars(pat)
	var rows: Array = []
	for b in bars:
		var r := {}
		for q: Dictionary in notes:
			@warning_ignore("integer_division")
			if int(q["at"]) / 16 == b:
				r[int(q["at"]) % 16] = true
		rows.append(r)
	for a in bars:
		for b in range(a + 1, bars):
			if (rows[a] as Dictionary).size() < 2 or (rows[b] as Dictionary).size() < 2:
				continue
			var same := 0
			for k in rows[a]:
				same += 1 if (rows[b] as Dictionary).has(k) else 0
			best = maxf(best, 2.0 * same / ((rows[a] as Dictionary).size() + (rows[b] as Dictionary).size()))
	out["returns"] = [best >= 0.75, "The rhythm of one bar comes back in another." if best >= 0.75 else "Nothing comes back yet. Give another bar the rhythm of bar 1."]
	# ---- air
	var gap := 0
	for i in notes.size():
		var end := int(notes[i]["at"]) + int(notes[i]["len"])
		var nxt := int(notes[i + 1]["at"]) if i + 1 < notes.size() else Patterns.steps(pat)
		gap = maxi(gap, nxt - end)
	out["breathes"] = [gap >= 3, "There is a gap to take a breath." if gap >= 3 else "No place to take a breath. Leave a gap, best at the end of a line."]
	# ---- the last note
	var last := int(notes[-1]["n"])
	var is_home := posmod(last - Theory.key_now, 12) == 0
	var home_name := Theory.key_name(Theory.key_now, Theory.scale_now)
	out["home"] = [is_home, "It ends on %s." % home_name if is_home else "It ends on %s. Home is %s." % [Theory.note_name(last, false), home_name]]
	@warning_ignore("integer_division")
	var early := notes.filter(func(q: Dictionary) -> bool: return int(q["at"]) < Patterns.steps(pat) / 2)
	var asks: bool = not early.is_empty() and posmod(int(early[-1]["n"]) - Theory.key_now, 12) != 0
	out["asks"] = [asks, "The first half stops on %s: a question." % Theory.note_name(early[-1]["n"], false) if asks else
		("There is no first half yet." if early.is_empty() else "The first half already ends at home. Stop on another note, so that it asks.")]
	_bass_rules(pat, notes, under, out)
	out["open"] = [not is_home, "It ends on %s and stays open." % Theory.note_name(last, false) if not is_home else "It ends at home, so it sounds finished. End on another note."]
	return out


## What a bass line should do.
static func _bass_rules(pat: Dictionary, notes: Array, under: Array, out: Dictionary) -> void:
	var bars := Patterns.bars(pat)
	out["roots"] = [true, "Every bar starts on its root."]
	out["walks"] = [true, "It walks from bar to bar."]
	var first: Array = []
	var last: Array = []
	for b in bars:
		var here := notes.filter(func(q: Dictionary) -> bool:
			@warning_ignore("integer_division")
			return int(q["at"]) / 16 == b)
		first.append(here[0] if not here.is_empty() else {})
		last.append(here[-1] if not here.is_empty() else {})
	for b in range(bars - 1, -1, -1):
		var c: Dictionary = under[b * 2]
		if first[b].is_empty() or int(first[b]["at"]) % 16 != 0:
			out["roots"] = [false, "Bar %d needs a note on beat 1." % (b + 1)]
		elif not c.is_empty() and posmod(int(first[b]["n"]) - int(c["root"]), 12) != 0:
			out["roots"] = [false, "Bar %d is %s: start it on %s." % [b + 1, c["name"], Theory.name_in_chord(c["root"], c)]]
		var nxt := (b + 1) % bars
		if last[b].is_empty() or first[nxt].is_empty() or last[b] == first[b]:
			out["walks"] = [false, "Bar %d has no step that leads on." % (b + 1)]
		else:
			var d := absi(int(last[b]["n"]) - int(first[nxt]["n"]))
			if d == 0 or d > 2:
				out["walks"] = [false, "The last note of bar %d is %s. Put it right next to %s, which comes after it." % [b + 1, Theory.note_name(last[b]["n"], false), Theory.note_name(first[nxt]["n"], false)]]
