extends "res://core/screen_mod.gd"
## Swarm: a cloud of buzzing things. They dive when a note starts, and there
## are more of them the more crowded the sound is.

const MANY := 60
var _at := PackedVector2Array()
var _to := PackedVector2Array()
var _dive := 0.0
var _where := 0.5


func title() -> String:
	return "Swarm"


func kind() -> String:
	return "synth:swarm"


func start() -> void:
	_at.resize(MANY)
	_to.resize(MANY)
	for i in MANY:
		_at[i] = Vector2(randf() * w, 40.0 + randf() * (h - 60.0))
		_to[i] = Vector2.ZERO


func note_on(note: int, _vel: float) -> void:
	_dive = 1.0
	_where = clampf((note - 30) / 66.0, 0.0, 1.0)


func update(dt: float) -> void:
	var k: Array = app.knobs_now()
	_dive = maxf(_dive - dt / (0.1 + float(k[4]) * 1.2), 0.0)
	var center := Vector2(w * 0.5 + sin(time * 0.7) * w * 0.22, h * (0.82 - 0.5 * _where) + float(k[1]) * _dive * h * 0.4)
	center.y = clampf(center.y, 54.0, h - 30.0)
	var busy := 0.35 + level() * 2.2
	for i in MANY:
		var a := time * (1.3 + (i % 7) * 0.23) * busy + i * 2.4
		var reach := (16.0 + (i % 11) * 5.0) * (0.6 + float(k[6]) * 1.3)
		var want := center + Vector2(cos(a) * reach * 1.7, sin(a * 1.31) * reach * 0.7)
		_to[i] += ((want - _at[i]) * 9.0 - _to[i] * 4.5) * dt
		_to[i] += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 260.0 * float(k[0]) * busy * dt
		_at[i] += _to[i] * dt * 2.2


func draw(c: CanvasItem) -> void:
	var k: Array = app.knobs_now()
	header(c, String(app.slot()["name"]), "SWARM")
	var bright := float(k[2])
	var n := 14 + int(float(k[6]) * (MANY - 14))
	for i in n:
		var p := Vector2(clampf(_at[i].x, 4.0, w - 4.0), clampf(_at[i].y, 34.0, h - 8.0))
		var tint := col(["c", "a", "d", "b"][i % 4]).lerp(col("dim"), 0.6 - 0.6 * bright)
		var tail := p - _to[i].limit_length(60.0) * 0.14
		c.draw_line(tail, p, Color(tint, 0.45), 1.6, true)
		dot(c, p, 2.4 + 1.6 * float(k[5]) * (1.0 if i % 3 == 0 else 0.4), tint)
	if level() < 0.001:
		text(c, Vector2(w * 0.5, h - 10.0), "play a low note, then a high one", 11, col("dim"), 1)
