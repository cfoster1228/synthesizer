extends "res://tests/hands.gd"
## Checks for the wall: cables pulled, plugged, turned round and pulled out, modules put
## up, lifted, copied and taken down, and what of all that is heard. By finger, where a
## finger does it. Places on the wall have the names that lessons use for them:
## "out:wave.saw", "in:filter.in", "knob:filter.cutoff", "mod:filter", "screen:steps".

const Wall = preload("res://core/wall.gd")
const WallFormula = preload("res://core/formula.gd")


## Where that is on the window, once it has been brought into view.
func on_wall(what: String, along: Vector2 = Vector2(0.5, 0.5)) -> Vector2:
	var v: Control = main.wall
	var id := what.get_slice(":", 1).get_slice(".", 0)
	var name := what.get_slice(":", 1).get_slice(".", 1)
	if not v.in_view(id):
		v.show_module(id)
		var until := Time.get_ticks_msec() + 4000
		await frames(1)
		while v._want_x >= 0.0 and Time.get_ticks_msec() < until:
			await frames(1)
	match what.get_slice(":", 0):
		"out": return inside(v, v.socket_pos(id, "o", name))
		"in": return inside(v, v.socket_pos(id, "i", name))
		"knob": return inside(v, v.knob_pos(id, name))
		"mod": return inside(v, v.title_pos(id))
	var r: Rect2 = v.screen_rect(id)
	return inside(v, r.position + r.size * along)


## A finger goes from here to there, and lets go.
func pull(from: Vector2, to: Vector2, steps: int = 8) -> void:
	await touch(0, from, true)
	for i in steps:
		await drag(0, from.lerp(to, (i + 1.0) / steps), (to - from) / steps)
	await touch(0, to, false)


## Pull a cable, both ends by name. The far end may have to come into view on the way.
func cable(from: String, to: String) -> void:
	var a := await on_wall(from)
	var b := await on_wall(to)
	a = await on_wall(from)
	if not main.wall.in_view(to.get_slice(":", 1).get_slice(".", 0)):      # too far apart for one look: two taps
		await tap(a)
		await tap(await on_wall(to))
		return
	b = await on_wall(to)
	await pull(a, b)


## How loud the wall is within this time.
func wall_level(seconds: float = 0.35) -> float:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var high := 0.0
	await frames(2)
	while Time.get_ticks_msec() < until:
		await frames(1)
		high = maxf(high, App.engine.part_now[App.WALL_PART])
	return high


func cable_list() -> Array:
	return (App.wall.now()["cables"] as Array).map(func(c: Array) -> String: return "%s.%s > %s.%s" % [c[0], c[1], c[2], c[3]])


func row_of(row: int) -> Array:
	return (App.wall.now()["mods"] as Array).filter(func(m: Dictionary) -> bool: return int(m["row"]) == row).map(func(m: Dictionary) -> String: return m["id"])


func check_wall() -> void:
	App.new_project()
	App.stop()
	App.engine.metronome = false
	App.set_mode("wall")
	main.wall.show_keys(false)
	await frames(4)
	var v: Control = main.wall
	expect("WALL has the whole screen", v.is_visible_in_tree() and not main.keys.is_visible_in_tree() and not main.knobs[0].is_visible_in_tree() and not main.screen.is_visible_in_tree())
	expect("the first wall waits for a key", App.wall.is_on() and await wall_level() < 0.002)
	await touch(0, await on_wall("screen:notes"), true)
	expect("its round plate is a key", await wall_level(0.5) > 0.02)
	await touch(0, await on_wall("screen:notes"), false)
	await wait(1.6)
	expect("and lets go of it", await wall_level() < 0.01)
	await _check_cables()
	await _check_modules()
	await _check_wall_screens()
	await _check_wall_looks()
	await _check_wall_lists()
	await _check_wall_and_rest()
	await _check_wall_lessons()
	App.new_project()


