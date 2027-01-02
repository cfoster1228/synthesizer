extends RefCounted
## The wall: modules joined by cables. What there is, and how a wall is written down.
##
## A wall in a project:
##   {"on": true, "name": "First wall",
##    "mods": [{"id": "wave", "kind": "wave", "n": 2, "row": 0, "k": [0.5, 0.5, 0.5, 0.0]}, ...],
##    "cables": [["wave", "saw", "filter", "in", 1.0], ...]}
## Modules of a row stand side by side in the order of the list. "n" is the number the
## sound engine knows a module by: as long as it stays, the module keeps its memory.
## A cable goes from an output to an input; the number says how strongly it pulls, -1 to 1.
##
## A wall in a file (walls/*.json) is shorter, and made to be read and changed by hand:
##   {"name": "First wall", "about": "...",
##    "rows": [["notes", "wave", "filter", "level", "out"], ["envelope", "tide"]],
##    "set": {"filter.cutoff": 0.4, "wave2.tune": 0.75},
##    "cables": ["notes.pitch > wave.pitch", "envelope.out > filter.cutoff 50"]}
## A second module of a kind has a 2 after its name. The number after a cable is how
## strongly it pulls, in percent; without one it is as strong as is usual there.

const Synth = preload("res://core/audio/synth.gd")
const Theory = preload("res://core/music/theory.gd")
const Formula = preload("res://core/formula.gd")

const ROWS := 2
const MOST := 48                         # modules on one wall
## The size of things, in units: a column, the title, the row of knobs, a row of sockets.
const COL := 46.0
const TITLE := 19.0
const KNOB_ROW := 52.0
const JACK_ROW := 42.0
const HEIGHT := TITLE + KNOB_ROW + 2.0 * JACK_ROW + 4.0
const GAP := 4.0

## The kinds in the order the sound engine counts them (see native/src/sprocket.h).
const ORDER: PackedStringArray = [
	"out", "notes", "clock", "hits", "steps", "rhythm", "divide", "wave", "noise", "drum", "sample", "listen",
	"filter", "level", "fold", "times", "string", "mouth", "envelope", "tide", "finger", "tilt", "dice", "scale",
	"chord", "slide", "plus", "above", "switch", "echo", "room", "chorus", "grains", "mix", "scope", "code",
]
const MAX_IN := 6
const MAX_OUT := 9
const KNOBS := 4
const DATA := 16
const LIGHTS := MAX_OUT + 2

## For the list of modules: a heading, its color, and who belongs there.
const GROUPS := [
	["Who plays", "when", ["notes", "clock", "steps", "rhythm", "divide", "hits"]],
	["What sounds", "sound", ["wave", "noise", "string", "drum", "sample", "listen"]],
	["What shapes it", "shape", ["level", "filter", "fold", "mouth", "times"]],
	["What moves it", "move", ["envelope", "tide", "finger", "tilt"]],
	["Chance and rules", "rule", ["dice", "scale", "chord", "slide", "plus", "above", "switch"]],
	["Space, and the way out", "space", ["mix", "echo", "room", "chorus", "grains", "scope", "code", "out"]],
]
const TINTS := {
	"when": Color("f6c453"), "sound": Color("ff7a6b"), "shape": Color("5fd6b5"), "move": Color("7cb7ff"),
	"rule": Color("b48cff"), "space": Color("ff9fc8"),
}
## What a cable carries gives it its color.
const CABLES := {"sound": Color("ff6b5c"), "pitch": Color("5fd6b5"), "gate": Color("f6c453"), "slow": Color("7cb7ff")}
const CARRIES := {"sound": "sound", "pitch": "how high a note is", "gate": "when something happens", "slow": "a slow movement"}

const FROM: PackedStringArray = ["Keys", "Track A", "Track B", "Track C", "Track D", "FAM"]
const TAKES: PackedStringArray = ["Newest", "Lowest", "Highest", "Second", "Third"]
const EARS: PackedStringArray = ["Drums", "Track A", "Track B", "Track C", "Track D", "FAM", "Kick", "Keys", "Tape"]
const TIDES: PackedStringArray = ["8 bars", "4 bars", "2 bars", "1 bar", "2 beats", "1 beat", "1/8", "1/16"]
const ECHOES: PackedStringArray = ["1/32", "1/16", "1/8 T", "1/8", "1/8 dot", "1/4", "1/4 dot", "1/2"]
const TURNS: PackedStringArray = ["as it is", "1st up", "two up", "three up"]
const VOWELS: PackedStringArray = ["aah", "eh", "ee", "oh", "ooh"]
## What hangs there in a new project: the oldest wall of all.
const FIRST := {
	"name": "First wall",
	"about": "The keys play a wave. A filter takes the edge off, and every note is a hill",
	"rows": [["notes", "wave", "filter", "level"], ["envelope", "tide", "room", "out"]],
	"set": {"wave.fat": 0.25, "filter.cutoff": 0.42, "filter.reso": 0.25, "envelope.attack": 0.05, "envelope.sustain": 0.5, "tide.speed": 0.8, "room.mix": 0.3, "out.level": 0.95},
	"cables": [
		"notes.pitch > wave.pitch", "wave.saw > filter.in", "filter.low > level.in", "level.out > room.in",
		"room.left > out.left", "room.right > out.right",
		"notes.gate > envelope.gate", "envelope.out > level.by", "envelope.out > filter.cutoff 45", "tide.sine > wave.bend 6",
	],
}
const OWN_CODE := "out = sin(6.283 * phase(hz(a) * (1 + 3 * k1)))"

