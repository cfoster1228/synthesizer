extends "res://core/screen_mod.gd"
## Note pattern: sixteen steps across, pitch going up the screen.

const Theory = preload("res://core/music/theory.gd")
const Patterns = preload("res://core/patterns.gd")


func title() -> String:
	return "Note Pattern"


func kind() -> String:
	return "seq"


const NAMES: PackedStringArray = ["A", "B", "C", "D"]
const TINTS: PackedStringArray = ["a", "d", "c", "b"]


func draw(c: CanvasItem) -> void:
	var pat: Dictionary = app.cur_pattern()
	var on: bool = app.song["seq_on"]
	var lane := int(app.song["lane"])
	var bars := int(pat.get("bars", 1))
	var first: int = app.bar * 16
	var full: bool = app.engine.FULL
	header(c, "PATTERN %d%s" % [int(app.song["pattern"]) + 1, "" if bars == 1 else "   bar %d of %d" % [app.bar + 1, bars]],
		("%s: %s" % [NAMES[lane], String(app.slot()["name"])] if full else "NOTES") + ("" if on else "   MUTED"))
	var lo := 127
	var hi := 0
	var mine := false
	for t in 4:
		var list := Patterns.notes(pat, t)
		for s in range(first, mini(first + 16, list.size())):
			if list[s] == null:
				continue
			for n in list[s]["n"]:
				lo = mini(lo, int(n))
				hi = maxi(hi, int(n))
				mine = mine or t == lane
	if hi == 0:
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
	var step := -1
	if app.engine.playing:
		step = int(app.engine.steps_now()[1 + lane]) - first
	if step >= 0 and step < 16:
		c.draw_rect(Rect2(x0 + step * cw, y0, cw, gh), Color(col("ink"), 0.12))
	if app.sel_step >= first and app.sel_step < first + 16:
		c.draw_rect(Rect2(x0 + (app.sel_step - first) * cw, y0, cw, gh), col("c"), false, 2.0)
	for order in 4:                                 # the chosen track last, on top
		var t := (lane + 1 + order) % 4
		var chosen := t == lane
		var list := Patterns.notes(pat, t)
		for s in range(first, mini(first + 16, list.size())):
			var st = list[s]
			if st == null:
				continue
			var i := s - first
			for n in st["n"]:
				var y := y0 + gh - (int(n) - lo + 1) * rh
				var r := Rect2(x0 + i * cw + 1.5, y + 1.0, minf(float(st["len"]) * cw, (16 - i) * cw) - 3.0, maxf(rh - 2.0, 3.0))
				var tint := col(TINTS[t])
				if int(st.get("accent", 0)):
					tint = tint.lightened(0.35)
				rounded(c, r, 3.0, tint if on and chosen else Color(tint, 0.45 if chosen else 0.3))
				if int(st.get("slide", 0)) and chosen:
					c.draw_line(Vector2(r.end.x, r.get_center().y), Vector2(r.end.x + cw * 0.5, r.get_center().y), tint, 2.0)
	for b in 4:
		text(c, Vector2(x0 + b * 4 * cw + 4.0, h - 6.0), str(b + 1), 10, col("dim"))
	if not mine:
		text(c, Vector2(w * 0.5 + 14.0, h * 0.5), "tap a step below, then play a note", 13, col("dim"), 1)