## Somebody who skips every step, and then goes all the way back: what a step needs hangs
## there all the same, and BACK shows the wall as it was.
func _check_wall_lessons() -> void:
	var lp: Node = main.lessons
	var missing: PackedStringArray = []
	var other: PackedStringArray = []
	var hanging := func() -> String:
		return str((App.wall.now()["mods"] as Array).map(func(m: Dictionary) -> Array: return [m["id"], m["k"]])) + str(cable_list())
	for l: Dictionary in lp.in_course("wall"):
		await lp.start(String(l["id"]))
		var seen: Array = []
		while lp.active() and not lp.completed:
			var i: int = lp.index
			seen.append(hanging.call())
			if not App.wall.is_on() or App.mode != "wall":
				missing.append("%s step %d: no wall" % [l["id"], i + 1])
			var w: Dictionary = lp._wait()
			lp.next()
			for c: String in (w.get("wall_cable", []) if w.get("wall_cable", []) is Array else [w["wall_cable"]]):
				if not App.wall.has_cable(c):
					missing.append("%s step %d: %s" % [l["id"], i + 1, c])
			for id: String in w.get("wall_mods", []):
				if Wall.index_of(App.wall.now(), id) < 0:
					missing.append("%s step %d: %s" % [l["id"], i + 1, id])
			await frames(1)
		for i in range(seen.size() - 2, -1, -1):
			lp.back()
			await frames(1)
			if hanging.call() != seen[i]:
				other.append("%s step %d" % [l["id"], i + 1])
		lp.stop()
	expect("whoever skips a step finds its cables plugged %s" % ", ".join(missing), missing.is_empty())
	expect("and BACK shows the wall as it was %s" % ", ".join(other), other.is_empty())
	# a lesson leaves no hum behind, and gives back the keys
	await lp.start("wall_02_door")
	expect("a lesson brings its keys", main.keys.is_visible_in_tree())
	lp.next()
	await wait(0.4)
	var hum: float = await wall_level()
	lp.stop()
	await wait(0.4)
	expect("and leaves no hum behind (%.2f)" % hum, hum > 0.03 and await wall_level() < 0.001 and main.wall.keys_shown == main.wall.wants_keys(not main.compact))


func _check_cables() -> void:
	App.wall.clear()
	App.wall.add("wave", 0)
	App.wall.add("filter", 0)
	App.wall._undo.clear()
	await frames(3)
	await cable("out:wave.saw", "in:filter.in")
	expect("a cable is pulled from a red socket to another", cable_list() == ["wave.saw > filter.in"])
	expect("nothing is heard without one into OUT", await wall_level() < 0.002)
	await cable("out:filter.low", "in:out.left")
	expect("a cable into OUT makes it sound", cable_list().size() == 2 and await wall_level() > 0.05)
	# pulled from the input, backwards
	await cable("in:filter.cutoff", "out:wave.square")
	expect("an empty input can be pulled as well", cable_list().has("wave.square > filter.cutoff"))
	# two taps
	App.wall.clear()
	App.wall.add("wave", 0)
	App.wall.add("filter", 0)
	await frames(3)
	await tap(await on_wall("out:wave.sine"))
	expect("a tap on a socket holds its cable ready", App.wall.armed == ["wave", "o", "sine"])
	await tap(await on_wall("in:filter.in"))
	expect("a tap on another plugs it in", cable_list() == ["wave.sine > filter.in"] and App.wall.armed.is_empty())
	await tap(await on_wall("in:out.left"))
	await tap(await on_wall("out:filter.low"))
	expect("the other way round too", cable_list().has("filter.low > out.left"))
	# one output, many cables; one input, one cable
	await cable("out:wave.sine", "in:filter.cutoff")
	await cable("out:wave.saw", "in:filter.in")
	expect("an input takes one cable, an output many", cable_list().size() == 3 and cable_list().has("wave.sine > filter.cutoff") and cable_list().has("wave.saw > filter.in") and not cable_list().has("wave.sine > filter.in"))
	# its amount
	var was: float = App.wall.amount("filter", "cutoff")
	await tap(await on_wall("in:filter.cutoff"))
	expect("a tap on a plug says what it does", App.wall.sel_plug == ["filter", "cutoff"] and main.wall._bubble.visible and String(main.wall._bubble.words).length() > 10)
	var a: Control = named("wall_amount")
	await pull(inside(a, Vector2(a._knob_x(), a.size.y * 0.5)), inside(a, Vector2(a._knob_x() - a.size.x * 0.2, a.size.y * 0.5)))
	expect("its slider sets how strongly it pulls (%.2f to %.2f)" % [was, App.wall.amount("filter", "cutoff")], App.wall.amount("filter", "cutoff") < was - 0.2)
	await tap(inside(a, Vector2(12.0 + (a.size.x - 24.0) * 0.9, a.size.y * 0.5)))
	expect("a tap on the slider too", absf(App.wall.amount("filter", "cutoff") - 0.8) < 0.05)
	await tap_named("wall_turn")
	expect("+ / - turns it round", App.wall.amount("filter", "cutoff") < -0.7)
	await tap_named("wall_pull_out")
	expect("PULL OUT takes it away", not cable_list().has("wave.sine > filter.cutoff") and not main.wall._bubble.visible)
	# moved, and pulled out by hand
	App.wall.plug("wave", "sine", "filter", "cutoff", 0.3)
	await frames(2)
	await cable("in:filter.cutoff", "in:filter.reso")
	expect("a plug moves to another socket", cable_list().has("wave.sine > filter.reso") and not cable_list().has("wave.sine > filter.cutoff"))
	var from := await on_wall("in:filter.reso")
	await pull(from, await on_wall("mod:filter"))
	expect("and comes out when it is dropped beside one", not cable_list().has("wave.sine > filter.reso"))
	await tap_named("wall_undo")
	expect("UNDO puts it back", cable_list().has("wave.sine > filter.reso"))
	await tap_named("wall_undo")
	expect("and once more", cable_list().has("wave.sine > filter.cutoff"))


