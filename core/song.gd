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
const Patterns = preload("res://core/patterns.gd")
const Chain = preload("res://core/chain.gd")
const Sounds = preload("res://core/sounds.gd")
const Plugs = preload("res://core/patch_cables.gd")
const Wall = preload("res://core/wall.gd")

## The sound engines, in the engine's own order. `knobs` beyond the first four
## appear on the MORE page. The first five are there in every version.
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
	{
		"id": "draw", "name": "Draw",
		"knobs": ["Fat", "Cutoff", "Reso", "Snap", "Bend", "Sub", "Noise", "Drive"],
		"about": "Draw a wave with your finger and play it",
	},
	{
		"id": "storm", "name": "Storm",
		"knobs": ["Spread", "Blend", "Cutoff", "Reso", "Snap", "Sub", "Thin", "Drive"],
		"about": "Seven saws at once: the sound of trance",
	},
	{
		"id": "acid", "name": "Acid",
		"knobs": ["Cutoff", "Reso", "Snap", "Decay", "Wave", "Accent", "Slide", "Bite"],
		"about": "One voice that squelches and slides",
	},
	{
		"id": "swarm", "name": "Swarm",
		"knobs": ["Buzz", "Swoop", "Cutoff", "Reso", "Swoop time", "Low", "Crowd", "Drive"],
		"about": "A pack of buzzing waves: rave's hoover",
	},
	{
		"id": "choir", "name": "Choir",
		"knobs": ["Vowel", "Size", "Breath", "Crowd"],
		"about": "People singing ah, eh, ee, oh and oo",
	},
	{
		"id": "chopper", "name": "Chopper",
		"knobs": ["Slices", "Tune", "Length", "Flip"],
		"about": "Cuts a sample up, one slice on each key",
	},
	{
		"id": "duo", "name": "Duo",
		"knobs": ["Pitch 2", "Mix", "Cutoff", "Drive", "Wave 1", "Wave 2", "Reso", "Snap"],
		"about": "Two waves, the second as high as you like",
	},
	{
		"id": "buzz", "name": "Buzzer",
		"knobs": ["Width", "Reeds", "Speaker", "Battery", "Octave", "Bright", "Grit", "Tick"],
		"about": "A thin reed in a tiny loudspeaker",
	},
]
## Engines the original sound engine does not have.
const NEW_ENGINES := 5
const ENV_KNOBS: PackedStringArray = ["Attack", "Decay", "Sustain", "Release"]
const MOTION_KNOBS: PackedStringArray = ["Speed", "Vibrato", "Wobble", "Glide"]
const SHAPE_NAMES: PackedStringArray = ["Triangle", "Saw", "Square", "Pulse"]

const ARP_KNOBS: PackedStringArray = ["Arp", "Speed", "Octaves", "Length"]
const ARP_MODES: PackedStringArray = ["Off", "Up", "Down", "Up & down", "Dice", "As played", "Chord"]
const ARP_RATES: PackedStringArray = ["1/4", "1/8", "1/8 T", "1/16", "1/16 T", "1/32"]
const DUO_STEPS := 49
const SPEAKERS: PackedStringArray = ["Hi-fi", "Radio", "Toy", "Tiny"]
const BATTERIES: PackedStringArray = ["Full", "Used", "Low", "Flat"]
## May keys sound together?  One: each key cuts off the one before.
## Tied: the tone goes on and only its pitch changes.
const KEY_MODES: PackedStringArray = ["Many", "One", "Tied"]
const SLICES: PackedInt32Array = [4, 8, 16, 32]
const VOWELS: PackedStringArray = ["aah", "eh", "ee", "oh", "ooh"]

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
		"draw":
			return [0.2, 0.7, 0.1, 0.2, 0.0, 0.0, 0.0, 0.0]
		"storm":
			return [0.45, 0.75, 0.8, 0.1, 0.1, 0.1, 0.2, 0.1]
		"acid":
			return [0.32, 0.72, 0.6, 0.45, 0.0, 0.6, 0.35, 0.3]
		"swarm":
			return [0.5, 0.3, 0.7, 0.15, 0.4, 0.3, 0.5, 0.2]
		"choir":
			return [0.0, 0.5, 0.15, 0.6]
		"chopper":
			return [0.5, 0.5, 1.0, 0.0]
		"duo":
			return [19.5 / 49.0, 0.5, 0.7, 0.15, 1.0 / 3.0, 1.0 / 3.0, 0.1, 0.1]
		"buzz":
			return [0.4, 0.0, 0.5, 0.0, 0.0, 0.75, 0.1, 0.1]
		_:
			return [0.0, 1.0, 0.5, 0.0]


