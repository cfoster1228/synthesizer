extends "res://core/screen_mod.gd"
## The song from above: every part a row, every bar a column, and a needle
## that travels through it.

const Chain = preload("res://core/chain.gd")
const Patterns = preload("res://core/patterns.gd")
const TINTS: PackedStringArray = ["c", "a", "d", "c", "b", "b", "a", "d"]
var _busy: Array = []           # section -> which parts really play
var _of := ""
var _rows := 7                  # one more when the wall has something to say


func title() -> String:
	return "Song"


func kind() -> String:
	return "song"


func _look() -> void:
	var wall: bool = app.wall.plays()
	var sig := JSON.stringify(app.song["chain"]) + str(wall)
	if sig == _of:
		return
	_of = sig
	_rows = 8 if wall else 7
	_busy = []
	for s in app.song["chain"]:
		var pat: Dictionary = app.song["patterns"][int(s["pat"])]
		var parts: Array = [not Patterns.drums_empty(pat)]
		for lane in 4:
			parts.append(not Patterns.lane_empty(pat, lane))
		for which in ["v", "k"]:
			var any := false
			for x in pat["fam"][which]["on"]:
				any = any or int(x) != 0
			parts.append(any)
		parts.append(wall)
		for i in 8:
			parts[i] = parts[i] and not (s["off"] as Array).has(Chain.PARTS[i])
		_busy.append(parts)


static func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func draw(c: CanvasItem) -> void:
	_look()
	var chain: Array = app.song["chain"]
	var bars := maxi(Chain.total(chain), 1)
	var bar_time: float = app.engine.samples_per_step() * 16.0 / 44100.0
	var now: float = app.engine.pos / 44100.0
	header(c, String(app.song.get("style", "")).to_upper() if app.song.has("style") else "SONG", "%s of %s" % [_clock(now), _clock(bars * bar_time)])
	var a := Rect2(46, 48, w - 58, h - 86)
	var rh := a.size.y / _rows
	for i in _rows:
		text(c, Vector2(10, a.position.y + (i + 0.5) * rh + 4.0), Chain.PART_NAMES[i], 10, col("dim"))
	var at := 0
	var here := -1
	for i in chain.size():
		var s: Dictionary = chain[i]
		var of := int(s["bars"])
		var x0 := a.position.x + a.size.x * at / bars
		var x1 := a.position.x + a.size.x * (at + of) / bars
		if i == app.sel_section:
			c.draw_rect(Rect2(x0, 32, x1 - x0, h - 62), Color(col("ink"), 0.09))
		c.draw_line(Vector2(x0, 36), Vector2(x0, a.end.y + 4.0), Color(col("dim"), 0.7), 1.0)
		if x1 - x0 > 26.0:
			text(c, Vector2(x0 + 4.0, 44), String(s["name"]).left(int((x1 - x0) / 6.0)), 10, col("ink") if i == app.sel_section else col("dim"))
		for q in _rows:
			if _busy.size() > i and _busy[i][q]:
				var tint := col(TINTS[q])
				var y := a.position.y + q * rh + 2.0
				if int(s["sweep"]) > 0 and q in [1, 2, 3, 4, 5]:         # a filter opens or closes: a wedge
					var lo := rh - 4.0
					var from := lo if int(s["sweep"]) == 1 else 0.0
					c.draw_colored_polygon(PackedVector2Array([Vector2(x0 + 1.0, y + lo), Vector2(x0 + 1.0, y + from * 0.8), Vector2(x1 - 1.0, y + (lo - from) * 0.8), Vector2(x1 - 1.0, y + lo)]), Color(tint, 0.8))
				else:
					c.draw_rect(Rect2(x0 + 1.0, y, x1 - x0 - 2.0, rh - 4.0), Color(tint, 0.8))
		if int(s["end"]) > 0:
			c.draw_colored_polygon(PackedVector2Array([Vector2(x1 - 9.0, a.end.y + 8.0), Vector2(x1, a.end.y + 1.0), Vector2(x1, a.end.y + 8.0)]), col("c"))
		if now >= at * bar_time - 0.001 and now < (at + of) * bar_time - 0.001:
			here = i
		at += of
	var x := a.position.x + a.size.x * clampf(now / (bars * bar_time), 0.0, 1.0)
	c.draw_line(Vector2(x, 32), Vector2(x, a.end.y + 8.0), col("ink"), 2.0)
	if here >= 0:
		var s: Dictionary = chain[here]
		var began := Chain.start_of(chain, here) * bar_time
		text(c, Vector2(12, h - 8), "%s, pattern %d" % [String(s["name"]), int(s["pat"]) + 1], 13, col("ink"))
		text(c, Vector2(w - 12, h - 8), "bar %d of %d" % [int((now - began) / bar_time + 0.001) + 1, int(s["bars"])], 13, col("c"), 2)


## Tap the map to go there.
func catches(pos: Vector2) -> bool:
	return pos.y > 30.0 and pos.x > 40.0


func touch(pos: Vector2, pressed: bool) -> void:
	if not pressed:
		return
	var chain: Array = app.song["chain"]
	var bars := maxi(Chain.total(chain), 1)
	var bar := clampi(int((pos.x - 46.0) / (w - 58.0) * bars), 0, bars - 1)
	var i := Chain.at_bar(chain, bar)
	if app.engine.playing and app.engine.song_on:
		app.engine.seek(roundi(Chain.start_of(chain, i) * 16 * app.engine.samples_per_step()))
	app.select_section(i)
