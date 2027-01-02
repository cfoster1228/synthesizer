extends RefCounted
## Music theory helpers: note names, scales, chords.
##
## Notes are MIDI numbers: 60 is middle C, each +1 is one half step (one key
## to the right on a piano, black keys included). 12 half steps make an octave.

const LETTERS: PackedStringArray = ["C", "D", "E", "F", "G", "A", "B"]
const LETTER_NOTES: PackedInt32Array = [0, 2, 4, 5, 7, 9, 11]
## The letters in fifths, from F up. Fifths are what sharps and flats come in.
const LINE: PackedInt32Array = [3, 0, 4, 1, 5, 2, 6]

## Scale recipes: distance in half steps from the first note (the "root").
const SCALES := {
	"major": [0, 2, 4, 5, 7, 9, 11],
	"minor": [0, 2, 3, 5, 7, 8, 10],
	"major pentatonic": [0, 2, 4, 7, 9],
	"minor pentatonic": [0, 3, 5, 7, 10],
	"blues": [0, 3, 5, 6, 7, 10],
	"dorian": [0, 2, 3, 5, 7, 9, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10],
	"harmonic minor": [0, 2, 3, 5, 7, 8, 11],
	"chromatic": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
	"phrygian": [0, 1, 3, 5, 7, 8, 10],
	"lydian": [0, 2, 4, 6, 7, 9, 11],
	"locrian": [0, 1, 3, 5, 6, 8, 10],
}
const SCALE_ORDER: PackedStringArray = [
	"major", "minor", "major pentatonic", "minor pentatonic", "blues",
	"dorian", "mixolydian", "harmonic minor", "chromatic", "phrygian",
	"lydian", "locrian",
]
## How many fifths above its major scale a scale has its home: C major is the
## same seven notes as D dorian (2), A minor (3) and E phrygian (4).
const HOME_IN_FIFTHS := {
	"major": 0, "minor": 3, "major pentatonic": 0, "minor pentatonic": 3, "blues": 3,
	"dorian": 2, "mixolydian": 1, "harmonic minor": 3, "chromatic": 0, "phrygian": 4,
	"lydian": -1, "locrian": 5,
}
## Five- and six-note scales borrow chords from a seven-note parent.
const CHORD_PARENT := {
	"major pentatonic": "major", "minor pentatonic": "minor", "blues": "minor",
	"chromatic": "major",
}

## Chord recipes: half steps above the root.
const CHORDS := [
	["maj7", [0, 4, 7, 11]], ["7", [0, 4, 7, 10]], ["m7", [0, 3, 7, 10]],
	["m7b5", [0, 3, 6, 10]], ["dim7", [0, 3, 6, 9]], ["6", [0, 4, 7, 9]], ["m6", [0, 3, 7, 9]],
	["", [0, 4, 7]], ["m", [0, 3, 7]], ["dim", [0, 3, 6]], ["aug", [0, 4, 8]],
	["sus4", [0, 5, 7]], ["sus2", [0, 2, 7]], ["5", [0, 7]],
	["add9", [0, 2, 4, 7]], ["m add9", [0, 2, 3, 7]], ["7sus4", [0, 5, 7, 10]], ["m maj7", [0, 3, 7, 11]],
	["9", [0, 2, 4, 7, 10]], ["m9", [0, 2, 3, 7, 10]], ["maj9", [0, 2, 4, 7, 11]], ["7b9", [0, 1, 4, 7, 10]],
]
const CHORD_WORDS := {
	"": "major", "m": "minor", "dim": "diminished", "aug": "augmented",
	"sus4": "suspended 4th", "sus2": "suspended 2nd", "5": "power chord",
	"maj7": "major 7th", "7": "dominant 7th", "m7": "minor 7th",
	"m7b5": "half-diminished", "dim7": "diminished 7th", "6": "major 6th", "m6": "minor 6th",
	"add9": "major with a 9th", "m add9": "minor with a 9th", "7sus4": "7th, suspended 4th", "m maj7": "minor, major 7th",
	"9": "9th", "m9": "minor 9th", "maj9": "major 9th", "7b9": "7th, flat 9th",
}
## How many letters above the root a chord note is written, by its half steps:
## the 3rd of a chord is always two letters up, whatever it sounds like.
const CHORD_LETTERS: PackedInt32Array = [0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6]
const INTERVAL_NAMES: PackedStringArray = [
	"unison", "minor 2nd", "major 2nd", "minor 3rd", "major 3rd", "perfect 4th",
	"tritone", "perfect 5th", "minor 6th", "major 6th", "minor 7th", "major 7th", "octave",
]
const ROMAN: PackedStringArray = ["I", "II", "III", "IV", "V", "VI", "VII"]

