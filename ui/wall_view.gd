extends "res://ui/widgets.gd".Widget
## The wall: two rows of modules, and the cables between them.
##
## A finger on a socket pulls a cable out of it, a finger on a knob turns it, a finger on
## a title holds the whole module: a tap shows what it is for, a longer touch lifts it.
## Anywhere else the wall slides along; two fingers bring it closer. What is on it, and
## everything that changes it, is in core/wall_board.gd.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const Wall = preload("res://core/wall.gd")
const Pic = preload("res://ui/wall_pics.gd")
const Theory = preload("res://core/music/theory.gd")

const TOOLS := 50.0                      # the column of buttons at the right
const JACK := 10.0
const HOLD := 330                        # milliseconds until a title is lifted
const REACH := 30.0                      # how near a socket a cable jumps into it, in units


## One module: everything on it that only changes when somebody changes it.
class Mod extends Control:
	var m: Dictionary = {}
	var z := 1.0
	var pics: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 20.0:
			return
		var kind: String = m["kind"]
		var info: Dictionary = Wall.KINDS[kind]
		var tint: Color = Wall.TINTS[info["group"]]
		var chosen: bool = App.wall.sel == m["id"]
		var ink := App.color("label")
		Draw.box(self, Rect2(0, 2.0 * z, size.x, size.y - 2.0 * z), App.color("panel_lo"), 9.0 * z)
		Draw.box(self, Rect2(0, 0, size.x, size.y - 3.0 * z), App.color("button").lerp(tint, 0.06), 9.0 * z)
		if chosen:
			Draw.box(self, Rect2(0, 0, size.x, size.y - 3.0 * z), Color.TRANSPARENT, 9.0 * z, 2.0, tint)
		draw_rect(Rect2(8.0 * z, (Wall.TITLE - 1.5) * z, size.x - 16.0 * z, 1.5 * z), Color(tint, 0.75))
		Draw.fit(self, Vector2(size.x * 0.5, 14.0 * z), Wall.title(m), roundi(12.0 * z), ink, size.x - 10.0 * z)
		for c: Array in Wall.cells(kind):
			var r: Rect2 = c[2]
			r = Rect2(r.position * z, r.size * z)
			match c[0]:
				"k": _knob(r, c[1], tint)
				"o": _jack(r, Wall.CABLES[info["outs"][c[1]][2]], true)
				"i": _jack(r, App.color("label_dim"), false)

	func _knob(r: Rect2, i: int, tint: Color) -> void:
		var big := r.size.y > 47.0 * z
		var c := Vector2(r.get_center().x, r.position.y + (21.0 if big else 16.0) * z)
		var rad := (13.0 if big else 10.0) * z
		var v := float(m["k"][i])
		var a0 := deg_to_rad(135.0)
		var a1 := a0 + deg_to_rad(270.0) * v
		draw_arc(c, rad + 3.5 * z, a0, deg_to_rad(405.0), 24, App.color("panel_lo"), 3.5 * z, true)
		var both: bool = String(Wall.KINDS[m["kind"]]["knobs"][i][3]) in ["semi24", "semi12", "cents", "both", "times", "plus", "shift"]
		if both and absf(v - 0.5) > 0.01:           # these have their rest in the middle
			draw_arc(c, rad + 3.5 * z, minf(a1, a0 + deg_to_rad(135.0)), maxf(a1, a0 + deg_to_rad(135.0)), 20, tint, 3.5 * z, true)
		elif not both and v > 0.01:
			draw_arc(c, rad + 3.5 * z, a0, a1, 24, tint, 3.5 * z, true)
		Draw.disc(self, c, rad, App.color("button").lightened(0.16))
		Draw.disc(self, c, rad - 3.0 * z, App.color("button").lightened(0.05))
		var dir := Vector2(cos(a1), sin(a1))
		draw_line(c + dir * rad * 0.25, c + dir * (rad - 1.0), App.color("label"), 2.4 * z, true)

	## What is written under a knob or a socket.
	func name_of(side: String, i: int) -> String:
		if side == "k":
			return _knob_name(i)
		if m["kind"] == "hits" and i < 8:
			return App.drum_name(i)
		return Wall.KINDS[m["kind"]]["outs" if side == "o" else "ins"][i][1]

	## Some knobs choose something: then that is the more useful thing to read.
	func _knob_name(i: int) -> String:
		var v := float(m["k"][i])
		match String(Wall.KINDS[m["kind"]]["knobs"][i][3]):
			"from": return ["Keys", "A", "B", "C", "D", "FAM"][clampi(int(v * 6.0), 0, 5)]
			"ears": return ["Drums", "A", "B", "C", "D", "FAM", "Kick", "Keys", "Tape"][clampi(int(v * 9.0), 0, 8)]
			"pad": return App.drum_name(clampi(int(v * 8.0), 0, 7))
			"slot": return "No. %d" % (1 + clampi(int(v * 8.0), 0, 7))
			"takes", "vowel": return Wall.knob_text(m, i)
		return Wall.KINDS[m["kind"]]["knobs"][i][1]

	func _jack(r: Rect2, col: Color, out: bool) -> void:
		var c := Vector2(r.get_center().x, r.position.y + 15.0 * z)
		if out:                                 # outputs stand on a lighter field
			Draw.box(self, Rect2(r.position + Vector2(1.5, 1.0) * z, r.size - Vector2(3.0, 2.0) * z), App.color("button").lightened(0.13), 7.0 * z)
			Draw.disc(self, c, JACK * z, col)
		else:
			Draw.disc(self, c, JACK * z, App.color("label_dim"))
		Draw.disc(self, c, (JACK - 2.8) * z, App.color("panel_lo"))


## The cables and what hangs on them.
class Cables extends Control:
	var view: Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		view.draw_cables(self)


## The names under the knobs and sockets. They lie on top of the cables, or nobody could read them.
class Names extends Control:
	var view: Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		view.draw_names(self)


## Everything that moves while music plays: lamps in the sockets, blips on their way.
class Lights extends Control:
	var view: Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		view.draw_lights(self)


## What belongs to the finger: the cable it pulls, labels, rings that point at something.
class Top extends Control:
	var view: Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		view.draw_top(self)


