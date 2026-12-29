extends "res://core/screen_mod.gd"
## Draw: the wave is a drawing. Put a finger on it and change it.

const SHAPES: PackedStringArray = ["SINE", "SAW", "SQUARE", "SMOOTH", "SCRIBBLE"]
var _points: Array = []
var _last := -1
var _of := {}


func title() -> String:
	return "Draw"


func kind() -> String:
	return "synth:draw"


func _area() -> Rect2:
	return Rect2(12, 34, w - 24, h - 68)


func _load() -> void:
	if _of == app.slot() and not _points.is_empty():
		return
	_of = app.slot()
	_points = (_of["wave"] as Array).duplicate()
	if _points.size() != 64:
		_points = []
		for i in 64:
			_points.append(1.0 - 2.0 * i / 63.0)


## The drawing takes the finger; anywhere else a tap shows the visual as usual.
func catches(pos: Vector2) -> bool:
	return pos.y > 30.0


func touch(pos: Vector2, pressed: bool) -> void:
	_load()
	if not pressed:
		if _last >= 0:
			app.set_drawing(_points.duplicate())
		_last = -1
		return
	if pos.y > h - 30.0:
		_shape(clampi(int((pos.x - 12.0) / ((w - 24.0) / SHAPES.size())), 0, SHAPES.size() - 1))
		return
	_last = -1
	drag(pos)


func drag(pos: Vector2) -> void:
	if pos.y > h - 26.0 and _last < 0:
		return
	var a := _area()
	var i := clampi(int((pos.x - a.position.x) / a.size.x * 64.0), 0, 63)
	var v := snappedf(clampf(1.0 - 2.0 * (pos.y - a.position.y) / a.size.y, -1.0, 1.0), 0.01)
	if _last < 0:
		_points[i] = v
	else:                                           # a quick finger leaves no holes
		var from: float = _points[_last]
		var steps := absi(i - _last)
		for q in range(1, steps + 1):
			_points[_last + signi(i - _last) * q] = lerpf(from, v, q / float(steps))
		if steps == 0:
			_points[i] = v
	_last = i
	app.set_drawing(_points.duplicate())


func _shape(which: int) -> void:
	for i in 64:
		var x := i / 64.0
		match which:
			0: _points[i] = snappedf(sin(TAU * x), 0.01)
			1: _points[i] = snappedf(1.0 - 2.0 * x, 0.01)
			2: _points[i] = 0.9 if i < 32 else -0.9
			4: _points[i] = snappedf(clampf(float(_points[i]) * 0.5 + randf_range(-0.6, 0.6), -1.0, 1.0), 0.01)
	if which == 3:
		var old := _points.duplicate()
		for i in 64:
			_points[i] = snappedf((float(old[posmod(i - 2, 64)]) + float(old[posmod(i - 1, 64)]) + float(old[i]) + float(old[(i + 1) % 64]) + float(old[(i + 2) % 64])) / 5.0, 0.01)
	app.set_drawing(_points.duplicate())


func draw(c: CanvasItem) -> void:
	_load()
	header(c, String(app.slot()["name"]), "DRAW ME")
	var a := _area()
	var mid := a.get_center().y
	c.draw_line(Vector2(a.position.x, mid), Vector2(a.end.x, mid), Color(col("dim"), 0.5), 1.0)
	for i in range(1, 4):
		c.draw_line(Vector2(a.position.x + a.size.x * i / 4.0, a.position.y), Vector2(a.position.x + a.size.x * i / 4.0, a.end.y), Color(col("dim"), 0.25), 1.0)
	var pts := PackedVector2Array()
	for i in 65:
		pts.append(Vector2(a.position.x + a.size.x * i / 64.0, mid - float(_points[i % 64]) * a.size.y * 0.48))
	c.draw_polyline(pts, Color(col("c"), 0.3), 7.0, true)
	c.draw_polyline(pts, col("c"), 2.6, true)
	var cw := (w - 24.0) / SHAPES.size()
	for i in SHAPES.size():
		rounded(c, Rect2(12.0 + i * cw + 2.0, h - 26.0, cw - 4.0, 20.0), 5.0, Color(col("dim"), 0.35))
		text(c, Vector2(12.0 + (i + 0.5) * cw, h - 12.0), SHAPES[i], 10, col("ink"), 1)
