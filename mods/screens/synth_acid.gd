extends "res://core/screen_mod.gd"
## Acid: the filter's peak, jumping with every note, and the line it plays:
## accents are bright, slides run into the next step.

const Patterns = preload("res://core/patterns.gd")
var _env := 0.0
var _accent := 0.0


func title() -> String:
	return "Acid"


func kind() -> String:
	return "synth:acid"


func note_on(_note: int, vel: float) -> void:
	_env = 1.0
	_accent = maxf(_accent, vel - 0.6)


func beat(_step: int) -> void:
	var at: int = int(app.engine.steps_now()[1 + int(app.song["lane"])])
	var st = Patterns.note_at(app.cur_pattern(), int(app.song["lane"]), at)
	if st != null:
		_env = 1.0
		_accent = 1.0 if int(st.get("accent", 0)) else _accent


func update(dt: float) -> void:
	var decay := float(app.slot()["k"][3])
	_env = maxf(_env - dt / (0.06 + decay * decay * 1.2), 0.0)
	_accent = maxf(_accent - dt * 3.0, 0.0)


func draw(c: CanvasItem) -> void:
	var k: Array = app.slot()["k"]
	header(c, String(app.slot()["name"]), "ACID")
	var area := Rect2(12, 34, w - 24, h - 92)
	var cut := clampf(float(k[0]) + float(k[2]) * 0.5 * _env * _env + _accent * float(k[5]) * 0.15, 0.0, 1.0)
	var q := 0.6 + float(k[1]) * 12.0
	for ghost in 2:
		var at := float(k[0]) if ghost == 0 else cut
		var pts := PackedVector2Array()
		for i in 101:
			var f := i / 100.0
			var r := pow(2.0, (f - at) * 9.0)
			var mag := 1.0 / sqrt(pow(1.0 - r * r, 2.0) + pow(r / q, 2.0))
			var db := clampf(log(mag) / log(10.0) * 20.0, -40.0, 24.0)
			pts.append(Vector2(area.position.x + area.size.x * f, minf(area.position.y + area.size.y * (0.42 - db / 62.0), area.end.y - 1.0)))
		if ghost == 0:
			c.draw_polyline(pts, Color(col("dim"), 0.8), 1.2, true)
		else:
			var tint := col("b").lerp(col("c"), clampf(_env + _accent, 0.0, 1.0))
			var fill := pts.duplicate()
			fill.append(Vector2(area.end.x, area.end.y))
			fill.append(Vector2(area.position.x, area.end.y))
			c.draw_colored_polygon(fill, Color(tint, 0.18))
			c.draw_polyline(pts, tint, 3.0, true)
	# the line
	var list: Array = app.cur_notes()
	var lo := 127
	var hi := 0
	for st in list:
		if st != null:
			lo = mini(lo, int(st["n"][0]))
			hi = maxi(hi, int(st["n"][0]))
	var first: int = app.bar * 16
	var cw := (w - 24.0) / 16.0
	var top := h - 50.0
	var step: int = int(app.engine.steps_now()[1 + int(app.song["lane"])]) - first if is_playing() else -1
	for i in 16:
		var x := 12.0 + i * cw
		if i % 4 == 0:
			c.draw_line(Vector2(x, top - 2.0), Vector2(x, h - 8.0), Color(col("dim"), 0.5), 1.0)
		var st = list[first + i] if first + i < list.size() else null
		if st == null:
			continue
		var y := top + 34.0 - 30.0 * (int(st["n"][0]) - lo) / maxf(hi - lo, 1.0)
		var tint := col("c") if int(st.get("accent", 0)) else col("a")
		if i == step:
			tint = col("ink")
		c.draw_line(Vector2(x + 2.0, y), Vector2(x + cw * minf(float(st["len"]), 16.0 - i) - 3.0, y), tint, 5.0)
		if int(st.get("slide", 0)):
			for ahead in range(i + 1, 16):
				if first + ahead < list.size() and list[first + ahead] != null:
					var y2: float = top + 34.0 - 30.0 * (int(list[first + ahead]["n"][0]) - lo) / maxf(hi - lo, 1.0)
					c.draw_line(Vector2(x + cw - 3.0, y), Vector2(12.0 + ahead * cw + 2.0, y2), Color(tint, 0.8), 2.0, true)
					break
	if hi == 0:
		text(c, Vector2(w * 0.5, h - 26.0), "SEQ writes its line: try GRID, with ACCENT and SLIDE", 11, col("dim"), 1)
