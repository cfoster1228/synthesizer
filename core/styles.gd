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
## Knobs that move by themselves, see core/moves.gd:
##   "moves": {"A": {"k2": "0:20 48:90 64:20"}}   20 percent, in a line to 90 at step 48, and back

const Cfg = preload("res://core/config.gd")
const Song = preload("res://core/song.gd")
const Patterns = preload("res://core/patterns.gd")
const Moves = preload("res://core/moves.gd")
const Plugs = preload("res://core/patch_cables.gd")
const Chain = preload("res://core/chain.gd")
const Wall = preload("res://core/wall.gd")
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
	# the fine print: {"kick": {"5": [1, 0, 0.6]}} repeats, chance and loudness of a hit,
	# {"A": {"3": {"cond": 2, "locks": {"k0": 0.7}}}} anything else about a note
	var fine: Dictionary = p.get("fine", {})
	for name: String in fine:
		for key: String in fine[name]:
			var step := key.to_int()
			var more = fine[name][key]
			if DRUM_ROWS.has(name) and more is Array and more.size() == 3:
				for which in 3:
					Patterns.set_extra(pat, DRUM_ROWS[name], step, which, float(more[which]))
			elif Patterns.TRACK_NAMES.has(name) and more is Dictionary:
				var st = Patterns.note_at(pat, Patterns.TRACK_NAMES.find(name), step)
				if st != null:
					(st as Dictionary).merge(more, true)
	for name: String in p.get("moves", {}):
		var lane := Patterns.TRACK_NAMES.find(name)
		for key: String in p["moves"][name]:
			var line := Moves.from_text(String(p["moves"][name][key]), Patterns.steps(pat))
			if lane < 0 or not Moves.KEYS.has(key):
				errors.append("no track %s with a knob called \"%s\" that could move" % [name, key])
			elif line.is_empty():
				errors.append("\"%s\" does not say how a knob moves" % p["moves"][name][key])
			elif Moves.lane(pat, lane).size() < Moves.MOST:
				Moves.lane(pat, lane)[key] = line
	if p.get("fam") is Dictionary:
		pat["fam"] = (p["fam"] as Dictionary).duplicate(true)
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
		var sound: Dictionary = {}
		var entry: Dictionary = {}
		if t.get("own") is Dictionary:           # the whole sound is written down here
			sound = Song.repair_sound((t["own"] as Dictionary).duplicate(true))
			sound["name"] = String(t.get("sound", "Mine"))
		else:
			entry = library.find_sound(String(t.get("sound", "")))
			if entry.is_empty():
				errors.append("there is no sound called \"%s\"" % t.get("sound", ""))
				continue
			sound = library.as_sound(entry)
		# single knobs of the sound can be different here: {"k": {"2": 0.5}, "env": {...}, "arp": [1, 3, 2, 0.5]}
		for part in ["k", "env", "mot", "fxp", "fxp2"]:
			for i in t.get(part, {}):
				sound[part][int(i)] = float(t[part][i])
		for part in ["fx", "fx2", "arp", "wave", "mono"]:
			if t.has(part):
				sound[part] = t[part].duplicate() if t[part] is Array else t[part]
		if t.get("cables") is Dictionary:
			sound["cables"] = t["cables"].duplicate(true)
			if Plugs.repair(t["cables"]).size() != (t["cables"] as Dictionary).size():
				errors.append("track %s has a cable that leads nowhere" % Patterns.TRACK_NAMES[lane])
		song["slots"][lane] = Song.repair_sound(sound)
		var p: Dictionary = song["parts"][Chain.PARTS[1 + lane]]
		for q in ["level", "pan", "width", "send", "mute", "pump"]:
			if t.has(q):
				p[q] = t[q]
		if lane == 0 and entry.has("octave"):
			song["octave"] = int(entry["octave"])
	# the kick is the loudest thing in this music, but the rest wants to be heard
	song["parts"]["drums"]["level"] = 0.66
	song["master"] = 0.9
	for name in ["drums", "keys", "wall"]:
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
	if style.get("wall") is Dictionary:          # written as in walls/; it is on unless it says "on": false
		var wrong: Array = []
		song["wall"] = Wall.from_file(style["wall"], wrong)
		song["wall"]["on"] = bool(style["wall"].get("on", true))
		errors.append_array(PackedStringArray(wrong))
	song["pattern"] = clampi(int(style.get("start", 1)) - 1, 0, Cfg.PATTERNS - 1)
	song["loop_bars"] = maxi(4, Patterns.bars(song["patterns"][song["pattern"]]))
	song["lane"] = 0
	song["slot"] = 0
	return Song.repair(song)


# ------------------------------------------------------- the other way round