func _check_modules() -> void:
	App.wall.clear()
	await frames(2)
	await tap_named("wall_add")
	expect("ADD shows the modules", main.panels.is_open())
	await frames(3)
	for kind in ["wave", "filter"]:
		if not main.panels.is_open():
			await tap_named("wall_add")
			await frames(3)
		await tap_tile("tile_" + kind)
		await frames(3)
		expect("%s is on the wall" % kind.to_upper(), Wall.index_of(App.wall.now(), kind) >= 0 and not main.panels.is_open())
	await cable("out:wave.saw", "in:filter.in")
	await cable("out:filter.low", "in:out.left")
	var bright := func() -> float:          # how steeply the sound goes up and down
		await wait(0.4)
		var s: PackedFloat32Array = App.engine.scope_snapshot()
		var steep := 0.0
		for i in range(1, s.size()):
			steep += absf(s[i] - s[i - 1])
		return steep / maxf(s.size(), 1.0) * 100.0
	App.wall.set_knob("filter", 0, 0.9)
	var open: float = await bright.call()
	var k := await on_wall("knob:filter.cutoff")
	await pull(k, k + Vector2(0, 130) * get_viewport().get_final_transform().get_scale().y)
	var shut: float = await bright.call()
	expect("a knob turned down by finger closes the filter (%.3f, then %.3f, at %.2f)" % [open, shut, float(Wall.find(App.wall.now(), "filter")["k"][0])], float(Wall.find(App.wall.now(), "filter")["k"][0]) < 0.5 and shut < open * 0.5)
	App.wall.add("tide", 1)
	await frames(3)
	await tap(await on_wall("knob:tide.intime"))
	expect("a tap is enough for a knob that is on or off", App.wall.knob("tide.intime") == 1.0)
	App.wall.remove("tide")
	await frames(2)
	# the note beside a module
	await tap(await on_wall("mod:wave"))
	expect("a tap on a name says what it is for", App.wall.sel == "wave" and main.wall._bubble.visible and String(main.wall._bubble.title).contains("WAVE"))
	await tap_named("wall_copy")
	expect("COPY makes another like it", Wall.index_of(App.wall.now(), "wave2") >= 0 and App.wall.sel == "wave2")
	await frames(3)
	await tap_named("wall_remove")
	expect("REMOVE takes it down", Wall.index_of(App.wall.now(), "wave2") < 0)
	await tap(await on_wall("mod:out"))
	expect("OUT has to stay", main.wall._bubble.visible and not main.wall._bubble.remove_btn.visible)
	await tap(await on_wall("mod:out"))
	# lifted and put elsewhere
	App.wall.clear()
	for kind in ["wave", "filter", "level"]:
		App.wall.add(kind, 0)
	App.wall.add("tide", 1)
	await frames(3)
	expect("three in a row (%s)" % str(row_of(0)), row_of(0).slice(-3) == ["wave", "filter", "level"])
	var t := await on_wall("mod:wave")
	var to: Vector2 = inside(main.wall, main.wall._screen((App.wall.places()["level"] as Rect2).position + Vector2(4.0, 60.0)))
	await touch(0, t, true)
	await wait(0.5)
	for i in 8:
		await drag(0, t.lerp(to, (i + 1) / 8.0), (to - t) / 8.0)
	await touch(0, to, false)
	expect("held long enough, a module can be put elsewhere (%s)" % str(row_of(0)), row_of(0).slice(-3) == ["filter", "wave", "level"])
	t = await on_wall("mod:wave")
	to = inside(main.wall, main.wall._screen((App.wall.places()["tide"] as Rect2).position + Vector2(4.0, 60.0)))
	await touch(0, t, true)
	await wait(0.5)
	for i in 8:
		await drag(0, t.lerp(to, (i + 1) / 8.0), (to - t) / 8.0)
	await touch(0, to, false)
	expect("in the other row too (%s)" % str(row_of(1)), row_of(1).find("wave") == row_of(1).find("tide") - 1 and not row_of(0).has("wave"))
	await tap_named("wall_undo")
	expect("UNDO carries it back", row_of(0).slice(-3) == ["filter", "wave", "level"])


