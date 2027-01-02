extends Node
## Pretend fingers, mouse and keyboard for the tests. Everything goes through
## Godot's normal input path, aimed at the middle of a control wherever the
## layout has put it.

var main: Control
var fails := 0


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func frames(n: int = 2) -> void:
	for i in n:
		await get_tree().process_frame


func expect(what: String, ok: bool) -> bool:
	print("  %s  %s" % ["pass" if ok else "FAIL", what])
	if not ok:
		fails += 1
	return ok


## Where a spot on a control is on the real window, in pixels.
func at(c: Control, where: Vector2 = Vector2(0.5, 0.5)) -> Vector2:
	return get_viewport().get_final_transform() * (c.get_global_transform_with_canvas() * (c.size * where))


## The same for a place on a control in its own units.
func inside(c: Control, spot: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * (c.get_global_transform_with_canvas() * spot)


## Where a note is on the piano keys.
func key(note: int) -> Vector2:
	var k: Control = main.keys
	for y in [0.85, 0.3]:
		for i in 400:
			var where := Vector2((i + 0.5) / 400.0, y)
			if k.note_at(k.size * where) == note:
				# step to the middle of the key
				var j := i
				while j < 399 and k.note_at(k.size * Vector2((j + 1.5) / 400.0, y)) == note:
					j += 1
				return at(k, Vector2((i + j + 1.0) / 800.0, y))
	return at(k)


func mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)
	await frames()


func press(c: Control) -> void:
	await mouse(at(c), true)
	await mouse(at(c), false)


func mouse_move(pos: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	await frames()


func touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
	await frames()


func drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)
	await frames()


func tap(pos: Vector2, index: int = 0) -> void:
	await touch(index, pos, true)
	await touch(index, pos, false)


