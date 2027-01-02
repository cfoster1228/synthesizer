extends Control
## The small pictures on the modules of the wall: the hill of ENVELOPE with a dot that
## climbs it, the bars of STEPS, the face of DICE ... Each one is painted again only when
## what it shows has changed.

const Draw = preload("res://ui/draw.gd")
const Wall = preload("res://core/wall.gd")
const Theory = preload("res://core/music/theory.gd")
const Formula = preload("res://core/formula.gd")

var what := ""
var m: Dictionary = {}
var cells := Rect2i()
var z := 1.0

var _sig := 0
var _wave := PackedFloat32Array()
var _take := PackedFloat32Array()
var _take_of := ""
var _still := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _tint() -> Color:
	return Wall.TINTS[Wall.KINDS[m["kind"]]["group"]]


func _k(i: int) -> float:
	return float(m["k"][i])


func _shown(i: int = 0) -> float:
	return App.wall.shown(m["id"], i)


func _light(i: int) -> float:
	return App.wall.light(m["id"], i)


## Called some thirty times a second while the wall is on the screen.
func tick() -> void:
	var s := 0
	match what:
		"meter": s = int(_light(0) * 24.0) * 100 + int(_light(1) * 24.0)
		"plate": s = int(_light(1) > 0.5) * 1000 + roundi(_shown())
		"beat": s = int(_shown()) + 1
		"bars", "ring", "count", "points", "note", "chord": s = roundi(_shown()) + 1
		"skin", "string", "fading", "crumbs", "hall", "crowd": s = int(_light(0) * 14.0)
		"ear": s = int(_shown() * 30.0)
		"door": s = int(clampf(_shown(), 0.0, 1.0) * 20.0)
		"lips": s = int(_light(0) * 9.0) * 50 + int(_k(0) * 40.0)
		"hill": s = int(_shown() * 60.0) * 10 + int(_shown(1))
		"tide": s = int(_shown() * 32.0)
		"die": s = int(_shown()) * 100 + int(_shown(1) * 40.0)
		"field", "bubble": s = int((_shown() + 1.0) * 60.0) * 1000 + int((_shown(1) + 1.0) * 60.0)
		"line": s = int(_light(0) > 0.5)
		"take":
			if _take_of != _which():
				s = _sig + 1
		"scope":
			_look()
			return
	if s != _sig:
		_sig = s
		queue_redraw()


func _look() -> void:
	var w: PackedFloat32Array = App.wall.scope(m["id"])
	if w != _wave:
		_wave = w
		_still = 0
		queue_redraw()


func _box(r: Rect2, col: Color = Color.TRANSPARENT) -> void:
	Draw.box(self, r, App.color("screen_bg") if col.a == 0.0 else col, 6.0 * z)


func _poly(pts: PackedVector2Array, col: Color, wide: float) -> void:
	draw_polyline(pts, col, wide, true)


