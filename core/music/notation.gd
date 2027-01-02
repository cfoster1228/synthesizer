extends RefCounted
## Turns notes into what is printed on a staff: note values, rests, dots, ties
## and beams. Nothing is drawn here, see ui/score.gd.
##
## Time is counted in ticks, twelve to a quarter note, because twelve can be
## divided by two, by three and by four. One step of a pattern is three ticks.

const Patterns = preload("res://core/patterns.gd")
const Styles = preload("res://core/styles.gd")

const QUARTER := 12
const STEP := 3
const VALUES := {"w": 48, "h": 24, "q": 12, "e": 6, "s": 3}
const WORDS := {48: "whole", 24: "half", 12: "quarter", 6: "eighth", 3: "sixteenth"}


## Read a line of music: a word for each note, "C4:q". The letter after the colon
## is the value (w h q e s: whole, half, quarter, eighth, sixteenth), with a dot
## for a dotted note and a t for one of three ("et"). Without it, the value of the
## note before counts. "r" is a rest, "x" a note without a pitch, "C4+E4" a chord,
## and a "~" at the end ties a note to the next one. "|" is only for the eye.
static func read(text: String, errors: PackedStringArray = []) -> Array:
	var out: Array = []
	var at := 0
	var value := "q"
	for word: String in text.replace("|", " ").split(" ", false):
		var tie := word.ends_with("~")
		var parts := word.trim_suffix("~").split(":")
		if parts.size() > 1:
			value = parts[1]
		var ev := {"at": at, "tie": tie, "notes": [], "rest": parts[0] == "r", "pitched": not parts[0] in ["r", "x"]}
		if not _set_value(ev, value):
			errors.append("\"%s\" has no value I know" % word)
			continue
		if ev["pitched"]:
			for p in parts[0].split("+"):
				var n := Styles.note(p)
				if n < 0:
					errors.append("\"%s\" is not a note" % p)
				else:
					(ev["notes"] as Array).append(n)
		out.append(ev)
		at += int(ev["len"])
	_mark_tied(out)
	return out


static func _set_value(ev: Dictionary, value: String) -> bool:
	if value == "" or not VALUES.has(value[0]):
		return false
	var n: int = VALUES[value[0]]
	ev["base"] = n
	ev["dot"] = value.contains(".")
	ev["three"] = value.contains("t")
	@warning_ignore("integer_division")
	ev["len"] = n * 3 / 2 if ev["dot"] else (n * 2 / 3 if ev["three"] else n)
	return true


## A note that only prolongs the one before isn't played again.
static func _mark_tied(events: Array) -> void:
	for i in events.size():
		events[i]["held"] = i > 0 and bool(events[i - 1]["tie"]) and not bool(events[i]["rest"])


static func length(events: Array) -> int:
	return 0 if events.is_empty() else int(events[-1]["at"]) + int(events[-1]["len"])


## The notes as they are played: [{at, len, notes, first: number of the event}].
## Tied ones are one note, rests are left out.
static func played(events: Array) -> Array:
	var out: Array = []
	for i in events.size():
		var ev: Dictionary = events[i]
		if bool(ev["rest"]):
			continue
		if bool(ev["held"]) and not out.is_empty():
			out[-1]["len"] += int(ev["len"])
		else:
			out.append({"at": int(ev["at"]), "len": int(ev["len"]), "notes": ev["notes"], "first": i})
	return out


# ------------------------------------------------------ a pattern on paper

## The notes of one track of a pattern as they would be printed.
static func from_pattern(pat: Dictionary, lane: int) -> Array:
	var steps: int = Patterns.steps(pat)
	var starts: Array = []                       # [step, length, notes]
	for i in steps:
		var st = Patterns.note_at(pat, lane, i)
		if st != null and not (st["n"] as Array).is_empty():
			starts.append([i, maxi(int(st.get("len", 1)), 1), (st["n"] as Array).duplicate()])
	return from_steps(starts, steps)


## The same from a list of [step, length in steps, notes].
static func from_steps(starts: Array, steps: int) -> Array:
	var out: Array = []
	var at := 0
	for q in starts.size():
		var from := int(starts[q][0])
		var nxt := int(starts[q + 1][0]) if q + 1 < starts.size() else steps
		var upto := mini(from + int(starts[q][1]), nxt)
		# a short note and then nothing reads better as the next longer value
		while upto < nxt and upto % 2 != 0:
			upto += 1
		_fill(out, at, from, [], true)
		_fill(out, from, upto, starts[q][2], false)
		at = upto
	_fill(out, at, steps, [], true)
	_mark_tied(out)
	return out


## Cut a stretch into values that show where the beats are.
static func _fill(out: Array, from: int, to: int, notes: Array, rest: bool) -> void:
	var at := from
	while at < to:
		var n := _longest(at % 16, to - at, rest)
		var ev := {"at": at * STEP, "notes": notes, "rest": rest, "pitched": true, "tie": not rest and at + n < to, "three": false,
			"dot": n in [3, 6, 12], "len": n * STEP}
		ev["base"] = {1: 3, 2: 6, 3: 6, 4: 12, 6: 12, 8: 24, 12: 24, 16: 48}[n]
		out.append(ev)
		at += n


static func _longest(at: int, room: int, rest: bool) -> int:
	for n: int in [16, 12, 8, 6, 4, 3, 2, 1]:
		if n > room or at + n > 16:
			continue
		match n:
			16:
				if at == 0: return n
			12:
				if at == 0 and not rest or at == 4 and not rest: return n
			8:
				if at % 8 == 0 or (at == 4 and not rest): return n
			6:
				if at % 8 == 0 and not rest: return n
			4:
				if at % 4 == 0 or (at % 8 == 2 and not rest): return n
			3:
				if at % 4 == 0 and not rest: return n
			2:
				if at % 2 == 0 or (at % 4 == 1 and not rest): return n
			1:
				return n
	return 1


# ------------------------------------------------------------- the details

## Which notes hang together on one beam: lists of event numbers, each within one beat.
static func beams(events: Array, beat: int = QUARTER) -> Array:
	var out: Array = []
	var run: Array = []
	var of := -1
	for i in events.size():
		var ev: Dictionary = events[i]
		@warning_ignore("integer_division")
		var b := int(ev["at"]) / beat
		var short: bool = not bool(ev["rest"]) and int(ev["base"]) <= 6
		if not short or b != of:
			if run.size() > 1:
				out.append(run)
			run = []
		if short:
			run.append(i)
		of = b
	if run.size() > 1:
		out.append(run)
	return out


## How a place in the bar is counted aloud: "1", "e", "&", "a", and "trip", "let".
static func count_word(tick: int, bar: int = 48) -> String:
	var t := posmod(tick, bar)
	@warning_ignore("integer_division")
	var beat := str(t / QUARTER + 1)
	return {0: beat, 3: "e", 6: "&", 9: "a", 4: "trip", 8: "let"}.get(t % QUARTER, "")


## The name of a value: "dotted quarter".
static func value_word(ev: Dictionary) -> String:
	return ("dotted " if bool(ev["dot"]) else "") + ("triplet " if bool(ev["three"]) else "") + String(WORDS[int(ev["base"])])
