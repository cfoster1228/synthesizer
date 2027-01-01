extends SceneTree
## Plays one sound of the library, twelve sixteenths on one key, into a WAV
## file, to be measured with tools/against_a_clip.py:
##   godot --headless -s tools/play_sound.gd -- "Storm Lead" 40 136 /tmp/ours.wav
## (the sound, the key as a MIDI number, the tempo, the file, and if you like
## how much Space, 0 to 1)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var app = root.get_node("App")
	await process_frame
	var found := {}
	for entry in app.library.sounds:
		if String(entry["name"]) == args[0]:
			found = load("res://core/library.gd").as_sound(entry)
	if found.is_empty():
		print("there is no sound called ", args[0])
		quit(1)
		return
	app.new_project()
	app.song["metronome"] = false
	app.song["space"] = float(args[4]) if args.size() > 4 else 0.15
	app.apply_mix()
	app.set_tempo(float(args[2]))
	app.clear_pattern()
	app.set_slot(0)
	app.load_sound(found)
	for i in 12:
		app.set_step(i, [int(args[1])], 0.62)
	app.engine.set_loop(false, 0, 1)
	app.engine.export_begin(0, false)
	var pcm: PackedByteArray = app.engine.export_pcm(int(44100 * (240.0 / float(args[2])) / 128))
	app.engine.export_end()
	load("res://core/files.gd").write_pcm16_stereo(args[3], pcm)
	print("played ", args[0], " into ", args[3])
	quit()
