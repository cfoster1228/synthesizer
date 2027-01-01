extends "res://core/screen_mod.gd"
## Chopper: the recording, cut into slices. The first slice is on the C below
## middle C, and each key further right plays the next one.

const SLICES: PackedInt32Array = [4, 8, 16, 32]
var _columns := PackedFloat32Array()
var _dirty := 0.0
var _glow := {}


func title() -> String:
	return "Chopper"


func kind() -> String:
	return "synth:chopper"


func _many() -> int:
	return SLICES[clampi(int(float(app.knobs_now()[0]) * 4.0), 0, 3)]


func note_on(note: int, _vel: float) -> void:
	_glow[posmod(note - 48, _many())] = 1.0


func beat(_step: int) -> void:
	var lane := int(app.song["lane"])
	var at: int = int(app.engine.steps_now()[1 + lane])
	var list: Array = app.cur_notes()
	if at >= 0 and at < list.size() and list[at] != null:
		_glow[posmod(int(list[at]["n"][0]) - 48, _many())] = 1.0


func update(dt: float) -> void:
	_dirty -= dt
	if _dirty <= 0.0:                               # the recording may change under us
		_dirty = 0.7
		var data: PackedFloat32Array = app.sample_snapshot()
		_columns.resize(160)
		_columns.fill(0.0)
		if data.size() > 320:
			for x in 160:
				var from := int(x * data.size() / 160.0)
				var peak := 0.0
				for q in 24:
					peak = maxf(peak, absf(data[mini(from + int(q * data.size() / 3840.0), data.size() - 1)]))
				_columns[x] = peak
	for i in _glow.keys():
		_glow[i] -= dt * 4.0
		if _glow[i] <= 0.0:
			_glow.erase(i)


func draw(c: CanvasItem) -> void:
	header(c, String(app.slot()["name"]), "CHOPPER")
	var n := _many()
	var a := Rect2(12, 38, w - 24, h - 74)
	var cw := a.size.x / n
	for i in n:
		var r := Rect2(a.position.x + i * cw + 0.5, a.position.y, cw - 1.0, a.size.y)
		c.draw_rect(r, Color(col("dim"), 0.12 if i % 2 == 0 else 0.2))
		if _glow.has(i):
			c.draw_rect(r, Color(col("c"), 0.55 * float(_glow[i])))
	var mid := a.get_center().y
	for x in _columns.size():
		var half := maxf(_columns[x] * a.size.y * 0.47, 0.6)
		var i := int(x * n / 160.0)
		c.draw_line(Vector2(a.position.x + (x + 0.5) * a.size.x / 160.0, mid - half), Vector2(a.position.x + (x + 0.5) * a.size.x / 160.0, mid + half), col("ink") if _glow.has(i) else col(["a", "d"][i % 2]), 2.0)
	if n <= 16:
		const KEYS: PackedStringArray = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
		for i in n:
			text(c, Vector2(a.position.x + (i + 0.5) * cw, h - 22.0), KEYS[i % 12], 10, col("dim"), 1)
	text(c, Vector2(w * 0.5, h - 6.0), "each key plays one slice, from the C on the left", 10, col("dim"), 1)