## A note beside a module or a plug: what it is, and what can be done with it.
class Bubble extends Control:
	var view: Control
	var copy_btn: W.Btn
	var remove_btn: W.Btn
	var pull_btn: W.Btn
	var turn_btn: W.Btn
	var amount: Amount
	var title := ""
	var words := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		copy_btn = W.Btn.new("COPY", "wall_copy")
		remove_btn = W.Btn.new("REMOVE", "wall_remove")
		pull_btn = W.Btn.new("PULL OUT", "wall_pull_out")
		turn_btn = W.Btn.new("+ / -", "wall_turn")
		amount = Amount.new()
		for b: Control in [copy_btn, remove_btn, pull_btn, turn_btn, amount]:
			if b is W.Btn:
				(b as W.Btn).font_size = 12
			add_child(b)
		copy_btn.hit.connect(func(): App.wall.copy(App.wall.sel))
		remove_btn.hit.connect(func(): App.wall.remove(App.wall.sel))
		pull_btn.hit.connect(func(): App.wall.unplug(App.wall.sel_plug[0], App.wall.sel_plug[1]))
		turn_btn.hit.connect(func(): App.wall.set_amount(App.wall.sel_plug[0], App.wall.sel_plug[1], -App.wall.amount(App.wall.sel_plug[0], App.wall.sel_plug[1])))

	func arrange() -> void:
		var plug: bool = not App.wall.sel_plug.is_empty() and title != "CHECK"
		var module: bool = App.wall.sel != "" and title != "CHECK"
		var y := size.y - 38.0
		for b: Control in [pull_btn, turn_btn, amount]:
			b.visible = plug
		copy_btn.visible = module and App.wall.sel != "out"
		remove_btn.visible = copy_btn.visible
		for it: Array in [[copy_btn, 8.0, 76.0], [remove_btn, 90.0, 84.0], [amount, 8.0, size.x - 172.0], [turn_btn, size.x - 158.0, 52.0], [pull_btn, size.x - 100.0, 92.0]]:
			(it[0] as Control).position = Vector2(it[1], y)
			(it[0] as Control).size = Vector2(it[2], 32.0)
			(it[0] as Control).queue_redraw()
		queue_redraw()

	func _draw() -> void:
		Draw.box(self, Rect2(-1, 2, size.x + 2, size.y + 1), Color(0, 0, 0, 0.35), 12.0)
		Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel"), 11.0, 2.0, App.color("edge").lightened(0.25))
		Draw.fit(self, Vector2(11, 19), title, 14, App.color("hint"), size.x - 22.0, 0)
		draw_multiline_string(ThemeDB.fallback_font, Vector2(11, 37), words, HORIZONTAL_ALIGNMENT_LEFT, size.x - 22.0, 13, 4, App.color("label"))


## How strongly a cable pulls: a slider with its rest in the middle.
class Amount extends W.Widget:
	var _from := 0.0
	var _x := 0.0

	func _init() -> void:
		super()
		hint_name = "wall_amount"

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		var p: Array = App.wall.sel_plug
		if p.is_empty():
			return
		if phase == W.DOWN:
			_from = App.wall.amount(p[0], p[1])
			_x = pos.x
			if absf(pos.x - _knob_x()) > 22.0:           # not on the handle: it comes to the finger
				_from = clampf((pos.x - 12.0) / (size.x - 24.0) * 2.0 - 1.0, -1.0, 1.0)
				App.wall.set_amount(p[0], p[1], _from)
		elif phase == W.MOVE:
			App.wall.set_amount(p[0], p[1], _from + (pos.x - _x) / (size.x - 24.0) * 2.0)
		queue_redraw()

	func _knob_x() -> float:
		var p: Array = App.wall.sel_plug
		return 12.0 + (size.x - 24.0) * ((App.wall.amount(p[0], p[1]) if not p.is_empty() else 0.0) * 0.5 + 0.5)

	func _wheel(dir: int) -> void:
		var p: Array = App.wall.sel_plug
		if not p.is_empty():
			App.wall.set_amount(p[0], p[1], App.wall.amount(p[0], p[1]) + dir * 0.02)
			queue_redraw()

	func _draw() -> void:
		var mid := size.x * 0.5
		var x := _knob_x()
		Draw.box(self, Rect2(8, 14, size.x - 16, 6), App.color("panel_lo"), 3.0)
		Draw.box(self, Rect2(minf(mid, x), 14, absf(x - mid), 6), App.color("hint"), 3.0)
		draw_line(Vector2(mid, 9), Vector2(mid, 25), App.color("label_dim"), 1.5)
		Draw.disc(self, Vector2(x, 17), 11.0, App.color("label"))
		var p: Array = App.wall.sel_plug
		if not p.is_empty():
			Draw.label(self, Vector2(x, 21), "%d" % roundi(App.wall.amount(p[0], p[1]) * 100.0), 11, App.color("panel_lo"), 1)
		if hinted():
			draw_hint(Rect2(2, 2, size.x - 4, 29), 8.0)


var tools: Dictionary = {}               # name -> button
var forced := -1                         # a lesson says whether the keys are there: 0 or 1
var keys_shown := false                  # the piano keys below the wall ...
var below := 0.0                         # ... and the room they take; only the buttons go on beside them

var _hold: Control                       # the part of the screen the wall is seen through
var _board: Control                      # slides; everything on the wall is in it
var _mods: Dictionary = {}               # id -> Mod
var _cables: Cables
var _names: Names
var _lights: Lights
var _top: Top
var _bubble: Bubble
var _base := 1.0                         # the size at which two rows fill the height
var _closer := 1.0                       # and how much closer the user has come
var _slide := Vector2.ZERO
var _want_x := -1.0                      # where the wall is sliding to by itself
var _fingers: Dictionary = {}            # finger -> {do, ...}
var _pinch: Dictionary = {}
var _lines: Dictionary = {}              # "filter.in" -> the points of its cable
var _drawn := PackedFloat32Array()       # the lamps as they were last painted
var _was: Dictionary = {}                # outputs that were on the last time, for the blips
var _blips: Array = []                   # [cable, when it set out]
var _tick := 0.0
var _flash := ""                         # a module that has just arrived
var _flash_until := 0
var _hinted := ""
var _checked := []                       # what CHECK points at
var _shown_for := ""


func _init() -> void:
	super()
	hint_name = "wall"
	clip_contents = true
	_hold = Control.new()
	_hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hold.clip_contents = true
	add_child(_hold)
	_board = Control.new()
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hold.add_child(_board)
	_cables = Cables.new()
	_names = Names.new()
	_lights = Lights.new()
	_top = Top.new()
	for c: Control in [_cables, _names, _lights, _top]:
		c.set("view", self)
		c.clip_contents = true
		_hold.add_child(c)
	_bubble = Bubble.new()
	_bubble.view = self
	_bubble.visible = false
	add_child(_bubble)
	for t: Array in [
		["add", "ADD", func(): _open("wall_add")], ["list", "WALLS", func(): _open("walls")], ["check", "CHECK", _check],
		["undo", "UNDO", func(): App.wall.undo()], ["power", "POWER", func(): App.wall.power(not App.wall.is_on())],
		["up", "OCT +", func(): App.set_octave(int(App.song["octave"]) + 1)], ["down", "OCT -", func(): App.set_octave(int(App.song["octave"]) - 1)],
		["keys", "KEYS", func(): show_keys(not keys_shown)],
	]:
		var b := W.Btn.new(t[1], "wall_" + String(t[0]))
		b.font_size = 12
		b.hit.connect(t[2])
		add_child(b)
		tools[t[0]] = b


func _ready() -> void:
	App.changed.connect(_on_changed)
	resized.connect(fit)
	rebuild()


func _open(panel: String) -> void:
	get_parent().panels.open(panel)


func show_keys(on: bool) -> void:
	keys_shown = on
	if forced >= 0:
		forced = int(on)
	else:
		App.settings["wall_keys"] = on
		App.save_settings()
	get_parent().wall_keys_changed()


## Should they be there? As the lesson wants it, as they were the last time, or as is usual here.
func wants_keys(usual: bool) -> bool:
	return forced == 1 if forced >= 0 else bool(App.settings.get("wall_keys", usual))


## A lesson brings the keys or puts them away; -1 when it is over.
func force_keys(how: int) -> void:
	if how == forced:
		return
	forced = how
	keys_shown = wants_keys(not get_parent().compact)
	get_parent().wall_keys_changed()


# ---------------------------------------------------------- keeping up with things