## Every kind of module.
##   knobs   [id, name, at the start, how it is read (see knob_text)]
##   ins     [id, name, what it is meant for, what it does, how far a full cable pulls]
##   outs    [id, name, what it carries, what it is]
##   cells   three rows of "k0" (a knob), "i0" (an input), "o0" (an output) or ""
##   screen  a picture: what, and its column, row, width and height in cells
const KINDS := {
	"out": {
		"name": "OUT", "group": "space", "cols": 2,
		"short": "to your ears",
		"about": "Where the wall ends and your ears begin. From here the sound goes to the mixer.",
		"knobs": [["level", "Level", 0.8, "pct"]],
		"ins": [["left", "Left", "sound", "the left ear. Both ears, if Right is empty"], ["right", "Right", "sound", "the right ear"]],
		"outs": [],
		"cells": [["k0", ""], ["i0", "i1"], ["", ""]], "screen": [["meter", 0, 2, 2, 1]],
	},
	"notes": {
		"name": "NOTES", "group": "when", "cols": 3,
		"short": "the keys, or a track",
		"about": "What is played on the keys, or on a track of SEQ: which note, and when.",
		"knobs": [["from", "From", 0.0, "from"], ["takes", "Takes", 0.0, "takes"], ["glide", "Glide", 0.0, "glide"]],
		"ins": [],
		"outs": [["pitch", "Pitch", "pitch", "how high the note is"], ["gate", "Gate", "gate", "on for as long as the key is down"],
			["touch", "Touch", "slow", "how hard the key was hit"], ["hit", "Hit", "gate", "a short blip at the start of every note"]],
		"cells": [["k0", "k1", "k2"], ["o0", "o1", ""], ["o2", "o3", ""]], "screen": [["plate", 2, 1, 1, 2]],
	},
	"clock": {
		"name": "CLOCK", "group": "when", "cols": 2,
		"short": "the beat",
		"about": "The beat of the music, as sockets that go on and off. It runs while PLAY is on.",
		"knobs": [["runs", "Runs", 0.0, "runs"]],
		"ins": [],
		"outs": [["bar", "Bar", "gate", "once in every bar"], ["beat", "Beat", "gate", "once in every beat"],
			["eighth", "1/8", "gate", "twice in every beat"], ["sixteenth", "1/16", "gate", "four times in every beat"]],
		"cells": [["k0", ""], ["o0", "o1"], ["o2", "o3"]], "screen": [["beat", 1, 0, 1, 1]],
	},
	"hits": {
		"name": "HITS", "group": "when", "cols": 3,
		"short": "what the drums play",
		"about": "The hits of the drum machine: one socket for every pad, and one for all of them.",
		"knobs": [], "ins": [],
		"outs": [["p0", "Pad 1", "gate", "when this pad is hit"], ["p1", "Pad 2", "gate", "when this pad is hit"], ["p2", "Pad 3", "gate", "when this pad is hit"],
			["p3", "Pad 4", "gate", "when this pad is hit"], ["p4", "Pad 5", "gate", "when this pad is hit"], ["p5", "Pad 6", "gate", "when this pad is hit"],
			["p6", "Pad 7", "gate", "when this pad is hit"], ["p7", "Pad 8", "gate", "when this pad is hit"], ["all", "All", "gate", "when any pad is hit"]],
		"cells": [["o0", "o1", "o2"], ["o3", "o4", "o5"], ["o6", "o7", "o8"]],
	},
	"steps": {
		"name": "STEPS", "group": "when", "cols": 7,
		"short": "eight notes in a row",
		"about": "Eight notes in a row. Every blip at Next goes one step on. Drag the bars, tap the lamps.",
		"knobs": [["length", "Length", 1.0, "eight"], ["range", "Range", 0.5, "octaves"]],
		"ins": [["next", "Next", "gate", "goes one step on"], ["start", "Start", "gate", "goes back to the first step"]],
		"outs": [["pitch", "Pitch", "pitch", "the note of the step, always in the key"], ["gate", "Gate", "gate", "on as long as Next is, if the step's lamp is lit"]],
		"cells": [["", "", "", "", "", "k0", "k1"], ["", "", "", "", "", "i0", "i1"], ["", "", "", "", "", "o0", "o1"]],
		"screen": [["bars", 0, 0, 5, 3]],
	},
	"rhythm": {
		"name": "RHYTHM", "group": "when", "cols": 4,
		"short": "hits, evenly spread",
		"about": "Spreads some hits as evenly as it can over some steps. Half the world's rhythms come out of that.",
		"knobs": [["hits", "Hits", 0.3125, "hits"], ["of", "Of", 7.0 / 15.0, "sixteen"], ["turn", "Turn", 0.0, "turn16"]],
		"ins": [["next", "Next", "gate", "goes one step on"], ["start", "Start", "gate", "goes back to the first step"]],
		"outs": [["hit", "Hit", "gate", "on at every hit"], ["rest", "Rest", "gate", "on at every step that is not a hit"]],
		"cells": [["k0", "k1", "k2", ""], ["i0", "", "", "o0"], ["i1", "", "", "o1"]], "screen": [["ring", 1, 1, 2, 2]],
	},
	"divide": {
		"name": "DIVIDE", "group": "when", "cols": 3,
		"short": "only every second one ...",
		"about": "Lets only every second blip through, every fourth, or as few as you like.",
		"knobs": [["every", "Every", 2.0 / 15.0, "sixteen"]],
		"ins": [["in", "In", "gate", "the blips to count"], ["start", "Start", "gate", "counts from one again"]],
		"outs": [["second", "2nd", "gate", "every second one"], ["fourth", "4th", "gate", "every fourth one"], ["every", "Every", "gate", "as many as the knob says"]],
		"cells": [["k0", "", ""], ["i0", "i1", ""], ["o0", "o1", "o2"]], "screen": [["count", 1, 0, 2, 1]],
	},
	"wave": {
		"name": "WAVE", "group": "sound", "cols": 4,
		"short": "a tone",
		"about": "Goes round and round, hundreds of times a second: a tone. On real walls it is called an oscillator.",
		"knobs": [["tune", "Tune", 0.5, "semi24"], ["fine", "Fine", 0.5, "cents"], ["width", "Width", 0.5, "width"], ["fat", "Fat", 0.0, "pct"]],
		"ins": [["pitch", "Pitch", "pitch", "which note it plays"], ["bend", "Bend", "move", "bends the note up and down", "bend"],
			["bell", "Bell", "sound", "another wave shakes this one: that rings like a bell"], ["width", "Width", "move", "makes the square wave thin or full"],
			["sync", "Sync", "sound", "starts over whenever the other wave does"]],
		"outs": [["sine", "Sine", "sound", "the purest wave, like a whistle"], ["saw", "Saw", "sound", "bright and buzzing"], ["square", "Square", "sound", "hollow, like a clarinet"]],
		"cells": [["k0", "k1", "k2", "k3"], ["i0", "i1", "i2", "i3"], ["i4", "o0", "o1", "o2"]],
	},
	"noise": {
		"name": "NOISE", "group": "sound", "cols": 2,
		"short": "wind, rain, hiss",
		"about": "No note at all: wind, rain, the sea, and the beginning of every snare drum.",
		"knobs": [["crackle", "Crackle", 0.45, "pct"]],
		"ins": [],
		"outs": [["white", "White", "sound", "all heights at once: a hiss"], ["soft", "Soft", "sound", "a deeper hiss, like the sea"], ["crackle", "Crackle", "sound", "single ticks, as from an old record"]],
		"cells": [["k0", ""], ["o0", "o1"], ["o2", ""]], "screen": [["snow", 1, 0, 1, 1]],
	},
	"drum": {
		"name": "DRUM", "group": "sound", "cols": 2,
		"short": "a drum of the kit",
		"about": "Plays a drum of the kit whenever something hits it.",
		"knobs": [["which", "Which", 0.0, "pad"], ["pitch", "Pitch", 0.5, "semi12"]],
		"ins": [["hit", "Hit", "gate", "plays the drum"], ["pitch", "Pitch", "pitch", "makes it higher or lower"]],
		"outs": [["out", "Out", "sound", "the drum"]],
		"cells": [["k0", "k1"], ["i0", "i1"], ["", "o0"]], "screen": [["skin", 0, 2, 1, 1]],
	},
	"sample": {
		"name": "SAMPLE", "group": "sound", "cols": 3,
		"short": "your recordings",
		"about": "Plays the recording of one of your eight sounds (see MENU, Sampler), or a piece of it.",
		"knobs": [["which", "Which", 1.0, "slot"], ["start", "Start", 0.0, "pct"], ["length", "Length", 1.0, "pct"]],
		"ins": [["hit", "Hit", "gate", "plays it"], ["pitch", "Pitch", "pitch", "faster and higher, or slower and lower"], ["start", "Start", "move", "where it begins"]],
		"outs": [["out", "Out", "sound", "the recording"]],
		"cells": [["k0", "k1", "k2"], ["i0", "i1", "i2"], ["", "", "o0"]], "screen": [["take", 0, 2, 2, 1]],
	},
	"listen": {
		"name": "LISTEN", "group": "sound", "cols": 3,
		"short": "other parts, the tape",
		"about": "Brings the sound of another part of the studio onto the wall: the drums, a track, the tape.",
		"knobs": [["what", "To", 0.0, "ears"], ["direct", "Direct", 1.0, "direct"]],
		"ins": [],
		"outs": [["sound", "Sound", "sound", "what it hears"], ["loud", "Loud", "slow", "how loud it is right now"], ["hit", "Hit", "gate", "a blip whenever it suddenly gets louder"]],
		"cells": [["k0", "k1", ""], ["", "", ""], ["o0", "o1", "o2"]], "screen": [["ear", 0, 1, 3, 1]],
	},
	"filter": {
		"name": "FILTER", "group": "shape", "cols": 3,
		"short": "takes highs or lows away",
		"about": "Takes away from a sound: the high part, the low part, or all but a slice in the middle.",
		"knobs": [["cutoff", "Cutoff", 0.6, "hz"], ["reso", "Reso", 0.1, "pct"], ["drive", "Drive", 0.0, "pct"]],
		"ins": [["in", "In", "sound", "the sound"], ["cutoff", "Cutoff", "move", "moves the place where it cuts", 5.0], ["reso", "Reso", "move", "makes the edge whistle"]],
		"outs": [["low", "Low", "sound", "what lies below the cutoff"], ["band", "Band", "sound", "only what lies around it"], ["high", "High", "sound", "what lies above it"]],
		"cells": [["k0", "k1", "k2"], ["i0", "i1", "i2"], ["o0", "o1", "o2"]],
	},
	"level": {
		"name": "LEVEL", "group": "shape", "cols": 2,
		"short": "a door for sound",
		"about": "A door for sound. Whatever is plugged into By opens and closes it. On real walls: a VCA.",
		"knobs": [["level", "Level", 0.8, "pct"]],
		"ins": [["in", "In", "sound", "the sound"], ["by", "By", "move", "how far the door is open"]],
		"outs": [["out", "Out", "sound", "what gets through"]],
		"cells": [["k0", ""], ["i0", "i1"], ["", "o0"]], "screen": [["door", 1, 0, 1, 1]],
	},
	"fold": {
		"name": "FOLD", "group": "shape", "cols": 2,
		"short": "makes plain waves rich",
		"about": "Folds the tops of a wave back down. Plain waves become rich, rich ones become wild.",
		"knobs": [["fold", "Fold", 0.3, "pct"], ["tilt", "Tilt", 0.5, "both"]],
		"ins": [["in", "In", "sound", "the sound, best a plain one"], ["fold", "Fold", "move", "how much it is folded"]],
		"outs": [["out", "Out", "sound", "the folded wave"]],
		"cells": [["k0", "k1"], ["i0", "i1"], ["", "o0"]],
	},
	"times": {
		"name": "TIMES", "group": "shape", "cols": 2,
		"short": "clangs and robots",
		"about": "One times the other. Two tones make clangs and robots this way. On real walls: a ring modulator.",
		"knobs": [],
		"ins": [["one", "One", "sound", "one of the two"], ["two", "Two", "sound", "and the other"]],
		"outs": [["out", "Out", "sound", "one times the other"]],
		"cells": [["", ""], ["i0", "i1"], ["", "o0"]], "screen": [["times", 0, 0, 2, 1]],
	},
	"string": {
		"name": "STRING", "group": "sound", "cols": 3,
		"short": "plucked or rubbed",
		"about": "A string that rings when something hits it. A gate plucks it, any sound can rub it.",
		"knobs": [["ring", "Ring", 0.6, "ring"], ["bright", "Bright", 0.7, "pct"], ["tune", "Tune", 0.5, "semi12"]],
		"ins": [["in", "In", "gate", "plucks or rubs it"], ["pitch", "Pitch", "pitch", "which note it plays"]],
		"outs": [["out", "Out", "sound", "the string"]],
		"cells": [["k0", "k1", "k2"], ["i0", "i1", ""], ["", "", "o0"]], "screen": [["string", 0, 2, 2, 1]],
	},
	"mouth": {
		"name": "MOUTH", "group": "shape", "cols": 2,
		"short": "aah, eh, ee, oh, ooh",
		"about": "Makes a buzzing sound speak: aah, eh, ee, oh, ooh.",
		"knobs": [["vowel", "Vowel", 0.0, "vowel"], ["size", "Size", 0.5, "both"]],
		"ins": [["in", "In", "sound", "the voice, best a saw"], ["vowel", "Vowel", "move", "moves the lips"]],
		"outs": [["out", "Out", "sound", "what it says"]],
		"cells": [["k0", "k1"], ["i0", "i1"], ["", "o0"]], "screen": [["lips", 0, 2, 1, 1]],
	},
	"envelope": {
		"name": "ENVELOPE", "group": "move", "cols": 4,
		"short": "a hill for every note",
		"about": "A hill for every note: up, a little down, waiting there, and down again when the key goes up.",
		"knobs": [["attack", "Attack", 0.1, "attack"], ["decay", "Decay", 0.5, "decay"], ["sustain", "Sustain", 0.6, "pct"], ["release", "Release", 0.35, "release"]],
		"ins": [["gate", "Gate", "gate", "goes up when it comes on, and down when it goes off"], ["hit", "Hit", "gate", "once up and down, however short the blip"]],
		"outs": [["out", "Out", "slow", "the hill"], ["turned", "Turned", "slow", "the same upside down: a valley"]],
		"cells": [["k0", "k1", "k2", "k3"], ["i0", "", "", "o0"], ["i1", "", "", "o1"]], "screen": [["hill", 1, 1, 2, 2]],
	},
	"tide": {
		"name": "TIDE", "group": "move", "cols": 3,
		"short": "a slow wave",
		"about": "A wave too slow to hear. It is there to move other things. On real walls: an LFO.",
		"knobs": [["speed", "Speed", 0.6, "tide"], ["intime", "In time", 0.0, "onoff"]],
		"ins": [["speed", "Speed", "move", "faster or slower", 4.0], ["again", "Again", "gate", "starts the wave from its beginning"]],
		"outs": [["sine", "Sine", "slow", "round, up and down"], ["ramp", "Ramp", "slow", "slowly up and at once down"], ["square", "Square", "slow", "up, or down, nothing between"]],
		"cells": [["k0", "k1", ""], ["i0", "i1", ""], ["o0", "o1", "o2"]], "screen": [["tide", 2, 0, 1, 2]],
	},
	"finger": {
		"name": "FINGER", "group": "move", "cols": 4,
		"short": "a field to touch",
		"about": "A field for your finger. Where it is moves whatever you plug in.",
		"knobs": [], "ins": [],
		"outs": [["across", "Across", "slow", "how far to the right"], ["up", "Up", "slow", "how far up"], ["touch", "Touch", "gate", "on while a finger is there"]],
		"cells": [["", "", "", "o0"], ["", "", "", "o1"], ["", "", "", "o2"]], "screen": [["field", 0, 0, 3, 3]],
	},
	"tilt": {
		"name": "TILT", "group": "move", "cols": 3,
		"short": "how you hold the phone",
		"about": "How you hold the phone. Tilt it, and whatever is plugged in follows.",
		"knobs": [], "ins": [],
		"outs": [["across", "Across", "slow", "tilted to the left or to the right"], ["up", "Up", "slow", "tilted towards you or away"], ["shake", "Shake", "slow", "how much you are shaking it"]],
		"cells": [["", "", ""], ["", "", ""], ["o0", "o1", "o2"]], "screen": [["bubble", 0, 0, 3, 2]],
	},
	"dice": {
		"name": "DICE", "group": "rule", "cols": 3,
		"short": "numbers by chance",
		"about": "Throws a number at every blip and keeps it until the next. Repeat makes it remember its last eight.",
		"knobs": [["range", "Range", 0.6, "pct"], ["repeat", "Repeat", 0.0, "pct"], ["chance", "Chance", 0.5, "pct"]],
		"ins": [["next", "Next", "gate", "throws again"], ["in", "In", "move", "takes this at that moment instead of throwing"]],
		"outs": [["value", "Value", "slow", "the number, until the next throw"], ["smooth", "Smooth", "slow", "the same, gliding from one to the next"], ["coin", "Coin", "gate", "lets a blip through by chance"]],
		"cells": [["k0", "k1", "k2"], ["i0", "i1", ""], ["o0", "o1", "o2"]], "screen": [["die", 2, 1, 1, 1]],
	},
	"scale": {
		"name": "SCALE", "group": "rule", "cols": 2,
		"short": "to the nearest note",
		"about": "Moves whatever comes in to the nearest note of the key. Nothing can sound wrong after it.",
		"knobs": [["shift", "Shift", 0.5, "shift"]],
		"ins": [["in", "In", "pitch", "any number, any movement"]],
		"outs": [["out", "Out", "pitch", "the nearest note"], ["new", "New", "gate", "a blip whenever the note changes"]],
		"cells": [["k0", ""], ["i0", ""], ["o0", "o1"]], "screen": [["note", 1, 0, 1, 2]],
	},
	"chord": {
		"name": "CHORD", "group": "rule", "cols": 4,
		"short": "one note in, a chord out",
		"about": "One note in, a whole chord out, always one that belongs to the key. Plug each into a WAVE of its own.",
		"knobs": [["turn", "Turn", 0.0, "inversion"], ["open", "Open", 0.0, "onoff"]],
		"ins": [["pitch", "Pitch", "pitch", "the lowest note of the chord"]],
		"outs": [["one", "One", "pitch", "the note itself"], ["three", "Three", "pitch", "the third note of the chord's ladder: happy or sad"], ["five", "Five", "pitch", "the fifth, which makes it firm"], ["seven", "Seven", "pitch", "the seventh, which makes it dream"]],
		"cells": [["k0", "k1", "", ""], ["i0", "", "", ""], ["o0", "o1", "o2", "o3"]], "screen": [["chord", 2, 0, 2, 2]],
	},
	"slide": {
		"name": "SLIDE", "group": "rule", "cols": 2,
		"short": "nothing may jump",
		"about": "Lets nothing jump: whatever comes in gets there in its own time.",
		"knobs": [["up", "Up", 0.4, "slide"], ["down", "Down", 0.4, "slide"]],
		"ins": [["in", "In", "pitch", "something that jumps"]],
		"outs": [["out", "Out", "slow", "the same, gliding"]],
		"cells": [["k0", "k1"], ["i0", ""], ["", "o0"]], "screen": [["ramp", 0, 2, 1, 1]],
	},
	"plus": {
		"name": "PLUS", "group": "rule", "cols": 2,
		"short": "adds, moves, turns over",
		"about": "Adds two things up, then makes them bigger or smaller, and moves them up or down.",
		"knobs": [["times", "Times", 0.75, "times"], ["plus", "Plus", 0.5, "plus"]],
		"ins": [["one", "One", "pitch", "one thing"], ["two", "Two", "pitch", "and another"]],
		"outs": [["out", "Out", "slow", "both together"]],
		"cells": [["k0", "k1"], ["i0", "i1"], ["", "o0"]],
	},
	"above": {
		"name": "ABOVE", "group": "rule", "cols": 2,
		"short": "a wave becomes a rhythm",
		"about": "On while something is above the line. So a wave becomes a rhythm.",
		"knobs": [["line", "Line", 0.5, "plus"]],
		"ins": [["in", "In", "move", "what it watches"], ["line", "Line", "move", "moves the line"]],
		"outs": [["above", "Above", "gate", "on while it is higher than the line"], ["below", "Below", "gate", "on while it is lower"]],
		"cells": [["k0", ""], ["i0", "i1"], ["o0", "o1"]], "screen": [["line", 1, 0, 1, 1]],
	},
	"switch": {
		"name": "SWITCH", "group": "rule", "cols": 3,
		"short": "one guest at a time",
		"about": "Lets one of its guests speak at a time. Every blip at Next calls the next one.",
		"knobs": [["ways", "Ways", 1.0, "ways"]],
		"ins": [["next", "Next", "gate", "on to the next guest"], ["one", "One", "move", "the first guest"], ["two", "Two", "move", "the second"], ["three", "Three", "move", "the third"], ["four", "Four", "move", "the fourth"]],
		"outs": [["out", "Out", "slow", "whoever may speak"]],
		"cells": [["k0", "", ""], ["i0", "i1", "i2"], ["i3", "i4", "o0"]], "screen": [["points", 1, 0, 2, 1]],
	},
	"echo": {
		"name": "ECHO", "group": "space", "cols": 3,
		"short": "says it again",
		"about": "Says everything again, in time with the music. Very short ones make tubes and whirls.",
		"knobs": [["time", "Time", 0.7, "echo"], ["again", "Again", 0.45, "pct"], ["mix", "Mix", 0.4, "pct"]],
		"ins": [["in", "In", "sound", "the sound"], ["time", "Time", "move", "stretches the time, like a slowing tape"]],
		"outs": [["out", "Out", "sound", "the sound with its echo"], ["echo", "Echo", "sound", "only the echo"]],
		"cells": [["k0", "k1", "k2"], ["i0", "i1", ""], ["", "o0", "o1"]], "screen": [["fading", 2, 1, 1, 1]],
	},
	"room": {
		"name": "ROOM", "group": "space", "cols": 3,
		"short": "cupboard to cathedral",
		"about": "A place for the sound to be in, from a cupboard to a cathedral.",
		"knobs": [["size", "Size", 0.5, "room"], ["bright", "Bright", 0.6, "pct"], ["mix", "Mix", 0.35, "pct"]],
		"ins": [["in", "In", "sound", "the sound"]],
		"outs": [["left", "Left", "sound", "for the left ear"], ["right", "Right", "sound", "for the right ear"]],
		"cells": [["k0", "k1", "k2"], ["i0", "", ""], ["", "o0", "o1"]], "screen": [["hall", 1, 1, 2, 1]],
	},
	"chorus": {
		"name": "CHORUS", "group": "space", "cols": 3,
		"short": "one becomes many",
		"about": "Two copies that are never quite in tune: one voice becomes many, and wide.",
		"knobs": [["speed", "Speed", 0.35, "pct"], ["depth", "Depth", 0.5, "pct"], ["mix", "Mix", 0.6, "pct"]],
		"ins": [["in", "In", "sound", "the sound"]],
		"outs": [["left", "Left", "sound", "for the left ear"], ["right", "Right", "sound", "for the right ear"]],
		"cells": [["k0", "k1", "k2"], ["i0", "", ""], ["", "o0", "o1"]], "screen": [["crowd", 1, 1, 2, 1]],
	},
	"grains": {
		"name": "GRAINS", "group": "space", "cols": 4,
		"short": "crumbs, and frozen time",
		"about": "Cuts the sound into crumbs and strews them about. Freeze holds the last moment for ever.",
		"knobs": [["size", "Size", 0.55, "grain"], ["crowd", "Crowd", 0.55, "crowd"], ["pitch", "Pitch", 0.5, "semi12"], ["scatter", "Scatter", 0.3, "pct"]],
		"ins": [["in", "In", "sound", "the sound"], ["freeze", "Freeze", "gate", "while it is on, nothing new comes in"], ["pitch", "Pitch", "pitch", "higher or lower crumbs"]],
		"outs": [["left", "Left", "sound", "for the left ear"], ["right", "Right", "sound", "for the right ear"]],
		"cells": [["k0", "k1", "k2", "k3"], ["i0", "i1", "i2", ""], ["", "", "o0", "o1"]], "screen": [["crumbs", 0, 2, 2, 1]],
	},
	"mix": {
		"name": "MIX", "group": "space", "cols": 4,
		"short": "four in, one out",
		"about": "Four in, one out.",
		"knobs": [["one", "One", 0.8, "pct"], ["two", "Two", 0.8, "pct"], ["three", "Three", 0.8, "pct"], ["four", "Four", 0.8, "pct"]],
		"ins": [["one", "One", "sound", "the first"], ["two", "Two", "sound", "the second"], ["three", "Three", "sound", "the third"], ["four", "Four", "sound", "the fourth"]],
		"outs": [["out", "Out", "sound", "all of them together"]],
		"cells": [["k0", "k1", "k2", "k3"], ["i0", "i1", "i2", "i3"], ["", "", "", "o0"]], "screen": [["join", 0, 2, 3, 1]],
	},
	"scope": {
		"name": "SCOPE", "group": "space", "cols": 6,
		"short": "shows what is in a cable",
		"about": "Shows what runs through a cable. Plug anything in and look.",
		"knobs": [["time", "Time", 0.2, "scope"]],
		"ins": [["one", "One", "move", "drawn in red"], ["two", "Two", "move", "drawn in blue"]],
		"outs": [],
		"cells": [["", "", "", "", "", "k0"], ["", "", "", "", "", "i0"], ["", "", "", "", "", "i1"]], "screen": [["scope", 0, 0, 5, 3]],
	},
	"code": {
		"name": "CODE", "group": "space", "cols": 6,
		"short": "write one yourself",
		"about": "A module you write yourself, as a formula. Tap the formula to change it.",
		"knobs": [["k1", "k1", 0.5, "pct"], ["k2", "k2", 0.5, "pct"], ["k3", "k3", 0.5, "pct"]],
		"ins": [["a", "a", "move", "called a in the formula"], ["b", "b", "move", "called b in the formula"], ["c", "c", "move", "called c in the formula"]],
		"outs": [["out", "out", "sound", "what the formula calls out"], ["out2", "out2", "sound", "what the formula calls out2"], ["out3", "out3", "sound", "what the formula calls out3"]],
		"cells": [["", "", "", "", "", ""], ["k0", "k1", "k2", "i0", "i1", "i2"], ["", "", "", "o0", "o1", "o2"]], "screen": [["formula", 0, 0, 6, 1], ["verdict", 0, 2, 3, 1]],
	},
}