func type(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
	await frames()


## The visible control a lesson would call `name`.
func named(name: String) -> Control:
	for w in main.find_children("*", "Control", true, false):
		if "hint_name" in w and w.hint_name == name and w.is_visible_in_tree() and w.size.x > 4.0:
			return w
	push_error("There is no \"%s\" to be seen." % name)
	return main


func tap_named(name: String) -> void:
	await tap(at(named(name)))
	await frames(2)


## The same for a tile in a list, which may have to be scrolled to.
func tap_tile(name: String) -> void:
	var t := named(name)
	if t.has_method("show_up"):
		t.show_up()
		await frames(3)
	await tap(at(t))
	await frames(2)


func press_button(text: String) -> bool:
	var b := find_button(main.panels, text)
	if b == null:
		return expect("a button \"%s\"" % text, false)
	b.pressed.emit()
	await frames(3)
	return true


## The first visible button inside a panel whose words start with `text`.
func find_button(under: Node, text: String) -> Button:
	for c in under.get_children():
		if c is Button and c.is_visible_in_tree() and c.text.begins_with(text):
			return c
		var deeper := find_button(c, text)
		if deeper != null:
			return deeper
	return null


## The checks themselves: every kind of control, by finger, mouse and keyboard.
func check_input() -> void:
	var before_all := fails
	print("input tests")
	main.lanes.patience = 60000            # a virtual phone taps very slowly
	main.panels.close()
	App.set_mode("synth")
	App.set_octave(4)
	App.set_chord(0)
	App.set_lock(false)
	App.set_page(0)
	var c4 := key(60)
	var d4 := key(62)
	var e4 := key(64)
	var g4 := key(67)
	await mouse(c4, true)
	expect("mouse press plays C4", App.sounding_notes() == [60])
	await mouse_move(d4, d4 - c4)
	expect("dragging the mouse slides to D4", App.sounding_notes() == [62])
	await mouse(d4, false)
	expect("mouse release stops the note", App.sounding_notes().is_empty())
	# mouse on a knob
	var knob := at(main.knobs[2])
	var before := float(App.knob_info()[2]["value"])
	await mouse(knob, true)
	await mouse_move(knob + Vector2(0, 40), Vector2(0, 40))
	await mouse(knob + Vector2(0, 40), false)
	var after := float(App.knob_info()[2]["value"])
	expect("dragging knob 3 down lowers it (%.2f to %.2f)" % [before, after], after < before - 0.1)
	App.set_knob(2, before)
	# three fingers at once
	await touch(0, c4, true)
	await touch(1, e4, true)
	await touch(2, g4, true)
	expect("three fingers play a C major chord", App.sounding_notes() == [60, 64, 67])
	await drag(0, d4, d4 - c4)
	expect("sliding one finger changes only its note", App.sounding_notes() == [62, 64, 67])
	await touch(1, e4, false)
	expect("lifting one finger stops only its note", App.sounding_notes() == [62, 67])
	await touch(0, d4, false)
	await touch(2, g4, false)
	expect("all fingers up is silence", App.sounding_notes().is_empty())
	# a finger on a knob while another holds a note
	await touch(0, c4, true)
	await touch(1, knob, true)
	await drag(1, knob + Vector2(0, -30), Vector2(0, -30))
	var moved := float(App.knob_info()[2]["value"])
	await touch(1, knob + Vector2(0, -30), false)
	expect("one finger turns a knob while another holds a key", moved > before + 0.05 and App.sounding_notes() == [60])
	await touch(0, c4, false)
	App.set_knob(2, before)
	# a touch on a button must count once, not twice
	var loop_before := bool(App.song["loop_on"])
	await tap(at(main.btn_loop))
	expect("touching LOOP toggles it once", bool(App.song["loop_on"]) != loop_before)
	expect("the LOOP button's light follows", main.btn_loop.lit == bool(App.song["loop_on"]))
	App.set_loop_on(loop_before)
	# selectors: arrows step, the middle opens the list
	var slot := int(App.song["slot"])
	await tap(at(main.ctx["sound"], Vector2(0.95, 0.5)))
	expect("the right arrow of SOUND picks the next sound", int(App.song["slot"]) == (slot + 1) % 8)
	await tap(at(main.ctx["sound"], Vector2(0.05, 0.5)))
	expect("the left arrow goes back", int(App.song["slot"]) == slot)
	await tap(at(main.ctx["sound"]))
	expect("the middle of SOUND opens the list", main.panels.is_open())
	main.panels.close()
	# tempo: drag
	var bpm := int(App.song["bpm"])
	var tpos := at(main.tempo)
	await touch(0, tpos, true)
	await drag(0, tpos + Vector2(0, -40), Vector2(0, -40))
	await touch(0, tpos + Vector2(0, -40), false)
	expect("dragging the tempo up makes it faster (%d to %d)" % [bpm, int(App.song["bpm"])], int(App.song["bpm"]) > bpm)
	App.set_tempo(bpm)
	# drum mode
	await tap(at(main.mode_btns["drum"]))
	expect("touching DRUM switches mode", App.mode == "drum")
	await tap(at(main.pads, Vector2(0.375, 0.75)))
	expect("touching the SNARE pad selects it", App.sel_drum == 1)
	var row_before := int(App.cur_pattern()["drums"][1][2])
	await tap(at(main.ctx["steps"], Vector2(2.5 / 16.0, 0.5)))
	expect("touching step 3 switches it on", int(App.cur_pattern()["drums"][1][2]) == (row_before + 1) % 3)
	App.set_drum_step(1, 2, row_before)
	await _check_fam()
	await _check_fx()
	App.set_mode("synth")
	# panels
	main.panels.open("learn")
	await wait(0.15)
	await tap(at(find_button(main.panels, "Close")))
	await wait(0.1)
	expect("touching Close shuts the panel", not main.panels.is_open())
	await tap(at(main.btn_menu))
	expect("MENU opens the panels", main.panels.is_open())
	App.toast.emit("a message")
	expect("a message shows in the open panel", main.panels._notice.text == "a message" and main.panels._notice.is_visible_in_tree())
	main._go_back()
	expect("the back gesture closes them", not main.panels.is_open())
	# tapping the screen flips to the visual and back
	await tap(at(main.screen))
	expect("tapping the screen shows a visual", App.view_visual)
	main._go_back()
	expect("the back gesture returns from it", not App.view_visual)
	# the first lesson asks for middle C: a wrong key, then the right one
	await main.lessons.start("01_hello")
	main.lessons.next()
	await tap(key(62))
	expect("a wrong key gets a hint", main.lessons.index == 1 and String(main.info.lesson_plan()["note"]).begins_with("That was D4."))
	await tap(key(60))
	await frames(3)
	expect("the right key gets its remark", main.lessons.solved and main.info.lesson_plan()["words"] == main.lessons.step()["after"])
	await wait((main.lessons._advance_at - Time.get_ticks_msec()) / 1000.0 + 0.2)
	expect("and the lesson moves on by itself", main.lessons.index == 2)
	# one accidental back gesture only says so, and two leave the lesson
	main._leave_at = 0
	main._go_back()
	expect("one back gesture stays in the lesson and says so", main.lessons.active() and main.info.lesson_plan()["note"].begins_with("Go back once more"))
	main._go_back()
	expect("a second one leaves the lesson, not the app", not main.lessons.active() and main._leave_at == 0)
	print("INPUT OK" if fails == before_all else "INPUT FAILED (%d)" % (fails - before_all))


func _check_fam() -> void:
	if not App.engine.FULL:
		return
	await tap(at(main.mode_btns["fam"]))
	expect("touching FAM switches mode", App.mode == "fam")
	App.set_part("voice")
	App.set_lane("note")
	App.clear_pattern("fam")
	var lamps := 0.12
	await tap(at(main.lanes, Vector2(4.5 / 16.0, lamps)))
	expect("a tap on step 5's lamp switches it on", int(App.fam()["v"]["on"][4]) > 0)
	# draw a rising line across the first eight steps
	var from := Vector2(0.5 / 16.0, 0.95)
	var pos := at(main.lanes, from)
	await touch(0, pos, true)
	for i in range(1, 8):
		var next := at(main.lanes, Vector2((i + 0.5) / 16.0, 0.95 - i * 0.08))
		await drag(0, next, next - pos)
		pos = next
	await touch(0, pos, false)
	var degs: Array = App.fam()["v"]["deg"]
	expect("drawing across the steps makes a rising tune %s" % str(degs.slice(0, 8)), int(degs[7]) > int(degs[4]) and int(degs[4]) > int(degs[0]))
	# hold a step and turn a knob: that step keeps its own value
	var knob := at(main.knobs[2])
	await touch(0, at(main.lanes, Vector2(4.5 / 16.0, lamps)), true)
	await touch(1, knob, true)
	await drag(1, knob + Vector2(0, 30), Vector2(0, 30))
	await touch(1, knob + Vector2(0, 30), false)
	await touch(0, at(main.lanes, Vector2(4.5 / 16.0, lamps)), false)
	expect("holding a step while turning a knob gives that step its own value", not (App.fam()["v"]["locks"][4] as Dictionary).is_empty())
	expect("and leaves the step switched on", int(App.fam()["v"]["on"][4]) > 0)
	await tap(at(main.ctx["cables"]))
	expect("CABLES shows the sockets", main.cables.visible)
	var out: Vector2 = main.cables._source_pos(1) / main.cables.size
	var into: Vector2 = main.cables._jack_pos(4) / main.cables.size
	var a := at(main.cables, out)
	var b := at(main.cables, into)
	await touch(0, a, true)
	await drag(0, (a + b) * 0.5, (b - a) * 0.5)
	await drag(0, b, (b - a) * 0.5)
	await touch(0, b, false)
	expect("dragging from a source to a socket plugs in a cable", int(App.fam()["cables"]["c"][4][0]) == 1)
	App.set_cable(4, 0)
	await tap(at(main.ctx["dice"]))
	var before := str(App.fam())
	await tap(at(main.dice, main.dice._rect(0).get_center() / main.dice.size))
	expect("a die rolls something new", str(App.fam()) != before)
	App.undo_dice()
	expect("UNDO brings the old one back", str(App.fam()) == before)
	# a sound picked from the list is heard, and stops by itself (this one would ring forever)
	App.stop()
	App.set_part("voice")
	main.panels.open("famsound")
	await wait(0.1)
	await tap(at(find_button(main.panels, "Organ")))
	await wait(0.2)
	var heard: float = App.engine.out_peak
	await wait(2.5)
	expect("picking a voice plays a short taste of it (%.3f, then %.4f)" % [heard, App.engine.out_peak], heard > 0.02 and App.engine.out_peak < 0.01)
	main.panels.close()
	App.set_surface("steps")
	App.clear_pattern("fam")


func _check_fx() -> void:
	if not App.engine.FULL:
		return
	await tap(at(main.mode_btns["fx"]))
	var a := at(main.fxpads, main.fxpads._rect(9).get_center() / main.fxpads.size)
	var b := at(main.fxpads, main.fxpads._rect(1).get_center() / main.fxpads.size)
	await touch(0, a, true)
	await touch(1, b, true)
	expect("two fingers hold two FX pads", App.held_fx_bits() == ((1 << 9) | (1 << 1)))
	await touch(0, a, false)
	expect("lifting one leaves the other", App.held_fx_bits() == 1 << 1)
	await touch(1, b, false)
	expect("lifting both lets go", App.held_fx_bits() == 0)


## The lessons that compare two versions: the clips fit the tempo, the buttons
## switch between them, and a question wants the right answer.
func check_two_versions() -> void:
	const Clips = preload("res://core/clips.gd")
	var lp: Node = main.lessons
	await lp.start("sound_04_loose")
	await wait(0.3)
	var whole := Clips.BAR * Clips.BARS
	var clip: PackedFloat32Array = Clips.samples("drums_main")
	var loud := 0.0
	for i in range(0, whole, 7):
		loud = maxf(loud, absf(clip[i]))
	expect("a clip is eight bars long and has sound in it", clip.size() == whole and loud > 0.1)
	expect("the loop is exactly as long as the clips", App.engine.loop_a == 0 and App.engine.loop_b == whole)
	expect("the first version is on", float(App.song["levels"][0]) > 0.7 and float(App.song["levels"][1]) < 0.01)
	await press(main.info._b)
	await wait(0.4)
	expect("the B button brings in the other one", float(App.song["levels"][0]) < 0.01 and float(App.song["levels"][1]) > 0.7)
	expect("and the step stays put for more listening", lp.solved and lp.index == 0)
	lp.next()
	await wait(0.1)
	expect("a question hides the names", main.info._a.text == "A" and main.info._b.text == "B" and main.info._pick.visible)
	var right: int = lp._order.find(0)
	lp.pick()
	expect("it wants both to be heard first", not lp._s.has("picked"))
	lp.hear(1)
	lp.hear(1 - right)
	lp.pick()
	await wait(0.1)
	expect("the wrong one is turned down", not lp.solved)
	lp.hear(right)
	await press(main.info._pick)
	await wait(0.2)
	expect("the right one is accepted, and the names appear", lp.solved and [main.info._a.text, main.info._b.text].has("STIFF"))
	lp.stop()
	expect("leaving stops the music but keeps the tape", not App.engine.playing and App.engine.tape_has(0))
	await lp.start("07_beat")
	await wait(0.2)
	expect("other lessons find an empty tape and the usual mixer", not App.engine.tape_has(0) and float(App.song["levels"][1]) > 0.7 and int(App.song["loop_bars"]) == 4)
	lp.stop()


## The maps of the lessons on genres: tapping, muting, leafing, building, and
## whether each example fits its clips.
func check_maps() -> void:
	const Clips = preload("res://core/clips.gd")
	const Songs = preload("res://core/songs.gd")
	var lp: Node = main.lessons
	var map: Control = main.song_map
	# the examples and the clips they are made of
	var bad: PackedStringArray = []
	for id: String in Songs.all_ids():
		var m := Songs.find(id)
		if m["kind"] == "chart":
			for r: Dictionary in m["rows"]:
				var play := Songs.find(r["play"][0])
				if play.is_empty() or Songs.length(play) < float(r["play"][1]) + float(r["play"][2]):
					bad.append("%s: %s plays nothing" % [id, r["name"]])
			continue
		var long := Songs.length(m)
		for r: Dictionary in m["rows"]:
			for b: Array in r["blocks"]:
				if float(b[0]) < 0.0 or float(b[0]) + float(b[1]) > long + 0.01:
					bad.append("%s: a block of %s reaches past the end" % [id, r["name"]])
			if m["kind"] != "song":
				continue
			var end := 0
			var filled := 0
			for p: Array in r["parts"]:
				if Clips.samples(p[0]).size() != int(m["bar"]) * Clips.BARS:
					bad.append("%s: %s has another bar length" % [id, p[0]])
				if int(p[1]) < end:
					bad.append("%s: the parts of %s overlap" % [id, r["name"]])
				end = int(p[1]) + int(p[2])
				filled += int(p[2])
			var drawn := 0.0
			for b: Array in r["blocks"]:
				drawn += float(b[1])
			if end > long or absf(drawn - filled) > 0.01:
				bad.append("%s: what is drawn for %s is not what plays" % [id, r["name"]])
		if m["kind"] == "song" and absf(Songs.length(m) * int(m["bar"]) / 44100.0) > 470.0:
			bad.append("%s is longer than the tape" % id)
	Clips.forget()
	for b in bad:
		print("  ", b)
	expect("the maps and their clips agree", bad.is_empty())

	await lp.start("genre_01_map")
	await wait(0.2)
	var spot := func(bar: float, row: int) -> Vector2:                 # row -1: the names of the sections
		map._measure()
		return inside(map, Vector2(map._x(bar), map._top + map._head + map._row_h() * (row + 0.5) if row >= 0 else map._top + 8.0))
	var name_of := func(row: int) -> Vector2:
		map._measure()
		return inside(map, Vector2(20.0, map._top + map._head + map._row_h() * (row + 0.5)))
	var bar_len := Songs.bar_samples(App.song_map)
	expect("the map takes the place of the keys", map.visible and not main.keys.visible and not main.context.visible)
	await tap(spot.call(60.0, -1))
	await wait(0.15)
	expect("tapping a section plays from its start", App.engine.playing and App.map_bar() >= 55.9 and App.map_bar() < 57.5)
	lp._enter(3)
	await wait(0.1)
	expect("a loop on the map is exact", App.engine.loop_a == int(16 * bar_len) and App.engine.loop_b == int(32 * bar_len))
	await tap(name_of.call(0))
	expect("tapping a name mutes the layer", int(App.song["mutes"][0]) == 1)
	App.autosave_tape()
	expect("a song this long is not written to the disk", not FileAccess.file_exists("user://autosave_track1.wav"))
	await lp.start("genre_05_fifteen")
	await wait(0.1)
	map._measure()
	var before: String = App.song_map["id"]
	await tap(inside(map, (map._arrows()[1] as Rect2).get_center()))
	expect("the arrows leaf through the maps", App.song_map["id"] != before and not App.engine.tape_has(0))
	await lp.start("genre_06_family")
	await wait(0.1)
	await tap(name_of.call(3))
	expect("a name on a chart plays its example", App.engine.playing and App.engine.tape_has(0) and int(App.song["bpm"]) == 165)
	await lp.start("genre_09_breakcore")
	lp._enter(5)
	await wait(0.1)
	await tap(spot.call(78.0, 1))
	expect("a section of two bars can be hit from beside it", lp._s.get("last_tap", -1) == 4 and int(App.map_bar()) == 79)
	await lp.start("genre_15_build")
	await wait(0.1)
	await touch(0, spot.call(4.0, 2), true)
	await drag(0, spot.call(12.0, 2), spot.call(12.0, 2) - spot.call(4.0, 2))
	await touch(0, spot.call(12.0, 2), false)
	expect("squares can be painted", App.song_map["rows"][2]["on"].slice(0, 3).map(func(x): return int(x)) == [1, 1, 0] and App.engine.tape_has(2))
	await tap(spot.call(4.0, 2))
	expect("and switched off again", lp.map_words().contains("BED: bars 9-16;"))
	lp.stop()
	expect("leaving gives the keys and the tape back", main.keys.visible and not map.visible)
	expect("with nothing left on it", not App.engine.tape_has(2) and int(App.song["bpm"]) == 100)
	await lp.start("genre_07_jungle")
	await wait(0.1)
	App.new_project()
	expect("another project ends the lesson", not lp.active() and App.song_map.is_empty())


## Whatever a lesson points at has to be on the screen when it points.
func check_pointers() -> void:
	var lp: Node = main.lessons
	var bad: PackedStringArray = []
	var pointed := 0
	for l: Dictionary in lp.lessons:
		if lp.current != l:
			await lp.start(String(l["id"]))
		for i in (l["steps"] as Array).size():
			if i > 0:
				lp._enter(i)
			await get_tree().process_frame
			await get_tree().process_frame
			var where := "%s step %d" % [l["id"], i + 1]
			var points: Array = App.hint.get("controls", [])
			var door: bool = points.any(func(c): return String(c).get_slice("_", 0) in ["surface", "page", "mode", "grid"] and _points_at(String(c)))
			for c in points:
				pointed += 1
				if not door and not _points_at(String(c)):       # behind a door is fine
					bad.append("%s: nothing to see of \"%s\" (%s, %s)" % [where, c, App.mode, App.page_name()])
			var steps: Array = App.hint.get("steps", [])
			if not steps.is_empty():
				pointed += 1
				if App.big and App.mode == "drum":
					bad.append("%s: lit steps, but the big grid is open" % where)
				elif not App.mode in ["drum", "seq", "fam"]:
					bad.append("%s: lit steps in %s" % [where, App.mode])
				for s in steps:
					if int(s) >= 16:
						bad.append("%s: step %d is not on this bar" % [where, s])
			for c in App.hint.get("cells", []):
				pointed += 1
				if not App.big:
					bad.append("%s: squares, but no big grid" % where)
				elif App.mode == "seq" and main.grid._note_row(int(c[0])) in [-1, 1000]:
					bad.append("%s: note %d is not in the grid" % [where, c[0]])
				@warning_ignore("integer_division")
				if int(c[1]) / 16 != App.bar:
					bad.append("%s: step %d is in another bar" % [where, c[1]])
			if not (App.hint.get("fx", []) as Array).is_empty() and not main.fxpads.is_visible_in_tree():
				bad.append("%s: no FX pads to be seen" % where)
			if not (App.hint.get("pads", []) as Array).is_empty() and not main.pads.is_visible_in_tree():
				bad.append("%s: no drum pads to be seen" % where)
			if not (App.hint.get("keys", []) as Array).is_empty() and not main.keys.is_visible_in_tree() and not main.ruler.is_visible_in_tree():
				bad.append("%s: no keys to be seen" % where)
			var w: Dictionary = lp._wait()               # and on as if it had been done
			if w.get("choose") is bool:
				lp.choose(0)
			if w.has("surface"):
				App.set_surface(String(w["surface"]))
			if w.has("grid"):
				main._set_big(bool(w["grid"]))
			if w.has("moves_view"):
				lp._do(["moves_view", w["moves_view"]])
			if w.has("bank"):
				App.set_fx_bank(int(w["bank"]) - 1)
			lp._hang_for_them()
	lp.stop()
	App.stop()
	for b in bad:
		print("    ", b)
	print("  %d pointers followed" % pointed)
	expect("everything a lesson points at can be seen", bad.is_empty())


func _points_at(what: String) -> bool:
	if what == "screen":
		return main.screen.is_visible_in_tree()
	if what == "moves_add":
		return main.lines.is_visible_in_tree()
	if what.begins_with("trick_"):
		return main.tricks.is_visible_in_tree()
	if what.begins_with("plug_") or what.begins_with("socket_"):
		return main.bay.is_visible_in_tree()
	if what.begins_with("page_"):
		return main.tabs.is_visible_in_tree() and main.tabs.names.has(what.substr(5))
	if what.begins_with("part_") and main.faders.is_visible_in_tree() and App.Chain.PARTS.has(what.substr(5)):
		return true
	if what.begins_with("dice_"):
		return main.dice.is_visible_in_tree()
	if what.contains(":"):                       # a place on the wall, "in:filter.cutoff"
		return main.wall.is_visible_in_tree() and _hangs_there(what)
	if what.begins_with("tile_"):                # behind ADD
		return _points_at("wall_add") and App.Wall.ORDER.has(what.substr(5))
	if what in ["wall_amount", "wall_turn", "wall_copy", "wall_remove", "wall_pull_out"]:      # in the note beside a plug or a module
		return main.wall.is_visible_in_tree()
	var all := Rect2(Vector2.ZERO, main.size).grow(2.0)
	for w in main.find_children("*", "Control", true, false):
		if "hint_name" in w and w.hint_name == what and w.is_visible_in_tree() and w.size.x > 4.0 and all.encloses(w.get_global_rect()):
			return true
	return false


## Is there such a socket, knob, module or screen on the wall? A copy that the step asks for counts.
func _hangs_there(what: String) -> bool:
	var id := what.get_slice(":", 1).get_slice(".", 0)
	var name := what.get_slice(":", 1).get_slice(".", 1)
	if App.Wall.index_of(App.wall.now(), id) < 0 and not (App.hint.get("controls", []) as Array).has("wall_copy"):
		return false
	match what.get_slice(":", 0):
		"in": return App.Wall.place_in(App.Wall.kind_of(id), "ins", name) >= 0
		"out": return App.Wall.place_in(App.Wall.kind_of(id), "outs", name) >= 0
		"knob": return App.Wall.place_in(App.Wall.kind_of(id), "knobs", name) >= 0
		"screen": return App.Wall.KINDS[App.Wall.kind_of(id)].has("screen")
	return what.begins_with("mod:")


## Every step of every lesson, with every remark the teacher can make about it:
## nothing cut off, nothing under a button, letters big enough to read.
func check_strip() -> void:
	var font := ThemeDB.fallback_font
	var lp: Node = main.lessons
	var strip: Control = main.info
	var least := 13 if main.compact else 14
	var bad: PackedStringArray = []
	var sizes := {}
	var tight := 0
	for l: Dictionary in lp.lessons:
		if lp.current != l:
			await lp.start(String(l["id"]))
		for i in (l["steps"] as Array).size():
			if i > 0:
				lp._enter(i)
			await get_tree().process_frame
			var st: Dictionary = lp.step()
			var where := "%s step %d" % [l["id"], i + 1]
			var said: Array = [["", true]]
			var w: Dictionary = lp._wait()
			if w.has("note"):
				said.append(["That was A#4. Look for the glowing key.", false])
			if w.has("seq"):
				said.append(["That was A#. Next is G#.", false])
			if st.has("after"):
				said.append([String(st["after"]), true])
			if w.has("section"):
				said.append([String(st.get("wrong", "Not that one.")), false])
			if w.has("pick"):
				said.append(["Listen to the other one first.", false])
				said.append([String(st.get("wrong", "It's the other one. Switch back and forth.")), false])
			said.append(["Go back once more to leave the lesson.", null])
			for s: Array in said:
				strip._toast_until = 0
				lp.feedback = ""
				lp.solved = false
				if s[1] == null:
					strip.show_toast(s[0])
				else:
					lp.feedback = s[0]
					lp.feedback_good = s[1]
					lp.solved = s[1] and s[0] != ""
				strip._layout()
				var plan: Dictionary = strip.lesson_plan()
				var fs: int = absi(plan["size"])
				sizes[fs] = int(sizes.get(fs, 0)) + 1
				var box: Vector2 = font.get_multiline_string_size(plan["words"], HORIZONTAL_ALIGNMENT_LEFT, plan["room"], fs)
				var left := strip.size.x
				for b: Control in [strip._close, strip._next, strip._back, strip._hear, strip._pick, strip._b, strip._a]:
					if b.visible:
						left = minf(left, b.position.x)
				if fs < least or box.y > strip.size.y - 6.0:
					bad.append("%s: letters of %d for %d characters" % [where, fs, String(plan["words"]).length()])
				if 10.0 + box.x > left - 2.0:
					bad.append("%s: the words reach under a button" % where)
				if plan["size"] < 0:
					tight += 1
				if plan["remark"]:
					var text := String(plan["note"])
					var room: float = plan["note_room"]
					if plan["size"] < 0:
						room = strip.size.x - 8.0 - strip._words_end
						if text.contains(". "):
							text = text.get_slice(". ", 0) + "."
					if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > room:
						bad.append("%s: no room for \"%s\"" % [where, text])
	strip._toast_until = 0
	lp.stop()
	print("  letter sizes over all steps and remarks: %s, %d without a line above" % [sizes, tight])
	for b in bad:
		print("    ", b)
	expect("every lesson text can be read whole, clear of the buttons", bad.is_empty())
