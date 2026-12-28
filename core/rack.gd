extends RefCounted
## The FX rack: twelve effects you hold down while the music plays, and five
## finishing effects that stay on. The effects are FM-KICK's, by David Amo
## (native/amo/fm-kick); this file holds their names and knobs.

const LIVE := 12
const NAMES: PackedStringArray = [
	"Distort", "Crush", "Filter", "Robot", "Chorus", "Phaser", "Flanger", "Echo", "Hall", "Stutter", "Gate", "Wide",
	"Snap", "Squash", "Tone", "Drive", "Limit",
]
const ABOUT: PackedStringArray = [
	"Overloads the sound until it roars", "Fewer, coarser numbers: an old computer",
	"Closes a filter over everything", "Multiplies the sound by a tone: metal voices",
	"Several slightly different copies", "A swirl that moves through the sound",
	"A jet passing overhead", "Repeats, bouncing left and right, that ring on after you let go",
	"A big hall that rings on after you let go", "Grabs the last moment and repeats it",
	"Chops the sound on and off in time", "Spreads the sound to both sides",
	"Sharper or softer beginnings", "Evens out loud and quiet", "Bass, middle and treble",
	"Warmth, then dirt", "Nothing gets louder than this",
]
## Four knobs each. "" is a knob that does nothing.
const KNOBS := [
	["Drive", "Tone", "Mix", "Level"], ["Bits", "Rate", "Mix", ""], ["Cutoff", "Reso", "", ""], ["Pitch", "Mix", "", ""],
	["Speed", "Depth", "Mix", ""], ["Speed", "Depth", "Feedback", "Mix"], ["Speed", "Depth", "Feedback", "Mix"],
	["Time", "Repeats", "Mix", "Tone"], ["Decay", "Damp", "Mix", "Gap"], ["Slice", "Every", "Mix", ""],
	["Rate", "Depth", "Smooth", ""], ["Amount", "Bass", "", ""],
	["Attack", "Sustain", "", ""], ["Threshold", "Ratio", "Attack", "Release"], ["Low", "Mid", "Mid freq", "High"],
	["Type", "Drive", "Tone", "Mix"], ["Ceiling", "Release", "", ""],
]
## Where each effect starts (FM-KICK's own settings, with a deeper filter).
const DEFAULTS := [
	[60, 90, 127, 90], [60, 50, 127, 0], [30, 60, 0, 0], [60, 70, 0, 0], [30, 60, 60, 0], [25, 80, 60, 70],
	[20, 70, 70, 60], [80, 60, 50, 64], [80, 50, 45, 40], [40, 0, 127, 0], [40, 100, 30, 0], [80, 50, 0, 0],
	[80, 64, 0, 0], [70, 50, 30, 50], [64, 64, 64, 64], [0, 50, 100, 127], [110, 50, 0, 0],
]
const TIMES: PackedStringArray = ["1/32", "1/16 T", "1/16", "1/8 T", "1/16 .", "1/8", "1/8 .", "1/4"]
const GATES: PackedStringArray = ["1/32", "1/16", "1/8", "1/4"]
const SLICES: PackedStringArray = ["1/16", "1/32", "1/64", "1/128"]
const EVERY: PackedStringArray = ["1 step", "2 steps", "4 steps", "8 steps"]
const DRIVES: PackedStringArray = ["Clip", "Soft", "Tube", "Fuzz", "Fold", "Rect"]


static func fresh() -> Dictionary:
	return {"k": DEFAULTS.duplicate(true), "on": [0, 0, 0, 0, 0]}


static func repair(r) -> Dictionary:
	var want := fresh()
	if not (r is Dictionary) or not (r.get("k") is Array) or (r["k"] as Array).size() != NAMES.size():
		return want
	if not (r.get("on") is Array) or (r["on"] as Array).size() != NAMES.size() - LIVE:
		r["on"] = want["on"]
	return r


static func pack(r: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for knobs in r["k"]:
		for v in knobs:
			out.append(float(v))
	return out


static func finisher_bits(r: Dictionary) -> int:
	var bits := 0
	for i in (r["on"] as Array).size():
		if int(r["on"][i]) != 0:
			bits |= 1 << i
	return bits


## How many choices a knob has (0 for a smooth one).
static func choices(fx: int, i: int) -> int:
	if i == 0:
		match fx:
			7: return 8
			9, 10: return 4
			15: return 6
	elif i == 1 and fx == 9:
		return 4
	return 0


static func text(fx: int, i: int, v: float) -> String:
	var n := choices(fx, i)
	if n > 0:
		var c := clampi(int(v * n / 128.0), 0, n - 1)
		match fx:
			7: return TIMES[c]
			9: return SLICES[c] if i == 0 else EVERY[c]
			10: return GATES[c]
			_: return DRIVES[c]
	var both := v - 64.0
	if (fx == 2 and i == 0) or (fx == 7 and i == 3):
		if absf(both) < 1.5:
			return "open"
		return ("lows cut %d" if both > 0.0 else "highs cut %d") % int(absf(both) / 0.64)
	if fx == 12 or (fx == 14 and i != 2):
		return "%+d" % int(round(both / 0.64))
	return str(int(round(v / 1.27)))
