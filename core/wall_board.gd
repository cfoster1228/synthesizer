extends RefCounted
## The wall of the project that is open. Whatever changes it goes through here, so that the
## sound engine, the screen and UNDO always know about it. What a wall is made of is in
## core/wall.gd.

const Wall = preload("res://core/wall.gd")
const Files = preload("res://core/files.gd")
const Theory = preload("res://core/music/theory.gd")
const Formula = preload("res://core/formula.gd")

## The walls that come with Sprocket, in walls/.
const READY: PackedStringArray = [
	"first", "by_itself", "dice", "acid", "chords", "bells", "three_four", "drums", "drone", "robots",
	"circle", "rain", "through", "finger", "tilt", "frozen", "big",
]
const MINE := "user://mods/walls/"

var app
## What the engine last said about every module: how high each output went, and two numbers of its own.
var lights := PackedFloat32Array()
## The module, or the plug [module, input], whose words are on the screen.
var sel := ""
var sel_plug: Array = []
## The first half of a cable made by two taps: [module, "o" or "i", socket].
var armed: Array = []
## Nothing has been changed since this ready-made wall was put up.
var untouched := true
## How many cables have been plugged in, and how often CHECK was asked, so that a lesson notices.
var plugged := 0
var asked := 0
## Is a finger on a FINGER?
var touched := false

var _undo: Array = []
var _redo: Array = []
var _remembered := 0
var _what := ""
var _places: Dictionary = {}
var _placed: Dictionary = {}             # the wall they belong to
var _looked := -1
var _tilts := false
var _shake := 0.0
## The same as `lights`, but slow to forget: a drum that hit a second ago still counts as sounding.
var _warm := PackedFloat32Array()
var _warm_at := 0
var _heard_at := -10000


func _init(p_app) -> void:
	app = p_app


func now() -> Dictionary:
	return app.song["wall"]


func is_on() -> bool:
	return bool(now()["on"])


# ------------------------------------------------------------- to the engine

## Everything, for a project that has just been opened.
func apply() -> void:
	_undo.clear()
	_redo.clear()
	sel = ""
	sel_plug = []
	armed = []
	untouched = Wall.same(now(), Wall.starter())
	send_scale()
	_hang()
	power(is_on(), true)


func _hang() -> void:
	_placed = now()
	_places = Wall.places(_placed)
	_looked = -1
	_tilts = (now()["mods"] as Array).any(func(m: Dictionary) -> bool: return m["kind"] == "tilt")
	if app.engine.FULL:
		app.engine.set_wall(Wall.pack(now()))


## The key of the project, for everything on the wall that knows about notes.
func send_scale() -> void:
	if app.engine.FULL:
		var scale := String(app.song["scale"])
		app.engine.wall_scale(int(app.song["key"]), Wall.mask(scale), Wall.mask(Theory.chord_scale(scale)))


func _changed() -> void:
	untouched = false
	_hang()
	app.changed.emit("wall")


func power(on: bool, quiet: bool = false) -> void:
	now()["on"] = on
	if app.engine.FULL:
		app.engine.wall_power(on)
	if not quiet:
		app.changed.emit("wall")


# ------------------------------------------------------------ taking things back

## Keep a copy, so that UNDO can bring it back. The same thing done again at once counts as one.
func remember(what: String = "") -> void:
	var at := Time.get_ticks_msec()
	if what != "" and what == _what and at - _remembered < 1500 and not _undo.is_empty():
		_remembered = at
		return
	_remembered = at
	_what = what
	_undo.append(now().duplicate(true))
	_redo.clear()
	if _undo.size() > 60:
		_undo.pop_front()


func can_undo() -> bool:
	return not _undo.is_empty()


func undo() -> void:
	_swap(_undo, _redo)


func redo() -> void:
	_swap(_redo, _undo)


