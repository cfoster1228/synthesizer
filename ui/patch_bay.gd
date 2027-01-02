extends "res://ui/widgets.gd".Widget
## The patch bay of a sound, in place of the screen and two of the knobs: nine
## sources above, the sound's knobs, its pitch and its level below. Drag a cable from
## one to the other, or tap one and then the other. Pull the plug away to take it out.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const Plugs = preload("res://core/patch_cables.gd")

## One color for each source.
const COLORS: Array[Color] = [
	Color("5fd6b5"), Color("f6c453"), Color("ff6b5c"), Color("7cb7ff"), Color("ff9f45"),
	Color("45cbe8"), Color("b48cff"), Color("ff86b8"), Color("93db5b"),
]

## Room for a line of text at the top, next to the names of the pages.
var head := 34.0
## How wide that line may be.
var head_width := 300.0

var _drag: Dictionary = {}               # finger -> {source, from, pos, start, amount}
var _armed := -1                         # a source that was tapped and waits for its socket
var _told := -1                          # the source the line at the top explains
var _now := PackedFloat32Array()         # what the sources give at this moment


func _init() -> void:
	super()
	hint_name = "patch_bay"


func _cables() -> Dictionary:
	return App.slot()["cables"]


func _sockets() -> PackedStringArray:
	return Plugs.sockets(App.engine_info()["knobs"])


func _rad() -> float:
	return clampf((size.y - head) * 0.07, 9.0, 15.0)


func _source_pos(s: int) -> Vector2:
	return Vector2(size.x * (s + 0.5) / Plugs.SOURCES.size(), head + _rad() + 19.0)


func _socket_pos(j: int) -> Vector2:
	return Vector2(size.x * (j + 0.5) / _sockets().size(), size.y - _rad() - 21.0)


func _source_at(x: float) -> int:
	return clampi(int(x / size.x * Plugs.SOURCES.size()), 0, Plugs.SOURCES.size() - 1)


func _socket_at(x: float) -> int:
	return clampi(int(x / size.x * _sockets().size()), 0, _sockets().size() - 1)


func _middle() -> float:
	return (_source_pos(0).y + _socket_pos(0).y) * 0.5


func _pointer(id: int, pos: Vector2, phase: int) -> void:
	var names := _sockets()
	if phase == W.DOWN:
		App.buzz(0.3)
		if pos.y < _middle():
			var s := _source_at(pos.x)
			_told = s
			_drag[id] = {"source": s, "from": "", "pos": pos, "start": pos, "amount": 0.0}
		else:
			var socket := names[_socket_at(pos.x)]
			App.sel_socket = socket
			_told = -1
			if _armed >= 0:
				_plug(socket, _armed)
				_armed = -1
			elif _cables().has(socket):
				var c: Array = _cables()[socket]
				_drag[id] = {"source": Plugs.source_index(String(c[0])), "from": socket, "pos": pos, "start": pos, "amount": float(c[1])}
			App.changed.emit("knobs")
	elif phase == W.MOVE and _drag.has(id):
		_drag[id]["pos"] = pos
	elif phase == W.UP and _drag.has(id):
		var d: Dictionary = _drag[id]
		_drag.erase(id)
		var moved: bool = (d["start"] as Vector2).distance_to(pos) > 14.0
		if not moved:
			if String(d["from"]) == "":              # only a tap: it waits for a tap on a socket
				_armed = -1 if _armed == int(d["source"]) else int(d["source"])
		elif pos.y > _middle() and pos.y < size.y + 30.0:
			var socket := names[_socket_at(pos.x)]
			if String(d["from"]) != socket:
				if String(d["from"]) != "":
					App.set_plug(String(d["from"]), "")
				_plug(socket, int(d["source"]), float(d["amount"]) if String(d["from"]) != "" else 9.0)
			_armed = -1
		elif String(d["from"]) != "":
			App.set_plug(String(d["from"]), "")       # pulled out
			App.hear_plugs()
	queue_redraw()


## Without an amount it pulls as strongly as is usual there.
func _plug(socket: String, source: int, amount: float = 9.0) -> void:
	App.set_plug(socket, String(Plugs.SOURCES[source]["id"]), amount)
	App.sel_socket = socket
	_told = -1
	App.buzz(0.5)
	App.hear_plugs()


func _process(_dt: float) -> void:
	if not visible:
		return
	# the lights follow the sound; while nothing sounds the picture rests, and so does the battery
	var sounding: bool = App.engine.playing or not App.sounding_notes().is_empty()
	if sounding:
		_now = App.plug_sources()
	elif not _now.is_empty():
		_now = PackedFloat32Array()
		queue_redraw()
	if sounding or not _drag.is_empty() or _armed >= 0 or not (App.hint.get("controls", []) as Array).is_empty():
		queue_redraw()


