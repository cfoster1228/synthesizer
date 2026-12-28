extends "res://ui/widgets.gd".Widget
## A whole song at a glance. Time runs from left to right, every layer has a
## row, and a row is colored in the bars where its layer plays. A line follows
## the music. It takes the place of the keys while a lesson is about the shape
## of a song (App.song_map, see core/songs.gd).
##
## Tap a section to jump there, or a layer's name to mute it. On an empty map
## (kind "build") tapping a square switches a layer on for those bars. A chart
## has the same rows but no line; tapping a name plays that example.

signal section_hit(index: int)
signal row_hit(index: int)
signal cell_hit(row: int, column: int, on: int)
signal flip_hit(dir: int)
signal copy_hit

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const Cfg = preload("res://core/config.gd")
const Songs = preload("res://core/songs.gd")
const COLORS: PackedStringArray = ["screen_a", "screen_b", "screen_c", "screen_d"]

var _z := 1.0                   # everything grows a little on a big screen
var _side := 90.0               # room for the names of the layers
var _top := 0.0                 # the line with the arrows, if there is one
var _head := 28.0               # the names of the sections
var _foot := 17.0               # minutes and seconds
var _paint: Dictionary = {}     # finger -> the value it is painting
var _seen := -99.0
var _sig := ""


func _init() -> void:
	super()
	hint_name = "map"


func _text_w(s: String, fs: int) -> float:
	return ThemeDB.fallback_font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _measure() -> void:
	var m: Dictionary = App.song_map
	_z = clampf(size.y / 172.0, 0.9, 1.45)
	_side = 60.0
	for r: Dictionary in m.get("rows", []):
		_side = maxf(_side, _text_w(r["name"], int(12 * _z)) + 26.0 * _z)
	_top = 34.0 * _z if m.has("list") else 0.0
	_head = 0.0 if m["kind"] == "chart" else 26.0 * _z
	_foot = 0.0 if m["kind"] == "build" else 18.0 * _z      # its squares need the room more than the clock does


func _x(bar: float) -> float:
	var m: Dictionary = App.song_map
	return _side + (size.x - _side - 8.0) * (bar - float(m.get("from", 0.0))) / Songs.length(m)


func _bar_at(x: float) -> float:
	return (x - _side) / (size.x - _side - 8.0) * Songs.length(App.song_map)


## The section under a finger. One that is too narrow to hit gets some of its
## neighbors' room.
func _section_near(x: float) -> int:
	var from := 0.0
	var found := Songs.section_at(App.song_map, maxf(_bar_at(x), 0.0))
	var best := 14.0
	for i in (App.song_map["sections"] as Array).size():
		var n := float(App.song_map["sections"][i][1])
		var off := absf(x - _x(from + n * 0.5))
		if _x(from + n) - _x(from) < 24.0 and off < best:
			best = off
			found = i
		from += n
	return found


func _row_h() -> float:
	return (size.y - _top - _head - _foot - 4.0) / maxi((App.song_map["rows"] as Array).size(), 1)


## The two arrows on the line above the map.
func _arrows() -> Array:
	var h := _top - 5.0
	return [Rect2(size.x - 112.0 * _z, 0, 50.0 * _z, h), Rect2(size.x - 58.0 * _z, 0, 50.0 * _z, h)]


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if App.song_map.is_empty():
		return
	_measure()
	if phase == W.UP:
		_paint.erase(id)
		return
	var row := int((pos.y - _top - _head) / _row_h()) if pos.y > _top + _head else -1
	var rows: Array = App.song_map["rows"]
	if App.song_map["kind"] == "build" and pos.x > _side and row >= 0 and row < rows.size():
		var column := Songs.section_at(App.song_map, clampf(_bar_at(pos.x), 0.0, Songs.length(App.song_map) - 0.01))
		if phase == W.DOWN:
			_paint[id] = 1 - int(rows[row]["on"][column])
			App.buzz(0.3)
		if _paint.has(id) and int(rows[row]["on"][column]) != int(_paint[id]):
			cell_hit.emit(row, column, int(_paint[id]))
		return
	if phase != W.DOWN:
		return
	if pos.y < _top:
		for i in 2:
			if (_arrows()[i] as Rect2).grow(4.0).has_point(pos):
				App.buzz(0.25)
				flip_hit.emit(-1 if i == 0 else 1)
				break
		return
	App.buzz(0.25)
	if App.song_map["kind"] == "build" and row < 0 and pos.x < _side:
		copy_hit.emit()
	elif row >= 0 and row < rows.size() and (pos.x < _side or App.song_map["kind"] == "chart"):
		row_hit.emit(row)
	elif App.song_map["kind"] != "chart" and pos.x >= _side:
		var i := _section_near(pos.x)
		if i >= 0:
			section_hit.emit(i)


