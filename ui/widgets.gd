extends RefCounted
## The hand-drawn controls of the device: buttons, knobs, piano keys, the
## slide rule, drum pads, step lanes, patch cables and FX pads. Each one works the same with a
## mouse or with several fingers at once.

const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Drums = preload("res://core/audio/drums.gd")
const Draw = preload("res://ui/draw.gd")
const Fam = preload("res://core/fam.gd")
const Rack = preload("res://core/rack.gd")
const Phone = preload("res://core/phone.gd")

enum { DOWN, MOVE, UP }
const KNOB_KEYS: PackedStringArray = ["screen_a", "screen_b", "screen_c", "screen_d"]


## Base class: turns mouse and touch events into one kind of "pointer".
class Widget extends Control:
	const MOUSE_ID := 100
	## Name lessons use to point at this control.
	var hint_name := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventScreenTouch:
			_pointer(ev.index, ev.position, DOWN if ev.pressed else UP)
			accept_event()
		elif ev is InputEventScreenDrag:
			_pointer(ev.index, ev.position, MOVE)
			accept_event()
		elif ev is InputEventMouseButton:
			if ev.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if ev.button_index == MOUSE_BUTTON_LEFT:
				_pointer(MOUSE_ID, ev.position, DOWN if ev.pressed else UP)
				accept_event()
			elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP:
				_wheel(1)
				accept_event()
			elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_wheel(-1)
				accept_event()
		elif ev is InputEventMouseMotion:
			if ev.device != InputEvent.DEVICE_ID_EMULATION and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
				_pointer(MOUSE_ID, ev.position, MOVE)

	func _pointer(_id: int, _pos: Vector2, _phase: int) -> void:
		pass

	func _wheel(_dir: int) -> void:
		pass

	func hinted() -> bool:
		return hint_name != "" and (App.hint.get("controls", []) as Array).has(hint_name)

	func _process(_dt: float) -> void:
		if hinted():
			queue_redraw()

	func draw_hint(rect: Rect2, radius: float) -> void:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var c := App.color("hint")
		c.a = 0.45 + 0.55 * pulse
		var grow := 2.0 + 3.0 * pulse
		Draw.box(self, rect.grow(grow), Color.TRANSPARENT, radius + grow, 3.0, c)


## A push button. `lit` shows a state (on/off); `glyph` draws a symbol.
class Btn extends Widget:
	signal hit
	var text := ""
	var glyph := ""
	var lit := false
	var small := false
	var enabled := true
	var accent := ""
	## Symbol above the words, for the tall buttons at the edges.
	var tall := false
	var font_size := 14
	var _down := false

	func _init(p_text: String = "", p_hint: String = "") -> void:
		super()
		text = p_text
		hint_name = p_hint

	func set_lit(on: bool) -> void:
		if lit != on:
			lit = on
			queue_redraw()

	func set_text(t: String) -> void:
		if text != t:
			text = t
			queue_redraw()

	func _pointer(_id: int, _pos: Vector2, phase: int) -> void:
		if not enabled:
			return
		if phase == DOWN:
			_down = true
			App.buzz(0.25)
			hit.emit()
		elif phase == UP:
			_down = false
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var base := App.color("button_on") if lit else App.color("button")
		if accent != "" and lit:
			base = App.color(accent)
		if _down:
			base = base.darkened(0.2)
		if not enabled:
			base = App.color("button").darkened(0.25)
		Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 9.0)
		Draw.box(self, Rect2(r.position + Vector2(1, 1 if _down else 0), r.size - Vector2(2, 3)), base, 8.0)
		var fg := App.color("button_text_on") if lit else App.color("button_text")
		if not enabled:
			fg = App.color("label_dim")
		var cx := size.x * 0.5
		var cy := size.y * 0.5 - (0.0 if _down else 1.0)
		if tall:
			var big := clampf(size.y / 52.0, 0.9, 1.5)
			var has_text := text != ""
			draw_set_transform(Vector2(cx, cy - (7.0 * big if has_text else 0.0)), 0.0, Vector2(big, big))
			_draw_glyph(Vector2.ZERO, fg)
			draw_set_transform(Vector2.ZERO)
			if has_text:
				Draw.fit(self, Vector2(cx, cy + 15.0 * big), text, int(11 * clampf(big, 1.0, 1.25)), fg, size.x - 6.0)
			if hinted():
				draw_hint(r, 9.0)
			return
		var gx := cx
		if glyph != "" and text != "":
			gx = 18.0
		if glyph != "":
			_draw_glyph(Vector2(gx, cy), fg)
		if text != "":
			var fs := 12 if small else font_size
			var tx := cx if glyph == "" else cx + 9.0
			Draw.fit(self, Vector2(tx, cy + fs * 0.36), text, fs, fg, size.x - (30.0 if glyph != "" else 6.0))
		if hinted():
			draw_hint(r, 9.0)

	func _draw_glyph(c: Vector2, fg: Color) -> void:
		match glyph:
			"play":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -7), c + Vector2(7, 0), c + Vector2(-5, 7)]), App.color("play") if not lit else fg)
			"stop":
				draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), fg)
			"rec":
				Draw.disc(self, c, 7.0, App.color("rec") if not lit else fg)
			"loop":
				draw_arc(c, 7.0, 0.6, TAU - 0.4, 20, fg, 2.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(4, -9), c + Vector2(11, -5), c + Vector2(4, -1)]), fg)
			"click":
				draw_line(c + Vector2(0, 7), c + Vector2(5, -8), fg, 2.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 8), c + Vector2(7, 8), c + Vector2(3, -4), c + Vector2(-3, -4)]), Color(fg, 0.45))
			"left":
				draw_colored_polygon(PackedVector2Array([c + Vector2(5, -7), c + Vector2(-6, 0), c + Vector2(5, 7)]), fg)
			"right":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -7), c + Vector2(6, 0), c + Vector2(-5, 7)]), fg)
			"rewind":
				draw_rect(Rect2(c + Vector2(-8, -7), Vector2(3, 14)), fg)
				draw_colored_polygon(PackedVector2Array([c + Vector2(8, -7), c + Vector2(-4, 0), c + Vector2(8, 7)]), fg)
			"synth":
				var pts := PackedVector2Array()
				for i in 17:
					pts.append(c + Vector2(-11 + i * 1.375, -sin(TAU * i / 16.0) * 7.0))
				draw_polyline(pts, fg, 2.2, true)
			"drum":
				var skin := PackedVector2Array()
				var body := PackedVector2Array([c + Vector2(-10, -4)])
				for i in 25:
					skin.append(c + Vector2(cos(TAU * i / 24.0) * 10.0, sin(TAU * i / 24.0) * 3.8 - 4.0))
				for i in 13:
					body.append(c + Vector2(-cos(PI * i / 12.0) * 10.0, sin(PI * i / 12.0) * 3.8 + 4.5))
				body.append(c + Vector2(10, -4))
				draw_polyline(skin, fg, 2.0, true)
				draw_polyline(body, fg, 2.0, true)
			"fam":
				draw_circle(c + Vector2(-9, -4), 3.0, fg, false, 1.8, true)
				draw_circle(c + Vector2(9, -4), 3.0, fg, false, 1.8, true)
				draw_arc(c + Vector2(0, -4), 9.0, 0.35, PI - 0.35, 18, fg, 2.4, true)
			"wall":                                # two sockets and a cable
				for x: float in [-8.0, 8.0]:
					draw_circle(c + Vector2(x, -5), 3.4, fg, false, 2.0, true)
				var hang := PackedVector2Array()
				for i in 13:
					hang.append(c + Vector2(-8.0 + 16.0 * i / 12.0, -5.0 + sin(PI * i / 12.0) * 12.0))
				draw_polyline(hang, fg, 2.4, true)
			"seq":
				for i in 4:
					draw_rect(Rect2(c + Vector2(-11 + i * 6, [3, -3, 0, -7][i]), Vector2(4.5, 4.5)), fg)
			"song":
				for b: Array in [[-11, -8, 8], [-1, -8, 12], [-11, -2, 15], [6, -2, 5], [-5, 4, 16]]:
					draw_rect(Rect2(c + Vector2(b[0], b[1]), Vector2(b[2], 4)), fg)
			"tape":
				draw_circle(c + Vector2(-6, 0), 5.5, fg, false, 2.0, true)
				draw_circle(c + Vector2(6, 0), 5.5, fg, false, 2.0, true)
				draw_line(c + Vector2(-6, 5.5), c + Vector2(6, 5.5), fg, 2.0)
			"fx":
				draw_colored_polygon(PackedVector2Array([c + Vector2(2, -10), c + Vector2(-7, 2), c + Vector2(-1, 2), c + Vector2(-3, 10), c + Vector2(7, -2), c + Vector2(1, -2)]), fg)
			"mix":
				for i in 3:
					draw_line(c + Vector2(-8 + i * 8, -9), c + Vector2(-8 + i * 8, 9), fg, 1.6)
					draw_rect(Rect2(c + Vector2(-11 + i * 8, [2, -6, -1][i]), Vector2(6, 4)), fg)
			"menu":
				for i in 3:
					draw_line(c + Vector2(-9, -6 + i * 6), c + Vector2(9, -6 + i * 6), fg, 2.4, true)


