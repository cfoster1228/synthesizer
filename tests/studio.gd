extends "res://tests/wall_hands.gd"
## Checks for what came with version 0.3, by finger where a finger does it:
## the big grid, the four tracks, the song, the faders, CATCH, the second dozen
## of FX pads, sounds and kits of one's own, drawing, MIDI, home-made
## controllers, and whether a project from an older version still opens.

const Patterns = preload("res://core/patterns.gd")
const Moves = preload("res://core/moves.gd")
const Chain = preload("res://core/chain.gd")
const Files = preload("res://core/files.gd")
const NewSong = preload("res://core/song.gd")
const Cfg = preload("res://core/config.gd")
const Zip = preload("res://core/zip.gd")
const Practice = preload("res://core/music/practice.gd")


func check_studio() -> void:
	App.new_project()
	App.stop()
	await _check_grid()
	await _check_song()
	await _check_faders()
	await _check_catch()
	await _check_moves()
	await _check_tricks()
	await _check_plugs()
	await check_wall()
	await _check_second_pads()
	await _check_library()
	await _check_styles()
	await _check_patterns()
	await _check_drawing()
	await _check_midi()
	await _check_box()
	await _check_exports()
	await _check_old_project()
	await _check_06_project()
	_check_themes()
	App.new_project()


# ---------------------------------------------------------------- the grid

## The middle of a square of the big grid, on the window.
func square(row: int, step: int) -> Vector2:
	var g: Control = main.grid
	var cw: float = (g.size.x - g._side()) / Cfg.STEPS
	return inside(g, Vector2(g._side() + (step + 0.5) * cw, g._head() + (row + 0.5) * g._row_h()))


func _check_grid() -> void:
	App.set_mode("drum")
	await frames(3)
	await tap_named("grid_open")
	expect("GRID opens the big grid", App.big and main.grid.is_visible_in_tree())
	App.clear_pattern("all")
	App.set_pattern_bars(1)
	var drums: Array = App.cur_pattern()["drums"]
	await tap(square(2, 0))
	expect("a tap on a square sets a drum", int(drums[2][0]) == 1)
	await tap(square(2, 0))
	expect("another tap makes it loud", int(drums[2][0]) == 2)
	await tap(square(2, 0))
	expect("a third takes it away", int(drums[2][0]) == 0)
	await touch(0, square(3, 0), true)
	for s in range(1, 8):
		await drag(0, square(3, s), square(3, s) - square(3, s - 1))
	await touch(0, square(3, 7), false)
	expect("a finger drawn across paints", (drums[3] as Array).slice(0, 8).count(1) == 8 and int(drums[3][8]) == 0)
	await tap_named("pat_undo")
	expect("UNDO takes the stroke back", (App.cur_pattern()["drums"][3] as Array).count(1) == 0)
	App.set_drum_step(0, 0, 1)
	App.set_drum_step(1, 4, 1)
	await tap_named("bars")
	expect("1 BAR becomes two, with the beat in both", Patterns.bars(App.cur_pattern()) == 2 and int(App.cur_pattern()["drums"][1][20]) == 1)
	await tap_named("bar2")
	await tap(square(4, 3))
	expect("the second bar is a bar of its own", App.bar == 1 and int(App.cur_pattern()["drums"][4][19]) == 1 and int(App.cur_pattern()["drums"][4][3]) == 0)
	var before := JSON.stringify(App.cur_pattern()["drums"])
	await tap_named("vary")
	expect("VARY changes the beat", JSON.stringify(App.cur_pattern()["drums"]) != before)
	await tap_named("grid_close")
	expect("DONE closes it", not App.big and not main.grid.is_visible_in_tree())

	App.clear_pattern("all")
	App.set_pattern_bars(1)
	App.set_mode("seq")
	await frames(3)
	await tap_named("grid_open")
	await tap_named("lane_b")
	expect("B chooses the second track", int(App.song["lane"]) == 1)
	var g: Control = main.grid
	var rows: int = g.rows()
	await tap(square(rows - 1, 2))
	var st = Patterns.note_at(App.cur_pattern(), 1, 2)
	expect("a square there is a note of that track", st != null and int(st["n"][0]) == g.row_note(0) and Patterns.note_at(App.cur_pattern(), 0, 2) == null)
	await touch(0, square(rows - 3, 4), true)
	for s in range(5, 9):
		await drag(0, square(rows - 3, s), Vector2(10, 0))
	await touch(0, square(rows - 3, 8), false)
	st = Patterns.note_at(App.cur_pattern(), 1, 4)
	expect("drawing a note out makes it long", st != null and int(st["len"]) == 5)
	await tap(square(rows - 5, 4))
	expect("two notes on one step are a chord", (Patterns.note_at(App.cur_pattern(), 1, 4)["n"] as Array).size() == 2)
	await tap(square(rows - 5, 4))
	expect("and one of them goes again", (Patterns.note_at(App.cur_pattern(), 1, 4)["n"] as Array).size() == 1)
	for m in 2:
		await tap(inside(g, Vector2(g._side() + 4.5 * (g.size.x - g._side()) / 16.0, g.size.y - (1.5 - m) * g._mark_h())))
	st = Patterns.note_at(App.cur_pattern(), 1, 4)
	expect("the rows below set accent and slide", int(st["accent"]) == 1 and int(st["slide"]) == 1)
	var low := int(App.song["octave"])
	await tap_named("higher")
	expect("HIGHER moves the window up", int(App.song["octave"]) == low + 1)
	await tap_named("lower")
	await tap_named("grid_close")


# ---------------------------------------------------------------- the song

func _check_song() -> void:
	App.new_project()
	App.library.apply_style(App.library.find_style("trance"))
	App.set_mode("song")
	await frames(3)
	var chain: Array = App.song["chain"]
	var had := chain.size()
	var bars := Chain.total(chain)
	var strip: Control = main.strip
	var widths: PackedFloat32Array = strip._widths()
	await tap(inside(strip, Vector2(4.0 + widths[0] + widths[1] * 0.5 - strip._scroll, strip.size.y * 0.5)))
	expect("a tap on a block chooses it", App.sel_section == 1)
	await tap_named("rest_drums")
	expect("DRUMS rest in that section", (App.cur_section()["off"] as Array).has("drums"))
	await tap_named("rest_drums")
	expect("and play again", not (App.cur_section()["off"] as Array).has("drums"))
	await tap_named("section_copy")
	expect("COPY puts the same behind it", App.song["chain"].size() == had + 1 and App.sel_section == 2 and int(App.cur_section()["bars"]) == int(App.song["chain"][1]["bars"]))
	await tap_named("section_right")
	expect("an arrow moves it", App.sel_section == 3)
	await tap_named("section_delete")
	expect("DELETE takes it out", App.song["chain"].size() == had and Chain.total(App.song["chain"]) == bars)
	await tap_named("section_add")
	expect("ADD makes a new one", App.song["chain"].size() == had + 1)
	App.remove_section()
	App.select_section(0)
	App.set_tempo(200.0)
	App.toggle_play()
	expect("PLAY in SONG plays the song", App.engine.song_on)
	App.engine.seek(int((int(App.song["chain"][0]["bars"]) - 0.5) * Cfg.STEPS * App.engine.samples_per_step()))
	await wait(1.4)
	expect("one section follows the other", int(App.engine.section) == 1)
	App.engine.seek(int((bars - 0.4) * Cfg.STEPS * App.engine.samples_per_step()))
	await wait(1.6)
	expect("and at its end the song stops", not App.engine.playing)
	App.stop()


# --------------------------------------------------------------- the mixer

