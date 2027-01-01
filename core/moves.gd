extends RefCounted
## Knobs that move by themselves: movements that belong to a pattern, one line
## for each knob of each note track. A line is four points for every step, from
## 0 to 1000, or -1 where the knob stays where it is set.
##
##   pat["moves"]   [{}, {}, {}, {}]: for each track {"k2": [points], ...}

const Cfg = preload("res://core/config.gd")

const LANES := 4
const RES := 4                       # points for every step
const MOST := 8                      # knobs that can move at once on one track
const FULL_SCALE := 1000.0

## The knobs of a track by the names they have in a project, in the order the
## sound engine counts them: the sound's own eight, its envelope and motion, its
## two effects, and what MIX says about the track.
const KEYS: PackedStringArray = [
	"k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "env0", "env1", "env2", "env3", "mot0", "mot1", "mot2", "mot3",
	"fx0", "fx1", "fx2", "fx3", "fxb0", "fxb1", "fxb2", "fxb3", "level", "pan", "width", "space",
]
const PART := 24                     # the first of those in MIX


static func empty() -> Array:
	return [{}, {}, {}, {}]


static func lane(pat: Dictionary, track: int) -> Dictionary:
	if not (pat.get("moves") is Array):
		pat["moves"] = empty()
	return pat["moves"][track]


static func has(pat: Dictionary, track: int, id: int) -> bool:
	return id >= 0 and lane(pat, track).has(KEYS[id])


static func any(pat: Dictionary) -> bool:
	return (pat.get("moves", []) as Array).any(func(d: Dictionary) -> bool: return not d.is_empty())


## The points of one knob. `make` starts an empty line, unless there are too many.
static func points(pat: Dictionary, track: int, id: int, make: bool = false) -> Array:
	var all := lane(pat, track)
	var key := KEYS[id]
	if not all.has(key):
		if not make or all.size() >= MOST:
			return []
		var fresh: Array = []
		fresh.resize(_steps(pat) * RES)
		fresh.fill(-1)
		all[key] = fresh
	return all[key]


static func erase(pat: Dictionary, track: int, id: int) -> void:
	lane(pat, track).erase(KEYS[id])


static func _steps(pat: Dictionary) -> int:
	return int(pat.get("bars", 1)) * Cfg.STEPS


## Where the line is at this step (any fraction of one), 0 to 1, or -1.
static func value(line: Array, step: float) -> float:
	if line.is_empty():
		return -1.0
	var at := fposmod(step * RES, line.size())
	var i := int(at)
	var x := float(line[i])
	if x < 0.0:
		return -1.0
	var y := float(line[(i + 1) % line.size()])
	return (lerpf(x, y, at - i) if y >= 0.0 else x) / FULL_SCALE


## Draw from one place to another, both in steps, `to` after `from`. What goes
## over the end comes in at the beginning.
static func write(line: Array, from: float, to: float, a: float, b: float, length: int = 0) -> void:
	var n := (length if length > 0 else line.size() / RES) * RES
	if n <= 0 or line.size() < n:
		return
	var i0 := ceili(from * RES - 0.0001)
	var i1 := floori(to * RES + 0.0001)
	if i1 < i0:                              # too short to reach a point: the nearest one
		i0 = roundi(to * RES)
		i1 = i0
	for i in range(i0, mini(i1, i0 + n - 1) + 1):
		var u := 1.0 if to <= from else clampf((i / float(RES) - from) / (to - from), 0.0, 1.0)
		line[posmod(i, n)] = clampi(roundi(lerpf(a, b, u) * FULL_SCALE), 0, int(FULL_SCALE))


static func is_blank(line: Array) -> bool:
	return not line.any(func(v) -> bool: return int(v) >= 0)