func _swap(from: Array, to: Array) -> void:
	if from.is_empty():
		app.toast.emit("Nothing to take back.")
		return
	var on := is_on()
	to.append(now())
	app.song["wall"] = from.pop_back()
	now()["on"] = on
	_what = ""
	armed = []
	sel_plug = []
	if Wall.index_of(now(), sel) < 0:
		sel = ""
	_changed()


# ------------------------------------------------------------------ modules

## Put up a module. Without a row it goes where there is most room. Returns its name, or "".
func add(kind: String, row: int = -1, at: int = -1) -> String:
	if row < 0:
		var ends: Array[float] = [0.0, 0.0]
		for m: Dictionary in now()["mods"]:
			ends[int(m["row"])] = maxf(ends[int(m["row"])], (places()[m["id"]] as Rect2).end.x)
		row = 0 if ends[0] <= ends[1] else 1
	remember()
	var id := Wall.add(now(), kind, row, at)
	if id == "":
		_undo.pop_back()
		app.toast.emit("There is one OUT, and that is enough." if kind == "out" else "The wall is full: %d modules." % Wall.MOST)
		return ""
	sel = id
	sel_plug = []
	_changed()
	return id


func remove(id: String) -> void:
	if id == "out":
		app.toast.emit("OUT has to stay, or nothing could be heard.")
		return
	if Wall.index_of(now(), id) < 0:
		return
	remember()
	Wall.remove(now(), id)
	if sel == id:
		sel = ""
	if not sel_plug.is_empty() and sel_plug[0] == id:
		sel_plug = []
	armed = []
	_changed()


## The same once more, with its knobs as they are and everything that is plugged into it.
func copy(id: String) -> String:
	var m := Wall.find(now(), id)
	if m.is_empty() or m["kind"] == "out":
		return ""
	var at := 0
	for q: Dictionary in now()["mods"]:
		if int(q["row"]) == int(m["row"]):
			at += 1
			if q["id"] == id:
				break
	remember()
	var new_id := Wall.add(now(), m["kind"], int(m["row"]), at)
	if new_id == "":
		_undo.pop_back()
		app.toast.emit("The wall is full.")
		return ""
	var q := Wall.find(now(), new_id)
	for key in ["k", "d", "text"]:
		if m.has(key):
			q[key] = m[key].duplicate() if m[key] is Array else m[key]
	for c: Array in (now()["cables"] as Array).duplicate():
		if c[2] == id:
			Wall.plug(now(), c[0], c[1], new_id, c[3], float(c[4]))
	sel = new_id
	_changed()
	return new_id


func move(id: String, row: int, at: int) -> void:
	remember()
	Wall.move(now(), id, row, at)
	_changed()


## Where every module stands, in units.
func places() -> Dictionary:
	if _places.is_empty() or not is_same(_placed, now()):      # (while a project is being opened)
		_placed = now()
		_places = Wall.places(_placed)
	return _places


# ------------------------------------------------------------------- cables

func plug(from: String, output: String, to: String, input: String, amount: float = 9.0) -> bool:
	remember()
	if not Wall.plug(now(), from, output, to, input, amount):
		_undo.pop_back()
		return false
	plugged += 1
	sel_plug = [to, input]
	sel = ""
	_changed()
	return true


func unplug(to: String, input: String) -> void:
	if Wall.cable_into(now(), to, input).is_empty():
		return
	remember()
	Wall.unplug(now(), to, input)
	if sel_plug == [to, input]:
		sel_plug = []
	_changed()


## Take a plug out of one input and put it into another, as strong as it was (if it is a like one).
func replug(to: String, input: String, new_to: String, new_input: String) -> void:
	var c: Array = Wall.cable_into(now(), to, input)
	if c.is_empty() or (to == new_to and input == new_input):
		return
	remember()
	var alike: bool = Wall.kind_of(to) == Wall.kind_of(new_to) and input == new_input
	c = c.duplicate()
	Wall.unplug(now(), to, input)
	Wall.plug(now(), c[0], c[1], new_to, new_input, float(c[4]) if alike else 9.0)
	plugged += 1
	sel_plug = [new_to, new_input]
	sel = ""
	_changed()


