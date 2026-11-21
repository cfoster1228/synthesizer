extends "res://core/screen_mod.gd"
## Lighthouse: the beam sweeps once per bar, the sea swells with the sound.

var _stars: Array = []
var _splash := 0.0
var _sweep := 0.0
var _swell := 0.0


func title() -> String:
	return "Lighthouse"


func start() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_stars.clear()
	for i in 46:
		_stars.append({"p": Vector2(rng.randf() * w, rng.randf() * h * 0.55), "t": rng.randf() * TAU, "lit": 0.0})


func note_on(note: int, vel: float) -> void:
	# light the star nearest to this pitch
	if _stars.is_empty():
		return
	var i := posmod(note * 7, _stars.size())
	_stars[i]["lit"] = 0.5 + 0.5 * vel


func drum(index: int) -> void:
	if index == 0:
		_splash = 1.0


func beat(step: int) -> void:
	_sweep = step / 16.0


func update(dt: float) -> void:
	if is_playing():
		_sweep += dt * bpm() / 240.0
	else:
		_sweep += dt * 0.08
	_splash = maxf(_splash - dt * 2.5, 0.0)
	_swell += (level() - _swell) * minf(dt * 6.0, 1.0)
	for s in _stars:
		s["lit"] = maxf(float(s["lit"]) - dt * 0.6, 0.0)


func draw(c: CanvasItem) -> void:
	for s in _stars:
		var tw := 0.35 + 0.25 * sin(time * 1.7 + float(s["t"]))
		var lit := float(s["lit"])
		c.draw_circle(s["p"], 1.2 + lit * 3.0, Color(col("c") if lit > 0.05 else col("ink"), minf(tw + lit, 1.0)), true, -1.0, true)
	var horizon := h * 0.72
	var base := Vector2(w * 0.3, horizon)
	var lamp := base + Vector2(0, -92)
	# beam
	var a := -PI * 0.5 + sin(_sweep * TAU) * 1.25
	var dir := Vector2(cos(a), sin(a))
	var side := Vector2(-dir.y, dir.x)
	c.draw_colored_polygon(PackedVector2Array([lamp, lamp + dir * 420.0 + side * 70.0, lamp + dir * 420.0 - side * 70.0]), Color(col("c"), 0.16 + 0.2 * _swell))
	# tower
	c.draw_colored_polygon(PackedVector2Array([base + Vector2(-16, 0), base + Vector2(16, 0), lamp + Vector2(9, 10), lamp + Vector2(-9, 10)]), col("ink"))
	c.draw_rect(Rect2(base.x - 14, horizon - 40, 28, 12), col("a"))
	c.draw_rect(Rect2(base.x - 11, horizon - 72, 22, 10), col("a"))
	c.draw_rect(Rect2(lamp.x - 11, lamp.y - 6, 22, 16), col("bg"))
	c.draw_circle(lamp + Vector2(0, 2), 6.0 + 2.0 * _swell, col("c"), true, -1.0, true)
	c.draw_colored_polygon(PackedVector2Array([lamp + Vector2(-13, -6), lamp + Vector2(13, -6), lamp + Vector2(0, -20)]), col("a"))
	# rock and sea
	c.draw_colored_polygon(PackedVector2Array([base + Vector2(-50, 6), base + Vector2(-22, -8), base + Vector2(26, -6), base + Vector2(58, 6)]), col("dim"))
	for row in 4:
		var pts := PackedVector2Array()
		var y := horizon + 6.0 + row * 14.0
		var amp := 2.5 + row * 1.2 + _swell * 10.0 + _splash * 5.0
		for i in 61:
			var x := w * i / 60.0
			pts.append(Vector2(x, y + sin(x * 0.045 + time * (1.2 + row * 0.3) + row) * amp))
		c.draw_polyline(pts, Color(col("d"), 0.85 - row * 0.17), 2.0, true)
