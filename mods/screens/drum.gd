extends "res://core/screen_mod.gd"
## Drum grid: eight drums down the side, sixteen steps across.

const SHORT: PackedStringArray = ["KICK", "SNARE", "HAT", "OPEN", "CLAP", "TOM", "TICK", "BELL"]
var _glow := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])


func title() -> String:
	return "Drum Grid"


func kind() -> String:
	return "drum"


func drum(index: int) -> void:
	if index >= 0 and index < 8:
		_glow[index] = 1.0


func update(dt: float) -> void:
	for d in 8:
		_glow[d] = maxf(_glow[d] - dt * 5.0, 0.0)


func draw(c: CanvasItem) -> void:
	var pat: Dictionary = app.cur_pattern()
	var on: bool = app.song["drum_on"]
	header(c, "PATTERN %d" % (int(app.song["pattern"]) + 1), "DRUMS " + ("RUNNING" if on else "MUTED"))
	var keys_c: PackedStringArray = ["a", "b", "c", "d"]
	var x0 := 62.0
	var y0 := 36.0
	var cw := (w - x0 - 12.0) / 16.0
	var rh := (h - y0 - 8.0) / 8.0
	var step: int = app.engine.cur_step if app.engine.playing else -1
	if step >= 0:
		c.draw_rect(Rect2(x0 + step * cw, y0, cw, rh * 8.0), Color(col("ink"), 0.12))
	for b in 4:
		if b % 2 == 1:
			c.draw_rect(Rect2(x0 + b * 4 * cw, y0, cw * 4.0, rh * 8.0), Color(col("dim"), 0.08))
	for d in 8:
		var y := y0 + (7 - d) * rh
		var colr := col(keys_c[d % 4])
		var selected: bool = d == app.sel_drum
		if selected:
			c.draw_rect(Rect2(4, y, w - 8, rh), Color(col("ink"), 0.07))
		text(c, Vector2(10, y + rh * 0.5 + 4.0), SHORT[d], 10, colr.lerp(Color.WHITE, _glow[d]) if (selected or _glow[d] > 0.0) else col("dim"))
		for i in 16:
			var v := int(pat["drums"][d][i])
			var center := Vector2(x0 + (i + 0.5) * cw, y + rh * 0.5)
			if v == 0:
				c.draw_circle(center, 1.6, Color(col("dim"), 0.7))
			else:
				var r := 5.0 if v == 1 else 7.5
				if i == step:
					r += 2.0
				c.draw_circle(center, r, colr if on else Color(colr, 0.4), true, -1.0, true)
				if v == 2:
					c.draw_arc(center, r + 2.5, 0.0, TAU, 20, Color(colr, 0.6), 1.2, true)
