extends Node
## Drives the running instrument through its screens and saves pictures.
## Used for checking the look without a person at the controls:
##   godot --path . -- --tour=/tmp/shots

var main: Control
var arg := ""
var dir := "/tmp/sprocket_shots"


func _ready() -> void:
	var parts := arg.split("=")
	if parts.size() > 1:
		dir = parts[1]
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _shot(shot: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, shot])
	print("shot ", shot)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


# ---- pretend input, sent through Godot's normal input path

func _mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _mouse_move(pos: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


var _fails := 0

func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["pass" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _input_tests() -> void:
	print("input tests")
	var c4 := Vector2(65, 662)
	var d4 := Vector2(147, 662)
	var e4 := Vector2(229, 662)
	var g4 := Vector2(394, 662)
	# mouse on a piano key
	await _mouse(c4, true)
	_expect("mouse press plays C4", App.sounding_notes() == [60])
	await _mouse_move(d4, d4 - c4)
	_expect("dragging the mouse slides to D4", App.sounding_notes() == [62])
	await _mouse(d4, false)
	_expect("mouse release stops the note", App.sounding_notes().is_empty())
	# mouse on a knob
	var knob := Vector2(982, 189)
	var before := float(App.knob_info()[2]["value"])
	await _mouse(knob, true)
	await _mouse_move(knob + Vector2(0, 40), Vector2(0, 40))
	await _mouse(knob + Vector2(0, 40), false)
	var after := float(App.knob_info()[2]["value"])
	_expect("dragging knob 3 down lowers it (%.2f to %.2f)" % [before, after], after < before - 0.1)
	App.set_knob(2, before)
	# three fingers at once
	await _touch(0, c4, true)
	await _touch(1, e4, true)
	await _touch(2, g4, true)
	_expect("three fingers play a C major chord", App.sounding_notes() == [60, 64, 67])
	await _drag(0, d4, d4 - c4)
	_expect("sliding one finger changes only its note", App.sounding_notes() == [62, 64, 67])
	await _touch(1, e4, false)
	_expect("lifting one finger stops only its note", App.sounding_notes() == [62, 67])
	await _touch(0, d4, false)
	await _touch(2, g4, false)
	_expect("all fingers up is silence", App.sounding_notes().is_empty())
	# a touch on a button must count once, not twice
	var loop_before := bool(App.song["loop_on"])
	var loop_btn := Vector2(761, 376)
	await _touch(0, loop_btn, true)
	await _touch(0, loop_btn, false)
	_expect("touching LOOP toggles it once", bool(App.song["loop_on"]) != loop_before)
	_expect("the LOOP button's light follows", main.btn_loop.lit == bool(App.song["loop_on"]))
	App.set_loop_on(loop_before)
	# touch on a mode button and on a drum pad
	await _touch(0, Vector2(162, 376), true)
	await _touch(0, Vector2(162, 376), false)
	_expect("touching DRUM switches mode", App.mode == "drum")
	await _touch(0, Vector2(486, 646), true)
	await _touch(0, Vector2(486, 646), false)
	_expect("touching the SNARE pad selects it", App.sel_drum == 1)
	var row_before := int(App.cur_pattern()["drums"][1][2])
	await _mouse(Vector2(24 + 872.0 / 16.0 * 2.5, 428), true)
	await _mouse(Vector2(24 + 872.0 / 16.0 * 2.5, 428), false)
	_expect("clicking step 3 switches it on", int(App.cur_pattern()["drums"][1][2]) == (row_before + 1) % 3)
	App.set_drum_step(1, 2, row_before)
	App.set_mode("synth")
	# computer keyboard
	await _key(KEY_A, true)
	await _key(KEY_D, true)
	_expect("computer keys A and D play C4 and E4", App.sounding_notes() == [60, 64])
	await _key(KEY_A, false)
	await _key(KEY_D, false)
	_expect("releasing the keys stops them", App.sounding_notes().is_empty())
	await _key(KEY_X, true)
	await _key(KEY_X, false)
	_expect("X raises the octave", int(App.song["octave"]) == 5)
	App.set_octave(4)
	# ordinary panel buttons must work by touch too
	main.panels.open("learn")
	await _wait(0.2)
	await _touch(0, Vector2(978, 105), true)
	await _touch(0, Vector2(978, 105), false)
	await _wait(0.1)
	_expect("touching Close shuts the panel", not main.panels.is_open())
	main.panels.close()
	# tapping the screen flips to the visual and back
	await _touch(0, Vector2(280, 218), true)
	await _touch(0, Vector2(280, 218), false)
	_expect("tapping the screen shows a visual", App.view_visual)
	await _mouse(Vector2(280, 218), true)
	await _mouse(Vector2(280, 218), false)
	_expect("clicking it again returns", not App.view_visual)
	print("INPUT OK" if _fails == 0 else "INPUT FAILED (%d)" % _fails)


## Push every knob on every page to its ends, in every mode and engine, with
## notes held, so any mistake in a rarely used corner shows up as an error.
func _exercise() -> void:
	print("exercising every control")
	var Song = load("res://core/song.gd")
	var Theory = load("res://core/music/theory.gd")
	App.set_mode("synth")
	App.set_slot(2)
	for e in Song.ENGINES:
		App.set_engine(String(e["id"]))
		for fx in 5:
			App.set_fx(fx)
			for p in App.pages().size():
				App.set_page(p)
				for v in [0.0, 1.0, 0.5]:
					for k in 4:
						App.set_knob(k, v)
					App.press("x1", 36)
					App.press("x2", 60)
					App.press("x3", 96)
					await get_tree().process_frame
					App.release_all()
	App.reset_slot(2)
	for sc in Theory.SCALE_ORDER:
		App.set_scale(sc)
		for key in [0, 5, 11]:
			App.set_key(key)
			for chord in 3:
				App.set_chord(chord)
				App.set_lock(chord == 0)
				for n in [0, 37, 61, 100, 127]:
					App.press("y", n)
					await get_tree().process_frame
					App.release("y")
	App.set_scale("major")
	App.set_key(0)
	App.set_chord(0)
	App.set_lock(false)
	for o in [1, 7, 4]:
		App.set_octave(o)
		await get_tree().process_frame
	for m in App.MODES:
		App.set_mode(m)
		for p in App.pages().size():
			App.set_page(p)
			for v in [0.0, 1.0, 0.5]:
				for k in 4:
					App.set_knob(k, v)
				await get_tree().process_frame
		for i in 8:
			App.select_number(i)
		await get_tree().process_frame
	App.set_mode("seq")
	App.select_step(3)
	App.press("z", 64)
	App.release("z")
	for k in 4:
		App.set_knob(k, 1.0)
	App.clear_step(3)
	App.clear_pattern("notes")
	App.set_mode("drum")
	for d in 8:
		App.select_drum(d)
		for st in 16:
			App.toggle_drum_step(st)
		await get_tree().process_frame
	App.clear_pattern("drums")
	App.toggle_play()
	await _wait(0.5)
	App.stop()
	App.new_project()
	App.set_tempo(100.0)
	await _wait(0.2)
	print("exercise done")


func _file_tests() -> void:
	print("file tests")
	var before := _fails
	var had: bool = App.engine.tape.has_audio(0)
	_expect("the tour recorded something on track 1", had)
	App.set_tempo(124.0)
	App.set_step(2, [65], 1)
	var saved: bool = await App.save_project("Tour Test")
	_expect("save reports success and the project is listed", saved and App.list_projects().has("tour-test"))
	App.new_project()
	_expect("a new project has an empty tape and default tempo", not App.engine.tape.has_audio(0) and int(App.song["bpm"]) == 100)
	var opened: bool = await App.load_project("tour-test")
	_expect("opening brings back the tape", opened and App.engine.tape.has_audio(0))
	_expect("opening brings back tempo and pattern", int(App.song["bpm"]) == 124 and App.cur_pattern()["notes"][2] != null)
	App.set_tempo(100.0)
	var path: String = await App.export_wav(dir + "/export.wav", 1)
	_expect("export wrote a WAV file", path != "" and FileAccess.file_exists(path))
	print("FILES OK" if _fails == before else "FILES FAILED")


func _run() -> void:
	await _wait(0.6)
	main.panels.close()
	await _input_tests()
	await _exercise()
	App.press("a", 60)
	App.press("b", 64)
	App.press("c", 67)
	await _wait(0.4)
	await _shot("01_synth_sawmill")
	App.release_all()
	for i in [1, 2, 3, 7]:
		App.set_slot(i)
		App.press("a", 62)
		await _wait(0.35)
		await _shot("02_slot_%d" % (i + 1))
		App.release_all()
	App.set_slot(0)
	App.set_lock(true)
	App.set_chord(1)
	App.set_page(2)
	App.press("a", 65)
	await _wait(0.3)
	await _shot("03_lock_chord_envelope")
	App.release_all()
	App.set_lock(false)
	App.set_chord(0)
	App.set_mode("drum")
	App.toggle_play()
	await _wait(1.3)
	await _shot("04_drum")
	App.set_mode("seq")
	App.set_step(0, [60], 2)
	App.set_step(4, [64, 67], 1)
	App.set_step(8, [72], 4)
	App.set_step(14, [59], 1)
	App.select_step(4)
	await _wait(0.5)
	await _shot("05_seq")
	App.set_mode("tape")
	App.set_count_in(false)
	_expect("the COUNT-IN button's light follows", not (main.ctx["count"] as Control).get("lit"))
	App.toggle_record()
	await _wait(2.5)
	await _shot("06_tape_recording")
	App.stop()
	App.set_mode("mix")
	App.toggle_play()
	await _wait(0.8)
	await _shot("07_mix")
	App.stop()
	await _file_tests()
	App.set_mode("synth")
	for id in App.mods.visuals():
		App.settings["visual"] = id
		main.screen.set_visual(true)
		for n in [48, 55, 60, 64, 67, 72, 79]:
			App.ping(n, 0.5)
			await _wait(0.12)
		App.hit_drum(0)
		await _wait(0.5)
		await _shot("08_" + id)
	main.screen.set_visual(false)
	main.panels.open("learn")
	await _wait(0.3)
	await _shot("09_panel_learn")
	main.panels.open("mods")
	await _wait(0.3)
	await _shot("10_panel_mods")
	main.panels.open("file")
	await _wait(0.3)
	await _shot("11_panel_file")
	main.panels.close()
	if main.lessons.lessons.size() > 0:
		main.lessons.start(String(main.lessons.lessons[0]["id"]))
		await _wait(0.4)
		await _shot("12_lesson")
		main.lessons.stop()
	App.set_theme("daylight")
	await _wait(0.3)
	await _shot("13_theme_daylight")
	App.set_theme("terminal")
	await _wait(0.3)
	await _shot("14_theme_terminal")
	App.set_theme("dusk")
	print("tour done")
	App.shutdown(1 if _fails > 0 else 0)
