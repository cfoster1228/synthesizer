extends "res://tests/tour.gd"
## Runs by itself on a phone (the "Android self-test" build): checks the
## engine, the sound output, touch, files and the phone's own windows, takes
## pictures, then quits. android/try_on_emulator.sh plays the person.
## On a computer:  godot --path . -- --selftest


func say(text: String) -> void:
	print("SELFTEST ", text)


func _ready() -> void:
	dir = "user://selftest"
	DirAccess.make_dir_recursive_absolute(dir)
	_check.call_deferred()


func _check() -> void:
	await wait(1.0)
	main.panels.close()
	App.set_ruler(false, false)         # somebody may have left the slide rule out
	_describe()
	await _shot_live("start")
	# a virtual phone draws two pictures a second; these checks need none
	RenderingServer.render_loop_enabled = false
	await _sound()
	await check_input()
	await check_studio()
	await check_monkey(20.0)
	await _file_tests()
	await _mod_tests()
	_theory()
	await _speed()
	RenderingServer.render_loop_enabled = true
	await _pictures()
	if OS.get_name() == "Android":
		await _phone_windows()
	say("finished with %d problems" % fails)
	await wait(0.5)
	App.new_project()
	App.shutdown(0)


func _shot_live(picture: String) -> void:
	await wait(0.35)
	main.queue_redraw()         # a phone draws nothing while nothing changes, and this would wait forever
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, picture])


func _describe() -> void:
	say("system %s %s, %s, %d cores, %s" % [OS.get_name(), OS.get_version(), Engine.get_architecture_name(), OS.get_processor_count(), RenderingServer.get_video_adapter_name()])
	say("screen %s at %d dpi, window %s, safe area %s" % [DisplayServer.screen_get_size(), DisplayServer.screen_get_dpi(), DisplayServer.window_get_size(), DisplayServer.get_display_safe_area()])
	say("layout: %s, canvas %s, kept clear left/top/right/bottom %s, one white key is %.0f units wide" % ["phone" if main.compact else "large", get_viewport().get_visible_rect().size, main.insets, main.keys.size.x / main.keys.WHITES])
	say("can share: %s, file picker: %s" % [Phone.can_share(), Phone.has_picker()])


func _sound() -> void:
	var e = App.engine
	expect("the fast engine is running", e.FULL)
	if not e.FULL:
		return
	if OS.get_name() == "Android":
		expect("the phone's fast sound path is open", App.fast_output)
	say("fast path: rate %d, burst %d x %d, low latency %d, exclusive %d, delay %.1f ms, dropouts %d" % [e.fast_output_info(2), e.fast_output_info(3), e.fast_output_info(4), e.fast_output_info(7), e.fast_output_info(6), e.fast_output_info(1), e.fast_output_info(5)])
	App.roll("groove")
	App.toggle_play()
	App.press("a", 60)
	App.press("b", 64)
	App.press("c", 67)
	var t0 := Time.get_ticks_usec()
	var p0: int = e.pos
	await wait(4.0)
	var real := (Time.get_ticks_usec() - t0) / 1000000.0
	var played: float = (int(e.pos) - p0) / 44100.0
	say("played %.2f s of music in %.2f s, engine load %.1f%%, delay %.1f ms, dropouts %d, %d frames per second" % [played, real, float(e.cpu_load) * 100.0, App.sound_delay() * 1000.0, e.fast_output_info(5), Engine.get_frames_per_second()])
	expect("music runs at the right speed", absf(played - real) < 0.25)
	expect("sound is coming out", float(e.out_peak) > 0.02)
	App.release_all()
	App.stop()


## Things that could get lost on the way into the app.
func _theory() -> void:
	expect("the signs of the sheet music are in the app", main.score.signs != null and main.score.signs.has_char(0xE050) and main.score.signs.has_char(0xE0A4))
	expect("and their license", FileAccess.get_file_as_string("res://ui/notes.license.txt").contains("SIL OPEN FONT LICENSE"))
	expect("all lessons are in the app (%d)" % main.lessons.lessons.size(), main.lessons.lessons.size() >= 120)
	var words := 0
	for file in ["words", "words_theory", "words_wall"]:
		for group: Dictionary in Files.read_json("res://lessons/%s.json" % file)["groups"]:
			for w: Dictionary in group["words"]:
				words += 1 if main.lessons.lesson_index(String(w.get("lesson", "01_hello"))) >= 0 else 0
	expect("all word lists, and every word has its lesson (%d)" % words, words >= 100)
	say("held like this: gravity %s, accelerometer %s" % [Input.get_gravity(), Input.get_accelerometer()])
	if OS.get_name() == "Android":
		expect("the phone tells how it is held", Input.get_gravity() != Vector3.ZERO or Input.get_accelerometer() != Vector3.ZERO)