## "< value >" chooser. Tap an arrow (or scroll) to step through choices.
class Selector extends Widget:
	signal step(dir: int)
	## The middle was tapped. Only used when `opens` is true.
	signal open
	var opens := false
	var text := ""
	var caption := ""
	var _flash := 0

	func _init(p_caption: String = "", p_hint: String = "") -> void:
		super()
		caption = p_caption
		hint_name = p_hint

	func set_text(t: String) -> void:
		if text != t:
			text = t
			queue_redraw()

	func set_caption(t: String) -> void:
		if caption != t:
			caption = t
			queue_redraw()

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			App.buzz(0.25)
			var edge := clampf(size.x * 0.3, 26.0, 48.0)
			if opens and pos.x > edge and pos.x < size.x - edge:
				open.emit()
				return
			var dir := -1 if pos.x < size.x * (0.5 if not opens else 0.33) else 1
			_flash = dir
			step.emit(dir)
		elif phase == UP:
			_flash = 0
		queue_redraw()

	func _wheel(dir: int) -> void:
		step.emit(dir)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 9.0)
		Draw.box(self, Rect2(r.position + Vector2(1, 0), r.size - Vector2(2, 3)), App.color("panel_lo").lightened(0.06), 8.0, 1.0, App.color("edge"))
		var fg := App.color("label")
		var cy := size.y * 0.5 - 1.0
		var dim := App.color("label_dim")
		draw_colored_polygon(PackedVector2Array([Vector2(16, cy - 6), Vector2(7, cy), Vector2(16, cy + 6)]), fg if _flash == -1 else dim)
		draw_colored_polygon(PackedVector2Array([Vector2(size.x - 16, cy - 6), Vector2(size.x - 7, cy), Vector2(size.x - 16, cy + 6)]), fg if _flash == 1 else dim)
		if caption != "":
			Draw.fit(self, Vector2(size.x * 0.5, 14.0), caption, 10, dim, size.x - 24.0)
			Draw.fit(self, Vector2(size.x * 0.5, cy + 13.0), text, 14, fg, size.x - 36.0)
		else:
			Draw.fit(self, Vector2(size.x * 0.5, cy + 5.0), text, 14, fg, size.x - 36.0)
		if hinted():
			draw_hint(r, 9.0)


## A knob. Drag up and down (or scroll) to turn it.
class Knob extends Widget:
	signal turned(value: float)
	signal taken                         # a finger has come down on it ...
	signal let_go                        # ... and gone again
	var index := 0
	var value := 0.0
	var title := ""
	var readout := ""
	var steps := 0
	var off := false
	var selected := false
	## A step is held: this knob now changes only that step.
	var holding := false
	var locked := false
	## The pattern moves it, and is doing so right now.
	var moves := false
	var moving := false
	var _home := 0.0
	var _drag_id := -1
	var _drag_from := Vector2.ZERO
	var _drag_value := 0.0

	func _init(p_index: int = 0) -> void:
		super()
		index = p_index
		hint_name = "knob%d" % (p_index + 1)

	func set_info(info: Dictionary, is_selected: bool) -> void:
		_home = float(info.get("value", 0.0))
		value = _home
		title = String(info.get("label", ""))
		readout = String(info.get("text", ""))
		steps = int(info.get("steps", 0))
		off = bool(info.get("off", false))
		holding = bool(info.get("holding", false))
		moves = bool(info.get("moves", false))
		locked = bool(info.get("locked", false))
		selected = is_selected
		queue_redraw()

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if off:
			return
		if phase == DOWN:
			_drag_id = id
			_drag_from = pos
			_drag_value = value
			taken.emit()
		elif phase == MOVE and id == _drag_id:
			var fine := 0.25 if Input.is_key_pressed(KEY_SHIFT) else 1.0
			if steps > 24:               # many positions: a longer way, so that a finger can stop on each
				fine *= 0.4
			var delta := ((_drag_from.y - pos.y) + (pos.x - _drag_from.x) * 0.5) / 150.0 * fine
			turned.emit(clampf(_drag_value + delta, 0.0, 1.0))
		elif phase == UP and id == _drag_id:
			_drag_id = -1
			let_go.emit()

	## Where the pattern has moved it, or -1 when it stands still.
	func show_moving(v: float) -> void:
		if v < 0.0 or _drag_id >= 0:
			if moving:
				moving = false
				if _drag_id < 0:
					value = _home
				queue_redraw()
			return
		moving = true
		if absf(v - value) > 0.002:
			value = v
			queue_redraw()

	func _wheel(dir: int) -> void:
		if not off:
			turned.emit(clampf(value + dir * (1.0 / (steps - 1) if steps > 1 else 0.02), 0.0, 1.0))

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.5)
		var rad := clampf(minf(size.x * 0.5 - 14.0, size.y * 0.5 - 28.0), 12.0, 62.0)
		var col: Color = App.color(KNOB_KEYS[index])
		if holding:
			col = App.color("hint")
		var dim := App.color("label_dim")
		if off:
			Draw.disc(self, c, rad, App.color("panel_lo"))
			draw_arc(c, rad + 6.0, deg_to_rad(135), deg_to_rad(405), 40, Color(dim, 0.25), 3.0, true)
			return
		Draw.fit(self, Vector2(c.x, c.y - rad - 14.0), title.to_upper(), 12, App.color("label"), size.x - 2.0)
		Draw.fit(self, Vector2(c.x, c.y + rad + 20.0), readout if not moving else "moves", 14, col if holding or moving else App.color("label"), size.x - 2.0)
		if moves:                            # a little wave: this one has a life of its own
			var wave := PackedVector2Array()
			for i in 13:
				wave.append(Vector2(c.x + rad + 2.0 + i, c.y - rad + 4.0 - 3.5 * sin(TAU * i / 12.0)))
			draw_polyline(wave, App.color("hint"), 2.0, true)
		var a0 := deg_to_rad(135.0)
		var a1 := a0 + deg_to_rad(270.0) * value
		draw_arc(c, rad + 6.0, a0, deg_to_rad(405.0), 48, App.color("panel_lo"), 5.0, true)
		if value > 0.004:
			draw_arc(c, rad + 6.0, a0, a1, 48, col, 5.0, true)
		Draw.disc(self, c + Vector2(0, 3), rad, App.color("panel_lo"))
		Draw.disc(self, c, rad, App.color("button").lightened(0.08))
		Draw.disc(self, c, rad - 5.0, App.color("button"))
		var dir := Vector2(cos(a1), sin(a1))
		draw_line(c + dir * (rad * 0.35), c + dir * (rad - 6.0), col, 4.0, true)
		# each knob has its own shape as well as its own color
		var m := clampf(rad * 0.18, 4.0, 7.0)
		if locked:
			Draw.disc(self, c + Vector2(rad * 0.75, -rad * 0.75), 5.0, App.color("hint"))
		match index:
			0:
				Draw.disc(self, c, m * 0.8, col)
			1:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -m), c + Vector2(m, m * 0.8), c + Vector2(-m, m * 0.8)]), col)
			2:
				draw_rect(Rect2(c - Vector2(m, m) * 0.75, Vector2(m, m) * 1.5), col)
			_:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -m), c + Vector2(m, 0), c + Vector2(0, m), c + Vector2(-m, 0)]), col)
		if selected:
			draw_arc(c, rad + 11.0, 0.0, TAU, 48, Color(col, 0.35), 1.5, true)
		if hinted():
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
			draw_arc(c, rad + 11.0 + 3.0 * pulse, 0.0, TAU, 48, Color(App.color("hint"), 0.5 + 0.5 * pulse), 3.0, true)


