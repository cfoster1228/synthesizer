extends RefCounted
## Makes up practice rounds: short lessons with new questions every time.
## Each has levels; a good round leads to the next one.

const Theory = preload("res://core/music/theory.gd")
const Notation = preload("res://core/music/notation.gd")

## id, name, what it is about, and what each level adds.
const KINDS := [
	["notes", "Read notes", "Four notes on the staff. Play them.", ["Middle C to the next", "Further up", "The low staff", "Both staves", "With sharps and flats in front"]],
	["rhythm", "Tap rhythms", "A bar or two on paper. Tap it in time.", ["Quarters and halves", "Eighths and rests", "Dots and ties", "Sixteenths", "Threes, and off the beat"]],
	["numbers", "Hear the number", "First the chords of home, then one note. Which number of the scale is it?", ["1, 3 and 5", "1 to 5", "All seven", "All seven, in any key"]],
	["intervals", "Hear the distance", "Two notes, one after the other and then together. How far apart are they?", ["Far or near", "Thirds, fourths, fifths", "Up to the fifth", "Up to the octave"]],
	["chords", "Hear the chord", "One chord. Which kind?", ["Major or minor", "Four kinds of three", "Sevenths", "All of them"]],
	["echo", "Play it back", "A few notes by ear. The first one glows.", ["Three notes", "Four notes", "Five notes", "Five, with leaps", "Seven"]],
]


static func index(id: String) -> int:
	for i in KINDS.size():
		if KINDS[i][0] == id:
			return i
	return 0


static func levels(id: String) -> int:
	return (KINDS[index(id)][3] as Array).size()


## A round as a lesson, as if it came from a file.
static func make(id: String, level: int, rng: RandomNumberGenerator) -> Dictionary:
	var kind: Array = KINDS[index(id)]
	level = clampi(level, 1, levels(id))
	var steps: Array = []
	var before := ""
	var count: int = {"rhythm": 6}.get(id, 8)
	while steps.size() < count:
		var st: Dictionary
		match id:
			"notes":
				st = _notes(level, rng)
			"rhythm":
				st = _rhythm(level, rng)
			"numbers":
				st = _numbers(level, rng, steps.is_empty())
			"intervals":
				st = _intervals(level, rng)
			"chords":
				st = _chords(level, rng)
			_:
				st = _echo(level, rng)
		var sig := JSON.stringify([st.get("wait"), st.get("score", {}), st.get("demo", 0)])
		if sig == before:                                # not the same twice in a row
			continue
		before = sig
		if steps.is_empty():
			st["do"] = [["stop"], ["fresh"]] + _setting(id, level) + st.get("do", [])
		steps.append(st)
	return {"id": "practice_" + id, "course": "practice", "practice": id, "level": level, "unit": "Practice, level %d" % level,
		"title": "%s: %s" % [kind[1], kind[3][level - 1]], "steps": steps}


static func _setting(id: String, level: int) -> Array:
	if id == "rhythm":
		return [["mode", "drum"], ["tempo", [84, 84, 80, 72, 76][level - 1]], ["metronome", true], ["score"]]
	return [["mode", "synth"], ["sound", "Grand Piano"], ["lock", false], ["chord", 0], ["key", 0], ["scale", "major"], ["octave", 3 if id == "notes" and level == 3 else 4], ["tempo", 100], ["score"]]


static func _pick(list: Array, rng: RandomNumberGenerator):
	return list[rng.randi_range(0, list.size() - 1)]


