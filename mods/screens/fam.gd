extends "res://core/screen_mod.gd"
## FAM at a glance: the two waves of the voice, the shape of the kick, and
## both patterns underneath.

const Fam = preload("res://core/fam.gd")
var _wave_a := PackedFloat32Array()
var _wave_b := PackedFloat32Array()
var _kick := PackedFloat32Array()
var _drawn_for := ""
var _look := 0.0
var _hit := 0.0
var _sing := 0.0
var _scroll := 0.0


func title() -> String:
	return "FAM"


func kind() -> String:
	return "fam"


func kick(vel: float) -> void:
	_hit = maxf(_hit, vel)


func voice(_note: int) -> void:
	_sing = 1.0


func update(dt: float) -> void:
	_hit = maxf(_hit - dt * 4.0, 0.0)
	_sing = maxf(_sing - dt * 3.0, 0.0)
	_scroll += dt * (0.06 + _sing * 0.9)
	_look -= dt
	if _look > 0.0:
		return
	_look = 0.12
	var f: Dictionary = app.fam()
	var now := str([f["voice"]["p"], f["kick"], app.song["pattern"]])
	if now == _drawn_for:
		return
	_drawn_for = now
	_wave_a = app.engine.fam_wave(clampi(int(f["voice"]["p"][1]) >> 3, 0, 15), 64)
	_wave_b = app.engine.fam_wave(clampi(int(f["voice"]["p"][5]) >> 3, 0, 15), 64)
	_kick = app.engine.kick_picture(int(app.song["pattern"]), 260)


func _wave(c: CanvasItem, data: PackedFloat32Array, r: Rect2, color: Color, cycles: float, height: float, shift: float) -> void:
	if data.size() < 8 or height < 1.0:
		return
	var pts := PackedVector2Array()
	for i in 81:
		var t := i / 80.0
		var v := data[int(fposmod(t * cycles + shift, 1.0) * 63.0)]
		pts.append(Vector2(r.position.x + r.size.x * t, r.position.y + r.size.y * 0.5 - v * height))
	c.draw_polyline(pts, color, 2.4, true)


func draw(c: CanvasItem) -> void:
	var f: Dictionary = app.fam()
	var p: Array = f["voice"]["p"]
	var mine: bool = app.part == "voice"
	var top := 34.0
	var low := h - 56.0
	var half := w * 0.52
	header(c, String(f["voice"]["name"]), "")
	text(c, Vector2(half + 8.0, 20), String(f["kick"]["name"]), 13, col("d") if not mine else col("ink"))

	# the voice: wave A in front, wave B behind it at its own pitch
	var r := Rect2(12, top, half - 20.0, low - top)
	c.draw_line(Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y), Color(col("dim"), 0.35), 1.0)
	var apart := pow(2.0, (float(p[4]) - float(p[0])) * 0.5 / 12.0)
	var tall := r.size.y * 0.36
	_wave(c, _wave_b, r, Color(col("b"), 0.35 + 0.5 * _sing), clampf(2.0 * apart, 0.4, 9.0), tall * float(p[6]) / 127.0, _scroll * 0.7)
	_wave(c, _wave_a, r, col("a").lerp(Color.WHITE, _sing * 0.5), 2.0, tall * float(p[2]) / 127.0, _scroll)

	# the kick: its real sound, worked out by the engine
	var k := Rect2(half + 8.0, top, w - half - 20.0, low - top)
	var mid := k.get_center().y
	if _kick.size() > 8:
		var n := int(k.size.x / 2.0)
		var up := PackedVector2Array()
		var down := PackedVector2Array()
		for i in n:
			var a := absf(_kick[mini(int(float(i) / n * _kick.size()), _kick.size() - 1)])
			var x := k.position.x + k.size.x * i / n
			var y := minf(a, 1.1) * k.size.y * 0.42 * (1.0 + _hit * 0.15) + 0.8
			up.append(Vector2(x, mid - y))
			down.append(Vector2(x, mid + y))
		down.reverse()
		up.append_array(down)
		c.draw_polyline(up, col("d").lerp(Color.WHITE, _hit), 1.6, true)
		var fill := col("d")
		fill.a = 0.18 + 0.5 * _hit
		for i in range(0, n, 2):
			c.draw_line(up[i], up[up.size() - 1 - i], fill, 3.0)
	c.draw_line(Vector2(half, top), Vector2(half, low - 4.0), Color(col("dim"), 0.4), 1.0)

	# both patterns
	var cw := (w - 24.0) / 16.0
	var playing := is_playing()
	var home := float(Fam.top_degree(String(app.song["scale"])))
	var vy := low + 4.0
	var vh := 30.0
	for i in 16:
		var x := 12.0 + i * cw
		if i % 4 == 0:
			c.draw_rect(Rect2(x, vy, cw * 2.0, h - vy - 6.0), Color(col("dim"), 0.12))
		if i < int(f["v"]["len"]):
			var on := int(f["v"]["on"][i])
			var live: bool = app.song["fam_on"]
			if on > 0:
				var y := vy + 3.0 + (vh - 7.0) * (1.0 - int(f["v"]["deg"][i]) / home)
				rounded(c, Rect2(x + 1.5, y - 2.5, cw - 3.0, 5.0), 2.5, Color(col("a") if on == 1 else col("c"), 1.0 if live else 0.35))
			else:
				dot(c, Vector2(x + cw * 0.5, vy + vh * 0.5), 1.2, Color(col("dim"), 0.6))
			if playing and i == app.engine.fam_step:
				c.draw_rect(Rect2(x, vy, cw, vh), Color(col("ink"), 0.16))
		if i < int(f["k"]["len"]):
			var on := int(f["k"]["on"][i])
			var live: bool = app.song["kick_on"]
			var y := vy + vh + 9.0
			if on > 0:
				dot(c, Vector2(x + cw * 0.5, y), 5.0 if on == 1 else 7.0, Color(col("d") if on == 1 else col("c"), 1.0 if live else 0.35))
			else:
				dot(c, Vector2(x + cw * 0.5, y), 1.2, Color(col("dim"), 0.6))
			if playing and i == app.engine.kick_step:
				c.draw_rect(Rect2(x, vy + vh, cw, 18.0), Color(col("ink"), 0.16))
	if Fam.is_empty(f):
		rounded(c, Rect2(w * 0.5 - 150.0, vy + 6.0, 300.0, 24.0), 6.0, col("bg"))
		text(c, Vector2(w * 0.5, vy + 22.0), "light some lamps, or let the DICE do it", 13, col("dim"), 1)