func _check_faders() -> void:
	App.set_mode("mix")
	await frames(3)
	var f: Control = main.faders
	var cw: float = f.size.x / f._count()
	var was := float(App.song["parts"]["b"]["level"])
	var from := inside(f, Vector2(2.5 * cw, f.size.y * 0.4))
	await touch(0, from, true)
	await drag(0, inside(f, Vector2(2.5 * cw, f.size.y * 0.85)), Vector2(0, 40))
	await touch(0, inside(f, Vector2(2.5 * cw, f.size.y * 0.85)), false)
	expect("a fader pulled down is quieter", float(App.song["parts"]["b"]["level"]) < was - 0.1)
	await tap(inside(f, Vector2(2.5 * cw, 12.0)))
	expect("a tap on its name mutes the part", int(App.song["parts"]["b"]["mute"]) == 1)
	await tap(inside(f, Vector2(2.5 * cw, 12.0)))
	expect("and brings it back", int(App.song["parts"]["b"]["mute"]) == 0)
	var one := inside(f, Vector2(0.5 * cw, f.size.y * 0.5))
	var two := inside(f, Vector2(3.5 * cw, f.size.y * 0.5))
	var levels := [float(App.song["parts"]["drums"]["level"]), float(App.song["parts"]["c"]["level"])]
	await touch(0, one, true)
	await touch(1, two, true)
	await drag(0, one + Vector2(0, 40), Vector2(0, 40))
	await drag(1, two - Vector2(0, 40), Vector2(0, -40))
	await touch(0, one + Vector2(0, 40), false)
	await touch(1, two - Vector2(0, 40), false)
	expect("two faders at once", float(App.song["parts"]["drums"]["level"]) != levels[0] and float(App.song["parts"]["c"]["level"]) != levels[1])


# ------------------------------------------------- playing into the pattern

func _check_catch() -> void:
	App.new_project()
	App.set_mode("seq")
	App.set_note_track(2)
	App.set_tempo(120.0)
	App.set_loop_on(true)
	await frames(3)
	App.set_catch(true)
	App.toggle_play()
	await wait(0.6)
	var played := []
	var when := []
	for i in 3:
		when.append(Time.get_ticks_msec() / 125.0)      # in sixteenths
		await touch(0, key(60 + 2 * i), true)
		await wait(0.24)
		await touch(0, key(60 + 2 * i), false)
		played.append(60 + 2 * i)
		await wait(0.26)
	var on_step := {}
	var list: Array = Patterns.notes(App.cur_pattern(), 2)
	for s in list.size():
		if list[s] != null:
			for n in list[s]["n"]:
				on_step[int(n)] = s
	var found := on_step.keys()
	found.sort()
	expect("CATCH writes what is played into the track (%s on steps %s)" % [found, on_step.values()], found == played)
	var off := 0.0                  # the clock says how far apart they are; on a slow phone that is more than four steps
	for i in range(1, 3):
		var apart := float(posmod(int(on_step.get(played[i], 99)) - int(on_step.get(played[i - 1], 0)), 16))
		off = maxf(off, absf(apart - fmod(when[i] - when[i - 1], 16.0)))
	expect("about where it was played (%.1f steps off)" % off, off < 1.6)
	App.set_mode("drum")
	App.set_catch(true)
	await wait(0.1)
	await touch(0, at(main.pads, Vector2(0.12, 0.75)), true)
	await touch(0, at(main.pads, Vector2(0.12, 0.75)), false)
	expect("CATCH takes drum pads too", (App.cur_pattern()["drums"][0] as Array).any(func(v) -> bool: return int(v) > 0))
	App.set_catch(false)
	App.stop()
	App.undo_pattern()


# ------------------------------------------------ knobs that move by themselves

func _check_moves() -> void:
	App.new_project()
	App.set_mode("synth")
	App.set_tempo(150.0)
	App.set_drum_step(0, 0, 1)
	for s in 8:
		App.cur_notes(true)[s * 2] = {"n": [45], "len": 2, "vel": 0.8}
	App.apply_pattern()
	await frames(3)
	var cut: int = App.Song.cutoff_knob(App.engine_id())
	var knob: Control = main.knobs[cut % 4]
	var home: float = App.slot()["k"][cut]
	var c := at(knob, Vector2(0.5, 0.45))
	# with CATCH and PLAY on, a finger on a knob writes its way into the pattern
	await tap_named("catch")
	expect("CATCH is there in SYNTH too", App.catching)
	App.toggle_play()
	await wait(0.3)
	await touch(0, c, true)
	var up := 0.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 720:     # up and down again within half a bar, by the clock: a slow phone draws few pictures in that time
		var to := 60.0 * (1.0 - absf((Time.get_ticks_msec() - t0) / 360.0 - 1.0))
		await drag(0, c - Vector2(0, to), Vector2(0, up - to))
		up = to
		await wait(0.03)
	await touch(0, c - Vector2(0, up), false)
	await tap_named("catch")
	expect("a turn of a knob is in the pattern", Moves.has(App.cur_pattern(), 0, cut))
	if not Moves.has(App.cur_pattern(), 0, cut):
		return
	var line := Moves.points(App.cur_pattern(), 0, cut)
	var drawn := line.filter(func(v) -> bool: return int(v) >= 0).size()
	expect("as far as the finger was on it (%d of %d points)" % [drawn, line.size()], drawn >= 12 and drawn < line.size())
	expect("the sound itself has not changed", is_equal_approx(float(App.slot()["k"][cut]), home))
	# the engine now does the same again, and the knob on the screen turns with it
	var far := 0.0
	var seen := 0
	var widest := Vector2(2.0, -1.0)
	for i in 110:
		await wait(0.02)
		var v: float = App.engine.moving(0)[cut]
		var want := Moves.value(line, App._place_now(0))
		if v >= 0.0 and want >= 0.0 and knob.moving:
			seen += 1
			far = maxf(far, absf(v - want))
			widest = Vector2(minf(widest.x, knob.value), maxf(widest.y, knob.value))
	expect("the engine moves it the same way (at most %.3f off in %d looks)" % [far, seen], seen > 10 and far < 0.09)
	expect("and the knob on the screen turns", widest.y - widest.x > 0.1)
	expect("with a sign that it moves by itself", knob.moves)
	# a tap changes nothing, a turn without CATCH is an ordinary turn
	await tap(c)
	expect("touching it changes nothing", is_equal_approx(float(App.slot()["k"][cut]), home) and str(Moves.points(App.cur_pattern(), 0, cut)) == str(line))
	App.undo_pattern()
	expect("UNDO takes the movement back", not Moves.has(App.cur_pattern(), 0, cut))
	App.redo_pattern()
	expect("and it can come again", Moves.has(App.cur_pattern(), 0, cut))
	App.stop()
	await frames(3)
	expect("when the music stops the knob is back", not knob.moving and is_equal_approx(knob.value, home))
	# in MIX: the level of the track
	App.set_mode("mix")
	App.select_part(1)
	App.set_page(App.pages().find("PART"))
	await frames(3)
	App.set_catch(true)
	App.toggle_play()
	await wait(0.2)
	var fader: Control = main.knobs[0]
	await touch(0, at(fader), true)
	for i in 8:
		await drag(0, at(fader) + Vector2(0, 6.0 * (i + 1)), Vector2(0, 6.0))
		await wait(0.03)
	await touch(0, at(fader) + Vector2(0, 48), false)
	App.set_catch(false)
	App.stop()
	expect("the level of a track can be caught in MIX", Moves.has(App.cur_pattern(), 0, Moves.PART))
	# drawn by hand
	App.set_mode("seq")
	await frames(2)
	await tap_named("grid_open")
	await tap_named("moves")
	var view: Control = main.lines
	expect("MOVES shows the lines", view.is_visible_in_tree() and view.list() == [cut, Moves.PART])
	view.knob = cut
	var w: float = view.size.x - view._side()
	var spot := func(step: float, v: float) -> Vector2:
		return inside(view, Vector2(view._side() + step / 16.0 * w, 8.0 + (1.0 - v) * (view.size.y - 16.0)))
	await touch(0, spot.call(0.1, 0.1), true)
	for i in 31:
		await drag(0, spot.call(0.1 + (i + 1) * 0.5, 0.1 + 0.8 * (i + 1) / 31.0), Vector2(w / 32.0, 0))
	await touch(0, spot.call(15.6, 0.9), false)
	line = Moves.points(App.cur_pattern(), 0, cut)
	expect("a finger draws the line (%d, %d, %d)" % [line[1], line[32], line[62]], absf(line[1] - 110) < 30 and absf(line[32] - 505) < 30 and absf(line[62] - 895) < 30)
	# one more from the list
	await tap(inside(view, Vector2(20, 2.5 * view._row_h())))
	expect("+ KNOB opens the list of knobs", main.panels.is_open())
	await press_button("Attack")
	expect("a picked knob gets a line of its own", Moves.has(App.cur_pattern(), 0, 8) and view.knob == 8 and not main.panels.is_open())
	await tap_named("move_erase")
	expect("ERASE takes it away", not Moves.has(App.cur_pattern(), 0, 8) and Moves.has(App.cur_pattern(), 0, cut))
	for id in range(8, 14):
		App.add_move(id)
	expect("eight of them fit", view.list().size() == 8)
	expect("and not nine", not App.add_move(14) and view.list().size() == 8)
	# longer, shorter, copied, saved
	App.set_pattern_bars(2)
	line = Moves.points(App.cur_pattern(), 0, cut)
	expect("two bars repeat it", line.size() == 128 and line[65] == line[1])
	App.set_pattern_bars(1)
	App.copy_pattern()
	App.set_pattern(1)
	App.paste_pattern()
	expect("a copy of a pattern moves as well", str(Moves.points(App.song["patterns"][1], 0, cut)) == str(Moves.points(App.song["patterns"][0], 0, cut)))
	var text := JSON.stringify(App.song)
	var again: Dictionary = NewSong.repair(JSON.parse_string(text))
	expect("and it is saved with the project", str(Moves.points(again["patterns"][0], 0, cut)) == str(Moves.points(App.song["patterns"][0], 0, cut)))
	await tap_named("clear")
	expect("CLEAR empties the lines and leaves the notes", view.list().is_empty() and not Patterns.lane_empty(App.cur_pattern(), 0))
	App.undo_pattern()
	App.clear_pattern("notes")
	expect("clearing the notes clears their movements as well", view.list().is_empty() and Patterns.lane_empty(App.cur_pattern(), 0))
	await tap_named("grid_close")
	# as text, for styles and lessons
	var back := Moves.to_text(Moves.from_text("0:20 8:90 12- 14:50", 16))
	expect("written down and read again (%s)" % back, str(Moves.from_text(back, 16)) == str(Moves.from_text("0:20 8:90 12- 14:50", 16)))


