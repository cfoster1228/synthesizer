extends "res://ui/widgets.gd".Widget
## What can be done to the tape once something is on it: ten tiles in place of the
## keys. They work on the chosen track, in the bars of the loop.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")

const TILES := [
	["back", "BACKWARDS", "last comes first"], ["half", "HALF SPEED", "an octave lower"], ["earlier", "EARLIER", "by one step"],
	["fade_in", "FADE IN", "out of nothing"], ["again", "AGAIN", "a copy behind it"],
	["bounce", "ALL ON ONE", "onto track %d"], ["double", "DOUBLE SPEED", "an octave higher"], ["later", "LATER", "by one step"],
	["fade_out", "FADE OUT", "into nothing"], ["undo", "UNDO", "take it back"],
]
var _glow := PackedFloat32Array()


func _init() -> void:
	super()
	hint_name = "trick_tiles"
	_glow.resize(TILES.size())


func _rect(i: int) -> Rect2:
	var cw := size.x / 5.0
	var ch := size.y / 2.0
	@warning_ignore("integer_division")
	return Rect2((i % 5) * cw + 3.0, (i / 5) * ch + 2.0, cw - 6.0, ch - 4.0)


func _pointer(_id: int, pos: Vector2, phase: int) -> void:
	if phase != W.DOWN:
		return
	for i in TILES.size():
		if _rect(i).has_point(pos):
			App.buzz(0.6)
			_glow[i] = 1.0
			App.tape_trick(String(TILES[i][0]))


func _process(dt: float) -> void:
	if not visible:
		return
	var busy := false
	for i in _glow.size():
		if _glow[i] > 0.0:
			_glow[i] = maxf(_glow[i] - dt * 2.4, 0.0)
			busy = true
	if busy or not (App.hint.get("controls", []) as Array).is_empty():
		queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	var hints: Array = App.hint.get("controls", [])
	for i in TILES.size():
		var r := _rect(i)
		var what := String(TILES[i][0])
		var tint := App.color(W.KNOB_KEYS[(i % 5) % 4])
		Draw.box(self, r, App.color("button").lerp(tint, 0.0 if what == "undo" else 0.16 + 0.5 * _glow[i]), 11.0)
		var d := clampf(r.size.y * 0.52, 22.0, 52.0)
		var c := Vector2(r.position.x + d * 0.5 + 11.0, r.get_center().y)
		_sign(what, c, d, App.color("label"))
		var tx := c.x + d * 0.5 + 9.0
		var room := r.end.x - tx - 6.0
		var about := String(TILES[i][2])
		if about.contains("%d"):
			about = about % (int(App.song["track"]) + 1)
		Draw.fit(self, Vector2(tx, c.y + (0.0 if r.size.y > 44.0 else 5.0)), TILES[i][1], 14, App.color("label"), room, 0)
		if r.size.y > 44.0:
			Draw.fit(self, Vector2(tx, c.y + 15.0), about, 11, App.color("label_dim"), room, 0)
		if hints.has("trick_" + what) or hinted():
			Draw.box(self, r.grow(1.0), Color.TRANSPARENT, 12.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))


## A picture of what happens to the tape.
func _sign(what: String, c: Vector2, d: float, ink: Color) -> void:
	var h := d * 0.34
	var thick := 2.5
	match what:
		"back":
			for q in 2:
				var x := c.x - h + q * h
				draw_colored_polygon(PackedVector2Array([Vector2(x, c.y), Vector2(x + h, c.y - h), Vector2(x + h, c.y + h)]), ink)
		"half", "double":
			Draw.label(self, c + Vector2(0, d * 0.24), "1/2" if what == "half" else "x 2", int(d * 0.56), ink, 1)
		"earlier", "later":
			var s := -1.0 if what == "earlier" else 1.0
			for q in 3:
				draw_line(c + Vector2(s * (-h + q * h * 0.5), -h), c + Vector2(s * (-h + q * h * 0.5), h), Color(ink, 0.3 + 0.2 * q), thick)
			draw_colored_polygon(PackedVector2Array([c + Vector2(s * h * 1.2, 0), c + Vector2(s * h * 0.3, -h * 0.75), c + Vector2(s * h * 0.3, h * 0.75)]), ink)
		"fade_in", "fade_out":
			var s := 1.0 if what == "fade_in" else -1.0
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * h * 1.25, 0), c + Vector2(s * h * 1.25, -h), c + Vector2(s * h * 1.25, h)]), ink)
		"again":
			Draw.box(self, Rect2(c + Vector2(-h * 1.3, -h * 0.7), Vector2(h * 1.2, h * 1.4)), ink, 3.0)
			Draw.box(self, Rect2(c + Vector2(h * 0.1, -h * 0.7), Vector2(h * 1.2, h * 1.4)), Color.TRANSPARENT, 3.0, 2.0, ink)
		"bounce":
			for q in 4:
				draw_line(c + Vector2(-h * 1.2, (q - 1.5) * h * 0.62), c + Vector2(h * 0.3, 0), Color(ink, 0.75), 2.0, true)
			draw_line(c + Vector2(h * 0.3, 0), c + Vector2(h * 1.3, 0), ink, 4.0, true)
		"undo":
			draw_arc(c, h * 0.94, -PI * 0.9, PI * 0.5, 18, ink, thick, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-d * 0.52, -d * 0.02), c + Vector2(-d * 0.12, -d * 0.02), c + Vector2(-d * 0.32, d * 0.24)]), ink)