## Write a project down as a style. Recordings and the tape stay behind.
static func from_song(song: Dictionary, library, name: String) -> Dictionary:
	var out := {
		"name": name, "about": "My own.", "bpm": snappedf(float(song["bpm"]), 0.1),
		"key": Theory.note_name(int(song["key"]), false), "scale": String(song["scale"]),
		"swing": snappedf(float(song["swing"]), 0.001), "space": snappedf(float(song["space"]), 0.01), "room": snappedf(float(song["room"]), 0.01),
	}
	# the kit: by name if it is one from the list, and what is different about single drums
	var base: Array = []
	for k in library.kits:
		if k["name"] == String(song.get("kit_name", "")):
			base = k["kit"]
			out["kit"] = k["name"]
	if base.is_empty():
		base = library.kits[0]["kit"]
		out["kit"] = library.kits[0]["name"]
	var words := ["kind", "tune", "decay", "tone", "level"]
	for drum: String in DRUM_ROWS:
		var d: int = DRUM_ROWS[drum]
		var change := {}
		for q in words.size():
			var now := float(song["kit"][d][q])
			if absf(now - float(base[d][q])) > 0.002:
				change[words[q]] = String(library.Sounds.KINDS[int(now)]) if q == 0 else snappedf(now, 0.001)
		if not change.is_empty():
			if not out.has("drums"):
				out["drums"] = {}
			out["drums"][drum] = change
	# the sounds
	out["tracks"] = {}
	for lane in Patterns.LANES:
		var used := false
		for pat in song["patterns"]:
			used = used or not Patterns.lane_empty(pat, lane)
		if not used:
			continue
		var sound: Dictionary = song["slots"][int(song["tracks"][lane])]
		var t := {"sound": String(sound["name"])}
		var entry: Dictionary = library.find_sound(String(sound["name"]))
		if entry.is_empty() or not _same_sound(library.as_sound(entry), sound):
			var own := {}
			for key in sound:
				if key != "name":
					own[key] = _short(sound[key])
			t["own"] = own
		var p: Dictionary = song["parts"][Chain.PARTS[1 + lane]]
		for q in ["level", "pan", "width", "send", "mute", "pump"]:
			t[q] = _short(p[q])
		out["tracks"][Patterns.TRACK_NAMES[lane]] = t
	var walled: bool = bool(song["wall"]["on"]) or not Wall.same(song["wall"], Wall.starter())
	for part in ["drums", "keys", "wall"] if walled else ["drums", "keys"]:
		var p := {}
		for q in ["level", "pan", "width", "send", "mute", "pump"]:
			p[q] = _short(song["parts"][part][q])
		out[part + "_part"] = p
	out["pump"] = [_short(song["pump"]["amount"]), _short(song["pump"]["time"]), "beat" if int(song["pump"]["source"]) == 1 else "kick"]
	# the patterns, up to the last one with something in it
	var last := -1
	for i in (song["patterns"] as Array).size():
		if not Patterns.is_empty(song["patterns"][i]):
			last = i
	out["patterns"] = []
	for i in last + 1:
		out["patterns"].append(write_pattern(song["patterns"][i]))
	out["chain"] = []
	for s: Dictionary in song["chain"]:
		var row: Array = [String(s["name"]), int(s["pat"]) + 1, int(s["bars"])]
		var more := {}
		if not (s["off"] as Array).is_empty():
			more["off"] = " ".join(PackedStringArray(s["off"]))
		if int(s["sweep"]) > 0:
			more["filter"] = ["", "opens", "closes"][int(s["sweep"])]
		if int(s["end"]) > 0:
			more["end"] = Chain.ENDINGS[int(s["end"])][0]
		if not more.is_empty():
			row.append(more)
		out["chain"].append(row)
	if walled:
		out["wall"] = Wall.to_file(song["wall"])
		out["wall"].erase("about")
		out["wall"]["on"] = bool(song["wall"]["on"])
	return out


static func _short(v) -> Variant:
	if v is Array:
		return v.map(func(x): return _short(x))
	if v is float:
		return snappedf(v, 0.0001)
	return v


static func _same_sound(a: Dictionary, b: Dictionary) -> bool:
	var x := Song.repair_sound(a.duplicate(true))
	var y := Song.repair_sound(b.duplicate(true))
	for key in x:
		if key in ["name", "octave", "break"]:
			continue
		var p = x[key]
		var q = y.get(key)
		if key == "cables":
			if not Plugs.same(p, q):
				return false
			continue
		if p is Array:
			if not (q is Array) or p.size() != q.size():
				return false
			for i in p.size():
				if absf(float(p[i]) - float(q[i])) > 0.0002:
					return false
		elif str(p) != str(q) and not (p is float and absf(p - float(q)) < 0.0002) and not (p is int and int(q) == p):
			return false
	return int(a.get("break", 0)) == int(b.get("break", 0))


