extends "res://core/screen_mod.gd"
## Choir: a few singers. Their mouths make the vowel you hear.

var _open := 0.0
var _blink := PackedFloat32Array([1.0, 2.3, 3.1, 1.7, 2.8])


func title() -> String:
	return "Choir"


func kind() -> String:
	return "synth:choir"


func update(dt: float) -> void:
	var want := clampf(sqrt(level()) * 1.8, 0.0, 1.0)
	_open += (want - _open) * minf(dt * 14.0, 1.0)
	for i in _blink.size():
		_blink[i] -= dt
		if _blink[i] < -0.12:
			_blink[i] = randf_range(1.5, 5.0)


func draw(c: CanvasItem) -> void:
	var k: Array = app.slot()["k"]
	header(c, String(app.slot()["name"]), "CHOIR")
	# how wide and how high each vowel opens the mouth: aah eh ee oh ooh
	const WIDE: PackedFloat32Array = [0.62, 0.72, 0.86, 0.42, 0.26]
	const HIGH: PackedFloat32Array = [0.62, 0.40, 0.18, 0.56, 0.30]
	var v := clampf(float(k[0]), 0.0, 1.0) * 4.0
	var a := mini(int(v), 3)
	var wide := lerpf(WIDE[a], WIDE[a + 1], v - a)
	var high := lerpf(HIGH[a], HIGH[a + 1], v - a)
	var n := 1 + int(roundf(float(k[3]) * 4.0))
	var size := 1.3 - 0.55 * float(k[1])                # a small mouth sounds bright: children
	var gap := (w - 40.0) / n
	var r := minf(minf(gap * 0.44, h * 0.30), 62.0 * size)
	var held := notes()
	for i in n:
		var sway := sin(time * 1.1 + i * 1.3) * 3.0
		var center := Vector2(20.0 + gap * (i + 0.5), h * 0.54 + (absf(i - (n - 1) * 0.5)) * 5.0 + sway)
		var skin := col(["c", "a", "d", "b", "c"][i]).lerp(col("ink"), 0.35)
		dot(c, center, r, skin)
		var dark := col("bg")
		for side in [-1.0, 1.0]:
			var eye := center + Vector2(side * r * 0.36, -r * 0.26)
			if _blink[i] < 0.0 or _open > 0.72:           # eyes close on the loud notes
				c.draw_arc(eye, r * 0.13, 0.15, PI - 0.15, 10, dark, 2.0, true)
			else:
				dot(c, eye, r * 0.085, dark)
		var m := center + Vector2(0, r * 0.34)
		var half := Vector2(r * wide * 0.62, maxf(r * high * 0.62 * _open, 1.4))
		var pts := PackedVector2Array()
		for q in 24:
			pts.append(m + Vector2(cos(TAU * q / 24.0) * half.x * (0.75 + 0.25 * _open), sin(TAU * q / 24.0) * half.y))
		c.draw_colored_polygon(pts, dark)
	var words: PackedStringArray = ["aah", "eh", "ee", "oh", "ooh"]
	var said := words[clampi(int(roundf(v)), 0, 4)]
	text(c, Vector2(w * 0.5, h - 9.0), (said + "  " + said + "  " + said) if not held.is_empty() or _open > 0.2 else said, 13, col("dim"), 1)
