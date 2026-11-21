extends "res://core/screen_mod.gd"
## Fireflies: every note releases one. Low notes on the left, high on the right.

var flies: Array = []


func title() -> String:
	return "Fireflies"


func note_on(note: int, vel: float) -> void:
	var x := remap(float(note), 36.0, 96.0, 30.0, w - 30.0)
	var shades: PackedStringArray = ["a", "b", "c", "d"]
	flies.append({
		"pos": Vector2(clampf(x, 10.0, w - 10.0), h - 30.0),
		"drift": randf_range(-14.0, 14.0), "rise": 22.0 + vel * 30.0,
		"size": 3.0 + vel * 5.0, "life": 1.0, "wob": randf() * TAU,
		"col": shades[note % 4],
	})
	if flies.size() > 120:
		flies.pop_front()


func drum(index: int) -> void:
	# drums make every firefly flare
	for f in flies:
		f["size"] = float(f["size"]) + (2.5 if index == 0 else 1.0)


func update(dt: float) -> void:
	for f in flies:
		f["wob"] = float(f["wob"]) + dt * 3.0
		f["pos"] += Vector2(float(f["drift"]) + sin(float(f["wob"])) * 16.0, -float(f["rise"])) * dt
		f["life"] = float(f["life"]) - dt * 0.22
		f["size"] = maxf(float(f["size"]) - dt * 2.0, 2.5)
	flies = flies.filter(func(f): return f["life"] > 0.0 and f["pos"].y > -10.0)


func draw(c: CanvasItem) -> void:
	# grass
	for i in 40:
		var x := w * i / 39.0
		var sway := sin(time * 1.3 + i * 0.7) * 3.0
		c.draw_line(Vector2(x, h), Vector2(x + sway, h - 12.0 - (i * 7 % 9)), Color(col("b"), 0.35), 1.5, true)
	for f in flies:
		var p: Vector2 = f["pos"]
		var glow := 0.6 + 0.4 * sin(float(f["wob"]) * 2.0)
		var life := float(f["life"])
		var colr := col(String(f["col"]))
		c.draw_circle(p, float(f["size"]) * 2.6, Color(colr, 0.12 * life * glow), true, -1.0, true)
		c.draw_circle(p, float(f["size"]), Color(colr, life * glow), true, -1.0, true)
	if flies.is_empty():
		text(c, Vector2(w * 0.5, h * 0.5), "play a note", 14, col("dim"), 1)
