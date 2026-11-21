extends SceneTree
## Runs the real-time engine for a few seconds and reports whether it kept up.

var app: Node
var frames := 0
var t_start := 0


func _initialize() -> void:
	t_start = Time.get_ticks_msec()


func _process(_dt: float) -> bool:
	frames += 1
	if frames < 0:
		return false
	if app == null:
		app = root.get_node_or_null("App")
		if app == null:
			if frames > 10:
				print("NO APP AUTOLOAD")
				return true
			return false
		print("threaded=", app.engine.is_threaded(), " capacity=", app.engine._capacity, " comp=", app.engine.comp, " driver=", AudioServer.get_driver_name(), " mix_rate=", AudioServer.get_mix_rate(), " latency=", AudioServer.get_output_latency())
		app.engine.target_fill = 6000
		app.press("t1", 60)
		app.press("t2", 64)
		app.press("t3", 67)
		app.toggle_play()
	var ms := Time.get_ticks_msec() - t_start
	if ms > 1500 and ms < 1600:
		app.set_mode("drum")
		app.hit_drum(0)
	if ms > 4000:
		var pb = app._player.get_stream_playback()
		print("skips=", pb.get_skips(), " queued=", app.engine.queued_frames(), " cpu_load=", "%.3f" % app.engine.cpu_load, " pos=", app.engine.pos, " peak=", "%.3f" % app.engine.out_peak, " step=", app.engine.cur_step, " frames=", frames)
		app.release_all()
		app.stop()
		app.shutdown()
		app = null
		frames = -100000
	return false
