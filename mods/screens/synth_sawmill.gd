extends "res://core/screen_mod.gd"
## Saw Mill: the wave on the left, the filter that carves it on the right.

const NAMES: PackedStringArray = ["tri", "saw", "square", "pulse"]
var _scroll := 0.0


func title() -> String:
	return "Saw Mill"


func kind() -> String:
	return "synth:sawmill"


func update(dt: float) -> void:
	_scroll += dt * (0.05 + level() * 1.4)


func draw(c: CanvasItem) -> void:
	var s: Dictionary = app.slot()
	var k: Array = s["k"]
	header(c, String(s["name"]), "SAW MILL")
	var tables = app.engine.tables
	# --- the wave, built from the very tables the synth plays
	var x := clampf(float(k[0]), 0.0, 1.0) * 3.0
	var seg := mini(int(x), 2)
	var mix := x - seg
	var ta: PackedFloat32Array = tables.sets[NAMES[seg]][3]
	var tb: PackedFloat32Array = tables.sets[NAMES[seg + 1]][3]
	var left := Rect2(14, 44, w * 0.5 - 24, h - 92)
	var mid := left.position.y + left.size.y * 0.5
	c.draw_line(Vector2(left.position.x, mid), Vector2(left.end.x, mid), Color(col("dim"), 0.4), 1.0)
	var fat := float(k[1])
	for pass_i in (2 if fat > 0.02 else 1):
		var pts := PackedVector2Array()
		var shift := _scroll + (fat * 0.08 * pass_i)
		for i in 97:
			var ph := fposmod(i / 48.0 + shift, 1.0)
			var idx := int(ph * 2047.0)
			var v := ta[idx] + (tb[idx] - ta[idx]) * mix
			pts.append(Vector2(left.position.x + left.size.x * i / 96.0, mid - v * left.size.y * 0.42))
		c.draw_polyline(pts, col("a") if pass_i == 0 else Color(col("a"), 0.35), 2.5 if pass_i == 0 else 1.5, true)
	if float(k[5]) > 0.02:
		var pts2 := PackedVector2Array()
		for i in 49:
			pts2.append(Vector2(left.position.x + left.size.x * i / 48.0, mid - sin(TAU * (i / 48.0 + _scroll * 0.5)) * left.size.y * 0.4 * float(k[5])))
		c.draw_polyline(pts2, Color(col("d"), 0.6), 1.5, true)
	if float(k[6]) > 0.02:
		for i in int(float(k[6]) * 40.0):
			var px := left.position.x + fposmod(sin(i * 12.9898 + time * 7.0) * 43758.5, 1.0) * left.size.x
			var py := mid + (fposmod(sin(i * 78.233 + time * 5.0) * 12543.3, 1.0) - 0.5) * left.size.y * 0.8
			c.draw_circle(Vector2(px, py), 1.4, Color(col("ink"), 0.6))
	# --- the filter: everything to the right of the slope is cut away
	var right := Rect2(w * 0.5 + 10, 44, w * 0.5 - 24, h - 92)
	var fc := float(k[2])
	var q := 0.5 + float(k[3]) * 9.0
	var snap := float(k[4])
	for ghost in (2 if snap > 0.02 else 1):
		var pts := PackedVector2Array()
		var cut := clampf(fc + (snap * 0.5 if ghost == 1 else 0.0), 0.0, 1.0)
		for i in 81:
			var f := i / 80.0
			var r := pow(2.0, (f - cut) * 9.0)
			var mag := 1.0 / sqrt(pow(1.0 - r * r, 2.0) + pow(r / q, 2.0))
			var db := clampf(log(mag) / log(10.0) * 20.0, -36.0, 18.0)
			pts.append(Vector2(right.position.x + right.size.x * f, right.position.y + right.size.y * (0.4 - db / 60.0)))
		if ghost == 0:
			var fill := pts.duplicate()
			fill.append(Vector2(right.end.x, right.end.y))
			fill.append(Vector2(right.position.x, right.end.y))
			c.draw_colored_polygon(fill, Color(col("b"), 0.14))
			c.draw_polyline(pts, col("b"), 2.5, true)
		else:
			c.draw_polyline(pts, Color(col("c"), 0.55), 1.5, true)
	text(c, Vector2(left.position.x, h - 28), "WAVE", 10, col("dim"))
	text(c, Vector2(right.position.x, h - 28), "FILTER   low notes pass - high notes cut", 10, col("dim"))
	# --- what is actually coming out right now
	var wv := wave()
	var n := wv.size()
	if n > 400 and level() > 0.004:
		var pts := PackedVector2Array()
		for i in 120:
			pts.append(Vector2(14 + (w - 28) * i / 119.0, h - 12 - wv[n - 480 + i * 4] * 14.0))
		c.draw_polyline(pts, Color(col("ink"), 0.7), 1.2, true)
