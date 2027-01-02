extends "res://tests/studio.gd"
## Drives the running instrument through everything it can do, checks what
## happens, and saves pictures.
##   godot --path . -- --tour=/tmp/shots                     everything
##   godot --path . -- --tour=/tmp/shots:shots               only the pictures
##   godot --path . -- --tour=/tmp/shots:input,files         only those checks
##                                       (input, studio, sound, strip, pointers, exercise, files, speed, shots,
##                                       monkey: a minute of taps without a plan,
##                                       rooms: the pictures of version 0.3, road: every step of that course,
##                                       readme: the pictures for docs/phone.png and docs/layout.png)
##   ... --phone=2424x1080@420,130                           in the phone layout

const Theory = preload("res://core/music/theory.gd")
const Phone = preload("res://core/phone.gd")
const Draw = preload("res://ui/draw.gd")

var arg := ""
var dir := "/tmp/sprocket_shots"
var parts: PackedStringArray = ["input", "studio", "sound", "strip", "pointers", "exercise", "files", "shots"]


func _ready() -> void:
	var a := arg.split("=")
	if a.size() > 1:
		var b := a[1].split(":")
		dir = b[0]
		if b.size() > 1:
			parts = b[1].split(",")
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _run() -> void:
	await wait(0.6)
	main.panels.close()
	# the checks do not need to see anything, only the pictures do
	RenderingServer.render_loop_enabled = false
	if parts.has("input"):
		App.new_project()
		await check_input()
	if parts.has("studio"):
		await check_studio()
	if parts.has("fingers_wall"):
		await check_wall()
	if parts.has("hardware"):
		await check_hardware()
	if parts.has("monkey"):
		await check_monkey()
	if parts.has("sound"):
		await check_two_versions()
		await check_maps()
	if parts.has("strip"):
		await check_strip()
	if parts.has("pointers"):
		await check_pointers()
	if parts.has("road"):
		await _road_shots()
	if parts.has("exercise"):
		await _exercise()
	if parts.has("files"):
		await _file_tests()
		await _mod_tests()
	if parts.has("speed"):
		await _speed()
	RenderingServer.render_loop_enabled = true
	if parts.has("list"):
		await _check_list()
	if parts.has("sheets"):
		await _sheet_shots()
	if parts.has("moves"):
		await _moves_shots()
	if parts.has("tricks"):
		await _tricks_shots()
	if parts.has("plugs"):
		await _plugs_shots()
	if parts.has("wall"):
		await _wall_shots()
	if parts.has("walls"):
		await _ready_walls()
	if parts.has("ruler"):
		await _ruler_shots()
	if parts.has("rooms"):
		await _studio_shots()
	if parts.has("maps"):
		await _genre_shots()
	if parts.has("readme"):
		await _readme_shots()
	if parts.has("shots"):
		await _shots()
	for s in Draw.trimmed:
		print("  cut short: \"%s\" to \"%s\"" % [s, Draw.trimmed[s]])
	print("TOUR OK" if fails == 0 else "TOUR FAILED (%d)" % fails)
	App.new_project()
	App.shutdown(0 if fails == 0 else 1)


func _shot(picture: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, picture])
	print("shot ", picture)
	RenderingServer.render_loop_enabled = false


## Push every knob on every page to its ends, in every mode and engine, with
## notes held, so any mistake in a rarely used corner shows up as an error.
func _exercise() -> void:
	print("exercising every control")
	App.set_mode("synth")
	App.set_slot(2)
	for e in NewSong.ENGINES:
		App.set_engine(String(e["id"]))
		for fx in App.Fx.NAMES.size():
			App.set_fx(fx)
			await _every_knob([36, 60, 96])
	App.reset_slot(2)
	for sc in Theory.SCALE_ORDER:
		App.set_scale(sc)
		for k in [0, 5, 11]:
			App.set_key(k)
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
		await _every_knob([])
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
	if App.engine.FULL:
		await _exercise_fam()
	App.toggle_play()
	await wait(0.5)
	App.stop()
	App.new_project()
	App.set_tempo(100.0)
	await wait(0.2)
	print("exercise done")


func _every_knob(notes: Array) -> void:
	for p in App.pages().size():
		App.set_page(p)
		for v in [0.0, 1.0, 0.5]:
			for k in 4:
				App.set_knob(k, v)
			for n in notes:
				App.press("x%d" % n, n)
			await get_tree().process_frame
			App.release_all()