## The key the music is in. Note names depend on it: the same black key is Bb
## in F major and A# in B major. The app keeps these two up to date.
static var key_now := 0
static var scale_now := "major"


static func use_key(key: int, scale: String) -> void:
	key_now = posmod(key, 12)
	scale_now = scale


## Sharps (above zero) or flats (below) of the key signature.
static func signature(key: int, scale: String) -> int:
	var up := int(HOME_IN_FIFTHS.get(scale, 0))
	var fifths := posmod((key - 7 * up) * 7, 12)          # of the major scale with these notes
	if fifths > 6 or (fifths == 6 and up >= 2):           # E flat minor rather than D sharp minor
		fifths -= 12
	return fifths


## How a note is written in a key: {letter: 0 to 6 from C, acc: -1, 0 or 1,
## octave: the octave of the letter, name: "Bb"}.
static func spell(note: int, key: int = -1, scale: String = "") -> Dictionary:
	if key < 0:
		key = key_now
		scale = scale_now
	# along the line of fifths each name comes up once in any twelve; these
	# twelve hold the notes of the key and the sharps and flats usual in it
	var home := signature(key, scale)
	var at := home - 3 + posmod(posmod(note, 12) * 7 - (home - 3), 12)
	var acc := floori((at + 1) / 7.0)
	if absi(acc) > 1 or (absi(acc) == 1 and is_plain(note) and not in_scale(note, key, scale)):
		at += -12 if acc > 0 else 12                      # no double sharps, and no E# without need
		acc = floori((at + 1) / 7.0)
	return _written(note, LINE[posmod(at + 1, 7)], acc)


static func _written(note: int, letter: int, acc: int) -> Dictionary:
	return {
		"letter": letter, "acc": acc, "octave": floori((note - acc) / 12.0) - 1,
		"name": LETTERS[letter] + ("#".repeat(acc) if acc > 0 else "b".repeat(-acc)),
	}


## Is there a white key for it?
static func is_plain(note: int) -> bool:
	return LETTER_NOTES.has(posmod(note, 12))


static func note_name(note: int, with_octave: bool = true) -> String:
	var s := spell(note)
	return String(s["name"]) + (str(s["octave"]) if with_octave else "")


static func pitch_class_name(pc: int) -> String:
	return String(spell(posmod(pc, 12) + 60)["name"])


static func freq(note: float) -> float:
	return 440.0 * pow(2.0, (note - 69.0) / 12.0)


static func is_black(note: int) -> bool:
	var pc := posmod(note, 12)
	return pc == 1 or pc == 3 or pc == 6 or pc == 8 or pc == 10


static func scale_intervals(scale: String) -> Array:
	return SCALES.get(scale, SCALES["major"])


static func in_scale(note: int, key: int, scale: String) -> bool:
	return scale_intervals(scale).has(posmod(note - key, 12))


## Nearest scale note at or below the given note.
static func snap(note: int, key: int, scale: String) -> int:
	var iv := scale_intervals(scale)
	for down in 12:
		if iv.has(posmod(note - down - key, 12)):
			return note - down
	return note