## Piano keys: two octaves on a big screen, fewer and wider ones on a phone.
class Keys extends Widget:
	const WHITE_STEPS: PackedInt32Array = [0, 2, 4, 5, 7, 9, 11]
	var WHITES := 15
	var low := 60
	var _ptr_note: Dictionary = {}
	var _labels: Dictionary = {}

	func _init() -> void:
		super()
		hint_name = "keys"

	func _ready() -> void:
		App.note_played.connect(func(_n: int, _v: float): queue_redraw())
		App.note_released.connect(func(_n: int): queue_redraw())

	func refresh() -> void:
		low = (int(App.song["octave"]) + 1) * 12
		_labels.clear()
		if bool(App.settings.get("key_labels", true)) and not Phone.on_phone():
			if bool(App.song["lock"]) or int(App.song["chord"]) > 0:
				var rows := [[App.SCALE_ROW_LOW, ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"]], [App.SCALE_ROW_HIGH, ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"]]]
				for row in rows:
					for i in (row[0] as Array).size():
						var n: int = App.key_to_note(row[0][i])
						if n >= 0 and not _labels.has(n):
							_labels[n] = row[1][i]
			else:
				for i in App.PIANO_KEYS.size():
					_labels[low + i] = App.PIANO_KEY_LABELS[i]
		queue_redraw()

	func _tall() -> bool:
		return size.y > 160.0

	func _white_note(i: int) -> int:
		@warning_ignore("integer_division")
		return low + (i / 7) * 12 + WHITE_STEPS[i % 7]

	func note_at(pos: Vector2) -> int:
		var ww := size.x / WHITES
		var bw := ww * 0.6
		var bh := size.y * 0.6
		if pos.y < bh:
			for i in WHITES - 1:
				var s := WHITE_STEPS[i % 7]
				if s == 4 or s == 11:
					continue
				var cx := (i + 1) * ww
				if absf(pos.x - cx) <= bw * 0.5:
					return _white_note(i) + 1
		var w := clampi(int(pos.x / ww), 0, WHITES - 1)
		return _white_note(w)

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if phase == UP:
			if _ptr_note.has(id):
				App.release("touch%d" % id)
				_ptr_note.erase(id)
			queue_redraw()
			return
		var inside := Rect2(Vector2.ZERO, size).has_point(pos)
		var note := note_at(pos) if inside else -1
		if phase == MOVE and not _ptr_note.has(id):
			return
		var was := int(_ptr_note.get(id, -1))
		if was == note:
			return
		_ptr_note[id] = note
		if note >= 0:
			var black := Theory.is_black(note)
			var depth := pos.y / (size.y * (0.6 if black else 1.0))
			var vel := clampf(0.4 + 0.6 * depth, 0.35, 1.0)
			if was >= 0:
				App.slide_to("touch%d" % id, note, vel)
			else:
				App.press("touch%d" % id, note, vel)
		elif was >= 0:
			App.release("touch%d" % id)
		queue_redraw()

	func _process(_dt: float) -> void:
		if not (App.hint.get("keys", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var ww := size.x / WHITES
		var bw := ww * 0.6
		var bh := size.y * 0.6
		var key := int(App.song["key"])
		var scale_name := String(App.song["scale"])
		var lock := bool(App.song["lock"]) or int(App.song["chord"]) > 0
		var sounding: Array = App.sounding_notes()
		var hints: Array = App.hint.get("keys", [])
		var next_hint := int(App.hint.get("next", -1))
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		Draw.box(self, Rect2(Vector2(-4, -6), size + Vector2(8, 10)), App.color("panel_lo"), 10.0)
		for i in WHITES:
			var note := _white_note(i)
			var r := Rect2(i * ww + 1.5, 0, ww - 3.0, size.y - 2.0)
			var in_scale := Theory.in_scale(note, key, scale_name)
			var c := App.color("key_white")
			if lock and not in_scale:
				c = App.color("out_scale")
			if sounding.has(note):
				c = App.color("key_white_down").lerp(App.color("screen_c"), 0.35)
				r.position.y += 2.0
			Draw.box(self, r, c, 7.0)
			draw_rect(Rect2(r.position.x, 0, r.size.x, 8.0), c)
			_decorate(note, r, false, in_scale, lock, key, hints, next_hint, pulse)
		for i in WHITES - 1:
			var s := WHITE_STEPS[i % 7]
			if s == 4 or s == 11:
				continue
			var note := _white_note(i) + 1
			var r := Rect2((i + 1) * ww - bw * 0.5, 0, bw, bh)
			var in_scale := Theory.in_scale(note, key, scale_name)
			var c := App.color("key_black")
			if sounding.has(note):
				c = App.color("key_black_down").lerp(App.color("screen_c"), 0.45)
			Draw.box(self, Rect2(r.position + Vector2(-1, 0), r.size + Vector2(2, 3)), App.color("panel_lo"), 6.0)
			Draw.box(self, r, c, 5.0)
			draw_rect(Rect2(r.position.x, 0, r.size.x, 6.0), c)
			_decorate(note, r, true, in_scale, lock, key, hints, next_hint, pulse)

	func _decorate(note: int, r: Rect2, black: bool, in_scale: bool, lock: bool, key: int, hints: Array, next_hint: int, pulse: float) -> void:
		var cx := r.position.x + r.size.x * 0.5
		var bottom := r.position.y + r.size.y
		if hints.has(note):
			var h := App.color("hint")
			var strong := note == next_hint or next_hint < 0
			h.a = (0.35 + 0.5 * pulse) if strong else 0.3
			Draw.box(self, r.grow(-3.0), h, 6.0)
		if lock and in_scale:
			var root := posmod(note - key, 12) == 0
			var up := 40.0 if black else 58.0
			if not _tall():
				up = 16.0 if black else 32.0
			Draw.disc(self, Vector2(cx, bottom - up), 7.0 if root else 4.5, App.color("in_scale"))
		var text_col := App.color("key_text") if not black else App.color("label_dim")
		if not black and posmod(note, 12) == 0:
			Draw.label(self, Vector2(cx, bottom - 12.0), Theory.note_name(note), 13, text_col, 1)
		if _labels.has(note):
			Draw.label(self, Vector2(cx, bottom - (32.0 if not black else 14.0)), String(_labels[note]), 12, Color(text_col, 0.8), 1)


## The slide rule: a strip to run a finger along, in place of the keys. Read it
## like any ruler: a note begins at its mark, and the same distance is always
## the same step. In the upper half the tone begins to shake.
class Ruler extends Widget:
	const CALM := 0.5
	var low := 60
	var count := 20
	var _fingers: Dictionary = {}          # finger -> [note, where it is]

	func _init() -> void:
		super()
		hint_name = "slide_rule"

	func _ready() -> void:
		App.note_played.connect(func(_n: int, _v: float): queue_redraw())
		App.note_released.connect(func(_n: int): queue_redraw())

	func refresh() -> void:
		count = clampi(int(size.x / 35.0), 20, 37)
		low = mini((int(App.song["octave"]) + 1) * 12 + int(App.song["key"]), 127 - count)
		queue_redraw()

	func cell() -> float:
		return size.x / count

	func note_at(pos: Vector2) -> int:
		return App.snapped_note(low + clampi(int(pos.x / cell()), 0, count - 1))

	## Where the middle of a note's stretch is (for tests and lessons).
	func place_of(note: int) -> Vector2:
		var from := note - low
		var to := from + 1
		while to < count and App.snapped_note(low + to) == note:
			to += 1
		return Vector2((from + to) * 0.5 * cell(), size.y * 0.75)

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		var source := "touch%d" % id
		if phase == UP:
			if _fingers.has(id):
				App.release(source)
				_fingers.erase(id)
				_feel()
			queue_redraw()
			return
		if phase == MOVE and not _fingers.has(id):
			return
		# a finger that leaves the strip keeps its tone: only lifting it ends the note
		var note := note_at(pos)
		var was: int = _fingers[id][0] if _fingers.has(id) else -1
		_fingers[id] = [note, pos.clamp(Vector2.ZERO, size)]
		_feel()
		if was < 0:
			App.press(source, note, 0.85)
		elif was != note:
			App.slide_to(source, note, 0.85)
			App.buzz(0.15)                 # a mark passes under the finger
		queue_redraw()

	## The finger furthest up decides how much the tone shakes.
	func _feel() -> void:
		var most := 0.0
		for id in _fingers:
			most = maxf(most, 1.0 - float(_fingers[id][1].y) / (size.y * CALM))
		App.set_shake(most)

	func _process(dt: float) -> void:
		super(dt)
		if not (App.hint.get("keys", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var key := int(App.song["key"])
		var scale_name := String(App.song["scale"])
		var all: bool = App.snapped_note(low + 1) == low + 1 and App.snapped_note(low + 2) == low + 2 and App.snapped_note(low + 3) == low + 3
		var ink := App.color("key_black")
		var w := cell()
		var half := size.y * CALM
		var hints: Array = App.hint.get("keys", [])
		var next_hint := int(App.hint.get("next", -1))
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var sounding: Array = App.sounding_notes()
		Draw.box(self, Rect2(Vector2(-4, -6), size + Vector2(8, 10)), App.color("panel_lo"), 10.0)
		Draw.box(self, Rect2(Vector2.ZERO, size), App.color("key_white"), 8.0)
		# the stretch that belongs to each note that glows or sounds
		for i in count:
			var note: int = App.snapped_note(low + i)
			var r := Rect2(i * w, 0, w + 0.5, size.y)
			if sounding.has(note):
				draw_rect(r, App.color("key_white_down").lerp(App.color("screen_c"), 0.35))
			if hints.has(note):
				var h := App.color("hint")
				h.a = (0.35 + 0.5 * pulse) if note == next_hint or next_hint < 0 else 0.3
				draw_rect(r, h)
		# three waves that grow towards the top
		for line in 3:
			var pts := PackedVector2Array()
			var y := half * (0.2 + 0.3 * line)
			var tall := half * (0.13 - 0.05 * line)
			for q in int(size.x / 4.0) + 1:
				pts.append(Vector2(minf(q * 4.0, size.x - 2.0), y + sin(q * 4.0 * TAU / 30.0) * tall))
			draw_polyline(pts, Color(App.color("key_text"), 0.55 - 0.12 * line), 1.5, true)
		# the marks: long where a note of the scale begins, short at the half steps between
		for i in count:
			var note := low + i
			var x := i * w
			if Theory.in_scale(note, key, scale_name):
				var root := posmod(note - key, 12) == 0
				if i > 0:
					draw_line(Vector2(x, half * 0.95), Vector2(x, size.y - 4.0), Color(ink, 0.8), 2.0)
				if root:
					Draw.disc(self, Vector2(x + 15.0, half + 16.0), 12.0, App.color("in_scale"))
				Draw.label(self, Vector2(x + 15.0, half + 22.5), str(Theory.degree_of(note, key, scale_name) + 1), 17, ink, 1)
				Draw.label(self, Vector2(x + 15.0, size.y - 9.0), Theory.note_name(note, root), 12, Color(ink, 0.65), 1)
			else:
				draw_line(Vector2(x, size.y - (30.0 if all else 14.0)), Vector2(x, size.y - 4.0), Color(ink, 0.55 if all else 0.3), 1.5)
		# the glass with its hairline
		for id in _fingers:
			var at: Vector2 = _fingers[id][1]
			var wide := clampf(w * 1.5, 40.0, 64.0)
			var glass := Rect2(clampf(at.x - wide * 0.5, -3.0, size.x + 3.0 - wide), -5.0, wide, size.y + 9.0)
			Draw.box(self, glass, Color(App.color("screen_c"), 0.22), 7.0, 2.0, Color(ink, 0.7))
			draw_line(Vector2(at.x, glass.position.y + 3.0), Vector2(at.x, glass.end.y - 3.0), App.color("rec"), 1.5)
			var tag := Rect2(glass.position + Vector2(3, 3), Vector2(wide - 6.0, 21.0))
			Draw.box(self, tag, ink, 5.0)
			Draw.label(self, Vector2(tag.get_center().x, tag.end.y - 5.5), Theory.note_name(int(_fingers[id][0])), 14, App.color("key_white"), 1)
		if hinted():
			draw_hint(Rect2(Vector2.ZERO, size), 8.0)


## Eight drum pads.
class Pads extends Widget:
	var _glow := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
	const KEY_LABELS: PackedStringArray = ["A", "S", "D", "F", "G", "H", "J", "K"]

	func _init() -> void:
		super()
		hint_name = "pads"

	func _rect(d: int) -> Rect2:
		var cw := size.x / 4.0
		var ch := size.y / 2.0
		@warning_ignore("integer_division")
		return Rect2((d % 4) * cw + 5.0, (1 - d / 4) * ch + 5.0, cw - 10.0, ch - 10.0)

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase != DOWN:
			return
		App.buzz(0.4)
		for d in Cfg.DRUMS:
			var r := _rect(d)
			if r.has_point(pos):
				var vel := clampf(0.5 + 0.5 * (pos.y - r.position.y) / r.size.y, 0.4, 1.0)
				App.select_drum(d)
				App.hit_drum(d, vel)

	func _process(_dt: float) -> void:
		var flash: PackedFloat32Array = App.engine.drum_flash
		var dirty := false
		for d in Cfg.DRUMS:
			if flash[d] > 0.0:
				_glow[d] = 1.0
				App.engine.drum_flash[d] = 0.0
			if _glow[d] > 0.01:
				_glow[d] *= 0.86
				dirty = true
		if dirty or not (App.hint.get("pads", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var hints: Array = App.hint.get("pads", [])
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		for d in Cfg.DRUMS:
			var r := _rect(d)
			var accent: Color = App.color(KNOB_KEYS[d % 4])
			var base := App.color("button").lerp(accent, 0.12 + 0.75 * _glow[d])
			Draw.box(self, r.grow(1.0), App.color("panel_lo"), 14.0)
			Draw.box(self, Rect2(r.position, r.size - Vector2(0, 3)), base, 13.0, 3.0 if d == App.sel_drum else 0.0, accent)
			Draw.fit(self, r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5 + 4.0), App.drum_name(d).to_upper(), 16, App.color("label"), r.size.x - 12.0)
			if bool(App.settings.get("key_labels", true)) and not Phone.on_phone():
				Draw.label(self, r.position + Vector2(14, 22), KEY_LABELS[d], 12, App.color("label_dim"))
			if hints.has(d):
				Draw.box(self, r.grow(3.0), Color.TRANSPARENT, 16.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))


## The row of sixteen step buttons.
class Steps extends Widget:
	signal step_hit(index: int)
	var levels := PackedInt32Array()
	var selected := -1
	var playhead := -1

	func _init() -> void:
		super()
		hint_name = "steps"
		levels.resize(Cfg.STEPS)
		levels.fill(0)

	func set_state(p_levels: PackedInt32Array, p_selected: int) -> void:
		levels = p_levels
		selected = p_selected
		queue_redraw()

	func set_playhead(p: int) -> void:
		if p != playhead:
			playhead = p
			queue_redraw()

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			App.buzz(0.3)
			step_hit.emit(clampi(int(pos.x / (size.x / Cfg.STEPS)), 0, Cfg.STEPS - 1))

	func _process(_dt: float) -> void:
		if not (App.hint.get("steps", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var cw := size.x / Cfg.STEPS
		var hints: Array = App.hint.get("steps", [])
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		for i in Cfg.STEPS:
			var r := Rect2(i * cw + 2.0, 0, cw - 4.0, size.y)
			@warning_ignore("integer_division")
			var beat := i / 4
			var base := App.color("button") if beat % 2 == 0 else App.color("button").lightened(0.07)
			var lv := levels[i]
			var fg := App.color("label_dim")
			if lv == 1:
				base = App.color("screen_b")
				fg = App.ink(App.color("button_text_on"), base)
			elif lv >= 2:
				base = App.color("screen_c")
				fg = App.ink(App.color("button_text_on"), base)
			if i == playhead:
				base = base.lightened(0.35)
			Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 8.0)
			Draw.box(self, Rect2(r.position + Vector2(1, 0), r.size - Vector2(2, 3)), base, 7.0, 3.0 if i == selected else 0.0, App.color("label"))
			var txt: String = str(beat + 1) if i % 4 == 0 else ["", "e", "&", "a"][i % 4]
			Draw.label(self, r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5 + 4.0), txt, 13 if i % 4 == 0 else 11, fg, 1)
			if hints.has(i):
				Draw.box(self, r.grow(2.0), Color.TRANSPARENT, 9.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))


## A row of page names that slides sideways when there are more than fit.
class Tabs extends Widget:
	signal picked(index: int)
	var names := PackedStringArray()
	var current := 0
	var _scroll := 0.0
	var _from := 0.0
	var _start := 0.0
	var _moved := false
	var _id := -1

	func _init() -> void:
		super()
		clip_contents = true                 # the last name may stick out

	func set_pages(p_names: PackedStringArray, p_current: int) -> void:
		var fresh := p_names != names or p_current != current
		names = p_names
		current = p_current
		if fresh:
			_show(current)
		queue_redraw()

	func _widths() -> PackedFloat32Array:
		var font := ThemeDB.fallback_font
		var out := PackedFloat32Array()
		var total := 0.0
		for n in names:
			var tw := maxf(font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 18.0, 54.0)
			out.append(tw)
			total += tw
		if total > size.x and total * 0.88 <= size.x:       # nearly fits: squeeze a little
			for i in out.size():
				out[i] *= (size.x - 1.0) / total
		elif total < size.x and names.size() > 0:    # room to spare: make them wider
			var extra := minf((size.x - total) / names.size(), 46.0)
			for i in out.size():
				out[i] += extra
		return out

	func _total() -> float:
		var t := 0.0
		for w in _widths():
			t += w
		return t

	func _show(i: int) -> void:
		var x := 0.0
		var ws := _widths()
		if i < 0 or i >= ws.size():
			return
		for q in i:
			x += ws[q]
		_scroll = clampf(_scroll, x + ws[i] + 24.0 - size.x, x - 24.0) if ws[i] + 48.0 < size.x else x
		_scroll = clampf(_scroll, 0.0, maxf(_total() - size.x, 0.0))

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			_id = id
			_from = pos.x
			_start = _scroll
			_moved = false
		elif phase == MOVE and id == _id:
			if absf(pos.x - _from) > 8.0:
				_moved = true
			if _moved:
				_scroll = clampf(_start + _from - pos.x, 0.0, maxf(_total() - size.x, 0.0))
				queue_redraw()
		elif phase == UP and id == _id:
			_id = -1
			if not _moved:
				var x := -_scroll
				var ws := _widths()
				for i in ws.size():
					if pos.x >= x and pos.x < x + ws[i]:
						App.buzz(0.25)
						picked.emit(i)
						return
					x += ws[i]

	func _wheel(dir: int) -> void:
		_scroll = clampf(_scroll - dir * 40.0, 0.0, maxf(_total() - size.x, 0.0))
		queue_redraw()

	func _wanted() -> int:
		for i in names.size():
			if (App.hint.get("controls", []) as Array).has("page_" + names[i]):
				return i
		return -1

	func _process(_dt: float) -> void:
		var w := _wanted()
		if w >= 0:
			if _id < 0:
				_show(w)
			queue_redraw()

	func _draw() -> void:
		var ws := _widths()
		var x := -_scroll
		var want := _wanted()
		for i in names.size():
			var r := Rect2(x + 2.0, 1.0, ws[i] - 4.0, size.y - 3.0)
			if r.end.x > 0.0 and r.position.x < size.x:
				var on := i == current
				Draw.box(self, r, App.color("button_on") if on else App.color("button"), 8.0)
				Draw.label(self, Vector2(r.get_center().x, r.get_center().y + 4.5), names[i], 12, App.color("button_text_on") if on else App.color("button_text"), 1)
				if i == want:
					draw_hint(r.grow(-4.0), 7.0)
			x += ws[i]
		# a fading edge says there is more that way
		var back := App.color("body")
		if _scroll > 1.0:
			for q in 5:
				draw_rect(Rect2(q * 4.0, 0, 4.0, size.y), Color(back, 0.85 - q * 0.17))
		if _scroll < _total() - size.x - 1.0:
			for q in 5:
				draw_rect(Rect2(size.x - 4.0 - q * 4.0, 0, 4.0, size.y), Color(back, 0.85 - q * 0.17))


## The speed of the song. Drag up or down, or tap the top or bottom half.
class Tempo extends Widget:
	var _id := -1
	var _from := 0.0
	var _bpm := 100.0
	var _moved := false

	func _init() -> void:
		super()
		hint_name = "tempo"

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			_id = id
			_from = pos.y
			_bpm = float(App.song["bpm"])
			_moved = false
		elif phase == MOVE and id == _id:
			if absf(pos.y - _from) > 6.0:
				_moved = true
			if _moved:
				App.set_tempo(roundf(_bpm + (_from - pos.y) * 0.5))
		elif phase == UP and id == _id:
			_id = -1
			if not _moved:
				App.buzz(0.25)
				App.set_tempo(roundf(_bpm) + (2.0 if pos.y < size.y * 0.5 else -2.0))
		queue_redraw()

	func _wheel(dir: int) -> void:
		App.set_tempo(roundf(float(App.song["bpm"])) + dir)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		Draw.box(self, Rect2(r.position + Vector2(1, 0), r.size - Vector2(2, 2)), App.color("panel_lo").lightened(0.06), 8.0, 1.0, App.color("edge"))
		var c := size * 0.5
		var dim := App.color("label_dim")
		draw_colored_polygon(PackedVector2Array([Vector2(c.x - 5, 9), Vector2(c.x + 5, 9), Vector2(c.x, 4)]), dim)
		draw_colored_polygon(PackedVector2Array([Vector2(c.x - 5, size.y - 9), Vector2(c.x + 5, size.y - 9), Vector2(c.x, size.y - 4)]), dim)
		Draw.label(self, Vector2(c.x, c.y + 3.0), str(int(App.song["bpm"])), 17, App.color("label"), 1)
		Draw.label(self, Vector2(c.x, c.y + 14.0), "BPM", 9, dim, 1)
		if hinted():
			draw_hint(r, 9.0)


## Sixteen columns to draw in. The lamps on top switch steps on (tap again for
## an accent, and again for off); below them the height of each column is the
## lane's value. Hold a lamp and turn a knob: only that step changes.
class Lanes extends Widget:
	## A lamp held longer than this (in ms) was held on purpose, not tapped.
	var patience := 700
	var _grab: Dictionary = {}
	var _said := ""
	var _said_step := -1
	var _said_until := 0
	var playhead := -1

	func _init() -> void:
		super()
		hint_name = "lanes"

	func _lamp_h() -> float:
		return clampf(size.y * 0.32, 34.0, 60.0)

	func _step_at(x: float) -> int:
		return clampi(int(x / (size.x / Cfg.STEPS)), 0, Cfg.STEPS - 1)

	func set_playhead(p: int) -> void:
		if p != playhead:
			playhead = p
			queue_redraw()

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		var f: Dictionary = App.fam_lanes()
		var i := _step_at(pos.x)
		var usable := i < int(f["len"])
		match phase:
			DOWN:
				if not usable:
					App.toast.emit("This pattern is %d steps long. Turn STEPS on the GROOVE page to change it." % int(f["len"]))
					return
				if pos.y < _lamp_h():
					_grab[id] = {"lamp": true, "step": i, "at": Time.get_ticks_msec(), "paint": -1}
					App.hold_fam_step(i, true)
					App.buzz(0.3)
				else:
					_grab[id] = {"lamp": false, "step": i}
					_put_value(i, pos.y)
			MOVE:
				if not _grab.has(id) or not usable:
					return
				var g: Dictionary = _grab[id]
				if g["lamp"]:
					if i != int(g["step"]) and not App.held_step_used():
						if int(g["paint"]) < 0:      # sliding along the lamps paints them
							g["paint"] = 0 if int(f["on"][g["step"]]) > 0 else 1
							App.hold_fam_step(int(g["step"]), false)
							App.set_fam_step(int(g["step"]), int(g["paint"]))
						g["step"] = i
						App.set_fam_step(i, int(g["paint"]))
				else:
					var last := int(g["step"])
					var dir := 1 if i > last else -1
					while last != i:
						last += dir
						_put_value(last, pos.y)
					_put_value(i, pos.y)
					g["step"] = i
			UP:
				if not _grab.has(id):
					return
				var g: Dictionary = _grab[id]
				_grab.erase(id)
				if g["lamp"] and int(g["paint"]) < 0:
					var used: bool = App.held_step_used()
					App.hold_fam_step(int(g["step"]), false)
					if not used and Time.get_ticks_msec() - int(g["at"]) < patience:
						App.toggle_fam_step(int(g["step"]))
		queue_redraw()

	func _put_value(i: int, y: float) -> void:
		var top := _lamp_h() + 4.0
		App.set_lane_value(App.lane, i, 1.0 - (y - top - 5.0) / (size.y - top - 10.0))
		_said = App.lane_text(App.lane, i)
		_said_step = i
		_said_until = Time.get_ticks_msec() + 900

	func _process(_dt: float) -> void:
		if _said_step >= 0 and Time.get_ticks_msec() > _said_until:
			_said_step = -1
			queue_redraw()
		if hinted() or not (App.hint.get("steps", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var f: Dictionary = App.fam_lanes()
		var cw := size.x / Cfg.STEPS
		var lamp := _lamp_h()
		var top := lamp + 4.0
		var vh := size.y - top
		var len_ := int(f["len"])
		var lane := String(App.lane)
		var levels: int = App.lane_levels(lane)
		var tint: Color = App.color("screen_a") if App.part == "voice" else App.color("screen_d")
		var ink := App.color("label")
		var hints: Array = App.hint.get("steps", [])
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var home := Fam.top_degree(String(App.song["scale"]))
		var unusual := false
		Draw.box(self, Rect2(0, top, size.x, vh), App.color("panel_lo"), 8.0)
		if lane == "note":                       # the key note, in three octaves
			for d: int in [0, home >> 1, home]:
				var y := top + 5.0 + (vh - 10.0) * (1.0 - d / float(home))
				draw_line(Vector2(4, y), Vector2(size.x - 4, y), Color(App.color("in_scale"), 0.35), 1.5)
		elif lane == "pitch":
			var y := top + vh * 0.5
			draw_line(Vector2(4, y), Vector2(size.x - 4, y), Color(App.color("in_scale"), 0.35), 1.5)
		for i in Cfg.STEPS:
			var x := i * cw
			var on := int(f["on"][i])
			var used := i < len_
			@warning_ignore("integer_division")
			var beat := i / 4
			# the lamp
			var base := App.color("button") if beat % 2 == 0 else App.color("button").lightened(0.07)
			var fg := App.color("label_dim")
			if on == 1:
				base = tint
				fg = App.ink(App.color("button_text_on"), base)
			elif on == 2:
				base = App.color("screen_c")
				fg = App.ink(App.color("button_text_on"), base)
			if i == playhead:
				base = base.lightened(0.35)
			if not used:
				base = App.color("panel_lo")
			var held: bool = App.held_steps.has(i)
			Draw.box(self, Rect2(x + 2, 0, cw - 4, lamp - 2), base, 7.0, 3.0 if held else 0.0, App.color("hint"))
			if used:
				Draw.label(self, Vector2(x + cw * 0.5, lamp * 0.5 + 4.0), str(beat + 1) if i % 4 == 0 else ["", "e", "&", "a"][i % 4], 13 if i % 4 == 0 else 11, fg, 1)
				if not (f["locks"][i] as Dictionary).is_empty():
					Draw.disc(self, Vector2(x + cw - 9.0, 8.0), 3.5, App.color("hint"))
			if hints.has(i):
				Draw.box(self, Rect2(x + 1, -1, cw - 2, lamp), Color.TRANSPARENT, 8.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))
			if not used:
				continue
			# the value
			if i % 4 == 0 and i > 0:
				draw_line(Vector2(x, top + 4), Vector2(x, size.y - 4), Color(ink, 0.12), 1.0)
			if i == playhead:
				draw_rect(Rect2(x + 1, top + 2, cw - 2, vh - 4), Color(ink, 0.08))
			var v: float = App.lane_value(lane, i)
			var col := Color(tint if on != 2 else App.color("screen_c"), 1.0 if on > 0 else 0.28)
			var area := Rect2(x + 4, top + 5, cw - 8, vh - 10)
			match lane:
				"note", "pitch":
					var y := area.position.y + area.size.y * (1.0 - v)
					var half := clampf(area.size.y / maxf(levels, 2.0) * 0.5, 3.0, 7.0)
					Draw.box(self, Rect2(area.position.x, y - half, area.size.x, half * 2.0), col, 3.0)
				"repeat":
					var n := int(roundf(v * 3.0)) + 1
					for q in n:
						var bh := area.size.y / 4.0
						Draw.box(self, Rect2(area.position.x, area.end.y - (q + 1) * bh + 1.0, area.size.x, bh - 2.0), col, 3.0)
					unusual = unusual or n > 1
				"chance":
					var c := int(roundf(v * 10.0))
					if c > 0:
						Draw.box(self, Rect2(area.position.x, area.end.y - area.size.y * v, area.size.x, area.size.y * v), Color(col, col.a * 0.45), 3.0)
						Draw.label(self, Vector2(x + cw * 0.5, area.get_center().y + 5.0), Fam.CHANCES_SHORT[c], 13, Color(ink, 1.0 if on > 0 else 0.35), 1)
						unusual = true
					else:
						Draw.disc(self, Vector2(x + cw * 0.5, area.end.y - 8.0), 4.0, col)
				"slide":
					var c := int(roundf(v * 2.0))
					Draw.label(self, Vector2(x + cw * 0.5, area.get_center().y + 5.0), ["hit", "slide", "back"][c], 11, Color(ink if c > 0 else App.color("label_dim"), 1.0 if on > 0 else 0.35), 1)
				_:
					var bh := maxf(area.size.y * v, 3.0)
					Draw.box(self, Rect2(area.position.x, area.end.y - bh, area.size.x, bh), col, 3.0)
		if not unusual and lane in ["repeat", "chance"]:
			var tip := "drag up on a step: it repeats inside its own time" if lane == "repeat" else "drag up on a step: it plays only some of the time"
			Draw.label(self, Vector2(size.x * 0.5, top + vh * 0.42), tip, 13, App.color("label_dim"), 1)
		if _said_step >= 0:
			var bw := maxf(ThemeDB.fallback_font.get_string_size(_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 20.0, 48.0)
			var bx := clampf((_said_step + 0.5) * cw - bw * 0.5, 2.0, size.x - bw - 2.0)
			Draw.box(self, Rect2(bx, lamp - 12.0, bw, 26.0), App.color("button_on"), 8.0)
			Draw.label(self, Vector2(bx + bw * 0.5, lamp + 6.0), _said, 16, App.color("button_text_on"), 1)
		if hinted():
			draw_hint(Rect2(Vector2.ZERO, size), 9.0)


## FAM's patch bay. Drag from a source to an input to plug a cable in, drag
## its end away to pull it out, tap an input to set how strong it is.
class Cables extends Widget:
	const COLORS: PackedStringArray = ["screen_dim", "screen_b", "screen_c", "screen_a", "screen_d", "in_scale", "hint", "rec"]
	var _drag: Dictionary = {}

	func _init() -> void:
		super()
		hint_name = "cables"

	func _source_pos(s: int) -> Vector2:
		return Vector2(size.x * (s - 0.5) / 7.0, size.y * 0.24)

	func _jack_pos(j: int) -> Vector2:
		return Vector2(size.x * (j + 0.5) / 8.0, size.y * 0.76)

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		var upper := pos.y < size.y * 0.5
		var c: Array = App.fam()["cables"]["c"]
		if phase == DOWN:
			App.buzz(0.3)
			if upper:
				_drag[id] = {"source": clampi(int(pos.x / size.x * 7.0) + 1, 1, 7), "from": -1, "pos": pos}
			else:
				var j := clampi(int(pos.x / size.x * 8.0), 0, 7)
				App.sel_jack = j
				var pg := App.pages().find("CABLE")
				if pg >= 0:
					App.set_page(pg)
				if int(c[j][0]) > 0:
					_drag[id] = {"source": int(c[j][0]), "from": j, "pos": pos, "amount": int(c[j][1])}
		elif phase == MOVE and _drag.has(id):
			_drag[id]["pos"] = pos
		elif phase == UP and _drag.has(id):
			var d: Dictionary = _drag[id]
			_drag.erase(id)
			var j := clampi(int(pos.x / size.x * 8.0), 0, 7)
			if not upper and pos.y < size.y + 30.0:
				if int(d["from"]) != j:
					if int(d["from"]) >= 0:
						App.set_cable(int(d["from"]), 0)
					App.set_cable(j, int(d["source"]), int(d.get("amount", 100)))
					App.buzz(0.5)
			elif int(d["from"]) >= 0:
				App.set_cable(int(d["from"]), 0)       # pulled out
		queue_redraw()

	func _process(_dt: float) -> void:
		if hinted() or not _drag.is_empty() or App.engine.playing:
			queue_redraw()

	func _cable(a: Vector2, b: Vector2, col: Color, amount: int) -> void:
		var pts := PackedVector2Array()
		var sag := 14.0 + absf(a.x - b.x) * 0.10
		for i in 25:
			var t := i / 24.0
			pts.append(a.lerp(b, t) + Vector2(0, sin(PI * t) * sag * (1.0 - absf(t - 0.5) * 0.4)))
		var width := 2.5 + absi(amount - 64) / 63.0 * 4.5
		draw_polyline(pts, Color(0, 0, 0, 0.35), width + 3.0, true)
		if amount >= 64:
			draw_polyline(pts, col, width, true)
		else:                                     # turned the other way round: striped
			for i in range(0, 24, 2):
				draw_line(pts[i], pts[i + 1], col, width, true)

	func _draw() -> void:
		Draw.box(self, Rect2(Vector2.ZERO, size), App.color("panel_lo"), 10.0)
		var c: Array = App.fam()["cables"]["c"]
		var rad := clampf(size.y * 0.085, 9.0, 16.0)
		var ink := App.color("label")
		var moving: Array = []
		for id in _drag:
			moving.append(int(_drag[id]["from"]))
		for s in range(1, 8):
			var p := _source_pos(s)
			var col := App.color(COLORS[s])
			Draw.disc(self, p, rad + 3.0, col)
			Draw.disc(self, p, rad - 1.0, App.color("panel_lo"))
			Draw.disc(self, p, rad * 0.45, col.darkened(0.2))
			Draw.fit(self, p + Vector2(0, -rad - 7.0), Fam.SOURCES[s], 11, ink, size.x / 7.0 - 4.0)
		for j in 8:
			var p := _jack_pos(j)
			var picked: bool = j == App.sel_jack
			Draw.disc(self, p, rad + 2.0, App.color("button_on") if picked else App.color("button"))
			Draw.disc(self, p, rad - 2.0, App.color("panel_lo"))
			Draw.fit(self, p + Vector2(0, rad + 15.0), Fam.JACKS[j], 11, ink if picked else App.color("label_dim"), size.x / 8.0 - 4.0)
		for j in 8:
			var s := int(c[j][0])
			if s > 0 and not moving.has(j):
				_cable(_source_pos(s), _jack_pos(j), App.color(COLORS[s]), int(c[j][1]))
				Draw.disc(self, _jack_pos(j), rad * 0.62, App.color(COLORS[s]))
		for id in _drag:
			var d: Dictionary = _drag[id]
			_cable(_source_pos(int(d["source"])), d["pos"], App.color(COLORS[int(d["source"])]), int(d.get("amount", 100)))
			Draw.disc(self, d["pos"], rad * 0.7, App.color(COLORS[int(d["source"])]))
		if hinted():
			draw_hint(Rect2(Vector2.ZERO, size), 10.0)


## Dice: every one rolls a different part of FAM.
class DiceBox extends Widget:
	const ROLLS := [
		["groove", "GROOVE", "everything new"], ["spread", "SPREAD", "even rhythms"], ["answer", "ANSWER", "ask, answer"],
		["melody", "MELODY", "a tune"], ["undo", "UNDO", "take it back"],
		["drums", "DRUMMY", "voice as a drum"], ["voice", "VOICE", "only its sound"], ["kick", "KICK", "only its sound"],
		["cables", "CABLES", "rewire it"], ["clear", "CLEAR", "empty steps"],
	]
	var _spin := PackedFloat32Array()
	var _face := PackedInt32Array()

	func _init() -> void:
		super()
		hint_name = "dice"
		_spin.resize(ROLLS.size())
		_face.resize(ROLLS.size())
		for i in ROLLS.size():
			_face[i] = 1 + (i * 5 + 3) % 6

	func _rect(i: int) -> Rect2:
		var cw := size.x / 5.0
		var ch := size.y / 2.0
		@warning_ignore("integer_division")
		return Rect2((i % 5) * cw + 3.0, (i / 5) * ch + 2.0, cw - 6.0, ch - 4.0)

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase != DOWN:
			return
		for i in ROLLS.size():
			if _rect(i).has_point(pos):
				App.buzz(0.6)
				_spin[i] = 1.0
				match String(ROLLS[i][0]):
					"undo": App.undo_dice()
					"clear": App.clear_pattern("fam")
					_: App.roll(String(ROLLS[i][0]))

	func _process(dt: float) -> void:
		var busy := false
		for i in _spin.size():
			if _spin[i] > 0.0:
				_spin[i] = maxf(_spin[i] - dt * 2.4, 0.0)
				_face[i] = randi() % 6 + 1
				busy = true
		if busy or not (App.hint.get("controls", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		for i in ROLLS.size():
			var r := _rect(i)
			var tint := App.color(KNOB_KEYS[i % 4])
			var plain: bool = ROLLS[i][0] == "undo" or ROLLS[i][0] == "clear"
			Draw.box(self, r, App.color("button").lerp(tint, 0.0 if plain else 0.16 + 0.5 * _spin[i]), 11.0)
			var d := clampf(r.size.y * 0.52, 22.0, 52.0)
			var c := Vector2(r.position.x + d * 0.5 + 11.0, r.get_center().y)
			if plain:
				var fg := App.color("label")
				if ROLLS[i][0] == "undo":
					draw_arc(c, d * 0.32, -PI * 0.9, PI * 0.5, 18, fg, 2.5, true)
					draw_colored_polygon(PackedVector2Array([c + Vector2(-d * 0.52, -d * 0.02), c + Vector2(-d * 0.12, -d * 0.02), c + Vector2(-d * 0.32, d * 0.24)]), fg)
				else:
					draw_line(c + Vector2(-d, -d) * 0.26, c + Vector2(d, d) * 0.26, fg, 3.0, true)
					draw_line(c + Vector2(-d, d) * 0.26, c + Vector2(d, -d) * 0.26, fg, 3.0, true)
			else:
				draw_set_transform(c, _spin[i] * 5.0, Vector2.ONE * (1.0 + _spin[i] * 0.2))
				Draw.box(self, Rect2(Vector2(-d, -d) * 0.5, Vector2(d, d)), App.color("key_white"), d * 0.2)
				var q := d * 0.27
				var dots: Array = [[], [Vector2.ZERO], [Vector2(-q, -q), Vector2(q, q)], [Vector2(-q, -q), Vector2.ZERO, Vector2(q, q)],
					[Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q)],
					[Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q), Vector2.ZERO],
					[Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q), Vector2(-q, 0), Vector2(q, 0)]][_face[i]]
				for p: Vector2 in dots:
					Draw.disc(self, p, d * 0.085, App.color("button_text_on"))
				draw_set_transform(Vector2.ZERO)
			var tx := c.x + d * 0.5 + 9.0
			var room := r.end.x - tx - 6.0
			Draw.fit(self, Vector2(tx, c.y + (0.0 if r.size.y > 44.0 else 5.0)), ROLLS[i][1], 14, App.color("label"), room, 0)
			if r.size.y > 44.0:
				Draw.fit(self, Vector2(tx, c.y + 15.0), ROLLS[i][2], 11, App.color("label_dim"), room, 0)
			if (App.hint.get("controls", []) as Array).has("dice_" + String(ROLLS[i][0])) or hinted():
				Draw.box(self, r.grow(1.0), Color.TRANSPARENT, 12.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))


## Twelve effects to hold down while the music plays.
class FxPads extends Widget:
	const KEY_LABELS: PackedStringArray = ["Q", "W", "E", "R", "T", "Y", "A", "S", "D", "F", "G", "H"]
	var _held: Dictionary = {}
	var _glow := PackedFloat32Array()

	func _init() -> void:
		super()
		hint_name = "fxpads"
		_glow.resize(Rack.LIVE)

	func _rect(i: int) -> Rect2:
		var cw := size.x / 6.0
		var ch := size.y / 2.0
		@warning_ignore("integer_division")
		return Rect2((i % 6) * cw + 4.0, (i / 6) * ch + 3.0, cw - 8.0, ch - 6.0)

	func _at(pos: Vector2) -> int:
		if not Rect2(Vector2.ZERO, size).has_point(pos):
			return -1
		return clampi(int(pos.y / (size.y / 2.0)), 0, 1) * 6 + clampi(int(pos.x / (size.x / 6.0)), 0, 5)

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		var i := _at(pos)
		if phase == DOWN and i >= 0:
			_held[id] = i
			App.buzz(0.5)
			App.fx_pad("pad%d" % id, i)
		elif phase == MOVE and _held.has(id) and not App.fx_latch and i >= 0 and i != int(_held[id]):
			_held[id] = i                          # slide from one effect to the next
			App.fx_release("pad%d" % id)
			App.fx_pad("pad%d" % id, i)
		elif phase == UP and _held.has(id):
			_held.erase(id)
			App.fx_release("pad%d" % id)
		queue_redraw()

	func _process(_dt: float) -> void:
		var now: int = App.engine.fx_now()
		var dirty := hinted() or not (App.hint.get("fx", []) as Array).is_empty()
		for i in Rack.LIVE:
			var on := (now >> (i + App.fx_bank * Rack.LIVE)) & 1 == 1
			var g := 1.0 if on else _glow[i] * 0.84
			if absf(g - _glow[i]) > 0.004:
				dirty = true
			_glow[i] = g
		if dirty:
			queue_redraw()

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var hints: Array = App.hint.get("fx", [])
		for i in Rack.LIVE:
			var r := _rect(i)
			var number: int = i if App.fx_bank == 0 else Rack.NAMES.size() + i
			var tint := App.color(KNOB_KEYS[(i + App.fx_bank * 2) % 4])
			var base := App.color("button").lerp(tint, 0.14 + 0.78 * _glow[i])
			Draw.box(self, r.grow(1.0), App.color("panel_lo"), 13.0)
			Draw.box(self, Rect2(r.position, r.size - Vector2(0, 3)), base, 12.0, 3.0 if number == App.sel_fx else 0.0, tint)
			Draw.fit(self, r.get_center() + Vector2(0, 5), App.fx_name(number).to_upper(), 15, App.color("label").lerp(App.color("button_text_on"), _glow[i]), r.size.x - 8.0)
			if bool(App.settings.get("key_labels", true)) and not Phone.on_phone():
				Draw.label(self, r.position + Vector2(10, 18), KEY_LABELS[i], 11, App.color("label_dim"))
			if hints.has(i):
				Draw.box(self, r.grow(2.0), Color.TRANSPARENT, 14.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))
		if hinted():
			draw_hint(Rect2(Vector2.ZERO, size), 12.0)