func _draw() -> void:
	if m.is_empty():
		return
	var r := Rect2(Vector2.ZERO, size).grow(-3.0 * z)
	var tint := _tint()
	var c := r.get_center()
	var dim := App.color("label_dim")
	match what:
		"meter":
			for i in 2:
				var bar := Rect2(r.position.x + 4.0 * z, c.y - 9.0 * z + i * 11.0 * z, r.size.x - 8.0 * z, 7.0 * z)
				Draw.box(self, bar, App.color("panel_lo"), 3.0 * z)
				var v := sqrt(_light(i))
				if v > 0.02:
					Draw.box(self, Rect2(bar.position, Vector2(maxf(bar.size.x * v, 6.0 * z), bar.size.y)), App.color("rec") if v > 0.9 else App.color("screen_b"), 3.0 * z)
		"plate":
			var on := _light(1) > 0.5
			Draw.disc(self, c + Vector2(0, 2.0 * z), 19.0 * z, App.color("panel_lo"))
			Draw.disc(self, c, 18.0 * z, tint if on else App.color("button").lightened(0.2))
			Draw.disc(self, c, 14.0 * z, tint.darkened(0.12) if on else App.color("button").lightened(0.1))
			var n := roundi(_shown())
			Draw.fit(self, c + Vector2(0, 5.0 * z), Theory.note_name(n) if n >= 0 else "press", roundi(12.0 * z), App.color("panel_lo") if on else App.color("label"), 30.0 * z)
		"beat":
			var k := int(_shown())
			for i in 4:
				var p := c + Vector2(-9.0 + 18.0 * (i % 2), -9.0 + 18.0 * floorf(i / 2.0)) * z
				@warning_ignore("integer_division")
				Draw.disc(self, p, 5.0 * z, tint if k >= 0 and k / 4 == i else App.color("panel_lo"))
		"bars": _bars(r, tint)
		"ring": _ring(r, tint)
		"count":
			var every := 1 + clampi(int(_k(0) * 16.0), 0, 15)
			var at := int(_shown())
			for i in every:
				var p := Vector2(r.position.x + r.size.x * (i % 8 + 0.5) / 8.0, c.y + (0.0 if every <= 8 else (-7.0 if i < 8 else 7.0)) * z)
				Draw.disc(self, p, 3.6 * z, tint if at >= 0 and at % every == i else App.color("panel_lo"))
		"snow":
			var rng := RandomNumberGenerator.new()
			rng.seed = 5
			_box(r.grow(-3.0 * z))
			for i in 34:
				Draw.disc(self, r.position + Vector2(rng.randf_range(0.14, 0.86), rng.randf_range(0.14, 0.86)) * r.size, rng.randf_range(0.7, 1.5) * z, Color(tint, rng.randf_range(0.4, 1.0)))
		"skin":
			var v := _light(0)
			for i in 3:
				draw_arc(c, (6.0 + 5.0 * i + 2.0 * v) * z, 0, TAU, 24, Color(tint, 0.25 + 0.75 * v * (1.0 - i * 0.25)), 2.0 * z, true)
		"take": _draw_take(r, tint)
		"ear":
			_box(r)
			var v := _shown()
			var n := 12
			for i in n:
				var on := float(i) / n < v
				var h := (6.0 + 14.0 * i / n) * z
				Draw.box(self, Rect2(r.position.x + (8.0 + i * (r.size.x / z - 14.0) / n) * z, c.y + 10.0 * z - h, 6.0 * z, h), tint if on else App.color("button"), 2.0 * z)
		"door":
			var v := clampf(_shown(), 0.0, 1.0)
			_box(r.grow(-2.0 * z))
			var inner := r.grow(-7.0 * z)
			Draw.box(self, inner, App.color("panel_lo"), 2.0)
			Draw.box(self, Rect2(inner.position.x, inner.end.y - inner.size.y * v, inner.size.x, inner.size.y * v), tint, 2.0)
		"times":
			for d: float in [-1.0, 1.0]:
				draw_line(c + Vector2(-9, -9 * d) * z, c + Vector2(9, 9 * d) * z, tint, 4.5 * z, true)
		"string":
			var v := _light(0)
			var pts := PackedVector2Array()
			for i in 25:
				var t := i / 24.0
				pts.append(Vector2(r.position.x + 6.0 * z + t * (r.size.x - 12.0 * z), c.y + sin(PI * t) * sin(Time.get_ticks_msec() * 0.07) * v * 13.0 * z))
			_poly(pts, tint, 2.2 * z)
			for x: float in [r.position.x + 6.0 * z, r.end.x - 6.0 * z]:
				Draw.disc(self, Vector2(x, c.y), 3.5 * z, dim)
		"lips":
			var v := clampf(_k(0), 0.0, 1.0) * 4.0
			var shapes := [Vector2(13, 11), Vector2(14, 7), Vector2(16, 4), Vector2(9, 10), Vector2(6, 7)]
			var s: Vector2 = (shapes[int(v)] as Vector2).lerp(shapes[mini(int(v) + 1, 4)], v - int(v))
			s.y *= 0.55 + 0.45 * sqrt(_light(0))
			var pts := PackedVector2Array()
			for i in 29:
				pts.append(c + Vector2(cos(TAU * i / 28.0) * s.x, sin(TAU * i / 28.0) * s.y) * z)
			draw_colored_polygon(pts.slice(0, 28), App.color("panel_lo"))
			_poly(pts, App.color("rec"), 4.0 * z)
		"hill": _hill(r, tint)
		"tide":
			_box(r)
			var pts := PackedVector2Array()
			for i in 33:
				pts.append(Vector2(r.position.x + 4.0 * z + (r.size.x - 8.0 * z) * i / 32.0, c.y - sin(TAU * i / 32.0) * r.size.y * 0.3))
			_poly(pts, Color(tint, 0.6), 2.0 * z)
			var t := _shown()
			Draw.disc(self, Vector2(r.position.x + 4.0 * z + (r.size.x - 8.0 * z) * t, c.y - sin(TAU * t) * r.size.y * 0.3), 4.5 * z, App.color("label"))
		"field":
			_box(r)
			for i in range(1, 4):
				draw_line(Vector2(r.position.x + r.size.x * i / 4.0, r.position.y + 4.0), Vector2(r.position.x + r.size.x * i / 4.0, r.end.y - 4.0), App.color("button"), 1.0)
				draw_line(Vector2(r.position.x + 4.0, r.position.y + r.size.y * i / 4.0), Vector2(r.end.x - 4.0, r.position.y + r.size.y * i / 4.0), App.color("button"), 1.0)
			var p := r.position + Vector2(clampf(_shown(), 0.0, 1.0), 1.0 - clampf(_shown(1), 0.0, 1.0)) * r.size
			Draw.disc(self, p.clamp(r.position + Vector2(9, 9), r.end - Vector2(9, 9)), 11.0 * z, Color(tint, 0.35))
			Draw.disc(self, p.clamp(r.position + Vector2(9, 9), r.end - Vector2(9, 9)), 6.0 * z, tint)
		"bubble":
			var rad := minf(r.size.x, r.size.y) * 0.44
			Draw.disc(self, c, rad, App.color("screen_bg"))
			draw_arc(c, rad * 0.35, 0, TAU, 24, App.color("button").lightened(0.2), 1.5, true)
			var p := Vector2(clampf(_shown(), -1.0, 1.0), -clampf(_shown(1), -1.0, 1.0)).limit_length(1.0) * (rad - 9.0 * z)
			Draw.disc(self, c + p, 8.0 * z, tint)
			Draw.disc(self, c + p + Vector2(-2.5, -2.5) * z, 2.4 * z, Color(1, 1, 1, 0.7))
		"die": _die(c, tint)
		"note":
			_box(Rect2(r.position + Vector2(1, 12) * z, Vector2(r.size.x - 2.0 * z, 40.0 * z)))
			var n := roundi(_shown())
			if n > 0:
				Draw.fit(self, Vector2(c.x, r.position.y + 38.0 * z), Theory.note_name(n), roundi(16.0 * z), tint, r.size.x - 6.0 * z)
		"chord":
			_box(r.grow(-2.0 * z))
			var n := roundi(_shown())
			if n > 0:
				var scale := Theory.chord_scale(String(App.song["scale"]))
				var ns := Theory.diatonic_chord(n, int(App.song["key"]), scale, 3)
				var chord := Theory.detect_chord(Array(ns))
				Draw.fit(self, c + Vector2(0, -2.0 * z), String(chord.get("name", "")), roundi(18.0 * z), tint, r.size.x - 12.0 * z)
				var names: PackedStringArray = []
				for q in ns:
					names.append(Theory.name_in_chord(int(q), chord, false))
				Draw.fit(self, c + Vector2(0, 18.0 * z), " ".join(names), roundi(12.0 * z), dim, r.size.x - 12.0 * z)
		"ramp":
			_poly(PackedVector2Array([c + Vector2(-15, 8) * z, c + Vector2(-9, 8) * z, c + Vector2(7, -8) * z, c + Vector2(15, -8) * z]), tint, 2.6 * z)
		"line":
			var on := _light(0) > 0.5
			var y := c.y - (_k(0) - 0.5) * 24.0 * z
			var pts := PackedVector2Array()
			for i in 17:
				pts.append(c + Vector2(-15.0 + i * 1.9, -sin(TAU * i / 16.0) * 11.0) * z)
			_poly(pts, dim, 2.0 * z)
			draw_line(Vector2(c.x - 17.0 * z, y), Vector2(c.x + 17.0 * z, y), tint if on else App.color("label"), 2.0 * z, true)
		"points":
			var ways := 2 + clampi(int(_k(0) * 3.0), 0, 2)
			var at := clampi(int(_shown()), 0, ways - 1)
			var end := c + Vector2(26, 0) * z
			for i in ways:
				var p := c + Vector2(-22, (i - (ways - 1) * 0.5) * 11.0) * z
				draw_line(p, end, tint if i == at else App.color("panel_lo"), (3.2 if i == at else 2.0) * z, true)
				Draw.disc(self, p, 3.4 * z, tint if i == at else dim)
			Draw.disc(self, end, 4.5 * z, tint)
		"fading":
			var v := 1.0
			for i in 5:
				var h := 26.0 * v * z
				draw_line(Vector2(r.position.x + (7.0 + i * 7.5) * z, c.y - h * 0.5), Vector2(r.position.x + (7.0 + i * 7.5) * z, c.y + h * 0.5), Color(tint, 0.35 + 0.65 * v), 3.0 * z, true)
				v *= 0.3 + 0.68 * _k(1)
		"hall":
			for i in 4:
				var s := Vector2(r.size.x * 0.46, r.size.y * 0.46) * pow(0.62, i)
				draw_rect(Rect2(c - s, s * 2.0), Color(tint, 0.35 + 0.15 * i), false, 1.6 * z)
			for d: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				draw_line(c + d * Vector2(r.size.x, r.size.y) * 0.46, c + d * Vector2(r.size.x, r.size.y) * 0.11, Color(tint, 0.35), 1.2, true)
		"crowd":
			for w in 3:
				var pts := PackedVector2Array()
				for i in 25:
					var t := i / 24.0
					pts.append(Vector2(r.position.x + 5.0 * z + t * (r.size.x - 10.0 * z), c.y - sin(TAU * 1.5 * t + w * 0.55) * (9.0 - w) * z))
				_poly(pts, Color(tint, 0.9 - 0.28 * w), 2.0 * z)
		"crumbs":
			var rng := RandomNumberGenerator.new()
			rng.seed = 11 + int(_light(0) * 14.0)
			for i in 16:
				Draw.disc(self, r.position + Vector2(rng.randf_range(0.05, 0.95), rng.randf_range(0.1, 0.9)) * r.size, rng.randf_range(1.4, 3.6) * z, Color(tint, rng.randf_range(0.35, 0.95)))
		"join":
			for i in 4:
				var a := Vector2(r.position.x + r.size.x * (i + 0.5) / 3.45, r.position.y - 4.0 * z)
				draw_line(a, Vector2(a.x, r.position.y + 8.0 * z), Color(tint, 0.55), 2.0 * z, true)
			draw_line(Vector2(r.position.x + r.size.x * 0.5 / 3.45, r.position.y + 8.0 * z), Vector2(r.end.x + 8.0 * z, r.position.y + 8.0 * z), Color(tint, 0.55), 2.0 * z, true)
		"scope": _scope(r)
		"formula":
			_box(r)
			var text := String(m.get("text", ""))
			draw_multiline_string(ThemeDB.fallback_font, r.position + Vector2(6, 14) * z, text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 12.0 * z, roundi(11.0 * z), 3, App.color("screen_b"))
		"verdict":
			var wrong: String = Formula.compile(String(m.get("text", "")))["error"]
			draw_multiline_string(ThemeDB.fallback_font, r.position + Vector2(2, 15) * z, "tap the formula to change it" if wrong == "" else wrong, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 4.0 * z, roundi(11.0 * z), 2, dim if wrong == "" else App.color("hint"))