func amount(to: String, input: String) -> float:
	var c: Array = Wall.cable_into(now(), to, input)
	return 0.0 if c.is_empty() else float(c[4])


func set_amount(to: String, input: String, v: float) -> void:
	var c: Array = Wall.cable_into(now(), to, input)
	if c.is_empty():
		return
	remember("amount %s.%s" % [to, input])
	c[4] = clampf(snappedf(v, 0.01), -1.0, 1.0)
	untouched = false
	var m := Wall.find(now(), to)
	if app.engine.FULL:
		app.engine.wall_pull(int(m["n"]), Wall.place_in(m["kind"], "ins", input), Wall.pull(now(), c))
	app.changed.emit("wall_knob")


# -------------------------------------------------------------------- knobs

func set_knob(id: String, i: int, v: float) -> void:
	var m := Wall.find(now(), id)
	if m.is_empty() or i < 0 or i >= (m["k"] as Array).size():
		return
	var steps := Wall.knob_steps(m, i)
	v = clampf(v, 0.0, 1.0)
	if steps > 1:
		v = roundf(v * (steps - 1)) / (steps - 1)
	if is_equal_approx(v, float(m["k"][i])):
		return
	remember("knob %s %d" % [id, i])
	m["k"][i] = v
	untouched = false
	if app.engine.FULL:
		app.engine.wall_knob(int(m["n"]), i, v)
	app.changed.emit("wall_knob")


## The same by its name, "filter.cutoff".
func turn(name: String, v: float) -> void:
	var m := Wall.find(now(), name.get_slice(".", 0))
	if not m.is_empty():
		set_knob(m["id"], Wall.place_in(m["kind"], "knobs", name.get_slice(".", 1)), v)


## And a cable in words: "wave.saw > filter.in 50"
func plug_line(line: String) -> bool:
	var c := Wall.read_cable(line)
	return not c.is_empty() and plug(c[0], c[1], c[2], c[3], c[4])


## The bars and lamps of STEPS: 0 to 7 the heights, 8 to 15 whether a step sounds.
func set_data(id: String, i: int, v: float) -> void:
	var m := Wall.find(now(), id)
	if not m.has("d") or is_equal_approx(float(m["d"][i]), v):
		return
	remember("bars %s %d" % [id, 0 if i < 8 else i])
	m["d"][i] = clampf(v, 0.0, 1.0)
	untouched = false
	if app.engine.FULL:
		app.engine.wall_data(int(m["n"]), i, float(m["d"][i]))
	app.changed.emit("wall_knob")


## Returns what is wrong with the formula, in words, or "".
func set_text(id: String, text: String) -> String:
	var m := Wall.find(now(), id)
	if not m.has("text"):
		return ""
	if m["text"] != text:
		remember("text " + id)
		m["text"] = text
		_changed()
	return Formula.compile(text)["error"]


## A finger on the field of FINGER: across and up, 0 to 1. Nothing to remember: it is a movement.
func finger(id: String, at: Vector2, down: bool) -> void:
	var m := Wall.find(now(), id)
	if m.is_empty() or not app.engine.FULL:
		return
	app.engine.wall_data(int(m["n"]), 0, clampf(at.x, 0.0, 1.0))
	app.engine.wall_data(int(m["n"]), 1, clampf(at.y, 0.0, 1.0))
	app.engine.wall_data(int(m["n"]), 2, 1.0 if down else 0.0)
	touched = down


## Does it have a say in the song: is it on, and does a cable lead to OUT?
func plays() -> bool:
	return is_on() and ["left", "right"].any(func(side: String) -> bool: return not Wall.cable_into(now(), "out", side).is_empty())