# ------------------------------------------------------- tricks with the tape

## The middle of a tile, on the window.
func tile(what: String) -> Vector2:
	var i: int = main.tricks.TILES.map(func(t: Array) -> String: return t[0]).find(what)
	return inside(main.tricks, main.tricks._rect(i).get_center())


func _check_tricks() -> void:
	App.new_project()
	App.set_mode("tape")
	App.set_tempo(120.0)
	await frames(3)
	# a click on every beat, louder each time, on tracks 1 and 2
	var bar := roundi(App.engine.samples_per_step() * 16.0)
	var end: int = App.engine.loop_b          # the last whole block of the loop
	var data := PackedFloat32Array()
	data.resize(bar * 4)
	for beat in 16:
		for i in 400:
			data[beat * bar / 4 + i] = (beat + 1) / 20.0 * sin(i * 0.3) * (1.0 - i / 400.0)
	App.engine.set_tape_samples(0, data)
	App.engine.set_tape_samples(1, data)
	App.changed.emit("tape")
	var high := func(t: int, beat: int) -> float:
		return App.engine.tape_overview(t, beat * bar / 4, beat * bar / 4 + 500, 1)[0]
	await tap_named("tricks")
	expect("TRICKS opens the tiles", main.tricks.is_visible_in_tree() and not main.keys.is_visible_in_tree())
	await tap_named("track2")
	var before: PackedFloat32Array = App.engine.tape_samples(1)
	await tap(tile("back"))
	await frames(2)
	var after: PackedFloat32Array = App.engine.tape_samples(1)
	expect("BACKWARDS turns the chosen track round", after != before and after[end - 1 - 200] == before[200] and App.engine.tape_samples(0).slice(0, bar) == data.slice(0, bar))
	await tap(tile("undo"))
	await frames(2)
	expect("UNDO turns it back", App.engine.tape_samples(1) == before)
	await tap(tile("half"))
	await frames(2)
	expect("HALF SPEED: the second beat comes on the third", absf(high.call(1, 2) - 0.1) < 0.02 and high.call(1, 1) < 0.01)
	await tap(tile("undo"))
	await tap(tile("later"))
	await tap(tile("earlier"))
	await frames(2)
	expect("LATER and EARLIER cancel each other", App.engine.tape_samples(1) == before)
	await tap(tile("fade_out"))
	await frames(2)
	expect("FADE OUT ends in silence", high.call(1, 15) < 0.05 and high.call(1, 0) > 0.04)
	await tap(tile("undo"))
	await tap(tile("again"))
	await frames(2)
	expect("AGAIN copies all tracks and makes the loop longer", int(App.song["loop_bars"]) == 8 and [0, 1].all(func(t: int) -> bool: return App.engine.tape_samples(t).slice(end, end * 2) == data.slice(0, end)))
	await tap(tile("undo"))
	await frames(2)
	expect("UNDO takes both back", int(App.song["loop_bars"]) == 4 and high.call(0, 20) == 0.0 and App.engine.loop_b == end)
	App.song["levels"][0] = 0.5
	App.song["pans"][1] = -0.4
	App.apply_mix()
	await tap_named("track4")
	await tap(tile("bounce"))
	await frames(2)
	expect("ALL ON ONE leaves one track", App.engine.tape_has(3) and not App.engine.tape_has(0) and not App.engine.tape_has(1) and float(App.song["levels"][3]) == 0.8)
	await tap(tile("undo"))
	await frames(2)
	expect("and UNDO all of them", App.engine.tape_has(0) and App.engine.tape_has(1) and not App.engine.tape_has(3) and float(App.song["levels"][0]) == 0.5 and float(App.song["pans"][1]) == -0.4)
	await tap(tile("back"))
	expect("an empty track says so", String(main.info._toast).contains("nothing on track 4"))
	App.engine.count_in_beats = 0
	App.toggle_record()
	await wait(0.2)
	await tap(tile("half"))
	expect("no tricks while recording", String(main.info._toast).contains("recording"))
	App.stop()
	await tap_named("tricks")
	expect("TRICKS closes them again", not main.tricks.is_visible_in_tree() and main.keys.is_visible_in_tree())
	App.engine.tape_clear()


# ------------------------------------------------------------- patch cables