func _bars(r: Rect2, tint: Color) -> void:
	_box(r)
	var d: Array = m["d"]
	var long := 1 + clampi(int(_k(0) * 8.0), 0, 7)
	var at := int(_shown())
	var w := r.size.x / 8.0
	var top := r.position.y + 4.0 * z
	var bottom := r.position.y + r.size.y * 0.8
	for i in 8:
		var x := r.position.x + i * w
		var on := float(d[8 + i]) > 0.5
		var used := i < long
		var col := tint if on else App.color("label_dim")
		if not used:
			col = Color(App.color("label_dim"), 0.25)
		if i == at and used:
			Draw.box(self, Rect2(x + 1.5 * z, top - 2.0 * z, w - 3.0 * z, r.end.y - top), App.color("button"), 5.0 * z)
		Draw.box(self, Rect2(x + 5.0 * z, top, w - 10.0 * z, bottom - top), App.color("panel_lo"), 4.0 * z)
		var h := (bottom - top - 8.0 * z) * float(d[i])
		Draw.box(self, Rect2(x + 5.0 * z, bottom - h - 8.0 * z, w - 10.0 * z, h + 8.0 * z), Color(col, 0.5 if used else 0.2), 4.0 * z)
		Draw.box(self, Rect2(x + 3.5 * z, bottom - h - 8.0 * z, w - 7.0 * z, 8.0 * z), col.lightened(0.25) if i == at else col, 4.0 * z)
		var lamp := Vector2(x + w * 0.5, (bottom + r.end.y) * 0.5 + 1.0 * z)
		Draw.disc(self, lamp, 7.0 * z, App.color("panel_lo"))
		Draw.disc(self, lamp, 5.0 * z, (App.color("label") if i == at else col) if on else App.color("button").darkened(0.2))


