extends "res://core/screen_mod.gd"
## Glass: one circle wobbled by another. More wobble = brighter bell.

const Synth = preload("res://core/audio/synth.gd")
var _ring := 0.0
var _spin := 0.0


func title() -> String:
	return "Glass"


func kind() -> String:
	return "synth:glass"


func note_on(_note: int, vel: float) -> void:
	_ring = maxf(_ring, 0.5 + 0.5 * vel)


func update(dt: float) -> void:
	var k: Array = app.slot()["k"]
	var fade := float(k[2])
	if fade < 0.97:
		_ring *= exp(-dt * 4.0 / Synth.knob_time(fade, 0.04, 6.0))
	elif notes().is_empty():
		_ring *= exp(-dt * 3.0)
	_spin += dt * 0.4


func draw(c: CanvasItem) -> void:
	var s: Dictionary = app.slot()
	var k: Array = s["k"]
	header(c, String(s["name"]), "GLASS")
	var ratio := Synth.FM_RATIOS[clampi(int(float(k[0]) * Synth.FM_RATIOS.size()), 0, Synth.FM_RATIOS.size() - 1)]
	var depth := float(k[1])
	var centre := Vector2(w * 0.3, h * 0.56)
	var base := h * 0.26
	var amp := base * 0.55 * depth * (0.25 + 0.75 * _ring)
	c.draw_arc(centre, base, 0.0, TAU, 64, Color(col("dim"), 0.5), 1.0, true)
	for layer in (2 if float(k[3]) > 0.02 else 1):
		var pts := PackedVector2Array()
		var turn := _spin * (1.0 if layer == 0 else -0.6) + layer * 0.4
		for i in 241:
			var a := TAU * 2.0 * i / 240.0
			var r := base + amp * sin(a * ratio + turn * 3.0)
			pts.append(centre + Vector2(cos(a + turn), sin(a + turn)) * r)
		c.draw_polyline(pts, col("d") if layer == 0 else Color(col("b"), 0.6), 2.2 if layer == 0 else 1.4, true)
	c.draw_circle(centre, 4.0 + 10.0 * _ring, Color(col("c"), 0.25 + 0.6 * _ring), true, -1.0, true)
	# the two sine waves that make the sound
	var x0 := w * 0.58
	var ww := w - x0 - 16.0
	for row in 2:
		var y := h * (0.42 if row == 0 else 0.72)
		var cycles := 2.0 if row == 0 else 2.0 * ratio
		var pts := PackedVector2Array()
		for i in 97:
			var f := i / 96.0
			var bend := 0.0
			if row == 0:
				bend = depth * (0.25 + 0.75 * _ring) * 1.6 * sin(TAU * 2.0 * ratio * f + time * 2.0)
			pts.append(Vector2(x0 + ww * f, y - sin(TAU * cycles * f + bend + (time * 2.0 if row == 1 else 0.0)) * 16.0))
		c.draw_polyline(pts, col("d") if row == 0 else col("c"), 1.8, true)
		text(c, Vector2(x0, y - 24), "WHAT YOU HEAR" if row == 0 else "THE WOBBLER  x%s" % str(ratio), 10, col("dim"))