static func _notes(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var key := 0
	var low := 60
	var high := 72
	var clef := "treble"
	match level:
		2:
			high = 79
		3:
			low = 48
			high = 60
			clef = "bass"
		4:
			low = 53
			high = 67
			clef = "grand"
		5:
			key = _pick([7, 5, 2, 10], rng)
			high = 76
	var pool: Array = []
	for n in range(low, high + 1):
		if Theory.in_scale(n, key, "major"):
			pool.append(n)
	var at := rng.randi_range(0, pool.size() - 1)
	var words: PackedStringArray = []
	for i in 4:
		words.append(_written(pool[at], key) + ":q")
		var step: int = _pick([1, 1, -1, -1, 2, -2, 3, -3, 4, -4], rng)
		if at + step < 0 or at + step >= pool.size():
			step = -step
		at = clampi(at + step, 0, pool.size() - 1)
	var st := {"say": "Play these four." if level < 5 else "In %s. Play these four." % Theory.key_name(key, "major"), "wait": {"read": true},
		"score": {"text": " ".join(words), "clef": clef, "no_meter": true}}
	if level == 5:
		st["do"] = [["key", key]]
	return st


static func _written(note: int, key: int) -> String:
	var s := Theory.spell(note, key, "major")
	return String(s["name"]) + str(s["octave"])


const CELLS := [
	[],
	["x:q", "x:q", "x:q", "x:h"],
	["x:q", "x:e x", "x:e x", "r:q", "x:h", "x:q"],
	["x:q. x:e", "x:q", "x:e x", "x:q x:e x:e~ x:e x:e", "x:h", "r:q"],
	["x:s x x x", "x:e x:s x", "x:s x x:e", "x:q", "x:e x", "x:e. x:s"],
	["x:et x x", "x:qt x:et", "r:e x", "x:q", "x:e x:q x:e", "x:e x"],
]


static func _rhythm(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var bars: int = 1 if level in [1, 4] else 2
	var text := ""
	for b in bars:
		var left := 48
		var line := ""
		while left > 0:
			var cell: String = _pick(CELLS[level], rng)
			var n := Notation.length(Notation.read(cell))
			if n > left or (left == 48 and b == 0 and cell.begins_with("r")):
				continue
			if cell == "r:q" and line.ends_with("r:q "):
				continue
			line += cell + " "
			left -= n
		text += line + "| "
	return {"say": "Tap it on the glowing pad, in time with the click. The line shows where you are.", "wait": {"tap": true}, "pads": [1],
		"do": [["loop", true, 0, bars], ["rewind"], ["play"]], "score": {"kind": "rhythm", "text": text.trim_suffix("| "), "count": level <= 2}}


static func _numbers(level: int, rng: RandomNumberGenerator, first: bool) -> Dictionary:
	var set: Array = [[0, 2, 4], [0, 1, 2, 3, 4], [0, 1, 2, 3, 4, 5, 6], [0, 1, 2, 3, 4, 5, 6]][level - 1]
	var key := 0 if level < 4 else rng.randi_range(-4, 5)
	var d: int = _pick(set, rng)
	var base := 60 + key
	var demo: Array = []
	for root: int in [0, 5, 7, 0]:
		demo.append([[base - 12 + root, base + root, base + root + 4, base + root + 7], 0.55])
	demo.append([-1, 0.25])
	demo.append([base + int(Theory.SCALES["major"][d]) + (12 if d < 2 and rng.randf() < 0.3 else 0), 1.3])
	return {"say": "Four chords, then one note. Which number of the scale is it? Hum your way home to 1 if you aren't sure." if first else "And this one?",
		"wait": {"choose": set.find(d)}, "choices": set.map(func(i: int) -> String: return str(i + 1)), "demo": demo,
		"ear": true, "wrong": "Not that one. Press HEAR IT, and hum from the note to home.", "do": [["key", posmod(key, 12)]]}


static func _intervals(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var set: Array = [[1, 4, 7, 12], [3, 4, 5, 7], [1, 2, 3, 4, 5, 6, 7], [3, 4, 5, 7, 8, 9, 10, 11]][level - 1]
	var names := {1: "half step", 2: "whole step", 3: "minor 3rd", 4: "major 3rd", 5: "4th", 6: "tritone", 7: "5th", 8: "minor 6th", 9: "major 6th", 10: "minor 7th", 11: "major 7th", 12: "octave"}
	var half: int = _pick(set, rng)
	var low := rng.randi_range(55, 67)
	return {"say": "How far is it from the first note to the second?", "wait": {"choose": set.find(half)},
		"choices": set.map(func(i: int) -> String: return names[i]), "demo": [[low, 0.7], [low + half, 0.7], [[low, low + half], 1.4]],
		"ear": true, "wrong": "No. HEAR IT plays it again. Sing the notes in between."}


static func _chords(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var set: Array = [["", "m"], ["", "m", "dim", "aug"], ["7", "maj7", "m7"], ["", "m", "dim", "7", "maj7", "m7", "sus4"]][level - 1]
	var q: String = _pick(set, rng)
	var root := rng.randi_range(53, 65)
	var notes := Theory.chord_shape(q).map(func(iv) -> int: return root + int(iv))
	var demo: Array = [[notes, 1.3]]
	for n in notes:
		demo.append([n, 0.35])
	demo.append([notes, 1.2])
	return {"say": "Which chord is this?", "wait": {"choose": set.find(q)}, "choices": set.map(func(s: String) -> String: return Theory.CHORD_WORDS[s] if s != "7" else "7th"),
		"demo": demo, "ear": true, "wrong": "Not that one. Listen to the single notes in the middle."}


static func _echo(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var count: int = [3, 4, 5, 5, 7][level - 1]
	var far: int = [1, 2, 2, 4, 3][level - 1]
	var pool: Array = [60, 62, 64, 65, 67] if level == 1 else [60, 62, 64, 65, 67, 69, 71, 72]
	var at := rng.randi_range(0, pool.size() - 1)
	var notes: Array = []
	var demo: Array = []
	for i in count:
		notes.append(pool[at])
		demo.append([pool[at], 0.45 if i < count - 1 else 0.9])
		var step := 0
		while step == 0 or at + step < 0 or at + step >= pool.size():
			step = rng.randi_range(-far, far)
		at += step
	return {"say": "Listen, then play it back. It starts on the glowing key.", "wait": {"seq": notes}, "keys": [notes[0]], "ear": true, "demo": demo}
