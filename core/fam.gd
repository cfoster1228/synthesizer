extends RefCounted
## FAM inside a Sprocket song: what a pattern stores, what every knob is
## called, and how it all is handed to the sound engine.
##
## FAM has two parts. The VOICE is a two-oscillator synth that plays one note
## at a time; the KICK is a drum. Each has its own row of up to 16 steps, and
## both live in the song's patterns next to the drums and notes. The sound
## itself is David Amo's (native/amo), the sounds and dice are in core/amo.

const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Sounds = preload("res://core/amo/sounds.gd")

const PARTS: PackedStringArray = ["voice", "kick"]
## Kinds of kick. The last one is FAM's own drum, the others are FM-KICK's.
const KIND_FAM := 7
const KINDS: PackedStringArray = ["808", "909", "606", "Analog", "FM", "Shaper", "Thunder", "FAM drum"]

## Knob pages of the voice: [page, [[knob number, name], ...]].
const VOICE_PAGES := [
	["OSC A", [[0, "Pitch"], [1, "Wave"], [2, "Level"], [3, "Sweep"]]],
	["OSC B", [[4, "Pitch"], [5, "Wave"], [6, "Level"], [7, "Sweep"]]],
	["BLEND", [[8, "FM"], [9, "Sync"], [10, "Noise"], [11, "Sweep time"]]],
	["FILTER", [[12, "Cutoff"], [13, "Reso"], [14, "Type"], [15, "Snap"]]],
	["SHAPE", [[17, "Attack"], [18, "Decay"], [16, "Snap time"], [19, "Level"]]],
	["DIRT", [[20, "Drive"], [21, "Accent"], [22, "Glide"], [23, "Tune"]]],
]
## Knob pages of FM-KICK's kicks. The four on TONE mean something else for
## every kind (KIND_KNOBS).
const KICK_PAGES := [
	["KICK", [[0, "Kind"], [1, "Tune"], [2, "Decay"], [3, "Level"]]],
	["TONE", [[4, ""], [5, ""], [6, ""], [7, ""]]],
	["BEND", [[8, "Bend"], [9, "Time"], [10, "Curve"], [11, "Tail"]]],
	["CLICK", [[20, "Click"], [21, "Level"], [22, "Tone"], [23, "Length"]]],
	["PUNCH", [[19, "Punch"], [16, "Attack"], [17, "Hold"], [18, "Drop"]]],
	["DIRT", [[32, "Type"], [33, "Drive"], [34, "Shape"], [35, "Mix"]]],
	["FILTER", [[36, "Type"], [37, "Cutoff"], [38, "Reso"], [39, "Sweep"]]],
	["SUB", [[24, "Level"], [25, "Note"], [26, "Decay"], [27, "Drive"]]],
	["NOISE", [[28, "Level"], [29, "Tone"], [30, "Decay"], [31, "Width"]]],
	["EQ", [[40, "Low"], [41, "Mid"], [42, "Mid freq"], [43, "High"]]],
	["EXTRA", [[12, "Tail time"], [13, "Slide"], [14, "Drift"], [47, "Clip"]]],
]
const KIND_KNOBS := [
	["Tone", "Snap", "Sigh", "Boom"], ["Attack", "Shape", "Noise", "Squash"], ["Tone", "Click", "Snap", "Sigh"],
	["Color", "Pulse", "Reso", "Warmth"], ["Ratio", "Index", "Fade", "Feedback"], ["Curve", "Drive", "Bias", "Source"],
	["Length", "Grit", "Tone", "Amount"],
]
const DRUM_PAGES := [
	["KICK", [[-1, "Kind"], [0, "Tune"], [3, "Decay"], [6, "Level"]]],
	["TONE", [[7, "Wave"], [4, "Click"], [5, "Drive"], [11, "Tone"]]],
	["BEND", [[1, "Bend"], [2, "Time"], [8, "FM"], [9, "Ratio"]]],
	["NOISE", [[10, "Level"], [-2, ""], [-2, ""], [-2, ""]]],
]

