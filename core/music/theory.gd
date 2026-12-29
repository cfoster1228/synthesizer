extends RefCounted
## Music theory helpers: note names, scales, chords.
##
## Notes are MIDI numbers: 60 is middle C, each +1 is one half step (one key
## to the right on a piano, black keys included). 12 half steps make an octave.

const NOTE_NAMES: PackedStringArray = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
const NOTE_NAMES_FLAT: PackedStringArray = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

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
}
const SCALE_ORDER: PackedStringArray = [
	"major", "minor", "major pentatonic", "minor pentatonic", "blues",
	"dorian", "mixolydian", "harmonic minor", "chromatic", "phrygian",
]
## Five- and six-note scales borrow chords from a seven-note parent.
const CHORD_PARENT := {
	"major pentatonic": "major", "minor pentatonic": "minor", "blues": "minor",
	"chromatic": "major",
}

## Chord recipes, most specific first so detection prefers the fuller name.
const CHORDS := [
	["maj7", [0, 4, 7, 11]], ["7", [0, 4, 7, 10]], ["m7", [0, 3, 7, 10]],
	["m7b5", [0, 3, 6, 10]], ["dim7", [0, 3, 6, 9]], ["6", [0, 4, 7, 9]], ["m6", [0, 3, 7, 9]],
	["", [0, 4, 7]], ["m", [0, 3, 7]], ["dim", [0, 3, 6]], ["aug", [0, 4, 8]],
	["sus4", [0, 5, 7]], ["sus2", [0, 2, 7]], ["5", [0, 7]],
]
const CHORD_WORDS := {
	"": "major", "m": "minor", "dim": "diminished", "aug": "augmented",
	"sus4": "suspended 4th", "sus2": "suspended 2nd", "5": "power chord",
	"maj7": "major 7th", "7": "dominant 7th", "m7": "minor 7th",
	"m7b5": "half-diminished", "dim7": "diminished 7th", "6": "major 6th", "m6": "minor 6th",
}
const INTERVAL_NAMES: PackedStringArray = [
	"unison", "minor 2nd", "major 2nd", "minor 3rd", "major 3rd", "perfect 4th",
	"tritone", "perfect 5th", "minor 6th", "major 6th", "minor 7th", "major 7th", "octave",
]
const ROMAN: PackedStringArray = ["I", "II", "III", "IV", "V", "VI", "VII"]


static func note_name(note: int, with_octave: bool = true) -> String:
	var n := NOTE_NAMES[posmod(note, 12)]
	if with_octave:
		@warning_ignore("integer_division")
		n += str(note / 12 - 1)
	return n


static func pitch_class_name(pc: int) -> String:
	return NOTE_NAMES[posmod(pc, 12)]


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
## {name: "Am", root: 9, quality: "m", words: "A minor"} or {} if unknown.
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
	for entry in CHORDS:
		var shape: Array = entry[1]
		if shape.size() != pcs.size():
			continue
		for root in order:
			var ok := true
			for iv in shape:
				if not pcs.has(posmod(root + int(iv), 12)):
					ok = false
					break
			if ok:
				var q: String = entry[0]
				var nm := NOTE_NAMES[root] + q
				var bass := posmod(lowest, 12)
				if bass != root:
					nm += "/" + NOTE_NAMES[bass]
				return {
					"name": nm, "root": root, "quality": q,
					"words": NOTE_NAMES[root] + " " + String(CHORD_WORDS.get(q, q)),
				}
	if pcs.size() == 2:
		var d := posmod(int(pcs[1]) - int(pcs[0]), 12)
		return {"name": INTERVAL_NAMES[d], "root": pcs[0], "quality": "interval", "words": INTERVAL_NAMES[d]}
	return {}


## Roman numeral of a chord in a key: upper case for major, lower for minor.
static func roman(chord: Dictionary, key: int, scale: String) -> String:
	if chord.is_empty() or String(chord.get("quality", "")) == "interval":
		return ""
	var cs := chord_scale(scale)
	var deg := scale_intervals(cs).find(posmod(int(chord["root"]) - key, 12))
	if deg < 0 or deg >= ROMAN.size():
		return ""
	var r := ROMAN[deg]
	var q := String(chord["quality"])
	if q.begins_with("m") and not q.begins_with("maj"):
		r = r.to_lower()
		if q == "m7b5":
			r += "ø"
	elif q.begins_with("dim"):
		r = r.to_lower() + "°"
	elif q == "aug":
		r += "+"
	if q == "7" or q == "m7" or q == "maj7":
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
		parts.append(NOTE_NAMES[posmod(key + int(iv), 12)])
	return " ".join(parts)