## Fields every sound has, whatever wrote it.
const SOUND_FIELDS := {
	"name": "Sound", "engine": "sawmill", "k": [0.22, 0.15, 0.55, 0.12, 0.3, 0.0, 0.0, 0.0], "env": [0.02, 0.5, 0.55, 0.35],
	"mot": [0.5, 0.0, 0.0, 0.0], "fx": 0, "fxp": [0.0, 0.0, 0.0, 0.0], "fx2": 0, "fxp2": [0.0, 0.0, 0.0, 0.0],
	"arp": [0, 3, 1, 0.6], "trim": 1.0, "wave": [], "mono": 0,
}


## A sound with every field there and in range. Used for loaded projects and
## for sounds from the mods folder.
static func repair_sound(slot: Dictionary) -> Dictionary:
	for key in SOUND_FIELDS:
		if not slot.has(key) or typeof(slot[key]) in [TYPE_NIL, TYPE_DICTIONARY] or (SOUND_FIELDS[key] is Array) != (slot[key] is Array):
			slot[key] = SOUND_FIELDS[key].duplicate() if SOUND_FIELDS[key] is Array else SOUND_FIELDS[key]
	if engine_index(String(slot["engine"])) == 0:
		slot["engine"] = "sawmill"
	for part in [["k", 8], ["env", 4], ["mot", 4], ["fxp", 4], ["fxp2", 4]]:
		var list: Array = slot[part[0]]
		while list.size() < int(part[1]):
			list.append(0.0)
		for i in list.size():
			list[i] = clampf(float(list[i]), 0.0, 1.0)
	for key in ["fx", "fx2"]:
		slot[key] = clampi(int(slot[key]), 0, Fx.NAMES.size() - 1)
	var arp: Array = slot["arp"]
	if arp.size() != 4:
		slot["arp"] = SOUND_FIELDS["arp"].duplicate()
	else:
		arp[0] = clampi(int(arp[0]), 0, ARP_MODES.size() - 1)
		arp[1] = clampi(int(arp[1]), 0, ARP_RATES.size() - 1)
		arp[2] = clampi(int(arp[2]), 1, 4)
		arp[3] = clampf(float(arp[3]), 0.05, 1.0)
	slot["trim"] = clampf(float(slot["trim"]), 0.05, 8.0)
	slot["mono"] = clampi(int(slot["mono"]), 0, 2) if typeof(slot["mono"]) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL] else 0
	slot["cables"] = Plugs.repair(slot.get("cables"))
	return slot


## A sound as the row of numbers the engine wants (PUT_PATCH in native/src/sprocket.h).
static func pack_sound(slot: Dictionary, index: int) -> PackedFloat32Array:
	var out := PackedFloat32Array([engine_index(String(slot["engine"])), index, float(slot["trim"])])
	for part in [["k", 8], ["env", 4], ["mot", 4], ["arp", 4]]:
		var list: Array = slot[part[0]]
		for i in int(part[1]):
			out.append(float(list[i]) if i < list.size() else 0.0)
	for part in [["fx", "fxp"], ["fx2", "fxp2"]]:
		out.append(float(slot[part[0]]))
		for i in 4:
			out.append(float(slot[part[1]][i]))
	out.append(float(slot.get("mono", 0)))
	out.append_array(Plugs.pack(slot.get("cables")))
	return out


## How loud, where, how wide, how much of it reaches the Space.
static func fresh_part() -> Dictionary:
	return {"level": 0.8, "pan": 0.0, "width": 0.0, "send": 1.0, "mute": 0, "pump": 1}