## For the engine: which knob, then all its points, for each one that moves.
static func pack(pat: Dictionary, track: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var all := lane(pat, track)
	var n := 4 * Cfg.STEPS * RES
	for key: String in all:
		var line: Array = all[key]
		var id := KEYS.find(key)
		if id < 0 or line.is_empty():
			continue
		out.append(id)
		for i in n:
			var v := float(line[i % line.size()])
			out.append(v / FULL_SCALE if v >= 0.0 else -1.0)
	return out


## The pattern has become longer or shorter.
static func set_steps(pat: Dictionary, before: int, want: int, repeat: bool) -> void:
	for track in LANES:
		for key: String in lane(pat, track):
			var line: Array = lane(pat, track)[key]
			line.resize(want * RES)
			for i in range(before * RES, want * RES):
				line[i] = line[i % (before * RES)] if repeat else -1


static func repair(pat: Dictionary, want: int) -> void:
	if not (pat.get("moves") is Array) or (pat["moves"] as Array).size() != LANES:
		pat["moves"] = empty()
		return
	for track in LANES:
		if not (pat["moves"][track] is Dictionary):
			pat["moves"][track] = {}
		var all: Dictionary = pat["moves"][track]
		for key in all.keys():
			if not KEYS.has(String(key)) or not (all[key] is Array) or all.size() > MOST:
				all.erase(key)
				continue
			var line: Array = all[key]
			var old := line.size()
			line.resize(want * RES)
			for i in line.size():
				line[i] = clampi(int(line[i]), -1, int(FULL_SCALE)) if i < old and line[i] != null and (line[i] is float or line[i] is int) else -1


static func rotate(pat: Dictionary, track: int, by: int) -> void:
	for key: String in lane(pat, track):
		var line: Array = lane(pat, track)[key]
		var was := line.duplicate()
		for i in line.size():
			line[posmod(i + by * RES, line.size())] = was[i]


# ------------------------------------------------------------- as text
# "0:20 8:90 16-": 20 percent at the start, in a straight line to 90 at step 8,
# and from step 16 on the knob is left alone. Used in styles and lessons.

static func from_text(text: String, steps: int) -> Array:
	var line: Array = []
	line.resize(steps * RES)
	line.fill(-1)
	var at := -1.0
	var v := 0.0
	for word in text.split(" ", false):
		if word.ends_with("-"):
			if at >= 0.0:
				_fill(line, at, word.trim_suffix("-").to_float() - 1.0 / RES, v, v)
			at = -1.0
			continue
		var it := word.split(":")
		if it.size() != 2 or not it[0].is_valid_float() or not it[1].is_valid_float():
			return []
		var next := it[0].to_float()
		var to := it[1].to_float() / 100.0
		if at >= 0.0:
			_fill(line, at, next, v, to)
		at = next
		v = to
	if at >= 0.0:                            # the last value stays to the end
		_fill(line, at, steps, v, v)
	return line


## Like write(), but what goes over the end is gone.
static func _fill(line: Array, from: float, to: float, a: float, b: float) -> void:
	for i in range(maxi(ceili(from * RES - 0.0001), 0), mini(floori(to * RES + 0.0001), line.size() - 1) + 1):
		var u := 0.0 if to <= from else clampf((i / float(RES) - from) / (to - from), 0.0, 1.0)
		line[i] = clampi(roundi(lerpf(a, b, u) * FULL_SCALE), 0, int(FULL_SCALE))


## The fewest corners that describe the line: exactly if it is made of a few
## straight pieces, and to within a percent if a hand has drawn it.
static func to_text(line: Array) -> String:
	for near: float in [1.1, 4.0]:
		var text := _to_text(line, near)
		if text.count(":") <= 24:
			return text
	return _to_text(line, 9.0)


static func _to_text(line: Array, near: float) -> String:
	var out: PackedStringArray = []
	var i := 0
	while i < line.size():
		if int(line[i]) < 0:
			i += 1
			continue
		var z := i
		while z + 1 < line.size() and int(line[z + 1]) >= 0:
			z += 1
		var corners := {i: true, z: true}
		_corners(line, i, z, corners, near)
		var order := corners.keys()
		order.sort()
		for q: int in order:
			out.append("%s:%s" % [_short(q / float(RES)), _short(roundf(float(line[q])) / 10.0)])
		if z + 1 < line.size():
			out.append("%s-" % _short((z + 1) / float(RES)))
		i = z + 1
	return " ".join(out)


static func _corners(line: Array, a: int, z: int, out: Dictionary, near: float) -> void:
	var far := near
	var at := -1
	for i in range(a + 1, z):
		var d := absf(float(line[i]) - lerpf(float(line[a]), float(line[z]), (i - a) / float(z - a)))
		if d > far:
			far = d
			at = i
	if at >= 0:
		out[at] = true
		_corners(line, a, at, out, near)
		_corners(line, at, z, out, near)


static func _short(v: float) -> String:
	return str(int(v)) if v == floorf(v) else str(snappedf(v, 0.01))
