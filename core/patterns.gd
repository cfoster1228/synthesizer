extends RefCounted
## Patterns: what they contain, how they are changed as a whole, and how they
## are handed to the sound engine.
##
## A pattern in a project is a dictionary of plain numbers and lists, so it can
## be read and edited as text:
##   bars    1, 2 or 4
##   drums   8 rows with one number per step: 0 nothing, 1 a hit, 2 an accent
##   dx      extras of single hits, "drum,step": [repeats 0-3, chance 0-10, loudness 0-1 or 0 for the usual]
##   notes   the steps of note track A: null, or {"n": [midi notes], "len": steps, "vel": 0..1}
##           and if wanted: "slide": 1 runs into the next note, "accent": 1 hits harder,
##           "rat": repeats 0-3, "cond": chance 0-10, "locks": {"knob": value} knobs of its own
##   more    the same for tracks B, C and D ([] while a track is empty)
##   lens    how many steps each track goes round (0: as long as the pattern)
##   fam     FAM's voice and kick, see core/fam.gd (always one bar)
##   makers  for each drum, the rhythm maker used last and its three knobs
##   moves   for each note track, knobs that move by themselves, see core/moves.gd

const Cfg = preload("res://core/config.gd")
const Fam = preload("res://core/fam.gd")
const Moves = preload("res://core/moves.gd")

const LANES := 4
const TRACK_NAMES: PackedStringArray = ["A", "B", "C", "D"]
const MAX_BARS := 4
## The numbers of a chance: always, or "this time out of so many".
const CHANCES := Fam.CHANCES


static func _row(steps: int, fill) -> Array:
	var r: Array = []
	r.resize(steps)
	r.fill(fill)
	return r


static func empty(bars: int = 1) -> Dictionary:
	var rows: Array = []
	var makers: Array = []
	for d in Cfg.DRUMS:
		rows.append(_row(bars * Cfg.STEPS, 0))
		makers.append([0, 0, 0, 0])
	return {
		"bars": bars, "drums": rows, "dx": {}, "notes": _row(bars * Cfg.STEPS, null), "more": [[], [], []],
		"lens": [0, 0, 0, 0], "fam": Fam.fresh(), "makers": makers, "moves": Moves.empty(),
	}


static func bars(pat: Dictionary) -> int:
	return int(pat.get("bars", 1))


static func steps(pat: Dictionary) -> int:
	return bars(pat) * Cfg.STEPS


## The steps of note track 0-3. `make` gives an empty track its steps.
static func notes(pat: Dictionary, lane: int, make: bool = false) -> Array:
	if lane <= 0:
		return pat["notes"]
	var more: Array = pat["more"]
	if make and (more[lane - 1] as Array).is_empty():
		more[lane - 1] = _row(steps(pat), null)
	return more[lane - 1]


static func note_at(pat: Dictionary, lane: int, step: int):
	var list := notes(pat, lane)
	return list[step] if step >= 0 and step < list.size() else null


static func lane_empty(pat: Dictionary, lane: int) -> bool:
	for st in notes(pat, lane):
		if st != null:
			return false
	return true


static func drums_empty(pat: Dictionary) -> bool:
	for row: Array in pat["drums"]:
		for x in row:
			if int(x) != 0:
				return false
	return true


static func fam_empty(pat: Dictionary) -> bool:
	for which in ["v", "k"]:
		for x in pat["fam"][which]["on"]:
			if int(x) != 0:
				return false
	return true


static func is_empty(pat: Dictionary) -> bool:
	for lane in LANES:
		if not lane_empty(pat, lane):
			return false
	return drums_empty(pat) and fam_empty(pat) and not Moves.any(pat)


## Make a pattern longer or shorter. New bars repeat what was there.
static func set_bars(pat: Dictionary, n: int, repeat: bool = true) -> void:
	var before := steps(pat)
	n = 1 if n <= 1 else (2 if n <= 2 else 4)
	var want := n * Cfg.STEPS
	for row: Array in pat["drums"]:
		var old := row.size()
		row.resize(want)
		for i in range(old, want):
			row[i] = row[i % before] if repeat else 0
	var dx: Dictionary = pat["dx"]
	for key: String in dx.keys():
		var at := key.split(",")
		var s := int(at[1])
		if s >= want:
			dx.erase(key)
		elif repeat:
			for q in range(s + before, want, before):
				dx["%s,%d" % [at[0], q]] = (dx[key] as Array).duplicate()
	for lane in LANES:
		var list := notes(pat, lane)
		if list.is_empty():
			continue
		var old := list.size()
		list.resize(want)
		for i in range(old, want):
			var st = list[i % before] if repeat else null
			list[i] = (st as Dictionary).duplicate(true) if st != null else null
	for lane in LANES:
		if int(pat["lens"][lane]) >= want:
			pat["lens"][lane] = 0
	Moves.set_steps(pat, before, want, repeat)
	pat["bars"] = n


static func _whole(row: Array, want: int, fill) -> void:
	var old := row.size()
	row.resize(want)
	for i in range(old, want):
		row[i] = fill


