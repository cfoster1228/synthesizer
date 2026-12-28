extends RefCounted
## What a project ("song") contains, the factory sounds, and how knob
## positions are turned into words on the screen.

const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Fx = preload("res://core/audio/fx.gd")
const Drums = preload("res://core/audio/drums.gd")
const Synth = preload("res://core/audio/synth.gd")
const Fam = preload("res://core/fam.gd")
const Rack = preload("res://core/rack.gd")

## The sound engines. `knobs` beyond the first four appear on the MORE page.
const ENGINES := [
	{
		"id": "sawmill", "name": "Saw Mill",
		"knobs": ["Shape", "Fat", "Cutoff", "Reso", "Snap", "Sub", "Noise", "Drive"],
		"about": "Buzzy waves carved by a filter",
	},
	{
		"id": "glass", "name": "Glass",
		"knobs": ["Ratio", "Depth", "Fade", "Shimmer"],
		"about": "Bells and chimes from two sine waves",
	},
	{
		"id": "string", "name": "String",
		"knobs": ["Bright", "Sustain", "Pick", "Twin"],
		"about": "A plucked string that rings out",
	},
	{
		"id": "pipes", "name": "Pipes",
		"knobs": ["Sub", "Main", "Octave", "Fifth"],
		"about": "Organ pipes you blend together",
	},
	{
		"id": "sampler", "name": "Sampler",
		"knobs": ["Start", "Length", "Tune", "Loop"],
		"about": "Any recorded sound, played on the keys",
	},
]
const ENV_KNOBS: PackedStringArray = ["Attack", "Decay", "Sustain", "Release"]
const MOTION_KNOBS: PackedStringArray = ["Speed", "Vibrato", "Wobble", "Glide"]
const SHAPE_NAMES: PackedStringArray = ["Triangle", "Saw", "Square", "Pulse"]

