extends "res://core/screen_mod.gd"
## Oscilloscope: the actual sound wave, as it leaves the instrument.

const Theory = preload("res://core/music/theory.gd")


func title() -> String:
	return "Oscilloscope"


func draw(c: CanvasItem) -> void:
	var data := wave()
	var n := data.size()
	var mid := h * 0.5
	c.draw_line(Vector2(0, mid), Vector2(w, mid), Color(col("dim"), 0.35), 1.0)
	if n < 600:
		return
	# start drawing where the wave crosses zero going up, so it holds still
	var first := 0
	for i in range(1, n - 520):
		if data[i - 1] <= 0.0 and data[i] > 0.0:
			first = i
			break
	# quiet sounds are magnified so there is always something to see
	var peak := 0.05
	for i in range(first, first + 480, 4):
		peak = maxf(peak, absf(data[i]))
	var gain := h * 0.4 / maxf(peak, 0.25)
	var pts := PackedVector2Array()
	for i in 240:
		pts.append(Vector2(w * i / 239.0, mid - data[first + i * 2] * gain))
	c.draw_polyline(pts, Color(col("b"), 0.18), 9.0, true)
	c.draw_polyline(pts, Color(col("b"), 0.45), 4.0, true)
	c.draw_polyline(pts, col("ink"), 1.6, true)
	var names: PackedStringArray = []
	for note in notes():
		names.append(Theory.note_name(int(note)))
	text(c, Vector2(w * 0.5, h - 14), "  ".join(names), 16, col("c"), 1)