static func new_song() -> Dictionary:
	var slots: Array = []
	for p in PRESETS:
		slots.append(repair_sound(p.duplicate(true)))
	var patterns: Array = []
	for i in Cfg.PATTERNS:
		patterns.append(Patterns.empty())
	# pattern 1 starts with a plain beat so pressing play does something
	var p0: Dictionary = patterns[0]
	for s in [0, 8]:
		p0["drums"][Drums.KICK][s] = 2
	for s in [4, 12]:
		p0["drums"][Drums.SNARE][s] = 1
	for s in range(0, 16, 2):
		p0["drums"][Drums.HAT][s] = 1
	var parts := {}
	for part in Chain.PARTS:
		parts[part] = fresh_part()
	for part in ["drums", "kick"]:
		parts[part]["pump"] = 0
	return {
		"name": "untitled", "version": 3,
		"bpm": 100.0, "swing": 0.0,
		"key": 0, "scale": "major", "lock": false, "chord": 0, "octave": 4,
		"slot": 0, "slots": slots,
		"tracks": [0, 4, 5, 6], "lane": 0,
		"kit": Sounds.kit("Sprocket"), "kit_name": "Sprocket",
		"pattern": 0, "patterns": patterns, "drum_on": true, "seq_on": true, "fam_on": true, "kick_on": true,
		"chain": [], "parts": parts, "pump": {"amount": 0.0, "time": 0.75, "source": 0},
		"rack": Rack.fresh(), "rack2": Rack.fresh2(), "fx_lane": [], "wall": Wall.starter(),
		"levels": [0.8, 0.8, 0.8, 0.8], "pans": [0.0, 0.0, 0.0, 0.0], "mutes": [0, 0, 0, 0],
		"master": 0.8, "space": 0.3, "room": 0.6,
		"loop_on": true, "loop_start": 0, "loop_bars": 4,
		"metronome": true, "count_in": true, "track": 0,
	}


static func empty_pattern() -> Dictionary:
	return Patterns.empty()


## Fill in anything missing from a loaded song (older files, hand edits).
static func repair(song: Dictionary) -> Dictionary:
	var fresh := new_song()
	var old := int(song.get("version", 1)) < 3
	for key in fresh:
		if not song.has(key):
			song[key] = fresh[key]
	for name in ["slots", "kit", "patterns"]:
		var have: Array = song[name]
		var want: Array = fresh[name]
		while have.size() < want.size():
			have.append(want[have.size()])
	for slot: Dictionary in song["slots"]:
		repair_sound(slot)
	song["slot"] = clampi(int(song["slot"]), 0, Cfg.SLOTS - 1)
	# before version 3 a kit was four knobs for each of the eight original drums
	for d in Cfg.DRUMS:
		var drum: Array = song["kit"][d]
		if drum.size() == 4:
			drum.push_front(d)
		if drum.size() != 5:
			song["kit"][d] = fresh["kit"][d]
			drum = song["kit"][d]
		drum[0] = clampi(int(drum[0]), 0, Sounds.KINDS.size() - 1)
		for i in range(1, 5):
			drum[i] = clampf(float(drum[i]), 0.0, 1.0)
	for pat: Dictionary in song["patterns"]:
		Patterns.repair(pat)
	# ... and one note track, which played whatever sound was chosen
	if not (song["tracks"] is Array) or (song["tracks"] as Array).size() != Patterns.LANES:
		song["tracks"] = fresh["tracks"]
	song["lane"] = clampi(int(song["lane"]), 0, Patterns.LANES - 1)
	if old:
		song["lane"] = 0
	for t in Patterns.LANES:
		song["tracks"][t] = clampi(int(song["tracks"][t]), 0, Cfg.SLOTS - 1)
	song["tracks"][song["lane"]] = song["slot"]
	song["chain"] = Chain.repair(song["chain"])
	if not (song["parts"] is Dictionary):
		song["parts"] = fresh["parts"]
	for part in Chain.PARTS:
		if not (song["parts"].get(part) is Dictionary):
			song["parts"][part] = fresh["parts"][part]
		for key in fresh["parts"][part]:
			if not song["parts"][part].has(key):
				song["parts"][part][key] = fresh["parts"][part][key]
	if not (song["pump"] is Dictionary) or not (song["pump"] as Dictionary).has_all(["amount", "time", "source"]):
		song["pump"] = fresh["pump"]
	song["rack"] = Rack.repair(song["rack"])
	song["rack2"] = Rack.repair2(song["rack2"])
	song["wall"] = Wall.repair(song["wall"])
	song["version"] = 3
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