func _on_changed(what: String) -> void:
	match what:
		"wall", "song":
			rebuild()
		"wall_knob":
			for id: String in _mods:
				(_mods[id] as Mod).queue_redraw()
				_wake(id)
			_cables.queue_redraw()
			_names.queue_redraw()
			_lights.queue_redraw()
		"theme", "kit", "slot", "sample", "scale":
			for id: String in _mods:
				(_mods[id] as Mod).queue_redraw()
				_wake(id)
			_names.queue_redraw()
			if what == "theme":
				queue_redraw()
				for c: Control in tools.values() + [_cables, _lights, _top, _bubble] + _bubble.get_children():
					c.queue_redraw()
		"mode":
			_fingers.clear()
			_pinch.clear()
			if App.mode != "wall":
				App.wall.armed = []
				App.wall.sel = ""
				App.wall.sel_plug = []
				_checked = []
			_show_bubble()


func _wake(id: String) -> void:
	for p: Control in (_mods[id] as Mod).pics:
		p.queue_redraw()


## Put up what the wall consists of now. Modules that stay keep their controls.
func rebuild() -> void:
	if App.wall == null or App.song.is_empty():
		return
	var wall: Dictionary = App.wall.now()
	var seen := {}
	for m: Dictionary in wall["mods"]:
		var id: String = m["id"]
		seen[id] = true
		if not _mods.has(id) or (_mods[id] as Mod).m["kind"] != m["kind"]:
			if _mods.has(id):
				(_mods[id] as Mod).queue_free()
			var v := Mod.new()
			_board.add_child(v)
			_mods[id] = v
			for s: Array in Wall.KINDS[m["kind"]].get("screen", []):
				var p := Pic.new()
				p.what = s[0]
				p.cells = Rect2i(s[1], s[2], s[3], s[4])
				v.add_child(p)
				v.pics.append(p)
		(_mods[id] as Mod).m = m
		for p: Control in (_mods[id] as Mod).pics:
			p.m = m
	for id: String in _mods.keys():
		if not seen.has(id):
			(_mods[id] as Mod).queue_free()
			_mods.erase(id)
	_checked = []
	_drawn = PackedFloat32Array()
	_lines.clear()
	_blips.clear()
	fit()
	_show_bubble()


func zoom() -> float:
	return _base * _closer


func _room() -> Vector2:
	return Vector2(size.x - TOOLS - 4.0, size.y - below)


## Work out how big everything is, then place it.
func fit() -> void:
	if size.x < 50.0 or App.wall == null:
		return
	var all := Wall.extent(App.wall.now())
	# (a lesson leaves a small phone a little less than two rows need)
	_base = clampf(_room().y / all.y, 0.82 if below <= 0.0 else 1.0, 1.5)
	_closer = clampf(_closer, minf(1.0, _room().x / (all.x * _base)), 1.8)
	var z := zoom()
	var places: Dictionary = App.wall.places()
	for id: String in _mods:
		var v: Mod = _mods[id]
		var r: Rect2 = places.get(id, Rect2())
		v.position = r.position * z
		v.size = r.size * z
		v.z = z
		for p: Control in v.pics:
			var c := Wall.cell(p.cells.position.x, p.cells.position.y, p.cells.size.x, p.cells.size.y)
			p.position = c.position * z
			p.size = c.size * z
			p.z = z
			p.queue_redraw()
		v.queue_redraw()
	# the column of buttons: what is needed depends on whether the keys are there
	var list: Array = ["add", "list", "check", "undo", "power", "keys"]
	if keys_shown:
		list = ["add", "list", "check", "undo", "power", "up", "down", "keys"] if size.y > 400.0 else ["add", "undo", "check", "up", "down", "keys"]
	var h := (size.y - 5.0 * (list.size() - 1)) / list.size()
	for t: String in tools:
		var b: W.Btn = tools[t]
		b.visible = list.has(t)
		if b.visible:
			b.position = Vector2(size.x - TOOLS, list.find(t) * (h + 5.0))
			b.size = Vector2(TOOLS, h)
	for c: Control in [_hold, _cables, _names, _lights, _top]:
		c.size = _room()
	_lines.clear()
	_slide_to(_slide)
	refresh_tools()


func refresh_tools() -> void:
	(tools["power"] as W.Btn).set_lit(App.wall.is_on())
	(tools["keys"] as W.Btn).set_lit(keys_shown)


func _slide_to(p: Vector2) -> void:
	var all := Wall.extent(App.wall.now()) * zoom()
	var room := _room()
	var x := clampf(p.x, 0.0, maxf(all.x + 90.0 - room.x, 0.0)) if all.x > room.x else 0.0
	var y := clampf(p.y, 0.0, maxf(all.y - room.y, 0.0)) if all.y > room.y + 1.0 else (all.y - room.y) * 0.5
	_slide = Vector2(x, y)
	_board.position = -_slide
	queue_redraw()
	for c: Control in [_cables, _names, _lights, _top]:
		c.queue_redraw()
	_place_bubble()


## Bring a module into view.
func show_module(id: String, flash: bool = false) -> void:
	var r: Rect2 = App.wall.places().get(id, Rect2())
	if r.size.x <= 0.0:
		return
	if flash:
		_flash = id
		_flash_until = Time.get_ticks_msec() + 1200
	var z := zoom()
	var from := r.position.x * z
	var to := r.end.x * z
	var x := _slide.x
	if from < x + 6.0:
		x = from - 30.0
	elif to > x + _room().x - 6.0:
		x = to - _room().x + 40.0
	if absf(x - _slide.x) > 1.0:
		_want_x = x
	if r.size.y * 2.0 * z > _room().y + 1.0:             # only one row fits: the right one
		_slide.y = r.position.y * z
		_slide_to(_slide)


## Back to the beginning: a new wall has been put up.
func show_start() -> void:
	_closer = 1.0
	_want_x = -1.0
	_slide = Vector2.ZERO
	fit()


## Is the whole of it on the screen?
func in_view(id: String) -> bool:
	var r: Rect2 = App.wall.places().get(id, Rect2())
	var z := zoom()
	return r.position.x * z >= _slide.x - 1.0 and r.end.x * z <= _slide.x + _room().x + 1.0 and r.position.y * z >= _slide.y - 14.0 and r.end.y * z <= _slide.y + _room().y + 14.0


# -------------------------------------------------------------- where things are

## In units, on the wall, from a place on the screen.
func _unit(pos: Vector2) -> Vector2:
	return (pos + _slide) / zoom()


func _screen(unit: Vector2) -> Vector2:
	return unit * zoom() - _slide


## The middle of a socket, in units. side: "o" an output, "i" an input
func _jack_at(id: String, side: String, i: int) -> Vector2:
	var r: Rect2 = App.wall.places().get(id, Rect2())
	for c: Array in Wall.cells(Wall.kind_of(id)):
		if c[0] == side and int(c[1]) == i:
			return r.position + Vector2((c[2] as Rect2).get_center().x, (c[2] as Rect2).position.y + 15.0)
	return r.get_center()


func socket_pos(id: String, side: String, socket: String) -> Vector2:
	return _screen(_jack_at(id, side, Wall.place_in(Wall.kind_of(id), "outs" if side == "o" else "ins", socket)))


func knob_pos(id: String, knob: String) -> Vector2:
	var i := Wall.place_in(Wall.kind_of(id), "knobs", knob)
	var r: Rect2 = App.wall.places().get(id, Rect2())
	for c: Array in Wall.cells(Wall.kind_of(id)):
		if c[0] == "k" and int(c[1]) == i:
			return _screen(r.position + (c[2] as Rect2).get_center() - Vector2(0, 6))
	return _screen(r.get_center())


