extends "res://ui/widgets.gd".Widget
## The mixer: a fader for each live part and for each track of the tape. Drag
## up and down for the level, tap the name to mute.

const W = preload("res://ui/widgets.gd")
const Cfg = preload("res://core/config.gd")
const Chain = preload("res://core/chain.gd")
const Song = preload("res://core/song.gd")
const Moves = preload("res://core/moves.gd")
const Draw = preload("res://ui/draw.gd")

const NAME_H := 26.0
const LIVE := 9                         # how many of the faders belong to live parts (Chain.PARTS)

var _held: Dictionary = {}
var _meter := PackedFloat32Array()
var _moved: Array[float] = [-1.0, -1.0, -1.0, -1.0]      # where the pattern has moved the faders of A to D


func _init() -> void:
	super()
	hint_name = "faders"
	_meter.resize(Chain.PARTS.size() + Cfg.TRACKS)


func _count() -> int:
	return Chain.PARTS.size() + Cfg.TRACKS if App.engine.FULL else Cfg.TRACKS


func _index(i: int) -> int:                     # without the fast engine only the tape has faders
	return i if App.engine.FULL else i + Chain.PARTS.size()


func _level(i: int) -> float:
	if i >= 1 and i <= 4 and _moved[i - 1] >= 0.0:
		return _moved[i - 1]
	return float(App.song["parts"][Chain.PARTS[i]]["level"]) if i < LIVE else float(App.song["levels"][i - LIVE])


func _muted(i: int) -> bool:
	return int(App.song["parts"][Chain.PARTS[i]]["mute"]) != 0 if i < LIVE else int(App.song["mutes"][i - LIVE]) != 0


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if phase == W.DOWN:
		var i := _index(clampi(int(pos.x / (size.x / _count())), 0, _count() - 1))
		App.buzz(0.3)
		if i < LIVE:
			App.select_part(i)
		else:
			App.set_track(i - LIVE)
		if pos.y < NAME_H + 4.0:
			if i < LIVE:
				App.toggle_part_mute(i)
			else:
				App.toggle_mute(i - LIVE)
			return
		_held[id] = [i, pos.y, _level(i)]
		if i >= 1 and i <= 4:                    # CATCH writes down what a fader does, too
			App.grab_move(i - 1, Moves.PART)
	elif phase == W.MOVE and _held.has(id):
		var h: Array = _held[id]
		var v := clampf(float(h[2]) + (float(h[1]) - pos.y) / (size.y - NAME_H - 10.0), 0.0, 1.0)
		if int(h[0]) < LIVE:
			App.set_part_level(int(h[0]), v)
		else:
			App.song["levels"][int(h[0]) - LIVE] = v
			App.apply_mix()
			App.changed.emit("mix")
		App.changed.emit("knobs")
	elif phase == W.UP and _held.has(id):
		var i := int(_held[id][0])
		_held.erase(id)
		if i >= 1 and i <= 4:
			App.release_move(i - 1, Moves.PART)
	queue_redraw()


func _process(_dt: float) -> void:
	if not visible:
		return
	var moved := hinted() or not (App.hint.get("controls", []) as Array).is_empty()
	var alive: bool = App.engine.FULL and App.engine.playing and Moves.any(App.cur_pattern())
	for t in 4:
		var v := -1.0
		if alive and not Moves.lane(App.cur_pattern(), t).is_empty() and not App.hand_on(t, Moves.PART):
			v = App.engine.moving(t)[Moves.PART]
		if absf(v - _moved[t]) > 0.002:
			_moved[t] = v
			moved = true
	for i in _meter.size():
		var now := 0.0
		if i < LIVE:
			now = App.engine.part_peak[i]
			App.engine.part_peak[i] = 0.0
		else:
			now = App.engine.tape_peak[i - LIVE]
			App.engine.tape_peak[i - LIVE] = 0.0
		var shown := maxf(minf(sqrt(now), 1.0), _meter[i] * 0.9)
		if absf(shown - _meter[i]) > 0.003:
			moved = true
		_meter[i] = shown if shown > 0.004 else 0.0
	if moved:
		queue_redraw()


func _draw() -> void:
	var n := _count()
	var cw := size.x / n
	var hints: Array = App.hint.get("controls", [])
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel_lo"), 10.0)
	for q in n:
		var i := _index(q)
		var x := q * cw
		var part := i < LIVE
		var chosen: bool = (part and App.sel_part == i and App.page_name() in ["PART", "PUMP"]) or (not part and int(App.song["track"]) == i - LIVE and not App.page_name() in ["PART", "PUMP"])
		var tint := App.color(["screen_c", "screen_a", "screen_d", "screen_c", "screen_b", "screen_b", "screen_b", "screen_a", "label"][i]) if part else App.color("screen_dim").lightened(0.2)
		var muted := _muted(i)
		var name: String = Chain.PART_NAMES[i] if part else "TAPE %d" % (i - LIVE + 1)
		var box := Rect2(x + 3.0, 4.0, cw - 6.0, NAME_H - 4.0)
		Draw.box(self, box, App.color("button").darkened(0.3) if muted else tint, 6.0)
		Draw.fit(self, box.get_center() + Vector2(0, 4.0), name, 11, App.color("label_dim") if muted else App.ink(App.color("button_text_on"), tint), cw - 10.0)
		var top := NAME_H + 10.0
		var bottom := size.y - 10.0
		var mid := x + cw * 0.5
		var room := bottom - top
		draw_rect(Rect2(mid - 4.0, top, 8.0, room), App.color("body"))
		draw_rect(Rect2(mid - 4.0, bottom - room * _meter[i], 8.0, room * _meter[i]), tint.darkened(0.5 if muted else 0.1))
		var y := bottom - room * _level(i)
		var knob := Rect2(mid - minf(cw * 0.32, 22.0), y - 7.0, minf(cw * 0.64, 44.0), 14.0)
		Draw.box(self, Rect2(knob.position + Vector2(0, 2), knob.size), App.color("panel_lo"), 5.0)
		Draw.box(self, knob, App.color("label") if chosen else App.color("label_dim"), 5.0)
		draw_line(Vector2(knob.position.x + 4.0, y), Vector2(knob.end.x - 4.0, y), App.color("panel_lo"), 2.0)
		if part and hints.has("part_" + Chain.PARTS[i]):
			Draw.box(self, box.grow(2.0), Color.TRANSPARENT, 7.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))
		if q == LIVE:
			draw_line(Vector2(x, 6.0), Vector2(x, size.y - 6.0), App.color("edge"), 2.0)
	if hinted():
		draw_hint(Rect2(Vector2.ZERO, size), 10.0)