## Was it heard just now?
func sounds() -> bool:
	return Time.get_ticks_msec() - _heard_at < 400


## Once a frame: is it heard, and how the phone is held.
func poll() -> void:
	if not is_on() or not app.engine.FULL:
		return
	if app.engine.part_now[app.WALL_PART] > 0.002:
		_heard_at = Time.get_ticks_msec()
	if not _tilts:
		return
	var down := Input.get_gravity()
	if down == Vector3.ZERO:
		down = Input.get_accelerometer()
	var jolt := (Input.get_accelerometer() - down).length() if down != Vector3.ZERO else 0.0
	_shake = maxf(clampf(jolt / 14.0, 0.0, 1.0), _shake * 0.94)
	var tilt := Vector3(clampf(down.x / 6.5, -1.0, 1.0), clampf(-down.y / 9.8 * 2.0 - 1.0, -1.0, 1.0), _shake)
	if down == Vector3.ZERO:                     # a computer: the mouse will do
		var size: Vector2 = app.get_viewport().get_visible_rect().size
		var at: Vector2 = app.get_viewport().get_mouse_position()
		tilt = Vector3(clampf(at.x / size.x * 2.0 - 1.0, -1.0, 1.0), clampf(1.0 - at.y / size.y * 2.0, -1.0, 1.0), 0.0)
	for m: Dictionary in now()["mods"]:
		if m["kind"] == "tilt":
			for i in 3:
				app.engine.wall_data(int(m["n"]), i, tilt[i])


# ------------------------------------------------------------ what goes on there

## Ask the engine how everything is doing; once for every picture is enough.
func look() -> void:
	var frame := Engine.get_process_frames()
	if frame == _looked or not app.engine.FULL:
		return
	_looked = frame
	lights = app.engine.wall_lights()
	var now_ms := Time.get_ticks_msec()
	var fade := exp(-(now_ms - _warm_at) / 1800.0)
	_warm_at = now_ms
	if _warm.size() != lights.size():
		_warm = lights.duplicate()
	for i in lights.size():
		_warm[i] = maxf(lights[i], _warm[i] * fade)


func _light(id: String, i: int) -> float:
	var at := Wall.index_of(now(), id) * Wall.LIGHTS + i
	return lights[at] if at >= 0 and at < lights.size() else 0.0


## How high an output went since the last look, 0 to 1.
func light(id: String, output: int) -> float:
	return clampf(_light(id, output), 0.0, 1.0)


## A module's own two numbers: which step, how high the hill is, and so on.
func shown(id: String, which: int = 0) -> float:
	return _light(id, Wall.MAX_OUT + which)


func scope(id: String) -> PackedFloat32Array:
	var m := Wall.find(now(), id)
	return app.engine.wall_scope(int(m["n"])) if app.engine.FULL and not m.is_empty() else PackedFloat32Array()


# ------------------------------------------------------------- why is it silent?

func _sounds(id: String, output: String) -> bool:
	var at := Wall.index_of(now(), id) * Wall.LIGHTS + Wall.place_in(Wall.kind_of(id), "outs", output)
	return at >= 0 and at < _warm.size() and _warm[at] > 0.012


## Follow the sound back from OUT. Returns words, and then what they are about, as names
## like "in:filter.in", "knob:level.level" or "mod:clock".
func why() -> Array:
	var wall := now()
	asked += 1
	if not is_on():
		return ["The wall is turned off. POWER turns it on.", "mod:out"]
	if int(app.song["parts"]["wall"]["mute"]) != 0 or float(app.song["parts"]["wall"]["level"]) < 0.05:
		return ["The wall itself is fine, but its fader is down in MIX.", "mod:out"]
	var into: Array = []
	for input in ["left", "right"]:
		if into.is_empty():
			into = Wall.cable_into(wall, "out", input)
	if into.is_empty():
		return ["Nothing is plugged into OUT. Pull a cable from a red socket to Left.", "in:out.left"]
	if float(Wall.find(wall, "out")["k"][0]) < 0.05:
		return ["OUT is turned down.", "knob:out.level"]
	if absf(float(into[4])) < 0.02:
		return ["The cable into OUT does not pull: its slider is in the middle.", "in:out.%s" % into[3]]
	if _sounds(into[0], into[1]):
		return ["All is well: sound arrives at OUT.", "in:out.%s" % into[3]]
	return _silent(into[0], into[1], [])