func _check_plugs() -> void:
	App.new_project()
	App.set_mode("synth")
	App.set_page(0)
	await frames(3)
	App.set_page(App.pages().find("CABLES"))
	await frames(3)
	var bay: Control = main.bay
	expect("CABLES shows the patch bay and keeps the keys", bay.is_visible_in_tree() and main.keys.is_visible_in_tree() and not main.screen.is_visible_in_tree() and not main.knobs[0].is_visible_in_tree() and main.knobs[3].is_visible_in_tree())
	var source := func(i: int) -> Vector2: return inside(bay, bay._source_pos(i))
	var socket := func(name: String) -> Vector2: return inside(bay, bay._socket_pos(bay._sockets().find(name)))
	# by dragging
	var from: Vector2 = source.call(4)
	var to: Vector2 = socket.call("k2")
	await touch(0, from, true)
	for i in 6:
		await drag(0, from.lerp(to, (i + 1) / 6.0), (to - from) / 6.0)
	await touch(0, to, false)
	expect("a cable dragged from Wobble to Cutoff is plugged in", App.slot()["cables"] == {"k2": ["wobble", 0.35]} and App.sel_socket == "k2")
	expect("AMOUNT sets how strongly it pulls", String(App.knob_info()[3]["text"]) == "+35")
	# by tapping
	await tap(source.call(7))
	await tap(socket.call("pitch"))
	expect("a tap on Random and one on Pitch do the same", App.slot()["cables"].get("pitch") == ["random", 0.2])
	var knob: Control = main.knobs[3]
	await touch(0, at(knob), true)
	for i in 8:
		await drag(0, at(knob) + Vector2(0, 12.0 * (i + 1)), Vector2(0, 12.0))
	await touch(0, at(knob) + Vector2(0, 96), false)
	expect("turned down it pulls the other way (%s)" % App.knob_info()[3]["text"], float(App.slot()["cables"]["pitch"][1]) < -0.05 and float(App.slot()["cables"]["k2"][1]) == 0.35)
	# moved to another socket, and pulled out
	from = socket.call("k2")
	to = socket.call("level")
	await touch(0, from, true)
	for i in 6:
		await drag(0, from.lerp(to, (i + 1) / 6.0), (to - from) / 6.0)
	await touch(0, to, false)
	expect("a plug moves to another socket", App.slot()["cables"].get("level") == ["wobble", 0.35] and not App.slot()["cables"].has("k2"))
	from = socket.call("pitch")
	await touch(0, from, true)
	for i in 6:
		await drag(0, from - Vector2(0, 30.0 * (i + 1)), Vector2(0, -30.0))
	await touch(0, from - Vector2(0, 180), false)
	expect("and comes out when it is pulled away", not App.slot()["cables"].has("pitch"))
	# it is heard: a level that wobbles, and the sources can be seen moving
	App.slot()["cables"] = {"level": ["wobble", 1.0]}
	App.set_knob(2, 0.75)
	App.apply_patch()
	await touch(0, key(60), true)
	var lows := 9.0
	var highs := 0.0
	var swing := Vector2(9.0, -9.0)
	for i in 50:
		await wait(0.02)
		if i < 15:
			continue
		var p := 0.0
		for v: float in App.engine.scope_snapshot().slice(-1500):
			p = maxf(p, absf(v))
		lows = minf(lows, p)
		highs = maxf(highs, p)
		var s: float = App.plug_sources()[5]
		swing = Vector2(minf(swing.x, s), maxf(swing.y, s))
	await touch(0, key(60), false)
	expect("the level wobbles (%.3f to %.3f)" % [lows, highs], highs > 0.02 and lows < highs * 0.35)
	expect("and its source is seen moving", swing.y - swing.x > 1.0)
	# kept with the sound, and with the project
	App.slot()["cables"] = {"k0": ["tide", -0.25], "level": ["kick", -0.8]}
	App.library.save_sound("My patched sound")
	App.library.use_sound("Warm Keys")
	expect("another sound has no cables", App.slot()["cables"].is_empty())
	App.library.use_sound("My patched sound")
	expect("a sound of one's own keeps them", App.slot()["cables"] == {"k0": ["tide", -0.25], "level": ["kick", -0.8]})
	DirAccess.remove_absolute("user://mods/sounds/" + String(App.library.find_sound("My patched sound")["file"]))
	App.library.scan()
	App.project_name = "test-plugs"
	await App.save_project("test-plugs")
	App.new_project()
	await App.load_project("test-plugs")
	expect("and so does a project", App.slot()["cables"] == {"k0": ["tide", -0.25], "level": ["kick", -0.8]})
	App.delete_project("test-plugs")
	App.set_mode("synth")
	App.set_page(App.pages().find("CABLES"))
	App.library.use_sound("Disco Tom")
	await frames(2)
	expect("a sound with fewer pages stays on the page that was open", App.page_name() == "CABLES" and bay.is_visible_in_tree() and App.sel_socket == "pitch")
	App.library.use_sound("Warm Keys")
	App.set_page(App.pages().find("MORE"))
	App.library.use_sound("Disco Tom")
	await frames(2)
	expect("or goes to the first if it has none like it", App.page_name() == "SOUND" and not bay.is_visible_in_tree() and main.knobs[0].is_visible_in_tree())
	App.library.use_sound("Undertow")
	App.set_engine("glass")
	expect("another way to make the sound starts without cables", App.slot()["cables"].is_empty() and bay._sockets().size() == 6)


func _check_second_pads() -> void:
	App.set_mode("fx")
	App.set_fx_bank(0)
	await frames(3)
	await tap_named("fx_bank")
	expect("PADS 1 turns to PADS 2", App.fx_bank == 1)
	await touch(0, at(main.fxpads, Vector2(0.08, 0.25)), true)
	await wait(0.1)
	expect("the first pad there is number 13", App.held_fx_bits() & (1 << 12) != 0 and App.engine.fx_now() & (1 << 12) != 0)
	await touch(0, at(main.fxpads, Vector2(0.08, 0.25)), false)
	await wait(0.1)
	expect("and stops when let go", App.held_fx_bits() == 0)
	App.set_fx_bank(0)


# -------------------------------------------------- sounds, kits and styles

func _check_library() -> void:
	App.new_project()
	App.set_mode("synth")
	await frames(2)
	await tap_named("sound")
	expect("SOUND opens the list", main.panels.is_open())
	await press_button("Lead")
	var first: String = App.library.in_group("Lead")[0]["name"]
	await press_button(first)
	expect("a tap loads a sound", String(App.slot()["name"]) == first)
	main.panels.close()
	App.set_knob(0, 0.33)
	App.library.save_sound("My test sound")
	var mine: Dictionary = App.library.find_sound("My test sound")
	expect("a sound can be kept", not mine.is_empty() and FileAccess.file_exists("user://mods/sounds/" + String(mine["file"])))
	App.library.use_sound("Warm Keys")
	App.library.use_sound("My test sound")
	expect("and comes back as it was", absf(float(App.knob_info()[0]["value"]) - 0.33) < 0.02)
	DirAccess.remove_absolute("user://mods/sounds/" + String(mine["file"]))

	await _check_ruler()
	# Duo and the switch for one note at a time
	App.new_project()
	App.set_mode("synth")
	App.library.use_sound("Storm Lead")
	expect("the storm lead is a Duo, 31 half steps apart", App.engine_id() == "duo" and String(App.knob_info()[0]["text"]) == "+31 st")
	expect("and plays one note at a time", int(App.slot()["mono"]) == 1)
	var knob: Control = main.knobs[0]
	var from := at(knob)
	var down := inside(knob, knob.size * 0.5 + Vector2(0, 30)) - from
	await touch(0, from, true)
	await drag(0, from + down, down)
	await touch(0, from + down, false)
	var moved := int(String(App.knob_info()[0]["text"]))
	expect("a knob with many steps moves slowly under a finger (%d)" % moved, moved >= 26 and moved <= 29)
	App.set_page(App.pages().find("ARP"))
	expect("the switch is on the ARP page", String(App.knob_info()[1]["text"]) == "One")
	App.set_knob(1, 0.0)
	expect("and can be turned off", int(App.slot()["mono"]) == 0 and String(App.knob_info()[1]["text"]) == "Many")
	App.set_knob(1, 1.0)
	expect("its third position ties the notes", int(App.slot()["mono"]) == 2 and String(App.knob_info()[1]["text"]) == "Tied")
	App.set_knob(1, 0.5)
	App.project_name = "test-mono"
	await App.save_project("test-mono")
	App.new_project()
	await App.load_project("test-mono")
	expect("a project remembers it", int(App.slot()["mono"]) == 1)
	App.delete_project("test-mono")
	App.library.use_sound("Warm Keys")
	expect("other sounds are as they were", int(App.slot()["mono"]) == 0)

	App.set_mode("drum")
	App.library.use_kit("Trance")
	App.set_drum_kind(3, 21)
	App.library.save_kit("My test kit")
	App.library.use_kit("Sprocket")
	App.library.use_kit("My test kit")
	expect("a kit can be kept too", int(App.song["kit"][3][0]) == 21 and String(App.song["kit_name"]) == "My test kit")
	for k in App.library.kits:
		if k["name"] == "My test kit":
			DirAccess.remove_absolute("user://mods/kits/" + String(k["file"]))
	App.library.scan()

	App.new_project()
	App.project_name = "test-before-style"
	App.set_step(0, [60], 1)
	await App.open_style("acid_techno")
	expect("a style opens", App.song["patterns"][1]["notes"].any(func(s) -> bool: return s != null) and int(App.song["bpm"]) == 142)
	expect("and what was there before is saved", App.list_projects().has("test-before-style"))
	await App.load_project("test-before-style")
	expect("and can be opened again", App.cur_notes()[0] != null and int(App.cur_notes()[0]["n"][0]) == 60)
	App.delete_project("test-before-style")