func _check_wall_screens() -> void:
	App.wall.clear()
	App.wall.add("steps", 0)
	App.wall.add("finger", 1)
	App.wall.add("code", 1)
	await frames(3)
	var bars := func() -> Array: return Wall.find(App.wall.now(), "steps")["d"]
	await pull(await on_wall("screen:steps", Vector2(0.5 / 8.0, 0.7)), await on_wall("screen:steps", Vector2(7.5 / 8.0, 0.08)), 5)
	var rising := true
	for i in 7:
		rising = rising and float(bars.call()[i + 1]) > float(bars.call()[i])
	expect("a finger drawn across STEPS sets all bars", rising and float(bars.call()[7]) > 0.85 and float(bars.call()[0]) < 0.15)
	var lamp := float(bars.call()[8 + 2])
	await tap(await on_wall("screen:steps", Vector2(2.5 / 8.0, 0.93)))
	expect("a tap on a lamp switches the step", float(bars.call()[8 + 2]) == 1.0 - lamp)
	# the field
	App.wall.plug("finger", "across", "out", "left")
	await touch(0, await on_wall("screen:finger", Vector2(0.2, 0.8)), true)
	await drag(0, await on_wall("screen:finger", Vector2(0.75, 0.25)), Vector2(50, -30))
	await wait(0.3)
	expect("FINGER says where the finger is (%.2f, %.2f, %.2f)" % [App.wall.shown("finger", 0), App.wall.shown("finger", 1), App.wall.light("finger", 2)], absf(App.wall.shown("finger", 0) - 0.75) < 0.06 and absf(App.wall.shown("finger", 1) - 0.75) < 0.06 and App.wall.light("finger", 2) > 0.5)
	await touch(0, await on_wall("screen:finger", Vector2(0.75, 0.25)), false)
	await wait(0.15)
	expect("and when it has gone", App.wall.light("finger", 2) < 0.5)
	# a formula
	await tap(await on_wall("screen:code", Vector2(0.5, 0.3)))
	await frames(4)
	expect("a tap on CODE opens its formula", main.panels.is_open() and App.wall.sel == "code")
	main.panels.close()
	expect("a wrong one is told in words", App.wall.set_text("code", "sin(phase(hz(a))") != "" and App.wall.set_text("code", "wobble(3)").contains("wobble"))
	expect("a right one is silent about it", App.wall.set_text("code", "out = saw(110) * 0.5") == "")
	App.wall.plug("code", "out", "out", "left")
	await frames(3)
	expect("and is heard", await wall_level() > 0.05)
	# every kind of module can be put up and taken down, and its name fits
	App.wall.clear()
	var complaints := PackedStringArray()
	for kind: String in Wall.ORDER:
		if kind == "out":
			continue
		var id: String = App.wall.add(kind)
		await frames(1)
		if id == "" or not main.wall._mods.has(id):
			complaints.append(kind)
	await wait(0.2)
	expect("all %d kinds of modules can hang there at once %s" % [Wall.ORDER.size(), ", ".join(complaints)], complaints.is_empty() and App.wall.now()["mods"].size() == Wall.ORDER.size())


