extends "res://core/screen_mod.gd"
## Mixer: a fader and a meter for each tape track, and the final output.

var _meters := PackedFloat32Array([0, 0, 0, 0])
var _out := 0.0


func title() -> String:
	return "Mixer"


func kind() -> String:
	return "mix"


func update(dt: float) -> void:
	var peaks: PackedFloat32Array = app.engine.tape.peak
	for t in 4:
		_meters[t] = maxf(_meters[t] - dt * 1.5, minf(peaks[t], 1.2))
		peaks[t] *= 0.8
	_out = maxf(_out - dt * 1.5, level())


func draw(c: CanvasItem) -> void:
	header(c, "MIXER", "%d bpm" % int(app.song["bpm"]))
	var keys_c: PackedStringArray = ["a", "b", "c", "d"]
	var top := 44.0
	var bottom := h - 46.0
	var travel := bottom - top
	var sel := int(app.song["track"])
	for t in 4:
		var x := 50.0 + t * 84.0
		var colr := col(keys_c[t])
		var lv := float(app.song["levels"][t])
		var muted := int(app.song["mutes"][t]) != 0
		if t == sel:
			rounded(c, Rect2(x - 34, top - 10, 68, h - top - 4), 8.0, Color(col("ink"), 0.06))
		c.draw_line(Vector2(x - 10, top), Vector2(x - 10, bottom), Color(col("dim"), 0.6), 3.0)
		var fy := bottom - travel * lv
		rounded(c, Rect2(x - 24, fy - 7, 28, 14), 4.0, Color(colr, 0.4) if muted else colr)
		# meter
		c.draw_rect(Rect2(x + 12, top, 8, travel), Color(col("dim"), 0.25))
		var mh := travel * clampf(sqrt(_meters[t]), 0.0, 1.0)
		c.draw_rect(Rect2(x + 12, bottom - mh, 8, mh), colr)
		# pan: a dot on a short line
		var pan := float(app.song["pans"][t])
		c.draw_line(Vector2(x - 22, h - 30), Vector2(x + 22, h - 30), Color(col("dim"), 0.6), 2.0)
		c.draw_circle(Vector2(x + pan * 22.0, h - 30), 5.0, colr, true, -1.0, true)
		text(c, Vector2(x, h - 8), ("MUTED" if muted else "TRACK %d" % (t + 1)), 10, col("ink") if t == sel else col("dim"), 1)
	# master
	var mx := w - 78.0
	text(c, Vector2(mx, 46), "OUT", 10, col("dim"), 1)
	c.draw_rect(Rect2(mx - 12, 54, 24, travel - 10), Color(col("dim"), 0.25))
	var oh := (travel - 10) * clampf(sqrt(_out), 0.0, 1.0)
	c.draw_rect(Rect2(mx - 12, 54 + travel - 10 - oh, 24, oh), col("ink") if _out < 0.8 else col("a"))
	var vol := float(app.song["master"])
	var vy := 54 + (travel - 10) * (1.0 - vol)
	c.draw_colored_polygon(PackedVector2Array([Vector2(mx + 16, vy), Vector2(mx + 26, vy - 6), Vector2(mx + 26, vy + 6)]), col("c"))
	# space: rings that widen with the amount
	var sp := float(app.song["space"])
	var sc := Vector2(w - 78.0, h - 24.0)
	for i in 3:
		c.draw_arc(sc, 5.0 + i * 5.0 * (0.4 + sp), 0.0, TAU, 24, Color(col("d"), (0.9 - i * 0.28) * (0.25 + sp * 0.75)), 1.5, true)
	text(c, Vector2(w - 110.0, h - 20), "SPACE", 10, col("dim"), 2)