func _process(_dt: float) -> void:
	if not visible or App.song_map.is_empty():
		return
	# only when something on it has moved
	var bar: float = App.map_bar()
	var step := Songs.length(App.song_map) / maxf(size.x, 1.0)
	var sig := "%s%s%s%d%d%s" % [App.song["mutes"], App.song["levels"], App.engine.loop_on, int(App.engine.loop_a), int(App.engine.loop_b), App.engine.playing]
	if absf(bar - _seen) >= step or sig != _sig or App.song_map.has("mark") or hinted():
		_seen = bar
		_sig = sig
		queue_redraw()


func _label(pos: Vector2, s: String, fs: int, color: Color, align: int = 0) -> void:
	Draw.label(self, pos, s, fs, color, align)


func _draw() -> void:
	var m: Dictionary = App.song_map
	if m.is_empty():
		return
	_measure()
	var ink := App.color("label")
	var dim := App.color("label_dim")
	var dark := App.color("panel_lo")
	Draw.box(self, Rect2(Vector2.ZERO, size), dark, 10.0)
	var bar: float = App.map_bar()
	var chart: bool = m["kind"] == "chart"
	var fs := int(12 * _z)
	var small := int(11 * _z)
	var y0 := _top + _head
	var rh := _row_h()
	var rows: Array = m["rows"]
	var bottom := y0 + rh * rows.size()

	if m.has("list"):
		_draw_line(m, ink, dim)
	if m["kind"] == "build":
		var r := Rect2(3.0, 3.0, _side - 9.0, _head - 6.0)
		Draw.box(self, r, App.color("button_on"), 5.0)
		_label(Vector2(r.get_center().x, r.get_center().y + small * 0.36), "COPY", small, App.color("button_text_on"), 1)
	# sections
	var from := 0.0
	var now := Songs.section_at(m, bar) if App.engine.playing or bar > 0.0 else -1
	for i in (m.get("sections", []) as Array).size():
		var s: Array = m["sections"][i]
		var r := Rect2(_x(from) + 1.0, _top + 3.0, _x(from + float(s[1])) - _x(from) - 2.0, _head - 6.0)
		var lit: bool = i == now
		Draw.box(self, r, App.color("button_on") if lit else App.color("button"), 5.0)
		var fg := App.color("button_text_on") if lit else App.color("button_text")
		var base := r.position.y + r.size.y * 0.5 + fs * 0.36
		var count := "%d" % roundi(float(s[1]))
		var long := "%s  %s bars" % [s[0], count]
		if m["kind"] == "build":
			long = String(s[0])
		if _text_w(long, fs) < r.size.x - 8.0:
			_label(Vector2(r.get_center().x, base), long, fs, fg, 1)
		elif _text_w("%s %s" % [s[0], count], small) < r.size.x - 6.0:
			_label(Vector2(r.get_center().x, base), "%s %s" % [s[0], count], small, fg, 1)
		elif _text_w(s[0], small) < r.size.x - 2.0:
			_label(Vector2(r.get_center().x, base), s[0], small, fg, 1)
		elif _text_w(count, small) < r.size.x - 3.0:
			_label(Vector2(r.get_center().x, base), count, small, fg, 1)
		if i > 0:
			draw_line(Vector2(_x(from), y0), Vector2(_x(from), bottom), Color(dim, 0.35), 1.0)
		from += float(s[1])
	# a scale instead of sections
	for t: Array in m.get("ticks", []):
		var x := _x(float(t[0]))
		draw_line(Vector2(x, y0 + 2.0), Vector2(x, bottom), Color(dim, 0.25), 1.0)
		_label(Vector2(x, bottom + _foot * 0.5 + small * 0.4), t[1], small, dim, 1)
	# layers
	for i in rows.size():
		var row: Dictionary = rows[i]
		var y := y0 + rh * i
		var tint := App.color(COLORS[int(row.get("color", i)) % 4])
		var muted: bool = not chart and i < 4 and (int(App.song["mutes"][i]) != 0 or float(App.song["levels"][i]) < 0.02)
		var on: bool = (int(m.get("playing", -1)) == i) if chart else (App.engine.playing and not muted and Songs.sounding(row, bar))
		var name_box := Rect2(3.0, y + 2.0, _side - 9.0, rh - 4.0)
		Draw.box(self, name_box, tint if on else App.color("button").darkened(0.15), 5.0)
		var base := y + rh * 0.5 + fs * 0.36
		_label(Vector2(12.0 * _z, base), row["name"], fs, dark if on else (dim if muted else ink))
		if muted:
			draw_line(Vector2(10.0 * _z, y + rh * 0.5), Vector2(14.0 * _z + _text_w(row["name"], fs), y + rh * 0.5), dim, 1.5)
		if not chart or i % 2 == 0:
			draw_rect(Rect2(_side, y + 2.0, size.x - _side - 8.0, rh - 4.0), Color(dim, 0.09))
		if m["kind"] == "build":
			_draw_cells(m, row, y, rh, tint, muted)
			continue
		for b: Array in row["blocks"]:
			var x := _x(float(b[0]))
			var box := Rect2(x + 0.5, y + 3.0, maxf(_x(float(b[0]) + float(b[1])) - x - 1.0, 1.5), rh - 6.0)
			var strength := float(b[3]) if b.size() > 3 else 1.0
			var c := Color(tint, strength * (0.25 if muted else 1.0))
			if box.size.x < 8.0:
				draw_rect(box, c)
			else:
				Draw.box(self, box, c, 4.0)
			var word := String(b[2]) if b.size() > 2 else ""
			if word != "" and _text_w(word, small) < box.size.x - 8.0 and rh > 14.0:
				_label(Vector2(box.position.x + 6.0, y + rh * 0.5 + small * 0.36), word, small, dark if strength > 0.7 and not muted else ink)
	if chart:
		if hinted():
			draw_hint(Rect2(Vector2.ZERO, Vector2(_side, bottom)), 10.0)
		return
	if m["kind"] != "build":
		_draw_time(m, bottom, small, dim)
	# what the loop leaves out steps back
	if m["kind"] != "real" and App.engine.loop_on:
		var a := _x(clampf(float(App.song["loop_start"]), 0.0, Songs.length(m)))
		var b := _x(clampf(float(App.song["loop_start"]) + float(App.song["loop_bars"]), 0.0, Songs.length(m)))
		for r: Rect2 in [Rect2(_side, y0, a - _side, bottom - y0), Rect2(b, y0, size.x - 8.0 - b, bottom - y0)]:
			if r.size.x > 0.5:
				draw_rect(r, Color(dark, 0.62))
		draw_line(Vector2(a, bottom + 1.5), Vector2(b, bottom + 1.5), App.color("screen_b"), 3.0)
	if m.has("mark"):
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var a := _x(float(m["mark"][0]))
		var r := Rect2(a, _top + 2.0, _x(float(m["mark"][0]) + float(m["mark"][1])) - a, bottom - _top - 2.0)
		Draw.box(self, r.grow(2.0), Color.TRANSPARENT, 7.0, 2.5, Color(App.color("hint"), 0.45 + 0.55 * pulse))
	# the line
	if bar >= 0.0 and bar <= Songs.length(m):
		var x := _x(bar)
		draw_line(Vector2(x, _top + 2.0), Vector2(x, bottom + 3.0), dark, 5.0)
		draw_line(Vector2(x, _top + 2.0), Vector2(x, bottom + 3.0), ink, 2.5)
		draw_colored_polygon(PackedVector2Array([Vector2(x - 6, _top), Vector2(x + 6, _top), Vector2(x, _top + 8)]), ink)
	if hinted():
		draw_hint(Rect2(Vector2(0, _top), size - Vector2(0, _top)), 10.0)