func title_pos(id: String) -> Vector2:
	var r: Rect2 = App.wall.places().get(id, Rect2())
	return _screen(r.position + Vector2(r.size.x * 0.5, 9.0))


## The field of a picture on a module, on the screen.
func screen_rect(id: String) -> Rect2:
	var r: Rect2 = App.wall.places().get(id, Rect2())
	for s: Array in Wall.KINDS[Wall.kind_of(id)].get("screen", []):
		var c := Wall.cell(s[1], s[2], s[3], s[4])
		return Rect2(_screen(r.position + c.position), c.size * zoom())
	return Rect2(_screen(r.position), r.size * zoom())


## What is under a finger: {} or {id, part: "title", "knob", "out", "in", "screen", "body", i, name}
func what_at(pos: Vector2) -> Dictionary:
	var u := _unit(pos)
	var places: Dictionary = App.wall.places()
	for id: String in places:
		var r: Rect2 = places[id]
		if not r.grow(1.5).has_point(u):
			continue
		var at := u - r.position
		var kind := Wall.kind_of(id)
		if at.y < Wall.TITLE + 1.0:
			return {"id": id, "part": "title"}
		for c: Array in Wall.cells(kind):
			if (c[2] as Rect2).has_point(at):
				var part: String = {"k": "knob", "o": "out", "i": "in"}[c[0]]
				var list: Array = Wall.KINDS[kind][{"k": "knobs", "o": "outs", "i": "ins"}[c[0]]]
				return {"id": id, "part": part, "i": int(c[1]), "name": list[c[1]][0]}
		for s: Array in Wall.KINDS[kind].get("screen", []):
			var c := Wall.cell(s[1], s[2], s[3], s[4])
			if c.has_point(at):
				return {"id": id, "part": "screen", "what": s[0], "at": (at - c.position) / c.size}
		return {"id": id, "part": "body"}
	return {}


## The socket of this side nearest to a place, within reach. {} if there is none.
func _near(pos: Vector2, side: String, reach: float = REACH) -> Dictionary:
	var u := _unit(pos)
	var best := reach
	var out := {}
	var places: Dictionary = App.wall.places()
	for id: String in places:
		if not (places[id] as Rect2).grow(reach).has_point(u):
			continue
		var kind := Wall.kind_of(id)
		for c: Array in Wall.cells(kind):
			if c[0] != side:
				continue
			var d := u.distance_to((places[id] as Rect2).position + Vector2((c[2] as Rect2).get_center().x, (c[2] as Rect2).position.y + 18.0))
			if d < best:
				best = d
				out = {"id": id, "i": int(c[1]), "name": Wall.KINDS[kind]["outs" if side == "o" else "ins"][c[1]][0]}
	return out


# ------------------------------------------------------------------- fingers

func _pointer(id: int, pos: Vector2, phase: int) -> void:
	if phase == W.DOWN:
		_want_x = -1.0
		if pos.x > _room().x or pos.y > _room().y:
			return
		_touch(id, pos)
	elif _fingers.has(id):
		if phase == W.MOVE:
			_drag(id, pos)
		else:
			_lift(id, pos)
	_top.queue_redraw()


func _touch(id: int, pos: Vector2) -> void:
	var w: Dictionary = what_at(pos)
	var f := {"do": "pan", "start": pos, "pos": pos, "moved": false, "at": Time.get_ticks_msec(), "slide": _slide, "what": w}
	_checked = []
	match String(w.get("part", "")):
		"out", "in":
			App.buzz(0.3)
			f["do"] = "cable"
			f["side"] = "o" if w["part"] == "out" else "i"
			f["from"] = [w["id"], f["side"], w["name"]]
			f["held"] = []
			if f["side"] == "i":
				f["held"] = Wall.cable_into(App.wall.now(), w["id"], w["name"]).duplicate()
		"knob":
			f["do"] = "knob"
			f["v"] = float(Wall.find(App.wall.now(), w["id"])["k"][w["i"]])
			_say_nothing()
		"title":
			f["do"] = "title"
		"screen":
			match String(w["what"]):
				"bars":
					f["do"] = "lamp" if (w["at"] as Vector2).y > 0.84 else "bars"
					_bars(f, w["at"], true)
				"field":
					f["do"] = "field"
					App.wall.finger(w["id"], Vector2(w["at"].x, 1.0 - w["at"].y), true)
				"plate":
					f["do"] = "plate"
					App.press("plate%d" % id, (int(App.song["octave"]) + 1) * 12 + int(App.song["key"]), 0.85)
				"formula", "verdict":
					f["do"] = "formula"
	_fingers[id] = f
	_maybe_pinch()


func _say_nothing() -> void:
	App.wall.sel = ""
	App.wall.sel_plug = []
	App.wall.armed = []
	_checked = []
	_show_bubble()
	for id: String in _mods:
		(_mods[id] as Mod).queue_redraw()


## Two fingers on the wall itself bring it closer or push it away.
func _maybe_pinch() -> void:
	var two: Array = []
	for id in _fingers:
		if _fingers[id]["do"] in ["pan", "title"]:
			two.append(id)
	if two.size() == 2:
		var a: Vector2 = _fingers[two[0]]["pos"]
		var b: Vector2 = _fingers[two[1]]["pos"]
		for id in two:
			_fingers[id]["do"] = "pinch"
		_pinch = {"a": two[0], "b": two[1], "apart": maxf(a.distance_to(b), 20.0), "closer": _closer, "unit": _unit((a + b) * 0.5)}


## The module under a finger can go away while the finger is down: another wall is put up, UNDO ...
func _lost(f: Dictionary) -> bool:
	var w: Dictionary = f["what"]
	return not w.is_empty() and not f["do"] in ["pan", "pinch", "plate"] and Wall.index_of(App.wall.now(), w["id"]) < 0


func _drag(id: int, pos: Vector2) -> void:
	var f: Dictionary = _fingers[id]
	if _lost(f):
		f["do"] = "pan"
		f["start"] = pos
		f["slide"] = _slide
	f["pos"] = pos
	if not f["moved"] and (f["start"] as Vector2).distance_to(pos) > 9.0:
		f["moved"] = true
		if f["do"] == "title":                     # not held still: the wall slides
			f["do"] = "pan"
			f["start"] = pos
			f["slide"] = _slide
		elif f["do"] == "cable":
			_say_nothing()
	var w: Dictionary = f["what"]
	match String(f["do"]):
		"pan":
			if f["moved"]:
				_slide_to((f["slide"] as Vector2) + (f["start"] as Vector2) - pos)
		"pinch":
			if not _pinch.is_empty():
				var a: Vector2 = _fingers[_pinch["a"]]["pos"]
				var b: Vector2 = _fingers[_pinch["b"]]["pos"]
				_closer = float(_pinch["closer"]) * a.distance_to(b) / float(_pinch["apart"])
				fit()
				_slide_to((_pinch["unit"] as Vector2) * zoom() - (a + b) * 0.5)
		"knob":
			var m := Wall.find(App.wall.now(), w["id"])
			var steps := Wall.knob_steps(m, w["i"])
			var way := 150.0                               # how far a finger goes from one end to the other
			if steps > 1:
				way = 330.0 if steps > 24 else minf(150.0, 34.0 * (steps - 1))
			if Input.is_key_pressed(KEY_SHIFT):
				way *= 4.0
			App.wall.set_knob(w["id"], w["i"], float(f["v"]) + ((f["start"] as Vector2).y - pos.y + (pos.x - (f["start"] as Vector2).x) * 0.5) / way)
		"bars":
			_bars(f, _in_screen(w, pos), false)
		"field":
			var at := _in_screen(w, pos)
			App.wall.finger(w["id"], Vector2(at.x, 1.0 - at.y), true)


