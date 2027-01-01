extends "res://ui/widgets.gd".Widget
## The big grid's third face: the movements of one note track, drawn as lines.
## On the left the knobs that move, on the right one bar of the chosen line, to
## be drawn with a finger. The others shine through.

signal want_knob                     # the + was tapped

const W = preload("res://ui/widgets.gd")
const Cfg = preload("res://core/config.gd")
const Moves = preload("res://core/moves.gd")
const Patterns = preload("res://core/patterns.gd")
const Draw = preload("res://ui/draw.gd")

## The knob whose line is being drawn, as an index into Moves.KEYS, or -1.
var knob := -1
var playhead := -1
var _held: Dictionary = {}           # finger -> [step, value] where it was last


func _init() -> void:
	super()
	hint_name = "lines"


func _track() -> int:
	return int(App.song["lane"])


## The knobs of this track that move, in the order of the knobs.
func list() -> Array:
	var out: Array = []
	for id in Moves.KEYS.size():
		if Moves.has(App.cur_pattern(), _track(), id):
			out.append(id)
	return out


## Make sure the chosen line is one that exists.
func settle() -> void:
	var all := list()
	if not all.has(knob):
		knob = all[0] if not all.is_empty() else -1


## Go to a bar in which the chosen line has something to show.
func find_bar() -> void:
	settle()
	if knob < 0:
		return
	var line := Moves.points(App.cur_pattern(), _track(), knob)
	var n := Cfg.STEPS * Moves.RES
	if Moves.is_blank(line.slice(App.bar * n, (App.bar + 1) * n)):
		for b in Patterns.bars(App.cur_pattern()):
			if not Moves.is_blank(line.slice(b * n, (b + 1) * n)):
				App.set_bar(b)
				return


func _side() -> float:
	return clampf(size.x * 0.145, 92.0, 150.0)


func _row_h() -> float:
	return clampf(size.y / (list().size() + 1), 20.0, 42.0)


func _step_at(x: float) -> float:
	return App.bar * Cfg.STEPS + clampf((x - _side()) / (size.x - _side()), 0.0, 0.9999) * Cfg.STEPS


func _value_at(y: float) -> float:
	return clampf(1.0 - (y - 8.0) / (size.y - 16.0), 0.0, 1.0)


func _y(v: float) -> float:
	return 8.0 + (1.0 - v) * (size.y - 16.0)


func set_playhead(p: int) -> void:
	if p != playhead:
		playhead = p
		queue_redraw()


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if phase == W.DOWN:
		App.buzz(0.3)
		if pos.x < _side():
			var all := list()
			var i := int(pos.y / _row_h())
			if i < all.size():
				knob = all[i]
				queue_redraw()
			elif i == all.size():
				want_knob.emit()
			return
		if knob < 0:
			want_knob.emit()
			return
		App.remember_pattern(true)
		_held[id] = [_step_at(pos.x), _value_at(pos.y)]
		_draw_to(id, pos)
	elif phase == W.MOVE and _held.has(id):
		_draw_to(id, pos)
	elif phase == W.UP:
		_held.erase(id)
		queue_redraw()


func _draw_to(id: int, pos: Vector2) -> void:
	var line := Moves.points(App.cur_pattern(), _track(), knob, true)
	if line.is_empty():
		return
	var was: Array = _held[id]
	var at := _step_at(pos.x)
	var v := _value_at(pos.y)
	if at >= float(was[0]):
		Moves.write(line, was[0], at, was[1], v)
	else:
		Moves.write(line, at, was[0], v, was[1])
	_held[id] = [at, v]
	App.send_moves(_track())
	queue_redraw()


func _process(_dt: float) -> void:
	if visible and (hinted() or (App.hint.get("controls", []) as Array).has("moves_add")):
		queue_redraw()                       # the ring around it breathes