func _check_wall_looks() -> void:
	var v: Control = main.wall
	# slid along, and seen from nearer or farther
	v.show_start()
	await frames(2)
	var mid := Vector2(v._room().x * 0.5, v._room().y * 0.5)
	expect("it begins at the left", v._slide.x == 0.0)
	await pull(inside(v, Vector2(mid.x + 120.0, v._screen(Vector2(0, Wall.HEIGHT + Wall.GAP * 0.5)).y)), inside(v, Vector2(mid.x - 120.0, mid.y)))
	expect("a finger between the rows slides it along (%d)" % int(v._slide.x), v._slide.x > 180.0)
	var z: float = v.zoom()
	var y: float = v._screen(Vector2(0, Wall.HEIGHT + Wall.GAP * 0.5)).y
	var a := inside(v, Vector2(mid.x - 40.0, y))
	var b := inside(v, Vector2(mid.x + 40.0, y))
	await touch(0, a, true)
	await touch(1, b, true)
	for i in 4:
		a.x -= 20.0
		b.x += 20.0
		await drag(0, a, Vector2(-20, 0))
		await drag(1, b, Vector2(20, 0))
	await touch(0, a, false)
	await touch(1, b, false)
	expect("two fingers bring it closer (%.2f to %.2f)" % [z, v.zoom()], v.zoom() > z * 1.1)
	v.show_start()
	await tap_named("wall_power")
	expect("POWER turns it off", not App.wall.is_on())
	await tap_named("wall_power")
	expect("and on", App.wall.is_on())
	# CHECK finds what is missing
	var told := func() -> String:
		await tap_named("wall_check")
		return String(v._bubble.words)
	App.wall.clear()
	await frames(2)
	expect("CHECK: nothing in OUT", String(await told.call()).contains("OUT"))
	App.wall.add("wave", 0)
	App.wall.add("level", 0)
	App.wall.add("envelope", 1)
	App.wall.add("notes", 1)
	App.wall.plug("level", "out", "out", "left")
	await wait(0.2)
	expect("CHECK: nothing goes into LEVEL", String(await told.call()).contains("LEVEL"))
	App.wall.plug("wave", "saw", "level", "in")
	App.wall.plug("envelope", "out", "level", "by")
	await wait(0.2)
	expect("CHECK: nobody tells the envelope", String(await told.call()).contains("ENVELOPE"))
	App.wall.plug("notes", "gate", "envelope", "gate")
	await wait(0.2)
	expect("CHECK: NOTES waits for a key", String(await told.call()).contains("NOTES"))
	App.press("t", 60)
	await wait(0.4)
	expect("CHECK: all is well", String(await told.call()).contains("well"))
	App.release("t")
	# the keys
	await tap_named("wall_keys")
	await frames(3)
	expect("KEYS brings the keys", main.keys.is_visible_in_tree() and v.is_visible_in_tree())
	await touch(0, key(64), true)
	var played: float = await wall_level(0.4)
	expect("and they play the wall (%.3f, %.2f)" % [played, App.wall.light("notes", 1)], played > 0.02 and App.wall.light("notes", 1) > 0.5)
	await touch(0, key(64), false)
	await tap_named("wall_keys")
	await frames(3)
	expect("KEYS puts them away", not main.keys.is_visible_in_tree())


