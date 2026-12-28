extends SceneTree
## Plays for a few seconds through the real output and reports whether the
## engine kept up.
##   godot --headless --path . --script res://tests/live_test.gd
## Add "-- --old-engine" to try the original engine.

var app: Node
var frames := 0
var t_start := 0
var _done := false


func _initialize() -> void:
	t_start = Time.get_ticks_msec()


func _process(_dt: float) -> bool:
	frames += 1
	if _done:
		return false
	if app == null:
		app = root.get_node_or_null("App")
		if app == null:
			return frames > 10
		print("engine: ", "fast" if app.engine.FULL else "original", "   fast phone output: ", app.fast_output, "   driver: ", AudioServer.get_driver_name(), " at ", AudioServer.get_mix_rate(), " Hz   delay: %.0f ms" % (app.sound_delay() * 1000.0))
		if not app.engine.FULL:
			app.engine.target_fill = 6000    # the silent test driver takes sound in big gulps
		app.press("t1", 60)
		app.press("t2", 64)
		app.press("t3", 67)
		app.roll("groove")
		app.toggle_play()
	var ms := Time.get_ticks_msec() - t_start
	if ms > 1500 and ms < 1600:
		app.set_mode("drum")
		app.hit_drum(0)
	if ms > 4000:
		var played: float = app.engine.pos / 44100.0
		print("played %.2f s of sound in %.2f s   load %.1f%%   peak %.2f   step %d   frames %d" % [played, ms / 1000.0, float(app.engine.cpu_load) * 100.0, app.engine.out_peak, app.engine.cur_step, frames])
		app.release_all()
		app.stop()
		app.shutdown()
		_done = true
	return false
