extends SceneTree
## Checks what the instrument knows about music: names of notes, scales and
## chords, sheet music, the rhythm judge, the tune coach and the questions of
## the practice rounds.
##   godot --headless --path . --script res://tests/theory_test.gd
## Prints one line for everything that is wrong, and "THEORY OK" at the end.

const Theory = preload("res://core/music/theory.gd")
const Notation = preload("res://core/music/notation.gd")
const Melody = preload("res://core/music/melody.gd")
const Judge = preload("res://core/music/judge.gd")
const Practice = preload("res://core/music/practice.gd")
const Patterns = preload("res://core/patterns.gd")
const Styles = preload("res://core/styles.gd")

var wrong := 0
var tried := 0


func same(what: String, got, want) -> void:
	tried += 1
	if str(got) != str(want):
		wrong += 1
		print("WRONG  %s: %s instead of %s" % [what, got, want])


func _initialize() -> void:
	await process_frame
	_signs()
	_names()
	_chords()
	_paper()
	_rhythm()
	_tunes()
	_questions()
	print("%d things checked" % tried)
	print("THEORY OK" if wrong == 0 else "THEORY WRONG (%d)" % wrong)
	quit(0 if wrong == 0 else 1)


## The font of the signs has to reach the phone as it is. Files with these
## endings are converted by Godot on the way, and the original stays behind.
func _signs() -> void:
	var file: String = load("res://ui/score.gd").SIGNS_FILE
	var font := FontFile.new()
	font.data = FileAccess.get_file_as_bytes(file)
	same("the signs are there", font.has_char(0xE050) and font.has_char(0xE0A4), true)
	same("their file is left alone on the way to the phone", file.get_extension() in ["font", "fnt", "ttf", "ttc", "otf", "otc", "woff", "woff2", "pfb", "pfm"], false)
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	same("and every app takes it along", presets.count("*." + file.get_extension() + ","), presets.count("include_filter="))


func _names() -> void:
	# every letter once, in every key that is printed with up to six signs
	for scale: String in ["major", "minor", "dorian", "phrygian", "lydian", "mixolydian", "locrian"]:
		for key in 12:
			var letters := {}
			for iv in Theory.scale_intervals(scale):
				letters[Theory.spell(60 + key + int(iv), key, scale)["letter"]] = true
			same("letters of %s %s" % [Theory.key_name(key, scale), scale], letters.size(), 7)
			var sig := Theory.signature(key, scale)
			same("signs in front of %d %s" % [key, scale], absi(sig) <= 6, true)
	for it in [[0, "major", 0], [7, "major", 1], [2, "major", 2], [5, "major", -1], [3, "major", -3], [9, "minor", 0], [4, "minor", 1], [0, "minor", -3], [2, "dorian", 0], [5, "lydian", 0]]:
		same("signature of %d %s" % [it[0], it[1]], Theory.signature(it[0], it[1]), it[2])
	for it in [[66, 7, "major", "F#"], [70, 5, "major", "Bb"], [68, 9, "minor", "G#"], [61, 8, "major", "Db"], [61, 2, "major", "C#"], [63, 0, "major", "Eb"], [71, 6, "major", "B"]]:
		same("name of %d in %d %s" % [it[0], it[1], it[2]], Theory.spell(it[0], it[1], it[2])["name"], it[3])
	same("the octave of a B# is the one of its letter", Theory.spell(60, 1, "major")["octave"] in [3, 4], true)


func _chords() -> void:
	Theory.use_key(0, "major")
	for root in 12:
		for entry: Array in Theory.CHORDS:
			var notes: Array = (entry[1] as Array).map(func(iv) -> int: return 48 + root + int(iv))
			var c := Theory.detect_chord(notes)
			same("root of %s on %d" % [entry[0], root], c.get("root", -1), root)
	for it in [[[60, 64, 67], "C"], [[64, 67, 72], "C/E"], [[67, 72, 76], "C/G"], [[62, 65, 69, 72], "Dm7"], [[55, 59, 62, 65], "G7"], [[60, 65, 67], "Csus4"], [[60, 64, 67, 69], "C6"],
			[[57, 60, 64, 67], "Am7"], [[43, 60, 64, 69], "Am7/G"], [[64, 68, 71, 74], "E7"], [[65, 68, 72], "Fm"], [[59, 62, 65], "Bdim"], [[60, 64, 67, 71, 74], "Cmaj9"]]:
		same("the chord %s" % [it[0]], Theory.detect_chord(it[0]).get("name", "?"), it[1])
	for it in [[[60, 64, 67], "I"], [[62, 65, 69], "ii"], [[67, 71, 74], "V"], [[69, 72, 76], "vi"]]:
		same("the number of %s" % [it[0]], Theory.roman(Theory.detect_chord(it[0]), 0, "major"), it[1])
	same("home doesn't pull", Theory.pull(0, 0, "major"), 0)
	same("IV is on the way", Theory.pull(5, 0, "major"), 1)
	same("V pulls back", Theory.pull(7, 0, "major"), 2)