## Between two of the four basic waves.
static func shape_text(v: float) -> String:
	var x := clampf(v, 0.0, 1.0) * 3.0
	var seg := mini(int(x), 2)
	var f := x - seg
	if f < 0.12:
		return SHAPE_NAMES[seg]
	if f > 0.88:
		return SHAPE_NAMES[seg + 1]
	return "%s>%s" % [SHAPE_NAMES[seg].left(3), SHAPE_NAMES[seg + 1].left(3)]


## Duo's second wave, in half steps away from the first: -12 to +36.
static func duo_steps(v: float) -> int:
	return clampi(int(v * DUO_STEPS), 0, DUO_STEPS - 1) - 12


static func sound_text(engine_id: String, i: int, v: float) -> String:
	match engine_id:
		"sawmill":
			match i:
				0:
					return shape_text(v)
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
		"chopper":
			if i == 0:
				return str(SLICES[clampi(int(v * 4.0), 0, 3)])
			if i == 1:
				var st := int(roundf((v - 0.5) * 24.0))
				return ("+%d" % st if st > 0 else str(st)) + " st"
		"duo":
			if i == 0:
				var st := duo_steps(v)
				return ("+%d" % st if st > 0 else str(st)) + " st"
			if i == 4 or i == 5:
				return shape_text(v)
		"buzz":
			match i:
				0:
					return "%d%%" % roundi(50.0 * pow(0.06, v))
				1:
					return "1" if v < 0.02 else ("2" if v <= 0.5 else "3")
				2:
					return SPEAKERS[clampi(int(v * SPEAKERS.size()), 0, SPEAKERS.size() - 1)]
				3:
					return BATTERIES[clampi(int(v * BATTERIES.size()), 0, BATTERIES.size() - 1)]
		"choir":
			if i == 0:
				return VOWELS[clampi(int(roundf(v * 4.0)), 0, 4)]
		"acid":
			if i == 4:
				return "Saw" if v < 0.12 else ("Square" if v > 0.88 else pct(v))
			if i == 3:
				return secs(Synth.knob_time(v, 0.04, 1.8))
	if i == cutoff_knob(engine_id):
		var hz := 40.0 * pow(2.0, v * 9.0)
		return "%d Hz" % int(hz) if hz < 1000.0 else "%.1f kHz" % (hz / 1000.0)
	return pct(v)


## Which knob is the filter's, -1 for a sound without one.
static func cutoff_knob(engine_id: String) -> int:
	return {"sawmill": 2, "draw": 1, "storm": 2, "acid": 0, "swarm": 2, "duo": 2, "buzz": 5}.get(engine_id, -1)


## Knobs that only have a few positions.
static func knob_steps(engine_id: String, i: int) -> int:
	if engine_id == "glass" and i == 0:
		return Synth.FM_RATIOS.size()
	if engine_id == "chopper" and i == 0:
		return SLICES.size()
	if engine_id == "duo" and i == 0:
		return DUO_STEPS
	return 0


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


## Effect knobs with only a few positions.
static func fx_steps(type: int, i: int) -> int:
	if i == 0 and type == Fx.ECHO:
		return Fx.ECHO_DIVS.size()
	return Fx.GATES if i == 0 and type == Fx.GATE else 0


static func fx_text(type: int, i: int, v: float) -> String:
	if type == Fx.ECHO and i == 0:
		return Fx.ECHO_NAMES[clampi(int(v * Fx.ECHO_NAMES.size()), 0, Fx.ECHO_NAMES.size() - 1)]
	if type == Fx.CRUSH and i == 0:
		return "%.0f bit" % (1.5 + v * 10.0)
	if type == Fx.GATE and i == 0:
		return "No. %d" % (1 + clampi(int(v * Fx.GATES), 0, Fx.GATES - 1))
	if type == Fx.TALK and i == 0:
		return VOWELS[[0, 1, 1, 2, 3, 4][clampi(int(roundf(v * 5.0)), 0, 5)]]
	return pct(v)