# ------------------------------------------------------------- looking things up

static func info(kind: String) -> Dictionary:
	return KINDS.get(kind, {})


## "wave2" is a WAVE.
static func kind_of(id: String) -> String:
	return id.rstrip("0123456789")


## What stands on the module: "WAVE", "WAVE 2".
static func title(m: Dictionary) -> String:
	var id := String(m["id"])
	var number := id.trim_prefix(String(m["kind"]))
	return String(KINDS[m["kind"]]["name"]) + (" " + number if number != "" else "")


static func find(wall: Dictionary, id: String) -> Dictionary:
	for m: Dictionary in wall["mods"]:
		if m["id"] == id:
			return m
	return {}


static func index_of(wall: Dictionary, id: String) -> int:
	for i in (wall["mods"] as Array).size():
		if wall["mods"][i]["id"] == id:
			return i
	return -1


## Where in a list of knobs, inputs or outputs one is, by its name. -1 if there is none.
static func place_in(kind: String, what: String, id: String) -> int:
	var list: Array = info(kind).get(what, [])
	for i in list.size():
		if list[i][0] == id:
			return i
	return -1


static func cable_into(wall: Dictionary, id: String, input: String) -> Array:
	for c: Array in wall["cables"]:
		if c[2] == id and c[3] == input:
			return c
	return []


