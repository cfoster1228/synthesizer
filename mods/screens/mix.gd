extends "res://core/screen_mod.gd"
## The stage: where every part stands. Left and right is its pan, how wide it
## is drawn is its width, the front is dry and the back is deep in the Space.
## The bigger, the louder. While the pump works, everybody ducks.

const Chain = preload("res://core/chain.gd")
const TINTS: PackedStringArray = ["c", "a", "d", "c", "b", "b", "c", "ink"]
var _glow := PackedFloat32Array()
var _out := 0.0


func title() -> String:
	return "Mixer"


func kind() -> String:
	return "mix"


func start() -> void:
	_glow.resize(12)


func update(dt: float) -> void:
	_out = maxf(_out - dt * 1.5, level())
	for i in 12:
		_glow[i] = maxf(_glow[i] - dt * 3.0, 0.0)
	# the faders below empty the meters; take what is there first
	for i in 8:
		_glow[i] = maxf(_glow[i], minf(sqrt(app.engine.part_peak[i]), 1.0))
	for i in 4:
		_glow[8 + i] = maxf(_glow[8 + i], minf(sqrt(app.engine.tape_peak[i]), 1.0))


func draw(c: CanvasItem) -> void:
	header(c, "MIXER", "%d bpm" % int(app.song["bpm"]))
	var floor_y := h - 26.0
	var back := 46.0
	var room := w - 96.0
	# the stage, seen from the hall
	c.draw_colored_polygon(PackedVector2Array([Vector2(12, floor_y), Vector2(48, back + 14.0), Vector2(room - 36.0, back + 14.0), Vector2(room, floor_y)]), Color(col("dim"), 0.16))
	for i in range(1, 4):
		var t := i / 4.0
		c.draw_line(Vector2(lerpf(12, 48, t), lerpf(floor_y, back + 14.0, t)), Vector2(lerpf(room, room - 36.0, t), lerpf(floor_y, back + 14.0, t)), Color(col("dim"), 0.2), 1.0)
	c.draw_line(Vector2(room * 0.5 + 6.0, floor_y), Vector2(room * 0.5 + 6.0, back + 14.0), Color(col("dim"), 0.25), 1.0)
	var pump: float = app.engine.pump_now
	var names: Array = app.song.get("track_names", [])
	# those in the back first
	var order := range(12)
	order.sort_custom(func(a, b): return _send(a) > _send(b))
	for i: int in order:
		var part := i < 8
		var p: Dictionary = app.song["parts"][Chain.PARTS[i]] if part else {}
		var lv := float(p["level"]) if part else float(app.song["levels"][i - 8])
		var mute: bool = int(p["mute"]) != 0 if part else int(app.song["mutes"][i - 8]) != 0
		var used: bool = _glow[i] > 0.01 or (part and app.sel_part == i) or (not part and app.engine.tape_has(i - 8))
		if not used:
			continue
		var pan := float(p["pan"]) if part else float(app.song["pans"][i - 8])
		var depth := clampf(_send(i) * 0.5 * (0.4 + float(app.song["space"])), 0.0, 1.0)
		var y := lerpf(floor_y - 12.0, back + 26.0, depth)
		# parts with the same pan stand in a row, a step apart
		var shift := ((i % 4) - 1.5) * 34.0 if absf(pan) < 0.05 else 0.0
		var x := room * 0.5 + 6.0 + (pan * (room * 0.42) + shift) * (1.0 - depth * 0.18)
		var size := (6.0 + 17.0 * lv) * (1.0 - depth * 0.25)
		if part and int(p.get("pump", 0)) != 0:
			size *= 0.55 + 0.45 * pump
		var tint: Color = col(TINTS[i]) if part else col("dim").lightened(0.25)
		if mute:
			tint = Color(tint, 0.25)
		var wide := float(p.get("width", 0.0)) * 46.0 if part else 0.0
		if wide > 1.0:
			c.draw_line(Vector2(x - wide - size, y), Vector2(x + wide + size, y), Color(tint, 0.35), size * 0.7, true)
		if _glow[i] > 0.02 and not mute:
			dot(c, Vector2(x, y), size * (1.0 + _glow[i] * 0.45), Color(tint, 0.3))
		dot(c, Vector2(x, y), size, tint)
		var label: String = Chain.PART_NAMES[i] if part else (String(names[i - 8]) if i - 8 < names.size() else "T%d" % (i - 7))
		text(c, Vector2(x, y + 4.0), label.left(5), 9, col("bg"), 1)
	text(c, Vector2(14, h - 8), "front: dry", 10, col("dim"))
	text(c, Vector2(room, h - 8), "back: in the Space", 10, col("dim"), 2)
	# the way out
	var mx := w - 44.0
	var top := 42.0
	var travel := h - top - 34.0
	c.draw_rect(Rect2(mx - 10, top, 20, travel), Color(col("dim"), 0.25))
	var oh := travel * clampf(sqrt(_out), 0.0, 1.0)
	c.draw_rect(Rect2(mx - 10, top + travel - oh, 20, oh), col("b") if _out < 0.95 else col("a"))
	var vy := top + travel * (1.0 - float(app.song["master"]))
	c.draw_colored_polygon(PackedVector2Array([Vector2(mx + 14, vy), Vector2(mx + 23, vy - 6), Vector2(mx + 23, vy + 6)]), col("c"))
	text(c, Vector2(mx, h - 8), "OUT", 10, col("dim"), 1)


func _send(i: int) -> float:
	return float(app.song["parts"][Chain.PARTS[i]]["send"]) if i < 8 else 0.6