const WAVES: PackedStringArray = [
	"Triangle", "Saw", "Square", "Pulse", "Sine", "Moving pulse", "Super saw", "FM", "Organ", "Vowel", "Brass",
	"Folded", "Digital", "Metal", "Noise", "Bell",
]
const FILTERS: PackedStringArray = ["Low 24", "Low 12", "Band", "High"]
const DRUM_WAVES: PackedStringArray = ["Sine", "Triangle", "Square", "FM", "Noise", "Metal"]
const CLICKS: PackedStringArray = ["Pulse", "Noise", "Tick", "Zap", "Snap"]
const DIRTS: PackedStringArray = ["Soft", "Hard", "Fold", "Crush", "Tube", "Rect"]
const KICK_FILTERS: PackedStringArray = ["Low-pass", "High-pass", "Band", "Notch"]
const SUB_NOTES: PackedStringArray = ["octave down", "same note", "fifth up", "octave up"]
const CURVES: PackedStringArray = ["Soft", "Hard", "Sine fold", "Fold", "Ripple", "Stairs", "Rectify", "Square"]
const RATIOS: PackedStringArray = ["x0.5", "x1", "x1.5", "x2", "x2.5", "x3", "x3.5", "x4", "x5", "x6", "x7", "x8"]

## The patch bay: eight inputs, and what can be plugged into them.
const JACKS: PackedStringArray = ["Pitch A", "Pitch B", "FM", "Cutoff", "Reso", "Snap time", "Noise", "Wave A"]
const SOURCES: PackedStringArray = ["", "Note", "Loudness", "Pitch sweep", "Filter snap", "Volume", "Random", "Kick"]

## Lanes: the rows of numbers behind the steps.
const VOICE_LANES: PackedStringArray = ["note", "loud", "length", "repeat", "chance"]
const KICK_LANES: PackedStringArray = ["pitch", "loud", "repeat", "chance", "slide"]
const CHANCES: PackedStringArray = [
	"always", "1st of 2", "2nd of 2", "1st of 3", "2nd of 3", "3rd of 3", "1st of 4", "2nd of 4", "3rd of 4", "4th of 4", "coin toss",
]
const CHANCES_SHORT: PackedStringArray = ["", "1:2", "2:2", "1:3", "2:3", "3:3", "1:4", "2:4", "3:4", "4:4", "?"]
const MAX_LOCKS := 4


static func _row(value) -> Array:
	var r: Array = []
	r.resize(Cfg.STEPS)
	r.fill(value)
	return r


static func _locks() -> Array:
	var r: Array = []
	for i in Cfg.STEPS:
		r.append({})
	return r


## An empty FAM pattern with a plain bass and a round kick.
static func fresh() -> Dictionary:
	return {
		"voice": {"name": Sounds.VOICES[0]["name"], "p": (Sounds.VOICES[0]["p"] as Array).duplicate(), "trim": 0.98},
		"cables": {"name": Sounds.CABLES[0]["name"], "c": (Sounds.CABLES[0]["c"] as Array).duplicate(true)},
		"kick": {
			"name": Sounds.KICKS[0]["name"], "kind": 0, "k": (Sounds.KICKS[0]["k"] as Array).duplicate(),
			"d": (Sounds.DRUMS[0]["d"] as Array).duplicate(), "trim": 0.72,
		},
		"fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0], "octave": 2,
		"v": {
			"len": Cfg.STEPS, "on": _row(0), "deg": _row(7), "vel": _row(0.8), "gate": _row(0.0), "rat": _row(0),
			"cond": _row(0), "locks": _locks(),
		},
		"k": {
			"len": Cfg.STEPS, "on": _row(0), "st": _row(0), "vel": _row(1.0), "rat": _row(0), "cond": _row(0),
			"slide": _row(0), "locks": _locks(),
		},
		"makers": {"voice": [0, 0, 0, 0], "kick": [0, 0, 0, 0]},
	}