static func cables_from(wall: Dictionary, id: String, output: String = "") -> Array:
	return (wall["cables"] as Array).filter(func(c: Array) -> bool: return c[0] == id and (output == "" or c[1] == output))


## What a cable from this output carries: "sound", "pitch", "gate" or "slow".
static func carries(wall: Dictionary, id: String, output: String) -> String:
	var kind := kind_of(id)
	var i := place_in(kind, "outs", output)
	if i < 0:
		return "sound"
	# what only passes things on carries what it is given
	var through: Array = {"slide": ["in"], "plus": ["one", "two"], "switch": ["one", "two", "three", "four"], "level": ["in"], "mix": ["one", "two", "three", "four"]}.get(kind, [])
	var seen: Array = [id]
	while not through.is_empty():
		var c: Array = []
		for input: String in through:
			c = cable_into(wall, id, input)
			if not c.is_empty():
				break
		if c.is_empty() or seen.has(c[0]):
			break
		id = c[0]
		seen.append(id)
		kind = kind_of(id)
		i = place_in(kind, "outs", c[1])
		if i < 0:
			return "sound"
		through = {"slide": ["in"], "plus": ["one", "two"], "switch": ["one", "two", "three", "four"], "level": ["in"], "mix": ["one", "two", "three", "four"]}.get(kind, [])
	return String(KINDS[kind]["outs"][i][2])


