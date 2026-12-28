extends Node
## Runs by itself on a phone (the "Android self-test" build): checks the
## engine, the sound output and the files, takes pictures, then quits.
## On a computer:  godot --path . -- --selftest

var main: Control
var arg := ""
var problems := 0
const DIR := "user://selftest"


func say(text: String) -> void:
	print("SELFTEST ", text)


func want(what: String, ok: bool) -> void:
	say(("ok       " if ok else "PROBLEM  ") + what)
	if not ok:
		problems += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func shot(picture: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("%s/%s.png" % [DIR, picture])


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	await wait(1.0)
	await _sound()
	await _pictures()
	say("finished with %d problems" % problems)
	await wait(0.3)
	App.shutdown(0)


func _sound() -> void:
	var e = App.engine
	say("system %s %s, %s, %d cores" % [OS.get_name(), OS.get_version(), Engine.get_architecture_name(), OS.get_processor_count()])
	say("screen %s at %d dpi, window %s, safe area %s" % [DisplayServer.screen_get_size(), DisplayServer.screen_get_dpi(), DisplayServer.window_get_size(), DisplayServer.get_display_safe_area()])
	want("the fast engine is running", e.FULL)
	if OS.get_name() == "Android":
		want("the phone's fast sound path is open", App.fast_output)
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
	want("music runs at the right speed", absf(played - real) < 0.25)
	want("sound is coming out", float(e.out_peak) > 0.02)
	App.release_all()
	App.stop()


func _pictures() -> void:
	for m in App.MODES:
		App.set_mode(m)
		await wait(0.4)
		await shot(m)
	App.set_mode("synth")
