extends RefCounted
## Base for everything shown on Sprocket's screen.
##
## To make your own screen, create a file that starts with
##     extends "res://core/screen_mod.gd"
## override the functions you need, and drop it into the mods/screens folder
## (see docs/MODDING.md). All functions are optional.
##
## Drawing uses Godot's normal 2D drawing calls on the canvas `c`:
## c.draw_line(), c.draw_circle(), c.draw_rect(), c.draw_arc(),
## c.draw_polyline(), c.draw_colored_polygon(), plus the helpers below.
## The top-left corner of the screen is (0, 0); its size is w by h.

## Width and height of the screen in drawing units.
var w := 480.0
var h := 240.0
## The running instrument. app.song holds the project, app.engine the audio.
var app: Node
## Seconds since this screen was shown.
var time := 0.0


## Name shown in the screen list.
func title() -> String:
	return "Untitled"


## "visual" screens appear in the visuals list. Any other value replaces a
## built-in screen: "synth:sawmill", "synth:glass", "synth:string",
## "synth:pipes", "synth:sampler", "drum", "fam", "seq", "tape", "fx", "mix".
func kind() -> String:
	return "visual"


## Called when the screen appears.
func start() -> void:
	pass


## A note started. `note` is a MIDI number (60 = middle C), `vel` is 0..1.
func note_on(_note: int, _vel: float) -> void:
	pass


func note_off(_note: int) -> void:
	pass


## A drum was hit (0 kick, 1 snare, 2 hat, 3 open hat, 4 clap, 5 tom, 6 tick, 7 bell).
func drum(_index: int) -> void:
	pass


## FAM's kick was hit, by hand or by its pattern. `vel` is 0..1.
func kick(_vel: float) -> void:
	pass


## FAM's voice played a note, by hand or by its pattern.
func voice(_note: int) -> void:
	pass


## The sequencer reached a new step (0..15) while playing.
func beat(_step: int) -> void:
	pass


## Called every frame before draw. `dt` is the time since the last frame.
func update(_dt: float) -> void:
	pass


## Draw the screen.
func draw(_c: CanvasItem) -> void:
	pass


## The screen was touched or clicked at `pos`.
func touch(_pos: Vector2, _pressed: bool) -> void:
	pass


# ------------------------------------------------------------------ helpers

## A color from the current theme: "ink", "dim", "bg", "a", "b", "c", "d".
func col(which: String) -> Color:
	return app.color("screen_" + which)


## Draw text. align: 0 left, 1 center, 2 right (around `pos.x`).
func text(c: CanvasItem, pos: Vector2, s: String, size: int = 14, color: Color = Color.WHITE, align: int = 0) -> void:
	var font := ThemeDB.fallback_font
	var p := pos
	if align != 0:
		var width := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		p.x -= width * (0.5 if align == 1 else 1.0)
	c.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## The most recent sound wave leaving the instrument (about 1000 numbers
## between -1 and 1). Great for oscilloscopes.
func wave() -> PackedFloat32Array:
	return app.scope_snapshot()


## How loud the output is right now, 0..1.
func level() -> float:
	return clampf(app.engine.out_peak, 0.0, 1.0)


## MIDI numbers of the notes sounding right now.
func notes() -> Array:
	return app.sounding_notes()


## Tempo in beats per minute.
func bpm() -> float:
	return app.engine.bpm


## Which FX pads are sounding right now, as a list of numbers from 0 to 11.
func pads_held() -> PackedInt32Array:
	var out := PackedInt32Array()
	var bits: int = app.engine.fx_now()
	for i in 12:
		if (bits >> i) & 1 == 1:
			out.append(i)
	return out


func is_playing() -> bool:
	return app.engine.playing


## A title line across the top of the screen.
func header(c: CanvasItem, left: String, right: String = "") -> void:
	text(c, Vector2(12, 20), left, 13, col("ink"))
	if right != "":
		text(c, Vector2(w - 12, 20), right, 11, col("dim"), 2)
	c.draw_line(Vector2(12, 28), Vector2(w - 12, 28), Color(col("dim"), 0.5), 1.0)


## A filled rounded rectangle.
func rounded(c: CanvasItem, rect: Rect2, radius: float, color: Color) -> void:
	var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.5 - 0.05)     # corners must not touch
	if r < 0.5 or rect.size.x < 1.0 or rect.size.y < 1.0:
		c.draw_rect(rect, color)
		return
	var pts := PackedVector2Array()
	var corners := [
		[rect.position + Vector2(rect.size.x - r, r), -PI * 0.5],
		[rect.position + rect.size - Vector2(r, r), 0.0],
		[rect.position + Vector2(r, rect.size.y - r), PI * 0.5],
		[rect.position + Vector2(r, r), PI],
	]
	for corner in corners:
		var center: Vector2 = corner[0]
		var from: float = corner[1]
		for i in 6:
			var a := from + PI * 0.5 * i / 5.0
			pts.append(center + Vector2(cos(a), sin(a)) * r)
	c.draw_colored_polygon(pts, color)