func _ring(r: Rect2, tint: Color) -> void:
	var c := r.get_center()
	var of := 1 + clampi(int(_k(1) * 16.0), 0, 15)
	var hits := mini(roundi(_k(0) * 16.0), of)
	var turn := clampi(int(_k(2) * 16.0), 0, 15)
	var at := int(_shown())
	var rad := minf(r.size.x, r.size.y) * 0.5 - 7.0 * z
	draw_arc(c, rad, 0, TAU, 40, App.color("panel_lo"), 2.0 * z, true)
	for i in of:
		var a := TAU * i / of - PI * 0.5
		var hit := ((i + turn) % of * hits) % of < hits
		var p := c + Vector2(cos(a), sin(a)) * rad
		Draw.disc(self, p, (6.0 if hit else 3.5) * z, tint if hit else App.color("button").lightened(0.25))
		if i == at:
			draw_arc(p, 8.5 * z, 0, TAU, 18, App.color("label"), 2.0 * z, true)
	Draw.label(self, c + Vector2(0, 5.0 * z), "%d : %d" % [hits, of], roundi(13.0 * z), App.color("label"), 1)


func _which() -> String:
	var s := clampi(int(_k(0) * 8.0), 0, 7)
	var d: PackedFloat32Array = App.samples.get(s, PackedFloat32Array())
	return "%d %d" % [s, d.size()]