## A style written down again has to say the same as before.
func _check_styles() -> void:
	const Styles = preload("res://core/styles.gd")
	var bad: PackedStringArray = []
	var longest := 0
	for style: Dictionary in App.library.styles:
		var one: Dictionary = Styles.to_song(style, App.library)
		var text: String = Styles.text_of(Styles.from_song(one, App.library, String(style["name"])))
		longest = maxi(longest, text.length())
		var again = JSON.parse_string(text)
		if not (again is Dictionary):
			bad.append("%s cannot be read" % style["id"])
			continue
		var errors: PackedStringArray = []
		var two: Dictionary = Styles.to_song(again, App.library, errors)
		if not errors.is_empty():
			bad.append("%s: %s" % [style["id"], errors[0]])
		for key in ["bpm", "key", "scale", "swing", "kit", "parts", "pump", "patterns", "chain", "space"]:
			if _norm(one[key]) != _norm(two[key]):
				bad.append("%s: %s differs" % [style["id"], key])
		for i in (one["patterns"] as Array).size():
			if _moves_apart(one["patterns"][i], two["patterns"][i]) > 2:
				bad.append("%s: the movements of pattern %d differ" % [style["id"], i + 1])
		for lane in Patterns.LANES:
			var used := false
			for pat in one["patterns"]:
				used = used or not Patterns.lane_empty(pat, lane)
			if used and _norm(one["slots"][lane]) != _norm(two["slots"][lane]):
				bad.append("%s: sound %s differs" % [style["id"], Patterns.TRACK_NAMES[lane]])
	for b in bad:
		print("    ", b)
	expect("%d styles survive being written down (at most %d characters)" % [App.library.styles.size(), longest], bad.is_empty())
	# the examples in the modding guide have to work as they stand
	var guide := "res://docs/MODDING.md"
	if FileAccess.file_exists(guide):
		var tried := 0
		for block in FileAccess.get_file_as_string(guide).split("```json").slice(1):
			var example = JSON.parse_string(block.get_slice("```", 0))
			var wrong: PackedStringArray = []
			if example is Dictionary and example.get("patterns") is Array:
				var piece: Dictionary = Styles.to_song(example, App.library, wrong)
				tried += 1
				if not wrong.is_empty() or Patterns.lane_empty(piece["patterns"][1], 1) or (piece["chain"] as Array).size() != 3:
					bad.append("the style in the guide: %s" % wrong)
			elif example is Dictionary and example.has("engine"):
				tried += 1
				if NewSong.repair_sound(example.duplicate(true))["engine"] != example["engine"]:
					bad.append("the sound in the guide")
		expect("the examples in the modding guide work", tried == 2 and bad.is_empty())
	# and something odd: everything a pattern can hold at once
	App.new_project()
	App.set_note_track(1)
	App.set_pattern_bars(2)
	App.set_step(3, [61, 66], 9)
	var st: Dictionary = App.cur_notes()[3]
	st.merge({"vel": 0.33, "rat": 2, "cond": 4, "slide": 1, "accent": 1, "locks": {"2": 0.4}}, true)
	App.set_drum_step(4, 21, 2)
	Patterns.set_extra(App.cur_pattern(), 4, 21, 0, 3)
	Patterns.set_extra(App.cur_pattern(), 4, 21, 1, 5)
	App.cur_pattern()["lens"][1] = 28
	App.set_knob(0, 0.11)
	Moves.lane(App.cur_pattern(), 1)["fx2"] = Moves.from_text("3:20 9.5:77 21- 24.25:10", 32)
	var wavy := Moves.points(App.cur_pattern(), 1, 2, true)          # as if drawn by hand
	for i in 128:
		wavy[i] = roundi(500.0 + 300.0 * sin(i * 0.21) + 90.0 * sin(i * 0.83))
	var drawn := App.cur_pattern().duplicate(true)
	var before := _norm(App.cur_pattern())
	var path: String = App.library.save_style("Odd one")
	expect("a style of one's own is in the list", not App.library.find_style(path.get_file().get_basename()).is_empty() and App.library.errors.is_empty())
	App.new_project()
	await App.open_style(path.get_file().get_basename())
	var after := _norm(App.song["patterns"][0])
	if not expect("and nothing is lost in it", before == after):
		print("    ", before.left(1500))
		print("    ", after.left(1500))
	var apart := _moves_apart(drawn, App.song["patterns"][0])
	expect("not even in the movements of its knobs (%d thousandths apart)" % apart, apart <= 12)
	DirAccess.remove_absolute(path)
	App.library.scan()


## How far the movements of two patterns are apart at worst, in thousandths.
func _moves_apart(one: Dictionary, two: Dictionary) -> int:
	var far := 0
	for t in Patterns.LANES:
		var a := Moves.lane(one, t)
		var b := Moves.lane(two, t)
		if a.keys().any(func(k) -> bool: return not b.has(k)) or a.size() != b.size():
			return 1000
		for key: String in a:
			if (a[key] as Array).size() != (b[key] as Array).size():
				return 1000
			for i in (a[key] as Array).size():
				far = maxi(far, absi(int(a[key][i]) - int(b[key][i])))
	return far


## The same text for the same content, whatever the order and kind of numbers.
func _norm(v) -> String:
	if v is Dictionary:
		var keys: Array = v.keys().map(func(k): return str(k))
		keys.sort()
		var out: PackedStringArray = []
		for k: String in keys:
			if k == "octave" or k == "break" or k == "moves":        # those are allowed to be a hair apart
				continue
			var x = v.get(k, v.get(k.to_int()) if k.is_valid_int() else null)
			if x is Dictionary and x.is_empty() or (x is float or x is int) and float(x) == 0.0:
				continue                                 # not there or nothing: the same
			out.append("%s:%s" % [k, _norm(x)])
		return "{%s}" % ",".join(out)
	if v is Array:
		if v.all(func(x) -> bool: return x == null):
			return "[]"                                      # a track of rests is an empty track
		return "[%s]" % ",".join(PackedStringArray(v.map(func(x): return _norm(x))))
	if v is float or v is int:
		return str(snappedf(float(v), 0.001))
	return str(v)


func _check_patterns() -> void:
	App.new_project()
	App.set_pattern(2)
	App.set_drum_step(0, 0, 1)
	App.set_note_track(3)
	App.set_step(5, [50, 57], 2)
	App.copy_pattern()
	App.set_pattern(9)
	App.paste_pattern()
	expect("a pattern can be copied, all tracks", int(App.cur_pattern()["drums"][0][0]) == 1 and Patterns.note_at(App.cur_pattern(), 3, 5) != null)
	App.set_drum_step(7, 7, 2)
	App.undo_pattern()
	expect("undo", int(App.cur_pattern()["drums"][7][7]) == 0)
	App.redo_pattern()
	expect("redo", int(App.cur_pattern()["drums"][7][7]) == 2)
	# a pattern that still waits for its turn must not outlive STOP
	App.set_pattern(0)
	App.toggle_play()
	await wait(0.2)
	App.set_pattern(2)
	App.stop()
	App.set_pattern(0)
	App.toggle_play()
	await wait(0.3)
	expect("a waiting pattern is forgotten when another is chosen", int(App.song["pattern"]) == 0 and int(App.engine.pattern) == 0)
	App.stop()


func _check_drawing() -> void:
	App.new_project()
	App.set_mode("synth")
	App.set_engine("draw")
	App.set_page(0)
	await wait(0.4)
	var before := JSON.stringify(App.slot()["wave"])
	var v: Control = main.screen
	await touch(0, at(v, Vector2(0.2, 0.7)), true)
	for i in range(1, 9):
		await drag(0, at(v, Vector2(0.2 + 0.07 * i, 0.7 - 0.05 * i)), Vector2(20, -8))
	await touch(0, at(v, Vector2(0.76, 0.3)), false)
	await frames(3)
	expect("a finger on the screen draws a wave", JSON.stringify(App.slot()["wave"]) != before)
	var up: Array = App.slot()["wave"]
	expect("that rises where the finger rose", float(up[int(up.size() * 0.7)]) > float(up[int(up.size() * 0.3)]))


# ---------------------------------------------- the world outside: MIDI, box

func _midi(message: int, a: int, b: int, channel: int = 0) -> void:
	var e := InputEventMIDI.new()
	e.message = message
	e.channel = channel
	if message == MIDI_MESSAGE_CONTROL_CHANGE:
		e.controller_number = a
		e.controller_value = b
	else:
		e.pitch = a
		e.velocity = b
	Input.parse_input_event(e)
	await frames(3)


func _check_midi() -> void:
	App.new_project()
	App.set_mode("synth")
	App.midi.forget_knobs()
	await _midi(MIDI_MESSAGE_NOTE_ON, 64, 100)
	expect("a MIDI key sounds", App.sounding_notes().has(64))
	await _midi(MIDI_MESSAGE_NOTE_ON, 64, 0)
	expect("and stops", not App.sounding_notes().has(64))
	await _midi(MIDI_MESSAGE_CONTROL_CHANGE, 74, 127)
	var top := float(App.knob_info()[0]["value"])
	await _midi(MIDI_MESSAGE_CONTROL_CHANGE, 74, 0)
	expect("the first MIDI knob turns the first knob", top > 0.95 and float(App.knob_info()[0]["value"]) < 0.05)
	App.midi.forget_knobs()
	var hits := [0]
	var count := func(_d, _v = 0.0): hits[0] += 1
	App.drum_played.connect(count)
	await _midi(MIDI_MESSAGE_NOTE_ON, 36, 110, 9)
	App.drum_played.disconnect(count)
	expect("MIDI drums hit the pads", hits[0] == 1)