## Why does this output give nothing?
func _silent(id: String, output: String, seen: Array) -> Array:
	var wall := now()
	var m := Wall.find(wall, id)
	var kind: String = m["kind"]
	var name := Wall.title(m)
	if seen.has(id):
		return ["The cables run in a circle, and nothing sets them off. Plug a sound into it.", "mod:" + id]
	seen = seen + [id]
	match kind:
		"notes":
			var from := clampi(int(float(m["k"][0]) * 6.0), 0, 5)
			if from == 0:
				return ["%s waits for a key. Press its round plate, or KEYS and play." % name, "screen:" + id]
			return ["%s listens to %s. Press PLAY, and give it some notes." % [name, Wall.FROM[from]], "mod:" + id]
		"clock":
			return ["%s stands still until you press PLAY." % name, "mod:" + id]
		"hits":
			return ["%s waits for that drum. Press PLAY." % name, "out:%s.%s" % [id, output]]
		"listen":
			return ["%s hears nothing: that part is silent. Press PLAY." % name, "mod:" + id]
		"finger":
			return ["%s waits for your finger." % name, "screen:" + id]
		"code":
			var wrong: String = Formula.compile(String(m["text"]))["error"]
			if wrong != "":
				return ["%s: %s" % [name, wrong], "mod:" + id]
	# what it cannot do without, and what to say if that is missing
	var needs: Array = {
		"level": ["in", "by"], "filter": ["in"], "fold": ["in"], "times": ["one", "two"], "mouth": ["in"], "string": ["in"],
		"steps": ["next"], "rhythm": ["next"], "divide": ["in"], "dice": ["next"], "switch": ["next", "one"], "drum": ["hit"], "sample": ["hit"],
		"envelope": ["gate", "hit"], "echo": ["in"], "room": ["in"], "chorus": ["in"], "grains": ["in"], "slide": ["in"], "scale": ["in"],
		"plus": ["one", "two"], "above": ["in"], "mix": ["one", "two", "three", "four"],
	}.get(kind, [])
	var any: bool = kind in ["envelope", "mix", "plus"]          # one of them is enough
	var plugged_in: Array = []
	for input: String in needs:
		var c: Array = Wall.cable_into(wall, id, input)
		if c.is_empty():
			if not any and not (kind == "level" and input == "by"):
				return [_missing(kind, name, input), "in:%s.%s" % [id, input]]
			continue
		plugged_in.append(c)
		if absf(float(c[4])) < 0.02:
			return ["The cable into %s does not pull: its slider is in the middle." % name, "in:%s.%s" % [id, input]]
		if not any and not _sounds(c[0], c[1]) and not _always(c[0], c[1]):
			var why_not := _silent(c[0], c[1], seen)
			if kind == "level" and input == "by":
				why_not[0] = "%s is closed. %s" % [name, why_not[0]]
			return why_not
	if any:
		if plugged_in.is_empty():
			return [_missing(kind, name, needs[0]), "in:%s.%s" % [id, needs[0]]]
		for c: Array in plugged_in:
			if not _sounds(c[0], c[1]) and not _always(c[0], c[1]):
				return _silent(c[0], c[1], seen)
	# everything arrives, and yet nothing comes out
	match kind:
		"level":
			return ["%s is turned down." % name, "knob:%s.level" % id]
		"mix":
			return ["The knobs of %s are down." % name, "mod:" + id]
		"filter":
			return ["%s takes everything away. Turn its Cutoff." % name, "knob:%s.cutoff" % id]
		"steps":
			return ["All lamps of %s are off. Tap some." % name, "screen:" + id]
		"rhythm":
			return ["%s has no hits. Turn its first knob." % name, "knob:%s.hits" % id]
		"sample":
			return ["Sound %d has no recording. MENU, Sampler makes one." % (1 + clampi(int(float(m["k"][0]) * 8.0), 0, 7)), "knob:%s.which" % id]
		"envelope":
			return ["%s is on its way, or its knobs are all down." % name, "mod:" + id]
	return ["%s gives nothing here. Try another of its sockets." % name, "mod:" + id]