func _draw_take(r: Rect2, tint: Color) -> void:
	_box(r)
	if _take_of != _which():
		_take_of = _which()
		var d: PackedFloat32Array = App.engine.slot_sample(clampi(int(_k(0) * 8.0), 0, 7)) if App.engine.FULL else PackedFloat32Array()
		_take = PackedFloat32Array()
		for i in 40 if d.size() > 400 else 0:
			var pk := 0.0
			@warning_ignore("integer_division")
			var from := i * d.size() / 40
			@warning_ignore("integer_division")
			var step := maxi(d.size() / 40 / 24, 1)
			for q in 24:
				pk = maxf(pk, absf(d[mini(from + q * step, d.size() - 1)]))
			_take.append(pk)
	var c := r.get_center()
	if _take.is_empty():
		Draw.fit(self, c + Vector2(0, 4.0 * z), "nothing recorded", roundi(11.0 * z), App.color("label_dim"), r.size.x - 8.0 * z)
		return
	var start := _k(1)
	var end := minf(start + maxf(0.01, _k(2) * _k(2)), 1.0)
	for i in _take.size():
		var x := r.position.x + 4.0 * z + (r.size.x - 8.0 * z) * i / _take.size()
		var h := maxf(_take[i] * (r.size.y - 8.0 * z), 1.5)
		var within := (i + 0.5) / 40.0 >= start and (i + 0.5) / 40.0 <= end
		draw_rect(Rect2(x, c.y - h * 0.5, 1.6 * z, h), tint if within else App.color("button"))