# ---------------------------------------------------------------- changing it

static func empty() -> Dictionary:
	var wall := {"on": false, "name": "Empty wall", "mods": [], "cables": []}
	add(wall, "out", 0)
	return wall


## The wall of a new project.
static func starter() -> Dictionary:
	return from_file(FIRST)


static func fresh(kind: String, id: String, n: int, row: int) -> Dictionary:
	var k: Array = []
	for knob: Array in KINDS[kind]["knobs"]:
		k.append(knob[2])
	var m := {"id": id, "kind": kind, "n": n, "row": row, "k": k}
	if kind == "steps":
		m["d"] = [0.0, 0.28, 0.5, 0.28, 0.64, 0.5, 0.78, 0.5, 1, 1, 1, 1, 1, 1, 1, 1]
	elif kind == "code":
		m["text"] = OWN_CODE
	return m


static func free_id(wall: Dictionary, kind: String) -> String:
	if index_of(wall, kind) < 0:
		return kind
	var i := 2
	while index_of(wall, kind + str(i)) >= 0:
		i += 1
	return kind + str(i)


## Put a module up, at a place in its row (-1: at the end). Returns what it is called, or "".
static func add(wall: Dictionary, kind: String, row: int, at: int = -1, id: String = "") -> String:
	if not KINDS.has(kind) or (wall["mods"] as Array).size() >= MOST or (kind == "out" and index_of(wall, "out") >= 0):
		return ""
	if id == "" or index_of(wall, id) >= 0:
		id = free_id(wall, kind)
	var n := 0
	for m: Dictionary in wall["mods"]:
		n = maxi(n, int(m["n"]))
	_insert(wall, fresh(kind, id, n + 1, clampi(row, 0, ROWS - 1)), at)
	return id


