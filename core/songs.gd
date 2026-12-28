extends RefCounted
## Maps of songs (lessons/songs.json): which layer plays in which bars.
##
## Some are examples that the clips in lessons/audio can play. Others were
## measured from real tracks and have no sound of their own. Charts use the
## same rows for other things, such as tempos or years.

const Files = preload("res://core/files.gd")
const Cfg = preload("res://core/config.gd")
const PATH := "res://lessons/songs.json"

static var _all := {}


## A map of one's own to change and mark, or {} if there is no such song.
static func find(id: String) -> Dictionary:
	if _all.is_empty():
		_all = Files.read_json(PATH)
	if not _all.has(id):
		return {}
	var m: Dictionary = (_all[id] as Dictionary).duplicate(true)
	m["id"] = id
	if not m.has("kind"):
		m["kind"] = "song" if m.has("bar") else "real"
	return m


static func all_ids() -> Array:
	find("")
	return _all.keys()


## How many bars it has (for a chart: how much its scale covers).
static func length(m: Dictionary) -> float:
	if m["kind"] == "chart":
		return float(m["to"]) - float(m["from"])
	var n := 0.0
	for s: Array in m["sections"]:
		n += float(s[1])
	return n


## Samples in one of its bars.
static func bar_samples(m: Dictionary) -> float:
	return float(m["bar"]) if m.has("bar") else 240.0 * Cfg.SR / float(m["bpm"])


static func bpm(m: Dictionary) -> float:
	return 240.0 * Cfg.SR / bar_samples(m)


## The bar a section starts with.
static func start_of(m: Dictionary, section: int) -> float:
	var n := 0.0
	for i in mini(section, (m["sections"] as Array).size()):
		n += float(m["sections"][i][1])
	return n


## Which section a bar belongs to, or -1 outside the song.
static func section_at(m: Dictionary, bar: float) -> int:
	if bar < 0.0:
		return -1
	var n := 0.0
	for i in (m["sections"] as Array).size():
		n += float(m["sections"][i][1])
		if bar < n:
			return i
	return -1


## Is this layer playing in that bar?
static func sounding(row: Dictionary, bar: float) -> bool:
	for b: Array in row.get("blocks", []):
		if bar >= float(b[0]) and bar < float(b[0]) + float(b[1]):
			return true
	return false


static func clock_text(seconds: float) -> String:
	var s := maxi(roundi(seconds), 0)
	@warning_ignore("integer_division")
	return "%d:%02d" % [s / 60, s % 60]
