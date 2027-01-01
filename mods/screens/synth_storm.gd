extends "res://core/screen_mod.gd"
## Storm: seven saws, each a little out of tune with the others, and the
## filter that decides how much of them comes through.

var _phase := PackedFloat32Array([0.0, 0.31, 0.62, 0.17, 0.83, 0.46, 0.71])
var _flash := 0.0
var _bolt := PackedVector2Array()


func title() -> String:
	return "Storm"


func kind() -> String:
	return "synth:storm"


func note_on(_note: int, vel: float) -> void:
	_flash = maxf(_flash, vel)
	_bolt = PackedVector2Array()
	var x := randf_range(w * 0.2, w * 0.8)
	var y := 34.0
	while y < h - 40.0:
		_bolt.append(Vector2(x, y))
		x += randf_range(-22.0, 22.0)
		y += randf_range(9.0, 22.0)


func update(dt: float) -> void:
	_flash = maxf(_flash - dt * 4.0, 0.0)
	var spread := float(app.knobs_now()[0])
	for i in 7:
		_phase[i] = fposmod(_phase[i] + dt * (0.18 + (i - 3) * 0.10 * spread) * (0.4 + level() * 2.0), 1.0)


func draw(c: CanvasItem) -> void:
	var k: Array = app.knobs_now()
	header(c, String(app.slot()["name"]), "STORM")
	var blend := float(k[1])
	var area := Rect2(12, 36, w - 24, h - 78)
	if _flash > 0.02 and _bolt.size() > 1:
		c.draw_polyline(_bolt, Color(col("c"), _flash * 0.9), 3.0, true)
		c.draw_polyline(_bolt, Color(col("ink"), _flash * 0.7), 1.2, true)
	# the seven, the middle one in front
	for order in [0, 6, 1, 5, 2, 4, 3]:
		var i: int = order
		var side := absi(i - 3) / 3.0
		var loud := 1.0 if i == 3 else blend * (1.0 - side * 0.25)
		var mid := area.position.y + area.size.y * (0.5 + (i - 3) * 0.11 * (0.35 + float(k[0])))
		var pts := PackedVector2Array()
		var teeth := 5.0
		for t in 6:
			var x0 := area.position.x + area.size.x * (t - _phase[i]) / teeth
			var x1 := area.position.x + area.size.x * (t + 1 - _phase[i]) / teeth
			var hi := mid - area.size.y * 0.17
			var lo := mid + area.size.y * 0.17
			pts.append(Vector2(clampf(x0, area.position.x, area.end.x), lo if x0 >= area.position.x else lerpf(lo, hi, (area.position.x - x0) / (x1 - x0))))
			pts.append(Vector2(clampf(x1, area.position.x, area.end.x), hi if x1 <= area.end.x else lerpf(lo, hi, (area.end.x - x0) / (x1 - x0))))
			if x1 >= area.end.x:
				break
		c.draw_polyline(pts, Color(col("d") if i != 3 else col("a"), 0.15 + 0.8 * loud * (1.0 if i == 3 else 0.7)), 2.6 if i == 3 else 1.6, true)
	# what the filter lets through: dark to bright, left to right
	var y := h - 34.0
	var cut := float(k[2])
	for q in 40:
		var f := q / 39.0
		var open := clampf((cut - f) * 6.0 + 0.5, 0.0, 1.0) + float(k[3]) * exp(-pow((f - cut) * 14.0, 2.0))
		var bar_h := 3.0 + 13.0 * clampf(open, 0.0, 1.3)
		c.draw_rect(Rect2(12 + (w - 24) * f * 0.975, y + 16.0 - bar_h, (w - 24) / 48.0, bar_h), Color(col("b"), 0.3 + 0.6 * minf(open, 1.0)))
	text(c, Vector2(12, h - 6), "deep", 10, col("dim"))
	text(c, Vector2(w - 12, h - 6), "bright", 10, col("dim"), 2)
