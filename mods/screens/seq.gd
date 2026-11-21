extends "res://core/screen_mod.gd"
## Note pattern: sixteen steps across, pitch going up the screen.

const Theory = preload("res://core/music/theory.gd")


func title() -> String:
	return "Note Pattern"


func kind() -> String:
	return "seq"


func draw(c: CanvasItem) -> void:
	var pat: Dictionary = app.cur_pattern()
	var on: bool = app.song["seq_on"]
	header(c, "PATTERN %d" % (int(app.song["pattern"]) + 1), "NOTES " + ("RUNNING" if on else "MUTED"))
	var steps: Array = pat["notes"]
	var lo := 127
	var hi := 0
	var any := false
	for st in steps:
		if st == null:
			continue
		for n in st["n"]:
			lo = mini(lo, int(n))
			hi = maxi(hi, int(n))
			any = true
	if not any:
		lo = 60
		hi = 72
	lo -= 2
	hi += 2
	if hi - lo < 12:
		hi = lo + 12
	var x0 := 40.0
	var y0 := 38.0
	var gh := h - y0 - 22.0
	var cw := (w - x0 - 12.0) / 16.0
	var rh := gh / float(hi - lo + 1)
	var key := int(app.song["key"])
	var scale := String(app.song["scale"])
	for n in range(lo, hi + 1):
		var y := y0 + gh - (n - lo + 1) * rh
		if posmod(n - key, 12) == 0:
			c.draw_rect(Rect2(x0, y, w - x0 - 12.0, rh), Color(col("b"), 0.12))
			text(c, Vector2(8, y + rh * 0.5 + 4.0), Theory.note_name(n), 10, col("b"))
		elif not Theory.in_scale(n, key, scale):
			c.draw_rect(Rect2(x0, y, w - x0 - 12.0, rh), Color(0, 0, 0, 0.25))
	for i in 17:
		c.draw_line(Vector2(x0 + i * cw, y0), Vector2(x0 + i * cw, y0 + gh), Color(col("dim"), 0.5 if i % 4 == 0 else 0.2), 1.0)
	var step: int = app.engine.cur_step if app.engine.playing else -1
	if step >= 0:
		c.draw_rect(Rect2(x0 + step * cw, y0, cw, gh), Color(col("ink"), 0.12))
	if app.sel_step >= 0:
		c.draw_rect(Rect2(x0 + app.sel_step * cw, y0, cw, gh), col("c"), false, 2.0)
	for i in 16:
		var st = steps[i]
		if st == null:
			continue
		var length := float(st.get("len", 1))
		for n in st["n"]:
			var y := y0 + gh - (int(n) - lo + 1) * rh
			var r := Rect2(x0 + i * cw + 1.5, y + 1.0, minf(length * cw, (16 - i) * cw) - 3.0, maxf(rh - 2.0, 3.0))
			rounded(c, r, 3.0, col("a") if on else Color(col("a"), 0.45))
	for b in 4:
		text(c, Vector2(x0 + b * 4 * cw + 4.0, h - 6.0), str(b + 1), 10, col("dim"))
	if not any:
		text(c, Vector2(w * 0.5 + 14.0, h * 0.5), "tap a step below, then play a note", 13, col("dim"), 1)