## One pattern as text, a line for each bar.
static func write_pattern(pat: Dictionary) -> Dictionary:
	var out := {"bars": Patterns.bars(pat)}
	var fine := {}
	var drums := {}
	for name: String in DRUM_ROWS:
		var d: int = DRUM_ROWS[name]
		var row: Array = pat["drums"][d]
		if not row.any(func(v) -> bool: return int(v) > 0):
			continue
		var text := ""
		for s in row.size():
			var x := Patterns.extras(pat, d, s)
			var plain := int(x[0]) == 0 and int(x[1]) == 0 and float(x[2]) <= 0.0
			var c := "."
			if int(row[s]) == 2:
				c = "X"
			elif int(row[s]) == 1:
				c = "x"
				if int(x[0]) == 0 and int(x[1]) == 0 and absf(float(x[2]) - 0.35) < 0.001:
					c = "o"
					plain = true
				elif int(x[0]) > 0 and int(x[1]) == 0 and float(x[2]) <= 0.0:
					c = str(int(x[0]) + 1)
					plain = true
				elif int(x[0]) == 0 and int(x[1]) == 10 and float(x[2]) <= 0.0:
					c = "?"
					plain = true
			if int(row[s]) > 0 and not plain:
				if not fine.has(name):
					fine[name] = {}
				fine[name][str(s)] = [int(x[0]), int(x[1]), _short(float(x[2]))]
			text += c
		drums[name] = _by_bar(text)
	if not drums.is_empty():
		out["drums"] = drums
	for lane in Patterns.LANES:
		if Patterns.lane_empty(pat, lane):
			continue
		var list: Array = Patterns.notes(pat, lane)
		var key := Patterns.TRACK_NAMES[lane]
		var words: PackedStringArray = []
		var until := 0.0
		for s in list.size():
			var st = list[s]
			if st == null:
				words.append("-" if s < until else ".")
				continue
			var names: PackedStringArray = []
			for n in st["n"]:
				names.append(Theory.note_name(int(n)))
			var word := "+".join(names)
			var more := {}
			var vel := float(st["vel"])
			if absf(vel - 0.45) < 0.001:
				word += "o"
			elif absf(vel - 0.8) > 0.001:
				more["vel"] = _short(vel)
			if int(st.get("rat", 0)) > 0:
				word += "x%d" % (int(st["rat"]) + 1)
			if int(st.get("cond", 0)) == 10:
				word += "?"
			elif int(st.get("cond", 0)) > 0:
				more["cond"] = int(st["cond"])
			if int(st.get("slide", 0)):
				word += "~"
			if int(st.get("accent", 0)):
				word += "!"
			if not (st.get("locks", {}) as Dictionary).is_empty():
				more["locks"] = st["locks"].duplicate()
			# how far it reaches, as long as that can be said with "-"
			until = s + float(st["len"])
			var free := list.size()
			for q in range(s + 1, list.size()):
				if list[q] != null:
					free = q
					break
			if until != floorf(until) or until > free:
				more["len"] = _short(float(st["len"]))
				until = 0.0
			if not more.is_empty():
				if not fine.has(key):
					fine[key] = {}
				fine[key][str(s)] = more
			words.append(word)
		var bars: Array = []
		for b in Patterns.bars(pat):
			bars.append(" ".join(words.slice(b * Cfg.STEPS, (b + 1) * Cfg.STEPS)))
		out[key] = bars
	if (pat["lens"] as Array).any(func(v) -> bool: return int(v) > 0):
		out["lens"] = (pat["lens"] as Array).map(func(v) -> int: return int(v))
	if not fine.is_empty():
		out["fine"] = fine
	var moves := {}
	for lane in Patterns.LANES:
		for key: String in Moves.lane(pat, lane):
			var line: Array = Moves.lane(pat, lane)[key]
			if not Moves.is_blank(line):
				if not moves.has(Patterns.TRACK_NAMES[lane]):
					moves[Patterns.TRACK_NAMES[lane]] = {}
				moves[Patterns.TRACK_NAMES[lane]][key] = Moves.to_text(line)
	if not moves.is_empty():
		out["moves"] = moves
	if not Patterns.fam_empty(pat):
		out["fam"] = pat["fam"].duplicate(true)
	return out


## A line for each bar, or just one when all bars are the same.
static func _by_bar(text: String) -> Variant:
	var bars: Array = []
	for i in range(0, text.length(), Cfg.STEPS):
		bars.append(text.substr(i, Cfg.STEPS))
	return bars[0] if bars.all(func(b: String) -> bool: return b == bars[0]) else bars


## JSON for people: what fits on a line stays on one.
static func text_of(v, indent: String = "", room: int = 110) -> String:
	var flat := JSON.stringify(v, "", false)
	if flat.length() + indent.length() <= room or not (v is Array or v is Dictionary):
		return flat.replace("\":", "\": ").replace(",\"", ", \"")
	var lines: PackedStringArray = []
	if v is Dictionary:
		for key in v:
			lines.append("%s  %s: %s" % [indent, JSON.stringify(str(key)), text_of(v[key], indent + "  ", room)])
		return "{\n%s\n%s}" % [",\n".join(lines), indent]
	for x in v:
		lines.append("%s  %s" % [indent, text_of(x, indent + "  ", room)])
	return "[\n%s\n%s]" % [",\n".join(lines), indent]