func _in_screen(w: Dictionary, pos: Vector2) -> Vector2:
	var r := screen_rect(w["id"])
	return (pos - r.position) / r.size


## Draw across the bars of STEPS, or switch its lamps.
func _bars(f: Dictionary, at: Vector2, first: bool) -> void:
	var id: String = f["what"]["id"]
	var step := clampi(int(at.x * 8.0), 0, 7)
	if f["do"] == "lamp":
		if first:
			App.buzz(0.3)
			App.wall.set_data(id, 8 + step, 0.0 if float(Wall.find(App.wall.now(), id)["d"][8 + step]) > 0.5 else 1.0)
		return
	var v := clampf(1.0 - (at.y - 0.03) / 0.74, 0.0, 1.0)
	var from := step if first else int(f.get("step", step))
	var v0 := v if first else float(f.get("height", v))
	for s in range(mini(from, step), maxi(from, step) + 1):        # a quick finger skips none of them
		App.wall.set_data(id, s, lerpf(v0, v, float(s - from) / (step - from)) if step != from else v)
	f["step"] = step
	f["height"] = v


func _lift(id: int, pos: Vector2) -> void:
	var f: Dictionary = _fingers[id]
	_fingers.erase(id)
	if _lost(f):
		return
	var w: Dictionary = f["what"]
	match String(f["do"]):
		"pan":
			if not f["moved"]:
				_say_nothing()
				if w.is_empty() and Time.get_ticks_msec() - int(get_meta("tapped", 0)) < 350:      # twice: all of it, or back
					_closer = 0.1 if _closer > 0.99 else 1.0
					fit()
				set_meta("tapped", Time.get_ticks_msec())
		"pinch":
			_pinch.clear()
			for other in _fingers:
				if _fingers[other]["do"] == "pinch":
					_fingers[other]["do"] = "pan"
					_fingers[other]["start"] = _fingers[other]["pos"]
					_fingers[other]["slide"] = _slide
					_fingers[other]["moved"] = true
		"title":
			var open: bool = App.wall.sel == w["id"]
			_say_nothing()
			if not open:
				App.wall.sel = w["id"]
				(_mods[w["id"]] as Mod).queue_redraw()
				_show_bubble()
		"lift":
			var to := _gap_at(pos, w["id"])
			App.wall.move(w["id"], to["row"], to["at"])
			App.buzz(0.4)
		"cable":
			if f["moved"]:
				_drop_cable(f, pos)
			else:
				_tap_socket(w, f["side"])
		"knob":
			if not f["moved"] and Wall.knob_steps(Wall.find(App.wall.now(), w["id"]), w["i"]) == 2:      # on or off: a tap will do
				App.wall.set_knob(w["id"], w["i"], 1.0 - float(f["v"]))
				App.buzz(0.3)
		"field":
			App.wall.finger(w["id"], Vector2(clampf(_in_screen(w, pos).x, 0.0, 1.0), clampf(1.0 - _in_screen(w, pos).y, 0.0, 1.0)), false)
		"plate":
			App.release("plate%d" % id)
		"formula":
			if not f["moved"]:
				App.wall.sel = w["id"]
				_open("wall_code")
	_top.queue_redraw()
	_cables.queue_redraw()


## The end of a cable comes to rest.
func _drop_cable(f: Dictionary, pos: Vector2) -> void:
	var from: Array = f["from"]
	var held: Array = f["held"]
	if f["side"] == "o":
		var to := _near(pos, "i")
		if not to.is_empty():
			_plug(from[0], from[2], to["id"], to["name"])
	elif held.is_empty():                          # pulled backwards, out of an empty input
		var to := _near(pos, "o")
		if not to.is_empty():
			_plug(to["id"], to["name"], from[0], from[2])
	else:
		var to := _near(pos, "i")
		if to.is_empty():
			App.wall.unplug(from[0], from[2])
			App.buzz(0.4)
		elif to["id"] != from[0] or to["name"] != from[2]:
			App.wall.replug(from[0], from[2], to["id"], to["name"])
			App.buzz(0.5)


func _plug(from: String, output: String, to: String, input: String) -> void:
	if App.wall.plug(from, output, to, input):
		App.buzz(0.5)
		App.wall.sel_plug = []                     # (it says more when it is tapped)
		_show_bubble()


## Two taps make a cable as well: one on each end.
func _tap_socket(w: Dictionary, side: String) -> void:
	var armed: Array = App.wall.armed
	if not armed.is_empty() and armed[1] != side:
		App.wall.armed = []
		if side == "i":
			_plug(armed[0], armed[2], w["id"], w["name"])
		else:
			_plug(w["id"], w["name"], armed[0], armed[2])
		return
	var again: bool = armed == [w["id"], side, w["name"]]
	_say_nothing()
	if side == "i" and not Wall.cable_into(App.wall.now(), w["id"], w["name"]).is_empty():
		App.wall.sel_plug = [w["id"], w["name"]]
		_show_bubble()
	elif not again:
		App.wall.armed = [w["id"], side, w["name"]]


func _wheel(dir: int) -> void:
	var w := what_at(get_local_mouse_position())
	if w.get("part", "") == "knob":
		var m := Wall.find(App.wall.now(), w["id"])
		var steps := Wall.knob_steps(m, w["i"])
		App.wall.set_knob(w["id"], w["i"], float(m["k"][w["i"]]) + dir * (1.0 / (steps - 1) if steps > 1 else 0.02))
	elif Input.is_key_pressed(KEY_CTRL):
		var at := get_local_mouse_position()
		var u := _unit(at)
		_closer *= 1.0 + 0.1 * dir
		fit()
		_slide_to(u * zoom() - at)
	else:
		_slide_to(_slide - Vector2(60.0 * dir, 0))


## Between which two modules would it stand if it were let go here? {row, at, x}
func _gap_at(pos: Vector2, moving: String) -> Dictionary:
	var u := _unit(pos)
	var row := 0 if u.y < Wall.HEIGHT + Wall.GAP * 0.5 else 1
	var at := 0
	var x := 0.0
	for m: Dictionary in App.wall.now()["mods"]:
		if int(m["row"]) != row or m["id"] == moving:
			continue
		var r: Rect2 = App.wall.places()[m["id"]]
		if u.x < r.get_center().x:
			x = r.position.x
			return {"row": row, "at": at, "x": x}
		at += 1
		x = r.end.x + Wall.GAP
	return {"row": row, "at": at, "x": x}


# ---------------------------------------------------------------- every picture

