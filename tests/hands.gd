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
	main._go_back()
	expect("the back gesture closes them", not main.panels.is_open())
	# tapping the screen flips to the visual and back
	await tap(at(main.screen))
	expect("tapping the screen shows a visual", App.view_visual)
	main._go_back()
	expect("the back gesture returns from it", not App.view_visual)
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