## Squares to switch on and off, one for each layer and column.
func _draw_cells(m: Dictionary, row: Dictionary, y: float, rh: float, tint: Color, muted: bool) -> void:
	var from := 0.0
	for j in (m["sections"] as Array).size():
		var n := float(m["sections"][j][1])
		var r := Rect2(_x(from) + 2.0, y + 3.0, _x(from + n) - _x(from) - 4.0, rh - 6.0)
		var on := int(row["on"][j]) != 0
		Draw.box(self, r, Color(tint, 0.3 if muted else 1.0) if on else App.color("button"), 5.0)
		from += n


func _draw_line(m: Dictionary, ink: Color, dim: Color) -> void:
	var fs := int(14 * _z)
	var small := int(12 * _z)
	var base := (_top - 5.0) * 0.5 + fs * 0.36
	var b := _arrows()
	var list: Array = m["list"]
	var place := "%d of %d" % [list.find(m["id"]) + 1, list.size()]
	_label(Vector2(10.0, base), place, small, dim)
	var x := 10.0 + _text_w("15 of 15", small) + 14.0
	Draw.fit(self, Vector2(x, base), "%s: %s" % [m["about"], m["title"]], fs, ink, (b[0] as Rect2).position.x - 12.0 - x, 0)
	for i in 2:
		var r: Rect2 = b[i]
		Draw.box(self, r, App.color("button"), 7.0)
		var c := r.get_center()
		var d := -1.0 if i == 0 else 1.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(-5 * d, -7) * _z, c + Vector2(-5 * d, 7) * _z, c + Vector2(7 * d, 0) * _z]), App.color("button_text"))


## Minutes and seconds along the bottom.
func _draw_time(m: Dictionary, bottom: float, fs: int, dim: Color) -> void:
	var bar_s := Songs.bar_samples(m) / Cfg.SR
	var total := Songs.length(m) * bar_s
	var every := 60
	for e: int in [5, 10, 15, 30]:
		if total / e * _text_w("0:00", fs) * 2.0 < size.x - _side:
			every = e
			break
	var t := 0
	while t <= total:
		var x := _x(t / bar_s)
		draw_line(Vector2(x, bottom), Vector2(x, bottom + 4.0), dim, 1.0)
		var words := Songs.clock_text(t)
		if x + 3.0 + _text_w(words, fs) < size.x - 6.0:
			_label(Vector2(x + 3.0, bottom + _foot * 0.5 + fs * 0.45), words, fs, dim)
		t += every