static func _insert(wall: Dictionary, m: Dictionary, at: int) -> void:
	var mods: Array = wall["mods"]
	var q := 0
	for i in mods.size():
		if int(mods[i]["row"]) == int(m["row"]):
			if q == at:
				mods.insert(i, m)
				return
			q += 1
	mods.append(m)


static func remove(wall: Dictionary, id: String) -> void:
	var i := index_of(wall, id)
	if i < 0 or id == "out":
		return
	(wall["mods"] as Array).remove_at(i)
	wall["cables"] = (wall["cables"] as Array).filter(func(c: Array) -> bool: return c[0] != id and c[2] != id)


## Another place: row, and how many modules of that row stand to its left.
static func move(wall: Dictionary, id: String, row: int, at: int) -> void:
	var i := index_of(wall, id)
	if i < 0:
		return
	var m: Dictionary = (wall["mods"] as Array).pop_at(i)
	m["row"] = clampi(row, 0, ROWS - 1)
	_insert(wall, m, at)


static func plug(wall: Dictionary, from: String, output: String, to: String, input: String, amount: float = 9.0) -> bool:
	if place_in(kind_of(from), "outs", output) < 0 or place_in(kind_of(to), "ins", input) < 0 or index_of(wall, from) < 0 or index_of(wall, to) < 0:
		return false
	unplug(wall, to, input)
	(wall["cables"] as Array).append([from, output, to, input, clampf(amount, -1.0, 1.0) if absf(amount) <= 1.0 else usual(wall, from, output, to, input)])
	return true


static func unplug(wall: Dictionary, to: String, input: String) -> void:
	wall["cables"] = (wall["cables"] as Array).filter(func(c: Array) -> bool: return c[2] != to or c[3] != input)


## How strongly a cable pulls when it has just been plugged in.
static func usual(wall: Dictionary, from: String, output: String, to: String, input: String) -> float:
	var what := carries(wall, from, output)
	var into := "%s.%s" % [kind_of(to), input]
	match into:
		"wave.pitch", "level.by", "string.pitch": return 1.0
		"wave.bend": return 1.0 if what == "pitch" else (0.5 if kind_of(from) in ["envelope", "finger", "dice"] else 0.12)
		"wave.bell": return 0.4
		"wave.width": return 0.6
		"filter.cutoff": return 1.0 if what == "pitch" else 0.5
		"filter.reso", "fold.fold": return 0.4
		"echo.time": return 0.1 if what != "gate" else 0.5
		"tide.speed": return 0.4
	return 1.0


## What the engine multiplies with: some inputs count in octaves, and some are gentle at first.
static func pull(wall: Dictionary, c: Array) -> float:
	var ins: Array = KINDS[kind_of(c[2])]["ins"]
	var i := place_in(kind_of(c[2]), "ins", c[3])
	var a := float(c[4])
	if i < 0 or ins[i].size() < 5:
		return a
	if carries(wall, c[0], c[1]) == "pitch":      # a note moves it by as much as it moves itself
		return a
	if ins[i][4] is String:
		return 4.0 * a * absf(a)
	return a * float(ins[i][4])


# ------------------------------------------------------------- for the engine

## The wall as numbers (PUT_WALL, see set_make() in native/src/wall.c).
static func pack(wall: Dictionary) -> PackedFloat32Array:
	var mods: Array = wall["mods"]
	var out := PackedFloat32Array([mods.size()])
	var at := {}
	for i in mods.size():
		at[mods[i]["id"]] = i
	for m: Dictionary in mods:
		var kind: String = m["kind"]
		out.append(float(m["n"]))
		out.append(float(ORDER.find(kind)))
		for i in KNOBS:
			out.append(float(m["k"][i]) if i < (m["k"] as Array).size() else 0.0)
		var d: Array = m.get("d", [])
		for i in DATA:
			out.append(float(d[i]) if i < d.size() else 0.0)
		var ins: Array = KINDS[kind]["ins"]
		for i in MAX_IN:
			var c: Array = cable_into(wall, m["id"], ins[i][0]) if i < ins.size() else []
			if c.is_empty() or not at.has(c[0]):
				out.append_array(PackedFloat32Array([-1, 0]))
			else:
				out.append(float(int(at[c[0]]) * 16 + place_in(kind_of(c[0]), "outs", c[1])))
				out.append(pull(wall, c))
		var code := PackedFloat32Array()
		if kind == "code":
			code = Formula.compile(String(m.get("text", "")))["code"]
		@warning_ignore("integer_division")
		out.append(float(code.size() / 2))
		out.append_array(code)
	return out