## Fill in whatever is missing or the wrong shape (older files, hand edits).
static func repair(f) -> Dictionary:
	var want := fresh()
	if not (f is Dictionary):
		return want
	for key in want:
		if not f.has(key) or typeof(f[key]) != typeof(want[key]) and not (want[key] is int and f[key] is float):
			f[key] = want[key]
	for part in ["voice", "cables", "kick", "v", "k", "makers"]:
		for key in want[part]:
			var w = want[part][key]
			if not f[part].has(key):
				f[part][key] = w
			elif w is Array:
				var have = f[part][key]
				if not (have is Array) or (have as Array).size() != (w as Array).size():
					f[part][key] = w
	for lane in [f["v"], f["k"]]:
		lane["len"] = clampi(int(lane["len"]), 1, Cfg.STEPS)
		for key in ["on", "rat", "cond", "deg", "st", "slide"]:
			if lane.has(key):
				for i in Cfg.STEPS:
					lane[key][i] = int(lane[key][i])
	f["octave"] = clampi(int(f["octave"]), 0, 5)
	f["fx"] = int(f["fx"])
	f["kick"]["kind"] = clampi(int(f["kick"]["kind"]), 0, KIND_FAM)
	return f


static func is_empty(f: Dictionary) -> bool:
	for i in Cfg.STEPS:
		if int(f["v"]["on"][i]) > 0 or int(f["k"]["on"][i]) > 0:
			return false
	return true


# ------------------------------------------------------------------- notes

## Steps of the scale the NOTE lane can reach: two octaves and the top note.
static func top_degree(scale: String) -> int:
	return Theory.scale_intervals(scale).size() * 2


static func degree_to_note(f: Dictionary, deg: int, key: int, scale: String) -> int:
	return clampi(Theory.degree_note(deg, key, scale, int(f["octave"])), 0, 127)


## The step of the scale nearest to a distance in half steps above the middle
## key note of the lane.
static func semis_to_degree(semis: int, scale: String) -> int:
	var iv := Theory.scale_intervals(scale)
	var n := iv.size()
	var best := n
	var gap := 1000
	for d in top_degree(scale) + 1:
		@warning_ignore("integer_division")
		var st: int = (d / n - 1) * 12 + int(iv[d % n])
		if absi(st - semis) < gap:
			gap = absi(st - semis)
			best = d
	return best


static func note_to_degree(f: Dictionary, note: int, key: int, scale: String) -> int:
	var home := Theory.degree_note(Theory.scale_intervals(scale).size(), key, scale, int(f["octave"]))
	return semis_to_degree(note - home, scale)


## Keep the tune's shape when the song's scale changes.
static func change_scale(f: Dictionary, from: String, to: String) -> void:
	var iv := Theory.scale_intervals(from)
	var n := iv.size()
	for i in Cfg.STEPS:
		var d := int(f["v"]["deg"][i])
		@warning_ignore("integer_division")
		f["v"]["deg"][i] = semis_to_degree((d / n - 1) * 12 + int(iv[d % n]), to)


# ------------------------------------------------------- to the sound engine

static func _step(out: PackedFloat32Array, on: int, note: float, up: float, vel: float, gate: float, rat: int, cond: int, flags: int, locks: Dictionary) -> void:
	out.append_array(PackedFloat32Array([on, note, up, vel, gate, rat, cond, flags]))
	var n := 0
	for id in locks:
		if n < MAX_LOCKS:
			out.append(float(int(id)))
			out.append(float(locks[id]))
			n += 1
	while n < MAX_LOCKS:
		out.append(-1.0)
		out.append(0.0)
		n += 1


## The steps as one list of numbers (the order is in native/src/engine.c).
static func pack_steps(f: Dictionary, key: int, scale: String) -> PackedFloat32Array:
	var v: Dictionary = f["v"]
	var k: Dictionary = f["k"]
	var out := PackedFloat32Array([float(v["len"]), float(k["len"])])
	var home := Theory.degree_note(Theory.scale_intervals(scale).size(), key, scale, int(f["octave"]))
	for i in Cfg.STEPS:
		var note := degree_to_note(f, int(v["deg"][i]), key, scale)
		_step(out, int(v["on"][i]), note, note - home, float(v["vel"][i]), float(v["gate"][i]), int(v["rat"][i]), int(v["cond"][i]), 0, v["locks"][i])
	for i in Cfg.STEPS:
		_step(out, int(k["on"][i]), int(k["st"][i]), 0.0, float(k["vel"][i]), 0.0, int(k["rat"][i]), int(k["cond"][i]), int(k["slide"][i]), k["locks"][i])
	return out


