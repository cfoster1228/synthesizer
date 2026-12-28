extends "res://core/screen_mod.gd"
## Where we are in the song on the map: this part, how much of it is left,
## which layers are playing, and what comes next.

const Songs = preload("res://core/songs.gd")


func title() -> String:
	return "Song Map"


func kind() -> String:
	return "map"


func draw(c: CanvasItem) -> void:
	var m: Dictionary = app.song_map
	if m.is_empty():
		return
	var chart: bool = m["kind"] == "chart"
	var right := "" if chart or m["kind"] == "build" else "%d bpm" % roundi(Songs.bpm(m))
	header(c, String(m["title"]), right)
	var z := clampf(h / 170.0, 0.85, 1.35)
	var soft := Color(col("ink"), 0.68)
	var keys_c: PackedStringArray = ["a", "b", "c", "d"]
	if chart:
		text(c, Vector2(12, 28 + 20 * z), String(m["about"]), int(13 * z), soft)
		var at := int(m.get("playing", -1))
		if at < 0:
			text(c, Vector2(w * 0.5, h * 0.62), "Tap a name to hear one", int(18 * z), col("ink"), 1)
		else:
			text(c, Vector2(w * 0.5, h * 0.62), String(m["rows"][at]["name"]), int(24 * z), col(keys_c[int(m["rows"][at].get("color", at)) % 4]), 1)
			text(c, Vector2(w * 0.5, h * 0.62 + 24 * z), "%d bpm" % roundi(app.engine.bpm), int(14 * z), soft, 1)
		return
	var bar: float = app.map_bar()
	var long := Songs.length(m)
	var bar_s := Songs.bar_samples(m) / 44100.0
	var i := Songs.section_at(m, bar)
	var started: bool = app.engine.playing or bar > 0.01
	var y := 28.0 + 30.0 * z
	if not started or i < 0:
		var word := "%d bars" % roundi(long)
		if started and bar >= long:
			word = "The end"
		elif started:
			word = "Get ready"                      # a real track's file starts a little before its first bar
		text(c, Vector2(12, y), word, int(24 * z), col("ink"))
		text(c, Vector2(w - 12, y), Songs.clock_text(long * bar_s), int(24 * z), soft, 2)
		text(c, Vector2(12, y + 20 * z), String(m["about"]), int(12 * z), soft)
	else:
		var s: Array = m["sections"][i]
		var inside := bar - Songs.start_of(m, i)
		text(c, Vector2(12, y), "Bars %s" % s[0] if m["kind"] == "build" else String(s[0]), int(24 * z), col("ink"))
		text(c, Vector2(w - 12, y), "%s / %s" % [Songs.clock_text(bar * bar_s), Songs.clock_text(long * bar_s)], int(14 * z), soft, 2)
		text(c, Vector2(12, y + 20 * z), "bar %d of %d" % [int(inside) + 1, roundi(float(s[1]))], int(13 * z), col("c"))
		if i + 1 < (m["sections"] as Array).size():
			var left := float(s[1]) - inside
			var nxt: Array = m["sections"][i + 1]
			var about := "in %d bar%s" % [ceili(left), "" if ceili(left) == 1 else "s"]
			text(c, Vector2(w - 12, y + 20 * z), "next: %s %s" % [nxt[0], about], int(13 * z), soft, 2)
		# how far through this part
		var bw := w - 24.0
		c.draw_rect(Rect2(12, y + 27 * z, bw, 3), Color(col("dim"), 0.35))
		c.draw_rect(Rect2(12, y + 27 * z, bw * clampf(inside / float(s[1]), 0.0, 1.0), 3), col("c"))
	# the layers, as lamps
	var rows: Array = m["rows"]
	var gap := 6.0
	var cw := (w - 24.0 - gap * (rows.size() - 1)) / rows.size()
	var ly := y + 40.0 * z
	var lh := minf(h - ly - 8.0, 44.0 * z)
	for r in rows.size():
		var muted := int(app.song["mutes"][r]) != 0 or float(app.song["levels"][r]) < 0.02
		var on: bool = started and not muted and Songs.sounding(rows[r], bar)
		var x := 12.0 + r * (cw + gap)
		rounded(c, Rect2(x, ly, cw, lh), 6.0, col(keys_c[r]) if on else Color(col("dim"), 0.22))
		var fs := int(12 * z)
		text(c, Vector2(x + cw * 0.5, ly + lh * 0.5 + fs * 0.36), String(rows[r]["name"]), fs, col("bg") if on else col("dim"), 1)
