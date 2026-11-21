extends "res://core/screen_mod.gd"
## Sampler: a picture of the recorded sound, and which part of it plays.

var _peaks := PackedFloat32Array()
var _stamp := -1
var _check := 0.0


func title() -> String:
	return "Sampler"


func kind() -> String:
	return "synth:sampler"


func start() -> void:
	_stamp = -1


func update(dt: float) -> void:
	_check -= dt
	if _check > 0.0:
		return
	_check = 0.4
	var data: PackedFloat32Array = app.sample_snapshot()
	var n: int = app.engine.synth.sample_len
	var stamp := n * 31 + (int(data[n >> 1] * 100000.0) if n > 2 else 0)
	if stamp == _stamp:
		return
	_stamp = stamp
	var cols := int(w - 32.0)
	_peaks.resize(cols)
	for x in cols:
		var pk := 0.0
		for q in 16:
			var i := int((x + q / 16.0) * n / cols)
			if i < n:
				pk = maxf(pk, absf(data[i]))
		_peaks[x] = pk


func draw(c: CanvasItem) -> void:
	var s: Dictionary = app.slot()
	var k: Array = s["k"]
	header(c, String(s["name"]), "SAMPLER")
	var x0 := 16.0
	var ww := w - 32.0
	var mid := h * 0.52
	var begin := float(k[0])
	var finish := minf(begin + maxf(float(k[1]), 0.01) * (1.0 - begin), 1.0)
	c.draw_rect(Rect2(x0 + ww * begin, 40, ww * (finish - begin), h - 86), Color(col("b"), 0.12))
	for x in _peaks.size():
		var f := float(x) / _peaks.size()
		var inside := f >= begin and f <= finish
		var hh := maxf(_peaks[x] * 78.0, 1.0)
		c.draw_line(Vector2(x0 + x, mid - hh), Vector2(x0 + x, mid + hh), col("b") if inside else Color(col("dim"), 0.7), 1.0)
	c.draw_line(Vector2(x0 + ww * begin, 38), Vector2(x0 + ww * begin, h - 44), col("a"), 2.0)
	c.draw_line(Vector2(x0 + ww * finish, 38), Vector2(x0 + ww * finish, h - 44), col("c"), 2.0)
	var seconds: float = app.engine.synth.sample_len / float(app.engine.SR)
	var loop_word := "loops" if float(k[3]) > 0.5 else "plays once"
	text(c, Vector2(x0, h - 26), "%.1f s   %s" % [seconds, loop_word], 11, col("ink"))
	if app.mic_recording:
		c.draw_circle(Vector2(w - 24, h - 30), 6.0 + 2.0 * sin(time * 8.0), col("a"), true, -1.0, true)
		text(c, Vector2(w - 38, h - 26), "listening...", 11, col("a"), 2)
	else:
		text(c, Vector2(w - 16, h - 26), "FILE has: Record from mic / Load WAV", 10, col("dim"), 2)
	text(c, Vector2(x0, h - 10), "The middle C key plays it as recorded. Other keys play it higher or lower.", 10, col("dim"))