func _process(dt: float) -> void:
	if not is_visible_in_tree() or App.wall == null:
		return
	var now := Time.get_ticks_msec()
	for id in _fingers:
		var f: Dictionary = _fingers[id]
		if _lost(f):
			f["do"] = "pan"
			f["start"] = f["pos"]
			f["slide"] = _slide
		if f["do"] == "title" and not f["moved"] and now - int(f["at"]) > HOLD and f["what"]["id"] != "":
			f["do"] = "lift"
			App.buzz(0.6)
			_say_nothing()
			_top.queue_redraw()
		if f["do"] in ["lift", "cable"] and (f["moved"] or f["do"] == "lift"):      # near the edge the wall comes along
			var x: float = (f["pos"] as Vector2).x
			var push := clampf((x - _room().x + 44.0) / 44.0, 0.0, 1.0) - clampf((44.0 - x) / 44.0, 0.0, 1.0)
			if absf(push) > 0.01:
				_slide_to(_slide + Vector2(push * 520.0 * dt, 0))
	if _want_x >= 0.0:
		var x := lerpf(_slide.x, _want_x, 1.0 - exp(-10.0 * dt))
		var before := _slide.x
		_slide_to(Vector2(x, _slide.y))
		if absf(_slide.x - _want_x) < 1.0 or absf(_slide.x - before) < 0.05:
			_want_x = -1.0
	# a lesson points at something: bring it into view
	var hints: Array = App.hint.get("controls", [])
	var sig := ",".join(PackedStringArray(hints))
	if sig != _hinted:
		_hinted = sig
		for h: String in hints:
			var id := _module_of(h)
			if id != "" and not in_view(id):
				show_module(id)
				break
		_top.queue_redraw()
	if not hints.is_empty() or not App.wall.armed.is_empty() or not _checked.is_empty() or now < _flash_until or not _fingers.is_empty():
		_top.queue_redraw()
	elif _flash != "":
		_flash = ""
		_top.queue_redraw()
	# thirty pictures a second are enough for lamps
	_tick += dt
	if _tick < 0.032:
		return
	_tick = 0.0
	App.wall.look()
	_blink(now)
	for id: String in _mods:
		for p: Control in (_mods[id] as Mod).pics:
			p.tick()
	var sig2 := "%d%s%s" % [int(App.wall.is_on()), App.wall.sel, App.wall.sel_plug]
	if sig2 != _shown_for:
		_shown_for = sig2
		refresh_tools()


## The module a name like "in:filter.cutoff" belongs to, "" if it is not about the wall.
static func _module_of(hint: String) -> String:
	for start in ["in:", "out:", "knob:", "mod:", "screen:"]:
		if hint.begins_with(start):
			return hint.substr(start.length()).get_slice(".", 0)
	return ""


## Lamps follow the sound; a gate that comes on sends a blip along its cables.
func _blink(now: int) -> void:
	var l: PackedFloat32Array = App.wall.lights
	var changed := l.size() != _drawn.size()
	for i in l.size():
		if changed:
			break
		if i % Wall.LIGHTS < Wall.MAX_OUT and absf(l[i] - _drawn[i]) > 0.04:
			changed = true
	for c: Array in App.wall.now()["cables"]:
		var i := Wall.place_in(Wall.kind_of(c[0]), "outs", c[1])
		if Wall.KINDS[Wall.kind_of(c[0])]["outs"][i][2] != "gate":
			continue
		var key := "%s.%s" % [c[0], c[1]]
		var on: bool = App.wall.light(c[0], i) > 0.4
		if on and not bool(_was.get(key, false)) and _blips.size() < 40:
			for d: Array in Wall.cables_from(App.wall.now(), c[0], c[1]):
				_blips.append(["%s.%s" % [d[2], d[3]], now])
		_was[key] = on
	if not _blips.is_empty():
		_blips = _blips.filter(func(b: Array) -> bool: return now - int(b[1]) < 260)
		changed = true
	if changed:
		_drawn = l.duplicate()
		_lights.queue_redraw()


# ------------------------------------------------------------------- pictures

## Where a cable hangs: its points on the wall, in units times zoom.
func _line(c: Array) -> PackedVector2Array:
	var key := "%s.%s" % [c[2], c[3]]
	if not _lines.has(key):
		var a := _jack_at(c[0], "o", Wall.place_in(Wall.kind_of(c[0]), "outs", c[1])) * zoom()
		var b := _jack_at(c[2], "i", Wall.place_in(Wall.kind_of(c[2]), "ins", c[3])) * zoom()
		_lines[key] = _hang(a, b)
	return _lines[key]


func _hang(a: Vector2, b: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sag := (14.0 + a.distance_to(b) * 0.13) * minf(zoom(), 1.2)
	var n := clampi(int(a.distance_to(b) / 14.0), 10, 26)
	for i in n + 1:
		var t := float(i) / n
		pts.append(a.lerp(b, t) + Vector2(0, sin(PI * t) * sag))
	return pts


func _tone(c: Array, i: int) -> Color:
	var col: Color = Wall.CABLES[Wall.carries(App.wall.now(), c[0], c[1])]
	# neighbors of one color are told apart by their shade
	return col.lightened(0.16) if i % 3 == 1 else (col.darkened(0.14) if i % 3 == 2 else col)


func _faded() -> bool:
	for id in _fingers:
		if _fingers[id]["do"] in ["knob", "bars", "lamp"]:
			return true
	return false


func draw_cables(ci: Control) -> void:
	ci.draw_set_transform(-_slide)
	var held := []
	for id in _fingers:
		if _fingers[id]["do"] == "cable" and _fingers[id]["moved"] and not (_fingers[id]["held"] as Array).is_empty():
			held = _fingers[id]["held"]
	var alpha := 0.28 if _faded() else 0.86
	var z := zoom()
	var list: Array = App.wall.now()["cables"]
	var shown := Rect2(_slide, _room()).grow(30.0)
	for i in list.size():
		var c: Array = list[i]
		if not held.is_empty() and held[2] == c[2] and held[3] == c[3]:
			continue
		var pts := _line(c)
		if not shown.intersects(Rect2(pts[0], Vector2.ZERO).expand(pts[-1]).grow(40.0)):
			continue
		var col := Color(_tone(c, i), alpha)
		var wide := (2.2 + 2.6 * absf(float(c[4]))) * z
		ci.draw_polyline(pts, Color(0, 0, 0, 0.32 * alpha), wide + 2.5, true)
		if float(c[4]) >= 0.0:
			ci.draw_polyline(pts, col, wide, true)
		else:                                      # it pulls the other way: striped
			for s in range(0, pts.size() - 1, 2):
				ci.draw_line(pts[s], pts[s + 1], col, wide, true)
		for end: Vector2 in [pts[0], pts[-1]]:
			Draw.disc(ci, end, 6.6 * z, Color(_tone(c, i), 1.0))
			Draw.disc(ci, end, 2.6 * z, Color(0, 0, 0, 0.45))
	if not App.wall.sel_plug.is_empty():
		var p: Array = App.wall.sel_plug
		ci.draw_arc(_jack_at(p[0], "i", Wall.place_in(Wall.kind_of(p[0]), "ins", p[1])) * z, 13.0 * z, 0, TAU, 28, App.color("label"), 2.0, true)


func draw_names(ci: Control) -> void:
	ci.draw_set_transform(-_slide)
	var z := zoom()
	var font := ThemeDB.fallback_font
	var shown := Rect2(_slide, _room())
	var ink := App.color("label")
	var soft := App.color("label_dim").lerp(ink, 0.5)
	var rim := Color(App.color("panel_lo"), 0.85)
	for m: Dictionary in App.wall.now()["mods"]:
		var v: Mod = _mods.get(m["id"])
		if v == null or v.size.x < 20.0 or not shown.intersects(v.get_rect()):
			continue
		for c: Array in Wall.cells(m["kind"]):
			var r: Rect2 = c[2]
			var text := v.name_of(c[0], c[1])
			var fs := roundi(11.5 * z)
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			while w > r.size.x * z - 1.0 and fs > 8:
				fs -= 1
				w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var at := v.position + Vector2(r.get_center().x * z - w * 0.5, (r.end.y - 4.5) * z)
			ci.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, rim)
			ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink if c[0] == "o" else soft)