# ---------------------------------------------------------------- where it is

static func width_of(kind: String) -> float:
	return float(KINDS[kind]["cols"]) * COL + 4.0


## Where every module stands, in units: id -> Rect2.
static func places(wall: Dictionary) -> Dictionary:
	var out := {}
	var x: Array[float] = []
	x.resize(ROWS)
	x.fill(0.0)
	for m: Dictionary in wall["mods"]:
		var r := int(m["row"])
		var w := width_of(m["kind"])
		out[m["id"]] = Rect2(x[r], r * (HEIGHT + GAP), w, HEIGHT)
		x[r] += w + GAP
	return out


static func extent(wall: Dictionary) -> Vector2:
	var out := Vector2(0, ROWS * HEIGHT + (ROWS - 1) * GAP)
	for r: Rect2 in places(wall).values():
		out.x = maxf(out.x, r.end.x)
	return out


## The field of a cell within its module.
static func cell(col: int, row: int, w: int = 1, h: int = 1) -> Rect2:
	var tops: Array[float] = [TITLE, TITLE + KNOB_ROW, TITLE + KNOB_ROW + JACK_ROW, TITLE + KNOB_ROW + 2.0 * JACK_ROW]
	return Rect2(2.0 + col * COL, tops[row], w * COL, tops[row + h] - tops[row])


## Every knob and socket of a kind: [["k", 0, Rect2], ["i", 1, Rect2], ...].
static var _cells: Dictionary = {}
static func cells(kind: String) -> Array:
	if not _cells.has(kind):
		var out: Array = []
		var rows: Array = KINDS[kind]["cells"]
		for row in rows.size():
			for col in rows[row].size():
				var what: String = rows[row][col]
				if what != "":
					out.append([what[0], what.substr(1).to_int(), cell(col, row)])
		_cells[kind] = out
	return _cells[kind]


# ------------------------------------------------------------------ in words

## Knobs with only a few positions.
static func knob_steps(m: Dictionary, i: int) -> int:
	match String(KINDS[m["kind"]]["knobs"][i][3]):
		"from": return FROM.size()
		"takes": return TAKES.size()
		"runs", "onoff", "direct": return 2
		"eight", "pad", "slot": return 8
		"octaves", "ways": return 3
		"hits": return 17
		"sixteen", "turn16": return 16
		"semi24": return 49
		"semi12": return 25
		"ears": return EARS.size()
		"shift": return 15
		"inversion": return 4
		"tide": return TIDES.size() if float(m["k"][1]) > 0.5 else 0
	return 0


static func secs(t: float) -> String:
	return "%d ms" % roundi(t * 1000.0) if t < 1.0 else "%.1f s" % t


static func _pick(v: float, list: PackedStringArray) -> String:
	return list[clampi(int(v * list.size()), 0, list.size() - 1)]


static func _half_steps(v: int) -> String:
	return ("+%d" % v if v > 0 else str(v)) + " st"


## Where a knob is set, in words.
static func knob_text(m: Dictionary, i: int) -> String:
	var v := float(m["k"][i])
	match String(KINDS[m["kind"]]["knobs"][i][3]):
		"from": return _pick(v, FROM)
		"takes": return _pick(v, TAKES)
		"ears": return _pick(v, EARS)
		"runs": return "always" if v > 0.5 else "with PLAY"
		"onoff": return "on" if v > 0.5 else "off"
		"direct": return "heard too" if v > 0.5 else "only here"
		"glide": return "off" if v < 0.01 else secs(Synth.knob_time(v, 0.01, 1.5))
		"slide": return "off" if v < 0.01 else secs(Synth.knob_time(v, 0.005, 4.0))
		"eight": return str(1 + clampi(int(v * 8.0), 0, 7))
		"sixteen": return str(1 + clampi(int(v * 16.0), 0, 15))
		"turn16": return str(clampi(int(v * 16.0), 0, 15))
		"hits": return str(roundi(v * 16.0))
		"octaves": return ["1 octave", "2 octaves", "3 octaves"][clampi(int(v * 3.0), 0, 2)]
		"ways": return str(2 + clampi(int(v * 3.0), 0, 2))
		"semi24": return _half_steps(roundi(v * 48.0) - 24)
		"semi12": return _half_steps(roundi(v * 24.0) - 12)
		"cents": return "%+d cents" % roundi((v - 0.5) * 200.0)
		"width": return "%d%%" % roundi(50.0 + (v - 0.5) * 94.0)
		"both": return "%+d" % roundi((v - 0.5) * 200.0)
		"hz":
			var hz := 40.0 * pow(2.0, v * 9.0)
			return "%d Hz" % int(hz) if hz < 1000.0 else "%.1f kHz" % (hz / 1000.0)
		"attack": return secs(Synth.knob_time(v, 0.002, 3.0))
		"decay": return secs(Synth.knob_time(v, 0.02, 5.0))
		"release": return secs(Synth.knob_time(v, 0.02, 6.0))
		"ring": return secs(0.12 * pow(100.0, v))
		"vowel": return VOWELS[clampi(roundi(v * 4.0), 0, 4)]
		"pad": return "pad %d" % (1 + clampi(int(v * 8.0), 0, 7))
		"slot": return "sound %d" % (1 + clampi(int(v * 8.0), 0, 7))
		"tide":
			if float(m["k"][1]) > 0.5:
				return _pick(v, TIDES)
			var hz := 0.02 * pow(2.0, v * 10.0)
			return "%.1f a second" % hz if hz >= 1.0 else "%.1f s long" % (1.0 / hz)
		"echo":
			if v < 0.35:
				return secs(0.001 * pow(60.0, v / 0.35)) if v > 0.05 else "%.1f ms" % pow(60.0, v / 0.35)
			return _pick((v - 0.35) / 0.65, ECHOES)
		"room": return secs(0.3 * pow(45.0, v))
		"grain": return secs(0.012 * pow(40.0, v))
		"crowd": return "%d a second" % roundi(2.0 * pow(40.0, v))
		"scope": return secs(0.004 * pow(1500.0, v))
		"shift":
			var s := roundi(v * 14.0) - 7
			return "%+d steps" % s if s != 0 else "0"
		"inversion": return _pick(v, TURNS)
		"times": return "x %.2f" % (v * 4.0 - 2.0)
		"plus": return "%+.2f" % (v * 2.0 - 1.0)
	return str(roundi(v * 100.0))


## The note of a step in STEPS, the same sum as in the engine: 0 to 1 over so many octaves of the key's scale.
static func step_note(height: float, octaves: int, key: int, scale: String) -> int:
	var notes := Theory.scale_intervals(scale)
	var up := int(clampf(height, 0.0, 1.0) * octaves * notes.size() + 0.5)
	@warning_ignore("integer_division")
	return 48 + key + 12 * (up / notes.size()) + int(notes[up % notes.size()])