func _check_wall_lists() -> void:
	var v: Control = main.wall
	App.wall.clear()
	App.wall.add("drum", 0)
	var mine: Array = (App.wall.now()["mods"] as Array).map(func(m: Dictionary) -> String: return m["id"])
	await tap_named("wall_list")
	await frames(4)
	expect("WALLS shows the list", main.panels.is_open())
	await tap_tile("wall_by_itself")
	await frames(4)
	expect("a tap on one puts it up", String(App.wall.now()["name"]) == "The wall plays itself" and not main.panels.is_open() and cable_list().size() == 16 and App.song["bpm"] == 112.0)
	await wait(0.4)                              # (the sound of the one before has to go first)
	var early: float = await wall_level()
	expect("it waits for PLAY (%.3f)" % early, early < 0.01)
	App.toggle_play()
	expect("and then plays itself", await wall_level(1.2) > 0.1)
	App.stop()
	await tap_named("wall_undo")
	expect("UNDO brings the old one back", (App.wall.now()["mods"] as Array).map(func(m: Dictionary) -> String: return m["id"]) == mine)
	# where there is a piece already, the wall joins it and not the other way round
	App.set_tempo(136.0)
	App.set_key(4)
	App.set_scale("minor")
	App.set_step(3, [64], 2)
	await tap_named("wall_list")
	await frames(4)
	await tap_tile("wall_bells")
	await frames(4)
	expect("a wall leaves the tempo and the key of a piece alone", String(App.wall.now()["name"]) == "Bells in the hall" and App.song["bpm"] == 136.0 and int(App.song["key"]) == 4 and App.song["scale"] == "minor")
	App.clear_pattern("notes")
	# all of them can be read, and are heard
	var silent := PackedStringArray()
	var wrong: Array = []
	App.engine.drum_on = true
	for w: Dictionary in App.wall.list():
		if w["mine"]:
			continue
		App.wall.open(w["id"])
		Wall.from_file(App.wall._read(w["id"]), wrong)
		App.toggle_play()
		App.press("t", 60)
		for m: Dictionary in App.wall.now()["mods"]:
			if m["kind"] == "finger":
				App.wall.finger(m["id"], Vector2(0.5, 0.5), true)
		var high := 0.0
		for i in 14:
			high = maxf(high, await wall_level(0.25))
			if high > 0.03:
				break
		if high < 0.03:
			silent.append(w["id"])
		App.release("t")
		App.stop()
	expect("every ready-made wall is heard %s%s" % [", ".join(silent), ", ".join(PackedStringArray(wrong))], silent.is_empty() and wrong.is_empty() and App.wall.list().size() >= 17)
	# one's own
	App.wall.open("dice")
	App.wall.set_knob("string", 0, 0.33)
	var kept: String = App.wall.keep("Test wall")
	App.wall.open("first")
	expect("one's own can be kept", App.wall.open(kept) and is_equal_approx(float(Wall.find(App.wall.now(), "string")["k"][0]), 0.33) and cable_list().size() == 17)
	# which is a text file that can be changed, sent, and taken in
	var path := "user://mods/walls/%s.json" % kept.trim_prefix("my:")
	var text := FileAccess.get_file_as_string(path)
	expect("it is a file of one's own", App.mods.user_files().any(func(f: Array) -> bool: return f[0] == "walls" and path.ends_with(f[1])) and main.panels.Mods.folder_for(text) == "walls")
	main.panels._edit(path)
	await frames(3)
	main.panels._editor.text = text.replace("dice.value > scale.in", "dice.valve > scale.in")
	main.panels._save_and_run()
	await frames(3)
	expect("a cable with a mistake in it is found", main.panels.is_open() and App.wall.now()["cables"].size() == 17)
	App.set_mode("synth")
	main.panels._editor.text = text.replace("dice.value > scale.in", "dice.smooth > scale.in")
	main.panels._save_and_run()
	await frames(3)
	expect("without one it is put up", not main.panels.is_open() and App.mode == "wall" and App.wall.has_cable("dice.smooth > scale.in"))
	App.wall.forget(kept)
	expect("and forgotten", App.wall.list().all(func(w: Dictionary) -> bool: return not w["mine"] or w["id"] != kept))
	# a project written down as a style takes its wall along
	var Styles = load("res://core/styles.gd")
	var was: Dictionary = App.wall.now().duplicate(true)
	var said: PackedStringArray = []
	var back: Dictionary = Styles.to_song(JSON.parse_string(Styles.text_of(Styles.from_song(App.song, App.library, "x"))), App.library, said)
	expect("a style keeps the wall %s" % ", ".join(said), Wall.same(back["wall"], was) and back["wall"]["on"] and said.is_empty())
	App.new_project()
	App.set_mode("wall")
	App.set_mode("synth")
	expect("and one without a wall says nothing about it", not Styles.from_song(App.song, App.library, "x").has("wall"))
	App.set_mode("wall")
	v.show_start()