## The note for a scale step. Step 0 is the root at `base` (a MIDI note that
## should be a root note), step 7 in a major scale is the root an octave up.
static func degree_note(step: int, key: int, scale: String, base_octave: int) -> int:
	var iv := scale_intervals(scale)
	var n := iv.size()
	var octave := int(floor(float(step) / n))
	var idx := posmod(step, n)
	return (base_octave + 1) * 12 + key + octave * 12 + int(iv[idx])


## Which scale step (0-based) a note is, or -1 if it is outside the scale.
static func degree_of(note: int, key: int, scale: String) -> int:
	return scale_intervals(scale).find(posmod(note - key, 12))


static func chord_scale(scale: String) -> String:
	return CHORD_PARENT.get(scale, scale)


## Build a chord by stacking every other scale note on top of `root_note`
## (root, third, fifth, and with size 4 the seventh).
static func diatonic_chord(root_note: int, key: int, scale: String, size: int = 3) -> PackedInt32Array:
	var cs := chord_scale(scale)
	var iv := scale_intervals(cs)
	var root := snap(root_note, key, cs)
	var deg := iv.find(posmod(root - key, 12))
	var out := PackedInt32Array()
	var n := iv.size()
	for k in size:
		var d := deg + k * 2
		@warning_ignore("integer_division")
		var note := root - int(iv[deg]) + int(iv[d % n]) + 12 * (d / n)
		out.append(note)
	return out


## Name the chord made by these notes. Returns a dictionary:
## {name: "Am", root: 9, bass: 9, quality: "m", words: "A minor"} or {} if unknown.
## The lowest note is the root if it can be: C E G A is C6, A C E G is Am7.
static func detect_chord(notes: Array) -> Dictionary:
	var pcs: Array = []
	var lowest := 999
	for x in notes:
		var n := int(x)
		lowest = mini(lowest, n)
		var pc := posmod(n, 12)
		if not pcs.has(pc):
			pcs.append(pc)
	if pcs.size() < 2:
		return {}
	pcs.sort()
	# Try the lowest note as the root first so inversions are named sensibly.
	var order: Array = [posmod(lowest, 12)]
	for pc in pcs:
		if not order.has(pc):
			order.append(pc)
	# a sixth chord upside down is a seventh chord: that name comes first then
	var sixth := ["6", "m6"]
	for pass_ in 2:
		for root: int in order:
			for entry in CHORDS:
				var shape: Array = entry[1]
				if shape.size() != pcs.size() or (pass_ == 0 and root != order[0] and sixth.has(entry[0])):
					continue
				if shape.all(func(iv) -> bool: return pcs.has(posmod(root + int(iv), 12))):
					var q: String = entry[0]
					var c := {"root": root, "quality": q, "bass": posmod(lowest, 12)}
					var nm := name_in_chord(root, c)
					c["words"] = nm + " " + String(CHORD_WORDS.get(q, q))
					c["name"] = nm + q.replace("m add9", "m(add9)").replace("m maj7", "m(maj7)")
					if c["bass"] != root:
						c["name"] += "/" + name_in_chord(c["bass"], c)
					return c
	if pcs.size() == 2:
		var d := posmod(int(pcs[1]) - int(pcs[0]), 12)
		return {"name": INTERVAL_NAMES[d], "root": pcs[0], "quality": "interval", "words": INTERVAL_NAMES[d]}
	return {}


## The notes of a chord as half steps above its root.
static func chord_shape(quality: String) -> Array:
	for entry in CHORDS:
		if entry[0] == quality:
			return entry[1]
	return []


## How a note of a chord is written: in E major the third is G#, never Ab,
## whatever the key of the piece.
static func spell_in_chord(note: int, chord: Dictionary) -> Dictionary:
	if chord.is_empty() or String(chord.get("quality", "interval")) == "interval":
		return spell(note)
	var root := int(chord["root"])
	var above := posmod(note - root, 12)
	if not chord_shape(String(chord["quality"])).has(above):
		return spell(note)
	var r := _spell_root(root, String(chord["quality"]))
	var up := CHORD_LETTERS[above]
	if above == 6 and not String(chord["quality"]).contains("dim") and not String(chord["quality"]).contains("b5"):
		up = 3
	elif above == 9 and String(chord["quality"]) == "dim7":
		up = 6
	elif above == 8:
		up = 4                                            # only in augmented chords here
	var letter := (int(r["letter"]) + up) % 7
	var acc := posmod(note - LETTER_NOTES[letter] + 6, 12) - 6
	if absi(acc) > 1:
		return spell(note)
	return _written(note, letter, acc)


