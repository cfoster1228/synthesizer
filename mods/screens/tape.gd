extends "res://core/screen_mod.gd"
## The tape deck: two reels, four tracks.

var _angle := 0.0
var _views: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
var _stamp := ""
var _wait := 0.0


func title() -> String:
	return "Tape Deck"


func kind() -> String:
	return "tape"


func start() -> void:
	_stamp = ""


func _window() -> Array:
	var e = app.engine
	if e.loop_on:
		return [e.loop_a, e.loop_b]
	var bar := int(e.samples_per_step() * 16.0)
	var first := int(e.pos / (bar * 8)) * bar * 8
	return [first, first + bar * 8]


func update(dt: float) -> void:
	var e = app.engine
	if e.playing:
		_angle += dt * 3.0
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = 0.2
	var win := _window()
	var stamp := "%d|%d|%s" % [win[0], win[1], "%d %d %d %d" % [e.tape_version(0), e.tape_version(1), e.tape_version(2), e.tape_version(3)]]
	if stamp == _stamp:
		return
	_stamp = stamp
	var cols := int(w - 60.0)
	for t in 4:
		_views[t] = app.tape_overview(t, win[0], win[1], cols)


func _reel(c: CanvasItem, center: Vector2, fill: float, spin: float, z: float) -> void:
	var tape_r := (14.0 + 20.0 * fill) * z
	dot(c, center, tape_r, Color(col("c"), 0.85))
	dot(c, center, 12.0 * z, col("bg"))
	c.draw_arc(center, 36.0 * z, 0.0, TAU, 40, Color(col("dim"), 0.6), 1.5, true)
	for i in 3:
		var a := spin + TAU * i / 3.0
		c.draw_line(center + Vector2(cos(a), sin(a)) * 4.0 * z, center + Vector2(cos(a), sin(a)) * 11.0 * z, col("ink"), 2.5 * z, true)


func draw(c: CanvasItem) -> void:
	var e = app.engine
	var win := _window()
	var span := float(win[1] - win[0])
	var frac := clampf((e.pos - win[0]) / span, 0.0, 1.0)
	# reels and the tape running between them
	var z := clampf(h / 230.0, 0.55, 1.0)         # everything shrinks on a small screen
	var left := Vector2(52, 50 * z + 6)
	var right := Vector2(w - 52, 50 * z + 6)
	var head := 96.0 * z
	c.draw_line(left + Vector2(0, 34 * z), Vector2(w * 0.5 - 40, head), Color(col("c"), 0.7), 2.0, true)
	c.draw_line(right + Vector2(0, 34 * z), Vector2(w * 0.5 + 40, head), Color(col("c"), 0.7), 2.0, true)
	c.draw_line(Vector2(w * 0.5 - 40, head), Vector2(w * 0.5 + 40, head), Color(col("c"), 0.7), 2.0, true)
	_reel(c, left, 1.0 - frac, _angle, z)
	_reel(c, right, frac, _angle, z)
	rounded(c, Rect2(w * 0.5 - 14, head - 6 * z, 28, 12 * z), 3.0, col("ink"))
	var bbs: Array = e.position_bbs()
	text(c, Vector2(w * 0.5, 46 * z + 3), "%d . %d . %d" % bbs, int(24 * z + 1), col("ink"), 1)
	var status := "STOPPED"
	var status_col := col("dim")
	if e.recording:
		status = "RECORDING  TRACK %d" % (e.rec_track + 1)
		status_col = col("a")
	elif e.count_in_left > 0:
		status = "COUNT-IN..."
		status_col = col("c")
	elif e.playing:
		status = "PLAYING"
		status_col = col("b")
	text(c, Vector2(w * 0.5, 72 * z + 2), status, 11, status_col, 1)
	if e.recording and fmod(time, 0.8) < 0.5:
		dot(c, Vector2(w * 0.5 - 86, 72 * z - 2), 5.0, col("a"))
	# track lanes
	var x0 := 44.0
	var lw := w - 60.0
	var y0 := 111.0 * z
	var lh := (h - y0 - 18.0) / 4.0
	var keys_c: PackedStringArray = ["a", "b", "c", "d"]
	var armed := int(app.song["track"])
	for t in 4:
		var y := y0 + t * lh
		var colr := col(keys_c[t])
		var muted := int(app.song["mutes"][t]) != 0
		rounded(c, Rect2(x0, y + 1, lw, lh - 2), 4.0, Color(col("dim"), 0.16))
		dot(c, Vector2(24, y + lh * 0.5), minf(9.0, lh * 0.46), colr if t == armed else Color(col("dim"), 0.4))
		text(c, Vector2(24, y + lh * 0.5 + minf(4.5, lh * 0.28)), str(t + 1), int(clampf(lh * 0.8, 8.0, 12.0)), col("bg") if t == armed else col("ink"), 1)
		var view: PackedFloat32Array = _views[t]
		var mid := y + lh * 0.5
		for x in view.size():
			var v := view[x]
			if v > 0.002:
				var hh := minf(sqrt(v) * lh * 0.55, lh * 0.5 - 1.5)
				c.draw_line(Vector2(x0 + x, mid - hh), Vector2(x0 + x, mid + hh), Color(colr, 0.3 if muted else 0.95), 1.0)
		var names: Array = app.song.get("track_names", [])
		if t < names.size():
			var wide := ThemeDB.fallback_font.get_string_size(names[t], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			if wide > 0.0:
				rounded(c, Rect2(x0, y + 1, wide + 12, lh - 2), 4.0, Color(col("bg"), 0.88))
				text(c, Vector2(x0 + 6, mid + 4), names[t], 10, col("ink"))
		if muted:
			text(c, Vector2(x0 + lw - 6, mid + 4), "MUTED", 10, col("dim"), 2)
	# bar lines, loop bracket, play position
	var bar: float = e.samples_per_step() * 16.0
	var first_bar := int(ceil(win[0] / bar))
	var b := first_bar
	while b * bar < win[1]:
		var bx: float = x0 + lw * (b * bar - win[0]) / span
		c.draw_line(Vector2(bx, y0), Vector2(bx, h - 18), Color(col("ink"), 0.18), 1.0)
		text(c, Vector2(bx + 3, h - 5), str(b + 1), 10, col("dim"))
		b += 1
	if e.loop_on:
		c.draw_line(Vector2(x0, y0 - 3), Vector2(x0 + lw, y0 - 3), col("b"), 2.0)
		text(c, Vector2(w - 16, h - 5), "LOOP: %d bars" % e.loop_bars, 10, col("b"), 2)
	else:
		text(c, Vector2(w - 16, h - 5), "LOOP OFF", 10, col("dim"), 2)
	var px := x0 + lw * frac
	c.draw_line(Vector2(px, y0 - 6), Vector2(px, h - 18), col("ink"), 2.0)
