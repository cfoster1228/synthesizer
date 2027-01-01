extends RefCounted
## Listens to somebody who plays a written rhythm in time, round after round,
## and says what was good and what came too early or too late.

const Notation = preload("res://core/music/notation.gd")

var want: Array = []              # the notes to play, see Notation.played()
var total := 48.0                 # ticks in a round
var loose := 1.7                  # this far off still counts
var pitched := false              # the right key matters as well
var marks: Dictionary = {}        # number of the written note -> "good", "early", "late", "bad", "miss"
var hits := 0
var extra := 0
var rounds := 0                   # rounds without a mistake

var _done: Dictionary = {}        # which of `want` has been played, and how far off
var _ahead: Array = []            # a first note played just before the round began
var _last := -1.0


func _init(events: Array, length: float, p_loose: float, p_pitched: bool) -> void:
	want = Notation.played(events)
	total = maxf(length, 1.0)
	loose = p_loose
	pitched = p_pitched
	# neighbors must not be mistaken for each other
	for i in want.size():
		var nxt := float(want[i + 1]["at"]) if i + 1 < want.size() else float(want[0]["at"]) + total
		loose = minf(loose, (nxt - float(want[i]["at"])) * 0.48)


## A key or pad went down at this moment. True if it belongs to a written note.
func hit(tick: float, notes: Array) -> bool:
	hits += 1
	var best := -1
	var off := INF
	for i in want.size():
		var d := fposmod(tick - float(want[i]["at"]) + total * 0.5, total) - total * 0.5
		if absf(d) < absf(off) and (not _done.has(i) or _is_next_round(i, tick)):
			off = d
			best = i
	if best < 0 or absf(off) > loose:
		extra += 1
		return false
	if _is_next_round(best, tick):
		_ahead = [tick, notes]
		return true
	if pitched and not _same(want[best]["notes"], notes):
		marks[want[best]["first"]] = "bad"
		return false
	_done[best] = off
	marks[want[best]["first"]] = "good" if absf(off) <= maxf(loose * 0.6, 0.9) else ("early" if off < 0.0 else "late")
	return true


func _is_next_round(i: int, tick: float) -> bool:
	return float(want[i]["at"]) < loose and tick > total * 0.5


func _same(written: Array, played: Array) -> bool:
	return played.any(func(n) -> bool: return written.has(int(n)))


## Call this all the time with where the ear is. At the end of a round it
## returns {ok, text}, otherwise {}.
func follow(tick: float) -> Dictionary:
	var out := {}
	if _last >= 0.0 and tick < _last - total * 0.5:
		out = _verdict()
		marks = {}
		_done = {}
		hits = 0
		extra = 0
		if not _ahead.is_empty():
			var a := _ahead
			_ahead = []
			hits = 1
			hit(float(a[0]) - total, a[1])
			hits = 1
	_last = tick
	return out


func _verdict() -> Dictionary:
	if hits == 0:
		return {}
	var n := want.size()
	var got := _done.size()
	var slow: Array = []
	for i in n:
		if not _done.has(i):
			marks[want[i]["first"]] = "miss"
			slow.append(i)
	if got == n and extra <= maxi(n / 8, 0):
		rounds += 1
		return {"ok": true, "text": "Every note in its place."}
	if got == n:
		return {"ok": false, "text": "All of them, and %d too many. Play only what is written." % extra}
	var first: int = slow[0]
	var text := "%d of %d. " % [got, n]
	if pitched and marks.get(want[first]["first"], "") == "bad":
		text += "Right moment, wrong key on %s." % place(float(want[first]["at"]))
	else:
		text += "Listen for the one on %s." % place(float(want[first]["at"]))
	return {"ok": false, "text": text}


## "beat 2", "the & after 2".
static func place(tick: float) -> String:
	var t := int(tick) % 48
	@warning_ignore("integer_division")
	var beat := t / 12 + 1
	var word := Notation.count_word(t)
	return "beat %d" % beat if t % 12 == 0 else "the \"%s\" after %d" % [word, beat]