func draw_lights(ci: Control) -> void:
	ci.draw_set_transform(-_slide)
	var z := zoom()
	var wall: Dictionary = App.wall.now()
	var busy := {}
	for c: Array in wall["cables"]:
		busy["%s.%s" % [c[0], c[1]]] = true
	for m: Dictionary in wall["mods"]:
		var outs: Array = Wall.KINDS[m["kind"]]["outs"]
		if m["kind"] == "out" or not (_mods.has(m["id"]) and Rect2(_slide, _room()).intersects((_mods[m["id"]] as Mod).get_rect())):
			continue
		for i in outs.size():
			if outs[i][2] == "pitch":                  # how high a note is says nothing about how bright
				continue
			var v: float = App.wall.light(m["id"], i)
			if v > 0.03:
				var at := _jack_at(m["id"], "o", i) * z
				var col: Color = Wall.CABLES[outs[i][2]]
				if busy.has("%s.%s" % [m["id"], outs[i][0]]):
					Draw.disc(ci, at, (2.6 + 2.6 * v) * z, Color(col.lightened(0.65), minf(0.25 + v, 1.0)))
				else:
					Draw.disc(ci, at, (1.5 + 5.0 * sqrt(v)) * z, Color(col, minf(0.3 + v, 1.0)))
	var now := Time.get_ticks_msec()
	for b: Array in _blips:
		if not _lines.has(b[0]):
			continue
		var pts: PackedVector2Array = _lines[b[0]]
		var t := clampf((now - int(b[1])) / 240.0, 0.0, 1.0) * (pts.size() - 1)
		var i := mini(int(t), pts.size() - 2)
		Draw.disc(ci, pts[i].lerp(pts[i + 1], t - i), 5.0 * z, Color(1, 1, 1, 0.9))


func _ring(ci: Control, at: Vector2, rad: float, strong: bool = true) -> void:
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	ci.draw_arc(at, rad + 2.0 * pulse, 0, TAU, 30, Color(App.color("hint"), (0.45 + 0.55 * pulse) * (1.0 if strong else 0.45)), 3.0 if strong else 2.0, true)


func _tag(ci: Control, at: Vector2, text: String) -> void:
	var font := ThemeDB.fallback_font
	var w := minf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 20.0, _room().x - 8.0)
	var x := clampf(at.x - w * 0.5, 4.0, _room().x - w - 4.0)
	var y := at.y - 62.0
	if y < 2.0:
		y = at.y + 34.0
	Draw.box(ci, Rect2(x, y, w, 27.0), App.color("label"), 8.0)
	Draw.fit(ci, Vector2(x + w * 0.5, y + 18.5), text, 15, App.color("panel_lo"), w - 12.0)


func draw_top(ci: Control) -> void:
	var z := zoom()
	var hints: Array = App.hint.get("controls", [])
	for h: String in hints:
		var id := _module_of(h)
		if id == "" or Wall.index_of(App.wall.now(), id) < 0:
			continue
		var what := h.get_slice(":", 1).get_slice(".", 1)
		if h.begins_with("in:"):
			_ring(ci, socket_pos(id, "i", what), 15.0 * z)
		elif h.begins_with("out:"):
			_ring(ci, socket_pos(id, "o", what), 15.0 * z)
		elif h.begins_with("knob:"):
			_ring(ci, knob_pos(id, what), 23.0 * z)
		elif h.begins_with("mod:"):
			_frame(ci, App.wall.places()[id])
		else:
			var r := screen_rect(id)
			_frame(ci, Rect2(_unit(r.position), r.size / z))
	for h: String in _checked:
		var id := _module_of(h)
		if h.begins_with("mod:"):
			_frame(ci, App.wall.places().get(id, Rect2()))
		elif id != "":
			_ring(ci, socket_pos(id, "i" if h.begins_with("in:") else "o", h.get_slice(".", 1)), 15.0 * z)
	if _flash != "" and App.wall.places().has(_flash):
		_frame(ci, App.wall.places()[_flash])
	var armed: Array = App.wall.armed
	if not armed.is_empty():
		_ring(ci, socket_pos(armed[0], armed[1], armed[2]), 14.0 * z)
		_partners(ci, armed)
		_tag(ci, socket_pos(armed[0], armed[1], armed[2]), _jack_words(armed))
	for id in _fingers:
		_draw_finger(ci, _fingers[id])
	# there is more to the left, or to the right
	var all := Wall.extent(App.wall.now()).x * z
	for side: Array in [[_slide.x > 8.0, 13.0, -1.0], [_slide.x + _room().x < all - 8.0, _room().x - 13.0, 1.0]]:
		if side[0]:
			var c := Vector2(side[1], _room().y * 0.5)
			Draw.disc(ci, c, 12.0, Color(App.color("panel_lo"), 0.75))
			ci.draw_polyline(PackedVector2Array([c + Vector2(-3.0 * side[2], -6), c + Vector2(4.0 * side[2], 0), c + Vector2(-3.0 * side[2], 6)]), App.color("label"), 2.5, true)


func _frame(ci: Control, r: Rect2) -> void:
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	Draw.box(ci, Rect2(_screen(r.position), r.size * zoom()).grow(1.0 + 2.0 * pulse), Color.TRANSPARENT, 11.0, 3.0, Color(App.color("hint"), snappedf(0.45 + 0.55 * pulse, 0.1)))


## Where could the other end go? What it is meant for shines brighter.
func _partners(ci: Control, from: Array) -> void:
	var side: String = "i" if from[1] == "o" else "o"
	var carries := Wall.carries(App.wall.now(), from[0], from[2]) if from[1] == "o" else String(Wall.KINDS[Wall.kind_of(from[0])]["ins"][Wall.place_in(Wall.kind_of(from[0]), "ins", from[2])][2])
	for m: Dictionary in App.wall.now()["mods"]:
		var list: Array = Wall.KINDS[m["kind"]]["ins" if side == "i" else "outs"]
		for i in list.size():
			if side == "i" and not Wall.cable_into(App.wall.now(), m["id"], list[i][0]).is_empty():
				continue
			var fits: bool = list[i][2] == carries or (carries == "slow" and list[i][2] == "move") or (carries == "move" and list[i][2] == "slow")
			if fits:
				_ring(ci, _screen(_jack_at(m["id"], side, i)), 13.0 * zoom(), false)


## A socket in words: "Saw: bright and buzzing".
func _jack_words(j: Array) -> String:
	var kind := Wall.kind_of(j[0])
	var list: Array = Wall.KINDS[kind]["outs" if j[1] == "o" else "ins"]
	var i := Wall.place_in(kind, "outs" if j[1] == "o" else "ins", j[2])
	var name: String = list[i][1]
	if kind == "hits" and i < 8:
		name = App.drum_name(i)
	return "%s: %s" % [name, list[i][3]]


