extends "res://core/screen_mod.gd"
## Pipes: four organ pipes. Each knob is how hard one pipe is blown.

const LABELS: PackedStringArray = ["SUB", "MAIN", "OCTAVE", "FIFTH"]
const NOTE_WORDS: PackedStringArray = ["one octave down", "the note itself", "one octave up", "octave + fifth"]
var _puffs: Array = []
var _next := 0.0


func title() -> String:
	return "Pipes"


func kind() -> String:
	return "synth:pipes"


func update(dt: float) -> void:
	var k: Array = app.slot()["k"]
	_next -= dt
	if not notes().is_empty() and _next <= 0.0:
		_next = 0.09
		var i := randi() % 4
		if float(k[i]) > 0.05:
			_puffs.append({"i": i, "y": 0.0, "x": randf_range(-8.0, 8.0), "life": 1.0})
	for p in _puffs:
		p["y"] += dt * 36.0
		p["life"] -= dt * 1.3
	_puffs = _puffs.filter(func(p): return p["life"] > 0.0)


func draw(c: CanvasItem) -> void:
	var s: Dictionary = app.slot()
	var k: Array = s["k"]
	header(c, String(s["name"]), "PIPES")
	var keys_c: PackedStringArray = ["a", "b", "c", "d"]
	var floor_y := h - 38.0
	var tall := floor_y - 42.0                    # the longest pipe
	var step := (w * 0.6 - 10.0) / 4.0
	for i in 4:
		var x := 8.0 + (i + 0.5) * step
		var width := 34.0 - i * 4.0
		var full := tall * (1.0 - i * 0.15)
		var lv := float(k[i])
		rounded(c, Rect2(x - width * 0.5, floor_y - full, width, full), 6.0, Color(col("dim"), 0.35))
		var hh := maxf(full * lv, 4.0)
		rounded(c, Rect2(x - width * 0.5, floor_y - hh, width, hh), 6.0, col(keys_c[i]))
		c.draw_rect(Rect2(x - width * 0.3, floor_y - 16, width * 0.6, 4), col("bg"))
		text(c, Vector2(x, floor_y + 15), LABELS[i], 10, col("ink"), 1)
		text(c, Vector2(x, floor_y + 29), str(int(round(lv * 100.0))), 10, col("dim"), 1)
	for p in _puffs:
		var i := int(p["i"])
		var x := 8.0 + (i + 0.5) * step + float(p["x"])
		var top := floor_y - tall * (1.0 - i * 0.15) - float(p["y"]) * 0.7
		c.draw_circle(Vector2(x, top), 3.0 + (1.0 - float(p["life"])) * 5.0, Color(col(keys_c[i]), float(p["life"]) * 0.5), true, -1.0, true)
	# the blended wave
	var table: PackedFloat32Array = app.engine.pipes_table()
	var x0 := w * 0.6 + 12.0
	var ww := w - x0 - 14.0
	var mid := (floor_y + 50.0) * 0.5
	c.draw_line(Vector2(x0, mid), Vector2(x0 + ww, mid), Color(col("dim"), 0.4), 1.0)
	if table.size() >= 2048:
		var pts := PackedVector2Array()
		for i in 97:
			pts.append(Vector2(x0 + ww * i / 96.0, mid - table[int(fposmod(i / 96.0 + time * 0.15, 1.0) * 2047.0)] * (floor_y - 60.0) * 0.45))
		c.draw_polyline(pts, col("ink"), 2.0, true)
	text(c, Vector2(x0, 44), "TOGETHER", 10, col("dim"))
	text(c, Vector2(x0, floor_y + 15), LABELS[app.sel_knob], 10, col(keys_c[app.sel_knob]))
	text(c, Vector2(x0, floor_y + 29), NOTE_WORDS[app.sel_knob], 10, col("dim"))