func _exercise_fam() -> void:
	App.set_mode("fam")
	App.toggle_play()
	for which in ["voice", "kick"]:
		App.set_part(which)
		var n := App.fam_sound_names(which).size()
		for i in n:
			App.set_fam_sound(i)
			if i % 6 == 0:
				await _every_knob([48])
		for l in App.fam_lane_names():
			App.set_lane(l)
			for v in [0.0, 1.0, 0.4]:
				for st in 16:
					App.set_lane_value(l, st, v)
				await get_tree().process_frame
		for st in 16:
			App.hold_fam_step(st, true)
			App.set_knob(st % 4, st / 15.0)
			App.hold_fam_step(st, false)
		for i in 9:
			App.set_page(App.pages().find("MAKER"))
			App.set_knob(0, i / 8.0)
			for k in [1, 2, 3]:
				App.set_knob(k, 1.0)
				App.set_knob(k, 0.0)
				App.set_knob(k, 0.6)
			await get_tree().process_frame
	App.set_part("voice")
	for s in ["keys", "cables", "dice", "steps"]:
		App.set_surface(s)
		await get_tree().process_frame
	for j in 8:
		for s in 8:
			App.set_cable(j, s, 100 if s % 2 == 0 else -100)
		await get_tree().process_frame
	for i in 40:
		App.roll(["groove", "spread", "answer", "melody", "drums", "voice", "kick", "cables"][i % 8])
		await get_tree().process_frame
	App.set_mode("fx")
	for i in 17:
		App.select_fx(i)
		if i < 12:
			App.fx_pad("t", i)
		for k in 4:
			App.set_knob(k, 1.0)
			App.set_knob(k, 0.0)
			App.set_knob(k, 0.5)
		await get_tree().process_frame
		App.fx_release("t")
	for i in 5:
		App.toggle_finisher(i)
		await get_tree().process_frame
		App.toggle_finisher(i)
	App.stop()


## The same words for the same content, whatever order it is kept in.
func _plain(data) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(data)))