func _check_box() -> void:
	App.set_mode("synth")
	App.set_page(0)
	App.box.set_on(true)
	if not expect("the box opens its port (%s)" % App.box.problem, App.box.on):
		return
	var cable := PacketPeerUDP.new()
	cable.connect_to_host("127.0.0.1", 4711)
	var said := func(line: String) -> void:
		cable.put_packet((line + "\n").to_utf8_buffer())
	said.call("hello Test box")
	await wait(0.3)
	said.call("knob 2 0.75")
	await wait(0.2)
	expect("a box turns a knob", absf(float(App.knob_info()[1]["value"]) - 0.75) < 0.02)
	said.call("key 67 0.8")
	await wait(0.15)
	expect("and plays a key", App.sounding_notes().has(67))
	said.call("key 67 0")
	await wait(0.15)
	expect("and lets go of it", not App.sounding_notes().has(67))
	said.call("mode drum\nplay")
	await wait(0.5)
	expect("several words in one letter", App.mode == "drum" and App.engine.playing)
	said.call("stop")
	await wait(0.2)
	# the wall: its knobs and its cables, and the four knobs turn the chosen module
	App.wall.clear()
	App.wall.add("wave", 0)
	App.wall.add("filter", 0)
	said.call("plug wave.saw > filter.in\nplug filter.low > out.left 50\nwall filter.cutoff 0.25")
	await wait(0.3)
	expect("a box plugs cables on the wall and turns its knobs", App.wall.has_cable("wave.saw > filter.in") and absf(App.wall.amount("out", "left") - 0.5) < 0.01 and absf(App.wall.knob("filter.cutoff") - 0.25) < 0.01)
	said.call("unplug filter.in\nmode wall")
	await wait(0.3)
	expect("and pulls them out", not App.wall.has_cable("wave.saw > filter.in") and App.mode == "wall")
	App.wall.sel = "filter"
	said.call("knob 2 0.8")
	await wait(0.3)
	expect("in WALL its four knobs are those of the chosen module", absf(App.wall.knob("filter.reso") - 0.8) < 0.01)
	App.wall.sel = ""
	App.set_mode("drum")
	# things it must shrug off
	for junk in ["", "wall", "wall a.b 3", "wall filter.cutoff", "plug", "plug >", "plug x.y > z.w", "plug wave.saw >", "unplug", "unplug no.where", "knob", "knob 9 9", "key", "key abc def", "key 900 1", "key 900 0", "fx 99 1", "fx 99 0", "page 99", "pattern -4", "mode nonsense", "step 0 0.5", "step 0 0", "pad 77 1", "turn 1", "x".repeat(3000), char(1) + char(7)]:
		said.call(junk)
	await wait(0.4)
	expect("nonsense does no harm", App.mode == "drum" and App.sounding_notes().is_empty() and App.held_fx_bits() == 0)
	var heard := ""
	while cable.get_available_packet_count() > 0:
		heard += cable.get_packet().get_string_from_utf8()
	expect("it tells the box what happens", heard.contains("beat ") and heard.contains("knob 1 "))
	App.set_page(0)
	App.set_pattern(0)
	App.box.set_on(false)
	said.call("play")
	await wait(0.2)
	expect("switched off, it hears nothing", not App.engine.playing and not App.box.on)


## The sketches from hardware/, run by hardware/test/run.sh at the same time.
func check_hardware() -> void:
	App.new_project()
	App.set_mode("synth")
	App.box.set_on(true)
	var heard := {}
	var low := 1.0
	var high := 0.0
	var others := 0.0
	var ran := 0
	var was := false
	App.note_played.connect(func(n: int, _v: float): heard[n] = true)
	var second := float(App.knob_info()[1]["value"])
	var until := Time.get_ticks_msec() + 11000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var v := float(App.knob_info()[0]["value"])
		low = minf(low, v)
		high = maxf(high, v)
		others = maxf(others, absf(float(App.knob_info()[1]["value"]) - second))
		if App.engine.playing != was:
			was = App.engine.playing
			ran += 1
	var names: PackedStringArray = App.box.friends()
	print("  heard from %s; knob 1 went from %.2f to %.2f; notes %s; play and stop %d" % [names, low, high, heard.keys(), ran])
	expect("both sketches said hello", names.size() == 2)
	expect("the real knob turned the one on the screen, all the way", low < 0.03 and high > 0.97)
	expect("trembling knobs stay quiet", others < 0.001)
	expect("the button started and stopped the music", ran == 2)
	expect("seven fruits, seven notes of the scale", heard.keys().size() == 7)
	expect("and none of them hangs", App.sounding_notes().is_empty())
	App.box.set_on(false)


# ----------------------------------------------------------------- exports

func _check_exports() -> void:
	App.new_project()
	App.library.apply_style(App.library.find_style("house"))
	App.set_mode("song")
	# a short song: two sections of two bars
	App.song["chain"] = [Chain.section(0, 2, "One"), Chain.section(1, 2, "Two")]
	App._chain_changed()
	App.project_name = "test-export"
	var folder := OS.get_cache_dir().path_join("sprocket-test")
	DirAccess.make_dir_recursive_absolute(folder)
	var path: String = await App.export_wav(folder.path_join("song.wav"), 1, true)
	var mix := FileAccess.get_file_as_bytes(path)
	var want: int = App.song_samples() + Cfg.SR * 3
	expect("the song as WAV: %.1f seconds" % ((mix.size() - 44) / 4.0 / Cfg.SR), absi((mix.size() - 44) / 4 - want) <= Cfg.BLOCK * 2)

	var zip_path: String = await App.export_parts(1, true)
	if expect("every part as a file of its own", zip_path != ""):
		var names := _names_in(zip_path)
		expect("one for each part that plays (%s)" % ", ".join(names), names.size() >= 4)
		var files: Dictionary = Zip.read(zip_path, names)
		expect("all as long as the song", Array(names).all(func(n: String) -> bool: return not n.ends_with(".wav") or files[n].size() == mix.size()))
		expect("and together they are the song", _adds_up(files, mix))
		DirAccess.remove_absolute(zip_path)
	# a wall that takes the drums away and gives them back filtered is a part like the others
	App.wall.open("through")
	mix = FileAccess.get_file_as_bytes(await App.export_wav(folder.path_join("song.wav"), 1, true))
	zip_path = await App.export_parts(1, true)
	if expect("with a wall as well", zip_path != ""):
		var names := _names_in(zip_path)
		var files: Dictionary = Zip.read(zip_path, names)
		expect("it has a file of its own (%s)" % ", ".join(names), Array(names).any(func(n: String) -> bool: return n.contains("wall")))
		expect("and everything still adds up", _adds_up(files, mix))
		DirAccess.remove_absolute(zip_path)
	App.wall.power(false)
	# a whole song goes through other patterns; afterwards PLAY means the chosen one again
	App.set_mode("seq")
	App.set_pattern(1)
	var loop := FileAccess.get_file_as_bytes(await App.export_wav(folder.path_join("song.wav"), 1, false))
	mix = FileAccess.get_file_as_bytes(await App.export_wav(folder.path_join("song.wav"), 1, true))
	expect("after a whole song PLAY still means the chosen pattern", App.engine.pattern == 1 and int(App.song["pattern"]) == 1)
	expect("so a loop exported next is the same as before", loop.size() > 1000 and loop != mix and FileAccess.get_file_as_bytes(await App.export_wav(folder.path_join("song.wav"), 1, false)) == loop)

	var mid_path: String = App.export_midi(true, 4)
	var mid := FileAccess.get_file_as_bytes(mid_path)
	var info := _read_midi(mid)
	expect("the notes as a MIDI file", info["ok"])
	var in_patterns := 0
	for s: Dictionary in App.song["chain"]:
		var pat: Dictionary = App.song["patterns"][int(s["pat"])]
		for row: Array in pat["drums"]:
			for step in int(s["bars"]) * Cfg.STEPS:
				in_patterns += 1 if int(row[step % row.size()]) > 0 else 0
		for lane in Patterns.LANES:
			var list: Array = Patterns.notes(pat, lane)
			if list.is_empty():
				continue
			var goes: int = int(pat["lens"][lane]) if int(pat["lens"][lane]) > 0 else list.size()
			for step in int(s["bars"]) * Cfg.STEPS:
				var st = list[step % goes]
				in_patterns += (st["n"] as Array).size() if st != null else 0
	expect("with all of them: %d of about %d" % [info["on"], in_patterns], info["on"] >= in_patterns * 0.9 and info["on"] <= in_patterns * 1.6)
	expect("each one ends", info["on"] == info["off"])
	DirAccess.remove_absolute(mid_path)
	DirAccess.remove_absolute(path)