func _paper() -> void:
	var errors: PackedStringArray = []
	var ev := Notation.read("C4:q E4:e. G4:s r:q C4+E4:h~ | C4+E4:q F#4:et x x", errors)
	same("nothing to complain about", errors.size(), 0)
	same("ticks of a line", Notation.length(ev), 12 + 9 + 3 + 12 + 24 + 12 + 12)
	same("a tie is played once", Notation.played(ev).size(), 7)
	Notation.read("H4:q Q:z", errors)
	same("nonsense is noticed", errors.size() > 0, true)
	same("the last of a beat", Notation.count_word(9), "a")
	# a pattern comes out of the printer with its notes where they were
	for line in ["C4 . E4 . G4:3 . C5:4 . . D4:2", "C4:16", ".:3 A3:5 .:8", "C4+E4:6~ G4:2 C4:8"]:
		var pat := Patterns.empty(1)
		Styles.read_notes(pat, 1, line)
		var printed := Notation.from_pattern(pat, 1)
		same("a full bar of \"%s\"" % line, Notation.length(printed), 48)
		var starts: Array = Notation.played(printed).map(func(q: Dictionary) -> int: return int(q["at"]) / 3)
		var notes: Array = []
		for i in 16:
			if Patterns.note_at(pat, 1, i) != null:
				notes.append(i)
		same("the places in \"%s\"" % line, starts, notes)


## Somebody taps, a little off, or leaves one out.
func _tap(text: String, off: float, leave: int = -1) -> Dictionary:
	var events := Notation.read(text)
	var j = Judge.new(events, 48.0, 1.7, false)
	var out := {}
	var hits: Array = Notation.played(events).map(func(q: Dictionary) -> float: return float(q["at"]) + off)
	if leave >= 0:
		hits.remove_at(leave)
	var tick := 0.0
	for turn in 2:
		var todo := hits.duplicate()
		while tick < 48.0:
			var got: Dictionary = j.follow(tick)
			if not got.is_empty():
				out = got
			while not todo.is_empty() and float(todo[0]) <= tick:
				j.hit(maxf(float(todo.pop_front()), 0.0), [])
			tick += 0.5
		tick -= 48.0
	var last: Dictionary = j.follow(0.0)
	return last if not last.is_empty() else out


func _rhythm() -> void:
	for text in ["x:q x x x", "x:e x x:q r:e x x:q", "x:et x x x:q x:et x x x:q", "x:s x x x x:q x:e. x:s x:q"]:
		same("on the spot: %s" % text, _tap(text, 0.0).get("ok", false), true)
		same("a little late: %s" % text, _tap(text, 0.9).get("ok", false), true)
		same("one missing: %s" % text, _tap(text, 0.0, 1).get("ok", true), false)


func _tunes() -> void:
	Theory.use_key(0, "major")
	var pat := Patterns.empty(4)
	Styles.read_notes(pat, 2, "G3+C4+E4:16 A3+C4+E4:16 A3+C4+F4:16 G3+B3+D4:16")
	same("four chords", Melody.harmony(pat, 1).map(func(c: Dictionary) -> String: return c["name"]), ["C", "C", "Am", "Am", "F", "F", "G", "G"])
	Styles.read_notes(pat, 1, "E4:4 F4:2 G4:2 E4:6 .:2 E4:4 F4:2 G4:2 A4:6 .:2 A4:4 B4:2 C5:2 A4:6 .:2 G4:4 F4:2 D4:2 D4:2 C4:6")
	var said := Melody.review(pat, 1)
	for rule in ["lands", "steps", "peak", "returns", "home", "asks", "range"]:
		same("a good tune: %s" % rule, said[rule][0], true)
	pat = Patterns.empty(4)
	Styles.read_notes(pat, 2, "G3+C4+E4:16 A3+C4+E4:16 A3+C4+F4:16 G3+B3+D4:16")
	Styles.read_notes(pat, 1, "F4:8 B4:8 D4:8 G#4:8 E5:8 B4:8 C5:8 F4:8")
	said = Melody.review(pat, 1)
	same("a stubborn one misses the chords", said["lands"][0], false)
	same("and leaps about", said["steps"][0], false)
	same("and never comes home", said["home"][0], false)
	# only a bass: the key decides
	var low := Patterns.empty(1)
	Styles.read_notes(low, 0, "E1 E1 E1 E1 E1 E1 E1 E1 A1 A1 A1 A1 A1 A1 A1 A1")
	Theory.use_key(4, "minor")
	same("a bass alone in E minor", Melody.harmony(low, 1).map(func(c: Dictionary) -> String: return c["name"]), ["Em", "Am"])
	Theory.use_key(9, "major")
	same("a bass alone in A major", Melody.harmony(low, 1).map(func(c: Dictionary) -> String: return c["name"]), ["E", "A"])
	Theory.use_key(0, "major")


func _questions() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for kind: Array in Practice.KINDS:
		for level in range(1, Practice.levels(kind[0]) + 1):
			for turn in 6:
				var round_ := Practice.make(kind[0], level, rng)
				for st: Dictionary in round_["steps"]:
					var w: Dictionary = st["wait"]
					if w.has("choose"):
						same("%s %d: there is an answer" % [kind[0], level], int(w["choose"]) >= 0 and int(w["choose"]) < (st["choices"] as Array).size(), true)
					if st.has("score"):
						var errors: PackedStringArray = []
						var ev := Notation.read(String(st["score"]["text"]), errors)
						same("%s %d: %s" % [kind[0], level, st["score"]["text"]], errors.size(), 0)
						if kind[0] == "rhythm":
							same("%s %d: whole bars" % [kind[0], level], Notation.length(ev) % 48, 0)