func _file_tests() -> void:
	print("file tests")
	App.set_mode("tape")
	App.set_count_in(false)
	App.toggle_record()
	App.press("r", 60)
	await wait(1.2)
	App.release("r")
	App.stop()
	await wait(0.2)
	expect("something was recorded on track 1", App.engine.tape_has(0))
	App.set_tempo(124.0)
	App.set_step(2, [65], 1)
	if App.engine.FULL:
		App.roll("groove")
	var fam := _plain(App.fam())
	var tape: PackedFloat32Array = App.engine.tape_samples(0)
	App.delete_project("tour-test")
	App.delete_project("tour-test-2")
	var saved: bool = await App.save_project("Tour Test")
	expect("save reports success and the project is listed", saved and App.list_projects().has("tour-test"))
	var packed: String = await App.send_project(false)
	expect("the project packs into one file (%d kB)" % (FileAccess.get_file_as_bytes(packed).size() / 1000.0), packed.ends_with("tour-test.sprocket"))
	App.new_project()
	expect("a new project has an empty tape and default tempo", not App.engine.tape_has(0) and int(App.song["bpm"]) == 100)
	var opened: bool = await App.load_project("tour-test")
	expect("opening brings back the tape", opened and App.engine.tape_samples(0) == tape)
	expect("opening brings back tempo and pattern", int(App.song["bpm"]) == 124 and App.cur_pattern()["notes"][2] != null)
	expect("opening brings back FAM", _plain(App.fam()) == fam)
	App.new_project()
	opened = await App.open_project_file(packed)
	expect("a received file opens under a name of its own", opened and App.project_name == "tour-test-2")
	expect("with the same tape, exactly", App.engine.tape_samples(0) == tape)
	expect("and the same FAM", _plain(App.fam()) == fam)
	var junk := "user://junk.sprocket"
	for bytes: PackedByteArray in [PackedByteArray(), "hello".to_utf8_buffer(), FileAccess.get_file_as_bytes(packed).slice(0, 3000), FileAccess.get_file_as_bytes(packed).slice(3000)]:
		var f := FileAccess.open(junk, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		opened = await App.open_project_file(junk)
		expect("a damaged file of %d bytes is refused" % bytes.size(), not opened)
	DirAccess.remove_absolute(junk)
	App.set_tempo(100.0)
	var path: String = await App.export_wav(dir + "/export.wav", 1)
	expect("export wrote a WAV file", path != "" and FileAccess.file_exists(path))
	main.panels.close()
	App.delete_project("tour-test")
	App.delete_project("tour-test-2")
	expect("deleted projects are gone", not App.list_projects().has("tour-test"))


## How much time the scripts need for one picture, in every mode, playing.
func _speed() -> void:
	App.dice = App.Dice.new(5)
	App.roll("groove")
	App.toggle_play()
	var stops: Array = App.MODES.duplicate()
	if App.engine.FULL:
		stops.append_array(["grid drum", "grid seq", "storm", "acid", "swarm", "choir", "draw", "chopper", "duo", "buzz", "song storm", "mix storm"])
	for m: String in stops:
		if App.MODES.has(m):
			App.set_mode(m)
		elif m.begins_with("grid"):
			if m.ends_with("drum"):
				App.stop()
				App.library.apply_style(App.library.find_style("storm"))
				App.toggle_play()
			App.set_mode(m.get_slice(" ", 1))
			App.set_note_track(1)
			main._set_big(true)
		elif m.ends_with(" storm"):
			App.set_mode(m.get_slice(" ", 0))
		else:
			main._set_big(false)
			App.set_mode("synth")
			App.library.use_sound({"storm": "Super Saw", "acid": "Acid Line", "swarm": "Hoover", "choir": "Choir Aah", "draw": "Fairground", "chopper": "Break Chopper", "duo": "Storm Lead", "buzz": "Honeybee"}[m])
			for i in 3:
				App.press("speed%d" % i, 55 + 4 * i)
		await wait(0.3)
		# nothing is drawn now, so frames follow each other as fast as the scripts allow
		var n := 0
		var worst := 0
		var from := Time.get_ticks_usec()
		var last := from
		while last - from < 1500000:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			worst = maxi(worst, now - last)
			last = now
			n += 1
		# every separate shape costs the graphics chip a call; phones like few of them
		RenderingServer.render_loop_enabled = true
		for i in 4:
			await RenderingServer.frame_post_draw
		var calls := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		RenderingServer.render_loop_enabled = false
		print("  %-10s %.2f ms of scripts per picture, at worst %.1f ms, %d draw calls" % [m, (last - from) / 1000.0 / n, worst / 1000.0, calls])
		App.release_all()
	App.stop()


## Screens written on the device itself.
func _mod_tests() -> void:
	print("mod tests")
	var Mods = load("res://core/mods.gd")
	expect("the starter screen passes the check", Mods.check_script(App.mods.STARTER) == "")
	expect("a screen with a mistake is refused", Mods.check_script(App.mods.STARTER.replace("func draw(c: CanvasItem) -> void:", "func draw(c: CanvasItem) -> void")) != "")
	expect("something that is not a screen is refused", Mods.check_script("hello") != "")
	main.panels._new_file("screens", "tour_screen", ".gd", App.mods.STARTER.replace("My First Screen", "Tour Screen"))
	await wait(0.1)
	main.panels._save_and_run()
	await wait(0.1)
	expect("Save and run shows the new screen", App.view_visual and main.screen.mod_id == "tour_screen" and main.screen.mod != null)
	App.ping(60, 0.2)
	await wait(0.2)
	expect("and it hears the notes", main.screen.mod != null and not main.screen.mod.get("dots").is_empty())
	main.screen.set_visual(false)
	DirAccess.remove_absolute(App.mods.USER_DIR + "/screens/tour_screen.gd")
	App.settings["visual"] = ""
	main.panels._reload_mods()
	main.panels.close()
	expect("a deleted screen is gone after reloading", not App.mods.screens.has("tour_screen"))


## Sheets of music and the pictures that go with them.
func _sheet_shots() -> void:
	var lp: Node = main.lessons
	main.panels._course = "theory"
	main.panels._picked = ""
	main.panels.open("learn")
	await wait(0.2)
	await _shot("sheet_0_course")
	main.panels._practice = "rhythm"
	main.panels.open("learn")
	await wait(0.2)
	await _shot("sheet_0_practice")
	main.panels._course = "play"
	main.panels._practice = ""
	main.panels.close()
	App.set_mode("synth")
	App.set_key(0)
	App.set_scale("major")
	for it in [
		["rhythm", {"kind": "rhythm", "text": "x:q x x:e x x:q | x:h r:q x:e. x:s", "count": true}],
		["rhythm2", {"kind": "rhythm", "text": "x:s x x x x:e x:s x r:e x x:et x x | x:e. x x:e r:q x:q~ x:e x", "count": true}],
		["read", {"text": "C4:q E4 G4:h | C5:e B4 A4 G4 F4:q. D4:e | C4:w", "names": true, "at": 2, "marks": {0: "good", 1: "bad"}}],
		["chords", {"text": "C4+E4+G4:h F4+A4+C5 | G4+B4+D5+F5:h. r:q | C4+E4+G4+C5:w", "above": [[0, "C"], [24, "F"], [48, "G7"], [96, "C"]]}],
		["grand", {"text": "C3+G3+E4+C5:h G2+F4+B4 | C3:q E3 G3 C4 | E4:q G4 C5:h", "clef": "grand"}],
		["touch", {"text": "", "clef": "treble", "touch": true, "no_meter": true, "placed": [[67, 300.0], [60, 400.0]], "ghost": 74, "ghost_x": 500.0, "ghost_mark": "bad"}],
	]:
		lp._put_score(it[1])
		await wait(0.1)
		await _shot("sheet_" + it[0])
	App.set_key(9)
	lp._put_score({"text": "A4:q C#5 E5 A5 | G#5:e F#5 E5 D5 C#5 B4 A4 G4 | G#4:w", "names": true})
	await _shot("sheet_sharps")
	App.set_key(3)
	lp._put_score({"text": "Eb4:q G4 Bb4 Eb5 | D5:e C5 Bb4 A4 Ab4 G4 F4 E4 | Eb4:w", "numbers": true})
	await _shot("sheet_flats")
	App.set_key(0)
	for it in [
		["comb1", {"kind": "comb", "notes": [36], "teeth": 12}], ["comb5", {"kind": "comb", "notes": [60, 67]}], ["comb3", {"kind": "comb", "notes": [60, 64]}],
		["comb2", {"kind": "comb", "notes": [60, 61]}], ["circle", {"kind": "circle", "key": true, "path": [[11, 0], [0, 1], [1, 2]], "words": ["Twelve fifths", "and you are home again."]}],
		["fifths", {"kind": "fifths"}], ["family", {"kind": "family"}],
		["voices", {"kind": "voices", "chords": [[60, 64, 67], [60, 65, 69], [59, 62, 67], [60, 64, 67]]}],
	]:
		lp._put_score(it[1])
		await wait(0.1)
		await _shot("sheet_" + it[0])
	App.set_key(9)
	App.set_scale("dorian")
	lp._put_score({"kind": "fifths"})
	await _shot("sheet_fifths_dorian")
	lp._put_score({"kind": "family"})
	App.press("x", 60)
	App.press("y", 64)
	App.press("z", 67)
	await _shot("sheet_family_c")
	App.release_all()
	for style in ["pocket_pop", "trance", "jungle"]:
		App.library.apply_style(App.library.find_style(style))
		App.set_pattern(2)
		App.set_mode("seq")
		App.set_note_track(1)
		lp._put_score({"kind": "tune"})
		await _shot("sheet_tune_" + style)
		lp._put_score({"kind": "coach"})
		await _shot("sheet_coach_" + style)
		lp._put_score({})
		main._set_big(true)
		await wait(0.1)
		await _shot("sheet_grid_" + style)
		main.set_paper(true)
		await wait(0.1)
		await _shot("sheet_paper_" + style)
		main._set_big(false)


## The list of sounds: it opens where the sound in use is, and says something about every one.
func _check_list() -> void:
	App.set_mode("synth")
	var longest := ""
	for s in App.library.sounds:
		if not s.has("row"):
			continue
		App.library.use_sound(s["name"])
		main.panels.open("sound")
		if main.panels._group != s["group"]:
			fails += 1
			print("FAIL the list does not open at ", s["name"])
		main.panels.close()
		if String(s["name"]).length() + String(s["about"]).length() > longest.length():
			longest = "%s: %s" % [s["name"], s["about"]]
	for group in App.library.groups():
		var first: Dictionary = App.library.in_group(group)[0]
		App.library.use_sound(first["name"])
		main.panels.open("sound")
		await wait(0.2)
		main.panels._on_message(longest + ".")
		await _shot("list_" + group)
		main.panels._scroll.scroll_vertical = 100000
		await wait(0.2)
		await _shot("list_%s_end" % group)
		main.panels.close()
		App.library.use_sound(App.library.in_group(group)[-1]["name"])      # the last one: the list goes to it by itself
		main.panels.open("sound")
		await wait(0.2)
		var seen := false
		for b in main.panels.find_children("", "Button", true, false):
			if b.text == String(App.slot()["name"]) and main.panels._scroll.get_global_rect().encloses(b.get_global_rect()):
				seen = true
		if not seen:
			fails += 1
			print("FAIL the list does not go to ", App.slot()["name"])
		main.panels.close()
	print("longest line: ", longest)


## Pictures of every screen, page and panel.
func _shots() -> void:
	App.new_project()
	App.set_count_in(false)
	main.info.show_toast("")
	main.info._toast_until = 0
	App.press("a", 60)
	App.press("b", 64)
	App.press("c", 67)
	await wait(0.4)
	await _shot("01_synth")
	App.release_all()
	for i in [1, 2, 3, 7]:
		App.set_slot(i)
		App.press("a", 62)
		await wait(0.35)
		await _shot("02_slot_%d" % (i + 1))
		App.release_all()
	App.set_slot(0)
	App.set_lock(true)
	App.set_chord(1)
	App.set_page(2)
	App.press("a", 65)
	await wait(0.3)
	await _shot("03_lock_chord_envelope")
	App.release_all()
	App.set_lock(false)
	App.set_chord(0)
	App.set_mode("drum")
	App.toggle_play()
	await wait(1.3)
	await _shot("04_drum")
	App.set_mode("seq")
	App.set_step(0, [60], 2)
	App.set_step(4, [64, 67], 1)
	App.set_step(8, [72], 4)
	App.set_step(14, [59], 1)
	App.select_step(4)
	await wait(0.5)
	await _shot("05_seq")
	if App.engine.FULL:
		await _fam_shots()
	App.set_mode("tape")
	App.stop()
	App.toggle_record()
	await wait(0.6)
	if App.engine.FULL:
		App.fx_pad("t", 9)
		await wait(0.7)
		App.fx_release("t")
		await wait(0.4)
		App.fx_pad("t", 7)
		await wait(0.5)
		App.fx_release("t")
	await wait(0.5)
	await _shot("08_tape_recording")
	App.stop()
	App.set_mode("mix")
	App.toggle_play()
	await wait(0.8)
	await _shot("09_mix")
	if App.engine.FULL:
		App.set_mode("fx")
		App.fx_pad("t", 9)
		App.fx_pad("u", 2)
		await wait(0.3)
		await _shot("10_fx")
		App.fx_release("t")
		App.fx_release("u")
	App.stop()
	App.set_mode("synth")
	for id in App.mods.visuals():
		App.settings["visual"] = id
		main.screen.set_visual(true)
		for n in [48, 55, 60, 64, 67, 72, 79]:
			App.ping(n, 0.5)
			await wait(0.08)
		App.hit_drum(0)
		await wait(0.25)
		await _shot("11_visual_" + String(id))
	main.screen.set_visual(false)
	App.settings["visual"] = ""
	for t: String in App.mods.themes:
		App.set_theme(t)
		await wait(0.1)
		await _shot("12_theme_" + t)
	App.set_theme("dusk")
	for p in ["learn", "file", "export", "sampler", "mods", "setup", "about", "sound"]:
		main.panels.open(p)
		await wait(0.2)
		await _shot("13_panel_" + p)
	App.set_mode("fam")
	App.set_part("voice")
	main.panels.open("famsound")
	await wait(0.2)
	await _shot("13_panel_famsound")
	App.set_part("kick")
	main.panels.open("famsound")
	await wait(0.2)
	await _shot("13_panel_famkick")
	main.panels._new_file("screens", "tour_screen", ".gd", App.mods.STARTER)
	await wait(0.2)
	await _shot("13_panel_editor")
	main.panels.close()
	DirAccess.remove_absolute(App.mods.USER_DIR + "/screens/tour_screen.gd")
	App.set_mode("synth")
	await _lesson_shots()


func _fam_shots() -> void:
	App.set_mode("fx")
	await wait(0.2)
	await _shot("06_fx_silent")
	App.set_mode("fam")
	await wait(0.2)
	await _shot("06_fam_empty")
	App.dice = App.Dice.new(5)
	App.roll("groove")
	for l in App.fam_lane_names():
		App.set_lane(l)
		await wait(0.25)
		await _shot("06_fam_" + l)
	App.set_surface("keys")
	App.press("a", 60)
	await wait(0.2)
	await _shot("06_fam_keys")
	App.release_all()
	App.set_cable(3, 1, 80)
	App.set_cable(6, 5, -60)
	App.set_surface("cables")
	await wait(0.2)
	await _shot("06_fam_cables")
	App.set_surface("dice")
	await wait(0.2)
	await _shot("06_fam_dice")
	App.set_part("kick")
	App.set_surface("steps")
	await wait(0.2)
	await _shot("07_fam_kick")


## The second course: its list, its words, and a comparison before and after the answer.
func _sound_shots() -> void:
	main.panels._course = "sound"
	main.panels._picked = ""
	main.panels.open("learn")
	await wait(0.2)
	await _shot("21_course_sound")
	main.panels.open("words")
	await wait(0.2)
	await _shot("21_words")
	main.panels._course = "play"
	main.panels.close()
	main.lessons.start("sound_01_layers")
	await wait(0.3)
	App.toggle_play()
	await wait(0.6)
	await _shot("21_layers")
	main.lessons.start("sound_07_bright")
	await wait(0.6)
	await _shot("21_compare")
	main.lessons._enter(4)
	await wait(0.3)
	await _shot("21_question")
	main.lessons.stop()


## The third course: its list, and the map as a song, a loop, a real track, a chart and an empty one.
func _genre_shots() -> void:
	var lp: Node = main.lessons
	main.panels._course = "genres"
	main.panels._picked = ""
	main.panels.open("learn")
	await wait(0.2)
	await _shot("22_course_genres")
	main.panels._course = "play"
	main.panels.close()
	for it: Array in [["genre_01_map", 0, 14.4, "song"], ["genre_02_stack", 6, -1.0, "loop"], ["genre_04_doorways", 4, -1.0, "versions"], ["genre_05_fifteen", 3, 40.0, "real"],
			["genre_06_family", 0, -1.0, "speeds"], ["genre_06_family", 3, -1.0, "years"], ["genre_07_jungle", 4, 29.0, "jungle"], ["genre_08_atmospheric", 4, 20.0, "atmospheric"],
			["genre_09_breakcore", 4, 37.0, "breakcore"], ["genre_10_dubstep", 5, 30.0, "dubstep"], ["genre_11_wave", 5, 60.0, "wave"], ["genre_12_phonk", 5, 38.0, "phonk"], ["genre_14_borrow", 6, 18.0, "mix"]]:
		await lp.start(it[0])
		await wait(0.1)
		if it[1] > 0:
			lp._enter(it[1])
		if it[3] == "speeds":
			lp.map_row(2)
		if it[2] >= 0.0:
			App.map_go(it[2])
			if not App.engine.playing:
				App.toggle_play()
		await wait(0.4)
		await _shot("22_" + it[3])
	await lp.start("genre_15_build")
	for row: Array in [[0, [0, 1, 1, 1, 0, 1, 1, 0]], [1, [0, 1, 1, 1, 1, 1, 1, 0]], [2, [1, 1, 1, 1, 1, 1, 1, 1]], [3, [1, 0, 0, 0, 1, 0, 0, 1]]]:
		for j in 8:
			if row[1][j] == 1:
				lp.map_cell(row[0], j, 1)
	lp._enter(5)
	App.map_go(9.0)
	App.toggle_play()
	await wait(0.4)
	await _shot("22_build")
	lp.stop()


func _lesson_shots() -> void:
	# the teacher's remarks, and messages while a panel is open
	main.lessons.start("01_hello")
	await wait(0.2)
	main.lessons._enter(1)
	main.lessons._say("That was F#4. Look for the glowing key.", false)
	await _shot("19_remark_hint")
	main.lessons.solved = true
	main.lessons._say(String(main.lessons.step()["after"]), true)
	await _shot("19_remark_after")
	main.lessons.stop()
	main.panels.open("sampler")
	App.toast.emit("Without the microphone the Sampler can still load WAV files.")
	await _shot("19_message")
	main.panels._new_file("screens", "broken", ".gd", "extends Node\nfunc x(:\n")
	main.panels._save_and_run()
	await _shot("19_problem")
	DirAccess.remove_absolute(main.panels._edit_path)
	main.panels._editor = null
	main.panels.close()
	main.info._toast_until = 0
	await _sound_shots()
	await _genre_shots()
	for i in main.lessons.lessons.size():
		var l: Dictionary = main.lessons.lessons[i]
		main.lessons.start(String(l["id"]))
		await wait(0.35)
		await _shot("20_lesson_%02d" % (i + 1))
		main.lessons.stop()
	App.set_mode("synth")


## A picture of every step of the course from jungle to trance.
func _road_shots() -> void:
	var lp: Node = main.lessons
	for id in App.mods.ROAD_LESSONS:
		await lp.start(id)
		for i in (lp.current["steps"] as Array).size():
			if i > 0:
				lp._enter(i)
			await wait(0.5)
			await _shot("road_%s_%d" % [String(id).substr(5, 2), i + 1])
		App.stop()
		lp.stop()


## The slide rule: locked to the scale, free, in another key, and with a finger on it.
func _ruler_shots() -> void:
	App.new_project()
	App.set_mode("synth")
	App.library.use_sound("Honeybee")
	App.set_ruler(true, false)
	App.set_lock(true)
	main.info._toast_until = 0
	await wait(0.4)
	await _shot("ruler_lock")
	var r: Control = main.ruler
	await touch(0, at(r, Vector2(0.1, 0.8)), true)
	for i in 12:
		await drag(0, at(r, Vector2(0.1 + 0.03 * i, 0.8)), Vector2(r.size.x * 0.03, 0))
	await wait(0.3)
	await _shot("ruler_finger")
	await touch(0, at(r, Vector2(0.43, 0.8)), false)
	App.set_lock(false)
	await touch(0, at(r, Vector2(0.7, 0.12)), true)
	await wait(0.3)
	await _shot("ruler_shake")
	await touch(0, at(r, Vector2(0.7, 0.12)), false)
	App.set_key(7)
	App.set_scale("minor pentatonic")
	App.set_lock(true)
	App.hint = {"keys": [67, 72], "next": 67, "controls": []}
	await wait(0.3)
	await _shot("ruler_hint")
	App.hint = {}
	App.set_ruler(false, false)


## Pictures of what came with version 0.3: tracks, songs, new sounds, the big
## grid, the mixer and the panels that go with them.
## Knobs that move by themselves.
func _moves_shots() -> void:
	App.new_project()
	App.library.apply_style(App.library.find_style("acid"))
	App.set_mode("synth")
	App.set_page(0)
	main.info._toast_until = 0
	await wait(0.3)
	await _shot("moves_synth_still")
	var pat := App.cur_pattern()
	var lane := int(App.song["lane"])
	var n: int = App.Patterns.steps(pat)
	var cut: int = App.Song.cutoff_knob(App.engine_id())
	App.Moves.lane(pat, lane)[App.Moves.KEYS[cut]] = App.Moves.from_text("0:15 %d:85 %d:20" % [n * 3 / 4, n], n)
	App.Moves.lane(pat, lane)["k1"] = App.Moves.from_text("0:80 %d:30 %d-" % [n / 2, n / 2], n)
	App.Moves.lane(pat, lane)["level"] = App.Moves.from_text("0:70 %d:100" % (n - 1), n)
	App.send_moves(lane)
	App.changed.emit("knobs")
	App.toggle_play()
	await wait(1.2)
	await _shot("moves_synth")
	App.set_catch(true)
	main.info._toast_until = 0
	await wait(0.2)
	await _shot("moves_synth_catch")
	App.set_catch(false)
	App.set_mode("mix")
	App.select_part(1 + lane)
	App.set_page(App.pages().find("PART"))
	main.info._toast_until = 0
	await wait(0.4)
	await _shot("moves_mix")
	App.set_mode("seq")
	main._set_big(true)
	main.set_lines(true)
	main.lines.knob = cut
	main.info._toast_until = 0
	await wait(0.5)
	await _shot("moves_lines")
	main.panels.open("moves")
	await wait(0.2)
	await _shot("moves_panel")
	main.panels.close()
	App.clear_pattern("notes")
	await wait(0.2)
	await _shot("moves_empty")
	App.undo_pattern()
	App.stop()
	main._set_big(false)


## The tape and what can be done to it.
func _tricks_shots() -> void:
	App.new_project()
	App.set_mode("tape")
	main.lessons._do(["tempo", "clips"])
	main.lessons._do(["tape", 0, [["drums_main", 0, 4]]])
	main.lessons._do(["tape", 1, [["tune_bells", 0, 4]]])
	main.lessons._do(["tape", 2, [["bed_plain", 0, 4]]])
	App.set_track(1)
	App.set_tricks(true)
	main.info._toast_until = 0
	App.toggle_play()
	await wait(0.6)
	await _shot("tricks")
	App.tape_trick("back")
	await wait(0.4)
	await _shot("tricks_back")
	App.set_track(0)
	App.tape_trick("half")
	await wait(0.4)
	await _shot("tricks_half")
	App.tape_trick("again")
	await wait(0.4)
	await _shot("tricks_again")
	App.stop()
	App.engine.tape_clear()
	App.set_tricks(false)


## The patch bay of a sound.
## The wall in all its states.
func _wall_shots() -> void:
	App.new_project()
	App.set_mode("wall")
	main.info._toast_until = 0
	await wait(0.4)
	await _shot("wall_first")
	App.press("t", 57)
	await wait(0.5)
	await _shot("wall_played")
	App.release("t")
	App.wall.sel = "filter"
	main.wall._show_bubble()
	main.wall._mods["filter"].queue_redraw()
	await wait(0.2)
	await _shot("wall_bubble")
	App.wall.sel = ""
	App.wall.sel_plug = ["filter", "cutoff"]
	main.wall._show_bubble()
	main.wall._cables.queue_redraw()
	await wait(0.2)
	await _shot("wall_plug")
	App.wall.sel_plug = []
	App.wall.armed = ["wave", "o", "square"]
	main.wall._show_bubble()
	await wait(0.2)
	await _shot("wall_armed")
	App.wall.armed = []
	main.wall._check()
	await wait(0.2)
	await _shot("wall_check")
	main.wall._say_nothing()
	main.wall.show_keys(true)
	await wait(0.3)
	await _shot("wall_keys")
	main.wall.show_keys(false)
	App.settings.erase("wall_keys")
	main.panels.open("wall_add")
	await wait(0.3)
	await _shot("wall_add")
	main.panels.open("walls")
	await wait(0.3)
	await _shot("wall_list")
	main.panels.close()
	App.wall.clear()
	var row := 0
	for kind: String in App.Wall.ORDER:
		if kind != "out":
			App.wall.add(kind, row)
			row = 1 - row
	App.wall.sel = ""
	main.wall._show_bubble()
	App.toggle_play()
	for i in 8:
		main.wall._slide_to(Vector2(i * main.wall._room().x * 0.95, 0))
		await wait(0.2)
		await _shot("wall_all_%d" % i)
	App.stop()
	App.wall.open("dice")
	App.toggle_play()
	for look in ["daylight", "terminal"]:
		App.set_theme(look)
		await wait(0.6)
		await _shot("wall_" + look)
	App.set_theme("dusk")
	App.stop()
	App.wall.add("code")
	App.wall.sel = "code"
	main.panels.open("wall_code")
	await wait(0.3)
	await _shot("wall_code")
	main.panels.close()
	App.new_project()


## Every wall that comes with Sprocket, running.
func _ready_walls() -> void:
	App.new_project()
	App.set_mode("wall")
	for w: Dictionary in App.wall.list():
		if w["mine"]:
			continue
		App.wall.open(w["id"])
		main.info._toast_until = 0
		if w["id"] != "drone" and w["id"] != "rain":
			App.toggle_play()
		App.press("t", 60)
		await wait(1.3)
		await _shot("ready_%s" % w["id"])
		App.release("t")
		App.stop()
	App.new_project()


## What the README shows: a sound, a beat, a song, a wall, the mixer, the pads, FAM and a lesson.
func _readme_shots() -> void:
	App.library.apply_style(App.library.find_style("storm"))
	App.set_mode("synth")
	App.library.use_sound("Super Saw")
	App.set_octave(4)
	App.press("t", 64)
	App.press("y", 67)
	App.press("u", 71)
	main.info._toast_until = 0
	await wait(0.5)
	await _shot("readme_1_synth")
	App.release_all()
	App.library.apply_style(App.library.find_style("storm"))
	main.info._toast_until = 0
	App.toggle_play()
	App.set_mode("drum")
	main._set_big(true)
	await wait(0.6)
	await _shot("readme_2_drum")
	main._set_big(false)
	App.stop()
	App.set_mode("song")
	App.toggle_play()
	App.engine.seek(int(24 * 16 * App.engine.samples_per_step()))
	await wait(1.3)
	await _shot("readme_3_song")
	App.set_mode("mix")
	App.set_page(3)
	App.select_part(2)
	await wait(0.7)
	await _shot("readme_5_mix")
	App.set_mode("fx")
	App.set_fx_bank(1)
	App.fx_pad("t", 0)
	await wait(0.6)
	await _shot("readme_6_fx")
	App.fx_release("t")
	App.set_fx_bank(0)
	App.new_project()
	App.set_mode("wall")
	App.wall.open("big")
	App.toggle_play()
	main.info._toast_until = 0
	await wait(1.6)
	await _shot("readme_4_wall")
	App.new_project()
	App.dice = App.Dice.new(5)
	App.roll("groove")
	App.set_mode("fam")
	App.toggle_play()
	main.info._toast_until = 0
	await wait(1.0)
	await _shot("readme_7_fam")
	App.stop()
	await main.lessons.start("theory_11_tune")
	main.lessons._enter(3)
	main.info._toast_until = 0
	await wait(0.8)
	await _shot("readme_8_lesson")
	main.lessons.stop()
	main.panels.open("about")
	await wait(0.3)
	await _shot("readme_about")
	main.panels.close()


func _plugs_shots() -> void:
	App.new_project()
	App.set_mode("synth")
	App.set_page(App.pages().find("CABLES"))
	main.info._toast_until = 0
	await wait(0.3)
	await _shot("plugs_empty")
	App.set_plug("k0", "stairs", 0.3)
	App.set_plug("pitch", "random", -0.2)
	App.set_plug("level", "kick", -0.8)
	App.set_plug("k2", "wobble", 0.45)
	App.press("t", 64)
	App.toggle_play()
	main.info._toast_until = 0
	await wait(0.7)
	await _shot("plugs_four")
	main.bay._told = 6
	await wait(0.2)
	await _shot("plugs_told")
	main.bay._told = -1
	main.bay._armed = 5
	await wait(0.2)
	await _shot("plugs_armed")
	main.bay._armed = -1
	App.release("t")
	App.stop()
	App.library.use_sound("Grand Piano")
	App.set_plug("k1", "touch", 0.5)
	await wait(0.3)
	await _shot("plugs_few")
	App.set_theme("daylight")
	await wait(0.3)
	await _shot("plugs_daylight")
	App.set_theme("dusk")


func _studio_shots() -> void:
	App.new_project()
	App.dice = App.Dice.new(5)
	App.roll("groove")
	App.set_mode("fam")
	App.toggle_play()
	main.info._toast_until = 0
	await wait(1.0)
	await _shot("fam")
	App.stop()
	App.library.apply_style(App.library.find_style("storm"))
	App.set_mode("song")
	App.toggle_play()
	App.engine.seek(int(24 * 16 * App.engine.samples_per_step()))
	await wait(1.3)
	await _shot("song")
	App.set_mode("mix")
	await wait(0.7)
	await _shot("mix")
	App.set_page(3)
	App.select_part(2)
	await wait(0.4)
	await _shot("mix_part")
	App.set_mode("fx")
	App.set_fx_bank(1)
	App.fx_pad("t", 0)
	await wait(0.6)
	await _shot("fx2")
	App.fx_release("t")
	App.set_fx_bank(0)
	App.set_mode("seq")
	App.set_note_track(1)
	await wait(0.4)
	await _shot("seq")
	main._set_big(true)
	await wait(0.4)
	await _shot("seq_grid")
	App.set_note_track(2)
	main._find_octave()
	await wait(0.3)
	await _shot("seq_grid_pad")
	App.set_mode("drum")
	await wait(0.4)
	await _shot("drum")
	main._set_big(true)
	await wait(0.4)
	await _shot("drum_grid")
	main._set_big(false)
	App.stop()
	for id in ["storm", "acid", "swarm", "choir", "draw", "chopper", "duo", "buzz"]:
		App.set_mode("synth")
		App.set_note_track(0)
		App.library.use_sound({"storm": "Super Saw", "acid": "Acid Line", "swarm": "Hoover", "choir": "Choir Aah", "draw": "Fairground", "chopper": "Break Chopper", "duo": "Storm Lead", "buzz": "Honeybee"}[id])
		if id == "acid":
			var acid := []
			for word in ["A2", "", "A2", "C3", "", "E3", "", "A2", "G2", "", "A2", "A3", "", "E3", "D3", ""]:
				acid.append(word)
			for s in 16:
				if acid[s] != "":
					App.set_step(s, [App.library.Styles.note(acid[s])])
			App.toggle_mark(3, "accent")
			App.toggle_mark(3, "slide")
			App.toggle_mark(11, "accent")
		App.press("t", 60 if id != "chopper" else 53, 0.9)
		App.press("u", 64 if id != "chopper" else 55, 0.9)
		await wait(0.35)
		await _shot("synth_" + id)
		App.release("t")
		App.release("u")
	App.set_page(App.pages().size() - 1)
	App.set_knob(0, 0.2)
	await _shot("synth_arp")
	App.library.apply_style(App.library.find_style("trance"))
	App.set_mode("song")
	for id in ["vis_warehouse", "vis_robot"]:
		App.settings["visual"] = id
		main.screen.set_visual(true)
		App.stop()
		App.engine.seek(int(16 * 16 * App.engine.samples_per_step()))
		App.toggle_play()
		await wait(1.25)
		await _shot(id + "_1")
		await wait(0.37)
		await _shot(id + "_2")
		App.engine.seek(int(33 * 16 * App.engine.samples_per_step()))      # the breakdown: no kick
		await wait(4.0)
		await _shot(id + "_3")
	App.stop()
	main.screen.set_visual(false)
	App.settings["visual"] = ""
	for which in ["sound", "effect", "kit", "pattern", "section", "styles", "export", "setup", "sampler", "mods", "learn"]:
		App.set_mode("drum" if which == "kit" else ("song" if which == "section" else "synth"))
		main.panels.open(which)
		await wait(0.25)
		await _shot("panel_" + which)
		main.panels.close()
