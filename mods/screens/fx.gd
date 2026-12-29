extends "res://core/screen_mod.gd"
## The FX rack: the sound as it leaves the instrument, the effects held right
## now, and the pads remembered on the tape.

const Rack = preload("res://core/rack.gd")
const NAMES_OF: PackedStringArray = ["a", "b", "c", "d"]
var _lane := PackedFloat32Array()
var _seen := ""
var _glow := PackedFloat32Array()


func start() -> void:
	_glow.resize(24)


func title() -> String:
	return "FX Rack"


func kind() -> String:
	return "fx"


func update(dt: float) -> void:
	for i in _glow.size():
		_glow[i] = maxf(_glow[i] - dt * 4.0, 0.0)
	for i in pads_held():
		_glow[i] = 1.0
	var e = app.engine
	var now := "%d %d %d" % [e.loop_a, e.loop_b, e.fx_version()]
	if now != _seen:
		_seen = now
		_lane = e.fx_view(e.loop_a, e.loop_b, 128)


func draw(c: CanvasItem) -> void:
	var fx: int = app.sel_fx
	header(c, app.fx_name(fx), "FX")
	var lane_h := 40.0
	var area := Rect2(12, 32, w - 24.0, h - lane_h - 56.0)
	# the sound wave, tinted by whatever is held
	var data := wave()
	var tint := col("ink")
	var held := 0
	for i in _glow.size():
		if _glow[i] > 0.02:
			tint = tint.lerp(col(NAMES_OF[i % 4]), _glow[i] * 0.8)
			held += 1
	if data.size() > 300:
		var pts := PackedVector2Array()
		var from := 0
		for i in 700:                   # begin at a rising edge so the wave stands still
			if data[i] <= 0.0 and data[i + 1] > 0.0:
				from = i
				break
		var span := mini(data.size() - from - 1, 900)
		for i in 161:
			var v := data[from + int(i / 160.0 * span)]
			pts.append(Vector2(area.position.x + area.size.x * i / 160.0, area.get_center().y - clampf(v, -1.0, 1.0) * area.size.y * 0.5))
		if held > 0:
			c.draw_polyline(pts, Color(tint, 0.25), 7.0, true)
		c.draw_polyline(pts, tint, 2.2, true)
	if held == 0:
		text(c, Vector2(w * 0.5, area.position.y + 12.0), app.fx_about(fx), 12, col("dim"), 1)
	else:
		var names: PackedStringArray = []
		for i in _glow.size():
			if _glow[i] > 0.5:
				names.append((Rack.NAMES[i] if i < 12 else Rack.NAMES2[i - 12]).to_upper())
		text(c, Vector2(w * 0.5, area.position.y + 12.0), "  +  ".join(names), 13, tint, 1)
	if held == 0 and not is_playing() and level() < 0.001:
		rounded(c, Rect2(w * 0.5 - 110.0, area.get_center().y - 12.0, 220.0, 24.0), 6.0, col("bg"))
		text(c, Vector2(w * 0.5, area.get_center().y + 4.0), "press PLAY, then hold some pads", 13, col("dim"), 1)
	# the pads on tape, over one trip round the loop
	var ly := h - lane_h - 16.0
	var box := Rect2(12, ly, w - 24.0, lane_h)
	rounded(c, box, 5.0, Color(col("dim"), 0.16))
	var any := false
	if _lane.size() == 128:
		var cw := box.size.x / 128.0
		var rh := box.size.y / 24.0
		for x in 128:
			var bits := int(_lane[x])
			if bits == 0:
				continue
			any = true
			for i in 24:
				if (bits >> i) & 1 == 1:
					c.draw_rect(Rect2(box.position.x + x * cw, ly + i * rh, cw + 0.4, rh), col(NAMES_OF[i % 4]))
	var e = app.engine
	if is_playing() and int(e.loop_b) > int(e.loop_a):
		var t := clampf(float(int(e.pos) - int(e.loop_a)) / (int(e.loop_b) - int(e.loop_a)), 0.0, 1.0)
		c.draw_line(Vector2(box.position.x + box.size.x * t, ly - 3.0), Vector2(box.position.x + box.size.x * t, box.end.y + 3.0), col("ink"), 2.0)
	text(c, Vector2(12, h - 4.0), "pads on tape" if any else "record while you hold pads and the tape remembers them", 10, col("dim"))