## Chords from outside the key go by their usual names: Ab major, but G# minor.
static func _spell_root(root: int, quality: String) -> Dictionary:
	if is_plain(root) or in_scale(root, key_now, scale_now):
		return spell(root)
	var dark := quality.begins_with("dim") or (quality.begins_with("m") and not quality.begins_with("maj"))
	var sharp := posmod(root, 12) == 6 or (dark and posmod(root, 12) in [1, 8])
	var natural := root - 1 if sharp else root + 1
	return _written(root, LETTER_NOTES.find(posmod(natural, 12)), 1 if sharp else -1)


static func name_in_chord(note: int, chord: Dictionary, with_octave: bool = false) -> String:
	var s := spell_in_chord(note, chord)
	return String(s["name"]) + (str(s["octave"]) if with_octave else "")


## Roman numeral of a chord in a key: upper case for major, lower for minor.
## A chord that leads to another than home gets "V7/vi": the V7 of chord vi.
static func roman(chord: Dictionary, key: int, scale: String) -> String:
	if chord.is_empty() or String(chord.get("quality", "")) == "interval":
		return ""
	var cs := chord_scale(scale)
	var deg := scale_intervals(cs).find(posmod(int(chord["root"]) - key, 12))
	var q := String(chord["quality"])
	if (q == "" or q == "7" or q == "7b9") and deg != 4:
		# a major chord with a note from outside, a fifth above one of the family
		var outside := chord_shape(q).any(func(iv) -> bool: return not in_scale(int(chord["root"]) + int(iv), key, cs))
		var goal := scale_intervals(cs).find(posmod(int(chord["root"]) + 5 - key, 12))
		if outside and goal > 0 and scale_intervals(cs).size() == 7:
			var there := detect_chord(Array(diatonic_chord(60 + posmod(int(chord["root"]) + 5, 12), key, cs)))
			if String(there.get("quality", "dim")) != "dim":
				return ("V7/" if q != "" else "V/") + roman(there, key, cs)
	if deg < 0 or deg >= ROMAN.size():
		return ""
	var r := ROMAN[deg]
	if q.begins_with("m") and not q.begins_with("maj"):
		r = r.to_lower()
		if q == "m7b5":
			r += "ø"
	elif q.begins_with("dim"):
		r = r.to_lower() + "°"
	elif q == "aug":
		r += "+"
	if q in ["7", "m7", "maj7", "7b9", "7sus4", "dim7", "m7b5"]:
		r += "7"
	return r


static func interval_name(half_steps: int) -> String:
	var a := absi(half_steps)
	if a <= 12:
		return INTERVAL_NAMES[a]
	return INTERVAL_NAMES[a % 12] + " + octave"


static func scale_note_names(key: int, scale: String) -> String:
	var parts: PackedStringArray = []
	for iv in scale_intervals(scale):
		parts.append(String(spell(60 + key + int(iv), key, scale)["name"]))
	return " ".join(parts)


## The home note of a key, as it is written: Bb major, not A# major.
static func key_name(key: int, scale: String) -> String:
	return String(spell(60 + key, key, scale)["name"])


## What a chord does in a key: 0 rests at home, 1 is on the way, 2 pulls back home.
## -1 for a chord from outside.
static func pull(root: int, key: int, scale: String) -> int:
	var deg := scale_intervals(chord_scale(scale)).find(posmod(root - key, 12))
	return [0, 1, 0, 1, 2, 0, 2][deg] if deg >= 0 and deg < 7 else -1
