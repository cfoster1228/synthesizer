extends RefCounted
## Patch cables of a sound: while a note sounds, something keeps turning one of its
## knobs. Every note has cables of its own, so two notes at once can go two ways.
##
##   slot["cables"] = {"k2": ["wobble", 0.35], "pitch": ["random", 0.1]}
##
## A socket is one of the sound's knobs (k0 to k7, as on SOUND and MORE), "pitch" or
## "level", and takes one cable. The number says how far it pulls, -1 to 1.

## What a cable can come from, in the order the sound engine counts them (from 1).
## "low": whether it also goes below zero, so that it pulls both ways.
const SOURCES := [
	{"id": "note", "name": "Note", "low": true, "about": "how high the key is, from two octaves below middle C to two above"},
	{"id": "touch", "name": "Touch", "low": false, "about": "how hard the key was hit"},
	{"id": "volume", "name": "Volume", "low": false, "about": "the loudness of the note itself, as ENVELOPE shapes it"},
	{"id": "snap", "name": "Snap", "low": false, "about": "the first moment of a note, gone again at once"},
	{"id": "wobble", "name": "Wobble", "low": true, "about": "a wave, as fast as the knob Speed"},
	{"id": "tide", "name": "Tide", "low": true, "about": "a wave so slow that it takes four bars"},
	{"id": "stairs", "name": "Stairs", "low": true, "about": "a new height by chance on every step, in time"},
	{"id": "random", "name": "Random", "low": true, "about": "a new height by chance for every note"},
	{"id": "kick", "name": "Kick", "low": false, "about": "every time a kick drum hits"},
]
const SOCKETS: PackedStringArray = ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "pitch", "level"]


static func source_index(id: String) -> int:
	for i in SOURCES.size():
		if SOURCES[i]["id"] == id:
			return i
	return -1


## The sockets a sound with these knobs has.
static func sockets(knobs: Array) -> PackedStringArray:
	var out := SOCKETS.slice(0, mini(knobs.size(), 8))
	out.append_array(SOCKETS.slice(8))
	return out


static func socket_name(socket: String, knobs: Array) -> String:
	match socket:
		"pitch": return "Pitch"
		"level": return "Level"
	var i := socket.substr(1).to_int()
	return String(knobs[i]) if i < knobs.size() else ""


## How strongly a cable pulls when it has just been plugged in.
static func usual(source: String, socket: String) -> float:
	if source == "kick" and socket == "level":
		return -0.8                              # the kick makes room for itself
	if socket == "pitch":
		return 1.0 if source == "snap" else 0.2
	return 0.35


static func repair(v) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for socket in SOCKETS:                   # always in the same order
			var c = v.get(socket)
			if c is Array and c.size() == 2 and source_index(String(c[0])) >= 0 and (c[1] is float or c[1] is int):
				out[socket] = [String(c[0]), clampf(float(c[1]), -1.0, 1.0)]
	return out


## For the engine: source and amount for every socket.
static func pack(v) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for socket in SOCKETS:
		var c = v.get(socket) if v is Dictionary else null
		out.append(float(source_index(String(c[0])) + 1) if c != null else 0.0)
		out.append(float(c[1]) if c != null else 0.0)
	return out


## The same cables, give or take a hair?
static func same(a, b) -> bool:
	var x := pack(a)
	var y := pack(b)
	for i in x.size():
		if absf(x[i] - y[i]) > 0.0002:
			return false
	return true
