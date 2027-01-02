extends RefCounted
## A song: patterns in a row, one section after the other.
##
## A section in a project is a dictionary:
##   pat    which pattern plays (0 is the first)
##   bars   for how many bars
##   name   what it is called on the map: "Intro", "Drop" ...
##   off    the parts that rest: any of "drums", "a", "b", "c", "d", "fam", "kick", "wall"
##   sweep  0 nothing, 1 a filter opens over the section, 2 it closes
##   end    how it ends: a number from ENDINGS

const Cfg = preload("res://core/config.gd")

## Everything with a fader of its own, in the engine's order.
const PARTS: PackedStringArray = ["drums", "a", "b", "c", "d", "fam", "kick", "wall", "keys"]
const PART_NAMES: PackedStringArray = ["DRUMS", "A", "B", "C", "D", "FAM", "KICK", "WALL", "KEYS"]
## Those a section can leave out.
const SECTION_PARTS := 8

const SWEEPS: PackedStringArray = ["Off", "Opens", "Closes"]
enum { END_FILL = 1, END_CRASH = 2, END_CUT = 4, END_ROLL = 8, END_RISE = 16 }
const ENDINGS := [
	["Nothing", 0], ["Fill", END_FILL], ["Crash", END_CRASH], ["Fill, crash", END_FILL | END_CRASH], ["Cut", END_CUT],
	["Roll", END_ROLL | END_CRASH], ["Rise", END_RISE | END_CRASH], ["Build", END_ROLL | END_RISE | END_CUT | END_CRASH],
]
## The lengths the BARS knob offers.
const LENGTHS: PackedInt32Array = [1, 2, 4, 8, 12, 16, 24, 32]
const MAX_BARS := 512
const NAMES: PackedStringArray = ["Intro", "Beat", "Groove", "Build", "Drop", "Break", "Verse", "Chorus", "Outro"]


static func section(pat: int, bars: int, name: String = "", off: Array = [], sweep: int = 0, end: int = 0) -> Dictionary:
	return {"pat": pat, "bars": bars, "name": name, "off": off.duplicate(), "sweep": sweep, "end": end}


static func total(chain: Array) -> int:
	var n := 0
	for s in chain:
		n += int(s["bars"])
	return n


## The bar a section starts at.
static func start_of(chain: Array, i: int) -> int:
	var n := 0
	for q in mini(i, chain.size()):
		n += int(chain[q]["bars"])
	return n


static func at_bar(chain: Array, bar: int) -> int:
	var n := 0
	for i in chain.size():
		n += int(chain[i]["bars"])
		if bar < n:
			return i
	return chain.size() - 1


static func off_bits(s: Dictionary) -> int:
	var bits := 0
	for part in s["off"]:
		var i := PARTS.find(String(part))
		if i >= 0:
			bits |= 1 << i
	return bits


## Bar by bar, for the engine.
static func pack(chain: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in chain.size():
		var s: Dictionary = chain[i]
		var of := int(s["bars"])
		var bits := off_bits(s)
		for at in of:
			out.append_array(PackedFloat32Array([int(s["pat"]), int(s["sweep"]), int(ENDINGS[int(s["end"])][1]), bits, at, of, i]))
	return out


static func repair(chain) -> Array:
	var out: Array = []
	if not (chain is Array):
		return out
	var bars := 0
	for s in chain:
		if not (s is Dictionary):
			continue
		var t := section(clampi(int(s.get("pat", 0)), 0, Cfg.PATTERNS - 1), clampi(int(s.get("bars", 4)), 1, 64), String(s.get("name", "")))
		if s.get("off") is Array:
			for part in s["off"]:
				if PARTS.has(String(part)):
					t["off"].append(String(part))
		t["sweep"] = clampi(int(s.get("sweep", 0)), 0, SWEEPS.size() - 1)
		t["end"] = clampi(int(s.get("end", 0)), 0, ENDINGS.size() - 1)
		bars += int(t["bars"])
		if bars > MAX_BARS:
			break
		out.append(t)
	return out