func _check_wall_and_rest() -> void:
	# a wall goes with the project
	App.new_project()
	App.set_mode("wall")
	App.wall.open("bells")
	App.wall.set_knob("wave", 0, 0.5)
	var was: String = JSON.stringify(App.wall.now())
	App.project_name = "test-wall"
	await App.save_project("test-wall")
	App.new_project()
	expect("a new project has the first wall, switched off", String(App.wall.now()["name"]) == String(Wall.FIRST["name"]) and not App.wall.is_on())
	await App.load_project("test-wall")
	expect("a project keeps its wall", JSON.stringify(App.wall.now()) == was and App.wall.is_on())
	App.delete_project("test-wall")
	# leaving: a wall nobody has touched goes off, another one stays
	App.new_project()
	App.set_mode("wall")
	expect("WALL switches itself on", App.wall.is_on())
	App.set_mode("synth")
	expect("and off again, if nobody has touched it", not App.wall.is_on())
	App.set_mode("wall")
	App.wall.clear()
	App.wall.add("wave", 0)
	App.wall.plug("wave", "saw", "out", "left")
	App.set_mode("synth")
	expect("one that somebody has built goes on sounding", App.wall.is_on() and await wall_level() > 0.05)
	App.stop()
	await frames(2)
	expect("STOP silences it when nothing else runs", not App.wall.is_on())
	await wait(0.4)
	expect("so that it is quiet", await wall_level() < 0.001)
	App.stop()
	App.set_mode("wall")
	expect("back in WALL it is on again", App.wall.is_on() and await wall_level() > 0.05)
	# a silent wall is not turned off by STOP
	App.wall.open("by_itself")
	await wait(0.6)
	App.stop()
	expect("STOP leaves a silent wall alone", App.wall.is_on())
	# the mixer
	App.set_mode("mix")
	await frames(3)
	App.toggle_play()
	expect("heard in MIX", await wall_level(0.8) > 0.05)
	App.toggle_part_mute(App.WALL_PART)
	await wait(0.3)
	expect("its fader can be muted", await wall_level(0.6) < 0.01)
	App.toggle_part_mute(App.WALL_PART)
	App.stop()
	# a section of a song can do without it
	App.set_mode("song")
	await frames(3)
	App.song["chain"] = [App.Chain.section(0, 1, "With"), App.Chain.section(0, 1, "Without", ["wall"])]
	App.sel_section = 0
	App.apply_chain()
	App.set_tempo(200.0)
	App.engine.seek(0)
	App.toggle_play()
	await wait(0.25)
	var with: float = await wall_level(0.7)
	var until := Time.get_ticks_msec() + 4000
	while App.engine.section != 1 and Time.get_ticks_msec() < until:
		await frames(1)
	await wait(0.35)
	var without: float = await wall_level(0.5)
	expect("a section can leave it out (%.3f, then %.3f)" % [with, without], with > 0.03 and without < with * 0.25)
	App.stop()
	# on the tape: everything that is heard is recorded
	App.new_project()
	App.set_mode("wall")
	App.wall.open("by_itself")
	App.engine.count_in_beats = 0
	App.toggle_record()
	await wait(1.5)
	App.stop()
	expect("the wall can be recorded on tape", App.engine.tape_has(int(App.song["track"])))
	App.engine.tape_clear()