func _pictures() -> void:
	App.new_project()
	App.dice = App.Dice.new(5)
	App.roll("groove")
	for m in App.MODES:
		App.set_mode(m)
		await _shot_live(m)
	App.set_mode("fam")
	for s in ["cables", "dice"]:
		App.set_surface(s)
		await _shot_live("fam_" + s)
	App.set_surface("steps")
	App.set_mode("synth")
	for p in ["learn", "setup", "mods", "sound", "kit", "styles", "export"]:
		main.panels.open(p)
		await _shot_live("panel_" + p)
	main.panels.close()
	await main.lessons.start("01_hello")
	await _shot_live("lesson")
	main.lessons.stop()
	App.library.apply_style(App.library.find_style("storm"))
	App.set_mode("drum")
	main._set_big(true)
	await _shot_live("grid_drum")
	App.set_mode("seq")
	App.set_note_track(1)
	main._set_big(true)
	await _shot_live("grid_seq")
	main._set_big(false)
	for m in ["song", "mix"]:
		App.set_mode(m)
		App.toggle_play()
		await wait(1.0)
		await _shot_live("storm_" + m)
		App.stop()
	App.new_project()
	App.set_mode("wall")
	for w in ["acid", "rain", "tilt"]:
		App.wall.open(w)
		if w == "acid":
			App.toggle_play()
		await wait(1.0)
		await _shot_live("wall_" + w)
	App.stop()
	for p in ["walls", "wall_add"]:
		main.panels.open(p)
		await _shot_live("panel_" + p)
	main.panels.close()
	for it in [["wall_06_by_itself", 4, "steps"], ["wall_12_through", 3, "field"], ["road_12_acid", 1, "acid"], ["theory_07_five_lines", 0, "staff"], ["theory_11_tune", 5, "paper"], ["theory_13_rough", 1, "comb"], ["theory_17_family", 0, "family"], ["27_moves", 8, "moves"], ["28_tape_tricks", 2, "tricks"], ["29_plugs", 9, "plugs"]]:
		await main.lessons.start(it[0])
		main.lessons._enter(it[1])
		if it[2] == "plugs":
			App.library.use_sound("Undertow")
		await _shot_live("lesson_" + it[2])
	main.lessons.stop()
	main.panels._course = "theory"
	main.panels.open("learn")
	await _shot_live("panel_theory")
	main.panels.open("words")
	await _shot_live("panel_words")
	main.panels._course = "play"
	main.panels.close()


## Windows that belong to the phone. The script outside watches for the words
## "NOW SHOWING", takes a picture, and presses the right thing.
func _phone_windows() -> void:
	say("NOW SHOWING permission")
	App.mic_start()
	var until := Time.get_ticks_msec() + 25000
	while not App.mic_recording and Time.get_ticks_msec() < until:
		await wait(0.2)
	expect("saying yes to the microphone starts the recording", App.mic_recording)
	await wait(1.5)
	var heard: int = App._mic_data.size()
	expect("the microphone delivers sound (%d samples)" % heard, heard > 1000)
	App.mic_stop()
	await wait(0.5)
	main.panels._new_file("screens", "typing_test", ".gd", App.mods.STARTER)
	say("NOW SHOWING editor")                  # someone taps into the text
	until = Time.get_ticks_msec() + 30000
	while Phone.keyboard_height() < 0.1 and Time.get_ticks_msec() < until:
		await wait(0.2)
	await wait(1.0)
	var covered: float = Phone.keyboard_height()
	var end: float = main.panels._editor.get_global_rect().end.y / main.size.y
	say("the keyboard covers %.0f%% of the screen, the editor is %.0f units tall and ends at %.0f%%" % [covered * 100.0, main.panels._editor.size.y, end * 100.0])
	expect("the phone's keyboard comes up", covered > 0.1)
	expect("and the text stays above it", end <= 1.0 - covered + 0.01)
	say("NOW SHOWING keyboard")
	await wait(4.0)
	main.panels.close()
	DirAccess.remove_absolute(App.mods.USER_DIR + "/screens/typing_test.gd")
	await wait(1.0)
	App.send_project()
	say("NOW SHOWING share")
	await wait(9.0)
	var picked := [""]
	var opened: bool = Phone.pick("Open a Sprocket project", PackedStringArray(["*.sprocket;Sprocket project;application/octet-stream"]), func(path: String): picked[0] = path)
	expect("the file picker opens", opened)
	say("NOW SHOWING picker")                  # (the app sleeps while the picker is up)
	var limit := Time.get_ticks_msec() + 40000
	while picked[0] == "" and Time.get_ticks_msec() < limit:
		await wait(0.2)
	say("picked: %s" % picked[0])
	expect("a file was chosen in it", picked[0] != "")
	if picked[0] != "":
		await wait(1.0)
		var got: bool = await App.open_project_file(picked[0])
		expect("and the project in it opens", got and App.project_name.begins_with("tour-test"))
	say("NOW SHOWING save")
	var saved := [0]
	Phone.save_copy(dir + "/export.wav", "saved-by-sprocket.wav", PackedStringArray(["*.wav;WAV audio;audio/x-wav"]), func(ok: bool): saved[0] = 1 if ok else -1)
	limit = Time.get_ticks_msec() + 40000
	while saved[0] == 0 and Time.get_ticks_msec() < limit:
		await wait(0.2)
	expect("a copy is saved where the person chose", saved[0] == 1)
