extends "res://core/screen_mod.gd"
## Garden: each note plants a flower. Loud notes grow tall.

var flowers: Array = []
var _shake := 0.0


func title() -> String:
	return "Garden"


func note_on(note: int, vel: float) -> void:
	var shades: PackedStringArray = ["a", "c", "d", "b", "ink"]
	flowers.append({
		"x": clampf(remap(float(note), 36.0, 96.0, 24.0, w - 24.0) + randf_range(-6.0, 6.0), 12.0, w - 12.0),
		"tall": 30.0 + vel * (h * 0.55), "grown": 0.0, "age": 0.0,
		"col": shades[note % shades.size()], "petals": 5 + note % 4, "lean": randf_range(-0.25, 0.25),
	})
	if flowers.size() > 60:
		flowers.pop_front()


func drum(index: int) -> void:
	_shake = maxf(_shake, 1.0 if index == 0 else 0.5)


func update(dt: float) -> void:
	_shake = maxf(_shake - dt * 3.0, 0.0)
	for f in flowers:
		f["grown"] = minf(float(f["grown"]) + dt * 2.2, 1.0)
		f["age"] = float(f["age"]) + dt
	flowers = flowers.filter(func(f): return f["age"] < 40.0)


func draw(c: CanvasItem) -> void:
	var ground := h - 18.0
	c.draw_rect(Rect2(0, ground, w, 18), Color(col("b"), 0.25))
	for f in flowers:
		var grown := float(f["grown"])
		var fade := clampf((40.0 - float(f["age"])) / 6.0, 0.0, 1.0)
		var sway := sin(time * 1.5 + float(f["x"]) * 0.05) * (3.0 + _shake * 10.0)
		var foot := Vector2(float(f["x"]), ground)
		var head := foot + Vector2(float(f["lean"]) * float(f["tall"]) + sway, -float(f["tall"]) * grown)
		var knee := foot.lerp(head, 0.5) + Vector2(-sway * 0.5, 0)
		c.draw_polyline(PackedVector2Array([foot, knee, head]), Color(col("b"), 0.9 * fade), 2.0, true)
		if grown > 0.6:
			var open := (grown - 0.6) / 0.4
			var colr := Color(col(String(f["col"])), fade)
			var count := int(f["petals"])
			for i in count:
				var a := TAU * i / count + time * 0.3
				c.draw_circle(head + Vector2(cos(a), sin(a)) * 7.0 * open, 4.5 * open, colr, true, -1.0, true)
			c.draw_circle(head, 3.5 * open, Color(col("c"), fade), true, -1.0, true)
	if flowers.is_empty():
		text(c, Vector2(w * 0.5, h * 0.5), "play to plant", 14, col("dim"), 1)
