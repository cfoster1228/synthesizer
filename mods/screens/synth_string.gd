extends "res://core/screen_mod.gd"
## String: pluck it and watch it settle.

const Synth = preload("res://core/audio/synth.gd")
var _amp := 0.0
var _phase := 0.0
var _speed := 6.0


func title() -> String:
	return "String"


func kind() -> String:
	return "synth:string"


func note_on(note: int, vel: float) -> void:
	_amp = 0.4 + 0.6 * vel
	_speed = 4.0 + (note - 36) * 0.25


func update(dt: float) -> void:
	var k: Array = app.knobs_now()
	var t60 := Synth.knob_time(float(k[1]), 0.25, 10.0)
	_amp *= exp(-dt * 5.0 / t60)
	if notes().is_empty():
		_amp *= exp(-dt * 4.0)
	_phase += dt * _speed


func draw(c: CanvasItem) -> void:
	var s: Dictionary = app.slot()
	var k: Array = app.knobs_now()
	header(c, String(s["name"]), "STRING")
	var bright := float(k[0])
	var pick := 0.12 + 0.3 * float(k[2])
	var x0 := 40.0
	var x1 := w - 40.0
	var strings := 2 if float(k[3]) > 0.02 else 1
	for sidx in strings:
		var y := h * 0.55 + (sidx * 26.0 - (strings - 1) * 13.0)
		var pts := PackedVector2Array()
		var overtones := 1 + int(bright * 7.0)
		for i in 121:
			var f := i / 120.0
			var d := 0.0
			for m in range(1, overtones + 1):
				d += sin(m * PI * pick) / float(m * m) * sin(m * PI * f) * cos(_phase * m * (1.0 + sidx * 0.02))
			pts.append(Vector2(lerpf(x0, x1, f), y + d * _amp * 44.0))
		c.draw_polyline(pts, Color(col("c"), 0.25), 6.0, true)
		c.draw_polyline(pts, col("c") if sidx == 0 else col("d"), 1.5 + bright * 1.5, true)
	for px in [x0, x1]:
		rounded(c, Rect2(px - 5, h * 0.55 - 34, 10, 68), 4.0, col("dim"))
	var tip := Vector2(lerpf(x0, x1, pick), h * 0.55 - 30.0 - 6.0 * sin(time * 2.0))
	c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-8, -14), tip + Vector2(8, -14), tip + Vector2(0, 4)]), col("a"))
	text(c, Vector2(w * 0.5, h - 16), "bright strings keep more overtones; sustain sets how long it rings", 10, col("dim"), 1)