## Some outputs are never silent for long, or their silence means nothing.
func _always(id: String, output: String) -> bool:
	var i := Wall.place_in(Wall.kind_of(id), "outs", output)
	return Wall.KINDS[Wall.kind_of(id)]["outs"][i][2] == "pitch" or Wall.kind_of(id) in ["tide", "wave", "noise", "tilt"]


func _missing(kind: String, name: String, input: String) -> String:
	match "%s.%s" % [kind, input]:
		"envelope.gate": return "%s needs somebody who says when: NOTES, CLOCK or STEPS into Gate." % name
		"steps.next", "rhythm.next", "dice.next", "switch.next", "divide.in": return "%s goes on with every blip, and gets none. CLOCK has some." % name
		"drum.hit", "sample.hit", "string.in": return "Nothing hits %s. Plug a gate in: CLOCK, RHYTHM or NOTES." % name
	return "Nothing goes into %s yet." % name


# ----------------------------------------------------------------- whole walls

func _read(id: String):
	return Wall.FIRST if id == "first" else Files.read_json(_path(id))


func _path(id: String) -> String:
	return MINE + id.trim_prefix("my:") + ".json" if id.begins_with("my:") else "res://walls/%s.json" % id


## [{id, name, about, mine}] of all walls there are.
func list() -> Array:
	var out: Array = []
	for id in READY:
		var f = _read(id)
		if f is Dictionary:
			out.append({"id": id, "name": String(f.get("name", id)), "about": String(f.get("about", "")), "mine": false})
	for file in Files.list_files(MINE, ".json"):
		var f = Files.read_json(MINE + file)
		if f is Dictionary:
			out.append({"id": "my:" + file.get_basename(), "name": String(f.get("name", file.get_basename())), "about": String(f.get("about", "")), "mine": true})
	return out


## Put up a ready-made wall, by its name in the folder. UNDO brings the old one back.
## As a guest it leaves the tempo, the key and the scale of the piece alone.
func open(id: String, guest: bool = false) -> bool:
	var f = _read(id)
	if not (f is Dictionary):
		app.toast.emit("That wall could not be read.")
		return false
	if guest:
		f = f.duplicate()
		for of_the_piece in ["bpm", "key", "scale"]:
			f.erase(of_the_piece)
	hang(f)
	return true


## The same from a file that has been read, or from a lesson.
func hang(f: Dictionary) -> void:
	var wrong: Array = []
	var wall := Wall.from_file(f, wrong)
	put(wall)
	if f.has("bpm"):                             # some are made for a certain speed or key
		app.set_tempo(float(f["bpm"]))
	if f.has("key"):
		app.set_key(int(f["key"]))
	if f.has("scale"):
		app.set_scale(String(f["scale"]))
	power(true)                                  # whoever picks a wall wants to hear it
	untouched = true
	if not wrong.is_empty():
		app.toast.emit(wrong[0])