func _draw_finger(ci: Control, f: Dictionary) -> void:
	var w: Dictionary = f["what"]
	match String(f["do"]):
		"knob":
			var m := Wall.find(App.wall.now(), w["id"])
			if not m.is_empty():
				_tag(ci, knob_pos(w["id"], w["name"]), "%s  %s" % [Wall.KINDS[m["kind"]]["knobs"][w["i"]][1], _value(m, w["i"])])
		"bars":
			var m := Wall.find(App.wall.now(), w["id"])
			if not m.is_empty() and f.has("step"):
				var n := Wall.step_note(float(m["d"][f["step"]]), 1 + clampi(int(float(m["k"][1]) * 3.0), 0, 2), int(App.song["key"]), String(App.song["scale"]))
				_tag(ci, f["pos"], "Step %d  %s" % [int(f["step"]) + 1, Theory.note_name(n)])
		"lift":
			var gap := _gap_at(f["pos"], w["id"])
			var y: float = gap["row"] * (Wall.HEIGHT + Wall.GAP)
			var a := _screen(Vector2(float(gap["x"]) - Wall.GAP * 0.5, y))
			ci.draw_line(a, a + Vector2(0, Wall.HEIGHT * zoom()), App.color("hint"), 4.0)
			var r: Rect2 = App.wall.places().get(w["id"], Rect2())
			var tint: Color = Wall.TINTS[Wall.KINDS[Wall.kind_of(w["id"])]["group"]]
			var box := Rect2((f["pos"] as Vector2) - Vector2(r.size.x * 0.5, 12.0) * zoom(), r.size * zoom())
			Draw.box(ci, box, Color(tint, 0.3), 10.0)
			Draw.fit(ci, Vector2(box.get_center().x, box.position.y + 16.0), Wall.title(Wall.find(App.wall.now(), w["id"])), 14, App.color("label"), box.size.x - 8.0)
		"cable":
			if not f["moved"]:
				return
			var held: Array = f["held"]
			var from: Array = [held[0], "o", held[1]] if not held.is_empty() else f["from"]
			var side: String = "i" if from[1] == "o" else "o"
			var at: Vector2 = f["pos"]
			_partners(ci, from)
			var to := _near(at, side)
			if not to.is_empty():
				at = socket_pos(to["id"], side, to["name"])
				_ring(ci, at, 15.0 * zoom())
				_tag(ci, at, "%s  %s" % [Wall.title(Wall.find(App.wall.now(), to["id"])), _jack_words([to["id"], side, to["name"]])])
			var a := socket_pos(from[0], from[1], from[2])
			var col: Color = Wall.CABLES[Wall.carries(App.wall.now(), from[0], from[2])] if from[1] == "o" else App.color("label")
			var pts := _hang(a, at)
			ci.draw_polyline(pts, Color(0, 0, 0, 0.35), 7.0 * zoom(), true)
			ci.draw_polyline(pts, col, 4.6 * zoom(), true)
			Draw.disc(ci, a, 6.6 * zoom(), col)
			Draw.disc(ci, at, 7.5 * zoom(), col)


func _value(m: Dictionary, i: int) -> String:
	match String(Wall.KINDS[m["kind"]]["knobs"][i][3]):
		"pad": return App.drum_name(clampi(int(float(m["k"][i]) * 8.0), 0, 7))
		"slot":
			var s := clampi(int(float(m["k"][i]) * 8.0), 0, 7)
			return "%d  %s" % [s + 1, App.song["slots"][s]["name"]]
	return Wall.knob_text(m, i)


# -------------------------------------------------------------- notes in the margin

func _show_bubble() -> void:
	var b := _bubble
	if not _checked.is_empty():
		pass
	elif App.wall.sel != "" and Wall.index_of(App.wall.now(), App.wall.sel) >= 0:
		var m := Wall.find(App.wall.now(), App.wall.sel)
		b.title = Wall.title(m)
		b.words = String(Wall.KINDS[m["kind"]]["about"])
	elif not App.wall.sel_plug.is_empty() and not Wall.cable_into(App.wall.now(), App.wall.sel_plug[0], App.wall.sel_plug[1]).is_empty():
		var c: Array = Wall.cable_into(App.wall.now(), App.wall.sel_plug[0], App.wall.sel_plug[1])
		var a := Wall.find(App.wall.now(), c[0])
		var z := Wall.find(App.wall.now(), c[2])
		b.title = "%s of %s  >  %s of %s" % [_short([c[0], "o", c[1]]), Wall.title(a), _short([c[2], "i", c[3]]), Wall.title(z)]
		b.words = "This cable carries %s. The slider says how strongly it pulls." % Wall.CARRIES[Wall.carries(App.wall.now(), c[0], c[1])]
	else:
		b.visible = false
		return
	b.visible = true
	_place_bubble()


func _short(j: Array) -> String:
	return _jack_words(j).get_slice(":", 0)


func _place_bubble() -> void:
	var b := _bubble
	if not b.visible:
		return
	var near := Rect2(_room() * 0.5, Vector2.ZERO)
	var id: String = App.wall.sel if App.wall.sel != "" else (App.wall.sel_plug[0] if not App.wall.sel_plug.is_empty() else "")
	if not _checked.is_empty():
		id = _module_of(_checked[0])
	if App.wall.places().has(id):
		var r: Rect2 = App.wall.places()[id]
		near = Rect2(_screen(r.position), r.size * zoom())
	var w := minf(322.0, _room().x - 8.0)
	var font := ThemeDB.fallback_font
	var words_h := minf(font.get_multiline_string_size(b.words, HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, 13).y, 76.0)
	var buttons: bool = _checked.is_empty() and App.wall.sel != "out"
	var h := 30.0 + words_h + (44.0 if buttons else 6.0)
	var x := clampf(near.get_center().x - w * 0.5, 4.0, maxf(_room().x - w - 4.0, 4.0))
	# beside the row it talks about: below the upper one, above the lower one
	var y := near.end.y + 4.0
	if y + h > _room().y:
		y = near.position.y - h - 4.0
	if y < 0.0:                                   # no room at either side: next to it then
		y = clampf(near.get_center().y - h * 0.5, 2.0, maxf(_room().y - h - 2.0, 2.0))
		x = near.end.x + 6.0 if near.end.x + w + 10.0 < _room().x else near.position.x - w - 6.0
		x = clampf(x, 4.0, maxf(_room().x - w - 4.0, 4.0))
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	b.arrange()


## Follow the sound back from OUT and say where it stops.
func _check() -> void:
	_say_nothing()
	App.wall.look()
	var v: Array = App.wall.why()
	_checked = v.slice(1)
	if _checked.is_empty():
		_checked = ["mod:out"]
	_bubble.title = "CHECK"
	_bubble.words = v[0]
	_bubble.visible = true
	var id := _module_of(_checked[0])
	if not in_view(id):
		show_module(id)
	_show_bubble()
	_place_bubble()
	_top.queue_redraw()


func _draw() -> void:
	Draw.box(self, Rect2(Vector2.ZERO, _room()), App.color("panel_lo"), 8.0)
	# the rails the modules hang on
	var z := zoom()
	for r in Wall.ROWS:
		for y: float in [3.0, Wall.HEIGHT - 6.0]:
			var at := (r * (Wall.HEIGHT + Wall.GAP) + y) * z - _slide.y
			draw_rect(Rect2(0, at, _room().x, 3.0), App.color("panel"))
	if not App.wall.is_on():
		Draw.label(self, _room() - Vector2(12.0, 10.0), "POWER is off", 13, App.color("hint"), 2)