func _hill(r: Rect2, tint: Color) -> void:
	_box(r)
	var x0 := r.position.x + 6.0 * z
	var y0 := r.end.y - 7.0 * z
	var w := r.size.x - 12.0 * z
	var h := r.size.y - 16.0 * z
	# the four parts get room as their knobs say; with nothing but a cable in Hit there are only two
	var struck: bool = Wall.cable_into(App.wall.now(), m["id"], "gate").is_empty() and not Wall.cable_into(App.wall.now(), m["id"], "hit").is_empty()
	var a := 0.06 + 0.26 * _k(0)
	var d := (0.1 + 0.58 * _k(1)) if struck else (0.08 + 0.26 * _k(1))
	var rel := 0.0 if struck else 0.06 + 0.28 * _k(3)
	var s := 1.0 - a - d - rel
	var sus := 0.0 if struck else _k(2)
	var pts := PackedVector2Array([Vector2(x0, y0)])
	for i in range(1, 7):
		pts.append(Vector2(x0 + w * a * i / 6.0, y0 - h * (1.3 - 1.3 * exp(-1.466 * i / 6.0))))
	for i in range(1, 9):
		pts.append(Vector2(x0 + w * (a + d * i / 8.0), y0 - h * (sus + (1.0 - sus) * exp(-4.5 * i / 8.0))))
	pts.append(Vector2(x0 + w * (a + d + s), y0 - h * (sus + (1.0 - sus) * 0.011)))
	for i in range(1, 9):
		pts.append(Vector2(x0 + w * (a + d + s + rel * i / 8.0), y0 - h * sus * exp(-4.5 * i / 8.0)))
	_poly(pts, tint, 2.4 * z)
	var v := _shown()
	var stage := int(_shown(1))
	if v > 0.01 and stage > 0:
		var x := x0
		match stage:
			1: x = x0 + w * a * clampf(-log(1.0 - v / 1.3) / 1.466, 0.0, 1.0)
			2: x = x0 + w * (a + d * clampf(-log(maxf((v - sus) / maxf(1.0 - sus, 0.001), 0.0001)) / 4.5, 0.0, 1.0 + s / maxf(d, 0.01) * 0.5))
			_: x = x0 + w * (a + d + s + rel * clampf(-log(maxf(v / maxf(sus, 0.001), 0.0001)) / 4.5, 0.0, 1.0))
		Draw.disc(self, Vector2(x, y0 - h * v), 5.0 * z, App.color("label"))


func _die(c: Vector2, tint: Color) -> void:
	var s := 15.0 * z
	Draw.box(self, Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), App.color("label"), 6.0 * z)
	var range_now := maxf(_k(0), 0.001)
	var n := clampi(int((_shown(1) / range_now * 0.5 + 0.5) * 6.0), 0, 5) + 1
	var at: Array = {1: [[0, 0]], 2: [[-1, -1], [1, 1]], 3: [[-1, -1], [0, 0], [1, 1]], 4: [[-1, -1], [1, -1], [-1, 1], [1, 1]],
		5: [[-1, -1], [1, -1], [0, 0], [-1, 1], [1, 1]], 6: [[-1, -1], [1, -1], [-1, 0], [1, 0], [-1, 1], [1, 1]]}[n]
	for p: Array in at:
		Draw.disc(self, c + Vector2(p[0], p[1]) * s * 0.52, 3.0 * z, tint.darkened(0.35))


func _scope(r: Rect2) -> void:
	_box(r)
	var c := r.get_center()
	draw_line(Vector2(r.position.x + 4.0, c.y), Vector2(r.end.x - 4.0, c.y), App.color("button"), 1.0)
	if _wave.size() < 385:
		return
	var n := 96
	var w := r.size.x - 8.0 * z
	var h := r.size.y * 0.5 - 8.0 * z
	var upto := n if _wave[384] < 0.0 else int(_wave[384])
	for s in 2:
		if Wall.cable_into(App.wall.now(), m["id"], ["one", "two"][s]).is_empty():
			continue
		var col: Color = [App.color("screen_a"), App.color("screen_d")][s]
		var pts := PackedVector2Array()
		var back := PackedVector2Array()
		var thick := 0.0
		for i in upto:
			var lo := clampf(_wave[4 * i + 2 * s], -1.25, 1.25)
			var hi := clampf(_wave[4 * i + 2 * s + 1], -1.25, 1.25)
			var x := r.position.x + 4.0 * z + w * i / (n - 1)
			pts.append(Vector2(x, c.y - h * hi * 0.8))
			back.append(Vector2(x, c.y - h * lo * 0.8))
			thick = maxf(thick, hi - lo)
		if pts.size() < 2:
			continue
		_poly(pts, col, 2.0 * z)
		if thick > 0.06:                           # too fast for this width: a band, from the lowest to the highest
			_poly(back, col, 2.0 * z)
			for i in range(0, pts.size(), 2):
				draw_line(pts[i], back[i], Color(col, 0.35), 2.5 * z)