static func pack_sound(f: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for x in f["voice"]["p"]:
		out.append(float(x))
	for c in f["cables"]["c"]:
		out.append(float(c[0]))
	for c in f["cables"]["c"]:
		out.append(float(c[1]))
	out.append(float(f["kick"]["kind"]))
	for x in f["kick"]["d"]:
		out.append(float(x))
	for x in f["kick"]["k"]:
		out.append(float(x))
	out.append(float(f["voice"].get("trim", 1.0)))
	out.append(float(f["kick"].get("trim", 1.0)))
	out.append(float(f["fx"]))
	for x in f["fxp"]:
		out.append(float(x))
	return out


# ------------------------------------------------------------- knobs in words

static func pages(f: Dictionary, part: String) -> Array:
	if part == "voice":
		return VOICE_PAGES
	return DRUM_PAGES if int(f["kick"]["kind"]) == KIND_FAM else KICK_PAGES


static func knob_name(f: Dictionary, part: String, id: int, fallback: String) -> String:
	if part == "kick" and int(f["kick"]["kind"]) != KIND_FAM and id >= 4 and id <= 7:
		return KIND_KNOBS[int(f["kick"]["kind"])][id - 4]
	return fallback


## Smallest and largest value, and the number of choices (0 for a smooth knob).
static func knob_range(f: Dictionary, part: String, id: int) -> Array:
	if part == "voice":
		match id:
			1, 5: return [0, 127, 16]
			14: return [0, 127, 4]
			9: return [0, 127, 2]
		return [0, 127, 0]
	if int(f["kick"]["kind"]) == KIND_FAM:
		return [0, 127, 6] if id == 7 else [0, 127, 0]
	match id:
		1: return [12, 72, 61]
		20: return [0, 4, 5]
		25: return [0, 3, 4]
		32: return [0, 5, 6]
		36: return [0, 3, 4]
	return [0, 127, 0]


static func _choice(v: float, n: int) -> int:
	return clampi(int(v * n / 128.0), 0, n - 1)


static func _signed(v: int) -> String:
	return "+%d" % v if v > 0 else str(v)


static func knob_text(f: Dictionary, part: String, id: int, v: float) -> String:
	var pct := str(int(round(v / 1.27)))
	if part == "voice":
		match id:
			0, 4:
				var st := (v - 64.0) * 0.5
				return ("%+.1f" % st if fmod(absf(st), 1.0) > 0.01 else _signed(int(st))) + " st"
			1, 5: return WAVES[_choice(v, 16)]
			9: return "On" if v >= 64.0 else "Off"
			14: return FILTERS[_choice(v, 4)]
			23: return "%+.2f" % ((v - 64.0) / 64.0)
		return pct
	if int(f["kick"]["kind"]) == KIND_FAM:
		return DRUM_WAVES[_choice(v, 6)] if id == 7 else pct
	match id:
		1: return Theory.note_name(int(v))
		4:
			if int(f["kick"]["kind"]) == 4:
				return RATIOS[_choice(v, 12)]
			if int(f["kick"]["kind"]) == 5:
				return CURVES[_choice(v, 8)]
		20: return CLICKS[clampi(int(v), 0, 4)]
		25: return SUB_NOTES[clampi(int(v), 0, 3)]
		32: return DIRTS[clampi(int(v), 0, 5)]
		36: return KICK_FILTERS[clampi(int(v), 0, 3)]
		39, 40, 41, 43: return _signed(int(round((v - 64.0) / 0.64)))
	return pct


static func gate_text(g: float) -> String:
	return "ring" if g <= 0.0 else ("%.1f step" % g if g < 0.95 else "%d step%s" % [int(round(g)), "" if g < 1.5 else "s"])
