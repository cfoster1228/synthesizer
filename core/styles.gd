extends RefCounted
## A style is a small piece of music written down as text: tempo, kit, sounds,
## patterns and the order they come in. The files are in styles/; your own go
## into mods/styles/. MODDING.md explains every line.
##
## Drums, one sign for each step (spaces and | are only for the eye):
##   .  nothing     x  a hit     X  an accent     o  a quiet hit
##   2 3 4  that many hits in one step     ?  a hit half of the time
## Notes, one word for each step:
##   .  nothing     -  the note before goes on
##   E2   a note    E2+G2+B2  a chord    F#3 Bb1  black keys
##   and behind it: !  accent    ~  slides into the next    o  quiet
##                  x2 x3 x4  repeats    ?  half of the time
##   E2:8   the note for eight steps      .:8  nothing for eight steps
## A line shorter than its pattern repeats.

const Cfg = preload("res://core/config.gd")
const Song = preload("res://core/song.gd")
const Patterns = preload("res://core/patterns.gd")
const Chain = preload("res://core/chain.gd")
const Theory = preload("res://core/music/theory.gd")

const DRUM_ROWS := {"kick": 0, "snare": 1, "hat": 2, "open": 3, "clap": 4, "tom": 5, "extra": 6, "bell": 7}
const LETTERS := {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


## "E2" -> 40, "F#3" -> 54, "Bb1" -> 34; -1 if it is not a note.
static func note(word: String) -> int:
	if word.length() < 2 or not LETTERS.has(word[0]):
		return -1
	var n: int = LETTERS[word[0]]
	var rest := word.substr(1)
	if rest.begins_with("#"):
		n += 1
		rest = rest.substr(1)
	elif rest.begins_with("b"):
		n -= 1
		rest = rest.substr(1)
	if not rest.is_valid_int():
		return -1
	return clampi((rest.to_int() + 1) * 12 + n, 0, 127)


static func _text(v) -> String:
	return " ".join(PackedStringArray(v)) if v is Array else String(v)


## One line of drums into row `d` of a pattern.
static func read_drums(pat: Dictionary, d: int, text: String, errors: PackedStringArray = []) -> void:
	text = text.replace(" ", "").replace("|", "")
	if text == "":
		return
	var row: Array = pat["drums"][d]
	for s in row.size():
		var c := text[s % text.length()]
		match c:
			".":
				continue
			"x":
				row[s] = 1
			"X":
				row[s] = 2
			"o":
				row[s] = 1
				Patterns.set_extra(pat, d, s, 2, 0.35)
			"2", "3", "4":
				row[s] = 1
				Patterns.set_extra(pat, d, s, 0, c.to_int() - 1)
			"?":
				row[s] = 1
				Patterns.set_extra(pat, d, s, 1, 10)
			_:
				errors.append("a drum line cannot contain \"%s\"" % c)


## One line of notes into a track.
static func read_notes(pat: Dictionary, lane: int, text: String, errors: PackedStringArray = []) -> void:
	var words: PackedStringArray = []
	for w in text.replace("|", " ").split(" ", false):
		var at := w.find(":")
		if at < 0:
			words.append(w)
			continue
		words.append(w.left(at))
		for q in w.substr(at + 1).to_int() - 1:
			words.append("." if w[0] == "." else "-")
	if words.is_empty():
		return
	var list := Patterns.notes(pat, lane, true)
	var last = null
	for s in list.size():
		var w := words[s % words.size()]
		if w == ".":
			last = null
			continue
		if w == "-":
			if last != null:
				last["len"] = float(last["len"]) + 1.0
			continue
		var st := {"n": [], "len": 1.0, "vel": 0.8}
		var marks := true
		while marks:
			marks = false
			for m in [["!", "accent", 1], ["~", "slide", 1], ["?", "cond", 10], ["x2", "rat", 1], ["x3", "rat", 2], ["x4", "rat", 3]]:
				if w.ends_with(m[0]):
					st[m[1]] = m[2]
					w = w.trim_suffix(m[0])
					marks = true
			if w.ends_with("o"):
				st["vel"] = 0.45
				w = w.trim_suffix("o")
				marks = true
		for part in w.split("+"):
			var n := note(part)
			if n < 0:
				errors.append("\"%s\" is not a note" % words[s % words.size()])
			else:
				(st["n"] as Array).append(n)
		if (st["n"] as Array).is_empty():
			last = null
			continue
		list[s] = st
		last = st


static func read_pattern(p: Dictionary, errors: PackedStringArray = []) -> Dictionary:
	var pat := Patterns.empty(clampi(int(p.get("bars", 1)), 1, 4))
	var drums: Dictionary = p.get("drums", {})
	for name in drums:
		if DRUM_ROWS.has(name):
			read_drums(pat, DRUM_ROWS[name], _text(drums[name]), errors)
		else:
			errors.append("there is no drum called \"%s\"" % name)
	for lane in Patterns.LANES:
		var key := Patterns.TRACK_NAMES[lane]
		if p.has(key):
			read_notes(pat, lane, _text(p[key]), errors)
	if p.get("lens") is Array:
		pat["lens"] = p["lens"].duplicate()
	return pat


## Build a whole project. `library` finds the sounds by name.
static func to_song(style: Dictionary, library, errors: PackedStringArray = []) -> Dictionary:
	var song := Song.new_song()
	song["style"] = String(style.get("name", ""))
	song["bpm"] = clampf(float(style.get("bpm", 120)), 40.0, 240.0)
	song["swing"] = clampf(float(style.get("swing", 0.0)), 0.0, 0.66)
	var key := note(String(style.get("key", "C")) + "4")
	song["key"] = maxi(key, 0) % 12
	song["scale"] = String(style.get("scale", "minor"))
	if not Theory.SCALES.has(song["scale"]):
		errors.append("there is no scale called \"%s\"" % song["scale"])
		song["scale"] = "minor"
	song["metronome"] = false
	song["space"] = clampf(float(style.get("space", 0.3)), 0.0, 1.0)
	song["room"] = clampf(float(style.get("room", 0.6)), 0.0, 1.0)
	for k in library.kits:
		if k["name"] == style.get("kit", "Sprocket"):
			song["kit"] = (k["kit"] as Array).duplicate(true)
			song["kit_name"] = k["name"]
	if song["kit_name"] != style.get("kit", "Sprocket"):
		errors.append("there is no kit called \"%s\"" % style.get("kit", ""))
	# {"kick": {"kind": "Hard Kick", "level": 0.9}} changes single drums of the kit
	for name in style.get("drums", {}):
		var change: Dictionary = style["drums"][name]
		var drum: Array = song["kit"][DRUM_ROWS[name]]
		for q in ["kind", "tune", "decay", "tone", "level"]:
			if change.has(q):
				var i: int = ["kind", "tune", "decay", "tone", "level"].find(q)
				drum[i] = library.Sounds.KINDS.find(String(change[q])) if i == 0 else float(change[q])
				if i == 0 and drum[0] < 0:
					errors.append("there is no drum kind called \"%s\"" % change[q])
					drum[0] = 0
	var tracks: Dictionary = style.get("tracks", {})
	for lane in Patterns.LANES:
		var t: Dictionary = tracks.get(Patterns.TRACK_NAMES[lane], {})
		song["tracks"][lane] = lane
		if t.is_empty():
			continue
		var entry: Dictionary = library.find_sound(String(t.get("sound", "")))
		if entry.is_empty():
			errors.append("there is no sound called \"%s\"" % t.get("sound", ""))
			continue
		var sound: Dictionary = library.as_sound(entry)
		# single knobs of the sound can be different here: {"k": {"2": 0.5}, "env": {...}, "arp": [1, 3, 2, 0.5]}
		for part in ["k", "env", "mot", "fxp", "fxp2"]:
			for i in t.get(part, {}):
				sound[part][int(i)] = float(t[part][i])
		for part in ["fx", "fx2", "arp", "wave"]:
			if t.has(part):
				sound[part] = t[part].duplicate() if t[part] is Array else t[part]
		song["slots"][lane] = Song.repair_sound(sound)
		var p: Dictionary = song["parts"][Chain.PARTS[1 + lane]]
		for q in ["level", "pan", "width", "send", "mute", "pump"]:
			if t.has(q):
				p[q] = t[q]
		if lane == 0:
			song["octave"] = int(entry["octave"])
	# the kick is the loudest thing in this music, but the rest wants to be heard
	song["parts"]["drums"]["level"] = 0.66
	song["master"] = 0.9
	for name in ["drums", "keys"]:
		for q in style.get(name + "_part", {}):
			song["parts"][name][q] = style[name + "_part"][q]
	if style.get("pump") is Array:
		song["pump"] = {"amount": float(style["pump"][0]), "time": float(style["pump"][1]), "source": int(style["pump"][2] == "beat")}
	song["patterns"][0] = Patterns.empty()
	var list: Array = style.get("patterns", [])
	for i in mini(list.size(), Cfg.PATTERNS):
		song["patterns"][i] = read_pattern(list[i], errors)
	song["chain"] = []
	for c in style.get("chain", []):
		var more: Dictionary = c[3] if (c as Array).size() > 3 else {}
		var off: Array = []
		for name in String(more.get("off", "")).split(" ", false):
			if Chain.PARTS.has(name.to_lower()):
				off.append(name.to_lower())
			else:
				errors.append("there is no part called \"%s\"" % name)
		var end := 0
		for i in Chain.ENDINGS.size():
			if Chain.ENDINGS[i][0] == more.get("end", "Nothing"):
				end = i
		if end == 0 and more.has("end"):
			errors.append("there is no ending called \"%s\"" % more["end"])
		song["chain"].append(Chain.section(int(c[1]) - 1, int(c[2]), String(c[0]), off, {"opens": 1, "closes": 2}.get(more.get("filter", ""), 0), end))
	song["pattern"] = clampi(int(style.get("start", 1)) - 1, 0, Cfg.PATTERNS - 1)
	song["loop_bars"] = maxi(4, Patterns.bars(song["patterns"][song["pattern"]]))
	song["lane"] = 0
	song["slot"] = 0
	return Song.repair(song)