## The names of the files in a zip, from the list at its end.
func _names_in(path: String) -> PackedStringArray:
	var b := FileAccess.get_file_as_bytes(path)
	var out: PackedStringArray = []
	var i := b.decode_u32(b.size() - 6)
	while i + 46 < b.size() and b.decode_u32(i) == 0x02014b50:
		var n := b.decode_u16(i + 28)
		out.append(b.slice(i + 46, i + 46 + n).get_string_from_utf8())
		i += 46 + n + b.decode_u16(i + 30) + b.decode_u16(i + 32)
	return out


## The parts laid on top of each other should be about the whole song. (The
## last step, which keeps the peaks in check, works on the whole only.)
func _adds_up(files: Dictionary, mix: PackedByteArray) -> bool:
	var diff := 0.0
	var all := 0.0
	for i in range(44 + 4 * Cfg.SR, mini(44 + 4 * Cfg.SR * 3, mix.size() - 4), 4 * 7):
		var sum := 0.0
		for n: String in files:
			if n.ends_with(".wav"):
				sum += (files[n] as PackedByteArray).decode_s16(i) / 32768.0
		var whole := mix.decode_s16(i) / 32768.0
		diff += (sum - whole) * (sum - whole)
		all += whole * whole
	print("    the parts differ from the whole by %.1f dB" % (10.0 * log(diff / all) / log(10.0)))
	return diff < all * 0.1


## Just enough of a MIDI reader to count notes and to notice a broken file.
func _read_midi(b: PackedByteArray) -> Dictionary:
	var out := {"ok": false, "on": 0, "off": 0, "tracks": 0}
	if b.size() < 14 or b.slice(0, 4).get_string_from_ascii() != "MThd":
		return out
	var tracks := b[10] * 256 + b[11]
	var at := 14
	for t in tracks:
		if at + 8 > b.size() or b.slice(at, at + 4).get_string_from_ascii() != "MTrk":
			return out
		var length := (b[at + 4] << 24) | (b[at + 5] << 16) | (b[at + 6] << 8) | b[at + 7]
		at += 8
		var end := at + length
		var status := 0
		var closed := false
		while at < end:
			while b[at] & 0x80:                      # how long to wait
				at += 1
			at += 1
			if b[at] & 0x80:
				status = b[at]
				at += 1
			if status == 0xff:
				closed = b[at] == 0x2f
				at += 1
				var n := 0
				while b[at] & 0x80:
					n = (n << 7) | (b[at] & 0x7f)
					at += 1
				n = (n << 7) | b[at]
				at += 1 + n
			elif status & 0xf0 in [0x80, 0x90]:
				if status & 0xf0 == 0x90 and b[at + 1] > 0:
					out["on"] += 1
				else:
					out["off"] += 1
				at += 2
			elif status & 0xf0 in [0xc0, 0xd0]:
				at += 1
			else:
				at += 2
		if at != end or not closed:
			return out
		out["tracks"] += 1
	out["ok"] = at == b.size()
	return out


# ------------------------------------------------------------ old projects

## tests/old_project.sprocket was made with version 0.2.
func _check_old_project() -> void:
	var path := "res://tests/old_project.sprocket"
	if not FileAccess.file_exists(path):
		return
	var copy := OS.get_cache_dir().path_join("sprocket-test-old.sprocket")
	var f := FileAccess.open(copy, FileAccess.WRITE)
	f.store_buffer(FileAccess.get_file_as_bytes(path))
	f.close()
	await App.open_project_file(copy)
	await wait(0.3)
	var before: Dictionary = JSON.parse_string((Zip.read(copy, ["song.json"])["song.json"] as PackedByteArray).get_string_from_utf8())
	if not expect("a project from version 0.2 opens", not before.is_empty() and float(App.song["bpm"]) == float(before["bpm"])):
		return
	var drums := true
	var notes := true
	for i in (before["patterns"] as Array).size():
		var old: Dictionary = before["patterns"][i]
		var new: Dictionary = App.song["patterns"][i]
		for d in Cfg.DRUMS:
			for s in Cfg.STEPS:
				if int(old["drums"][d][s]) != int(new["drums"][d][s]):
					drums = false
		for s in Cfg.STEPS:
			if (old["notes"][s] == null) != (Patterns.note_at(new, 0, s) == null):
				notes = false
	expect("its beats are all there", drums)
	expect("its notes are on track A", notes)
	expect("its sounds are the same", range((before["slots"] as Array).size()).all(func(i: int) -> bool: return String(before["slots"][i]["engine"]) == String(App.song["slots"][i]["engine"])))
	App.toggle_play()
	await wait(0.8)
	expect("and it plays", App.engine.playing and App.engine.out_peak >= 0.0)
	App.stop()
	DirAccess.remove_absolute(copy)


## A song somebody has worked on with version 0.6, before there was a wall among the parts.
func _check_06_project() -> void:
	var path := "res://tests/project_06.sprocket"
	if not FileAccess.file_exists(path):
		return
	var before: Dictionary = JSON.parse_string((Zip.read(path, ["song.json"])["song.json"] as PackedByteArray).get_string_from_utf8())
	await App.open_project_file(path)
	var lost := PackedStringArray()
	before.erase("name")
	_missing(before, JSON.parse_string(JSON.stringify(App.song)), "", lost)
	expect("a project from version 0.6 loses nothing %s" % ", ".join(lost.slice(0, 5)), before.size() > 30 and lost.is_empty())
	expect("its wall is off", not App.wall.is_on() and App.Wall.same(App.wall.now(), App.Wall.starter()))
	App.set_mode("mix")
	await frames(3)
	var keys: int = App.Chain.PARTS.find("keys")
	expect("the faders stand where they stood", is_equal_approx(main.faders._level(keys), 0.33) and main.faders._muted(App.Chain.PARTS.find("d")) and not main.faders._muted(App.Chain.PARTS.find("wall")))
	App.delete_project(App.project_name)


## What of `old` is not in `now`, or different there.
func _missing(old, now, path: String, lost: PackedStringArray) -> void:
	if old is Dictionary and now is Dictionary:
		for k in old:
			_missing(old[k], now.get(k), path + "." + str(k), lost)
	elif old is Array and now is Array and old.size() == now.size():
		for i in old.size():
			_missing(old[i], now[i], "%s[%d]" % [path, i], lost)
	elif typeof(old) != typeof(now) or (not is_equal_approx(old, now) if old is float else old != now):
		lost.append(path)


## In every set of colors the words on colored ground can be read.
func _check_themes() -> void:
	var was: String = App.settings["theme"]
	var pale := PackedStringArray()
	for theme: String in App.mods.themes:
		App.set_theme(theme)
		for pair: Array in [["screen_b", "panel_lo"], ["screen_c", "panel_lo"], ["hint", "panel_lo"], ["hint", "panel"],
				["button_text_on", "screen_a"], ["button_text_on", "screen_b"], ["button_text_on", "screen_c"], ["button_text_on", "screen_d"]]:
			var g: float = App.color(pair[1]).srgb_to_linear().get_luminance() + 0.05
			var w: float = App.ink(App.color(pair[0]), App.color(pair[1])).srgb_to_linear().get_luminance() + 0.05
			if maxf(g / w, w / g) < 3.5:
				pale.append("%s on %s in %s" % [pair[0], pair[1], theme])
	App.set_theme(was)
	expect("words can be read in every set of colors %s" % ", ".join(pale), pale.is_empty() and App.mods.themes.size() >= 3)


# ------------------------------------------------------- a child at the desk

