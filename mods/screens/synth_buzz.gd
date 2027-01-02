extends "res://core/screen_mod.gd"
## Buzzer: a little bee that flies along a ruler to the note you play. Above it
## the thin pulse it hums, on the right the loudspeaker and how much is left in
## the battery.

var _at := 0.35                 # where the bee is, and where it wants to be: 0 to 1
var _goal := 0.35
var _speed := 0.0
var _flap := 0.0
var _hum := 0.0
var _time := 0.0


func title() -> String:
	return "Buzzer"


func kind() -> String:
	return "synth:buzz"


func note_on(note: int, _vel: float) -> void:
	_goal = clampf((note - 36) / 60.0, 0.0, 1.0)


func update(dt: float) -> void:
	dt = minf(dt, 0.05)
	_time += dt
	_hum = move_toward(_hum, 1.0 if not notes().is_empty() or level() > 0.02 else 0.0, dt * 6.0)
	_speed += ((_goal - _at) * 90.0 - _speed * 11.0) * dt
	_at += _speed * dt
	_flap += dt * (9.0 + 34.0 * _hum)


func draw(c: CanvasItem) -> void:
	var k: Array = app.knobs_now()
	header(c, String(app.slot()["name"]), "BUZZER")
	var right := w - 74.0
	# the pulse: one thin peak, then a long rest
	var wide := 0.5 * pow(0.06, float(k[0]))
	var top := 40.0
	var tall := (h - 40.0) * 0.3
	var pts := PackedVector2Array()
	var rounds := 3.0
	var soft := 0.004 + 0.06 * (1.0 - float(k[5]))
	for i in 241:
		var p := fposmod(i / 240.0 * rounds + 0.25, 1.0)
		var d := absf(p - 0.5) - wide * 0.5
		var y := 0.5 - 0.5 * tanh(d / soft)
		pts.append(Vector2(14 + (right - 24) * i / 240.0, top + tall * (1.0 - y)))
	c.draw_polyline(pts, col("a"), 2.0, true)
	# the ruler
	var base := h - 16.0
	c.draw_line(Vector2(12, base), Vector2(right, base), col("dim"), 2.0)
	for i in 61:
		var long := i % 12 == 0
		var x := 12 + (right - 12) * i / 60.0
		c.draw_line(Vector2(x, base), Vector2(x, base - (10.0 if long else 4.0)), col("ink") if long else col("dim"), 2.0 if long else 1.0)
	# the bee
	var tired := float(k[3]) * float(k[3])
	var b := Vector2(12 + (right - 12) * clampf(_at, 0.03, 0.97), base - 30.0 + 9.0 * tired)
	b += Vector2(sin(_time * 31.0), cos(_time * 43.0)) * 1.6 * _hum + Vector2(0, sin(_time * 2.6) * 3.0)
	_bee(c, b, clampf(_speed * 0.35, -0.5, 0.5))
	_speaker(c, Vector2(w - 38.0, top + 32.0), float(k[2]))
	_battery(c, Rect2(w - 60.0, h - 32.0, 40.0, 17.0), 1.0 - float(k[3]))


func _bee(c: CanvasItem, at: Vector2, lean: float) -> void:
	var beat := 0.35 + 0.65 * absf(sin(_flap))
	c.draw_set_transform(at, lean, Vector2.ONE)
	for side: float in [-1.0, 1.0]:
		var tip := Vector2(-3.0 + side * 7.0, -9.0 - 9.0 * beat)
		c.draw_colored_polygon(_oval(tip, Vector2(5.5, 9.0), side * 0.5), Color(col("ink"), 0.35 + 0.2 * (1.0 - beat)))
	c.draw_colored_polygon(_oval(Vector2.ZERO, Vector2(13.0, 8.5), 0.0), Color("ffc857"))
	for i in 2:
		c.draw_line(Vector2(-5.5 + 6.5 * i, -7.4), Vector2(-5.5 + 6.5 * i, 7.4), Color("2b2118"), 3.4)
	c.draw_circle(Vector2(12.0, -1.0), 5.4, Color("2b2118"))
	c.draw_circle(Vector2(13.6, -2.4), 1.7, Color("ffffff"))
	c.draw_line(Vector2(13.0, -6.0), Vector2(17.0, -11.0), Color("2b2118"), 1.6)
	c.draw_line(Vector2(-13.0, 0.0), Vector2(-18.0, 0.0), Color("2b2118"), 2.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _oval(at: Vector2, r: Vector2, turn: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20.0
		out.append(at + Vector2(cos(a) * r.x, sin(a) * r.y).rotated(turn))
	return out


func _speaker(c: CanvasItem, at: Vector2, tiny: float) -> void:
	var r := lerpf(27.0, 12.0, tiny)
	c.draw_circle(at, r, Color(col("c"), 0.25))
	c.draw_arc(at, r, 0, TAU, 40, col("c"), 2.0, true)
	c.draw_circle(at, r * (0.42 + 0.25 * level()), col("c"))


func _battery(c: CanvasItem, r: Rect2, full: float) -> void:
	c.draw_rect(r, col("ink"), false, 2.0)
	c.draw_rect(Rect2(r.end.x + 1.0, r.position.y + 5.0, 3.0, r.size.y - 10.0), col("ink"))
	var low := full < 0.3
	if low and fposmod(_time, 1.0) > 0.6:
		return
	var inner := r.grow(-4.0)
	inner.size.x *= maxf(full, 0.08)
	c.draw_rect(inner, col("b") if not low else col("a"))