## The notes of a scale as bits, for the engine.
static func mask(scale: String) -> int:
	var bits := 0
	for n in Theory.scale_intervals(scale):
		bits |= 1 << (int(n) % 12)
	return bits


# ------------------------------------------------------------- reading, writing

## A wall with everything there and in range, from a project or a file. What makes no sense is left out.
static func repair(v) -> Dictionary:
	if not (v is Dictionary):
		return empty()
	if v.has("rows"):
		return from_file(v)
	var wall := {"on": bool(v.get("on", false)), "name": String(v.get("name", "")), "mods": [], "cables": []}
	var numbers := {}
	for m in v.get("mods", []) if v.get("mods") is Array else []:
		if not (m is Dictionary):
			continue
		var kind := String(m.get("kind", ""))
		var id := String(m.get("id", ""))
		if not KINDS.has(kind) or kind_of(id) != kind or index_of(wall, id) >= 0 or (wall["mods"] as Array).size() >= MOST:
			continue
		var n := int(m.get("n", 0))
		while n <= 0 or numbers.has(n):
			n += 1
		numbers[n] = true
		var good := fresh(kind, id, n, clampi(int(m.get("row", 0)), 0, ROWS - 1))
		_fill(good, "k", m.get("k"), 0.0)
		if good.has("d"):
			_fill(good, "d", m.get("d"), 0.0)
		if good.has("text") and m.get("text") is String:
			good["text"] = String(m["text"]).left(600)
		wall["mods"].append(good)
	if index_of(wall, "out") < 0:
		add(wall, "out", 0)
	for c in v.get("cables", []) if v.get("cables") is Array else []:
		if c is Array and c.size() >= 5 and (c[4] is float or c[4] is int):
			plug(wall, String(c[0]), String(c[1]), String(c[2]), String(c[3]), clampf(float(c[4]), -1.0, 1.0))
	return wall


static func _fill(m: Dictionary, what: String, from, low: float) -> void:
	if from is Array:
		for i in mini((m[what] as Array).size(), from.size()):
			if from[i] is float or from[i] is int or from[i] is bool:
				m[what][i] = clampf(float(from[i]), low, 1.0)


## A wall from a file, as described at the top. `complaints` collects what could not be understood.
static func from_file(f: Dictionary, complaints: Array = []) -> Dictionary:
	var wall := {"on": bool(f.get("on", false)), "name": String(f.get("name", "Wall")), "mods": [], "cables": []}
	var rows: Array = f.get("rows", []) if f.get("rows") is Array else []
	for r in mini(rows.size(), ROWS):
		for id in rows[r] if rows[r] is Array else []:
			if add(wall, kind_of(String(id)), r, -1, String(id)) != String(id):
				complaints.append("There is no module called \"%s\", or it is there twice." % id)
	if index_of(wall, "out") < 0:
		add(wall, "out", 0)
	var set_to: Dictionary = f.get("set", {}) if f.get("set") is Dictionary else {}
	for key: String in set_to:
		if not tune(wall, key, set_to[key]):
			complaints.append("\"%s\" is not something to set." % key)
	for line in f.get("cables", []) if f.get("cables") is Array else []:
		var c := read_cable(String(line))
		if c.is_empty() or not plug(wall, c[0], c[1], c[2], c[3], c[4]):
			complaints.append("The cable \"%s\" goes nowhere." % line)
	return wall


## Set one thing by its name: "filter.cutoff" to 0.4, "steps.lamps" to "x.x.xxx."
static func tune(wall: Dictionary, key: String, v) -> bool:
	var id := key.get_slice(".", 0)
	var what := key.get_slice(".", 1)
	var m := find(wall, id)
	var i := place_in(kind_of(id), "knobs", what) if not m.is_empty() else -1
	if i >= 0 and (v is float or v is int):
		m["k"][i] = clampf(float(v), 0.0, 1.0)
	elif what == "bars" and v is Array and m.has("d"):
		for s in mini(8, v.size()):
			m["d"][s] = clampf(float(v[s]), 0.0, 1.0)
	elif what == "lamps" and v is String and m.has("d"):
		for s in mini(8, v.length()):
			m["d"][8 + s] = 0.0 if v[s] in [".", "-", "0"] else 1.0
	elif what == "text" and v is String and m.has("text"):
		m["text"] = v
	else:
		return false
	return true


## "wave.saw > filter.in 50" as [from, output, to, input, amount]; 9 stands for the usual amount.
static func read_cable(line: String) -> Array:
	var parts := line.split(">")
	var a := parts[0].strip_edges().split(".")
	var rest := parts[1].strip_edges().split(" ", false) if parts.size() == 2 else PackedStringArray()
	var b := rest[0].split(".") if rest.size() > 0 else PackedStringArray()
	if a.size() != 2 or b.size() != 2:
		return []
	return [a[0], a[1], b[0], b[1], rest[1].to_float() / 100.0 if rest.size() > 1 else 9.0]


## The short form of a wall, for a file.
static func to_file(wall: Dictionary, about: String = "") -> Dictionary:
	var out := {"name": wall["name"], "about": about, "rows": [], "set": {}, "cables": []}
	for r in ROWS:
		var ids: Array = []
		for m: Dictionary in wall["mods"]:
			if int(m["row"]) == r:
				ids.append(m["id"])
		out["rows"].append(ids)
	for m: Dictionary in wall["mods"]:
		var plain := fresh(m["kind"], m["id"], 1, 0)
		for i in (m["k"] as Array).size():
			if absf(float(m["k"][i]) - float(plain["k"][i])) > 0.0005:
				out["set"]["%s.%s" % [m["id"], KINDS[m["kind"]]["knobs"][i][0]]] = snappedf(float(m["k"][i]), 0.001)
		if m.has("d"):
			out["set"]["%s.bars" % m["id"]] = (m["d"] as Array).slice(0, 8).map(func(x) -> float: return snappedf(float(x), 0.001))
			out["set"]["%s.lamps" % m["id"]] = "".join((m["d"] as Array).slice(8, 16).map(func(x) -> String: return "x" if float(x) > 0.5 else "."))
		if m.has("text"):
			out["set"]["%s.text" % m["id"]] = m["text"]
	for c: Array in wall["cables"]:
		var line := "%s.%s > %s.%s" % [c[0], c[1], c[2], c[3]]
		if absf(float(c[4]) - usual(wall, c[0], c[1], c[2], c[3])) > 0.004:
			line += " %d" % roundi(float(c[4]) * 100.0)
		out["cables"].append(line)
	return out


## The same modules, knobs and cables, wherever they stand?
static func same(a: Dictionary, b: Dictionary) -> bool:
	var x := to_file(a)
	var y := to_file(b)
	x["cables"].sort()
	y["cables"].sort()
	return JSON.stringify([x["set"], x["cables"]]) == JSON.stringify([y["set"], y["cables"]])