## Make sure of something, without touching anything else: {"rows": modules that have to be
## there, "set": {knob: value}, "cables": [...], "without": [inputs that have to be empty]}.
func ensure(f: Dictionary) -> void:
	var was := now().duplicate(true)
	var rows: Array = f.get("rows", [])
	for r in rows.size():
		for id: String in rows[r]:
			if Wall.index_of(now(), id) < 0:
				Wall.add(now(), Wall.kind_of(id), r, -1, id)
	for key: String in f.get("set", {}):
		Wall.tune(now(), key, f["set"][key])
	for input: String in f.get("without", []):
		Wall.unplug(now(), input.get_slice(".", 0), input.get_slice(".", 1))
	for line: String in f.get("cables", []):
		var c := Wall.read_cable(line)
		if c.is_empty():
			continue
		var there: Array = Wall.cable_into(now(), c[2], c[3])
		if there.is_empty() or there[0] != c[0] or there[1] != c[1]:
			Wall.plug(now(), c[0], c[1], c[2], c[3], c[4])
	if str(was) != str(now()):
		_changed()


## Is there a cable like this? "*" stands for anything: "wave*.saw > out.*"
func has_cable(like: String) -> bool:
	return (now()["cables"] as Array).any(func(c: Array) -> bool: return ("%s.%s > %s.%s" % [c[0], c[1], c[2], c[3]]).match(like))


## A knob by its name, "filter.cutoff". -1 if there is none.
func knob(name: String) -> float:
	var m := Wall.find(now(), name.get_slice(".", 0))
	var i := Wall.place_in(m["kind"], "knobs", name.get_slice(".", 1)) if not m.is_empty() else -1
	return float(m["k"][i]) if i >= 0 else -1.0


func put(wall: Dictionary) -> void:
	remember()
	var on := is_on()
	# other numbers than before, so that no echo of the old wall rings on in the new one
	var high := 0
	for m: Dictionary in now()["mods"]:
		high = maxi(high, int(m["n"]))
	if high > 100000:
		high = 0
	for m: Dictionary in wall["mods"]:
		m["n"] = int(m["n"]) + high
	app.song["wall"] = wall
	wall["on"] = on
	sel = ""
	sel_plug = []
	armed = []
	_changed()


func clear() -> void:
	put(Wall.empty())


## Keep this wall as a file in the mods folder. Returns what it is called there.
func keep(name: String) -> String:
	DirAccess.make_dir_recursive_absolute(MINE)
	var file := Files.safe_name(name).replace(" ", "_")
	now()["name"] = name
	Files.write_text(MINE + file + ".json", text_of(Wall.to_file(now(), "Mine")) + "\n")
	app.toast.emit("\"%s\" is in the list now." % name)
	return "my:" + file


func forget(id: String) -> void:
	if id.begins_with("my:") and FileAccess.file_exists(_path(id)):
		DirAccess.remove_absolute(_path(id))


## A wall as text, laid out so that it can be read.
static func text_of(f: Dictionary) -> String:
	var lines: PackedStringArray = ["{"]
	for key in ["name", "about", "bpm", "key", "scale"]:
		if f.has(key):
			lines.append("\t%s: %s," % [JSON.stringify(key), JSON.stringify(f[key])])
	lines.append("\t\"rows\": [")
	for r in (f["rows"] as Array).size():
		lines.append("\t\t%s%s" % [JSON.stringify(f["rows"][r]).replace(",", ", "), "," if r < (f["rows"] as Array).size() - 1 else ""])
	lines.append("\t],")
	lines.append("\t\"set\": {")
	var keys: Array = (f["set"] as Dictionary).keys()
	for i in keys.size():
		lines.append("\t\t%s: %s%s" % [JSON.stringify(keys[i]), JSON.stringify(f["set"][keys[i]]), "," if i < keys.size() - 1 else ""])
	lines.append("\t},")
	lines.append("\t\"cables\": [")
	for i in (f["cables"] as Array).size():
		lines.append("\t\t%s%s" % [JSON.stringify(f["cables"][i]), "," if i < (f["cables"] as Array).size() - 1 else ""])
	lines.append("\t]")
	lines.append("}")
	return "\n".join(lines)
