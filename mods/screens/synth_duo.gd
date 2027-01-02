extends "res://core/screen_mod.gd"
## Duo: two waves, one above the other, and below them what comes out when
## they are added up, filtered a little and driven.

var _hit := 0.0
var _run := 0.0


func title() -> String:
	return "Duo"


func kind() -> String:
	return "synth:duo"


func note_on(_note: int, vel: float) -> void:
	_hit = maxf(_hit, vel)


func update(dt: float) -> void:
	_hit = maxf(_hit - dt * 3.0, 0.0)
	_run = fposmod(_run + dt * 0.12 * level(), 1.0)


## Triangle, saw, square, pulse, and everything between: -1 to 1.
func _wave(shape: float, p: float) -> float:
	p = fposmod(p, 1.0)
	var all := [1.0 - 4.0 * absf(p - 0.5), 1.0 - 2.0 * p, 1.0 if p < 0.5 else -1.0, 1.0 if p < 0.25 else -0.34]
	var x := clampf(shape, 0.0, 1.0) * 3.0
	var i := mini(int(x), 2)
	return lerpf(all[i], all[i + 1], x - i)


func _line(c: CanvasItem, area: Rect2, tint: Color, wide: float, heights: PackedFloat32Array) -> void:
	var pts := PackedVector2Array()
	for i in heights.size():
		pts.append(Vector2(area.position.x + area.size.x * i / (heights.size() - 1.0), area.position.y + area.size.y * (0.5 - 0.46 * heights[i])))
	c.draw_polyline(pts, tint, wide, true)


func draw(c: CanvasItem) -> void:
	var k: Array = app.knobs_now()
	header(c, String(app.slot()["name"]), "DUO")
	var steps: int = app.Song.duo_steps(float(k[0]))
	var ratio := pow(2.0, steps / 12.0)
	var mix := float(k[1])
	var push := 1.0 + 14.0 * float(k[3]) * float(k[3])
	var one := PackedFloat32Array()
	var two := PackedFloat32Array()
	var sum := PackedFloat32Array()
	var smooth := 0.02 + 0.98 * float(k[2]) * float(k[2])
	var low := 0.0
	for i in 420:
		var p := (i - 60) / 360.0 * 2.0
		var a := _wave(float(k[4]), p)
		var b := _wave(float(k[5]), p * ratio + _run)
		low += (lerpf(a, b, mix) - low) * smooth
		if i >= 60:
			one.append(a)
			two.append(b)
			sum.append(tanh(low * push) / tanh(maxf(push * 0.8, 1.0)) * 0.95)
	var row := (h - 40.0) * 0.27
	var top := Rect2(48, 34, w - 60, row)
	var mid := Rect2(48, 34 + row + 6, w - 60, row)
	var out := Rect2(12, 34 + 2 * row + 14, w - 24, h - 46 - 2 * row - 12)
	_line(c, top, Color(col("a"), 0.25 + 0.75 * minf((1.0 - mix) * 2.0, 1.0)), 2.0, one)
	_line(c, mid, Color(col("b"), 0.25 + 0.75 * minf(mix * 2.0, 1.0)), 2.0, two)
	rounded(c, out, 8.0, Color(col("c"), 0.10 + 0.18 * _hit))
	_line(c, out.grow_individual(-4, -4, -4, -4), col("ink"), 2.4, sum)
	text(c, Vector2(12, top.get_center().y + 5), "1", 13, col("a"))
	text(c, Vector2(12, mid.get_center().y + 5), "same" if steps == 0 else "%+d" % steps, 13, col("b"))