func _cable(a: Vector2, b: Vector2, col: Color, amount: float) -> void:
	var pts := PackedVector2Array()
	var sag := 12.0 + absf(a.x - b.x) * 0.08
	for i in 25:
		var t := i / 24.0
		pts.append(a.lerp(b, t) + Vector2(0, sin(PI * t) * sag * (1.0 - absf(t - 0.5) * 0.4)))
	var width := 2.0 + absf(amount) * 5.0
	draw_polyline(pts, Color(0, 0, 0, 0.35), width + 3.0, true)
	if amount >= 0.0:
		draw_polyline(pts, col, width, true)
	else:                                     # it pulls the other way: striped
		for i in range(0, 24, 2):
			draw_line(pts[i], pts[i + 1], col, width, true)


## The line at the top: what is chosen, in words.
func _words() -> String:
	if _armed >= 0:
		return "%s: %s. Now tap where it goes." % [Plugs.SOURCES[_armed]["name"], Plugs.SOURCES[_armed]["about"]]
	if _told >= 0:
		return "%s: %s." % [Plugs.SOURCES[_told]["name"], Plugs.SOURCES[_told]["about"]]
	var c: Dictionary = _cables()
	if c.has(App.sel_socket):
		var s: Dictionary = Plugs.SOURCES[Plugs.source_index(String(c[App.sel_socket][0]))]
		return "%s pulls %s: %s." % [s["name"], Plugs.socket_name(App.sel_socket, App.engine_info()["knobs"]), s["about"]]
	return "Drag a cable from the top row to the bottom row." if c.is_empty() else "Tap a plug to set how strongly it pulls."


func _draw() -> void:
	Draw.box(self, Rect2(0, head, size.x, size.y - head), App.color("panel_lo"), 10.0)
	var ink := App.color("label")
	var dim := App.color("label_dim")
	var font := ThemeDB.fallback_font
	var words := _words()
	var fs := 13
	if font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > head_width - 8.0:
		fs = 12
		draw_multiline_string(font, Vector2(4, 13), words, HORIZONTAL_ALIGNMENT_LEFT, head_width - 8.0, fs, 2, ink)
	else:
		Draw.label(self, Vector2(4, head * 0.5 + 5.0), words, fs, ink)
	var rad := _rad()
	var names := _sockets()
	var plugs := _cables()
	var knobs: Array = App.engine_info()["knobs"]
	var held: Array = []
	for id in _drag:
		held.append(String(_drag[id]["from"]))
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	var hints: Array = App.hint.get("controls", [])
	for s in Plugs.SOURCES.size():
		var p := _source_pos(s)
		var col := COLORS[s]
		var v := clampf(_now[s + 1], -1.0, 1.0) if _now.size() > s + 1 else 0.0
		Draw.disc(self, p, rad + 3.0, col)
		Draw.disc(self, p, rad - 0.5, App.color("panel_lo"))
		Draw.disc(self, p, (rad - 2.5) * sqrt(0.16 + 0.84 * absf(v)), col if v >= 0.0 else col.darkened(0.45))
		if s == _armed or hints.has("plug_" + String(Plugs.SOURCES[s]["id"])):
			draw_arc(p, rad + 7.0, 0, TAU, 32, Color(App.color("hint"), 0.45 + 0.55 * pulse), 3.0, true)
		Draw.fit(self, p + Vector2(0, -rad - 8.0), Plugs.SOURCES[s]["name"], 11, ink, size.x / Plugs.SOURCES.size() - 3.0)
	for j in names.size():
		var p := _socket_pos(j)
		var picked: bool = names[j] == App.sel_socket
		Draw.disc(self, p, rad + 2.0, App.color("button_on") if picked else App.color("button").lightened(0.1))
		Draw.disc(self, p, rad - 1.5, App.color("panel_lo"))
		if _armed >= 0 or hints.has("socket_" + names[j]):
			draw_arc(p, rad + 6.0, 0, TAU, 32, Color(App.color("hint"), 0.45 + 0.55 * pulse), 2.5, true)
		Draw.fit(self, p + Vector2(0, rad + 16.0), Plugs.socket_name(names[j], knobs), 11, ink if picked else dim, size.x / names.size() - 3.0)
	for j in names.size():
		if plugs.has(names[j]) and not held.has(names[j]):
			var s := Plugs.source_index(String(plugs[names[j]][0]))
			_cable(_source_pos(s), _socket_pos(j), COLORS[s], float(plugs[names[j]][1]))
			Draw.disc(self, _socket_pos(j), rad * 0.62, COLORS[s])
	for id in _drag:
		var d: Dictionary = _drag[id]
		var s := int(d["source"])
		_cable(_source_pos(s), d["pos"], COLORS[s], float(d["amount"]) if String(d["from"]) != "" else 0.35)
		Draw.disc(self, d["pos"], rad * 0.7, COLORS[s])
	if hinted():
		draw_hint(Rect2(0, head, size.x, size.y - head), 10.0)