## Whatever is missing or odd in a loaded pattern gets a sensible value.
static func repair(pat: Dictionary) -> void:
	var b := int(pat.get("bars", 1)) if pat.get("bars", 1) is float or pat.get("bars", 1) is int else 1
	b = 1 if b <= 1 else (2 if b == 2 else 4)
	pat["bars"] = b
	var want := b * Cfg.STEPS
	var fresh := empty(b)
	if not (pat.get("drums") is Array) or not (pat.get("notes") is Array):
		pat["drums"] = fresh["drums"]
		pat["notes"] = fresh["notes"]
	var rows: Array = pat["drums"]
	while rows.size() < Cfg.DRUMS:
		rows.append(_row(want, 0))
	for r: Array in rows:
		_whole(r, want, 0)
		for i in r.size():
			r[i] = clampi(int(r[i]), 0, 2) if r[i] != null else 0
	if not (pat.get("dx") is Dictionary):
		pat["dx"] = {}
	for key: String in pat["dx"].keys():
		var v = pat["dx"][key]
		var at := key.split(",")
		if not (v is Array) or (v as Array).size() != 3 or at.size() != 2 or int(at[1]) >= want:
			pat["dx"].erase(key)
	if not (pat.get("more") is Array) or (pat["more"] as Array).size() != LANES - 1:
		pat["more"] = fresh["more"]
	for lane in LANES:
		var list: Array = notes(pat, lane) if notes(pat, lane) is Array else []
		if lane > 0 and list.is_empty():
			continue
		_whole(list, want, null)
		for i in list.size():
			var st = list[i]
			if st == null:
				continue
			if not (st is Dictionary) or not (st.get("n") is Array) or (st["n"] as Array).is_empty():
				list[i] = null
				continue
			st["len"] = clampf(float(st.get("len", 1)), 0.25, float(MAX_BARS * Cfg.STEPS))
			st["vel"] = clampf(float(st.get("vel", 0.8)), 0.05, 1.0)
	if not (pat.get("lens") is Array) or (pat["lens"] as Array).size() != LANES:
		pat["lens"] = fresh["lens"]
	for lane in LANES:
		pat["lens"][lane] = clampi(int(pat["lens"][lane]), 0, want)
	Moves.repair(pat, want)
	pat["fam"] = Fam.repair(pat.get("fam"))
	if not (pat.get("makers") is Array) or (pat["makers"] as Array).size() != Cfg.DRUMS:
		pat["makers"] = fresh["makers"]


# --------------------------------------------------------- for the engine

static func pack_shape(pat: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array([bars(pat)])
	for lane in LANES:
		out.append(float(pat["lens"][lane]))
	return out


static func pack_drums(pat: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var dx: Dictionary = pat["dx"]
	for d in Cfg.DRUMS:
		var row: Array = pat["drums"][d]
		for s in row.size():
			var hit := int(row[s])
			if hit == 0:
				continue
			var x: Array = dx.get("%d,%d" % [d, s], [0, 0, 0.0]) if not dx.is_empty() else [0, 0, 0.0]
			out.append_array(PackedFloat32Array([d, s, hit, float(x[0]), float(x[1]), float(x[2])]))
	return out


static func pack_lane(pat: Dictionary, lane: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var list := notes(pat, lane)
	for s in list.size():
		var st = list[s]
		if st == null:
			continue
		var ns: Array = st["n"]
		var locks: Dictionary = st.get("locks", {})
		out.append_array(PackedFloat32Array([
			s, ns.size(), float(st["vel"]), float(st["len"]), float(int(st.get("slide", 0)) + 2 * int(st.get("accent", 0))),
			float(st.get("rat", 0)), float(st.get("cond", 0)), locks.size()]))
		for n in ns:
			out.append(float(n))
		for id in locks:
			out.append(float(id))
			out.append(float(locks[id]))
	return out


# ----------------------------------------------- changing a whole pattern

## Move all notes of a track up or down.
static func shift(pat: Dictionary, lane: int, semitones: int) -> void:
	for st in notes(pat, lane):
		if st == null:
			continue
		var ns: Array = st["n"]
		for i in ns.size():
			ns[i] = clampi(int(ns[i]) + semitones, 0, 127)


## Move everything on a track (or one drum) by some steps, round and round.
static func rotate_lane(pat: Dictionary, lane: int, by: int) -> void:
	var list := notes(pat, lane)
	if list.is_empty():
		return
	var old := list.duplicate()
	for i in list.size():
		list[posmod(i + by, list.size())] = old[i]


static func rotate_drum(pat: Dictionary, d: int, by: int) -> void:
	var row: Array = pat["drums"][d]
	var old := row.duplicate()
	for i in row.size():
		row[posmod(i + by, row.size())] = old[i]
	var dx: Dictionary = pat["dx"]
	var moved := {}
	for key: String in dx.keys():
		var at := key.split(",")
		if int(at[0]) == d:
			moved["%d,%d" % [d, posmod(int(at[1]) + by, row.size())]] = dx[key]
			dx.erase(key)
	dx.merge(moved, true)


## The extras of one drum hit: [repeats, chance, loudness].
static func extras(pat: Dictionary, d: int, step: int) -> Array:
	return pat["dx"].get("%d,%d" % [d, step], [0, 0, 0.0])


static func set_extra(pat: Dictionary, d: int, step: int, which: int, value: float) -> void:
	var x := extras(pat, d, step).duplicate()
	x[which] = int(value) if which < 2 else value
	var key := "%d,%d" % [d, step]
	if int(x[0]) == 0 and int(x[1]) == 0 and float(x[2]) <= 0.0:
		pat["dx"].erase(key)
	else:
		pat["dx"][key] = x