func _draw() -> void:
	settle()
	var side := _side()
	var pat := App.cur_pattern()
	var ink := App.color("label")
	var dim := App.color("label_dim")
	var tint := App.color(["screen_a", "screen_d", "screen_c", "screen_b"][_track()])
	Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel_lo"), 10.0)
	# the knobs
	var all := list()
	var rh := _row_h()
	for i in all.size() + 1:
		var r := Rect2(3.0, 2.0 + i * rh, side - 6.0, rh - 3.0)
		var plus: bool = i == all.size()
		var on: bool = not plus and all[i] == knob
		Draw.box(self, r, tint if on else App.color("button"), 7.0)
		var word: String = "+ KNOB" if plus else App.move_name(_track(), all[i]).to_upper()
		if on and not _held.is_empty():          # where the finger is, in percent
			word += "  %d" % roundi(float(_held.values()[-1][1]) * 100.0)
		Draw.fit(self, Vector2(r.get_center().x, r.get_center().y + 4.5), word, 12, App.color("panel_lo") if on else ink, r.size.x - 8.0)
		if plus and (App.hint.get("controls", []) as Array).has("moves_add"):
			draw_hint(r, 7.0)
	# the squares behind; a track with a length of its own ends earlier
	var cw := (size.x - side) / Cfg.STEPS
	var length: int = App.track_steps(_track())
	for s in Cfg.STEPS:
		@warning_ignore("integer_division")
		var base := App.color("button") if (s / 4) % 2 == 0 else App.color("button").lightened(0.06)
		if App.bar * Cfg.STEPS + s >= length:
			base = App.color("panel_lo").lightened(0.03)
		elif s == playhead:
			base = base.lightened(0.25)
		if all.is_empty():
			base = base.lerp(App.color("panel_lo"), 0.65)
		draw_rect(Rect2(side + s * cw + 1.0, 4.0, cw - 2.0, size.y - 8.0), base)
	if all.is_empty():
		Draw.label(self, Vector2(side + (size.x - side) * 0.5, size.y * 0.5 - 6.0), "Nothing moves by itself yet.", 16, ink, 1)
		Draw.fit(self, Vector2(side + (size.x - side) * 0.5, size.y * 0.5 + 16.0), "Tap + KNOB and draw. Or press CATCH and PLAY, and turn a knob of the sound.", 13, ink, size.x - side - 30.0)
		return
	for id: int in all:
		if id != knob:
			_curve(Moves.points(pat, _track(), id), Color(ink, 0.28), 1.5, false)
	# where the knob stands when nothing moves it
	var home := _y(App.knob_home(_track(), knob))
	for s in Cfg.STEPS * 2:
		draw_line(Vector2(side + s * cw * 0.5 + 2.0, home), Vector2(side + (s + 0.5) * cw * 0.5 + 2.0, home), Color(dim, 0.8), 1.0)
	_curve(Moves.points(pat, _track(), knob), tint, 3.5, true)
	if hinted():
		draw_hint(Rect2(side, 2.0, size.x - side - 2.0, size.y - 4.0), 8.0)


## One bar of a line. Where nothing was drawn the knob stays at home.
func _curve(line: Array, color: Color, width: float, filled: bool) -> void:
	if line.is_empty():
		return
	var side := _side()
	var w := size.x - side
	var pts := PackedVector2Array()
	var n := Cfg.STEPS * Moves.RES
	for i in n + 1:
		var at := App.bar * Cfg.STEPS + i / float(Moves.RES)
		var v := Moves.value(line, at) if i < n else -2.0
		if i == n and pts.size() > 0:                   # up to the edge of the bar
			v = float(line[(App.bar * n + n - 1) % line.size()]) / Moves.FULL_SCALE
		if v >= 0.0:
			pts.append(Vector2(side + w * i / n, _y(v)))
		if v < 0.0 or i == n:
			if pts.size() > 1:
				if filled:
					var area := pts.duplicate()
					area.append(Vector2(pts[-1].x, size.y - 4.0))
					area.append(Vector2(pts[0].x, size.y - 4.0))
					draw_colored_polygon(area, Color(color, 0.22))
				draw_polyline(pts, color, width, true)
			elif pts.size() == 1:
				Draw.disc(self, pts[0], width, color)
			pts = PackedVector2Array()
