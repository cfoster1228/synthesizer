extends "res://ui/widgets.gd".Widget
## The song under your fingers: one block for each section, as long as it
## lasts. Tap a block to work on it, drag to move along.

const W = preload("res://ui/widgets.gd")
const Cfg = preload("res://core/config.gd")
const Chain = preload("res://core/chain.gd")
const Patterns = preload("res://core/patterns.gd")
const Draw = preload("res://ui/draw.gd")

const TINTS: PackedStringArray = ["screen_a", "screen_d", "screen_b", "screen_c"]

var _scroll := 0.0
var _finger := -1
var _from := Vector2.ZERO
var _start := 0.0
var _moved := false
var _seen := -1


func _init() -> void:
	super()
	hint_name = "song_strip"
	clip_contents = true


func _widths() -> PackedFloat32Array:
	var chain: Array = App.song["chain"]
	var out := PackedFloat32Array()
	var bars := maxi(Chain.total(chain), 1)
	var per_bar := maxf((size.x - 8.0) / bars, 5.0)
	var total := 0.0
	for s in chain:
		out.append(maxf(int(s["bars"]) * per_bar, 58.0))
		total += out[out.size() - 1]
	if total > 0.0 and total < size.x - 8.0:         # fill the room there is
		for i in out.size():
			out[i] *= (size.x - 8.0) / total
	return out


func _total(widths: PackedFloat32Array) -> float:
	var t := 8.0
	for x in widths:
		t += x
	return t


func _at(x: float) -> int:
	var at := 4.0 - _scroll
	var widths := _widths()
	for i in widths.size():
		if x < at + widths[i]:
			return i
		at += widths[i]
	return widths.size() - 1


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if phase == W.DOWN and _finger < 0:
		_finger = id
		_from = pos
		_start = _scroll
		_moved = false
	elif phase == W.MOVE and id == _finger:
		if absf(pos.x - _from.x) > 10.0:
			_moved = true
		if _moved:
			_scroll = clampf(_start - (pos.x - _from.x), 0.0, maxf(_total(_widths()) - size.x, 0.0))
			queue_redraw()
	elif phase == W.UP and id == _finger:
		_finger = -1
		if not _moved:
			App.buzz(0.3)
			App.select_section(_at(pos.x))


func _wheel(dir: int) -> void:
	_scroll = clampf(_scroll - dir * 60.0, 0.0, maxf(_total(_widths()) - size.x, 0.0))
	queue_redraw()


## Bring a section into view.
func reveal(i: int) -> void:
	var widths := _widths()
	var at := 4.0
	for q in mini(i, widths.size()):
		at += widths[q]
	if i < widths.size():
		_scroll = clampf(_scroll, at + widths[i] + 30.0 - size.x, maxf(at - 30.0, 0.0))
		_scroll = clampf(_scroll, 0.0, maxf(_total(widths) - size.x, 0.0))
	queue_redraw()


func _process(_dt: float) -> void:
	if not visible:
		return
	if App.engine.playing or hinted():
		var now: int = App.engine.section if App.engine.song_on else -1
		if now != _seen:
			_seen = now
			if now >= 0 and _finger < 0:
				reveal(now)
		queue_redraw()


func _draw() -> void:
	var chain: Array = App.song["chain"]
	var widths := _widths()
	Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel_lo"), 10.0)
	var x := 4.0 - _scroll
	var bar: float = App.engine.pos / (App.engine.samples_per_step() * Cfg.STEPS)
	var start := 0
	for i in chain.size():
		var s: Dictionary = chain[i]
		var r := Rect2(x + 2.0, 5.0, widths[i] - 4.0, size.y - 10.0)
		x += widths[i]
		var of := int(s["bars"])
		if r.end.x < 0.0 or r.position.x > size.x:
			start += of
			continue
		var pat: Dictionary = App.song["patterns"][int(s["pat"])]
		var tint := App.color(TINTS[int(s["pat"]) % 4])
		@warning_ignore("integer_division")
		tint = tint.darkened(0.12 * (int(s["pat"]) / 4))
		var chosen: bool = i == App.sel_section
		tint = tint.darkened(0.0 if chosen else 0.22)
		var dark: Color = App.ink(App.color("button_text_on"), tint)
		Draw.box(self, r, tint, 8.0, 3.0 if chosen else 0.0, App.color("label"))
		var inside: bool = App.engine.song_on and bar >= start and bar < start + of and (App.engine.playing or chosen)
		if inside:
			var part := (bar - start) / of
			draw_rect(Rect2(r.position.x + 4.0, r.end.y - 8.0, (r.size.x - 8.0) * part, 4.0), App.color("label"))
		start += of
		var room := r.size.x - 10.0
		Draw.fit(self, r.position + Vector2(7.0, 20.0), String(s["name"]), 14, dark, room, 0)
		Draw.fit(self, r.position + Vector2(7.0, 36.0), "%d bar%s" % [of, "" if of == 1 else "s"], 11, dark, room, 0)
		# who plays: one lamp for each part, dark when it rests, missing when it has nothing to play
		var off: Array = s["off"]
		var q := 0
		for part in Chain.SECTION_PARTS:
			var empty := true
			if part == App.WALL_PART:
				empty = not App.wall.plays()
			elif part == 0:
				empty = Patterns.drums_empty(pat)
			else:
				empty = Patterns.lane_empty(pat, part - 1) if part < 5 else _fam_quiet(pat, part - 5)
			if empty:
				continue
			var p := r.position + Vector2(11.0 + q * 11.0, 50.0)
			if p.x > r.end.x - 5.0:
				break
			Draw.disc(self, p, 3.8, Color(dark, 0.25) if off.has(Chain.PARTS[part]) else dark)
			q += 1
		# what the filter does, and how it ends
		if size.y > 90.0:
			var y := r.position.y + 64.0
			if int(s["sweep"]) == 1:
				draw_colored_polygon(PackedVector2Array([Vector2(r.position.x + 7.0, y + 14.0), Vector2(r.end.x - 7.0, y + 14.0), Vector2(r.end.x - 7.0, y)]), Color(dark, 0.45))
			elif int(s["sweep"]) == 2:
				draw_colored_polygon(PackedVector2Array([Vector2(r.position.x + 7.0, y), Vector2(r.position.x + 7.0, y + 14.0), Vector2(r.end.x - 7.0, y + 14.0)]), Color(dark, 0.45))
			if int(s["end"]) > 0:
				var says := String(Chain.ENDINGS[int(s["end"])][0]) + " >"
				var wide := ThemeDB.fallback_font.get_string_size(says, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				if wide > room:
					says = says.trim_suffix(" >")
				Draw.fit(self, Vector2(maxf(r.end.x - 7.0 - wide, r.position.x + 7.0), r.position.y + 96.0), says, 11, dark, room, 0)
	if hinted():
		draw_hint(Rect2(Vector2.ZERO, size), 10.0)


static func _fam_quiet(pat: Dictionary, which: int) -> bool:
	for x in pat["fam"][["v", "k"][which]]["on"]:
		if int(x) != 0:
			return false
	return true