## Taps, drags and keys without any plan, in every mode. Nothing is expected of
## the music; only no error may turn up in the log and the sound must survive.
func check_monkey(seconds: float = 60.0) -> void:
	const Phone = preload("res://core/phone.gd")
	Phone.hands_off = true
	var dice := RandomNumberGenerator.new()
	dice.seed = OS.get_environment("DICE").to_int() if OS.has_environment("DICE") else 7
	# STAY=wall keeps it in one mode, and in the lessons of that name
	var stay := OS.get_environment("STAY")
	var modes: Array = [stay] if App.MODES.has(stay) else Array(App.MODES)
	App.new_project()
	App.library.apply_style(App.library.styles[dice.randi() % App.library.styles.size()])
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var done := {"taps": 0, "drags": 0, "keys": 0, "panels": 0, "styles": 0, "lessons": 0}
	var lp: Node = main.lessons
	var keys: Array = [KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H, KEY_W, KEY_E, KEY_T, KEY_Y, KEY_SPACE, KEY_Z, KEY_X, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_DELETE, KEY_BACKSPACE, KEY_ESCAPE, KEY_ENTER]
	var area := get_viewport().get_visible_rect().size
	var fit := get_viewport().get_final_transform()
	var opened := 0
	while Time.get_ticks_msec() < until:
		var pos := fit * Vector2(dice.randf() * area.x, dice.randf() * area.y)
		match dice.randi() % 12:
			0, 1, 2, 3, 4:
				await tap(pos, dice.randi() % 3)
				done["taps"] += 1
			5, 6, 7:
				var finger := dice.randi() % 3
				var to := fit * Vector2(dice.randf() * area.x, dice.randf() * area.y)
				await touch(finger, pos, true)
				for i in range(1, 5):
					await drag(finger, pos.lerp(to, i / 4.0), (to - pos) / 4.0)
				await touch(finger, to, false)
				done["drags"] += 1
			8, 9:
				var k: Key = keys[dice.randi() % keys.size()]
				await type(k, true)
				if dice.randf() < 0.8:
					await type(k, false)
				done["keys"] += 1
			10:
				App.set_mode(modes[dice.randi() % modes.size()])
				App.set_page(dice.randi() % maxi(App.pages().size(), 1))
				if App.mode == "wall" and dice.randf() < 0.5:
					if dice.randf() < 0.3:
						App.wall.open(App.wall.READY[dice.randi() % App.wall.READY.size()])
					else:
						App.wall.add(Wall.ORDER[dice.randi() % Wall.ORDER.size()])
			11:
				var what := dice.randf()
				if what < 0.1:
					App.library.apply_style(App.library.styles[dice.randi() % App.library.styles.size()])
					done["styles"] += 1
				elif what < 0.3:                             # any lesson, in the middle of anything
					var some: Array = lp.in_course(stay) if not lp.in_course(stay).is_empty() else lp.lessons
					await lp.start(String(some[dice.randi() % some.size()]["id"]))
					done["lessons"] += 1
				elif what < 0.4:
					await lp.practice(String(Practice.KINDS[dice.randi() % Practice.KINDS.size()][0]))
					done["lessons"] += 1
				elif what < 0.8 and lp.active() and not lp.completed:
					lp._enter(dice.randi() % lp.step_count())
				elif lp.active():
					lp.next()
		if main.panels._file_dialog != null and main.panels._file_dialog.visible:
			main.panels._file_dialog.hide()                  # nobody lets a child loose in there
		if main.panels.is_open():
			opened += 1
			if opened > 12:                              # long enough in there
				done["panels"] += 1
				main.panels.close()
				opened = 0
	for k: Key in keys:
		await type(k, false)
	for f in 3:
		await touch(f, Vector2.ZERO, false)
	main.panels.close()
	lp.stop()
	App.release_all()
	App.stop()
	await wait(0.3)
	Phone.hands_off = false
	Phone.hide_keyboard()
	print("    ", done)
	expect("after a child has been at it, everything still stands", App.MODES.has(App.mode) and App.sounding_notes().is_empty())


## The slide rule: one finger, one tone that only changes its pitch.
func _check_ruler() -> void:
	App.new_project()
	App.set_mode("synth")
	App.set_lock(true)
	App.library.use_sound("Honeybee")
	expect("bees are tied", App.ties())
	press(main.ctx["ruler"])
	await frames(3)
	var r: Control = main.ruler
	expect("RULER puts the slide rule in place of the keys", App.ruler and r.is_visible_in_tree() and not main.keys.is_visible_in_tree())
	expect("its first mark is the 1 of the key", r.low == 60 and r.count >= 20)
	var on := []
	var off := []
	var hear := func(n: int, _v: float) -> void: on.append(n)
	var quiet := func(n: int) -> void: off.append(n)
	App.note_played.connect(hear)
	App.note_released.connect(quiet)
	# 0 to 1 is the width of twenty notes, all that a phone shows; a wide window has more
	var spot := func(x: float, y: float) -> Vector2: return inside(r, Vector2(x * r.size.x * 20.0 / r.count, y * r.size.y))
	await touch(0, spot.call(0.01, 0.8), true)
	var silent := false
	for i in 48:
		var x := 0.01 + 0.0125 * (i + 1)
		await drag(0, spot.call(x, 0.8), spot.call(x, 0.8) - spot.call(x - 0.0125, 0.8))
		silent = silent or App.sounding_notes().is_empty()
	expect("sliding plays the scale, one note after the other (%s)" % str(on), on == [60, 62, 64, 65, 67, 69, 71, 72])
	expect("without ever letting go", not silent and App.sounding_notes() == [72] and App.longest_run() == 7)
	await drag(0, spot.call(0.61, 0.02), spot.call(0.61, 0.02) - spot.call(0.61, 0.8))
	expect("further up it shakes", App.shake() > 0.85)
	await drag(0, spot.call(0.61, 0.8), spot.call(0.61, 0.8) - spot.call(0.61, 0.02))
	expect("and calms down again, without a new note", App.shake() == 0.0 and on.size() == 8)
	expect("the sound itself was not changed", float(App.slot()["mot"][1]) == 0.0)
	await touch(0, spot.call(0.61, 0.8), false)
	expect("lifting the finger ends it", App.sounding_notes().is_empty() and off.size() == 8)
	App.set_lock(false)
	on.clear()
	await touch(0, spot.call(0.01, 0.8), true)
	for i in 40:
		var x := 0.01 + 0.0125 * (i + 1)
		await drag(0, spot.call(x, 0.8), spot.call(x, 0.8) - spot.call(x - 0.0125, 0.8))
	await touch(0, spot.call(0.51, 0.8), false)
	expect("without the lock every half step is there", on == range(60, 71))
	App.set_key(7)
	expect("in G it starts on G", r.low == 67)
	App.note_played.disconnect(hear)
	App.note_released.disconnect(quiet)
	# played into the pattern: one note for each step, never a heap
	App.set_key(0)
	App.set_lock(true)
	App.set_tempo(120.0)
	App.set_catch(true)
	App.toggle_play()
	await wait(0.2)
	await touch(0, spot.call(0.01, 0.8), true)
	for i in 60:
		var x := 0.01 + 0.014 * (i + 1)
		await drag(0, spot.call(x, 0.8), spot.call(x, 0.8) - spot.call(x - 0.014, 0.8))
		await wait(0.01)
	await touch(0, spot.call(0.85, 0.8), false)
	App.toggle_play()
	App.set_catch(false)
	var written := 0
	var most := 0
	for st in App.cur_notes():
		if st != null:
			written += 1
			most = maxi(most, (st["n"] as Array).size())
	expect("CATCH writes a slide down as single notes (%d steps, %d at once)" % [written, most], written >= 3 and most == 1)
	App.library.use_sound("Harp")
	expect("other sounds play one key after the other", not App.ties())
	expect("the choice stays for next time", bool(App.settings["ruler"]))
	App.set_mode("seq")
	expect("it is there in SEQ too", r.is_visible_in_tree())
	App.set_mode("fam")
	App.set_surface("keys")
	expect("but FAM keeps its keys", main.keys.is_visible_in_tree() and not r.is_visible_in_tree())
	App.set_mode("synth")
	await main.lessons.start("01_hello")
	expect("a lesson starts with the keys", main.keys.is_visible_in_tree())
	main.lessons.stop()
	await frames(2)
	expect("and gives the slide rule back", r.is_visible_in_tree())
	press(main.ctx["ruler"])
	await frames(3)
	expect("RULER again brings back the keys", main.keys.is_visible_in_tree() and not bool(App.settings["ruler"]))