const PRESETS := [
	{"name": "Warm Keys", "engine": "sawmill", "k": [0.22, 0.15, 0.55, 0.12, 0.3, 0.0, 0.0, 0.0],
		"env": [0.02, 0.5, 0.55, 0.35], "mot": [0.5, 0.0, 0.0, 0.0], "fx": 2, "fxp": [0.3, 0.4, 0.4, 0.4]},
	{"name": "Glass Bell", "engine": "glass", "k": [0.65, 0.55, 0.5, 0.4],
		"env": [0.0, 0.75, 0.0, 0.6], "mot": [0.5, 0.0, 0.0, 0.0], "fx": 1, "fxp": [0.55, 0.35, 0.6, 0.25]},
	{"name": "Nylon", "engine": "string", "k": [0.6, 0.55, 0.5, 0.0],
		"env": [0.0, 0.5, 1.0, 0.35], "mot": [0.5, 0.0, 0.0, 0.0], "fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0]},
	{"name": "Chapel", "engine": "pipes", "k": [0.5, 1.0, 0.6, 0.3],
		"env": [0.05, 0.3, 1.0, 0.3], "mot": [0.62, 0.15, 0.2, 0.0], "fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0]},
	{"name": "Round Bass", "engine": "sawmill", "k": [0.6, 0.0, 0.3, 0.25, 0.45, 0.6, 0.0, 0.2],
		"env": [0.0, 0.35, 0.4, 0.15], "mot": [0.5, 0.0, 0.0, 0.0], "fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0]},
	{"name": "Singing Lead", "engine": "sawmill", "k": [0.33, 0.45, 0.62, 0.3, 0.25, 0.0, 0.0, 0.15],
		"env": [0.03, 0.4, 0.75, 0.3], "mot": [0.6, 0.3, 0.0, 0.25], "fx": 1, "fxp": [0.55, 0.4, 0.5, 0.3]},
	{"name": "Soft Pad", "engine": "sawmill", "k": [0.36, 0.6, 0.45, 0.1, 0.15, 0.2, 0.05, 0.0],
		"env": [0.6, 0.6, 0.8, 0.65], "mot": [0.25, 0.0, 0.25, 0.0], "fx": 2, "fxp": [0.2, 0.6, 0.5, 0.6]},
	{"name": "Aah", "engine": "sampler", "k": [0.0, 1.0, 0.5, 1.0],
		"env": [0.05, 0.3, 1.0, 0.3], "mot": [0.55, 0.1, 0.0, 0.0], "fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0]},
]


static func engine_index(id: String) -> int:
	for i in ENGINES.size():
		if ENGINES[i]["id"] == id:
			return i
	return 0


static func default_engine_knobs(id: String) -> Array:
	match id:
		"sawmill":
			return [0.33, 0.2, 0.65, 0.2, 0.3, 0.0, 0.0, 0.0]
		"glass":
			return [0.35, 0.5, 0.5, 0.2]
		"string":
			return [0.6, 0.55, 0.5, 0.0]
		"pipes":
			return [0.3, 1.0, 0.5, 0.2]
		_:
			return [0.0, 1.0, 0.5, 0.0]


static func new_song() -> Dictionary:
	var slots: Array = []
	for p in PRESETS:
		slots.append(p.duplicate(true))
	var kit: Array = []
	for d in Cfg.DRUMS:
		kit.append((Drums.DEFAULTS[d] as Array).duplicate())
	var patterns: Array = []
	for i in Cfg.PATTERNS:
		patterns.append(empty_pattern())
	# pattern 1 starts with a plain beat so pressing play does something
	var p0: Dictionary = patterns[0]
	for s in [0, 8]:
		p0["drums"][Drums.KICK][s] = 2
	for s in [4, 12]:
		p0["drums"][Drums.SNARE][s] = 1
	for s in range(0, 16, 2):
		p0["drums"][Drums.HAT][s] = 1
	return {
		"name": "untitled", "version": 2,
		"bpm": 100.0, "swing": 0.0,
		"key": 0, "scale": "major", "lock": false, "chord": 0, "octave": 4,
		"slot": 0, "slots": slots,
		"kit": kit,
		"pattern": 0, "patterns": patterns, "drum_on": true, "seq_on": true, "fam_on": true, "kick_on": true,
		"rack": Rack.fresh(), "fx_lane": [],
		"levels": [0.8, 0.8, 0.8, 0.8], "pans": [0.0, 0.0, 0.0, 0.0], "mutes": [0, 0, 0, 0],
		"master": 0.8, "space": 0.3, "room": 0.6,
		"loop_on": true, "loop_start": 0, "loop_bars": 4,
		"metronome": true, "count_in": true, "track": 0,
	}


## Patterns in the song dictionary use plain arrays so they save as JSON.
## drums: 8 rows of 16 numbers (0 off, 1 hit, 2 accent)
## notes: 16 entries, each null or {"n": [midi notes], "len": steps, "vel": 0..1}
## fam: FAM's voice and kick, see core/fam.gd
## makers: for each drum, the rhythm maker used last and its three knobs
static func empty_pattern() -> Dictionary:
	var rows: Array = []
	for d in Cfg.DRUMS:
		var row: Array = []
		row.resize(Cfg.STEPS)
		row.fill(0)
		rows.append(row)
	var notes: Array = []
	notes.resize(Cfg.STEPS)
	notes.fill(null)
	var makers: Array = []
	for d in Cfg.DRUMS:
		makers.append([0, 0, 0, 0])
	return {"drums": rows, "notes": notes, "fam": Fam.fresh(), "makers": makers}


## Fill in anything missing from a loaded song (older files, hand edits).
static func repair(song: Dictionary) -> Dictionary:
	var fresh := new_song()
	for key in fresh:
		if not song.has(key):
			song[key] = fresh[key]
	for name in ["slots", "kit", "patterns"]:
		var have: Array = song[name]
		var want: Array = fresh[name]
		while have.size() < want.size():
			have.append(want[have.size()])
	for slot: Dictionary in song["slots"]:
		var base: Dictionary = PRESETS[0]
		for key in base:
			if not slot.has(key):
				slot[key] = base[key]
		var kk: Array = slot["k"]
		while kk.size() < 8:
			kk.append(0.0)
	for pat: Dictionary in song["patterns"]:
		if not pat.has("drums") or not pat.has("notes"):
			var e := empty_pattern()
			pat["drums"] = e["drums"]
			pat["notes"] = e["notes"]
		var notes: Array = pat["notes"]
		notes.resize(Cfg.STEPS)
		var rows: Array = pat["drums"]
		while rows.size() < Cfg.DRUMS:
			var row: Array = []
			row.resize(Cfg.STEPS)
			row.fill(0)
			rows.append(row)
		for r: Array in rows:
			r.resize(Cfg.STEPS)
			for i in r.size():
				r[i] = int(r[i]) if r[i] != null else 0
		pat["fam"] = Fam.repair(pat.get("fam"))
		if not (pat.get("makers") is Array) or (pat["makers"] as Array).size() != Cfg.DRUMS:
			pat["makers"] = empty_pattern()["makers"]
	song["rack"] = Rack.repair(song["rack"])
	song["bpm"] = clampf(float(song["bpm"]), 40.0, 240.0)
	song["key"] = posmod(int(song["key"]), 12)
	if not Theory.SCALES.has(String(song["scale"])):
		song["scale"] = "major"
	return song


# ------------------------------------------------------------ knob words

static func pct(v: float) -> String:
	return str(int(round(v * 100.0)))


static func secs(t: float) -> String:
	if t < 1.0:
		return "%d ms" % int(round(t * 1000.0))
	return "%.1f s" % t


static func sound_text(engine_id: String, i: int, v: float) -> String:
	match engine_id:
		"sawmill":
			match i:
				0:
					var x := clampf(v, 0.0, 1.0) * 3.0
					var seg := mini(int(x), 2)
					var f := x - seg
					if f < 0.12:
						return SHAPE_NAMES[seg]
					if f > 0.88:
						return SHAPE_NAMES[seg + 1]
					return "%s>%s" % [SHAPE_NAMES[seg].left(3), SHAPE_NAMES[seg + 1].left(3)]
				2:
					var hz := 40.0 * pow(2.0, v * 9.0)
					return "%d Hz" % int(hz) if hz < 1000.0 else "%.1f kHz" % (hz / 1000.0)
		"glass":
			if i == 0:
				var r := Synth.FM_RATIOS[clampi(int(v * Synth.FM_RATIOS.size()), 0, Synth.FM_RATIOS.size() - 1)]
				return "x" + str(r)
			if i == 2:
				return "Hold" if v >= 0.97 else secs(Synth.knob_time(v, 0.04, 6.0))
		"string":
			if i == 1:
				return secs(Synth.knob_time(v, 0.25, 10.0))
		"sampler":
			if i == 2:
				var st := int(roundf((v - 0.5) * 24.0))
				return ("+%d" % st if st > 0 else str(st)) + " st"
			if i == 3:
				return "On" if v > 0.5 else "Off"
	return pct(v)


static func env_text(i: int, v: float) -> String:
	match i:
		0:
			return secs(Synth.knob_time(v, 0.002, 3.0))
		1:
			return secs(Synth.knob_time(v, 0.02, 5.0))
		3:
			return secs(Synth.knob_time(v, 0.02, 6.0))
	return pct(v)


static func motion_text(i: int, v: float) -> String:
	if i == 0:
		return "%.1f Hz" % Synth.knob_time(v, 0.1, 14.0)
	if i == 3:
		return "Off" if v < 0.01 else secs(Synth.knob_time(v, 0.01, 1.5))
	return pct(v)


static func fx_text(type: int, i: int, v: float) -> String:
	if type == Fx.ECHO and i == 0:
		return Fx.ECHO_NAMES[clampi(int(v * Fx.ECHO_NAMES.size()), 0, Fx.ECHO_NAMES.size() - 1)]
	if type == Fx.CRUSH and i == 0:
		return "%.0f bit" % (1.5 + v * 10.0)
	return pct(v)
