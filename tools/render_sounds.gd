extends SceneTree
## Plays every sound of the library (one note) and every drum kind into WAV
## files, for tools/even_out.py. Run it with:
##   godot --headless -s tools/render_sounds.gd -- <folder>

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var app = root.get_node("App")
	await process_frame
	var Sounds = load("res://core/sounds.gd")
	var Song = load("res://core/song.gd")
	var Patterns = load("res://core/patterns.gd")
	var Files = load("res://core/files.gd")
	var Library = load("res://core/library.gd")
	app.new_project()
	app.song["space"] = 0.0
	app.song["metronome"] = false
	app.apply_mix()
	app.set_tempo(120.0)
	app.clear_pattern()
	var i := 0
	for entry in app.library.sounds:
		if not entry.has("row"):
			continue
		var sound: Dictionary = Library.as_sound(entry)
		sound["trim"] = 1.0
		app.set_slot(0)
		app.load_sound(sound)
		var note: int = (int(entry["octave"]) + 1) * 12 + (4 if sound["engine"] != "chopper" else 0)
		app.set_step(0, [note], 8)
		app.engine.set_loop(false, 0, 1)
		app.engine.export_begin(0, false)
		var pcm: PackedByteArray = app.engine.export_pcm(300)
		app.engine.export_song_over()
		pcm.append_array(app.engine.export_pcm(400))
		app.engine.export_end()
		Files.write_pcm16_stereo("%s/%02d.wav" % [out, i], pcm)
		i += 1
	for k in Sounds.KINDS.size():
		var hit: PackedFloat32Array = app.engine.drum_kind(k, 0.5, 0.5, 0.5)
		Files.write_float_mono("%s/kind%02d.wav" % [out, k], hit)
	print("rendered %d sounds" % i)
	quit()
